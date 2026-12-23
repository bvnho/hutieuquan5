from collections import defaultdict
from datetime import datetime, time, timedelta

from dateutil.relativedelta import relativedelta

from odoo import api, fields, models
from odoo.exceptions import AccessError, ValidationError

VN = timedelta(hours=7)
MODES = [("monthly", "Lương tháng"), ("hourly", "Theo giờ"), ("fixed", "Cố định theo ca")]


def bounds(day):
    first = day.replace(day=1)
    return first, first + relativedelta(months=1) - timedelta(days=1)


def period(start, end):
    return (datetime.combine(start, time.min) - VN,
            datetime.combine(end + timedelta(days=1), time.min) - VN)


def duration(seconds):
    minutes = int(seconds // 60)
    return f"{minutes // 60} giờ {minutes % 60:02d} phút"


def money(amount):
    return f"{amount:,.0f}".replace(",", ".") + " ₫"


def match_attendance(start, end, punches):
    """Closed intervals only. Clip and merge so each second is counted at most once."""
    seconds, cursor, missing = 0, start, False
    intervals = []
    for entered, left in sorted(punches, key=lambda p: p[0]):
        if entered >= end or (left and left <= start):
            continue
        if not left:
            missing = True
            continue
        begin, finish = max(cursor, entered), min(end, left)
        if begin < finish:
            seconds += (finish - begin).total_seconds()
            intervals.append(f"{begin + VN:%H:%M}–{finish + VN:%H:%M}")
            cursor = finish
    return seconds, missing, ", ".join(intervals)


class Ticket(models.Model):
    _inherit = "hutieu.ticket"

    @api.model
    def mobile_options(self):
        opts = super().mobile_options()
        opts["tabs"]["shift"]["fields"] += ["pay_mode", "pay_rate", "attendance_summary", "shift_amount"]
        opts["pay_modes"] = dict(MODES)
        opts["pay_manager"] = opts["plan"] and self.env.user.has_group("payroll.group_payroll_manager")
        return opts


class Shift(models.Model):
    _inherit = "hutieu.shift"

    pay_mode = fields.Selection(MODES, "Cách tính lương", default="monthly", required=True)
    pay_rate = fields.Integer("Đơn giá (₫)", default=0)
    attendance_summary = fields.Char("Công trong ca", compute="_compute_attendance")
    shift_amount = fields.Integer("Lương ca (₫)", compute="_compute_attendance")
    _rate_check = models.Constraint(
        "CHECK ((pay_mode='monthly' AND COALESCE(pay_rate,0)=0) OR (pay_mode!='monthly' AND pay_rate>0))",
        "Đơn giá theo giờ hoặc ca phải lớn hơn 0. Lương tháng không nhập đơn giá.")

    @api.onchange("pay_mode")
    def _clear_rate(self):
        if self.pay_mode == "monthly":
            self.pay_rate = 0

    def _attendance_details(self):
        # Check shift access before looking up private punches. Employees see only
        # intervals inside their own assigned shifts, including on the mobile API.
        if not self:
            return {}
        self.check_access("read")
        punches = defaultdict(list)
        attendance = self.env["hr.attendance"].sudo().search([
            ("employee_id", "in", self.employee_id.ids), ("check_in", "<", max(self.mapped("end_at"))),
            "|", ("check_out", "=", False), ("check_out", ">", min(self.mapped("start_at"))),
        ])
        for a in attendance:
            punches[a.employee_id.id].append((a.check_in, a.check_out))
        now = fields.Datetime.now()
        details = {}
        for shift in self:
            seconds, missing, spans = match_attendance(
                shift.start_at, shift.end_at, punches[shift.employee_id.id])
            issue = ""
            if shift.state == "cancel":
                issue = "Đã hủy"
            elif shift.state == "new":
                issue = "Dự kiến"
            elif missing:
                issue = "Thiếu giờ ra" if now >= shift.end_at else "Đang chấm công"
            elif not seconds:
                issue = "Chưa chấm công"
            elif now < shift.end_at:
                issue = "Chưa hết ca"
            elif shift.state != "done":
                issue = "Chờ hoàn tất"
            amount = 0
            if not issue and shift.pay_mode != "monthly":
                value = shift.pay_rate * seconds / 3600 if shift.pay_mode == "hourly" else shift.pay_rate
                amount = int(shift.company_id.currency_id.round(value))
            label = issue or "Đã đối chiếu"
            detail = " · ".join(filter(None, [label, spans, duration(seconds) if seconds else "",
                "Lương tháng" if shift.pay_mode == "monthly" else money(amount) if amount else ""]))
            details[shift.id] = {"seconds": seconds, "issue": issue, "summary": detail, "amount": amount}
        return details

    @api.depends("start_at", "end_at", "employee_id", "pay_mode", "pay_rate", "state")
    def _compute_attendance(self):
        saved = self.filtered(lambda r: isinstance(r.id, int) and r.start_at and r.end_at)
        details = saved._attendance_details()
        for shift in self:
            row = details.get(shift.id, {})
            shift.attendance_summary = row.get("summary", "Lưu ca để đối chiếu")
            shift.shift_amount = row.get("amount", 0)

    def _month_data(self):
        self.ensure_one()
        self.check_access("read")
        first, last = bounds((self.start_at + VN).date())
        begin, stop = period(first, last)
        shifts = self.search([
            ("employee_id", "=", self.employee_id.id), ("company_id", "=", self.company_id.id),
            ("start_at", ">=", begin), ("start_at", "<", stop), ("state", "!=", "cancel"),
        ])
        details = shifts._attendance_details()
        rows = []
        for shift in shifts:
            row = details[shift.id]
            issue = "Đang tính lương tháng" if shift.pay_mode == "monthly" else row["issue"]
            rows.append(dict(row, id=shift.id, issue=issue, name=shift.name, mode=shift.pay_mode,
                             rate=shift.pay_rate, start=fields.Datetime.to_string(shift.start_at),
                             end=fields.Datetime.to_string(shift.end_at)))
        return first, last, rows

    def payroll_preview(self):
        self.ensure_one()
        first, last, rows = self._month_data()
        count = sum(not r["issue"] for r in rows)
        seconds = sum(r["seconds"] for r in rows if not r["issue"])
        total = sum(r["amount"] for r in rows)
        ready = bool(rows) and count == len(rows)
        notice = ("Tiền ca trước phụ cấp và khấu trừ. Tính lại sẽ cập nhật phiếu chờ duyệt trong tháng."
                  if ready else "Chỉ tính phiếu theo ca khi mọi ca trong tháng đã đối chiếu, hoàn tất và có đơn giá.")
        slips = self.env["hr.payslip"].sudo().search([
            ("employee_id", "=", self.employee_id.id), ("company_id", "=", self.company_id.id),
            ("date_from", "<=", last), ("date_to", ">=", first),
            ("credit_note", "=", False), ("state", "!=", "cancel"),
        ])
        if slips and (len(slips) != 1 or not slips.by_shift):
            ready, notice = False, "Đã có phiếu lương khác trong kỳ."
        elif slips and slips.state == "done":
            ready, notice = False, "Phiếu đã chốt."
            if slips.shift_digest != self._digest(rows):
                notice += " Dữ liệu hiện tại khác bảng công đã chốt. Liên hệ quản lý để đối chiếu."
        elif slips:
            notice += f" Phiếu {slips.number} đang chờ duyệt."
        return {"title": f"{self.employee_id.name} · {first:%m/%Y}",
                "summary": f"{count}/{len(rows)} ca · {duration(seconds)} · {money(total)}",
                "ready": ready, "notice": notice,
                "lines": [f"{fields.Datetime.from_string(r['start']) + VN:%d/%m} · {r['name']} · {r['summary']}" for r in rows],
                "revision": self._digest(rows)}

    def action_open_shift_payroll(self):
        self.ensure_one()
        preview = self.payroll_preview()
        wizard = self.env["hutieu.shift.payroll.preview"].create({
            "shift_id": self.id,
            "summary": preview["summary"],
            "details": "\n".join(preview["lines"]),
            "notice": preview["notice"],
            "revision": preview["revision"],
            "can_prepare": preview["ready"] and self.env.user.has_group("payroll.group_payroll_manager")
                           and self.env.user.has_group("hutieu_shop.group_hutieu_manager"),
        })
        return {
            "type": "ir.actions.act_window",
            "name": preview["title"],
            "res_model": wizard._name,
            "res_id": wizard.id,
            "views": [(False, "form")],
            "target": "new",
        }

    @staticmethod
    def _digest(rows):
        import hashlib
        import json
        return hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()

    def prepare_shift_slip(self, revision):
        self.ensure_one()
        self.check_access("write")
        if not (self.env.user.has_group("hutieu_shop.group_hutieu_manager") and
                self.env.user.has_group("payroll.group_payroll_manager")):
            raise AccessError("Chỉ quản lý lương được lập phiếu.")
        self = self.with_context({}, allowed_company_ids=[self.company_id.id], lang=self.env.lang)
        first, last, rows = self._month_data()
        if self._digest(rows) != revision:
            raise ValidationError("Công hoặc đơn giá đã đổi. Hãy mở lại bảng công.")
        if not rows or any(r["issue"] for r in rows):
            raise ValidationError("Cần hoàn tất và đối chiếu tất cả các ca trong tháng trước khi lập phiếu.")
        Slip = self.env["hr.payslip"]
        existing = Slip.search([
            ("employee_id", "=", self.employee_id.id), ("date_from", "<=", last),
            ("date_to", ">=", first), ("state", "!=", "cancel"), ("credit_note", "=", False),
        ])
        if existing and (len(existing) != 1 or not existing.by_shift or existing.state == "done"):
            raise ValidationError("Đã có phiếu lương tháng hoặc phiếu đã chốt trong kỳ này.")
        slip = existing or Slip.create({
            "employee_id": self.employee_id.id, "date_from": first, "date_to": last,
            "company_id": self.company_id.id, "by_shift": True,
            "struct_id": self.env.ref("hutieu_payroll_vn.structure_vn_monthly").id,
            "name": f"Lương ca {first:%m/%Y} · {self.employee_id.name}",
        })
        if not existing:
            contracts = slip._get_employee_contracts()
            if len(contracts) != 1:
                raise ValidationError("Cần một hợp đồng có hiệu lực trong kỳ. Kiểm tra hồ sơ nhân viên.")
            slip.contract_id = contracts
        slip.compute_sheet()
        return {"number": slip.number, "state": slip.state, "amount": slip.shift_basic}


class ShiftPayrollPreview(models.TransientModel):
    _name = "hutieu.shift.payroll.preview"
    _description = "Bảng công tháng theo ca"

    shift_id = fields.Many2one("hutieu.shift", required=True, readonly=True, ondelete="cascade")
    summary = fields.Char("Tổng công", readonly=True)
    details = fields.Text("Chi tiết ca", readonly=True)
    notice = fields.Text("Trạng thái", readonly=True)
    revision = fields.Char(readonly=True)
    can_prepare = fields.Boolean(readonly=True)

    def action_prepare(self):
        self.ensure_one()
        self.check_access("read")
        slip = self.shift_id.prepare_shift_slip(self.revision)
        return {
            "type": "ir.actions.client",
            "tag": "display_notification",
            "params": {
                "message": f"Phiếu {slip['number']} đang chờ duyệt.",
                "type": "success",
                "next": {"type": "ir.actions.act_window_close"},
            },
        }


class Attendance(models.Model):
    _inherit = "pos.order"

    @api.model
    def _mobile_attendance_state(self, employee):
        data = super()._mobile_attendance_state(employee)
        if employee.id != self.env.user.employee_id.id or not self.env["hutieu.shift"].has_access("read"):
            return data
        day = (fields.Datetime.now() + VN).date()
        start, end = period(day, day)
        shifts = self.env["hutieu.shift"].search([
            ("employee_id", "=", employee.id), ("company_id", "=", self.env.company.id),
            ("start_at", "<", end), ("end_at", ">", start), ("state", "in", ["ready", "done"]),
        ])
        data["shifts"] = [f"{s.name} · {s.start_at + VN:%H:%M}–{s.end_at + VN:%H:%M}\n{s.attendance_summary}"
                          for s in shifts]
        return data

