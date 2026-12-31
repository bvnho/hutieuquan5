from odoo import api, models


class ResUsers(models.Model):
    _inherit = "res.users"

    @api.depends("create_date")
    def _compute_tour_enabled(self):
        # Tắt tour hướng dẫn (giọt màu tím web_tour) mặc định cho tài khoản quản trị mới.
        if "tour_enabled" not in self._fields:
            return
        for user in self:
            user.tour_enabled = False
