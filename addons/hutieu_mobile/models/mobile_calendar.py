"""Lịch tháng/tuần cho app: đọc màn hình lịch của Odoo rồi trả sự kiện theo ngày, giờ của người dùng."""
from datetime import datetime, time, timedelta

import pytz

from odoo import api, fields, models
from odoo.exceptions import UserError
from odoo.fields import Domain

EVENT_LIMIT = 500


class HutieuMobileCalendar(models.AbstractModel):
    _inherit = "hutieu.mobile.ui"

    @api.model
    def mobile_calendar(self, model, start, stop, view_id=False, domain=None, filter_groups=None, context=None):
        """Sự kiện từ ngày [start] tới trước ngày [stop] (ngày theo giờ người dùng)."""
        arch, _meta = self._views(model, "calendar", view_id)
        Model = self.env[model].with_context(self._clean_context(self._merge(context)))
        first_name, last_name = arch.get("date_start"), arch.get("date_stop")
        delay_name, all_day_name = arch.get("date_delay"), arch.get("all_day")
        if first_name not in Model._fields:
            raise UserError("Dữ liệu này không có lịch.")
        date_only = Model._fields[first_name].type == "date"
        first_day, end_day = fields.Date.to_date(start), fields.Date.to_date(stop)
        if not first_day or not end_day or not 0 < (end_day - first_day).days <= 62:
            raise UserError("Khoảng ngày không hợp lệ.")

        tz = pytz.timezone(self.env.user.tz or "Asia/Ho_Chi_Minh")
        # Nới mỗi đầu một ngày vì sự kiện cả ngày không đổi múi giờ; lọc đúng ngày ở dưới.
        since = datetime.combine(first_day - timedelta(days=1), time.min)
        until = datetime.combine(end_day + timedelta(days=1), time.min)
        begins = Domain(first_name, "<", until) & Domain(first_name, "!=", False)
        if last_name in Model._fields:
            window = begins & (Domain(last_name, ">=", since)
                               | (Domain(last_name, "=", False) & Domain(first_name, ">=", since)))
        else:
            last_name = False
            # chỉ có thời lượng: xét cả việc bắt đầu trước đó tối đa một tháng
            window = begins & Domain(first_name, ">=", since - timedelta(days=31 if delay_name else 0))
        parts = [Domain(domain or []), window]
        for group in filter_groups or []:
            if group:
                parts.append(Domain.OR([Domain(self._eval(f, [], context=context)) for f in group]))

        def local(value):
            return pytz.utc.localize(value).astimezone(tz).replace(tzinfo=None)

        events = []
        records = Model.search(Domain.AND(parts), limit=EVENT_LIMIT + 1, order=f"{first_name}, id"
                               if Model._fields[first_name].store else None)
        for rec in records[:EVENT_LIMIT]:
            begin = rec[first_name]
            end = rec[last_name] if last_name else False
            if not end and delay_name in Model._fields and rec[delay_name] and not date_only:
                end = begin + timedelta(hours=rec[delay_name])
            all_day = date_only or bool(all_day_name in Model._fields and rec[all_day_name])
            if all_day:
                first = fields.Date.to_date(begin)
                last = max(fields.Date.to_date(end or begin), first)
                clock = "Cả ngày"
            else:
                begin = local(begin)
                end = max(local(fields.Datetime.to_datetime(end)), begin) if end else begin
                first = begin.date()
                # xong đúng nửa đêm thì không lấn sang ngày sau
                last = max((end - timedelta(minutes=1)).date(), first)
                clock = f"{begin:%H:%M}" + (f" – {end:%H:%M}" if end > begin else "")
            if last < first_day or first >= end_day:
                continue
            events.append({"id": rec.id, "name": rec.display_name or "", "first": str(first), "last": str(last),
                           "time": clock, "all_day": all_day})
        events.sort(key=lambda e: (e["first"], not e["all_day"], e["time"]))
        return {"events": events, "more": len(records) > EVENT_LIMIT, "date_only": date_only,
                "start_field": first_name, "stop_field": last_name or False,
                "can_create": arch.get("create") not in ("0", "false", "False") and Model.has_access("create")}
