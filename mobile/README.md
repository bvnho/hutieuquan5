# Hủ tiếu Quận 5 trên Android và iOS

Ứng dụng Flutter cho nhân viên. Dùng tài khoản nội bộ của Odoo 19 đã cài hutieu_shop. Phiên chỉ lưu trong bộ nhớ. Báo cáo doanh số cần quyền quản lý. Giá theo VND và ngày mặc định theo giờ Việt Nam. Tìm kiếm lọc danh sách, số tổng vẫn tính trên toàn bộ dữ liệu của ngày.

## Bán hàng tại quầy

Sau khi cập nhật mã Python trong addons/hutieu_shop, chạy docker compose restart odoo vào lúc quầy rảnh để nạp API. Không chạy lại init_db.ps1 vì lệnh đó xóa dữ liệu. Không cần thay đổi cấu trúc dữ liệu.

1. Đăng nhập bằng tài khoản Odoo có quyền POS và hồ sơ nhân viên. Tài khoản chỉ có PIN máy tính tiền cần được liên kết với tài khoản nội bộ trước khi dùng trên app.
2. Mở tab **Bán hàng**. Nếu quầy chưa mở ca, vào mục **Ca**, nhập tiền đầu ca và bấm **Mở ca**. Cuối ngày cũng ở mục **Ca**: xem tổng kết, nhập tiền mặt đếm được rồi **Đóng ca**.
3. Chọn **Mang về** hoặc bàn và số khách. Bấm món hủ tiếu để chọn topping, số tô và ghi chú cho bếp; đồ uống bấm là thêm luôn. Bấm **Xem đơn & thanh toán** để kiểm tra. Giỏ trước khi thanh toán chỉ nằm trong bộ nhớ.
4. Với tiền mặt, nhập số tiền thực nhận để tính tiền trả khách. Với thẻ hoặc phương thức ngân hàng thủ công, phải kiểm tra giao dịch bên ngoài thành công rồi mới xác nhận. Ứng dụng không thu thập thông tin thẻ, không tự gửi yêu cầu trừ tiền tới ngân hàng.
5. Bấm **Thanh toán**. Odoo tạo đơn POS đã thanh toán kèm dòng tiền thừa nếu có, xuất kho theo quầy và định lượng kit, cập nhật báo cáo. Biên nhận hiển thị mã đơn và phiếu xuất. Nếu xuất kho lỗi, Odoo hoàn tác đơn và thanh toán nội bộ. Đối chiếu riêng tiền đã thu bên ngoài.
6. Khi mất kết nối, mở lại **Bán hàng** trên cùng thiết bị, máy chủ, database và tài khoản, nhấn **Đồng bộ lại**. Mã giao dịch được lưu trước khi gửi. Không thu tiền lần nữa hay tạo đơn mới trên máy khác khi chưa đối chiếu.

Hỗ trợ cấu hình của quán dùng VND, giá niêm yết nguyên đồng, không thuế, không bảng giá riêng, không làm tròn tiền mặt và xuất kho tức thời. Chỉ hiện sản phẩm thuộc danh mục quầy có theo dõi tồn hoặc có công thức kit, không quản lý lô. Món chưa đủ điều kiện cần cấu hình trên Odoo. Việc xuất kho tuân theo Odoo và có thể khiến tồn kho âm. Chưa hỗ trợ bán ngoại tuyến, ghi nợ hoặc thiết bị thanh toán tích hợp.

## Chạy thử

Khởi động Odoo bằng docker compose up -d trong thư mục hutieu (cổng 8071), hoặc nối lên cụm bằng k8s/ket_noi_cum.ps1 (cổng 8069). Từ mobile chạy flutter pub get rồi flutter run với máy ảo đang mở. Máy ảo Android dùng http://10.0.2.2:<cổng> (trong máy ảo, localhost là chính máy ảo). Máy ảo iPhone dùng http://localhost:<cổng>. Điện thoại thật ở bản chạy thử dùng địa chỉ máy tính trong cùng Wi-Fi (ten-may.local hoặc 192.168.x.x). Bản phát hành chỉ nhận HTTPS; điền sẵn địa chỉ khi build bằng --dart-define=ODOO_URL=https://... Build iOS xem HUONG_DAN_BUILD_IOS.md.

## Kiểm tra và đóng gói

Chạy flutter analyze và flutter test. Kiểm thử tích hợp chỉ chạy khi biến môi trường TEST_ODOO_PASSWORD chứa mật khẩu admin của database hutieu trên 127.0.0.1:8069. Không đưa mật khẩu vào mã nguồn.

Android dùng flutter build apk --debug. Trên macOS cài Xcode và Flutter, chạy flutter build ios --simulator. Để phát hành cần đặt định danh ứng dụng và cấu hình ký riêng cho từng nền tảng. Cấu hình Android hiện dùng khóa debug cho bản thử nghiệm.
Trên Windows, đặt JAVA_HOME trỏ đến JDK 21 trong phiên PowerShell trước khi build Android.


## Kiểm thử bán hàng

Chỉ dùng bản sao riêng có tên bắt đầu bằng hutieu_mobile_test_. Script scripts/check_mobile_pos.py chạy trong odoo shell của bản sao để kiểm tra định lượng, quyền thu ngân, tiền thừa và chống trùng rồi rollback. Test test/pos_rpc_test.dart ghi một đơn thật vào bản sao khi đặt TEST_POS_DISPOSABLE_DB bằng tên bản sao và TEST_ODOO_PASSWORD bằng mật khẩu admin. Máy chủ thử nghiệm phải nghe tại 127.0.0.1 cổng 18069 và chỉ phục vụ database đó.
## Công việc trên Odoo và điện thoại

Helpdesk, Kế hoạch và Lịch hẹn là **ba app riêng** như Odoo. Trên web chọn app trong danh sách ứng dụng; trên Android và iOS mở tab **Ứng dụng** rồi chọn app, thanh dưới đổi thành menu của app (vd. Helpdesk: Tổng quan · Phiếu · Báo cáo · Cấu hình). Đăng nhập cùng máy chủ và cùng cơ sở dữ liệu. Màn hình dùng chung trường dữ liệu và trạng thái từ module hutieu_operations.

- **Helpdesk** cho phép tạo phiếu theo đội hỗ trợ, chọn khách hàng, loại phiếu, thẻ, ưu tiên (sao), hạn xử lý, người phụ trách và ghi cách giải quyết. Phiếu đi qua các giai đoạn Mới → Đang xử lý → Đã giải quyết; hạn SLA tự tính theo ưu tiên. Trên app, hàng nút giai đoạn thay cho cột kanban. Nhân viên thấy phiếu tự tạo hoặc được giao. Quản lý xem tất cả trong công ty. Web có thêm bảng kéo thả theo trạng thái.
- **Kế hoạch** là lịch làm việc và phân ca. Quản lý chọn ngày, bấm Mới, đặt tên ca, chọn nhân viên, giờ bắt đầu và kết thúc rồi chọn Đã xếp ca và lưu. Chuyển giữa lịch ngày và tuần bằng nút trên thanh công cụ. Tìm theo tên nhân viên. Nhân viên chỉ đọc được ca của mình, kể cả ca dự kiến. Cần liên kết tài khoản nội bộ với hồ sơ nhân viên để xem lịch trên app. Hồ sơ chỉ có PIN vẫn được xếp ca.
- **Lịch hẹn** dành cho thu ngân và quản lý. Ghi tên khách, điện thoại, thời gian, số khách và chọn bàn POS hoặc nhân viên tiếp khách. Các lịch riêng không đặt bàn được kiểm tra trùng theo nhân viên. Đặt bàn kiểm tra số chỗ và trùng giờ theo bàn. Đây là lịch nội bộ của quán.

Giờ của màn hình tổng quan và app theo Việt Nam. Đặt múi giờ trong hồ sơ Odoo thành Asia/Ho_Chi_Minh để biểu mẫu và lịch chi tiết hiện cùng giờ. Tuần bắt đầu từ thứ Hai. Hai ca có thể liền nhau. Khi ca hoặc lịch hẹn bị hủy, thời gian được giải phóng và mục đó ẩn khỏi lịch.

Khi có mạng, hai phía đọc cùng bản ghi. Màn hình tổng quan cập nhật mỗi 15 giây khi đang hiển thị, hoặc nhấn Tải lại. Khi đang sửa, biểu mẫu giữ nguyên nội dung và kiểm tra phiên bản khi lưu. Nếu có xung đột, giữ lại ghi chú cần thiết, đóng biểu mẫu, tải lại rồi mở bản mới. Lịch không tự gửi email hay SMS.

### Cài trên máy chủ khác

Đặt các module trong addons và các phụ thuộc OCA vào đường dẫn addons. Trên cơ sở dữ liệu hiện có, cập nhật danh sách ứng dụng và cài hutieu_operations trong Odoo. Để tính lương theo ca, cập nhật hutieu_payroll_vn, hutieu_operations và cài hutieu_shift_payroll. Không chạy lại scripts/init_db.ps1 trên dữ liệu cần giữ vì script đó tạo lại database. Trên Kubernetes, gói addon đã có các module này. Xem lại bước thiết lập nhân viên mẫu của deploy.ps1 trước khi nâng cấp hệ thống đang dùng.

### Từ lịch làm việc đến phiếu lương

1. Trong app **Kế hoạch → Lịch ca**, quản lý mở ca và chọn **Cách tính lương**. Mặc định là **Lương tháng**. Nếu chọn **Theo giờ** hoặc **Cố định theo ca**, nhập đơn giá bằng đồng rồi lưu.
2. Nhân viên vào và ra ca trong **Chấm công**. Mục **Kế hoạch hôm nay** trong app hiển thị các ca đã xếp hoặc đã hoàn tất. Odoo đối chiếu các lần chấm công của đúng nhân viên, chỉ tính phần nằm trong giờ đã xếp và loại khoảng trùng. Ca qua đêm thuộc tháng bắt đầu ca theo giờ Việt Nam.
3. Quản lý đánh dấu ca hoàn tất sau khi kiểm tra giờ ra. Ca theo giờ tính theo thời gian thực làm trong ca, ca cố định trả đủ đơn giá khi có thời gian thực làm. Không tự cộng tiền ngoài giờ hay hệ số ca đêm. Ca đã hủy được bỏ qua.
4. Bấm **Bảng công tháng** ngay trên thẻ ca để xem tổng tiền trước phụ cấp và khấu trừ. Nhân viên chỉ xem được bảng công của mình. Để lập phiếu theo ca, nhân viên cần một hợp đồng hiệu lực trong kỳ và mọi ca chưa hủy trong tháng phải đã hoàn tất, có đơn giá và đủ chấm công. Không gộp lương tháng và lương ca cho cùng kỳ.
5. Người có quyền quản lý quán và quản lý lương bấm **Tính phiếu chờ duyệt**. Thao tác này tạo hoặc tính lại cùng một phiếu. Mở phiếu trên Odoo web để kiểm tra **Bảng công theo ca**, phụ cấp, khấu trừ và duyệt. Nếu giờ công hay đơn giá đổi, cần tính lại trước khi duyệt. Phiếu đã chốt giữ nguyên số liệu.

### Kiểm thử tích hợp

Chỉ chạy test/work_rpc_test.dart với bản sao tạm có tên bắt đầu bằng hutieu_ops_test_ tại 127.0.0.1 cổng 18069. Đặt TEST_OPS_DISPOSABLE_DB, TEST_ODOO_PASSWORD và TEST_STAFF_PASSWORD cho môi trường thử. Bài thử tạo dữ liệu, mô phỏng lưu từ giao diện Odoo, đọc và sửa từ app, kiểm tra phân quyền và từ chối lịch trùng. Bài test/odoo_test.dart trên máy chủ chính chỉ đọc dữ liệu nghiệp vụ.

Kiểm thử lương ca dùng bản sao riêng có tên bắt đầu bằng hutieu_shift_test_. Chạy scripts/check_shift_payroll.py qua Odoo shell trên bản sao để kiểm tra ca qua đêm, thiếu giờ ra, tính lại, chốt phiếu và lương tháng. Bài thử này hoàn tác giao dịch. Đặt TEST_SHIFT_DISPOSABLE_DB, TEST_ODOO_PASSWORD và TEST_STAFF_PASSWORD để chạy flutter test test/shift_rpc_test.dart với máy chủ thử nghiệm tại 127.0.0.1 cổng 18069. Bài thử Flutter ghi dữ liệu vào bản sao, mỗi lần chạy cần bản sao mới.

## Không gian nội bộ

Trên Odoo web, mở **Quán hủ tiếu → Không gian nội bộ**. Trên app, mở tab **Ứng dụng → Quán hủ tiếu → Không gian nội bộ**. Máy chủ cần cài `hutieu_workspace`. App dùng cùng cơ sở dữ liệu, trạng thái và phân quyền với web.

- **Tài liệu** cho phép quản lý tải một tệp tối đa 5 MB cho mỗi tài liệu. Nhân viên có thể tải tài liệu đã công bố.
- **Kiến thức** lưu bài viết theo chủ đề. Quản lý soạn, công bố và lưu trữ bài.
- **Đánh giá nhân viên** có điểm từ 1 đến 5, nhận xét và mục tiêu. Nhân viên xem đánh giá đã gửi cho mình và xác nhận đã đọc.
- **Giới thiệu ứng viên** dùng vị trí đã cấu hình trong ứng dụng Tuyển dụng. Quản lý duyệt chuyển thành hồ sơ ứng tuyển. Người có quyền Tuyển dụng cập nhật kết quả hồ sơ trước khi quản lý xác nhận kết quả trên phiếu giới thiệu.
- **Chất lượng** ghi loại kiểm tra, lô hoặc chứng từ tham chiếu, tiêu chí và kết quả. Khi không đạt, ghi sai lệch và biện pháp xử lý. Quản lý duyệt sau khi kiểm tra lại.

Flutter 1.4.0 dùng bộ chọn tệp hệ thống. Android yêu cầu Android 7 trở lên và dự án iOS đặt mức tối thiểu iOS 14.

### Sản xuất, dịch vụ và hợp đồng

Các màn hình dưới đây cũng nằm trong **Không gian nội bộ**. Cập nhật module `hutieu_workspace` lên 19.0.2.0.0 để Odoo web và ứng dụng cùng thấy danh sách mới.

Danh sách đang mở trên web và app tự tải dữ liệu lại mỗi 15 giây. Mở lại phiếu để lấy chi tiết mới nhất khi một thiết bị khác vừa chỉnh sửa.

| Mục | Quy trình |
|---|---|
| Chất lượng | Gắn phiếu với lệnh sản xuất khi kiểm tra nguyên liệu hoặc thành phẩm. Công đoạn trong Điều hành sản xuất chờ khi lệnh còn phiếu chưa kiểm hoặc sai lệch chưa xử lý. |
| PLM | Quản lý chọn định mức và một thành phần để thêm, đổi số lượng hoặc bỏ, rồi gửi duyệt. Khi áp dụng, Odoo tạo định mức mới và lưu trữ bản cũ. Lệnh sản xuất đã tạo giữ định mức đang tham chiếu. |
| Điều hành sản xuất | Quản lý tạo lệnh có công đoạn trong Sản xuất rồi phân công trong Không gian nội bộ. Người được giao bắt đầu, tạm dừng và hoàn tất công đoạn. Việc xác nhận thành phẩm vẫn thực hiện trong lệnh sản xuất. |
| Dịch vụ hiện trường | Quản lý tạo việc với khách hàng, địa chỉ, ngày hẹn và người phụ trách. Người được giao thấy việc của mình và ghi kết quả trước khi hoàn tất. |
| Thuê bao | Chọn khách hàng, sản phẩm dịch vụ, ngày bắt đầu, chu kỳ và phí. Quản lý có thể tạo hóa đơn nháp thủ công khi đến hạn. Tác vụ tự động chạy mỗi ngày, lập tối đa một kỳ cho mỗi thuê bao trong lượt chạy. Khi tạm dừng, hệ thống giữ kỳ chưa lập để tiếp tục sau. |
| Cho thuê | Chọn sản phẩm bán được có số sê-ri trong Kho. Quản lý giữ chỗ theo ngày, xác nhận giao và trả, rồi có thể lập hóa đơn nháp theo số ngày đã đặt. Các khoảng giữ chỗ và đang thuê được kiểm tra trùng số sê-ri. Phiếu dùng để quản lý lịch và bàn giao. |

Hóa đơn tạo từ Thuê bao và Cho thuê ở trạng thái nháp để kế toán kiểm tra rồi xác nhận. Số tiền trên phiếu dùng tiền tệ công ty.

## Gọi trong Thảo luận

Web và Flutter lấy cấu hình TURN từ cùng phiên gọi Odoo. Khi dựng cụm riêng, quản trị viên có thể triển khai máy chuyển tiếp và đăng ký nó với cơ sở dữ liệu bằng lệnh sau.

```powershell
python k8s/deploy_discuss_turn.py --kubeconfig "<kubeconfig>" --namespace "<namespace>" --database hutieu
```

Service TURN chạy dạng ClusterIP và chỉ cần một cổng TCP. Khi hạ tầng đã trỏ một cổng TCP công khai vào service, thêm `--public-host <tên miền> --public-port <cổng>` để Odoo báo đúng địa chỉ cho các thiết bị gọi. Chưa có cổng công khai thì chat vẫn dùng được, gọi điện chỉ chạy khi hai máy cùng mạng Wi-Fi.
