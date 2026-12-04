<#
.SYNOPSIS
  Windows version of setup-all.sh: creates the vault, stages the Local REST
  API plugin, and wires up Claude Desktop and/or Claude Code. Optionally sets
  up the nightly personal sync too.

.DESCRIPTION
  A step that fails or needs your input (Obsidian has to run once to generate
  the API key) doesn't abort the run; each step is reported at the end.
  Existing files are never overwritten; MCP configs are backed up and only the
  obsidian entries are changed.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup-all.ps1 "$env:USERPROFILE\ObsidianVaults\SecondBrain"
  Options: -Desktop / -Code (only one client; default both), -SkipPlugin, -ApiKey KEY, -PersonalSync
#>
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$VaultPath,
    [switch]$Desktop,
    [switch]$Code,
    [switch]$SkipPlugin,
    [string]$ApiKey = '',
    [switch]$PersonalSync
)

$ErrorActionPreference = 'Continue'
if (-not $Desktop -and -not $Code) { $Desktop = $true; $Code = $true }
$RepoDir = Split-Path -Parent $PSScriptRoot
$Templates = Join-Path $RepoDir 'templates'
$ContextDirName = 'Meta\Claude Context'
$Utf8 = New-Object System.Text.UTF8Encoding $false
$Status = [ordered]@{ 'Vault structure' = 'skipped'; 'Local REST API plugin' = 'skipped'; 'Claude Desktop config' = 'skipped'; 'Claude Code config' = 'skipped'; 'Personal sync' = 'not requested (-PersonalSync)' }

function Copy-IfMissing([string]$src, [string]$dest) {
    if (Test-Path -LiteralPath $dest) { Write-Host "skip (exists) $dest" }
    else { Copy-Item -LiteralPath $src -Destination $dest; Write-Host "copied $dest" }
}
function Write-Json($obj, [string]$path) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
    [IO.File]::WriteAllText($path, ($obj | ConvertTo-Json -Depth 20) + "`n", $Utf8)
}
# Merge MCP server entries into a {"mcpServers": {...}} file, touching only those keys.
function Merge-McpConfig([string]$path, [hashtable]$entries) {
    $cfg = New-Object psobject
    if (Test-Path $path) {
        $backup = "$path.bak-$(Get-Date -Format yyyyMMddHHmmss)"
        Copy-Item $path $backup; Write-Host "backed up existing config to $backup"
        try { $cfg = Get-Content -Raw $path | ConvertFrom-Json }
        catch { throw "$path exists but isn't valid JSON; leaving it untouched. Fix or remove it and re-run." }
        if (-not $cfg) { $cfg = New-Object psobject }
    }
    if (-not $cfg.PSObject.Properties['mcpServers']) { $cfg | Add-Member -NotePropertyName mcpServers -NotePropertyValue (New-Object psobject) }
    foreach ($k in $entries.Keys) {
        if ($cfg.mcpServers.PSObject.Properties[$k]) { $cfg.mcpServers.$k = $entries[$k]; Write-Host "updated mcpServers.$k" }
        else { $cfg.mcpServers | Add-Member -NotePropertyName $k -NotePropertyValue $entries[$k]; Write-Host "added mcpServers.$k" }
    }
    Write-Json $cfg $path
}
function Find-ApiKey([string]$vault) {
    $dataJson = Join-Path $vault '.obsidian\plugins\obsidian-local-rest-api\data.json'
    if (Test-Path $dataJson) {
        try { $d = Get-Content -Raw $dataJson | ConvertFrom-Json } catch { return '' }
        foreach ($k in 'apiKey', 'api_key', 'apiToken') { if ($d.$k) { Write-Host "found an API key in $dataJson"; return [string]$d.$k } }
    }
    return ''
}
function Get-ObsidianEntry([string]$key) {
    # npx is a .cmd shim on Windows, so MCP clients launch it through cmd /c.
    [ordered]@{
        command = 'cmd'
        args    = @('/c', 'npx', '-y', 'obsidian-mcp-server@latest')
        env     = [ordered]@{ MCP_TRANSPORT_TYPE = 'stdio'; OBSIDIAN_API_KEY = $key; OBSIDIAN_BASE_URL = 'https://127.0.0.1:27124'; OBSIDIAN_VERIFY_SSL = 'false' }
    }
}

# --- 1. Vault ----------------------------------------------------------------
Write-Host '== 1/4: vault structure =='
try {
    $folders = '00-Inbox', '01-Projects', '02-Areas', '03-Resources', '04-Archive', '05-Meeting-Transcripts', '06-People', $ContextDirName, 'Daily', 'Weekly', 'Templates'
    foreach ($f in $folders) { New-Item -ItemType Directory -Force -Path (Join-Path $VaultPath $f) -ErrorAction Stop | Out-Null; Write-Host "created $(Join-Path $VaultPath $f)" }
    $VaultAbs = (Resolve-Path $VaultPath).Path
    Get-ChildItem -File -Filter *.md $Templates | ForEach-Object { Copy-IfMissing $_.FullName (Join-Path $VaultAbs "Templates\$($_.Name)") }
    $lt = Join-Path $Templates 'leadership'
    if (Test-Path $lt) {
        New-Item -ItemType Directory -Force -Path (Join-Path $VaultAbs 'Templates\leadership') | Out-Null
        Get-ChildItem -File -Filter *.md $lt | ForEach-Object { Copy-IfMissing $_.FullName (Join-Path $VaultAbs "Templates\leadership\$($_.Name)") }
    }
    $ctx = [ordered]@{ 'about.md' = 'About.md'; 'current-focus.md' = 'Current Focus.md'; 'open-threads.md' = 'Open Threads.md'; 'decisions-log.md' = 'Decisions Log.md' }
    foreach ($k in $ctx.Keys) { Copy-IfMissing (Join-Path $Templates "claude-context\$k") (Join-Path $VaultAbs "$ContextDirName\$($ctx[$k])") }
    $claudeMd = Join-Path $VaultAbs 'CLAUDE.md'
    if (Test-Path $claudeMd) { Write-Host "skip (exists) $claudeMd" }
    else {
        $t = [IO.File]::ReadAllText((Join-Path $Templates 'CLAUDE.md.example')).Replace('{{CONTEXT_DIR}}', 'Meta/Claude Context')
        [IO.File]::WriteAllText($claudeMd, $t, $Utf8); Write-Host "created $claudeMd"
    }
    $Status['Vault structure'] = 'ok'
} catch {
    Write-Error "Vault setup failed: $_. Stopping; nothing else can proceed without it."
    exit 1
}

# --- 2. Plugin ---------------------------------------------------------------
Write-Host ''
Write-Host '== 2/4: Local REST API plugin =='
if ($SkipPlugin) { Write-Host 'skipped (-SkipPlugin)' }
else {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = Invoke-RestMethod 'https://api.github.com/repos/coddingtonbear/obsidian-local-rest-api/releases/latest' -Headers @{ 'User-Agent' = 'SecondBrainClaude-setup' }
        $assets = @{}; foreach ($a in $rel.assets) { $assets[$a.name] = $a.browser_download_url }
        foreach ($req in 'main.js', 'manifest.json') { if (-not $assets[$req]) { throw "release is missing $req" } }
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ("lra-" + [guid]::NewGuid())
        New-Item -ItemType Directory -Path $tmp | Out-Null
        foreach ($n in 'main.js', 'manifest.json', 'styles.css') {
            if ($assets[$n]) { Invoke-WebRequest $assets[$n] -OutFile (Join-Path $tmp $n) -UseBasicParsing; Write-Host "downloaded $n" }
        }
        $id = (Get-Content -Raw (Join-Path $tmp 'manifest.json') | ConvertFrom-Json).id
        $dest = Join-Path $VaultAbs ".obsidian\plugins\$id"
        New-Item -ItemType Directory -Force -Path $dest | Out-Null
        Copy-Item (Join-Path $tmp '*') $dest -Force
        Remove-Item -Recurse -Force $tmp
        Write-Host "staged plugin '$id' into $dest"
        $cp = Join-Path $VaultAbs '.obsidian\community-plugins.json'
        $enabled = @(); if (Test-Path $cp) { $enabled = @(Get-Content -Raw $cp | ConvertFrom-Json) }
        if ($enabled -notcontains $id) { $enabled += $id; [IO.File]::WriteAllText($cp, (ConvertTo-Json -InputObject @($enabled)), $Utf8); Write-Host "enabled '$id' in $cp" }
        else { Write-Host "'$id' already enabled in $cp" }
        $Status['Local REST API plugin'] = 'ok'
    } catch {
        $Status['Local REST API plugin'] = "failed ($_); install it in Obsidian: Settings > Community plugins > Browse > Local REST API"
        Write-Warning $Status['Local REST API plugin']
    }
}

if (-not $ApiKey) { $ApiKey = Find-ApiKey $VaultAbs }
$KeyForConfig = if ($ApiKey) { $ApiKey } else { Write-Host 'no API key given or found; writing a placeholder, edit it in later'; 'paste-your-local-rest-api-key-here' }

# --- 3. Claude Desktop -------------------------------------------------------
if ($Desktop) {
    Write-Host ''
    Write-Host '== 3/4: Claude Desktop config =='
    try {
        # The Microsoft Store build keeps its config inside the package folder.
        $store = Get-ChildItem -Directory (Join-Path $env:LOCALAPPDATA 'Packages') -Filter 'Claude_*' -ErrorAction SilentlyContinue | Select-Object -First 1
        $desktopCfg = if ($store) { Join-Path $store.FullName 'LocalCache\Roaming\Claude\claude_desktop_config.json' } else { Join-Path $env:APPDATA 'Claude\claude_desktop_config.json' }
        Write-Host "Claude Desktop config: $desktopCfg"
        Merge-McpConfig $desktopCfg @{
            'obsidian-vault' = [ordered]@{ command = 'cmd'; args = @('/c', 'npx', '-y', '@modelcontextprotocol/server-filesystem', $VaultAbs) }
            'obsidian'       = (Get-ObsidianEntry $KeyForConfig)
        }
        $Status['Claude Desktop config'] = 'ok'
    } catch { $Status['Claude Desktop config'] = "failed - $_"; Write-Warning $Status['Claude Desktop config'] }
}

# --- 4. Claude Code ----------------------------------------------------------
if ($Code) {
    Write-Host ''
    Write-Host '== 4/4: Claude Code config =='
    try {
        Merge-McpConfig (Join-Path $VaultAbs '.mcp.json') @{ 'obsidian' = (Get-ObsidianEntry $KeyForConfig) }
        Write-Host "Claude Code picks this up the next time you run 'claude' inside the vault."
        $Status['Claude Code config'] = 'ok'
    } catch { $Status['Claude Code config'] = "failed - $_"; Write-Warning $Status['Claude Code config'] }
}

# --- Optional: personal sync -------------------------------------------------
if ($PersonalSync) {
    Write-Host ''
    Write-Host '== extra: personal sync =='
    $psArgs = @{ VaultPath = $VaultAbs }; if ($ApiKey) { $psArgs.ApiKey = $ApiKey }
    & (Join-Path $PSScriptRoot 'setup-personal-sync.ps1') @psArgs
    $Status['Personal sync'] = if ($LASTEXITCODE -eq 0 -or $null -eq $LASTEXITCODE) { 'ok - see its own checklist above' } else { 'failed - see output above' }
}

Write-Host ''
Write-Host '============================================================'
Write-Host 'Setup summary'
Write-Host '============================================================'
foreach ($k in $Status.Keys) { Write-Host ('{0,-24}{1}' -f "${k}:", $Status[$k]) }
Write-Host @'

Manual steps nothing can script for you:
  1. Open the vault in Obsidian at least once (turns on community plugins
     if this is the first one, and lets the Local REST API plugin generate
     its API key).
  2. In Obsidian: Settings > Community plugins > Local REST API: confirm
     HTTPS is on. If a placeholder key was written above, copy the real key
     and re-run this script with -ApiKey KEY.
  3. Restart Claude Desktop (quit it from the tray) if you configured it.
============================================================
'@
