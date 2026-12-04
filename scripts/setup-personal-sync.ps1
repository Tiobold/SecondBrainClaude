<#
.SYNOPSIS
  Windows version of setup-personal-sync.sh: a separate, personal Claude Code
  instance that runs a nightly unattended sync of WhatsApp, Telegram, personal
  Gmail and Calendar into the vault, with voice notes transcribed and photos
  read locally. See integrations/personal-sync/README.md.

.DESCRIPTION
  Safe to re-run: every step checks what is already done. Uses winget for
  missing tools and Task Scheduler instead of launchd.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup-personal-sync.ps1 "$env:USERPROFILE\ObsidianVaults\SecondBrain"
#>
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$VaultPath,
    [string]$Name = '',
    [string]$Email = '',
    [string]$ApiKey = '',
    [string]$McpDir = (Join-Path $env:USERPROFILE 'mcp'),
    [string]$Time = '20:04',
    [switch]$SkipWhatsApp,
    [switch]$SkipTelegram
)

$ErrorActionPreference = 'Continue'
if ($env:OS -ne 'Windows_NT') { Write-Error 'This is the Windows installer; on macOS use setup-personal-sync.sh.'; exit 1 }
if (-not (Test-Path $VaultPath)) { Write-Error "Vault not found: $VaultPath"; exit 1 }

$RepoDir   = Split-Path -Parent $PSScriptRoot
$VaultAbs  = (Resolve-Path $VaultPath).Path
$SyncDir   = Join-Path $McpDir 'personal-sync'
$ConfigDir = Join-Path $env:USERPROFILE '.claude-personal'
$LogDir    = Join-Path $env:LOCALAPPDATA 'SecondBrain\logs'
$Utf8      = New-Object System.Text.UTF8Encoding $false   # no BOM: Claude Code reads these files
New-Item -ItemType Directory -Force -Path $McpDir, $SyncDir, $ConfigDir, $LogDir | Out-Null

$Status = [ordered]@{ 'Tools' = 'skipped'; 'WhatsApp' = 'skipped'; 'Telegram' = 'skipped'; 'Vault instructions' = 'skipped'; 'Personal sync' = 'skipped' }
$Manual = New-Object System.Collections.Generic.List[string]

function Update-SessionPath {
    $env:Path = @(
        (Join-Path $env:USERPROFILE '.local\bin'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'),
        [Environment]::GetEnvironmentVariable('Path', 'User'),
        [Environment]::GetEnvironmentVariable('Path', 'Machine')
    ) -join ';'
}
# Run a native command without letting its stderr become a PowerShell error
# (Windows PowerShell 5.1 turns redirected stderr into ErrorRecords, which
# abort the script when ErrorActionPreference is Stop, as in CI). Exit codes
# are kept in $LASTEXITCODE.
function Invoke-Native([scriptblock]$Block) {
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'SilentlyContinue'
    try { & $Block } catch { Write-Verbose $_ } finally { $ErrorActionPreference = $eap }
}
function Test-Cmd([string]$c) { [bool](Get-Command $c -ErrorAction SilentlyContinue) }
function Install-WinGet([string]$id) {
    Write-Host "installing $id with winget"
    winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements | Out-Host
}
function Ask([string]$prompt) { if ([Environment]::UserInteractive) { Read-Host $prompt } else { '' } }

# --- 1. Tools --------------------------------------------------------------
Write-Host '== 1/6: tools (git, uv, node, go, C compiler, claude) =='
Update-SessionPath
if (-not (Test-Cmd winget)) { Write-Error 'winget not found: install "App Installer" from the Microsoft Store and re-run.'; exit 1 }
if (-not (Test-Cmd git))  { Install-WinGet 'Git.Git' }
if (-not (Test-Cmd uv))   { Install-WinGet 'astral-sh.uv' }
if (-not (Test-Cmd npx))  { Install-WinGet 'OpenJS.NodeJS.LTS' }     # obsidian-mcp-server runs via npx
if (-not $SkipWhatsApp) {
    if (-not (Test-Cmd go))  { Install-WinGet 'GoLang.Go' }
    # The bridge uses go-sqlite3, which needs cgo and a C compiler on Windows.
    if (-not (Test-Cmd gcc)) { Install-WinGet 'BrechtSanders.WinLibs.POSIX.UCRT' }
}
Update-SessionPath
if (-not (Test-Cmd claude)) {
    Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression
    Update-SessionPath
}
$missing = @('git', 'uv', 'npx', 'claude') + $(if (-not $SkipWhatsApp) { @('go', 'gcc') } else { @() }) | Where-Object { -not (Test-Cmd $_) }
if ($missing) { Write-Error "still missing: $($missing -join ', '). Open a new PowerShell window and re-run."; exit 1 }
$Status['Tools'] = 'ok'
$Uv = (Get-Command uv).Source

# --- 2. WhatsApp -----------------------------------------------------------
if (-not $SkipWhatsApp) {
    Write-Host ''
    Write-Host '== 2/6: WhatsApp MCP (names, local voice transcription, images) =='
    $WA = Join-Path $McpDir 'whatsapp-mcp'
    $Bridge = Join-Path $WA 'whatsapp-bridge'
    $Patch = Join-Path $RepoDir 'integrations\whatsapp-mcp\whatsapp-mcp-local.patch'
    # autocrlf off: the patch has LF line endings and must match the files exactly.
    if (-not (Test-Path (Join-Path $WA '.git'))) { git clone -q -c core.autocrlf=false https://github.com/lharries/whatsapp-mcp.git $WA }
    Invoke-Native { git -C $WA apply --reverse --check $Patch 2>$null }
    if ($LASTEXITCODE -eq 0) { Write-Host 'patch already applied' }
    else {
        Invoke-Native { git -C $WA apply --check $Patch 2>$null }
        if ($LASTEXITCODE -eq 0) { git -C $WA apply $Patch; Write-Host 'patch applied' }
        else { Write-Warning "patch does not apply to $WA (local changes or a newer upstream); see integrations\whatsapp-mcp\README.md" }
    }
    $env:CGO_ENABLED = '1'
    Push-Location $Bridge
    go mod tidy; go build -o whatsapp-bridge.exe .
    $built = ($LASTEXITCODE -eq 0)
    Pop-Location
    if ($built) { Push-Location (Join-Path $WA 'whatsapp-mcp-server'); & $Uv sync -q; $built = ($LASTEXITCODE -eq 0); Pop-Location }
    if ($built) {
        Copy-Item (Join-Path $RepoDir 'integrations\personal-sync\run-bridge.ps1') $SyncDir -Force
        # First link: the QR code needs a visible window. Later runs reuse the session.
        if (-not (Test-Path (Join-Path $Bridge 'store\whatsapp.db'))) {
            Write-Host ''
            Write-Host 'A window will open with a QR code. In WhatsApp on your phone: Settings > Linked devices > Link a device.'
            Write-Host 'Wait for "Connected to WhatsApp", then close that window to continue.'
            Start-Process -FilePath (Join-Path $Bridge 'whatsapp-bridge.exe') -WorkingDirectory $Bridge -Wait
        }
        $task = 'SecondBrain WhatsApp bridge'
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$SyncDir\run-bridge.ps1`" -BridgeDir `"$Bridge`""
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
        $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
        Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
        Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
        Start-ScheduledTask -TaskName $task
        $Status['WhatsApp'] = "ok (bridge runs as the '$task' task)"
        if (-not (Test-Path (Join-Path $Bridge 'store\whatsapp.db'))) {
            $Manual.Add("Link WhatsApp: run $Bridge\whatsapp-bridge.exe once from that folder and scan the QR code (Linked devices). Re-link about every 20 days.")
        }
    } else { $Status['WhatsApp'] = 'failed - see output above (the bridge needs gcc on PATH and CGO_ENABLED=1)' }
}

# --- 3. Telegram -----------------------------------------------------------
if (-not $SkipTelegram) {
    Write-Host ''
    Write-Host '== 3/6: Telegram MCP (local whisper) =='
    $TG = Join-Path $McpDir 'telegram-mcp'
    if (-not (Test-Path (Join-Path $TG '.git'))) { git clone -q https://github.com/chigwell/telegram-mcp.git $TG }
    Push-Location $TG
    & $Uv sync -q --extra whisper --inexact
    if ($LASTEXITCODE -eq 0) {
        $Status['Telegram'] = 'ok'
        if (-not (Test-Path (Join-Path $TG '.env'))) {
            if ((Ask 'Log in to Telegram now (needs API ID/hash from my.telegram.org)? [y/N]') -match '^[yY]') { & $Uv run session_string_generator.py }
            if (-not (Test-Path (Join-Path $TG '.env'))) { $Manual.Add("Log in to Telegram: cd $TG; uv run session_string_generator.py  (API ID and hash from https://my.telegram.org).") }
        }
    } else { $Status['Telegram'] = 'failed - see output above' }
    Pop-Location
}

# --- 4. Vault note ---------------------------------------------------------
Write-Host ''
Write-Host '== 4/6: sync instructions and personal context notes in the vault =='
$Note = Join-Path $VaultAbs 'Meta\Claude Context\Daily Sync Instructions - Personal.md'
if (Test-Path -LiteralPath $Note) { $Status['Vault instructions'] = 'kept existing note' }
else {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Note) | Out-Null
    Copy-Item (Join-Path $RepoDir 'templates\claude-context\daily-sync-instructions-personal.md') -Destination $Note
    $Status['Vault instructions'] = 'created (edit it to taste)'
}
Write-Host "$($Status['Vault instructions']): $Note"
foreach ($pair in @(@('open-threads-personal.md', 'Open Threads - Personal.md'), @('decisions-log-personal.md', 'Decisions Log - Personal.md'), @('personal-brief.md', 'Personal Brief.md'))) {
    $dest = Join-Path $VaultAbs ('Meta\Claude Context\' + $pair[1])
    if (Test-Path -LiteralPath $dest) { Write-Host "kept existing $dest" }
    else { Copy-Item (Join-Path $RepoDir ('templates\claude-context\' + $pair[0])) -Destination $dest; Write-Host "created $dest" }
}

# --- 5. Sync folder, prompt ------------------------------------------------
Write-Host ''
Write-Host '== 5/6: personal sync folder =='
Copy-Item (Join-Path $RepoDir 'integrations\personal-sync\run.ps1'), (Join-Path $RepoDir 'integrations\personal-sync\permissions.json') $SyncDir -Force
$PromptPath = Join-Path $SyncDir 'prompt.md'
if (-not (Test-Path $PromptPath)) {
    if (-not $Name)  { $Name  = Ask 'Your name (for the sync prompt)' }
    if (-not $Email) { $Email = Ask 'Personal Gmail address' }
    if (-not $Name)  { $Name  = 'the user' }
    if (-not $Email) { $Email = 'the personal account' }
    $text = [IO.File]::ReadAllText((Join-Path $RepoDir 'integrations\personal-sync\prompt.md')).Replace('<NAME>', $Name).Replace('<PERSONAL_EMAIL>', $Email)
    [IO.File]::WriteAllText($PromptPath, $text, $Utf8)
    Write-Host "wrote $PromptPath"
} else { Write-Host "kept existing $PromptPath" }

# --- 6. Register servers, permissions, schedule -----------------------------
Write-Host ''
Write-Host '== 6/6: personal Claude Code instance + nightly schedule =='
if (-not $ApiKey) {
    $dataJson = Join-Path $VaultAbs '.obsidian\plugins\obsidian-local-rest-api\data.json'
    if (Test-Path $dataJson) {
        $d = Get-Content -Raw $dataJson | ConvertFrom-Json
        foreach ($k in 'apiKey', 'api_key', 'apiToken') { if ($d.$k) { $ApiKey = $d.$k; break } }
    }
}
if (-not $ApiKey) {
    Write-Warning 'no Obsidian API key found; open the vault in Obsidian once and re-run, or pass -ApiKey'
    $Status['Personal sync'] = 'failed - no Obsidian API key'
} else {
    $env:CLAUDE_CONFIG_DIR = $ConfigDir
    foreach ($s in 'obsidian', 'whatsapp', 'telegram-mcp') { Invoke-Native { claude mcp remove -s user $s 2>$null | Out-Null } }
    # npx is a .cmd shim on Windows, so it is launched through cmd /c.
    # '--' is quoted so PowerShell passes it through to claude.
    Invoke-Native { claude mcp add -s user obsidian -e MCP_TRANSPORT_TYPE=stdio -e "OBSIDIAN_API_KEY=$ApiKey" -e OBSIDIAN_BASE_URL=https://127.0.0.1:27124 -e OBSIDIAN_VERIFY_SSL=false '--' cmd /c npx -y obsidian-mcp-server@latest 2>&1 | Out-Host }
    if (-not $SkipWhatsApp) { Invoke-Native { claude mcp add -s user whatsapp '--' $Uv --directory (Join-Path $McpDir 'whatsapp-mcp\whatsapp-mcp-server') run main.py 2>&1 | Out-Host } }
    # Server name before the -e flags: -e is variadic.
    if (-not $SkipTelegram) { Invoke-Native { claude mcp add -s user telegram-mcp -e TELEGRAM_SESSION_LOCK=shared -e TELEGRAM_TRANSCRIBE_ENGINE=whisper '--' $Uv --directory (Join-Path $McpDir 'telegram-mcp') run main.py 2>&1 | Out-Host } }

    # run.ps1 passes permissions.json with --settings: it pre-approves the six
    # servers for the headless run and denies every send/reply/delete tool.
    Write-Host "using $SyncDir\permissions.json"

    $task = 'SecondBrain personal sync'
    $at = [datetime]::ParseExact($Time, 'HH:mm', $null)
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$SyncDir\run.ps1`"" -WorkingDirectory $SyncDir
    $trigger = New-ScheduledTaskTrigger -Daily -At $at
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2)
    Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
    $Status['Personal sync'] = "ok (task '$task', daily at $Time)"
    $Manual.Add("Log in the personal instance: `$env:CLAUDE_CONFIG_DIR=`"$ConfigDir`"; claude  then /login with your PERSONAL account.")
    $Manual.Add('In that session, connect Gmail, Google Calendar and Notion (claude.ai connectors) via /mcp, and check every server shows as connected.')
}

Write-Host ''
Write-Host '============================================================'
Write-Host 'Personal sync setup summary'
Write-Host '============================================================'
foreach ($k in $Status.Keys) { Write-Host ('{0,-22}{1}' -f "${k}:", $Status[$k]) }
Write-Host ''
Write-Host 'Left for you (nothing can script these):'
$i = 1
foreach ($m in $Manual) { Write-Host "  $i. $m"; $i++ }
Write-Host "  $i. Run it once by hand to check: powershell -ExecutionPolicy Bypass -File `"$SyncDir\run.ps1`""
Write-Host "     Logs: $LogDir"
Write-Host '============================================================'
