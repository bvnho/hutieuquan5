from collections import defaultdict

from odoo import _, api, fields, models
from odoo.exceptions import AccessError, UserError


class HutieuPosTamHet(models.Model):
    """Trạng thái Tạm hết bằng tay cho từng món trên POS theo từng chi nhánh."""

    _name = "hutieu.pos.tam.het"
    _description = "Món tạm hết trên POS theo chi nhánh"
    _check_company_auto = True

    company_id = fields.Many2one(
        "res.company", "Chi nhánh", required=True, ondelete="cascade", index=True,
        default=lambda self: self.env.company,
    )
    product_tmpl_id = fields.Many2one(
        "product.template", "Món", required=True, ondelete="cascade", index=True,
    )

    _uniq_company_tmpl = models.Constraint(
        "unique (company_id, product_tmpl_id)",
        "Món này đã được đánh dấu tạm hết ở chi nhánh này.",
    )

    @api.model
    def _paused_template_ids(self, company_id):
        if not company_id:
            return set()
        return set(self.sudo().search([("company_id", "=", company_id)]).mapped("product_tmpl_id").ids)

    @api.model
    def _set_paused(self, company, templates, paused):
        if not company or not templates:
            return False
        existing = self.sudo().search([
            ("company_id", "=", company.id),
            ("product_tmpl_id", "in", templates.ids),
        ])
        changed = False
        if paused:
            existing_tmpl_ids = set(existing.mapped("product_tmpl_id").ids)
            to_create = [
                {"company_id": company.id, "product_tmpl_id": tmpl.id}
                for tmpl in templates if tmpl.id not in existing_tmpl_ids
            ]
            if to_create:
                self.sudo().create(to_create)
                changed = True
        elif existing:
            existing.unlink()
            changed = True
        if changed:
            templates.invalidate_recordset(["ht_tam_het"])
            self.env["pos.config"]._hutieu_notify_tam_het(company)
        return changed


class PosConfig(models.Model):
    _inherit = "pos.config"

    @api.model
    def _hutieu_notify_tam_het(self, company):
        paused = sorted(self.env["hutieu.pos.tam.het"].sudo()._paused_template_ids(company.id))
        configs = self.env["pos.session"].sudo().search([
            ("company_id", "=", company.id), ("state", "!=", "closed"),
        ]).mapped("config_id")
        for config in configs:
            config._notify("HUTIEU_TAM_HET", {"paused": paused})

    def hutieu_pos_ton_mon(self):
        """Thành phần mỗi đơn vị bán, tồn khả dụng ở vị trí xuất và món đang tạm hết của chi nhánh."""
        self.ensure_one()
        self.check_access("read")
        company = self.company_id
        if not self.env.user.has_group("point_of_sale.group_pos_user") or company not in self.env.companies:
            raise AccessError(_("Bạn không có quyền xem tồn kho của quầy này."))

        paused = sorted(self.env["hutieu.pos.tam.het"].sudo()._paused_template_ids(company.id))
        location = self.picking_type_id.default_location_src_id
        if not location or location.usage != "internal" or location.company_id != company:
            return {"recipes": {}, "available": {}, "paused": paused, "stock_ready": False}

        # Thu ngân chỉ nhận định lượng và số lượng có thể dùng tại kho của quầy.
        # Không cấp cho thu ngân quyền đọc bảng kho hay định lượng tổng quát.
        config = self.sudo().with_context(allowed_company_ids=[company.id])
        templates = config.env["product.template"]
        products = templates.search([
            *templates._load_pos_data_domain({}, config),
            ("hutieu_type", "in", ("dish", "topping", "drink")),
        ]).product_variant_ids
        kits = config.env["mrp.bom"]._bom_find(products, company_id=company.id, bom_type="phantom")
        recipes = {}
        for product in products:
            needs = defaultdict(float)
            if kit := kits.get(product):
                qty = product.uom_id._compute_quantity(1, kit.product_uom_id, round=False)
                _, components = kit.explode(product, qty / kit.product_qty)
                for line, values in components:
                    ingredient = line.product_id
                    if ingredient.is_storable:
                        needs[ingredient.id] += line.product_uom_id._compute_quantity(
                            values["qty"], ingredient.uom_id, round=False,
                        )
            elif product.is_storable:
                needs[product.id] = 1.0
            if needs:
                recipes[product.id] = dict(needs)

        ingredient_ids = {ingredient for recipe in recipes.values() for ingredient in recipe}
        available = dict.fromkeys(ingredient_ids, 0.0)
        now = fields.Datetime.now()
        for ingredient, on_hand, reserved in config.env["stock.quant"]._read_group(
            [
                ("company_id", "=", company.id),
                ("location_id", "child_of", location.id),
                ("location_id.usage", "=", "internal"),
                ("product_id", "in", list(ingredient_ids)),
                "|", "|",
                ("lot_id", "=", False),
                ("lot_id.expiration_date", "=", False),
                ("lot_id.expiration_date", ">=", now),
            ],
            ["product_id"],
            ["quantity:sum", "reserved_quantity:sum"],
        ):
            available[ingredient.id] = max(0.0, on_hand - reserved)
        return {"recipes": recipes, "available": available, "paused": paused, "stock_ready": True}

    def hutieu_pos_dat_tam_het(self, tmpl_id, tam_het):
        """Đặt hoặc bỏ trạng thái Tạm hết cho một món tại chi nhánh của quầy."""
        self.ensure_one()
        self.check_access("read")
        company = self.company_id
        if not self.env.user.has_group("point_of_sale.group_pos_user") or company not in self.env.companies:
            raise AccessError(_("Bạn không có quyền đổi trạng thái bán của quầy này."))
        tmpl = self.env["product.template"].sudo().browse(int(tmpl_id)).exists()
        if not tmpl or (not tmpl.available_in_pos and tmpl.hutieu_type not in ("dish", "topping", "drink")):
            raise UserError(_("Không tìm thấy món bán POS hợp lệ."))
        self.env["hutieu.pos.tam.het"].sudo()._set_paused(company, tmpl, bool(tam_het))
        return self.hutieu_pos_ton_mon()
