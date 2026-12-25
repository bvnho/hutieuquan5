from odoo import api, fields, models


class PosConfig(models.Model):
    _inherit = "pos.config"

    @api.model_create_multi
    def create(self, vals_list):
        # Module om_pos_ui (Odoo Mates) đặt kiểu "Touch & Scan" xanh lá cho mọi quầy mới, che mất giao diện POS của quán.
        if "om_ui_style" in self._fields:
            for vals in vals_list:
                vals.setdefault("om_ui_style", "stock")
        return super().create(vals_list)

    def get_statistics_for_session(self, session):
        """Thẻ quầy: Odoo viết cứng ngày kiểu "Dec 25" và chữ "orders"."""
        so_lieu = super().get_statistics_for_session(session)
        if (self.env.lang or "").startswith("vi"):
            if session.start_at:
                so_lieu["date"]["start_date"] = fields.Datetime.context_timestamp(self, session.start_at).strftime("%d/%m")
            for dong in so_lieu["orders"].values():
                if dong and dong.get("display"):
                    dong["display"] = dong["display"].replace(" orders)", " đơn)").replace(" order)", " đơn)")
        return so_lieu

    @api.model
    def hutieu_quay_ban(self):
        """Quầy bán ở mọi chi nhánh người dùng được vào, kể cả chi nhánh chưa chọn ở góc phải (nút mở bán ở thanh bên)."""
        if not self.env.user.has_group("point_of_sale.group_pos_user"):
            return []
        cong_ty = self.env.user.company_ids
        quay = self.with_context(allowed_company_ids=cong_ty.ids).search([("company_id", "in", cong_ty.ids)])
        hien_tai = self.env.company
        return [{
            "id": q.id,
            "ten": q.name,
            "chi_nhanh": q.company_id.name,
            "cong_ty_id": q.company_id.id,
            "dang_mo": q.current_session_state == "opened",
        } for q in quay.sorted(lambda q: (q.company_id != hien_tai, q.company_id.name, q.name))]
