import { Component, onMounted, onWillUnmount, useState } from "@odoo/owl";
import { _t } from "@web/core/l10n/translation";
import { Dialog } from "@web/core/dialog/dialog";
import { Mutex } from "@web/core/utils/concurrency";
import { useService } from "@web/core/utils/hooks";
import { patch } from "@web/core/utils/patch";
import { usePos } from "@point_of_sale/app/hooks/pos_hook";
import { OptionalProductPopup } from "@point_of_sale/app/components/popups/optional_products_popup/optional_products_popup";
import { ProductCard } from "@point_of_sale/app/components/product_card/product_card";
import { OrderSummary } from "@point_of_sale/app/screens/product_screen/order_summary/order_summary";
import { ProductScreen } from "@point_of_sale/app/screens/product_screen/product_screen";
import { PosStore } from "@point_of_sale/app/services/pos_store";

const LOAI_THEO_TON = new Set(["dish", "topping", "drink"]);
const NHAN_LOAI = {
    dish: "Món",
    topping: "Topping",
    drink: "Đồ uống",
};
const NHIP_CAP_NHAT = 5000;
const SAI_SO = 1e-8;

function congDinhLuong(daDung, recipe, qty) {
    for (const [id, perUnit] of Object.entries(recipe || {})) {
        daDung[id] = (daDung[id] || 0) + perUnit * qty;
    }
}

ProductCard.props = {
    ...ProductCard.props,
    htTonLabel: { type: String, optional: true },
    htTamHet: { type: Boolean, optional: true },
    htCheDoTamHet: { type: Boolean, optional: true },
    htOnDoiTamHet: { type: Function, optional: true },
};

export class HtTamHetDialog extends Component {
    static template = "hutieu_shop.HtTamHetDialog";
    static components = { Dialog };
    static props = { close: Function };

    setup() {
        this.pos = usePos();
        this.state = useState({
            tuKhoa: "",
            loc: "tat_ca", // tat_ca | tam_het | thieu_ton
            dangLuuId: null,
        });
    }

    get danhSachMon() {
        const seen = new Set();
        const ketQua = [];
        const thuTu = this.pos.orderProductBySequenceAndFav(
            this.pos.filterExcludedProducts(this.pos.models["product.template"].toRaw().getIterator())
        );
        for (const tmpl of thuTu) {
            if (!seen.has(tmpl.id)) {
                seen.add(tmpl.id);
                ketQua.push(tmpl);
            }
        }
        for (const tmpl of this.pos.models["product.template"].getAll()) {
            if (LOAI_THEO_TON.has(tmpl.hutieu_type) && tmpl.available_in_pos && !seen.has(tmpl.id)) {
                seen.add(tmpl.id);
                ketQua.push(tmpl);
            }
        }
        const tu = this.state.tuKhoa.trim().toLowerCase();
        const daDung = this.pos.htNguyenLieuTrongDon(this.pos.getOrder());
        return ketQua
            .filter((tmpl) => LOAI_THEO_TON.has(tmpl.hutieu_type) || this.pos.htLaMonTamHet(tmpl))
            .map((tmpl) => {
                const tamHet = this.pos.htLaMonTamHet(tmpl);
                const thieuTon = this.pos.htThieuNguyenLieu(tmpl, 1, daDung);
                return {
                    tmpl,
                    tamHet,
                    thieuTon,
                    loaiLabel: NHAN_LOAI[tmpl.hutieu_type] || "Khác",
                };
            })
            .filter((item) => {
                if (this.state.loc === "tam_het" && !item.tamHet) {
                    return false;
                }
                if (this.state.loc === "thieu_ton" && !item.thieuTon) {
                    return false;
                }
                if (tu && !item.tmpl.display_name.toLowerCase().includes(tu)) {
                    return false;
                }
                return true;
            });
    }

    async doiTrangThai(tmpl) {
        if (this.state.dangLuuId) {
            return;
        }
        this.state.dangLuuId = tmpl.id;
        try {
            await this.pos.htDoiTamHet(tmpl);
        } finally {
            this.state.dangLuuId = null;
        }
    }
}

patch(PosStore.prototype, {
    async initServerData() {
        const res = await super.initServerData(...arguments);
        this.data.connectWebSocket("HUTIEU_TAM_HET", (data) => {
            if (this.htTonMon) {
                this.htTonMon = { ...this.htTonMon, paused: data?.paused || [] };
            } else {
                this.htTaiTonMon();
            }
        });
        return res;
    },

    htTaiTonMon() {
        if (this.data.network.offline) {
            return;
        }
        const request = this.unwatched;
        if (!request.htTonDangTai) {
            request.htTonDangTai = this.data.silentCall("pos.config", "hutieu_pos_ton_mon", [[this.config.id]])
                .then((snapshot) => {
                    if (snapshot) {
                        this.htTonMon = snapshot;
                    }
                })
                .finally(() => { request.htTonDangTai = null; });
        }
        return request.htTonDangTai;
    },

    htLaMonTamHet(template) {
        return Boolean(template && (this.htTonMon?.paused || []).includes(template.id));
    },

    htThieuNguyenLieu(template, qty = 1, daDung = this.htNguyenLieuTrongDon(this.getOrder())) {
        if (!this.htTonMon || this.htTonMon.stock_ready === false || !LOAI_THEO_TON.has(template?.hutieu_type)) {
            return false;
        }
        const variants = template.product_variant_ids || [];
        return Boolean(variants.length && variants.every((product) => {
            const recipe = this.htTonMon.recipes?.[product.id];
            const them = {};
            congDinhLuong(them, recipe, qty);
            return !this.htConDuTon(daDung, them);
        }));
    },

    htNguyenLieuTrongDon(order) {
        const daDung = {};
        for (const line of order?.lines || []) {
            if (line.qty > 0) {
                congDinhLuong(daDung, this.htTonMon?.recipes?.[line.product_id.id], line.qty);
            }
        }
        return daDung;
    },

    htConDuTon(daDung, them) {
        return Object.entries(them).every(([id, qty]) =>
            (daDung[id] || 0) + qty <= (this.htTonMon?.available?.[id] ?? 0) + SAI_SO
        );
    },

    htTrangThaiTonMon(template, qty = 1, order = this.getOrder(), daDung = this.htNguyenLieuTrongDon(order)) {
        if (order?.isRefund || order?.preset_id?.is_return) {
            return "";
        }
        if (this.htLaMonTamHet(template)) {
            return _t("Tạm hết");
        }
        if (!LOAI_THEO_TON.has(template?.hutieu_type)) {
            return "";
        }
        if (!this.htTonMon) {
            return _t("Đang kiểm tra tồn");
        }
        if (this.htTonMon.stock_ready === false) {
            return "";
        }
        return this.htThieuNguyenLieu(template, qty, daDung) ? _t("Hết món") : "";
    },

    htDemMonHet(order = this.getOrder()) {
        if (!this.htTonMon) {
            return 0;
        }
        const daDung = this.htNguyenLieuTrongDon(order);
        let count = 0;
        for (const tmpl of this.models["product.template"].getAll()) {
            if (!LOAI_THEO_TON.has(tmpl.hutieu_type) && !this.htLaMonTamHet(tmpl)) {
                continue;
            }
            if (this.htLaMonTamHet(tmpl) || this.htThieuNguyenLieu(tmpl, 1, daDung)) {
                count += 1;
            }
        }
        return count;
    },

    async htDoiTamHet(template) {
        if (!template) {
            return;
        }
        const tamHetMoi = !this.htLaMonTamHet(template);
        try {
            const snapshot = await this.data.call(
                "pos.config",
                "hutieu_pos_dat_tam_het",
                [[this.config.id], template.id, tamHetMoi],
            );
            if (snapshot) {
                this.htTonMon = snapshot;
            }
            if (tamHetMoi) {
                this.notification.add(_t("Đã đánh dấu tạm hết %s tại chi nhánh này.", template.display_name), {
                    type: "info",
                });
            } else if (this.htThieuNguyenLieu(template, 1)) {
                this.notification.add(
                    _t("Đã mở bán lại %s, nhưng món vẫn khóa (Hết món) do thiếu nguyên liệu.", template.display_name),
                    { type: "warning" },
                );
            } else {
                this.notification.add(_t("Đã mở bán lại %s.", template.display_name), { type: "success" });
            }
        } catch (err) {
            this.notification.add(err?.message || _t("Không đổi được trạng thái món."), { type: "danger" });
        }
    },

    htKiemTraTangSoLuong(line, newQty) {
        const order = line.order_id;
        const delta = newQty - line.qty;
        if (!(delta > 0) || order.isRefund || order.preset_id?.is_return) {
            return "";
        }
        const tmpl = line.product_id?.product_tmpl_id;
        if (this.htLaMonTamHet(tmpl)) {
            return _t("%s đang tạm hết ở chi nhánh này.", line.product_id.display_name);
        }
        for (const topping of line.htTopping || []) {
            if (this.htLaMonTamHet(topping.product_id?.product_tmpl_id)) {
                return _t("Topping %s đang tạm hết ở chi nhánh này.", topping.product_id.display_name);
            }
        }
        if (!LOAI_THEO_TON.has(tmpl?.hutieu_type)) {
            return "";
        }
        if (!this.htTonMon) {
            return _t("Chưa xác nhận được tồn kho của quầy.");
        }
        if (this.htTonMon.stock_ready === false) {
            return "";
        }
        const them = {};
        congDinhLuong(them, this.htTonMon.recipes?.[line.product_id.id], delta);
        for (const topping of line.htTopping || []) {
            const moiTo = line.qty ? topping.qty / line.qty : topping.uiState.htMoiTo ?? 1;
            congDinhLuong(them, this.htTonMon.recipes?.[topping.product_id.id], delta * moiTo);
        }
        return this.htConDuTon(this.htNguyenLieuTrongDon(order), them)
            ? "" : _t("Kho của quầy không đủ cho số lượng này.");
    },

    async addLineToOrder(vals, order, opts = {}, configure = true) {
        const template = typeof vals.product_tmpl_id === "number"
            ? this.models["product.template"].get(vals.product_tmpl_id)
            : vals.product_tmpl_id;
        if (order.isRefund || order.preset_id?.is_return || vals.qty < 0 ||
            (!LOAI_THEO_TON.has(template?.hutieu_type) && !this.htLaMonTamHet(template))) {
            return super.addLineToOrder(vals, order, opts, configure);
        }
        const queue = (this.unwatched.htTonThemMon ??= new Mutex());
        return queue.exec(async () => {
            await this.htTaiTonMon();
            if (this.htLaMonTamHet(template)) {
                this.notification.add(_t("%s đang tạm hết ở chi nhánh này.", template.display_name), {
                    type: "warning",
                });
                return;
            }
            if (!this.htTonMon) {
                this.notification.add(_t("Chưa xác nhận được tồn kho của quầy."), { type: "warning" });
                return;
            }
            return super.addLineToOrder(vals, order, opts, configure);
        });
    },

    async handleConfigurableProduct(values, template, opts) {
        const proceed = await super.handleConfigurableProduct(...arguments);
        const order = values.order_id;
        if (proceed === false || order.isRefund || order.preset_id?.is_return || values.qty <= 0) {
            return proceed;
        }
        if (this.htLaMonTamHet(template)) {
            this.notification.add(_t("%s đang tạm hết ở chi nhánh này.", template.display_name), {
                type: "warning",
            });
            return false;
        }
        const recipe = this.htTonMon?.recipes?.[values.product_id?.id];
        if (!recipe || this.htTonMon?.stock_ready === false) {
            return proceed;
        }
        const them = {};
        // Mã vạch số lượng áp dụng sau bước chọn biến thể trong POS.
        const code = opts.code;
        const qty = ["weight", "quantity"].includes(code?.type) ? code.value : values.qty;
        congDinhLuong(them, recipe, qty);
        if (!this.htConDuTon(this.htNguyenLieuTrongDon(order), them)) {
            this.notification.add(_t("Kho của quầy không đủ món %s.", template.display_name), { type: "warning" });
            return false;
        }
        return proceed;
    },
});

patch(ProductScreen.prototype, {
    setup() {
        super.setup(...arguments);
        this.htDialog = useService("dialog");
        let interval;
        onMounted(() => {
            this.pos.htTaiTonMon();
            interval = setInterval(() => this.pos.htTaiTonMon(), NHIP_CAP_NHAT);
        });
        onWillUnmount(() => {
            clearInterval(interval);
            this.pos.htCheDoTamHet = false;
        });
    },

    htBatTatCheDoTamHet() {
        this.pos.htCheDoTamHet = !this.pos.htCheDoTamHet;
    },

    htMoDanhSachTamHet() {
        this.htDialog.add(HtTamHetDialog, {});
    },
});

patch(OrderSummary.prototype, {
    htBaoNeuTangQuaTon(qty) {
        const selected = this.currentOrder.getSelectedOrderline();
        const line = selected?.combo_parent_id || selected;
        const message = line && this.pos.htKiemTraTangSoLuong(line, qty);
        if (message) {
            this.pos.notification.add(message, { type: "warning" });
            this.numberBuffer.reset();
        }
        return Boolean(message);
    },

    _setValue(val) {
        if (this.pos.numpadMode !== "quantity" || !this.htBaoNeuTangQuaTon(parseFloat(val))) {
            return super._setValue(val);
        }
    },

    async updateQuantityNumber(newQty) {
        return this.htBaoNeuTangQuaTon(newQty) ? false : super.updateQuantityNumber(newQty);
    },
});

patch(OptionalProductPopup.prototype, {
    htTonTopping(optionalProduct, qty) {
        return this.pos.htTrangThaiTonMon(optionalProduct.product_tmpl_id, qty);
    },

    async changeQuantity(optionalProduct, increase) {
        if (!increase || !this.htTonTopping(optionalProduct, optionalProduct.qty + 1)) {
            return super.changeQuantity(optionalProduct, increase);
        }
    },

    onInputChangeQuantity(optionalProduct, quantity) {
        const qty = parseInt(quantity, 10) || 0;
        if (qty <= optionalProduct.qty || !this.htTonTopping(optionalProduct, qty)) {
            return super.onInputChangeQuantity(optionalProduct, quantity);
        }
    },
});
