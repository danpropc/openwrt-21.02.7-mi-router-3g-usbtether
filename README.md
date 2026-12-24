# OpenWrt 21.02.7 Custom Firmware — Xiaomi Mi Router 3G (USB Tethering Android / ColorOS 15)

Firmware OpenWrt **21.02.7** (`ramips/mt7621`) build tự động qua GitHub Actions cho **Xiaomi Mi Router 3G (`xiaomi_mi-router-3g`)**, tối ưu sẵn cho **USB Tethering từ điện thoại Android (đặc biệt OPPO Find X6 Pro chạy ColorOS 15)**.

> [!WARNING]
> Firmware này dành cho **Xiaomi Mi Router 3G (bản v1 — 128MB NAND, 256MB RAM, có cổng USB 3.0)**.
> **Không nạp** cho Xiaomi Mi Router 3G v2 (không có cổng USB, khác bố cục flash).

## Các gói tích hợp sẵn

### 1. Đầy đủ 9 gói yêu cầu (USB RNDIS & iptables TTL/NAT/Offload)
- `kmod-usb-net-rndis`
- `iptables-mod-ipopt`
- `iptables`
- `kmod-ipt-core`
- `kmod-ipt-ipopt`
- `kmod-ipt-nat`
- `kmod-ipt-offload`
- `kmod-nf-ipt`
- `kmod-nf-nat`

### 2. Driver USB Tethering đầy đủ cho OPPO Find X6 Pro (ColorOS 15 / Android 15)
Android 13–15 / ColorOS 15 thường ưu tiên **CDC-NCM** (nhanh hơn, ít tốn CPU hơn) hoặc **RNDIS** tùy chế độ USB. Firmware tích hợp đầy đủ:
- `kmod-usb-core`, `kmod-usb2`, `kmod-usb3` (hỗ trợ đầy đủ cổng USB 3.0 trên Mi Router 3G)
- `kmod-usb-net`, `kmod-usb-net-rndis`, `kmod-usb-net-cdc-ncm`, `kmod-usb-net-cdc-ether`, `kmod-usb-net-cdc-subset`, `kmod-usb-net-huawei-cdc-ncm`
- `usbutils` (`lsusb`)

### 3. Tính năng & Giao diện quản trị tích hợp thêm
- **Tự bật sẵn Wi-Fi 2.4GHz & 5GHz ngay sau khi flash (không cần dây LAN/PC)**:
  - Tên Wi-Fi: **`MiRouter3G-5G`** (5GHz) và **`MiRouter3G-2.4G`** (2.4GHz), mã vùng `VN`.
  - Mật khẩu mặc định (WPA2-PSK): **`12345678`** *(nên đổi mật khẩu Wi-Fi và mật khẩu `root` sau khi đăng nhập `http://192.168.1.1`)*.
- **Truy cập LuCI / SSH trực tiếp từ điện thoại qua cáp USB**:
  - Vùng tường lửa `usbwan` riêng cho phép điện thoại cắm USB truy cập IPv4 cổng `80`/`443` (LuCI) và `22` (SSH) tới IP `usb0` của router — dự phòng ngay cả khi bạn tắt Wi-Fi, trong khi cổng Ethernet WAN và IPv6 public vẫn được tường lửa khóa chặt.
- **LuCI Web UI** (`luci`, `luci-ssl` HTTPS) + **Tiếng Việt** (`luci-i18n-base-vi`, `luci-i18n-firewall-vi`, `luci-i18n-opkg-vi`)
- **Tự động cắm là chạy (Plug & Play)**:
  - Cấu hình sẵn interface `usbwan` (IPv4 DHCP) & `usbwan6` (IPv6 DHCPv6).
  - Script hotplug `/etc/hotplug.d/net/99-usbtether` tự động phát hiện bất kỳ giao diện mạng USB nào (`usb0`, `usb1`, v.v.) và tự `ifup` lại mỗi khi rút/cắm cáp điện thoại.
- **Tự động chuẩn hóa TTL=65 / HL=65** trên giao diện USB tethering (`/etc/firewall.user`, dễ dàng chỉnh sửa/tắt trong *LuCI → Network → Firewall → Custom Rules*).
- **Tối ưu hiệu năng mạng di động 4G/5G**:
  - **TCP BBR + fq_codel** (`kmod-tcp-bbr`)
  - **SQM QoS / Cake** (`luci-app-sqm`, `sqm-scripts`) chống lag/bufferbloat khi chơi game hoặc tải nặng qua 4G/5G
  - **irqbalance** bật sẵn để cân bằng tải USB + Wi-Fi + NAT trên 2 nhân 4 luồng MT7621
  - **Watchcat** (`luci-app-watchcat`) tự khởi động lại kết nối nếu mạng bị treo
  - **nlbwmon** (`luci-app-nlbwmon`) theo dõi lưu lượng data theo từng thiết bị
  - Công cụ kiểm tra nhanh qua SSH: `usbtether-status`, `htop`, `nano`, `curl`, `ethtool`, `iperf3`, `tcpdump-mini`.

## Hướng dẫn nạp firmware (`sysupgrade`)

1. Tải file `openwrt-21.02.7-usbtether-ramips-mt7621-xiaomi_mi-router-3g-squashfs-sysupgrade.bin` ở mục **Releases**.
2. Kiểm tra mã SHA256 khớp với file `sha256sums.txt`.
3. Truy cập LuCI của router hiện tại (`http://192.168.1.1`) → **System → Backup / Flash Firmware → Flash new firmware image**.
4. Chọn file `...squashfs-sysupgrade.bin`.
   - **Khuyên dùng**: Bỏ tick **"Keep settings and retain the current configuration"** để áp dụng sạch cấu hình USB tethering (`usbwan`, hotplug, firewall TTL=65, tự bật Wi-Fi và múi giờ Việt Nam).
5. Chờ router khởi động lại (~2 phút), kết nối vào Wi-Fi **`MiRouter3G-5G`** hoặc **`MiRouter3G-2.4G`** (mật khẩu **`12345678`**) và truy cập `http://192.168.1.1` (đặt mật khẩu `root` và đổi mật khẩu Wi-Fi theo ý bạn).

## Hướng dẫn sử dụng với OPPO Find X6 Pro (ColorOS 15)

1. Dùng cáp USB-A sang USB-C tốt (có truyền dữ liệu, bọc chống nhiễu tốt) cắm điện thoại vào cổng USB 3.0 phía sau Xiaomi Mi Router 3G.
2. Trên OPPO Find X6 Pro:
   - Vào **Cài đặt → Kết nối & chia sẻ → Chia sẻ kết nối qua USB (USB tethering)** và bật lên.
   - *Mẹo tự động mỗi lần cắm cáp*: Bật **Tùy chọn nhà phát triển (Developer options)** → **Cấu hình USB mặc định (Default USB configuration)** → chọn **Chia sẻ kết nối qua USB (USB tethering)**.
3. Chờ 3–5 giây, router sẽ tự nhận `usb0`, lấy IP từ điện thoại và cấp mạng ngay cho toàn bộ LAN/Wi-Fi.
4. *(Tùy chọn)* SSH vào router chạy lệnh `usbtether-status` để kiểm tra thiết bị USB, driver (`rndis_host` hoặc `cdc_ncm`), IP `usb0` và luật TTL.

> [!TIP]
> Trên Xiaomi Mi Router 3G, cổng USB 3.0 nằm gần ăng-ten 2.4GHz. Hãy ưu tiên dùng **Wi-Fi 5GHz** và cáp USB có chống nhiễu tốt để đạt tốc độ cao và ổn định nhất.
