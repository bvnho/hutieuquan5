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
function Get-HutieuEmulator {
    foreach ($line in (& $adb devices)) {
        if ($line -match '^(emulator-\d+)\s+(\S+)') {
            $serialId = $Matches[1]
            $connection = $Matches[2]
            $avd = & $adb -s $serialId emu avd name 2>$null
            if ($avd -contains 'hutieu_pixel8') {
                return @{ Serial = $serialId; State = $connection }
            }
        }
    }
}
if (-not (Get-HutieuEmulator)) {
    Start-Process "$sdk\emulator\emulator.exe" -ArgumentList "-avd", "hutieu_pixel8"
}
$deadline = (Get-Date).AddMinutes(5)
$promptShown = $false
while ($true) {
    $device = Get-HutieuEmulator
    if ($device.State -eq 'unauthorized' -and -not $promptShown) {
        Write-Host "hutieu_pixel8: hãy bấm Allow ở hộp Allow USB debugging? trên máy ảo để tiếp tục."
        $promptShown = $true
    }
    if ($device.State -eq 'device') {
        $serialId = $device.Serial
        if ((& $adb -s $serialId shell getprop sys.boot_completed) -eq '1') { break }
    }
    if ((Get-Date) -ge $deadline) { throw "ADB chưa sẵn sàng cho hutieu_pixel8. Trạng thái: $($device.State)" }
    Start-Sleep -Seconds 3
}

if ($CaiLai) {
    Write-Host "2/3 Build và cài lại app"
    $env:JAVA_HOME = "C:\Program Files\Microsoft\jdk-21.0.12.101-hotspot"
    Push-Location $PSScriptRoot
    flutter build apk --debug
    if ($LASTEXITCODE -ne 0) { Pop-Location; throw "Build lỗi" }
    & $adb -s $serialId install -r "build\app\outputs\flutter-apk\app-debug.apk"
    Pop-Location
    if ($LASTEXITCODE -ne 0) { throw "Cài APK lỗi" }
} else {
    Write-Host "2/3 App đã cài sẵn (thêm -CaiLai để cài bản mới)"
}

Write-Host "3/3 Mở app"
& $adb -s $serialId shell am start -W -n "$app/.MainActivity"
if ($LASTEXITCODE -ne 0) { throw "Không mở được app Hủ tiếu" }
Write-Host "Máy chủ Docker trong app: http://10.0.2.2:8071"
