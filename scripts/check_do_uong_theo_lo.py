"""App bán được đồ uống theo dõi lô, khi còn hàng lẫn khi kho đang âm. Chạy bằng odoo shell trên bản sao, không lưu gì."""
from uuid import uuid4

quanly = env["res.users"].search([("login", "=", "quanly")])
cong_ty = quanly.company_id
P = env["pos.order"].with_user(quanly).with_context(allowed_company_ids=[cong_ty.id], lang="vi_VN")
quay = env["pos.config"].search([("company_id", "=", cong_ty.id)], limit=1)
if not quay.current_session_id:
    quay.with_user(quanly).with_context(allowed_company_ids=[cong_ty.id]).open_ui()
q = P.hutieu_mobile_counters()[0]
if q["state"] == "opening_control":
    P.hutieu_mobile_open(q["id"], 0)
    q = P.hutieu_mobile_counters()[0]
tien = next(m for m in q["methods"] if m["cash"])
kho = quay.picking_type_id.default_location_src_id
co_lo = env["product.product"].browse([p["id"] for p in q["products"]]).filtered(lambda p: p.tracking == "lot")
dang_ban = env["product.product"].search([("hutieu_type", "=", "drink"), ("tracking", "=", "lot"), ("available_in_pos", "=", True)])
assert dang_ban and dang_ban <= co_lo, "thiếu trên app: %s" % (dang_ban - co_lo).mapped("name")
for sp in dang_ban:
    for con_hang in (False, True):
        lo = env["stock.lot"]
        if con_hang:
            lo = env["stock.lot"]._hutieu_auto_lot(sp)
            env["stock.quant"]._update_available_quantity(sp, kho, 100, lot_id=lo)
        gia = int(sp.lst_price)
        don = P.hutieu_mobile_checkout(q["id"], str(uuid4()), [{"id": sp.id, "qty": 2, "price": gia}], tien["id"], gia * 2)
        phieu = env["pos.order"].browse(don["id"]).picking_ids
        assert phieu and set(phieu.mapped("state")) == {"done"}, phieu.mapped("state")
        assert sum(phieu.move_line_ids.mapped("quantity")) == 2
        if con_hang:
            assert phieu.move_line_ids.lot_id == lo, "không trừ đúng lô còn hạn"
        print("ĐẠT ", sp.name, "còn hàng" if con_hang else "kho hiện tại")
env.cr.rollback()
