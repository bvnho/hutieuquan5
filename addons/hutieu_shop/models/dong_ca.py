from odoo import models
from odoo.exceptions import UserError


class PosSession(models.Model):
    _inherit = "pos.session"

    def _hutieu_check_cash_note(self, notes):
        """Két lệch thì phải ghi lý do, để chủ quán đối chiếu được sau này."""
        self.ensure_one()
        lech = self.cash_register_difference
        if self.config_id.cash_control and not self.currency_id.is_zero(lech) and not str(notes or "").strip():
            raise UserError(f"Két đang {'thừa' if lech > 0 else 'thiếu'} {abs(lech):,.0f} ₫. ".replace(",", ".")
                            + "Hãy ghi chú lý do rồi đóng ca.")

    def update_closing_control_state_session(self, notes):
        self._hutieu_check_cash_note(notes)
        return super().update_closing_control_state_session(notes)
