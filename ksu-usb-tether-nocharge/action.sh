#!/system/bin/sh
MODDIR="${0%/*}"
ENG="$MODDIR/bin/tether_nocharge.sh"

echo "=== USB Tether No-Charge ==="
sh "$ENG" toggle
echo ""
sh "$ENG" status-text
