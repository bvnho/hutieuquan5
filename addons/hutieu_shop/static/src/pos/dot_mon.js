/**
 * Đợt món: chỉ cho bấm khi thao tác có nghĩa.
 *
 * - Thêm đợt: đơn phải có bàn hoặc tên, đã có món, và không còn đợt nào đang trống.
 * - Bỏ được đợt trống lỡ thêm; còn lại một đợt chưa gửi thì đơn trở về bình thường.
 * - Gửi bếp theo thứ tự, không gửi đợt sau khi đợt trước chưa gửi.
 * - Đợt đã gửi bếp thì khóa: không chọn để thêm món, không chuyển món vào hoặc ra.
 */
import { patch } from "@web/core/utils/patch";
import { PosOrder } from "@point_of_sale/app/models/pos_order";
import { PosStore } from "@point_of_sale/app/services/pos_store";
import { makeAwaitable } from "@point_of_sale/app/utils/make_awaitable_dialog";
import { SelectionPopup } from "@point_of_sale/app/components/popups/selection_popup/selection_popup";
import { ActionpadWidget } from "@point_of_sale/app/screens/product_screen/action_pad/action_pad";
import { ControlButtons } from "@point_of_sale/app/screens/product_screen/control_buttons/control_buttons";
import { OrderCourse } from "@pos_restaurant/app/components/order_course/order_course";
import { xepToppingTheoTo } from "./topping";

patch(PosOrder.prototype, {
    /** Vì sao chưa thêm được đợt món; chuỗi rỗng là thêm được. */
    get htLyDoChuaThemDot() {
        if (this.isDirectSale) {
            return "Chọn bàn hoặc đặt tên đơn trước";
        }
        if (!this.lines.length) {
            return "Chọn món trước";
        }
        const trong = this.courses.find((dot) => !dot.fired && dot.isEmpty());
        return trong ? `${trong.name} chưa có món` : "";
    },

    htBoDotTrong(dot) {
        if (dot.fired || !dot.isEmpty()) {
            return;
        }
        this.deselectCourse();
        dot.delete();
        const conLai = this.courses;
        if (conLai.length === 1 && !conLai[0].fired) {
            [...conLai[0].lines].forEach((line) => (line.course_id = undefined));
            conLai[0].delete();
            return;
        }
        conLai.forEach((d, i) => (d.index = i + 1));
        this.ensureCourseSelection();
    },
});

patch(PosStore.prototype, {
    addCourse() {
        const order = this.getOrder();
        if (!order || order.isRefund || order.htLyDoChuaThemDot) {
            return;
        }
        return super.addCourse();
    },

    /** Món sẽ chuyển và các đợt nhận được; undefined khi không có gì để chuyển. */
    htChuyenDot() {
        const order = this.getOrder();
        const chon = order?.getSelectedOrderline();
        const mon = chon?.htTo || chon?.combo_parent_id || chon;
        const tuDot = mon ? mon.course_id : order?.getSelectedCourse();
        if (!tuDot || tuDot.fired) {
            return;
        }
        const lines = mon ? [mon, ...(mon.combo_line_ids || []), ...mon.htTopping] : [...tuDot.lines];
        const den = order.courses.filter((d) => !d.fired && d.uuid !== tuDot.uuid);
        return lines.length && den.length ? { mon, tuDot, lines, den } : undefined;
    },

    async transferLinesToCourse() {
        const chuyen = this.htChuyenDot();
        if (!chuyen) {
            return;
        }
        const { mon, tuDot, lines, den } = chuyen;
        const dich = await makeAwaitable(this.dialog, SelectionPopup, {
            title: mon
                ? `Chuyển "${mon.getFullProductName()}" sang đợt nào?`
                : `Chuyển tất cả món của ${tuDot.name} sang đợt nào?`,
            list: den.map((d) => ({ id: d.id, label: d.name, isSelected: false, item: d })),
        });
        if (dich) {
            lines.forEach((line) => (line.course_id = dich));
            this.getOrder().selectCourse(dich);
        }
    },
});

patch(ActionpadWidget.prototype, {
    getCourseToFire() {
        const dot = super.getCourseToFire();
        const conDotTruoc =
            dot &&
            this.currentOrder.courses.some((d) => d.index < dot.index && d.isReadyToFire());
        return conDotTruoc ? undefined : dot;
    },
});

patch(ControlButtons.prototype, {
    showTransferCourse() {
        return Boolean(this.pos.htChuyenDot());
    },
});

patch(OrderCourse.prototype, {
    get comboSortedLines() {
        return xepToppingTheoTo(super.comboSortedLines);
    },
    clickCourse(evt, course) {
        if (!course.fired) {
            super.clickCourse(evt, course);
        }
    },
});
