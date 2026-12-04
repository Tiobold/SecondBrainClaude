<#
.SYNOPSIS
  Health check for the personal sync on Windows. Read-only: it changes nothing.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\doctor.ps1 [-McpDir DIR] [-Quick]
  Exit code: 0 all OK, 1 warnings only, 2 something failed.
#>
param([string]$McpDir = (Join-Path $env:USERPROFILE 'mcp'), [switch]$Quick)

$ErrorActionPreference = 'Continue'
if (-not $env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR = Join-Path $env:USERPROFILE '.claude-personal' }
$env:Path = @((Join-Path $env:USERPROFILE '.local\bin'), [Environment]::GetEnvironmentVariable('Path', 'User'), [Environment]::GetEnvironmentVariable('Path', 'Machine')) -join ';'
$SyncDir = Join-Path $McpDir 'personal-sync'; $WA = Join-Path $McpDir 'whatsapp-mcp'; $TG = Join-Path $McpDir 'telegram-mcp'
$LogDir = Join-Path $env:LOCALAPPDATA 'SecondBrain\logs'
$script:Warn = 0; $script:Fail = 0
# Run a native command without letting its stderr become a PowerShell error
# (Windows PowerShell 5.1 turns redirected stderr into ErrorRecords, which
# abort the script when ErrorActionPreference is Stop, as in CI). Exit codes
# are kept in $LASTEXITCODE.
function Invoke-Native([scriptblock]$Block) {
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'SilentlyContinue'
    try { & $Block } catch { Write-Verbose $_ } finally { $ErrorActionPreference = $eap }
}
function Ok($m)   { Write-Host '  OK    ' -ForegroundColor Green -NoNewline; Write-Host $m }
function Warn($m) { Write-Host '  WARN  ' -ForegroundColor Yellow -NoNewline; Write-Host $m; $script:Warn++ }
function Fail($m) { Write-Host '  FAIL  ' -ForegroundColor Red -NoNewline; Write-Host $m; $script:Fail++ }
function Section($m) { Write-Host ''; Write-Host $m }

Section 'Claude Code'
if (Get-Command claude -ErrorAction SilentlyContinue) { Ok "claude $(Invoke-Native { claude --version 2>$null } | Select-Object -First 1)" } else { Fail 'claude not on PATH' }
if (Test-Path $env:CLAUDE_CONFIG_DIR) { Ok "personal config: $env:CLAUDE_CONFIG_DIR" } else { Fail "no personal config dir at $env:CLAUDE_CONFIG_DIR" }
if (-not $Quick -and (Get-Command claude -ErrorAction SilentlyContinue)) {
    $list = (Invoke-Native { claude mcp list 2>$null }) -join "`n"
    foreach ($srv in 'obsidian', 'whatsapp', 'telegram-mcp', 'claude.ai Gmail', 'claude.ai Google Calendar', 'claude.ai Notion') {
        $line = ($list -split "`n" | Where-Object { $_.StartsWith("${srv}:") } | Select-Object -First 1)
        if (-not $line) { if ($srv -like 'claude.ai*') { Warn "$srv not connected to the personal account (connect it in /mcp)" } else { Fail "server $srv not registered" } }
        elseif ($line -match 'Connected') { Ok "$srv connected" }
        elseif ($line -match 'uthenticat') { Warn "$srv needs authentication (run /mcp in a personal session)" }
        else { Fail "$srv failed to start" }
    }
}

Section 'Nightly sync'
$task = Get-ScheduledTask -TaskName 'SecondBrain personal sync' -ErrorAction SilentlyContinue
if ($task) {
    if ($task.State -eq 'Disabled') { Fail 'task "SecondBrain personal sync" is disabled' } else { Ok "scheduled (state: $($task.State))" }
} else { Fail 'no "SecondBrain personal sync" scheduled task' }
$log = Join-Path $LogDir 'personal-sync.log'
if (Test-Path $log) {
    $lines = Get-Content $log -Encoding utf8
    $start = $lines | Where-Object { $_ -match '^=== \d{4}-' } | Select-Object -Last 1
    $exit = $lines | Where-Object { $_ -match '^=== exit ' } | Select-Object -Last 1
    if ($start) {
        $when = [datetime]::ParseExact($start.Substring(4), 'yyyy-MM-dd HH:mm:ss', $null)
        $h = [int]((Get-Date) - $when).TotalHours
        if ($h -le 26) { Ok "last run $($start.Substring(4)) (${h}h ago)" } else { Warn "last run $($start.Substring(4)), ${h}h ago (expected daily)" }
        if ($exit -eq '=== exit 0') { Ok 'last run exited 0' } else { Fail "last run: $exit; see $log" }
    } else { Warn "no completed run in $log yet" }
} else { Warn "no log yet ($log)" }
$perm = Join-Path $SyncDir 'permissions.json'
if ((Test-Path $perm) -and (Select-String -Quiet -SimpleMatch 'permissions.json' (Join-Path $SyncDir 'run.ps1'))) {
    $n = ((Get-Content -Raw $perm | ConvertFrom-Json).permissions.deny).Count
    Ok "send/delete tools blocked for the nightly run ($n deny rules)"
} else { Warn 'run.ps1 does not pass permissions.json: the nightly run can use send and delete tools' }
if (Test-Path (Join-Path $SyncDir 'prompt.md')) { Ok "prompt: $SyncDir\prompt.md" } else { Fail "missing $SyncDir\prompt.md" }

Section 'WhatsApp'
if (Test-Path $WA) {
    $bt = Get-ScheduledTask -TaskName 'SecondBrain WhatsApp bridge' -ErrorAction SilentlyContinue
    if ($bt -and $bt.State -eq 'Running') { Ok 'bridge task running' } elseif ($bt) { Fail "bridge task state: $($bt.State) (Start-ScheduledTask 'SecondBrain WhatsApp bridge')" } else { Warn 'no bridge task; the bridge only runs while started by hand' }
    if (Get-NetTCPConnection -LocalPort 8080 -State Listen -ErrorAction SilentlyContinue) { Ok 'bridge API listening on :8080' } else { Fail 'bridge API not reachable on :8080 (sending and media download will fail)' }
    $blog = Join-Path $LogDir 'whatsapp-bridge.log'
    if (Test-Path $blog) {
        $bl = Get-Content $blog -Encoding utf8
        $idx = @{}
        foreach ($k in @{ ok = 'Connected to WhatsApp'; e405 = 'Client outdated \(405\)'; qr = '[Ss]can.*QR|QR code'; out = '[Ll]ogged out' }.GetEnumerator()) {
            $m = $bl | Select-String -Pattern $k.Value | Select-Object -Last 1
            $idx[$k.Key] = if ($m) { $m.LineNumber } else { 0 }
        }
        $state = ($idx.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1)
        if ($state.Value -eq 0) { Warn "can't tell login state from $blog" }
        else {
            switch ($state.Key) {
                'ok' { Ok 'bridge logged in (latest log event: connected)' }
                'e405' { Fail 'bridge says Client outdated (405): update whatsmeow and rebuild' }
                'qr' { Fail "bridge is waiting for a QR scan: run whatsapp-bridge.exe in $WA\whatsapp-bridge and re-link" }
                'out' { Fail 'bridge was logged out: re-link with a QR scan' }
            }
        }
    }
    $db = Join-Path $WA 'whatsapp-bridge\store\messages.db'
    if (Test-Path $db) {
        $py = "import sqlite3,sys,pathlib`nfrom datetime import datetime`nc=sqlite3.connect(pathlib.Path(sys.argv[1]).resolve().as_uri()+'?mode=ro',uri=True)`nt=c.execute('select max(timestamp) from messages').fetchone()[0]`nprint(int(datetime.fromisoformat(str(t)).timestamp()) if t else 0)"
        $newest = 0; [int64]::TryParse((Invoke-Native { & uv run --no-project python -c $py $db 2>$null } | Select-Object -Last 1), [ref]$newest) | Out-Null
        if ($newest -gt 0) {
            $h = [int](([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $newest) / 3600)
            if ($h -le 24) { Ok "newest stored message ${h}h old" } else { Warn "newest stored message is ${h}h old: history may have stopped (bridge down or unlinked)" }
        } else { Warn "couldn't read the newest message time from $db" }
    } else { Fail "no message store at $db (bridge never linked)" }
} else { Warn "WhatsApp not installed at $WA (skipped)" }

Section 'Telegram'
if (Test-Path $TG) {
    $envf = Join-Path $TG '.env'
    if ((Test-Path $envf) -and (Select-String -Quiet -Pattern '^TELEGRAM_(SESSION_STRING|SESSION_NAME)[A-Z_]*=.+' $envf)) { Ok "session configured in $envf" }
    else { Fail "no Telegram session: cd $TG; uv run session_string_generator.py" }
    $cj = Join-Path $env:CLAUDE_CONFIG_DIR '.claude.json'
    if ((Test-Path $cj) -and (Select-String -Quiet -Pattern 'TELEGRAM_TRANSCRIBE_ENGINE.{0,6}whisper' $cj)) { Ok 'voice notes transcribed locally (whisper)' }
    else { Warn 'Telegram transcription not set to local whisper (audio may go to a third party)' }
} else { Warn "Telegram not installed at $TG (skipped)" }

Section 'Local transcription'
$hf = if ($env:HF_HOME) { Join-Path $env:HF_HOME 'hub' } else { Join-Path $env:USERPROFILE '.cache\huggingface\hub' }
$models = Get-ChildItem -Directory $hf -Filter 'models--Systran--faster-whisper-*' -ErrorAction SilentlyContinue
if ($models) { Ok "whisper model cached ($(($models.Name -replace '.*faster-whisper-','') -join ' '))" } else { Warn 'no whisper model cached yet; the first voice note downloads it (~500 MB)' }

Write-Host ''
if ($script:Fail -gt 0) { Write-Host "$($script:Fail) failed, $($script:Warn) warnings"; exit 2 }
elseif ($script:Warn -gt 0) { Write-Host "All essentials OK, $($script:Warn) warnings"; exit 1 }
else { Write-Host 'All OK'; exit 0 }
