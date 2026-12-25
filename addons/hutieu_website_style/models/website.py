"""Logo và biểu tượng tab của website mặc định là của quán, thay cho "Your Logo" và biểu tượng Odoo."""
import base64

from odoo import api, fields, models
from odoo.tools import file_open
from odoo.tools.image import image_process


def _tep(duong_dan):
    with file_open(duong_dan, "rb") as f:
        return f.read()


class Website(models.Model):
    _inherit = "website"

    def _default_logo(self):
        return base64.b64encode(_tep("hutieu_shop/static/img/hutieu_quan5.png"))

    def _default_favicon(self):
        return base64.b64encode(self._ico(_tep("hutieu_shop/static/description/icon.png")))

    logo = fields.Binary(default=_default_logo)
    favicon = fields.Binary(default=_default_favicon)

    @staticmethod
    def _ico(anh):
        return image_process(anh, size=(256, 256), crop="center", output_format="ICO")

    @api.model
    def _hutieu_thay_logo_mau(self):
        """Chạy mỗi lần cập nhật module. Chỉ thay ảnh mẫu của Odoo, không đụng ảnh quán đã tự tải lên."""
        logo_mau = _tep("website/static/src/img/website_logo.svg")
        ico_mau = _tep("web/static/img/favicon.ico")
        for website in self.search([]):
            if not website.logo or base64.b64decode(website.logo) == logo_mau:
                website.logo = self._default_logo()
            if not website.favicon or base64.b64decode(website.favicon) in (ico_mau, self._ico(ico_mau)):
                website.favicon = self._default_favicon()
