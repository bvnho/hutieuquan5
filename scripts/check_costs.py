for t in env["product.template"].search([("hutieu_type", "in", ("broth", "dish", "topping"))], order="hutieu_type, name"):
    print(f"{t.hutieu_type:8} {t.name:28} giá bán {t.list_price:>8,.0f}  giá vốn {t.standard_price:>8,.0f}")
