# Triển khai Odoo hủ tiếu lên một cụm Kubernetes (namespace lấy theo context trong kubeconfig).
# Cần: kubectl trong PATH, file kubeconfig có quyền trên namespace (truyền -Kubeconfig hoặc đặt biến KUBECONFIG).
# Chạy từ thư mục hutieu:
#   powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1            # triển khai / cập nhật
#   powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1 -Upgrade   # sau khi sửa code module: cập nhật + nâng cấp module
param(
    [string]$Kubeconfig = $env:KUBECONFIG,
    [switch]$Upgrade
)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = New-Object System.Text.UTF8Encoding $false   # PowerShell 5.1 mặc định đổi tiếng Việt thành "?" khi pipe sang kubectl
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root
if (-not $Kubeconfig) { throw "Truyền -Kubeconfig <đường dẫn file kubeconfig> hoặc đặt biến môi trường KUBECONFIG" }
$env:KUBECONFIG = (Resolve-Path $Kubeconfig).Path

function Invoke-Kube { kubectl --request-timeout=30s @args; if ($LASTEXITCODE -ne 0) { throw "kubectl $args lỗi" } }
function Wait-Ready([string]$res, [int]$minutes = 10) {
    # chờ đủ pod sẵn sàng bằng cách hỏi trạng thái định kỳ (chịu được mạng chập chờn)
    for ($i = 0; $i -lt ($minutes * 6); $i++) {
        $r = kubectl --request-timeout=20s get $res -o "jsonpath={.status.readyReplicas}/{.spec.replicas}" 2>$null
        if ($r -match "^(\d+)/(\d+)$" -and $Matches[1] -eq $Matches[2] -and $Matches[2] -ne "0") { Write-Host "   $res sẵn sàng ($r)"; return }
        Start-Sleep -Seconds 10
    }
    throw "$res chưa sẵn sàng sau $minutes phút, xem: kubectl describe $res"
}
function Set-KubeObject([string[]]$createArgs) {
    # tạo hoặc cập nhật Secret/ConfigMap: kubectl create ... --dry-run=client -o yaml | kubectl apply --server-side -f -
    # (server-side: không lưu bản sao dữ liệu vào annotation, vốn giới hạn 256 KB, nên ConfigMap gần 1 MB vẫn được)
    $yaml = kubectl create @createArgs --dry-run=client -o yaml
    if ($LASTEXITCODE -ne 0) { throw "kubectl create $createArgs lỗi" }
    $yaml | kubectl apply --server-side --force-conflicts --field-manager=hutieu-deploy -f -
    if ($LASTEXITCODE -ne 0) { throw "kubectl apply lỗi" }
}

Write-Host "1/6 Kiểm tra kết nối cụm"
Invoke-Kube get pods | Out-Null
Write-Host ("   namespace: " + (kubectl config view --minify -o "jsonpath={..namespace}"))

Write-Host "2/6 Tạo Secret (mật khẩu, odoo.conf) từ .env"
$envVars = @{}
Get-Content .env | Where-Object { $_ -match "=" } | ForEach-Object { $k, $v = $_ -split "=", 2; $envVars[$k] = $v }
python make_config.py | Out-Null
Set-KubeObject @("secret", "generic", "hutieu-secrets",
    "--from-literal=POSTGRES_PASSWORD=$($envVars['POSTGRES_PASSWORD'])",
    "--from-literal=ODOO_ADMIN_PASSWORD=$($envVars['ODOO_ADMIN_PASSWORD'])",
    "--from-literal=ODOO_STAFF_PASSWORD=$($envVars['ODOO_STAFF_PASSWORD'])")
Set-KubeObject @("secret", "generic", "hutieu-odoo-conf", "--from-file=odoo.conf=config/odoo.k8s.conf")

Write-Host "3/6 Đóng gói module (dự án, Odoo Mates, OCA payroll) vào ConfigMap"
$pack = Join-Path $env:TEMP "hutieu-pack"
python k8s/pack_addons.py $pack
if ($LASTEXITCODE -ne 0) { throw "Đóng gói module lỗi" }
Set-KubeObject @("configmap", "hutieu-addon", "--from-file=hutieu_addons.tgz=$pack\hutieu_addons.tgz")
Set-KubeObject @("configmap", "hutieu-tp-odoomates", "--from-file=odoomates.tgz=$pack\odoomates.tgz")
Set-KubeObject @("configmap", "hutieu-tp-payroll", "--from-file=payroll.tgz=$pack\payroll.tgz")
Set-KubeObject @("configmap", "hutieu-scripts", "--from-file=scripts/setup_company.py", "--from-file=scripts/setup_pos.py", "--from-file=scripts/setup_staff.py", "--from-file=scripts/setup_payroll.py", "--from-file=scripts/tao_chi_nhanh.py")

Write-Host "4/6 PostgreSQL"
Invoke-Kube apply -f k8s/postgres.yaml
Invoke-Kube apply -f k8s/storage.yaml
Wait-Ready statefulset/hutieu-db 5

Write-Host "5/6 Khởi tạo database (bỏ qua nếu đã có)"
kubectl delete job hutieu-init-db --ignore-not-found | Out-Null
if (kubectl get deployment hutieu-odoo --ignore-not-found -o name) { Invoke-Kube scale deployment/hutieu-odoo --replicas=0 }
Invoke-Kube apply -f k8s/init-job.yaml
# Hỏi trạng thái mỗi 10 giây (không dùng kubectl wait vì mạng chập chờn làm đứt watch)
$ok = $false
for ($i = 0; $i -lt 120; $i++) {
    $st = kubectl --request-timeout=20s get job hutieu-init-db -o "jsonpath={.status.succeeded}/{.status.failed}" 2>$null
    if ($st -like "1/*") { $ok = $true; break }
    if ($st -match "/[1-9]") { break }
    Start-Sleep -Seconds 10
}
kubectl logs job/hutieu-init-db --tail=5
if (-not $ok) { throw "Job khởi tạo lỗi, xem: kubectl logs job/hutieu-init-db" }

Write-Host "6/6 Odoo"
Invoke-Kube apply -f k8s/odoo.yaml
Invoke-Kube scale deployment/hutieu-odoo --replicas=1
Invoke-Kube rollout restart deployment/hutieu-odoo
Start-Sleep -Seconds 15; Wait-Ready deployment/hutieu-odoo 10
if ($Upgrade) {
    Write-Host "   Nâng cấp module dự án + cài Kế toán, Lương nếu chưa có"
    # gọi kubectl trực tiếp: truyền qua hàm PowerShell (@args) sẽ mất dấu "--"
    kubectl exec deployment/hutieu-odoo -c odoo -- bash -c 'odoo -d hutieu -i hutieu_operations,hutieu_accounting_vn,hutieu_payroll_vn,hutieu_shift_payroll,hutieu_workspace,hutieu_mobile,hutieu_website_style -u hutieu_shop,hutieu_operations,hutieu_accounting_vn,hutieu_payroll_vn,hutieu_shift_payroll,hutieu_workspace,hutieu_mobile,hutieu_website_style --stop-after-init --no-http --db_host $HOST --db_user $USER --db_password $PASSWORD'
    if ($LASTEXITCODE -ne 0) { throw "Nâng cấp module lỗi" }
    Write-Host "   Cập nhật nhân viên mẫu"
    kubectl exec deployment/hutieu-odoo -c odoo -- bash -c 'odoo shell -d hutieu --no-http --db_host $HOST --db_user $USER --db_password $PASSWORD < /mnt/scripts/setup_staff.py'
    if ($LASTEXITCODE -ne 0) { throw "Tạo nhân viên lỗi" }
    Write-Host "   Hợp đồng lương mẫu"
    kubectl exec deployment/hutieu-odoo -c odoo -- bash -c 'odoo shell -d hutieu --no-http --db_host $HOST --db_user $USER --db_password $PASSWORD < /mnt/scripts/setup_payroll.py'
    if ($LASTEXITCODE -ne 0) { throw "Hợp đồng lương lỗi" }
    Invoke-Kube rollout restart deployment/hutieu-odoo
    Start-Sleep -Seconds 15; Wait-Ready deployment/hutieu-odoo 10
}

Write-Host ""
Write-Host "Xong. Mở demo (giữ cửa sổ này chạy):"
Write-Host "   kubectl --kubeconfig `"$env:KUBECONFIG`" port-forward svc/hutieu-odoo 8070:8069"
Write-Host "   rồi vào http://localhost:8070 , đăng nhập admin / ODOO_ADMIN_PASSWORD trong .env"


