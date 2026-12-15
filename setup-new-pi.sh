#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: $0 PI_IP_ADDRESS PATH_TO_SITE_ANSIBLE_PUBLIC_KEY" >&2
    exit 2
}

[[ $# -eq 2 ]] || usage
pi_ip=$1
public_key_file=$2
target="ansible@$pi_ip"

for command in ssh ssh-copy-id ssh-keygen tr; do
    command -v "$command" >/dev/null || {
        echo "Missing local command: $command" >&2
        exit 1
    }
done

[[ -f $public_key_file && -r $public_key_file ]] || {
    echo "Cannot read public key: $public_key_file" >&2
    exit 1
}
[[ $(awk 'END { print NR }' "$public_key_file") -eq 1 ]] || {
    echo "The public key file must contain exactly one key." >&2
    exit 1
}
key_type=$(awk 'NR == 1 { print $1 }' "$public_key_file")
case $key_type in
    ssh-*|ecdsa-*|sk-*) ;;
    *)
        echo "Expected a public SSH key, not a private key or another file." >&2
        exit 1
        ;;
esac
ssh-keygen -lf "$public_key_file" >/dev/null || {
    echo "Invalid SSH public key: $public_key_file" >&2
    exit 1
}

echo "Installing the Ansible public key on $pi_ip (SSH may ask for the ansible password)..."
if ! ssh-copy-id -i "$public_key_file" "$target"; then
    cat >&2 <<EOF
Could not add the public key. If the Pi reported that it cannot create
.ssh/authorized_keys, sign in with: ssh $target
Then run these commands on the Pi and retry this script:
  sudo mkdir -p /home/ansible/.ssh
  sudo chown ansible:ansible /home/ansible/.ssh
  sudo chmod 700 /home/ansible/.ssh
  sudo touch /home/ansible/.ssh/authorized_keys
  sudo chown ansible:ansible /home/ansible/.ssh/authorized_keys
  sudo chmod 600 /home/ansible/.ssh/authorized_keys
These commands preserve any keys already in authorized_keys.
EOF
    exit 1
fi

echo "Installing Tailscale if needed..."
ssh "$target" 'bash -s' <<'REMOTE_TAILSCALE'
set -euo pipefail
sudo -n true
if ! command -v tailscale >/dev/null; then
    curl -fsSL https://tailscale.com/install.sh | sh
fi
sudo -n systemctl enable --now tailscaled
if [[ -n $(tailscale ip -4 2>/dev/null || true) ]]; then
    echo "This Pi already has a Tailscale identity. Check it before enrolling again." >&2
    exit 1
fi
REMOTE_TAILSCALE

serial=$(ssh "$target" 'bash -s' <<'REMOTE_SERIAL'
set -euo pipefail
if [[ -r /proc/device-tree/serial-number ]]; then
    tr -d '\000' < /proc/device-tree/serial-number
else
    awk '/^Serial[[:space:]]*:/ { print $3; exit }' /proc/cpuinfo
fi
REMOTE_SERIAL
)
serial=$(printf '%s' "$serial" | tr '[:upper:]' '[:lower:]')
[[ $serial =~ ^[0-9a-f]{8,32}$ ]] || {
    echo "Could not read a valid Pi hardware serial; refusing to register a generic Tailscale name." >&2
    exit 1
}

[[ -r /dev/tty ]] || {
    echo "An interactive terminal is required to enter the Tailscale auth key." >&2
    exit 1
}
IFS= read -r -s -p 'Paste the Tailscale auth key: ' tailscale_auth_key < /dev/tty
printf '\n' >&2
[[ -n $tailscale_auth_key ]] || {
    echo "No Tailscale auth key entered." >&2
    exit 1
}

echo "Joining the tailnet as $serial..."
# Tailscale reads the key from SSH standard input; it is never placed in a command argument or saved in the image.
printf '%s\n' "$tailscale_auth_key" |
    ssh "$target" "sudo -n tailscale up --auth-key=file:/dev/stdin --hostname=$serial"
unset tailscale_auth_key

echo "Tailscale IP:"
ssh -n "$target" 'tailscale ip -4'
printf '\nHardware ID: %s\n' "$serial"
echo "Enter this Hardware ID when creating the device in Manage IoT Devices."
echo "Check that it also appears in the Tailscale admin console before using the dashboard."
