{
    "name": "Giao diện trang chủ Hủ Tiếu",
    "version": "19.0.1.5.1",
    "category": "Website/Website",
    "summary": "Giao diện trang chủ theo nhận diện Hủ tiếu Quận 5",
    "author": "Hủ tiếu Quận 5",
    "depends": ["hutieu_shop", "website", "website_hr_recruitment"],
    "auto_install": True,
    "data": ["views/website.xml", "views/tuyen_dung.xml", "data/website.xml"],
    "assets": {
        "web.assets_frontend": [
            ("after", "website/static/src/scss/primary_variables.scss",
             "hutieu_website_style/static/src/bien.scss"),
            "hutieu_website_style/static/src/home.scss",
        ],
        "web.assets_backend": [
            "hutieu_website_style/static/src/backend.scss",
        ],
    },
    "license": "LGPL-3",
}
