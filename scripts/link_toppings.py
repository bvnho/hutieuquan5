env["product.template"]._hutieu_link_toppings()
env.cr.commit()
for d in env["product.template"].search([("hutieu_type", "=", "dish")]):
    print("dish:", d.name, "->", d.pos_optional_product_ids.mapped("name"))
