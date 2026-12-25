#!/system/bin/sh
MODDIR="${0%/*}"
DATA_DIR="/data/adb/usb_tether_nocharge"
PID_FILE="$DATA_DIR/daemon.pid"

# Dừng daemon nền nếu đang chạy
if [ -f "$PID_FILE" ]; then
	OLD_PID="$(cat "$PID_FILE" 2>/dev/null)"
	[ -n "$OLD_PID" ] && kill "$OLD_PID" 2>/dev/null || true
fi

# Luôn khôi phục sạc bình thường trước khi gỡ module
if [ -x "$MODDIR/bin/tether_nocharge.sh" ]; then
	sh "$MODDIR/bin/tether_nocharge.sh" restore >/dev/null 2>&1 || true
fi

rm -rf "$DATA_DIR"
