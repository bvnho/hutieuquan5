from odoo import api, fields, models


class PosOrderLine(models.Model):
    _inherit = "pos.order.line"

    hutieu_cost = fields.Float(
        "Giá vốn định mức", readonly=True, copy=False,
        help="Số lượng × giá vốn định mức của món tại thời điểm bán (theo định lượng).",
    )

    hutieu_dish_uuid = fields.Char(
        "Topping của tô", readonly=True, index="btree_not_null", copy=False,
        help="uuid của dòng tô mà topping này được thêm vào.",
    )

    @api.model
    def _load_pos_data_fields(self, config):
        return [*super()._load_pos_data_fields(config), "hutieu_dish_uuid"]

    def _hutieu_theo_to(self):
        """Xếp topping ngay sau tô của nó (topping có thể được thêm sau khi đã gọi món khác)."""
        uuids = set(self.mapped("uuid"))
        result = self.browse()
        for line in self.filtered(lambda l: not l.hutieu_dish_uuid or l.hutieu_dish_uuid not in uuids):
            result += line + self.filtered(lambda t: t.hutieu_dish_uuid and t.hutieu_dish_uuid == line.uuid)
        return result

    @api.model_create_multi
    def create(self, vals_list):
        lines = super().create(vals_list)
        for line in lines:
            line.hutieu_cost = line.qty * line.product_id.standard_price
        return lines

    def write(self, vals):
        """Đơn lưu từ lúc chưa trả tiền: đổi số lượng thì giá vốn định mức đổi theo."""
        result = super().write(vals)
        if "qty" in vals or "product_id" in vals:
            for line in self.filtered(lambda l: l.order_id.state == "draft"):
                line.hutieu_cost = line.qty * line.product_id.standard_price
        return result
