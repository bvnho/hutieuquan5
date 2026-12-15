"""API chấm công cho app mobile (Vào ca / Ra ca), dùng chung dữ liệu với máy chấm công trên web.

Gọi qua Odoo.pos('attendance') / Odoo.pos('check') của app (model pos.order, method hutieu_mobile_*).
Mọi tài khoản nội bộ gắn với hồ sơ nhân viên đều dùng được (thu ngân, bếp, quản lý), chỉ chấm cho chính mình.
"""
from datetime import datetime, time

import pytz

from odoo import api, fields, models
from odoo.exceptions import UserError


class MobileAttendance(models.Model):
    _inherit = "pos.order"

    @api.model
    def _mobile_employee(self):
        employee = self.env.user.employee_id
        if not employee:
            raise UserError("Tài khoản chưa gắn với hồ sơ nhân viên. Nhờ quản lý gắn ở Nhân viên → Cài đặt HR.")
        return employee.sudo()

    @api.model
    def _mobile_attendance_state(self, employee):
        Attendance = self.env["hr.attendance"].sudo()
        tz = pytz.timezone(self.env.user.tz or "Asia/Ho_Chi_Minh")
        start = tz.localize(datetime.combine(fields.Date.context_today(self), time.min)).astimezone(pytz.utc).replace(tzinfo=None)
        today = Attendance.search([("employee_id", "=", employee.id), ("check_in", ">=", start)])
        open_att = Attendance.search([("employee_id", "=", employee.id), ("check_out", "=", False)],
                                     order="check_in desc", limit=1)
        hours = sum(today.filtered("check_out").mapped("worked_hours"))
        if open_att:
            hours += (fields.Datetime.now() - max(open_att.check_in, start)).total_seconds() / 3600
        return {
            "employee": employee.name,
            "checked_in": bool(open_att),
            "since": fields.Datetime.to_string(open_att.check_in) if open_att else False,
            "hours_today": round(hours, 2),
        }

    @api.model
    def hutieu_mobile_attendance(self):
        employee = self.env.user.employee_id
        if not employee:
            return {"employee": False, "checked_in": False, "since": False, "hours_today": 0.0}
        return self._mobile_attendance_state(employee.sudo())

    @api.model
    def hutieu_mobile_check(self):
        """Vào ca nếu đang nghỉ, ra ca nếu đang trong ca."""
        employee = self._mobile_employee()
        employee._attendance_action_change({"mode": "systray"})
        return self._mobile_attendance_state(employee)
