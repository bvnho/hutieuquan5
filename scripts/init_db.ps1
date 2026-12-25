# Tạo lại từ đầu database "hutieu" cho môi trường phát triển trên máy.
# CẢNH BÁO: xóa database hutieu hiện có (kể cả đơn hàng đã nhập thử).
# Chạy từ thư mục hutieu:  powershell -ExecutionPolicy Bypass -File scripts\init_db.ps1
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Set-Location (Split-Path $PSScriptRoot -Parent)

$envVars = @{}
Get-Content .env | Where-Object { $_ -match "=" } | ForEach-Object { $k, $v = $_ -split "=", 2; $envVars[$k] = $v }
python make_config.py

Write-Host "1/6 Khởi động PostgreSQL, dừng Odoo"
docker compose build odoo   # đóng lõi ./odoo vào image
if ($LASTEXITCODE -ne 0) { throw "Build image lỗi" }
docker compose up -d db | Out-Null
docker compose stop odoo | Out-Null
for ($i = 0; $i -lt 30; $i++) {
    docker compose exec -T db pg_isready -U odoo | Out-Null
    if ($LASTEXITCODE -eq 0) { break }
    Start-Sleep -Seconds 1
}

Write-Host "2/6 Xóa database cũ và filestore"
docker compose exec -T db dropdb -U odoo --if-exists hutieu
docker compose run --rm -T --entrypoint bash odoo -c "rm -rf /var/lib/odoo/filestore/hutieu" | Out-Null

Write-Host "3/6 Tạo database với tiếng Việt"
docker compose run --rm -T odoo odoo -d hutieu -i base --load-language=vi_VN --stop-after-init
if ($LASTEXITCODE -ne 0) { throw "Tạo database lỗi" }

Write-Host "4/6 Thiết lập công ty Việt Nam (VND)"
docker compose run --rm -T --entrypoint bash odoo -c "odoo shell -d hutieu --no-http --db_host db --db_user odoo --db_password `$PASSWORD < /mnt/scripts/setup_company.py"
if ($LASTEXITCODE -ne 0) { throw "Thiết lập công ty lỗi" }

Write-Host "5/6 Cài l10n_vn, hutieu_shop và hutieu_operations"
docker compose run --rm -T odoo odoo -d hutieu -i l10n_vn,hutieu_shop,hutieu_operations,hutieu_accounting_vn,hutieu_payroll_vn,hutieu_shift_payroll,hutieu_workspace,hutieu_mobile --stop-after-init
if ($LASTEXITCODE -ne 0) { throw "Cài module lỗi" }

Write-Host "6/6 Tạo điểm bán, nhân viên mẫu, đặt mật khẩu, khởi động Odoo"
docker compose run --rm -T -e ODOO_ADMIN_PASSWORD=$($envVars["ODOO_ADMIN_PASSWORD"]) --entrypoint bash odoo -c "odoo shell -d hutieu --no-http --db_host db --db_user odoo --db_password `$PASSWORD < /mnt/scripts/setup_pos.py"
if ($LASTEXITCODE -ne 0) { throw "Tạo điểm bán lỗi" }
docker compose run --rm -T -e ODOO_STAFF_PASSWORD=$($envVars["ODOO_STAFF_PASSWORD"]) --entrypoint bash odoo -c "odoo shell -d hutieu --no-http --db_host db --db_user odoo --db_password `$PASSWORD < /mnt/scripts/setup_staff.py"
if ($LASTEXITCODE -ne 0) { throw "Tạo nhân viên lỗi" }
docker compose run --rm -T --entrypoint bash odoo -c "odoo shell -d hutieu --no-http --db_host db --db_user odoo --db_password `$PASSWORD < /mnt/scripts/setup_payroll.py"
if ($LASTEXITCODE -ne 0) { throw "Hợp đồng lương lỗi" }
docker compose run --rm -T --entrypoint bash odoo -c "odoo shell -d hutieu --no-http --db_host db --db_user odoo --db_password `$PASSWORD < /mnt/scripts/tao_chi_nhanh.py"
if ($LASTEXITCODE -ne 0) { throw "Tạo chi nhánh lỗi" }
docker compose up -d odoo | Out-Null
Write-Host "Xong. Mở http://localhost:8071 (Odoo dev trên máy; 8069 dành cho port-forward tới cụm) , đăng nhập admin, mật khẩu là ODOO_ADMIN_PASSWORD trong file .env"


