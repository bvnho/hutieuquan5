def migrate(cr, version):
    """Chỉ quản lý được sửa giá / giảm giá trên POS. Chạy một lần; sau đó chủ quán tự đổi trong Cấu hình POS."""
    cr.execute("UPDATE pos_config SET restrict_price_control = TRUE WHERE restrict_price_control IS NOT TRUE")
