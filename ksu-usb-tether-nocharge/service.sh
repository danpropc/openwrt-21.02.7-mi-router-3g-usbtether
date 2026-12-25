#!/system/bin/sh
MODDIR="${0%/*}"

# Chờ Android khởi động xong hoàn toàn
while [ "$(getprop sys.boot_completed)" != "1" ]; do
	sleep 2
done
sleep 5

# Khởi chạy daemon nền
sh "$MODDIR/bin/daemon.sh" >/dev/null 2>&1 &
