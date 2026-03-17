#!/usr/bin/env bash
# hibernate-diagnose.sh
# Gathers system information needed to configure hibernation.
# Run with: sudo bash hibernate-diagnose.sh

echo "=== RAM ==="
free -h | grep Mem

echo ""
echo "=== Swap devices ==="
swapon --show

echo ""
echo "=== All block devices ==="
lsblk -o NAME,SIZE,TYPE,FSTYPE,UUID,MOUNTPOINT

echo ""
echo "=== Swap partition UUID (blkid) ==="
blkid | grep swap

echo ""
echo "=== Current GRUB_CMDLINE_LINUX_DEFAULT ==="
grep GRUB_CMDLINE_LINUX_DEFAULT /etc/default/grub

echo ""
echo "=== Secure Boot state ==="
if command -v mokutil &>/dev/null; then
    mokutil --sb-state 2>/dev/null || echo "mokutil present but could not determine state"
else
    echo "mokutil not installed — cannot check"
fi

echo ""
echo "=== Kernel version ==="
uname -r
