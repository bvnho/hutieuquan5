"""POS native trên điện thoại: bàn, topping theo từng tô, ghi chú, đơn hôm nay, đóng ca.

Dùng lại các bước kiểm tra của hutieu_shop (quyền thu ngân, ca, thực đơn, phương thức thanh toán).
"""
from uuid import UUID, uuid4

import pytz

from odoo import Command, api, fields, models
from odoo.exceptions import AccessError, UserError

from odoo.addons.hutieu_shop.models.mobile_pos import _integer


class HutieuMobileSell(models.Model):
    _inherit = "pos.order"

    @api.model
    def _mobile_day_start(self):
        """0 giờ hôm nay theo giờ quán, đổi sang UTC để so với date_order."""
        tz = pytz.timezone(self.env.user.tz or "Asia/Ho_Chi_Minh")
        now = pytz.utc.localize(fields.Datetime.now()).astimezone(tz)
        return now.replace(hour=0, minute=0, second=0, microsecond=0).astimezone(pytz.utc).replace(tzinfo=None)

    # ------------------------------------------------------------------ bàn
    @api.model
    def hutieu_mobile_tables(self, session_id):
        session = self._mobile_session(session_id, "opened")
        floors = session.config_id.floor_ids if "floor_ids" in session.config_id._fields else []
        start = self._mobile_day_start()
        result = []
        for floor in floors:
            tables = []
            for t in floor.table_ids.filtered("active").sorted(lambda t: (t.table_number, t.id)):
                tables.append({"id": t.id, "name": f"Bàn {t.table_number}", "seats": t.seats,
                               "orders_today": self.search_count([("table_id", "=", t.id), ("date_order", ">=", start)])})
            result.append({"id": floor.id, "name": floor.name, "tables": tables})
        return result

    # ------------------------------------------------------------------ thanh toán
    def _mobile_order_lines(self, products, lines):
        """lines = [{id, qty, price, note, toppings: [{id, qty, price}]}] -> (commands, total)."""
        if not isinstance(lines, list) or not 1 <= len(lines) <= 100:
            raise UserError("Giỏ hàng phải có từ 1 đến 100 món.")
        menu = {p.id: p for p in products}
        paused_ids = self.env["hutieu.pos.tam.het"].sudo()._paused_template_ids(self.env.company.id)
        commands, total = [], 0

        def add(row, prefix="", note="", uuid=None, dish_uuid=False):
            nonlocal total
            if not isinstance(row, dict):
                raise UserError("Dòng hàng không hợp lệ.")
            product = menu.get(_integer(row.get("id")))
            qty, price = _integer(row.get("qty"), maximum=999), _integer(row.get("price"))
            if not product or product.lst_price != price:
                raise UserError("Món hoặc giá đã thay đổi. Hãy tải lại quầy.")
            if product.product_tmpl_id.id in paused_ids:
                raise UserError(f"{product.display_name} đang tạm hết ở chi nhánh này.")
            subtotal = price * qty
            total += subtotal
            commands.append(Command.create({
                "product_id": product.id, "full_product_name": prefix + product.display_name, "qty": qty,
                "price_unit": price, "price_subtotal": subtotal, "price_subtotal_incl": subtotal,
                "customer_note": (note or "")[:200] or False,
                "uuid": uuid or str(uuid4()), "hutieu_dish_uuid": dish_uuid,
            }))
            return product

        for row in lines:
            dish_uuid = str(uuid4())
            dish = add(row, note=str(row.get("note") or "").strip(), uuid=dish_uuid)
            toppings = row.get("toppings") or []
            if not isinstance(toppings, list) or len(toppings) > 20:
                raise UserError("Topping không hợp lệ.")
            for t in toppings:
                if not isinstance(t, dict) or menu.get(t.get("id")) is None or menu[t["id"]].hutieu_type != "topping":
                    raise UserError("Topping không có trong thực đơn.")
                add(t, prefix="  + ", note=f"Thêm cho {dish.display_name}", dish_uuid=dish_uuid)
        return commands, total

    @api.model
    def hutieu_mobile_checkout(self, session_id, token, lines, method_id, received, table_id=False, guests=0, note=""):
        """Thanh toán 1 đơn. token (uuid4) chống tạo trùng khi mạng chập chờn."""
        self._mobile_authorize()
        self = self.with_context({}, lang=self.env.lang, tz=self.env.user.tz,
                                 allowed_company_ids=[self.env.company.id])
        try:
            if str(UUID(token)) != token or UUID(token).version != 4:
                raise ValueError
        except (TypeError, ValueError, AttributeError):
            raise UserError("Mã giao dịch không hợp lệ.") from None
        _integer(session_id)
        _integer(method_id)
        _integer(received)
        old = self.search([("uuid", "=", token)], limit=1)
        if old:
            if old.user_id != self.env.user or old.session_id.id != session_id or old.state not in ("paid", "done", "invoiced"):
                raise UserError("Mã giao dịch đã dùng. Hãy đối chiếu đơn trên Odoo.")
            return old._mobile_receipt_full()

        session = self._mobile_session(session_id, "opened")
        products, methods = self._mobile_menu(session)
        method = methods.filtered(lambda m: m.id == method_id)
        if not method:
            raise UserError("Phương thức thanh toán không còn khả dụng.")
        commands, total = self._mobile_order_lines(products, lines)
        if received < total or (method.type != "cash" and received != total):
            raise UserError("Số tiền nhận không khớp với đơn hàng.")
        vals = {
            "session_id": session.id, "user_id": self.env.uid, "employee_id": self.env.user.employee_id.id,
            "uuid": token, "lines": commands, "amount_tax": 0, "amount_total": total,
            "amount_paid": 0, "amount_return": 0,
            "general_customer_note": (note or "").strip()[:500] or False,
        }
        if table_id:
            table = self.env["restaurant.table"].browse(_integer(table_id))
            if not table.exists() or table.floor_id not in session.config_id.floor_ids:
                raise UserError("Bàn không thuộc quầy này.")
            vals.update(table_id=table.id, customer_count=_integer(guests or 1, 1, 99))
        order = self.create(vals)
        order._mobile_take_payment(method, total, received)
        session.config_id.notify_synchronisation(session.id, "mobile")
        return order._mobile_receipt_full()

    def _mobile_take_payment(self, method, total, received, token=None):
        """Ghi tiền thu và tiền thối, chốt đơn, xuất kho."""
        self.ensure_one()
        payment = {"pos_order_id": self.id, "payment_method_id": method.id}
        self.add_payment(dict(payment, amount=received, **({"uuid": token} if token else {})))
        if received > total:
            self.add_payment(dict(payment, amount=total - received, is_change=True))
        self._compute_prices()
        if self.amount_total != total or self.amount_paid != total:
            raise UserError("Tổng tiền trên Odoo đã thay đổi.")
        self.action_pos_order_paid()
        stock_order = self.sudo()
        stock_order._create_order_picking()
        stock_order._compute_total_cost_in_real_time()
        self._ensure_access_token()
        if not self.picking_ids or any(p.state != "done" for p in self.picking_ids):
            raise UserError("Không xuất được kho. Odoo đã hủy giao dịch.")

    def _mobile_receipt_full(self):
        self.ensure_one()
        tz_date = fields.Datetime.context_timestamp(self, self.date_order)
        return {
            "id": self.id, "number": self.pos_reference or self.name, "total": int(self.amount_total),
            "change": int(self.amount_return), "paid": int(self.amount_paid + self.amount_return),
            "time": tz_date.strftime("%H:%M %d/%m/%Y"), "state": self.state,
            "table": self._mobile_table_name(),
            "guests": self.customer_count if "customer_count" in self._fields else 0,
            "employee": self.employee_id.name or self.user_id.name,
            "methods": ", ".join(self.payment_ids.filtered(lambda p: not p.is_change).payment_method_id.mapped("name")),
            "note": self.general_customer_note or "",
            "lines": [{"name": l.full_product_name or l.product_id.display_name, "qty": l.qty,
                       "price": int(l.price_unit), "total": int(l.price_subtotal_incl),
                       "note": l.customer_note or ""} for l in self.lines._hutieu_theo_to()],
            "pickings": self.picking_ids.mapped("name"),
        }

    # ------------------------------------------------------------------ đơn hôm nay
    @api.model
    def hutieu_mobile_orders(self, session_id=False, limit=60):
        self._mobile_authorize()
        start_utc = self._mobile_day_start()
        domain = [("company_id", "=", self.env.company.id), ("date_order", ">=", start_utc),
                  ("state", "in", ("paid", "done", "invoiced"))]
        if session_id:
            domain.append(("session_id", "=", int(session_id)))
        orders = self.search(domain, order="date_order desc", limit=min(int(limit), 200))
        return {
            "count": self.search_count(domain),
            "total": int(sum(self.search(domain).mapped("amount_total"))),
            "orders": [o._mobile_receipt_full() for o in orders],
        }

    # ------------------------------------------------------------------ đóng ca
    def _mobile_closing_session(self, session_id):
        self._mobile_authorize()
        session = self.env["pos.session"].search([
            ("id", "=", _integer(session_id)), ("company_id", "=", self.env.company.id),
            ("state", "in", ("opened", "closing_control")),
        ])
        if not session:
            raise UserError("Ca đã đóng hoặc không tồn tại.")
        if session.user_id != self.env.user and not self.env.user.has_group("point_of_sale.group_pos_manager"):
            raise AccessError("Chỉ người phụ trách ca hoặc quản lý được đóng ca.")
        return session

    @api.model
    def hutieu_mobile_closing(self, session_id):
        session = self._mobile_closing_session(session_id)
        data = session.get_closing_control_data()
        cash = data.get("default_cash_details") or {}
        return {
            "orders": data["orders_details"]["quantity"], "amount": int(data["orders_details"]["amount"]),
            "cash_expected": int(cash.get("amount") or 0), "cash_opening": int(cash.get("opening") or 0),
            "cash_sales": int(cash.get("payment_amount") or 0),
            "others": [{"name": m["name"], "amount": int(m["amount"]), "count": m["number"]}
                       for m in data.get("non_cash_payment_methods", [])],
            "max_diff": data.get("amount_authorized_diff"),
            "open": len(session.order_ids.filtered(lambda o: o.state == "draft" and o.lines)),
        }

    @api.model
    def hutieu_mobile_close(self, session_id, counted_cash, note=""):
        session = self._mobile_closing_session(session_id)
        counted = _integer(counted_cash, 0)
        # Web mở bàn rồi bỏ đi có thể để lại đơn không món; Odoo tính là đơn chưa trả và không cho đóng ca.
        session.order_ids.filtered(lambda o: o.state == "draft" and not o.lines).write({"state": "cancel"})
        if session.state == "opened":
            res = session.post_closing_cash_details(counted)
            if not res.get("successful"):
                raise UserError(res.get("message") or "Chưa đóng được ca.")
            note = str(note or "").strip()
            session._hutieu_check_cash_note(note)
            session.update_closing_control_state_session((note or "Đóng ca từ ứng dụng di động")[:500])
        res = session.close_session_from_ui()
        if not res.get("successful"):
            raise UserError(res.get("message") or "Chưa đóng được ca. Kiểm tra trên máy tính.")
        return {"closed": True, "name": session.name}
