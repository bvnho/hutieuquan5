# Mở Odoo trên cụm ra Internet bằng HTTPS (Ingress + chứng chỉ Let's Encrypt).
#   powershell -ExecutionPolicy Bypass -File k8s\mo_link_https.ps1 -Kubeconfig <file> -Namespace <namespace> -Domain <tên miền>
# Sau đó vào https://<tên miền>/web/login. Chứng chỉ cấp tự động trong 1-2 phút.
param(
    [Parameter(Mandatory = $true)][string]$Kubeconfig,
    [Parameter(Mandatory = $true)][string]$Domain,
    [Parameter(Mandatory = $true)][string]$Namespace
)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$yaml = (Get-Content -Raw -Encoding UTF8 "$PSScriptRoot\ingress.yaml") -replace "DOMAIN_PLACEHOLDER", $Domain
$yaml | kubectl --kubeconfig $Kubeconfig -n $Namespace apply -f -
if ($LASTEXITCODE -ne 0) { throw "kubectl apply lỗi" }
Write-Host "Chờ chứng chỉ HTTPS..."
for ($i = 0; $i -lt 60; $i++) {
    $ready = kubectl --kubeconfig $Kubeconfig -n $Namespace get certificate hutieu-odoo-tls -o jsonpath="{.status.conditions[?(@.type=='Ready')].status}" 2>$null
    if ($ready -eq "True") { Write-Host "Xong: https://$Domain/web/login"; exit 0 }
    Start-Sleep -Seconds 5
}
Write-Host "Chứng chỉ chưa sẵn sàng. Xem: kubectl -n $Namespace describe certificate hutieu-odoo-tls"
exit 1
