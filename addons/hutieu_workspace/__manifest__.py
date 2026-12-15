{
    "name": "Quán hủ tiếu • Không gian nội bộ",
    "version": "19.0.3.0.0",
    "summary": "Công việc nội bộ, chất lượng, sản xuất, dịch vụ, thuê bao và cho thuê",
    "author": "Hủ tiếu Quận 5",
    "license": "LGPL-3",
    "depends": ["hutieu_operations", "hr_recruitment", "mrp", "stock", "account", "mass_mailing", "rpc"],
    "data": ["security/bridge.xml", "security/ir.model.access.csv", "security/rules.xml",
             "views/workspace.xml", "data/billing.xml", "data/social.xml"],
    "assets": {"web.assets_backend": ["hutieu_workspace/static/src/*"]},
    "application": True,
}
