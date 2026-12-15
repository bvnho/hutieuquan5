{
    "name": "Lương Việt Nam cho quán hủ tiếu",
    "version": "19.0.1.0.0",
    "category": "Human Resources/Payroll",
    "summary": "Lương tháng theo luật VN: BHXH, BHYT, BHTN, thuế TNCN lũy tiến, giảm trừ gia cảnh; hạch toán theo TK VN",
    "description": """
Dựa trên OCA payroll (LGPL-3). Thêm:
* Tham số lương VN (sửa được): lương cơ sở, lương tối thiểu vùng, tỷ lệ bảo hiểm, giảm trừ gia cảnh, biểu thuế TNCN.
* Thông tin lương trên hồ sơ nhân viên: đóng bảo hiểm, mức lương đóng BH, số người phụ thuộc, phụ cấp.
* Cấu trúc lương "Lương tháng Việt Nam" và hạch toán: Nợ 6411 / Có 3341, 33831, 33841, 33861, 33351.
* Menu "Lương" trong app Quán hủ tiếu (chỉ Quản lý).
""",
    "depends": ["payroll", "payroll_account", "hutieu_shop", "l10n_vn"],
    "data": [
        "security/ir.model.access.csv",
        "data/payroll_vn_data.xml",
        "views/payroll_vn_views.xml",
        "views/menus.xml",
    ],
    "installable": True,
    "author": "Hủ tiếu Quận 5",
    "license": "LGPL-3",
}
