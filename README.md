# Pi Startup Script

The first-boot service expands the root filesystem, sets the Pi's operating-system hostname to its CPU serial, and regenerates SSH host keys so each clone has its own SSH server identity. It creates `/opt/.do_not_remove` only after all steps succeed. Later boots skip the script.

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

Flash a test Pi and check that `hostname` matches the `Serial` line in `/proc/cpuinfo`, `/opt/.do_not_remove` exists, and SSH works. Before dashboard deployment, install the matching site's Ansible SSH public key and join the Pi to Tailscale under its hardware serial. You can do that with the setup script below.

## Set up a new Pi without cloning this repository

The setup script runs on your computer, not on the Pi. Download a copy of `setup-new-pi.sh`; you do not need to clone the repository. Run it from a computer that can reach the Pi's IP address over SSH. The Pi must already be connected to the internet, have the `ansible` user and ordinary SSH enabled, allow initial password login, and allow `ansible` to run `sudo` without a password.

It takes two arguments, in this order:

1. The Pi's current IP address on the local network, such as `192.0.2.10`.
2. The path on **your computer** to the **public** Ansible SSH key (`.pub`) matching this site's dashboard `AnsibleSSHKey` private key. Never give the script the private key.

The script uses `ssh-copy-id -i PUBLIC_KEY ansible@PI_IP_ADDRESS`, which prompts for the `ansible` SSH password as needed. The existing `ansible` account must be able to write its own `/home/ansible/.ssh/authorized_keys`. If `ssh-copy-id` reports `cannot create .ssh/authorized_keys: Permission denied`, sign in with `ssh ansible@PI_IP_ADDRESS` and run the ownership and permission commands printed by the script, then retry it. Fix the same permissions on the template Pi before cloning more images. The script separately prompts for the Tailscale auth key. Paste only the auth key from the Tailscale console install script, not the whole install command. Use an auth key for the intended tailnet and `tag:rpi`; do not put it in the command arguments.

### Linux or Ubuntu/WSL

```bash
curl -fsSLo setup-new-pi.sh https://raw.githubusercontent.com/jerviswebb/pi-startup-script/main/setup-new-pi.sh
bash setup-new-pi.sh 192.0.2.10 /path/to/site-ansible-key.pub
```

### Windows without WSL

1. Install [Git for Windows](https://git-scm.com/install/win) with its bundled OpenSSH client, then open **Git Bash** from the Start menu. Run `command -v ssh-copy-id` to check that it is available. Windows' built-in OpenSSH does not provide `ssh-copy-id`. Run the setup commands in Git Bash, not PowerShell or Command Prompt.
2. Download the script and run it. In Git Bash, a Windows path such as `C:\Users\YourName\Downloads\site-ansible-key.pub` becomes `/c/Users/YourName/Downloads/site-ansible-key.pub`. Put quotes around a path containing spaces.

   ```bash
   curl -fsSLo setup-new-pi.sh https://raw.githubusercontent.com/jerviswebb/pi-startup-script/main/setup-new-pi.sh
   bash setup-new-pi.sh 192.0.2.10 "/c/Users/YourName/Downloads/site-ansible-key.pub"
   ```

The script installs the public key in `ansible`'s `authorized_keys`, then uses Tailscale's `curl -fsSL https://tailscale.com/install.sh | sh` installer if Tailscale is absent. It runs `sudo tailscale up` with the entered auth key and sets the Pi's Tailscale name to its hardware serial. It refuses to enroll a Pi that already has a Tailscale IP; inspect that Pi before reusing a cloned identity. The first-boot service sets the operating-system hostname separately.

The auth key is read from the terminal and sent over SSH to `tailscale up` through standard input. The script does not store the auth key on the Pi or put it in shell history. After it finishes, it prints **Hardware ID: `<Pi serial>`**. Use that value when creating the device in **Manage IoT Devices**. Confirm the Pi appears in the Tailscale admin console and check that the dashboard runner's private key can log in and run `sudo -n true` before creating the device in the dashboard.
