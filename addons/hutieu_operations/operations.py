from uuid import uuid4

from odoo import api, fields, models
from odoo.exceptions import ValidationError


class Operation(models.AbstractModel):
    _name = "hutieu.operation"
    _description = "Công việc của quán"
    _check_company_auto = True
    _order = "id desc"

    name = fields.Char("Tiêu đề", required=True)
    company_id = fields.Many2one("res.company", default=lambda self: self.env.company, required=True)
    employee_id = fields.Many2one("hr.employee", "Phụ trách", check_company=True, ondelete="restrict")
    notes = fields.Text("Ghi chú")
    revision = fields.Char(readonly=True, copy=False, default=lambda self: str(uuid4()))

    @api.constrains("name")
    def _valid_name(self):
        if any(not (record.name or "").strip() for record in self):
            raise ValidationError("Hãy nhập tiêu đề.")

    def write(self, vals):
        if "revision" in vals:
            self.check_access("write")
            self.lock_for_update(allow_referencing=True)
            self.invalidate_recordset(["revision"])
            if any(record.revision != vals["revision"] for record in self):
                raise ValidationError("Dữ liệu đã thay đổi trên thiết bị khác. Hãy tải lại trước khi sửa.")
        return super().write(dict(vals, revision=str(uuid4())))


class Ticket(models.Model):
    _name = "hutieu.ticket"
    _inherit = ["hutieu.operation", "mail.thread", "mail.activity.mixin"]
    _description = "Phiếu hỗ trợ"
    _order = "priority desc, id desc"

    priority = fields.Selection([("0", "Thường"), ("1", "Cao"), ("2", "Khẩn")],
                                string="Ưu tiên", required=True, default="0", tracking=True)
    state = fields.Selection([("new", "Mới"), ("doing", "Đang xử lý"), ("done", "Đã xử lý"),
                              ("cancel", "Đã hủy")], string="Trạng thái", default="new",
                             required=True, group_expand=True)
    resolution = fields.Text("Cách giải quyết")
    deadline = fields.Date("Hạn xử lý")

    @api.model
    def mobile_options(self):
        self.check_access("read")
        company = self.env.company
        planning_companies = company | self.env.user.company_ids
        booking = self.env["hutieu.appointment"].has_access("read")
        employees = self.env["hr.employee.public"].search([("company_id", "=", company.id)])
        tables = self.env["restaurant.table"].search([
            ("floor_id.pos_config_ids.company_id", "=", company.id), ("floor_id.active", "=", True),
        ]) if booking else []
        # One definition for the responsive Odoo dashboard and both Flutter clients.
        tabs = {}
        for key, title, extra in [
            ("ticket", "Helpdesk", ["priority", "deadline", "resolution"]),
            ("shift", "Kế hoạch", ["company_id", "start_at", "end_at"]),
            ("appointment", "Lịch hẹn", ["start_at", "end_at", "phone", "guests", "table_id"]),
        ]:
            if key == "appointment" and not booking:
                continue
            model = self.env[f"hutieu.{key}"]
            tabs[key] = {
                "title": title,
                "fields": ["name", "state", "employee_id", "notes", "revision", *extra],
                "states": dict(model._fields["state"]._description_selection(self.env)),
            }
        return {
            "tabs": tabs,
            "priority": dict(self._fields["priority"]._description_selection(self.env)),
            "colors": {
                "new": ["#ffedc2", "#754800"], "ready": ["#d9ebff", "#144b87"],
                "doing": ["#d9ebff", "#144b87"], "done": ["#d5f3e4", "#104f42"],
                "cancel": ["#ebedef", "#49525b"],
            },
            "company": company.id, "booking": booking,
            "planning_companies": [{"id": branch.id, "name": branch.name} for branch in planning_companies],
            "plan": self.env["hutieu.shift"].has_access("create"),
            "employees": [{"id": e.id, "name": e.name} for e in employees],
            "tables": [{"id": t.id, "name": t.display_name, "seats": t.seats} for t in tables],
        }


class Scheduled(models.AbstractModel):
    _name = "hutieu.scheduled"
    _inherit = "hutieu.operation"
    _description = "Lịch vận hành"
    _order = "start_at, id"

    start_at = fields.Datetime("Bắt đầu", required=True, index=True)
    end_at = fields.Datetime("Kết thúc", required=True)

    @api.constrains("start_at", "end_at")
    def _valid_time(self):
        if any(r.end_at <= r.start_at for r in self):
            raise ValidationError("Giờ kết thúc phải sau giờ bắt đầu.")


class Shift(models.Model):
    _name = "hutieu.shift"
    _inherit = "hutieu.scheduled"
    _description = "Kế hoạch làm việc"

    employee_id = fields.Many2one(required=True)
    state = fields.Selection([("new", "Nháp"), ("ready", "Đã công bố"), ("done", "Hoàn tất"),
                              ("cancel", "Đã hủy")], string="Trạng thái", default="new", required=True)
    # PostgreSQL serializes conflicting reservations, including two simultaneous RPCs.
    # Half-open intervals let the next shift start exactly as the last one ends.
    _no_overlap = models.Constraint("""
        EXCLUDE USING gist (int8range(employee_id, employee_id, '[]') WITH &&,
                            tsrange(start_at, GREATEST(start_at, end_at)) WITH &&)
        WHERE (state != 'cancel')
    """, "Nhân viên đã có ca trong khoảng thời gian này.")


class Appointment(models.Model):
    _name = "hutieu.appointment"
    _inherit = "hutieu.scheduled"
    _description = "Lịch hẹn và đặt bàn"

    state = fields.Selection([("new", "Chờ xác nhận"), ("ready", "Đã xác nhận"), ("done", "Đã đến"),
                              ("cancel", "Đã hủy")], string="Trạng thái", default="new", required=True)
    phone = fields.Char("Điện thoại")
    guests = fields.Integer("Số khách", default=1, required=True)
    table_id = fields.Many2one("restaurant.table", "Bàn", ondelete="restrict")
    _table_slot = models.Constraint("""
        EXCLUDE USING gist (int8range(table_id, table_id, '[]') WITH &&,
                            tsrange(start_at, GREATEST(start_at, end_at)) WITH &&)
        WHERE (state != 'cancel' AND table_id IS NOT NULL)
    """, "Bàn này đã được đặt trong khoảng thời gian đã chọn.")
    _meeting_slot = models.Constraint("""
        EXCLUDE USING gist (int8range(employee_id, employee_id, '[]') WITH &&,
                            tsrange(start_at, GREATEST(start_at, end_at)) WITH &&)
        WHERE (state != 'cancel' AND table_id IS NULL AND employee_id IS NOT NULL)
    """, "Nhân viên đã có lịch hẹn riêng trong khoảng thời gian này.")

    @api.constrains("guests", "table_id", "employee_id", "company_id", "state")
    def _check_booking(self):
        for r in self:
            if r.state == "cancel":
                continue
            if r.guests < 1:
                raise ValidationError("Số khách phải lớn hơn 0.")
            if not r.table_id and not r.employee_id:
                raise ValidationError("Chọn bàn hoặc nhân viên tiếp khách.")
            if r.table_id:
                floor = r.table_id.floor_id
                if not r.table_id.active or not floor.active or r.company_id not in floor.pos_config_ids.company_id:
                    raise ValidationError("Bàn không thuộc quầy đang hoạt động của công ty.")
                if r.table_id.seats and r.guests > r.table_id.seats:
                    raise ValidationError("Số khách vượt quá số chỗ của bàn.")

