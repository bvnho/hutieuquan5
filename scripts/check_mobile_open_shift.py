"""Mở ca mới từ app khi quầy không còn ca nào. Chạy bằng odoo shell trên bản sao, không lưu lại gì."""
from odoo.exceptions import AccessError, UserError

assert env.cr.dbname.startswith("hutieu_mobile_test_")


def pos_of(login):
    user = env["res.users"].search([("login", "=", login)], limit=1)
    return env["pos.order"].with_user(user).with_company(user.company_id)


pos = pos_of("quanly_q8")
config = env["pos.config"].search([("company_id", "=", pos.env.company.id)], limit=1)
assert not config.current_session_id, "Bản sao phải có quầy đã đóng ca"

# Quầy đã đóng ca vẫn hiện trên app để mở ca mới
counters = pos.hutieu_mobile_counters()
mine = [c for c in counters if c.get("config_id") == config.id]
assert len(mine) == 1, counters
assert mine[0]["state"] == "closed" and mine[0]["id"] is False and mine[0]["can_open"], mine
assert not env["pos.session"].search([("config_id", "=", config.id), ("state", "!=", "closed")]), "Xem danh sách không được tạo ca"

# Không mở được quầy của chi nhánh khác
other = env["pos.config"].search([("company_id", "!=", config.company_id.id)], limit=1)
try:
    with env.cr.savepoint():
        pos.hutieu_mobile_open(False, 500000, config_id=other.id)
except (UserError, AccessError):
    pass
else:
    raise AssertionError("Mở được quầy chi nhánh khác")

# Bếp không có quyền
try:
    with env.cr.savepoint():
        pos_of("bep").hutieu_mobile_open(False, 0, config_id=config.id)
except AccessError:
    pass
else:
    raise AssertionError("Bếp mở được ca")

assert pos.hutieu_mobile_open(False, 500000, config_id=config.id) is True
session = env["pos.session"].search([("config_id", "=", config.id), ("state", "=", "opened")])
assert len(session) == 1 and session.cash_register_balance_start == 500000, session
assert session.user_id == pos.env.user
now = [c for c in pos.hutieu_mobile_counters() if c["config_id"] == config.id]
assert len(now) == 1 and now[0]["id"] == session.id and now[0]["state"] == "opened" and now[0]["products"], now

# Hai máy cùng bấm: máy sau không tạo thêm ca
try:
    with env.cr.savepoint():
        pos.hutieu_mobile_open(False, 1, config_id=config.id)
except UserError:
    pass
else:
    raise AssertionError("Mở được hai ca trên một quầy")
env.cr.rollback()
print("DAT: mo ca moi tu app, da hoan tac")
