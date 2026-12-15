b = env["hutieu.broth.batch"].search([], limit=1)
print("batch", b.name, "cooked", b.qty_cooked, "sold_day", b.qty_sold_day, "left", b.qty_left_day)
for x in ["broth_nuoc_leo", "ing_banh", "ing_xuong"]:
    p = env.ref("hutieu_shop." + x); print(" stock", p.name, round(p.qty_available, 3), p.uom_id.name)
for r in env["hutieu.sale.report"].search([]): print(" report", r.product_id.name, r.qty, r.amount, r.cost, r.margin)
