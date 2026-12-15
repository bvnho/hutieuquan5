from hashlib import sha256
import re

from markupsafe import Markup, escape
import requests

from odoo import Command, api, fields, models
from odoo.exceptions import ValidationError
from odoo.tools import email_normalize


class MailingList(models.Model):
    _inherit = "mailing.list"

    hutieu_company_id = fields.Many2one("res.company", default=lambda self: self.env.company, index=True)


class MarketingPlan(models.Model):
    _name = "hutieu.marketing.plan"
    _inherit = "hutieu.workspace.item"
    _description = "Chiến dịch email theo lịch"

    list_id = fields.Many2one("mailing.list", "Danh sách đăng ký", required=True, ondelete="restrict")
    subject = fields.Char("Tiêu đề email", required=True, size=180)
    sender_email = fields.Char("Địa chỉ gửi", required=True, size=254, default=lambda self: self.env.company.email)
    content = fields.Text("Nội dung email", required=True)
    send_at = fields.Datetime("Thời điểm gửi (giờ Việt Nam)", required=True)
    mailing_id = fields.Many2one("mailing.mailing", "Chiến dịch Email Marketing", readonly=True, ondelete="restrict", copy=False)

    TITLE = "Tự động hóa tiếp thị"
    STAGES = (("draft", "Bản nháp"), ("prepared", "Chờ xác nhận lịch"), ("queued", "Đã lên lịch"),
              ("cancelled", "Đã hủy"))
    ACTIONS = (("prepare", "Tạo email nháp", ("draft",), "prepared", True),
               ("queue", "Xác nhận lịch gửi", ("prepared",), "queued", True),
               ("cancel", "Hủy lịch gửi", ("prepared", "queued"), "cancelled", True))
    EDIT_FIELDS = (("name", "Tên chiến dịch"), ("list_id", "Danh sách đăng ký", "relation"),
                   ("send_at", "Thời điểm gửi (giờ Việt Nam)", "datetime"),
                   ("sender_email", "Địa chỉ gửi"), ("subject", "Tiêu đề email"), ("content", "Nội dung email", "long"))
    VIEW_FIELDS = (("mailing_id", "Chiến dịch Email Marketing", "relation"),)

    @api.model
    def _relation_domain(self, field):
        if field == "list_id":
            return [("hutieu_company_id", "=", self.env.company.id)]
        return super()._relation_domain(field)

    def _state_label(self):
        if self.state == "queued":
            return {"sending": "Đang gửi", "done": "Odoo đã xử lý gửi", "draft": "Đã dừng trên Email Marketing"}.get(
                self.mailing_id.sudo().state, "Đã lên lịch")
        return super()._state_label()

    def _action_allowed(self, action):
        if not super()._action_allowed(action):
            return False
        if action[0] in ("queue", "cancel"):
            return self.mailing_id.sudo().state in ("draft", "in_queue")
        return True

    def _before_action(self, key):
        if key == "prepare":
            if self.list_id.sudo().hutieu_company_id != self.company_id:
                raise ValidationError("Chọn danh sách đăng ký của công ty hiện tại.")
            if not (self.content or "").strip():
                raise ValidationError("Nhập nội dung email.")
            sender = email_normalize(self.sender_email)
            if not sender:
                raise ValidationError("Nhập địa chỉ gửi email hợp lệ.")
            body = Markup('<div>%s</div><p><a href="/unsubscribe_from_list">Ngừng nhận email</a></p>') % (
                Markup("<br/>").join(escape(self.content).splitlines())
            )
            mailing = self.env["mailing.mailing"].sudo().with_company(self.company_id).create({
                "subject": self.subject,
                "email_from": sender,
                "mailing_model_id": self.env.ref("mass_mailing.model_mailing_list").id,
                "contact_list_ids": [Command.set(self.list_id.ids)],
                "body_arch": body, "body_html": body,
                "use_exclusion_list": True,
            })
            return {"mailing_id": mailing.id}
        mailing = self.mailing_id.sudo()
        mailing.lock_for_update()
        mailing.invalidate_recordset(["state"])
        if key == "queue":
            if self.send_at <= fields.Datetime.now() or mailing.state != "draft":
                raise ValidationError("Chiến dịch phải ở bản nháp và thời điểm gửi phải trong tương lai.")
            if (mailing.mailing_model_id != self.env.ref("mass_mailing.model_mailing_list")
                    or mailing.contact_list_ids != self.list_id
                    or self.list_id.sudo().hutieu_company_id != self.company_id):
                raise ValidationError("Danh sách người đăng ký đã thay đổi trên Email Marketing.")
            if not mailing._get_remaining_recipients():
                raise ValidationError("Danh sách cần có người đăng ký nhận email.")
            mailing.write({"schedule_type": "scheduled", "schedule_date": self.send_at, "use_exclusion_list": True})
            mailing.action_put_in_queue()
        elif key == "cancel":
            if mailing.state not in ("draft", "in_queue"):
                raise ValidationError("Chiến dịch đã bắt đầu xử lý gửi.")
            mailing.action_cancel()
        return {}


MASTODON = "https://mastodon.social"


class SocialPost(models.Model):
    _name = "hutieu.social.post"
    _inherit = "hutieu.workspace.item"
    _description = "Lịch và duyệt bài mạng xã hội"

    platform = fields.Selection([("mastodon", "Mastodon.social"), ("facebook", "Facebook (đăng thủ công)"),
                                 ("instagram", "Instagram (đăng thủ công)"), ("other", "Khác (đăng thủ công)")],
                                "Kênh", default="facebook", required=True)
    publish_at = fields.Datetime("Lịch đăng (giờ Việt Nam)", required=True)
    body = fields.Text("Nội dung", required=True)
    published_url = fields.Char("Liên kết bài đã đăng", size=500)
    delivery_note = fields.Char("Kết quả kết nối", readonly=True, copy=False)

    TITLE = "Mạng xã hội"
    STAGES = (("draft", "Bản nháp"), ("review", "Chờ duyệt"), ("scheduled", "Đã lên lịch"),
              ("uncertain", "Cần đối chiếu"), ("posted", "Đã đăng"), ("cancelled", "Đã hủy"))
    ACTIONS = (("submit", "Gửi duyệt", ("draft",), "review", True),
               ("schedule", "Duyệt và lên lịch", ("review",), "scheduled", True),
               ("edit", "Sửa bản nháp", ("review",), "draft", True),
               ("confirm_post", "Xác nhận đã đăng", ("scheduled", "uncertain"), "posted", True),
               ("cancel", "Hủy bài", ("draft", "review", "scheduled", "uncertain"), "cancelled", True))
    EDIT_FIELDS = (("name", "Tên bài"), ("platform", "Kênh", "select"), ("publish_at", "Lịch đăng (giờ Việt Nam)", "datetime"),
                   ("body", "Nội dung", "long"), ("published_url", "Liên kết bài đã đăng"))
    VIEW_FIELDS = (("delivery_note", "Kết quả kết nối"),)

    def _mastodon_token(self):
        return self.env["ir.config_parameter"].sudo().get_param(f"hutieu.mastodon_token.{self.company_id.id}")

    def _can_edit(self):
        return super()._can_edit() or self._manager() and self.state in ("scheduled", "uncertain")

    def _editable_fields(self):
        if self.state in ("scheduled", "uncertain"):
            return tuple(f for f in self.EDIT_FIELDS if f[0] == "published_url")
        return self.EDIT_FIELDS

    def _before_action(self, key):
        if key == "submit":
            if not (self.body or "").strip():
                raise ValidationError("Nhập nội dung bài.")
            if self.platform == "mastodon" and len(self.body) > 500:
                raise ValidationError("Nội dung Mastodon.social tối đa 500 ký tự.")
        elif key == "schedule":
            if self.publish_at <= fields.Datetime.now():
                raise ValidationError("Chọn lịch đăng trong tương lai.")
            if self.platform == "mastodon" and not self._mastodon_token():
                raise ValidationError("Công ty chưa cấu hình kết nối Mastodon.social.")
        elif key == "confirm_post":
            if not re.fullmatch(r"https://[^\s]{1,492}", self.published_url or ""):
                raise ValidationError("Nhập liên kết HTTPS của bài đã đăng.")
        return {}

    @api.model
    def _cron_publish(self):
        posts = self.sudo().search([("state", "=", "scheduled"), ("platform", "=", "mastodon"),
                                     ("publish_at", "<=", fields.Datetime.now())], order="publish_at", limit=10)
        for post in posts:
            post = post.try_lock_for_update()
            if not post:
                continue
            post.invalidate_recordset()
            if post.state != "scheduled" or post.platform != "mastodon" or post.publish_at > fields.Datetime.now():
                continue
            post._publish_mastodon()

    def _publish_mastodon(self):
        token = self._mastodon_token()
        if not token:
            return self._write_transition({"state": "uncertain", "delivery_note": "Chưa có kết nối Mastodon.social."})
        key = sha256(f"{self.env.cr.dbname}/{self.id}/{self.revision}".encode()).hexdigest()
        try:
            response = requests.post(
                MASTODON + "/api/v1/statuses", json={"status": self.body, "visibility": "public"},
                headers={"Authorization": "Bearer " + token, "Idempotency-Key": key}, timeout=8, allow_redirects=False,
            )
            response.raise_for_status()
            link = response.json().get("url")
            if not isinstance(link, str) or not link.startswith(MASTODON + "/"):
                raise ValueError("Missing publication URL")
        except (requests.RequestException, ValueError, AttributeError):
            return self._write_transition({"state": "uncertain",
                                          "delivery_note": "Kiểm tra trên Mastodon.social trước khi đăng lại."})
        return self._write_transition({"state": "posted", "published_url": link, "delivery_note": "Đã nhận liên kết từ Mastodon."})
