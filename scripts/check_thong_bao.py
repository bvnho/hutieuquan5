"""Kiểm tra thông báo đẩy (tin nhắn, cuộc gọi). Chạy bằng odoo shell trên máy dev, không lưu gì vào dữ liệu.

    docker compose exec -T -e ODOO_DEBUGPY=0 odoo bash -c 'odoo shell -d hutieu --no-http ...' < scripts/check_thong_bao.py
"""
import json
import os
import tempfile
from unittest.mock import patch

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature

from odoo.addons.hutieu_mobile.controllers import cuoc_goi
from odoo.addons.hutieu_mobile.models import thong_bao

Users = env["res.users"].with_context(no_reset_password=True)
nhom = [(6, 0, [env.ref("base.group_user").id])]
a, b = Users.create([{"name": n, "login": f"kt_{n}", "group_ids": nhom} for n in ("An thử", "Bình thử")])


def ui(user):
    return env["hutieu.mobile.ui"].with_user(user)


gui = []


def lay():
    """Những thông báo đã gửi kể từ lần gọi trước (gửi sau khi lưu dữ liệu)."""
    env.flush_all()
    env.cr.postcommit.run()
    kq, gui[:] = list(gui), []
    return kq


def pem(key):
    return key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                             serialization.NoEncryption()).decode()


with tempfile.TemporaryDirectory() as d, patch.dict(os.environ, {"HUTIEU_PUSH_DIR": d}), \
        patch.object(thong_bao, "_hang_doi", lambda db, jobs: gui.extend(jobs)):
    # Chưa có khóa: app biết là chưa bật, không gửi gì
    assert ui(b).mobile_push_config() == {"ios": False, "android": False}

    khoa_apple, khoa_google = ec.generate_private_key(ec.SECP256R1()), rsa.generate_private_key(65537, 2048)
    ghi = lambda ten, nd: open(os.path.join(d, ten), "w").write(nd if isinstance(nd, str) else json.dumps(nd))
    ghi("apns.p8", pem(khoa_apple))
    ghi("apns.json", {"key_id": "KEY1234567", "team_id": "TEAM123456", "bundle_id": "vn.thu.app"})
    ghi("firebase-admin.json", {"project_id": "du-an", "client_email": "gui@du-an", "private_key": pem(khoa_google),
                                "token_uri": "https://oauth2.googleapis.com/token"})
    ghi("google-services.json", {
        "project_info": {"project_number": "42", "project_id": "du-an"},
        "client": [{"client_info": {"mobilesdk_app_id": "1:42:android:ab",
                                    "android_client_info": {"package_name": "vn.hutieu.hutieu_mobile"}},
                    "api_key": [{"current_key": "KHOA-APP"}]}]})
    cau_hinh = ui(b).mobile_push_config()
    assert cau_hinh == {"ios": True, "android": {"project": "du-an", "app": "1:42:android:ab", "key": "KHOA-APP",
                                                 "sender": "42"}}, cau_hinh
    assert "private_key" not in json.dumps(cau_hinh)

    # Đăng ký máy
    ui(b).mobile_push_register("android", "may-android-b")
    ui(b).mobile_push_register("ios", "aa" * 32, voip_token="bb" * 32, sandbox=True)
    ui(b).mobile_push_register("android", "may-android-b")
    may = env["hutieu.push.device"].search([("user_id", "=", b.id)])
    assert len(may) == 2, "đăng ký lại không được tạo trùng"
    try:
        ui(b).env["hutieu.push.device"].search([]).mapped("token")
        raise SystemExit("LOI: nhân viên đọc được mã máy")
    except Exception as e:
        assert type(e).__name__ == "AccessError", e

    # Tin nhắn riêng: báo cho người nhận, không gửi nội dung, không báo người gửi
    ui(a).mobile_push_register("android", "may-android-a")
    kenh = env["discuss.channel"].with_user(a)._get_or_create_chat([b.partner_id.id])
    lay()
    ui(a).mobile_post(kenh.id, "NỘI DUNG RIÊNG TƯ")
    kq = lay()
    assert sorted(j["token"] for j in kq) == sorted(["may-android-b", "aa" * 32]), kq
    assert all(j["data"]["type"] == "message" and j["data"]["title"] == "An thử" for j in kq), kq
    assert all(j["data"]["channel"] == str(kenh.id) for j in kq)
    assert "RIÊNG" not in json.dumps(kq, ensure_ascii=False)

    # Tắt tiếng kênh thì không báo
    tv = kenh.sudo().channel_member_ids.filtered(lambda m: m.partner_id == b.partner_id)
    tv.mute_until_dt = "2999-01-01 00:00:00"
    ui(a).mobile_post(kenh.id, "x")
    assert not lay()
    tv.mute_until_dt = False

    # Gọi: iPhone dùng mã cuộc gọi, Android dùng mã thường
    ta = kenh.sudo().channel_member_ids.filtered(lambda m: m.partner_id == a.partner_id)
    goi = lambda: ta.with_user(a).sudo()._rtc_join_call(camera=True)
    goi()
    kq = [j for j in lay() if j["data"]["type"] == "call"]
    assert sorted(j["token"] for j in kq) == sorted(["may-android-b", "bb" * 32]), kq
    assert all(j["data"]["title"] == "An thử" and j["data"]["video"] == "1" for j in kq)
    ma = kq[0]["data"]["token"]
    assert cuoc_goi.xu_ly(env, "status", ma) == {"ringing": True}
    assert cuoc_goi.xu_ly(env, "status", ma[:-3] + "abc") == {"ringing": False}
    assert cuoc_goi.xu_ly(env, "status", "bậy") == {"ringing": False}

    # Từ chối từ màn hình khóa: tắt chuông máy khác, không tính là nhỡ
    assert cuoc_goi.xu_ly(env, "decline", ma) == {"ringing": False}
    assert not tv.rtc_inviting_session_id
    kq = lay()
    assert [j["data"]["type"] for j in kq] == ["cancel"] and kq[0]["platform"] == "android", kq
    ta.rtc_session_ids.unlink()
    lay()

    # Người gọi cúp trước khi nghe: cuộc gọi nhỡ
    goi()
    lay()
    ta.rtc_session_ids.unlink()
    kq = lay()
    assert sorted((j["platform"], j["data"]["type"]) for j in kq) == [
        ("android", "cancel"), ("android", "missed"), ("ios", "missed")], kq
    assert [j["token"] for j in kq if j["platform"] == "ios"] == ["aa" * 32]
    assert cuoc_goi.xu_ly(env, "status", ma) == {"ringing": False}, "mã cũ không dùng cho cuộc gọi sau"

    # Nghe máy: tắt chuông, không báo nhỡ, mã từ chối không làm rớt cuộc gọi
    goi()
    ma = [j for j in lay() if j["data"]["type"] == "call"][0]["data"]["token"]
    tv.with_user(b).sudo()._rtc_join_call()
    assert [j["data"]["type"] for j in lay()] == ["cancel"]
    cuoc_goi.xu_ly(env, "decline", ma)
    assert tv.rtc_session_ids, "bấm từ chối ở máy khác làm rớt cuộc gọi đang nghe"
    kenh.sudo().channel_member_ids.rtc_session_ids.unlink()
    lay()

    # Gói gửi Apple
    viec = {"platform": "ios", "kind": "voip", "token": "bb" * 32, "sandbox": True,
            "data": {"type": "call", "title": 'An "thử"', "body": "Cuộc gọi đến"}}
    url, dau, than = thong_bao._goi_apple(viec)
    assert url == "https://api.sandbox.push.apple.com/3/device/" + "bb" * 32
    assert dau["apns-topic"] == "vn.thu.app.voip" and dau["apns-push-type"] == "voip"
    p1, p2, p3 = dau["authorization"].removeprefix("bearer ").split(".")
    assert json.loads(thong_bao._giai64(p1)) == {"alg": "ES256", "kid": "KEY1234567"}
    ky = thong_bao._giai64(p3)
    khoa_apple.public_key().verify(
        encode_dss_signature(int.from_bytes(ky[:32], "big"), int.from_bytes(ky[32:], "big")),
        f"{p1}.{p2}".encode(), ec.ECDSA(hashes.SHA256()))
    assert thong_bao._goi_apple(viec)[1]["authorization"] == dau["authorization"], "phải dùng lại mã ký"
    url, dau, than = thong_bao._goi_apple({**viec, "kind": "alert", "token": "aa" * 32, "sandbox": False,
                                            "data": {"type": "message", "title": "An", "body": "Đã gửi", "channel": "7"}})
    assert url.startswith("https://api.push.apple.com/") and dau["apns-topic"] == "vn.thu.app"
    assert than["aps"]["alert"] == {"title": "An", "body": "Đã gửi"} and than["channel"] == "7"

    # Gói gửi Google
    than = thong_bao._goi_google({"token": "t", "data": {"type": "call", "title": "An"}})
    assert than["message"]["android"] == {"priority": "HIGH", "ttl": "45s"} and "notification" not in than["message"]

    # Gửi thật bằng khóa giả: Apple phải trả lời qua HTTP/2 là khóa sai (chứng minh đường gửi chạy)
    if os.environ.get("THU_MANG", "1") == "1":
        assert thong_bao._gui_apple(viec) == (403, "InvalidProviderToken"), thong_bao._gui_apple(viec)

    # Đăng xuất: máy đó ngừng nhận. Máy đổi người dùng thì theo người mới.
    ui(b).mobile_push_unregister("aa" * 32)
    ui(a).mobile_push_register("android", "may-android-b")
    ui(a).mobile_post(kenh.id, "y")
    assert not lay()
    ui(b).mobile_push_unregister("may-android-b")
    assert env["hutieu.push.device"].search_count([("token", "=", "may-android-b")]) == 1, "không gỡ được máy của người khác"

    # Nhân viên đã nghỉ (khóa tài khoản) không nhận nữa
    ui(b).mobile_push_register("android", "may-b-2")
    b.active = False
    env["hutieu.push.device"]._gui(b.partner_id, {"type": "message"})
    assert not lay()

env.cr.rollback()
print("DAT: thông báo đẩy")
