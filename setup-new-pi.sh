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

for command in ssh ssh-keygen; do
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

echo "Setting up $pi_ip (SSH may ask for the ansible password once)..."
# Send the validated public key and Tailscale auth key as shell-quoted data over
# encrypted SSH standard input. Neither value appears in a command argument.
{
    printf 'public_key=%q\n' "$(cat "$public_key_file")"
    printf 'tailscale_auth_key=%q\n' "$tailscale_auth_key"
    cat <<'REMOTE_SETUP'
set -euo pipefail

if ! sudo -n true; then
    echo "The ansible user needs passwordless sudo on this Pi." >&2
    exit 1
fi

if [[ -r /proc/device-tree/serial-number ]]; then
    serial=$(tr -d '\000' < /proc/device-tree/serial-number)
else
    serial=$(awk '/^Serial[[:space:]]*:/ { print $3; exit }' /proc/cpuinfo)
fi
serial=$(printf '%s' "$serial" | tr '[:upper:]' '[:lower:]')
[[ $serial =~ ^[0-9a-f]{8,32}$ ]] || {
    echo "Could not read a valid Pi hardware serial; refusing to register a generic Tailscale name." >&2
    exit 1
}

if ! sudo -n test -d /home/ansible/.ssh || ! sudo -n test -f /home/ansible/.ssh/authorized_keys; then
    echo "Expected /home/ansible/.ssh/authorized_keys to already exist in this Pi image." >&2
    exit 1
fi
sudo -n chown ansible:ansible /home/ansible
sudo -n chmod u+rwx,go-w /home/ansible
sudo -n chown ansible:ansible /home/ansible/.ssh
sudo -n chmod 700 /home/ansible/.ssh
sudo -n chown ansible:ansible /home/ansible/.ssh/authorized_keys
sudo -n chmod 600 /home/ansible/.ssh/authorized_keys
if [[ ! -w /home/ansible/.ssh/authorized_keys ]]; then
    echo "The ansible user still cannot write /home/ansible/.ssh/authorized_keys." >&2
    ls -ld /home/ansible /home/ansible/.ssh /home/ansible/.ssh/authorized_keys >&2
    exit 1
fi

# Add the public key only if its key data is not already present (the comment may differ).
key_data=$(awk '{ print $2 }' <<< "$public_key")
if ! awk -v key="$key_data" '$2 == key { found = 1 } END { exit !found }' /home/ansible/.ssh/authorized_keys; then
    printf '%s\n' "$public_key" >> /home/ansible/.ssh/authorized_keys
fi
unset public_key key_data

echo "Installing Tailscale if needed..."
if ! command -v tailscale >/dev/null; then
    curl -fsSL https://tailscale.com/install.sh | sh
fi
sudo -n systemctl enable --now tailscaled
if [[ -n $(tailscale ip -4 2>/dev/null || true) ]]; then
    echo "This Pi already has a Tailscale identity. Check it before enrolling again." >&2
    exit 1
fi

echo "Joining the tailnet as $serial..."
printf '%s\n' "$tailscale_auth_key" | sudo -n tailscale up --auth-key=file:/dev/stdin --hostname="$serial"
unset tailscale_auth_key

echo "Tailscale IP:"
tailscale ip -4
printf '\nHardware ID: %s\n' "$serial"
echo "Enter this Hardware ID when creating the device in Manage IoT Devices."
echo "Check that it also appears in the Tailscale admin console before using the dashboard."
REMOTE_SETUP
} | ssh "$target" 'bash -s'
unset tailscale_auth_key
