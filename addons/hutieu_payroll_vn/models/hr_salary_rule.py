from odoo import api, models

# Mã quy tắc -> (TK Nợ, TK Có) theo hệ thống tài khoản VN (l10n_vn)
VN_ACCOUNTS = {k: v for k, v in {'BASIC': (None, None), 'ALW': (None, None), 'GROSS': ('6411', '3341'), 'BHXH_NV': ('33831', '3341'), 'BHYT_NV': ('33841', '3341'), 'BHTN_NV': ('33861', '3341'), 'GIAM_TRU': (None, None), 'TN_TINH_THUE': (None, None), 'TNCN': ('33351', '3341'), 'NET': (None, None), 'BHXH_CTY': ('6411', '33831'), 'BHYT_CTY': ('6411', '33841'), 'BHTN_CTY': ('6411', '33861')}.items() if v[0]}


class HrSalaryRule(models.Model):
    _inherit = "hr.salary.rule"

    @api.model
    def _hutieu_setup_vn_accounting(self):
        """Tạo sổ nhật ký LUONG và gán TK Nợ/Có cho các quy tắc lương VN (theo mã tài khoản)."""
        Account = self.env["account.account"].with_company(self.env.company)
        acc = lambda code: Account.search([("code", "=", code)], limit=1)
        Journal = self.env["account.journal"]
        if not Journal.search([("code", "=", "LUONG"), ("company_id", "=", self.env.company.id)], limit=1):
            Journal.create({"name": "Lương", "code": "LUONG", "type": "general", "company_id": self.env.company.id})
        structure = self.env.ref("hutieu_payroll_vn.structure_vn_monthly")
        for rule in structure.rule_ids:
            if rule.code in VN_ACCOUNTS:
                debit, credit = VN_ACCOUNTS[rule.code]
                rule.write({"account_debit": acc(debit).id, "account_credit": acc(credit).id})
        return True

    @api.model
    def _hutieu_tai_khoan_chi_nhanh(self):
        """Tài khoản Nợ/Có lưu riêng từng công ty. Chi nhánh chưa đặt thì lấy theo công ty mẹ, không thì phiếu lương
        của chi nhánh chốt xong mà không sinh bút toán nào. Chỗ đã đặt riêng giữ nguyên."""
        for branch in self.env["res.company"].search([("parent_id", "!=", False)]):
            for rule in self.search([("company_id", "parent_of", branch.id)]):
                goc, rieng = rule.with_company(branch.root_id), rule.with_company(branch)
                if not rieng.account_debit and not rieng.account_credit and (goc.account_debit or goc.account_credit):
                    rieng.write({"account_debit": goc.account_debit.id, "account_credit": goc.account_credit.id})
        return True
