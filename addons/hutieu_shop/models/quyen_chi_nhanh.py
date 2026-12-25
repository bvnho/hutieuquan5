from odoo import api, models

# Dữ liệu dùng chung do công ty mẹ giữ. Quy tắc gốc chỉ cho đọc khi đang chọn đúng công ty mẹ,
# nên ai chỉ chọn một chi nhánh sẽ gặp "Lỗi truy cập" (vd. mở Thảo luận có kênh WhatsApp).
QUY_TAC = {"om.whatsapp.account": ("[('company_id', 'in', company_ids)]", "[('company_id', 'parent_of', company_ids)]")}


class IrRule(models.Model):
    _inherit = "ir.rule"

    @api.model
    def _hutieu_chi_nhanh_doc_du_lieu_cong_ty_me(self):
        """Chạy mỗi lần cập nhật module. Quyền theo nhóm và theo người dùng giữ nguyên."""
        for model, (cu, moi) in QUY_TAC.items():
            self.search([("model_id.model", "=", model), ("domain_force", "=", cu)]).domain_force = moi
