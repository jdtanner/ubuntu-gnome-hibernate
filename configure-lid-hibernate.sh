#!/usr/bin/env bash
# =============================================================================
# configure-lid-hibernate.sh
#
# Configures lid close to hibernate on Ubuntu 26.04 (GNOME/GDM)
#
# What this script does:
#   1. Sets GNOME gsettings lid-close actions to hibernate (user session)
#   2. Sets GNOME gsettings lid-close actions to hibernate (GDM/login screen)
#   3. Configures /etc/systemd/logind.conf.d/hibernate-lid.conf
#   4. Restarts systemd-logind
#
# Usage:
#   chmod +x configure-lid-hibernate.sh
#   sudo ./configure-lid-hibernate.sh
#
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
# Identify the calling user (the one who ran sudo)
# ---------------------------------------------------------------------------
REAL_USER="${SUDO_USER:-}"
[[ -n "$REAL_USER" ]] || die "Could not determine the calling user. Run with sudo, not as root directly."
REAL_USER_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
[[ -d "$REAL_USER_HOME" ]] || die "Could not find home directory for $REAL_USER"

# ---------------------------------------------------------------------------
# Banner
# ---------------------------------------------------------------------------
clear
echo -e "${BOLD}"
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║   Lid Close → Hibernate — Ubuntu 26.04 (GNOME/GDM)          ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo -e "${NC}"
echo "This script will configure lid close to hibernate for:"
echo "  • Your user session ($REAL_USER)"
echo "  • The GDM login screen"
echo "  • systemd-logind (safety net)"
echo ""
read -rp "Press ENTER to continue, or Ctrl+C to abort..."

# ---------------------------------------------------------------------------
# Step 1: User session gsettings
# ---------------------------------------------------------------------------
echo ""
info "Step 1: Configuring lid close for user session ($REAL_USER)..."

sudo -u "$REAL_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$REAL_USER")/bus" \
    gsettings set org.gnome.settings-daemon.plugins.power lid-close-ac-action 'hibernate'
sudo -u "$REAL_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$REAL_USER")/bus" \
    gsettings set org.gnome.settings-daemon.plugins.power lid-close-battery-action 'hibernate'

info "Verifying:"
sudo -u "$REAL_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$REAL_USER")/bus" \
    gsettings get org.gnome.settings-daemon.plugins.power lid-close-ac-action
sudo -u "$REAL_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$REAL_USER")/bus" \
    gsettings get org.gnome.settings-daemon.plugins.power lid-close-battery-action

success "User session lid close configured."

# ---------------------------------------------------------------------------
# Step 2: GDM session gsettings
# ---------------------------------------------------------------------------
echo ""
info "Step 2: Configuring lid close for GDM login screen..."

if sudo -u gdm dbus-launch gsettings set org.gnome.settings-daemon.plugins.power lid-close-ac-action 'hibernate' 2>/dev/null; then
    sudo -u gdm dbus-launch gsettings set org.gnome.settings-daemon.plugins.power lid-close-battery-action 'hibernate'
    success "GDM lid close configured."
else
    warn "Could not set GDM gsettings (dbus may not be available for gdm user)."
    warn "logind config in Step 3 will cover this case."
fi

# ---------------------------------------------------------------------------
# Step 3: logind.conf drop-in
# ---------------------------------------------------------------------------
echo ""
info "Step 3: Configuring systemd-logind lid close handling..."

LOGIND_CONF_DIR="/etc/systemd/logind.conf.d"
LOGIND_CONF="${LOGIND_CONF_DIR}/hibernate-lid.conf"

mkdir -p "$LOGIND_CONF_DIR"

cat > "$LOGIND_CONF" << 'EOF'
# Configure lid close to hibernate rather than suspend.
# This acts as a safety net if GNOME does not handle the lid event itself.
[Login]
HandleLidSwitch=hibernate
HandleLidSwitchExternalPower=hibernate
HandleLidSwitchDocked=ignore
EOF

info "Written $LOGIND_CONF:"
cat "$LOGIND_CONF"
success "logind lid close configured."

# ---------------------------------------------------------------------------
# Step 4: Restart logind
# ---------------------------------------------------------------------------
echo ""
info "Step 4: Restarting systemd-logind..."

systemctl restart systemd-logind || warn "Could not restart systemd-logind — reboot to apply logind changes."
success "systemd-logind restarted."

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo ""
echo -e "${BOLD}${GREEN}"
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║   Lid close hibernate configured                             ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo -e "${NC}"
echo "Test by closing the lid. The system should hibernate rather"
echo "than suspend. Open the lid / press power to wake."
echo ""
echo "If it suspends instead of hibernating, the logind setting"
echo "will take effect after a full reboot."
echo ""
echo -e "${YELLOW}To undo:${NC}"
echo "  sudo rm /etc/systemd/logind.conf.d/hibernate-lid.conf"
echo "  sudo systemctl restart systemd-logind"
echo "  gsettings reset org.gnome.settings-daemon.plugins.power lid-close-ac-action"
echo "  gsettings reset org.gnome.settings-daemon.plugins.power lid-close-battery-action"
