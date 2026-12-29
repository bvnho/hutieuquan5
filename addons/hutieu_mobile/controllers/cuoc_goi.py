"""Màn hình cuộc gọi đến chạy khi app đang tắt nên chưa có phiên đăng nhập.
Mã ký kèm trong thông báo chỉ dùng được cho đúng cuộc gọi đó, trong 2 phút, để xem còn đổ chuông không hoặc từ chối."""
from odoo import http
from odoo.http import request
from odoo.tools.misc import verify_hash_signed


def xu_ly(env, viec, token):
    env = env(su=True)
    try:
        member_id, session_id = verify_hash_signed(env, "hutieu_call", token)
    except (ValueError, TypeError, IndexError):  # mã sai, bị sửa hoặc hết hạn
        return {"ringing": False}
    member = env["discuss.channel.member"].browse(member_id).exists()
    if not member or member.rtc_inviting_session_id.id != session_id:
        return {"ringing": False}
    if viec == "decline":
        member.channel_id._rtc_cancel_invitations(member_ids=member.ids)
        return {"ringing": False}
    return {"ringing": True}


class CuocGoi(http.Controller):
    @http.route("/hutieu_mobile/call/<any(status,decline):viec>", type="jsonrpc", auth="public", save_session=False)
    def cuoc_goi(self, viec, token=""):
        return xu_ly(request.env, viec, str(token))
