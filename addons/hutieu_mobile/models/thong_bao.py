"""Thông báo đẩy tới điện thoại: Odoo gửi thẳng tới Apple (APNs) và Google (FCM), không qua bên nào khác.

Khóa nằm trong một thư mục trên máy chủ (biến môi trường HUTIEU_PUSH_DIR, mặc định /etc/hutieu-push):
  apns.p8, apns.json {"key_id", "team_id", "bundle_id"}      -> iPhone
  firebase-admin.json, google-services.json                  -> Android
Thiếu file của bên nào thì bên đó tắt. Nội dung tin nhắn không bao giờ nằm trong thông báo.
"""
import base64
import functools
import json
import logging
import os
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta

import requests
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, padding
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

from odoo import api, fields, models
from odoo.modules.registry import Registry
from odoo.tools.misc import hash_sign

_logger = logging.getLogger(__name__)
_tho = ThreadPoolExecutor(max_workers=4, thread_name_prefix="hutieu_push")

HAN_CUOC_GOI = timedelta(minutes=2)
SO_MAY_TOI_DA = 10


# ------------------------------------------------------------------ khóa và chữ ký
def _doc(ten):
    """Nội dung file khóa, None nếu máy chủ chưa có."""
    try:
        with open(os.path.join(os.environ.get("HUTIEU_PUSH_DIR", "/etc/hutieu-push"), ten), encoding="utf-8") as f:
            return f.read()
    except OSError:
        return None


def _doc_json(ten):
    try:
        return json.loads(_doc(ten) or "null")
    except ValueError:
        _logger.error("Thông báo đẩy: file %s không đúng định dạng JSON", ten)
        return None


def _ma64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _giai64(text):
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def _than_jwt(dau, noi_dung):
    return ".".join(_ma64(json.dumps(x, separators=(",", ":")).encode()) for x in (dau, noi_dung))


@functools.lru_cache(maxsize=4)
def _ma_apple(khoa, key_id, team_id, _ky):
    """Apple chỉ cho đổi mã ký tối đa 20 phút một lần và mã sống 1 giờ: dùng lại theo từng khung 40 phút."""
    than = _than_jwt({"alg": "ES256", "kid": key_id}, {"iss": team_id, "iat": int(time.time())})
    r, s = decode_dss_signature(serialization.load_pem_private_key(khoa.encode(), None).sign(
        than.encode(), ec.ECDSA(hashes.SHA256())))
    return than + "." + _ma64(r.to_bytes(32, "big") + s.to_bytes(32, "big"))


@functools.lru_cache(maxsize=4)
def _ma_google(tai_khoan, _ky):
    tk = json.loads(tai_khoan)
    luc = int(time.time())
    than = _than_jwt({"alg": "RS256", "typ": "JWT"}, {
        "iss": tk["client_email"], "aud": tk["token_uri"], "iat": luc, "exp": luc + 3600,
        "scope": "https://www.googleapis.com/auth/firebase.messaging"})
    ky = serialization.load_pem_private_key(tk["private_key"].encode(), None).sign(
        than.encode(), padding.PKCS1v15(), hashes.SHA256())
    tra = requests.post(tk["token_uri"], timeout=10, data={
        "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": f"{than}.{_ma64(ky)}"})
    tra.raise_for_status()
    return tra.json()["access_token"]


def _khung():
    return int(time.time() // 2400)


# ------------------------------------------------------------------ gửi
def _goi_apple(viec):
    cau_hinh = _doc_json("apns.json")
    goi = viec["kind"] == "voip"
    data = viec["data"]
    than = {**data, "aps": {}} if goi else {
        **data, "aps": {"alert": {"title": data["title"], "body": data["body"]}, "sound": "default",
                        "thread-id": data.get("channel", "")}}
    dau = {
        "authorization": "bearer " + _ma_apple(_doc("apns.p8"), cau_hinh["key_id"], cau_hinh["team_id"], _khung()),
        "apns-topic": cau_hinh["bundle_id"] + (".voip" if goi else ""),
        "apns-push-type": "voip" if goi else "alert",
        "apns-priority": "10",
        # cuộc gọi đến trễ thì bỏ, tin nhắn giữ một ngày cho máy đang tắt
        "apns-expiration": "0" if goi else str(int(time.time()) + 86400),
    }
    may = "api.sandbox.push.apple.com" if viec.get("sandbox") else "api.push.apple.com"
    return f"https://{may}/3/device/{viec['token']}", dau, than


def _gui_apple(viec):
    """APNs chỉ nhận HTTP/2, thư viện requests không có nên dùng curl. Khóa đi qua stdin, không lộ ở danh sách tiến trình."""
    url, dau, than = _goi_apple(viec)
    dong = [("url", url), ("data", json.dumps(than)), ("write-out", "\n%{http_code}")]
    dong += [("header", f"{k}: {v}") for k, v in dau.items()]
    kq = subprocess.run(
        ["curl", "--silent", "--show-error", "--http2", "--max-time", "10", "--config", "-"],
        input="\n".join(f"{k} = {json.dumps(v)}" for k, v in dong), capture_output=True, text=True, timeout=15, check=True)
    tra, _, ma = kq.stdout.rpartition("\n")
    return int(ma), json.loads(tra).get("reason", "") if tra.strip() else ""


def _goi_google(viec):
    han = "45s" if viec["data"]["type"] == "call" else "86400s"
    return {"message": {"token": viec["token"], "data": viec["data"], "android": {"priority": "HIGH", "ttl": han}}}


def _gui_google(viec):
    tai_khoan = _doc("firebase-admin.json")
    tra = requests.post(
        f"https://fcm.googleapis.com/v1/projects/{json.loads(tai_khoan)['project_id']}/messages:send",
        json=_goi_google(viec), timeout=10, headers={"Authorization": "Bearer " + _ma_google(tai_khoan, _khung())})
    ly_do = ""
    if not tra.ok:
        loi = tra.json().get("error", {}) if "json" in tra.headers.get("Content-Type", "") else {}
        ly_do = next((c["errorCode"] for c in loi.get("details", []) if "errorCode" in c), loi.get("status", ""))
    return tra.status_code, ly_do


def _gui_het(db, viec_gui):
    """Chạy ở luồng nền: lỗi mạng không được làm chậm hay hỏng việc gửi tin trong Odoo."""
    bo = set()
    for viec in viec_gui:
        try:
            ma, ly_do = (_gui_apple if viec["platform"] == "ios" else _gui_google)(viec)
        except Exception as e:  # noqa: BLE001 - không ghi chi tiết vì có thể chứa mã máy
            _logger.warning("Thông báo đẩy %s chưa gửi được: %s", viec["platform"], type(e).__name__)
            continue
        if ma == 410 or ly_do in ("BadDeviceToken", "Unregistered", "UNREGISTERED"):
            bo.add(viec["device_id"])  # app đã gỡ hoặc máy đã đổi mã
        elif ma != 200:
            _logger.warning("Thông báo đẩy %s bị từ chối: %s %s", viec["platform"], ma, ly_do)
    if bo:
        with Registry(db).cursor() as cr:
            api.Environment(cr, api.SUPERUSER_ID, {})["hutieu.push.device"].browse(bo).exists().unlink()


def _hang_doi(db, viec_gui):
    _tho.submit(_gui_het, db, viec_gui)


# ------------------------------------------------------------------ dữ liệu
class PushDevice(models.Model):
    _name = "hutieu.push.device"
    _description = "Điện thoại nhận thông báo"

    user_id = fields.Many2one("res.users", string="Tài khoản", required=True, index=True, ondelete="cascade")
    platform = fields.Selection([("ios", "iPhone"), ("android", "Android")], required=True)
    token = fields.Char(string="Mã máy", required=True)
    voip_token = fields.Char(string="Mã cuộc gọi (iPhone)")
    sandbox = fields.Boolean(string="Bản chạy thử từ Xcode")

    _token_unique = models.Constraint("unique(token)", "Máy này đã đăng ký.")

    @api.model
    def _gui(self, partners, data):
        """Gửi cho mọi điện thoại của những người này, sau khi giao dịch hiện tại đã lưu.

        data có thể là hàm nhận tài khoản, trả nội dung riêng cho người đó.
        """
        co = {"ios": bool(_doc("apns.p8") and _doc_json("apns.json")), "android": bool(_doc("firebase-admin.json"))}
        viec_gui = []
        for may in self.sudo().search([("user_id.partner_id", "in", partners.ids), ("user_id.active", "=", True)]):
            if not co[may.platform]:
                continue
            nd = data(may.user_id.partner_id) if callable(data) else data
            goi = nd["type"] == "call"
            if may.platform == "ios" and (nd["type"] == "cancel" or (goi and not may.voip_token)):
                continue  # iPhone tự hỏi máy chủ xem cuộc gọi còn đổ chuông không
            viec_gui.append({
                "device_id": may.id, "platform": may.platform, "sandbox": may.sandbox,
                "kind": "voip" if goi and may.platform == "ios" else "alert",
                "token": may.voip_token if goi and may.platform == "ios" else may.token,
                "data": {k: str(v) for k, v in nd.items()},
            })
        if viec_gui:
            db = self.env.cr.dbname
            self.env.cr.postcommit.add(lambda: _hang_doi(db, viec_gui))


class MobileUi(models.AbstractModel):
    _inherit = "hutieu.mobile.ui"

    @api.model
    def mobile_push_config(self):
        """Bên nào đã có khóa. Android cần vài mã công khai của Firebase để xin mã máy."""
        android = False
        if _doc("firebase-admin.json") and (gs := _doc_json("google-services.json")):
            app = next((c for c in gs["client"] if c["client_info"].get("android_client_info", {}).get("package_name")
                        == "vn.hutieu.hutieu_mobile"), None)
            if app:
                android = {"project": gs["project_info"]["project_id"], "sender": gs["project_info"]["project_number"],
                           "app": app["client_info"]["mobilesdk_app_id"], "key": app["api_key"][0]["current_key"]}
        return {"ios": bool(_doc("apns.p8") and _doc_json("apns.json")), "android": android}

    @api.model
    def mobile_push_register(self, platform, token, voip_token="", sandbox=False):
        May = self.env["hutieu.push.device"].sudo()
        gia_tri = {"user_id": self.env.uid, "platform": platform, "voip_token": voip_token or False,
                   "sandbox": bool(sandbox)}
        may = May.search([("token", "=", token)])
        if may:
            may.write(gia_tri)
        else:
            May.create({**gia_tri, "token": token})
            May.search([("user_id", "=", self.env.uid)], order="write_date desc, id desc", offset=SO_MAY_TOI_DA).unlink()
        return True

    @api.model
    def mobile_push_unregister(self, token):
        self.env["hutieu.push.device"].sudo().search(
            [("token", "=", token), ("user_id", "=", self.env.uid)]).unlink()
        return True


class DiscussChannel(models.Model):
    _inherit = "discuss.channel"

    def _notify_thread_by_web_push(self, message, recipients_data, msg_vals=False, **kwargs):
        super()._notify_thread_by_web_push(message, recipients_data, msg_vals=msg_vals, **kwargs)
        nhan = self._notify_get_recipients_for_extra_notifications(
            message, [r for r in recipients_data if r["notif"] == "web_push"], msg_vals=msg_vals)
        if not nhan:
            return
        tin = message.sudo()
        nguoi_gui = tin.author_id.name or tin.author_guest_id.name or "Thảo luận"
        rieng = self.channel_type == "chat"
        self.env["hutieu.push.device"]._gui(self.env["res.partner"].browse(nhan), {
            "type": "message", "channel": self.id,
            "title": nguoi_gui if rieng else self.name or "Nhóm trò chuyện",
            "body": "Đã gửi tin nhắn cho bạn" if rieng else f"{nguoi_gui} đã gửi tin nhắn"})

    def _rtc_cancel_invitations(self, member_ids=None):
        dang_goi = self.env["discuss.channel.member"].sudo().search(
            [("channel_id", "=", self.id), ("rtc_inviting_session_id", "!=", False), ("partner_id", "!=", False)]
            + ([("id", "in", member_ids)] if member_ids else []))
        nguoi_goi = {m.partner_id: m.rtc_inviting_session_id.channel_member_id for m in dang_goi}
        kq = super()._rtc_cancel_invitations(member_ids=member_ids)
        if nguoi_goi and self.channel_type == "chat":
            May = self.env["hutieu.push.device"]
            May._gui(dang_goi.partner_id, {"type": "cancel", "channel": self.id})
            if not member_ids:  # người gọi cúp trước, không phải người này nghe hay từ chối
                May._gui(dang_goi.partner_id, lambda p: {
                    "type": "missed", "channel": self.id, "body": "Cuộc gọi nhỡ",
                    "title": nguoi_goi[p].partner_id.name or nguoi_goi[p].guest_id.name or "Thảo luận"})
        return kq


class DiscussChannelMember(models.Model):
    _inherit = "discuss.channel.member"

    def _rtc_invite_members(self, member_ids=None):
        members = super()._rtc_invite_members(member_ids=member_ids)
        nhan = members.sudo().filtered("partner_id")
        if nhan and self.channel_id.channel_type == "chat":
            theo_nguoi = {m.partner_id: m for m in nhan}
            phien = self.sudo().rtc_session_ids[:1]
            self.env["hutieu.push.device"]._gui(nhan.partner_id, lambda p: {
                "type": "call", "channel": self.channel_id.id,
                "title": self.sudo().partner_id.name or self.sudo().guest_id.name or "Thảo luận",
                "body": "Cuộc gọi video đến" if phien.is_camera_on else "Cuộc gọi đến",
                "video": "1" if phien.is_camera_on else "",
                "token": hash_sign(self.sudo().env, "hutieu_call", [theo_nguoi[p].id, phien.id], expiration=HAN_CUOC_GOI)})
        return members
