/**
 * Topping đi theo từng tô.
 *
 * Dòng topping giữ uuid của dòng tô (hutieu_dish_uuid, lưu xuống máy chủ). Nhờ vậy giỏ hàng, biên nhận và app
 * biết topping nào của tô nào; tô có topping không gộp với tô khác, đổi số tô thì topping đổi theo, xóa tô thì
 * xóa luôn topping. Topping vẫn là món riêng có định lượng nên kho trừ như cũ.
 */
import { patch } from "@web/core/utils/patch";
import { PosOrder } from "@point_of_sale/app/models/pos_order";
import { PosOrderline } from "@point_of_sale/app/models/pos_order_line";
import { PosStore } from "@point_of_sale/app/services/pos_store";
import { OrderDisplay } from "@point_of_sale/app/components/order_display/order_display";
import { Orderline } from "@point_of_sale/app/components/orderline/orderline";
import { OptionalProductPopup } from "@point_of_sale/app/components/popups/optional_products_popup/optional_products_popup";

/** Topping đứng ngay sau tô của nó. Topping mồ côi (đơn hoàn tiền, đơn gộp) vẫn hiện như một dòng thường. */
export function xepToppingTheoTo(dong) {
    const uuids = new Set(dong.map((l) => l.uuid));
    return dong
        .filter((l) => !l.hutieu_dish_uuid || !uuids.has(l.hutieu_dish_uuid))
        .flatMap((l) => [l, ...dong.filter((t) => t.hutieu_dish_uuid === l.uuid)]);
}

const TIEN_TO = "  + "; // cùng cách ghi với app mobile (mobile_sell.py)

patch(PosOrderline.prototype, {
    get htTo() {
        return this.hutieu_dish_uuid
            ? this.order_id?.lines.find((l) => l.uuid === this.hutieu_dish_uuid)
            : undefined;
    },
    get htTopping() {
        return this.order_id?.lines.filter((l) => l.hutieu_dish_uuid === this.uuid) || [];
    },
    get htLaTo() {
        return (
            this.product_id?.product_tmpl_id?.hutieu_type === "dish" &&
            !this.refunded_orderline_id &&
            !this.combo_parent_id
        );
    },
    setFullProductName() {
        super.setFullProductName();
        if (this.hutieu_dish_uuid) {
            this.full_product_name = TIEN_TO + this.full_product_name;
        }
    },
    canBeMergedWith(orderline) {
        if ((this.hutieu_dish_uuid || "") !== (orderline.hutieu_dish_uuid || "")) {
            return false;
        }
        if (this.htTopping.length || orderline.htTopping.length) {
            return false;
        }
        return super.canBeMergedWith(orderline);
    },
    setQuantity(quantity, keep_price) {
        const truoc = this.qty;
        const topping = this.htTopping;
        if (truoc) {
            // Nhớ số topping cho mỗi tô, để gõ 0 rồi gõ số mới vẫn đúng tỉ lệ
            topping.forEach((t) => (t.uiState.htMoiTo = t.qty / truoc));
        }
        const ketQua = super.setQuantity(quantity, keep_price);
        if (ketQua === true) {
            topping.forEach((t) => t.setQuantity((t.uiState.htMoiTo ?? 1) * this.qty));
        }
        return ketQua;
    },
});

patch(PosOrder.prototype, {
    removeOrderline(line) {
        for (const topping of line.htTopping) {
            super.removeOrderline(topping);
        }
        return super.removeOrderline(line);
    },
});

patch(PosStore.prototype, {
    // Gắn topping ở đây chứ không ở addLineToOrder: khi đơn có đợt món, pos_restaurant bỏ chọn dòng tô trước đó.
    async addLineToCurrentOrder(vals, opts = {}, configure = true) {
        const order = this.getOrder();
        const to = order && this.htToNhanTopping(vals, order);
        if (!to) {
            return await super.addLineToCurrentOrder(vals, opts, configure);
        }
        const dot = to.course_id;
        if (dot) {
            order.selectCourse(dot); // topping vào đúng đợt của tô
        }
        const line = await super.addLineToCurrentOrder(
            { ...vals, hutieu_dish_uuid: to.uuid, qty: (vals.qty || 1) * (to.qty || 1) },
            opts,
            configure
        );
        if (dot?.fired) {
            // Đợt này đã gửi bếp: món gọi tiếp theo phải vào đợt chưa gửi
            order.ensureCourseSelection();
            this.selectOrderLine(order, line || to);
        }
        return line;
    },

    /** Tô đang chọn (hoặc tô của topping đang chọn) nếu món sắp thêm là topping. */
    htToNhanTopping(vals, order) {
        const mon =
            typeof vals.product_tmpl_id === "number"
                ? this.data.models["product.template"].get(vals.product_tmpl_id)
                : vals.product_tmpl_id;
        if (mon?.hutieu_type !== "topping" || vals.hutieu_dish_uuid || order.isRefund) {
            return;
        }
        const chon = order.getSelectedOrderline();
        const to = chon?.htTo || (chon?.htLaTo ? chon : undefined);
        if (to) {
            order.assertEditable();
            return this.htTachMotTo(order, to);
        }
    },

    /** Dòng "3 tô" chưa có topping: tách 1 tô ra dòng riêng để gắn topping cho đúng tô đó. */
    htTachMotTo(order, to) {
        if (to.qty <= 1 || to.htTopping.length) {
            return to;
        }
        const data = to.serializeForORM({ keepCommands: true });
        delete data.uuid;
        to.setQuantity(to.qty - 1);
        const moi = this.models["pos.order.line"].create({ ...data, order_id: order }, false, true);
        moi.setQuantity(1);
        this.selectOrderLine(order, moi);
        return moi;
    },
});

patch(OrderDisplay.prototype, {
    get comboSortedLines() {
        return xepToppingTheoTo(super.comboSortedLines);
    },
});

patch(Orderline.prototype, {
    get lineContainerClasses() {
        return { ...super.lineContainerClasses, "ht-topping": Boolean(this.line.hutieu_dish_uuid) };
    },
});

patch(OptionalProductPopup.prototype, {
    async confirm() {
        const chon = this.state.product_lines.filter((p) => p.qty > 0).map((p) => ({ ...p }));
        const pos = this.pos;
        const order = pos.getOrder();
        this.props.close();
        for (const topping of chon) {
            await pos.addLineToCurrentOrder(topping, {}); // lần lượt, để cùng vào một tô
        }
        const to = order?.getSelectedOrderline()?.htTo;
        if (to) {
            pos.selectOrderLine(order, to);
        }
    },
});
