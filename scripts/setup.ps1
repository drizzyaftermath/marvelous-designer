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

  Safe to run again: each step skips or updates what is already there.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Extended
#>
param(
    [string]$ServerDir = (Join-Path $env:USERPROFILE "marvelous-designer-mcp"),
    [string]$ServerRepo = "https://github.com/ysk424/marvelous-designer-mcp.git",
    [switch]$SkipUpdate,
    [switch]$Extended,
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
# Standard installer uses %APPDATA%\Claude; the Microsoft Store / MSIX build
# keeps it under its package folder. Use whichever exists.
$candidates = @(Join-Path $env:APPDATA "Claude")
$pkgRoot = Join-Path $env:LOCALAPPDATA "Packages"
if (Test-Path $pkgRoot) {
    Get-ChildItem $pkgRoot -Directory -Filter "Claude_*" -ErrorAction SilentlyContinue | ForEach-Object {
        $candidates += (Join-Path $_.FullName "LocalCache\Roaming\Claude")
    }
}
$configDirs = @($candidates | Where-Object { Test-Path $_ })
if ($configDirs.Count -eq 0) { $configDirs = @($candidates[0]); New-Item -ItemType Directory -Force $configDirs[0] | Out-Null }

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
    Write-Host "Updated $configPath"
}

# --- Done --------------------------------------------------------------------
Write-Host "`nSetup complete. Next:" -ForegroundColor Green
Write-Host "  1. Fully quit Claude Desktop (system tray > Quit) and reopen it."
Write-Host "  2. Open Marvelous Designer and click  Plugins > Plug-in > md_start_listener."
Write-Host "     MD's window will freeze. That is normal: it means it is waiting for Claude."
Write-Host "  3. In Claude, ask: 'ping Marvelous Designer' to check the connection."
Write-Host "  4. When you are done, ask Claude to 'shut down the listener' to unfreeze MD."
