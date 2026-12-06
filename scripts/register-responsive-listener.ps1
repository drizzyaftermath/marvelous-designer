$ErrorActionPreference = "Stop"
$pluginPath = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "../server/md_start_responsive_listener.py")).Path.Replace("\", "/")
$settingsPath = Join-Path $env:PUBLIC "Documents/MarvelousDesigner/Plugins/pluginSettings.json"
$settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
if ($settings.plugins | Where-Object { $_.m_SourcePath -eq $pluginPath }) {
    Write-Host "The responsive listener is already registered."
    return
}

$settings.plugins += [pscustomobject]@{
    m_AddingPositionIndex = $settings.plugins.Count + 1
    m_BaseMenuTreeByObjectName = "Plugins / Plug-in"
    m_PlugInFileName = $pluginPath
    m_PlugInIconFileName = ""
    m_PlugInTitle = "md_start_responsive_listener"
    m_SourcePath = $pluginPath
    m_SourceType = "script"
}

$backup = "$settingsPath.backup-$(Get-Date -Format yyyyMMdd-HHmmssfff)"
Copy-Item -LiteralPath $settingsPath -Destination $backup
$json = $settings | ConvertTo-Json -Depth 20
[System.IO.File]::WriteAllText($settingsPath, $json, [System.Text.UTF8Encoding]::new($false))
Write-Host "Registered md_start_responsive_listener. Backup saved to $backup"
