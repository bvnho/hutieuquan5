# Kiểm tra quyền theo vai trò (rollback, không lưu gì)
from odoo.exceptions import AccessError
bep = env["res.users"].search([("login", "=", "bep")])
lan = env["res.users"].search([("login", "=", "quanly")])
b = env["hutieu.broth.batch"].with_user(bep).create({"qty_planned": 10})
b.action_load_bom(); b.qty_cooked = 10; b.action_done()
print("bep nấu nồi:", b.state, b.production_id.sudo().state)
for who, u in (("bep", bep), ("quanly", lan)):
    try:
        n = env["hutieu.sale.report"].with_user(u).search_count([])
        print(who, "xem báo cáo: ĐƯỢC", n, "dòng")
    except AccessError:
        print(who, "xem báo cáo: BỊ CHẶN")
    menus = env["ir.ui.menu"].with_user(u).search([("parent_id", "child_of", env.ref("hutieu_shop.menu_hutieu_root").id)])
    print(who, "menu:", sorted(m.name for m in menus if m.action))
env.cr.rollback()
