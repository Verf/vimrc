param(
    [string[]]$Extensions = @(
        '.txt', '.md', '.log', '.json', '.jsonc', '.yaml', '.yml', '.toml', '.ini', '.conf', '.cfg',
        '.xml', '.csv', '.sql', '.lua', '.py', '.js', '.ts', '.html', '.css', '.sh', '.ps1', '.bat',
        '.cmd', '.rs', '.go', '.java', '.c', '.cpp', '.h'
    ),
    [string]$NvimPath,
    [string]$RioPath,
    [string]$PortablePath
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'registry.ps1')

function Resolve-Application {
    param([string]$Path, [string]$Name)

    if ($Path) {
        $Executable = (Get-Item -LiteralPath $Path).FullName
    }
    else {
        $Executable = (Get-Command $Name -CommandType Application | Select-Object -First 1).Source
    }
    # Scoop 的 shim 是额外的进程；使用它指向的 current 路径，升级后仍然有效。
    $Shim = [IO.Path]::ChangeExtension($Executable, '.shim')
    if ([IO.File]::Exists($Shim)) {
        $Target = Get-Content -LiteralPath $Shim | Select-String '^path\s*=\s*"([^"]+)"\s*$' | Select-Object -First 1
        if ($Target) { $Executable = $Target.Matches[0].Groups[1].Value }
    }
    if (-not [IO.File]::Exists($Executable) -or $Executable -notlike '*.exe') {
        throw "Executable not found: $Executable"
    }
    return $Executable
}

$Extensions = @($Extensions | ForEach-Object {
    $Extension = $_.Trim().ToLowerInvariant()
    if (-not $Extension.StartsWith('.')) { $Extension = ".$Extension" }
    if ($Extension -notmatch '^\.[a-z0-9_+-]+$') { throw "Invalid extension: $_" }
    $Extension
} | Sort-Object -Unique)

$Nvim = Resolve-Application $NvimPath 'nvim.exe'
$Rio = Resolve-Application $RioPath 'rio.exe'
$RioHelp = & $Rio --help | Out-String
if ($RioHelp -notmatch '--title\s' -or $RioHelp -notmatch '--working-dir\s') {
    throw 'This launcher requires a Rio version with --title and --working-dir (tested with 0.5.32).'
}

$Compiler = Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
if (-not [IO.File]::Exists($Compiler)) {
    $Compiler = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
}
if (-not [IO.File]::Exists($Compiler)) { throw '.NET Framework C# compiler (csc.exe) not found.' }

$InstallDir = if ($PortablePath) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PortablePath) }
    else { Join-Path $env:LOCALAPPDATA $AppName }
$Launcher = Join-Path $InstallDir 'nvim-rio.exe'
$Settings = Join-Path $InstallDir 'launcher.conf'
$Id = [guid]::NewGuid().ToString('N')
if ([IO.File]::Exists($Settings)) {
    $OldSettings = [IO.File]::ReadAllLines($Settings)
    $OldId = [guid]::Empty
    if ($OldSettings.Length -gt 0 -and [guid]::TryParseExact($OldSettings[0], 'N', [ref]$OldId)) {
        $Id = $OldId.ToString('N')
    }
}

$Stage = Join-Path $InstallDir ('.stage-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($Stage)
try {
    $StagedLauncher = Join-Path $Stage 'nvim-rio.exe'
    & $Compiler /nologo /target:winexe /optimize+ /platform:anycpu "/out:$StagedLauncher" (Join-Path $PSScriptRoot 'Launcher.cs')
    if ($LASTEXITCODE -ne 0) { throw "Launcher compilation failed (exit $LASTEXITCODE)." }
    [IO.File]::WriteAllLines((Join-Path $Stage 'launcher.conf'), [string[]]@($Id, $Nvim, $Rio))
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'client.lua') -Destination $Stage

    foreach ($Name in @('nvim-rio.exe', 'client.lua', 'launcher.conf')) {
        $Current = Join-Path $InstallDir $Name
        $New = Join-Path $Stage $Name
        if ([IO.File]::Exists($Current)) { [IO.File]::Replace($New, $Current, [NullString]::Value) }
        else { [IO.File]::Move($New, $Current) }
    }
}
finally {
    Remove-Item -LiteralPath $Stage -Recurse -Force
}

if (-not $PortablePath) {
    Register-NeovimRio $Launcher $Nvim $Extensions
    Write-Host 'Right click: Show more options > Open with Neovim (Rio).'
    Write-Host 'To change double-click behavior, choose Neovim (Rio Terminal) in Windows Default apps.'
}
Write-Host "Launcher: $Launcher"
