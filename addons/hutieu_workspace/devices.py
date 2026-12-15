from math import isfinite
import re
from uuid import uuid4

from odoo import api, fields, models
from odoo.exceptions import AccessError, ValidationError

PHONE = re.compile(r"\+?[0-9]{5,15}")
EVENT_KEY = re.compile(r"[A-Za-z0-9_.:-]{1,110}")


class PhoneLog(models.Model):
    _name = "hutieu.phone.log"
    _inherit = "hutieu.workspace.item"
    _description = "Cuộc gọi và nhật ký tổng đài"

    number = fields.Char("Số điện thoại", required=True, size=16)
    direction = fields.Selection([("out", "Gọi đi"), ("in", "Gọi đến")], required=True, default="out")
    notes = fields.Text("Ghi chú")
    external_key = fields.Char("Mã cuộc gọi tổng đài", size=110, copy=False)
    started_at = fields.Datetime("Thời điểm tiếp nhận", readonly=True, copy=False)
    finished_at = fields.Datetime("Thời điểm kết thúc", readonly=True, copy=False)
    _unique_call = models.Constraint("UNIQUE(company_id, external_key)", "Tổng đài đã gửi mã cuộc gọi này.")

    TITLE = "Điện thoại"
    STAGES = (("draft", "Mới"), ("ringing", "Đang đổ chuông"), ("active", "Đang nghe"),
              ("done", "Đã kết thúc"), ("missed", "Cuộc gọi nhỡ"))
    ACTIONS = (("done", "Ghi nhận kết thúc", ("draft", "ringing", "active"), "done", False),
               ("missed", "Ghi nhận cuộc gọi nhỡ", ("draft", "ringing"), "missed", False))
    EDIT_FIELDS = (("name", "Tiêu đề cuộc gọi"), ("number", "Số điện thoại"),
                   ("direction", "Chiều cuộc gọi", "select"), ("notes", "Ghi chú", "long"))
    VIEW_FIELDS = (("started_at", "Thời điểm tiếp nhận (giờ Việt Nam)", "datetime"),
                   ("finished_at", "Thời điểm kết thúc (giờ Việt Nam)", "datetime"))

    def _can_edit(self):
        return self.state in ("draft", "ringing", "active")

    def _editable_fields(self):
        if self.external_key:
            return tuple(f for f in self.EDIT_FIELDS if f[0] == "notes")
        return self.EDIT_FIELDS

    @api.constrains("number")
    def _check_number(self):
        if any(not PHONE.fullmatch(record.number or "") for record in self):
            raise ValidationError("Nhập 5–15 chữ số, có thể kèm dấu + ở đầu.")

    def item_data(self):
        result = super().item_data()
        if PHONE.fullmatch(self.number or ""):
            result["links"] = [{"label": "Mở ứng dụng gọi điện", "url": "tel:" + self.number}]
        return result

    def _before_action(self, key):
        return {"finished_at": fields.Datetime.now()}

    @api.model
    def bridge_call(self, call_key, number, direction, event):
        if not self.env.user.has_group("hutieu_workspace.group_phone_gateway"):
            raise AccessError("Tài khoản cần quyền cổng tổng đài.")
        company_id = self.env.company.id
        if not isinstance(call_key, str) or not EVENT_KEY.fullmatch(call_key):
            raise ValidationError("Mã sự kiện tổng đài không hợp lệ.")
        if not isinstance(number, str) or not PHONE.fullmatch(number) or direction not in ("in", "out"):
            raise ValidationError("Số điện thoại hoặc chiều cuộc gọi không hợp lệ.")
        stages = {"ringing": "ringing", "answered": "active", "ended": "done", "missed": "missed"}
        if event not in stages:
            raise ValidationError("Loại sự kiện tổng đài không hợp lệ.")
        service = self.sudo()
        record = service.search([("company_id", "=", company_id), ("external_key", "=", call_key)], limit=1)
        if not record:
            record = service.create({"name": f"Tổng đài · {number}", "number": number, "direction": direction})
            record._write_transition({"external_key": call_key, "started_at": fields.Datetime.now()})
        else:
            record.lock_for_update()
            record.invalidate_recordset(["state"])
        if record.number != number or record.direction != direction:
            raise ValidationError("Mã cuộc gọi đã thuộc một cuộc gọi khác.")
        # Late and replayed events must not reopen the call.
        if record.state not in ("done", "missed") and not (record.state == "active" and event in ("ringing", "missed")):
            updates = {"state": stages[event]}
            if event in ("ended", "missed"):
                updates["finished_at"] = fields.Datetime.now()
            if record.state != stages[event]:
                record._write_transition(updates)
        return {"id": record.id, "state": record.state}


class IoTDevice(models.Model):
    _name = "hutieu.iot.device"
    _inherit = "hutieu.workspace.item"
    _description = "Thiết bị kết nối qua cầu nối"

    code = fields.Char("Mã thiết bị", required=True, size=80)
    kind = fields.Selection([("scale", "Cân (kg)"), ("scanner", "Máy quét mã vạch"), ("printer", "Máy in văn bản")],
                            "Thiết bị", required=True)
    last_seen = fields.Datetime("Kết nối gần nhất", readonly=True, copy=False)
    last_value = fields.Char("Giá trị gần nhất", readonly=True, copy=False)
    print_text = fields.Text("Văn bản in")
    print_key = fields.Char(readonly=True, copy=False)
    print_state = fields.Selection([("queued", "Chờ thiết bị nhận"), ("claimed", "Thiết bị đã nhận"),
                                    ("sent", "Đã chuyển vào hàng đợi máy in"), ("failed", "Thiết bị báo lỗi"),
                                    ("cancelled", "Đã bỏ")], readonly=True, copy=False)
    _unique_code = models.Constraint("UNIQUE(company_id, code)", "Mã thiết bị đã được dùng trong công ty.")

    TITLE = "Thiết bị IoT"
    STAGES = (("draft", "Chờ kích hoạt"), ("enabled", "Đang hoạt động"), ("disabled", "Đã tắt"))
    ACTIONS = (("activate", "Kích hoạt", ("draft", "disabled"), "enabled", True),
               ("stop", "Tắt thiết bị", ("enabled",), "disabled", True),
               ("print", "Gửi lệnh in", ("enabled",), "enabled", True),
               ("cancel_print", "Bỏ lệnh in đang chờ", ("enabled",), "enabled", True),
               ("clear_print", "Đóng lệnh in sau khi đối chiếu", ("enabled",), "enabled", True))
    EDIT_FIELDS = (("name", "Tên thiết bị"), ("code", "Mã thiết bị"), ("kind", "Thiết bị", "select"),
                   ("print_text", "Văn bản in", "long"))
    VIEW_FIELDS = (("last_seen", "Kết nối gần nhất (giờ Việt Nam)", "datetime"), ("last_value", "Giá trị gần nhất"),
                   ("print_state", "Trạng thái in", "select"))

    def _can_edit(self):
        return self._manager() and (self.state == "draft" or (
            self.state == "enabled" and self.kind == "printer" and self.print_state not in ("queued", "claimed")
        ))

    def _editable_fields(self):
        if self.state == "enabled":
            return tuple(f for f in self.EDIT_FIELDS if f[0] == "print_text")
        return self.EDIT_FIELDS

    def _action_allowed(self, action):
        if not super()._action_allowed(action):
            return False
        key = action[0]
        if key == "print":
            return self.kind == "printer" and self.print_state not in ("queued", "claimed")
        if key == "cancel_print":
            return self.print_state == "queued"
        if key == "clear_print":
            return self.print_state == "claimed"
        if key == "stop":
            return self.print_state not in ("queued", "claimed")
        return True

    @api.constrains("code")
    def _check_code(self):
        if any(not EVENT_KEY.fullmatch(record.code or "") for record in self):
            raise ValidationError("Mã thiết bị chỉ gồm chữ không dấu, chữ số và ký tự . _ : -.")

    def _before_action(self, key):
        if key == "print":
            text = self.print_text or ""
            if not text.strip() or len(text) > 2500 or any(ord(c) < 32 and c not in "\n\r\t" for c in text):
                raise ValidationError("Nhập văn bản in hợp lệ, tối đa 2.500 ký tự.")
            return {"print_key": uuid4().hex, "print_state": "queued"}
        if key in ("cancel_print", "clear_print"):
            return {"print_state": "cancelled"}
        return {}

    @api.model
    def _bridge_device(self, code):
        if not self.env.user.has_group("hutieu_workspace.group_iot_gateway"):
            raise AccessError("Tài khoản cần quyền cổng thiết bị.")
        device = self.sudo().search([("company_id", "=", self.env.company.id), ("code", "=", code)], limit=1)
        if not device:
            raise ValidationError("Mã thiết bị chưa được đăng ký.")
        device.lock_for_update()
        device.invalidate_recordset()
        if device.state != "enabled":
            raise ValidationError("Thiết bị chưa được kích hoạt.")
        return device

    @api.model
    def bridge_reading(self, code, value):
        device = self._bridge_device(code)
        if device.kind == "scale":
            try:
                reading = float(value)
            except (TypeError, ValueError):
                raise ValidationError("Cân cần gửi khối lượng theo kg.") from None
            if not isfinite(reading) or reading < 0 or reading > 10000:
                raise ValidationError("Khối lượng ngoài phạm vi nhận của thiết bị.")
            display = f"{reading:.3f} kg"
        elif device.kind == "scanner" and isinstance(value, str) and 1 <= len(value) <= 120 and value.isprintable():
            display = value
        else:
            raise ValidationError("Loại thiết bị hoặc dữ liệu quét không hợp lệ.")
        device._write_transition({"last_value": display, "last_seen": fields.Datetime.now()})
        return {"value": display}

    @api.model
    def bridge_claim_print(self, code):
        device = self._bridge_device(code)
        if device.kind != "printer":
            raise ValidationError("Mã này không thuộc máy in.")
        now = fields.Datetime.now()
        if device.print_state != "queued":
            # A lost reply must not cause automatic duplicate printing.
            if not device.last_seen or (now - device.last_seen).total_seconds() >= 30:
                device._write_transition({"last_seen": now})
            return False
        device._write_transition({"print_state": "claimed", "last_seen": now})
        return {"key": device.print_key, "text": device.print_text}

    @api.model
    def bridge_finish_print(self, code, key, ok):
        device = self._bridge_device(code)
        if device.kind != "printer" or key != device.print_key or type(ok) is not bool:
            raise ValidationError("Lệnh in không khớp.")
        intended = "sent" if ok else "failed"
        if device.print_state == intended:
            return True
        if device.print_state != "claimed":
            raise ValidationError("Lệnh in đã được xử lý hoặc đã đóng.")
        device._write_transition({"print_state": intended, "last_seen": fields.Datetime.now()})
        return True
