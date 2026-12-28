"""Tên báo cáo tổng quan (spreadsheet dashboard) mà Odoo chưa dịch sang tiếng Việt.

Tên bảng nằm trong nội dung file bảng tính, không nằm trong file dịch .po, nên dịch lúc trả cho app.
"""

BAO_CAO_VI = {
    # nhóm và báo cáo
    "Logistics": "Kho vận",
    "Accounting Overview": "Tổng quan kế toán",
    "Profit and Loss": "Lãi lỗ",
    "Balance Sheet": "Bảng cân đối kế toán",
    "Receivables and Payables": "Phải thu và phải trả",
    "Bank and Cash": "Tiền mặt và ngân hàng",
    "Assets": "Tài sản",
    "Budgets": "Ngân sách",
    "Follow-ups and Cash Forecast": "Nhắc nợ và dự báo dòng tiền",
    # bán hàng
    "Session": "Theo ca",
    "Point of Sale": "Theo quầy",
    "Responsible": "Theo người phụ trách",
    "Product": "Theo sản phẩm",
    "Products": "Theo sản phẩm",
    "Category": "Theo nhóm món",
    "Table": "Theo bàn",
    "stats - current": "Kỳ này",
    "stats - previous": "Kỳ trước",
    "PoS Orders": "Đơn bán",
    "PoS Orders by Date (Day)": "Đơn bán theo ngày",
    "PoS Orders by Date (Day) (copy)": "Đơn bán theo ngày (kỳ trước)",
    "Point of Sale Analysis": "Tổng hợp bán hàng",
    # hóa đơn
    "Top Categories": "Nhóm sản phẩm bán nhiều",
    "Country": "Theo quốc gia",
    "Salesperson": "Theo nhân viên bán hàng",
    "KPI - Income": "Doanh thu",
    "KPI - Average Invoice": "Giá trị hóa đơn trung bình",
    "KPI - Unpaid Invoices": "Hóa đơn chưa thu",
    # công nợ, ngân hàng
    "Customers by Age": "Nợ khách hàng theo tuổi nợ",
    "Vendors by Age": "Nợ nhà cung cấp theo tuổi nợ",
    "Overdue": "Quá hạn",
    "Overdue Customers": "Khách hàng quá hạn",
    "Overdue Vendors": "Nhà cung cấp quá hạn",
    "Invoiced": "Đã xuất hóa đơn",
    "Billed": "Hóa đơn mua vào",
    "Balance by Account": "Số dư theo tài khoản",
    "Cash In and Out": "Thu và chi",
    "Transactions to Reconcile": "Giao dịch cần đối chiếu",
    "Balance by Follow-up Level": "Số dư theo mức nhắc nợ",
    "Expected Receipts": "Dự kiến thu",
    "Expected Payments": "Dự kiến chi",
    # tài sản, ngân sách
    "Assets by Category": "Tài sản theo nhóm",
    "Posted Depreciation": "Khấu hao đã ghi sổ",
    "Depreciation by Month": "Khấu hao theo tháng",
    "Expense Budgets": "Ngân sách chi phí",
    "Revenue Budgets": "Ngân sách doanh thu",
    "Budgets by Position": "Ngân sách theo khoản mục",
    # kho
    "Inventory - locations": "Tồn kho theo vị trí",
    "Inventory - locations (reserved stock)": "Tồn kho theo vị trí (hàng đã giữ)",
    "Inventory - products sort by Qty": "Tồn kho theo số lượng",
    "Inventory by Location sort by value": "Giá trị tồn theo vị trí",
    "Inventory by Location sort by value (reserved stock)": "Giá trị tồn theo vị trí (hàng đã giữ)",
    "Inventory by Product sort by value": "Giá trị tồn theo sản phẩm",
}

# Tên cột: cùng một từ nhưng nghĩa khác tên bảng (cột "Product" là số sản phẩm, không phải "Theo sản phẩm").
COT_VI = {
    "Order": "Số đơn",
    "Total": "Tổng tiền",
    "Total Price": "Thành tiền",
    "Product": "Số sản phẩm",
    "Product Quantity": "Số lượng món",
    "Guests": "Số khách",
    "Move": "Số hóa đơn",
    "Untaxed Amount": "Tiền trước thuế",
    "Untaxed Amount Signed": "Tiền trước thuế",
    "Amount": "Số tiền",
    "Amount Due": "Còn nợ",
    "Balance": "Số dư",
    "Debit": "Nợ",
    "Credit": "Có",
    "Gross Value": "Nguyên giá",
    "Posted Amount": "Đã ghi sổ",
    "Unposted Amount": "Chưa ghi sổ",
    "Planned Amount": "Kế hoạch",
    "Theoretical Amount": "Theo tiến độ",
    "Quantity": "Số lượng",
    "Reserved Quantity": "Đã giữ",
    "Value": "Giá trị",
}


def dich(env, text, cot=False):
    """Tên tiếng Việt nếu người dùng xem tiếng Việt; tên quán tự đặt thì giữ nguyên."""
    if not (env.context.get("lang") or env.user.lang or "").startswith("vi"):
        return text
    ten = (text or "").strip()
    return (COT_VI.get(ten) if cot else BAO_CAO_VI.get(ten) or COT_VI.get(ten)) or ten
