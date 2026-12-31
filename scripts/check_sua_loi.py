"""Các lỗi tìm ra khi kiểm thử (tai-lieu/4). Chạy bằng odoo shell, không lưu gì vào dữ liệu.

Mỗi mục là một ca trong tài liệu Kiểm thử, hỏng mục nào chỉ báo mục đó.
"""
import contextlib
import traceback
from datetime import datetime, timedelta
from unittest.mock import patch
from uuid import uuid4

from odoo import fields
from odoo.exceptions import AccessError, UserError, ValidationError

env.cr.commit = lambda: None  # lỡ có chỗ commit thì cũng không ghi
VI = {"lang": "vi_VN", "tz": "Asia/Ho_Chi_Minh"}
Users = env["res.users"]
quan_ly = Users.search([("login", "=", "quanly")], limit=1)
bep = Users.search([("login", "=", "bep")], limit=1)
cong_ty = quan_ly.company_id
thu_ngan = Users.with_context(no_reset_password=True).create({
    "name": "Thu ngân thử", "login": "thu_ngan_thu", "company_id": cong_ty.id, "company_ids": [(6, 0, cong_ty.ids)],
    "group_ids": [(6, 0, [env.ref("base.group_user").id, env.ref("hutieu_shop.group_hutieu_cashier").id])], **VI})
env["hr.employee"].create({"name": thu_ngan.name, "user_id": thu_ngan.id, "company_id": cong_ty.id})
nv_bep = env["hr.employee"].search([("user_id", "=", bep.id), ("company_id", "=", cong_ty.id)], limit=1)


def vai(user, model):
    return env(user=user.id, context=dict(VI, allowed_company_ids=user.company_id.ids))[model]


def tu_choi(ham, *chu, loai=(UserError, AccessError, ValidationError)):
    """Phải bị từ chối, và không để lại thay đổi dở."""
    try:
        with env.cr.savepoint():
            ham()
    except loai as loi:
        assert all(c in str(loi) for c in chu), f"Từ chối nhưng báo khác: {loi}"
        return
    raise AssertionError("Đáng lẽ phải từ chối")


Pos = vai(quan_ly, "pos.order")
config = Pos.env["pos.config"].search([("floor_ids", "!=", False)], limit=1)
ca = Pos.env["pos.session"].search([("config_id", "=", config.id), ("state", "!=", "closed")], limit=1)
if not ca:
    Pos.hutieu_mobile_open(False, 0, config.id)
elif ca.state == "opening_control":
    Pos.hutieu_mobile_open(ca.id, 0)
ca = Pos.env["pos.session"].search([("config_id", "=", config.id), ("state", "=", "opened")], limit=1)
ca.order_ids.filtered(lambda o: o.state == "draft").write({"state": "cancel"})
quay = next(c for c in Pos.hutieu_mobile_counters() if c["id"] == ca.id)
mon = {loai: [p for p in quay["products"] if p["category"] == loai] for loai in ("dish", "topping", "drink")}
tien_mat = next(m for m in quay["methods"] if m["cash"])
ban = config.floor_ids.table_ids.filtered("active")[0]
to, nuoc = mon["dish"][0], mon["drink"][0]
cung_gia = next(p for p in mon["dish"][1:] if p["price"] == to["price"])


def dong(m, qty=1, toppings=()):
    return {"uuid": str(uuid4()), "id": m["id"], "qty": qty, "price": m["price"], "note": "", "toppings": list(toppings)}


def luu(uuid, pos=Pos, ban=ban, **doi):
    return pos.hutieu_mobile_save_order(ca.id, uuid, table_id=ban and ban.id, changes=doi)


def thay(*rows):
    """Những gì thu ngân đang nhìn thấy trong giỏ, app gửi kèm khi thu tiền."""
    return {r["uuid"]: [r["id"], r["qty"], r["price"]] for d in rows for r in [d, *d["toppings"]]}


def thu(uuid, tong, pos=Pos, ban=ban, **doi):
    return pos.hutieu_mobile_settle(ca.id, uuid, doi, str(uuid4()), tong, tien_mat["id"], tong, table_id=ban and ban.id)


def tt_007():
    don, cu, moi = str(uuid4()), dong(to), dong(cung_gia)
    luu(don, lines=[cu])
    luu(don, removed=[cu["uuid"]], lines=[moi])  # máy khác đổi sang món cùng giá
    tu_choi(lambda: thu(don, to["price"], seen=thay(cu)), "thay đổi")
    assert Pos.search([("uuid", "=", don)]).state == "draft"
    t = {"uuid": str(uuid4()), **{k: mon["topping"][0][k] for k in ("id", "price")}, "qty": 2}
    them = dong(nuoc, 2, [])
    moi2 = dict(moi, qty=2, toppings=[t])
    tong = 2 * moi["price"] + 2 * t["price"] + 2 * nuoc["price"]
    bn = thu(don, tong, lines=[moi2, them], seen=thay(moi2, them))  # đúng những gì đang thấy thì thu bình thường
    assert bn["total"] == tong
    don = str(uuid4())
    luu(don, lines=[dong(nuoc)])
    assert thu(don, nuoc["price"])["total"] == nuoc["price"], "App bản cũ không gửi kèm thì vẫn thu được"


def hm_005():
    don, a, b = str(uuid4()), dong(to), dong(nuoc)
    luu(don, vai(thu_ngan, "pos.order"), lines=[a, b])
    o = Pos.search([("uuid", "=", don)])
    luu(don, lines=[c := dong(cung_gia)])
    tu_choi(lambda: luu(don, removed=[a["uuid"], b["uuid"]], cancel_reason="Khách đổi ý"), "máy khác")
    assert o.state == "draft" and len(o.lines) == 3, "Máy khác vừa thêm món thì chưa hủy"
    kq = luu(don, vai(thu_ngan, "pos.order"), removed=[x["uuid"] for x in (a, b, c)], cancel_reason="Khách đổi ý")
    assert kq == {"closed": "cancel"} and o.state == "cancel"
    assert len(o.lines) == 3 and o.amount_total == a["price"] + b["price"] + c["price"], "Phải giữ lại món đã hủy"
    assert o.hutieu_cancel_reason == "Khách đổi ý" and o.hutieu_cancel_by == thu_ngan.name and o.hutieu_cancel_date
    assert luu(don, removed=[a["uuid"]], cancel_reason="Khách đổi ý") == {"closed": "cancel"}, "Gửi lại khi mạng chập chờn"
    don, a = str(uuid4()), dong(to)  # app bản cũ không hỏi lý do: vẫn hủy được nhưng phải còn dấu vết
    luu(don, lines=[a])
    assert luu(don, removed=[a["uuid"]]) == {"closed": "cancel"}
    o = Pos.search([("uuid", "=", don)])
    assert o.lines and "không ghi lý do" in o.hutieu_cancel_reason.lower()
    don, a = str(uuid4()), dong(to)  # hủy trên web
    luu(don, lines=[a])
    o = Pos.search([("uuid", "=", don)])
    o.hutieu_cancel_note("Ghi nhầm", "Lan")
    # quầy web gửi lại cả đơn ngay trước khi hủy, trong đó lý do còn trống
    Pos.sync_from_ui([{"id": o.id, "uuid": don, "session_id": ca.id, "state": "draft", "company_id": cong_ty.id, "table_id": ban.id,
                       "user_id": quan_ly.id, "amount_total": o.amount_total, "amount_paid": 0, "amount_return": 0, "amount_tax": 0,
                       "lines": [], "payment_ids": [], "hutieu_cancel_reason": False, "hutieu_cancel_by": False, "hutieu_cancel_date": False}])
    o.action_pos_order_cancel()
    assert (o.state, o.hutieu_cancel_reason, o.hutieu_cancel_by) == ("cancel", "Ghi nhầm", "Lan") and o.lines


def ca_007():
    phai_co = Pos.hutieu_mobile_closing(ca.id)["cash_expected"]
    tu_choi(lambda: Pos.hutieu_mobile_close(ca.id, phai_co + 10000, "  "), "ghi chú")
    assert ca.state == "opened"
    with env.cr.savepoint() as sp:
        assert Pos.hutieu_mobile_close(ca.id, phai_co + 10000, "Khách cho thêm")["closed"]
        assert "Khách cho thêm" in ca.closing_notes
        sp.rollback()
    env.invalidate_all()
    with env.cr.savepoint() as sp:
        assert Pos.hutieu_mobile_close(ca.id, phai_co)["closed"], "Đủ tiền thì không cần ghi chú"
        sp.rollback()
    env.invalidate_all()
    ca.post_closing_cash_details(phai_co + 10000)  # đường đóng ca của web
    tu_choi(lambda: ca.update_closing_control_state_session(""), "ghi chú")


def noi_moi():
    noi = vai(bep, "hutieu.broth.batch").create({"qty_planned": 10})
    noi.action_load_bom()
    return noi


def nl_008():
    noi = noi_moi()
    assert noi.line_ids and not noi.qty_cooked, "Chưa đo mà đã điền số lít"
    tu_choi(noi.action_done, "số lít")
    noi.qty_cooked = 9.5
    noi.action_done()
    assert noi.state == "done"


def nl_007():
    noi, nhap = noi_moi(), noi_moi()
    noi.qty_cooked = 10
    mon_an = noi.line_ids[0].product_id.sudo().with_company(cong_ty)
    mon_an.standard_price = 60000
    noi.action_done()
    mon_an.env.flush_all()
    cu, cu_lit, cu_nhap = noi.sudo().cost_total, noi.sudo().cost_per_unit, nhap.sudo().cost_total
    assert cu > 0 and abs(cu_lit - cu / 10) <= 1, (cu, cu_lit)
    mon_an.standard_price = 120000
    mon_an.env.flush_all()
    env.invalidate_all()
    assert (noi.sudo().cost_total, noi.sudo().cost_per_unit) == (cu, cu_lit), (cu, noi.sudo().cost_total)
    assert nhap.sudo().cost_total > cu_nhap, "Nồi chưa nấu vẫn tính theo giá mới"


def nv_003():
    Ui, nv = vai(quan_ly, "hutieu.mobile.ui"), nv_bep
    cong_ty.attendance_kiosk_use_pin = True
    nv.pin = False
    env.flush_all()
    tu_choi(lambda: Ui.mobile_kiosk_check(nv.id), "PIN")
    tu_choi(lambda: Ui.mobile_kiosk_check(nv.id, "1111"), "PIN")
    nv.pin = "4321"
    tu_choi(lambda: Ui.mobile_kiosk_check(nv.id, "1111"), "PIN")
    truoc = nv.attendance_state
    Ui.mobile_kiosk_check(nv.id, "4321")
    assert nv.attendance_state != truoc
    cong_ty.attendance_kiosk_use_pin, nv.pin = False, False
    Ui.mobile_kiosk_check(nv.id)  # quán không bật PIN thì vẫn chạm là chấm


def nv_003_web():
    from odoo.addons.hr_attendance.controllers.main import HrAttendance
    from odoo.http import Controller
    lop = next((c for c in HrAttendance.__subclasses__() if c.__module__.startswith("odoo.addons.hutieu_shop")), HrAttendance)
    nv = nv_bep
    cong_ty.attendance_kiosk_use_pin, nv.pin = True, False
    truoc = nv.attendance_state

    class YeuCau:
        env = globals()["env"](user=env.ref("base.public_user").id)
    import sys
    noi_goi = {f"{m}.request" for m in ("odoo.addons.hr_attendance.controllers.main", lop.__module__) if hasattr(sys.modules[m], "request")}
    with contextlib.ExitStack() as gia:
        for cho in noi_goi:
            gia.enter_context(patch(cho, YeuCau))
        gia.enter_context(patch.object(HrAttendance, "_get_geoip_response", staticmethod(lambda *a, **k: {"mode": "kiosk"})))
        cham = lambda ma: getattr(lop.manual_selection, "original_endpoint", lop.manual_selection)(lop(), cong_ty.attendance_kiosk_key, nv.id, ma)
        kq = cham(False)
    assert not kq and nv.attendance_state == truoc, "Máy chấm công web nhận người chưa có PIN"


def luong():
    nv = nv_bep
    ql = quan_ly
    Ca = vai(ql, "hutieu.shift")
    CauTruc = vai(ql, "hr.payroll.structure")
    assert CauTruc.search_count([]), "TC_LG_007: quản lý chi nhánh không thấy cấu trúc lương"
    ct = CauTruc.search([], limit=1)
    assert ct.company_id != cong_ty and ct.rule_ids and ct.get_all_rules().category_id.mapped("name")
    if ct.sudo(False).has_access("write"):
        raise AssertionError("Chi nhánh không được sửa cấu trúc lương dùng chung")
    bat_dau = datetime(2026, 8, 3, 1)
    c = Ca.create({"name": "Ca thử", "employee_id": nv.id, "start_at": bat_dau, "end_at": bat_dau + timedelta(hours=4),
                   "pay_mode": "hourly", "pay_rate": 30000})
    c.action_publish()
    env["hr.attendance"].create({"employee_id": nv.id, "check_in": bat_dau, "check_out": bat_dau + timedelta(hours=4)})
    c.action_complete()
    xem = c.payroll_preview()
    assert xem["ready"], xem
    kq = c.prepare_shift_slip(xem["revision"])
    assert kq["state"] == "verify" and kq["amount"] == 120000, kq
    phieu = vai(ql, "hr.payslip").search([("employee_id", "=", nv.id), ("by_shift", "=", True)])
    assert phieu.company_id == cong_ty and phieu.get_salary_line_total("BASIC") == 120000, phieu.line_ids.mapped(lambda l: (l.code, l.total))
    phieu.action_payslip_done()
    but_toan = phieu.move_id.sudo()
    assert phieu.state == "done" and but_toan.company_id == cong_ty and "3341" in but_toan.line_ids.account_id.mapped("code"), but_toan
    thang = vai(ql, "hr.payslip").create({
        "employee_id": nv.id, "date_from": fields.Date.to_date("2026-09-01"), "date_to": fields.Date.to_date("2026-09-30"),
        "contract_id": nv.version_id.id, "struct_id": ct.id})
    thang.compute_sheet()
    assert thang.get_salary_line_total("BASIC") == nv.version_id.wage


CHI_PHI = {
    "product.template": ["standard_price"], "product.product": ["standard_price", "avg_cost", "total_value"],
    "product.supplierinfo": ["price"], "stock.move": ["price_unit", "value", "standard_price", "remaining_value"],
    "stock.lot": ["standard_price", "avg_cost", "total_value"],
    "pos.order": ["margin", "margin_percent"], "pos.order.line": ["total_cost", "margin", "margin_percent", "hutieu_cost"],
    "report.pos.order": ["margin"],
    "purchase.order": ["amount_total"], "purchase.order.line": ["price_unit", "price_subtotal"],
}


def pq_004():
    lo = []
    for user in (thu_ngan, bep):
        for model, o in CHI_PHI.items():
            M = vai(user, model)
            if not M.has_access("read"):
                continue
            hien = set(M.fields_get(o))
            lo += [f"{user.login} fields_get {model}.{f}" for f in hien]
            for f in o:
                for cach, ham in {
                    "read": lambda: M.search([], limit=1).read([f]),
                    "search_read": lambda: M.search_read([], [f], limit=1),
                    "web_read": lambda: M.search([], limit=1).web_read({f: {}}),
                    "nhóm": lambda: M._fields[f].store and M.formatted_read_group([], [], [f"{f}:sum"]) or tu_choi_gia(),
                    "lọc": lambda: M._fields[f]._description_searchable and M.search([(f, ">", 1)]) is not None or tu_choi_gia(),
                    "giả ngữ cảnh": lambda: M.with_context(hutieu_noi_bo=True, noi_bo=True).search([], limit=1).read([f]),
                }.items():
                    try:
                        with env.cr.savepoint():
                            ham()
                        lo.append(f"{user.login} {cach} {model}.{f}")
                    except AccessError:
                        pass
                    except Exception as loi:
                        lo.append(f"{user.login} {cach} {model}.{f} ({type(loi).__name__})")
            try:
                ket = M.onchange({}, [], {o[0]: {}})
                if o[0] in (ket.get("value") or {}):
                    lo.append(f"{user.login} onchange {model}.{o[0]}")
            except AccessError:
                pass
        for model, kieu in (("product.template", "form"), ("product.template", "list"), ("product.product", "list"),
                            ("product.product", "form"), ("stock.move", "list"), ("pos.order", "form")):
            M = vai(user, model)
            if M.has_access("read"):
                arch = M.get_view(view_type=kieu)["arch"]
                lo += [f"{user.login} màn hình {kieu} {model}.{f}" for f in ("standard_price", "avg_cost", "margin", "total_cost", "hutieu_cost")
                       if f'name="{f}"' in arch or f'for="{f}"' in arch]
    assert not lo, f"{len(lo)} chỗ còn lộ: " + "; ".join(lo[:12])
    ql = vai(quan_ly, "product.template").search([("hutieu_type", "=", "ingredient")], limit=1)
    assert "standard_price" in ql.read(["standard_price"])[0] and 'name="standard_price"' in ql.get_view(view_type="form")["arch"]


def tu_choi_gia():
    raise AccessError("không áp dụng")


def canh_thu_ngan():
    """Chặn giá vốn không được làm hỏng việc bán: app, web, xem lại đơn."""
    P = vai(thu_ngan, "pos.order")
    don, d = str(uuid4()), dong(to)
    env.invalidate_all()
    luu(don, P, lines=[d])
    env.invalidate_all()
    d["qty"] = 2
    bn = thu(don, 2 * to["price"], P, lines=[d], seen=thay(d))
    o = env["pos.order"].browse(bn["id"])
    gia = o.lines.product_id.with_company(cong_ty).standard_price
    assert o.state == "paid" and abs(o.lines.hutieu_cost - 2 * gia) < 1 and o.lines.is_total_cost_computed
    env.invalidate_all()
    assert P.hutieu_mobile_orders()["count"]
    # quầy trên web: nạp dữ liệu, gửi đơn đã trả
    S = vai(thu_ngan, "pos.session").browse(ca.id)
    env.invalidate_all()
    du_lieu = S.load_data([])
    sp = du_lieu["product.template"]
    assert sp and not any(p.get("standard_price") for p in sp + du_lieu["product.product"])
    tong, ma = to["price"], str(uuid4())
    goi = {"uuid": ma, "session_id": ca.id, "company_id": cong_ty.id, "user_id": thu_ngan.id, "state": "paid", "to_invoice": False,
           "date_order": fields.Datetime.to_string(fields.Datetime.now()), "access_token": str(uuid4()),
           "amount_paid": tong, "amount_return": 0, "amount_tax": 0, "amount_total": tong, "sequence_number": 1, "partner_id": False,
           "lines": [[0, 0, {"uuid": str(uuid4()), "product_id": to["id"], "qty": 1, "price_unit": tong, "discount": 0,
                              "price_subtotal": tong, "price_subtotal_incl": tong, "tax_ids": [[6, 0, []]], "pack_lot_ids": []}]],
           "payment_ids": [[0, 0, {"uuid": str(uuid4()), "amount": tong, "payment_method_id": tien_mat["id"], "name": "x"}]]}
    env.invalidate_all()
    ra = P.sync_from_ui([goi])
    web = env["pos.order"].search([("uuid", "=", ma)])
    assert web.state == "paid" and web.lines.is_total_cost_computed and ra["pos.order"]
    for ten in ("total_cost", "margin", "hutieu_cost"):
        assert not any(l.get(ten) for l in ra["pos.order.line"]), ten


def canh_bep():
    """Bếp vẫn xem tồn, kiểm đếm, nhận hàng, nấu nồi được, và giá trị kho vẫn tính đúng."""
    env.invalidate_all()
    nl = vai(bep, "product.template").search([("hutieu_type", "=", "ingredient")])
    assert nl.mapped("qty_available") is not None and nl[0].get_view(view_type="form")
    Ui = vai(bep, "hutieu.mobile.ui")
    for kieu in ("list", "form"):
        assert Ui.mobile_view("product.template", kieu)
    assert Ui.mobile_list("product.template", [("hutieu_type", "=", "ingredient")])
    sp = nl[0].product_variant_id.with_company(cong_ty)
    sp.sudo().standard_price = 50000
    kho = env["stock.warehouse"].search([("company_id", "=", cong_ty.id)], limit=1)
    env.invalidate_all()
    Quant = vai(bep, "stock.quant").with_context(inventory_mode=True)
    q = Quant.create({"product_id": sp.id, "location_id": kho.lot_stock_id.id, "inventory_quantity": 77})
    q.action_apply_inventory()
    env.invalidate_all()
    assert abs(sp.with_context(warehouse_id=kho.id).qty_available - 77) < .01
    p = vai(bep, "stock.picking").create({
        "picking_type_id": kho.in_type_id.id, "location_id": env.ref("stock.stock_location_suppliers").id,
        "location_dest_id": kho.lot_stock_id.id,
        "move_ids": [(0, 0, {"product_id": sp.id, "product_uom_qty": 3, "product_uom": sp.uom_id.id,
                              "location_id": env.ref("stock.stock_location_suppliers").id, "location_dest_id": kho.lot_stock_id.id})]})
    p.action_confirm()
    env.invalidate_all()
    p.move_ids.quantity = 3
    if sp.tracking == "lot":  # nguyên liệu theo dõi lô, hạn dùng: nhập kho phải ghi số lô
        p.move_ids.move_line_ids.lot_name = "THU-LO-1"
    p.move_ids.picked = True
    hoi = p.button_validate()
    if isinstance(hoi, dict) and hoi.get("res_model") == "expiry.picking.confirmation":  # lô tới ngày loại bỏ: Odoo hỏi lại
        vai(bep, "expiry.picking.confirmation").with_context(hoi["context"]).create({}).process()
    assert p.state == "done" and abs(p.move_ids.sudo().value - 150000) < 1, p.move_ids.sudo().value
    env.invalidate_all()
    assert vai(bep, "stock.quant").search([("product_id", "=", sp.id)]).mapped("quantity")


env.flush_all()  # phần chuẩn bị phải nằm trong dữ liệu trước khi từng mục quay lui
hong, DAU_VET = 0, False
for ten, ham in [("TC_TT_007 thu tiền khi món bị đổi", tt_007), ("TC_HM_005 lý do hủy đơn", hm_005), ("TC_CA_007 két lệch", ca_007),
                 ("TC_NL_008 số lít nấu được", nl_008), ("TC_NL_007 chi phí nồi đã nấu", nl_007),
                 ("TC_NV_003 PIN trên app", nv_003), ("TC_NV_003 PIN trên web", nv_003_web),
                 ("TC_LG_006, 007 lương chi nhánh", luong), ("TC_PQ_004 giá vốn", pq_004),
                 ("canh: thu ngân bán hàng", canh_thu_ngan), ("canh: bếp làm kho", canh_bep)]:
    sp = env.cr.savepoint(flush=False)
    try:
        ham()
        env.flush_all()
        print("DAT ", ten)
    except Exception as loi:
        hong += 1
        if DAU_VET:
            traceback.print_exc()
        dong_loi = traceback.extract_tb(loi.__traceback__)
        cho = next((f"dòng {t.lineno}" for t in reversed(dong_loi) if t.name == ham.__name__), "")
        print("HONG", ten, "|", cho, "|", type(loi).__name__, str(loi)[:600] or dong_loi[-1].line)
    finally:
        env.cr.precommit.clear()
        env.cr.postcommit.clear()
        env.transaction.clear()
        sp.close(rollback=True)
        env.invalidate_all()
env.cr.rollback()
print("KET QUA:", "tất cả đạt" if not hong else f"{hong} mục hỏng")
