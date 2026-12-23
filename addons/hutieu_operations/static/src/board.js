import { Component, onMounted, onWillUnmount, onWillStart, useState } from "@odoo/owl";
import { registry } from "@web/core/registry";
import { useService } from "@web/core/utils/hooks";
import { AlertDialog, ConfirmationDialog } from "@web/core/confirmation_dialog/confirmation_dialog";
import { FormViewDialog } from "@web/views/view_dialogs/form_view_dialog";
import { standardActionServiceProps } from "@web/webclient/actions/action_service";

const zone = "Asia/Ho_Chi_Minh";
const sql = (day) => day.toUTC().toFormat("yyyy-MM-dd HH:mm:ss");
const time = (stamp) => luxon.DateTime.fromSQL(stamp, {zone:"utc"}).setZone(zone).toFormat("HH:mm");
const text = (value) => Array.isArray(value) ? value[1] : value || "";

class WorkBoard extends Component {
    static template = "hutieu_operations.WorkBoard";
    static props = { ...standardActionServiceProps };
    setup() {
        this.orm = useService("orm");
        this.notification = useService("notification");
        this.action = useService("action");
        this.dialog = useService("dialog");
        this.state = useState({
            tab: this.props.action.params?.tab || "ticket", query: "", options: null,
            rows: [], weekly: false, date: luxon.DateTime.now().setZone(zone).toISODate(), error: "", loading: true,
        });
        this.version = 0;
        const refresh = () => {
            if (!document.hidden && !this.editing && !this.state.loading) {
                this.load(true);
            }
        };
        onWillStart(() => this.load());
        onMounted(() => {
            this.timer = setInterval(refresh, 15000);
            document.addEventListener("visibilitychange", refresh);
        });
        onWillUnmount(() => {
            clearInterval(this.timer);
            document.removeEventListener("visibilitychange", refresh);
        });
    }
    get day() {
        return luxon.DateTime.fromISO(this.state.date, {zone});
    }
    get dateLabel() {
        if (!this.state.weekly) return this.day.toFormat("dd/MM/yyyy");
        const first = this.day.startOf("week");
        return first.toFormat("dd/MM/yyyy") + " – " + first.plus({days:6}).toFormat("dd/MM/yyyy");
    }
    get editable() {
        return this.state.tab !== "shift" || this.state.options.plan;
    }
    get visible() {
        const q = this.state.query.trim().toLowerCase();
        return this.state.rows.filter(r => ["name","notes","phone","employee_id","table_id"]
            .some(k => text(r[k]).toLowerCase().includes(q)));
    }
    detail(r) {
        const parts = [];
        if (this.state.weekly && r.start_at) {
            parts.push(luxon.DateTime.fromSQL(r.start_at, {zone:"utc"}).setZone(zone).toFormat("dd/MM/yyyy"));
        }
        if (r.start_at) parts.push(time(r.start_at) + " – " + time(r.end_at));
        if (r.employee_id) parts.push(text(r.employee_id));
        if (r.company_id) parts.push(text(r.company_id));
        if (r.priority) parts.push(this.state.options.priority[r.priority]);
        if (r.deadline) parts.push("Hạn " + luxon.DateTime.fromISO(r.deadline).toFormat("dd/MM/yyyy"));
        if (r.table_id) parts.push(text(r.table_id));
        if (r.guests) parts.push(r.guests + " khách");
        return parts.join("  ·  ");
    }
    badge(r) {
        const [bg, fg] = this.state.options.colors[r.state];
        return "background:" + bg + ";color:" + fg;
    }
    async load(quiet=false) {
        const v = ++this.version;
        const s = this.state;
        if (!quiet) {
            s.loading = true;
            s.rows = [];
        }
        try {
            const options = await this.orm.call("hutieu.ticket", "mobile_options", []);
            if (v !== this.version) return;
            const tab = options.tabs[s.tab] ? s.tab : "ticket";
            const domain = tab === "shift" ? [] : [["company_id","=",options.company]];
            if (tab !== "ticket") {
                const start = s.weekly ? this.day.startOf("week") : this.day;
                domain.push(["start_at","<",sql(start.plus({days:s.weekly ? 7 : 1}))],
                    ["end_at",">",sql(start)], ["state","!=","cancel"]);
            }
            const rows = await this.orm.searchRead("hutieu."+tab, domain, options.tabs[tab].fields);
            if (v === this.version) Object.assign(s, {tab, options, rows, error:""});
        } catch (e) {
            if (v === this.version) {
                s.error = e.data?.message || "Không thể cập nhật. Hãy kiểm tra kết nối.";
                s.rows = [];
            }
        } finally {
            if (v === this.version) s.loading = false;
        }
    }
    changeTab(key) {
        this.state.weekly = false;
        this.state.tab = key;
        this.state.query = "";
        this.load();
    }
    changeDay(days) {
        this.state.date = this.day.plus({days:days * (this.state.weekly ? 7 : 1)}).toISODate();
        this.load();
    }
    pickDay(ev) {
        if (ev.target.value) {
            this.state.date = ev.target.value;
            this.load();
        }
    }
    toggleWeek() {
        this.state.weekly = !this.state.weekly;
        this.load();
    }
    async preview(row) {
        const data = await this.orm.call("hutieu.shift", "payroll_preview", [[row.id]]);
        const props = {
            title: data.title,
            body: [data.summary, ...data.lines, data.notice].filter(Boolean).join("\n"),
        };
        if (data.ready && this.state.options.pay_manager) {
            this.dialog.add(ConfirmationDialog, {
                ...props, confirmLabel: "Tính phiếu chờ duyệt", cancelLabel: "Đóng", cancel: () => {},
                confirm: async () => {
                    const result = await this.orm.call("hutieu.shift", "prepare_shift_slip", [[row.id], data.revision]);
                    this.notification.add("Phiếu " + result.number + " đang chờ duyệt.", {type: "success"});
                    await this.load(true);
                },
            });
        } else {
            this.dialog.add(AlertDialog, {...props, confirmLabel: "Đóng"});
        }
    }
    more() {
        this.action.doAction("hutieu_operations.action_" + this.state.tab);
    }
    edit(row) {
        const tab = this.state.tab;
        const context = {};
        if (tab !== "ticket" && !row) {
            context.default_start_at = sql(this.day.set({hour:9}));
            context.default_end_at = sql(this.day.set({hour:tab === "shift" ? 17 : 10}));
        }
        this.editing = true;
        this.dialog.add(FormViewDialog, {
            resModel: "hutieu."+tab, resId: row?.id || false,
            title: this.state.options.tabs[tab].title, context, readonly: !this.editable,
            preventEdit: !this.editable, canExpand: false,
        }, {onClose: () => {
            this.editing = false;
            this.load(true);
        }});
    }
}
registry.category("actions").add("hutieu_operations.board", WorkBoard);




