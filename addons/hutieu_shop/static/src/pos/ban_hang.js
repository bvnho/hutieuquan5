/** Ô món: chỉ hiện ảnh khi món có ảnh, thêm giá. Khóa giảm giá theo khóa giá. Danh sách khách: ẩn nhân viên và công ty mình. */
import { patch } from "@web/core/utils/patch";
import { ProductCard } from "@point_of_sale/app/components/product_card/product_card";
import { ProductScreen } from "@point_of_sale/app/screens/product_screen/product_screen";
import { PartnerList } from "@point_of_sale/app/screens/partner_list/partner_list";

ProductCard.props = { ...ProductCard.props, htGia: { type: String, optional: true } };

patch(ProductScreen.prototype, {
    getProductImage(product) {
        return product.image_128 ? super.getProductImage(product) : false;
    },
    // Khóa giá của Odoo chỉ chặn nút Giá; giảm giá % cũng là đổi giá nên khóa cùng.
    getNumpadButtons() {
        const khoa = !this.pos.cashierHasPriceControlRights();
        return super
            .getNumpadButtons()
            .map((b) => (b.value === "discount" && khoa ? { ...b, disabled: true } : b));
    },
});

patch(PartnerList.prototype, {
    getPartners(partners) {
        if (!this.state.query?.trim()) {
            partners = partners.filter(
                (p) => !p.hutieu_noi_bo || p.id === this.props.partner?.id
            );
        }
        return super.getPartners(partners); // gõ tên vẫn tìm ra nhân viên
    },
});
