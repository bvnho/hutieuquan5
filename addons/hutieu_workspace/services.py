import logging
from math import isfinite

from dateutil.relativedelta import relativedelta

from odoo import Command, api, fields, models
from odoo.exceptions import UserError, ValidationError

_logger = logging.getLogger(__name__)


class CustomerWorkspace(models.AbstractModel):
    _name = "hutieu.customer.workspace"
    _inherit = "hutieu.workspace.item"
    _description = "Công việc có khách hàng"

    partner_id = fields.Many2one("res.partner", "Khách hàng", required=True, check_company=True, ondelete="restrict")

    @api.model
    def _relation_domain(self, field):
        if field == "partner_id":
            return [("company_id", "in", [False, self.env.company.id])]
        return super()._relation_domain(field)

    def _draft_invoice(self, product, description, price, quantity, day):
        return self.env["account.move"].sudo().with_company(self.company_id).with_context(
            {}, allowed_company_ids=self.company_id.ids,
        ).create({
            "move_type": "out_invoice",
            "company_id": self.company_id.id,
            "currency_id": self.company_id.currency_id.id,
            "partner_id": self.partner_id.id,
            "invoice_date": day,
            "invoice_origin": self.name,
            "invoice_line_ids": [Command.create({
                "product_id": product.id,
                "name": description,
                "quantity": quantity,
                "price_unit": price,
            })],
        })


class FieldJob(models.Model):
    _name = "hutieu.field.job"
    _inherit = "hutieu.customer.workspace"
    _description = "Công việc tại hiện trường"
    _check_company_auto = True

    employee_id = fields.Many2one("hr.employee", "Kỹ thuật viên", required=True, check_company=True,
                                 ondelete="restrict")
    visit_on = fields.Date("Ngày hẹn", required=True, default=fields.Date.context_today)
    address = fields.Char("Địa chỉ thực hiện", size=250, required=True)
    contact = fields.Char("Liên hệ tại chỗ", size=120)
    scope = fields.Text("Nội dung công việc", required=True)
    result = fields.Text("Kết quả thực hiện")
    completed_at = fields.Datetime("Thời điểm hoàn tất (UTC)", readonly=True, copy=False)

    TITLE = "Dịch vụ hiện trường"
    STAGES = (("draft", "Bản nháp"), ("assigned", "Đã giao"), ("working", "Đang thực hiện"),
              ("done", "Hoàn tất"), ("cancelled", "Đã hủy"))
    ACTIONS = (("assign", "Giao việc", ("draft",), "assigned", True),
               ("start", "Bắt đầu công việc", ("assigned",), "working", False),
               ("finish", "Hoàn tất công việc", ("working",), "done", False),
               ("replan", "Trả về để xếp lịch", ("assigned",), "draft", True),
               ("cancel", "Hủy công việc", ("draft", "assigned"), "cancelled", True))
    EDIT_FIELDS = (("name", "Tên công việc"), ("partner_id", "Khách hàng", "relation"),
                   ("employee_id", "Kỹ thuật viên", "relation"), ("visit_on", "Ngày hẹn", "date"),
                   ("address", "Địa chỉ thực hiện"), ("contact", "Liên hệ tại chỗ"),
                   ("scope", "Nội dung công việc", "long"), ("result", "Kết quả thực hiện", "long"))
    VIEW_FIELDS = (("completed_at", "Thời điểm hoàn tất (UTC)"),)

    @api.model
    def _relation_domain(self, field):
        domain = super()._relation_domain(field)
        if field == "employee_id":
            groups = [self.env.ref("hutieu_shop.group_hutieu_cashier").id,
                      self.env.ref("hutieu_shop.group_hutieu_kitchen").id]
            domain += [("user_id.active", "=", True), ("user_id.all_group_ids", "in", groups)]
        return domain

    def _can_edit(self):
        return super()._can_edit() or self.state == "working"

    def _editable_fields(self):
        if self.state == "working":
            return tuple(f for f in self.EDIT_FIELDS if f[0] == "result")
        return self.EDIT_FIELDS

    def _before_action(self, key):
        if key == "assign":
            user = self.employee_id.sudo().user_id
            if not user.active or not any(user.has_group(group) for group in (
                "hutieu_shop.group_hutieu_cashier", "hutieu_shop.group_hutieu_kitchen",
            )):
                raise ValidationError("Kỹ thuật viên cần tài khoản đang hoạt động có quyền vào Không gian nội bộ.")
        if key == "finish":
            if not (self.result or "").strip():
                raise ValidationError("Ghi kết quả thực hiện trước khi hoàn tất.")
            return {"completed_at": fields.Datetime.now()}
        return {}


class Subscription(models.Model):
    _name = "hutieu.subscription"
    _inherit = "hutieu.customer.workspace"
    _description = "Gói thuê bao của khách hàng"
    _check_company_auto = True

    product_id = fields.Many2one("product.product", "Dịch vụ", required=True, check_company=True, ondelete="restrict")
    amount = fields.Float("Phí mỗi kỳ", digits="Product Price", required=True)
    interval = fields.Selection([("1", "Hàng tháng"), ("3", "Hàng quý"), ("12", "Hàng năm")],
                                "Chu kỳ", required=True, default="1")
    start_on = fields.Date("Ngày bắt đầu", required=True, default=fields.Date.context_today)
    next_invoice_on = fields.Date("Ngày lập kỳ tiếp theo", readonly=True, copy=False, index=True)
    billed_count = fields.Integer("Số kỳ đã lập", readonly=True, copy=False)
    last_invoice_id = fields.Many2one("account.move", "Hóa đơn gần nhất", readonly=True, copy=False,
                                      check_company=True, ondelete="restrict")
    billing_error = fields.Char("Lỗi lập hóa đơn", readonly=True, copy=False)

    TITLE = "Thuê bao"
    STAGES = (("draft", "Bản nháp"), ("active", "Đang hoạt động"), ("paused", "Tạm dừng"), ("ended", "Đã kết thúc"))
    ACTIONS = (("activate", "Kích hoạt", ("draft",), "active", True),
               ("bill", "Lập hóa đơn kỳ đến hạn", ("active",), "active", True),
               ("pause", "Tạm dừng", ("active",), "paused", True),
               ("resume", "Tiếp tục", ("paused",), "active", True),
               ("end", "Kết thúc thuê bao", ("draft", "active", "paused"), "ended", True))
    EDIT_FIELDS = (("name", "Tên thuê bao"), ("partner_id", "Khách hàng", "relation"), ("product_id", "Dịch vụ", "relation"),
                   ("start_on", "Ngày bắt đầu", "date"), ("interval", "Chu kỳ", "select"),
                   ("amount", "Phí mỗi kỳ theo tiền tệ công ty", "decimal"))
    VIEW_FIELDS = (("next_invoice_on", "Ngày lập kỳ tiếp theo", "date"), ("billed_count", "Số kỳ đã lập"),
                   ("last_invoice_id", "Hóa đơn gần nhất", "relation"), ("billing_error", "Lỗi lập hóa đơn"))

    @api.model
    def _relation_domain(self, field):
        if field == "product_id":
            return [("company_id", "in", [False, self.env.company.id]), ("sale_ok", "=", True), ("type", "=", "service")]
        return super()._relation_domain(field)

    @api.constrains("amount", "product_id")
    def _check_terms(self):
        for record in self:
            if not isfinite(record.amount) or record.amount <= 0:
                raise ValidationError("Phí mỗi kỳ phải lớn hơn 0.")
            product = record.product_id.sudo()
            if not product.sale_ok or product.type != "service":
                raise ValidationError("Chọn sản phẩm dịch vụ có thể bán.")

    def _action_allowed(self, action):
        return super()._action_allowed(action) and (action[0] != "bill" or (
            self.next_invoice_on and self.next_invoice_on <= fields.Date.context_today(self)
        ))

    def _before_action(self, key):
        if key == "activate":
            return {"next_invoice_on": self.start_on}
        if key == "bill":
            return self._bill_period()
        return {}

    def _bill_period(self):
        today = fields.Date.context_today(self)
        if self.state != "active" or not self.next_invoice_on or self.next_invoice_on > today:
            raise ValidationError("Thuê bao chưa đến kỳ lập hóa đơn.")
        start = self.next_invoice_on
        next_count = self.billed_count + 1
        next_on = self.start_on + relativedelta(months=int(self.interval) * next_count)
        end = next_on - relativedelta(days=1)
        invoice = self._draft_invoice(self.product_id, f"{self.name} · {start:%d/%m/%Y} đến {end:%d/%m/%Y}",
                                      self.amount, 1, today)
        return {"next_invoice_on": next_on, "billed_count": next_count,
                "last_invoice_id": invoice.id, "billing_error": False}

    @api.model
    def _cron_bill_due(self):
        records = self.sudo().search([
            ("state", "=", "active"),
            ("next_invoice_on", "<=", fields.Date.context_today(self)),
        ], order="write_date asc, id asc", limit=50)
        for record in records:
            record = record.try_lock_for_update()
            if not record:
                continue
            record.invalidate_recordset()
            record = record.with_company(record.company_id)
            if record.state != "active" or not record.next_invoice_on or record.next_invoice_on > fields.Date.context_today(record):
                continue
            try:
                with self.env.cr.savepoint():
                    record._write_transition(record._bill_period())
            except UserError as exc:
                _logger.warning("Unable to bill subscription %s: %s", record.id, exc)
                record._write_transition({"billing_error": str(exc)})


class Rental(models.Model):
    _name = "hutieu.rental"
    _inherit = "hutieu.customer.workspace"
    _description = "Lịch cho thuê thiết bị theo số sê-ri"
    _check_company_auto = True

    lot_id = fields.Many2one("stock.lot", "Thiết bị / Số sê-ri", required=True, check_company=True, ondelete="restrict")
    start_on = fields.Date("Ngày giao dự kiến", required=True, default=fields.Date.context_today)
    end_on = fields.Date("Ngày trả dự kiến", required=True, default=fields.Date.context_today)
    daily_rate = fields.Float("Giá thuê mỗi ngày", digits="Product Price", required=True)
    notes = fields.Text("Ghi chú")
    picked_at = fields.Datetime("Thời điểm giao (UTC)", readonly=True, copy=False)
    returned_at = fields.Datetime("Thời điểm trả (UTC)", readonly=True, copy=False)
    invoice_id = fields.Many2one("account.move", "Hóa đơn tiền thuê", readonly=True, copy=False,
                                 check_company=True, ondelete="restrict")

    _valid_dates = models.Constraint("CHECK (end_on >= start_on)", "Ngày trả phải cùng ngày hoặc sau ngày giao.")
    _overlap = models.Constraint(
        """EXCLUDE USING gist (
               int8range(lot_id::bigint, lot_id::bigint, '[]') WITH &&,
               daterange(start_on, end_on, '[]') WITH &&
           ) WHERE (state IN ('reserved', 'out'))""",
        "Thiết bị đã được giữ hoặc đang cho thuê trong khoảng ngày này.",
    )
    _single_pickup = models.UniqueIndex(
        "(lot_id) WHERE state = 'out'", "Thiết bị đang được giao cho khách ở phiếu khác.",
    )

    TITLE = "Cho thuê"
    STAGES = (("draft", "Bản nháp"), ("reserved", "Đã giữ chỗ"), ("out", "Đã giao"),
              ("returned", "Đã trả"), ("cancelled", "Đã hủy"))
    ACTIONS = (("reserve", "Giữ chỗ", ("draft",), "reserved", True),
               ("pickup", "Xác nhận giao", ("reserved",), "out", True),
               ("return", "Xác nhận trả", ("out",), "returned", True),
               ("invoice", "Lập hóa đơn tiền thuê", ("returned",), "returned", True),
               ("cancel", "Hủy đặt thuê", ("draft", "reserved"), "cancelled", True))
    EDIT_FIELDS = (("name", "Tên lượt thuê"), ("partner_id", "Khách hàng", "relation"),
                   ("lot_id", "Thiết bị / Số sê-ri", "relation"), ("start_on", "Ngày giao dự kiến", "date"),
                   ("end_on", "Ngày trả dự kiến", "date"), ("daily_rate", "Giá mỗi ngày theo tiền tệ công ty", "decimal"),
                   ("notes", "Ghi chú", "long"))
    VIEW_FIELDS = (("picked_at", "Thời điểm giao (UTC)"), ("returned_at", "Thời điểm trả (UTC)"),
                   ("invoice_id", "Hóa đơn tiền thuê", "relation"))

    @api.model
    def _relation_domain(self, field):
        if field == "lot_id":
            return [("company_id", "=", self.env.company.id), ("product_id.tracking", "=", "serial"),
                    ("product_id.sale_ok", "=", True)]
        return super()._relation_domain(field)

    @api.constrains("lot_id", "daily_rate")
    def _check_equipment(self):
        for record in self:
            product = record.lot_id.sudo().product_id
            if record.lot_id.sudo().company_id != record.company_id or product.tracking != "serial" or not product.sale_ok:
                raise ValidationError("Chọn số sê-ri thuộc công ty hiện tại cho sản phẩm có thể bán.")
            if not isfinite(record.daily_rate) or record.daily_rate <= 0:
                raise ValidationError("Giá thuê phải lớn hơn 0.")

    def _action_allowed(self, action):
        return super()._action_allowed(action) and (action[0] != "invoice" or not self.invoice_id)

    def _before_action(self, key):
        if key == "pickup":
            if not self.start_on <= fields.Date.context_today(self) <= self.end_on:
                raise ValidationError("Ngày giao thực tế cần nằm trong kỳ thuê đã đặt.")
            return {"picked_at": fields.Datetime.now()}
        if key == "return":
            return {"returned_at": fields.Datetime.now()}
        if key == "invoice":
            days = (self.end_on - self.start_on).days + 1
            label = f"{self.name} · {self.lot_id.sudo().name} · {days} ngày theo lịch đặt"
            invoice = self._draft_invoice(self.lot_id.sudo().product_id, label, self.daily_rate, days,
                                          fields.Date.context_today(self))
            return {"invoice_id": invoice.id}
        return {}
