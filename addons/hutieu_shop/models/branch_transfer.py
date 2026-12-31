from math import isfinite

from odoo import Command, _, api, fields, models
from odoo.exceptions import AccessError, UserError, ValidationError

MANAGER = "hutieu_shop.group_hutieu_manager"
KITCHEN = "hutieu_shop.group_hutieu_kitchen"
TRANSFER_TYPES = ("ingredient", "broth", "drink", "tool")
TRANSFER_PRODUCT_DOMAIN = [
    ("hutieu_type", "in", TRANSFER_TYPES),
    ("is_storable", "=", True),
    ("active", "=", True),
]
EPS = 1e-6


class HutieuBranch(models.Model):
    """Danh mục chi nhánh/kho phục vụ chọn nơi gửi-nhận xuyên chi nhánh mà không lộ dữ liệu kho nội bộ."""

    _name = "hutieu.branch"
    _description = "Chi nhánh (Ship nội bộ)"
    _order = "company_id, id"

    name = fields.Char("Chi nhánh", required=True)
    warehouse_id = fields.Many2one("stock.warehouse", "Kho", required=True, ondelete="cascade")
    company_id = fields.Many2one("res.company", "Công ty", required=True, ondelete="cascade")
    active = fields.Boolean(default=True)

    _uniq_wh = models.Constraint("unique (warehouse_id)", "Mỗi kho chỉ ứng với một mục chi nhánh.")

    @api.model
    def _branch_label(self, wh):
        comp_name = wh.company_id.name
        same_comp = self.env["stock.warehouse"].sudo().search_count([("company_id", "=", wh.company_id.id)])
        return f"{comp_name} ({wh.name})" if same_comp > 1 else comp_name

    @api.model
    def _sync_from_warehouses(self):
        warehouses = self.env["stock.warehouse"].sudo().with_context(active_test=False).search([])
        existing = {b.warehouse_id.id: b for b in self.sudo().with_context(active_test=False).search([])}
        for wh in warehouses:
            label = self._branch_label(wh)
            rec = existing.get(wh.id)
            vals = {"name": label, "company_id": wh.company_id.id, "active": wh.active}
            if rec:
                if rec.name != vals["name"] or rec.company_id.id != vals["company_id"] or rec.active != vals["active"]:
                    rec.write(vals)
            else:
                self.sudo().create({"warehouse_id": wh.id, **vals})
        return True

    @api.model
    def name_search(self, name="", domain=None, operator="ilike", limit=100):
        self._sync_from_warehouses()
        return super().name_search(name=name, domain=domain, operator=operator, limit=limit)


class StockWarehouse(models.Model):
    _inherit = "stock.warehouse"

    @api.model_create_multi
    def create(self, vals_list):
        res = super().create(vals_list)
        self.env["hutieu.branch"]._sync_from_warehouses()
        return res

    def write(self, vals):
        res = super().write(vals)
        if {"name", "company_id", "active"} & vals.keys():
            self.env["hutieu.branch"]._sync_from_warehouses()
        return res


class HutieuBranchTransfer(models.Model):
    """Phiếu chuyển hàng nội bộ giữa các chi nhánh.

    Luồng vận hành 1 phiếu cho cả 2 chiều:
    - Nháp -> Chờ xuất (khi chi nhánh nhận gửi yêu cầu xin hàng) -> Đang giao -> Đã nhận
    - Hoặc Nháp -> Đang giao -> Đã nhận (khi chi nhánh gửi/quản lý chủ động xuất giao)
    Tồn kho đi qua vị trí trung chuyển liên công ty (Inter-company transit) để bên gửi
    trừ kho ngay khi Xuất giao và bên nhận chỉ cộng kho khi bấm Đã nhận; chênh lệch
    (nếu có) được tất toán về hao hụt để kho trung chuyển luôn cân bằng về 0.
    """

    _name = "hutieu.branch.transfer"
    _description = "Ship nội bộ chi nhánh"
    _inherit = ["mail.thread"]
    _order = "date desc, id desc"

    name = fields.Char("Mã phiếu", default="Mới", readonly=True, copy=False)
    date = fields.Datetime("Thời gian", required=True, default=fields.Datetime.now, tracking=True)
    src_branch_id = fields.Many2one(
        "hutieu.branch", "Chi nhánh gửi", required=True, tracking=True,
        default=lambda self: self._default_src_branch(),
    )
    dest_branch_id = fields.Many2one(
        "hutieu.branch", "Chi nhánh nhận", required=True, tracking=True,
        default=lambda self: self._default_dest_branch(),
    )
    src_company_id = fields.Many2one(
        related="src_branch_id.company_id", string="Công ty gửi", store=True, index=True,
    )
    dest_company_id = fields.Many2one(
        related="dest_branch_id.company_id", string="Công ty nhận", store=True, index=True,
    )
    state = fields.Selection(
        [
            ("draft", "Nháp"),
            ("requested", "Chờ xuất"),
            ("shipping", "Đang giao"),
            ("received", "Đã nhận"),
            ("cancel", "Đã hủy"),
        ],
        "Trạng thái", default="draft", required=True, tracking=True, copy=False,
    )

    request_user_id = fields.Many2one(
        "res.users", "Người tạo", default=lambda self: self.env.user, readonly=True, copy=False,
    )
    send_user_id = fields.Many2one("res.users", "Người xuất giao", readonly=True, copy=False, tracking=True)
    shipped_at = fields.Datetime("Giờ xuất", readonly=True, copy=False)
    receive_user_id = fields.Many2one("res.users", "Người nhận", readonly=True, copy=False, tracking=True)
    received_at = fields.Datetime("Giờ nhận", readonly=True, copy=False)

    delivery_mode = fields.Selection(
        [("internal", "Nhân viên nội bộ"), ("external", "Ship ngoài (Grab / Ahamove)")],
        "Hình thức giao", default="internal", required=True, tracking=True,
    )
    carrier_note = fields.Char("Người giao / mã chuyến", tracking=True)
    currency_id = fields.Many2one(
        "res.currency", compute="_compute_currency_id", store=True,
    )
    shipping_cost = fields.Monetary("Phí ship", default=0.0, tracking=True)
    shipping_payer = fields.Selection(
        [("src", "Chi nhánh gửi chịu"), ("dest", "Chi nhánh nhận chịu")],
        "Bên chịu phí ship", default="dest", required=True, tracking=True,
    )

    has_discrepancy = fields.Boolean(
        "Có chênh lệch", compute="_compute_totals", store=True,
    )
    discrepancy_note = fields.Text("Lý do chênh lệch", tracking=True)
    note = fields.Text("Ghi chú")

    amount_total = fields.Monetary(
        "Tổng giá trị chuyển giao", compute="_compute_totals", store=True, groups=MANAGER,
    )
    loss_amount = fields.Monetary(
        "Giá trị hao hụt", compute="_compute_totals", store=True, groups=MANAGER,
    )

    out_picking_id = fields.Many2one(
        "stock.picking", "Phiếu xuất kho", readonly=True, copy=False, groups=MANAGER,
    )
    in_picking_id = fields.Many2one(
        "stock.picking", "Phiếu nhập kho", readonly=True, copy=False, groups=MANAGER,
    )
    loss_picking_id = fields.Many2one(
        "stock.picking", "Phiếu xử lý chênh lệch", readonly=True, copy=False, groups=MANAGER,
    )
    line_ids = fields.One2many("hutieu.branch.transfer.line", "transfer_id", "Hàng chuyển", copy=True)

    @api.model
    def _default_src_branch(self):
        self.env["hutieu.branch"]._sync_from_warehouses()
        return self.env["hutieu.branch"].search([("company_id", "=", self.env.company.id)], limit=1)

    @api.model
    def _default_dest_branch(self):
        self.env["hutieu.branch"]._sync_from_warehouses()
        return self.env["hutieu.branch"].search([("company_id", "!=", self.env.company.id)], limit=1)

    @api.depends("src_company_id.currency_id", "dest_company_id.currency_id")
    def _compute_currency_id(self):
        fallback = self.env.company.currency_id
        for rec in self:
            rec.currency_id = rec.sudo().src_company_id.currency_id or rec.sudo().dest_company_id.currency_id or fallback

    @api.depends("line_ids.amount_total", "line_ids.loss_amount", "line_ids.qty_diff", "state")
    def _compute_totals(self):
        for rec in self:
            rec.amount_total = sum(rec.line_ids.mapped("amount_total"))
            rec.loss_amount = sum(rec.line_ids.mapped("loss_amount"))
            rec.has_discrepancy = (
                rec.state == "received"
                and any(abs(line.qty_diff) > EPS for line in rec.line_ids)
            )

    @api.constrains("src_branch_id", "dest_branch_id")
    def _check_branches(self):
        for rec in self:
            if not rec.src_branch_id or not rec.dest_branch_id:
                continue
            if rec.src_branch_id == rec.dest_branch_id:
                raise ValidationError(_("Chi nhánh gửi và chi nhánh nhận phải khác nhau."))

    @api.constrains("shipping_cost")
    def _check_shipping_cost(self):
        if any(not isfinite(rec.shipping_cost) or rec.shipping_cost < 0 for rec in self):
            raise ValidationError(_("Phí ship phải là số không âm."))

    @api.model_create_multi
    def create(self, vals_list):
        self.env["hutieu.branch"]._sync_from_warehouses()
        seq = self.env["ir.sequence"].sudo()
        for vals in vals_list:
            if vals.get("state", "draft") != "draft" or any(
                vals.get(k) for k in ("out_picking_id", "in_picking_id", "loss_picking_id")
            ):
                raise AccessError(_("Phiếu mới phải bắt đầu ở trạng thái Nháp."))
            vals.update(state="draft")
            if vals.get("name", "Mới") == "Mới":
                vals["name"] = seq.next_by_code("hutieu.branch.transfer") or "Mới"
        records = super().create(vals_list)
        records._check_branch_involvement()
        return records

    def _lock_transfer(self):
        self.check_access("write")
        self.lock_for_update()
        self.invalidate_recordset(["state"])

    def _check_kitchen_or_manager(self):
        u = self.env.user
        if not (u.has_group(KITCHEN) or u.has_group(MANAGER)):
            raise AccessError(_("Chỉ nhân viên Bếp hoặc Quản lý mới thao tác chuyển hàng chi nhánh."))

    def _check_branch_involvement(self):
        allowed = self.env.companies
        for rec in self:
            if rec.src_company_id not in allowed and rec.dest_company_id not in allowed:
                raise AccessError(_("Bạn không có quyền thao tác phiếu của chi nhánh khác."))

    def write(self, values):
        protected = {
            "state", "out_picking_id", "in_picking_id", "loss_picking_id",
            "send_user_id", "shipped_at", "receive_user_id", "received_at", "request_user_id",
        }
        if protected & values.keys():
            raise AccessError(_("Dùng các nút thao tác trên phiếu để đổi trạng thái."))
        self._lock_transfer()
        shipping_editable = {
            "discrepancy_note", "note", "delivery_mode",
            "carrier_note", "shipping_cost", "shipping_payer", "line_ids",
            "message_follower_ids", "message_ids",
        }
        for rec in self:
            if rec.state in ("received", "cancel"):
                raise UserError(_("Phiếu đã nhận hoặc đã hủy, không thể chỉnh sửa."))
            if rec.state == "shipping" and (set(values.keys()) - shipping_editable):
                raise UserError(_("Phiếu đang giao: chỉ được nhập SL thực nhận, thông tin giao hàng và lý do chênh lệch."))
        return super().write(values)

    @api.ondelete(at_uninstall=False)
    def _prevent_shipped_unlink(self):
        if any(rec.state in ("shipping", "received") for rec in self):
            raise UserError(_("Không được xóa phiếu đang giao hoặc đã nhận."))

    def _get_transit_location(self):
        transit = self.env.ref("stock.stock_location_inter_company", raise_if_not_found=False)
        if not transit:
            transit = self.env["stock.location"].sudo().with_context(active_test=False).search(
                [("usage", "=", "transit"), ("company_id", "=", False)], limit=1
            )
        if not transit:
            transit = self.env["stock.location"].sudo().create({
                "name": "Inter-company transit",
                "usage": "transit",
                "company_id": False,
                "active": True,
            })
        elif not transit.active:
            transit.sudo().active = True
        return transit

    def _get_loss_location(self, product, company):
        loc = product.sudo().with_company(company).property_stock_inventory
        if not loc or loc.usage != "inventory":
            loc = self.env["stock.location"].sudo().search(
                [("usage", "=", "inventory"), ("company_id", "in", (company.id, False))], limit=1
            )
        if not loc:
            raise UserError(_("Không tìm thấy vị trí kiểm kê / hao hụt cho %s.") % company.name)
        return loc

    def _validate_internal_picking(self, company, picking_type, src_loc, dst_loc, moves_data, origin):
        """Tạo và xác nhận ngay một phiếu chuyển kho (location -> location) qua sudo.

        moves_data là danh sách các tuple (product, total_qty, lot_allocs)
        trong đó lot_allocs là [(lot_record_or_False, qty), ...] hoặc rỗng nếu không theo lô.
        """
        if not picking_type:
            raise UserError(_("Chi nhánh %s chưa có loại thao tác Chuyển nội bộ.") % company.name)
        Picking = self.env["stock.picking"].sudo().with_company(company)
        MoveLine = self.env["stock.move.line"].sudo().with_company(company)
        picking = Picking.create({
            "picking_type_id": picking_type.id,
            "location_id": src_loc.id,
            "location_dest_id": dst_loc.id,
            "company_id": company.id,
            "origin": origin,
            "move_ids": [
                Command.create({
                    "product_id": product.id,
                    "product_uom_qty": qty,
                    "product_uom": product.uom_id.id,
                    "location_id": src_loc.id,
                    "location_dest_id": dst_loc.id,
                    "company_id": company.id,
                })
                for product, qty, _allocs in moves_data
            ],
        })
        picking.action_confirm()
        alloc_by_move = list(zip(picking.move_ids, moves_data))
        for move, (product, qty, allocs) in alloc_by_move:
            if allocs:
                move.move_line_ids.unlink()
                for lot, take in allocs:
                    if take <= EPS:
                        continue
                    MoveLine.create({
                        "move_id": move.id,
                        "picking_id": picking.id,
                        "product_id": product.id,
                        "product_uom_id": product.uom_id.id,
                        "quantity": take,
                        "location_id": src_loc.id,
                        "location_dest_id": dst_loc.id,
                        "company_id": company.id,
                        "lot_id": lot.id if lot else False,
                        "picked": True,
                    })
                move.picked = True
            else:
                move.quantity = qty
                move.picked = True
        picking.with_context(skip_backorder=True, skip_expired=True).button_validate()
        if picking.state != "done":
            raise UserError(_("Không hoàn tất được phiếu kho %s.") % picking.name)
        return picking

    def action_request(self):
        self._check_kitchen_or_manager()
        self._lock_transfer()
        self._check_branch_involvement()
        for rec in self:
            if rec.state != "draft":
                continue
            if not rec.line_ids or all(line.qty_requested <= 0 for line in rec.line_ids):
                raise UserError(_("Nhập ít nhất 1 mặt hàng với số lượng yêu cầu lớn hơn 0."))
            rec.line_ids._check_product()
            for line in rec.line_ids:
                if line.qty_sent <= 0 and line.qty_requested > 0:
                    super(HutieuBranchTransferLine, line.sudo()).write({"qty_sent": line.qty_requested})
            super(HutieuBranchTransfer, rec.sudo()).write({"state": "requested"})
        return True

    def action_ship(self):
        self._check_kitchen_or_manager()
        self._lock_transfer()
        allowed = self.env.companies
        transit = self._get_transit_location()
        PosConfig = self.env["pos.config"].sudo()
        for rec in self:
            if rec.state not in ("draft", "requested"):
                continue
            src_wh = rec.sudo().src_branch_id.warehouse_id
            dest_wh = rec.sudo().dest_branch_id.warehouse_id
            src_comp = src_wh.company_id
            if src_comp not in allowed:
                raise AccessError(_("Chỉ nhân viên ở chi nhánh gửi (%s) hoặc Quản lý mới bấm Xuất giao.") % src_comp.name)
            rec._check_branches()
            rec.line_ids._check_product()
            Quant = self.env["stock.quant"].sudo()
            Lot = self.env["stock.lot"].sudo()
            moves_data = []
            for line in rec.line_ids:
                qty_sent = line.qty_sent if line.qty_sent > 0 else line.qty_requested
                if qty_sent <= 0:
                    continue
                unit_cost = line.product_id.sudo().with_company(src_comp).standard_price
                allocs = []
                primary_lot = line.sudo().lot_id
                if line.product_id.tracking != "none":
                    if primary_lot:
                        primary_lot = Lot._hutieu_make_shared_if_safe(primary_lot)
                        allocs = [(primary_lot, qty_sent)]
                    else:
                        picked = Quant._hutieu_pick_fefo_lots(
                            line.product_id, src_wh.lot_stock_id, qty_sent, src_comp
                        )
                        assigned = 0.0
                        for lot, take in picked:
                            if lot:
                                lot = Lot._hutieu_make_shared_if_safe(lot)
                                if not primary_lot:
                                    primary_lot = lot
                            else:
                                lot = Lot._hutieu_auto_lot(line.product_id, company=False, prefix="CN")
                                if not primary_lot:
                                    primary_lot = lot
                            allocs.append((lot, take))
                            assigned += take
                        rem = qty_sent - assigned
                        if rem > EPS:
                            auto_lot = Lot._hutieu_auto_lot(line.product_id, company=False, prefix="CN")
                            if not primary_lot:
                                primary_lot = auto_lot
                            allocs.append((auto_lot, rem))
                super(HutieuBranchTransferLine, line.sudo()).write({
                    "qty_sent": qty_sent,
                    "qty_received": qty_sent,
                    "unit_cost": unit_cost,
                    "lot_id": primary_lot.id if primary_lot else False,
                })
                moves_data.append((line.product_id, qty_sent, allocs))
            if not moves_data:
                raise UserError(_("Nhập ít nhất 1 mặt hàng có SL thực xuất lớn hơn 0."))
            picking = rec._validate_internal_picking(
                src_comp,
                src_wh.int_type_id,
                src_wh.lot_stock_id,
                transit,
                moves_data,
                f"{rec.name} (Xuất -> {dest_wh.company_id.name})",
            )
            super(HutieuBranchTransfer, rec.sudo()).write({
                "out_picking_id": picking.id,
                "send_user_id": self.env.user.id,
                "shipped_at": fields.Datetime.now(),
                "state": "shipping",
            })
            PosConfig._hutieu_notify_tam_het(src_comp)
        return True

    def action_receive(self):
        self._check_kitchen_or_manager()
        self._lock_transfer()
        allowed = self.env.companies
        transit = self._get_transit_location()
        PosConfig = self.env["pos.config"].sudo()
        for rec in self:
            if rec.state != "shipping":
                continue
            src_wh = rec.sudo().src_branch_id.warehouse_id
            dest_wh = rec.sudo().dest_branch_id.warehouse_id
            src_comp = src_wh.company_id
            dest_comp = dest_wh.company_id
            if dest_comp not in allowed:
                raise AccessError(_("Chỉ nhân viên ở chi nhánh nhận (%s) hoặc Quản lý mới bấm Đã nhận.") % dest_comp.name)
            has_diff = any(abs(line.qty_received - line.qty_sent) > EPS for line in rec.line_ids)
            if has_diff and not (rec.discrepancy_note or "").strip():
                raise UserError(_("Có chênh lệch giữa SL thực xuất và SL thực nhận. Vui lòng nhập Lý do chênh lệch."))

            # Đọc chính xác các lô đã xuất từ out_picking_id để giữ nguyên số lô & hạn sử dụng khi nhận.
            shipped_lots_by_prod = {}
            for ml in rec.sudo().out_picking_id.move_line_ids:
                shipped_lots_by_prod.setdefault(ml.product_id.id, []).append([ml.lot_id, ml.quantity])

            Lot = self.env["stock.lot"].sudo()

            def pop_shipped_lots(product, qty_needed):
                if product.tracking == "none":
                    return []
                pool = shipped_lots_by_prod.get(product.id, [])
                result = []
                rem = qty_needed
                for entry in pool:
                    if rem <= EPS:
                        break
                    if entry[1] <= EPS:
                        continue
                    take = min(rem, entry[1])
                    lot = Lot._hutieu_make_shared_if_safe(entry[0]) if entry[0] else False
                    result.append((lot, take))
                    entry[1] -= take
                    rem -= take
                if rem > EPS:
                    fallback = (pool[-1][0] if pool and pool[-1][0] else Lot._hutieu_auto_lot(product, company=False, prefix="CN"))
                    result.append((fallback, rem))
                return result

            in_moves = []
            shortage_by_loss = {}
            surplus_by_loss = {}
            for line in rec.line_ids:
                if line.qty_received < 0:
                    raise ValidationError(_("Số lượng thực nhận không được âm."))
                diff = line.qty_sent - line.qty_received
                if line.qty_received > EPS:
                    recv_allocs = pop_shipped_lots(line.product_id, line.qty_received)
                    in_moves.append((line.product_id, line.qty_received, recv_allocs))
                if diff > EPS:
                    loss_loc = rec._get_loss_location(line.product_id, src_comp)
                    loss_allocs = pop_shipped_lots(line.product_id, diff)
                    shortage_by_loss.setdefault(loss_loc, []).append((line.product_id, diff, loss_allocs))
                elif diff < -EPS:
                    loss_loc = rec._get_loss_location(line.product_id, src_comp)
                    surplus_qty = -diff
                    surplus_lot = line.sudo().lot_id
                    if line.product_id.tracking != "none" and not surplus_lot:
                        surplus_lot = Lot._hutieu_auto_lot(line.product_id, company=False, prefix="CN")
                    surplus_allocs = [(surplus_lot, surplus_qty)] if line.product_id.tracking != "none" else []
                    surplus_by_loss.setdefault(loss_loc, []).append((line.product_id, surplus_qty, surplus_allocs))

            loss_picking = False
            for loss_loc, moves_data in surplus_by_loss.items():
                loss_picking = rec._validate_internal_picking(
                    src_comp,
                    src_wh.int_type_id,
                    loss_loc,
                    transit,
                    moves_data,
                    f"{rec.name} (Nhận dư)",
                )

            in_picking = False
            if in_moves:
                in_picking = rec._validate_internal_picking(
                    dest_comp,
                    dest_wh.int_type_id,
                    transit,
                    dest_wh.lot_stock_id,
                    in_moves,
                    f"{rec.name} (Nhận <- {src_comp.name})",
                )

            for loss_loc, moves_data in shortage_by_loss.items():
                loss_picking = rec._validate_internal_picking(
                    src_comp,
                    src_wh.int_type_id,
                    transit,
                    loss_loc,
                    moves_data,
                    f"{rec.name} (Hao hụt vận chuyển)",
                )

            super(HutieuBranchTransfer, rec.sudo()).write({
                "in_picking_id": in_picking.id if in_picking else False,
                "loss_picking_id": loss_picking.id if loss_picking else False,
                "receive_user_id": self.env.user.id,
                "received_at": fields.Datetime.now(),
                "state": "received",
            })
            PosConfig._hutieu_notify_tam_het(dest_comp)
        return True

    def action_cancel(self):
        self._check_kitchen_or_manager()
        self._lock_transfer()
        self._check_branch_involvement()
        for rec in self:
            if rec.state in ("shipping", "received"):
                raise UserError(_("Phiếu đang giao hoặc đã nhận, không thể hủy trực tiếp; hãy xác nhận số thực nhận để xử lý chênh lệch."))
            super(HutieuBranchTransfer, rec.sudo()).write({"state": "cancel"})
        return True

    def _open_picking_action(self, picking):
        self.ensure_one()
        return {
            "type": "ir.actions.act_window",
            "res_model": "stock.picking",
            "res_id": picking.id,
            "view_mode": "form",
        }

    def action_view_out_picking(self):
        return self._open_picking_action(self.out_picking_id)

    def action_view_in_picking(self):
        return self._open_picking_action(self.in_picking_id)

    def action_view_loss_picking(self):
        return self._open_picking_action(self.loss_picking_id)


class HutieuBranchTransferLine(models.Model):
    _name = "hutieu.branch.transfer.line"
    _description = "Chi tiết hàng ship nội bộ"

    transfer_id = fields.Many2one("hutieu.branch.transfer", required=True, ondelete="cascade", index=True)
    product_id = fields.Many2one(
        "product.product", "Mặt hàng", required=True, domain=TRANSFER_PRODUCT_DOMAIN,
    )
    lot_id = fields.Many2one(
        "stock.lot", "Số lô",
        domain="[('product_id', '=', product_id)]",
        help="Để trống để hệ thống tự chọn lô còn hạn gần hết hạn nhất (FEFO).",
    )
    expiration_date = fields.Datetime(related="lot_id.expiration_date", string="Hạn sử dụng")
    uom_id = fields.Many2one(related="product_id.uom_id", string="Đơn vị")
    src_available_qty = fields.Float(
        "Tồn kho gửi", digits="Product Unit", compute="_compute_src_available_qty",
    )
    qty_requested = fields.Float("SL yêu cầu", digits="Product Unit", required=True, default=1.0)
    qty_sent = fields.Float("SL thực xuất", digits="Product Unit", default=0.0)
    qty_received = fields.Float("SL thực nhận", digits="Product Unit", default=0.0)
    qty_diff = fields.Float("Chênh lệch", digits="Product Unit", compute="_compute_amounts", store=True)
    currency_id = fields.Many2one(related="transfer_id.currency_id")
    unit_cost = fields.Monetary("Đơn giá vốn", default=0.0, groups=MANAGER)
    amount_total = fields.Monetary("Thành tiền", compute="_compute_amounts", store=True, groups=MANAGER)
    loss_amount = fields.Monetary("Hao hụt", compute="_compute_amounts", store=True, groups=MANAGER)
    note = fields.Char("Ghi chú")

    @api.onchange("product_id")
    def _onchange_product_cost(self):
        is_mgr = self.env.user.has_group(MANAGER)
        for line in self:
            src_comp = line.transfer_id.sudo().src_company_id
            if is_mgr and line.product_id and src_comp:
                line.unit_cost = line.product_id.sudo().with_company(src_comp).standard_price
            if line.transfer_id.state in ("draft", "requested") and line.qty_requested and not line.qty_sent:
                line.qty_sent = line.qty_requested

    @api.onchange("qty_requested")
    def _onchange_qty_requested_sync_sent(self):
        for line in self:
            if line.transfer_id.state in ("draft", "requested"):
                line.qty_sent = line.qty_requested

    @api.depends("product_id", "lot_id", "transfer_id.src_branch_id")
    def _compute_src_available_qty(self):
        Quant = self.env["stock.quant"].sudo()
        now = fields.Datetime.now()
        for line in self:
            loc = line.transfer_id.sudo().src_branch_id.warehouse_id.lot_stock_id
            if not line.product_id or not loc:
                line.src_available_qty = 0.0
                continue
            domain = [("product_id", "=", line.product_id.id), ("location_id", "=", loc.id)]
            if line.sudo().lot_id:
                domain.append(("lot_id", "=", line.sudo().lot_id.id))
            else:
                domain += ["|", "|", ("lot_id", "=", False), ("lot_id.expiration_date", "=", False), ("lot_id.expiration_date", ">=", now)]
            quants = Quant.search(domain)
            line.src_available_qty = sum(quants.mapped("available_quantity"))

    @api.depends(
        "qty_sent", "qty_received", "qty_requested", "unit_cost",
        "transfer_id.state", "product_id.standard_price",
    )
    def _compute_amounts(self):
        for line in self:
            state = line.transfer_id.state
            line.qty_diff = (line.qty_received - line.qty_sent) if state in ("shipping", "received") else 0.0
            cost = line.sudo().unit_cost
            src_comp = line.transfer_id.sudo().src_company_id
            if not cost and state in ("draft", "requested") and line.product_id and src_comp:
                cost = line.product_id.sudo().with_company(src_comp).standard_price
            qty = line.qty_received if state == "received" else (line.qty_sent or line.qty_requested)
            line.amount_total = qty * cost
            shortage = max(0.0, line.qty_sent - line.qty_received) if state in ("shipping", "received") else 0.0
            line.loss_amount = shortage * cost

    @api.constrains("product_id")
    def _check_product(self):
        for line in self:
            if not line.product_id.filtered_domain(TRANSFER_PRODUCT_DOMAIN):
                raise ValidationError(
                    _("Chỉ chuyển Nguyên liệu, Nước lèo, Đồ uống đóng chai/lon hoặc Dụng cụ có theo dõi tồn kho.")
                )

    @api.constrains("qty_requested", "qty_sent", "qty_received")
    def _check_quantities(self):
        for line in self:
            vals = (line.qty_requested, line.qty_sent, line.qty_received)
            if any(not isfinite(v) or v < 0 for v in vals):
                raise ValidationError(_("Số lượng chuyển hàng phải là số không âm."))

    @api.model_create_multi
    def create(self, vals_list):
        default_tid = self.env.context.get("default_transfer_id")
        transfers = self.env["hutieu.branch.transfer"].browse(
            [t for vals in vals_list if (t := vals.get("transfer_id", default_tid))]
        )
        transfers._lock_transfer()
        if any(t.state not in ("draft", "requested") for t in transfers):
            raise UserError(_("Chỉ thêm dòng hàng khi phiếu đang Nháp hoặc Chờ xuất."))
        for vals in vals_list:
            if "qty_sent" not in vals and vals.get("qty_requested", 1.0) > 0:
                vals["qty_sent"] = vals.get("qty_requested", 1.0)
        lines = super().create(vals_list)
        lines._check_product()
        return lines

    def write(self, values):
        transfers = self.transfer_id | self.env["hutieu.branch.transfer"].browse(values.get("transfer_id") or [])
        transfers._lock_transfer()
        for t in transfers:
            if t.state in ("received", "cancel"):
                raise UserError(_("Phiếu đã nhận hoặc đã hủy, không thể sửa chi tiết hàng."))
            if t.state == "shipping" and (set(values.keys()) - {"qty_received", "note"}):
                raise UserError(_("Khi đang giao chỉ được sửa SL thực nhận và ghi chú dòng."))
        return super().write(values)

    @api.ondelete(at_uninstall=False)
    def _prevent_shipped_line_unlink(self):
        if any(line.transfer_id.state not in ("draft", "requested") for line in self):
            raise UserError(_("Không xóa dòng hàng khi phiếu đã xuất giao."))
