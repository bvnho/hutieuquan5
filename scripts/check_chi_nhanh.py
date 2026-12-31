"""Kiểm tra chi nhánh sau tao_chi_nhanh.py. Chỉ chạy trên bản sao; mọi dữ liệu thử được hoàn tác."""
from uuid import uuid4

from odoo.exceptions import AccessError

assert env.cr.dbname in ("hutieu_cn", "hutieu_thu"), "chỉ chạy trên bản sao"
env.cr.commit = lambda: env.cr.flush()
parent = env.ref("base.main_company")
branch = env["res.company"].search([("parent_id", "=", parent.id), ("name", "=", "Chi nhánh Quận 5")], limit=1)
owner = env.ref("base.user_admin")
users = {u.login: u for u in env["res.users"].search([("login", "in", ("quanly", "bep", "thungan"))])}
loi = []


def buoc(ten):
    def chay(ham):
        try:
            with env.cr.savepoint():
                print("  OK ", ten, "|", ham() or "", flush=True)
        except Exception as e:  # noqa: BLE001 - gom lỗi rồi báo một lượt
            loi.append(ten)
            print("  LOI", ten, "|", type(e).__name__, str(e)[:400], flush=True)
    return chay


def nhu(user, model):
    return env[model].with_user(user).with_context(allowed_company_ids=[branch.id], lang="vi_VN")


quanly = users["quanly"]
ban = users.get("thungan", quanly)
nv = env["hr.employee"].with_context(allowed_company_ids=[branch.id]).search([("user_id", "=", quanly.id), ("company_id", "=", branch.id)])
assert len(nv) == 1, nv
cfg = env["pos.config"].search([("company_id", "=", branch.id)], limit=1)


@buoc("quản lý mở ca ở quầy chi nhánh")
def _():
    nhu(quanly, "pos.config").browse(cfg.id).open_ui()
    quay = nhu(quanly, "pos.order").hutieu_mobile_counters()
    assert len(quay) == 1 and not quay[0].get("error"), quay
    if quay[0]["state"] == "opening_control":
        nhu(quanly, "pos.order").hutieu_mobile_open(quay[0]["id"], 500000)
    return quay[0]["name"]


@buoc("bán tại bàn (tiền mặt) và mang về (thẻ), trừ kho chi nhánh, đóng ca")
def _():
    # khởi tạo trong ngữ cảnh người bán; đóng ca bằng quản lý
    # món mẫu có định lượng đã ẩn khỏi quầy, bật lại trong bài thử để kiểm việc trừ kho
    mau = env.ref("hutieu_shop.dish_nam_vang")
    mau.available_in_pos = True
    P = nhu(ban, "pos.order")
    quay = P.hutieu_mobile_counters()[0]
    mon = next(p for p in quay["products"] if p["id"] == mau.id)
    them = next(p for p in quay["products"] if p["category"] == "topping")
    tien = next(m for m in quay["methods"] if m["cash"])
    the = next(m for m in quay["methods"] if not m["cash"])
    ban_an = P.hutieu_mobile_tables(quay["id"])[0]["tables"][0]
    tong = 2 * mon["price"] + them["price"]
    dong = [{"id": mon["id"], "qty": 2, "price": mon["price"], "toppings": [{"id": them["id"], "qty": 1, "price": them["price"]}]}]
    banh = env.ref("hutieu_shop.ing_banh").with_company(parent)
    kho_cu = banh.with_context(allowed_company_ids=[parent.id]).qty_available
    kho_moi = banh.with_context(allowed_company_ids=[branch.id]).qty_available
    b1 = P.hutieu_mobile_checkout(quay["id"], str(uuid4()), dong, tien["id"], tong + 10000, ban_an["id"], 2)
    b2 = P.hutieu_mobile_checkout(quay["id"], str(uuid4()), dong, the["id"], tong)
    assert b1["change"] == 10000 and b1["pickings"] and b2["pickings"]
    banh.invalidate_recordset(["qty_available"])
    assert abs(banh.with_context(allowed_company_ids=[parent.id]).qty_available - kho_cu) < 1e-6, "kho công ty mẹ bị trừ"
    assert banh.with_context(allowed_company_ids=[branch.id]).qty_available < kho_moi, "kho chi nhánh không trừ"
    don = env["pos.order"].browse(b1["id"])
    assert don.company_id == branch and don.lines[0].total_cost > 0, "đơn sai công ty hoặc giá vốn 0"
    assert P.hutieu_mobile_orders()["count"] >= 2  # bản sao có thể đã có đơn trong ngày
    Q = nhu(quanly, "pos.order")
    dem = Q.hutieu_mobile_closing(quay["id"])
    assert dem["cash_expected"] == dem["cash_opening"] + tong, dem  # ca trong bản sao có thể mở sẵn
    Q.hutieu_mobile_close(quay["id"], dem["cash_expected"])
    ca = env["pos.session"].browse(quay["id"])
    assert ca.state == "closed" and ca.move_id.company_id == branch and ca.move_id.state == "posted"
    return "2 đơn %s, bút toán %s thuộc %s" % (tong * 2, ca.move_id.name, ca.move_id.company_id.name)


@buoc("thực đơn, khách hàng dùng chung; khách gán công ty chỉ nơi đó thấy")
def _():
    chung = env["res.partner"].create({"name": "KH chung thử"})
    me = env["res.partner"].create({"name": "KH riêng công ty mẹ", "company_id": parent.id})
    rieng = env["res.partner"].create({"name": "KH riêng chi nhánh", "company_id": branch.id})
    env.flush_all()
    thay = nhu(ban, "res.partner").search([("id", "in", (chung | me | rieng).ids)])
    assert chung in thay and rieng in thay, thay.mapped("name")
    o_me = env["res.partner"].with_user(owner).with_context(allowed_company_ids=[parent.id]).search([("id", "in", (chung | me | rieng).ids)])
    assert chung in o_me and rieng not in o_me, "công ty mẹ thấy khách riêng của chi nhánh"
    pos = {r[0] for r in cfg.get_limited_partners_loading()}
    assert rieng.id in pos and me.id not in pos
    return "chi nhánh thấy: %s" % thay.mapped("name")


@buoc("bếp tạo nồi nước lèo ở kho chi nhánh")
def _():
    B = nhu(users["bep"], "hutieu.broth.batch")
    noi = B.create({})
    assert noi.company_id == branch and noi.warehouse_id.company_id == branch and noi.bom_id
    return "%s, kho %s, công thức %s" % (noi.name, noi.warehouse_id.name, noi.bom_id.display_name)


@buoc("từng tài khoản: Hôm nay, Tôi, menu")
def _():
    kq = []
    for login, u in users.items():
        ui = nhu(u, "hutieu.mobile.ui")
        nha = ui.mobile_today()
        assert nha["me"]["employee"], login + " không có hồ sơ nhân viên"
        kq.append("%s: %d thẻ, %d app" % (login, len(nha["cards"]), len(ui.mobile_menus()["apps"] if isinstance(ui.mobile_menus(), dict) else ui.mobile_menus())))
    return kq


@buoc("chấm công ở chi nhánh")
def _():
    nv.sudo()._attendance_action_change()
    ds = nhu(quanly, "hutieu.mobile.ui").mobile_kiosk_employees()
    return "máy chấm công có %d người" % len(ds.get("employees", ds) if isinstance(ds, dict) else ds)


@buoc("phiếu lương tháng của nhân viên chi nhánh")
def _():
    from datetime import date
    Slip = env["hr.payslip"].with_context(allowed_company_ids=[branch.id])
    phieu = Slip.create({"name": "thử", "employee_id": nv.id, "date_from": date(2026, 12, 1), "date_to": date(2026, 12, 31),
                         "struct_id": nv.version_id.struct_id.id, "company_id": branch.id})
    phieu.compute_sheet()
    net = sum(phieu.line_ids.filtered(lambda l: l.code == "NET").mapped("total"))
    assert net > 0 and phieu.journal_id.code == "LUONG", (net, phieu.journal_id.code)
    phieu.action_payslip_done()
    return "thực lĩnh %s, sổ %s" % (net, phieu.journal_id.code)


@buoc("phiếu hỗ trợ và lịch hẹn ở chi nhánh")
def _():
    t = nhu(quanly, "hutieu.ticket").create({"name": "Phiếu thử"})
    assert t.company_id == branch and t.team_id.company_id == branch, t.team_id
    return "đội: %s" % (t.team_id.name if "team_id" in t._fields else "-")


@buoc("chỉ chủ quán thấy đơn và báo cáo công ty mẹ")
def _():
    cu = env["pos.order"].search([("company_id", "=", parent.id)], limit=1)
    xem = env["pos.order"].with_user(owner).with_context(allowed_company_ids=[branch.id, parent.id]).search([("id", "=", cu.id)])
    assert xem == cu
    assert not nhu(quanly, "hutieu.sale.report").search_count([("pos_config_id.company_id","=",parent.id)])
    for staff in users.values():
        assert staff.company_ids == branch
        try:
            env["pos.order"].with_user(staff).with_context(allowed_company_ids=[parent.id]).search([("id", "=", cu.id)]).read(["name"])
            raise AssertionError("nhân viên đọc được công ty mẹ")
        except AccessError:
            pass
    return ""


print("KET QUA:", "DAT TAT CA" if not loi else "CON LOI: %s" % loi)
env.cr.rollback()
