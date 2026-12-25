import { onMounted, useState } from "@odoo/owl";
import { _t } from "@web/core/l10n/translation";
import { useBus, useService } from "@web/core/utils/hooks";
import { patch } from "@web/core/utils/patch";
import { NavBar } from "@web/webclient/navbar/navbar";

const BRANCH_APP = "hutieu_shop.menu_hutieu_root";
// Menu gốc được gom theo nhóm việc. "phang" = hiện thẳng các mục con, khỏi bấm mở. Menu lạ rơi vào nhóm cuối.
const NHOM_MENU = [
    { id: "ngay", ten: _t("Việc hằng ngày"), menu: ["hutieu_shop.menu_hutieu_operations", "hutieu_workspace.workspace_menu"], phang: true },
    { id: "quan", ten: _t("Quản lý quán"), menu: ["hutieu_shop.menu_hutieu_catalog", "hutieu_shop.menu_hutieu_inventory", "hutieu_shop.menu_hutieu_staff"] },
    { id: "tien", ten: _t("Tiền và báo cáo"), menu: ["hutieu_payroll_vn.menu_hutieu_payroll", "hutieu_accounting_vn.menu_hutieu_accounting", "hutieu_shop.menu_hutieu_reporting"] },
];
const SECTION_ICONS = {
    "hutieu_shop.menu_hutieu_pos": "fa-desktop",
    "hutieu_shop.menu_hutieu_broth": "fa-fire",
    "hutieu_shop.menu_hutieu_purchase": "fa-truck",
    "hutieu_shop.menu_hutieu_operations": "fa-tasks",
    "hutieu_workspace.workspace_menu": "fa-columns",
    "hutieu_shop.menu_hutieu_catalog": "fa-book",
    "hutieu_shop.menu_hutieu_inventory": "fa-cubes",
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

patch(NavBar.prototype, {
    setup() {
        super.setup();
        this.hutieuNav = useState({ compact: false, openSection: null, actionId: null, quay: [], dangMoQuay: false });
        this.hutieuOrm = useService("orm");
        onMounted(() => this.hutieuTaiQuay());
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
        this.hutieuNav.compact = !this.hutieuNav.compact;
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
