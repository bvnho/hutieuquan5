# Tạo/đổi tên chi nhánh và quầy POS kiểu nhà hàng; đặt mật khẩu admin từ biến môi trường.
import os
admin = env.ref("base.user_admin")
if os.environ.get("ODOO_ADMIN_PASSWORD"):
    admin.password = os.environ["ODOO_ADMIN_PASSWORD"]
wh = env["stock.warehouse"].search([("company_id", "=", env.company.id)], limit=1)
wh.write({"name": "Chi nhánh Quận 5", "code": "Q5"})
Config = env["pos.config"]
cfg = Config.search([], limit=1) or Config.create({"name": "Quầy - Chi nhánh Quận 5"})
categs = env["pos.category"].search([])
wanted = {"name": "Quầy - Chi nhánh Quận 5", "module_pos_restaurant": True, "limit_categories": True,
          "is_header_or_footer": True, "receipt_header": "Hủ tiếu quận 5"}
if not cfg.session_ids:
    wanted["restrict_price_control"] = True  # quầy mới: chỉ quản lý được sửa giá, giảm giá
# Chỉ ghi trường khác giá trị hiện tại (Odoo chặn sửa một số trường khi đang có phiên bán mở)
vals = {k: v for k, v in wanted.items() if cfg[k] != v}
if cfg.iface_available_categ_ids != categs:
    vals["iface_available_categ_ids"] = [(6, 0, categs.ids)]
if vals:
    cfg.write(vals)
# Sơ đồ bàn (nhà hàng): đặt tên theo tên quán
if "floor_ids" in cfg._fields:
    for floor in cfg.floor_ids:
        if floor.name != env.company.name:
            floor.name = env.company.name
# Demo không tính thuế: bỏ thuế mặc định (hệ thống tài khoản VN đặt sẵn 10%), chạy sau khi đã cài kế toán
env.company.write({"account_sale_tax_id": False, "account_purchase_tax_id": False})
env.cr.commit()
print("pos ok:", cfg.name, "| floors:", cfg.floor_ids.mapped("name") if "floor_ids" in cfg._fields else "-", "|", cfg.warehouse_id.name, "|", cfg.currency_id.name, "| methods:", cfg.payment_method_ids.mapped("name"))
