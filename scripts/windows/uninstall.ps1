$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'registry.ps1')

Unregister-NeovimRio

$InstallDir = Join-Path $env:LOCALAPPDATA $AppName
foreach ($Name in @('nvim-rio.exe', 'client.lua', 'launcher.conf')) {
    $Path = Join-Path $InstallDir $Name
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
}
if ([IO.Directory]::Exists($InstallDir) -and -not (Get-ChildItem -LiteralPath $InstallDir -Force | Select-Object -First 1)) {
    [IO.Directory]::Delete($InstallDir)
}

Write-Host 'Neovim (Rio Terminal) integration uninstalled.'
