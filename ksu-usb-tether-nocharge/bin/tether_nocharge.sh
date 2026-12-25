#!/system/bin/sh
# USB Tether No-Charge Core Engine & CLI
# Disables battery charging ONLY while USB Tethering (RNDIS / CDC-NCM / CDC-ECM) is active,
# keeping USB data 100% intact and restoring normal charging immediately when tethering stops.

DATA_DIR="/data/adb/usb_tether_nocharge"
CONF_FILE="$DATA_DIR/config.conf"
STATE_FILE="$DATA_DIR/state.env"
LOG_FILE="$DATA_DIR/service.log"
PID_FILE="$DATA_DIR/daemon.pid"

mkdir -p "$DATA_DIR"

load_config() {
	ENABLED=1
	POLL_INTERVAL=3
	MIN_BATTERY=15
	RESUME_STOP_BATTERY=25
	NODE_OVERRIDE="auto"

	if [ -f "$CONF_FILE" ]; then
		. "$CONF_FILE" 2>/dev/null || true
	fi

	# Sanitize numeric values
	case "$ENABLED" in 0|1) ;; *) ENABLED=1 ;; esac
	case "$POLL_INTERVAL" in ''|*[!0-9]*) POLL_INTERVAL=3 ;; esac
	[ "$POLL_INTERVAL" -lt 1 ] && POLL_INTERVAL=1
	[ "$POLL_INTERVAL" -gt 30 ] && POLL_INTERVAL=30

	case "$MIN_BATTERY" in ''|*[!0-9]*) MIN_BATTERY=15 ;; esac
	[ "$MIN_BATTERY" -gt 90 ] && MIN_BATTERY=90

	case "$RESUME_STOP_BATTERY" in ''|*[!0-9]*) RESUME_STOP_BATTERY=25 ;; esac
	[ "$RESUME_STOP_BATTERY" -gt 98 ] && RESUME_STOP_BATTERY=98
	if [ "$MIN_BATTERY" -gt 0 ] && [ "$RESUME_STOP_BATTERY" -le "$MIN_BATTERY" ]; then
		RESUME_STOP_BATTERY=$((MIN_BATTERY + 5))
		[ "$RESUME_STOP_BATTERY" -gt 98 ] && RESUME_STOP_BATTERY=98
	fi
}

save_config() {
	cat > "$CONF_FILE" <<EOF
# Cấu hình USB Tether No-Charge
ENABLED=$ENABLED
POLL_INTERVAL=$POLL_INTERVAL
MIN_BATTERY=$MIN_BATTERY
RESUME_STOP_BATTERY=$RESUME_STOP_BATTERY
NODE_OVERRIDE=$NODE_OVERRIDE
EOF
}

load_state() {
	LAST_ACTION="idle"
	LOW_BATT_LATCH=0
	CHARGE_PAUSED=0
	if [ -f "$STATE_FILE" ]; then
		. "$STATE_FILE" 2>/dev/null || true
	fi
}

save_state() {
	cat > "$STATE_FILE" <<EOF
LAST_ACTION=$LAST_ACTION
LOW_BATT_LATCH=$LOW_BATT_LATCH
CHARGE_PAUSED=$CHARGE_PAUSED
EOF
}

log_msg() {
	local ts
	ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'now')"
	printf '[%s] %s\n' "$ts" "$1" >> "$LOG_FILE"
	# Keep log compact (max 120 lines)
	if [ -f "$LOG_FILE" ]; then
		local lines
		lines="$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)"
		if [ "$lines" -gt 150 ]; then
			tail -n 100 "$LOG_FILE" > "${LOG_FILE}.tmp" 2>/dev/null && mv "${LOG_FILE}.tmp" "$LOG_FILE"
		fi
	fi
}

# Detect the safest, highest-priority charging switch node (Oplus ColorOS 15 first, then standard Android)
detect_charge_node() {
	if [ -n "$NODE_OVERRIDE" ] && [ "$NODE_OVERRIDE" != "auto" ] && [ -e "$NODE_OVERRIDE" ]; then
		echo "$NODE_OVERRIDE"
		return 0
	fi

	for node in \
		/sys/class/oplus_chg/battery/mmi_charging_enable \
		/sys/class/power_supply/battery/mmi_charging_enable \
		/sys/class/power_supply/battery/input_suspend \
		/sys/class/power_supply/battery/battery_input_suspend \
		/sys/class/power_supply/battery/charging_enabled \
		/sys/class/power_supply/battery/battery_charging_enabled \
		/sys/class/power_supply/battery/charge_behaviour; do
		if [ -e "$node" ]; then
			echo "$node"
			return 0
		fi
	done
	echo ""
	return 1
}

# Return expected write value for a given node and desired state ("enable" or "disable")
node_value_for() {
	local node="$1"
	local want="$2"
	case "$node" in
		*input_suspend)
			[ "$want" = "disable" ] && echo "1" || echo "0"
			;;
		*charge_behaviour)
			[ "$want" = "disable" ] && echo "inhibit-charge" || echo "auto"
			;;
		*)
			# mmi_charging_enable, charging_enabled, battery_charging_enabled
			[ "$want" = "disable" ] && echo "0" || echo "1"
			;;
	esac
}

write_sysfs_safe() {
	local node="$1"
	local val="$2"
	[ -e "$node" ] || return 1
	chmod 0644 "$node" 2>/dev/null || true
	printf '%s\n' "$val" > "$node" 2>/dev/null || echo "$val" > "$node" 2>/dev/null
}

set_charging_mode() {
	local want="$1" # enable | disable
	local node val cur
	node="$(detect_charge_node)"
	[ -n "$node" ] || return 1

	val="$(node_value_for "$node" "$want")"
	cur="$(cat "$node" 2>/dev/null | tr -d '\r\n ')"

	# For charge_behaviour, kernel often shows "[auto] inhibit-charge force-discharge"
	case "$node" in
		*charge_behaviour)
			if echo "$cur" | grep -q "\[$val\]"; then
				return 0
			fi
			;;
		*)
			if [ "$cur" = "$val" ]; then
				return 0
			fi
			;;
	esac

	write_sysfs_safe "$node" "$val"
}

# Detect whether USB Tethering (RNDIS / CDC-NCM / CDC-ECM) is currently active
detect_usb_tether_iface() {
	local usb_state usb_cfg
	usb_state="$(getprop sys.usb.state 2>/dev/null | tr 'A-Z' 'a-z')"
	usb_cfg="$(getprop sys.usb.config 2>/dev/null | tr 'A-Z' 'a-z')"

	# Check active USB network interfaces first (gives exact iface name: ncm0 / rndis0 / usb0)
	for path in /sys/class/net/ncm* /sys/class/net/rndis* /sys/class/net/usb*; do
		[ -e "$path" ] || continue
		local ifname oper carrier
		ifname="${path##*/}"
		oper="$(cat "$path/operstate" 2>/dev/null)"
		carrier="$(cat "$path/carrier" 2>/dev/null)"
		if [ "$oper" = "up" ] || [ "$carrier" = "1" ]; then
			echo "$ifname"
			return 0
		fi
		# On some kernels operstate is 'unknown' while active with an IPv4 address
		if [ "$oper" = "unknown" ] && ip -4 addr show dev "$ifname" 2>/dev/null | grep -q 'inet '; then
			echo "$ifname"
			return 0
		fi
	done

	# Fallback to Android USB gadget state property
	case ",$usb_state,$usb_cfg," in
		*,rndis,*|*,ncm,*|*,ecm,*)
			echo "usb-gadget"
			return 0
			;;
	esac

	echo ""
	return 1
}

read_battery_capacity() {
	local c
	c="$(cat /sys/class/power_supply/battery/capacity 2>/dev/null | tr -dc '0-9')"
	[ -n "$c" ] && echo "$c" || echo "50"
}

read_battery_temp_c() {
	local t
	t="$(cat /sys/class/power_supply/battery/temp 2>/dev/null | tr -dc '0-9-')"
	if [ -n "$t" ]; then
		awk -v v="$t" 'BEGIN { printf "%.1f", v / 10.0 }'
	else
		echo "0.0"
	fi
}

read_battery_status() {
	local s
	s="$(cat /sys/class/power_supply/battery/status 2>/dev/null | tr -d '\r\n')"
	[ -n "$s" ] && echo "$s" || echo "Unknown"
}

read_battery_current_ma() {
	local c
	c="$(cat /sys/class/power_supply/battery/current_now 2>/dev/null | tr -dc '0-9-')"
	if [ -n "$c" ]; then
		awk -v v="$c" 'BEGIN {
			if (v > 20000 || v < -20000) printf "%.0f", v / 1000.0;
			else printf "%.0f", v;
		}'
	else
		echo "0"
	fi
}

is_daemon_running() {
	if [ -f "$PID_FILE" ]; then
		local pid
		pid="$(cat "$PID_FILE" 2>/dev/null)"
		if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
			return 0
		fi
	fi
	return 1
}

# One evaluation cycle (called periodically by daemon or manually via CLI/WebUI)
apply_once() {
	load_config
	load_state

	local iface cap
	iface="$(detect_usb_tether_iface)"
	cap="$(read_battery_capacity)"

	if [ "$ENABLED" -ne 1 ]; then
		LOW_BATT_LATCH=0
		if [ "$CHARGE_PAUSED" -eq 1 ]; then
			set_charging_mode enable || true
			CHARGE_PAUSED=0
			LAST_ACTION="disabled_restored"
			log_msg "Module đang tắt — đã mở lại sạc bình thường."
			save_state
		fi
		return 0
	fi

	if [ -n "$iface" ]; then
		# Low-battery protection with hysteresis
		if [ "$MIN_BATTERY" -gt 0 ]; then
			if [ "$cap" -le "$MIN_BATTERY" ] && [ "$LOW_BATT_LATCH" -ne 1 ]; then
				LOW_BATT_LATCH=1
				log_msg "Pin yếu (${cap}% <= ${MIN_BATTERY}%) — tạm mở sạc bảo vệ pin cho tới ${RESUME_STOP_BATTERY}%."
			elif [ "$LOW_BATT_LATCH" -eq 1 ] && [ "$cap" -ge "$RESUME_STOP_BATTERY" ]; then
				LOW_BATT_LATCH=0
				log_msg "Pin đã đạt ${cap}% (>= ${RESUME_STOP_BATTERY}%) — tiếp tục ngắt sạc khi USB Tethering."
			fi
		else
			LOW_BATT_LATCH=0
		fi

		if [ "$LOW_BATT_LATCH" -eq 1 ]; then
			set_charging_mode enable || true
			if [ "$CHARGE_PAUSED" -eq 1 ]; then
				CHARGE_PAUSED=0
				LAST_ACTION="low_batt_charging"
				save_state
			fi
		else
			if set_charging_mode disable; then
				if [ "$CHARGE_PAUSED" -ne 1 ]; then
					CHARGE_PAUSED=1
					LAST_ACTION="tether_nocharge"
					log_msg "Phát hiện USB Tethering ($iface) — đã NGẮT SẠC (chỉ chia sẻ mạng, pin ${cap}%)."
					save_state
				fi
			fi
		fi
	else
		LOW_BATT_LATCH=0
		if [ "$CHARGE_PAUSED" -eq 1 ] || [ "$LAST_ACTION" = "tether_nocharge" ]; then
			set_charging_mode enable || true
			CHARGE_PAUSED=0
			LAST_ACTION="normal_charging"
			log_msg "Đã tắt USB Tethering / rút cáp — khôi phục sạc bình thường."
			save_state
		fi
	fi
}

json_escape() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

print_status_json() {
	load_config
	load_state

	local iface cap temp bstat curr node daemon_up usb_state
	iface="$(detect_usb_tether_iface)"
	cap="$(read_battery_capacity)"
	temp="$(read_battery_temp_c)"
	bstat="$(read_battery_status)"
	curr="$(read_battery_current_ma)"
	node="$(detect_charge_node)"
	usb_state="$(getprop sys.usb.state 2>/dev/null | tr -d '\r\n')"
	is_daemon_running && daemon_up="true" || daemon_up="false"

	local tether_bool="false"
	[ -n "$iface" ] && tether_bool="true"
	local en_bool="false"
	[ "$ENABLED" -eq 1 ] && en_bool="true"
	local paused_bool="false"
	[ "$CHARGE_PAUSED" -eq 1 ] && paused_bool="true"
	local latch_bool="false"
	[ "$LOW_BATT_LATCH" -eq 1 ] && latch_bool="true"

	printf '{"ok":true,"enabled":%s,"daemon_running":%s,"tether_active":%s,"tether_iface":"%s","usb_state":"%s","charge_paused":%s,"low_batt_latch":%s,"battery_pct":%s,"battery_temp_c":%s,"battery_status":"%s","battery_ma":%s,"charge_node":"%s","poll_interval":%s,"min_battery":%s,"resume_stop_battery":%s}\n' \
		"$en_bool" \
		"$daemon_up" \
		"$tether_bool" \
		"$(json_escape "$iface")" \
		"$(json_escape "$usb_state")" \
		"$paused_bool" \
		"$latch_bool" \
		"$cap" \
		"$temp" \
		"$(json_escape "$bstat")" \
		"$curr" \
		"$(json_escape "$node")" \
		"$POLL_INTERVAL" \
		"$MIN_BATTERY" \
		"$RESUME_STOP_BATTERY"
}

print_status_text() {
	load_config
	load_state
	local iface cap temp bstat curr node
	iface="$(detect_usb_tether_iface)"
	cap="$(read_battery_capacity)"
	temp="$(read_battery_temp_c)"
	bstat="$(read_battery_status)"
	curr="$(read_battery_current_ma)"
	node="$(detect_charge_node)"

	echo "Trạng thái module : $([ "$ENABLED" -eq 1 ] && echo 'ĐANG BẬT' || echo 'ĐANG TẮT')"
	echo "Daemon nền        : $(is_daemon_running && echo 'Đang chạy' || echo 'Đã dừng')"
	echo "USB Tethering     : $([ -n "$iface" ] && echo "ĐANG BẬT ($iface)" || echo 'Chưa bật')"
	echo "Ngắt sạc hiện tại : $([ "$CHARGE_PAUSED" -eq 1 ] && echo 'ĐÃ NGẮT SẠC (chỉ truyền mạng)' || echo 'Sạc bình thường')"
	echo "Pin / Nhiệt / Dòng: ${cap}% | ${temp}°C | ${curr} mA (${bstat})"
	echo "Bảo vệ pin yếu    : Sạc lại <= ${MIN_BATTERY}%, ngắt lại >= ${RESUME_STOP_BATTERY}%"
	echo "Node điều khiển   : ${node:-Không tìm thấy}"
}

case "$1" in
	apply)
		apply_once
		;;
	restore)
		load_config
		load_state
		set_charging_mode enable || true
		CHARGE_PAUSED=0
		LOW_BATT_LATCH=0
		LAST_ACTION="manual_restore"
		save_state
		log_msg "Đã mở lại sạc bình thường theo yêu cầu."
		;;
	toggle)
		load_config
		if [ "$ENABLED" -eq 1 ]; then
			ENABLED=0
			save_config
			apply_once
			echo "Đã TẮT USB Tether No-Charge (mở lại sạc bình thường)."
		else
			ENABLED=1
			save_config
			apply_once
			echo "Đã BẬT USB Tether No-Charge."
		fi
		;;
	set-config)
		# Usage: set-config ENABLED POLL_INTERVAL MIN_BATTERY RESUME_STOP_BATTERY
		load_config
		[ -n "$2" ] && ENABLED="$2"
		[ -n "$3" ] && POLL_INTERVAL="$3"
		[ -n "$4" ] && MIN_BATTERY="$4"
		[ -n "$5" ] && RESUME_STOP_BATTERY="$5"
		save_config
		load_config
		save_config
		apply_once
		log_msg "Cập nhật cấu hình: ENABLED=$ENABLED, POLL=${POLL_INTERVAL}s, MIN=${MIN_BATTERY}%, RESUME=${RESUME_STOP_BATTERY}%."
		print_status_json
		;;
	status|status-json)
		print_status_json
		;;
	status-text)
		print_status_text
		;;
	logs)
		if [ -f "$LOG_FILE" ]; then
			tail -n 60 "$LOG_FILE"
		else
			echo "Chưa có nhật ký hoạt động."
		fi
		;;
	clear-logs)
		: > "$LOG_FILE"
		echo '{"ok":true}'
		;;
	*)
		echo "Usage: $0 {apply|restore|toggle|set-config|status|status-text|logs|clear-logs}"
		exit 1
		;;
esac
