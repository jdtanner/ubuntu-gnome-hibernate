#!/usr/bin/env bash
# install-hibernate-extension.sh
# Installs the Hibernate Status Button extension for GNOME 50
# Run as your normal user (no sudo needed)

set -euo pipefail

EXTENSION_UUID="hibernate-status@dromi"
INSTALL_DIR="${HOME}/.local/share/gnome-shell/extensions/${EXTENSION_UUID}"

echo "Installing Hibernate Status Button extension for GNOME 50..."

mkdir -p "$INSTALL_DIR"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cp "${SCRIPT_DIR}/extension.js" "$INSTALL_DIR/"
cp "${SCRIPT_DIR}/metadata.json" "$INSTALL_DIR/"

echo "Installed to: $INSTALL_DIR"
echo ""
echo "Enabling extension..."
gnome-extensions enable "$EXTENSION_UUID" 2>/dev/null || true

echo ""
echo "Done. You may need to restart GNOME Shell for the extension to appear:"
echo "  Alt+F2 → type 'r' → Enter    (X11 only)"
echo ""
echo "On Wayland, log out and back in."
echo ""
echo "Then check the power menu (top-right → power icon) for the Hibernate option."
