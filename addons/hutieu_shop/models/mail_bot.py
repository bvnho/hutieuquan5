import re
from collections import defaultdict
from datetime import datetime, time, timedelta, timezone
from unicodedata import category, normalize
from zoneinfo import ZoneInfo

from odoo import fields, models
from odoo.exceptions import AccessError
from odoo.tools import html2plaintext, plaintext2html


SHOP_TZ = ZoneInfo("Asia/Ho_Chi_Minh")
MANAGER = "hutieu_shop.group_hutieu_manager"
KITCHEN = "hutieu_shop.group_hutieu_kitchen"
CASHIER = "hutieu_shop.group_hutieu_cashier"
COMMANDS = {
    "ca cua toi": ("chấm công của bạn", (), "_shop_attendance"),
    "noi nuoc leo": ("nồi nước lèo", (KITCHEN,), "_shop_broth"),
    "ton": ("tồn kho nguyên liệu", (KITCHEN,), "_shop_stock"),
    "thuc don": ("giá món", (CASHIER,), "_shop_menu"),
    "don hom nay": ("doanh số hôm nay", (MANAGER,), "_shop_sales"),
    "cach them mon": ("cách thêm món", (MANAGER,), "_shop_menu_guide"),
    "cach nau nuoc leo": ("nồi nước lèo", (KITCHEN,), "_shop_broth_guide"),
}
QUESTION_PATTERNS = (
    ("don hom nay", (
        r"(?:hom nay )?(?:quan (?:minh )?)?(?:da )?ban(?: hang)?(?: duoc)? bao nhieu(?: (?:tien|don(?: hang)?))?(?: hom nay)?",
        r"(?:hom nay )?(?:tong )?doanh (?:so|thu)(?: hom nay)?(?: la)? (?:bao nhieu|the nao)(?: hom nay)?",
        r"(?:hom nay )?(?:da )?co bao nhieu don(?: (?:pos|hang))?(?: da thanh toan)?(?: hom nay)?",
    )),
    ("ton", (
        r"(?:(?:trong )?kho(?: minh)? )?(?:con(?: lai)?|ton(?: kho)?) bao nhieu(?: (?:kg|ky|lit|qua|cai))? (?P<query>.+?)(?: (?:trong )?kho)?",
        r"(?P<query>.+?) (?:trong kho )?(?:con(?: lai)?|ton(?: kho)?) (?:bao nhieu|may)(?: (?:kg|ky|lit|qua|cai))?",
        r"(?:(?:trong )?kho(?: minh)? )?con (?P<query>.+?) khong",
        r"(?P<query>.+?) (?:trong kho )?con khong",
        r"(?:xem |tra |kiem tra )?ton kho(?: cua)? (?P<query>.+)",
    )),
    ("noi nuoc leo", (
        r"(?:hom nay )?(?:bep )?(?:da )?nau(?: duoc)? bao nhieu(?: lit| noi)? nuoc leo(?: hom nay)?",
        r"nuoc leo hom nay (?:da )?nau(?: duoc)? bao nhieu(?: lit| noi)?",
    )),
    ("ca cua toi", (
        r"(?:hom nay )?toi (?:da |dang )?(?:vao ca|trong ca|ra ca|cham cong)(?: chua| khong| luc nao| luc may gio)?",
        r"(?:hom nay )?toi (?:da )?(?:lam|cham cong)(?: duoc)? bao (?:nhieu|lau)(?: gio)?(?: hom nay)?",
    )),
    ("thuc don", (
        r"(?:mon )?(?P<query>.+?) (?:co )?gia (?:la )?bao nhieu",
        r"gia(?: cua)? (?:mon )?(?P<query>.+?)(?: la)? bao nhieu",
    )),
)


def _shop_words(text):
    bare = "".join(
        char for char in normalize("NFD", text.casefold()) if category(char) != "Mn"
    ).replace("đ", "d")
    return " ".join(re.findall(r"[a-z0-9]+", bare))


def _shop_question(text):
    question = re.sub(r"^(?:odoobot |cho (?:minh|toi) (?:hoi|biet) |ben minh |hien tai |hien )+", "", text)
    question = re.sub(r"(?: (?:nhi|nhe|nha|vay|a|voi|roi))+$", "", question)
    for command, patterns in QUESTION_PATTERNS:
        for pattern in patterns:
            if match := re.fullmatch(pattern, question):
                return command, match.groupdict().get("query", "")
    return None, ""


class MailBot(models.AbstractModel):
    _inherit = "mail.bot"

    def _shop_private_chat(self, channel):
        user = self.env.user
        if channel.channel_type != "chat" or not user.has_group("base.group_user"):
            return False
        participants = channel.channel_member_ids
        bot = self.env.ref("base.partner_root")
        return len(participants) == 2 and set(participants.partner_id.ids) == {bot.id, user.partner_id.id}

    def _get_answer(self, channel, body, values, command=False):
        if not self._shop_private_chat(channel):
            return super()._get_answer(channel, body, values, command)

        user = self.env.user
        if command == "help" and user.odoobot_state == "onboarding_command":
            return super()._get_answer(channel, body, values, command)

        text = " ".join(html2plaintext(body, include_references=False).split()).lstrip("/")
        help_requested = text == "?"
        text = text.strip(" ?")
        key = _shop_words(text)
        if command == "help" or help_requested or key in ("tro giup", "lenh", "help"):
            return plaintext2html(self._shop_help())

        key = {
            "cham cong": "ca cua toi",
            "ca hom nay": "ca cua toi",
            "doanh so hom nay": "don hom nay",
        }.get(key, key)
        query = ""
        if key not in COMMANDS:
            # Try questions before explicit prefixes such as "tồn", which may occur in both.
            question_key, query = _shop_question(key)
            if question_key:
                key = question_key
            else:
                for query_command in ("ton", "thuc don"):
                    if key.startswith(query_command + " "):
                        key, query = query_command, key[len(query_command) + 1:]
                        break

        if key not in COMMANDS:
            if "?" in body and user.odoobot_state in (False, "idle", "not_initialized"):
                return plaintext2html(f"Mình chưa xác định được bạn muốn tra gì.\n{self._shop_help()}")
            return super()._get_answer(channel, body, values, command)

        _, groups, method = COMMANDS[key]
        if not self._shop_has_access(groups):
            return plaintext2html("Tài khoản của bạn chưa có quyền dùng lệnh này. Gõ «trợ giúp» để xem các lệnh bạn có thể dùng.")
        try:
            return plaintext2html(getattr(self, method)(query))
        except AccessError:
            return plaintext2html("Tài khoản của bạn chưa có quyền xem dữ liệu này trên Odoo.")

    def _shop_has_access(self, groups):
        return not groups or any(self.env.user.has_group(group) for group in groups)

    def _shop_help(self):
        topics = list(dict.fromkeys(
            topic for topic, groups, _method in COMMANDS.values()
            if self._shop_has_access(groups)
        ))
        topic_text = topics[0] if len(topics) == 1 else f"{', '.join(topics[:-1])} và {topics[-1]}"
        examples = []
        if self.env.user.has_group(MANAGER):
            examples.append("«Hôm nay bán được bao nhiêu?»")
        if self.env.user.has_group(KITCHEN):
            examples.append("«Còn bao nhiêu xương heo?»")
        if not examples:
            examples.append("«Tôi đang trong ca không?»")
        return f"Bạn có thể hỏi mình về {topic_text}.\nThử hỏi {' hoặc '.join(examples)}"

    def _shop_attendance(self, _query):
        state = self.env["pos.order"].hutieu_mobile_attendance()
        if not state["employee"]:
            return "Tài khoản chưa liên kết với hồ sơ nhân viên. Nhờ quản lý kiểm tra mục Nhân viên."
        status = "Ngoài ca"
        if state["checked_in"]:
            since = fields.Datetime.context_timestamp(
                self.with_context(tz=self.env.user.tz or SHOP_TZ.key),
                fields.Datetime.to_datetime(state["since"]),
            )
            status = f"Đang trong ca · vào lúc {since:%H:%M %d/%m}"
        minutes = round(state["hours_today"] * 60)
        return f"{state['employee']} · {status}\nHôm nay đã chấm công {minutes // 60} giờ {minutes % 60:02d} phút."

    def _shop_broth(self, _query):
        day = fields.Date.context_today(self.with_context(tz=SHOP_TZ.key))
        batches = self.env["hutieu.broth.batch"]
        domain = [("company_id", "=", self.env.company.id), ("date", "=", day)]
        done = batches._read_group(domain + [("state", "=", "done")], [], ["qty_cooked:sum"])
        liters = done[0][0] if done else 0
        drafts = batches.search_count(domain + [("state", "=", "draft")])
        return f"Nồi nước lèo hôm nay ({day:%d/%m})\nĐã nấu {liters or 0:g} lít · {drafts} nồi đang chuẩn bị."

    def _shop_stock(self, query):
        if not query:
            return "Gõ «tồn» kèm tên nguyên liệu. Ví dụ: tồn xương ống heo."
        ingredients = self._shop_find_products(query, [("hutieu_type", "in", ("ingredient", "broth"))])
        if not ingredients:
            return "Không tìm thấy nguyên liệu phù hợp. Bạn thử ghi lại tên nguyên liệu, ví dụ «xương ống heo»."
        lines = [f"• {p.display_name} — {p.qty_available:g} {p.uom_id.name}" for p in ingredients]
        return "\n".join([f"Tồn thực tế · {self.env.company.name} (tối đa 5 kết quả)", *lines])

    def _shop_menu(self, query):
        if not query:
            return "Gõ «thực đơn» kèm tên món. Ví dụ: thực đơn hủ tiếu."
        menu = self._shop_find_products(query, [
            ("available_in_pos", "=", True),
            ("hutieu_type", "in", ("dish", "topping", "drink")),
        ])
        if not menu:
            return "Không tìm thấy món phù hợp. Bạn thử ghi lại tên món trong thực đơn."
        lines = [f"• {p.display_name} — {p.currency_id.format(p.lst_price)}" for p in menu]
        return "\n".join(["Giá niêm yết (tối đa 5 kết quả)", *lines])

    def _shop_find_products(self, query, domain):
        products = self.env["product.product"].with_context(allowed_company_ids=[self.env.company.id])
        words = set(query.split())
        def matches_query(product):
            name = _shop_words(product.name)
            return query in name or words.issubset(name.split())

        matches = products.search_fetch(domain, ["name"], order="name, id").filtered(matches_query)
        return matches[:5]

    def _shop_sales(self, _query):
        day = fields.Date.context_today(self.with_context(tz=SHOP_TZ.key))
        start = datetime.combine(day, time.min, SHOP_TZ).astimezone(timezone.utc).replace(tzinfo=None)
        end = start + timedelta(days=1)
        orders = self.env["pos.order"]._read_group([
            ("company_id", "=", self.env.company.id), ("state", "in", ("paid", "done", "invoiced")),
            ("date_order", ">=", start), ("date_order", "<", end),
        ], ["config_id"], ["__count", "amount_total:sum"])
        if not orders:
            return f"Hôm nay ({day:%d/%m}) chưa có đơn POS đã thanh toán."
        totals = defaultdict(float)
        lines = []
        for config, count, total in orders:
            currency = config.currency_id
            totals[currency] += total
            lines.append(f"• {config.name} · {count} đơn · {currency.format(total)}")
        amount = " + ".join(currency.format(total) for currency, total in totals.items())
        order_count = sum(row[1] for row in orders)
        return "\n".join([
            f"Doanh số POS hôm nay ({day:%d/%m}) · {self.env.company.name}",
            f"Tổng cộng {order_count} đơn · {amount}",
            *lines,
        ])

    def _shop_menu_guide(self, _query):
        return (
            "Trên Odoo web, vào Quán hủ tiếu → Thực đơn → Món, topping, đồ uống → Mới.\n"
            "Nhập tên, giá bán và danh mục POS, rồi bật POS và lưu.\n"
            "Vào Thực đơn → Định lượng món để khai báo công thức Bộ kit nếu cần trừ kho theo nguyên liệu."
        )

    def _shop_broth_guide(self, _query):
        return (
            "Mở Bếp → Nồi nước lèo trên app hoặc Quán hủ tiếu → Vận hành → Nồi nước lèo trên web.\n"
            "Mở nồi đang chuẩn bị hoặc tạo nồi mới, kiểm tra nguyên liệu và nhập số lít thực tế.\n"
            "Xác nhận hoàn tất để ghi nhận nước lèo vào kho."
        )


class DiscussChannel(models.Model):
    _inherit = "discuss.channel"

    def execute_command_help(self, **kwargs):
        self.ensure_one()
        bot = self.env["mail.bot"]
        if self.env.user.odoobot_state in (False, "idle", "not_initialized") and bot._shop_private_chat(self):
            return bot._apply_logic(self, {}, command="help")
        return super().execute_command_help(**kwargs)
