# USB Tether No-Charge (KernelSU / APatch / Magisk Module)

Module giúp điện thoại Android (**tối ưu riêng cho OPPO Find X6 Pro / ColorOS 15 `oplus_chg`** và tương thích đa số máy Android khác) **tự động ngắt sạc khi bật chế độ Chia sẻ kết nối qua USB (USB Tethering)** — chỉ truyền mạng sang router/máy tính, không nạp điện gây nóng máy & chai pin.

## Cơ chế hoạt động an toàn
- **Không cắt dữ liệu USB**: Chỉ ghi vào nút ngắt sạc pin thuần túy (`/sys/class/oplus_chg/battery/mmi_charging_enable` trên OPPO/OnePlus ColorOS 15, tự động fallback sang `input_suspend` / `charging_enabled` / `charge_behaviour` trên máy khác) — hoàn toàn không đụng tới cổng USB hay đường truyền `ncm0`/`rndis0`.
- **Tự mở lại sạc ngay lập tức**: Vừa tắt USB Tethering hoặc rút cáp là tự khôi phục sạc nhanh bình thường (SuperVOOC/PD không bị ảnh hưởng).
- **Bảo vệ pin yếu (có thể chỉnh trong WebUI)**: Mặc định tự mở sạc tạm nếu pin tụt xuống **≤ 15%** để tránh sập nguồn, và tự ngắt sạc lại khi đạt **≥ 25%** (đặt `0%` nếu muốn tắt bảo vệ).
- **WebUI tích hợp sẵn trong KernelSU**: Bấm nút **Open / WebUI** ngay trên module trong KernelSU Manager để xem trạng thái trực tiếp (% pin, nhiệt độ, dòng mA, node sạc, trạng thái `ncm0`/`rndis0`) và bật/tắt 1 chạm.

## Cài đặt
1. Tải file `usb-tether-nocharge-v1.0.0-ksu.zip`.
2. Mở **KernelSU Manager** → **Modules** → **Install** → chọn file ZIP → **Reboot**.
3. Cắm cáp vào Xiaomi Mi Router 3G và bật **Chia sẻ kết nối qua USB** — sau 2–3 giây máy sẽ tự ngắt sạc và chỉ chia sẻ mạng.
4. *(Tùy chọn qua Termux)*: chạy `su -c tethernocharge status-text` hoặc `su -c tethernocharge toggle`.
