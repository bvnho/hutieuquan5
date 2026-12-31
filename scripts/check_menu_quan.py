# Kiểm tra lối vào Lịch ca, Lịch hẹn trong menu Quán hủ tiếu theo từng vai trò (rollback, không lưu gì)
QUAN = env.ref("hutieu_shop.menu_hutieu_root")
CA = env.ref("hutieu_operations.menu_hutieu_shift", raise_if_not_found=False)
HEN = env.ref("hutieu_operations.menu_hutieu_appointment", raise_if_not_found=False)
loi = []


def dat(dung, viec):
    print("ĐẠT " if dung else "LỖI ", viec)
    if not dung:
        loi.append(viec)


dat(CA and CA.parent_id == env.ref("hutieu_shop.menu_hutieu_staff"), "Lịch ca nằm trong Nhân viên")
dat(HEN and HEN.parent_id == env.ref("hutieu_shop.menu_hutieu_operations"), "Lịch hẹn nằm trong Việc hằng ngày")
# Cùng action với module gốc nên cùng dữ liệu
dat(CA and CA.action == env.ref("hutieu_operations.planning_schedule").action, "Lịch ca mở cùng dữ liệu với Kế hoạch")
dat(HEN and HEN.action == env.ref("hutieu_operations.appointment_calendar_menu").action, "Lịch hẹn mở cùng dữ liệu với app Lịch hẹn")

# (thấy Lịch ca, thấy Lịch hẹn) trong menu quán
for nhom, mong in (("manager", (True, True)), ("cashier", (False, True)), ("kitchen", (False, False))):
    ma = env.ref("hutieu_shop.group_hutieu_" + nhom)
    khac = [env.ref("hutieu_shop.group_hutieu_" + n) for n in ("manager", "cashier", "kitchen") if n != nhom]
    nguoi = ma.all_user_ids.filtered(lambda u: u.active and (nhom == "manager" or not any(k in u.all_group_ids for k in khac)))[:1]
    if not nguoi:  # tạo tạm, hoàn tác ở cuối
        nguoi = env["res.users"].with_context(no_reset_password=True).create({
            "name": "Thử " + nhom, "login": "thu_menu_" + nhom, "group_ids": [(6, 0, [env.ref("base.group_user").id, ma.id])]})
    menus = env["ir.ui.menu"].with_user(nguoi).load_web_menus(False)
    thay = tuple(bool(m) and m.id in menus for m in (CA, HEN))
    dat(thay == mong, f"{nhom}: thấy Lịch ca, Lịch hẹn = {thay}, mong đợi {mong}")
    app = next((a for a in env["hutieu.mobile.ui"].with_user(nguoi).mobile_menus() if a["xmlid"] == "hutieu_shop.menu_hutieu_root"), {})
    ten = str(app)
    dat((("'Lịch ca'" in ten), ("'Lịch hẹn'" in ten)) == mong, f"{nhom}: menu trên app khớp với web")
print("KET_QUA:", "ĐẠT HẾT" if not loi else f"{len(loi)} LỖI")
env.cr.rollback()
