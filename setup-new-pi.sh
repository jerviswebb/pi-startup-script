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

for command in ssh ssh-keygen base64 tr; do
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

# The public key is not secret. Base64 keeps it safe as one remote shell argument.
public_key_base64=$(base64 < "$public_key_file" | tr -d '\r\n')

echo "Installing the Ansible public key on $pi_ip (SSH may ask for the ansible password)..."
ssh "$target" "sudo -n bash -s -- '$public_key_base64'" <<'REMOTE_KEY'
set -euo pipefail
public_key=$(printf '%s' "$1" | base64 --decode)
home_dir=$(getent passwd ansible | cut -d: -f6)
group=$(id -gn ansible)
authorized_keys="$home_dir/.ssh/authorized_keys"

install -d -o ansible -g "$group" -m 700 "$home_dir/.ssh"
touch "$authorized_keys"
chown ansible:"$group" "$authorized_keys"
chmod 600 "$authorized_keys"
if ! grep -Fxq -- "$public_key" "$authorized_keys"; then
    printf '\n%s\n' "$public_key" >> "$authorized_keys"
fi
REMOTE_KEY

echo "Installing Tailscale if needed..."
ssh "$target" 'bash -s' <<'REMOTE_TAILSCALE'
set -euo pipefail
sudo -n true
if ! command -v tailscale >/dev/null; then
    curl -fsSL https://tailscale.com/install.sh | sudo -n sh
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
echo "Done. Check that $serial appears in the Tailscale admin console before using the dashboard."
