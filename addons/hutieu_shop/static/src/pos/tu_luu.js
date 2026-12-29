/**
 * Tự lưu đơn đang chọn món.
 *
 * Odoo chỉ lưu đơn khi rời bàn hoặc gửi bếp, nên điện thoại và máy khác chưa thấy món vừa chọn. Ở màn hình chọn món,
 * thu ngân ngừng tay vài giây thì lưu đơn lên máy chủ bằng đúng đường đồng bộ có sẵn của POS.
 */
import { patch } from "@web/core/utils/patch";
import { onMounted, onWillUnmount } from "@odoo/owl";
import { ProductScreen } from "@point_of_sale/app/screens/product_screen/product_screen";
import { PosStore } from "@point_of_sale/app/services/pos_store";

const NGHI_TAY = 2500; // ms

patch(PosStore.prototype, {
    /** Nội dung đơn cần lưu; undefined khi đơn không thuộc diện tự lưu. */
    htNoiDungCanLuu(order) {
        if (
            !order ||
            order.state !== "draft" ||
            order.isRefund ||
            order.payment_ids.length ||
            !(order.lines.length || order.isSynced) ||
            !order.isDirty()
        ) {
            return undefined;
        }
        return JSON.stringify([
            order.uuid,
            order.table_id?.id,
            order.customer_count,
            order.general_customer_note,
            order.internal_note,
            order.lines.map((l) => [l.uuid, l.qty, l.price_unit, l.discount, l.customer_note, l.note, l.course_id?.uuid]),
        ]);
    },
    htTuLuu(luc = Date.now()) {
        const nho = (this.htDangCho ??= {});
        const order = this.getOrder();
        const noiDung = this.htNoiDungCanLuu(order);
        if (noiDung === undefined || noiDung === nho.daLuu || this.data.network.offline) {
            nho.noiDung = undefined;
            return;
        }
        if (noiDung !== nho.noiDung) {
            nho.noiDung = noiDung;
            nho.luc = luc;
            return;
        }
        if (luc - nho.luc >= NGHI_TAY && !this.syncingOrders.has(order.uuid)) {
            nho.daLuu = noiDung; // lỗi mạng thì POS tự gửi lại; không gửi lặp khi nội dung chưa đổi
            return this.syncAllOrders({ orders: [order] });
        }
    },
});

patch(ProductScreen.prototype, {
    setup() {
        super.setup(...arguments);
        let nhip;
        onMounted(() => (nhip = setInterval(() => this.pos.htTuLuu(), 1000)));
        onWillUnmount(() => clearInterval(nhip));
    },
});
