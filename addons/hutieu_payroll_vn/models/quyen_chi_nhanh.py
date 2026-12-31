from odoo import api, models

# Cấu trúc và quy tắc lương nằm ở công ty mẹ. Quy tắc quyền gốc của module lương chỉ cho đúng công ty đang chọn,
# nên quản lý chi nhánh không thấy cấu trúc nào và không lập được phiếu lương.
QUY_TAC = ("hr_payroll_structure_rule_company", "hr_salary_rule_company", "hr_salary_category_rule_company",
           "hr_contribution_register_rule_company")
TEN = "Hủ tiếu: chi nhánh đọc dữ liệu lương của công ty mẹ"


class IrRule(models.Model):
    _inherit = "ir.rule"

    @api.model
    def _hutieu_chi_nhanh_doc_cau_truc_luong(self):
        """Chạy mỗi lần cập nhật module. Chi nhánh được đọc; sửa, tạo, xóa vẫn chỉ trong công ty của mình."""
        for ten in QUY_TAC:
            goc = self.env.ref(f"payroll.{ten}", raise_if_not_found=False)
            if not goc:
                continue
            goc.perm_read = False
            if not self.search_count([("name", "=", TEN), ("model_id", "=", goc.model_id.id)]):
                self.create({
                    "name": TEN, "model_id": goc.model_id.id,
                    "domain_force": "['|', ('company_id', '=', False), ('company_id', 'parent_of', company_ids)]",
                    "perm_read": True, "perm_write": False, "perm_create": False, "perm_unlink": False,
                })
