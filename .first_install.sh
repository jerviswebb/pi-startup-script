#!/bin/bash
set -euo pipefail

marker=/opt/.do_not_remove

if [ -f "$marker" ]; then
    exit 0
fi

# Expand the filesystem
raspi-config --expand-rootfs

# Each cloned Pi needs its own SSH server identity.
echo "Regenerating SSH host keys..."
rm -f /etc/ssh/ssh_host_*
ssh-keygen -A

# Mark setup complete only after both steps succeed.
touch "$marker"

echo "Finished."
