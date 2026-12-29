# Đưa món và topping của Cửa hàng web (scripts/dang_mon_web.py) vào máy bán hàng, thay các món mẫu.
#   odoo shell -d <db> --no-http ... < scripts/dua_mon_vao_pos.py
# Web và quầy dùng CHUNG một món: sửa giá một chỗ là cả hai đổi. Món mẫu chỉ ẩn khỏi quầy (bật lại ô "Có sẵn trong POS"
# trong món là hiện), đơn cũ và công thức giữ nguyên. Chạy lại nhiều lần không sao.
goc = env(context=dict(env.context, lang="vi_VN"))
Mau, Nhom = goc["product.template"], goc["product.public.category"]
nhom_mon, nhom_topping = Nhom.search([("name", "=", "Món chính")], limit=1), Nhom.search([("name", "=", "Topping thêm")], limit=1)
mon = Mau.search([("public_categ_ids", "in", nhom_mon.ids)], order="website_sequence")
topping = Mau.search([("public_categ_ids", "in", nhom_topping.ids)], order="website_sequence")
if not mon or not topping:
    raise SystemExit("Chưa có món web, chạy scripts/dang_mon_web.py trước")

# 1. Ẩn món mẫu trước, để topping mẫu không bị gắn vào món mới
mau = goc["ir.model.data"].search([("module", "=", "hutieu_shop"), ("model", "in", ("product.product", "product.template"))])
an = Mau
for d in mau:
    ban_ghi = goc[d.model].browse(d.res_id).exists()
    an |= ban_ghi if d.model == "product.template" else ban_ghi.product_tmpl_id
an = an.filtered(lambda p: p.hutieu_type in ("dish", "topping") and p.available_in_pos) - mon - topping
print("ẨN KHỎI QUẦY", an.mapped("name"))
an.available_in_pos = False

# 2. Đưa món mới vào quầy. Loại "Món / Topping" làm quầy và app tự gợi ý topping cho từng tô
o_mon, o_topping = goc.ref("hutieu_shop.pos_categ_nuoc"), goc.ref("hutieu_shop.pos_categ_topping")
if o_mon.name == "Hủ tiếu nước":
    o_mon.name = "Món chính"  # nước hay khô nay chọn trong từng món
for ds, loai, o, dau in ((topping, "topping", o_topping, 20), (mon, "dish", o_mon, 0)):
    for i, p in enumerate(ds):
        p.write({"available_in_pos": True, "hutieu_type": loai, "pos_categ_ids": [(6, 0, o.ids)], "pos_sequence": dau + i})
# Thứ tự ô trên quầy: món, đồ uống, topping (topping chủ yếu chọn trong hộp gợi ý), cuối cùng là các món khác
khac = Mau.search([("available_in_pos", "=", True), ("id", "not in", (mon | topping).ids)])
for p in khac:
    p.pos_sequence = 10 if p.hutieu_type == "drink" else 50
for p in mon:
    p.pos_optional_product_ids = [(6, 0, topping.ids)]
    print("MÓN", p.id, p.name, int(p.list_price), [v.name for v in p.attribute_line_ids.value_ids], len(p.pos_optional_product_ids), "topping")
env.cr.commit()
