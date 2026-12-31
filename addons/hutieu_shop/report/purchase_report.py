from odoo import fields, models, tools

from ..models.product_template import HUTIEU_TYPES
from ..models.supplier_management import SUPPLY_CATEGORIES


class HutieuPurchaseReport(models.Model):
    """Phân tích mua hàng & biến động giá nhập theo nhà cung cấp, nguyên liệu, chi nhánh."""

    _name = "hutieu.purchase.report"
    _description = "Báo cáo giá nhập & nguồn hàng"
    _auto = False
    _order = "date desc, id desc"

    date = fields.Date("Ngày nhập", readonly=True)
    order_id = fields.Many2one("purchase.order", "Đơn nhập", readonly=True)
    company_id = fields.Many2one("res.company", "Chi nhánh", readonly=True)
    partner_id = fields.Many2one("res.partner", "Nhà cung cấp", readonly=True)
    ht_supply_category = fields.Selection(SUPPLY_CATEGORIES, "Nhóm NCC", readonly=True)
    product_id = fields.Many2one("product.product", "Mặt hàng", readonly=True)
    hutieu_type = fields.Selection(HUTIEU_TYPES, "Loại hàng", readonly=True)
    product_uom_id = fields.Many2one("uom.uom", "Đơn vị", readonly=True)
    qty = fields.Float("Số lượng nhập", readonly=True)
    price_unit = fields.Float("Đơn giá TB", aggregator="avg", readonly=True)
    price_min = fields.Float("Giá thấp nhất", aggregator="min", readonly=True)
    price_max = fields.Float("Giá cao nhất", aggregator="max", readonly=True)
    amount_untaxed = fields.Float("Thành tiền (chưa thuế)", readonly=True)
    amount_total = fields.Float("Tổng tiền (gồm thuế)", readonly=True)
    order_count = fields.Integer("Số dòng nhập", readonly=True)

    def init(self):
        tools.drop_view_if_exists(self.env.cr, self._table)
        self.env.cr.execute(f"""
            CREATE OR REPLACE VIEW {self._table} AS (
                SELECT
                    l.id AS id,
                    (COALESCE(o.date_approve, o.date_order) AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS date,
                    o.id AS order_id,
                    o.company_id AS company_id,
                    o.partner_id AS partner_id,
                    rp.ht_supply_category AS ht_supply_category,
                    l.product_id AS product_id,
                    pt.hutieu_type AS hutieu_type,
                    l.product_uom_id AS product_uom_id,
                    l.product_qty AS qty,
                    l.price_unit AS price_unit,
                    l.price_unit AS price_min,
                    l.price_unit AS price_max,
                    l.price_subtotal AS amount_untaxed,
                    l.price_total AS amount_total,
                    1 AS order_count
                FROM purchase_order_line l
                JOIN purchase_order o ON o.id = l.order_id
                JOIN res_partner rp ON rp.id = o.partner_id
                JOIN product_product pp ON pp.id = l.product_id
                JOIN product_template pt ON pt.id = pp.product_tmpl_id
                WHERE o.state IN ('purchase', 'done')
                  AND l.display_type IS NULL
                  AND l.product_id IS NOT NULL
            )
        """)
