#!/usr/bin/env bash
# Sao lưu DB trên cụm về backups/ và đối chiếu mã SHA-256, vì `kubectl exec ... > file` có thể bị cắt giữa chừng mà không báo lỗi.
# Dùng: KUBECONFIG=<đường dẫn> bash scripts/sao_luu_cum.sh <nhãn>
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."
POD=${POD:-hutieu-db-0}; DB=${DB:-hutieu}; TAM=/tmp/sao_luu_$$.dump
F="backups/cluster_${DB}_before_${1:-thu_cong}_$(date +%Y%m%d_%H%M).dump"
trap 'kubectl exec "$POD" -- rm -f "$TAM" >/dev/null 2>&1 || true' EXIT
GOC=$(kubectl exec "$POD" -- bash -c "pg_dump -U \"\${POSTGRES_USER:-odoo}\" -Fc $DB > $TAM && sha256sum $TAM" | cut -c1-64)
for lan in 1 2 3 4 5 6; do
    kubectl exec "$POD" -- bash -c "cat $TAM; sleep 4" > "$F" || true   # sleep: chờ đẩy hết dữ liệu trước khi đóng kết nối
    if [ "$(sha256sum "$F" | cut -c1-64)" = "$GOC" ]; then echo "DU: $F ($(wc -c < "$F") byte, lần $lan)"; exit 0; fi
    echo "Lần $lan bị cắt ($(wc -c < "$F") byte), tải lại"
done
mv "$F" "$F.LOI"; echo "KHONG DU: $F.LOI" >&2; exit 1
