"""Hủy đơn chưa trả phải biết ai hủy, lúc nào, vì sao; món trong đơn giữ nguyên để quản lý xem lại."""
from odoo import api, fields, models

KHONG_LY_DO = "Không ghi lý do"


class PosOrder(models.Model):
    _inherit = "pos.order"

    hutieu_cancel_reason = fields.Char("Lý do hủy", readonly=True, copy=False)
    hutieu_cancel_by = fields.Char("Người hủy", readonly=True, copy=False)
    hutieu_cancel_date = fields.Datetime("Hủy lúc", readonly=True, copy=False)

    @api.model
    def sync_from_ui(self, orders):
        """Quầy web gửi lại nguyên đơn trước khi hủy. Lý do hủy chỉ ghi qua hutieu_cancel_note, không để bản cũ ghi đè."""
        for order in orders:
            for ten in ("hutieu_cancel_reason", "hutieu_cancel_by", "hutieu_cancel_date"):
                order.pop(ten, None)
        return super().sync_from_ui(orders)

    def hutieu_cancel_note(self, reason, by=None):
        """Quầy web gọi ngay trước khi hủy. by là thu ngân đang đăng nhập bằng PIN, khác tài khoản mở quầy."""
        self.check_access("write")
        self.filtered(lambda o: o.state == "draft").write({
            "hutieu_cancel_reason": str(reason or "").strip()[:200] or False,
            "hutieu_cancel_by": str(by or "").strip()[:100] or self.env.user.name,
        })
        return True

    def _create_order_picking(self):
        """Trừ kho khi bán là việc của hệ thống. Odoo đọc cả đơn mua lúc trừ kho nên thu ngân không bán được trên quầy web."""
        return super(PosOrder, self.sudo())._create_order_picking()

    def write(self, vals):
        if vals.get("state") == "cancel":
            for order in self.filtered(lambda o: o.state != "cancel" and o.lines):
                super(PosOrder, order).write({
                    "hutieu_cancel_reason": order.hutieu_cancel_reason or KHONG_LY_DO,
                    "hutieu_cancel_by": order.hutieu_cancel_by or self.env.user.name,
                    "hutieu_cancel_date": fields.Datetime.now(),
                })
        return super().write(vals)
