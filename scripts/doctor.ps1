<#
.SYNOPSIS
  Checks why the Marvelous Designer tools might not show up in Claude Desktop
  or Codex. Changes nothing; just prints what it finds. Paste the output to Claude.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\doctor.ps1
#>
param(
    [string]$ServerDir = (Join-Path $env:USERPROFILE "marvelous-designer-mcp")
)

function Ok($m)   { Write-Host "  [ok]   $m" -ForegroundColor Green }
function Bad($m)  { Write-Host "  [fail] $m" -ForegroundColor Red }
function Info($m) { Write-Host "  [info] $m" }

Write-Host "`n== Tools"
$uv = Get-Command uv -ErrorAction SilentlyContinue
if ($uv) { Ok "uv: $($uv.Source)" } else { Bad "uv not found on PATH" }
if (Test-Path (Join-Path $ServerDir "pyproject.toml")) { Ok "original server: $ServerDir" } else { Bad "original server not found at $ServerDir" }

Write-Host "`n== Claude Desktop"
$procs = @(Get-Process -Name "claude" -ErrorAction SilentlyContinue)
if ($procs.Count) {
    Info "running ($($procs.Count) processes), started $(($procs | Sort-Object StartTime | Select-Object -First 1).StartTime)"
    $exe = ($procs | Where-Object { $_.Path } | Select-Object -First 1).Path
    if ($exe) { Info "app path: $exe" }
} else { Info "not running" }

$dirs = @(Join-Path $env:APPDATA "Claude")
Get-ChildItem (Join-Path $env:LOCALAPPDATA "Packages") -Directory -Filter "Claude_*" -ErrorAction SilentlyContinue |
    ForEach-Object { $dirs += (Join-Path $_.FullName "LocalCache\Roaming\Claude") }

foreach ($d in $dirs) {
    $cfg = Join-Path $d "claude_desktop_config.json"
    Write-Host "`n  $cfg"
    if (-not (Test-Path $cfg)) { Info "does not exist"; continue }
    $item = Get-Item $cfg
    Info "last modified $($item.LastWriteTime)"
    try {
        $json = Get-Content $cfg -Raw -Encoding UTF8 | ConvertFrom-Json
        Ok "valid JSON"
    } catch { Bad "NOT valid JSON: $($_.Exception.Message)"; continue }
    $names = @()
    if ($json.mcpServers) { $names = @($json.mcpServers.PSObject.Properties.Name) }
    Info "mcpServers: $(if ($names) { $names -join ', ' } else { '(none)' })"
    $e = if ($json.mcpServers) { $json.mcpServers."marvelous-designer" } else { $null }
    if (-not $e) { Bad "no 'marvelous-designer' entry"; continue }
    Ok "marvelous-designer entry present"
    Info "command: $($e.command)"
    Info "args: $($e.args -join ' ')"
    if (Test-Path $e.command) { Ok "command exists" } else { Bad "command path does not exist" }

    $logs = Join-Path $d "logs"
    foreach ($log in @("mcp-server-marvelous-designer.log", "mcp.log")) {
        $lp = Join-Path $logs $log
        if (Test-Path $lp) {
            Write-Host "`n  last lines of $lp"
            Get-Content $lp -Tail 15 | ForEach-Object { Write-Host "    $_" }
        }
    }
}

Write-Host "`n== Can the server start?"
if ($uv -and (Test-Path $ServerDir)) {
    $out = & $uv.Source run --python 3.13 --directory $ServerDir python -c "import marvelous_designer_mcp.server as s; print('server imports OK')" 2>&1
    if ($LASTEXITCODE -eq 0) { Ok ($out | Select-Object -Last 1) } else { Bad "server failed to import:"; $out | Select-Object -Last 15 | ForEach-Object { Write-Host "    $_" } }
}

Write-Host "`n== Marvelous Designer listener (127.0.0.1:7421)"
$client = New-Object System.Net.Sockets.TcpClient
try {
    $iar = $client.BeginConnect("127.0.0.1", 7421, $null, $null)
    if ($iar.AsyncWaitHandle.WaitOne(1500) -and $client.Connected) { Ok "listener is running" }
    else { Info "not running (click Plugins > Plug-in > md_start_listener in MD when you want to use it)" }
} catch { Info "not running" } finally { $client.Close() }

Write-Host "`n== Codex"
$codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE ".codex" }
$codexCfg = Join-Path $codexHome "config.toml"
if (Test-Path $codexCfg) {
    if (Select-String -Path $codexCfg -Pattern '^\s*\[mcp_servers\.("?)marvelous-designer' -Quiet) { Ok "entry present in $codexCfg" }
    else { Info "no marvelous-designer entry in $codexCfg (run setup.ps1 -Codex)" }
} else { Info "$codexCfg does not exist" }
Write-Host ""
