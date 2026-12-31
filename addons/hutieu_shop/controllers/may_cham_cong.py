from odoo.addons.hr_attendance.controllers.main import HrAttendance
from odoo.http import request, route


class MayChamCong(HrAttendance):
    @route()
    def manual_selection(self, token, employee_id, pin_code, latitude=False, longitude=False):
        """Quán bật PIN mà nhân viên chưa có PIN thì chưa chấm được. Odoo so hai ô trống với nhau nên cho qua."""
        cong_ty = self._get_company(token)
        if cong_ty and cong_ty.attendance_kiosk_use_pin and not request.env["hr.employee"].sudo().browse(employee_id).pin:
            return {}
        return super().manual_selection(token, employee_id, pin_code, latitude=latitude, longitude=longitude)
