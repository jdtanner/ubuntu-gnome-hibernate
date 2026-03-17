#!/usr/bin/env bash
# =============================================================================
# complete-hibernate-setup-ubuntu-2604-gnome.sh
#
# Configures full hibernation on Ubuntu 26.04 (GNOME/GDM)
# with a dedicated swap partition on /dev/nvme1n1p1.
#
# What this script does:
#   1. Disables /swap.img swapfile and removes it from /etc/fstab
#   2. Enables swap partition and adds it to /etc/fstab
#   3. Configures GRUB with resume=UUID parameter
#   4. Configures /etc/initramfs-tools/conf.d/resume
#   5. Redirects all suspend calls to hibernate via systemd symlink
#   6. Configures /etc/systemd/sleep.conf
#   7. Installs PolicyKit rules to enable hibernate / block suspend
#   8. Reloads all affected services
#
# Usage:
#   chmod +x complete-hibernate-setup-ubuntu-2604-gnome.sh
#   sudo ./complete-hibernate-setup-ubuntu-2604-gnome.sh
#
# To undo all changes, see the Uninstall section at the bottom of this file.
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Colour helpers
# ---------------------------------------------------------------------------
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
die()     { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# ---------------------------------------------------------------------------
# Must run as root
# ---------------------------------------------------------------------------
[[ $EUID -eq 0 ]] || die "Run this script with sudo: sudo $0"

# ---------------------------------------------------------------------------
# Constants — derived from hibernate-diagnose.sh output
# ---------------------------------------------------------------------------
SWAP_PARTITION="/dev/nvme1n1p1"
SWAP_UUID="ffa0a70a-6bbb-4542-a085-13337192775b"
SWAPFILE="/swap.img"
GRUB_FILE="/etc/default/grub"
INITRAMFS_RESUME="/etc/initramfs-tools/conf.d/resume"
SLEEP_CONF="/etc/systemd/sleep.conf"
POLKIT_RULES_DIR="/etc/polkit-1/rules.d"
SYSTEMD_SYSTEM="/etc/systemd/system"

# ---------------------------------------------------------------------------
# Banner
# ---------------------------------------------------------------------------
clear
echo -e "${BOLD}"
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║   Hibernate Setup — Ubuntu 26.04 (GNOME/GDM)                ║"
echo "║   Swap partition: /dev/nvme1n1p1                             ║"
echo "║   Swap UUID:      ffa0a70a-6bbb-4542-a085-13337192775b       ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo -e "${NC}"
echo "This script will make the following changes:"
echo "  • Disable /swap.img and remove from /etc/fstab"
echo "  • Enable swap partition and add to /etc/fstab"
echo "  • Add resume parameter to GRUB (backup will be created)"
echo "  • Configure /etc/initramfs-tools/conf.d/resume"
echo "  • Redirect all suspend → hibernate via systemd symlink"
echo "  • Configure /etc/systemd/sleep.conf"
echo "  • Install PolicyKit rules (enable hibernate, block suspend)"
echo "  • Reload systemd, logind, polkit; update GRUB and initramfs"
echo ""
read -rp "Press ENTER to continue, or Ctrl+C to abort..."

# ---------------------------------------------------------------------------
# Step 1: Verify swap partition exists and UUID matches
# ---------------------------------------------------------------------------
echo ""
info "Step 1: Verifying swap partition..."

[[ -b "$SWAP_PARTITION" ]] || die "Swap partition $SWAP_PARTITION not found."

ACTUAL_UUID=$(blkid -s UUID -o value "$SWAP_PARTITION" 2>/dev/null || true)
[[ "$ACTUAL_UUID" == "$SWAP_UUID" ]] || \
    die "UUID mismatch on $SWAP_PARTITION.\n  Expected: $SWAP_UUID\n  Got:      $ACTUAL_UUID\n  Do not run this script on a different machine without editing the constants."

SWAP_SIZE_GB=$(lsblk -bno SIZE "$SWAP_PARTITION" | awk '{printf "%.0f", $1/1073741824}')
RAM_GB=$(awk '/MemTotal/{printf "%.0f", $2/1048576}' /proc/meminfo)
info "  Swap: ${SWAP_SIZE_GB}GB   RAM: ${RAM_GB}GB"
(( SWAP_SIZE_GB >= RAM_GB )) || \
    warn "Swap (${SWAP_SIZE_GB}GB) is smaller than RAM (${RAM_GB}GB) — hibernation may fail."

success "Swap partition verified."

# ---------------------------------------------------------------------------
# Step 2: Disable swapfile
# ---------------------------------------------------------------------------
echo ""
info "Step 2: Disabling swapfile ($SWAPFILE)..."

if swapon --show --noheadings | grep -q "$SWAPFILE"; then
    swapoff "$SWAPFILE"
    success "Swapfile deactivated."
else
    info "Swapfile was not active."
fi

if grep -q "$SWAPFILE" /etc/fstab; then
    cp /etc/fstab /etc/fstab.backup.swapfile
    sed -i "\|$SWAPFILE|d" /etc/fstab
    success "Removed $SWAPFILE from /etc/fstab (backup: /etc/fstab.backup.swapfile)."
else
    info "No $SWAPFILE entry in /etc/fstab."
fi

# ---------------------------------------------------------------------------
# Step 3: Enable swap partition
# ---------------------------------------------------------------------------
echo ""
info "Step 3: Enabling swap partition ($SWAP_PARTITION)..."

if ! grep -q "$SWAP_UUID" /etc/fstab; then
    echo "UUID=${SWAP_UUID}  none  swap  sw  0  0" >> /etc/fstab
    success "Added swap partition to /etc/fstab."
else
    info "Swap partition UUID already present in /etc/fstab."
fi

if ! swapon --show --noheadings | grep -q "$SWAP_PARTITION"; then
    swapon "$SWAP_PARTITION"
    success "Swap partition activated."
else
    info "Swap partition already active."
fi

swapon --show
success "Swap partition enabled."

# ---------------------------------------------------------------------------
# Step 4: Configure GRUB
# ---------------------------------------------------------------------------
echo ""
info "Step 4: Configuring GRUB..."

GRUB_BACKUP="${GRUB_FILE}.backup.$(date +%Y%m%d%H%M%S)"
cp "$GRUB_FILE" "$GRUB_BACKUP"
success "Backed up GRUB config to $GRUB_BACKUP"

RESUME_PARAM="resume=UUID=${SWAP_UUID}"

# Remove any stale resume parameters
sed -i 's/ resume=UUID=[^ "]*//g' "$GRUB_FILE"
sed -i 's/ resume_offset=[^ "]*//g' "$GRUB_FILE"

# Append resume param inside GRUB_CMDLINE_LINUX_DEFAULT quoted value
sed -i "s|^\(GRUB_CMDLINE_LINUX_DEFAULT=\"[^\"]*\)\"|\\1 ${RESUME_PARAM}\"|" "$GRUB_FILE"

grep -q "resume=UUID=" "$GRUB_FILE" || \
    die "Failed to write resume parameter to $GRUB_FILE.\nAdd manually: ${RESUME_PARAM}"

info "GRUB_CMDLINE_LINUX_DEFAULT is now:"
grep GRUB_CMDLINE_LINUX_DEFAULT "$GRUB_FILE"

info "Running update-grub..."
update-grub 2>&1 | grep -v "^$" | grep -v "^Sourcing" || true
success "GRUB updated."

# ---------------------------------------------------------------------------
# Step 5: Configure initramfs
# ---------------------------------------------------------------------------
echo ""
info "Step 5: Configuring initramfs resume..."

mkdir -p "$(dirname "$INITRAMFS_RESUME")"
echo "RESUME=UUID=${SWAP_UUID}" > "$INITRAMFS_RESUME"
info "Written $INITRAMFS_RESUME:"
cat "$INITRAMFS_RESUME"

info "Running update-initramfs (may take a moment)..."
update-initramfs -u -k all 2>&1 | tail -5
success "initramfs updated."

# ---------------------------------------------------------------------------
# Step 6: Redirect suspend → hibernate via systemd symlink
# ---------------------------------------------------------------------------
echo ""
info "Step 6: Redirecting suspend → hibernate via systemd symlink..."

SUSPEND_SERVICE="${SYSTEMD_SYSTEM}/systemd-suspend.service"
HIBERNATE_SERVICE="/lib/systemd/system/systemd-hibernate.service"

[[ -f "$HIBERNATE_SERVICE" ]] || \
    die "systemd-hibernate.service not found at $HIBERNATE_SERVICE."

if [[ -e "$SUSPEND_SERVICE" || -L "$SUSPEND_SERVICE" ]]; then
    rm -f "$SUSPEND_SERVICE"
    info "Removed existing $SUSPEND_SERVICE"
fi

ln -s "$HIBERNATE_SERVICE" "$SUSPEND_SERVICE"
info "Created symlink:"
ls -la "$SUSPEND_SERVICE"
success "All suspend calls will now trigger hibernate."

# ---------------------------------------------------------------------------
# Step 7: Configure sleep.conf
# ---------------------------------------------------------------------------
echo ""
info "Step 7: Configuring $SLEEP_CONF..."

cat > "$SLEEP_CONF" << 'EOF'
[Sleep]
# Suspend is redirected to hibernate via the systemd symlink.
# These settings lock down everything else to hibernate only.
AllowSuspend=no
AllowHibernation=yes
AllowHybridSleep=no
AllowSuspendThenHibernate=no
HibernateMode=platform shutdown
EOF

info "Written $SLEEP_CONF:"
cat "$SLEEP_CONF"
success "sleep.conf configured."

# ---------------------------------------------------------------------------
# Step 8: PolicyKit rules
# ---------------------------------------------------------------------------
echo ""
info "Step 8: Installing PolicyKit rules..."

mkdir -p "$POLKIT_RULES_DIR"

cat > "${POLKIT_RULES_DIR}/10-enable-hibernate.rules" << 'EOF'
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.login1.hibernate" ||
        action.id == "org.freedesktop.login1.hibernate-multiple-sessions" ||
        action.id == "org.freedesktop.upower.hibernate" ||
        action.id == "org.freedesktop.login1.handle-hibernate-key" ||
        action.id == "org.freedesktop.login1.hibernate-ignore-inhibit") {
        return polkit.Result.YES;
    }
});
EOF
success "Written: ${POLKIT_RULES_DIR}/10-enable-hibernate.rules"

cat > "${POLKIT_RULES_DIR}/11-disable-suspend.rules" << 'EOF'
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.login1.suspend" ||
        action.id == "org.freedesktop.login1.suspend-multiple-sessions" ||
        action.id == "org.freedesktop.login1.handle-suspend-key" ||
        action.id == "org.freedesktop.login1.suspend-ignore-inhibit") {
        return polkit.Result.NO;
    }
});
EOF
success "Written: ${POLKIT_RULES_DIR}/11-disable-suspend.rules"

# ---------------------------------------------------------------------------
# Step 9: Reload services
# ---------------------------------------------------------------------------
echo ""
info "Step 9: Reloading systemd, logind, and polkit..."

systemctl daemon-reload
systemctl restart systemd-logind || warn "Could not restart systemd-logind — changes will apply after reboot."
systemctl restart polkit         || warn "Could not restart polkit — changes will apply after reboot."
success "Services reloaded."

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo ""
echo -e "${BOLD}${GREEN}"
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║   Setup complete — REBOOT REQUIRED                           ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo -e "${NC}"
echo "After rebooting, test hibernation from the terminal first:"
echo "  sudo systemctl hibernate"
echo ""
echo "Press the power button to wake. All open applications should"
echo "be restored exactly as they were."
echo ""
echo "Verification commands (run after reboot):"
echo "  cat /proc/cmdline | grep resume        # confirm kernel param"
echo "  swapon --show                          # confirm swap partition active"
echo "  systemctl status systemd-suspend.service  # confirm symlink"
echo ""
echo "If something goes wrong:"
echo "  journalctl -b | grep -iE '(hibernate|suspend)' | tail -30"
echo ""
echo -e "${YELLOW}Note on the GNOME power menu:${NC}"
echo "The 'Suspend' option in the system tray will actually hibernate"
echo "(the systemd symlink ensures this). If you'd prefer it to say"
echo "'Hibernate', install the GNOME Shell extension after rebooting:"
echo "  https://extensions.gnome.org/extension/755/hibernate-status-button/"
echo ""

# =============================================================================
# UNINSTALL — manual steps to fully reverse all changes
# =============================================================================
# sudo rm /etc/systemd/system/systemd-suspend.service
# sudo rm /etc/polkit-1/rules.d/10-enable-hibernate.rules
# sudo rm /etc/polkit-1/rules.d/11-disable-suspend.rules
# sudo rm /etc/systemd/sleep.conf
# sudo rm /etc/initramfs-tools/conf.d/resume
# sudo update-initramfs -u
# sudo cp /etc/default/grub.backup.TIMESTAMP /etc/default/grub
# sudo update-grub
# sudo systemctl daemon-reload
# sudo systemctl restart systemd-logind polkit
# # Re-enable swapfile if desired:
# echo '/swap.img  none  swap  sw  0  0' | sudo tee -a /etc/fstab
# sudo swapon /swap.img
# =============================================================================
