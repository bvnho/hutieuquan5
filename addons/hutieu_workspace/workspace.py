from datetime import date, datetime, timedelta
from uuid import uuid4

from odoo import api, fields, models
from odoo.exceptions import AccessError, UserError, ValidationError

MANAGER = "hutieu_shop.group_hutieu_manager"
MODELS = ("document", "article", "appraisal", "referral", "quality",
          "engineering.change", "floor.job", "field.job", "subscription", "rental",
          "marketing.plan", "social.post", "phone.log", "iot.device", "mps.plan")
SHOP_TIME_OFFSET = timedelta(hours=7)


class Workspace(models.AbstractModel):
    _name = "hutieu.workspace.item"
    _description = "Mục nội bộ của quán"
    _order = "write_date desc, id desc"

    name = fields.Char("Tiêu đề", required=True, size=180)
    company_id = fields.Many2one("res.company", required=True, index=True, default=lambda self: self.env.company)
    revision = fields.Char(required=True, default=lambda self: uuid4().hex, copy=False)
    state = fields.Selection(selection="_stage_options", required=True, default=lambda self: self.STAGES[0][0], index=True)

    TITLE = ""
    STAGES = ()
    EDIT_FIELDS = ()
    VIEW_FIELDS = ()
    ACTIONS = ()

    @api.model
    def _stage_options(self):
        return self.STAGES

    def _manager(self):
        return self.env.user.has_group(MANAGER)

    @api.model
    def workspace_options(self):
        self.check_access("read")
        return [
            {"key": key, "title": model.TITLE}
            for key in MODELS if (model := self.env[f"hutieu.{key}"]).has_access("read")
        ]

    def _can_edit(self):
        return self._manager() and self.state == self.STAGES[0][0]

    def _editable_fields(self):
        return self.EDIT_FIELDS

    def _action_allowed(self, action):
        _, _, before, _, manager = action
        return self.state in before and (not manager or self._manager())

    def _state_label(self):
        return dict(self.STAGES)[self.state]

    @api.model
    def _relation_domain(self, field):
        return [("company_id", "=", self.env.company.id)]

    @api.model
    def _spec(self, field):
        name, label, *extra = field
        kind = extra[0] if extra else "text"
        spec = {"key": name, "label": label, "kind": kind, "required": self._fields[name].required}
        if kind == "select":
            spec["options"] = dict(self._fields[name]._description_selection(self.env))
        if kind == "relation":
            target = self.sudo().env[self._fields[name].comodel_name]
            domain = self._relation_domain(name)
            order = "name" if "name" in target._fields else None
            spec["options"] = {str(r.id): r.display_name for r in target.search(domain, limit=500, order=order)}
        return spec

    @api.model
    def page_data(self, query="", offset=0):
        self.check_access("read")
        if not isinstance(offset, int) or offset < 0 or not isinstance(query, str):
            raise ValidationError("Bộ lọc không hợp lệ.")
        domain = [("company_id", "=", self.env.company.id)]
        if query.strip():
            domain.append(("name", "ilike", query.strip()[:180]))
        records = self.search(domain, offset=offset, limit=51)
        return {
            "title": self.TITLE, "more": len(records) > 50,
            "rows": [{"id": r.id, "name": r.name, "state": r._state_label()} for r in records[:50]],
            "create": self.has_access("create"),
        }

    def item_data(self):
        self.ensure_one()
        self.check_access("read")
        enabled = self._can_edit() and self.has_access("write")
        keys = set(self._editable_fields())
        values, schema = {}, []
        for field in self.EDIT_FIELDS + self.VIEW_FIELDS:
            name, label, *extra = field
            kind = extra[0] if extra else "text"
            spec = self._spec(field) if enabled and field in keys else {
                "key": name, "label": label, "kind": kind, "required": False,
            }
            spec["edit"] = enabled and field in keys
            value = self[name]
            if kind == "relation":
                item = value.sudo()
                if spec["edit"] and item:
                    spec["options"].setdefault(str(item.id), item.display_name)
                value = str(item.id) if item and spec["edit"] else item.display_name if item else ""
            elif kind == "select" and not spec["edit"]:
                value = dict(self._fields[name]._description_selection(self.env)).get(value, "")
            elif kind == "date":
                value = fields.Date.to_string(value)
            elif kind == "datetime":
                value = (value + SHOP_TIME_OFFSET).strftime("%Y-%m-%dT%H:%M") if value else ""
            elif kind == "decimal":
                value = str(value)
            elif kind == "file":
                value = self.filename or ""
            values[name] = value or ""
            schema.append(spec)
        return {"id": self.id, "revision": self.revision, "values": values,
                "fields": schema, "edit": enabled, "title": self.name, "state": self._state_label(),
                "actions": [{"key": action[0], "label": action[1]} for action in self.ACTIONS
                            if self._action_allowed(action) and self.has_access("write")]}

    @api.model
    def item_template(self):
        self.check_access("create")
        defaults = self.default_get([field[0] for field in self.EDIT_FIELDS if field[-1] != "file"])
        for name, _, *kind in self.EDIT_FIELDS:
            if kind == ["relation"] and defaults.get(name):
                defaults[name] = str(defaults[name])
            elif kind == ["decimal"] and name in defaults:
                defaults[name] = str(defaults[name])
            elif kind == ["datetime"] and defaults.get(name):
                defaults[name] = (fields.Datetime.to_datetime(defaults[name]) + SHOP_TIME_OFFSET).strftime("%Y-%m-%dT%H:%M")
        for key, value in defaults.items():
            if isinstance(value, date):
                defaults[key] = fields.Date.to_string(value)
        return {"values": defaults, "fields": [dict(self._spec(f), edit=True) for f in self.EDIT_FIELDS],
                "edit": True, "title": "Mới", "state": "", "actions": []}

    @api.model
    def _checked_values(self, values):
        allowed = {f[0] for f in self.EDIT_FIELDS}
        if self._name == "hutieu.document":
            allowed.add("filename")
        if set(values) - allowed:
            raise AccessError("Không thể sửa trường này.")
        return values

    @api.model_create_multi
    def create(self, vals_list):
        clean = [dict(self._checked_values(vals), company_id=self.env.company.id,
                      state=self.STAGES[0][0], revision=uuid4().hex) for vals in vals_list]
        return super(Workspace, self.with_context({},
            allowed_company_ids=[self.env.company.id], lang=self.env.lang)).create(clean)

    def write(self, vals):
        self.check_access("write")
        self.lock_for_update()
        self.invalidate_recordset(["state"])
        if any(not r._can_edit() for r in self):
            raise AccessError("Mục này đang ở chế độ chỉ đọc.")
        if any(set(vals) - {f[0] for f in r._editable_fields()} - {"filename"} for r in self):
            raise AccessError("Không thể sửa trường này ở trạng thái hiện tại.")
        return super().write(dict(self._checked_values(vals), revision=uuid4().hex))

    def _check_revision(self, revision):
        self.ensure_one()
        self.check_access("write")
        if self.company_id != self.env.company:
            raise AccessError("Chọn đúng công ty trước khi cập nhật.")
        self.lock_for_update()
        self.invalidate_recordset(["state", "revision"])
        if revision != self.revision:
            raise UserError("Mục đã thay đổi. Hãy mở lại để xem dữ liệu mới.")

    @api.model
    def save_item(self, item_id, revision, values):
        values = dict(values)
        for name, _, *kind in self.EDIT_FIELDS:
            if kind == ["relation"] and name in values:
                try:
                    values[name] = int(values[name]) if values[name] else False
                except (TypeError, ValueError):
                    raise ValidationError("Lựa chọn không hợp lệ.") from None
            if kind == ["datetime"] and name in values:
                try:
                    values[name] = (
                        datetime.strptime(values[name], "%Y-%m-%dT%H:%M") - SHOP_TIME_OFFSET
                    ) if values[name] else False
                except (TypeError, ValueError):
                    raise ValidationError("Giờ hẹn phải theo định dạng ngày và giờ Việt Nam.") from None
        if item_id:
            item = self.browse(item_id)
            item._check_revision(revision)
            item.write(values)
        else:
            item = self.create(values)
        return item.id

    def apply_action(self, key, revision):
        self._check_revision(revision)
        for action in self.ACTIONS:
            if action[0] == key and self._action_allowed(action):
                updates = self._before_action(key)
                return self._write_transition(dict(updates, state=updates.get("state", action[3])))
        raise AccessError("Không thể thực hiện thao tác ở trạng thái hiện tại.")

    def _write_transition(self, values):
        return super().write(dict(values, revision=uuid4().hex))

    def _before_action(self, key):
        return {}
