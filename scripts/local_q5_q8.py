"""Run once on the single-shop Docker database via odoo shell."""
import os
from pathlib import Path
from odoo import Command

assert env.cr.dbname == "hutieu" and os.environ.get("HOST") == "db"
main = env.ref("base.main_company")
assert env["res.company"].with_context(active_test=False).search([]) == main
assert os.environ["ODOO_STAFF_PASSWORD"]
assert os.environ.get("DONG_CA") == "1"
sessions = env["pos.session"].search([("state","!=","closed")])
assert len(sessions) == 1 and sessions.name.endswith("/00002")
assert len(sessions.order_ids.filtered(lambda o: o.state == "paid")) == 4

def run(name):
    path = Path("/mnt/scripts") / name
    scope = dict(env=env, defer_branch_commit=True)
    exec(compile(path.read_bytes(), str(path), "exec"), scope)
    return scope

first = run("tao_chi_nhanh.py")
q5 = first["branch"]
first["wh"].write({"code":"Q5", "name":q5.name})
os.environ.update(CN_TEN="Chi nhánh Quận 8", CN_MA="Q8", CN_SO_BAN=str(len(first["cfg"].floor_ids.table_ids)))
second = run("them_chi_nhanh.py")
q8 = second["cn"]
group = env.ref("hutieu_shop.group_hutieu_manager")
users = env["res.users"].with_company(q8).with_context(no_reset_password=True)
manager = users.create(dict(name="Quản lý Quận 8", login="quanly_q8",
    password=os.environ["ODOO_STAFF_PASSWORD"], lang="vi_VN", tz="Asia/Ho_Chi_Minh",
    company_id=q8.id, company_ids=[Command.set(q8.ids)],
    group_ids=[Command.set((env.ref("base.group_user") | group).ids)]))
if not manager.employee_id:
    env["hr.employee"].with_company(q8).create(dict(name=manager.name,user_id=manager.id,company_id=q8.id))
for login, companies in [("admin",main|q5|q8),("quanly",q5),("quanly_q8",q8),("bep",q5)]:
    u = users.search([("login","=",login)])
    assert u.company_ids == companies, (login,u.company_ids)
    model = env["hutieu.mobile.ui"].with_user(u).with_context(allowed_company_ids=companies.ids)
    assert model.mobile_today()["me"]["employee"], login
    if login != "bep":
        counters = model.env["pos.config"].hutieu_quay_ban()
        assert {c["cong_ty_id"] for c in counters} == set((companies-main).ids), counters
    print("PASS",login,companies.ids)
assert sessions.state == "closed"
env.cr.commit()
env.registry.signal_changes()
print("COMMITTED")
exec(Path("/mnt/scripts/kiem_tra_man_hinh_mobile.py").read_bytes(),
     dict(env=env(user=env.ref("base.user_admin").id, su=False)))
