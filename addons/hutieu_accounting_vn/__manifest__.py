{
    "name": "Kế toán Việt Nam cho quán hủ tiếu",
    "version": "19.0.1.2.0",
    "category": "Accounting/Accounting",
    "summary": "Kế toán đầy đủ (Odoo Mates) + mẫu B01-DN, B02-DN theo hệ thống tài khoản VN, menu kế toán trong app Quán hủ tiếu",
    "description": """
* Dựa trên om_account_accountant (Odoo Mates, LGPL-3): sổ cái, cân đối thử, đối soát ngân hàng, tài sản, ngân sách...
* Thêm 2 báo cáo theo mẫu Việt Nam, lấy số theo đầu số tài khoản (l10n_vn):
  - B01-DN Bảng cân đối kế toán
  - B02-DN Báo cáo kết quả hoạt động kinh doanh
* Menu "Kế toán" trong app Quán hủ tiếu (chỉ Quản lý).
""",
    "depends": ["om_account_accountant", "om_dynamic_reports", "om_print_journal_entry", "l10n_vn", "hutieu_shop"],
    "data": [
        "security/hutieu_accounting_security.xml",
        "data/vn_financial_reports.xml",
        "report/print_layouts.xml",
        "views/menus.xml",
    ],
    "assets": {
        "web.report_assets_common": [
            "hutieu_accounting_vn/static/src/scss/receipt_font.scss",
            "hutieu_accounting_vn/static/src/scss/accounting_print.scss",
        ],
        "point_of_sale._assets_pos": [
            "hutieu_accounting_vn/static/src/scss/receipt_font.scss",
            "hutieu_accounting_vn/static/src/scss/pos_receipt.scss",
        ],
    },
    "installable": True,
    "author": "Hủ tiếu Quận 5",
    "license": "LGPL-3",
}
