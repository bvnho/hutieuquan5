"""Dữ liệu cho tab Hôm nay và tab Tôi của app mobile (theo vai trò người đăng nhập)."""
import datetime as pydatetime

import pytz

from odoo import api, fields, models


class HutieuMobileHome(models.AbstractModel):
    _inherit = "hutieu.mobile.ui"

    def _has(self, xmlid):
        return bool(self.env.ref(xmlid, raise_if_not_found=False)) and self.env.user.has_group(xmlid)

    def _day_bounds(self, day=None):
        tz = pytz.timezone(self.env.user.tz or "Asia/Ho_Chi_Minh")
        day = day or fields.Date.context_today(self)
        start = tz.localize(pydatetime.datetime.combine(day, pydatetime.time.min)).astimezone(pytz.utc).replace(tzinfo=None)
        return start, start + pydatetime.timedelta(days=1)

    def _action_ref(self, xmlid):
        action = self.env.ref(xmlid, raise_if_not_found=False)
        return action.id if action else False

    @api.model
    def mobile_me(self):
        """Vai trò + hồ sơ người đăng nhập (để app chọn tab Bán hàng hay Bếp)."""
        user = self.env.user
        emp = user.employee_id
        roles = {
            "manager": self._has("hutieu_shop.group_hutieu_manager") or user.has_group("base.group_system"),
            "cashier": self._has("hutieu_shop.group_hutieu_cashier") or self._has("point_of_sale.group_pos_user"),
            "kitchen": self._has("hutieu_shop.group_hutieu_kitchen"),
        }
        hours_week = 0.0
        if emp and "hr.attendance" in self.env:
            today = fields.Date.context_today(self)
            start, _end = self._day_bounds(today - pydatetime.timedelta(days=today.weekday()))
            atts = self.env["hr.attendance"].sudo().search([("employee_id", "=", emp.id), ("check_in", ">=", start)])
            hours_week = sum(atts.mapped("worked_hours"))
        slips = []
        if emp and "hr.payslip" in self.env:
            for s in self.env["hr.payslip"].sudo().search([("employee_id", "=", emp.id), ("state", "in", ("done", "paid", "verify"))],
                                                          order="date_from desc", limit=6):
                net = sum(s.line_ids.filtered(lambda l: l.code == "NET").mapped("total"))
                slips.append({"id": s.id, "name": s.number or s.name,
                              "period": f"{s.date_from:%m/%Y}", "net": net, "state": s.state})
        return {
            "user": {"id": user.id, "name": user.name, "login": user.login, "lang": user.lang, "tz": user.tz},
            "employee": {"id": emp.id, "name": emp.name, "job": emp.job_title or "",
                         "department": emp.department_id.name or "", "company": self.env.company.name} if emp else False,
            "roles": roles,
            "hours_week": round(hours_week, 2),
            "payslips": slips,
            "actions": {
                "broth": self._action_ref("hutieu_shop.action_hutieu_broth_batch"),
                "stock": self._action_ref("hutieu_shop.action_hutieu_stock"),
                "menu": self._action_ref("hutieu_shop.action_hutieu_menu_items"),
                "bom": self._action_ref("hutieu_shop.action_hutieu_bom"),
                "attendance": self._action_ref("hutieu_shop.action_hutieu_attendance"),
                "sales": self._action_ref("hutieu_shop.hutieu_sale_report_action"),
            },
        }

    @api.model
    def mobile_today(self):
        """Thẻ việc cần làm trong ngày theo vai trò."""
        me = self.mobile_me()
        roles = me["roles"]
        start, end = self._day_bounds()
        cards = []
        # nồi nước lèo đang chuẩn bị (bếp, quản lý)
        if (roles["kitchen"] or roles["manager"]) and "hutieu.broth.batch" in self.env:
            Broth = self.env["hutieu.broth.batch"]
            drafts = Broth.search([("state", "=", "draft")], limit=5)
            done_today = Broth.search([("state", "=", "done"), ("date", "=", fields.Date.context_today(self))])
            cards.append({
                "kind": "broth", "title": "Nồi nước lèo",
                "value": f"{sum(done_today.mapped('qty_cooked')):g} lít đã nấu hôm nay",
                "lines": [f"{b.name} · {b.qty_planned:g} L đang chuẩn bị" for b in drafts] or ["Không có nồi đang chuẩn bị"],
                "action": me["actions"]["broth"],
            })
        # tồn nguyên liệu sắp hết (bếp, quản lý)
        if (roles["kitchen"] or roles["manager"]) and "product.product" in self.env:
            low = self.env["product.product"].search([("hutieu_type", "in", ("ingredient", "broth"))]).filtered(
                lambda p: p.qty_available <= 0)[:5]
            if low:
                cards.append({"kind": "stock", "title": "Nguyên liệu cần nhập", "value": f"{len(low)} mặt hàng hết hoặc âm kho",
                              "lines": [f"{p.name}: {p.qty_available:g} {p.uom_id.name}" for p in low],
                              "action": me["actions"]["stock"]})
        # doanh số hôm nay (quản lý)
        if roles["manager"] and "hutieu.sale.report" in self.env:
            rows = self.env["hutieu.sale.report"].search([("date", "=", fields.Date.context_today(self))])
            amount = sum(rows.mapped("amount"))
            margin = sum(rows.mapped("margin"))
            cur = self.env.company.currency_id
            top = {}
            for r in rows:
                top[r.product_id.display_name] = top.get(r.product_id.display_name, 0) + r.qty
            cards.append({"kind": "sales", "title": "Doanh số hôm nay", "value": cur.format(amount),
                          "lines": [f"Lãi gộp {cur.format(margin)}"] +
                                   [f"{q:g} × {n}" for n, q in sorted(top.items(), key=lambda x: -x[1])[:3]],
                          "action": me["actions"]["sales"]})
        # việc được giao từ các module công việc (nếu có)
        for model, title, domain in (
            ("hutieu.ticket", "Phiếu hỗ trợ của tôi", [("user_id", "=", self.env.uid), ("state", "not in", ("done", "cancel"))]),
            ("hutieu.appointment", "Lịch hẹn hôm nay", [("start_at", ">=", start), ("start_at", "<", end), ("state", "!=", "cancel")]),
        ):
            if model in self.env:
                Model = self.env[model]
                dom = [d for d in domain if d[0] in Model._fields]
                try:
                    recs = Model.search(dom, limit=5)
                except Exception:
                    continue
                if recs:
                    cards.append({"kind": model, "title": title, "value": f"{len(recs)} việc",
                                  "lines": [r.display_name for r in recs], "model": model})
        return {"me": me, "cards": cards}

    @api.model
    def mobile_change_password(self, old_password, new_password):
        return self.env.user.change_password(old_password, new_password)
