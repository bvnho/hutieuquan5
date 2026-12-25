import { patch } from "@web/core/utils/patch";
import { titleService } from "@web/core/browser/title_service";

const TEN_QUAN = "Hủ tiếu Quận 5";

// Odoo ghi cứng "Odoo" khi trang chưa có tên; thay bằng tên quán.
patch(titleService, {
    start() {
        const dichVu = super.start(...arguments);
        const datPhan = dichVu.setParts;
        dichVu.setParts = (phan) => {
            datPhan({ ...phan, tenQuan: undefined });
            if (!Object.keys(dichVu.getParts()).length) {
                datPhan({ tenQuan: TEN_QUAN });
            }
        };
        dichVu.setParts({});
        return dichVu;
    },
});
