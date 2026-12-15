import { Component, onMounted, onWillStart, onWillUnmount, useState } from "@odoo/owl";
import { registry } from "@web/core/registry";
import { useService } from "@web/core/utils/hooks";
import { standardActionServiceProps } from "@web/webclient/actions/action_service";
import { ConfirmationDialog } from "@web/core/confirmation_dialog/confirmation_dialog";

class WorkspaceBoard extends Component {
    static template = "hutieu_workspace.Board";
    static props = { ...standardActionServiceProps };

    setup() {
        this.orm = useService("orm");
        this.dialog = useService("dialog");
        this.listVersion = 0;
        this.refreshing = false;
        this.state = useState({
            tabs: [], key: "", rows: [], query: "", appliedQuery: "", offset: 0, more: false,
            editor: null, changes: {}, error: "", busy: false, create: false,
        });
        onWillStart(async () => {
            await this.run(async () => {
                this.state.tabs = await this.orm.call("hutieu.document", "workspace_options", []);
                this.state.key = this.state.tabs[0]?.key || "";
                if (this.state.key) await this.load();
            });
        });
        onMounted(() => {
            this.refreshTimer = setInterval(() => this.refreshVisible(), 15000);
        });
        onWillUnmount(() => {
            clearInterval(this.refreshTimer);
            this.listVersion++;
        });
    }

    async run(callback) {
        if (this.state.busy) return;
        Object.assign(this.state, { busy: true, error: "" });
        try {
            await callback();
        } catch (error) {
            this.state.error = error.data?.message || error.message || "Không thể kết nối Odoo.";
        } finally {
            this.state.busy = false;
        }
    }

    call(method, args = []) {
        return this.orm.call("hutieu." + this.state.key, method, args);
    }

    async load() {
        this.listVersion++;
        const data = await this.call("page_data", [this.state.appliedQuery, this.state.offset]);
        Object.assign(this.state, data);
    }

    async refreshVisible() {
        const { busy, editor, key, appliedQuery, offset } = this.state;
        if (document.hidden || busy || editor || !key || this.refreshing) {
            return;
        }
        const version = this.listVersion;
        this.refreshing = true;
        try {
            const data = await this.call("page_data", [appliedQuery, offset]);
            if (version === this.listVersion && !this.state.busy && !this.state.editor) {
                Object.assign(this.state, data, { error: "" });
            }
        } catch {
            // Keep the last list until the next refresh or a manual retry.
        } finally {
            this.refreshing = false;
        }
    }

    change(key) {
        return this.run(async () => {
            Object.assign(this.state, { key, query: "", appliedQuery: "", offset: 0, editor: null, rows: [], create: false });
            await this.load();
        });
    }

    search(event) {
        event.preventDefault();
        return this.run(async () => {
            this.state.appliedQuery = this.state.query;
            this.state.offset = 0;
            await this.load();
        });
    }

    move(direction) {
        return this.run(async () => {
            this.state.offset += direction * 50;
            await this.load();
        });
    }

    async loadItem(id) {
        const editor = await (id ? this.call("item_data", [[id]]) : this.call("item_template"));
        this.state.changes = Object.fromEntries(
            editor.fields.filter((field) => field.edit && field.kind !== "file")
                .map((field) => [field.key, editor.values[field.key] || ""])
        );
        this.state.editor = editor;
    }

    open(id) {
        return this.run(() => this.loadItem(id));
    }

    attach(event) {
        const file = event.target.files[0];
        if (!file) return;
        return this.run(async () => {
            if (file.size > 5 * 1024 * 1024) throw new Error("Dung lượng tối đa là 5 MB.");
            const data = await new Promise((resolve, reject) => {
                const reader = new FileReader();
                reader.onload = () => resolve(reader.result.split(",")[1]);
                reader.onerror = reject;
                reader.readAsDataURL(file);
            });
            Object.assign(this.state.changes, { payload: data, filename: file.name });
        });
    }

    download() {
        return this.run(async () => {
            const record = await this.call("download_file", [[this.state.editor.id]]);
            const bytes = Uint8Array.from(atob(record.data), (char) => char.charCodeAt(0));
            const url = URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" }));
            const link = document.createElement("a");
            Object.assign(link, { href: url, download: record.filename });
            link.click();
            setTimeout(() => URL.revokeObjectURL(url), 1000);
        });
    }

    save(event) {
        event.preventDefault();
        return this.run(async () => {
            const { id, revision } = this.state.editor;
            const saved = await this.call("save_item", [id || false, revision || false, this.state.changes]);
            await this.loadItem(saved);
            await this.load();
        });
    }

    apply(action) {
        const { id, revision } = this.state.editor;
        this.dialog.add(ConfirmationDialog, {
            title: action.label,
            body: this.state.editor.title,
            confirmLabel: "Xác nhận",
            cancelLabel: "Hủy",
            cancel: () => {},
            confirm: () => this.run(async () => {
                await this.call("apply_action", [[id], action.key, revision]);
                await this.loadItem(id);
                await this.load();
            }),
        });
    }
}

registry.category("actions").add("hutieu_workspace.board", WorkspaceBoard);
