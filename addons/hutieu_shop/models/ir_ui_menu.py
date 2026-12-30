from odoo import models


HIDDEN_MENU_XMLIDS = (
    "om_hospital.menu_hospital_root",
    "om_academy.academy_root_menu",
    "base.menu_tests",
    "om_shopify.om_shopify_menu_root",
    "om_woocommerce.om_woocommerce_menu_root",
    "om_magento.om_magento_menu_root",
    "fleet.menu_root",
    "lunch.menu_lunch",
    "website_slides.website_slides_menu_root",
    "website_slides.menu_slide_channel_pages",
    "hr_skills_slides.menu_learnings_training_attendances_elearning",
)


class IrUiMenu(models.Model):
    _inherit = "ir.ui.menu"

    def _filter_visible_menus(self):
        menus = super()._filter_visible_menus()

        # The optional apps may be absent from a local database.
        hidden_menus = self.browse()
        for xmlid in HIDDEN_MENU_XMLIDS:
            menu = self.env.ref(xmlid, raise_if_not_found=False)
            if menu:
                hidden_menus |= menu
        return menus - hidden_menus
