"""Nút Mở máy chấm công: nhiều chi nhánh thì hỏi, một chi nhánh thì mở thẳng. Chạy bằng odoo shell, không lưu lại gì."""
from odoo.exceptions import AccessError, UserError

nut = env.ref("hutieu_shop.action_hutieu_open_kiosk")
Cty = env["res.company"]
me = Cty.search([("child_ids", "!=", False)], limit=1)
q5, q8 = me.child_ids.sorted("id")[:2]


def bam(login, cong_ty):
    user = env["res.users"].search([("login", "=", login)], limit=1)
    e = env(user=user.id, context={"lang": "vi_VN", "allowed_company_ids": cong_ty.ids})
    return e, e["ir.actions.server"].browse(nut.id).run()


# Quản lý một chi nhánh: mở thẳng máy của chi nhánh đó
_, kq = bam("quanly_q8", q8)
assert kq["type"] == "ir.actions.act_url" and kq["url"].endswith(q8.attendance_kiosk_key), kq["type"]

# Quản lý cả công ty mẹ lẫn đúng một chi nhánh: vẫn mở thẳng chi nhánh, không mở máy của công ty mẹ
quanly = env["res.users"].search([("login", "=", "quanly")], limit=1)
quanly.company_ids = me | q5
_, kq = bam("quanly", me | q5)
assert kq["type"] == "ir.actions.act_url" and kq["url"].endswith(q5.attendance_kiosk_key), kq["type"]

# Quản lý nhiều chi nhánh: hỏi, chỉ đưa ra chi nhánh, chọn đâu mở đó
e, kq = bam("admin", me | q5 | q8)
assert kq["type"] == "ir.actions.act_window" and kq["target"] == "new", kq
hop = e[kq["res_model"]].create({})
assert hop.chi_nhanh_ids == me.child_ids.with_env(e) and hop.company_id in hop.chi_nhanh_ids, hop.chi_nhanh_ids
hop.company_id = q8
kq2 = hop.mo_may()
assert kq2["type"] == "ir.actions.act_url" and kq2["url"].endswith(q8.attendance_kiosk_key)

# Đang đứng ở chi nhánh nào thì chọn sẵn chi nhánh đó
e, kq = bam("admin", q8)
assert e[kq["res_model"]].create({}).company_id == q8

# Không mở được máy của nơi mình không quản lý; bếp không có quyền
hop = e[kq["res_model"]].create({})
hop.company_id = me
try:
    hop.mo_may()
except UserError:
    pass
else:
    raise AssertionError("Mở được máy của công ty mẹ")
try:
    bam("bep", q5)
except AccessError:
    pass
else:
    raise AssertionError("Bếp mở được máy chấm công chung")

# App: vẫn ra màn hình máy chấm công native, không hiện hộp chọn của web
for login, cty in (("admin", me | q5 | q8), ("quanly_q8", q8)):
    user = env["res.users"].search([("login", "=", login)], limit=1)
    r = env(user=user.id, context={"lang": "vi_VN", "allowed_company_ids": cty.ids})["hutieu.mobile.ui"].mobile_action(nut.id)
    assert r.get("type") == "native" and r.get("screen") == "kiosk", r

env.cr.rollback()
print("KQ DAT: nút Mở máy chấm công")
