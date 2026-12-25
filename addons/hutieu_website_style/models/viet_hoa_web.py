"""Đưa bản dịch trong ban_dich.py vào trang web: mẫu trang (QWeb), chữ trong JS, chữ trong Python và tên trang."""
import re

from odoo import api, models
from odoo.tools.misc import ReadonlyDict
from odoo.tools.translate import code_translations

from .ban_dich import BUOC_DAT_HANG, CHU_JS, CHU_PYTHON, CHU_TRANG, DIEU_KHOAN, TEN_TRANG

NGON_NGU = "vi_VN"
MODULE_WEB = sorted(set(CHU_TRANG) - {"*"})
THUOC_TINH = re.compile(r'(?<=\s)(placeholder|title|aria-label|alt)="([^"]*)"')


def _gon(chu):
    return re.sub(r"\s+", " ", chu).strip()


def dich_cau(goc, dang_dung, tu_dien):
    """Dịch một câu có thể chứa thẻ HTML. Chỉ đổi khi mọi đoạn chữ của câu đều có trong từ điển, nếu không giữ bản đang dùng."""
    ket_qua, co_doi = [], False
    for doan in re.split(r"(<[^>]+>)", goc):
        if doan.startswith("<"):
            moi = THUOC_TINH.sub(lambda m: '%s="%s"' % (m[1], tu_dien.get(_gon(m[2]), m[2])), doan)
            co_doi = co_doi or moi != doan
            ket_qua.append(moi)
            continue
        chu = _gon(doan)
        if not re.search(r"[A-Za-z]{2}", chu):
            ket_qua.append(doan)
        elif chu in tu_dien:
            dau, cuoi = re.match(r"\s*", doan)[0], re.search(r"\s*$", doan)[0]
            ket_qua.append(dau + tu_dien[chu] + cuoi)
            co_doi = True
        else:
            return dang_dung
    return "".join(ket_qua) if co_doi else dang_dung


class IrHttp(models.AbstractModel):
    _inherit = "ir.http"

    @api.model
    def _get_translations_for_webclient(self, modules, lang):
        per_module, lang_params = super()._get_translations_for_webclient(modules, lang)
        if (lang or self.env.context.get("lang") or "").startswith("vi"):
            for module, chu in CHU_JS.items():
                if module in per_module:
                    msgs = {m["id"]: m["string"] for m in per_module[module]["messages"]} | chu
                    per_module[module] = {"messages": [{"id": k, "string": v} for k, v in msgs.items()]}
        return per_module, lang_params


class Website(models.Model):
    _inherit = "website"

    def _register_hook(self):
        super()._register_hook()
        for module, chu in CHU_PYTHON.items():
            cu = code_translations.get_python_translations(module, NGON_NGU)
            code_translations.python_translations[(module, NGON_NGU)] = ReadonlyDict({**cu, **chu})

    def _hutieu_ten_trang(self, ten):
        """Tên trang bằng tiếng Việt cho thẻ trình duyệt."""
        if (self.env.lang or "").startswith("vi"):
            return TEN_TRANG.get(str(ten).strip(), ten)
        return ten

    @api.model
    def _hutieu_viet_hoa_web(self):
        """Chạy mỗi lần cập nhật module. Câu quán đã tự sửa trên trang thì chữ gốc khác đi nên không bị ghi đè."""
        if not self.env["res.lang"]._lang_get(NGON_NGU):
            return
        View = self.env["ir.ui.view"].with_context(active_test=False, lang=None)
        views = View.search([("type", "=", "qweb"), "|", *["|"] * (len(MODULE_WEB) - 2),
                             *[("key", "=like", m.replace("_", r"\_") + ".%") for m in MODULE_WEB]])
        for view in views:
            tu_dien = {**CHU_TRANG["*"], **CHU_TRANG[view.key.split(".")[0]]}
            doi = {}
            for dong in view.get_field_translations("arch_db", [NGON_NGU])[0]:
                dang_dung = dong["value"] or dong["source"]
                moi = dich_cau(dong["source"], dang_dung, tu_dien)
                if moi != dang_dung:
                    doi[dong["source"]] = moi
            if doi:
                view.update_field_translations("arch_db", {NGON_NGU: doi})
        # Nhãn các bước đặt hàng là dữ liệu, không nằm trong mẫu trang
        if "website.checkout.step" in self.env:
            for buoc in self.env["website.checkout.step"].with_context(lang=None).search([]):
                nhan = {o: BUOC_DAT_HANG[buoc[o]] for o in ("main_button_label", "back_button_label") if buoc[o] in BUOC_DAT_HANG}
                buoc.with_context(lang=NGON_NGU).write(nhan)

    @api.model
    def _hutieu_thay_dieu_khoan_mau(self):
        """Chỉ thay khi trang /terms vẫn là bản mẫu của Odoo."""
        if "terms_type" in self.env["res.company"]:
            for company in self.env["res.company"].with_context(lang=None).search([("terms_type", "=", "html")]):
                if "You should update this document" in (company.invoice_terms_html or ""):
                    for lang in (None, NGON_NGU):
                        company.with_context(lang=lang).invoice_terms_html = DIEU_KHOAN
        if "auth.oauth.provider" in self.env:
            for provider in self.env["auth.oauth.provider"].with_context(lang=None).search([("body", "=", "Sign in with Odoo.com")]):
                provider.with_context(lang=NGON_NGU).body = "Đăng nhập bằng Odoo.com"

    @api.model
    def _hutieu_don_chan_trang(self):
        """Chân trang mẫu: bỏ liên kết trống, thêm Tuyển dụng; chỉ hiện mạng xã hội đã khai báo trong Cài đặt Website."""
        views = self.env["ir.ui.view"].with_context(active_test=False, lang=None).search([
            ("key", "in", ("website.footer_custom", "website_hr_recruitment.job_right_side_bar"))])
        for view in views:
            goc = view.arch_db
            moi = re.sub(r'\s*<li><a href="#">[^<]*</a></li>', "", goc)
            if moi != goc and view.key == "website.footer_custom":
                moi = moi.replace('<li><a href="/contactus">', '<li><a href="/jobs">Jobs</a></li>\n<li><a href="/contactus">', 1)
            moi = re.sub(r'<a href="/website/social/(\w+)"', r'<a t-if="website.social_\1" href="/website/social/\1"', moi)
            moi = re.sub(r'\s*<a href="/" class="text-800"[^>]*>\s*<i class="fa fa-home[^>]*/>\s*</a>', "", moi)
            moi = moi.replace("/website_hr_recruitment/static/src/img/job_image_8.jpg", "/hutieu_website_style/static/src/to_hu_tieu.webp")
            if moi != goc:
                view.arch_db = moi
