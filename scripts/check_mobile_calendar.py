"""Lịch tháng/tuần và tên báo cáo trên app. Chạy bằng odoo shell trên bản sao, không lưu lại gì."""
import re

assert env.cr.dbname.startswith("hutieu_mobile_test_")
user = env["res.users"].search([("login", "=", "admin")], limit=1)
user.tz = "Asia/Ho_Chi_Minh"
ui = env["hutieu.mobile.ui"].with_user(user).with_context(lang="vi_VN", tz="Asia/Ho_Chi_Minh")
Event = env["calendar.event"].with_user(user)
partner = [(6, 0, user.partner_id.ids)]
Event.create([
    # 23:00 ngày 9 tới 01:00 ngày 10 giờ Việt Nam
    {"name": "Qua đêm", "start": "2027-03-09 16:00:00", "stop": "2027-03-09 18:00:00", "partner_ids": partner},
    # 00:30 ngày 1/3 giờ Việt Nam = 17:30 ngày 28/2 UTC
    {"name": "Đầu tháng", "start": "2027-02-28 17:30:00", "stop": "2027-02-28 18:00:00", "partner_ids": partner},
    {"name": "Tan ca nửa đêm", "start": "2027-03-15 14:00:00", "stop": "2027-03-15 17:00:00", "partner_ids": partner},
    {"name": "Nghỉ lễ", "allday": True, "start": "2027-03-20", "stop": "2027-03-21",
     "start_date": "2027-03-20", "stop_date": "2027-03-21", "partner_ids": partner},
    {"name": "Tháng sau", "start": "2027-03-31 17:00:00", "stop": "2027-03-31 18:00:00", "partner_ids": partner},
])
res = ui.mobile_calendar("calendar.event", "2027-03-01", "2027-04-01")
got = {e["name"]: (e["first"], e["last"], e["time"]) for e in res["events"]}
assert got == {
    "Qua đêm": ("2027-03-09", "2027-03-10", "23:00 – 01:00"),
    "Đầu tháng": ("2027-03-01", "2027-03-01", "00:30 – 01:00"),
    "Tan ca nửa đêm": ("2027-03-15", "2027-03-15", "21:00 – 00:00"),
    "Nghỉ lễ": ("2027-03-20", "2027-03-21", "Cả ngày"),
}, got
assert res["start_field"] == "start" and res["stop_field"] == "stop" and res["date_only"] is False, res
assert res["can_create"] is True

# Lọc như danh sách; lịch của dữ liệu chỉ có ngày bắt đầu
some = ui.mobile_calendar("calendar.event", "2027-03-01", "2027-04-01", filter_groups=[["[('name', '=', 'Nghỉ lễ')]"]])
assert [e["name"] for e in some["events"]] == ["Nghỉ lễ"], some
for action in env["ir.actions.act_window"].search([("view_mode", "like", "calendar")]):
    if action.res_model in env and env[action.res_model]._auto:
        try:
            with env.cr.savepoint():
                ui.mobile_calendar(action.res_model, "2026-12-01", "2027-01-01")
        except Exception as exc:
            raise AssertionError("%s (%s): %s" % (action.name, action.res_model, exc)) from exc

# Thêm lịch từ ngày đang chọn: biểu mẫu nhận đúng giờ bắt đầu và kết thúc
ctx = {"default_start": "2027-03-05 02:00:00", "default_stop": "2027-03-05 03:00:00"}
new = ui.mobile_read("calendar.event", context=ctx)["values"]
assert (str(new["start"]["raw"]), new["start"]["display"]) == ("2027-03-05 02:00:00", "05/03/2027 09:00"), new["start"]
assert new["partner_ids"]["count"] == 1, "Người tạo phải có sẵn trong danh sách tham dự"
made = Event.browse(ui.mobile_save("calendar.event", vals={"name": "Họp quán"}, context=ctx)["id"])
assert (str(made.start), str(made.stop)) == ("2027-03-05 02:00:00", "2027-03-05 03:00:00"), (made.start, made.stop)
assert made.partner_ids == user.partner_id

# Báo cáo tổng quan: không còn tên tiếng Anh
english = re.compile(r"\b(the|and|by|of|stats|current|previous|order|orders|product|products|total|amount|quantity|value|"
                     r"session|sale|table|country|overdue|billed|invoiced|budgets?|inventory|assets?|cash|bank|profit|"
                     r"balance|sheet|overview|logistics|credit|debit|guests|move|responsible|salesperson|income|payments?|receipts?)\b", re.I)
left = set()
for group in ui.mobile_dashboards():
    left |= {group["name"]} if english.search(group["name"]) else set()
    for dash in group["dashboards"]:
        data = ui.mobile_dashboard(dash["id"])
        names = [dash["name"], data["name"]]
        for block in data["blocks"]:
            names += [block["title"], *block.get("columns", [])]
        left |= {n for n in names if english.search(n)}
assert not left, sorted(left)
env["pos.config"]._hutieu_viet_hoa()
env.invalidate_all()
env.registry.clear_cache()
free = dict(env["calendar.event"]._fields["show_as"]._description_selection(env(context={"lang": "vi_VN"})))
assert free["free"] == "Rảnh", free
loc = env.ref("calendar.view_calendar_event_search").with_context(lang="vi_VN").arch_db
assert "Rảnh" in loc and "Miễn phí" not in loc, "bộ lọc lịch"
env.cr.rollback()
print("DAT: lich va ten bao cao")
