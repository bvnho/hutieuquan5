# Viết nội dung và đăng 4 tin tuyển dụng của quán lên trang Tuyển dụng. Chạy lại nhiều lần không sao.
#   odoo shell -d <db> --no-http ... < scripts/dang_tuyen_dung.py
# Tìm theo tên (có hoặc không có chữ "[TEST]"). Không ghi mức lương, giờ làm: quán trao đổi khi gặp.
TIN = {
    "Nhân viên phục vụ": {
        "tom_tat": "Đón khách, ghi món và mang món ra bàn.",
        "gioi_thieu": "Bạn là người khách gặp đầu tiên khi vào quán. Bạn đón khách, ghi món cho đúng loại sợi và topping, rồi mang tô hủ tiếu còn nóng ra bàn.",
        "viec": ["Đón khách, xếp bàn và đưa thực đơn", "Ghi món, topping và ghi chú của khách trên máy", "Mang món ra đúng bàn", "Dọn bàn, giữ khu vực ngồi sạch sẽ"],
        "can": ["Vui vẻ, lễ phép với khách", "Nhanh nhẹn, chịu được giờ đông", "Đi làm đúng giờ"],
        "uu_tien": ["Từng phục vụ ở quán ăn", "Làm được cuối tuần và ngày lễ"],
    },
    "Thu ngân": {
        "tom_tat": "Tính tiền cho khách và đối chiếu tiền cuối ca.",
        "gioi_thieu": "Bạn phụ trách quầy tính tiền: nhận đơn tại bàn và đơn mang về, thu tiền, in hóa đơn và chốt tiền khi hết ca.",
        "viec": ["Nhập đơn và tính tiền trên máy bán hàng", "Nhận tiền mặt, chuyển khoản và thối tiền", "Mở ca, đóng ca và đếm tiền", "Báo quản lý khi tiền bị lệch"],
        "can": ["Trung thực, cẩn thận với con số", "Dùng được máy tính bảng hoặc máy tính", "Nói chuyện nhẹ nhàng với khách"],
        "uu_tien": ["Từng làm thu ngân", "Từng dùng phần mềm bán hàng"],
    },
    "Phụ bếp": {
        "tom_tat": "Sơ chế nguyên liệu và phụ bếp chính ra món.",
        "gioi_thieu": "Bạn cùng bếp chính chuẩn bị nguyên liệu và ra món trong giờ đông. Mỗi tô có định lượng sẵn, bạn làm theo để tô nào cũng như nhau.",
        "viec": ["Rửa, cắt và chia nguyên liệu theo định lượng", "Trụng sợi, xếp topping theo phiếu bếp", "Phụ canh nồi nước lèo", "Rửa dụng cụ, dọn bếp cuối ca"],
        "can": ["Sạch sẽ, giữ an toàn thực phẩm", "Có sức khỏe, đứng bếp được", "Làm theo đúng định lượng"],
        "uu_tien": ["Từng phụ bếp ở quán món nước", "Làm được ca sáng sớm"],
    },
    "Nhân viên kho": {
        "tom_tat": "Nhận hàng, kiểm kê và theo dõi hạn dùng.",
        "gioi_thieu": "Bạn lo cho bếp luôn đủ nguyên liệu tươi: nhận hàng, cất đúng chỗ, đếm tồn và báo khi sắp hết.",
        "viec": ["Nhận hàng, kiểm số lượng và chất lượng", "Sắp xếp kho lạnh, kho khô", "Kiểm kê và nhập số liệu trên máy", "Theo dõi hạn dùng, xuất hàng cũ trước"],
        "can": ["Cẩn thận, ghi chép rõ ràng", "Có sức khỏe, bê được hàng", "Trung thực"],
        "uu_tien": ["Từng làm kho thực phẩm", "Biết dùng Excel hoặc phần mềm kho"],
    },
}
Job = env["hr.job"].with_context(lang=None)
for ten, tin in TIN.items():
    job = Job.search([("name", "in", (ten, "[TEST] " + ten))])
    if len(job) != 1:
        print("BỎ QUA:", ten, "tìm thấy", len(job), "tin")
        continue
    mo_ta = {k: tin[k] for k in ("gioi_thieu", "viec", "can", "uu_tien")}
    for lang in (None, "vi_VN"):  # tên và nội dung lưu riêng từng ngôn ngữ
        j = job.with_context(lang=lang)
        j.write({"name": ten, "description": "<p>%s</p>" % tin["tom_tat"], "website_description": j._hutieu_mo_ta_viec(**mo_ta),
                 "job_details": j._get_default_job_details()})
    job.is_published = True
    print("ĐÃ ĐĂNG:", job.id, job.with_context(lang="vi_VN").name, job.website_url)
env.cr.commit()
