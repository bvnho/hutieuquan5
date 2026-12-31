"""Bản điện thoại cho các màn hình web viết bằng JS (client action):
báo cáo biểu đồ/pivot, Báo cáo tổng quan (spreadsheet), Thảo luận, đối soát ngân hàng (Odoo Mates), máy chấm công.
Mọi thao tác chạy bằng quyền người đăng nhập.
"""
import json

from lxml import etree
from markupsafe import Markup, escape

from odoo import api, fields, models
from odoo.exceptions import AccessError, UserError
from odoo.tools import html2plaintext

from .dich_bao_cao import dich

REC_METHODS = {
    # tên gọi từ app -> (model, hàm Odoo Mates, có bản ghi hay không)
    "search": ("account.bank.statement.line", "om_bank_rec_search_transactions", False),
    "get": ("account.bank.statement.line", "om_bank_rec_get_data", True),
    "candidates": ("account.bank.statement.line", "om_bank_rec_candidates", True),
    "preview": ("account.bank.statement.line", "om_bank_rec_preview", True),
    "validate": ("account.bank.statement.line", "om_bank_rec_validate", True),
    "undo": ("account.bank.statement.line", "om_bank_rec_undo", True),
    "writeoffs": ("account.bank.statement.line", "om_bank_rec_model_writeoffs", True),
    "auto": ("account.bank.statement.line", "om_bank_rec_auto_reconcile", False),
    "review": ("account.bank.statement.line", "om_bank_rec_set_review", True),
    "groups": ("account.move.line", "om_open_items_search_groups", False),
    "lines": ("account.move.line", "om_open_items_get_lines", False),
    "match": ("account.move.line", "om_open_items_reconcile", False),
}


class HutieuMobileMore(models.AbstractModel):
    _inherit = "hutieu.mobile.ui"

    # ------------------------------------------------------------------ chuyển client action -> màn hình app
    @api.model
    def _normalize_action(self, action, active=None):
        if (isinstance(action, dict) and action.get("tag") == "hutieu_operations.board"
                and (action.get("params") or {}).get("tab") == "shift"):
            action = self.env["ir.actions.act_window"]._for_xml_id("hutieu_operations.action_shift")
        if isinstance(action, dict):
            atype, tag = action.get("type"), action.get("tag")
            if atype == "ir.actions.client" and tag in ("mail.discuss_notification_settings_action",
                                                         "mail.discuss_call_settings_action"):
                settings = self.env["res.users.settings"]._find_or_create_for_user(self.env.user)
                return {"type": "window", "name": action.get("name") or "Cài đặt", "model": "res.users.settings",
                        "res_id": settings.id, "target": "current", "domain": [], "context": {},
                        "views": [[False, "form"]], "help": "", "limit": 1}
            if atype == "ir.actions.client" and tag == "om_bank_reconciliation":
                params = action.get("params") or {}
                return {"type": "native", "screen": "open_items" if params.get("mode") == "open_items" else "bank_rec",
                        "name": action.get("name") or "", "params": params}
            if atype == "ir.actions.client" and tag in ("mail.action_discuss", "discuss"):
                return {"type": "native", "screen": "discuss", "name": action.get("name") or "Thảo luận"}
            if atype == "ir.actions.client" and tag == "action_spreadsheet_dashboard":
                return {"type": "native", "screen": "dashboards", "name": action.get("name") or ""}
            if atype == "ir.actions.client" and tag == "om_report":
                ctx = action.get("context") or {}
                if isinstance(ctx, str):
                    ctx = self._eval(ctx, {})
                return {"type": "native", "screen": "om_report", "name": action.get("name") or "",
                        "params": {"model": ctx.get("om_report_model"), "variant": ctx.get("om_report_variant") or False}}
            if atype == "ir.actions.client" and tag in ("om_academy.academy", "om_stock_barcode.app",
                                                         "event.event_barcode_scan_view"):
                params = dict(action.get("params") or {})
                ctx = action.get("context") or {}
                if isinstance(ctx, str):
                    ctx = self._eval(ctx, {})
                params.setdefault("event_id", ctx.get("default_event_id") or ctx.get("active_id") or False)
                screen = {"om_academy.academy": "academy", "om_stock_barcode.app": "barcode",
                          "event.event_barcode_scan_view": "event_desk"}[tag]
                return {"type": "native", "screen": screen, "name": action.get("name") or "", "params": params}
            if atype == "ir.actions.client" and tag in ("website_preview", "backend_dashboard"):
                model = "website.page" if tag == "website_preview" else "website.visitor"
                xmlid = "website.action_website_pages_list" if tag == "website_preview" else "website.website_visitors_action"
                if model in self.env and self.env.ref(xmlid, raise_if_not_found=False):
                    return super()._normalize_action(self.env["ir.actions.act_window"]._for_xml_id(xmlid), active)
            if atype == "ir.actions.client" and tag == "display_notification":
                params = action.get("params") or {}
                return {"type": "notify", "name": str(params.get("title") or action.get("name") or ""),
                        "message": html2plaintext(str(params.get("message") or "")).strip(),
                        "level": params.get("type") or "info"}
            # App mở máy của chi nhánh đang chọn trên thanh trên, nên không cần hộp chọn chi nhánh của web
            if (atype == "ir.actions.act_url" and "/hr_attendance/" in (action.get("url") or "")
                    or action.get("res_model") == "hutieu.may.cham.cong"):
                return {"type": "native", "screen": "kiosk", "name": action.get("name") or "Máy chấm công"}
        result = super()._normalize_action(action, active)
        if result.get("model") == "hutieu.shift":
            result["context"]["allowed_company_ids"] = (self.env.company | self.env.user.company_ids).ids
        return result

    # ------------------------------------------------------------------ báo cáo biểu đồ / pivot
    def _group_label(self, value):
        if isinstance(value, (list, tuple)):
            return str(value[1]) if len(value) > 1 else str(value[0])
        if value is False or value is None:
            return "Chưa có"
        return str(value)

    @api.model
    def mobile_report(self, model, domain=None, groupby=None, measure=None, view_id=False):
        Model = self.env[model]
        meta = Model.fields_get(attributes=["string", "type", "store", "aggregator", "groupable"])
        rows, measures = [], []
        for vt in ("graph", "pivot"):
            try:
                arch = etree.fromstring(Model.get_views([(view_id if vt == "graph" else False, vt)])["views"][vt]["arch"])
            except Exception:
                continue
            for f in arch.iter("field"):
                name = f.get("name")
                if name not in meta and name != "__count":
                    continue
                if f.get("type") == "measure":
                    measures.append(name)
                elif f.get("type") in (None, "row", "col") and f.get("invisible") not in ("1", "True"):
                    interval = f.get("interval")
                    if meta[name]["type"] in ("date", "datetime"):
                        rows.append(f"{name}:{interval or 'month'}")
                    else:
                        rows.append(name)
        numeric = [n for n, f in meta.items() if f["type"] in ("integer", "float", "monetary") and f.get("store")
                   and f.get("aggregator") and n != "id"]
        measures = list(dict.fromkeys(measures + numeric))[:12]
        options = list(dict.fromkeys(rows + [
            (f"{n}:month" if f["type"] in ("date", "datetime") else n)
            for n, f in meta.items()
            if f.get("store") and f.get("groupable", True) and f["type"] in ("many2one", "selection", "date", "datetime")
            and n not in ("create_uid", "write_uid", "company_id", "currency_id")
        ]))[:20]
        groupby = groupby or (options[0] if options else False)
        measure = measure or (measures[0] if measures else "__count")
        aggregate = "__count" if measure == "__count" else f"{measure}:{meta[measure].get('aggregator') or 'sum'}"
        groups = []
        if groupby:
            for g in Model.formatted_read_group(list(domain or []), [groupby], [aggregate], limit=80):
                groups.append({"label": self._group_label(g[groupby]), "value": g.get(aggregate) or 0,
                               "domain": g.get("__extra_domain") or []})
        else:
            groups.append({"label": "Tổng", "value": Model.search_count(domain or []) if measure == "__count"
                           else sum(Model.search(domain or []).mapped(measure)), "domain": []})
        is_date = groupby and ":" in groupby
        if not is_date:
            groups.sort(key=lambda g: -abs(g["value"] or 0))

        def label(n):
            base = n.split(":")[0]
            return "Số lượng" if n == "__count" else meta.get(base, {}).get("string", base) + (
                {"day": " (ngày)", "week": " (tuần)", "month": " (tháng)", "quarter": " (quý)", "year": " (năm)"}.get(n.split(":")[1], "") if ":" in n else "")

        return {
            "groupby": groupby, "measure": measure,
            "groupbys": [{"name": n, "string": label(n)} for n in options],
            "measures": [{"name": "__count", "string": "Số lượng"}] + [{"name": n, "string": label(n)} for n in measures],
            "money": measure != "__count" and meta.get(measure, {}).get("type") == "monetary",
            "groups": groups,
            "total": sum(g["value"] or 0 for g in groups),
        }

    # ------------------------------------------------------------------ Báo cáo tổng quan (spreadsheet)
    @api.model
    def mobile_dashboards(self):
        if "spreadsheet.dashboard" not in self.env:
            return []
        out = []
        for group in self.env["spreadsheet.dashboard.group"].search([]):
            dashboards = group.published_dashboard_ids if "published_dashboard_ids" in group._fields else group.dashboard_ids
            items = [{"id": d.id, "name": dich(self.env, d.name)} for d in dashboards]
            if items:
                out.append({"name": dich(self.env, group.name), "dashboards": items})
        return out

    @staticmethod
    def _agg(Model, measure):
        """Số liệu kiểu pivot: cộng số, đếm khác nhau với trường liên kết (vd. số đơn)."""
        field = Model._fields.get(measure)
        if not field or measure == "__count":
            return "__count"
        if field.type in ("integer", "float", "monetary"):
            return f"{measure}:sum"
        return f"{measure}:count_distinct"

    def _dash_groups(self, model, domain, groupby, measure, limit=12):
        Model = self.env[model]
        aggregate = self._agg(Model, measure)
        res = []
        for g in Model.formatted_read_group(domain, [groupby] if groupby else [], [aggregate], limit=limit):
            res.append({"label": self._group_label(g[groupby]) if groupby else "Tổng", "value": g.get(aggregate) or 0})
        return res

    @api.model
    def mobile_dashboard(self, dashboard_id):
        dash = self.env["spreadsheet.dashboard"].browse(int(dashboard_id))
        data = json.loads(dash.spreadsheet_data or "{}")
        blocks = []
        for sheet in data.get("sheets", []):
            for fig in sheet.get("figures", []):
                d = fig.get("data") or {}
                meta = d.get("metaData") or {}
                if not str(d.get("type", "")).startswith("odoo_") or not meta.get("resModel"):
                    continue
                params = d.get("searchParams") or {}
                groupby = (meta.get("groupBy") or [None])[0]
                try:
                    groups = self._dash_groups(meta["resModel"], params.get("domain") or [], groupby, meta.get("measure"))
                except Exception:
                    continue
                Model = self.env[meta["resModel"]]
                m = meta.get("measure")
                title = (d.get("title") or {}).get("text") or (Model._fields[m].string if m in Model._fields else "Số lượng")
                money = m in Model._fields and Model._fields[m].type == "monetary"
                blocks.append({"kind": "chart", "mode": str(d["type"]).replace("odoo_", ""), "title": dich(self.env, title),
                               "money": money, "groups": groups})
        for pid, pivot in (data.get("pivots") or {}).items():
            model = pivot.get("model")
            if not model or model not in self.env:
                continue
            rows = [r.get("fieldName") + (f":{r['granularity']}" if r.get("granularity") else "")
                    for r in pivot.get("rows") or [] if r.get("fieldName")]
            measures = [m.get("fieldName") if isinstance(m, dict) else m for m in pivot.get("measures") or []][:2] or ["__count"]
            Model = self.env[model]
            try:
                aggs = [self._agg(Model, m) for m in measures]
                result = Model.formatted_read_group(pivot.get("domain") or [], rows[:1], aggs, limit=15)
            except Exception:
                continue
            blocks.append({
                "kind": "table", "title": dich(self.env, pivot.get("name") or Model._description),
                "columns": [dich(self.env, Model._fields[m]._description_string(self.env), cot=True) if m in Model._fields
                            else "Số lượng" for m in measures],
                "money": [m in Model._fields and Model._fields[m].type == "monetary" for m in measures],
                "rows": [{"label": self._group_label(g[rows[0]]) if rows else "Tổng",
                          "values": [g.get(a) or 0 for a in aggs]} for g in result],
            })
        if not blocks:
            blocks = self._finance_blocks()
        return {"name": dich(self.env, dash.name), "blocks": blocks}

    def _finance_blocks(self):
        """Dashboard chỉ có công thức ô tính (lãi lỗ, tổng quan kế toán): tính số chính từ sổ cái năm nay."""
        if "account.move.line" not in self.env:
            return []
        Line = self.env["account.move.line"]
        year_start = fields.Date.context_today(self).replace(month=1, day=1)
        base = [("parent_state", "=", "posted"), ("company_id", "=", self.env.company.id)]
        sums = dict(
            (k[0] if isinstance(k, tuple) else k, v)
            for k, v in Line._read_group(base + [("date", ">=", year_start)], ["account_type"], ["balance:sum"])
        )
        income = -sum(v for k, v in sums.items() if k in ("income", "income_other"))
        expense = sum(v for k, v in sums.items() if k in ("expense", "expense_depreciation", "expense_direct_cost"))
        balances = dict(
            (k, v) for k, v in Line._read_group(base, ["account_type"], ["balance:sum"])
        )
        rows = [
            ("Doanh thu năm nay", income), ("Chi phí năm nay", expense), ("Lợi nhuận năm nay", income - expense),
            ("Phải thu khách hàng", balances.get("asset_receivable", 0)),
            ("Phải trả nhà cung cấp", -balances.get("liability_payable", 0)),
            ("Tiền và ngân hàng", balances.get("asset_cash", 0)),
        ]
        return [{"kind": "table", "title": "Số liệu chính (từ sổ cái)", "columns": ["Số tiền"], "money": [True],
                 "rows": [{"label": label, "values": [value]} for label, value in rows]}]

    # ------------------------------------------------------------------ Thảo luận
    @api.model
    def mobile_channels(self):
        partner = self.env.user.partner_id
        members = self.env["discuss.channel.member"].search([("partner_id", "=", partner.id)])
        out = []
        for m in members:
            ch = m.channel_id
            last = self.env["mail.message"].search([("model", "=", "discuss.channel"), ("res_id", "=", ch.id),
                                                    ("message_type", "in", ("comment", "notification"))],
                                                   order="id desc", limit=1)
            name = ch.name
            if ch.channel_type == "chat":
                others = ch.channel_member_ids.partner_id - partner
                name = others[:1].name or ch.name
            out.append({"id": ch.id, "name": name, "type": ch.channel_type,
                        "unread": m.message_unread_counter if "message_unread_counter" in m._fields else 0,
                        "last": html2plaintext(last.body or "").strip()[:80] if last else "",
                        "last_author": last.author_id.name if last else "",
                        "mine": bool(last) and last.author_id == partner,
                        "muted": bool(m.mute_until_dt),
                        "last_id": last.id or 0})
        out.sort(key=lambda c: -c["last_id"])
        return out

    def _channel(self, channel_id):
        ch = self.env["discuss.channel"].browse(int(channel_id)).exists()
        member = ch.channel_member_ids.filtered(lambda m: m.partner_id == self.env.user.partner_id) if ch else None
        if not ch or not member:
            raise AccessError("Bạn không ở trong kênh này.")
        return ch, member

    @api.model
    def mobile_messages(self, channel_id, before_id=0, limit=40):
        ch, member = self._channel(channel_id)
        domain = [("model", "=", "discuss.channel"), ("res_id", "=", ch.id),
                  ("message_type", "in", ("comment", "notification", "email"))]
        if before_id:
            domain.append(("id", "<", int(before_id)))
        msgs = self.env["mail.message"].search(domain, order="id desc", limit=min(int(limit), 100))
        me = self.env.user.partner_id
        tz = self.env.user.tz or "Asia/Ho_Chi_Minh"
        out = []
        for m in reversed(msgs):
            local = fields.Datetime.context_timestamp(self.with_context(tz=tz), m.date)
            out.append({"id": m.id, "author": m.author_id.name or m.email_from or "", "mine": m.author_id == me,
                        "body": html2plaintext(m.body or "").strip(), "time": local.strftime("%H:%M %d/%m"),
                        "attachments": m.attachment_ids.mapped("name"), "system": m.message_type == "notification"})
        if msgs and not before_id:
            try:
                member._mark_as_read(msgs[0].id)
            except Exception:
                pass
        return {"name": ch.name, "messages": out, "more": len(msgs) == min(int(limit), 100)}

    @api.model
    def mobile_post(self, channel_id, body):
        ch, _member = self._channel(channel_id)
        body = (body or "").strip()
        if not body:
            raise UserError("Tin nhắn trống.")
        html = Markup("<br/>").join(escape(line) for line in body[:4000].splitlines())
        msg = ch.message_post(body=html, message_type="comment", subtype_xmlid="mail.mt_comment")
        return msg.id

    @api.model
    def mobile_chat_with(self, partner_id):
        ch = self.env["discuss.channel"]._get_or_create_chat([int(partner_id)])
        return ch.id

    @api.model
    def mobile_people(self, query=""):
        users = self.env["res.users"].search([("share", "=", False), ("id", "!=", self.env.uid),
                                              ("name", "ilike", query or "")], limit=30)
        people = [{"partner_id": u.partner_id.id, "name": u.name} for u in users]
        bot = self.env.ref("base.partner_root")
        if (
            self.env.user.has_group("base.group_user")
            and (query or "").strip().casefold() in bot.name.casefold()
            and not any(person["partner_id"] == bot.id for person in people)
        ):
            people.insert(0, {"partner_id": bot.id, "name": bot.name})
        return people[:30]

    # ------------------------------------------------------------------ đối soát ngân hàng (Odoo Mates)
    @api.model
    def mobile_rec(self, op, record_id=False, args=None, kwargs=None):
        if op not in REC_METHODS:
            raise UserError("Thao tác không hợp lệ.")
        model, method, on_record = REC_METHODS[op]
        target = self.env[model].browse(int(record_id)) if on_record else self.env[model]
        if on_record and not target.exists():
            raise UserError("Giao dịch không còn tồn tại.")
        return getattr(target, method)(*(args or []), **(kwargs or {}))

    @api.model
    def mobile_rec_journals(self):
        return [{"id": j.id, "name": j.display_name}
                for j in self.env["account.journal"].search([("type", "in", ("bank", "cash"))])]

    # ------------------------------------------------------------------ máy chấm công (ki-ốt)
    def _kiosk_check_rights(self):
        u = self.env.user
        allowed = (u.has_group("hr_attendance.group_hr_attendance_officer")
                   or u.has_group("hutieu_shop.group_hutieu_manager") or u.has_group("base.group_system"))
        if not allowed:
            raise AccessError("Cần quyền quản lý chấm công để dùng máy chấm công chung.")

    @api.model
    def mobile_kiosk_employees(self):
        self._kiosk_check_rights()
        company = self.env.company
        emps = self.env["hr.employee"].sudo().search([("company_id", "=", company.id)], order="name")
        return {
            "use_pin": bool(company["attendance_kiosk_use_pin"]) if "attendance_kiosk_use_pin" in company._fields else False,
            "employees": [{"id": e.id, "name": e.name, "job": e.job_title or "",
                           "in": e.attendance_state == "checked_in",
                           "hours_today": round(e.hours_today or 0, 2), "has_pin": bool(e.pin)} for e in emps],
        }

    @api.model
    def mobile_kiosk_check(self, employee_id, pin=""):
        self._kiosk_check_rights()
        emp = self.env["hr.employee"].sudo().browse(int(employee_id)).exists()
        if not emp or emp.company_id != self.env.company:
            raise UserError("Không tìm thấy nhân viên.")
        company = self.env.company
        use_pin = "attendance_kiosk_use_pin" in company._fields and company["attendance_kiosk_use_pin"]
        if use_pin and not emp.pin:
            raise UserError(f"{emp.name} chưa có mã PIN. Nhờ quản lý đặt mã PIN trong hồ sơ nhân viên.")
        if use_pin and str(pin or "") != emp.pin:
            raise UserError("Mã PIN không đúng.")
        emp._attendance_action_change({"browser": "app", "mode": "kiosk"})
        return {"name": emp.name, "in": emp.attendance_state == "checked_in",
                "hours_today": round(emp.hours_today or 0, 2)}


    # ------------------------------------------------------------------ báo cáo động Odoo Mates (om_report)
    @api.model
    def mobile_om_report(self, model, op, args=None, kwargs=None):
        if op not in ("om_get_report", "om_get_children", "om_open_line") or not model \
                or model not in self.env or not hasattr(self.env[model], "om_get_report"):
            raise UserError("Báo cáo không hợp lệ.")
        res = getattr(self.env[model], op)(*(args or []), **(kwargs or {}))
        if op == "om_open_line":
            return self._normalize_action(res) if res else {"type": "done"}
        return res

    # ------------------------------------------------------------------ mã vạch kho (om_stock_barcode)
    @api.model
    def mobile_barcode(self, op, args=None):
        allowed = ("get_home", "get_pickings", "get_picking", "home_scan", "picking_scan", "picking_set_qty",
                   "picking_validate", "picking_add_product", "new_picking")
        if op not in allowed or "om.stock.barcode" not in self.env:
            raise UserError("Thao tác không hợp lệ.")
        res = getattr(self.env["om.stock.barcode"], op)(*(args or []))
        if isinstance(res, dict) and isinstance(res.get("action"), dict):
            res["action"] = self._normalize_action(res["action"])
        return res

    # ------------------------------------------------------------------ Academy (khóa học Odoo Mates)
    @api.model
    def mobile_academy(self, op, args=None):
        if op not in ("academy_home", "academy_open", "academy_step") or "academy.progress" not in self.env:
            raise UserError("Thao tác không hợp lệ.")
        res = getattr(self.env["academy.progress"], op)(*(args or []))

        def plain(v):
            if isinstance(v, Markup):
                return html2plaintext(str(v)).strip()
            if isinstance(v, dict):
                return {k: plain(x) for k, x in v.items()}
            if isinstance(v, (list, tuple)):
                return [plain(x) for x in v]
            return v
        return plain(res)

    # ------------------------------------------------------------------ bàn đăng ký sự kiện
    @api.model
    def mobile_events(self):
        if "event.event" not in self.env:
            return []
        events = self.env["event.event"].search([("is_finished", "=", False)], order="date_begin", limit=50)
        return [{"id": e.id, "name": e.display_name, "date": fields.Datetime.to_string(e.date_begin),
                 "seats": e.seats_taken if "seats_taken" in e._fields else 0} for e in events]

    @api.model
    def mobile_event_scan(self, barcode, event_id=False):
        res = self.env["event.registration"].register_attendee(str(barcode or "").strip(), int(event_id or 0) or False)
        labels = {
            "invalid_ticket": "Vé không hợp lệ.", "canceled_registration": "Vé đã bị hủy.",
            "unconfirmed_registration": "Vé chưa được xác nhận.", "not_ongoing_event": "Sự kiện đã kết thúc.",
            "need_manual_confirmation": "Vé thuộc sự kiện khác, cần xác nhận tay.",
            "confirmed_registration": "Đã check-in.", "already_registered": "Khách đã check-in trước đó.",
        }
        status = res.get("status") or res.get("error")
        return {"status": status, "ok": status == "confirmed_registration", "message": labels.get(status, str(status)),
                "name": res.get("name") or res.get("partner_id") or "", "event": res.get("event_display_name") or "",
                "id": res.get("id") or False}

    @api.model
    def mobile_event_confirm(self, registration_id):
        reg = self.env["event.registration"].browse(int(registration_id)).exists()
        if not reg:
            raise UserError("Không tìm thấy vé.")
        reg.action_set_done()
        return True


    # ------------------------------------------------------------------ ký PDF: mã xác minh qua email (om_sign)
    @api.model
    def mobile_sign_code(self, signer_id, token, code=None):
        """Gửi mã (code=None) hoặc kiểm tra mã người ký nhập, như trang /sign/<id>/<token>/code của web."""
        if "sign.request.signer" not in self.env:
            raise UserError("Chưa cài module ký tài liệu.")
        signer = self.env["sign.request.signer"].sudo().browse(int(signer_id)).exists()
        if not signer or not signer._check_token(str(token)) or signer.request_id.state == "draft":
            raise UserError("Liên kết ký không hợp lệ.")
        if code is None or code is False:
            return {"sent": bool(signer._send_code()), "email": signer.partner_id.email or ""}
        return {"ok": bool(signer._verify_code(str(code)))}
