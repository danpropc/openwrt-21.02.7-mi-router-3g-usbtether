#!/system/bin/sh
SKIPUNZIP=0

DATA_DIR="/data/adb/usb_tether_nocharge"
CONF_FILE="$DATA_DIR/config.conf"

ui_print "=============================================="
ui_print "  USB Tether No-Charge v1.0.0 (KernelSU)"
ui_print "  Tối ưu OPPO Find X6 Pro / ColorOS 15 & Android"
ui_print "=============================================="

mkdir -p "$DATA_DIR"

if [ ! -f "$CONF_FILE" ]; then
	cat > "$CONF_FILE" <<'EOF'
# Cấu hình USB Tether No-Charge
ENABLED=1
POLL_INTERVAL=3
MIN_BATTERY=15
RESUME_STOP_BATTERY=25
NODE_OVERRIDE=auto
EOF
	ui_print "- Đã tạo file cấu hình mặc định tại $CONF_FILE"
else
	ui_print "- Giữ nguyên cấu hình hiện tại tại $CONF_FILE"
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/bin/tether_nocharge.sh" 0 0 0755
set_perm "$MODPATH/bin/daemon.sh" 0 0 0755
set_perm "$MODPATH/system/bin/tethernocharge" 0 0 0755

# Phát hiện nhanh node điều khiển sạc trên máy hiện tại
DETECTED_NODE=""
for n in \
	/sys/class/oplus_chg/battery/mmi_charging_enable \
	/sys/class/power_supply/battery/mmi_charging_enable \
	/sys/class/power_supply/battery/input_suspend \
	/sys/class/power_supply/battery/battery_input_suspend \
	/sys/class/power_supply/battery/charging_enabled \
	/sys/class/power_supply/battery/battery_charging_enabled \
	/sys/class/power_supply/battery/charge_behaviour; do
	if [ -e "$n" ]; then
		DETECTED_NODE="$n"
		break
	fi
done

if [ -n "$DETECTED_NODE" ]; then
	ui_print "- Đã phát hiện node ngắt sạc tương thích:"
	ui_print "  $DETECTED_NODE"
else
	ui_print "! Cảnh báo: Chưa thấy node ngắt sạc chuẩn trong lúc cài."
	ui_print "  Module sẽ tự quét lại sau khi khởi động xong."
fi

ui_print "- Khởi động lại máy để kích hoạt. Mở WebUI trong KernelSU để tùy chỉnh."
