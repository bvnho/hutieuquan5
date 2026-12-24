# Thay tên / địa chỉ / email / điện thoại mẫu của Odoo trên website bằng thông tin thật. Chạy lại nhiều lần không sao.
#   SITE_NAME=... SITE_ADDRESS=... SITE_EMAIL=... SITE_PHONE=... odoo shell -d <db> --no-http ... < scripts/lien_he_website.py
# Bỏ trống SITE_ADDRESS thì dùng địa chỉ của công ty mẹ. Lần nạp trước được nhớ lại nên đổi thông tin chỉ cần sửa .env rồi chạy lại.
# Giá trị lấy từ .env, không ghi vào code. Bản sửa lưu riêng cho website nên nâng cấp module không ghi đè.
import base64
import json
import os
import re

from markupsafe import escape
from odoo.tools.misc import file_open

email, phone = os.environ.get("SITE_EMAIL"), os.environ.get("SITE_PHONE")
if not email or not re.fullmatch(r"[^@\s<>\"']+@[^@\s<>\"']+", email) or not re.fullmatch(r"\+?[0-9 ]+", phone or ""):
    raise SystemExit("Thiếu hoặc sai SITE_EMAIL / SITE_PHONE")
company = env.ref("base.main_company")
name, address = (str(escape(os.environ.get(k, "").strip())) for k in ("SITE_NAME", "SITE_ADDRESS"))
address = address or str(escape(", ".join(filter(None, (company.street, company.street2, company.city)))))
KEYS = ["website.header_text_element", "website.footer_custom", "website.contactus", "website.contactus_thanks",
        "website_hr_recruitment.job_right_side_bar",
        "website.footer_copyright_company_name"]
MAU = [(re.compile(r"info@yourcompany(\.example)?\.com"), email),
       (re.compile(r"\+1 ?555-555-5556|\+1 \(650\) 555-0187"), phone)]
if name:
    MAU.append((re.compile(r"My Company|Company name|Tên công ty"), name))
if address:
    MAU.append((re.compile(r"3575 Fake Buena Vista Avenue"), address))

Param = env["ir.config_parameter"].sudo()
moi = {"email": email, "phone": phone, "name": name, "address": address}
truoc = json.loads(Param.get_param("hutieu.site_contact") or "{}")
for k, v in moi.items():
    if v and truoc.get(k) and truoc[k] != v:
        MAU.append((re.compile(re.escape(truoc[k])), v))


def thay(text):
    for mau, moi in MAU:
        text = mau.sub(moi, text)
    return text


langs = [code for code, _name in env["res.lang"].get_installed()]
company.email = email
# Logo quán cho công ty mẹ và các chi nhánh (in trên hóa đơn, báo cáo)
with file_open("hutieu_shop/static/img/logo.png", "rb") as tep:
    env["res.company"].search([("id", "child_of", company.id)]).write({"logo": base64.b64encode(tep.read())})
for website in env["website"].search([]):
    if name and website.name in ("My Website", truoc.get("name")):
        website.name = os.environ["SITE_NAME"].strip()
    View = env["ir.ui.view"].with_context(website_id=website.id, lang="en_US")
    for key in KEYS:
        def tim():
            views = View.with_context(active_test=False).search([("key", "=", key), ("website_id", "in", (False, website.id))])
            return views.filtered("website_id")[:1] or views[:1]
        view = tim()
        if not view:
            continue
        if thay(view.arch_db) != view.arch_db:
            view.arch_db = thay(view.arch_db)
            view = tim()
        # chân trang mẫu không có dòng địa chỉ: thêm vào trước dòng email
        dong_email = '<li><i class="fa fa-envelope fa-fw me-2"/>'
        if address and key == "website.footer_custom" and "ht_dia_chi" not in view.arch_db:
            if dong_email in view.arch_db:
                view.arch_db = view.arch_db.replace(
                    dong_email, '<li class="ht_dia_chi"><i class="fa fa-map-marker fa-fw me-2"/><span>%s</span></li>%s' % (address, dong_email), 1)
            else:
                print("CHÚ Ý: không tìm thấy chỗ thêm địa chỉ ở chân trang")
        for lang in langs:  # chữ đã dịch lưu riêng từng ngôn ngữ
            sai = {}
            for dong in view.get_field_translations("arch_db", [lang])[0]:
                if dong["value"] and thay(dong["value"]) != dong["value"]:
                    sai[dong["source"]] = thay(dong["value"])
            if sai:
                view.update_field_translations("arch_db", {lang: sai})
        con = [lang for lang in langs if thay(view.with_context(lang=lang).arch_db) != view.with_context(lang=lang).arch_db]
        print("lien he:", website.name, key, "website_id =", view.website_id.id, "| còn mẫu:", con or "không")
Param.set_param("hutieu.site_contact", json.dumps(moi, ensure_ascii=False))
env.registry.clear_all_caches()
env.cr.commit()
env.registry.signal_changes()  # báo Odoo đang chạy bỏ bộ nhớ đệm cũ
