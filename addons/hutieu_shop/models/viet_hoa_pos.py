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
        sel = self.env.ref("pos_restaurant.selection__pos_config__default_screen__register", raise_if_not_found=False)
        if sel:
            sel.update_field_translations("name", {"vi_VN": "Quầy"})
