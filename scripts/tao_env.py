"""Tạo file .env (mật khẩu ngẫu nhiên) cho máy mới nếu chưa có. Không ghi đè .env đang có."""
import pathlib
import secrets

env = pathlib.Path(__file__).resolve().parent.parent / ".env"
if env.exists():
    print(".env đã có, giữ nguyên")
else:
    env.write_text(
        f"POSTGRES_PASSWORD={secrets.token_urlsafe(18)}\n"
        f"ODOO_MASTER_PASSWORD={secrets.token_urlsafe(18)}\n"
        f"ODOO_ADMIN_PASSWORD={secrets.token_urlsafe(12)}\n"
        f"ODOO_STAFF_PASSWORD={secrets.token_urlsafe(9)}\n",
        encoding="utf-8",
    )
    print("Đã tạo .env (mật khẩu admin: dòng ODOO_ADMIN_PASSWORD, nhân viên bep/quanly: ODOO_STAFF_PASSWORD)")
