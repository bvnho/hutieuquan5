"""Đơn chưa thanh toán dùng chung: web và mọi điện thoại cùng thấy, cùng thêm món, máy nào cũng tính tiền được.

App chỉ gửi phần vừa đổi (dòng thêm/sửa, dòng bỏ), nên món máy khác vừa thêm không bị mất. Mỗi đơn, mỗi dòng có uuid
do app sinh: gửi lại khi mạng chập chờn không tạo trùng. Mỗi bàn một đơn chưa trả, giống cách web đang làm.
"""
import json
from uuid import UUID

from odoo import Command, api, fields, models
from odoo.exceptions import UserError
from odoo.tools import float_compare

from odoo.addons.hutieu_shop.models.mobile_pos import _integer

PAID = ("paid", "done", "invoiced")


def _uuid(value):
    try:
        if str(UUID(value)) == value:
            return value
    except (TypeError, ValueError, AttributeError):
        pass
    raise UserError("Mã đơn không hợp lệ. Hãy tải lại quầy.")


def _rows(value, maximum):
    if not isinstance(value, list) or len(value) > maximum or not all(isinstance(r, dict) for r in value):
        raise UserError("Dòng hàng không hợp lệ.")
    return value


class HutieuMobileOpenOrder(models.Model):
    _inherit = "pos.order"

    # ------------------------------------------------------------------ đọc
    def _mobile_sent(self):
        """{uuid dòng: số lượng đã gửi bếp}: món của đợt đã gửi, và sổ gửi bếp khi quầy có máy in bếp.

        Quầy không có máy in bếp thì nút của web chỉ là "Lưu đơn" nhưng vẫn ghi vào sổ, nên không tính.
        """
        sent = {l.uuid: l.qty for l in self.lines if l.course_id.fired}
        if not self.config_id.printer_ids:
            return sent
        try:
            rows = json.loads(self.last_order_preparation_change or "{}").get("lines") or {}
        except ValueError:
            return sent
        ledger = {}
        for key, row in rows.items():
            uuid = row.get("uuid") or key[:36]
            ledger[uuid] = ledger.get(uuid, 0) + (row.get("quantity") or 0)
        return {**sent, **ledger}

    def _mobile_line_locked(self, line):
        """Dòng app không dựng lại đúng được (giảm giá, combo, trả hàng, số lẻ, có thuế): chỉ xem, sửa trên web."""
        return bool(
            line.discount or line.refunded_orderline_id or line.combo_parent_id or line.combo_line_ids
            or line.qty != int(line.qty) or line.qty < 1 or line.price_unit != int(line.price_unit)
            or float_compare(line.price_subtotal_incl, line.qty * line.price_unit, precision_digits=0)
        )

    def _mobile_open_data(self):
        self.ensure_one()
        sent = self._mobile_sent()
        uuids = set(self.lines.mapped("uuid"))

        def row(line, toppings=()):
            return {
                "uuid": line.uuid, "id": line.product_id.id, "name": line.product_id.display_name,
                "category": line.product_id.hutieu_type or "", "price": int(line.price_unit),
                "qty": int(line.qty) if line.qty == int(line.qty) else line.qty,
                "note": line.customer_note or "", "sent": sent.get(line.uuid, 0),
                "locked": self._mobile_line_locked(line) or any(
                    self._mobile_line_locked(t) or t.qty % (line.qty or 1) for t in toppings),
                "total": int(line.price_subtotal_incl + sum(t.price_subtotal_incl for t in toppings)),
            }

        lines = []
        for line in self.lines.sorted("id"):
            if line.hutieu_dish_uuid and line.hutieu_dish_uuid in uuids:
                continue
            toppings = self.lines.filtered(lambda t: t.hutieu_dish_uuid and t.hutieu_dish_uuid == line.uuid)
            lines.append(dict(row(line, toppings), toppings=[row(t) for t in toppings.sorted("id")]))
        return {
            "uuid": self.uuid, "session_id": self.session_id.id, "table_id": self.table_id.id or False,
            "table": self._mobile_table_name(), "guests": self.customer_count or 1,
            "note": self.general_customer_note or "", "total": int(self.amount_total),
            "time": fields.Datetime.context_timestamp(self, self.create_date).strftime("%H:%M"),
            "employee": self.employee_id.name or self.user_id.name or "",
            "refund": bool(self.is_refund or self.amount_total < 0),
            "lines": lines,
        }

    def _mobile_seen(self):
        """{uuid dòng: [món, số lượng, giá]} của cả món lẫn topping, cùng dạng với "seen" app gửi khi thu tiền."""
        return {l.uuid: [l.product_id.id, l.qty, int(l.price_unit)] for l in self.lines}

    def _mobile_table_name(self):
        if self.table_id:
            return f"Bàn {self.table_id.table_number}"
        name = self.floating_order_name or ""
        # Bán nhanh trên web chỉ có số thứ tự (vd. 3001): thêm chữ để người xem app hiểu.
        return f"Mang về {name}".strip() if name.isdigit() or not name else name

    @api.model
    def hutieu_mobile_open_orders(self, session_id):
        self._mobile_authorize()
        orders = self.search([
            ("session_id", "=", _integer(session_id)), ("company_id", "=", self.env.company.id),
            ("state", "=", "draft"),
        ], order="create_date, id")
        # Web mở bàn mà chưa chọn món thì cũng tạo đơn trống, không phải đơn đang chờ trả.
        return [order._mobile_open_data() for order in orders if order.lines]

    # ------------------------------------------------------------------ ghi
    def _mobile_course(self):
        """Đơn có chia đợt thì món từ app vào đợt chưa gửi bếp đầu tiên; web không hiện dòng nằm ngoài đợt."""
        if not self.course_ids:
            return False
        course = self.course_ids.filtered(lambda c: not c.fired).sorted("index")[:1]
        return (course or self.env["restaurant.order.course"].create({
            "order_id": self.id, "index": max(self.course_ids.mapped("index")) + 1,
        })).id

    def _mobile_write_line(self, row, menu, sent, course, note, dish=None, paused_ids=()):
        """Thêm dòng, hoặc sửa dòng cùng uuid."""
        uuid, qty = _uuid(row.get("uuid")), _integer(row.get("qty"), maximum=999)
        line = self.lines.filtered(lambda l: l.uuid == uuid)
        if line:
            if self._mobile_line_locked(line):
                raise UserError(f"{line.product_id.display_name}: món này có giá riêng, hãy sửa trên web.")
            if qty < sent.get(uuid, 0):
                raise UserError(f"{line.product_id.display_name} đã gửi bếp, hãy giảm món trên web.")
            if qty > line.qty and line.product_id.product_tmpl_id.id in paused_ids:
                raise UserError(f"{line.product_id.display_name} đang tạm hết ở chi nhánh này.")
            vals = {"qty": qty, "customer_note": note or False}
            vals = {k: v for k, v in vals.items() if line[k] != v}
            if vals:
                line.write(vals)
                if "qty" in vals:
                    line.write(line._compute_amount_line_all())
            return line
        product = menu.get(_integer(row.get("id")))
        price = _integer(row.get("price"))
        if not product or product.lst_price != price:
            raise UserError("Món hoặc giá đã thay đổi. Hãy tải lại quầy.")
        if product.product_tmpl_id.id in paused_ids:
            raise UserError(f"{product.display_name} đang tạm hết ở chi nhánh này.")
        if dish and product.hutieu_type != "topping":
            raise UserError("Topping không có trong thực đơn.")
        self.write({"lines": [Command.create({
            "product_id": product.id, "full_product_name": ("  + " if dish else "") + product.display_name,
            "qty": qty, "price_unit": price, "price_subtotal": price * qty, "price_subtotal_incl": price * qty,
            "customer_note": note or False, "uuid": uuid, "hutieu_dish_uuid": dish.uuid if dish else False,
            "course_id": dish.course_id.id if dish else course,
        })]})
        return self.lines.filtered(lambda l: l.uuid == uuid)

    def _mobile_check_removable(self, lines, sent):
        for line in lines:
            if self._mobile_line_locked(line):
                raise UserError(f"{line.product_id.display_name}: món này có giá riêng, hãy sửa trên web.")
            if sent.get(line.uuid):
                raise UserError(f"{line.product_id.display_name} đã gửi bếp, hãy bỏ món trên web.")

    def _mobile_remove_lines(self, lines, sent):
        self._mobile_check_removable(lines, sent)
        lines.unlink()

    @api.model
    def _mobile_find_open(self, session, uuid, table_id, line_uuids):
        """Đơn mà thay đổi này thuộc về: đúng mã, hoặc đã gộp món từ lần gửi trước, hoặc đơn chưa trả của bàn."""
        order = self.search([("uuid", "=", uuid)], limit=1)
        if not order and line_uuids:
            order = self.env["pos.order.line"].search([("uuid", "in", line_uuids)], limit=1).order_id
        if not order and table_id:
            order = self.search([("table_id", "=", table_id), ("state", "=", "draft"),
                                 ("config_id", "=", session.config_id.id)], limit=1, order="id desc")
        if order and (order.company_id != self.env.company or order.config_id != session.config_id):
            raise UserError("Đơn thuộc quầy khác. Hãy tải lại quầy.")
        return order

    @api.model
    def _mobile_apply(self, session, products, uuid, table_id, changes):
        """Áp phần vừa đổi vào đơn. Trả về đơn; đơn đã trả hoặc đã hủy thì trả nguyên, không sửa."""
        if not isinstance(changes, dict):
            raise UserError("Dòng hàng không hợp lệ.")
        rows = _rows(changes.get("lines") or [], 100)
        removed = [_uuid(u) for u in (changes.get("removed") or [])[:200]]
        table = self.env["restaurant.table"]
        if table_id:
            table = table.browse(_integer(table_id))
            if not table.exists() or table.floor_id not in session.config_id.floor_ids:
                raise UserError("Bàn không thuộc quầy này.")
        order = self._mobile_find_open(session, _uuid(uuid), table.id, [_uuid(r.get("uuid")) for r in rows])
        if order and order.state != "draft":
            return order
        if not order:
            if not rows:
                return order
            order = self.create({
                "session_id": session.id, "user_id": self.env.uid, "employee_id": self.env.user.employee_id.id,
                "uuid": uuid, "amount_tax": 0, "amount_total": 0, "amount_paid": 0, "amount_return": 0,
                **({"table_id": table.id, "customer_count": 1} if table else {}),
            })
        menu, sent = {p.id: p for p in products}, order._mobile_sent()
        paused_ids = self.env["hutieu.pos.tam.het"].sudo()._paused_template_ids(self.env.company.id)
        course = order._mobile_course() if rows else False
        order._mobile_remove_lines(
            order.lines.filtered(lambda l: l.uuid in removed or l.hutieu_dish_uuid in removed), sent)
        for row in rows:
            note = str(row.get("note") or "").strip()[:200]
            dish = order._mobile_write_line(row, menu, sent, course, note, paused_ids=paused_ids)
            toppings = _rows(row.get("toppings") or [], 20)
            keep = {_uuid(t.get("uuid")) for t in toppings}
            order._mobile_remove_lines(
                order.lines.filtered(lambda l: l.hutieu_dish_uuid == dish.uuid and l.uuid not in keep), sent)
            for topping in toppings:
                order._mobile_write_line(topping, menu, sent, course, f"Thêm cho {dish.product_id.display_name}", dish, paused_ids=paused_ids)
        if len(order.lines) > 300:
            raise UserError("Đơn quá dài, hãy tách đơn.")
        vals = {}
        if "note" in changes:
            vals["general_customer_note"] = str(changes["note"] or "").strip()[:500] or False
        if changes.get("guests") and order.table_id:
            vals["customer_count"] = _integer(changes["guests"], 1, 99)
        order.write(vals)
        order._compute_prices()
        return order

    def _mobile_touch(self):
        """Web chỉ tải lại đơn có write_date mới hơn bản đang giữ ít nhất một giây, kể cả khi chỉ đổi dòng món."""
        self.env.flush_all()
        self.env.cr.execute("UPDATE pos_order SET write_date = %s, write_uid = %s WHERE id IN %s",
                            [fields.Datetime.now(), self.env.uid, tuple(self.ids)])
        self.invalidate_recordset(["write_date", "write_uid"])

    @api.model
    def _mobile_clean_env(self):
        return self.with_context({}, lang=self.env.lang, tz=self.env.user.tz,
                                 allowed_company_ids=[self.env.company.id])

    @api.model
    def _mobile_cancel(self, session, uuid, changes):
        """Bỏ hết món là hủy đơn: giữ món lại trong đơn đã hủy để quản lý xem. Trả False khi đây chỉ là sửa đơn."""
        removed = set((changes.get("removed") or [])[:200])
        order = self._mobile_find_open(session, _uuid(uuid), False, [])
        if not removed or changes.get("lines") or not order or order.state != "draft" or not order.lines:
            return False
        uuids = set(order.lines.mapped("uuid"))
        left = order.lines.filtered(lambda l: l.uuid not in removed and not (
            l.hutieu_dish_uuid in removed and l.hutieu_dish_uuid in uuids))
        reason = str(changes.get("cancel_reason") or "").strip()
        if left:
            if reason:
                raise UserError("Đơn vừa có món thêm từ máy khác. Hãy xem lại rồi hủy.")
            return False
        order._mobile_check_removable(order.lines, order._mobile_sent())
        order.hutieu_cancel_note(reason or "Không ghi lý do (ứng dụng bản cũ)")
        order.write({"state": "cancel"})
        order._mobile_touch()
        session.config_id.notify_synchronisation(session.id, "mobile")
        return True

    @api.model
    def hutieu_mobile_save_order(self, session_id, uuid, table_id=False, changes=None):
        """Lưu đơn chưa thanh toán. {"order": …} hoặc {"closed": "paid"|"cancel"} khi đơn không còn mở.

        changes["cancel_reason"]: lý do khi thu ngân hủy đơn, đi cùng "removed" là mọi món đang thấy.
        """
        self._mobile_authorize()
        self = self._mobile_clean_env()
        session = self._mobile_session(session_id, "opened")
        if isinstance(changes, dict) and self._mobile_cancel(session, uuid, changes):
            return {"closed": "cancel"}
        order = self._mobile_apply(session, self._mobile_menu(session)[0], uuid, table_id, changes or {})
        if not order:
            return {"closed": "cancel"}
        if order.state != "draft":
            return {"closed": "paid" if order.state in PAID else "cancel"}
        if not order.lines:
            order.write({"state": "cancel"})
        elif not order.table_id and not order.floating_order_name:
            # Có tên thì web hiện thành một đơn riêng, không lẫn với đơn bán nhanh đang gọi ở quầy.
            time = fields.Datetime.context_timestamp(order, order.create_date)
            order.floating_order_name = f"Mang về {time:%H:%M}"
        order._mobile_touch()
        session.config_id.notify_synchronisation(session.id, "mobile")
        return {"order": order._mobile_open_data()} if order.lines else {"closed": "cancel"}

    @api.model
    def hutieu_mobile_settle(self, session_id, uuid, changes, token, total, method_id, received, table_id=False):
        """Tính tiền đơn dùng chung. token là mã lần thu tiền: gửi lại đúng mã thì trả lại biên nhận cũ.

        changes["seen"]: những món thu ngân đang nhìn thấy. Khác với đơn thật thì dừng, kể cả khi tổng tiền vẫn bằng.
        """
        self._mobile_authorize()
        self = self._mobile_clean_env()
        _uuid(token)
        _integer(total)
        _integer(received)
        payment = self.env["pos.payment"].search([("uuid", "=", token)], limit=1)
        if payment:
            order = payment.pos_order_id
            if order.session_id.id != session_id or order.state not in PAID:
                raise UserError("Mã giao dịch đã dùng. Hãy đối chiếu đơn trên Odoo.")
            return order._mobile_receipt_full()

        session = self._mobile_session(session_id, "opened")
        products, methods = self._mobile_menu(session)
        method = methods.filtered(lambda m: m.id == _integer(method_id))
        if not method:
            raise UserError("Phương thức thanh toán không còn khả dụng.")
        order = self._mobile_apply(session, products, uuid, table_id, changes)
        if order and order.state != "draft":
            raise UserError("Đơn này đã được thanh toán ở máy khác." if order.state in PAID
                            else "Đơn này đã được hủy ở máy khác.")
        if not order.lines:
            raise UserError("Đơn chưa có món.")
        if order.is_refund or order.payment_ids:
            raise UserError("Đơn này đang được thu tiền hoặc trả hàng trên web. Hãy xử lý trên web.")
        if order.amount_total != total or ("seen" in changes and changes["seen"] != order._mobile_seen()):
            raise UserError("Đơn vừa có thay đổi từ máy khác. Hãy xem lại món và số tiền.")
        if received < total or (method.type != "cash" and received != total):
            raise UserError("Số tiền nhận không khớp với đơn hàng.")
        order.write({"user_id": self.env.uid, "employee_id": self.env.user.employee_id.id,
                     "date_order": fields.Datetime.now()})
        order._mobile_take_payment(method, total, received, token)
        order._mobile_touch()
        session.config_id.notify_synchronisation(session.id, "mobile")
        return order._mobile_receipt_full()
