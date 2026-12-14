# Pi Startup Script

The first-boot service expands the root filesystem and regenerates SSH host keys so each cloned Pi has its own SSH server identity. It creates `/opt/.do_not_remove` only after both steps succeed. Later boots skip the script.

## Install on the template Pi

```bash
sudo install -o root -g root -m 0755 .first_install.sh /opt/.first_install.sh
sudo install -o root -g root -m 0644 first_install.service /etc/systemd/system/first_install.service
sudo systemctl daemon-reload
sudo systemctl enable first_install.service
```

Before cloning, ensure the image has the `ansible` user, SSH enabled, and passwordless sudo configured. Keep site SSH public keys, Tailscale enrollment, and device certificates out of a shared image; add them to each Pi after flashing.

As the final change on the template Pi, remove the marker and shut down without booting that SD card again:

```bash
sudo rm -f /opt/.do_not_remove
sudo shutdown -h now
```

Read the SD card into a `.img` file. In the **offline image**, leave `/etc/machine-id` empty so systemd creates a unique ID on each clone. If `/var/lib/dbus/machine-id` is a separate regular file, empty it too. Do not clear these files on the running template Pi. Shrink and compress the image after this cleanup.

Flash a test Pi and check that `/opt/.do_not_remove` exists and SSH works. Set its hostname to its hardware serial, join it to Tailscale, and install the matching site's Ansible SSH public key before dashboard deployment. This script does not perform those steps.
