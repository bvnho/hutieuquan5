"""Run in an isolated hutieu_shift_test_* Odoo shell. All fixture data is rolled back."""
from datetime import timedelta

from odoo import Command, fields
from odoo.exceptions import AccessError, UserError


assert env.cr.dbname.startswith("hutieu_shift_test_")
main = env.company
branch = env["res.company"].create({"name": "Chi nhánh kiểm thử", "parent_id": main.id})
manager_group = env.ref("hutieu_shop.group_hutieu_manager")
staff_group = env.ref("hutieu_shop.group_hutieu_kitchen")
internal_group = env.ref("base.group_user")


def user(login, company, companies, group):
    return env["res.users"].with_context(no_reset_password=True).create({
        "name": login,
        "login": login,
        "email": f"{login}@example.invalid",
        "company_id": company.id,
        "company_ids": [Command.set(companies.ids)],
        "group_ids": [Command.set((group | internal_group).ids)],
    })


def denied(callback):
    try:
        with env.cr.savepoint():
            callback()
    except (AccessError, UserError):
        return
    raise AssertionError("Expected operation to be rejected")


owner = user("planning-test-owner", main, main | branch, manager_group)
manager = user("planning-test-branch", branch, branch, manager_group)
staff = user("planning-test-staff", branch, branch, staff_group)
staff_main = user("planning-test-staff-main", main, main, staff_group)
employee = env["hr.employee"].with_company(branch).create({
    "name": staff.name, "user_id": staff.id, "company_id": branch.id,
})
main_employee = env["hr.employee"].create({
    "name": staff_main.name, "user_id": staff_main.id, "company_id": main.id,
})
shift_model = env["hutieu.shift"]
as_owner = shift_model.with_user(owner).with_context(allowed_company_ids=[main.id, branch.id])
as_manager = shift_model.with_user(manager).with_context(allowed_company_ids=[branch.id])
as_staff = shift_model.with_user(staff).with_context(allowed_company_ids=[branch.id])
start = fields.Datetime.now() - timedelta(hours=10)
end = start + timedelta(hours=8)
values = {"name": "Ca kiểm thử", "start_at": start, "end_at": end}
main_shift = as_owner.create(dict(values, employee_id=main_employee.id, company_id=main.id))
branch_shift = as_manager.create(dict(values, employee_id=employee.id, company_id=branch.id,
                                     pay_mode="hourly", pay_rate=30000))
assert as_owner.search_count([("id", "in", [main_shift.id, branch_shift.id])]) == 2
assert as_manager.search_count([("id", "in", [main_shift.id, branch_shift.id])]) == 1
assert not as_staff.search_count([("id", "=", branch_shift.id)])
denied(lambda: as_manager.browse(main_shift.id).action_publish())
denied(lambda: as_manager.browse(branch_shift.id).write({"company_id": main.id}))
denied(lambda: as_manager.browse(branch_shift.id).write({"state": "ready"}))
denied(lambda: as_staff.browse(branch_shift.id).action_publish())

mobile_ui = env["hutieu.mobile.ui"].with_user(manager).with_context(allowed_company_ids=[branch.id])
mobile_action = mobile_ui.mobile_action(env.ref("hutieu_operations.action_shift").id)
assert mobile_action["model"] == "hutieu.shift"
assert mobile_action["context"]["allowed_company_ids"] == [branch.id]
form = mobile_ui.mobile_read("hutieu.shift", branch_shift.id)
assert any(button["name"] == "action_publish" for button in form["view"]["form"]["buttons"])
mobile_ui.mobile_button("hutieu.shift", branch_shift.id, "action_publish")
assert as_staff.search([("id", "=", branch_shift.id)]).state == "ready"
messages = env["mail.message"].search([("model", "=", "hutieu.shift"), ("res_id", "=", branch_shift.id)])
assert messages.partner_ids == staff.partner_id
branch_shift.action_publish()
assert env["mail.message"].search_count([("model", "=", "hutieu.shift"), ("res_id", "=", branch_shift.id)]) == 1

branch_shift.write({"start_at": fields.Datetime.to_string(start)})
assert branch_shift.state == "ready"
branch_shift.write({"end_at": end - timedelta(hours=1)})
assert branch_shift.state == "new"
assert not as_staff.search_count([("id", "=", branch_shift.id)])
branch_shift.action_publish()
env["hr.attendance"].with_company(branch).create({
    "employee_id": employee.id,
    "check_in": start + timedelta(hours=1),
    "check_out": start + timedelta(hours=3),
})
assert branch_shift.shift_amount == 0
branch_shift.action_complete()
assert branch_shift.shift_amount == 60000
assert as_staff.browse(branch_shift.id).payroll_preview()["ready"]
preview = as_staff.browse(branch_shift.id).action_open_shift_payroll()
assert preview["res_model"] == "hutieu.shift.payroll.preview"
assert as_staff.search([("id", "=", branch_shift.id)]).state == "done"

env.cr.rollback()
print("PASS: scope between branches; mobile publish; staff visibility; notification; republish; attendance and payroll preview.")
