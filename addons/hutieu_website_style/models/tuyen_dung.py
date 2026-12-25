"""Mô tả việc và quy trình mặc định cho tin tuyển dụng mới, thay cho mẫu công ty phần mềm của Odoo."""
from markupsafe import Markup

from odoo import models


class HrJob(models.Model):
    _inherit = "hr.job"

    def _get_default_website_description(self):
        return self._hutieu_mo_ta_viec(
            gioi_thieu="Viết vài câu về công việc này và người quán đang cần.",
            viec=["Việc thứ nhất", "Việc thứ hai", "Việc thứ ba"],
            can=["Đi làm đúng giờ", "Giữ vệ sinh an toàn thực phẩm"],
            uu_tien=["Từng làm ở quán ăn"],
        )

    def _get_default_job_details(self):
        return Markup(
            '<span class="text-muted small">Sau khi nộp đơn</span>'
            "<h6>Quán gọi điện hẹn gặp</h6>"
            "<h6>Trao đổi trực tiếp tại quán</h6>"
        )

    def _hutieu_mo_ta_viec(self, **noi_dung):
        return self.env["ir.qweb"]._render("hutieu_website_style.mo_ta_viec", noi_dung)
