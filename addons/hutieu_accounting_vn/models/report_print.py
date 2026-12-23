from odoo import api, models


class AccountingPdf(models.AbstractModel):
    _inherit = "report.om_report_engine.report_dynamic"

    @api.model
    def _get_report_values(self, docids, data=None):
        values = super()._get_report_values(docids, data=data)
        export = values["export"]
        labels = {}
        if self.env.lang == "vi_VN":
            labels = {"Horizontal Group": "Nhóm ngang", "Amounts": "Hiển thị số tiền"}
        defaults = {("Horizontal Group", "No horizontal group"), ("Amounts", "With decimals")}
        export["filters"] = [
            (labels.get(label, label), labels.get(value, value))
            for label, value in export["filters"]
            if value and (label, value) not in defaults
        ]
        return values
