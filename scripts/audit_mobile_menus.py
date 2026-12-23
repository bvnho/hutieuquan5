"""Run with `odoo shell -d hutieu --no-http` to audit visible menu actions.

Server actions are inventoried by type. They are never executed by this audit.
"""
import json
from collections import Counter

ADMIN = env.ref("base.user_admin")
UI = env["hutieu.mobile.ui"].with_user(ADMIN)
WEB = env["ir.ui.menu"].with_user(ADMIN).load_web_menus(False)
APPS = UI.mobile_menus()
NATIVE_TAGS = {
    "hutieu_operations.board", "hutieu_workspace.board", "pos.ui",
}
NATIVE_SCREENS = {
    "discuss", "dashboards", "bank_rec", "open_items", "kiosk", "om_report",
    "barcode", "academy", "event_desk",
}
RECORD_VIEWS = {"list", "kanban", "form"}
REPORT_VIEWS = {"graph", "pivot"}


def app_ids(items):
    return {
        node["id"] for node in items
    } | {mid for node in items for mid in app_ids(node["children"])}


def classify(menu):
    model = menu["actionModel"]
    action_id = menu["actionID"]
    if model == "ir.actions.server":
        return "server", "Kiểm tra theo ngữ cảnh khi bấm; script không chạy action."
    action = env[model].sudo().browse(action_id).exists()
    if not action:
        return "web", "Action không tìm thấy."
    if model == "ir.actions.client" and action.tag in {
        "mail.discuss_notification_settings_action", "mail.discuss_call_settings_action",
    }:
        return "generic", "Biểu mẫu cài đặt Flutter."
    data = action._get_action_dict() if hasattr(action, "_get_action_dict") else action.read()[0]
    normalized = UI._normalize_action(data)
    kind = normalized.get("type")
    if normalized.get("model") == "om.pen.view":
        return "native", "Studio cấu trúc biểu mẫu."
    if (normalized.get("model") == "hr.leave.report.calendar"
            and normalized.get("views", [[False, False]])[0][1] == "calendar"):
        return "native", "Tổng quan ngày nghỉ."
    if kind == "native" and normalized.get("screen") in NATIVE_SCREENS:
        return "native", normalized["screen"]
    if kind == "client" and normalized.get("tag") in NATIVE_TAGS:
        return "native", normalized["tag"]
    if kind == "window":
        views = {v[1] for v in normalized.get("views", [])}
        rendered = RECORD_VIEWS | REPORT_VIEWS
        extra = views - rendered
        if extra:
            return ("partial" if views & rendered else "web", ", ".join(sorted(extra)))
        return "generic", ", ".join(sorted(views))
    return "web", normalized.get("tag") or kind or model


rows = []
visible_app = app_ids(APPS)


def visit(mid, parents=()):
    menu = WEB[mid]
    path = (*parents, menu["name"])
    if menu.get("actionID"):
        if mid not in visible_app:
            status, details = "missing_menu", "Không nằm trong cây menu mobile."
        else:
            try:
                with env.cr.savepoint():
                    status, details = classify(menu)
            except Exception as exc:
                status, details = "metadata_error", type(exc).__name__
        rows.append({
            "path": " → ".join(path), "category": status, "details": details,
            "menu_id": mid, "action_id": menu["actionID"],
        })
    for child in menu.get("children", []):
        visit(child, path)


try:
    for app in WEB["root"]["children"]:
        visit(app)
    print("MOBILE_MENU_AUDIT " + json.dumps({
        "apps_web": len(WEB["root"]["children"]), "apps_mobile": len(APPS),
        "menu_action_count": len(rows), "counts": dict(Counter(row["category"] for row in rows)),
        "rows": rows,
    }, ensure_ascii=False))
finally:
    env.cr.rollback()
