"""API cho app mobile dựng giao diện native từ chính menu / view của Odoo.

Mọi thao tác chạy bằng quyền của người đăng nhập (không sudo), nên app thấy đúng những gì web cho phép.
Cấu trúc view lấy qua get_views(), nên các phần tử có groups="..." đã được Odoo lọc sẵn như trên web.
"""
import datetime as pydatetime
import re

import pytz
from lxml import etree

from odoo import api, fields, models
from odoo.fields import Domain
from odoo.exceptions import UserError
from odoo.tools import html2plaintext
from odoo.tools.safe_eval import datetime as safe_datetime
from odoo.tools.safe_eval import dateutil as safe_dateutil
from odoo.tools.safe_eval import safe_eval
from odoo.tools.safe_eval import time as safe_time

FALSY = ("0", "False", "false", "")
TRUTHY = ("1", "True", "true")
IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
ROW_LIMIT = 50
BROTH_PICKERS = {
    ("hutieu.broth.batch", "product_id"): ("product.product", ()),
    ("hutieu.broth.batch", "bom_id"): ("mrp.bom", ("product_id", "warehouse_id", "company_id")),
    ("hutieu.broth.batch.line", "product_id"): ("product.product", ()),
}


class HutieuMobileUi(models.AbstractModel):
    _name = "hutieu.mobile.ui"
    _description = "API giao diện app mobile"

    # ------------------------------------------------------------------ tiện ích
    def _eval_context(self, values=None, context=None):
        ctx = dict(self.env.context)
        if context:
            ctx.update(context)
        today = fields.Date.context_today(self)
        res = {
            "uid": self.env.uid,
            "user": self.env.user,
            "context": ctx,
            "context_today": lambda: pydatetime.datetime.combine(today, pydatetime.time()),
            "current_date": today.strftime("%Y-%m-%d"),
            "today": today.strftime("%Y-%m-%d"),
            "datetime": safe_datetime,
            "dateutil": safe_dateutil,
            "relativedelta": safe_dateutil.relativedelta.relativedelta,
            "time": safe_time,
            "company_id": self.env.company.id,
            "company_ids": self.env.companies.ids,
            "allowed_company_ids": self.env.companies.ids,
            "current_company_id": self.env.company.id,
            "active_id": ctx.get("active_id", False),
            "active_ids": ctx.get("active_ids", []),
            "active_model": ctx.get("active_model", False),
            "id": False,
            "parent": {},
        }
        if values:
            res.update(values)
        return res

    def _eval(self, expr, default, values=None, context=None):
        """Tính biểu thức kiểu Odoo (domain, context, invisible="state != 'draft'"...)."""
        if expr is None or expr is False:
            return default
        if not isinstance(expr, str):
            return expr
        expr = expr.strip()
        if expr in TRUTHY:
            return True
        if expr in FALSY:
            return default if expr == "" else False
        try:
            return safe_eval(expr, self._eval_context(values, context))
        except Exception:  # biểu thức dùng biến app không biết -> giữ mặc định an toàn
            return default

    def _merge(self, context=None):
        """Ngữ cảnh gửi từ app đến qua call_kw (self.env.context: lang, tz, ngữ cảnh hành động)."""
        return dict(self.env.context, **(context or {}))

    @api.model
    def _clean_context(self, context):
        context = context if isinstance(context, dict) else {}
        return {k: v for k, v in context.items() if not k.startswith("search_default_") and k not in ("group_by",)}

    # ------------------------------------------------------------------ menu
    @api.model
    def mobile_menus(self):
        """Các module (menu gốc) người dùng được thấy, kèm cây menu con."""
        menus = self.env["ir.ui.menu"].load_web_menus(False)

        def node(mid):
            m = menus[mid]
            children = [node(c) for c in m.get("children") or []]
            return {
                "id": m["id"],
                "name": m["name"],
                "action": m["actionID"] or False,
                "action_model": m["actionModel"] or False,
                "children": children,
            }

        apps = []
        for mid in menus["root"]["children"]:
            m = menus[mid]
            item = node(mid)
            item["icon"] = m.get("webIconData") or False
            item["xmlid"] = m.get("xmlid") or ""
            apps.append(item)
        return apps

    # ------------------------------------------------------------------ hành động
    @api.model
    def _normalize_action(self, action, active=None):
        if not action or not isinstance(action, dict):
            return {"type": "done"}
        atype = action.get("type")
        if atype == "ir.actions.act_window_close":
            return {"type": "done"}
        if atype == "ir.actions.client":
            return {"type": "client", "tag": action.get("tag"), "name": action.get("name") or "",
                    "params": action.get("params") or {}}
        if atype == "ir.actions.act_url":
            return {"type": "url", "url": action.get("url"), "name": action.get("name") or ""}
        if atype == "ir.actions.report":
            # Mẫu in: app tải PDF qua /report/pdf/<mẫu>/<id> và xem ngay trong app.
            ctx = action.get("context") or {}
            if isinstance(ctx, str):
                ctx = self._eval(ctx, {})
            ids = ctx.get("active_ids") or (active or {}).get("active_ids") or []
            if not ids and (active or {}).get("active_id"):
                ids = [active["active_id"]]
            return {"type": "report", "name": action.get("name") or "", "report_name": action.get("report_name"),
                    "ids": [int(i) for i in ids if str(i).isdigit()]}
        if atype != "ir.actions.act_window":
            return {"type": "unsupported", "name": action.get("name") or "", "kind": atype}
        context = action.get("context") or {}
        if isinstance(context, str):
            context = self._eval(context, {}, context=active)
        context = dict(context or {}, **(active or {}))
        domain = action.get("domain") or []
        if isinstance(domain, str):
            domain = self._eval(domain, [], context=context)
        views = action.get("views") or []
        if not views and action.get("view_mode"):
            views = [[False, v] for v in action["view_mode"].split(",")]
        views = [[v[0] or False, "list" if v[1] == "tree" else v[1]] for v in views]
        help_html = action.get("help") or ""
        return {
            "type": "window",
            "name": action.get("name") or "",
            "model": action.get("res_model"),
            "res_id": action.get("res_id") or False,
            "target": action.get("target") or "current",
            "domain": domain or [],
            "context": self._json_safe(context),
            "views": views,
            "help": re.sub(r"\n\s*\n+", "\n\n", html2plaintext(help_html)).strip() if help_html else "",
            "limit": action.get("limit") or 40,
        }

    @api.model
    def _json_safe(self, value):
        if isinstance(value, dict):
            return {str(k): self._json_safe(v) for k, v in value.items()}
        if isinstance(value, (list, tuple)):
            return [self._json_safe(v) for v in value]
        if isinstance(value, (pydatetime.date, pydatetime.datetime)):
            return fields.Datetime.to_string(value) if isinstance(value, pydatetime.datetime) else fields.Date.to_string(value)
        if isinstance(value, models.BaseModel):
            return value.ids
        return value

    @api.model
    def mobile_action(self, action_id, context=None):
        """Đọc hành động của menu / nút. Hành động máy chủ được chạy luôn."""
        context = self._merge(context)
        # giống /web/action/load của web: đọc loại hành động bằng sudo, quyền chạy vẫn theo người dùng
        base = self.env["ir.actions.actions"].sudo().browse(int(action_id)).exists()
        if not base:
            raise UserError("Không tìm thấy hành động.")
        action = self.env[base.type].sudo().browse(base.id)
        groups = action.group_ids if "group_ids" in action._fields else self.env["res.groups"]
        if groups and not (groups & self.env.user.all_group_ids):
            raise UserError("Bạn không có quyền mở chức năng này.")
        if base.type == "ir.actions.server":
            # giống /web/action/run: chạy bằng quyền người dùng
            result = self.env["ir.actions.server"].browse(base.id).with_context(**(context or {})).run()
            return self._normalize_action(result, context)
        data = action._get_action_dict() if hasattr(action, "_get_action_dict") else action.read()[0]
        return self._normalize_action(data, context)

    # ------------------------------------------------------------------ view
    @api.model
    def _views(self, model, view_type, view_id=False):
        res = self.env[model].get_views([(view_id or False, view_type)], {})
        return etree.fromstring(res["views"][view_type]["arch"]), res["models"]

    @staticmethod
    def _field_meta(meta, name):
        f = meta.get(name) or {}
        out = {"type": f.get("type"), "string": f.get("string") or name, "relation": f.get("relation"),
               "relation_field": f.get("relation_field") or False,
               "readonly": bool(f.get("readonly")), "required": bool(f.get("required"))}
        if f.get("selection"):
            out["selection"] = [list(s) for s in f["selection"]]
        return out

    @staticmethod
    def _static_hidden(node, attr="invisible"):
        return (node.get(attr) or "").strip() in TRUTHY

    def _field_item(self, node, meta, models_meta):
        name = node.get("name")
        info = self._field_meta(meta, name)
        item = {
            "kind": "field", "name": name,
            "string": node.get("string") or info["string"],
            "widget": node.get("widget") or "",
            "nolabel": node.get("nolabel") in TRUTHY,
            "invisible": node.get("invisible") or "",
            "readonly": node.get("readonly") or ("1" if info["readonly"] else ""),
            "required": node.get("required") or ("1" if info["required"] else ""),
            **{k: v for k, v in info.items() if k not in ("string", "readonly", "required")},
        }
        if info["type"] in ("one2many", "many2many") and info.get("relation"):
            sub = node.find("list") if node.find("list") is not None else node.find("tree")
            sub_meta = (models_meta.get(info["relation"]) or {}).get("fields", {})
            cols = []
            if sub is not None:
                for f in sub.iter("field"):
                    if self._static_hidden(f, "column_invisible") or self._static_hidden(f):
                        continue
                    fi = self._field_meta(sub_meta, f.get("name"))
                    cols.append({"name": f.get("name"), "string": f.get("string") or fi["string"], "type": fi["type"]})
            item["columns"] = cols[:4]
        return item

    def _parse_form(self, arch, models_meta, model):
        meta = (models_meta.get(model) or {}).get("fields", {})
        out = {"buttons": [], "statusbar": False, "title": [], "sections": [], "pages": []}
        btn_index = [0]

        def button(node):
            if not node.get("name") or node.get("type") not in ("object", "action"):
                return None
            if self._static_hidden(node):
                return None
            btn_index[0] += 1
            return {"key": f"btn{btn_index[0]}", "name": node.get("name"), "type": node.get("type"),
                    "string": node.get("string") or node.get("title") or node.get("name"),
                    "primary": "btn-primary" in (node.get("class") or ""),
                    "invisible": node.get("invisible") or "", "confirm": node.get("confirm") or "",
                    "context": node.get("context") or ""}

        header = arch.find("header")
        if header is not None:
            for n in header:
                if n.tag == "button":
                    b = button(n)
                    if b:
                        out["buttons"].append(b)
                elif n.tag == "field" and n.get("widget") == "statusbar":
                    out["statusbar"] = self._field_item(n, meta, models_meta)
                    out["statusbar"]["visible"] = (n.get("statusbar_visible") or "").split(",") if n.get("statusbar_visible") else []
                    out["statusbar"]["clickable"] = "clickable" in (n.get("options") or "")

        def walk(node, target, label=None):
            """Gom field theo nhóm, giữ thứ tự xuất hiện."""
            for n in node:
                if not isinstance(n.tag, str) or n.tag in ("header", "chatter", "xpath"):
                    continue
                if self._static_hidden(n):
                    continue
                if n.tag == "field":
                    name = n.get("name")
                    if name not in meta:
                        continue
                    if not target or target[-1]["label"] != label:
                        target.append({"label": label, "items": []})
                    if any(i["name"] == name for i in target[-1]["items"]):
                        continue
                    target[-1]["items"].append(self._field_item(n, meta, models_meta))
                elif n.tag == "group":
                    walk(n, target, n.get("string") or label)
                elif n.tag == "separator":
                    label = n.get("string") or label
                elif n.tag == "notebook":
                    for i, page in enumerate(n.findall("page")):
                        if self._static_hidden(page):
                            continue
                        p = {"key": f"page{len(out['pages']) + 1}", "label": page.get("string") or f"Trang {i + 1}",
                             "invisible": page.get("invisible") or "", "sections": []}
                        walk(page, p["sections"], None)
                        if p["sections"]:
                            out["pages"].append(p)
                elif n.tag == "div" and "oe_title" in (n.get("class") or ""):
                    for f in n.iter("field"):
                        if f.get("name") in meta and not self._static_hidden(f):
                            out["title"].append(self._field_item(f, meta, models_meta))
                elif n.tag == "div" and "oe_button_box" in (n.get("class") or ""):
                    continue
                elif n.tag in ("sheet", "div", "span", "h1", "h2", "h3", "p", "label") or len(n):
                    walk(n, target, label)

        # nút ở chân hộp thoại (wizard)
        out["footer"] = []
        for footer in arch.iter("footer"):
            for n in footer.iter("button"):
                b = button(n)
                if b:
                    out["footer"].append(b)
        sheet = arch.find("sheet")
        walk(sheet if sheet is not None else arch, out["sections"])
        return out

    def _parse_list(self, arch, models_meta, model):
        meta = (models_meta.get(model) or {}).get("fields", {})
        cols = []
        for f in arch.iter("field"):
            if f.getparent() is not None and f.getparent().tag not in ("list", "tree", "kanban", "templates", "t", "div",
                                                                        "a", "span", "strong", "main", "footer", "aside",
                                                                        "card", "section"):
                continue
            name = f.get("name")
            if name not in meta or any(c["name"] == name for c in cols):
                continue
            if self._static_hidden(f, "column_invisible") or self._static_hidden(f) or f.get("widget") == "handle":
                continue
            info = self._field_meta(meta, name)
            if info["type"] in ("binary", "one2many", "html", "properties", "json"):
                continue
            cols.append({"name": name, "string": f.get("string") or info["string"], "type": info["type"],
                         "optional": f.get("optional") or "", "sum": f.get("sum") or ""})
        return cols

    @api.model
    def mobile_view(self, model, view_type="list", view_id=False, has_kanban=False, kanban_id=False):
        if view_type == "form":
            arch, models_meta = self._views(model, "form", view_id)
            return {"type": "form", "model": model, "form": self._parse_form(arch, models_meta, model),
                    "can_create": self.env[model].has_access("create"),
                    "can_write": self.env[model].has_access("write"),
                    "can_unlink": self.env[model].has_access("unlink")}
        # danh sách: ưu tiên list, không có thì lấy field trong kanban
        try:
            arch, models_meta = self._views(model, "list", view_id if view_type == "list" else False)
        except Exception:
            arch, models_meta = self._views(model, "kanban", view_id)
        cols = self._parse_list(arch, models_meta, model)
        if not cols and view_type == "kanban":
            arch, models_meta = self._views(model, "kanban", view_id)
            cols = self._parse_list(arch, models_meta, model)
        filters = []
        try:
            search, _m = self._views(model, "search", False)
            # Như web: bộ lọc giữa hai <separator/> là một nhóm, trong nhóm ghép HOẶC, giữa các nhóm ghép VÀ.
            group = 0
            for f in search.iter("filter", "separator", "group"):
                if f.tag in ("separator", "group"):
                    group += 1
                    continue
                if f.get("domain") and f.get("name") and not f.get("context"):
                    filters.append({"name": f.get("name"), "string": f.get("string") or f.get("name"),
                                    "domain": f.get("domain"), "group": group})
        except Exception:
            pass
        # Kanban trên web chia cột theo giai đoạn/trạng thái -> trên app thành hàng nút nhóm có số lượng.
        group_by = False
        if has_kanban:
            try:
                karch, kmeta = self._views(model, "kanban", kanban_id)
                name = karch.get("default_group_by")
                meta = self.env[model].fields_get([name], ["type", "string"]) if name else {}
                if name and (meta.get(name) or {}).get("type") in ("many2one", "selection"):
                    group_by = {"name": name, "string": meta[name].get("string") or name}
            except Exception:
                group_by = False
        return {"type": "list", "model": model, "columns": cols[:8], "filters": filters[:12],
                "group_by": group_by, "can_create": self.env[model].has_access("create")}

    # ------------------------------------------------------------------ dữ liệu
    def _display(self, record, name, ftype, value, selection=None):
        if value is False or value is None:
            return False if ftype != "boolean" else False
        if ftype == "many2one":
            return {"id": value[0], "name": value[1]} if isinstance(value, (list, tuple)) else {"id": value, "name": ""}
        if ftype in ("many2many", "one2many"):
            return value
        if ftype == "selection":
            return dict(selection or []).get(value, value)
        if ftype == "html":
            return html2plaintext(value or "").strip()
        if ftype == "date":
            return fields.Date.to_date(value).strftime("%d/%m/%Y")
        if ftype == "datetime":
            tz = pytz.timezone(self.env.user.tz or "Asia/Ho_Chi_Minh")
            dt = pytz.utc.localize(fields.Datetime.to_datetime(value)).astimezone(tz)
            return dt.strftime("%d/%m/%Y %H:%M")
        if ftype == "monetary":
            cur = record.currency_id if "currency_id" in record._fields and record.currency_id else self.env.company.currency_id
            return cur.format(value) if hasattr(cur, "format") else value
        if ftype in ("binary", "image"):
            return True
        return value

    def _names(self, model, ids, limit=ROW_LIMIT):
        recs = self.env[model].browse(ids[:limit])
        return [{"id": r.id, "name": r.display_name} for r in recs.exists()]

    @api.model
    def mobile_list(self, model, domain=None, columns=None, search="", offset=0, limit=40, order=None,
                    filter_domains=None, context=None, group_by=False, group_value="__all__", filter_groups=None):
        Model = self.env[model].with_context(self._clean_context(self._merge(context)))
        dom = list(domain or [])
        for fd in filter_domains or []:
            dom += self._eval(fd, [], context=context)
        for grp in filter_groups or []:
            parts = [Domain(self._eval(fd, [], context=context)) for fd in grp]
            if parts:
                dom = list(Domain.AND([Domain(dom), Domain.OR(parts)]))
        if search:
            dom += [("display_name", "ilike", search)]
        groups = []
        if group_by and group_by in Model._fields:
            field = Model._fields[group_by]
            counts = {}
            for g in Model.formatted_read_group(dom, [group_by], ["__count"]):
                v = g[group_by]
                counts[v[0] if isinstance(v, (list, tuple)) else v] = (g["__count"], v)
            if field.type == "many2one" and field.group_expand:
                # như cột kanban: hiện cả giai đoạn chưa có phiếu
                comodel = self.env[field.comodel_name]
                expand = getattr(Model, field.group_expand)(comodel.search([]), dom) \
                    if isinstance(field.group_expand, str) else comodel.browse()
                for rec in expand:
                    counts.setdefault(rec.id, (0, (rec.id, rec.display_name)))
                rank = {rec.id: i for i, rec in enumerate(expand)}
                keys = sorted(counts, key=lambda k: (rank.get(k, 10 ** 6), str(k)))
            elif field.type == "selection":
                options = field._description_selection(self.env)
                for key, label in options:
                    counts.setdefault(key, (0, key))
                rank = {k: i for i, (k, _l) in enumerate(options)}
                keys = sorted(counts, key=lambda k: rank.get(k, 10 ** 6))
            else:
                keys = list(counts)
            labels = dict(field._description_selection(self.env)) if field.type == "selection" else {}
            for key in keys:
                n, raw = counts[key]
                label = raw[1] if isinstance(raw, (list, tuple)) else labels.get(key, key)
                groups.append({"value": key, "label": str(label) if key not in (False, None) else "Chưa có",
                               "count": n})
            if group_value != "__all__":
                dom += [(group_by, "=", group_value)]
        cols = [c for c in (columns or []) if c in Model._fields]
        recs = Model.search(dom, offset=int(offset), limit=int(limit), order=order or None)
        total = Model.search_count(dom)
        rows = []
        data = recs.read(cols) if cols else [{"id": r.id} for r in recs]
        for rec, vals in zip(recs, data):
            row = {"id": rec.id, "name": rec.display_name, "values": {}, "title_col": False}
            for c in cols:
                f = Model._fields[c]
                v = vals.get(c)
                if f.type in ("many2many", "one2many"):
                    v = ", ".join(r["name"] for r in self._names(f.comodel_name, v or [], 5))
                elif f.type == "selection":
                    v = self._display(rec, c, f.type, v, f._description_selection(self.env))
                else:
                    v = self._display(rec, c, f.type, v)
                    if isinstance(v, dict):
                        v = v["name"]
                row["values"][c] = v
            row["name"], row["title_col"] = self._row_title(rec, cols, row["values"])
            rows.append(row)
        if group_by and group_by in Model._fields and group_by not in cols:
            for rec, row in zip(recs, rows):
                v = rec[group_by]
                row["group_label"] = v.display_name if hasattr(v, "display_name") else \
                    dict(Model._fields[group_by]._description_selection(self.env)).get(v, v)
        return {"rows": rows, "total": total, "offset": int(offset), "groups": groups}

    def _form_fields(self, form):
        items = list(form["title"])
        if form["statusbar"]:
            items.append(form["statusbar"])
        for s in form["sections"]:
            items += s["items"]
        for p in form["pages"]:
            for s in p["sections"]:
                items += s["items"]
        return items

    @api.model
    def mobile_read(self, model, res_id=False, view_id=False, context=None):
        """Dữ liệu 1 bản ghi theo biểu mẫu + điều kiện ẩn/chỉ đọc/bắt buộc đã tính sẵn."""
        ctx = self._clean_context(self._merge(context))
        view = self.mobile_view(model, "form", view_id)
        form = view["form"]
        Model = self.env[model].with_context(ctx)
        items = self._form_fields(form)
        picker_fields = []
        for item in items:
            picker = BROTH_PICKERS.get((model, item["name"]))
            if picker:
                item["picker_fields"] = list(picker[1])
                picker_fields.extend(picker[1])
        names = [i["name"] for i in items]
        exprs = " ".join(str(x.get(k) or "") for x in items + form["buttons"] + form["footer"] + form["pages"]
                         for k in ("invisible", "readonly", "required"))
        extra = [n for n in set(IDENT.findall(exprs)) if n in Model._fields and n not in names]
        read_names = list(dict.fromkeys(names + extra + picker_fields))
        if res_id:
            rec = Model.browse(int(res_id)).exists()
            if not rec:
                raise UserError("Bản ghi không còn tồn tại hoặc bạn không có quyền xem.")
            raw = rec.read(read_names)[0]
        else:
            rec = Model.browse()
            raw = {n: False for n in read_names}
            raw.update(Model.default_get(read_names))
            for n, f in ((n, Model._fields[n]) for n in read_names):
                if f.type == "many2one" and type(raw.get(n)) is int and raw[n]:
                    raw[n] = [raw[n], self.env[f.comodel_name].browse(raw[n]).display_name]
                elif f.type in ("one2many", "many2many"):
                    raw[n] = self._default_ids(raw.get(n))
        eval_values = {}
        for n in read_names:
            v = raw.get(n)
            eval_values[n] = v[0] if isinstance(v, (list, tuple)) and Model._fields[n].type == "many2one" else v
        eval_values["id"] = rec.id or False
        values = {name: {"raw": eval_values[name]} for name in picker_fields}
        for item in items:
            n, ftype = item["name"], item["type"]
            v = raw.get(n)
            if ftype == "one2many" or ftype == "many2many":
                ids = v or []
                cols = [c["name"] for c in item.get("columns") or []]
                sub = self.env[item["relation"]].browse(ids[:ROW_LIMIT])
                rows = []
                if cols:
                    for r, rv in zip(sub, sub.read(cols)):
                        vals = {c: self._cell(r, c, rv.get(c)) for c in cols}
                        name, title_col = self._row_title(r, cols, vals)
                        rows.append({"id": r.id, "name": name, "title_col": title_col, "values": vals})
                else:
                    rows = [{"id": r.id, "name": r.display_name, "values": {}} for r in sub]
                values[n] = {"raw": ids, "rows": rows, "count": len(ids)}
                continue
            sel = item.get("selection")
            if ftype == "selection" and not sel:
                sel = Model._fields[n]._description_selection(self.env)
            values[n] = {"raw": eval_values.get(n), "display": self._display(rec, n, ftype, v, sel)}
        # Thanh giai đoạn kiểu many2one (vd. giai đoạn phiếu): gửi danh sách bước để app vẽ và bấm chọn.
        sb = form.get("statusbar")
        if sb and sb.get("type") == "many2one" and sb.get("relation"):
            field = Model._fields.get(sb["name"])
            Co = self.env[sb["relation"]]
            expand = getattr(field, "group_expand", None)
            steps = getattr(Model, expand)(Co.search([]), []) if isinstance(expand, str) else Co.search([], limit=12)
            sb["selection"] = [[r.id, r.display_name] for r in steps]
        mods = {}
        for item in items:
            mods[item["name"]] = {
                "invisible": bool(self._eval(item.get("invisible"), False, eval_values, ctx)),
                "readonly": bool(self._eval(item.get("readonly"), False, eval_values, ctx)),
                "required": bool(self._eval(item.get("required"), False, eval_values, ctx)),
            }
        for b in form["buttons"] + form["footer"]:
            mods[b["key"]] = {"invisible": bool(self._eval(b.get("invisible"), False, eval_values, ctx))}
        for p in form["pages"]:
            mods[p["key"]] = {"invisible": bool(self._eval(p.get("invisible"), False, eval_values, ctx))}
        return {"id": rec.id or False, "name": rec.display_name if rec else "", "values": values, "mods": mods,
                "view": view, "can_write": bool(rec) and rec.has_access("write") or not rec,
                "can_unlink": bool(rec) and rec.has_access("unlink")}

    @staticmethod
    def _default_ids(commands):
        """Giá trị mặc định của trường nhiều bản ghi là lệnh kiểu (6, 0, ids), (4, id): lấy ra danh sách id."""
        ids = []
        for c in commands or []:
            if isinstance(c, (list, tuple)):
                ids += c[2] if c[0] == 6 else [c[1]] if c[0] == 4 else []
            elif c:
                ids.append(c)
        return ids

    @staticmethod
    def _row_title(rec, cols, values):
        """Bản ghi không có tên hiển thị (dạng 'model,id') thì lấy cột đầu làm tiêu đề."""
        name = rec.display_name
        if name and name != f"{rec._name},{rec.id}":
            return name, False
        for c in cols:
            v = values.get(c)
            if v not in (False, None, ""):
                return str(v), c
        return f"#{rec.id}", False

    def _cell(self, rec, name, value):
        f = rec._fields[name]
        if f.type in ("many2many", "one2many"):
            return ", ".join(r["name"] for r in self._names(f.comodel_name, value or [], 5))
        if f.type == "selection":
            return self._display(rec, name, f.type, value, f._description_selection(self.env))
        v = self._display(rec, name, f.type, value)
        return v["name"] if isinstance(v, dict) else v

    @api.model
    def mobile_save(self, model, res_id=False, vals=None, view_id=False, context=None):
        ctx = self._clean_context(self._merge(context))
        Model = self.env[model].with_context(ctx)
        clean = {}
        for k, v in (vals or {}).items():
            f = Model._fields.get(k)
            if not f or f.type in ("one2many", "many2many", "binary", "properties"):
                continue
            if f.type == "many2one":
                v = int(v["id"] if isinstance(v, dict) else v) if v else False
            elif f.type == "integer":
                v = int(v or 0)
            elif f.type in ("float", "monetary"):
                v = float(v or 0)
            clean[k] = v
        if res_id:
            rec = Model.browse(int(res_id))
            rec.write(clean)
        else:
            rec = Model.create(clean)
        return self.mobile_read(model, rec.id, view_id, context)

    @api.model
    def mobile_button(self, model, res_id, name, button_type="object", context=None, button_context=""):
        """Bấm nút trên biểu mẫu (đúng như web: gọi hàm của bản ghi hoặc mở hành động)."""
        ctx = self._clean_context(self._merge(context))
        if button_context:
            extra = self._eval(button_context, {}, {"id": int(res_id), "active_id": int(res_id)}, ctx)
            if isinstance(extra, dict):
                ctx.update(extra)
        active = {"active_id": int(res_id), "active_ids": [int(res_id)], "active_model": model}
        if button_type == "action":
            action_id = self.env.ref(name).id if not str(name).isdigit() else int(name)
            return self.mobile_action(action_id, dict(ctx, **active))
        if not name or name.startswith("_"):
            raise UserError("Nút không hợp lệ.")
        rec = self.env[model].with_context(ctx).browse(int(res_id))
        result = getattr(rec, name)()
        return self._normalize_action(result, dict(ctx, **active))

    @api.model
    def mobile_unlink(self, model, res_id):
        self.env[model].browse(int(res_id)).unlink()
        return True

    @api.model
    def mobile_action_xmlid(self, xmlid, context=None):
        action = self.env.ref(xmlid, raise_if_not_found=False)
        if not action:
            raise UserError("Không tìm thấy chức năng.")
        return self.mobile_action(action.id, context)

    @api.model
    def mobile_name_search(self, model, query="", domain=None, limit=20, source=None):
        domain = Domain(domain or [])
        if isinstance(source, dict):
            source_model, field = source.get("model"), source.get("field")
            if isinstance(source_model, str) and isinstance(field, str):
                picker = BROTH_PICKERS.get((source_model, field))
                if picker and picker[0] == model:
                    if field == "bom_id":
                        domain &= self._broth_bom_picker_domain(source.get("values"))
                    else:
                        domain &= Domain(self.env[source_model]._fields[field].domain)
        return [{"id": i, "name": n} for i, n in self.env[model].name_search(query or "", list(domain), limit=limit)]

    def _broth_bom_picker_domain(self, values):
        if not isinstance(values, dict):
            return Domain.FALSE
        ids = {name: values.get(name) for name in BROTH_PICKERS[("hutieu.broth.batch", "bom_id")][1]}
        if any(type(value) is not int or not 0 < value <= 2147483647 for value in ids.values()):
            return Domain.FALSE
        if ids["company_id"] not in self.env.companies.ids:
            return Domain.FALSE
        warehouse = self.env["stock.warehouse"].search([
            ("id", "=", ids["warehouse_id"]), ("company_id", "=", ids["company_id"]),
        ], limit=1)
        Batch = self.env["hutieu.broth.batch"]
        product = self.env["product.product"].search(
            Domain("id", "=", ids["product_id"]) & Domain(Batch._fields["product_id"].domain), limit=1,
        )
        return Batch.new(ids)._allowed_bom_domain() if warehouse and product else Domain.FALSE
