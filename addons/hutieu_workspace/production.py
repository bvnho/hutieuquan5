from hashlib import sha256
from math import isfinite

from odoo import api, fields, models
from odoo.exceptions import ValidationError


class EngineeringChange(models.Model):
    _name = "hutieu.engineering.change"
    _inherit = "hutieu.workspace.item"
    _description = "Đề nghị thay đổi định mức sản phẩm"
    _check_company_auto = True

    bom_id = fields.Many2one("mrp.bom", "Định mức hiện tại", required=True, check_company=True, ondelete="restrict")
    component_id = fields.Many2one("product.product", "Thành phần", required=True, check_company=True, ondelete="restrict")
    operation = fields.Selection([("add", "Thêm"), ("update", "Đổi định lượng"), ("remove", "Bỏ thành phần")],
                                 "Thay đổi", required=True, default="update")
    quantity = fields.Float("Định lượng mới", digits="Product Unit")
    reason = fields.Text("Lý do thay đổi", required=True)
    approved_signature = fields.Char(copy=False)
    revised_bom_id = fields.Many2one("mrp.bom", "Định mức mới", readonly=True, copy=False,
                                    check_company=True, ondelete="restrict")
    applied_at = fields.Datetime("Thời điểm áp dụng (UTC)", readonly=True, copy=False)

    TITLE = "PLM"
    STAGES = (("draft", "Bản nháp"), ("review", "Chờ duyệt"), ("approved", "Đã duyệt"),
              ("applied", "Đã áp dụng"), ("cancelled", "Đã hủy"))
    ACTIONS = (("submit", "Gửi duyệt", ("draft",), "review", True),
               ("approve", "Duyệt thay đổi", ("review",), "approved", True),
               ("apply", "Áp dụng phiên bản mới", ("approved",), "applied", True),
               ("revise", "Trả về bản nháp", ("review", "approved"), "draft", True),
               ("cancel", "Hủy đề nghị", ("draft", "review", "approved"), "cancelled", True))
    EDIT_FIELDS = (("name", "Tên thay đổi"), ("bom_id", "Định mức hiện tại", "relation"),
                   ("operation", "Thay đổi", "select"), ("component_id", "Thành phần", "relation"),
                   ("quantity", "Định lượng mới (nếu thêm hoặc đổi)", "decimal"), ("reason", "Lý do thay đổi", "long"))
    VIEW_FIELDS = (("revised_bom_id", "Định mức mới", "relation"), ("applied_at", "Thời điểm áp dụng (UTC)"))

    @api.model
    def _relation_domain(self, field):
        if field == "component_id":
            return [("company_id", "in", [False, self.env.company.id])]
        return super()._relation_domain(field)

    def _validate_change(self, bom):
        if not bom.active or bom.company_id != self.company_id:
            raise ValidationError("Chọn định mức đang hoạt động của công ty hiện tại.")
        lines = bom.bom_line_ids.filtered(lambda row: row.product_id == self.component_id)
        if self.operation == "add" and lines:
            raise ValidationError("Thành phần đã có trong định mức. Dùng Đổi định lượng.")
        if self.operation != "add" and len(lines) != 1:
            raise ValidationError("Thành phần cần xuất hiện đúng một lần trong định mức.")
        if self.operation != "remove" and (not isfinite(self.quantity) or self.quantity <= 0):
            raise ValidationError("Định lượng mới phải lớn hơn 0.")
        if self.operation == "update" and lines.product_uom_id.compare(lines.product_qty, self.quantity) == 0:
            raise ValidationError("Định lượng mới phải khác định lượng hiện tại.")
        if self.operation == "remove" and len(bom.bom_line_ids) == 1:
            raise ValidationError("Định mức cần giữ ít nhất một thành phần.")

    def _before_action(self, key):
        if key == "revise":
            return {"approved_signature": False}
        if key not in ("submit", "approve", "apply"):
            return {}
        bom = self.bom_id.sudo()
        bom.lock_for_update()
        bom.invalidate_recordset()
        self._validate_change(bom)
        if key == "submit":
            return {}
        related = (bom, bom.bom_line_ids, bom.operation_ids, bom.byproduct_ids)
        snapshot = [(rows._name, tuple((line.id, line.write_date) for line in rows.sorted("id"))) for rows in related]
        signature = sha256(repr(snapshot).encode()).hexdigest()
        if key == "approve":
            return {"approved_signature": signature}
        if self.approved_signature != signature:
            raise ValidationError("Định mức đã thay đổi sau khi duyệt. Trả về bản nháp để duyệt lại.")
        for rows in related[1:]:
            rows.lock_for_update()
        new_bom = bom.copy({"code": f"{bom.code or bom.id} / PLM-{self.id}"})
        copied_line = new_bom.bom_line_ids.filtered(lambda row: row.product_id == self.component_id)
        if self.operation == "add":
            self.env["mrp.bom.line"].sudo().create({
                "bom_id": new_bom.id, "product_id": self.component_id.id,
                "product_uom_id": self.component_id.uom_id.id, "product_qty": self.quantity,
            })
        elif self.operation == "update":
            copied_line.product_qty = self.quantity
        else:
            copied_line.unlink()
        bom.active = False
        return {"revised_bom_id": new_bom.id, "applied_at": fields.Datetime.now()}


class FloorJob(models.Model):
    _name = "hutieu.floor.job"
    _inherit = "hutieu.workspace.item"
    _description = "Phân công công đoạn sản xuất"
    _check_company_auto = True

    workorder_id = fields.Many2one("mrp.workorder", "Công đoạn Odoo", required=True, check_company=True,
                                  ondelete="restrict")
    employee_id = fields.Many2one("hr.employee", "Người phụ trách", required=True, check_company=True,
                                 ondelete="restrict")
    instruction = fields.Text("Hướng dẫn")
    result = fields.Text("Ghi nhận thực hiện")
    production_id = fields.Many2one(related="workorder_id.production_id")
    _unique_workorder = models.Constraint("UNIQUE(workorder_id)", "Công đoạn này đã có phiếu phân công.")

    TITLE = "Điều hành sản xuất"
    STAGES = (("draft", "Chờ bắt đầu"), ("running", "Đang thực hiện"), ("paused", "Tạm dừng"),
              ("done", "Hoàn tất"), ("cancelled", "Đã hủy"))
    ACTIONS = (("start", "Bắt đầu", ("draft", "paused"), "running", False),
               ("pause", "Tạm dừng", ("running",), "paused", False),
               ("finish", "Hoàn tất công đoạn", ("running",), "done", False),
               ("sync_done", "Ghi nhận đã hoàn tất trên Odoo", ("draft", "paused", "running"), "done", False),
               ("sync_cancel", "Ghi nhận đã hủy trên Odoo", ("draft", "paused", "running"), "cancelled", False))
    EDIT_FIELDS = (("name", "Tên công đoạn phân công"), ("workorder_id", "Công đoạn Odoo", "relation"),
                   ("employee_id", "Người phụ trách", "relation"), ("instruction", "Hướng dẫn", "long"),
                   ("result", "Ghi nhận thực hiện", "long"))
    VIEW_FIELDS = (("production_id", "Lệnh sản xuất", "relation"),)

    @api.model
    def _relation_domain(self, field):
        domain = super()._relation_domain(field)
        if field == "workorder_id":
            domain += [("state", "not in", ["done", "cancel"])]
        if field == "employee_id":
            kitchen = self.env.ref("hutieu_shop.group_hutieu_kitchen")
            domain += [("user_id.active", "=", True), ("user_id.all_group_ids", "in", kitchen.ids)]
        return domain

    @api.constrains("employee_id")
    def _check_operator(self):
        for job in self:
            user = job.employee_id.sudo().user_id
            if not user.active or not user.has_group("hutieu_shop.group_hutieu_kitchen"):
                raise ValidationError("Chọn người phụ trách có tài khoản đang hoạt động với quyền Bếp.")

    def _can_edit(self):
        return (self.state == "draft" and self._manager()) or self.state in ("running", "paused")

    def _editable_fields(self):
        if self.state in ("running", "paused"):
            return tuple(f for f in self.EDIT_FIELDS if f[0] == "result")
        return self.EDIT_FIELDS

    def _action_allowed(self, action):
        if not super()._action_allowed(action):
            return False
        order = self.workorder_id.sudo()
        if order.state in ("done", "cancel"):
            return action[0] == ("sync_done" if order.state == "done" else "sync_cancel")
        if action[0].startswith("sync_"):
            return False
        if action[0] == "start":
            return order.state in ("ready", "progress")
        return order.state == "progress"

    def _before_action(self, key):
        order = self.workorder_id.sudo()
        order.lock_for_update()
        order.invalidate_recordset(["state"])
        if order.company_id != self.company_id:
            raise ValidationError("Chọn công đoạn của công ty hiện tại.")
        if key in ("sync_done", "sync_cancel"):
            if order.state != ("done" if key == "sync_done" else "cancel"):
                raise ValidationError("Trạng thái công đoạn đã thay đổi. Tải lại phiếu.")
            return {}
        if key == "start":
            if order.state not in ("ready", "progress"):
                raise ValidationError("Công đoạn chưa sẵn sàng trên Odoo.")
            order.button_start()
        elif key == "pause":
            if order.state != "progress":
                raise ValidationError("Công đoạn không còn đang chạy trên Odoo.")
            order.end_all()
        elif key == "finish":
            if order.state != "progress":
                raise ValidationError("Công đoạn không còn đang chạy trên Odoo.")
            if self.env["hutieu.quality"].sudo().search_count([
                ("company_id", "=", self.company_id.id), ("production_id", "=", order.production_id.id),
                ("state", "in", ["draft", "fail"]),
            ], limit=1):
                raise ValidationError("Lệnh sản xuất còn phiếu chất lượng chờ kiểm tra hoặc chưa xử lý.")
            order.action_mark_as_done()
        return {}
