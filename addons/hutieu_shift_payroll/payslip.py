from odoo import Command, api, fields, models
from odoo.exceptions import ValidationError

from .shifts import VN, bounds, period, money


class Payslip(models.Model):
    _inherit = "hr.payslip"

    by_shift = fields.Boolean("Tính theo ca", copy=False, readonly=True)
    shift_basic = fields.Integer("Lương cơ bản theo ca (₫)", readonly=True, copy=False)
    shift_report = fields.Text("Chi tiết chấm công", readonly=True, copy=False)
    shift_digest = fields.Char(readonly=True, copy=False)

    _one_shift_slip = models.UniqueIndex(
        "(employee_id, date_from) WHERE by_shift AND NOT credit_note AND state != 'cancel'"
    )

    @api.constrains("employee_id", "date_from", "date_to", "by_shift", "state", "credit_note")
    def _check_period(self):
        for slip in self.filtered(lambda s: not s.credit_note and s.state != "cancel"):
            if slip.by_shift and bounds(slip.date_from) != (slip.date_from, slip.date_to):
                raise ValidationError("Phiếu theo ca phải trọn một tháng.")
            domain = [
                ("employee_id", "=", slip.employee_id.id), ("id", "!=", slip.id),
                ("state", "!=", "cancel"), ("credit_note", "=", False),
                ("date_from", "<=", slip.date_to), ("date_to", ">=", slip.date_from),
            ]
            if not slip.by_shift:
                domain.append(("by_shift", "=", True))
            if self.sudo().search_count(domain, limit=1):
                raise ValidationError("Kỳ này đã có phiếu lương. Không tính trùng lương tháng và lương ca.")

    def _hutieu_basic_amount(self, monthly_basic):
        return self.shift_basic if self.by_shift else super()._hutieu_basic_amount(monthly_basic)

    def _shift_rows(self):
        self.ensure_one()
        if self.state == "done":
            raise ValidationError("Phiếu đã chốt, không thể tính lại.")
        if (self.struct_id != self.env.ref("hutieu_payroll_vn.structure_vn_monthly")
                or self.contract_id.employee_id != self.employee_id
                or self.company_id != self.employee_id.company_id
                or not self._get_employee_contracts()):
            raise ValidationError("Kiểm tra nhân viên, công ty, hợp đồng và cấu trúc lương tháng Việt Nam.")
        if self.input_line_ids.filtered(lambda line: line.code == "NGHI_KL" and line.amount):
            raise ValidationError("Lương ca đã tính theo giờ thực tế, không trừ thêm ngày nghỉ không lương.")
        begin, stop = period(self.date_from, self.date_to)
        first = self.env["hutieu.shift"].search([
            ("employee_id", "=", self.employee_id.id), ("company_id", "=", self.company_id.id),
            ("start_at", ">=", begin), ("start_at", "<", stop), ("state", "!=", "cancel"),
        ], limit=1)
        rows = first._month_data()[2] if first else []
        if not rows or any(r["issue"] for r in rows):
            raise ValidationError("Kiểm tra lại ca, chấm công và đơn giá trong tháng.")
        return rows

    def compute_sheet(self):
        for slip in self.filtered("by_shift"):
            rows = slip._shift_rows()
            worked, lines = [Command.clear()], []
            for r in rows:
                day = (fields.Datetime.from_string(r["start"]) + VN).strftime("%d/%m")
                label = f"{day} · {r['name']}"
                lines.append(f"{label} · {money(r['rate'])}/{'giờ' if r['mode']=='hourly' else 'ca'} · {r['summary']}")
                worked.append(Command.create({
                    "name": label, "code": f"CA_{r['id']}", "contract_id": slip.contract_id.id,
                    "number_of_hours": r["seconds"] / 3600, "number_of_days": 0,
                }))
            slip.write({
                "shift_basic": sum(r["amount"] for r in rows),
                "shift_digest": self.env["hutieu.shift"]._digest(rows),
                "shift_report": "\n".join(lines), "worked_days_line_ids": worked,
            })
        result = super().compute_sheet()
        for slip in self.filtered("by_shift"):
            if slip.get_salary_line_total("BASIC") != slip.shift_basic:
                raise ValidationError("Lương cơ bản không khớp bảng công. Kiểm tra lại quy tắc lương.")
        return result

    def action_payslip_done(self):
        for slip in self.filtered("by_shift"):
            if (self.env["hutieu.shift"]._digest(slip._shift_rows()) != slip.shift_digest
                    or slip.get_salary_line_total("BASIC") != slip.shift_basic):
                raise ValidationError("Ca hoặc chấm công đã đổi. Hãy tính lại phiếu trước khi duyệt.")
        return super().action_payslip_done()
