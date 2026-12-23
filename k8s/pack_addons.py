"""Đóng gói module để đưa lên cụm qua ConfigMap (mỗi ConfigMap tối đa ~1 MB).

Tạo 3 file trong thư mục đích (mặc định %TEMP%/hutieu-pack):
  hutieu_addons.tgz  : module của dự án (addons/)
  odoomates.tgz      : Odoo Mates cần cho Kế toán đầy đủ
  payroll.tgz        : OCA payroll
Bỏ ảnh giới thiệu (static/description, trừ icon.png), kiểm thử Python của bên thứ ba,
tài liệu doc/, bản dịch khác tiếng Việt và file .pot
để vừa giới hạn ConfigMap.
"""
import ast
import io
import os
import pathlib
import sys
import tarfile
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(tempfile.gettempdir()) / "hutieu-pack"
LIMIT = 760 * 1024  # base64 trong ConfigMap tăng ~33%, phải dưới 1 MiB

OWN = [m for m in ["hutieu_shop", "hutieu_operations", "hutieu_accounting_vn", "hutieu_payroll_vn", "hutieu_shift_payroll", "hutieu_workspace", "hutieu_mobile", "hutieu_website_style"]
       if (ROOT / "addons" / m / "__manifest__.py").exists()]
SOURCES = {
    "odoomates.tgz": (ROOT / "third_party" / "odoomates", ["om_account_accountant", "om_dynamic_reports"]),
    "payroll.tgz": (ROOT / "third_party" / "oca-payroll", ["payroll", "payroll_account"]),
}


def closure(base, roots):
    """Các module cần (theo depends) nằm trong cùng repo."""
    need, stack = set(), list(roots)
    while stack:
        name = stack.pop()
        manifest = base / name / "__manifest__.py"
        if name in need or not manifest.exists():
            continue
        need.add(name)
        stack += ast.literal_eval(manifest.read_text(encoding="utf-8")).get("depends", [])
    # module tự cài (auto_install) khi đủ phụ thuộc, ví dụ om_account_budget_purchase
    for manifest in base.glob("*/__manifest__.py"):
        data = ast.literal_eval(manifest.read_text(encoding="utf-8"))
        deps = data.get("depends", [])
        if data.get("auto_install") and manifest.parent.name not in need \
                and any(d in need for d in deps) \
                and all(d in need or not (base / d).exists() for d in deps):
            need.add(manifest.parent.name)
    return sorted(need)


def keep(rel):
    parts = rel.parts
    if "__pycache__" in parts or rel.suffix in (".pyc", ".pot") or (len(parts) > 1 and parts[1] == "doc"):
        return False
    if "description" in parts and "static" in parts and rel.name != "icon.png":
        return False
    if "i18n" in parts and rel.name != "vi.po":
        return False
    return True


def pack(base, modules, target):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        for module in modules:
            for path in sorted((base / module).rglob("*")):
                rel = path.relative_to(base)
                if path.is_file() and keep(rel) and not (base.name != "addons" and rel.parts[1] == "tests"):
                    tar.add(path, arcname=rel.as_posix())
    data = buf.getvalue()
    if len(data) > LIMIT:
        raise SystemExit(f"{target.name} {len(data) // 1024} KB vượt giới hạn ConfigMap")
    target.write_bytes(data)
    print(f"{target.name}: {len(data) // 1024} KB, {len(modules)} module")


OUT.mkdir(parents=True, exist_ok=True)
pack(ROOT / "addons", OWN, OUT / "hutieu_addons.tgz")
for name, (base, roots) in SOURCES.items():
    pack(base, closure(base, roots), OUT / name)
print(OUT)

