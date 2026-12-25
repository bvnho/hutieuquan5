# Tạo món và topping của menu rồi đăng lên Cửa hàng web. Chạy lại nhiều lần không sao.
#   odoo shell -d <db> --no-http ... < scripts/dang_mon_web.py
# Giá dưới đây là GIÁ ĐỀ XUẤT, chỉ dùng khi tạo món lần đầu. Sau đó sửa giá trong Odoo
# (Trang web > Thương mại điện tử > Sản phẩm), chạy lại script không ghi đè giá đã sửa.
MON = [  # tên, giá, mô tả, có chọn ăn nước / ăn khô không
    ("Hủ tiếu đặc biệt", 70000, "Hủ tiếu với thịt heo, gan, lòng, trứng cút, cá viên, bò viên, gà xé và da heo.", True),
    ("Hoành thánh xương", 60000, "Hoành thánh và xương heo.", True),
    ("Bánh canh giò", 60000, "Bánh canh và giò heo, ăn nước.", False),
    ("Hủ tiếu mềm xương", 55000, "Sợi hủ tiếu mềm và xương heo.", True),
    ("Mì tươi hoành thánh", 55000, "Mì tươi, hoành thánh và thịt heo.", True),
    ("Hủ tiếu gan lòng", 50000, "Hủ tiếu với thịt heo, gan và lòng.", True),
    ("Bún gạo gà xé", 45000, "Bún gạo, gà xé và trứng cút.", True),
    ("Nui bò viên", 45000, "Nui, bò viên và cá viên.", True),
]
TOPPING = [("Xương", 20000), ("Giò", 20000), ("Trứng cút", 6000), ("Cá viên", 10000), ("Gà xé", 10000), ("Thịt heo", 15000),
           ("Gan", 10000), ("Xương gà", 15000), ("Lòng", 10000), ("Bò viên", 10000), ("Da heo", 8000)]
CHUNG = env.ref("base.lang_vi_VN", raise_if_not_found=False)
moi_truong = env(context=dict(env.context, lang="vi_VN" if CHUNG and CHUNG.active else None))
Mau, Nhom = moi_truong["product.template"], moi_truong["product.public.category"]


def nhom(ten, thu_tu):
    return Nhom.search([("name", "=", ten)], limit=1) or Nhom.create({"name": ten, "sequence": thu_tu})


def mon(ten, gia, vals):
    # Món web tách khỏi món mẫu của máy bán hàng (trùng tên cũng không đụng tới)
    p = Mau.search([("name", "=", ten), ("public_categ_ids", "in", vals["public_categ_ids"][0][2])], limit=1)
    if not p:
        p = Mau.create({"name": ten, "list_price": gia, "type": "consu", "is_storable": False, "sale_ok": True, "purchase_ok": False,
                        "available_in_pos": False, "taxes_id": [(5,)], "company_id": False, "allow_out_of_stock_order": True})
    p.write(dict(vals, is_published=True))
    return p


mon_chinh, mon_them = nhom("Món chính", 1), nhom("Topping thêm", 2)
topping = Mau
for i, (ten, gia) in enumerate(TOPPING):
    topping |= mon(ten, gia, {"public_categ_ids": [(6, 0, mon_them.ids)], "website_sequence": 20000 + i})

ThuocTinh = moi_truong["product.attribute"]
cach_an = ThuocTinh.search([("name", "=", "Cách ăn")], limit=1) or ThuocTinh.create({
    "name": "Cách ăn", "create_variant": "no_variant", "display_type": "pills",
    "value_ids": [(0, 0, {"name": "Ăn nước", "sequence": 1}), (0, 0, {"name": "Ăn khô", "sequence": 2})]})
for i, (ten, gia, mo_ta, chon) in enumerate(MON):
    p = mon(ten, gia, {"public_categ_ids": [(6, 0, mon_chinh.ids)], "website_sequence": 10000 + i,
                       "description_ecommerce": "<p>%s</p>" % mo_ta, "optional_product_ids": [(6, 0, topping.ids)]})
    if chon and not p.attribute_line_ids:
        p.attribute_line_ids = [(0, 0, {"attribute_id": cach_an.id, "value_ids": [(6, 0, cach_an.value_ids.ids)]})]
    print("MÓN", p.id, p.name, int(p.list_price), p.website_url)
print("TOPPING", [(t.name, int(t.list_price)) for t in topping])

# Quán chưa có phí giao hàng nên chỉ nhận đơn "đến quán lấy, trả tiền tại quán".
# Các cách giao mẫu của Odoo (giao miễn phí toàn quốc, Gelato) tắt đi; muốn mở lại thì bật Đã đăng trong Cách giao hàng.
Giao = moi_truong["delivery.carrier"]
mau = Giao.search([("is_published", "=", True), ("delivery_type", "!=", "in_store")])
print("TẮT GIAO HÀNG MẪU", mau.mapped("name"))
mau.is_published = False
env.cr.commit()
