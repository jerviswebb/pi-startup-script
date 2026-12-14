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

Flash a test Pi and check that `/opt/.do_not_remove` exists and SSH works. Before dashboard deployment, install the matching site's Ansible SSH public key and join the Pi to Tailscale under its hardware serial. You can do that with the setup script below.

## Set up a new Pi without cloning this repository

From a Linux or Ubuntu/WSL terminal on the same network as the Pi, download the setup script and run it with the Pi's IP address and the **public** half of the Ansible key for this site's dashboard stage:

```bash
curl -fsSLo setup-new-pi.sh https://raw.githubusercontent.com/jerviswebb/pi-startup-script/main/setup-new-pi.sh
bash setup-new-pi.sh 192.0.2.10 /path/to/site-ansible-key.pub
```

The Pi must already be connected to the internet, have the `ansible` user and ordinary SSH enabled, allow initial password login, and allow `ansible` to run `sudo` without a password. The script asks for the SSH password as needed. It installs the public key in `ansible`'s `authorized_keys`, installs Tailscale if needed, prompts privately for a Tailscale auth key, and joins the Pi to the tailnet under its hardware serial as its Tailscale name. Paste only the auth key, not the full console install script. Use an auth key for the intended tailnet and `tag:rpi`. The script refuses to enroll a Pi that already has a Tailscale IP; inspect that Pi before reusing a cloned identity. It does not change the Pi's operating-system hostname.

The auth key is read from the terminal and sent over SSH to `tailscale up` through standard input. The script does not store the auth key on the Pi or put it in shell history. After it finishes, confirm the Pi appears in the Tailscale admin console and check that the dashboard runner's private key can log in and run `sudo -n true` before creating the device in the dashboard.
