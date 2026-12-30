from odoo import _, api, fields, models
from odoo.exceptions import AccessError

HUTIEU_TYPES = [
    ("dish", "Món hủ tiếu"),
    ("topping", "Topping thêm"),
    ("drink", "Đồ uống"),
    ("ingredient", "Nguyên liệu"),
    ("broth", "Nước lèo"),
    ("tool", "Dụng cụ"),
]


class ProductTemplate(models.Model):
    _inherit = "product.template"

    hutieu_type = fields.Selection(
        HUTIEU_TYPES,
        string="Loại (quán hủ tiếu)",
        index=True,
        help="Phân loại dùng cho các menu và báo cáo của app Quán hủ tiếu.",
    )
    ht_tam_het = fields.Boolean(
        string="Tạm hết (chi nhánh)",
        compute="_compute_ht_tam_het",
        inverse="_inverse_ht_tam_het",
        search="_search_ht_tam_het",
        help="Đánh dấu tạm hết trên POS của chi nhánh hiện tại.",
    )

    @api.depends_context("company")
    def _compute_ht_tam_het(self):
        paused = self.env["hutieu.pos.tam.het"].sudo()._paused_template_ids(self.env.company.id)
        for tmpl in self:
            tmpl.ht_tam_het = tmpl.id in paused

    def _inverse_ht_tam_het(self):
        TamHet = self.env["hutieu.pos.tam.het"].sudo()
        TamHet._set_paused(self.env.company, self.filtered("ht_tam_het"), True)
        TamHet._set_paused(self.env.company, self.filtered(lambda t: not t.ht_tam_het), False)

    def _search_ht_tam_het(self, operator, value):
        paused = list(self.env["hutieu.pos.tam.het"].sudo()._paused_template_ids(self.env.company.id))
        want = (operator in ("=", "in") and bool(value)) or (operator in ("!=", "not in") and not bool(value))
        return [("id", "in" if want else "not in", paused)]

    def _check_hutieu_tam_het_rights(self):
        u = self.env.user
        if not (u.has_group("hutieu_shop.group_hutieu_manager") or u.has_group("point_of_sale.group_pos_user")):
            raise AccessError(_("Bạn không có quyền đổi trạng thái tạm hết của món."))
        if self.env.company not in self.env.companies:
            raise AccessError(_("Bạn không có quyền thao tác ở chi nhánh này."))

    def action_hutieu_tam_het(self):
        self._check_hutieu_tam_het_rights()
        self.env["hutieu.pos.tam.het"].sudo()._set_paused(self.env.company, self, True)
        return True

    def action_hutieu_ban_lai(self):
        self._check_hutieu_tam_het_rights()
        self.env["hutieu.pos.tam.het"].sudo()._set_paused(self.env.company, self, False)
        return True

    @api.model
    def _hutieu_update_kit_costs(self, include_broth=True):
        """Tính lại giá vốn định mức theo định lượng (BOM).

        * Nước lèo: theo công thức nồi, chỉ khi chưa có nồi nào nấu xong
          (khi đã nấu, giá vốn lấy theo chi phí thực của nồi gần nhất).
        * Món và topping: tổng chi phí nguyên liệu trong kit của món.
        """
        if include_broth:
            batches = self.env["hutieu.broth.batch"]
            for broth in self.search([("hutieu_type", "=", "broth"), ("bom_ids", "!=", False)]):
                if not batches.search_count([("product_id.product_tmpl_id", "=", broth.id), ("state", "=", "done")]):
                    broth.button_bom_cost()
        for tmpl in self.search([("hutieu_type", "in", ("dish", "topping")), ("bom_ids", "!=", False)]):
            tmpl.button_bom_cost()
        return True

    # ---------- Topping gợi ý trên POS ----------
    # Chọn một tô ở POS sẽ hiện danh sách topping (pos_optional_product_ids) để thêm.
    # Mỗi topping vẫn là một món riêng có định lượng, nên kho vẫn trừ đúng.

    def _hutieu_pos_toppings(self):
        return self.search([("hutieu_type", "=", "topping"), ("available_in_pos", "=", True)])

    @api.model
    def _hutieu_link_toppings(self):
        """Gắn tất cả topping làm gợi ý cho mọi món hủ tiếu (chỉ thêm, không gỡ)."""
        toppings = self._hutieu_pos_toppings()
        for dish in self.search([("hutieu_type", "=", "dish")]):
            missing = toppings - dish.pos_optional_product_ids
            if missing:
                dish.pos_optional_product_ids = [fields.Command.link(t.id) for t in missing]
        return True

    def _hutieu_sync_toppings(self):
        """Món mới: nhận mọi topping. Topping mới: được gắn vào mọi món."""
        dishes = self.filtered(lambda t: t.hutieu_type == "dish")
        if dishes:
            toppings = self._hutieu_pos_toppings()
            for dish in dishes:
                missing = toppings - dish.pos_optional_product_ids
                if missing:
                    dish.pos_optional_product_ids = [fields.Command.link(t.id) for t in missing]
        new_toppings = self.filtered(lambda t: t.hutieu_type == "topping" and t.available_in_pos)
        if new_toppings:
            for dish in self.search([("hutieu_type", "=", "dish")]):
                missing = new_toppings - dish.pos_optional_product_ids
                if missing:
                    dish.pos_optional_product_ids = [fields.Command.link(t.id) for t in missing]

    @api.model_create_multi
    def create(self, vals_list):
        templates = super().create(vals_list)
        templates._hutieu_sync_toppings()
        return templates

    def write(self, vals):
        res = super().write(vals)
        if {"hutieu_type", "available_in_pos"} & set(vals):
            self._hutieu_sync_toppings()
        return res
