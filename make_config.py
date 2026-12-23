"""Sinh file cấu hình Odoo từ .env (để mật khẩu không nằm trong file được commit).

* config/odoo.conf     : chạy trên máy. Nếu có mã nguồn ở ./odoo thì Odoo chạy từ mã nguồn đó
                         (mount vào /opt/odoo-src), ngược lại dùng bản cài sẵn trong image.
* config/odoo.k8s.conf : chạy trên cụm Kubernetes (image chính thức, chỉ thêm module của mình).
"""
import pathlib
import sys

sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # console Windows (cp1252) không in được tiếng Việt

root = pathlib.Path(__file__).parent
env = dict(l.split("=", 1) for l in (root / ".env").read_text().split() if "=" in l)
from_source = (root / "odoo" / "odoo-bin").is_file()


def conf(addons_path, *, list_db=False, proxy_mode=False):
    return f"""[options]
addons_path = {addons_path}
data_dir = /var/lib/odoo
admin_passwd = {env['ODOO_MASTER_PASSWORD']}
db_name = hutieu
dbfilter = ^hutieu$
list_db = {list_db}
proxy_mode = {proxy_mode}
http_interface = 0.0.0.0
"""


# Module bên thứ ba: kế toán đầy đủ (Odoo Mates), lương (OCA payroll)
THIRD_PARTY = "/mnt/third-party/odoomates,/mnt/third-party/oca-payroll"
local_paths = ("/opt/odoo-src/odoo/addons,/opt/odoo-src/addons," if from_source else "") + "/mnt/extra-addons," + THIRD_PARTY
(root / "config" / "odoo.conf").write_text(conf(local_paths, list_db=True), encoding="utf-8")
# Cụm: Odoo nằm sau Ingress (HTTPS) nên bật proxy_mode để nhận đúng https và IP người dùng.
(root / "config" / "odoo.k8s.conf").write_text(conf("/mnt/extra-addons," + THIRD_PARTY, proxy_mode=True), encoding="utf-8")
print("config/odoo.conf written (%s), config/odoo.k8s.conf written" % ("chạy từ mã nguồn ./odoo" if from_source else "dùng Odoo trong image"))
