# Keeps the WhatsApp bridge running on Windows (started at logon by Task
# Scheduler, see scripts/setup-personal-sync.ps1). Restarts it if it exits.
param([Parameter(Mandatory = $true)][string]$BridgeDir)

$logDir = Join-Path $env:LOCALAPPDATA 'SecondBrain\logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'whatsapp-bridge.log'

Set-Location $BridgeDir
while ($true) {
    "=== bridge start $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" | Add-Content -Encoding utf8 $log
    & (Join-Path $BridgeDir 'whatsapp-bridge.exe') *>&1 | Add-Content -Encoding utf8 $log
    "=== bridge exited ($LASTEXITCODE); restarting in 60s" | Add-Content -Encoding utf8 $log
    Start-Sleep -Seconds 60
}
