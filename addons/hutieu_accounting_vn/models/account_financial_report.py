from odoo import api, fields, models


class AccountFinancialReport(models.Model):
    _inherit = "account.financial.report"

    hutieu_prefixes = fields.Char(
        "Đầu số tài khoản (VN)",
        help="Danh sách đầu số tài khoản, cách nhau dấu phẩy, ví dụ 111,112,113. "
             "Thêm dấu - phía trước để loại trừ, ví dụ 331,-3312.",
    )
    hutieu_term = fields.Selection(
        [("any", "Tất cả"), ("short", "Chỉ ngắn hạn"), ("long", "Chỉ dài hạn")],
        "Kỳ hạn", default="any",
        help="Hệ thống tài khoản VN tách nhiều tài khoản thành '- ngắn hạn' / '- dài hạn' theo tên.",
    )

    @staticmethod
    def _hutieu_is_long(account):
        names = " ".join(filter(None, [account.with_context(lang="vi_VN").name, account.with_context(lang="en_US").name])).lower()
        return "dài hạn" in names or "long term" in names or "long-term" in names

    @api.model
    def _hutieu_refresh_accounts(self):
        """Gán tài khoản cho các dòng báo cáo VN theo đầu số (chạy lại khi thêm tài khoản mới)."""
        Account = self.env["account.account"].with_company(self.env.company)
        accounts = Account.search([])
        for line in self.search([("hutieu_prefixes", "!=", False)]):
            parts = [p.strip() for p in line.hutieu_prefixes.split(",") if p.strip()]
            inc = [p for p in parts if not p.startswith("-")]
            exc = [p[1:] for p in parts if p.startswith("-")]
            matched = accounts.filtered(
                lambda a: any(a.code.startswith(p) for p in inc) and not any(a.code.startswith(p) for p in exc)
            )
            if line.hutieu_term == "short":
                matched = matched.filtered(lambda a: not self._hutieu_is_long(a))
            elif line.hutieu_term == "long":
                matched = matched.filtered(lambda a: self._hutieu_is_long(a))
            line.write({"type": "accounts", "account_ids": [(6, 0, matched.ids)]})
        return True

    @api.model
    def hutieu_open_vn_report(self, xmlid):
        return self.env.ref(xmlid).action_open_report()
