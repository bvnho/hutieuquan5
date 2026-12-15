import base64
import binascii
import re
from pathlib import PurePosixPath

from odoo import api, fields, models
from odoo.exceptions import AccessError, ValidationError

PUBLISH_STAGES = (("draft", "Bản nháp"), ("published", "Đã công bố"), ("archived", "Đã lưu trữ"))
PUBLISH_ACTIONS = (
    ("publish", "Công bố", ("draft",), "published", True),
    ("archive", "Lưu trữ", ("published",), "archived", True),
    ("revise", "Sửa bản nháp", ("archived",), "draft", True),
)
MAX_FILE = 5 * 1024 * 1024
ALLOWED_FILES = {".pdf", ".txt", ".png", ".jpg", ".jpeg", ".docx", ".xlsx", ".pptx"}


class Document(models.Model):
    _name = "hutieu.document"
    _inherit = "hutieu.workspace.item"
    _description = "Tài liệu của quán"

    category = fields.Char("Thư mục", required=True, size=100)
    notes = fields.Text("Mô tả")
    payload = fields.Binary("Tệp đính kèm", attachment=False, copy=False)
    filename = fields.Char("Tên tệp", size=180, copy=False)

    TITLE = "Tài liệu"
    STAGES = PUBLISH_STAGES
    ACTIONS = PUBLISH_ACTIONS
    EDIT_FIELDS = (("name", "Tiêu đề"), ("category", "Thư mục"), ("notes", "Mô tả", "long"),
                   ("payload", "Tệp đính kèm", "file"))

    @api.constrains("filename", "payload")
    def _check_payload(self):
        for record in self.with_context(bin_size=False, bin_size_payload=False):
            if not record.payload:
                if record.filename:
                    raise ValidationError("Chọn tệp đính kèm.")
                continue
            name = record.filename or ""
            if (not name or PurePosixPath(name).suffix.lower() not in ALLOWED_FILES
                    or re.search(r'[\\\\/\x00-\x1f]', name)):
                raise ValidationError("Chọn tệp PDF, TXT, ảnh PNG/JPG, DOCX, XLSX hoặc PPTX.")
            data = record.payload
            if len(data) > (MAX_FILE + 2) // 3 * 4:
                raise ValidationError("Dung lượng tối đa là 5 MB.")
            try:
                raw = base64.b64decode(data, validate=True)
            except (ValueError, binascii.Error):
                raise ValidationError("Tệp tải lên không hợp lệ.") from None
            if not raw or len(raw) > MAX_FILE:
                raise ValidationError("Tệp cần có nội dung và dung lượng tối đa 5 MB.")

    def _before_action(self, key):
        if key == "publish" and not self.with_context(bin_size=False, bin_size_payload=False).payload:
            raise ValidationError("Đính kèm tệp trước khi công bố tài liệu.")
        return {}

    def download_file(self):
        self.ensure_one()
        self.check_access("read")
        record = self.with_context(bin_size=False, bin_size_payload=False)
        return {"filename": record.filename, "data": record.payload.decode("ascii") if record.payload else ""}


class Article(models.Model):
    _name = "hutieu.article"
    _inherit = "hutieu.workspace.item"
    _description = "Bài viết nội bộ"

    category = fields.Char("Chủ đề", required=True, size=100)
    body = fields.Text("Nội dung", required=True)

    TITLE = "Kiến thức"
    STAGES = PUBLISH_STAGES
    ACTIONS = PUBLISH_ACTIONS
    EDIT_FIELDS = (("name", "Tiêu đề"), ("category", "Chủ đề"), ("body", "Nội dung", "long"))


class Appraisal(models.Model):
    _name = "hutieu.appraisal"
    _inherit = "hutieu.workspace.item"
    _description = "Đánh giá nhân viên"
    _check_company_auto = True

    employee_id = fields.Many2one("hr.employee", "Nhân viên", required=True, check_company=True, ondelete="restrict")
    day = fields.Date("Ngày đánh giá", required=True, default=fields.Date.context_today)
    score = fields.Selection([(str(i), f"{i}/5") for i in range(1, 6)], "Điểm", required=True)
    feedback = fields.Text("Nhận xét", required=True)
    goals = fields.Text("Mục tiêu kỳ sau")
    acknowledged_at = fields.Datetime("Thời điểm xác nhận", readonly=True, copy=False)

    TITLE = "Đánh giá nhân viên"
    STAGES = (("draft", "Bản nháp"), ("shared", "Chờ xác nhận"), ("done", "Đã xác nhận"))
    ACTIONS = (("share", "Gửi nhân viên", ("draft",), "shared", True),
               ("ack", "Xác nhận đã đọc", ("shared",), "done", False))
    EDIT_FIELDS = (("name", "Tiêu đề"), ("employee_id", "Nhân viên", "relation"), ("day", "Ngày đánh giá", "date"),
                   ("score", "Điểm", "select"), ("feedback", "Nhận xét", "long"), ("goals", "Mục tiêu kỳ sau", "long"))
    VIEW_FIELDS = (("acknowledged_at", "Thời điểm xác nhận (UTC)"),)

    def item_data(self):
        data = super().item_data()
        if self.sudo().employee_id.user_id != self.env.user:
            data["actions"] = [a for a in data["actions"] if a["key"] != "ack"]
        return data

    def _before_action(self, key):
        if key == "ack":
            if self.sudo().employee_id.user_id != self.env.user:
                raise AccessError("Chỉ nhân viên được đánh giá mới có thể xác nhận.")
            return {"acknowledged_at": fields.Datetime.now()}
        return {}


class Referral(models.Model):
    _name = "hutieu.referral"
    _inherit = "hutieu.workspace.item"
    _description = "Giới thiệu ứng viên"
    _check_company_auto = True

    job_id = fields.Many2one("hr.job", "Vị trí tuyển dụng", required=True, check_company=True, ondelete="restrict")
    email = fields.Char("Email ứng viên", required=True, size=254)
    phone = fields.Char("Điện thoại", size=40)
    notes = fields.Text("Lời giới thiệu")
    applicant_id = fields.Many2one("hr.applicant", readonly=True, check_company=True, copy=False, ondelete="restrict")

    TITLE = "Giới thiệu ứng viên"
    STAGES = (("draft", "Bản nháp"), ("submitted", "Đã gửi"), ("review", "Đang tuyển dụng"),
              ("hired", "Đã tuyển"), ("rejected", "Từ chối"))
    ACTIONS = (("submit", "Gửi giới thiệu", ("draft",), "submitted", False),
               ("transfer", "Chuyển sang tuyển dụng", ("submitted",), "review", True),
               ("reject", "Từ chối", ("submitted",), "rejected", True),
               ("hired", "Xác nhận đã tuyển", ("review",), "hired", True),
               ("refused", "Xác nhận từ chối", ("review",), "rejected", True))
    EDIT_FIELDS = (("name", "Tên ứng viên"), ("job_id", "Vị trí tuyển dụng", "relation"),
                   ("email", "Email ứng viên"), ("phone", "Điện thoại"), ("notes", "Lời giới thiệu", "long"))

    def _can_edit(self):
        return self.state == "draft" and (self._manager() or self.create_uid == self.env.user)

    @api.constrains("email")
    def _validate_email(self):
        if any(not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", r.email or "") for r in self):
            raise ValidationError("Nhập địa chỉ email ứng viên hợp lệ.")

    def _before_action(self, key):
        if key == "transfer":
            rec = self.sudo()
            applicant = self.env["hr.applicant"].sudo().with_company(self.company_id).create({
                "partner_name": rec.name, "email_from": rec.email, "partner_phone": rec.phone or False,
                "job_id": rec.job_id.id, "company_id": rec.company_id.id,
            })
            return {"applicant_id": applicant.id}
        if key in ("hired", "refused"):
            expected = "hired" if key == "hired" else "refused"
            if self.sudo().applicant_id.application_status != expected:
                raise ValidationError("Cập nhật kết quả trên hồ sơ ứng viên trong Tuyển dụng trước.")
        return {}


class Quality(models.Model):
    _name = "hutieu.quality"
    _inherit = "hutieu.workspace.item"
    _description = "Kiểm tra chất lượng"
    _check_company_auto = True

    category = fields.Selection([("receipt", "Nhập hàng"), ("kitchen", "Bếp"),
                                 ("storage", "Bảo quản"), ("other", "Khác")],
                                "Loại kiểm tra", default="receipt", required=True)
    day = fields.Date("Ngày kiểm tra", default=fields.Date.context_today, required=True)
    reference = fields.Char("Lô hoặc chứng từ", size=180)
    production_id = fields.Many2one("mrp.production", "Lệnh sản xuất", check_company=True, ondelete="restrict", index=True)
    criteria = fields.Text("Tiêu chí và kết quả đo", required=True)
    finding = fields.Text("Ghi nhận sai lệch")
    corrective = fields.Text("Biện pháp và kết quả kiểm tra lại")

    TITLE = "Chất lượng"
    STAGES = (("draft", "Chờ kiểm tra"), ("pass", "Đạt"), ("fail", "Không đạt"),
              ("closed", "Đã xử lý"))
    ACTIONS = (("pass", "Xác nhận đạt", ("draft",), "pass", False),
               ("fail", "Ghi nhận không đạt", ("draft",), "fail", False),
               ("resolve", "Duyệt xử lý", ("fail",), "closed", True))
    EDIT_FIELDS = (("name", "Hạng mục"), ("category", "Loại kiểm tra", "select"), ("day", "Ngày kiểm tra", "date"),
                   ("reference", "Lô hoặc chứng từ"), ("production_id", "Lệnh sản xuất", "relation"),
                   ("criteria", "Tiêu chí và kết quả đo", "long"),
                   ("finding", "Ghi nhận sai lệch", "long"), ("corrective", "Biện pháp và kết quả kiểm tra lại", "long"))

    def _can_edit(self):
        return self.state in ("draft", "fail")

    def _editable_fields(self):
        if self.state == "fail":
            return tuple(f for f in self.EDIT_FIELDS if f[0] == "corrective")
        return super()._editable_fields()

    def _before_action(self, key):
        if key == "fail" and not (self.finding or "").strip():
            raise ValidationError("Ghi nhận sai lệch trước khi đánh dấu không đạt.")
        if key == "resolve" and not (self.corrective or "").strip():
            raise ValidationError("Ghi biện pháp xử lý và kết quả kiểm tra lại trước khi duyệt.")
        return {}
