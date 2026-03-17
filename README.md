# Hibernate Setup for Ubuntu 26.04 (GNOME)

A set of scripts to enable and configure full hibernation on Ubuntu 26.04 with the GNOME desktop, plus a GNOME Shell extension that adds a Hibernate button to the power menu.

## Features

- ✅ Complete hibernation configuration using a swap partition
- ✅ GRUB and initramfs configuration with resume parameter
- ✅ All suspend calls redirected to hibernate via systemd symlink
- ✅ Lid close triggers hibernate (on AC and battery)
- ✅ PolicyKit rules to enable hibernate and block direct suspend
- ✅ GNOME Shell extension adding Hibernate… to the power menu (GNOME 50)

## Prerequisites

### Critical: Swap Partition Size

Your swap partition must be **at least as large as your RAM** for hibernation to work reliably. This setup uses a dedicated swap partition rather than a swapfile — hibernation to a swapfile requires additional offset calculation which these scripts do not handle.

Check your current setup:

```bash
free -h        # check RAM size
swapon --show  # check swap size and type
```

### Secure Boot

Hibernation will **not work** with Secure Boot enabled. You must disable it in your UEFI/BIOS settings before proceeding. You will see the following error if Secure Boot is enabled:

```
Failed to hibernate system via logind: Sleep verb "hibernate" not supported
```

### System Requirements

- Ubuntu 26.04
- GNOME desktop (GDM)
- Dedicated swap partition (not a swapfile)
- Secure Boot disabled
- Root/sudo access

## Installation

### Step 1: Run the diagnostic script

The main setup script has the swap partition UUID and device path hardcoded for a specific machine. Before running it on your system, run the diagnostic script to gather your system's details:

```bash
sudo bash hibernate-diagnose.sh
```

Note the swap partition name (e.g. `/dev/nvme1n1p1`) and UUID from the output.

### Step 2: Edit the setup script

Open `complete-hibernate-setup-ubuntu-2604-gnome.sh` and update the constants at the top to match your system:

```bash
SWAP_PARTITION="/dev/nvme1n1p1"           # your swap partition device
SWAP_UUID="ffa0a70a-6bbb-4542-a085-13337192775b"  # your swap partition UUID
```

### Step 3: Run the setup script

```bash
chmod +x complete-hibernate-setup-ubuntu-2604-gnome.sh
sudo ./complete-hibernate-setup-ubuntu-2604-gnome.sh
```

The script will:

1. Disable any existing swapfile (`/swap.img`) and remove it from `/etc/fstab`
2. Enable your swap partition and add it to `/etc/fstab`
3. Add `resume=UUID=...` to GRUB (a backup of your original config is created)
4. Configure `/etc/initramfs-tools/conf.d/resume`
5. Redirect all suspend calls to hibernate via a systemd symlink
6. Configure `/etc/systemd/sleep.conf`
7. Install PolicyKit rules to enable hibernate and block suspend
8. Reload systemd, logind, and polkit

### Step 4: Reboot

```bash
sudo reboot
```

### Step 5: Test

After rebooting, test from the terminal first:

```bash
sudo systemctl hibernate
```

Press the power button to wake. All open applications should be restored exactly as they were.

Verify the resume kernel parameter is active:

```bash
cat /proc/cmdline | grep resume
```

### Step 6: Configure lid close (optional)

To hibernate when the lid is closed:

```bash
chmod +x configure-lid-hibernate.sh
sudo ./configure-lid-hibernate.sh
```

> **Note:** This script restarts `systemd-logind`, which will end your current desktop session. Save your work before running it, and expect to need to log back in afterwards.

### Step 7: Install the GNOME Shell extension (optional)

To add a **Hibernate…** button to the GNOME power menu:

```bash
cd hibernate-status-gnome50
chmod +x install.sh
./install.sh
```

Then log out and back in. The Hibernate… option will appear in the power menu alongside Restart… and Power Off….

> **Note:** This extension targets GNOME 50 (as shipped with Ubuntu 26.04). Once the upstream [Hibernate Status Button](https://extensions.gnome.org/extension/755/hibernate-status-button/) extension is updated to support GNOME 50, you may prefer to use that instead.

## What Gets Configured

### Configuration Files Modified

| File | Change |
|------|--------|
| `/etc/default/grub` | Adds `resume=UUID=...` to kernel parameters (backup created) |
| `/etc/fstab` | Replaces swapfile entry with swap partition |
| `/etc/initramfs-tools/conf.d/resume` | Sets resume device for initramfs |
| `/etc/systemd/sleep.conf` | Disables suspend, enables hibernate only |
| `/etc/systemd/logind.conf.d/hibernate-lid.conf` | Lid close → hibernate |

### PolicyKit Rules Added

| File | Purpose |
|------|---------|
| `/etc/polkit-1/rules.d/10-enable-hibernate.rules` | Enables hibernate for all users |
| `/etc/polkit-1/rules.d/11-disable-suspend.rules` | Blocks direct suspend |

### Systemd Symlink

```
/etc/systemd/system/systemd-suspend.service → /lib/systemd/system/systemd-hibernate.service
```

This ensures that anything calling suspend — GDM sleep button, lid close, keyboard shortcut, `systemctl suspend` — actually triggers hibernate instead.

### GNOME Shell Extension

Installed to `~/.local/share/gnome-shell/extensions/hibernate-status@dromi/`

## How It Works

### The Problem

By default on Ubuntu 26.04:

- Hibernation is not configured out of the box
- The default swap is a small swapfile, insufficient for hibernation
- The GNOME power menu has no Hibernate option
- Secure Boot must be disabled for hibernation to work
- GDM and GNOME do not redirect suspend to hibernate

### The Solution

1. **Swap → Hibernate:** Configures the kernel to use your swap partition to store the hibernation image
2. **Suspend → Hibernate redirection:** Creates a systemd symlink so any call to `systemd-suspend.service` actually runs `systemd-hibernate.service` instead
3. **Lid close:** Configures both GNOME gsettings and logind to hibernate on lid close
4. **PolicyKit:** Ensures users have permission to hibernate while blocking direct suspend
5. **GNOME Extension:** Adds Hibernate… to the power menu for convenient access

### Flow Diagram

```
User action (lid close / power menu / systemctl suspend)
        ↓
systemd-suspend.service (symlinked to systemd-hibernate.service)
        ↓
System hibernates to swap partition
        ↓
[User presses power button]
        ↓
Kernel reads resume= parameter from GRUB
        ↓
System restores from swap partition
        ↓
Desktop restored exactly as left
```

## Testing & Troubleshooting

### Test hibernate works

```bash
sudo systemctl hibernate
```

### Check logs if something goes wrong

```bash
journalctl -b | grep -iE '(hibernate|suspend)' | tail -30
```

### Check resume parameter is active after reboot

```bash
cat /proc/cmdline | grep resume
```

### Check swap partition is active

```bash
swapon --show
```

### Check systemd symlink

```bash
ls -la /etc/systemd/system/systemd-suspend.service
```

## Uninstalling

To fully reverse all changes:

```bash
# Remove systemd symlink
sudo rm /etc/systemd/system/systemd-suspend.service

# Remove PolicyKit rules
sudo rm /etc/polkit-1/rules.d/10-enable-hibernate.rules
sudo rm /etc/polkit-1/rules.d/11-disable-suspend.rules

# Remove sleep config
sudo rm /etc/systemd/sleep.conf

# Remove lid close config
sudo rm /etc/systemd/logind.conf.d/hibernate-lid.conf

# Remove initramfs resume config
sudo rm /etc/initramfs-tools/conf.d/resume
sudo update-initramfs -u

# Restore GRUB from backup
sudo cp /etc/default/grub.backup.TIMESTAMP /etc/default/grub
sudo update-grub

# Re-enable swapfile if desired
echo '/swap.img  none  swap  sw  0  0' | sudo tee -a /etc/fstab
sudo swapon /swap.img

# Reload services
sudo systemctl daemon-reload
sudo systemctl restart systemd-logind polkit
```

To remove the GNOME extension:

```bash
gnome-extensions disable hibernate-status@dromi
rm -rf ~/.local/share/gnome-shell/extensions/hibernate-status@dromi
```

## GNOME Shell Extension Credits

The `hibernate-status-gnome50` extension is a fork of the [Hibernate Status Button](https://extensions.gnome.org/extension/755/hibernate-status-button/) extension, originally developed by [@arelange](https://github.com/arelange), then maintained by [@p91paul](https://github.com/p91paul) and [@slaclau](https://github.com/slaclau). This fork updates the extension for GNOME 50, which introduced significant changes to the quick settings and power menu internals.

## FAQ

### Q: Will this work on Ubuntu versions other than 26.04?

A: The main scripts should work on recent Ubuntu releases (24.04, 24.10, 25.10) with minor adjustments. The GNOME Shell extension specifically targets GNOME 50 as shipped with Ubuntu 26.04 — for earlier GNOME versions, use the upstream [Hibernate Status Button](https://extensions.gnome.org/extension/755/hibernate-status-button/) extension.

### Q: Can I use a swapfile instead of a swap partition?

A: These scripts are designed for a swap partition. Hibernation to a swapfile requires calculating the physical offset of the swapfile on disk (`resume_offset`) and passing it to the kernel. This is possible but is not handled here.

### Q: Why does logging out happen when I run the scripts?

A: Both the main setup script and the lid close script restart `systemd-logind` to apply changes. This terminates your current desktop session. Save your work before running either script.

### Q: The GNOME power menu still shows Suspend — is that right?

A: Yes. The PolicyKit rule blocks direct suspend, so GNOME hides the Suspend option. The Hibernate… button added by the extension replaces it. If you click Suspend anywhere it does appear (e.g. via a keyboard shortcut), the systemd symlink ensures it actually hibernates.

### Q: Does this work with encrypted swap?

A: Not without additional configuration. Your swap partition must be accessible early in the boot process for the kernel to resume from it. Encrypted swap requires the encryption key to be available at that point, which needs extra setup beyond the scope of these scripts.

## Changelog

### v1.0.0 (2026-03-17)

- Initial release
- Full hibernation configuration for Ubuntu 26.04 / GNOME 50
- Lid close hibernate configuration
- GNOME 50 Hibernate Status Button extension fork
- System-wide suspend → hibernate redirection

## License

MIT License. See [LICENSE](LICENSE) for details.

The `hibernate-status-gnome50` extension is additionally licensed under the terms of the original [Hibernate Status Button](https://github.com/arelange/gnome-shell-extension-hibernate-status) extension (GPL-2.0).
