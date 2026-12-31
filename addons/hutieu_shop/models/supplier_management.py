from datetime import timedelta

from odoo import _, api, fields, models

SUPPLY_CATEGORIES = [
    ("meat", "Thịt & xương"),
    ("seafood", "Hải sản tươi"),
    ("noodle_veg", "Bánh hủ tiếu & rau tươi"),
    ("dry", "Đồ khô & gia vị"),
    ("drink", "Đồ uống"),
    ("tool", "Dụng cụ & bao bì"),
    ("multi", "Tổng hợp / Siêu thị"),
]

PAYMENT_MODES = [
    ("cod", "Tiền mặt khi giao"),
    ("transfer", "Chuyển khoản ngay"),
    ("weekly", "Công nợ theo tuần"),
    ("monthly", "Công nợ theo tháng"),
]

SUPPLIER_RATINGS = [
    ("0", "Chưa đánh giá"),
    ("1", "1 sao"),
    ("2", "2 sao"),
    ("3", "3 sao"),
    ("4", "4 sao"),
    ("5", "5 sao"),
]

EPS = 1e-6


class ResPartnerHutieuSupplier(models.Model):
    _inherit = "res.partner"

    ht_supply_category = fields.Selection(
        SUPPLY_CATEGORIES,
        string="Nhóm hàng cung cấp",
    )
    ht_zalo_contact = fields.Char(
        "Zalo / SĐT đặt hàng",
        help="Số điện thoại hoặc Zalo đặt hàng trực tiếp với đầu mối.",
    )
    ht_delivery_window = fields.Char(
        "Khung giờ giao hàng",
        help="Ví dụ: 04:00 - 05:30 sáng mỗi ngày.",
    )
    ht_payment_mode = fields.Selection(
        PAYMENT_MODES,
        string="Hình thức thanh toán",
        default="cod",
    )
    ht_supplier_rating = fields.Selection(
        SUPPLIER_RATINGS,
        string="Đánh giá uy tín",
        default="4",
    )
    ht_food_safety_cert = fields.Char(
        "Số giấy VSATTP / Nguồn gốc",
        help="Mã chứng nhận vệ sinh an toàn thực phẩm hoặc giấy kiểm dịch nguồn gốc.",
    )
    ht_food_safety_expiry = fields.Date("Hạn giấy VSATTP")
    ht_food_safety_state = fields.Selection(
        [
            ("ok", "Còn hạn"),
            ("soon", "Sắp hết hạn"),
            ("expired", "Hết hạn"),
            ("none", "Chưa cập nhật"),
        ],
        string="Tình trạng VSATTP",
        compute="_compute_ht_food_safety_state",
    )
    ht_supplier_note = fields.Text("Ghi chú đặt hàng")

    ht_currency_id = fields.Many2one(
        "res.currency",
        string="Tiền tệ",
        compute="_compute_ht_supplier_stats",
    )
    ht_purchase_order_count = fields.Integer(
        "Số đơn đã nhập",
        compute="_compute_ht_supplier_stats",
    )
    ht_purchase_total = fields.Monetary(
        "Tổng đã mua",
        currency_field="ht_currency_id",
        compute="_compute_ht_supplier_stats",
    )
    ht_payable_amount = fields.Monetary(
        "Đang nợ NCC",
        currency_field="ht_currency_id",
        compute="_compute_ht_supplier_stats",
        help="Tổng số tiền còn phải trả từ các hóa đơn nhà cung cấp đã vào sổ (theo các chi nhánh đang chọn).",
    )
    ht_overdue_amount = fields.Monetary(
        "Nợ quá hạn",
        currency_field="ht_currency_id",
        compute="_compute_ht_supplier_stats",
        help="Phần công nợ đã quá ngày đến hạn thanh toán.",
    )
    ht_pricelist_count = fields.Integer(
        "Mặt hàng báo giá",
        compute="_compute_ht_supplier_stats",
    )

    @api.model_create_multi
    def create(self, vals_list):
        if self.env.context.get("hutieu_supplier_form"):
            for vals in vals_list:
                if not vals.get("supplier_rank"):
                    vals["supplier_rank"] = 1
        return super().create(vals_list)

    @api.depends("ht_food_safety_expiry")
    def _compute_ht_food_safety_state(self):
        today = fields.Date.context_today(self)
        soon_date = today + timedelta(days=30)
        for partner in self:
            exp = partner.ht_food_safety_expiry
            if not exp:
                partner.ht_food_safety_state = "none"
            elif exp < today:
                partner.ht_food_safety_state = "expired"
            elif exp <= soon_date:
                partner.ht_food_safety_state = "soon"
            else:
                partner.ht_food_safety_state = "ok"

    def _compute_ht_supplier_stats(self):
        currency = self.env.company.currency_id
        company_ids = self.env.companies.ids
        today = fields.Date.context_today(self)
        partner_ids = self.ids

        po_map = {}
        bill_map = {}
        overdue_map = {}
        si_map = {}

        if partner_ids:
            PurchaseOrder = self.env["purchase.order"].sudo()
            pos = PurchaseOrder.search([
                ("partner_id", "in", partner_ids),
                ("company_id", "in", company_ids),
                ("state", "in", ("purchase", "done")),
            ])
            for po in pos:
                pid = po.partner_id.id
                cnt, tot = po_map.get(pid, (0, 0.0))
                amt = po.currency_id._convert(
                    po.amount_total,
                    currency,
                    po.company_id,
                    po.date_order or fields.Date.today(),
                )
                po_map[pid] = (cnt + 1, tot + amt)

            AccountMove = self.env["account.move"].sudo()
            bills = AccountMove.search([
                ("partner_id", "in", partner_ids),
                ("company_id", "in", company_ids),
                ("move_type", "in", ("in_invoice", "in_refund")),
                ("state", "=", "posted"),
                ("payment_state", "in", ("not_paid", "partial")),
            ])
            for bill in bills:
                pid = bill.partner_id.id
                sign = -1.0 if bill.move_type == "in_refund" else 1.0
                residual = sign * bill.currency_id._convert(
                    bill.amount_residual,
                    currency,
                    bill.company_id,
                    bill.invoice_date or bill.date or today,
                )
                bill_map[pid] = bill_map.get(pid, 0.0) + residual
                if bill.move_type == "in_invoice" and bill.invoice_date_due and bill.invoice_date_due < today:
                    overdue_map[pid] = overdue_map.get(pid, 0.0) + residual

            SupplierInfo = self.env["product.supplierinfo"].sudo()
            sis = SupplierInfo.search([
                ("partner_id", "in", partner_ids),
                ("company_id", "in", [False] + company_ids),
            ])
            for si in sis:
                si_map[si.partner_id.id] = si_map.get(si.partner_id.id, 0) + 1

        for partner in self:
            partner.ht_currency_id = currency
            cnt, tot = po_map.get(partner.id, (0, 0.0))
            partner.ht_purchase_order_count = cnt
            partner.ht_purchase_total = tot
            partner.ht_payable_amount = max(0.0, bill_map.get(partner.id, 0.0))
            partner.ht_overdue_amount = max(0.0, overdue_map.get(partner.id, 0.0))
            partner.ht_pricelist_count = si_map.get(partner.id, 0)

    def action_hutieu_view_supplier_orders(self):
        self.ensure_one()
        return {
            "type": "ir.actions.act_window",
            "name": _("Đơn nhập hàng - %s") % self.name,
            "res_model": "purchase.order",
            "view_mode": "list,form",
            "domain": [("partner_id", "=", self.id)],
            "context": {"default_partner_id": self.id},
        }

    def action_hutieu_view_supplier_pricelists(self):
        self.ensure_one()
        action = self.env.ref("hutieu_shop.action_hutieu_supplier_pricelists").sudo().read()[0]
        action["name"] = _("Bảng giá - %s") % self.name
        action["domain"] = [("partner_id", "=", self.id)]
        action["context"] = {
            "default_partner_id": self.id,
            "default_company_id": False,
            "visible_product_tmpl_id": False,
        }
        return action

    def action_hutieu_view_supplier_bills(self):
        self.ensure_one()
        action = self.env.ref("hutieu_shop.action_hutieu_vendor_bills").sudo().read()[0]
        action["name"] = _("Công nợ & Hóa đơn - %s") % self.name
        action["domain"] = [
            ("partner_id", "=", self.id),
            ("move_type", "in", ("in_invoice", "in_refund", "in_receipt")),
        ]
        action["context"] = {
            "default_move_type": "in_invoice",
            "default_partner_id": self.id,
            "display_account_trust": True,
            "search_default_open": 1,
        }
        return action


class ProductSupplierinfoHutieu(models.Model):
    _inherit = "product.supplierinfo"

    ht_product_type = fields.Selection(
        related="product_tmpl_id.hutieu_type",
        string="Loại hàng",
        readonly=True,
    )
    ht_scope_label = fields.Char(
        "Phạm vi áp dụng",
        compute="_compute_ht_scope_label",
    )
    ht_is_best_price = fields.Boolean(
        "Giá tốt nhất",
        compute="_compute_ht_best_price",
        help="Đánh dấu nhà cung cấp có đơn giá thấp nhất cho mặt hàng này.",
    )
    ht_last_purchase_price = fields.Float(
        "Giá nhập gần nhất",
        compute="_compute_ht_last_purchase_price",
        digits="Product Price",
    )

    @api.depends("company_id")
    def _compute_ht_scope_label(self):
        for rec in self:
            rec.ht_scope_label = rec.company_id.name if rec.company_id else _("Toàn chuỗi")

    def _normalized_unit_price(self):
        self.ensure_one()
        if not self.price or self.price <= 0:
            return 0.0
        base_uom = self.product_tmpl_id.uom_id
        si_uom = self.product_uom_id or base_uom
        if base_uom and si_uom and si_uom != base_uom:
            try:
                return si_uom._compute_price(self.price, base_uom)
            except Exception:
                return self.price
        return self.price

    @api.depends("product_tmpl_id", "price", "product_uom_id", "date_end", "company_id")
    def _compute_ht_best_price(self):
        today = fields.Date.context_today(self)
        tmpl_ids = self.mapped("product_tmpl_id").ids
        company_ids = [False] + self.env.companies.ids
        best_by_tmpl = {}
        if tmpl_ids:
            all_sis = self.sudo().search([
                ("product_tmpl_id", "in", tmpl_ids),
                ("company_id", "in", company_ids),
                ("price", ">", 0),
                "|",
                ("date_end", "=", False),
                ("date_end", ">=", today),
            ])
            for si in all_sis:
                norm = si._normalized_unit_price()
                if norm <= 0:
                    continue
                tid = si.product_tmpl_id.id
                if tid not in best_by_tmpl or norm < best_by_tmpl[tid]:
                    best_by_tmpl[tid] = norm

        for rec in self:
            if not rec.product_tmpl_id or not rec.price or rec.price <= 0:
                rec.ht_is_best_price = False
                continue
            if rec.date_end and rec.date_end < today:
                rec.ht_is_best_price = False
                continue
            best = best_by_tmpl.get(rec.product_tmpl_id.id)
            norm = rec._normalized_unit_price()
            rec.ht_is_best_price = bool(best and norm > 0 and norm <= best + EPS)

    def _compute_ht_last_purchase_price(self):
        company_ids = self.env.companies.ids
        partner_ids = self.mapped("partner_id").ids
        tmpl_ids = self.mapped("product_tmpl_id").ids
        latest_map = {}
        if partner_ids and tmpl_ids:
            lines = self.env["purchase.order.line"].sudo().search(
                [
                    ("order_id.state", "in", ("purchase", "done")),
                    ("order_id.company_id", "in", company_ids),
                    ("partner_id", "in", partner_ids),
                    ("product_id.product_tmpl_id", "in", tmpl_ids),
                    ("display_type", "=", False),
                    ("price_unit", ">", 0),
                ],
                order="id desc",
            )
            for line in lines:
                key = (line.partner_id.id, line.product_id.product_tmpl_id.id)
                if key not in latest_map:
                    latest_map[key] = (line.price_unit, line.product_uom_id)

        for rec in self:
            entry = latest_map.get((rec.partner_id.id, rec.product_tmpl_id.id))
            if not entry:
                rec.ht_last_purchase_price = 0.0
                continue
            price, uom = entry
            target_uom = rec.product_uom_id or rec.product_tmpl_id.uom_id
            if uom and target_uom and uom != target_uom:
                try:
                    price = uom._compute_price(price, target_uom)
                except Exception:
                    pass
            rec.ht_last_purchase_price = price

    @api.model
    def _hutieu_setup_suppliers(self):
        """Chia sẻ bảng giá NCC sẵn có dùng chung toàn chuỗi (nếu không xung đột) và điền NCC cho lô hàng đã nhập."""
        all_sis = self.sudo().search([("company_id", "!=", False)])
        for si in all_sis:
            conflict = self.sudo().search_count([
                ("id", "!=", si.id),
                ("partner_id", "=", si.partner_id.id),
                ("product_tmpl_id", "=", si.product_tmpl_id.id),
                ("min_qty", "=", si.min_qty),
                ("company_id", "=", False),
            ])
            if not conflict:
                si.company_id = False

        # Điền NCC cho các lô hàng đã nhập từ đơn mua (nếu chưa có)
        Lot = self.env["stock.lot"].sudo()
        MoveLine = self.env["stock.move.line"].sudo()
        lots = Lot.search([("ht_supplier_id", "=", False)])
        if lots:
            in_mls = MoveLine.search([
                ("lot_id", "in", lots.ids),
                ("state", "=", "done"),
                ("picking_id.picking_type_code", "=", "incoming"),
            ], order="id asc")
            for ml in in_mls:
                if ml.lot_id and not ml.lot_id.ht_supplier_id:
                    supplier = ml.picking_id.purchase_id.partner_id or ml.picking_id.partner_id
                    if supplier:
                        ml.lot_id.ht_supplier_id = supplier.id
        return True


class PurchaseOrderLineHutieu(models.Model):
    _inherit = "purchase.order.line"

    ht_ref_price = fields.Float(
        "Giá lần trước / Chuẩn",
        compute="_compute_ht_price_variance",
        digits="Product Price",
        help="Đơn giá nhập gần nhất của mặt hàng này (ưu tiên cùng nhà cung cấp), hoặc giá trong Bảng giá NCC.",
    )
    ht_price_diff_pct = fields.Float(
        "Chênh lệch (%)",
        compute="_compute_ht_price_variance",
        digits=(16, 1),
    )
    ht_price_alert = fields.Selection(
        [
            ("normal", "Bình thường"),
            ("down", "Giảm giá"),
            ("up_warn", "Tăng > 10%"),
            ("up_high", "Tăng mạnh > 20%"),
        ],
        string="Cảnh báo giá",
        compute="_compute_ht_price_variance",
    )

    @api.depends("product_id", "price_unit", "product_uom_id", "order_id.partner_id", "order_id.company_id")
    def _compute_ht_price_variance(self):
        POL = self.env["purchase.order.line"].sudo()
        SI = self.env["product.supplierinfo"].sudo()
        company_ids = self.env.companies.ids
        for line in self:
            if line.display_type or not line.product_id:
                line.ht_ref_price = 0.0
                line.ht_price_diff_pct = 0.0
                line.ht_price_alert = "normal"
                continue

            partner = line.order_id.partner_id
            order_id = line.order_id._origin.id or (line.order_id.id if isinstance(line.order_id.id, int) else 0)
            ref_price = 0.0
            ref_uom = line.product_uom_id or line.product_id.uom_id

            base_domain = [
                ("product_id", "=", line.product_id.id),
                ("order_id.state", "in", ("purchase", "done")),
                ("order_id.company_id", "in", company_ids),
                ("display_type", "=", False),
                ("price_unit", ">", 0),
            ]
            if order_id:
                base_domain.append(("order_id", "!=", order_id))

            prev = False
            if partner:
                prev = POL.search(base_domain + [("partner_id", "=", partner.id)], order="id desc", limit=1)
            if not prev:
                prev = POL.search(base_domain, order="id desc", limit=1)

            if prev:
                ref_price = prev.price_unit
                ref_uom = prev.product_uom_id or prev.product_id.uom_id
            else:
                si_dom = [
                    ("product_tmpl_id", "=", line.product_id.product_tmpl_id.id),
                    ("company_id", "in", [False] + company_ids),
                    ("price", ">", 0),
                ]
                si = SI.search(si_dom + [("partner_id", "=", partner.id)], order="company_id desc, min_qty asc, id desc", limit=1) if partner else SI
                if not si:
                    si = SI.search(si_dom, order="price asc", limit=1)
                if si:
                    ref_price = si.price
                    ref_uom = si.product_uom_id or line.product_id.uom_id

            target_uom = line.product_uom_id or line.product_id.uom_id
            if ref_price > 0 and ref_uom and target_uom and ref_uom != target_uom:
                try:
                    ref_price = ref_uom._compute_price(ref_price, target_uom)
                except Exception:
                    pass

            line.ht_ref_price = ref_price
            if ref_price > EPS and line.price_unit > 0:
                diff_pct = ((line.price_unit - ref_price) / ref_price) * 100.0
                line.ht_price_diff_pct = round(diff_pct, 1)
                if diff_pct >= 20.0:
                    line.ht_price_alert = "up_high"
                elif diff_pct > 10.0:
                    line.ht_price_alert = "up_warn"
                elif diff_pct <= -5.0:
                    line.ht_price_alert = "down"
                else:
                    line.ht_price_alert = "normal"
            else:
                line.ht_price_diff_pct = 0.0
                line.ht_price_alert = "normal"


class PurchaseOrderHutieu(models.Model):
    _inherit = "purchase.order"

    ht_has_price_alert = fields.Boolean(
        "Có cảnh báo tăng giá",
        compute="_compute_ht_price_alert",
    )
    ht_price_alert_msg = fields.Char(
        "Nội dung cảnh báo giá",
        compute="_compute_ht_price_alert",
    )

    @api.depends("order_line.ht_price_alert", "order_line.ht_price_diff_pct", "order_line.product_id")
    def _compute_ht_price_alert(self):
        for order in self:
            alerts = []
            for line in order.order_line:
                if line.ht_price_alert in ("up_warn", "up_high") and line.product_id:
                    alerts.append(f"{line.product_id.display_name} (+{line.ht_price_diff_pct:.1f}%)")
            order.ht_has_price_alert = bool(alerts)
            order.ht_price_alert_msg = (
                _("Cảnh báo tăng giá so với lần nhập trước / bảng giá: %s") % ", ".join(alerts)
                if alerts
                else False
            )

    def _add_supplier_to_product(self):
        """Khi xác nhận đơn mua mới, nếu tự thêm vào bảng giá NCC thì ưu tiên dùng chung toàn chuỗi (company_id=False)."""
        res = super()._add_supplier_to_product()
        SI = self.env["product.supplierinfo"].sudo()
        for order in self:
            for line in order.order_line:
                if line.display_type or not line.product_id:
                    continue
                tmpl = line.product_id.product_tmpl_id
                branch_sis = SI.search([
                    ("partner_id", "=", order.partner_id.id),
                    ("product_tmpl_id", "=", tmpl.id),
                    ("company_id", "=", order.company_id.id),
                ])
                for si in branch_sis:
                    has_shared = SI.search_count([
                        ("id", "!=", si.id),
                        ("partner_id", "=", si.partner_id.id),
                        ("product_tmpl_id", "=", si.product_tmpl_id.id),
                        ("min_qty", "=", si.min_qty),
                        ("company_id", "=", False),
                    ])
                    if not has_shared:
                        si.company_id = False
        return res


class StockLotSupplier(models.Model):
    _inherit = "stock.lot"

    ht_supplier_id = fields.Many2one(
        "res.partner",
        string="Nhà cung cấp",
        domain="[('supplier_rank', '>', 0)]",
        index=True,
        help="Nhà cung cấp của lô hàng này (tự động ghi nhận khi xác nhận nhập hàng từ đơn mua).",
    )


class StockQuantSupplier(models.Model):
    _inherit = "stock.quant"

    ht_lot_supplier_id = fields.Many2one(
        "res.partner",
        string="Nhà cung cấp",
        related="lot_id.ht_supplier_id",
        store=True,
        readonly=True,
    )


class StockPickingSupplier(models.Model):
    _inherit = "stock.picking"

    def button_validate(self):
        res = super().button_validate()
        for picking in self:
            if picking.picking_type_code != "incoming":
                continue
            supplier = picking.purchase_id.partner_id or picking.partner_id
            if not supplier:
                continue
            lots = picking.move_line_ids.filtered(lambda ml: ml.lot_id and not ml.lot_id.ht_supplier_id).mapped("lot_id")
            if lots:
                lots.sudo().write({"ht_supplier_id": supplier.id})
        return res
