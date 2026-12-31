"""POS mobile. All mutations run within the caller's Odoo transaction."""
from uuid import UUID

from odoo import Command, api, models
from odoo.exceptions import AccessError, UserError


def _integer(value, minimum=1, maximum=10**12):
    if type(value) is not int or not minimum <= value <= maximum:
        raise UserError("Số lượng hoặc số tiền không hợp lệ.")
    return value


class MobilePos(models.Model):
    _inherit = "pos.order"

    @api.model
    def _mobile_authorize(self):
        if not self.env.user.has_group("point_of_sale.group_pos_user"):
            raise AccessError("Cần quyền bán hàng POS.")
        self.check_access("create")

    @api.model
    def _mobile_session(self, session_id, state):
        self._mobile_authorize()
        session = self.env["pos.session"].search([
            ("id", "=", _integer(session_id)), ("company_id", "=", self.env.company.id),
            ("state", "=", state),
        ])
        if not session:
            raise UserError("Ca đã thay đổi. Hãy tải lại quầy.")
        # Serialize checkout with closing control. Odoo retries a concurrent update.
        self.env.cr.execute("SELECT id FROM pos_session WHERE id = %s FOR UPDATE", [session.id])
        return session

    @api.model
    def _mobile_menu(self, session):
        config = session.config_id
        if session.update_stock_at_closing:
            raise UserError("Cần ca cập nhật kho theo thời gian thực.")
        if config.currency_id.name != "VND" or config.cash_rounding or config.pricelist_id or config.default_fiscal_position_id:
            raise UserError("Quầy cần dùng VND và giá niêm yết, không làm tròn hoặc áp dụng vị thế tài chính.")
        employee = self.env.user.employee_id
        if config.module_pos_hr and (not employee or employee in config.minimal_employee_ids):
            raise AccessError("Cần tài khoản liên kết nhân viên có quyền thu ngân.")
        methods = session.payment_method_ids.filtered(
            lambda m: m.active and m.company_id == self.env.company and m.type in ("cash", "bank")
            and m.payment_method_type == "none" and not m.use_payment_terminal
            and not m.split_transactions and not m._is_online_payment()
        )
        domain = self.env["product.template"]._load_pos_data_domain({}, config)
        templates = self.env["product.template"].search([
            *domain, ("hutieu_type", "in", ["dish", "drink", "topping"]),
            ("type", "=", "consu"), ("taxes_id", "=", False),
        ])
        # Đồ uống theo dõi lô vẫn bán được: máy chủ tự trừ lô còn hạn (stock_expiry.py). Chỉ hàng có số sê-ri là không.
        products = templates.product_variant_ids.filtered(
            lambda p: p.tracking != "serial" and p.lst_price > 0 and p.lst_price == int(p.lst_price)
        )
        # Món chưa có định lượng vẫn bán được như POS web, chỉ là chưa trừ kho nguyên liệu.
        return products, methods

    @api.model
    def hutieu_mobile_counters(self):
        self._mobile_authorize()
        sessions = self.env["pos.session"].search([
            ("company_id", "=", self.env.company.id), ("state", "in", ("opened", "opening_control")),
        ])
        result = []
        for session in sessions:
            item = {"id": session.id, "config_id": session.config_id.id, "name": session.config_id.name,
                    "state": session.state,
                    "can_open": session.user_id == self.env.user or self.env.user.has_group("point_of_sale.group_pos_manager")}
            try:
                products, methods = self._mobile_menu(session)
                paused_ids = self.env["hutieu.pos.tam.het"].sudo()._paused_template_ids(self.env.company.id)
                item.update(
                    products=[{"id": p.id, "name": p.display_name, "category": p.hutieu_type,
                               "price": int(p.lst_price), "paused": p.product_tmpl_id.id in paused_ids} for p in products],
                    methods=[{"id": m.id, "name": m.name, "cash": m.type == "cash"} for m in methods],
                )
            except UserError as exc:
                item["error"] = str(exc)
            result.append(item)
        # Quầy đã đóng ca: vẫn hiện để mở ca mới ngay trên app, chưa tạo ca lúc xem danh sách.
        closed = self.env["pos.config"].search([
            ("company_id", "=", self.env.company.id), ("id", "not in", sessions.config_id.ids),
        ])
        result += [{"id": False, "config_id": config.id, "name": config.name, "state": "closed",
                    "can_open": True} for config in closed if not config.has_active_session]
        return result

    @api.model
    def _mobile_new_session(self, config_id):
        """Tạo ca cho quầy đang đóng, qua đúng các bước kiểm tra của nút Mở ca trên web."""
        self._mobile_authorize()
        config = self.env["pos.config"].search([
            ("id", "=", _integer(config_id)), ("company_id", "=", self.env.company.id),
        ])
        if not config:
            raise UserError("Quầy không còn hoạt động. Hãy tải lại.")
        # Hai máy cùng bấm: máy sau đợi rồi thấy ca đã có.
        self.env.cr.execute("SELECT id FROM pos_config WHERE id = %s FOR UPDATE", [config.id])
        if self.env["pos.session"].search_count([("config_id", "=", config.id), ("state", "!=", "closed")], limit=1):
            raise UserError("Quầy vừa được mở ca. Hãy tải lại.")
        config.open_ui()
        session = self.env["pos.session"].search([
            ("config_id", "=", config.id), ("state", "=", "opening_control"),
        ], limit=1)
        if not session:
            raise UserError("Quầy chưa đủ cấu hình để mở ca. Hãy mở quầy này trên web một lần.")
        return session

    @api.model
    def hutieu_mobile_open(self, session_id, cash, config_id=False):
        session = (self._mobile_session(session_id, "opening_control") if session_id
                   else self._mobile_new_session(config_id))
        if session.user_id != self.env.user and not self.env.user.has_group("point_of_sale.group_pos_manager"):
            raise AccessError("Chỉ người phụ trách hoặc quản lý được mở ca.")
        self._mobile_menu(session)
        session.set_opening_control(_integer(cash, 0), "Mở ca từ ứng dụng di động")
        return True

    def _mobile_receipt(self):
        self.ensure_one()
        return {"id": self.id, "number": self.pos_reference, "total": int(self.amount_total),
                "change": int(self.amount_return), "pickings": self.picking_ids.mapped("name")}

    @api.model
    def hutieu_mobile_pay(self, session_id, token, lines, method_id, received):
        self._mobile_authorize()
        self = self.with_context({}, lang=self.env.lang, tz=self.env.user.tz,
                                 allowed_company_ids=[self.env.company.id])
        try:
            if str(UUID(token)) != token or UUID(token).version != 4:
                raise ValueError
        except (TypeError, ValueError, AttributeError):
            raise UserError("Mã giao dịch không hợp lệ.") from None
        _integer(method_id)
        _integer(session_id)
        _integer(received)
        if not isinstance(lines, list) or not 1 <= len(lines) <= 100:
            raise UserError("Giỏ hàng phải có từ 1 đến 100 dòng.")
        basket = {}
        for row in lines:
            if not isinstance(row, dict):
                raise UserError("Dòng hàng không hợp lệ.")
            pid = _integer(row.get("id"))
            if pid in basket:
                raise UserError("Món bị lặp trong giỏ.")
            basket[pid] = (_integer(row.get("qty"), maximum=999), _integer(row.get("price")))

        # pos.order.uuid has a unique constraint, including across concurrent requests.
        old = self.search([("uuid", "=", token)], limit=1)
        if old:
            if (old.user_id != self.env.user or old.company_id != self.env.company
                    or old.session_id.id != session_id or old.state not in ("paid", "done", "invoiced")
                    or {l.product_id.id: (l.qty, l.price_unit) for l in old.lines} != basket
                    or old.payment_ids.payment_method_id.ids != [method_id]
                    or old.amount_total + old.amount_return != received):
                raise UserError("Mã giao dịch đã dùng. Hãy đối chiếu đơn trên Odoo.")
            return old._mobile_receipt()

        session = self._mobile_session(session_id, "opened")
        products, methods = self._mobile_menu(session)
        method = methods.filtered(lambda m: m.id == method_id)
        if not method:
            raise UserError("Phương thức thanh toán không còn khả dụng.")
        menu = {p.id: p for p in products}
        paused_ids = self.env["hutieu.pos.tam.het"].sudo()._paused_template_ids(self.env.company.id)
        commands = []
        total = 0
        for pid, (qty, price) in basket.items():
            product = menu.get(pid)
            if not product or product.lst_price != price:
                raise UserError("Món hoặc giá đã thay đổi. Hãy tải lại quầy.")
            if product.product_tmpl_id.id in paused_ids:
                raise UserError(f"{product.display_name} đang tạm hết ở chi nhánh này.")
            subtotal = price * qty
            total += subtotal
            commands.append(Command.create({
                "product_id": pid, "full_product_name": product.display_name, "qty": qty,
                "price_unit": price, "price_subtotal": subtotal, "price_subtotal_incl": subtotal,
            }))
        if received < total or (method.type != "cash" and received != total):
            raise UserError("Số tiền nhận không khớp với đơn hàng.")
        order = self.create({
            "session_id": session.id, "user_id": self.env.uid, "employee_id": self.env.user.employee_id.id,
            "uuid": token, "lines": commands, "amount_tax": 0, "amount_total": total,
            "amount_paid": 0, "amount_return": 0,
        })
        payment = {"pos_order_id": order.id, "payment_method_id": method.id}
        order.add_payment(dict(payment, amount=received))
        if received > total:
            order.add_payment(dict(payment, amount=total - received, is_change=True))
        order._compute_prices()
        if order.amount_total != total or order.amount_paid != total:
            raise UserError("Tổng tiền trên Odoo đã thay đổi.")
        order.action_pos_order_paid()
        # POS cashiers cannot read purchase lines used by stock.move when merging
        # kit components. Elevate only the stock steps on this validated order.
        stock_order = order.sudo()
        stock_order._create_order_picking()
        stock_order._compute_total_cost_in_real_time()
        order._ensure_access_token()
        if not order.picking_ids or any(p.state != "done" for p in order.picking_ids):
            raise UserError("Không xuất được kho. Odoo đã hủy giao dịch.")
        session.config_id.notify_synchronisation(session.id, "mobile")
        return order._mobile_receipt()

