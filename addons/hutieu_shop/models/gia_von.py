"""Giá vốn, chi phí, lãi chỉ dành cho quản lý và kế toán.

Chặn ở mọi đường dữ liệu đi ra ngoài: đọc, tìm, lọc, nhóm, màn hình, tệp xuất. Bán hàng và xuất kho chạy bằng tài khoản
thu ngân, bếp vẫn cần giá vốn để tính sổ, nên code trên máy chủ lấy thuộc tính của bản ghi (line.product_id.standard_price)
như cũ. Đặt groups= trên ô thì Odoo chặn luôn cả các bước đó và thu ngân không bán được.
"""
from odoo import api, models
from odoo.exceptions import AccessError

DUOC_XEM = "hutieu_shop.group_hutieu_manager,base.group_system,account.group_account_readonly,account.group_account_invoice"
# Dấu riêng của máy chủ. So bằng `is` nên trình duyệt hay app gửi ngữ cảnh gì cũng không giả được.
NOI_BO = object()
LOI = "Chỉ quản lý được xem giá vốn, chi phí và lãi."


class HutieuGiaVon(models.AbstractModel):
    _name = "hutieu.gia.von"
    _description = "Ẩn giá vốn với thu ngân và bếp"

    _hutieu_gia_von = ()

    @api.model
    def _hutieu_o_an(self):
        if not self._hutieu_gia_von or self.env.su or self.env.user.has_groups(DUOC_XEM):
            return ()
        return self._hutieu_gia_von

    @api.model
    def _check_field_access(self, field, operation):
        super()._check_field_access(field, operation)
        if operation == "read" and self.env.context.get("hutieu_noi_bo") is not NOI_BO and field.name in self._hutieu_o_an():
            raise AccessError(LOI)

    def _fetch_field(self, field):
        # Chỉ được gọi khi code trên máy chủ lấy record.ô; read() của người dùng đi thẳng vào fetch().
        if self._hutieu_o_an():
            self = self.with_context(hutieu_noi_bo=NOI_BO)
        return super(HutieuGiaVon, self)._fetch_field(field)

    @api.model
    def fields_get(self, allfields=None, attributes=None):
        res = super().fields_get(allfields, attributes)
        for ten in self._hutieu_o_an():
            res.pop(ten, None)
        return res

    def onchange(self, values, field_names, fields_spec):
        an = self._hutieu_o_an()
        return super().onchange(values, field_names, {k: v for k, v in fields_spec.items() if k not in an})

    def export_data(self, fields_to_export):
        an = self._hutieu_o_an()
        if any(ten.split("/")[0] in an for ten in fields_to_export):
            raise AccessError(LOI)
        return super().export_data(fields_to_export)


class ProductTemplate(models.Model):
    _name = "product.template"
    _inherit = ["product.template", "hutieu.gia.von"]
    _hutieu_gia_von = ("standard_price",)

    @api.model
    def _load_pos_data_fields(self, config_id):
        an = self._hutieu_o_an()
        return [f for f in super()._load_pos_data_fields(config_id) if f not in an]

    def _convert_pos_data_currency(self, records, config, price_field, currency_field):
        if price_field not in self._hutieu_o_an():
            super()._convert_pos_data_currency(records, config, price_field, currency_field)


class ProductProduct(models.Model):
    _name = "product.product"
    _inherit = ["product.product", "hutieu.gia.von"]
    _hutieu_gia_von = ("standard_price", "avg_cost", "total_value", "suggest_estimated_price")

    @api.model
    def _load_pos_data_fields(self, config):
        an = self._hutieu_o_an()
        return [f for f in super()._load_pos_data_fields(config) if f not in an]

    def _convert_pos_data_currency(self, records, config, price_field, currency_field):
        if price_field not in self._hutieu_o_an():
            super()._convert_pos_data_currency(records, config, price_field, currency_field)


class ProductSupplierinfo(models.Model):
    _name = "product.supplierinfo"
    _inherit = ["product.supplierinfo", "hutieu.gia.von"]
    _hutieu_gia_von = ("price", "price_discounted")


class StockMove(models.Model):
    _name = "stock.move"
    _inherit = ["stock.move", "hutieu.gia.von"]
    _hutieu_gia_von = ("price_unit", "value", "value_manual", "standard_price", "remaining_value", "value_justification")


class StockLot(models.Model):
    _name = "stock.lot"
    _inherit = ["stock.lot", "hutieu.gia.von"]
    _hutieu_gia_von = ("standard_price", "avg_cost", "total_value")


class PurchaseOrder(models.Model):
    _name = "purchase.order"
    _inherit = ["purchase.order", "hutieu.gia.von"]
    _hutieu_gia_von = ("amount_untaxed", "amount_tax", "amount_total", "amount_total_cc", "tax_totals")


class PurchaseOrderLine(models.Model):
    _name = "purchase.order.line"
    _inherit = ["purchase.order.line", "hutieu.gia.von"]
    _hutieu_gia_von = ("price_unit", "price_unit_product_uom", "price_unit_discounted", "technical_price_unit",
                       "price_subtotal", "price_total", "price_tax", "price_total_cc")


class PosOrder(models.Model):
    _name = "pos.order"
    _inherit = ["pos.order", "hutieu.gia.von"]
    _hutieu_gia_von = ("margin", "margin_percent")


class PosOrderLine(models.Model):
    _name = "pos.order.line"
    _inherit = ["pos.order.line", "hutieu.gia.von"]
    _hutieu_gia_von = ("total_cost", "margin", "margin_percent", "hutieu_cost")


class ReportPosOrder(models.Model):
    _name = "report.pos.order"
    _inherit = ["report.pos.order", "hutieu.gia.von"]
    _hutieu_gia_von = ("margin",)


class IrUiView(models.Model):
    _inherit = "ir.ui.view"

    def _postprocess_access_rights(self, tree):
        """Gỡ các ô đã ẩn khỏi màn hình, kể cả bảng con nằm trong màn hình của model khác."""
        an = {}
        for node in tree.xpath("//*[@model_access_rights]"):
            Model = self.env[node.get("model_access_rights")]
            an[node] = getattr(Model, "_hutieu_o_an", tuple)()
        for goc, ten_o in an.items():
            if not ten_o:
                continue
            for node in goc.xpath(".//field[@name] | .//label[@for]"):
                # node cùng tên nằm trong bảng con thuộc về model của bảng con
                cha = next((c for c in node.iterancestors() if c in an), None)
                if cha is goc and (node.get("name") in ten_o or node.get("for") in ten_o):
                    node.set("__hutieu_an__", "1")
        for node in tree.xpath("//*[@__hutieu_an__]"):
            cha, truoc, duoi = node.getparent(), node.getprevious(), node.tail
            cha.remove(node)
            if duoi and truoc is not None:
                truoc.tail = (truoc.tail or "") + duoi
            elif duoi:
                cha.text = (cha.text or "") + duoi
        return super()._postprocess_access_rights(tree)
