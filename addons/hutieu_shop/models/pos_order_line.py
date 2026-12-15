from odoo import api, fields, models


class PosOrderLine(models.Model):
    _inherit = "pos.order.line"

    hutieu_cost = fields.Float(
        "Giá vốn định mức", readonly=True, copy=False,
        help="Số lượng × giá vốn định mức của món tại thời điểm bán (theo định lượng).",
    )

    @api.model_create_multi
    def create(self, vals_list):
        lines = super().create(vals_list)
        for line in lines:
            line.hutieu_cost = line.qty * line.product_id.standard_price
        return lines
