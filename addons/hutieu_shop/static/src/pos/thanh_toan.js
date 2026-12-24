/** Tiền Việt: cộng nhanh theo nghìn và gợi ý tờ tiền khách đưa. */
import { patch } from "@web/core/utils/patch";
import { _t } from "@web/core/l10n/translation";
import { parseFloat } from "@web/views/fields/parsers";
import { PaymentScreen } from "@point_of_sale/app/screens/payment_screen/payment_screen";
import { PaymentScreenPaymentLines } from "@point_of_sale/app/screens/payment_screen/payment_lines/payment_lines";
import { NumberPopup } from "@point_of_sale/app/components/popups/number_popup/number_popup";

const CONG_NHANH = { "+10": 10000, "+20": 20000, "+50": 50000 };
const TO_TIEN = [10000, 50000, 100000, 200000, 500000];

patch(PaymentScreen.prototype, {
    get htLaVND() {
        return this.pos.currency.name === "VND";
    },

    getNumpadButtons() {
        const nut = super.getNumpadButtons();
        return this.htLaVND
            ? nut.map((b) => (CONG_NHANH[b.value] ? { ...b, text: `${b.value}k` } : b))
            : nut;
    },

    htBamSo(giaTri) {
        if (this.htLaVND && CONG_NHANH[giaTri]) {
            this.htCongTien(CONG_NHANH[giaTri]);
        } else {
            this.htDongDaSua = this.selectedPaymentLine?.uuid;
            this.numberBuffer.sendKey(giaTri);
        }
    },

    /** Lần bấm đầu đếm từ 0 (ô đang điền sẵn đúng số phải trả), các lần sau cộng dồn. */
    htCongTien(them) {
        const dong = this.selectedPaymentLine;
        const goc = dong && this.htDongDaSua === dong.uuid ? dong.getAmount() : 0;
        this.htDatTien(goc + them);
    },

    htDatTien(soTien) {
        this.numberBuffer.capture(); // xử lý nốt phím vừa gõ, tránh ghi đè số tiền
        this.updateSelectedPaymentline(soTien);
        const dong = this.selectedPaymentLine;
        if (dong) {
            this.htDongDaSua = dong.uuid;
            this.numberBuffer.set(dong.getAmount().toString());
        }
    },

    /** Vừa đủ + các mức tròn khách hay đưa, vd. 76.000 -> 76.000, 80.000, 100.000, 200.000, 500.000 */
    get htKhachDua() {
        const dong = this.selectedPaymentLine;
        if (!this.htLaVND || this.isRefundOrder || dong?.payment_method_id.type !== "cash") {
            return [];
        }
        const khac = this.paymentLines
            .filter((l) => l.uuid !== dong.uuid)
            .reduce((tong, l) => tong + l.getAmount(), 0);
        const canTra = this.currentOrder.totalDue - khac;
        if (canTra <= 0) {
            return [];
        }
        const muc = new Set([canTra, ...TO_TIEN.map((to) => Math.ceil(canTra / to) * to)]);
        return [...muc]
            .sort((a, b) => a - b)
            .map((soTien) => ({
                soTien,
                nhan: this.env.utils.formatCurrency(soTien),
                dangChon: dong.getAmount() === soTien,
            }));
    },
});

patch(PaymentScreenPaymentLines.prototype, {
    async selectLine(paymentline) {
        if (!this.ui.isSmall || this.pos.currency.name !== "VND") {
            return super.selectLine(paymentline);
        }
        // Điện thoại: bàn phím số thường, bỏ +10/+20/+50 đồng
        this.props.selectLine(paymentline.uuid);
        this.dialog.add(NumberPopup, {
            title: _t("New amount"),
            startingValue: this.env.utils.formatCurrency(paymentline.getAmount(), false),
            getPayload: (num) => this.props.updateSelectedPaymentline(parseFloat(num)),
        });
    },
});
