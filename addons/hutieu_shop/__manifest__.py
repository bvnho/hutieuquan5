{
    "name": "Quản lý quán hủ tiếu",
    "version": "19.0.1.11.0",
    "category": "Sales/Point of Sale",
    "summary": "Thực đơn, định lượng, nồi nước lèo, tồn kho nguyên liệu và báo cáo doanh số cho quán / chuỗi quán hủ tiếu",
    "description": """
Quản lý quán hủ tiếu trên Odoo Community
=========================================
* Thực đơn: món hủ tiếu nước / khô, topping thêm, đồ uống (bán qua POS nhà hàng).
* Định lượng: mỗi tô là một "kit" (BOM), bán tô nào trừ kho nguyên liệu tô đó.
* Nồi nước lèo: ghi nhận mỗi lần nấu (nguyên liệu thực dùng, số lít), tự nhập kho nước lèo,
  so sánh với lượng đã bán trong ngày để thấy hao hụt.
* Báo cáo doanh số theo ngày, chi nhánh, món, nhân viên; giá vốn và lãi gộp.
* Nhân viên: vai trò Thu ngân / Bếp / Quản lý, đăng nhập POS bằng mã PIN, chấm công theo ca bằng máy chấm công (PIN).
""",
    "depends": ["point_of_sale", "pos_restaurant", "pos_mrp", "pos_hr", "mrp", "mrp_account", "purchase", "stock",
                "hr", "hr_attendance", "mail_bot"],
    "data": [
        "security/hutieu_security.xml",
        "security/ir.model.access.csv",
        "data/ir_sequence.xml",
        "data/product_data.xml",
        "data/bom_data.xml",
        "data/server_actions.xml",
        "data/viet_hoa.xml",
        "views/product_views.xml",
        "views/broth_batch_views.xml",
        "report/sale_report_views.xml",
        "views/staff_views.xml",
        "views/menus.xml",
        "views/the_trinh_duyet.xml",
    ],
    "assets": {
        "web.assets_backend": [
            ("before", "web/static/src/scss/primary_variables.scss",
             "hutieu_shop/static/src/interface/palette.scss"),
            ("before", "web/static/src/scss/primary_variables.scss",
             "hutieu_shop/static/src/interface/backend_primary.scss"),
            "hutieu_shop/static/src/interface/tieu_de.js",
            "hutieu_shop/static/src/interface/navbar.js",
            "hutieu_shop/static/src/interface/navbar.xml",
            "hutieu_shop/static/src/interface/backend.scss",
        ],
        "web.assets_frontend": [
            ("before", "web/static/src/scss/primary_variables.scss",
             "hutieu_shop/static/src/interface/palette.scss"),
            "hutieu_shop/static/src/interface/frontend.scss",
        ],
        "point_of_sale._assets_pos": [
            "hutieu_shop/static/src/interface/palette.scss",
            "hutieu_shop/static/src/interface/pos.scss",
            "hutieu_shop/static/src/interface/pos.xml",
            "hutieu_shop/static/src/pos/*",
        ],
        "hr_attendance.assets_public_attendance": [
            "hutieu_shop/static/src/interface/palette.scss",
            "hutieu_shop/static/src/attendance_kiosk.xml",
            "hutieu_shop/static/src/attendance_kiosk.scss",
        ],
    },
    "application": True,
    "installable": True,
    "author": "Hủ tiếu Quận 5",
    "license": "LGPL-3",
}
