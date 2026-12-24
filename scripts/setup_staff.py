# Nhân viên mẫu cho demo quán hủ tiếu (chạy sau setup_pos.py). Chạy lại nhiều lần không sao.
# - 2 thu ngân: Nguyễn Văn An có tài khoản "thungan" (demo vai trò thu ngân trên app); Trần Thị Bình chỉ có PIN cho máy POS.
# - 1 bếp, 1 quản lý: có tài khoản Odoo (đăng nhập web) gắn với hồ sơ nhân viên.
# - Mọi người chấm công ở "Máy chấm công" bằng PIN.
# Mật khẩu tài khoản bep / quanly lấy từ biến ODOO_STAFF_PASSWORD (file .env). PIN là số mẫu cho demo, đổi khi dùng thật.
import os

# Đã tách chi nhánh (tao_chi_nhanh.py) thì nhân viên, quầy thuộc chi nhánh; quản lý xem được cả công ty mẹ.
main = env.ref("base.main_company")
company = env["res.company"].search([("parent_id", "=", main.id), ("name", "=", "Chi nhánh Quận 5")], limit=1) or main
env = env(context=dict(env.context, allowed_company_ids=(company | main).ids))
Users = env["res.users"].with_context(no_reset_password=True)
Employee = env["hr.employee"]
staff_pw = os.environ.get("ODOO_STAFF_PASSWORD")
G = lambda x: env.ref("hutieu_shop.group_hutieu_" + x)

STAFF = [
    # tên, chức vụ, PIN, vai trò, login (None = không có tài khoản web)
    ("Nguyễn Văn An", "Thu ngân", "1111", "cashier", "thungan"),  # tài khoản demo vai trò thu ngân
    ("Trần Thị Bình", "Thu ngân", "2222", "cashier", None),
    ("Lê Văn Hùng", "Bếp - nấu nước lèo", "3333", "kitchen", "bep"),
    ("Phạm Thị Lan", "Quản lý quán", "9999", "manager", "quanly"),
]

cashiers = Employee
for name, job, pin, role, login in STAFF:
    user = env["res.users"]
    if login:
        user = Users.search([("login", "=", login)], limit=1)
        vals = {"name": name, "login": login, "lang": "vi_VN", "tz": "Asia/Ho_Chi_Minh",
                "company_id": company.id, "company_ids": [(6, 0, (company | main if role == "manager" else company).ids)],
                "group_ids": [(6, 0, (env.ref("base.group_user") | G(role)).ids)]}
        if staff_pw and not user:  # chỉ đặt lúc tạo; mật khẩu đã đổi được giữ nguyên
            vals["password"] = staff_pw
        user = user.write(vals) and user if user else Users.create(vals)
    emp = Employee.search([("name", "=", name)], limit=1)
    evals = {"name": name, "job_title": job, "company_id": company.id}
    if not emp.pin:
        evals["pin"] = pin  # PIN mẫu chỉ đặt lần đầu; PIN đã đổi (vd. trước khi mở link công khai) được giữ
    if user:
        emp = emp or user.employee_id
        evals["user_id"] = user.id
    emp = emp.write(evals) and emp if emp else Employee.create(evals)
    if role == "cashier":
        cashiers |= emp

# POS: bật màn hình chọn nhân viên + PIN; thu ngân dùng quyền cơ bản, quản lý tự có quyền quản lý
cfg = env["pos.config"].search([("company_id", "=", company.id)], limit=1)
vals = {}
if not cfg.module_pos_hr:
    vals["module_pos_hr"] = True
if cfg.basic_employee_ids != cashiers:
    vals["basic_employee_ids"] = [(6, 0, cashiers.ids)]
managers = Employee.search([("user_id", "in", G("manager").all_user_ids.ids), ("company_id", "=", company.id)])
if cfg.advanced_employee_ids != managers:
    vals["advanced_employee_ids"] = [(6, 0, managers.ids)]
if vals:
    cfg.write(vals)

# Máy chấm công: chọn tên rồi nhập PIN
company.sudo().write({"attendance_kiosk_mode": "manual", "attendance_kiosk_use_pin": True})
env.cr.commit()
print("staff ok:", [(e.name, e.job_title, e.user_id.login or "-") for e in Employee.search([("name", "in", [s[0] for s in STAFF])])],
      "| pos_hr:", cfg.module_pos_hr, "| basic:", cfg.basic_employee_ids.mapped("name"), "| advanced:", cfg.advanced_employee_ids.mapped("name"))
