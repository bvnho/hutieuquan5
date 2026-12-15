from odoo import api, fields, models

# Tham số mặc định cho demo. ĐỀU SỬA ĐƯỢC ở Lương → Tham số lương VN vì luật thay đổi theo thời gian.
# Kế toán cần đối chiếu văn bản hiện hành trước khi chạy lương thật.
DEFAULT_PIT_BRACKETS = [  # (thu nhập tính thuế/tháng đến, thuế suất %) - biểu lũy tiến từng phần 7 bậc
    (5_000_000, 5), (10_000_000, 10), (18_000_000, 15), (32_000_000, 20),
    (52_000_000, 25), (80_000_000, 30), (0, 35),
]


class HutieuPayrollConfig(models.Model):
    """Tham số lương Việt Nam, mỗi công ty một bản ghi (Quản lý quán sửa được)."""

    _name = "hutieu.payroll.config"
    _description = "Tham số lương Việt Nam"
    _rec_name = "company_id"

    company_id = fields.Many2one("res.company", required=True, ondelete="cascade", default=lambda s: s.env.company)
    currency_id = fields.Many2one(related="company_id.currency_id")
    base_salary = fields.Monetary("Lương cơ sở", default=2_340_000,
        help="Dùng tính trần đóng BHXH, BHYT (20 lần lương cơ sở).")
    region_min_wage = fields.Monetary("Lương tối thiểu vùng", default=5_310_000,
        help="Vùng của quán (TP.HCM nội thành = vùng I). Dùng tính trần đóng BHTN (20 lần).")
    cap_multiplier = fields.Integer("Trần đóng (số lần)", default=20)
    rate_si_emp = fields.Float("BHXH người lao động (%)", default=8.0)
    rate_hi_emp = fields.Float("BHYT người lao động (%)", default=1.5)
    rate_ui_emp = fields.Float("BHTN người lao động (%)", default=1.0)
    rate_si_co = fields.Float("BHXH doanh nghiệp (%)", default=17.5,
        help="Gồm 0,5% quỹ tai nạn lao động - bệnh nghề nghiệp.")
    rate_hi_co = fields.Float("BHYT doanh nghiệp (%)", default=3.0)
    rate_ui_co = fields.Float("BHTN doanh nghiệp (%)", default=1.0)
    deduction_self = fields.Monetary("Giảm trừ bản thân / tháng", default=15_500_000)
    deduction_dependent = fields.Monetary("Giảm trừ mỗi người phụ thuộc / tháng", default=6_200_000)
    bracket_ids = fields.One2many("hutieu.pit.bracket", "config_id", "Biểu thuế TNCN")

    _company_unique = models.Constraint("UNIQUE(company_id)", "Mỗi công ty chỉ có một bộ tham số lương.")

    @api.model
    def _get(self, company=None):
        company = company or self.env.company
        config = self.sudo().search([("company_id", "=", company.id)], limit=1)
        if not config:
            config = self.sudo().create({
                "company_id": company.id,
                "bracket_ids": [fields.Command.create({"sequence": i, "upper": up, "rate": rate})
                                for i, (up, rate) in enumerate(DEFAULT_PIT_BRACKETS, 1)],
            })
        return config

    @api.model
    def _hutieu_ensure(self):
        # bậc thuế của phiên bản cũ (lưu theo công ty, chưa có config_id) -> bỏ, tạo lại theo bộ tham số
        self.env.cr.execute("DELETE FROM hutieu_pit_bracket WHERE config_id IS NULL")
        for company in self.env["res.company"].search([]):
            self._get(company)
        return True

    def pit(self, taxable):
        """Thuế TNCN lũy tiến từng phần trên thu nhập tính thuế tháng."""
        self.ensure_one()
        tax, lower = 0.0, 0.0
        for b in self.bracket_ids.sorted("sequence"):
            upper = b.upper or float("inf")
            if taxable > lower:
                tax += (min(taxable, upper) - lower) * b.rate / 100
            lower = upper
        return tax

    @api.model
    def hutieu_open_settings(self):
        return {
            "type": "ir.actions.act_window", "name": "Tham số lương VN", "res_model": self._name,
            "res_id": self._get().id, "view_mode": "form", "target": "current",
        }


class HutieuPitBracket(models.Model):
    _name = "hutieu.pit.bracket"
    _description = "Bậc thuế TNCN"
    _order = "sequence"

    config_id = fields.Many2one("hutieu.payroll.config", required=True, ondelete="cascade")
    currency_id = fields.Many2one(related="config_id.currency_id")
    sequence = fields.Integer("Bậc", default=1)
    upper = fields.Monetary("Thu nhập tính thuế đến", help="Để 0 cho bậc cuối (không giới hạn).")
    rate = fields.Float("Thuế suất (%)")
