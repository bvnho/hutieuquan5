# Hợp đồng lương mẫu cho demo (chạy sau setup_staff.py). Số liệu ước lượng, sửa theo thực tế.
from datetime import date
struct = env.ref("hutieu_payroll_vn.structure_vn_monthly")
cal = env.company.resource_calendar_id
SAMPLE = {  # tên: (lương tháng, đóng BH, người phụ thuộc, phụ cấp)
    "Phạm Thị Lan": (14_000_000, True, 1, 1_000_000),
    "Lê Văn Hùng": (9_000_000, True, 2, 500_000),
    "Nguyễn Văn An": (6_500_000, False, 0, 0),
    "Trần Thị Bình": (6_500_000, False, 0, 0),
}
for name, (wage, insured, deps, alw) in SAMPLE.items():
    emp = env["hr.employee"].search([("name", "=", name)], limit=1)
    if not emp:
        continue
    emp.write({"hutieu_insured": insured, "hutieu_dependents": deps, "hutieu_allowance": alw})
    version = emp.version_id
    vals = {"wage": wage, "struct_id": struct.id, "resource_calendar_id": cal.id}
    if not version.contract_date_start:
        vals["contract_date_start"] = date(date.today().year, 1, 1)
    version.write(vals)
env.cr.commit()
print("payroll ok:", [(e.name, e.version_id.wage, e.version_id.struct_id.name) for e in env["hr.employee"].search([("name", "in", list(SAMPLE))])])
