from datetime import datetime, time
from math import isfinite

import pytz

from odoo import Command, api, fields, models
from odoo.exceptions import AccessError, UserError, ValidationError
from odoo.fields import Domain

MANAGER = "hutieu_shop.group_hutieu_manager"
BROTH_DOMAIN = [("hutieu_type", "=", "broth"), ("is_storable", "=", True), ("active", "=", True)]
INGREDIENT_DOMAIN = [("hutieu_type", "=", "ingredient"), ("is_storable", "=", True), ("active", "=", True)]


class HutieuBrothBatch(models.Model):
    """Một lần nấu nồi nước lèo tại một chi nhánh.

    Khi hoàn tất, tạo và hoàn thành một lệnh sản xuất (mrp.production):
    trừ kho nguyên liệu thực dùng, nhập kho số lít nước lèo nấu được.
    Các tô hủ tiếu bán qua POS là "kit" có dòng nước lèo, nên bán tô nào
    sẽ trừ nước lèo trong kho tô đó.
    """

    _name = "hutieu.broth.batch"
    _description = "Nồi nước lèo"
    _inherit = ["mail.thread"]
    _order = "date desc, id desc"
    _check_company_auto = True

    name = fields.Char("Mã nồi", default="Mới", readonly=True, copy=False)
    date = fields.Date("Ngày nấu", required=True, default=fields.Date.context_today, tracking=True)
    company_id = fields.Many2one("res.company", required=True, default=lambda self: self.env.company)
    warehouse_id = fields.Many2one(
        "stock.warehouse", "Chi nhánh", required=True, tracking=True, check_company=True,
        default=lambda self: self.env["stock.warehouse"].search([("company_id", "=", self.env.company.id)], limit=1),
    )
    user_id = fields.Many2one("res.users", "Người nấu", default=lambda self: self.env.user, tracking=True)
    product_id = fields.Many2one(
        "product.product", "Nước lèo", required=True, check_company=True,
        domain=BROTH_DOMAIN,
        default=lambda self: self.env["product.product"].search(BROTH_DOMAIN, limit=1),
    )
    uom_id = fields.Many2one(related="product_id.uom_id", string="Đơn vị")
    bom_id = fields.Many2one(
        "mrp.bom", "Công thức",
        domain="[('id', 'in', allowed_bom_ids)]",
        compute="_compute_bom_id", store=True, readonly=False, check_company=True,
    )
    product_tmpl_id = fields.Many2one(related="product_id.product_tmpl_id")
    allowed_bom_ids = fields.Many2many("mrp.bom", compute="_compute_allowed_bom_ids")
    qty_planned = fields.Float("Số lít dự kiến", digits="Product Unit", default=50.0)
    qty_cooked = fields.Float("Số lít nấu được", digits="Product Unit", tracking=True)
    line_ids = fields.One2many("hutieu.broth.batch.line", "batch_id", "Nguyên liệu đã dùng", copy=True)
    production_id = fields.Many2one("mrp.production", "Lệnh sản xuất", readonly=True, copy=False)
    state = fields.Selection(
        [("draft", "Đang chuẩn bị"), ("done", "Đã nấu xong"), ("cancel", "Đã hủy")],
        "Trạng thái", default="draft", required=True, tracking=True, copy=False,
    )
    currency_id = fields.Many2one(related="company_id.currency_id")
    cost_total = fields.Monetary("Tổng chi phí nguyên liệu", compute="_compute_cost", store=True, groups=MANAGER)
    cost_per_unit = fields.Monetary("Chi phí / lít", compute="_compute_cost", store=True, groups=MANAGER)
    qty_sold_day = fields.Float(
        "Lít đã bán trong ngày", digits="Product Unit", compute="_compute_qty_sold_day",
        help="Tổng nước lèo đã xuất cho khách (qua các tô bán ở POS) trong ngày nấu, tại chi nhánh này.",
    )
    qty_left_day = fields.Float(
        "Còn lại / hao hụt", digits="Product Unit", compute="_compute_qty_sold_day",
        help="Số lít nấu được trừ số lít đã bán trong ngày. Nếu trong ngày nấu nhiều nồi, "
             "số đã bán được tính chung cho cả ngày.",
    )
    note = fields.Text("Ghi chú")

    def _allowed_bom_domain(self):
        self.ensure_one()
        picking_type = self.warehouse_id.manu_type_id
        if not self.product_id or not self.company_id or not picking_type:
            return Domain.FALSE
        return self.env["mrp.bom"]._bom_find_domain(
            self.product_id, picking_type=picking_type,
            company_id=self.company_id.id, bom_type="normal",
        )

    @api.depends("product_id", "company_id", "warehouse_id.manu_type_id")
    def _compute_allowed_bom_ids(self):
        Bom = self.env["mrp.bom"]
        for batch in self:
            batch.allowed_bom_ids = Bom.search(batch._allowed_bom_domain()) if Bom.has_access("read") else Bom

    @api.depends("product_id", "company_id", "warehouse_id")
    def _compute_bom_id(self):
        for batch in self:
            batch.bom_id = self.env["mrp.bom"].search(
                batch._allowed_bom_domain(), order="sequence, product_id, id", limit=1,
            )

    @api.constrains("product_id", "bom_id", "company_id", "warehouse_id")
    def _check_broth_and_bom(self):
        for batch in self:
            if not batch.product_id.filtered_domain(BROTH_DOMAIN):
                raise ValidationError("Chọn sản phẩm Nước lèo đang hoạt động và có theo dõi tồn kho.")
            if batch.bom_id and not batch.bom_id.filtered_domain(batch._allowed_bom_domain()):
                raise ValidationError("Chọn công thức sản xuất phù hợp với loại nước lèo và chi nhánh của nồi.")

    def _require_bom(self):
        self.ensure_one()
        self._check_broth_and_bom()
        if not self.bom_id:
            raise UserError("Chọn công thức sản xuất nước lèo trước khi tiếp tục.")

    @api.depends("line_ids.cost", "qty_cooked")
    def _compute_cost(self):
        for batch in self:
            batch.cost_total = sum(batch.line_ids.mapped("cost"))
            batch.cost_per_unit = batch.cost_total / batch.qty_cooked if batch.qty_cooked else 0.0

    def _day_bounds_utc(self):
        tz = pytz.timezone(self.env.user.tz or "Asia/Ho_Chi_Minh")
        start = tz.localize(datetime.combine(self.date, time.min)).astimezone(pytz.utc).replace(tzinfo=None)
        end = tz.localize(datetime.combine(self.date, time.max)).astimezone(pytz.utc).replace(tzinfo=None)
        return start, end

    @api.depends("date", "warehouse_id", "product_id", "qty_cooked")
    def _compute_qty_sold_day(self):
        Move = self.env["stock.move"]
        for batch in self:
            sold = 0.0
            if batch.date and batch.warehouse_id and batch.product_id:
                start, end = batch._day_bounds_utc()
                moves = Move.search([
                    ("product_id", "=", batch.product_id.id),
                    ("state", "=", "done"),
                    ("date", ">=", start), ("date", "<=", end),
                    ("location_id", "child_of", batch.warehouse_id.view_location_id.id),
                    ("location_dest_id.usage", "=", "customer"),
                ])
                sold = sum(m.product_uom._compute_quantity(m.quantity, batch.uom_id) for m in moves)
            batch.qty_sold_day = sold
            batch.qty_left_day = batch.qty_cooked - sold

    @api.model_create_multi
    def create(self, vals_list):
        for vals in vals_list:
            if vals.get("state", "draft") != "draft" or vals.get("production_id"):
                raise AccessError("Nồi mới phải ở trạng thái đang chuẩn bị.")
            vals.update(state="draft", production_id=False)
            if vals.get("name", "Mới") == "Mới":
                vals["name"] = self.env["ir.sequence"].next_by_code("hutieu.broth.batch") or "Mới"
        batches = super().create(vals_list)
        batches._check_broth_and_bom()
        return batches

    @api.constrains("qty_cooked", "qty_planned")
    def _check_volume(self):
        if any(not isfinite(q) or q < 0 for b in self for q in (b.qty_cooked, b.qty_planned)):
            raise ValidationError("Số lít phải là số không âm.")

    def _lock_batch(self):
        self.check_access("write")
        self.lock_for_update()
        self.invalidate_recordset(["state"])

    def _check_open_batch(self):
        self._lock_batch()
        if any(batch.state != "draft" for batch in self):
            raise UserError("Chỉ sửa số lượng và nguyên liệu khi nồi đang chuẩn bị.")

    def write(self, values):
        if {"state", "production_id"} & values.keys():
            raise AccessError("Dùng nút Hoàn tất nấu hoặc Hủy để đổi trạng thái.")
        if {"warehouse_id", "company_id", "product_id", "bom_id", "date",
            "qty_cooked", "qty_planned", "line_ids"} & values.keys():
            self._check_open_batch()
        return super().write(values)

    @api.ondelete(at_uninstall=False)
    def _prevent_done_unlink(self):
        if any(batch.state == "done" for batch in self):
            raise UserError("Không xóa nồi đã nhập kho.")

    def action_load_bom(self):
        """Điền nguyên liệu theo công thức, nhân theo số lít dự kiến. Số lít nấu được để bếp đo rồi nhập."""
        self._check_open_batch()
        for batch in self:
            batch._require_bom()
            bom = batch.bom_id
            bom_qty = bom.product_uom_id._compute_quantity(bom.product_qty, batch.uom_id)
            factor = (batch.qty_planned or bom_qty) / bom_qty
            batch.line_ids = [Command.clear()] + [
                Command.create({
                    "product_id": line.product_id.id,
                    "qty": line.product_uom_id._compute_quantity(line.product_qty * factor, line.product_id.uom_id),
                })
                for line in bom.bom_line_ids
            ]

    def action_done(self):
        self._lock_batch()
        for batch in self:
            if batch.state != "draft":
                continue
            batch._require_bom()
            batch.line_ids._check_ingredient()
            if batch.qty_cooked <= 0:
                raise UserError("Nhập số lít nấu được trước khi hoàn tất.")
            if not any(line.qty > 0 for line in batch.line_ids):
                raise UserError("Chưa có nguyên liệu. Bấm \"Lấy theo công thức\" hoặc thêm dòng.")
            production = batch.sudo()._create_production()
            batch.sudo().line_ids.mapped("cost")  # tính xong chi phí theo giá hiện tại, từ đây nồi giữ nguyên số này
            super(HutieuBrothBatch, batch).write({"production_id": production.id, "state": "done"})
            # Giá vốn nước lèo = chi phí thực / lít của nồi vừa nấu, rồi tính lại giá vốn các món
            batch.product_id.sudo().with_company(batch.company_id).standard_price = batch.sudo().cost_per_unit
            self.env["product.template"].sudo()._hutieu_update_kit_costs(include_broth=False)
        return True

    def _create_production(self):
        self.ensure_one()
        Production = self.env["mrp.production"].with_context(skip_compute_move_raw_ids=True)
        picking_type = self.warehouse_id.manu_type_id
        if not picking_type:
            raise UserError("Chi nhánh %s chưa có loại thao tác Sản xuất." % self.warehouse_id.name)
        production = Production.create({
            "product_id": self.product_id.id,
            "product_qty": self.qty_cooked,
            "product_uom_id": self.uom_id.id,
            "bom_id": False,
            "picking_type_id": picking_type.id,
            "company_id": self.company_id.id,
            "origin": self.name,
        })
        production.move_raw_ids = [
            Command.create({
                "product_id": line.product_id.id,
                "product_uom_qty": line.qty,
                "product_uom": line.uom_id.id,
                "location_id": production.location_src_id.id,
                "location_dest_id": production.production_location_id.id,
                "company_id": production.company_id.id,
                "raw_material_production_id": production.id,
                "picking_type_id": picking_type.id,
            })
            for line in self.line_ids if line.qty > 0
        ]
        production.action_confirm()
        production.qty_producing = production.product_qty
        production._set_qty_producing()
        if self.product_id.tracking != "none":
            lot = self.env["stock.lot"]._hutieu_auto_lot(
                self.product_id, company=False, name=self.name,
            )
            production.lot_producing_ids = [Command.set([lot.id])]
        Quant = self.env["stock.quant"].sudo()
        MoveLine = self.env["stock.move.line"].sudo()
        for move in production.move_raw_ids:
            if move.product_id.tracking != "none":
                qty_needed = move.product_uom._compute_quantity(
                    move.product_uom_qty, move.product_id.uom_id, round=False
                )
                allocs = Quant._hutieu_pick_fefo_lots(
                    move.product_id, move.location_id, qty_needed, production.company_id
                )
                move.move_line_ids.unlink()
                assigned = 0.0
                for lot, take in allocs:
                    assigned += take
                    if not lot:
                        lot = self.env["stock.lot"]._hutieu_auto_lot(
                            move.product_id, company=False, prefix="NL-RAW",
                        )
                    MoveLine.create({
                        "move_id": move.id,
                        "product_id": move.product_id.id,
                        "product_uom_id": move.product_id.uom_id.id,
                        "quantity": take,
                        "location_id": move.location_id.id,
                        "location_dest_id": move.location_dest_id.id,
                        "company_id": production.company_id.id,
                        "lot_id": lot.id,
                        "picked": True,
                    })
                remainder = qty_needed - assigned
                if remainder > 1e-6:
                    fallback_lot = self.env["stock.lot"]._hutieu_auto_lot(
                        move.product_id, company=False, prefix="NL-RAW",
                    )
                    MoveLine.create({
                        "move_id": move.id,
                        "product_id": move.product_id.id,
                        "product_uom_id": move.product_id.uom_id.id,
                        "quantity": remainder,
                        "location_id": move.location_id.id,
                        "location_dest_id": move.location_dest_id.id,
                        "company_id": production.company_id.id,
                        "lot_id": fallback_lot.id,
                        "picked": True,
                    })
            else:
                move.quantity = move.product_uom_qty
        production.move_raw_ids.picked = True
        res = production.with_context(
            skip_redirection=True, skip_consumption=True, skip_backorder=True, skip_expired=True,
        ).button_mark_done()
        if production.state != "done":
            raise UserError("Không hoàn tất được lệnh sản xuất %s (%s)." % (production.name, res))
        return production

    def action_cancel(self):
        self._lock_batch()
        for batch in self:
            if batch.state == "done":
                raise UserError("Nồi đã nấu xong (đã trừ kho), không hủy được. Hãy điều chỉnh tồn kho nếu cần.")
            super(HutieuBrothBatch, batch).write({"state": "cancel"})

    def action_view_production(self):
        self.ensure_one()
        return {
            "type": "ir.actions.act_window",
            "res_model": "mrp.production",
            "res_id": self.production_id.id,
            "view_mode": "form",
        }


class HutieuBrothBatchLine(models.Model):
    _name = "hutieu.broth.batch.line"
    _description = "Nguyên liệu nấu nước lèo"

    batch_id = fields.Many2one("hutieu.broth.batch", required=True, ondelete="cascade", index=True)
    product_id = fields.Many2one(
        "product.product", "Nguyên liệu", required=True, domain=INGREDIENT_DOMAIN,
    )
    qty = fields.Float("Số lượng", digits="Product Unit", required=True, default=1.0)
    uom_id = fields.Many2one(related="product_id.uom_id", string="Đơn vị")
    currency_id = fields.Many2one(related="batch_id.currency_id")
    cost = fields.Monetary("Chi phí", compute="_compute_cost", store=True, groups=MANAGER)

    @api.constrains("product_id", "batch_id")
    def _check_ingredient(self):
        for line in self:
            product = line.product_id
            if not product.filtered_domain(INGREDIENT_DOMAIN):
                raise ValidationError("Chỉ chọn nguyên liệu đang hoạt động và có theo dõi tồn kho.")
            if not product.filtered_domain(product._check_company_domain(line.batch_id.company_id)):
                raise ValidationError("Nguyên liệu phải dùng được tại công ty của nồi nước lèo.")

    @api.constrains("qty")
    def _check_quantity(self):
        if any(not isfinite(line.qty) or line.qty < 0 for line in self):
            raise ValidationError("Lượng nguyên liệu phải là số không âm.")

    @api.model_create_multi
    def create(self, vals_list):
        default_batch = self.env.context.get("default_batch_id")
        self.env["hutieu.broth.batch"].browse([
            batch for vals in vals_list if (batch := vals.get("batch_id", default_batch))
        ])._check_open_batch()
        return super().create(vals_list)

    def write(self, values):
        batches = self.batch_id | self.env["hutieu.broth.batch"].browse(values.get("batch_id") or [])
        batches._check_open_batch()
        return super().write(values)

    @api.ondelete(at_uninstall=False)
    def _prevent_done_unlink(self):
        self.batch_id._check_open_batch()

    @api.depends("qty", "product_id.standard_price")
    def _compute_cost(self):
        """Nồi đã nấu xong giữ chi phí lúc nấu, giá nguyên liệu đổi sau đó không tính lại."""
        for line in self:
            if line.batch_id.state == "done":
                line.cost = line.cost
            else:
                line.cost = line.qty * line.product_id.with_company(line.batch_id.company_id).standard_price
