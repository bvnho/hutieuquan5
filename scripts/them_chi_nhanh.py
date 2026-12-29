# Thêm một chi nhánh mới (công ty con) theo mẫu chi nhánh đang có. Chạy lại không tạo trùng.
# Đặt biến môi trường trước khi chạy (không ghi địa chỉ thật vào file này):
#   CN_TEN="Chi nhánh Quận X"  CN_MA="QX"  CN_DIA_CHI="số nhà, đường"  CN_DIA_CHI2="phường, quận"
#   CN_SO_BAN=10  CN_MAU="Chi nhánh Quận 5"  CN_LUU=1 (không đặt thì chỉ chạy thử rồi hoàn tác)
# - Tạo: công ty con, kho, sổ tiền mặt, nhật ký POS, phương thức thanh toán, quầy, một tầng với CN_SO_BAN bàn.
# - Dùng chung: thực đơn, giá bán, khách hàng, định lượng, tài khoản kế toán, ngân hàng. Giá vốn chép từ chi nhánh mẫu.
# - Chưa có nhân viên nên quầy chưa bật PIN (POS HR). Chỉ tài khoản admin được vào chi nhánh mới.
import os

TEN, MA = os.environ["CN_TEN"], os.environ["CN_MA"]
SO_BAN, LUU = int(os.environ.get("CN_SO_BAN", 0)), os.environ.get("CN_LUU") == "1"
env = env(context=dict(env.context, lang="vi_VN", tz="Asia/Ho_Chi_Minh"))
me = env.ref("base.main_company")
Cty = env["res.company"].with_context(active_test=False)
mau = Cty.search([("parent_id", "=", me.id), ("name", "=", os.environ.get("CN_MAU", "Chi nhánh Quận 5"))], limit=1)
quay_mau = env["pos.config"].search([("company_id", "=", mau.id)], limit=1)
if not mau or not quay_mau:
    raise SystemExit("DUNG: không thấy chi nhánh mẫu hoặc quầy của chi nhánh mẫu.")
if Cty.search_count([("name", "=", TEN)]):
    raise SystemExit("DUNG: đã có %s." % TEN)

# 1. Công ty con
cn = env["res.company"].create({
    "name": TEN, "parent_id": me.id, "country_id": me.country_id.id, "currency_id": me.currency_id.id,
    "street": os.environ.get("CN_DIA_CHI"), "street2": os.environ.get("CN_DIA_CHI2"), "city": me.city,
    "state_id": me.state_id.id, "phone": me.phone, "logo": me.logo,
})
env.cr.precommit.run()  # kế toán của chi nhánh được nạp ở bước này
cn.write({"account_sale_tax_id": mau.account_sale_tax_id.id, "account_purchase_tax_id": mau.account_purchase_tax_id.id,
          "attendance_kiosk_mode": mau.attendance_kiosk_mode, "attendance_kiosk_use_pin": mau.attendance_kiosk_use_pin})
(env.ref("base.user_admin") | env.user).write({"company_ids": [(4, cn.id)]})
benv = env(context=dict(env.context, allowed_company_ids=[cn.id, me.id]))

# 2. Kho
kho = benv["stock.warehouse"].search([("company_id", "=", cn.id)], limit=1)
if kho:
    kho.write({"name": TEN, "code": MA})
else:
    kho = benv["stock.warehouse"].create({"name": TEN, "code": MA, "company_id": cn.id})

# 3. Các giá trị Odoo lưu riêng theo công ty (giá vốn, cách tính giá...)
for model in ("product.category", "product.product"):
    Model = env[model].with_context(active_test=False)
    names = [n for n, f in Model._fields.items() if f.company_dependent and f.store and not n.startswith("property_stock_")]
    for rec in Model.search([]):
        if "company_id" in rec._fields and rec.company_id:
            continue
        src, dst = rec.with_company(mau), rec.with_company(cn)
        for n in names:
            if src[n] and not dst[n]:
                dst[n] = src[n]
if "hutieu.payroll.config" in env:
    Luong = env["hutieu.payroll.config"]
    src, dst = Luong._get(mau), Luong._get(cn)
    dst.write({n: src[n] for n, f in Luong._fields.items()
               if f.store and not f.compute and not f.related and f.type in ("float", "integer", "monetary", "boolean", "char")
               and n != "id"})
if "hutieu.helpdesk.team" in env:
    Team = env["hutieu.helpdesk.team"]
    if not Team.search_count([("company_id", "=", cn.id)]):
        for team in Team.search([("company_id", "=", mau.id)]):
            team.with_context(allowed_company_ids=[cn.id, me.id]).copy({"name": team.name, "company_id": cn.id})

# 4. Quầy POS, thanh toán, bàn
Journal, Method = benv["account.journal"], benv["pos.payment.method"]
so_tien_mat = Journal.create({"name": "Tiền mặt " + MA, "code": "CS" + MA, "type": "cash", "company_id": cn.id})
so_pos = Journal.create({"name": "POS " + MA, "code": "PS" + MA, "type": "general", "company_id": cn.id})
thanh_toan = Method
for m in quay_mau.payment_method_ids:
    thanh_toan |= Method.create({
        "name": m.name, "company_id": cn.id, "journal_id": so_tien_mat.id if m.is_cash_count else m.journal_id.id,
        "sequence": m.sequence, "split_transactions": m.split_transactions, "payment_method_type": m.payment_method_type,
        "qr_code_method": m.qr_code_method, "image": m.image,
    })
vals = {"name": "Quầy - " + TEN, "company_id": cn.id, "warehouse_id": kho.id, "picking_type_id": kho.pos_type_id.id,
        "journal_id": so_pos.id, "invoice_journal_id": quay_mau.invoice_journal_id.id,
        "payment_method_ids": [(6, 0, thanh_toan.ids)], "module_pos_restaurant": True, "module_pos_hr": False}
for n in ("limit_categories", "is_header_or_footer", "receipt_header", "receipt_footer", "iface_tipproduct", "iface_splitbill",
          "iface_printbill", "default_screen", "cash_control", "set_maximum_difference", "amount_authorized_diff",
          "module_pos_discount", "restrict_price_control", "om_ui_style", "self_ordering_mode", "use_presets"):
    if n in quay_mau._fields:
        vals[n] = quay_mau[n]
vals["iface_available_categ_ids"] = [(6, 0, quay_mau.iface_available_categ_ids.ids)]
quay = benv["pos.config"].create(vals)
tang_mac_dinh = quay.floor_ids  # Odoo tự sinh một tầng mẫu
if SO_BAN:
    # năm bàn một hàng
    ban = [(0, 0, {"table_number": i + 1, "shape": "square", "seats": 2, "width": 130, "height": 130, "color": "rgb(53, 211, 116)",
                   "position_h": 50 + (i % 5) * 190, "position_v": 60 + (i // 5) * 200}) for i in range(SO_BAN)]
    tang = benv["restaurant.floor"].create({"name": TEN, "table_ids": ban})
    quay.floor_ids = [(6, 0, tang.ids)]
    tang_mac_dinh.active = False

env.flush_all()
print("chi nhánh:", cn.id, cn.name, "| mẹ:", cn.parent_id.name, "| địa chỉ:", cn.partner_id._display_address(without_company=True).split("\n"))
print("kho:", kho.name, kho.code, "| quầy:", quay.id, quay.name, quay.om_ui_style if "om_ui_style" in quay._fields else "", "| tầng:", [(f.name, len(f.table_ids)) for f in quay.floor_ids])
print("thanh toán:", [(m.name, m.journal_id.name, m.journal_id.company_id.name) for m in quay.payment_method_ids])
print("giá vốn lệch với chi nhánh mẫu:", len([p for p in env["product.product"].search([]) if p.with_company(mau).standard_price != p.with_company(cn).standard_price]))
print("tài khoản vào được:", env["res.users"].search([("company_ids", "in", cn.id)]).mapped("login"))
if globals().get("defer_branch_commit"):
    pass
elif LUU:
    env.registry.clear_all_caches()
    env.cr.commit()
    env.registry.signal_changes()  # báo Odoo đang chạy bỏ bộ nhớ đệm cũ
    print("ĐÃ LƯU")
else:
    env.cr.rollback()
    print("CHẠY THỬ, không lưu gì")
