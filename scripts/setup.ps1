<#
.SYNOPSIS
  One-shot setup: connects Marvelous Designer to Claude Desktop using
  ysk424/marvelous-designer-mcp (used as-is, not modified).

.DESCRIPTION
  1. Checks that git and uv are installed.
  2. Clones (or updates) the MCP server into -ServerDir.
  3. Installs its Python dependencies (uv sync).
  4. Registers the listener as a Marvelous Designer plug-in.
  5. Adds a "marvelous-designer" entry to Claude Desktop's config
     (a timestamped backup of the old config is saved next to it).

  By default Claude Desktop runs the original server as-is. Pass -Extended to
  run this repo's own server (server/) instead: it has every original tool
  plus our additions. Run again without -Extended to switch back.

  Pass -Codex to also register the same server with OpenAI Codex
  (~/.codex/config.toml, shared by the Codex CLI, IDE extension and app).
  Works together with -Extended.

  Safe to run again: each step skips or updates what is already there.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Extended
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Extended -Codex
#>
param(
    [string]$ServerDir = (Join-Path $env:USERPROFILE "marvelous-designer-mcp"),
    [string]$ServerRepo = "https://github.com/ysk424/marvelous-designer-mcp.git",
    [switch]$SkipUpdate,
    [switch]$Extended,
    [switch]$Codex,
    # pywin32 (pulled in by the mcp package on Windows) has no wheels for
    # very new Pythons yet, so pin a known-good version. uv downloads it if needed.
    [string]$PythonVersion = "3.13"
)

$ErrorActionPreference = "Stop"

function Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }
function Fail($msg) { Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }

# --- 1. Prerequisites --------------------------------------------------------
Step "Checking prerequisites"
$git = Get-Command git -ErrorAction SilentlyContinue
if (-not $git) { Fail "git is not installed. Get it from https://git-scm.com/download/win and rerun." }

$uv = Get-Command uv -ErrorAction SilentlyContinue
if (-not $uv) {
    Write-Host "uv is not installed. Install it with:" -ForegroundColor Yellow
    Write-Host '  powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"'
    Fail "Then open a NEW PowerShell window and rerun this script."
}
$uvPath = $uv.Source
Write-Host "git: $($git.Source)"
Write-Host "uv : $uvPath"

# --- 2. Get the MCP server ---------------------------------------------------
Step "Getting the MCP server in $ServerDir"
if (Test-Path (Join-Path $ServerDir ".git")) {
    if ($SkipUpdate) {
        Write-Host "Already cloned; skipping update (-SkipUpdate)."
    } else {
        git -C $ServerDir pull --ff-only
        if ($LASTEXITCODE -ne 0) { Write-Host "Could not update (local changes?). Continuing with the current copy." -ForegroundColor Yellow }
    }
} elseif (Test-Path $ServerDir) {
    Fail "$ServerDir exists but is not a git clone. Move it aside or pass -ServerDir <other folder>."
} else {
    git clone $ServerRepo $ServerDir
    if ($LASTEXITCODE -ne 0) { Fail "git clone failed." }
}

# --- 3. Python dependencies --------------------------------------------------
Step "Installing Python dependencies (uv sync)"
Push-Location $ServerDir
try {
    & $uvPath sync --python $PythonVersion
    if ($LASTEXITCODE -ne 0) { Fail "uv sync failed." }

    # --- 4. Register the MD plug-in ------------------------------------------
    Step "Registering the listener as a Marvelous Designer plug-in"
    & $uvPath run --python $PythonVersion python scripts/install_md_plugin.py
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Plug-in registration failed. Launch Marvelous Designer once, close it, and rerun." -ForegroundColor Yellow
    }
} finally {
    Pop-Location
}

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ExtendedDir = Join-Path $RepoRoot "server"
if ($Extended) {
    Step "Installing this repo's extended server (server/)"
    Push-Location $ExtendedDir
    try {
        & $uvPath sync --python $PythonVersion
        if ($LASTEXITCODE -ne 0) { Fail "uv sync failed in $ExtendedDir." }
    } finally {
        Pop-Location
    }
}

# --- 5. Claude Desktop config ------------------------------------------------
Step "Adding Marvelous Designer to Claude Desktop"
# Claude Desktop can rewrite this file while it runs (it keeps its own settings
# there), which would undo our change. So ask for it to be closed first.
$claudeProcs = @(Get-Process -Name "claude" -ErrorAction SilentlyContinue)
if ($claudeProcs.Count -gt 0) {
    Write-Host "Claude Desktop is running. It can overwrite the config when it closes." -ForegroundColor Yellow
    Write-Host "Quit it fully (system tray icon > Quit), then press Enter to continue." -ForegroundColor Yellow
    [void](Read-Host)
}

# The standard installer uses %APPDATA%\Claude; the Microsoft Store / MSIX build
# may keep its files under its package folder instead. Write to both, so it
# doesn't matter which one this install reads.
$configDirs = @(Join-Path $env:APPDATA "Claude")
$pkgRoot = Join-Path $env:LOCALAPPDATA "Packages"
if (Test-Path $pkgRoot) {
    Get-ChildItem $pkgRoot -Directory -Filter "Claude_*" -ErrorAction SilentlyContinue | ForEach-Object {
        $configDirs += (Join-Path $_.FullName "LocalCache\Roaming\Claude")
    }
}
foreach ($d in $configDirs) { New-Item -ItemType Directory -Force $d | Out-Null }

if ($Extended) {
    $entry = [pscustomobject]@{
        command = $uvPath
        args    = @("run", "--python", $PythonVersion, "--directory", $ExtendedDir, "python", "-m", "md_studio")
    }
    Write-Host "Claude Desktop will use: your extended server ($ExtendedDir)"
} else {
    $entry = [pscustomobject]@{
        command = $uvPath
        args    = @("run", "--python", $PythonVersion, "--directory", $ServerDir, "python", "-m", "marvelous_designer_mcp")
    }
    Write-Host "Claude Desktop will use: the original server ($ServerDir)"
}

foreach ($dir in $configDirs) {
    $configPath = Join-Path $dir "claude_desktop_config.json"
    if (Test-Path $configPath) {
        $raw = Get-Content $configPath -Raw -Encoding UTF8
        $backup = "$configPath.bak-$(Get-Date -Format yyyyMMdd-HHmmss)"
        Copy-Item $configPath $backup
        Write-Host "Backed up existing config to $backup"
        try { $config = if ($raw.Trim()) { $raw | ConvertFrom-Json } else { [pscustomobject]@{} } }
        catch { Fail "$configPath is not valid JSON. Fix it (or restore a backup) and rerun." }
    } else {
        $config = [pscustomobject]@{}
    }
    if (-not $config.PSObject.Properties["mcpServers"]) {
        $config | Add-Member -NotePropertyName mcpServers -NotePropertyValue ([pscustomobject]@{})
    }
    $config.mcpServers | Add-Member -NotePropertyName "marvelous-designer" -NotePropertyValue $entry -Force
    $json = $config | ConvertTo-Json -Depth 20
    # Write UTF-8 without BOM so Claude Desktop can parse it.
    [System.IO.File]::WriteAllText($configPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    $check = (Get-Content $configPath -Raw -Encoding UTF8 | ConvertFrom-Json).mcpServers."marvelous-designer"
    if (-not $check) { Fail "Wrote $configPath but could not read the entry back." }
    Write-Host "Updated $configPath"
}

# --- 6. Codex (optional) ----------------------------------------------------
if ($Codex) {
    Step "Adding Marvelous Designer to Codex"
    $codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE ".codex" }
    New-Item -ItemType Directory -Force $codexHome | Out-Null
    $codexConfig = Join-Path $codexHome "config.toml"

    $lines = @()
    if (Test-Path $codexConfig) {
        $backup = "$codexConfig.bak-$(Get-Date -Format yyyyMMdd-HHmmss)"
        Copy-Item $codexConfig $backup
        Write-Host "Backed up existing Codex config to $backup"
        $lines = @(Get-Content $codexConfig -Encoding UTF8)
    }

    # Drop any previous [mcp_servers.marvelous-designer] table (and its sub-tables)
    # so rerunning replaces it instead of duplicating it.
    $ours = '^\s*\[\s*mcp_servers\.("?)marvelous-designer\1(\.[^\]]*)?\s*\]\s*$'
    $kept = New-Object System.Collections.Generic.List[string]
    $skipping = $false
    foreach ($line in $lines) {
        if ($line -match $ours) { $skipping = $true; continue }
        if ($skipping -and $line -match '^\s*\[') { $skipping = $false }
        if (-not $skipping) { $kept.Add($line) }
    }
    while ($kept.Count -gt 0 -and $kept[$kept.Count - 1].Trim() -eq "") { $kept.RemoveAt($kept.Count - 1) }

    # TOML literal strings ('...') need no escaping for Windows backslashes.
    $tomlArgs = ($entry.args | ForEach-Object { "'$_'" }) -join ", "
    $block = @(
        "",
        "[mcp_servers.marvelous-designer]",
        "command = '$($entry.command)'",
        "args = [$tomlArgs]",
        "startup_timeout_sec = 60   # first start may install packages",
        "tool_timeout_sec = 300     # MD exports/simulations can be slow"
    )
    $out = (@($kept) + $block) -join "`r`n"
    [System.IO.File]::WriteAllText($codexConfig, $out.TrimStart() + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Updated $codexConfig"
}

# --- Done --------------------------------------------------------------------
Write-Host "`nSetup complete. Next:" -ForegroundColor Green
Write-Host "  1. Open Claude Desktop (if it was open, fully quit it from the system tray first)."
Write-Host "     Check Settings > Developer: 'marvelous-designer' should be listed as running."
Write-Host "     If it isn't, run .\scripts\doctor.ps1 and share its output."
if ($Codex) { Write-Host "     For Codex: start a new Codex session (run 'codex mcp list' to check it's there)." }
Write-Host "  2. Open Marvelous Designer and click  Plugins > Plug-in > md_start_listener."
Write-Host "     MD's window will freeze. That is normal: it means it is waiting for Claude."
Write-Host "  3. In Claude, ask: 'ping Marvelous Designer' to check the connection."
Write-Host "  4. When you are done, ask Claude to 'shut down the listener' to unfreeze MD."
