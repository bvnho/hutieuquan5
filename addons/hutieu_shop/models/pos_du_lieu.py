"""Dữ liệu thêm cho máy POS: loại món (tô / topping) và khách nội bộ (nhân viên, công ty mình)."""
from odoo import api, fields, models


class ProductTemplate(models.Model):
    _inherit = "product.template"

    @api.model
    def _load_pos_data_fields(self, config_id):
        return [*super()._load_pos_data_fields(config_id), "hutieu_type"]


class ResPartner(models.Model):
    _inherit = "res.partner"

    hutieu_noi_bo = fields.Boolean("Nội bộ (nhân viên, công ty)", compute="_compute_hutieu_noi_bo", compute_sudo=True)

    def _compute_hutieu_noi_bo(self):
        noi_bo = set(self.env["hr.employee"].with_context(active_test=False).search(
            [("work_contact_id", "in", self.ids)]).work_contact_id.ids)
        noi_bo |= set(self.env["res.users"].with_context(active_test=False).search(
            [("partner_id", "in", self.ids), ("share", "=", False)]).partner_id.ids)
        noi_bo |= set(self.env["res.company"].with_context(active_test=False).search(
            [("partner_id", "in", self.ids)]).partner_id.ids)
        for partner in self:
            partner.hutieu_noi_bo = partner.id in noi_bo

    @api.model
    def _load_pos_data_fields(self, config):
        return [*super()._load_pos_data_fields(config), "hutieu_noi_bo"]
