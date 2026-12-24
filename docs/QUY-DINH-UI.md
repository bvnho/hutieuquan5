# Quy định UI Hủ tiếu Quận 5

Áp dụng cho giao diện web Odoo 19 của Hủ Tiếu, từ Website, đăng nhập và tài khoản đến quản trị tổng và chi nhánh. Mục tiêu là giúp người dùng nhận ra ngay thao tác chính, vị trí đang làm việc và trạng thái của dữ liệu.

## 1. Bảng màu và cơ sở thiết kế

Nguồn màu dùng chung là [`palette.scss`](../addons/hutieu_shop/static/src/interface/palette.scss). Giá trị dưới đây là của giao diện sáng. Ở giao diện tối, các biến màu chữ, nền, viền và liên kết dùng giá trị thích ứng trong cùng tệp.

| Vai trò | Biến CSS | Màu sáng | Dùng cho |
| --- | --- | --- | --- |
| Navy | `--ht-navy` | `#0B2345` | Nền thanh bên, nút đóng mở thanh bên |
| Xanh chính | `--ht-primary` | `#1253CC` | Thao tác chính như Đăng nhập, Liên hệ, Mới, Lưu và mục chính đang chọn |
| Xanh khi rê chuột | `--ht-primary-hover` | `#0D43AA` | Nút chính khi rê chuột |
| Xanh khi nhấn | `--ht-primary-active` | `#0B3C9C` | Nút chính khi nhấn |
| Chữ trên nút chính | `--ht-on-primary` | `#FFFFFF` | Chữ và biểu tượng trên nền xanh chính |
| Nền xanh nhạt | `--ht-hover` | `#EAF2FF` | Nút Ứng dụng, thao tác phụ hoặc mục đang rê chuột |
| Chữ và liên kết | `--ht-text`, `--ht-blue` | `#122746`, `#1253CC` | Chữ chính, liên kết, viền lấy nét |
| Chữ phụ | `--ht-muted` | `#506480` | Mô tả, ghi chú, gợi ý trong ô nhập |
| Nền | `--ht-header`, `--ht-canvas` | `#FFFFFF`, `#F4F7FB` | Thanh trên và nội dung, nền vùng làm việc |
| Viền | `--ht-border`, `--ht-control-border` | `#DFE6EF`, `#7285A1` | Đường phân cách, đường viền dùng để nhận diện ô nhập |
| Chữ và lấy nét trên navy | `--ht-on-navy`, `--ht-focus-on-navy` | `#E0E9F7`, `#9CC8FF` | Menu bên và vị trí đang nhận thao tác bàn phím |

- Xanh lá, vàng và đỏ tiếp tục thể hiện thành công, cảnh báo và lỗi theo thành phần ngữ nghĩa của Odoo. Đi cùng màu là nhãn hoặc biểu tượng có tên, ví dụ **Đã vào sổ**, **Chờ duyệt**, **Thiếu thông tin**.
- Dùng kiểu chữ sans-serif theo cấu hình Odoo, bảo đảm hiển thị đủ dấu tiếng Việt. Với màn hình mới, dùng cỡ 12px cho chú thích, 14px cho chữ thường trên máy tính, 16px cho ô nhập trên điện thoại và 20–24px cho tiêu đề phân hệ. Giữ khoảng cách theo bội của 4px, thường dùng 8, 12, 16, 24 và 32px.
- Thương hiệu chính là **Hủ tiếu Quận 5** (công ty mẹ), các chi nhánh dùng chung. Dùng logo tô hủ tiếu (`hutieu_shop/static/img/hutieu_quan5.png`, bản chỉ có hình: `logo.png`) đúng tỷ lệ và màu gốc, trên nền sáng. Các biểu tượng ứng dụng và dấu hiệu trạng thái giữ vai trò riêng.

## 2. Thành phần và trạng thái

| Thành phần | Quy định |
| --- | --- |
| Nút chính | Nền xanh chính, chữ trắng. Dùng màu hover và active trong bảng. Mỗi nhóm thao tác ưu tiên một nút chính. |
| Nút phụ và Passkey | Nền sáng, viền rõ, chữ đậm vừa đủ. Dùng nền xanh nhạt khi rê chuột. Biểu tượng bổ sung cho nhãn có sẵn. |
| Liên kết | Dùng xanh liên kết trên nền sáng. Trong đoạn văn và vùng đăng nhập, dùng gạch chân khi rê chuột. Hiển thị viền lấy nét khi dùng bàn phím. |
| Ô nhập | Nhãn hiển thị bên ngoài ô, gợi ý hiển thị trong ô. Khi nhập, dùng viền xanh. Nếu lỗi, hiển thị thông báo từ Odoo cạnh ô hoặc biểu mẫu. |
| Thanh điều hướng | Nút đóng mở thẳng hàng với thanh bên. Nút chín ô mở bảng Ứng dụng. Trên máy tính, thanh bên mở rộng hiển thị nhãn, trạng thái thu gọn hiển thị biểu tượng có tên truy cập. Trên điện thoại, dùng menu trượt và giữ nút đóng trong tầm tay. |
| Bảng, thẻ và biểu mẫu | Dùng nền trung tính, viền nhẹ để phân nhóm. Màu được dùng để nhận biết mục đang chọn hoặc trạng thái. Số tiền và số lượng canh phải khi cùng cột. |
| Đang tải, bị vô hiệu hóa, trống và lỗi | Dùng trạng thái sẵn có của Odoo. Hiển thị báo tiến trình cho người dùng chờ, dùng lý do có sẵn khi thao tác bị khóa, và đưa hướng xử lý ngay trong thông báo lỗi hoặc màn hình trống khi có thể. |

## 3. Khả năng tiếp cận

- Chữ thường có độ tương phản tối thiểu **4,5:1**. Với chữ lớn theo định nghĩa WCAG, ngưỡng tối thiểu là **3:1**. [Hướng dẫn W3C về tương phản chữ](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html)
- Đường viền cần để nhận diện ô nhập, biểu tượng thao tác và dấu hiệu lấy nét có tương phản tối thiểu **3:1** với màu liền kề. Viền phân cách trang trí dùng biến viền thông thường. [Hướng dẫn W3C về tương phản của thành phần giao diện](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html)
- Nút và liên kết phải có dấu hiệu lấy nét rõ khi bấm Tab. Với thành phần mới, đặt viền lấy nét 2px, chừa khoảng cách 2px nếu đủ chỗ. Mục chỉ có biểu tượng cần tên dễ hiểu, ví dụ **Chuyển ứng dụng**. [Hướng dẫn W3C về lấy nét](https://www.w3.org/WAI/WCAG22/Understanding/focus-visible.html)

## 4. Nội dung giao diện

Ưu tiên cụm ngắn có động từ cho nút, ví dụ **Lưu**, **Đặt lại mật khẩu**, **Mở thanh bên**. Nhãn menu mô tả mục đích, ví dụ **Thực đơn**, **Kho**, **Ứng dụng**. Với trạng thái trống, ghi rõ chưa có nội dung gì, ví dụ **Chưa có cuộc trò chuyện nào**. Thông báo lỗi nên nêu chỗ cần sửa và hành động tiếp theo nếu xác định được.

## 5. Cách sửa và duyệt thay đổi

- Đổi màu thương hiệu ở `palette.scss` trước. Dùng lại biến màu hiện có khi thêm màn hình. Tránh chép mã màu vào từng mẫu QWeb hoặc dùng màu xanh thương hiệu cho thông báo lỗi.
- Quản trị lấy màu chính từ [`backend_primary.scss`](../addons/hutieu_shop/static/src/interface/backend_primary.scss) và phần bố cục từ [`backend.scss`](../addons/hutieu_shop/static/src/interface/backend.scss). Đăng nhập và cổng Website dùng [`frontend.scss`](../addons/hutieu_shop/static/src/interface/frontend.scss). Giao diện trang chủ và phần đầu, chân trang nằm trong [`home.scss`](../addons/hutieu_website_style/static/src/home.scss).
- Tùy chỉnh giao diện bằng bộ tài nguyên và kế thừa QWeb. Khi sửa thanh điều hướng, dùng danh sách menu, quyền và hành động Odoo đang trả về. [Tài liệu Odoo 19 về bộ tài nguyên giao diện](https://www.odoo.com/documentation/19.0/developer/reference/backend/assets.html)

### Kiểm tra trước khi gộp mã

- [ ] So màu nút Đăng nhập, Liên hệ, Lưu và Mới với bảng màu ở trạng thái thường, rê chuột, lấy nét và nhấn.
- [ ] Bấm Tab từ ô Email đến ô Mật khẩu, nút hiện mật khẩu và nút Đăng nhập. Mở trang Đặt lại mật khẩu, Đăng ký và vùng Passkey nếu đã bật.
- [ ] Mở bảng Ứng dụng, đóng mở thanh bên và chọn menu con ở cửa sổ 390px, 768px và 1440px. Xác nhận phần nhìn không tràn ngang.
- [ ] Mở Thực đơn và thử tìm kiếm. So quyền nhìn thấy menu giữa Thu ngân và Quản lý.
- [ ] Xem lại màu cảnh báo, lỗi và thành công, cùng viền lấy nét trên nền sáng và navy. Nếu có chế độ tối, kiểm tra thêm nền, chữ và liên kết ở chế độ đó.
