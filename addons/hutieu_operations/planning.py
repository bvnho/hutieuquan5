"""Kế hoạch (như app Planning của Odoo): vai trò, mẫu ca, giờ phân bổ.
Lịch hẹn (như app Appointments): loại lịch hẹn với thời lượng mặc định."""
from datetime import datetime, time, timedelta

import pytz
from markupsafe import Markup

from odoo import _, api, fields, models
from odoo.exceptions import AccessError, UserError


SCHEDULE_FIELDS = {"name", "company_id", "employee_id", "role_id", "start_at", "end_at", "notes"}


class PlanningRole(models.Model):
    _name = "hutieu.planning.role"
    _description = "Vai trò trong ca"
    _order = "sequence, id"

    name = fields.Char("Vai trò", required=True, translate=True)
    sequence = fields.Integer(default=10)
    color = fields.Integer("Màu")
    active = fields.Boolean(default=True)
    _name_uniq = models.Constraint("unique (name)", "Vai trò này đã có.")


class ShiftTemplate(models.Model):
    _name = "hutieu.shift.template"
    _description = "Mẫu ca"
    _order = "start_hour, id"

    name = fields.Char("Tên mẫu ca", required=True, translate=True)
    active = fields.Boolean(default=True)
    start_hour = fields.Float("Giờ bắt đầu", required=True, default=8.0)
    duration = fields.Float("Số giờ", required=True, default=8.0)
    role_id = fields.Many2one("hutieu.planning.role", "Vai trò")

    @api.depends("name", "start_hour", "duration")
    def _compute_display_name(self):
        for t in self:
            end = (t.start_hour + t.duration) % 24
            fmt = lambda h: f"{int(h):02d}:{int(round(h % 1 * 60)):02d}"
            t.display_name = f"{t.name} ({fmt(t.start_hour)}–{fmt(end)})"


class Shift(models.Model):
    _inherit = "hutieu.shift"

    role_id = fields.Many2one("hutieu.planning.role", "Vai trò", index=True)
    template_id = fields.Many2one("hutieu.shift.template", "Mẫu ca")
    allocated_hours = fields.Float("Giờ phân bổ", compute="_compute_allocated_hours", store=True,
                                   aggregator="sum")
    color = fields.Integer(related="role_id.color", string="Màu")

    @api.model
    def _hide_empty_alternative_planning(self):
        menu = self.env.ref("om_planning.menu_om_planning_root", raise_if_not_found=False)
        if menu and "om.planning.slot" in self.env:
            # Keep the alternative reachable on databases which already use it.
            if not self.env["om.planning.slot"].sudo().with_context(active_test=False).search_count([], limit=1):
                menu.active = False

    @api.model_create_multi
    def create(self, vals_list):
        if not self.env.su:
            if any(vals.get("state", "new") != "new" for vals in vals_list):
                raise UserError(_("Hãy lưu ca nháp rồi công bố lịch."))
            vals_list = [dict(vals, state="new") for vals in vals_list]
        return super().create(vals_list)

    def write(self, vals):
        schedule_fields = SCHEDULE_FIELDS.intersection(vals)
        if "company_id" in vals and vals["company_id"] not in self.env.companies.ids and not self.env.su:
            raise AccessError(_("Bạn chỉ có thể xếp ca trong chi nhánh được cấp quyền."))
        if "state" not in vals and not schedule_fields:
            return super().write(vals)

        self.check_access("write")
        self.lock_for_update(allow_referencing=True)
        self.invalidate_recordset(["state", *sorted(schedule_fields)])
        self.check_access("write")
        if "state" in vals and any(shift.state != vals["state"] for shift in self):
            raise UserError(_("Hãy dùng nút công bố, hoàn tất hoặc hủy ca để đổi trạng thái."))

        to_republish = self.filtered(lambda shift: shift.state == "ready" and any(
            field.convert_to_cache(vals[field.name], shift)
            != field.convert_to_cache(shift[field.name], shift)
            for field in (self._fields[name] for name in schedule_fields)
        ))
        if to_republish:
            super(Shift, to_republish).write(dict(vals, state="new"))
        remaining = self - to_republish
        return super(Shift, remaining).write(vals) if remaining else True

    def _change_planning_state(self, previous, target):
        self.check_access("write")
        self.lock_for_update(allow_referencing=True)
        self.invalidate_recordset(["state", "end_at"])
        self.check_access("write")
        shifts = self.filtered(lambda shift: shift.state != target)
        if any(shift.state not in previous for shift in shifts):
            raise UserError(_("Trạng thái ca đã thay đổi. Hãy tải lại lịch."))
        if target == "done" and any(shift.end_at > fields.Datetime.now() for shift in shifts):
            raise UserError(_("Ca chưa kết thúc. Hãy hoàn tất sau giờ kết thúc ca."))
        if shifts:
            super(Shift, shifts).write({"state": target})
        return shifts

    def action_publish(self):
        shifts = self._change_planning_state({"new"}, "ready")
        for shift in shifts:
            employee_user = shift.sudo().employee_id.user_id
            if not employee_user.active or shift.company_id not in employee_user.company_ids:
                continue
            localized = shift.with_context(tz=employee_user.tz or "Asia/Ho_Chi_Minh")
            start, end = (fields.Datetime.context_timestamp(localized, stamp).strftime("%d/%m/%Y %H:%M")
                          for stamp in (shift.start_at, shift.end_at))
            self.env["mail.thread"].with_context(mail_notify_force_send=False).message_notify(
                model=self._name, res_id=shift.id, partner_ids=employee_user.partner_id.ids,
                subject=_("Lịch ca đã được công bố"),
                body=Markup("<p>%s</p><p>%s · %s – %s</p>") % (
                    shift.name, shift.company_id.display_name, start, end),
            )
        return True

    def action_complete(self):
        self._change_planning_state({"ready"}, "done")
        return True

    def action_cancel(self):
        self._change_planning_state({"new", "ready"}, "cancel")
        return True

    @api.depends("start_at", "end_at")
    def _compute_allocated_hours(self):
        for s in self:
            s.allocated_hours = (s.end_at - s.start_at).total_seconds() / 3600 \
                if s.start_at and s.end_at and s.end_at > s.start_at else 0

    @api.onchange("template_id")
    def _onchange_template(self):
        t = self.template_id
        if not t:
            return
        tz = pytz.timezone(self.env.user.tz or "Asia/Ho_Chi_Minh")
        day = (pytz.utc.localize(self.start_at).astimezone(tz).date() if self.start_at
               else fields.Date.context_today(self))
        local = tz.localize(datetime.combine(day, time()) + timedelta(hours=t.start_hour))
        self.start_at = local.astimezone(pytz.utc).replace(tzinfo=None)
        self.end_at = self.start_at + timedelta(hours=t.duration)
        self.role_id = t.role_id or self.role_id
        if not self.name:
            self.name = t.name


class AppointmentType(models.Model):
    _name = "hutieu.appointment.type"
    _description = "Loại lịch hẹn"
    _order = "sequence, id"

    name = fields.Char("Loại lịch hẹn", required=True, translate=True)
    sequence = fields.Integer(default=10)
    active = fields.Boolean(default=True)
    color = fields.Integer("Màu")
    duration = fields.Float("Thời lượng (giờ)", required=True, default=1.0)
    use_table = fields.Boolean("Cần chọn bàn", help="Đặt bàn cho khách. Bỏ chọn nếu là cuộc hẹn với nhân viên.")
    description = fields.Text("Mô tả")
    appointment_ids = fields.One2many("hutieu.appointment", "appointment_type_id", string="Lịch hẹn")
    upcoming_count = fields.Integer("Sắp tới", compute="_compute_upcoming_count")

    def _compute_upcoming_count(self):
        data = {t.id: n for t, n in self.env["hutieu.appointment"]._read_group(
            [("appointment_type_id", "in", self.ids), ("start_at", ">=", fields.Datetime.now()),
             ("state", "!=", "cancel")], ["appointment_type_id"], ["__count"])}
        for t in self:
            t.upcoming_count = data.get(t.id, 0)

    def action_view_appointments(self):
        self.ensure_one()
        action = self.env["ir.actions.act_window"]._for_xml_id("hutieu_operations.action_appointment")
        action.update(name=self.name, domain=[("appointment_type_id", "=", self.id), ("state", "!=", "cancel")],
                      context={"default_appointment_type_id": self.id})
        return action


class Appointment(models.Model):
    _inherit = "hutieu.appointment"

    appointment_type_id = fields.Many2one("hutieu.appointment.type", "Loại lịch hẹn", index=True)
    color = fields.Integer(related="appointment_type_id.color", string="Màu")

    @api.onchange("appointment_type_id", "start_at")
    def _onchange_type_duration(self):
        if self.appointment_type_id and self.start_at:
            self.end_at = self.start_at + timedelta(hours=self.appointment_type_id.duration)
