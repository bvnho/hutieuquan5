# Hủ tiếu Quận 5: quản lý quán hủ tiếu trên Odoo 19 Community

Bộ module Odoo 19 Community và app Flutter (Android, iOS) để quản lý một quán hoặc chuỗi quán hủ tiếu: bán hàng tại quầy,
định lượng món và tồn kho nguyên liệu, nồi nước lèo, nhân viên và chấm công, kế toán và lương theo Việt Nam,
Helpdesk, Kế hoạch ca, Lịch hẹn. Web dùng giao diện riêng của quán trên Odoo; app điện thoại có **mọi module của web bằng màn hình native**
(không nhúng web).

## Tính năng

| Module | Chức năng |
|---|---|
| `hutieu_shop` | Thực đơn (món, topping, đồ uống) bán qua POS nhà hàng. Định lượng từng món dạng kit, bán là trừ kho nguyên liệu. Nồi nước lèo: nhập kho thành phẩm, chi phí/lít, hao hụt. Báo cáo doanh số theo ngày, chi nhánh, món, nhân viên. Vai trò Thu ngân / Bếp / Quản lý, PIN cho máy POS và chấm công |
| `hutieu_accounting_vn` | Kế toán đầy đủ (dựa trên Odoo Mates). Mẫu B01-DN, B02-DN theo hệ thống tài khoản Việt Nam, mẫu in A4 |
| `hutieu_payroll_vn` | Lương tháng theo luật Việt Nam (dựa trên OCA payroll): BHXH, BHYT, BHTN, thuế TNCN lũy tiến, giảm trừ gia cảnh. Hạch toán 6411 / 3341 / 3383x / 33351 |
| `hutieu_operations` | Ba app riêng như Odoo: **Helpdesk** (đội hỗ trợ, giai đoạn, SLA, thẻ, loại phiếu, khách hàng, kanban theo giai đoạn, báo cáo), **Kế hoạch** (lịch ca, vai trò, mẫu ca, công bố ca, phân tích giờ), **Lịch hẹn** (loại lịch hẹn, đặt bàn, báo cáo) |
| `hutieu_shift_payroll` | Chấm công theo ca và lương theo ca |
| `hutieu_workspace` | Không gian nội bộ: tài liệu, kiến thức, đánh giá, chất lượng, sản xuất, dịch vụ, thuê bao, cho thuê |
| `hutieu_mobile` | API cho app: dựng màn hình native từ menu/view của Odoo, chuyển các màn hình web viết bằng JS (Thảo luận, dashboard, báo cáo động, đối soát, mã vạch…) sang bản app, POS di động |
| `mobile/` | App Flutter (Android + iOS chung một code) |

### App điện thoại

- Thanh dưới 4 tab: **Hôm nay** (thẻ việc theo vai trò, vào/ra ca) · **Bán hàng** (thu ngân, quản lý) hoặc **Bếp** (bếp) · **Ứng dụng** · **Tôi**.
- **Ứng dụng**: mọi app đúng quyền tài khoản. Vào một app thì thanh dưới đổi thành menu của app đó, giống thanh menu trên web.
- Danh sách có tìm kiếm, bộ lọc của Odoo (cùng nhóm ghép HOẶC như web), hàng nút giai đoạn thay cho cột kanban.
  Biểu mẫu có thanh trạng thái bấm được, nút nghiệp vụ, trang, dòng con, sao ưu tiên; sửa, lưu, tạo, xóa.
- Báo cáo biểu đồ/pivot, Báo cáo tổng quan, báo cáo kế toán động, đối soát ngân hàng, xem PDF mẫu in, ký PDF,
  quét mã vạch bằng camera (kho, vé sự kiện), máy chấm công, Thảo luận (chat, gọi thoại/video).
- **POS**: bàn hoặc mang về, số khách, topping theo từng tô, ghi chú cho bếp, nhiều phương thức thanh toán,
  tiền khách đưa và tiền thối, hóa đơn, đơn hôm nay, mở và đóng ca. Mất mạng giữa chừng thì gửi lại không tạo trùng.
- Màn hình danh sách và biểu mẫu sửa trên Odoo thì app tự đổi theo, không cần build lại app.

## Yêu cầu

- Windows 10/11 (hoặc macOS, Linux) có **Docker Desktop**, **Git**, **Python 3.12**
- RAM từ 8 GB, còn trống khoảng 10 GB ổ cứng
- App mobile cần thêm **Flutter 3.44+**: Android SDK và JDK 21 (Android), máy Mac có Xcode (iOS)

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
| `thungan` | `ODOO_STAFF_PASSWORD` | Thu ngân |
| `bep` | `ODOO_STAFF_PASSWORD` | Bếp |

Mã PIN mẫu nằm trong `scripts/setup_staff.py` (chỉ đặt lần đầu; PIN đã đổi được giữ khi chạy lại).
Số điện thoại in trên hóa đơn đặt bằng dòng `SHOP_PHONE=...` trong `.env`.

Hằng ngày:

```powershell
docker compose up -d      # bật
docker compose stop       # tắt
```

Lõi Odoo (`odoo/`) được đóng sẵn vào image để chạy nhanh trên Windows. Mỗi khi đổi phiên bản lõi, build lại:

```powershell
docker compose up -d --build odoo
```

## Phát triển

- Lõi Odoo nằm ở `odoo/`, tải bằng script và **không sửa**. Code của dự án nằm ở `addons/`, tùy biến bằng cách kế thừa.
- Thanh điều hướng web và màu giao diện quản trị nằm trong `hutieu_shop/static/src/interface/`. Danh sách ứng dụng và menu chi nhánh lấy trực tiếp từ Odoo theo quyền tài khoản.
- Xem [Quy định UI Hủ tiếu Quận 5](docs/QUY-DINH-UI.md) khi đổi bảng màu hoặc thêm màn hình.
- Giao diện trang chủ nằm trong `hutieu_website_style`. Mô-đun này tự cài khi đã có Website và Hủ Tiếu. Nền giới thiệu hiển thị trên trang chủ mặc định còn trống. Các khối nội dung đã biên tập vẫn hiển thị theo cấu hình của Website.
- Để cập nhật cả hai phần trên database đã cài Website, nâng cấp `hutieu_shop` cùng `hutieu_website_style`. Nếu lần đầu áp dụng giao diện trang chủ, cài `hutieu_website_style` từ danh sách mô-đun.
- Sau khi sửa model, view hoặc data, nâng cấp module rồi khởi động lại:
  ```powershell
  docker compose run --rm odoo odoo -d hutieu -u hutieu_shop --stop-after-init
  docker compose restart odoo
  ```
- **Debug bằng VS Code**: mở thư mục dự án, đặt breakpoint, bấm F5 rồi chọn "Odoo: gắn debugger (Docker)". Cổng debugpy là 5678.
- Tạo module mới: `docker compose run --rm odoo odoo scaffold ten_module /mnt/extra-addons`
- **Kiểm tra app còn thiếu màn hình nào** (chạy sau khi cài thêm module, kết quả phải là `CON_THIEU: 0`):
  ```powershell
  docker compose exec -T odoo bash -c 'odoo shell -d hutieu --no-http --db_host db --db_user odoo --db_password $PASSWORD < /mnt/scripts/kiem_tra_man_hinh_mobile.py'
  ```

## App mobile

Android, dùng máy ảo từ Android SDK, không cần Android Studio:

```powershell
powershell -ExecutionPolicy Bypass -File mobile\chay_may_ao.ps1 -CaiLai
```

iOS chỉ build được trên máy Mac có Xcode. Các bước chi tiết (máy ảo iPhone, iPhone thật, lỗi thường gặp) ở
[`mobile/HUONG_DAN_BUILD_IOS.md`](mobile/HUONG_DAN_BUILD_IOS.md).

Ô "Máy chủ Odoo" trong app:

| Máy chạy app | Địa chỉ |
|---|---|
| Máy ảo Android | `http://10.0.2.2:<cổng>` (máy ảo hiểu `localhost` là chính nó, không phải máy tính) |
| Máy ảo iPhone | `http://localhost:<cổng>` |
| Điện thoại thật, bản chạy thử | Địa chỉ máy tính trong cùng Wi-Fi: `http://ten-may.local:<cổng>` hoặc `http://192.168.x.x:<cổng>` |
| Bản phát hành (APK, TestFlight) | Chỉ nhận **HTTPS**. Điền sẵn khi build: `--dart-define=ODOO_URL=https://...` |

Cổng: **8071** với Odoo chạy bằng Docker trên máy, **8069** khi nối lên cụm bằng `k8s\ket_noi_cum.ps1`.

Trước khi đưa code app lên: `flutter analyze` phải sạch và `flutter test` phải qua. Bộ test có kiểm tra tự động
không ai thêm lại WebView. Android và iOS luôn sửa cùng lúc: thêm quyền hay thư viện thì khai báo ở cả
`android/app/src/main/AndroidManifest.xml` lẫn `ios/Runner/Info.plist`.

## Làm việc nhóm

1. Mỗi sáng lấy code mới: `git checkout main` rồi `git pull`.
2. Làm việc trên nhánh riêng: `git checkout -b ten-viec`. Xong phần nhỏ thì `dart format lib test`,
   `flutter analyze`, `flutter test`, rồi `git push` và mở **Pull Request**. Người kia xem rồi merge vào `main`.
3. Chia khu vực để ít sửa trùng file, ví dụ một người làm POS và màn hình chính (`mobile/lib/app/`),
   người kia làm bộ dựng chung (`mobile/lib/generic/`). Màu và cỡ chữ dùng chung ở `mobile/lib/style.dart`.
4. Không đưa lên git: `.env`, kubeconfig, bản sao lưu, file tài khoản. Gửi riêng cho người trong nhóm.

## Triển khai lên Kubernetes

Thư mục `k8s/` có manifest cho PostgreSQL, Odoo, Job khởi tạo và script triển khai. Module được đóng gói vào
ConfigMap nên không cần registry riêng. Cụm thường nằm trong mạng nội bộ: bật VPN trước khi chạy.

### Tự deploy sau khi sửa module

```powershell
git pull
powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1 -Kubeconfig <đường dẫn kubeconfig> -Upgrade
```

- Lệnh đóng gói `addons/`, đưa lên cụm, nâng cấp module rồi khởi động lại Odoo (khoảng 5 phút). Thấy "Xong." là thành công.
- Mở web và bấm **Ctrl + F5** để trình duyệt tải lại giao diện mới.
- Chỉ một người deploy, và chỉ deploy code đã merge vào `main`.
- Thêm module mới: khai báo tên module trong `k8s/pack_addons.py` (danh sách `OWN`) và trong dòng `-i ... -u ...` của `k8s/deploy.ps1`.
- Thay đổi lớn (cấu trúc dữ liệu): sao lưu database và filestore trên cụm trước.
- Deploy hỏng: `git checkout <commit cũ>`, deploy lại, rồi `git checkout main`.
- Code app Flutter không lên cụm theo cách này: phải build và phát hành lại app.

### Nối vào cụm từ máy mình

```powershell
powershell -ExecutionPolicy Bypass -File k8s\ket_noi_cum.ps1 -Kubeconfig <đường dẫn kubeconfig>
```

Mở `localhost:8069` tới Odoo trên cụm và tự nối lại khi đứt.

### Mở link HTTPS công khai (cho người thử không có VPN, bản TestFlight)

```powershell
powershell -ExecutionPolicy Bypass -File k8s\mo_link_https.ps1 -Kubeconfig <file> -Namespace <namespace> -Domain <tên miền>
```

Tạo Ingress (class `nginx`) và xin chứng chỉ Let's Encrypt qua cert-manager. Tên miền phải trỏ vào ingress của cụm
(hỏi người quản trị cụm). Trước khi mở link: sao lưu, tắt tự đăng ký tài khoản (cả công tắc đăng ký của app Trang web),
`list_db = False` (đã đặt sẵn cho cụm), đổi mã PIN mẫu, dùng tài khoản demo theo vai trò.

### Gọi thoại/video trong Thảo luận

Máy chủ chuyển tiếp cuộc gọi (TURN, `k8s/discuss-turn.yaml`) chạy dạng ClusterIP, chỉ cần một cổng TCP.
Khi hạ tầng đã trỏ một cổng TCP công khai vào service đó, khai báo cho Odoo:

```powershell
python k8s/deploy_discuss_turn.py --kubeconfig <file> --namespace <namespace> --public-host <tên miền> --public-port <cổng>
```

Chưa có cổng công khai thì chat vẫn dùng được; gọi điện chỉ chạy khi hai máy cùng mạng Wi-Fi.

## Cấu trúc thư mục

```
addons/        module của dự án
mobile/        app Flutter (Android + iOS)
docker/        image dev (Odoo chạy từ ./odoo, có debugpy)
k8s/           triển khai Kubernetes, Ingress HTTPS, máy chủ chuyển tiếp cuộc gọi
scripts/       khởi tạo database, dữ liệu mẫu, kiểm tra đủ màn hình app, script kiểm thử
odoo/          lõi Odoo 19 Community (tải bằng scripts/tai_ma_nguon.ps1, không có trong git)
third_party/   Odoo Mates, OCA payroll (tải bằng script, không có trong git)
```

## Lưu ý

- **Tham số lương** (lương cơ sở, lương tối thiểu vùng, giảm trừ gia cảnh, biểu thuế TNCN) là số mặc định để chạy thử.
  Cần đối chiếu văn bản hiện hành và sửa ở Lương → Tham số lương VN trước khi dùng thật.
- Thực đơn, giá, định lượng và nhân viên trong dữ liệu mẫu đều là số ước lượng.
- Giá vốn trên báo cáo B02-DN bằng 0 vì kho đang định giá thủ công. Giá vốn theo món xem ở báo cáo Doanh số.

## Giấy phép

Các module trong `addons/` phát hành theo **LGPL-3**. Các thành phần tải riêng có giấy phép riêng:
- Odoo Community: LGPL-3
- Odoo Mates (odoomates/odooapps): LGPL-3
- OCA payroll: LGPL-3
