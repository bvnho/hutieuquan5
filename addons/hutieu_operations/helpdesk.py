"""Helpdesk như app Helpdesk của Odoo: đội hỗ trợ, giai đoạn, SLA, thẻ, loại phiếu, khách hàng."""
from datetime import timedelta

from odoo import api, fields, models
from odoo.tools import sql

STATES = [("new", "Mới"), ("doing", "Đang xử lý"), ("done", "Đã xử lý"), ("cancel", "Đã hủy")]


class HelpdeskTeam(models.Model):
    _name = "hutieu.helpdesk.team"
    _description = "Đội hỗ trợ"
    _order = "sequence, id"
    _check_company_auto = True

    name = fields.Char("Tên đội", required=True, translate=True)
    sequence = fields.Integer(default=10)
    active = fields.Boolean(default=True)
    color = fields.Integer("Màu")
    company_id = fields.Many2one("res.company", required=True, default=lambda self: self.env.company)
    description = fields.Text("Mô tả")
    member_ids = fields.Many2many("res.users", string="Thành viên", domain=[("share", "=", False)])
    stage_ids = fields.Many2many("hutieu.helpdesk.stage", string="Giai đoạn")
    use_sla = fields.Boolean("Dùng chính sách SLA", default=True)
    ticket_ids = fields.One2many("hutieu.ticket", "team_id", string="Phiếu")
    open_count = fields.Integer("Phiếu đang mở", compute="_compute_counts")
    unassigned_count = fields.Integer("Chưa giao", compute="_compute_counts")
    urgent_count = fields.Integer("Khẩn", compute="_compute_counts")
    sla_failed_count = fields.Integer("Trễ SLA", compute="_compute_counts")

    def _compute_counts(self):
        Ticket = self.env["hutieu.ticket"]
        base = [("team_id", "in", self.ids), ("closed", "=", False)]

        def count(extra):
            return {t.id: n for t, n in Ticket._read_group(base + extra, ["team_id"], ["__count"])}
        open_, unassigned = count([]), count([("employee_id", "=", False)])
        urgent, failed = count([("priority", "=", "2")]), count([("sla_fail", "=", True)])
        for team in self:
            team.open_count = open_.get(team.id, 0)
            team.unassigned_count = unassigned.get(team.id, 0)
            team.urgent_count = urgent.get(team.id, 0)
            team.sla_failed_count = failed.get(team.id, 0)

    def _tickets_action(self, name, domain):
        self.ensure_one()
        action = self.env["ir.actions.act_window"]._for_xml_id("hutieu_operations.action_ticket")
        action.update(name=f"{self.name} · {name}", domain=[("team_id", "=", self.id)] + domain,
                      context={"default_team_id": self.id})
        return action

    def action_view_tickets(self):
        return self._tickets_action("Phiếu đang mở", [("closed", "=", False)])

    def action_view_unassigned(self):
        return self._tickets_action("Chưa giao", [("closed", "=", False), ("employee_id", "=", False)])

    def action_view_urgent(self):
        return self._tickets_action("Khẩn", [("closed", "=", False), ("priority", "=", "2")])

    def action_view_sla_failed(self):
        return self._tickets_action("Trễ SLA", [("sla_fail", "=", True)])


class HelpdeskStage(models.Model):
    _name = "hutieu.helpdesk.stage"
    _description = "Giai đoạn phiếu hỗ trợ"
    _order = "sequence, id"

    name = fields.Char("Tên giai đoạn", required=True, translate=True)
    sequence = fields.Integer(default=10)
    fold = fields.Boolean("Thu gọn trên kanban")
    state = fields.Selection(STATES, "Tương ứng trạng thái", required=True, default="doing",
                             help="Giai đoạn 'Đã xử lý' hoặc 'Đã hủy' được tính là phiếu đã đóng.")
    team_ids = fields.Many2many("hutieu.helpdesk.team", string="Đội dùng giai đoạn này")
    description = fields.Text("Mô tả")


class HelpdeskSla(models.Model):
    _name = "hutieu.helpdesk.sla"
    _description = "Chính sách SLA"
    _order = "team_id, priority desc, time"

    name = fields.Char("Tên chính sách", required=True, translate=True)
    active = fields.Boolean(default=True)
    team_id = fields.Many2one("hutieu.helpdesk.team", "Đội hỗ trợ", required=True, ondelete="cascade")
    priority = fields.Selection([("0", "Thường"), ("1", "Cao"), ("2", "Khẩn")], "Ưu tiên tối thiểu",
                                default="0", required=True)
    ticket_type_ids = fields.Many2many("hutieu.helpdesk.ticket.type", string="Loại phiếu",
                                       help="Để trống: áp dụng mọi loại phiếu.")
    stage_id = fields.Many2one("hutieu.helpdesk.stage", "Giai đoạn cần đạt", required=True,
                               help="Phiếu phải tới giai đoạn này trước hạn.")
    time = fields.Float("Trong vòng (giờ)", required=True, default=24)
    description = fields.Text("Mô tả")


class HelpdeskTag(models.Model):
    _name = "hutieu.helpdesk.tag"
    _description = "Thẻ phiếu hỗ trợ"
    _order = "name"

    name = fields.Char("Tên thẻ", required=True, translate=True)
    color = fields.Integer("Màu")
    _name_uniq = models.Constraint("unique (name)", "Thẻ này đã có.")


class HelpdeskTicketType(models.Model):
    _name = "hutieu.helpdesk.ticket.type"
    _description = "Loại phiếu hỗ trợ"
    _order = "sequence, id"

    name = fields.Char("Loại phiếu", required=True, translate=True)
    sequence = fields.Integer(default=10)
    _name_uniq = models.Constraint("unique (name)", "Loại phiếu này đã có.")


class Ticket(models.Model):
    _inherit = "hutieu.ticket"

    team_id = fields.Many2one("hutieu.helpdesk.team", "Đội hỗ trợ", index=True, tracking=True,
                              default=lambda self: self._default_team(), check_company=True)
    stage_id = fields.Many2one("hutieu.helpdesk.stage", "Giai đoạn", index=True, tracking=True, copy=False,
                               group_expand="_read_group_stage_ids",
                               domain="['|', ('team_ids', '=', False), ('team_ids', 'in', team_id)]")
    closed = fields.Boolean("Đã đóng", compute="_compute_closed", store=True, index=True)
    close_date = fields.Datetime("Ngày đóng", compute="_compute_closed", store=True, copy=False)
    close_hours = fields.Float("Giờ xử lý", compute="_compute_closed", store=True, aggregator="avg")
    partner_id = fields.Many2one("res.partner", "Khách hàng", tracking=True)
    partner_email = fields.Char("Email", compute="_compute_partner_contact", store=True, readonly=False)
    partner_phone = fields.Char("Điện thoại", compute="_compute_partner_contact", store=True, readonly=False)
    tag_ids = fields.Many2many("hutieu.helpdesk.tag", string="Thẻ")
    ticket_type_id = fields.Many2one("hutieu.helpdesk.ticket.type", "Loại phiếu")
    color = fields.Integer("Màu")
    sla_id = fields.Many2one("hutieu.helpdesk.sla", "SLA", compute="_compute_sla", store=True)
    sla_deadline = fields.Datetime("Hạn SLA", compute="_compute_sla", store=True, index=True)
    sla_reached = fields.Boolean("Đạt SLA", compute="_compute_closed", store=True)
    sla_fail = fields.Boolean("Trễ SLA", compute="_compute_sla_fail", search="_search_sla_fail")

    @api.model
    def _default_team(self):
        # Lúc nâng cấp module, cột mới được điền mặc định trước khi bảng đội được tạo.
        if not sql.table_exists(self.env.cr, "hutieu_helpdesk_team"):
            return self.env["hutieu.helpdesk.team"]
        teams = self.env["hutieu.helpdesk.team"].search([("company_id", "in", self.env.companies.ids)])
        mine = teams.filtered(lambda t: self.env.user in t.member_ids)
        return (mine or teams)[:1]

    @api.model
    def _read_group_stage_ids(self, stages, domain):
        team_id = self.env.context.get("default_team_id")
        dom = ["|", ("team_ids", "=", False), ("team_ids", "in", [team_id])] if team_id else []
        return stages.search(dom, order=stages._order)

    def _stage_for(self, team, state):
        Stage = self.env["hutieu.helpdesk.stage"]
        dom = [("state", "=", state)]
        if team:
            dom = ["|", ("team_ids", "=", False), ("team_ids", "in", team.ids)] + dom
        return Stage.search(dom, limit=1)

    @api.depends("stage_id.state", "state", "sla_deadline")
    def _compute_closed(self):
        for t in self:
            closed = t.state in ("done", "cancel")
            if closed and not t.close_date:
                t.close_date = fields.Datetime.now()
            elif not closed:
                t.close_date = False
            t.closed = closed
            start = t.create_date or fields.Datetime.now()
            t.close_hours = (t.close_date - start).total_seconds() / 3600 if t.close_date else 0
            t.sla_reached = bool(closed and t.sla_deadline and t.close_date and t.close_date <= t.sla_deadline)

    @api.depends("partner_id")
    def _compute_partner_contact(self):
        for t in self:
            if t.partner_id:
                t.partner_email = t.partner_id.email or t.partner_email
                t.partner_phone = t.partner_id.phone or t.partner_phone

    @api.depends("team_id", "priority", "ticket_type_id", "team_id.use_sla")
    def _compute_sla(self):
        Sla = self.env["hutieu.helpdesk.sla"]
        for t in self:
            sla = Sla.browse()
            if t.team_id and t.team_id.use_sla:
                sla = Sla.search([("team_id", "=", t.team_id.id), ("priority", "<=", t.priority)], order="time")
                sla = sla.filtered(lambda s: not s.ticket_type_ids or t.ticket_type_id in s.ticket_type_ids)[:1]
            t.sla_id = sla
            start = t.create_date or fields.Datetime.now()
            t.sla_deadline = start + timedelta(hours=sla.time) if sla else False

    def _compute_sla_fail(self):
        now = fields.Datetime.now()
        for t in self:
            t.sla_fail = bool(t.sla_deadline and not t.closed and t.sla_deadline < now)

    def _search_sla_fail(self, operator, value):
        failed = ["&", ("closed", "=", False), ("sla_deadline", "<", fields.Datetime.now())]
        positive = (operator in ("=", "in") and bool(value)) or (operator == "!=" and not value)
        return failed if positive else ["|", ("closed", "=", True), "|", ("sla_deadline", "=", False),
                                        ("sla_deadline", ">=", fields.Datetime.now())]

    @api.depends("name")
    def _compute_display_name(self):
        for t in self:
            t.display_name = f"{t.name} (#{t.id})" if t.id else (t.name or "")

    # Giai đoạn và trạng thái luôn khớp nhau (app di động cũ và bảng web dùng trạng thái).
    @api.model_create_multi
    def create(self, vals_list):
        for vals in vals_list:
            team = self.env["hutieu.helpdesk.team"].browse(vals.get("team_id")) if vals.get("team_id") \
                else self._default_team()
            if team and not vals.get("team_id"):
                vals["team_id"] = team.id
            if vals.get("stage_id"):
                vals["state"] = self.env["hutieu.helpdesk.stage"].browse(vals["stage_id"]).state
            else:
                stage = self._stage_for(team, vals.get("state") or "new")
                if stage:
                    vals["stage_id"] = stage.id
        return super().create(vals_list)

    def write(self, vals):
        if vals.get("stage_id"):
            vals = dict(vals, state=self.env["hutieu.helpdesk.stage"].browse(vals["stage_id"]).state)
        elif "state" in vals and "stage_id" not in vals and self:
            groups = {}
            for ticket in self:
                groups[ticket.team_id] = groups.get(ticket.team_id, self.browse()) | ticket
            for team, records in groups.items():
                stage = self._stage_for(team, vals["state"])
                super(Ticket, records).write(dict(vals, stage_id=stage.id) if stage else vals)
            return True
        return super().write(vals)

    @api.model
    def _hutieu_helpdesk_migrate(self):
        """Phiếu có từ trước khi có đội/giai đoạn: gán đội mặc định và giai đoạn theo trạng thái."""
        team = self.env.ref("hutieu_operations.helpdesk_team_main", raise_if_not_found=False)
        if not team:
            return
        for ticket in self.sudo().with_context(active_test=False).search(["|", ("team_id", "=", False),
                                                                           ("stage_id", "=", False)]):
            stage = ticket._stage_for(ticket.team_id or team, ticket.state)
            self.env.cr.execute("UPDATE hutieu_ticket SET team_id = %s, stage_id = %s WHERE id = %s",
                                [(ticket.team_id or team).id, stage.id or None, ticket.id])
        self.env["hutieu.ticket"].invalidate_model()
