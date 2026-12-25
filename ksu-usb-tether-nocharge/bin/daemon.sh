#!/system/bin/sh
# Background daemon for USB Tether No-Charge
MODDIR="${0%/*}/.."
DATA_DIR="/data/adb/usb_tether_nocharge"
CONF_FILE="$DATA_DIR/config.conf"
PID_FILE="$DATA_DIR/daemon.pid"
ENG="$MODDIR/bin/tether_nocharge.sh"

mkdir -p "$DATA_DIR"

# Prevent duplicate daemon instances
if [ -f "$PID_FILE" ]; then
	OLD_PID="$(cat "$PID_FILE" 2>/dev/null)"
	if [ -n "$OLD_PID" ] && [ "$OLD_PID" != "$$" ] && kill -0 "$OLD_PID" 2>/dev/null; then
		exit 0
	fi
fi
echo "$$" > "$PID_FILE"

trap 'sh "$ENG" restore >/dev/null 2>&1; rm -f "$PID_FILE"; exit 0' TERM INT

while true; do
	POLL_INTERVAL=3
	[ -f "$CONF_FILE" ] && . "$CONF_FILE" 2>/dev/null || true
	case "$POLL_INTERVAL" in ''|*[!0-9]*) POLL_INTERVAL=3 ;; esac
	[ "$POLL_INTERVAL" -lt 1 ] && POLL_INTERVAL=1
	[ "$POLL_INTERVAL" -gt 30 ] && POLL_INTERVAL=30

	sh "$ENG" apply >/dev/null 2>&1 || true
	sleep "$POLL_INTERVAL"
done
