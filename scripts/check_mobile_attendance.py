# Kiểm thử API chấm công cho app (rollback, không lưu)
P = env["pos.order"]
bep = env["res.users"].search([("login", "=", "bep")])
print("trước:", P.with_user(bep).hutieu_mobile_attendance())
print("vào ca:", P.with_user(bep).hutieu_mobile_check())
print("ra ca:", P.with_user(bep).hutieu_mobile_check())
nouser = env["res.users"].search([("login", "=", "admin")])
print("admin:", P.with_user(nouser).hutieu_mobile_attendance()["employee"])
env.cr.rollback()
