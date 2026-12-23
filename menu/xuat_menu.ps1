# Xuat menu ra PNG (2x, 3840x2160) va PDF cho ca 2 ban: chu va co hinh.
# So dien thoai lay tu SHOP_PHONE trong ..\.env (khong ghi vao file HTML, khong len git).
# Chay:  powershell -ExecutionPolicy Bypass -File menu\xuat_menu.ps1 [-Mau suong|bacha|su|navy]
param([ValidateSet('suong','bacha','su','navy')][string]$Mau = 'suong')
$ErrorActionPreference = 'Stop'
$goc   = Split-Path -Parent $MyInvocation.MyCommand.Path
$ra    = Join-Path $goc 'xuat'
New-Item -ItemType Directory -Force $ra | Out-Null

$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
            "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe") |
          Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $chrome) { throw 'Khong tim thay Chrome hoac Edge' }

$sdt = ''
$env_file = Join-Path (Split-Path -Parent $goc) '.env'
if (Test-Path $env_file) {
    $dong = Get-Content $env_file -Encoding UTF8 | Where-Object { $_ -match '^SHOP_PHONE=' } | Select-Object -First 1
    if ($dong) { $sdt = ($dong -replace '^SHOP_PHONE=', '').Trim().Trim('"') }
}

$html = [IO.File]::ReadAllText((Join-Path $goc 'menu_ngang.html'), [Text.Encoding]::UTF8)
if ($sdt) { $html = $html.Replace('{{SHOP_PHONE}}', $sdt) }
$tam = Join-Path $ra '_tam.html'
[IO.File]::WriteAllText($tam, $html, (New-Object Text.UTF8Encoding($false)))
$url = 'file:///' + ($tam -replace '\\', '/')

foreach ($ban in @(@{ten='menu_chu'; q="?kieu=chu&mau=$Mau"}, @{ten='menu_hinh'; q="?mau=$Mau"})) {
    $png = Join-Path $ra "$($ban.ten).png"
    $pdf = Join-Path $ra "$($ban.ten).pdf"
    Remove-Item $png, $pdf -ErrorAction SilentlyContinue
    $ErrorActionPreference = 'Continue'   # Chrome ghi canh bao ra stderr
    & $chrome --headless=new --disable-gpu --hide-scrollbars --window-size=1920,1080 --force-device-scale-factor=2 `
        --virtual-time-budget=8000 "--screenshot=$png" "$url$($ban.q)" 2>$null | Out-Null
    & $chrome --headless=new --disable-gpu --no-pdf-header-footer --virtual-time-budget=8000 `
        "--print-to-pdf=$pdf" "$url$($ban.q)" 2>$null | Out-Null
    $ErrorActionPreference = 'Stop'
    if (-not ((Test-Path $png) -and (Test-Path $pdf))) { throw "Xuat loi: $($ban.ten)" }
    Write-Host "Xong: $png, $pdf"
}
Remove-Item $tam -Force
