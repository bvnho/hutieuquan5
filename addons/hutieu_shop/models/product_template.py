from odoo import api, fields, models

HUTIEU_TYPES = [
    ("dish", "Món hủ tiếu"),
    ("topping", "Topping thêm"),
    ("drink", "Đồ uống"),
    ("ingredient", "Nguyên liệu"),
    ("broth", "Nước lèo"),
]


class ProductTemplate(models.Model):
    _inherit = "product.template"

    hutieu_type = fields.Selection(
        HUTIEU_TYPES,
        string="Loại (quán hủ tiếu)",
        index=True,
        help="Phân loại dùng cho các menu và báo cáo của app Quán hủ tiếu.",
    )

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
