o = env["pos.order"].search([], order="id desc", limit=1)
print("order:", o.name, o.amount_total, [(l.product_id.name, l.qty, round(l.hutieu_cost)) for l in o.lines])
mv = o.picking_ids.move_ids
for p in ("Tôm tươi", "Trứng cút"):
    print(" move", p, sum(mv.filtered(lambda m: m.product_id.name == p).mapped("quantity")))
# Thử: tạo topping mới -> tự gắn vào mọi món (rollback, không lưu)
t = env["product.template"].create({"name": "Thêm gan (thử)", "hutieu_type": "topping", "available_in_pos": True, "list_price": 8000})
dish = env.ref("hutieu_shop.dish_muc").product_tmpl_id
print("new topping linked to Hủ tiếu mực:", t in dish.pos_optional_product_ids)
d = env["product.template"].create({"name": "Hủ tiếu bò kho (thử)", "hutieu_type": "dish", "available_in_pos": True, "list_price": 60000})
print("new dish toppings:", d.pos_optional_product_ids.mapped("name"))
env.cr.rollback()
