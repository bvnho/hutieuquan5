# Mở máy ảo Android và app Hủ tiếu Quận 5 mà không cần Android Studio.
# Chạy: chuột phải file này -> "Run with PowerShell", hoặc:
#   powershell -ExecutionPolicy Bypass -File mobile\chay_may_ao.ps1   (chạy từ thư mục gốc dự án)
#   thêm -CaiLai để build và cài lại app sau khi sửa code
param([switch]$CaiLai)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$sdk = "$env:LOCALAPPDATA\Android\sdk"
$adb = "$sdk\platform-tools\adb.exe"
$app = "vn.hutieu.hutieu_mobile"

Write-Host "1/3 Bật máy ảo hutieu_pixel8 (lần đầu mất 1-2 phút)"
if (-not ((& $adb devices) -match "emulator-\d+\s+device")) {
    Start-Process "$sdk\emulator\emulator.exe" -ArgumentList "-avd", "hutieu_pixel8"
}
& $adb wait-for-device
while ((& $adb shell getprop sys.boot_completed 2>$null) -notmatch "1") { Start-Sleep -Seconds 3 }

if ($CaiLai) {
    Write-Host "2/3 Build và cài lại app"
    $env:JAVA_HOME = "C:\Program Files\Microsoft\jdk-21.0.12.101-hotspot"
    Push-Location $PSScriptRoot
    flutter build apk --debug
    if ($LASTEXITCODE -ne 0) { Pop-Location; throw "Build lỗi" }
    & $adb install -r "build\app\outputs\flutter-apk\app-debug.apk"
    Pop-Location
} else {
    Write-Host "2/3 App đã cài sẵn (thêm -CaiLai để cài bản mới)"
}

Write-Host "3/3 Mở app"
& $adb shell monkey -p $app -c android.intent.category.LAUNCHER 1 2>&1 | Out-Null
Write-Host "Xong. Nhớ bật Odoo: docker compose up -d (trong thư mục hutieu). Máy chủ trong app: http://10.0.2.2:8069"
