from datetime import datetime, timedelta

from odoo import Command, _, api, fields, models
from odoo.exceptions import AccessError, UserError

EXPIRY_TYPES = ("ingredient", "broth", "drink")
EPS = 1e-6


def _default_expiry_days(name, hutieu_type):
    """Số ngày (hạn sử dụng, cảnh báo trước hạn) mặc định theo nhóm hàng quán hủ tiếu."""
    low = (name or "").lower()
    if hutieu_type == "broth":
        return 1, 1
    if hutieu_type == "drink":
        if "sâm" in low or "nhà làm" in low:
            return 4, 1
        return 180, 15
    if any(k in low for k in ("bánh hủ tiếu", "giá", "hẹ", "xà lách", "rau")):
        return 2, 1
    if any(k in low for k in ("thịt", "tôm tươi", "mực tươi", "gan", "củ cải", "xương")):
        return 3, 1
    if "trứng" in low:
        return 14, 3
    if any(k in low for k in ("khô", "đường")):
        return 90, 15
    return 7, 2


class ProductTemplateExpiry(models.Model):
    _inherit = "product.template"

    @api.model_create_multi
    def create(self, vals_list):
        for vals in vals_list:
            htype = vals.get("hutieu_type")
            if htype in EXPIRY_TYPES and vals.get("is_storable") and vals.get("tracking", "none") == "none":
                exp_days, alert_days = _default_expiry_days(vals.get("name"), htype)
                vals.setdefault("tracking", "lot")
                vals.setdefault("use_expiration_date", True)
                vals.setdefault("expiration_time", exp_days)
                vals.setdefault("use_time", exp_days)
                vals.setdefault("removal_time", exp_days)
                vals.setdefault("alert_time", alert_days)
        return super().create(vals_list)

    @api.model
    def _hutieu_setup_expiry(self):
        """Bật theo dõi Lô & Hạn sử dụng (FEFO) cho nguyên liệu, nước lèo và đồ uống lưu kho."""
        fefo = self.env.ref("product_expiry.removal_fefo", raise_if_not_found=False)
        if fefo:
            warehouses = self.env["stock.warehouse"].sudo().search([])
            for wh in warehouses:
                loc = wh.lot_stock_id
                if loc and not loc.removal_strategy_id:
                    loc.removal_strategy_id = fefo.id

        # Tắt hỏi số lô thủ công trên POS để thu ngân bán nhanh; hậu trường tự trừ lô FEFO còn hạn.
        pos_types = self.env["pos.config"].sudo().search([]).mapped("picking_type_id")
        if pos_types:
            pos_types.write({"use_create_lots": False, "use_existing_lots": False})

        templates = self.sudo().search([
            ("hutieu_type", "in", EXPIRY_TYPES),
            ("is_storable", "=", True),
        ])
        for tmpl in templates:
            vals = {}
            if tmpl.tracking == "none":
                vals["tracking"] = "lot"
            if not tmpl.use_expiration_date:
                vals["use_expiration_date"] = True
            if not tmpl.expiration_time:
                exp_days, alert_days = _default_expiry_days(tmpl.name, tmpl.hutieu_type)
                vals.update({
                    "expiration_time": exp_days,
                    "use_time": exp_days,
                    "removal_time": exp_days,
                    "alert_time": alert_days,
                })
            if vals:
                tmpl.write(vals)
        return True


class StockLotExpiry(models.Model):
    _inherit = "stock.lot"

    @api.model
    def _hutieu_auto_lot(self, product, company=False, prefix="LOT", name=None, expiration_date=None):
        """Tạo số lô có sẵn hạn sử dụng (mặc định dùng chung xuyên chi nhánh với company_id=False)."""
        now = fields.Datetime.now()
        exp_days = product.expiration_time or _default_expiry_days(product.name, product.hutieu_type)[0]
        alert_days = product.alert_time or _default_expiry_days(product.name, product.hutieu_type)[1]
        exp_dt = expiration_date or (now + timedelta(days=exp_days))
        alert_dt = exp_dt - timedelta(days=min(alert_days, exp_days))
        if not name:
            stamp = fields.Date.context_today(self).strftime("%Y%m%d")
            base = f"{prefix}-{stamp}"
            existing_cnt = self.sudo().search_count([
                ("product_id", "=", product.id),
                ("name", "=like", f"{base}%"),
            ])
            seq = existing_cnt + 1
            while True:
                candidate = f"{base}-{seq:03d}"
                if not self.sudo().search_count([("product_id", "=", product.id), ("name", "=", candidate)]):
                    name = candidate
                    break
                seq += 1
        vals = {
            "name": name,
            "product_id": product.id,
            "company_id": company.id if company else False,
            "expiration_date": exp_dt,
            "removal_date": exp_dt,
            "use_date": exp_dt,
            "alert_date": alert_dt,
        }
        return self.sudo().create(vals)

    @api.model
    def _hutieu_make_shared_if_safe(self, lot):
        """Chuyển lô sang dùng chung (company_id=False) nếu không trùng tên, để ship nội bộ giữ nguyên HSD."""
        if not lot or not lot.company_id:
            return lot
        conflict = self.sudo().search_count([
            ("id", "!=", lot.id),
            ("product_id", "=", lot.product_id.id),
            ("name", "=", lot.name),
        ])
        if not conflict:
            lot.sudo().company_id = False
        return lot


class StockQuantExpiry(models.Model):
    _inherit = "stock.quant"

    ht_expiry_state = fields.Selection(
        [
            ("expired", "Đã hết hạn"),
            ("soon", "Sắp hết hạn"),
            ("ok", "Còn hạn"),
            ("none", "Chưa có hạn"),
        ],
        string="Tình trạng hạn",
        compute="_compute_ht_expiry_state",
        search="_search_ht_expiry_state",
    )

    @api.depends("lot_id.expiration_date", "lot_id.alert_date", "expiration_date", "product_id.alert_time")
    def _compute_ht_expiry_state(self):
        now = fields.Datetime.now()
        for quant in self:
            exp = quant.expiration_date or quant.lot_id.expiration_date
            if not exp:
                quant.ht_expiry_state = "none"
            elif exp < now:
                quant.ht_expiry_state = "expired"
            else:
                alert = quant.lot_id.alert_date
                if not alert:
                    alert_days = quant.product_id.alert_time or 2
                    alert = exp - timedelta(days=alert_days)
                quant.ht_expiry_state = "soon" if alert <= now else "ok"

    @api.model
    def _search_ht_expiry_state(self, operator, value):
        now = fields.Datetime.now()
        soon_cutoff = now + timedelta(days=2)
        if operator not in ("=", "!=", "in", "not in"):
            return []
        states = [value] if isinstance(value, str) else list(value or [])
        positive = operator in ("=", "in")
        # Hỗ trợ lọc các trạng thái phổ biến nhất
        subdomains = []
        if "expired" in states:
            subdomains.append([("expiration_date", "!=", False), ("expiration_date", "<", now)])
        if "soon" in states:
            subdomains.append([
                ("expiration_date", "!=", False),
                ("expiration_date", ">=", now),
                "|",
                ("lot_id.alert_date", "<=", now),
                "&", ("lot_id.alert_date", "=", False), ("expiration_date", "<=", soon_cutoff),
            ])
        if "ok" in states:
            subdomains.append([
                ("expiration_date", "!=", False),
                ("expiration_date", ">=", now),
                "|",
                ("lot_id.alert_date", ">", now),
                "&", ("lot_id.alert_date", "=", False), ("expiration_date", ">", soon_cutoff),
            ])
        if "none" in states:
            subdomains.append([("expiration_date", "=", False)])
        if not subdomains:
            return [("id", "=", 0)] if positive else []
        domain = subdomains[0]
        for sub in subdomains[1:]:
            domain = ["|"] + domain + sub
        return domain if positive else ["!"] + domain

    @api.model
    def _hutieu_pick_fefo_lots(self, product, location, qty, company):
        """Chọn lô còn hạn ưu tiên hết hạn trước (FEFO). Trả về danh sách [(lot_record, take_qty)]."""
        if qty <= EPS or not product or not location:
            return []
        now = fields.Datetime.now()
        quants = self.sudo().search([
            ("company_id", "=", company.id),
            ("location_id", "child_of", location.id),
            ("location_id.usage", "=", "internal"),
            ("product_id", "=", product.id),
            ("quantity", ">", 0.0),
            "|", "|",
            ("lot_id", "=", False),
            ("lot_id.expiration_date", "=", False),
            ("lot_id.expiration_date", ">=", now),
        ])
        quants = quants.sorted(
            key=lambda q: (
                q.lot_id.expiration_date or datetime.max,
                q.lot_id.id == 0,
                q.in_date or datetime.max,
                q.id,
            )
        )
        allocations = []
        remaining = qty
        for q in quants:
            avail = q.quantity - q.reserved_quantity
            if avail <= EPS:
                continue
            take = min(remaining, avail)
            allocations.append((q.lot_id, take))
            remaining -= take
            if remaining <= EPS:
                break
        return allocations

    def action_hutieu_scrap_expired(self):
        """Hủy toàn bộ tồn khả dụng của các lô đã chọn vào hao hụt hết hạn."""
        u = self.env.user
        if not (u.has_group("hutieu_shop.group_hutieu_kitchen") or u.has_group("hutieu_shop.group_hutieu_manager")):
            raise AccessError(_("Chỉ nhân viên Bếp hoặc Quản lý mới được hủy hàng hết hạn."))
        allowed = self.env.companies
        PosConfig = self.env["pos.config"].sudo()
        scrapped = 0
        notified_companies = self.env["res.company"]
        for quant in self:
            if quant.company_id not in allowed:
                raise AccessError(_("Bạn không có quyền thao tác ở chi nhánh %s.") % quant.company_id.name)
            if quant.location_id.usage != "internal":
                continue
            qty = max(0.0, quant.quantity - quant.reserved_quantity)
            if qty <= EPS:
                continue
            scrap_vals = {
                "product_id": quant.product_id.id,
                "scrap_qty": qty,
                "product_uom_id": quant.product_uom_id.id,
                "location_id": quant.location_id.id,
                "company_id": quant.company_id.id,
                "origin": _("Hủy hàng hết hạn (%s)") % (quant.lot_id.name or quant.product_id.display_name),
            }
            if quant.lot_id:
                scrap_vals["lot_id"] = quant.lot_id.id
            scrap = self.env["stock.scrap"].sudo().with_company(quant.company_id).create(scrap_vals)
            scrap.with_context(skip_expired=True).action_validate()
            scrapped += 1
            notified_companies |= quant.company_id
        if not scrapped:
            raise UserError(_("Không có tồn kho khả dụng (> 0) nào để hủy."))
        for comp in notified_companies:
            PosConfig._hutieu_notify_tam_het(comp)
        return True


class StockMovePosExpiry(models.Model):
    _inherit = "stock.move"

    def _add_mls_related_to_order(self, related_order_lines, are_qties_done=True):
        """Với đơn POS không nhập lô thủ công, tự động trừ đúng lô CÒN HẠN gần hết hạn nhất (FEFO)."""
        auto_fefo_moves = self.filtered(
            lambda m: are_qties_done
            and m.product_id.tracking != "none"
            and m.location_id.usage == "internal"
            and not m.picking_type_id.use_existing_lots
            and not m.picking_type_id.use_create_lots
        )
        other_moves = self - auto_fefo_moves
        if other_moves:
            super(StockMovePosExpiry, other_moves)._add_mls_related_to_order(
                related_order_lines, are_qties_done=are_qties_done
            )
        Quant = self.env["stock.quant"].sudo()
        MoveLine = self.env["stock.move.line"].sudo()
        for move in auto_fefo_moves:
            qty_needed = move.product_uom._compute_quantity(
                move.product_uom_qty, move.product_id.uom_id, round=False
            )
            if qty_needed <= EPS:
                continue
            allocations = Quant._hutieu_pick_fefo_lots(
                move.product_id, move.location_id, qty_needed, move.company_id
            )
            move.sudo().move_line_ids.unlink()
            assigned = 0.0
            ml_vals = []
            for lot, take in allocations:
                if take <= EPS:
                    continue
                assigned += take
                ml_vals.append({
                    "move_id": move.id,
                    "picking_id": move.picking_id.id,
                    "product_id": move.product_id.id,
                    "product_uom_id": move.product_id.uom_id.id,
                    "quantity": take,
                    "location_id": move.location_id.id,
                    "location_dest_id": move.location_dest_id.id,
                    "company_id": move.company_id.id,
                    "lot_id": lot.id if lot else False,
                    "picked": True,
                })
            remainder = qty_needed - assigned
            if remainder > EPS:
                ml_vals.append({
                    "move_id": move.id,
                    "picking_id": move.picking_id.id,
                    "product_id": move.product_id.id,
                    "product_uom_id": move.product_id.uom_id.id,
                    "quantity": remainder,
                    "location_id": move.location_id.id,
                    "location_dest_id": move.location_dest_id.id,
                    "company_id": move.company_id.id,
                    "lot_id": False,
                    "picked": True,
                })
            if ml_vals:
                MoveLine.create(ml_vals)
