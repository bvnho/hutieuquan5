from odoo import fields, models, tools

from ..models.product_template import HUTIEU_TYPES


class HutieuSaleReport(models.Model):
    """Doanh số quán hủ tiếu: mỗi dòng = một món, trong một ngày, tại một điểm bán (POS)."""

    _name = "hutieu.sale.report"
    _description = "Báo cáo doanh số quán hủ tiếu"
    _auto = False
    _order = "date desc"

    date = fields.Date("Ngày", readonly=True)
    pos_config_id = fields.Many2one("pos.config", "Điểm bán / chi nhánh", readonly=True)
    employee_id = fields.Many2one("hr.employee", "Nhân viên bán", readonly=True)
    product_id = fields.Many2one("product.product", "Món", readonly=True)
    hutieu_type = fields.Selection(HUTIEU_TYPES, "Loại", readonly=True)
    qty = fields.Float("Số lượng", readonly=True)
    amount = fields.Float("Doanh thu (gồm thuế)", readonly=True)
    amount_untaxed = fields.Float("Doanh thu (chưa thuế)", readonly=True)
    cost = fields.Float("Giá vốn", readonly=True)
    margin = fields.Float("Lãi gộp", readonly=True)
    order_count = fields.Integer("Số đơn", readonly=True)

    def init(self):
        tools.drop_view_if_exists(self.env.cr, self._table)
        self.env.cr.execute(f"""
            CREATE OR REPLACE VIEW {self._table} AS (
                SELECT
                    MIN(l.id) AS id,
                    (o.date_order AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS date,
                    o.config_id AS pos_config_id,
                    o.employee_id AS employee_id,
                    l.product_id AS product_id,
                    pt.hutieu_type AS hutieu_type,
                    SUM(l.qty) AS qty,
                    SUM(l.price_subtotal_incl) AS amount,
                    SUM(l.price_subtotal) AS amount_untaxed,
                    ROUND(SUM(COALESCE(NULLIF(l.hutieu_cost, 0), l.total_cost, 0))::numeric) AS cost,
                    ROUND(SUM(l.price_subtotal - COALESCE(NULLIF(l.hutieu_cost, 0), l.total_cost, 0))::numeric) AS margin,
                    COUNT(DISTINCT o.id) AS order_count
                FROM pos_order_line l
                JOIN pos_order o ON o.id = l.order_id
                JOIN product_product pp ON pp.id = l.product_id
                JOIN product_template pt ON pt.id = pp.product_tmpl_id
                WHERE o.state IN ('paid', 'done', 'invoiced')
                GROUP BY 2, 3, 4, 5, 6
            )
        """)
