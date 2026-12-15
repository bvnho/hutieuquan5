# Nối cổng 8069 trên máy này tới Odoo trên cụm Kubernetes (dùng chung 1 server cho mọi máy).
# Cần mạng tới được cụm. Để cửa sổ này mở trong lúc dùng; tự nối lại ngay nếu đứt.
#   Web:              http://localhost:8069
#   Android emulator: http://10.0.2.2:8069
#   Odoo dev Docker trên máy: http://localhost:8071
param(
    [string]$Kubeconfig = $env:KUBECONFIG,
    [int]$Port = 8069
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Kubeconfig) { throw "Truyền -Kubeconfig <đường dẫn file kubeconfig> hoặc đặt biến môi trường KUBECONFIG" }
$env:KUBECTL_PORT_FORWARD_WEBSOCKETS = "false"   # kiểu kết nối cũ (SPDY), ổn định hơn khi mạng chập chờn
while ($true) {
    # nối thẳng vào pod Odoo đang chạy (lấy lại tên pod mỗi lần, vì pod đổi tên khi Odoo khởi động lại)
    $pod = kubectl --kubeconfig $Kubeconfig --request-timeout=15s get pod -l component=odoo `
        --field-selector=status.phase=Running -o name 2>$null | Select-Object -First 1
    if (-not $pod) { Write-Host "Chưa thấy pod Odoo (mất mạng?), thử lại..."; Start-Sleep -Seconds 3; continue }
    Write-Host ("{0:HH:mm:ss} Nối localhost:{1} -> {2} (Ctrl+C để dừng)" -f (Get-Date), $Port, $pod)
    kubectl --kubeconfig $Kubeconfig port-forward $pod "${Port}:8069"
    Write-Host "Mất kết nối, nối lại..."
    Start-Sleep -Milliseconds 500
}
