#!/bin/bash
set -euo pipefail

marker=/opt/.do_not_remove

if [ -f "$marker" ]; then
    exit 0
fi

# Expand the filesystem
raspi-config --expand-rootfs

# Name each clone with its own hardware serial before starting SSH.
cpu_serial=$(awk -F: '/^Serial[[:space:]]*:/ { gsub(/[[:space:]]/, "", $2); print tolower($2); exit }' /proc/cpuinfo)
if [[ ! $cpu_serial =~ ^[0-9a-f]{8,32}$ ]]; then
    echo "Could not read a valid CPU serial from /proc/cpuinfo" >&2
    exit 1
fi
if [[ $(hostname) != "$cpu_serial" ]]; then
    echo "Setting hostname to $cpu_serial..."
    hostnamectl set-hostname "$cpu_serial"
fi

# Each cloned Pi needs its own SSH server identity.
echo "Regenerating SSH host keys..."
rm -f /etc/ssh/ssh_host_*
ssh-keygen -A

# Cloned images can retain a stale numeric owner on the ansible SSH directory.
# Prepare the key file without replacing keys already present in the image.
install -d -o ansible -g ansible -m 0700 /home/ansible
install -d -o ansible -g ansible -m 0700 /home/ansible/.ssh
touch /home/ansible/.ssh/authorized_keys
chown ansible:ansible /home/ansible/.ssh/authorized_keys
chmod 0600 /home/ansible/.ssh/authorized_keys

# Mark setup complete only after all steps succeed.
touch "$marker"

echo "Finished."
