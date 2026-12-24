from odoo import api, fields, models

UNPAID_INPUT = "NGHI_KL"  # số ngày nghỉ không lương nhập trên phiếu lương


class HrPayslip(models.Model):
    _inherit = "hr.payslip"

    journal_id = fields.Many2one(default=lambda self: self._hutieu_default_journal())

    @api.model
    def _hutieu_default_journal(self):
        Journal = self.env["account.journal"]
        # parent_of: chi nhánh dùng chung sổ lương của công ty mẹ
        return Journal.search([("code", "=", "LUONG"), ("company_id", "parent_of", self.env.company.id)], limit=1) \
            or Journal.search([("type", "=", "general")], limit=1)

    def _hutieu_basic_amount(self, monthly_basic):
        return monthly_basic

    def _hutieu_vn_compute(self):
        """Bảng tính lương tháng VN cho phiếu lương (số dương, đồng VN)."""
        self.ensure_one()
        c = self.env["hutieu.payroll.config"]._get(self.company_id)
        cur = self.company_id.currency_id
        emp = self.employee_id.sudo()
        contract = self.contract_id
        wage = contract.wage or 0.0
        std = sum(self.worked_days_line_ids.filtered(lambda w: w.code == "WORK100").mapped("number_of_days"))
        unpaid = sum(self.input_line_ids.filtered(lambda i: i.code == UNPAID_INPUT).mapped("amount"))
        basic = self._hutieu_basic_amount(wage - (wage / std * unpaid if std else 0.0))
        alw = emp.hutieu_allowance
        gross = basic + alw
        v = {"BASIC": basic, "ALW": alw, "GROSS": gross}
        ins = emp.hutieu_insurance_wage or wage
        cap_si = c.base_salary * c.cap_multiplier
        cap_ui = c.region_min_wage * c.cap_multiplier
        base_si = min(ins, cap_si) if emp.hutieu_insured else 0.0
        base_ui = min(ins, cap_ui) if emp.hutieu_insured else 0.0
        v.update({
            "BHXH_NV": base_si * c.rate_si_emp / 100,
            "BHYT_NV": base_si * c.rate_hi_emp / 100,
            "BHTN_NV": base_ui * c.rate_ui_emp / 100,
            "BHXH_CTY": base_si * c.rate_si_co / 100,
            "BHYT_CTY": base_si * c.rate_hi_co / 100,
            "BHTN_CTY": base_ui * c.rate_ui_co / 100,
        })
        ins_emp = v["BHXH_NV"] + v["BHYT_NV"] + v["BHTN_NV"]
        v["GIAM_TRU"] = c.deduction_self + emp.hutieu_dependents * c.deduction_dependent
        v["TN_TINH_THUE"] = max(0.0, gross - ins_emp - v["GIAM_TRU"])
        v["TNCN"] = c.pit(v["TN_TINH_THUE"])
        v = {k: cur.round(x) for k, x in v.items()}
        v["NET"] = v["GROSS"] - v["BHXH_NV"] - v["BHYT_NV"] - v["BHTN_NV"] - v["TNCN"]
        return v

    def hutieu_vn_line(self, code):
        """Dùng trong quy tắc lương: result = payslip.hutieu_vn_line('BASIC')."""
        return self._hutieu_vn_compute()[code]

