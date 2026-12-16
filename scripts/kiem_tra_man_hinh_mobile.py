# Quét MỌI menu Odoo (tài khoản đang chạy shell, nên dùng admin) và báo menu nào app mobile chưa có màn hình native.
# Chạy trong `odoo shell`, không ghi gì vào DB (rollback ở cuối):
#   docker compose exec -T odoo bash -c 'odoo shell -d hutieu --no-http --db_host db --db_user odoo --db_password $PASSWORD < /mnt/scripts/kiem_tra_man_hinh_mobile.py'
# Kết quả cần: CON_THIEU: 0 (chỉ chấp nhận liên kết ra trang ngoài của hãng Odoo).
import collections

NATIVE = {"discuss", "dashboards", "bank_rec", "open_items", "kiosk", "om_report", "barcode", "academy", "event_desk"}
APP_TAGS = {"hutieu_operations.board", "hutieu_workspace.board"}  # map sẵn trong ActionView.native() của app
EXTERNAL = ("https://apps.odoo.com",)

menus = env["ir.ui.menu"].with_context(lang="vi_VN").load_web_menus(False)
api = env["hutieu.mobile.ui"].with_context(lang="vi_VN")
parents = {c: k for k, v in menus.items() for c in (v.get("children") or [])}


def path(mid):
    out = []
    while mid and mid != "root":
        out.append(menus[mid]["name"])
        mid = parents.get(mid)
    return " > ".join(reversed(out))


kinds = collections.Counter()
left = []
for mid, m in menus.items():
    if mid == "root" or not m.get("actionID"):
        continue
    try:
        with env.cr.savepoint():
            r = api.mobile_action(m["actionID"])
    except Exception as e:
        left.append(("LOI", path(mid), str(e)[:100]))
        continue
    t = r["type"]
    if t == "window":
        views = {v[1] for v in r["views"]}
        kinds["bao_cao" if not views & {"list", "kanban", "form", "calendar"} else "danh_sach_bieu_mau"] += 1
    elif t == "native" and r.get("screen") in NATIVE:
        kinds["native:" + r["screen"]] += 1
    elif t == "client" and r.get("tag") in APP_TAGS:
        kinds["native:" + r["tag"]] += 1
    elif t in ("notify", "done"):
        kinds[t] += 1
    elif t == "url" and str(r.get("url") or "").startswith(EXTERNAL):
        kinds["lien_ket_ngoai"] += 1
    else:
        left.append((t, path(mid), r.get("tag") or r.get("screen") or r.get("url") or ""))

print("DA_CO:", dict(kinds))
print("CON_THIEU:", len(left))
for item in left:
    print("  THIEU", item)
env.cr.rollback()
