from datetime import datetime, time, timedelta
from math import isfinite

from odoo import api, fields, models
from odoo.exceptions import ValidationError

from .workspace import SHOP_TIME_OFFSET


class ProductionPlan(models.Model):
    _name = "hutieu.mps.plan"
    _inherit = "hutieu.workspace.item"
    _description = "Kế hoạch sản xuất theo tuần"
    _check_company_auto = True

    warehouse_id = fields.Many2one("stock.warehouse", "Kho", required=True, check_company=True, ondelete="restrict")
    product_id = fields.Many2one("product.product", "Thành phẩm", required=True, check_company=True, ondelete="restrict")
    week_on = fields.Date("Thứ hai đầu tuần", required=True, default=lambda self: self._mps_monday())
    forecast = fields.Float("Nhu cầu dự báo (đơn vị sản phẩm)", digits="Product Unit")
    buffer = fields.Float("Tồn mục tiêu cuối tuần", digits="Product Unit")
    opening_qty = fields.Float("Tồn dự kiến đầu tuần", digits="Product Unit", readonly=True)
    incoming_qty = fields.Float("Nhập đã xác nhận trong tuần", digits="Product Unit", readonly=True)
    outgoing_qty = fields.Float("Xuất đã xác nhận trong tuần", digits="Product Unit", readonly=True)
    suggested_qty = fields.Float("Số lượng đề xuất sản xuất", digits="Product Unit", readonly=True)
    computed_at = fields.Datetime("Tính gần nhất", readonly=True, copy=False)
    production_id = fields.Many2one("mrp.production", "Lệnh sản xuất nháp", readonly=True, copy=False,
                                   check_company=True, ondelete="restrict")
    _unique_week = models.UniqueIndex(
        "(company_id, warehouse_id, product_id, week_on) WHERE state != 'cancelled'",
        "Kho và thành phẩm này đã có kế hoạch trong tuần.",
    )

    TITLE = "Kế hoạch sản xuất tổng thể"
    STAGES = (("draft", "Bản nháp"), ("planned", "Đã có lệnh sản xuất"), ("cancelled", "Đã hủy"))
    ACTIONS = (("calculate", "Tính kế hoạch", ("draft",), "draft", True),
               ("make", "Tạo lệnh sản xuất nháp", ("draft",), "planned", True),
               ("cancel", "Hủy kế hoạch", ("draft",), "cancelled", True))
    EDIT_FIELDS = (("name", "Tên kế hoạch"), ("warehouse_id", "Kho", "relation"), ("product_id", "Thành phẩm", "relation"),
                   ("week_on", "Thứ hai đầu tuần", "date"), ("forecast", "Nhu cầu dự báo (đơn vị sản phẩm)", "decimal"),
                   ("buffer", "Tồn mục tiêu cuối tuần", "decimal"))
    VIEW_FIELDS = (("opening_qty", "Tồn dự kiến đầu tuần", "decimal"), ("incoming_qty", "Nhập đã xác nhận trong tuần", "decimal"),
                   ("outgoing_qty", "Xuất đã xác nhận trong tuần", "decimal"), ("suggested_qty", "Số lượng đề xuất sản xuất", "decimal"),
                   ("computed_at", "Tính gần nhất (giờ Việt Nam)", "datetime"), ("production_id", "Lệnh sản xuất nháp", "relation"))

    @api.model
    def _mps_monday(self):
        today = fields.Date.context_today(self.with_context(tz="Asia/Ho_Chi_Minh"))
        return today - timedelta(days=today.weekday())

    @api.model
    def _relation_domain(self, field):
        if field == "product_id":
            return [("company_id", "in", [False, self.env.company.id]), ("is_storable", "=", True)]
        return super()._relation_domain(field)

    @api.constrains("week_on", "forecast", "buffer", "product_id")
    def _check_plan(self):
        for plan in self:
            if plan.week_on.weekday():
                raise ValidationError("Ngày đầu tuần phải là thứ Hai.")
            if not all(isfinite(qty) and qty >= 0 for qty in (plan.forecast, plan.buffer)):
                raise ValidationError("Dự báo và tồn mục tiêu phải là số không âm.")
            if not plan.product_id.sudo().is_storable:
                raise ValidationError("Kế hoạch cần thành phẩm có theo dõi tồn kho.")

    def _calculate(self):
        if self.week_on < self._mps_monday():
            raise ValidationError("Chọn tuần hiện tại hoặc một tuần trong tương lai.")
        loc = self.env["stock.location"].sudo().search([
            ("id", "child_of", self.warehouse_id.view_location_id.id), ("usage", "=", "internal"),
        ])
        base = self.product_id.uom_id
        on_hand = sum(self.env["stock.quant"].sudo().search([
            ("product_id", "=", self.product_id.id), ("location_id", "in", loc.ids),
            ("company_id", "=", self.company_id.id),
        ]).mapped("quantity"))
        start = datetime.combine(self.week_on, time.min) - SHOP_TIME_OFFSET
        end = start + timedelta(days=7)
        moves = self.env["stock.move"].sudo().search([
            ("product_id", "=", self.product_id.id), ("company_id", "=", self.company_id.id),
            ("state", "in", ["waiting", "confirmed", "partially_available", "assigned"]), ("date", "<", end),
            "|", ("location_id", "in", loc.ids), ("location_dest_id", "in", loc.ids),
        ])
        incoming = outgoing = 0.0
        for move in moves:
            originates = move.location_id in loc
            arrives = move.location_dest_id in loc
            if originates == arrives:
                continue
            qty = move.product_uom._compute_quantity(move.product_uom_qty, base, round=False)
            if move.date < start and self.week_on > self._mps_monday():
                on_hand += qty if arrives else -qty
            elif arrives:
                incoming += qty
            else:
                outgoing += qty
        proposal = max(0.0, max(self.forecast, outgoing) + self.buffer - on_hand - incoming)
        return {"opening_qty": base.round(on_hand), "incoming_qty": base.round(incoming),
                "outgoing_qty": base.round(outgoing), "suggested_qty": base.round(proposal, rounding_method="UP"),
                "computed_at": fields.Datetime.now()}

    def _before_action(self, key):
        if key == "cancel":
            return {}
        snapshot = self._calculate()
        if key == "make":
            if self.production_id or snapshot["suggested_qty"] <= 0:
                raise ValidationError("Kế hoạch hiện không cần tạo thêm lệnh sản xuất.")
            picking = self.warehouse_id.manu_type_id
            if not picking:
                raise ValidationError("Kho chưa có loại hoạt động Sản xuất.")
            bom = self.env["mrp.bom"].sudo()._bom_find(self.product_id.sudo(), picking_type=picking,
                                                    company_id=self.company_id.id, bom_type="normal")[self.product_id]
            if not bom:
                raise ValidationError("Thành phẩm chưa có định mức sản xuất phù hợp.")
            production = self.env["mrp.production"].sudo().with_company(self.company_id).create({
                "origin": self.name, "company_id": self.company_id.id, "product_id": self.product_id.id,
                "product_qty": snapshot["suggested_qty"], "product_uom_id": self.product_id.uom_id.id,
                "bom_id": bom.id, "picking_type_id": picking.id,
                "date_start": max(fields.Datetime.now(), datetime.combine(self.week_on, time(hour=8)) - SHOP_TIME_OFFSET),
            })
            snapshot["production_id"] = production.id
        return snapshot
