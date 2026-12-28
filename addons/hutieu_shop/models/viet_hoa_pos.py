"""Sửa vài chỗ Odoo dịch sai trên POS và đặt tên tiếng Việt cho khách lẻ.

Odoo dịch "Course" (chia món theo đợt) thành "Khóa học", "Register" (màn hình quầy) thành "Đăng ký",
"Set Tab" (đặt tên đơn) trùng với "Set Table" thành "Chọn bàn". Chữ trên POS là bản dịch của mã JS,
mỗi module một bộ, nên sửa ở chỗ server trả bản dịch cho trình duyệt; không đụng tới file .po của Odoo.
"""
from odoo import api, models

SUA_DICH_WEB = {
    "point_of_sale": {
        "Register": "Quầy",
        "Backend": "Về trang quản trị",
        "Customer": "Khách",
        ": Add ": ": ",
        "Add a ": "",
        "UNSELECT": "Bỏ chọn",
        "Need an invoice?": "Cần xuất hóa đơn?",
        "Optional Products": "Thêm topping?",
        "Order saved for later": "Đã lưu đơn. Mở lại ở mục Đơn hàng.",
        "Local Network Access": "Truy cập mạng nội bộ",
    },
    "pos_restaurant": {
        "New": "Đơn mới",
        "Guests": "Số khách",
        "Fired": "Đã gửi bếp",
        "Course": "Đợt món",
        "Course %s fired": "Đã gửi bếp đợt %s",
        "Fire %s": "Gửi bếp %s",
        "Transfer course": "Chuyển đợt món",
        'Transfer all products of "%s" into:': 'Chuyển tất cả món của "%s" sang:',
        "Set Tab": "Đặt tên đơn",
    },
    "pos_self_order": {
        "Get QR Codes": "Lấy mã QR",
    },
    "mail": {
        "%(user)s changed the channel name to %(name)s": "%(user)s đã đổi tên kênh thành %(name)s",
        "%(user)s changed the thread name to %(name)s": "%(user)s đã đổi tên chủ đề thành %(name)s",
        '%(user)s deleted the thread "%(thread_name)s"': '%(user)s đã xóa chủ đề "%(thread_name)s"',
        "%(user)s just connected for the first time. Wish them luck!": "%(user)s vừa đăng nhập lần đầu. Chào mừng nhé!",
        "%s others": "%s người khác",
        "(Keep formatting)": "(Giữ định dạng)",
        "(Remove formatting)": "(Bỏ định dạng)",
        "1 message found": "Tìm thấy 1 tin nhắn",
        "1 other": "1 người khác",
        "Add Star": "Gắn sao",
        "Remove Star": "Bỏ sao",
        "Starred message": "Tin nhắn gắn sao",
        "Starred messages": "Tin nhắn gắn sao",
        "Hover on your message and add a star": "Đưa chuột vào tin nhắn rồi bấm gắn sao",
        "Are you sure you want to bid farewell to this message forever?": "Xóa hẳn tin nhắn này?",
        "Send this message to the great trash can in the sky?": "Xóa tin nhắn này?",
        "Attachment not found": "Không tìm thấy tệp đính kèm",
        "Audio Output": "Loa",
        "Microphone": "Micrô",
        "Browser Default": "Theo trình duyệt",
        "Autofocus speaker": "Tự phóng to người đang nói",
        "Disable speaker autofocus": "Tắt tự phóng to người đang nói",
        "Background Blur Performance Warning": "Làm mờ nền có thể gây chậm máy",
        "Background blur could not be loaded": "Không bật được làm mờ nền",
        "Blur background": "Làm mờ nền",
        "Hardware acceleration is disabled. Blur effect impacts performance significantly.":
            "Trình duyệt đang tắt tăng tốc phần cứng nên làm mờ nền sẽ rất chậm.",
        "Performance Warning:": "Có thể gây chậm máy:",
        "Dismiss warning": "Bỏ qua cảnh báo",
        "Bring the call back here": "Đưa cuộc gọi về đây",
        "Your call is in another window.": "Cuộc gọi đang ở cửa sổ khác.",
        "Camera access blocked. Enable in browser settings.": "Camera đang bị chặn. Hãy cho phép trong cài đặt trình duyệt.",
        "Microphone access blocked. Enable in browser settings.": "Micrô đang bị chặn. Hãy cho phép trong cài đặt trình duyệt.",
        "Camera and microphone access blocked. Enable in browser settings.":
            "Camera và micrô đang bị chặn. Hãy cho phép trong cài đặt trình duyệt.",
        "Screen sharing access blocked. Enable in browser settings.":
            "Chia sẻ màn hình đang bị chặn. Hãy cho phép trong cài đặt trình duyệt.",
        "Permission Needed": "Cần cấp quyền",
        "Use Camera": "Dùng camera",
        "Use Microphone": "Dùng micrô",
        "Use microphone and camera": "Dùng micrô và camera",
        "Switch Camera": "Đổi camera",
        "Show camera preview": "Hiện hình camera của bạn",
        "Hide camera preview": "Ẩn hình camera của bạn",
        "You can still turn off your %s anytime.": "Bạn có thể tắt %s bất cứ lúc nào.",
        "Do you want people to hear you in the meeting?": "Cho mọi người nghe tiếng bạn trong cuộc họp?",
        "Do you want people to see you in the meeting?": "Cho mọi người thấy hình bạn trong cuộc họp?",
        "Connection failed: %s": "Không kết nối được: %s",
        "Disconnected from the call by the server": "Máy chủ đã ngắt cuộc gọi",
        "Incoming call from %(inviter)s": "%(inviter)s đang gọi",
        "Join call": "Vào cuộc gọi",
        "New Meeting": "Cuộc họp mới",
        "No one else is here.": "Chưa có ai khác.",
        "Ready to join?": "Sẵn sàng vào họp?",
        "Push-to-Talk": "Nhấn giữ để nói",
        "Pop out is not supported on mobile.": "Điện thoại không tách được cửa sổ riêng.",
        "Using picture-in-picture lets you stay in the call while you do other things.":
            "Bật cửa sổ thu nhỏ để vừa gọi vừa làm việc khác.",
        "To avoid the infinite mirror effect, please share a specific window or tab or another monitor.":
            "Hãy chia sẻ một cửa sổ, một thẻ hoặc màn hình khác để hình không bị lặp.",
        "Continue with Full Composer?": "Mở khung soạn đầy đủ?",
        "Formatting can only be restored in Full Composer.": "Chỉ khôi phục được định dạng trong khung soạn đầy đủ.",
        "Discard editing": "Bỏ chỉnh sửa",
        "Conversations": "Cuộc trò chuyện",
        "Search conversations": "Tìm cuộc trò chuyện",
        "Filter Messages": "Lọc tin nhắn",
        "Showing the first %(count)s messages found. Narrow your search or scroll to see more.":
            "Đang hiện %(count)s tin nhắn đầu tiên. Tìm cụ thể hơn hoặc cuộn xuống để xem thêm.",
        "Delete Thread": "Xóa chủ đề",
        "Thread Actions": "Thao tác với chủ đề",
        "Permanently delete this thread?": "Xóa hẳn chủ đề này?",
        "This thread is no longer available.": "Chủ đề này không còn nữa.",
        'Thread "%(thread_name)s" has been deleted': 'Đã xóa chủ đề "%(thread_name)s"',
        "This conversation isn’t available.": "Cuộc trò chuyện này không còn nữa.",
        "This is the start of the #%(channelName)s channel": "Bắt đầu kênh #%(channelName)s",
        "This is the start of your direct chat with %(userName)s": "Bắt đầu trò chuyện với %(userName)s",
        "View chat with %(channel_name)s": "Xem trò chuyện với %(channel_name)s",
        "View the %(channel_name)s channel": "Xem kênh %(channel_name)s",
        "You will not receive any notifications": "Bạn sẽ không nhận thông báo",
        "Detected As Spam": "Bị coi là thư rác",
        "Emails sent via": "Email gửi qua",
        "Invitation already sent to this address": "Đã mời địa chỉ này rồi",
        "Invitation link copied!": "Đã chép đường dẫn mời",
        "Invitation link copy failed (Permission denied?)!": "Không chép được đường dẫn mời (trình duyệt chưa cho phép)",
        'Invite "%s"': 'Mời "%s"',
        "Invite people or email": "Mời theo tên hoặc email",
        "Invite teammates": "Mời đồng nghiệp",
        "Invite teammates via email": "Mời đồng nghiệp qua email",
        "Send & New Invitation": "Gửi và mời thêm",
        "No content.": "Không có nội dung.",
        "Out-of-office message": "Tin nhắn khi vắng mặt",
        "Search Klipy": "Tìm ảnh động",
        "Tracked Changes": "Lịch sử thay đổi",
        "This applicant has been stuck in this stage for %(numberOfDays)s days.": "Ứng viên này đã ở bước này %(numberOfDays)s ngày.",
        "This lead has been stuck in this stage for %(numberOfDays)s days.": "Khách tiềm năng này đã ở bước này %(numberOfDays)s ngày.",
        "This record has been stuck in this stage for %(numberOfDays)s days.": "Mục này đã ở bước này %(numberOfDays)s ngày.",
        "This task has been stuck in this stage for %(numberOfDays)s days.": "Việc này đã ở bước này %(numberOfDays)s ngày.",
        "e.g. hello": "VD: xin chào",
    },
    "im_livechat": {
        "Add expertise": "Thêm chuyên môn",
        "Add your notes here...": "Ghi chú ở đây...",
        "Conversation has ended": "Cuộc trò chuyện đã kết thúc",
        "Country & Language": "Quốc gia và ngôn ngữ",
        "Download": "Tải xuống",
        "In a Call": "Đang gọi",
        "Join Chat": "Vào trò chuyện",
        "Live Chats": "Trò chuyện trên web",
        "Looking for help": "Khách cần hỗ trợ",
        "No tags found": "Không có nhãn nào",
        "Relevant to your expertise": "Hợp với chuyên môn của bạn",
        "Search or create new tags": "Tìm hoặc tạo nhãn mới",
        "Someone has already joined this conversation": "Đã có người vào cuộc trò chuyện này",
        "Tag has already been selected": "Nhãn này đã được chọn",
        "Unselect tag": "Bỏ nhãn",
        "View Contact": "Xem liên hệ",
        "Waiting for customer": "Đang chờ khách trả lời",
        "You have joined this live chat channel": "Bạn đã vào kênh trò chuyện này",
        "joined": "đã vào",
    },
}


# Ghi chú nhanh mẫu của Odoo (tiếng Anh) -> ghi chú hay dùng ở quán hủ tiếu
GHI_CHU_NHANH = {
    "Wait": "Ít bánh",
    "To Serve": "Không hành",
    "Emergency": "Không giá",
    "No Dressing": "Ít béo",
}


class IrHttp(models.AbstractModel):
    _inherit = "ir.http"

    @api.model
    def _get_translations_for_webclient(self, modules, lang):
        per_module, lang_params = super()._get_translations_for_webclient(modules, lang)
        if (lang or self.env.context.get("lang") or "").startswith("vi"):
            for module, terms in SUA_DICH_WEB.items():
                if module in per_module:
                    msgs = {m["id"]: m["string"] for m in per_module[module]["messages"]}
                    msgs.update(terms)
                    per_module[module] = {"messages": [{"id": k, "string": v} for k, v in msgs.items()]}
        return per_module, lang_params


class PosConfig(models.Model):
    _inherit = "pos.config"

    @api.model
    def _hutieu_viet_hoa(self):
        """Chạy mỗi lần cập nhật module (data/viet_hoa.xml)."""
        # Khách mặc định của module hóa đơn điện tử Viettel cho POS (gắn vào mọi đơn ở VN).
        khach = self.env.ref("l10n_vn_edi_viettel_pos.partner_walk_in_customer", raise_if_not_found=False)
        if khach and khach.name == "Walk-in Customer":
            khach.name = "Khách lẻ"
        # Chỉ đổi khi còn tên mẫu, để không ghi đè ghi chú quán đã tự sửa.
        ghi_chu = self.env["pos.note"].search([])
        ten = set(ghi_chu.mapped("name"))
        mau = ghi_chu.filtered(lambda n: n.name in GHI_CHU_NHANH and GHI_CHU_NHANH[n.name] not in ten)
        for note in mau:
            note.name = GHI_CHU_NHANH[note.name]
        if mau and "Mang về" not in ten:
            self.env["pos.note"].create({"name": "Mang về", "sequence": 5, "color": 5})
        # Nhãn trường / lựa chọn trong phần quản lý (bản dịch lưu trong CSDL).
        fields_ = self.env["ir.model.fields"]
        for model, name in (("pos.order", "course_ids"), ("pos.order.line", "course_id")):
            field = fields_._get(model, name)
            if field:
                field.update_field_translations("field_description", {"vi_VN": "Đợt món"})
        the_quay = self.env.ref("point_of_sale.view_pos_config_kanban", raise_if_not_found=False)
        if the_quay:
            the_quay.update_field_translations("arch_db", {"vi_VN": {
                "<span>%s</span>" % goc: "<span>%s</span>" % dich
                for goc, dich in (("Opening", "Tiền đầu ca"), ("Sold", "Đã bán"), ("Ongoing", "Đang chờ"))
            }})
        sel = self.env.ref("pos_restaurant.selection__pos_config__default_screen__register", raise_if_not_found=False)
        if sel:
            sel.update_field_translations("name", {"vi_VN": "Quầy"})
        # Lịch: "Available" (đang rảnh) bị dịch thành "Có hàng" / "Miễn phí".
        ranh = self.env.ref("calendar.selection__calendar_event__show_as__free", raise_if_not_found=False)
        if ranh:
            ranh.update_field_translations("name", {"vi_VN": "Rảnh"})
        loc = self.env.ref("calendar.view_calendar_event_search", raise_if_not_found=False)
        if loc:
            loc.update_field_translations("arch_db", {"vi_VN": {"Free": "Rảnh"}})
