"""Run in odoo shell on a disposable copy. Never commit a test sale."""
from uuid import uuid4
from math import isclose
from odoo.exceptions import UserError, AccessError

assert env.cr.dbname.startswith("hutieu_mobile_test_")
user = env["res.users"].search([("login", "=", "quanly")], limit=1)
env = env(context=dict(env.context, allowed_company_ids=user.company_id.ids))  # tồn kho xem theo chi nhánh của quầy
user = user.with_env(env)
# món mẫu có định lượng đã ẩn khỏi quầy, bật lại trong bài thử để kiểm việc trừ kho
env.ref("hutieu_shop.dish_nam_vang").available_in_pos = True
pos = env["pos.order"].with_user(user)
counter = pos.hutieu_mobile_counters()[0]
if counter["state"] != "opened":
    pos.hutieu_mobile_open(counter["id"], 0, counter["config_id"])
    counter = pos.hutieu_mobile_counters()[0]
print(counter, flush=True)
if counter["state"] == "opening_control":
    pos.hutieu_mobile_open(counter["id"], 0)
products = counter["products"]
dish = env.ref("hutieu_shop.dish_nam_vang")
broth = env.ref("hutieu_shop.broth_nuoc_leo")
noodles = env.ref("hutieu_shop.ing_banh")
cash = next(m for m in counter["methods"] if m["cash"])
bank = next(m for m in counter["methods"] if not m["cash"])
price = next(p["price"] for p in products if p["id"] == dish.id)
lines = [{"id": dish.id, "qty": 2, "price": price}]
args = (counter["id"], str(uuid4()), lines, cash["id"], 2*price+10000)
before = broth.qty_available, noodles.qty_available
receipt = pos.hutieu_mobile_pay(*args)
print(receipt, flush=True)
assert receipt["change"] == 10000 and receipt["pickings"]
assert pos.hutieu_mobile_pay(*args) == receipt
order = pos.browse(receipt["id"])
assert order.employee_id == user.employee_id and order.state == "paid"
assert order.amount_paid == 2*price and len(order.payment_ids) == 2
assert isclose(before[0]-broth.qty_available, .9, abs_tol=.00001), (before, broth.qty_available)
assert isclose(before[1]-noodles.qty_available, .3, abs_tol=.00001)
for changes in ({"qty": -1}, {"price": 1}, {"id": broth.id}):
    try:
        pos.hutieu_mobile_pay(counter["id"], str(uuid4()), [dict(lines[0], **changes)], cash["id"], 2*price)
    except UserError:
        continue
    raise AssertionError(changes)
for method, amount in [(bank["id"], 1), (bank["id"], 2*price+1), (99999, 2*price)]:
    try:
        pos.hutieu_mobile_pay(counter["id"], str(uuid4()), lines, method, amount)
    except UserError:
        continue
    raise AssertionError(method)
try:
    pos.with_user(env["res.users"].search([("login","=","bep")],limit=1)).hutieu_mobile_pay(*args)
except AccessError:
    pass
else:
    raise AssertionError("Kitchen has POS access")
receipt2 = pos.hutieu_mobile_pay(counter["id"], str(uuid4()), lines, bank["id"], 2*price)
assert receipt2["change"] == 0
assert isclose(before[0]-broth.qty_available, 1.8, abs_tol=.00001)
cashier = env["res.users"].with_context(no_reset_password=True).create({
    "login":"test_mobile_pos", "name":"Mobile POS test",
    "group_ids":[(6,0,[env.ref("base.group_user").id,env.ref("hutieu_shop.group_hutieu_cashier").id])]
})
env["hr.employee"].create({"name":cashier.name, "user_id":cashier.id})
cash_pos = pos.with_user(cashier)
assert cash_pos.hutieu_mobile_counters()[0]["methods"]
cash_pos.hutieu_mobile_pay(counter["id"], str(uuid4()), lines, cash["id"], 2*price)
env.cr.rollback()
print("Mobile POS passed, rolled back")

