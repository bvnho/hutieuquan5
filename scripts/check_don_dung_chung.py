"""Đơn chưa thanh toán dùng chung giữa web và app. Chạy bằng odoo shell, không lưu gì vào dữ liệu."""
import json
from uuid import uuid4

from odoo.exceptions import UserError

env.cr.commit = lambda: None  # lỡ có chỗ commit thì cũng không ghi
ban_hang = env["res.users"].search([("login", "=", "quanly")], limit=1)
env = env(user=ban_hang.id, context={"lang": "vi_VN", "tz": "Asia/Ho_Chi_Minh"})
Pos = env["pos.order"]


def tu_choi(ham, *chu):
    """Phải bị từ chối, và không để lại thay đổi dở."""
    try:
        with env.cr.savepoint():
            ham()
    except UserError as loi:
        assert all(c in str(loi) for c in chu), str(loi)
        return
    raise AssertionError("Đáng lẽ phải từ chối")


config = env["pos.config"].search([("floor_ids", "!=", False), ("company_id", "=", env.company.id)], limit=1)
session = env["pos.session"].search([("config_id", "=", config.id), ("state", "!=", "closed")], limit=1)
if not session:
    Pos.hutieu_mobile_open(False, 0, config.id)
elif session.state == "opening_control":
    Pos.hutieu_mobile_open(session.id, 0)
session = env["pos.session"].search([("config_id", "=", config.id), ("state", "=", "opened")], limit=1)
session.order_ids.filtered(lambda o: o.state == "draft").write({"state": "cancel"})
quay = next(c for c in Pos.hutieu_mobile_counters() if c["id"] == session.id)
mon_an = [p for p in quay["products"] if p["category"] == "dish"]
to, to2 = mon_an[0], mon_an[-1]
them = next(p for p in quay["products"] if p["category"] == "topping")
nuoc = next(p for p in quay["products"] if p["category"] == "drink")
mat = next(m for m in quay["methods"] if m["cash"])
cac_ban = config.floor_ids.table_ids.filtered("active")
ban, ban2 = cac_ban[0], cac_ban[-1]


def dong(mon, qty=1, note="", toppings=(), uuid=None):
    return {"uuid": uuid or str(uuid4()), "id": mon["id"], "qty": qty, "price": mon["price"], "note": note,
            "toppings": list(toppings)}


def top(mon, qty=1):
    return {"uuid": str(uuid4()), "id": mon["id"], "qty": qty, "price": mon["price"]}


def luu(uuid, ban=False, **doi):
    return Pos.hutieu_mobile_save_order(session.id, uuid, table_id=ban and ban.id, changes=doi)


def dang_mo():
    return {d["uuid"]: d for d in Pos.hutieu_mobile_open_orders(session.id)}


# 1. App lưu đơn mới: Odoo có đơn nháp, web nhận được tin để hiện ngay
tin = []
goc = type(config)._notify
type(config)._notify = lambda self, *a, **k: tin.append(a)
don = str(uuid4())
d1 = dong(to, 2, "Ít hành", [top(them, 2)])
kq = luu(don, ban, guests=3, note="Khách vội", lines=[d1])
type(config)._notify = goc
o = Pos.search([("uuid", "=", don)])
tong = 2 * to["price"] + 2 * them["price"]
assert o.state == "draft" and o.table_id == ban and o.customer_count == 3 and o.general_customer_note == "Khách vội"
assert o.amount_total == tong and not o.payment_ids and not o.picking_ids
assert tin and tin[0][0] == "SYNCHRONISATION"
assert kq["order"]["uuid"] == don and kq["order"]["total"] == tong and kq["order"]["guests"] == 3
l = kq["order"]["lines"]
assert len(l) == 1 and l[0]["note"] == "Ít hành" and l[0]["toppings"][0]["qty"] == 2 and l[0]["total"] == tong

# 2. Gửi lại y hệt (mạng chập chờn): không nhân đôi món
luu(don, ban, guests=3, note="Khách vội", lines=[d1])
assert len(o.lines) == 2 and o.amount_total == tong and Pos.search_count([("table_id", "=", ban.id), ("state", "=", "draft")]) == 1

# 3. Máy khác thêm món vào cùng bàn bằng mã đơn khác: gộp vào đơn đang có
d2 = dong(nuoc, 1)
kq = luu(str(uuid4()), ban, lines=[d2])
assert kq["order"]["uuid"] == don and len(kq["order"]["lines"]) == 2
tong += nuoc["price"]
assert dang_mo()[don]["total"] == tong

# 4. Đổi số tô và bỏ món; món máy kia thêm vẫn còn
d1["qty"], d1["toppings"][0]["qty"] = 1, 1
luu(don, ban, lines=[d1])
tong -= to["price"] + them["price"]
assert o.amount_total == tong, (o.amount_total, tong)
dong_to = o.lines.filtered(lambda x: x.uuid == d1["uuid"])
assert dong_to.qty == 1 and abs(dong_to.hutieu_cost - dong_to.product_id.standard_price) < .001, "Giá vốn phải theo số tô mới"
ghi = o.write_date
luu(don, ban, note="Khách chờ")  # chỉ đổi ghi chú vẫn phải có mốc để web tải lại
assert o.general_customer_note == "Khách chờ" and o.customer_count == 3 and len(o.lines) == 3

# 5. Món đã gửi bếp từ web: app không giảm, không xóa; thêm thì được
o.last_order_preparation_change = json.dumps({"lines": {d1["uuid"]: {"uuid": d1["uuid"], "quantity": 1}}})
da_gui = lambda: next(x for x in dang_mo()[don]["lines"] if x["uuid"] == d1["uuid"])["sent"]
if not config.printer_ids:
    assert da_gui() == 0, "Không có máy in bếp thì nút trên web chỉ là lưu đơn"
    may_in = env["pos.printer"].sudo().create({"name": "Bếp thử", "company_id": env.company.id})
    env.cr.execute("INSERT INTO pos_config_printer_rel (config_id, printer_id) VALUES (%s, %s)", [config.id, may_in.id])
    config.invalidate_recordset()
assert da_gui() == 1
tu_choi(lambda: luu(don, ban, removed=[d1["uuid"]]), "bếp")
luu(don, ban, lines=[dict(d1, qty=2, toppings=[dict(d1["toppings"][0], qty=2)])])
tu_choi(lambda: luu(don, ban, lines=[dict(d1, qty=0)]))
tong += to["price"] + them["price"]
assert o.amount_total == tong

# 6. Web chia đợt món: món từ app phải vào đợt chưa gửi, không thì web không hiện
o.write({"course_ids": [(0, 0, {"index": 1, "fired": True})]})
o.lines.course_id = o.course_ids
d3 = dong(to2)
luu(don, ban, lines=[d3])
moi = o.lines.filtered(lambda x: x.uuid == d3["uuid"])
assert moi.course_id and not moi.course_id.fired and len(o.course_ids) == 2
tong += to2["price"]

# 7. Món web có giảm giá: hiện đúng tiền, app không sửa được
moi.discount = 10
moi.update(moi._compute_amount_line_all())
o._compute_prices()
tong = int(o.amount_total)
x = next(x for x in dang_mo()[don]["lines"] if x["uuid"] == d3["uuid"])
assert x["locked"] and x["total"] == moi.price_subtotal_incl
tu_choi(lambda: luu(don, ban, lines=[dict(d3, qty=2)]), "web")

# 8. Sai giá, sai món, bàn quầy khác
tu_choi(lambda: luu(str(uuid4()), ban2, lines=[dict(dong(to), price=1)]), "giá")
tu_choi(lambda: Pos.hutieu_mobile_save_order(session.id, str(uuid4()), table_id=10**9, changes={"lines": [dong(to)]}), "Bàn")

# 9. Tính tiền đơn dùng chung, kèm món vừa thêm chưa kịp lưu
d4 = dong(nuoc)
ma = str(uuid4())
tu_choi(lambda: Pos.hutieu_mobile_settle(session.id, don, {"lines": [d4]}, ma, tong, mat["id"], tong), "thay đổi")
assert len(o.lines) == 4
tong += nuoc["price"]
tra = lambda ma: Pos.hutieu_mobile_settle(session.id, don, {"lines": [d4]}, ma, tong, mat["id"], tong + 5000, table_id=ban.id)
bn = tra(ma)
assert o.state == "paid" and o.picking_ids and all(p.state == "done" for p in o.picking_ids)
assert bn["total"] == tong and bn["change"] == 5000 and o.amount_paid == tong
assert tra(ma)["id"] == bn["id"] and len(o.payment_ids) == 2, "Gửi lại không được thu tiền lần nữa"
tu_choi(lambda: tra(str(uuid4())), "đã được thanh toán")
assert don not in dang_mo()

# 10. Máy khác còn giữ đơn đã trả: báo đã đóng, không mở lại, không tạo đơn mới
assert luu(don, ban, lines=[dong(nuoc)]) == {"closed": "paid"}
assert luu(str(uuid4()), ban, lines=[d2]) == {"closed": "paid"}, "Món đã nằm trong đơn đã trả"
assert not Pos.search_count([("table_id", "=", ban.id), ("state", "=", "draft")])

# 11. Mang về: nhiều đơn cùng lúc, có tên để web hiện thành đơn riêng; xóa hết món thì hủy đơn
a, b = str(uuid4()), str(uuid4())
da = dong(to)
luu(a, lines=[da]), luu(b, lines=[dong(nuoc)])
assert {a, b} <= set(dang_mo()) and "Mang về" in dang_mo()[a]["table"]
assert Pos.search([("uuid", "=", a)]).floating_order_name
nhanh = Pos.search([("uuid", "=", a)])  # bán nhanh trên web chỉ đặt tên bằng số
ten_cu, nhanh.floating_order_name = nhanh.floating_order_name, "3001"
assert nhanh._mobile_table_name() == "Mang về 3001", nhanh._mobile_table_name()
nhanh.floating_order_name = ten_cu
assert Pos.hutieu_mobile_closing(session.id)["open"] == 2
assert luu(a, removed=[da["uuid"]]) == {"closed": "cancel"}
assert a not in dang_mo() and b in dang_mo()
assert luu(str(uuid4()), lines=[]) == {"closed": "cancel"}

# 12. Tính tiền ngay, chưa từng lưu (bán mang về nhanh)
c, dc = str(uuid4()), dong(to, 1, "", [top(them)])
gia = to["price"] + them["price"]
bn = Pos.hutieu_mobile_settle(session.id, c, {"lines": [dc]}, str(uuid4()), gia, mat["id"], gia)
assert bn["total"] == gia and bn["table"] == "Mang về" and Pos.browse(bn["id"]).state == "paid"

# 13. Không có quyền bán hàng thì không xem được
bep = env["res.users"].search([("login", "=", "bep")], limit=1)
if bep and not bep.has_group("point_of_sale.group_pos_user"):
    try:
        Pos.with_user(bep).hutieu_mobile_open_orders(session.id)
    except Exception as loi:
        assert type(loi).__name__ == "AccessError", loi
    else:
        raise AssertionError("Bếp không được xem đơn")
# 14. Đóng ca: còn đơn chưa trả thì không cho, đơn trống web để lại thì tự bỏ
Pos.create({"session_id": session.id, "table_id": ban.id, "amount_tax": 0, "amount_total": 0, "amount_paid": 0, "amount_return": 0})
tu_choi(lambda: Pos.hutieu_mobile_close(session.id, 0))
con = dang_mo()[b]
assert luu(b, removed=[x["uuid"] for x in con["lines"]]) == {"closed": "cancel"}
assert Pos.hutieu_mobile_close(session.id, Pos.hutieu_mobile_closing(session.id)["cash_expected"])["closed"]
env.cr.rollback()
print("DAT: đơn dùng chung")
