import { onMounted, onWillUnmount } from "@odoo/owl";
import { registry } from "@web/core/registry";
import { listView } from "@web/views/list/list_view";
import { calendarView } from "@web/views/calendar/calendar_view";
import { kanbanView } from "@web/views/kanban/kanban_view";
import { formView } from "@web/views/form/form_view";

const views = registry.category("views");
// Refresh only the three new overview screens. Never replace a form being edited.
for (const view of [listView, calendarView, kanbanView]) {
    class LiveController extends view.Controller {
        setup() {
            super.setup();
            let timer;
            let loading = false;
            const refresh = async () => {
                if (loading || document.hidden || document.querySelector(".modal.show") ||
                    this.model.root?.selection?.length) {
                    return;
                }
                loading = true;
                try {
                    await this.model.load();
                } finally {
                    loading = false;
                }
            };
            onMounted(() => {
                timer = setInterval(refresh, 15000);
                document.addEventListener("visibilitychange", refresh);
            });
            onWillUnmount(() => {
                clearInterval(timer);
                document.removeEventListener("visibilitychange", refresh);
            });
        }
    }
    views.add("hutieu_" + view.type, { ...view, Controller: LiveController });
}

class WorkForm extends formView.Controller {
    async onWillSaveRecord(record, changes) {
        if (!record.isNew && record.data.revision) {
            changes.revision = record.data.revision;
        }
        return super.onWillSaveRecord(record, changes);
    }
}
views.add("hutieu_form", { ...formView, Controller: WorkForm });
