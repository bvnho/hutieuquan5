# Hủ tiếu Quận 5: quản lý quán hủ tiếu trên Odoo 19 Community

Bộ module Odoo 19 Community và app Flutter (Android, iOS) để quản lý một quán hoặc chuỗi quán hủ tiếu: bán hàng tại quầy, định lượng món và tồn kho nguyên liệu, nồi nước lèo, nhân viên và chấm công, kế toán và lương theo Việt Nam.

## Tính năng

| Module | Chức năng |
|---|---|
| `hutieu_shop` | Thực đơn (món, topping, đồ uống) bán qua POS nhà hàng. Định lượng từng món dạng kit, bán là trừ kho nguyên liệu. Nồi nước lèo: nhập kho thành phẩm, chi phí/lít, hao hụt. Giá vốn định mức, báo cáo doanh số theo ngày, chi nhánh, món, nhân viên. Vai trò Thu ngân / Bếp / Quản lý, đăng nhập POS bằng PIN, chấm công |
| `hutieu_accounting_vn` | Kế toán đầy đủ (dựa trên Odoo Mates). Mẫu B01-DN, B02-DN theo hệ thống tài khoản Việt Nam |
| `hutieu_payroll_vn` | Lương tháng theo luật Việt Nam (dựa trên OCA payroll): BHXH, BHYT, BHTN, thuế TNCN lũy tiến, giảm trừ gia cảnh. Tham số sửa được. Hạch toán 6411 / 3341 / 3383x / 33351 |
| `hutieu_operations` | Phiếu hỗ trợ, phân ca, đặt bàn trên web và điện thoại |
| `hutieu_shift_payroll` | Chấm công theo ca và lương theo ca |
| `hutieu_workspace` | Công việc nội bộ, chất lượng, sản xuất, dịch vụ, thuê bao và cho thuê |
| `hutieu_mobile` | API cho app mobile dựng màn hình native từ menu/view của Odoo, POS di động (bàn, topping, ghi chú, đóng ca) |
| `mobile/` | App Flutter cho nhân viên: bán hàng tại quầy, nồi nước lèo, thực đơn, doanh số, chấm công, công việc |

## Yêu cầu

- Windows 10/11 (hoặc macOS, Linux) có **Docker Desktop**, **Git**, **Python 3.12**
- RAM từ 8 GB, còn trống khoảng 10 GB ổ cứng
- App mobile cần thêm **Flutter 3.44+**, Android SDK (Android) hoặc Xcode (iOS), JDK 21

## Chạy nhanh trên máy

Mở PowerShell trong thư mục dự án:

```powershell
python scripts\tao_env.py
powershell -ExecutionPolicy Bypass -File scripts\tai_ma_nguon.ps1
powershell -ExecutionPolicy Bypass -File scripts\init_db.ps1
```

| Lệnh | Việc làm |
|---|---|
| `tao_env.py` | Tạo file `.env` chứa mật khẩu ngẫu nhiên cho máy này. File này không đưa lên git |
| `tai_ma_nguon.ps1` | Tải mã nguồn Odoo 19 Community, Odoo Mates và OCA payroll đúng phiên bản đã thử |
| `init_db.ps1` | Tạo database `hutieu` (tiếng Việt, VND, hệ thống tài khoản VN), cài module, tạo dữ liệu mẫu. **Xóa database `hutieu` cũ nếu có** |

Lần đầu mất khoảng 10–15 phút. Sau đó mở **http://localhost:8071**.

| Tài khoản | Mật khẩu (trong `.env`) | Vai trò |
|---|---|---|
| `admin` | `ODOO_ADMIN_PASSWORD` | Quản trị |
| `quanly` | `ODOO_STAFF_PASSWORD` | Quản lý quán |
| `bep` | `ODOO_STAFF_PASSWORD` | Bếp |

Mã PIN mẫu cho máy POS và máy chấm công nằm trong `scripts/setup_staff.py`. Số điện thoại in trên hóa đơn đặt bằng dòng `SHOP_PHONE=...` trong `.env`.

Hằng ngày:

```powershell
docker compose up -d      # bật
docker compose stop       # tắt
```

## Phát triển

- Lõi Odoo nằm ở `odoo/`, tải bằng script và **không sửa**. Code của dự án nằm ở `addons/`, tùy biến bằng cách kế thừa.
- Sau khi sửa model, view hoặc data, nâng cấp module rồi khởi động lại:
  ```powershell
  docker compose run --rm odoo odoo -d hutieu -u hutieu_shop --stop-after-init
  docker compose restart odoo
  ```
- **Debug bằng VS Code**: mở thư mục dự án, đặt breakpoint, bấm F5 rồi chọn "Odoo: gắn debugger (Docker)". Cổng debugpy là 5678.
- Tạo module mới: `docker compose run --rm odoo odoo scaffold ten_module /mnt/extra-addons`

## App mobile

Android, dùng máy ảo từ Android SDK, không cần Android Studio:

```powershell
powershell -ExecutionPolicy Bypass -File mobile\chay_may_ao.ps1 -CaiLai
```

iOS, chạy trên Mac:

```bash
cd mobile && flutter pub get && open -a Simulator && flutter run
```

Ô "Máy chủ Odoo" trong app điền như sau:

| Máy chạy app | Địa chỉ |
|---|---|
| Máy ảo Android | `http://10.0.2.2:<cổng>` |
| iOS Simulator | `http://localhost:<cổng>` |

Với bản chạy bằng Docker trên máy, cổng là **8071**. Bản debug chỉ cho dùng `http` với các địa chỉ cục bộ này, máy chủ khác phải dùng HTTPS. Xem thêm `mobile/README.md`.

## Triển khai lên Kubernetes (tùy chọn)

Thư mục `k8s/` có manifest cho PostgreSQL, Odoo, Job khởi tạo và script triển khai. Module được đóng gói vào ConfigMap nên không cần registry riêng.

```powershell
powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1 -Kubeconfig <đường dẫn kubeconfig> [-Upgrade]
powershell -ExecutionPolicy Bypass -File k8s\ket_noi_cum.ps1 -Kubeconfig <đường dẫn kubeconfig>
```

- Namespace lấy theo context trong file kubeconfig.
- `ket_noi_cum.ps1` mở `localhost:8069` tới Odoo trên cụm và tự nối lại khi đứt.

## Cấu trúc thư mục

```
addons/        module của dự án
mobile/        app Flutter
docker/        image dev (Odoo chạy từ ./odoo, có debugpy)
k8s/           triển khai Kubernetes
scripts/       khởi tạo database, dữ liệu mẫu, script kiểm thử
odoo/          lõi Odoo 19 Community (tải bằng scripts/tai_ma_nguon.ps1, không có trong git)
third_party/   Odoo Mates, OCA payroll (tải bằng script, không có trong git)
```

## Lưu ý

- **Tham số lương** (lương cơ sở, lương tối thiểu vùng, giảm trừ gia cảnh, biểu thuế TNCN) là số mặc định để chạy thử. Cần đối chiếu văn bản hiện hành và sửa ở Lương → Tham số lương VN trước khi dùng thật.
- Thực đơn, giá, định lượng và nhân viên trong dữ liệu mẫu đều là số ước lượng.
- Giá vốn trên báo cáo B02-DN bằng 0 vì kho đang định giá thủ công. Giá vốn theo món xem ở báo cáo Doanh số.

## Giấy phép

Các module trong `addons/` phát hành theo **LGPL-3**. Các thành phần tải riêng có giấy phép riêng:
- Odoo Community: LGPL-3
- Odoo Mates (odoomates/odooapps): LGPL-3
- OCA payroll: LGPL-3
