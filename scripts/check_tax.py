c = env.company
print("default sale tax:", c.account_sale_tax_id.name, "| purchase tax:", c.account_purchase_tax_id.name)
for t in env["product.template"].search([("hutieu_type", "in", ("dish", "topping", "drink"))]):
    print(" ", t.name, "taxes:", t.taxes_id.mapped("name"))
