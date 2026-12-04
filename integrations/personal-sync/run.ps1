# Personal daily sync on Windows, run headless by Task Scheduler
# (see scripts/setup-personal-sync.ps1). Output is appended to the log.
$ErrorActionPreference = 'Continue'
$env:CLAUDE_CONFIG_DIR = Join-Path $env:USERPROFILE '.claude-personal'
$env:Path = @(
    (Join-Path $env:USERPROFILE '.local\bin'),
    [Environment]::GetEnvironmentVariable('Path', 'User'),
    [Environment]::GetEnvironmentVariable('Path', 'Machine')
) -join ';'

$logDir = Join-Path $env:LOCALAPPDATA 'SecondBrain\logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'personal-sync.log'

Set-Location $PSScriptRoot
"=== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" | Add-Content -Encoding utf8 $log
$prompt = Get-Content -Raw -Encoding utf8 (Join-Path $PSScriptRoot 'prompt.md')
# permissions.json blocks every send/reply/delete tool for this run only.
& claude -p $prompt --settings (Join-Path $PSScriptRoot 'permissions.json') --output-format text *>&1 | Add-Content -Encoding utf8 $log
"=== exit $LASTEXITCODE" | Add-Content -Encoding utf8 $log
