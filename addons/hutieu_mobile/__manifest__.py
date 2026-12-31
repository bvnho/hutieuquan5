{
    "name": "Hủ tiếu • API giao diện app mobile",
    "version": "19.0.1.4.0",
    "category": "Hidden",
    "summary": "Trả menu, màn hình và dữ liệu dạng JSON gọn để app Flutter dựng giao diện native cho mọi module web",
    "description": """
App mobile không nhúng web: app gọi model hutieu.mobile.ui để lấy
* danh sách module (menu web, đúng quyền tài khoản), menu con của từng module,
* hành động của menu (danh sách / biểu mẫu / hành động máy chủ),
* cấu trúc danh sách và biểu mẫu (đã lọc theo quyền như web), dữ liệu bản ghi kèm điều kiện ẩn/chỉ đọc đã tính sẵn,
* lưu bản ghi, bấm nút, tìm bản ghi liên kết,
rồi tự dựng màn hình Flutter gọn cho điện thoại.
""",
    "depends": ["web", "mail", "hr", "hutieu_shop", "pos_restaurant"],
    "data": ["security/ir.model.access.csv"],
    "installable": True,
    "author": "Hủ tiếu Quận 5",
    "license": "LGPL-3",
}
