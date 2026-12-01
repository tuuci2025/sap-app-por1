# ── POR1 Deploy (service-based) ──
# Use this INSTEAD of start-runtime.ps1 once install-services.ps1 has been run.
# Run in an ELEVATED PowerShell window:
#   .\deploy\deploy-services.ps1

# Both folders are detected automatically, so the script keeps working when
# the app is moved. Pass -FrontendDir / -ProxyDir only to override.
param(
    [string]$FrontendDir = "",
    [string]$ProxyDir    = ""
)

$ErrorActionPreference = "Continue"

# Frontend = the repository this script lives in.
if (-not $FrontendDir) { $FrontendDir = Split-Path -Parent $PSScriptRoot }

# The build fails when started through a shortcut/linked folder (for example a
# Desktop link to C:\Apps\POR1), so always work from the real folder.
$realDir = & node -e "console.log(require('fs').realpathSync(process.argv[1]))" $FrontendDir 2>$null
if ($LASTEXITCODE -eq 0 -and $realDir) { $FrontendDir = $realDir.Trim() }

# Proxy = the folder the POR1Proxy service actually runs from (set by NSSM).
if (-not $ProxyDir) {
    $svcParams = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\POR1Proxy\Parameters" -ErrorAction SilentlyContinue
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
Restart-Service POR1Proxy -Force
Restart-Service POR1Frontend -Force

Start-Sleep -Seconds 3
Get-Service POR1Proxy, POR1Frontend | Format-Table Name, Status, StartType -AutoSize

try {
    $health = Invoke-RestMethod "http://localhost:3001/api/health" -TimeoutSec 10
    Write-Host "Proxy health: $($health | ConvertTo-Json -Compress)" -ForegroundColor Green
} catch {
    Write-Host "Proxy health check FAILED: $($_.Exception.Message)" -ForegroundColor Red
}

Write-Host "`nDeployment complete - http://10.1.0.88:8082 (hard refresh Ctrl+F5)`n" -ForegroundColor Cyan
