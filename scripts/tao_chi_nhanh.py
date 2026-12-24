# Tạo chi nhánh kiểu Odoo (công ty con) cho quán và chuyển việc bán hàng sang đó. Chạy lại nhiều lần không sao.
#   odoo shell -d <db> --no-http ... < scripts/tao_chi_nhanh.py
# - Công ty hiện tại thành công ty mẹ; giữ nguyên đơn, ca, tồn kho, bút toán cũ.
# - Chi nhánh mới: kho, quầy POS, sổ tiền mặt, nhật ký POS riêng; dùng chung tài khoản kế toán và ngân hàng của công ty mẹ.
# - Thực đơn, định lượng, khách hàng dùng chung. Nhân viên của quán chuyển về chi nhánh.
# Quầy cũ còn ca mở thì dừng lại. Đặt DONG_CA=1 để đóng ca đó với tiền mặt đếm được = tiền mặt theo sổ.
import os

BRANCH = "Chi nhánh Quận 5"
CODE = "Q5"
COUNTER = "Quầy - Chi nhánh Quận 5"
STAFF = ["Nguyễn Văn An", "Trần Thị Bình", "Lê Văn Hùng", "Phạm Thị Lan"]

env = env(context=dict(env.context, lang="vi_VN", tz="Asia/Ho_Chi_Minh", no_reset_password=True))
parent = env.ref("base.main_company")
Config = env["pos.config"].with_context(active_test=False)

# 1. Ca đang mở ở quầy cũ (kiểm tra trước khi ghi bất cứ thứ gì)
old_cfgs = Config.search([("company_id", "=", parent.id)])
open_sessions = env["pos.session"].search([("config_id", "in", old_cfgs.ids), ("state", "!=", "closed")])
if open_sessions and os.environ.get("DONG_CA") != "1":
    raise SystemExit("DUNG: quầy cũ còn ca mở: %s. Đóng ca trước, hoặc đặt DONG_CA=1." % open_sessions.mapped("name"))
for session in open_sessions:
    if session.get_session_orders().filtered(lambda o: o.state == "draft"):
        raise SystemExit("DUNG: ca %s còn đơn chưa thanh toán." % session.name)
    if session.state == "opening_control":
        session.set_opening_control(session.cash_register_balance_start, "")
    cash = session.get_closing_control_data().get("default_cash_details") or {}
    session.post_closing_cash_details(cash.get("amount", 0.0))
    session.update_closing_control_state_session("Đóng ca khi chuyển quầy sang chi nhánh")
    result = session.close_session_from_ui()
    if not result.get("successful") or session.state != "closed":
        raise SystemExit("DUNG: không đóng được ca %s: %s" % (session.name, result))

# 2. Công ty con
branch = env["res.company"].search([("parent_id", "=", parent.id), ("name", "=", BRANCH)], limit=1)
if not branch:
    vals = {"name": BRANCH, "parent_id": parent.id, "country_id": parent.country_id.id, "currency_id": parent.currency_id.id}
    for name in ("street", "street2", "city", "zip", "phone", "email", "logo"):
        vals[name] = parent[name]
    vals["state_id"] = parent.state_id.id
    branch = env["res.company"].create(vals)
    env.cr.precommit.run()  # kế toán của chi nhánh được nạp ở bước này
branch.write({"account_sale_tax_id": False, "account_purchase_tax_id": False,
              "attendance_kiosk_mode": "manual", "attendance_kiosk_use_pin": True})
admin = env.ref("base.user_admin")
(admin | env.user).write({"company_ids": [(4, branch.id)]})
benv = env(context=dict(env.context, allowed_company_ids=[branch.id, parent.id]))

# 3. Kho riêng
wh = benv["stock.warehouse"].search([("company_id", "=", branch.id)], limit=1)
if not wh:
    wh = benv["stock.warehouse"].create({"name": BRANCH, "code": CODE, "company_id": branch.id})
old_wh = env["stock.warehouse"].search([("company_id", "=", parent.id), ("name", "=", BRANCH)], limit=1)
if old_wh:
    old_wh.name = "Kho công ty"  # code giữ nguyên để số phiếu cũ không đổi

# 4. Định lượng dùng chung; chép các giá trị Odoo lưu riêng theo công ty (giá vốn, cách tính giá...)
env["mrp.bom"].with_context(active_test=False).search([("company_id", "=", parent.id)]).filtered(
    lambda b: not b.product_tmpl_id.company_id and not b.bom_line_ids.product_id.company_id and not b.picking_type_id
).write({"company_id": False})
for model in ("product.category", "product.product"):
    Model = env[model].with_context(active_test=False)
    names = [n for n, f in Model._fields.items() if f.company_dependent and f.store and not n.startswith("property_stock_")]
    for rec in Model.search([]):
        if "company_id" in rec._fields and rec.company_id:
            continue
        src, dst = rec.with_company(parent), rec.with_company(branch)
        for n in names:
            if src[n] and not dst[n]:
                dst[n] = src[n]

# 5. Nhân viên và tài khoản của quán
employees = env["hr.employee"].with_context(active_test=False).search([("name", "in", STAFF)])
manager_group = env.ref("hutieu_shop.group_hutieu_manager")
for emp in employees:
    user = emp.user_id
    if user:
        companies = branch | parent if manager_group in user.all_group_ids else branch
        if user.company_id != branch or user.company_ids != companies:
            user.write({"company_ids": [(6, 0, companies.ids)], "company_id": branch.id})
    if emp.company_id != branch:
        emp.with_context(allowed_company_ids=[branch.id, parent.id]).write(
            {"company_id": branch.id, "resource_calendar_id": branch.resource_calendar_id.id})
if "hutieu.payroll.config" in env:
    Payroll = env["hutieu.payroll.config"]
    src, dst = Payroll._get(parent), Payroll._get(branch)
    dst.write({n: src[n] for n, f in Payroll._fields.items()
               if f.store and not f.compute and not f.related and f.type in ("float", "integer", "monetary", "boolean", "char")
               and n not in ("id",)})

if "hutieu.helpdesk.team" in env:
    Team = env["hutieu.helpdesk.team"]
    if not Team.search_count([("company_id", "=", branch.id)]):
        for team in Team.search([("company_id", "=", parent.id)]):
            team.with_context(allowed_company_ids=[branch.id, parent.id]).copy({"name": team.name, "company_id": branch.id})

# 6. Quầy POS của chi nhánh
cfg = Config.search([("company_id", "=", branch.id)], limit=1)
if not cfg:
    old = Config.search([("company_id", "=", parent.id)], order="active desc, id", limit=1)
    Journal, Method = benv["account.journal"], benv["pos.payment.method"]
    cash_journal = Journal.create({"name": "Tiền mặt " + CODE, "code": "CS" + CODE, "type": "cash", "company_id": branch.id})
    pos_journal = Journal.create({"name": "POS " + CODE, "code": "PS" + CODE, "type": "general", "company_id": branch.id})
    methods = Method
    for m in old.payment_method_ids:
        journal = cash_journal if m.is_cash_count else m.journal_id  # ngân hàng dùng chung của công ty mẹ
        methods |= Method.create({
            "name": m.name, "company_id": branch.id, "journal_id": journal.id, "sequence": m.sequence,
            "split_transactions": m.split_transactions, "payment_method_type": m.payment_method_type,
            "qr_code_method": m.qr_code_method, "image": m.image,
        })
    vals = {"name": COUNTER, "company_id": branch.id, "warehouse_id": wh.id, "picking_type_id": wh.pos_type_id.id,
            "journal_id": pos_journal.id, "invoice_journal_id": old.invoice_journal_id.id,
            "payment_method_ids": [(6, 0, methods.ids)], "module_pos_restaurant": True, "module_pos_hr": True}
    for name in ("limit_categories", "is_header_or_footer", "receipt_header", "receipt_footer", "iface_tipproduct",
                 "iface_splitbill", "iface_printbill", "default_screen", "cash_control", "set_maximum_difference",
                 "amount_authorized_diff", "module_pos_discount", "restrict_price_control"):
        if name in Config._fields:
            vals[name] = old[name]
    for name in ("iface_available_categ_ids", "available_preset_ids"):
        if name in Config._fields:
            vals[name] = [(6, 0, old[name].ids)]
    if "use_presets" in Config._fields:
        vals.update(use_presets=old.use_presets, default_preset_id=old.default_preset_id.id)
    floors = old.floor_ids
    cfg = benv["pos.config"].create(vals)
    made = cfg.floor_ids - floors
    cfg.write({"basic_employee_ids": [(6, 0, (old.basic_employee_ids & employees).ids)],
               "advanced_employee_ids": [(6, 0, (old.advanced_employee_ids & employees).ids)],
               "minimal_employee_ids": [(6, 0, (old.minimal_employee_ids & employees).ids)]})
    old.write({"name": COUNTER + " (cũ)", "active": False})
    # sơ đồ bàn chuyển nguyên sang quầy mới
    cfg.floor_ids = [(6, 0, floors.ids)]
    old.floor_ids = [(5,)]
    made.filtered(lambda f: not f.pos_config_ids).unlink()

env.registry.clear_all_caches()
env.cr.commit()
env.registry.signal_changes()  # báo Odoo đang chạy bỏ bộ nhớ đệm cũ
print("chi nhanh ok:", branch.name, "| mẹ:", branch.parent_id.name, "| kho:", wh.name, wh.code, "| quầy:", cfg.name,
      "| tầng:", cfg.floor_ids.mapped("name"), "| bàn:", len(cfg.floor_ids.table_ids),
      "| thanh toán:", [(m.name, m.journal_id.name) for m in cfg.payment_method_ids],
      "| nhân viên:", [(e.name, e.company_id.name, e.user_id.company_ids.mapped("name")) for e in employees],
      "| quầy cũ:", [(c.name, c.active) for c in Config.search([("company_id", "=", parent.id)])])
