# Kiểm thử nhanh luồng nồi nước lèo: nấu 50 lít -> trừ nguyên liệu, nhập kho nước lèo.
c = env.company
print("chart:", c.chart_template, "currency:", c.currency_id.name, "country:", c.country_id.code)
broth = env.ref("hutieu_shop.broth_nuoc_leo")
xuong = env.ref("hutieu_shop.ing_xuong")
before_b, before_x = broth.qty_available, xuong.qty_available
b = env["hutieu.broth.batch"].create({"qty_planned": 50})
b.action_load_bom()
print("batch:", b.name, b.warehouse_id.name, "bom:", b.bom_id.display_name, "lines:", [(l.product_id.name, l.qty) for l in b.line_ids])
b.line_ids.filtered(lambda l: l.product_id == xuong).qty = 13  # thực tế dùng 13kg
b.qty_cooked = 48
b.action_done()
broth.invalidate_recordset(); xuong.invalidate_recordset()
print("state:", b.state, "MO:", b.production_id.name, b.production_id.state)
print("broth stock:", before_b, "->", broth.qty_available, "| xuong:", before_x, "->", xuong.qty_available)
print("cost_total:", b.cost_total, "per L:", round(b.cost_per_unit), "sold today:", b.qty_sold_day, "left:", b.qty_left_day)
env.cr.rollback()
print("rolled back")
