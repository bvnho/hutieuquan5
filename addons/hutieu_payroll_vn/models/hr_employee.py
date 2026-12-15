from odoo import fields, models


class HrEmployee(models.Model):
    _inherit = "hr.employee"

    hutieu_insured = fields.Boolean("Đóng BHXH, BHYT, BHTN", default=True, groups="hr.group_hr_user")
    hutieu_insurance_wage = fields.Monetary("Mức lương đóng bảo hiểm", currency_field="currency_id",
        groups="hr.group_hr_user", help="Để 0 thì dùng lương hợp đồng.")
    hutieu_dependents = fields.Integer("Số người phụ thuộc (giảm trừ gia cảnh)", groups="hr.group_hr_user")
    hutieu_allowance = fields.Monetary("Phụ cấp hằng tháng (chịu thuế)", currency_field="currency_id",
        groups="hr.group_hr_user")
