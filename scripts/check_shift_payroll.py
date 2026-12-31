"""Integration test on an isolated copy only. Run with Odoo shell."""
from datetime import datetime, date, timedelta
from odoo.exceptions import AccessError, UserError, ValidationError

assert env.cr.dbname.startswith("hutieu_shift_test_")
manager = env["res.users"].search([("login", "=", "quanly")], limit=1)
env = env(context=dict(env.context, allowed_company_ids=manager.company_id.ids))  # nhân viên thử thuộc chi nhánh
manager = manager.with_env(env)
kitchen = env["res.users"].search([("login", "=", "bep")], limit=1)
employee = kitchen.employee_id
Shift = env["hutieu.shift"].with_user(manager)
Attendance = env["hr.attendance"]
Slip = env["hr.payslip"].with_user(manager)
base = datetime(2026, 10, 31, 15)  # 22:00 in Vietnam
hour = timedelta(hours=1)


def shift(start, end, mode="hourly", rate=30000, emp=employee):
    record = Shift.create(dict(name="Ca thử", employee_id=emp.id,
                               start_at=start, end_at=end, pay_mode=mode, pay_rate=rate))
    record.action_publish()
    record.action_complete()
    return record


def punch(start, end):
    return Attendance.create(dict(employee_id=employee.id, check_in=start, check_out=end))


def reject(method, *args):
    try:
        with env.cr.savepoint():
            method(*args)
    except (AccessError, UserError, ValidationError):
        return
    raise AssertionError(f"Should reject {method}")


opts = env["hutieu.ticket"].with_user(manager).mobile_options()
assert opts["pay_manager"] and "shift_amount" in opts["tabs"]["shift"]["fields"]
a = shift(base, base + 4*hour)
b = shift(base - 3*hour, base, "fixed", 90000)
other = shift(base - 5*hour, base, emp=manager.employee_id)
reject(other.with_user(kitchen).payroll_preview)
assert not a.payroll_preview()["ready"]
punch(base - 3*hour, base + hour)
punch(base + 1.5*hour, base + 5*hour)
assert a.shift_amount == 105000 and b.shift_amount == 90000, (a.attendance_summary,b.attendance_summary)
preview = a.with_user(kitchen).payroll_preview()
assert preview["ready"] and "195.000" in preview["summary"], preview
reject(a.with_user(kitchen).prepare_shift_slip, preview["revision"])
reject(a.prepare_shift_slip, "stale")
result = a.prepare_shift_slip(preview["revision"])
print("Hours and fixed rate", result,flush=True)
assert result["state"] == "verify" and result["amount"] == 195000
assert a.prepare_shift_slip(preview["revision"]) == result
slip = Slip.search([("employee_id","=",employee.id),("by_shift","=",True)])
assert len(slip)==1 and slip.date_from==date(2026,10,1) and slip.date_to==date(2026,10,31)
assert not slip.move_id and slip.get_salary_line_total("BASIC")==195000
assert slip.get_salary_line_total("GROSS")==195000+employee.hutieu_allowance
assert sum(slip.worked_days_line_ids.mapped("number_of_hours"))==6.5
reject(Slip.create,dict(employee_id=employee.id,date_from=slip.date_from,date_to=slip.date_to))
a.pay_rate=40000
reject(slip.action_payslip_done)
slip.compute_sheet()
assert slip.shift_basic==230000
slip.action_payslip_done()
assert slip.move_id and slip.state=="done"
reject(a.prepare_shift_slip,a.payroll_preview()["revision"])
c = shift(base+24*hour,base+28*hour)
punch(base+24.5*hour,False)
assert "Thiếu giờ ra" in c.attendance_summary and not c.shift_amount
reject(c.prepare_shift_slip,c.payroll_preview()["revision"])
monthly=Slip.create(dict(employee_id=employee.id,date_from=date(2026,9,1),date_to=date(2026,9,30),
                         contract_id=employee.version_id.id,struct_id=env.ref("hutieu_payroll_vn.structure_vn_monthly").id))
monthly.compute_sheet()
assert monthly.get_salary_line_total("BASIC")==employee.version_id.wage
env.cr.rollback()
print("PASS: attendance, access, cross-month, draft, recompute, posted payslip, monthly regression. Rolled back.")
