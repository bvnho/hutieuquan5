# Tải mã nguồn Odoo 19 Community + module bên thứ ba ĐÚNG phiên bản đang dùng (để mọi máy chạy giống nhau).
# Chạy từ thư mục hutieu:  powershell -ExecutionPolicy Bypass -File scripts\tai_ma_nguon.ps1
# Cần: Git. Tải khoảng vài trăm MB.
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Set-Location (Split-Path $PSScriptRoot -Parent)

$repos = @(
    @{ Dir = "odoo";                   Url = "https://github.com/odoo/odoo.git";          Commit = "dceed838e08cffe12ff944f9188afe8ac15a83d5" },
    @{ Dir = "third_party\odoomates";   Url = "https://github.com/odoomates/odooapps.git";  Commit = "c84367ee9a8de78740e62b5894f29f42073e0e79" },
    @{ Dir = "third_party\oca-payroll"; Url = "https://github.com/OCA/payroll.git";         Commit = "29747b30e9af4405741f19a59595e44f35af47f0" }
)
foreach ($r in $repos) {
    if (Test-Path (Join-Path $r.Dir ".git")) { Write-Host "Đã có $($r.Dir), bỏ qua"; continue }
    Write-Host "Tải $($r.Dir) ..."
    New-Item -ItemType Directory -Force $r.Dir | Out-Null
    git -C $r.Dir init -q
    git -C $r.Dir config core.autocrlf false
    git -C $r.Dir config core.longpaths true
    git -C $r.Dir remote add origin $r.Url
    git -C $r.Dir fetch --depth 1 origin $r.Commit
    if ($LASTEXITCODE -ne 0) { throw "Tải $($r.Dir) lỗi" }
    git -C $r.Dir checkout -q FETCH_HEAD
}
Write-Host "Xong."
