{
    "name": "Helpdesk, Kế hoạch, Lịch hẹn",
    "summary": "Ba app riêng như Odoo: Helpdesk (đội, giai đoạn, SLA), Kế hoạch (ca, vai trò, mẫu ca), Lịch hẹn (loại lịch hẹn, đặt bàn)",
    "version": "19.0.2.1.0",
    "depends": ["hutieu_shop", "mail"],
    "author": "Hủ tiếu Quận 5",
    "license": "LGPL-3",
    "application": True,
    "data": ["security/ir.model.access.csv", "security/rules.xml", "views/operations.xml", "data/operations_data.xml", "data/menu_cleanup.xml",
             "data/planning_menu.xml"],
    "assets": {"web.assets_backend": ["hutieu_operations/static/src/*"]},
}


