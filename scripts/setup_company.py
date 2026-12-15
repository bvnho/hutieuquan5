# Chạy bằng: odoo shell -d hutieu (xem README). Thiết lập công ty theo Việt Nam và thông tin quán.
import base64
import os
from odoo.tools.misc import file_open

company = env.ref("base.main_company")
vn = env.ref("base.vn")
vnd = env.ref("base.VND")
vnd.active = True
vals = {
    "name": "Hủ tiếu quận 5",
    # Hóa đơn POS chỉ in street + city (+ mã tỉnh nếu có), nên gộp "Chợ Lớn" vào street và không đặt tỉnh
    "street": "427 Đ. Hồng Bàng, Chợ Lớn",
    "street2": False,
    "city": "Hồ Chí Minh",
    "state_id": False,
    "phone": os.environ.get("SHOP_PHONE") or False,  # số điện thoại quán đặt trong .env (SHOP_PHONE)
}
# Chỉ đổi quốc gia / tiền tệ khi khác (Odoo không cho đổi tiền tệ khi đã có bút toán)
if company.country_id != vn:
    vals["country_id"] = vn.id
if company.currency_id != vnd:
    vals["currency_id"] = vnd.id
try:
    with file_open("hutieu_shop/static/img/logo.png", "rb") as f:
        vals["logo"] = base64.b64encode(f.read())
except FileNotFoundError:
    print("Không thấy logo.png, bỏ qua logo")
company.write(vals)
# Demo không tính thuế: bỏ thuế mặc định để món/topping mới tạo không tự gắn thuế 10%
if "account_sale_tax_id" in company._fields:
    company.write({"account_sale_tax_id": False, "account_purchase_tax_id": False})
env.ref("base.user_admin").write({"tz": "Asia/Ho_Chi_Minh", "lang": "vi_VN"})
env.cr.commit()
print("company ok:", company.name, "|", company.country_id.code, company.currency_id.name, "| logo:", bool(company.logo))
