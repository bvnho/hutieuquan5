# Kiểm thử: tính phiếu lương tháng 11/2026, hạch toán, xem B01/B02 (rollback, không lưu)
from datetime import date
Slip = env["hr.payslip"]
for name in ["Phạm Thị Lan", "Nguyễn Văn An"]:
    emp = env["hr.employee"].search([("name", "=", name)], limit=1)
    slip = Slip.create({"employee_id": emp.id, "date_from": date(2026, 11, 1), "date_to": date(2026, 11, 30)})
    slip.onchange_employee() if hasattr(slip, "onchange_employee") else None
    slip.contract_id = emp.version_id
    slip.struct_id = env.ref("hutieu_payroll_vn.structure_vn_monthly")
    slip.worked_days_line_ids = [(5, 0, 0)] + [(0, 0, v) for v in slip.get_worked_day_lines(emp.version_id, slip.date_from, slip.date_to)]
    slip.input_line_ids = [(5, 0, 0)] + [(0, 0, v) for v in slip.get_inputs(emp.version_id, slip.date_from, slip.date_to)]
    slip.compute_sheet()
    print("==", name, "| ngày công:", slip.worked_days_line_ids.mapped("number_of_days"), "| journal:", slip.journal_id.code)
    for l in slip.line_ids.sorted("sequence"):
        print(f"   {l.code:13} {l.name:32} {l.total:>14,.0f}")
    slip.action_payslip_done()
    print("   bút toán:", slip.move_id.name, slip.move_id.state, [(ml.account_id.code, ml.debit, ml.credit) for ml in slip.move_id.line_ids])
for xid in ("b02", "b01"):
    rep = env.ref("hutieu_accounting_vn." + xid)
    lines = rep._get_children_by_order()
    res = env["report.accounting_pdf_reports.report_financial"].with_context(date_from="2026-01-01", date_to="2026-12-31", state="posted")._compute_report_balance(lines)
    print("==", rep.name)
    for l in lines:
        if not l.name.startswith("[tính]"):
            print(f"   {'  ' * (l.level or 0)}{l.name[:58]:60} {res[l.id]['balance'] * float(l.sign):>16,.0f}")
env.cr.rollback()
