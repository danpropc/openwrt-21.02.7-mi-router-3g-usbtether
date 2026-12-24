# OpenWrt 21.02.7 Custom Firmware — Xiaomi Mi Router 3G (Qyan USB Tethering Edition)

Firmware OpenWrt **21.02.7** (`ramips/mt7621`) build tự động qua GitHub Actions cho **Xiaomi Mi Router 3G (`xiaomi_mi-router-3g`)**, tối ưu sẵn cho **USB Tethering từ điện thoại Android (đặc biệt OPPO Find X6 Pro chạy ColorOS 15)**.

> [!WARNING]
> Firmware này dành cho **Xiaomi Mi Router 3G (bản v1 — 128MB NAND, 256MB RAM, có cổng USB 3.0)**.
> **Không nạp** cho Xiaomi Mi Router 3G v2 (không có cổng USB, khác bố cục flash).

## Thông tin mặc định sau khi nạp firmware

| Mục | Giá trị mặc định |
| --- | --- |
| **Tên Wi-Fi (2.4GHz & 5GHz)** | **`Qyan`** (tự bật sẵn ngay sau khi flash, mã vùng `VN`) |
| **Mật khẩu Wi-Fi (WPA2-PSK)** | **`qyan1234`** |
| **Trang quản trị (LuCI)** | **`http://192.168.30.1`** *(tránh trùng IP `192.168.1.1` của router nhà mạng)* |
| **Tài khoản đăng nhập** | `root` (mật khẩu bỏ trống lần đầu) |
| **Giao diện mặc định** | **Argon Theme (`v2.2.9.4`)** + *Argon Config* (kèm Material & OpenWrt-2020) |
| **Tự động chuyển mạng** | **Multi-WAN Failover (`mwan3`)**: ưu tiên **WAN** → tự chuyển sang **USB** sau ~4–6s khi mất mạng |
| **Giới hạn tốc độ mạng** | **QoS over Nftables (`luci-app-nft-qos`)** bật sẵn cho toàn bộ thiết bị trong `192.168.30.0/24` |

## Các gói & tính năng tích hợp sẵn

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
Android 13–15 / ColorOS 15 ưu tiên **CDC-NCM** (nhanh hơn, ít tốn CPU hơn) hoặc **RNDIS**:
- `kmod-usb-core`, `kmod-usb2`, `kmod-usb3` (hỗ trợ đầy đủ cổng USB 3.0 trên Mi Router 3G)
- `kmod-usb-net`, `kmod-usb-net-rndis`, `kmod-usb-net-cdc-ncm`, `kmod-usb-net-cdc-ether`, `kmod-usb-net-cdc-subset`, `kmod-usb-net-huawei-cdc-ncm`
- `usbutils` (`lsusb`)

### 3. Tự động chuyển mạng (WAN ưu tiên + USB dự phòng mượt nhất), Giao diện & QoS
- **Tự động chuyển mạng siêu nhanh ít gián đoạn (`mwan3` + `luci-app-mwan3`)**:
  - **Có cả WAN + USB**: luôn ưu tiên chạy qua **cổng WAN** (metric 1).
  - **Rớt mạng WAN (rút dây hoặc mất mạng nhà mạng)**: kiểm tra ping chủ động mỗi 3s (`1.1.1.1`, `8.8.8.8`, `1.0.0.1`), phát hiện đứt sau 2 nhịp (~4–6 giây), lập tức xóa các phiên NAT chết của WAN và chuyển mượt sang **USB Tethering**.
  - **WAN hồi lại**: tự ưu tiên lại WAN cho các kết nối mới mà **không cắt đột ngột** các phiên đang chạy dở trên USB.
  - **Chỉ cắm mỗi WAN hoặc mỗi USB**: tự nhận và cấp mạng bình thường; khi rút cáp USB, hotplug tự ngắt `usbwan` trong `<1` giây để trả về WAN ngay.
  - Theo dõi trực tiếp hoặc đổi chế độ (*WAN ưu tiên*, *USB ưu tiên*, *Cân bằng tải*) tại **Network → MultiWAN Manager** và **Status → MultiWAN Manager**.
- **Giao diện Argon Theme hiện đại** (`luci-theme-argon-master` + `luci-app-argon-config`): hiệu ứng kính mờ, hỗ trợ Dark/Light mode, đổi màu chủ đạo và hình nền ngay trong *System → Argon Config*; kèm thêm `luci-theme-material`, `luci-theme-openwrt-2020` và gói **Tiếng Việt** (`luci-i18n-base-vi`, `luci-i18n-firewall-vi`, `luci-i18n-opkg-vi`, `luci-i18n-nft-qos-vi`, `luci-i18n-mwan3-vi`).
- **Giới hạn tốc độ mạng cho tất cả các thiết bị kết nối** (`luci-app-nft-qos` / `nft-qos`):
  - Bật sẵn chế độ **Dynamic QoS** tự động chia đều và giới hạn băng thông cho **toàn bộ thiết bị kết nối** trong mạng `192.168.30.0/24` (mặc định tổng 100 Mbps tải xuống / 50 Mbps tải lên).
  - Vào **Services → QoS over Nftables** trên `http://192.168.30.1` để:
    - Chỉnh lại tổng băng thông chia sẻ cho tất cả thiết bị (chế độ *Dynamic*), **hoặc**
    - Chuyển sang chế độ *Static* để đặt tốc độ tối đa riêng cho từng thiết bị theo **IP** hoặc **địa chỉ MAC**.
- **Truy cập LuCI / SSH trực tiếp từ điện thoại qua cáp USB**: Vùng tường lửa `usbwan` riêng cho phép điện thoại cắm USB truy cập IPv4 cổng `80`/`443`/`22` tới router (trong khi cổng Ethernet WAN vật lý và IPv6 public vẫn khóa chặt).
- **Tự động cắm là chạy + TTL=65**: Cấu hình sẵn `usbwan`/`usbwan6`, script hotplug `/etc/hotplug.d/net/99-usbtether` tự `ifup` khi cắm lại cáp, luật `TTL=65 / HL=65` trong `/etc/firewall.user`.
- **Tối ưu 4G/5G**: **TCP BBR + fq_codel**, **SQM QoS (Cake)**, **irqbalance**, **Watchcat**, **nlbwmon** (theo dõi lưu lượng từng thiết bị), công cụ kiểm tra nhanh `usbtether-status`.

## Hướng dẫn nạp firmware

1. Tải file từ mục **Releases**:
   - Nạp qua **LuCI (OpenWrt đang chạy)**: dùng `openwrt-21.02.7-usbtether-ramips-mt7621-xiaomi_mi-router-3g-squashfs-sysupgrade.bin` (bỏ tích **Keep settings** để áp dụng sạch IP `192.168.30.1`, Wi-Fi `Qyan` và giao diện Argon).
   - Nạp qua **Breed Web Recovery**: dùng cặp 2 file `...squashfs-kernel1.bin` + `...squashfs-rootfs0.bin` (với biến môi trường `xiaomi.r3g.bootfw = 2`).
2. Chờ router khởi động lại (~2 phút).
3. Kết nối vào Wi-Fi **`Qyan`** (mật khẩu **`qyan1234`**) và mở trình duyệt vào **`http://192.168.30.1`**.

## Hướng dẫn sử dụng với OPPO Find X6 Pro (ColorOS 15)

1. Dùng cáp USB-A sang USB-C tốt cắm điện thoại vào cổng USB 3.0 phía sau Xiaomi Mi Router 3G.
2. Trên OPPO Find X6 Pro bật **Cài đặt → Kết nối & chia sẻ → Chia sẻ kết nối qua USB (USB tethering)** *(hoặc chọn mặc định trong Tùy chọn nhà phát triển → Cấu hình USB mặc định → Chia sẻ kết nối qua USB)*.
3. Chờ 3–5 giây là toàn bộ Wi-Fi `Qyan` và LAN có mạng. Chạy `usbtether-status` qua SSH nếu muốn xem chi tiết driver và TTL.
