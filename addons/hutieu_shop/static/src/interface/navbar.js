import { onMounted, useEffect, useExternalListener, useState } from "@odoo/owl";
import { browser } from "@web/core/browser/browser";
import { _t } from "@web/core/l10n/translation";
import { user } from "@web/core/user";
import { useBus, useService } from "@web/core/utils/hooks";
import { patch } from "@web/core/utils/patch";
import { NavBar } from "@web/webclient/navbar/navbar";

const BRANCH_APP = "hutieu_shop.menu_hutieu_root";
const DISCUSS_APP = "mail.menu_root_discuss";
const NHO_THU_GON = "hutieu.thanh_ben_thu_gon";
const DA_MO_CA_CHUOI = "hutieu.da_mo_ca_chuoi";
// Khớp --ht-rail-time và --ht-rail-ease trong backend.scss
const TRUOT = { duration: 320, easing: "cubic-bezier(.32, .72, 0, 1)" };
// Menu gốc được gom theo nhóm việc. "phang" = hiện thẳng các mục con, khỏi bấm mở. Menu lạ rơi vào nhóm cuối.
const NHOM_MENU = [
    { id: "ngay", ten: _t("Việc hằng ngày"), menu: ["hutieu_shop.menu_hutieu_operations", "hutieu_workspace.workspace_menu"], phang: true },
    { id: "quan", ten: _t("Quản lý quán"), menu: ["hutieu_shop.menu_hutieu_catalog", "hutieu_shop.menu_hutieu_inventory", "hutieu_shop.menu_hutieu_suppliers", "hutieu_shop.menu_hutieu_staff"] },
    { id: "tien", ten: _t("Tiền và báo cáo"), menu: ["hutieu_payroll_vn.menu_hutieu_payroll", "hutieu_accounting_vn.menu_hutieu_accounting", "hutieu_shop.menu_hutieu_reporting"] },
];
const SECTION_ICONS = {
    "hutieu_shop.menu_hutieu_pos": "fa-desktop",
    "hutieu_shop.menu_hutieu_broth": "fa-fire",
    "hutieu_shop.menu_hutieu_purchase": "fa-truck",
    "hutieu_operations.menu_hutieu_appointment": "fa-calendar-check-o",
    "hutieu_shop.menu_hutieu_operations": "fa-tasks",
    "hutieu_workspace.workspace_menu": "fa-columns",
    "hutieu_shop.menu_hutieu_catalog": "fa-book",
    "hutieu_shop.menu_hutieu_inventory": "fa-cubes",
    "hutieu_shop.menu_hutieu_suppliers": "fa-address-book-o",
    "hutieu_shop.menu_hutieu_staff": "fa-users",
    "hutieu_payroll_vn.menu_hutieu_payroll": "fa-money",
    "hutieu_accounting_vn.menu_hutieu_accounting": "fa-calculator",
    "hutieu_shop.menu_hutieu_reporting": "fa-line-chart",
};

function containsAction(menu, actionId) {
    if (!actionId) {
        return false;
    }
    return menu.actionID === actionId ||
        menu.childrenTree?.some((child) => containsAction(child, actionId));
}

/**
 * Odoo mở lần đầu chỉ chọn công ty mẹ, nên người quản lý cả chuỗi không thấy nhân viên, đơn hàng của chi nhánh.
 * Chọn sẵn mọi chi nhánh đúng một lần cho mỗi người trên trình duyệt này; sau đó tự bỏ chọn thì được giữ.
 */
function moCaChuoi() {
    const khoa = `${DA_MO_CA_CHUOI}.${user.userId}`;
    if (browser.localStorage.getItem(khoa)) {
        return;
    }
    browser.localStorage.setItem(khoa, "1");
    if (user.activeCompanies.length !== 1) {
        return;
    }
    const [me] = user.activeCompanies;
    const chiNhanh = user.allowedCompanies.filter((c) => me.child_ids?.includes(c.id)).map((c) => c.id);
    if (chiNhanh.length) {
        user.activateCompanies([me.id, ...chiNhanh], { includeChildCompanies: false, reload: true });
    }
}

patch(NavBar.prototype, {
    setup() {
        super.setup();
        this.hutieuNav = useState({ compact: browser.localStorage.getItem(NHO_THU_GON) === "1", openSection: null, actionId: null, quay: [], dangMoQuay: false });
        this.hutieuOrm = useService("orm");
        this.hutieuMail = useService("mail.store");
        useEffect(() => this.hutieuTruotRail(), () => [this.hutieuNav.compact]);
        onMounted(() => this.hutieuTaiQuay());
        onMounted(moCaChuoi);
        // UI-UPDATED phát sau khi màn hình mới đã hiện; UPDATE phát trước nên mục sáng bị chậm một nhịp.
        useBus(this.env.bus, "ACTION_MANAGER:UI-UPDATED", () => {
            let actionId = this.actionService.currentController?.action.id;
            // Menu chạy action server (vd. báo cáo B01) mở ra màn hình có mã khác: giữ sáng mục vừa bấm.
            if (!this.currentAppSections.some((section) => containsAction(section, actionId))) {
                actionId = this.hutieuMenuVuaBam?.actionID ?? actionId;
            }
            if (this.hutieuNav.actionId === actionId) {
                return;
            }
            this.hutieuNav.actionId = actionId;
            this.hutieuNav.openSection =
                this.currentAppSections.find((section) => containsAction(section, actionId))?.id ?? null;
        });
        // Odoo đo thanh trên trước khi font tải xong: đo lại để mục cuối không đè lên biểu tượng bên phải
        useExternalListener(document.fonts, "loadingdone", () => this.adapt());
    },

    get hutieuShowRail() {
        return !this.ui.isSmall && !this.isScopedApp && !this.shouldDisplayWebsiteSystray;
    },

    get hutieuIsBranch() {
        return this.currentApp?.xmlid === BRANCH_APP;
    },

    onNavBarDropdownItemSelection(menu) {
        this.hutieuMenuVuaBam = menu;
        return super.onNavBarDropdownItemSelection(menu);
    },

    get hutieuNhomMenu() {
        const muc = this.currentAppSections;
        const daXep = new Set(NHOM_MENU.flatMap((nhom) => nhom.menu));
        const nhomMenu = NHOM_MENU.map((nhom) => ({
            ...nhom,
            muc: muc
                .filter((m) => nhom.menu.includes(m.xmlid))
                .flatMap((m) => (nhom.phang && m.childrenTree.length ? m.childrenTree : [m])),
        }));
        nhomMenu.push({ id: "khac", ten: _t("Khác"), muc: muc.filter((m) => !daXep.has(m.xmlid)) });
        let phimTat = 0;
        return nhomMenu
            .filter((nhom) => nhom.muc.length)
            .map((nhom) => ({
                ...nhom,
                muc: nhom.muc.map((menu) => {
                    phimTat++;
                    return { menu, phimTat: phimTat <= 10 ? String(phimTat % 10) : undefined };
                }),
            }));
    },

    async hutieuTaiQuay() {
        try {
            this.hutieuNav.quay = await this.hutieuOrm.silent.call("pos.config", "hutieu_quay_ban", []);
        } catch {
            this.hutieuNav.quay = []; // không có quyền hoặc mất mạng: vẫn vào được bằng menu Bán hàng (POS)
        }
    },

    async hutieuMoQuay(quay) {
        if (this.hutieuNav.dangMoQuay) {
            return;
        }
        this.hutieuNav.dangMoQuay = true;
        try {
            // Mở ca trong đúng chi nhánh của quầy, không theo công ty đang chọn ở góc phải.
            const action = await this.hutieuOrm.call("pos.config", "open_ui", [[quay.id]], {
                context: { allowed_company_ids: [quay.cong_ty_id] },
            });
            await this.actionService.doAction(action);
        } finally {
            this.hutieuNav.dangMoQuay = false;
        }
    },

    get hutieuFoldLabel() {
        return this.hutieuNav.compact ? _t("Mở rộng thanh bên") : _t("Thu gọn thanh bên");
    },

    hutieuFoldRail() {
        this.hutieuTruocGap = this.hutieuDoRail();
        this.hutieuNav.compact = !this.hutieuNav.compact;
        browser.localStorage.setItem(NHO_THU_GON, this.hutieuNav.compact ? "1" : "0");
    },

    /** Bề rộng thanh bên và mép trái của những phần nằm cạnh nó, tính theo vị trí đang thấy trên màn hình. */
    hutieuDoRail() {
        const header = this.root.el;
        const rail = header.querySelector(".ht_ui_rail");
        const phan = [
            ...header.querySelectorAll(".o_navbar_apps_menu, .o_menu_brand, .o_menu_sections"),
            ...header.parentElement.querySelectorAll(":scope > .o_action_manager"),
        ];
        return { rail, rong: rail?.offsetWidth, trai: new Map(phan.map((el) => [el, el.getBoundingClientRect().left])) };
    },

    /**
     * Nội dung đổi bề rộng đúng một lần rồi trượt bằng transform, nên danh sách nhiều dòng không phải dàn lại từng khung hình.
     * Bấm ngược lúc đang trượt thì chạy tiếp từ chỗ đang đứng.
     */
    hutieuTruotRail() {
        const truoc = this.hutieuTruocGap;
        this.hutieuTruocGap = null;
        if (!truoc?.rail) {
            return;
        }
        this.hutieuDangTruot?.forEach((hieuUng) => hieuUng.cancel());
        this.hutieuDangTruot = [];
        this.adapt(); // thanh trên rộng hẹp khác đi: tính lại menu nào phải gom vào nút "+"
        if (browser.matchMedia("(prefers-reduced-motion: reduce)").matches) {
            return;
        }
        const sau = this.hutieuDoRail();
        this.hutieuDangTruot.push(
            sau.rail.animate([{ width: `${truoc.rong}px` }, { width: `${sau.rong}px` }], TRUOT)
        );
        for (const [el, trai] of sau.trai) {
            const lech = (truoc.trai.get(el) ?? trai) - trai;
            if (lech) {
                this.hutieuDangTruot.push(
                    el.animate([{ transform: `translateX(${lech}px)` }, { transform: "none" }], TRUOT)
                );
            }
        }
    },

    /** Thu gọn chỉ còn biểu tượng nên hiện tên ngay cạnh khi rê chuột; mở rộng thì dùng title thường. */
    hutieuTenMuc(ten, attrs = {}) {
        if (!this.hutieuNav.compact) {
            return { title: ten, ...attrs };
        }
        return {
            "data-tooltip-template": "hutieu_shop.RailTip",
            "data-tooltip-info": JSON.stringify({ ten }),
            "data-tooltip-position": "right",
            "data-tooltip-delay": "60",
            ...attrs,
        };
    },

    /** Dịch vụ chú thích của Odoo chỉ nghe chuột: báo giúp khi người dùng đi bằng phím Tab. */
    hutieuTenKhiTab(ev) {
        const muc = ev.target.closest("[data-tooltip-template]");
        if (muc && (ev.type === "focusout" || muc.matches(":focus-visible"))) {
            muc.dispatchEvent(new MouseEvent(ev.type === "focusin" ? "mouseenter" : "mouseleave"));
        }
    },

    hutieuChuaDoc(app) {
        return app.xmlid === DISCUSS_APP ? this.hutieuMail.globalCounter : 0;
    },

    hutieuOpenMobileApps() {
        if (this.state.isAppMenuSidebarOpened && this.state.isAllAppsMenuOpened) {
            this._closeAppMenuSidebar();
            return;
        }
        this.state.isAllAppsMenuOpened = true;
        this.state.isAppMenuSidebarOpened = true;
    },

    hutieuToggleSection(section) {
        this.hutieuNav.openSection = this.hutieuNav.openSection === section.id ? null : section.id;
    },

    hutieuSectionIcon(section) {
        return SECTION_ICONS[section.xmlid] || "fa-folder-o";
    },

    hutieuIsActive(menu) {
        return containsAction(menu, this.hutieuNav.actionId);
    },
});
