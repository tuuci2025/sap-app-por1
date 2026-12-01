# ── POR1 Deploy (service-based) ──
# Use this INSTEAD of start-runtime.ps1 once install-services.ps1 has been run.
# Run in an ELEVATED PowerShell window:
#   .\deploy\deploy-services.ps1

# Both folders are detected automatically, so the script keeps working when
# the app is moved. Pass -FrontendDir / -ProxyDir only to override.
param(
    [string]$FrontendDir     = "",
    [string]$ProxyDir        = "",
    [string]$ProxyService    = "",
    [string]$FrontendService = ""
)

$ErrorActionPreference = "Continue"

# Restarting services needs administrator rights. Without them the restart is
# refused and the old proxy keeps running, so stop before changing anything.
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "ERROR: this window is not running as Administrator, so the services cannot be restarted." -ForegroundColor Red
    Write-Host "Close it, right-click PowerShell, choose 'Run as administrator' and run this script again." -ForegroundColor Red
    exit 1
}

# Finds the Windows service that owns the process listening on a port.
# Services may run node through NSSM or a .cmd file, so walk up the parent
# processes until one of them is a service.
function Find-ServiceByPort([int]$Port) {
    $conn = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $conn) { return "" }
    $procId = [int]$conn.OwningProcess
    for ($i = 0; $i -lt 6 -and $procId -gt 4; $i++) {
        $svc = Get-CimInstance Win32_Service -Filter "ProcessId = $procId" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($svc) { return $svc.Name }
        $proc = Get-CimInstance Win32_Process -Filter "ProcessId = $procId" -ErrorAction SilentlyContinue
        if (-not $proc) { break }
        $procId = [int]$proc.ParentProcessId
    }
    return ""
}

# Service names differ per server, so detect them from the ports they serve.
if (-not $ProxyService)    { $ProxyService    = Find-ServiceByPort 3001 }
if (-not $FrontendService) { $FrontendService = Find-ServiceByPort 8082 }
if (-not $ProxyService    -and (Get-Service POR1Proxy    -ErrorAction SilentlyContinue)) { $ProxyService    = "POR1Proxy" }
if (-not $FrontendService -and (Get-Service POR1Frontend -ErrorAction SilentlyContinue)) { $FrontendService = "POR1Frontend" }

# Frontend = the repository this script lives in.
if (-not $FrontendDir) { $FrontendDir = Split-Path -Parent $PSScriptRoot }

# The build fails when started through a shortcut/linked folder (for example a
# Desktop link to C:\Apps\POR1), so always work from the real folder.
$realDir = & node -e "console.log(require('fs').realpathSync(process.argv[1]))" $FrontendDir 2>$null
if ($LASTEXITCODE -eq 0 -and $realDir) { $FrontendDir = $realDir.Trim() }

# Proxy = the folder the POR1Proxy service actually runs from (set by NSSM).
if (-not $ProxyDir) {
    $regName = if ($ProxyService) { $ProxyService } else { "POR1Proxy" }
    $svcParams = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\$regName\Parameters" -ErrorAction SilentlyContinue
    if ($svcParams -and $svcParams.AppDirectory) { $ProxyDir = $svcParams.AppDirectory }
}
# Fallback: the proxy sits next to the app in a folder named "<app>-Proxy".
if (-not $ProxyDir -or -not (Test-Path $ProxyDir)) {
    $sibling = "$FrontendDir-Proxy"
    if (Test-Path "$sibling\server.js") { $ProxyDir = $sibling }
}

if (-not (Test-Path "$FrontendDir\package.json")) {
    Write-Host "ERROR: no package.json in $FrontendDir - run this script from the app's own deploy folder." -ForegroundColor Red
    exit 1
}
if (-not $ProxyDir -or -not (Test-Path $ProxyDir)) {
    Write-Host "ERROR: could not find the POR1Proxy service folder. Re-run with -ProxyDir <folder that holds server.js>." -ForegroundColor Red
    exit 1
}
Write-Host "Frontend folder: $FrontendDir" -ForegroundColor Cyan
Write-Host "Proxy folder:    $ProxyDir" -ForegroundColor Cyan
Write-Host "Proxy service:    $(if ($ProxyService) { $ProxyService } else { '(not found)' })" -ForegroundColor Cyan
Write-Host "Frontend service: $(if ($FrontendService) { $FrontendService } else { '(not found)' })" -ForegroundColor Cyan

Write-Host "`n[1/5] Pulling latest code..." -ForegroundColor Yellow
Set-Location $FrontendDir
git pull origin main

Write-Host "`n[2/5] Installing dependencies..." -ForegroundColor Yellow
npm install

Write-Host "`n[3/5] Building frontend..." -ForegroundColor Yellow
npm run build
if (-not (Test-Path "$FrontendDir\dist\index.html")) {
    Write-Host "ERROR: build produced no dist/index.html - aborting." -ForegroundColor Red
    exit 1
}

Write-Host "`n[4/5] Copying proxy server.js to $ProxyDir..." -ForegroundColor Yellow
$proxySource = (Resolve-Path "$FrontendDir\deploy\server.js").Path
$proxyTarget = Join-Path (Resolve-Path $ProxyDir).Path "server.js"
if ($proxySource -ieq $proxyTarget) {
    Write-Host "Proxy runs straight from the deploy folder - nothing to copy." -ForegroundColor Gray
} else {
    Copy-Item $proxySource $proxyTarget -Force
}

Write-Host "`n[5/5] Restarting services..." -ForegroundColor Yellow
$restarted = @()
$failed = @()
foreach ($svcName in @($ProxyService, $FrontendService)) {
    if ($svcName -and $restarted -notcontains $svcName -and $failed -notcontains $svcName) {
        try {
            Restart-Service $svcName -Force -ErrorAction Stop
            $restarted += $svcName
        } catch {
            $failed += $svcName
            Write-Host "ERROR: could not restart service '$svcName': $($_.Exception.Message)" -ForegroundColor Red
        }
    }
}
if (-not $ProxyService -or -not $FrontendService) {
    Write-Host "WARNING: no Windows service found for port $(if (-not $ProxyService) { '3001 (proxy)' } else { '8082 (frontend)' })." -ForegroundColor Red
    Write-Host "That part was NOT restarted. Services that look related:" -ForegroundColor Red
    Get-CimInstance Win32_Service |
        Where-Object { $_.Name -match 'POR1|proxy|node|http|nssm' -or $_.DisplayName -match 'POR1|proxy|node|http' -or $_.PathName -match 'POR1|nssm' } |
        Format-Table Name, DisplayName, State, PathName -AutoSize
    Write-Host "Re-run with -ProxyService <name> -FrontendService <name> to restart them." -ForegroundColor Red
}

if ($restarted.Count -gt 0) {
    Start-Sleep -Seconds 3
    Get-Service $restarted | Format-Table Name, Status, StartType -AutoSize
}

$health = $null
for ($try = 0; $try -lt 10 -and -not $health; $try++) {
    try { $health = Invoke-RestMethod "http://localhost:3001/api/health" -TimeoutSec 5 } catch { Start-Sleep -Seconds 2 }
}
if ($health) {
    Write-Host "Proxy health: $($health | ConvertTo-Json -Compress)" -ForegroundColor Green
} else {
    Write-Host "Proxy health check FAILED: nothing answers on http://localhost:3001/api/health" -ForegroundColor Red
}

if ($failed.Count -gt 0 -or -not $ProxyService -or -not $FrontendService -or -not $health) {
    Write-Host "`nDeployment NOT complete - the new code is on disk, but not every service was restarted (see the errors above).`n" -ForegroundColor Red
    exit 1
}
Write-Host "`nDeployment complete - http://10.1.0.88:8082 (hard refresh Ctrl+F5)`n" -ForegroundColor Cyan
