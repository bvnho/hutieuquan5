import { useState } from "@odoo/owl";
import { _t } from "@web/core/l10n/translation";
import { useBus } from "@web/core/utils/hooks";
import { patch } from "@web/core/utils/patch";
import { NavBar } from "@web/webclient/navbar/navbar";

const BRANCH_APP = "hutieu_shop.menu_hutieu_root";
const SECTION_ICONS = {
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
        this.hutieuNav = useState({ compact: false, openSection: null, actionId: null });
        useBus(this.env.bus, "ACTION_MANAGER:UPDATE", () => {
            const actionId = this.actionService.currentController?.action.id;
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
