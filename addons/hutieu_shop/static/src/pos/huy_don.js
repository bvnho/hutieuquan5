/** Hủy đơn chưa trả phải có lý do; két lệch phải có ghi chú mới đóng ca. */
import { patch } from "@web/core/utils/patch";
import { useAutofocus } from "@web/core/utils/hooks";
import { Dialog } from "@web/core/dialog/dialog";
import { Component, useState } from "@odoo/owl";
import { makeAwaitable } from "@point_of_sale/app/utils/make_awaitable_dialog";
import { PosStore } from "@point_of_sale/app/services/pos_store";
import { ClosePosPopup } from "@point_of_sale/app/components/popups/closing_popup/closing_popup";

const KHAC = "Khác";

export class HuyDonPopup extends Component {
    static template = "hutieu_shop.HuyDonPopup";
    static components = { Dialog };
    static props = { don: String, getPayload: Function, close: Function };

    setup() {
        this.lyDo = ["Khách đổi ý", "Khách về", "Ghi nhầm", "Hết món", KHAC]; // giống app mobile (sell.dart)
        this.state = useState({ chon: "", chu: "" });
        useAutofocus();
    }
    get ketQua() {
        return this.state.chon === KHAC ? this.state.chu.trim() : this.state.chon;
    }
    huy() {
        this.props.getPayload(this.ketQua);
        this.props.close();
    }
}

patch(PosStore.prototype, {
    async beforeDeleteOrder(order) {
        // Đơn chưa lưu lên máy chủ thì chưa ai khác thấy, chỉ hỏi lại như cũ
        if (!order.isSynced || !order.getOrderlines().length) {
            return super.beforeDeleteOrder(...arguments);
        }
        const ban = order.getTable?.();
        const lyDo = await makeAwaitable(this.dialog, HuyDonPopup, {
            don: `${ban ? `Bàn ${ban.table_number}` : order.getName()} · ${this.env.utils.formatCurrency(order.priceIncl)}`,
        });
        if (!lyDo) {
            return false;
        }
        await this.data.call("pos.order", "hutieu_cancel_note", [[order.id], lyDo, this.getCashier()?.name || ""]);
        return true;
    },
});

patch(ClosePosPopup.prototype, {
    setup() {
        super.setup(...arguments);
        this.ht = useState({ daBam: false }); // mới mở hộp, chưa đếm tiền thì chưa nhắc
    },
    get htThieuGhiChu() {
        return (
            this.pos.config.cash_control &&
            !this.pos.currency.isZero(this.getMaxDifference()) &&
            !this.state.notes?.trim()
        );
    },
    async confirm() {
        if (this.htThieuGhiChu) {
            this.ht.daBam = true;
            document.getElementById("closingNotes")?.focus();
            return;
        }
        return super.confirm();
    },
});
