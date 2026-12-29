from odoo import api, fields, models
from odoo.exceptions import AccessError, UserError


class MoMayChamCong(models.TransientModel):
    """Mỗi chi nhánh có một máy chấm công riêng, chỉ hiện nhân viên của chi nhánh đó.
    Người quản lý nhiều chi nhánh được hỏi trước khi mở, để không mở nhầm máy của công ty mẹ."""

    _name = "hutieu.may.cham.cong"
    _description = "Mở máy chấm công"

    chi_nhanh_ids = fields.Many2many("res.company", compute="_compute_chi_nhanh_ids")
    company_id = fields.Many2one("res.company", "Chi nhánh", required=True, domain="[('id', 'in', chi_nhanh_ids)]",
                                 default=lambda self: self._chi_nhanh_mac_dinh())

    @api.model
    def _chi_nhanh(self):
        """Nơi có nhân viên chấm công: bỏ công ty mẹ khi người dùng quản lý chi nhánh con của nó."""
        cong_ty = self.env.user.company_ids
        return cong_ty.filtered(lambda c: not c.sudo().child_ids & cong_ty)

    @api.model
    def _chi_nhanh_mac_dinh(self):
        chi_nhanh = self._chi_nhanh()
        return self.env.company if self.env.company in chi_nhanh else chi_nhanh[:1]

    def _compute_chi_nhanh_ids(self):
        self.chi_nhanh_ids = self._chi_nhanh()

    @api.model
    def _mo_link(self, cong_ty):
        return {"type": "ir.actions.act_url", "url": cong_ty.sudo().attendance_kiosk_url, "target": "new"}

    @api.model
    def bam_nut(self):
        if not self.env.user.has_group("hutieu_shop.group_hutieu_manager"):
            raise AccessError("Chỉ quản lý được mở máy chấm công chung.")
        chi_nhanh = self._chi_nhanh()
        if len(chi_nhanh) == 1:
            return self._mo_link(chi_nhanh)
        return {"type": "ir.actions.act_window", "name": "Mở máy chấm công", "res_model": self._name,
                "view_mode": "form", "views": [(False, "form")], "target": "new"}

    def mo_may(self):
        self.ensure_one()
        if self.company_id not in self._chi_nhanh():
            raise UserError("Hãy chọn chi nhánh bạn quản lý.")
        return {**self._mo_link(self.company_id), "close": True}
