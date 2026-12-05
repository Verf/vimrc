param([switch]$Shell)

# 默认仅测试便携安装；-Shell 额外临时测试真实 HKCU 注册和 ShellExecute。

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'registry.ps1')
$Root = Join-Path $env:TEMP ('Neovim Rio test ' + [guid]::NewGuid().ToString('N'))
$Installed = Join-Path $Root 'launcher'
$Documents = Join-Path $Root ('[files] ' + [char]0x4e2d)
$Config = Join-Path $Root 'config'
$EnvironmentNames = @('XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME', 'NVIM_APPNAME', 'VIMINIT', 'EXINIT')
$OldEnvironment = @{}
foreach ($Name in $EnvironmentNames) { $OldEnvironment[$Name] = [Environment]::GetEnvironmentVariable($Name) }
$Processes = @()
$Title = $null
$ShellInstalled = $false
$LocalAppData = $env:LOCALAPPDATA
$OldEncoding = [Console]::OutputEncoding
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

function Read-Server {
    param([string]$Expression)

    $Previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Nvim --headless -u NONE -i NONE --server $Pipe --remote-expr $Expression 2>$null }
    finally { $ErrorActionPreference = $Previous }
    if ($LASTEXITCODE -ne 0) { throw "Server query failed: $Expression" }
}

function Read-RegistryValue {
    param([string]$Path, [string]$Name)
    $Key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Path)
    if ($Key) {
        try { return ,($Key.GetValue($Name)) }
        finally { $Key.Dispose() }
    }
}

function Open-TestFile {
    param([string[]]$Paths)
    $Start = [Diagnostics.ProcessStartInfo]::new()
    $Start.FileName = $Launcher
    $Start.Arguments = ($Paths | ForEach-Object { '"{0}"' -f $_ }) -join ' '
    $Start.UseShellExecute = $false
    return [Diagnostics.Process]::Start($Start)
}

function Wait-Launcher {
    param([Diagnostics.Process]$Process)
    if (-not $Process.WaitForExit(22000) -or $Process.ExitCode -ne 0) {
        throw 'Launcher did not exit successfully. Check for a Rio window or an error dialog.'
    }
}

try {
    [void][IO.Directory]::CreateDirectory($Documents)
    [void][IO.Directory]::CreateDirectory((Join-Path $Config 'nvim-rio-test'))
    foreach ($Name in $EnvironmentNames) { [Environment]::SetEnvironmentVariable($Name, $null) }
    $env:NVIM_APPNAME = 'nvim-rio-test'
    $env:XDG_CONFIG_HOME = $Config
    $env:XDG_DATA_HOME = Join-Path $Root 'data'
    $env:XDG_STATE_HOME = Join-Path $Root 'state'
    $env:XDG_CACHE_HOME = Join-Path $Root 'cache'

    if ($Shell) {
        foreach ($Key in @($Verb, "$Classes\$ProgId", "Software\$AppName")) {
            if (Test-Path -LiteralPath "HKCU:\$Key") { throw 'Uninstall existing integration before running -Shell.' }
        }
        if (Read-RegistryValue $RegisteredApps $AppName) { throw 'Existing registered app; refusing to overwrite it.' }
        $ChoiceKey = 'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.txt\UserChoice'
        $OriginalChoice = Read-RegistryValue $ChoiceKey 'ProgId'
        $ShellInstalled = $true
        $env:LOCALAPPDATA = $Root
        try {
            $Installed = Join-Path $Root $AppName
            $Install = Join-Path $PSScriptRoot 'install.ps1'
            & $Install -Extensions @('.txt', '.md')
            $OriginalId = [IO.File]::ReadAllLines((Join-Path $Installed 'launcher.conf'))[0]
            & $Install -Extensions @('.txt')
            if ((Read-RegistryValue "Software\$AppName\Capabilities\FileAssociations" '.md') -or
                $null -ne (Read-RegistryValue "$Classes\.md\OpenWithProgids" $ProgId) -or
                $null -eq (Read-RegistryValue "$Classes\.txt\OpenWithProgids" $ProgId) -or
                (Read-RegistryValue "Software\$AppName\Capabilities\FileAssociations" '.txt') -ne $ProgId -or
                [IO.File]::ReadAllLines((Join-Path $Installed 'launcher.conf'))[0] -ne $OriginalId) {
                throw 'Reinstall did not reconcile associations or preserve the instance identity.'
            }
        }
        finally { $env:LOCALAPPDATA = $LocalAppData }
    }
    else { & (Join-Path $PSScriptRoot 'install.ps1') -PortablePath $Installed }
    $Launcher = Join-Path $Installed 'nvim-rio.exe'
    $Settings = [IO.File]::ReadAllLines((Join-Path $Installed 'launcher.conf'))
    $Nvim = $Settings[1]
    $Instance = $Settings[0] + '-' + (Get-Process -Id $PID).SessionId
    $Pipe = '\\.\pipe\NeovimRio-' + $Instance
    $Title = 'Neovim (Rio) - ' + $Instance

    $First = Join-Path $Documents '%USERNAME% [cold].txt'
    $Second = Join-Path $Documents '100% # [warm].txt'
    $Third = Join-Path $Documents 'parallel & notes.txt'
    $Fourth = Join-Path $Documents 'cold batch.txt'
    foreach ($Path in @($First, $Second, $Third, $Fourth)) { [IO.File]::WriteAllText($Path, [IO.Path]::GetFileName($Path)) }

    $Cold = Open-TestFile @($First, $Fourth)
    $Processes += $Cold
    Wait-Launcher $Cold
    $Editor = Read-Server 'getpid()'
    $Cwd = (Read-Server 'getcwd()').Replace('/', '\')
    $Line = Read-Server 'getline(1)'
    if ($Cwd -ne $Documents -or $Line -ne [IO.Path]::GetFileName($First)) {
        $Actual = Read-Server 'bufname()'
        throw "Unexpected cold launch: cwd=<$Cwd>, file=<$Actual>, line=<$Line>; expected $First"
    }
    $Window = @(Get-Process -Name rio | Where-Object MainWindowTitle -eq $Title)
    if ($Window.Count -ne 1) { throw 'Expected exactly one dedicated Rio window.' }

    $Client = Join-Path $Installed 'client.lua'
    & $Nvim --headless -u NONE -i NONE -l $Client $Pipe 'unrecognized-instance' $Second
    if ($LASTEXITCODE -ne 12 -or (Read-Server "tabpagenr('$')") -ne '1' -or (Read-Server 'getline(1)') -ne $Line) {
        throw 'RPC client did not reject the mismatched instance before opening the file.'
    }
    & $Nvim --headless -u NONE -i NONE -l $Client ($Pipe + '-absent') $Instance $Second
    if ($LASTEXITCODE -ne 10) { throw 'RPC client did not fail closed when the server was absent.' }

    $OriginalBuffer = Read-Server 'bufnr()'
    $EditedLine = 'unsaved test edits'
    $null = Read-Server "execute('set nohidden') . setline(1, '$EditedLine')"
    $Warm = Open-TestFile $Second
    $Parallel = Open-TestFile $Third
    $Processes += $Warm, $Parallel
    Wait-Launcher $Warm
    Wait-Launcher $Parallel
    if ((Read-Server 'getpid()') -ne $Editor) { throw 'The original Neovim process was not reused.' }
    $Names = ConvertFrom-Json (Read-Server "json_encode(map(getbufinfo({'buflisted':1}), {_, b -> fnamemodify(b.name, ':t')}))")
    foreach ($Path in @($First, $Second, $Third, $Fourth)) {
        if ([IO.Path]::GetFileName($Path) -cnotin $Names) { throw "File not open: $Path" }
    }
    if (@(Get-Process -Name rio | Where-Object MainWindowTitle -eq $Title).Id -ne $Window.Id) {
        throw 'The same Rio process was not reused.'
    }

    if ($Shell) {
        if (-not ('NeovimRioTest.Window' -as [type])) {
            Add-Type -Namespace NeovimRioTest -Name Window -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool ShowWindowAsync(System.IntPtr hwnd, int command);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool IsIconic(System.IntPtr hwnd);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern System.IntPtr GetForegroundWindow();
'@
        }
        $Handle = $Window[0].MainWindowHandle
        [void][NeovimRioTest.Window]::ShowWindowAsync($Handle, 6)
        for ($Attempt = 0; $Attempt -lt 20 -and -not [NeovimRioTest.Window]::IsIconic($Handle); $Attempt++) {
            Start-Sleep -Milliseconds 50
        }
        if (-not [NeovimRioTest.Window]::IsIconic($Handle)) { throw 'Could not minimize the test Rio window.' }

        # 走和 Explorer 自定义右键命令相同的 Shell verb，而不是直接执行启动器。
        $Start = [Diagnostics.ProcessStartInfo]::new()
        $Start.FileName = $First
        $Start.Verb = $AppName
        $Start.UseShellExecute = $true
        $Again = [Diagnostics.Process]::Start($Start)
    }
    else { $Again = Open-TestFile $First }
    if ($Again) {
        $Processes += $Again
        Wait-Launcher $Again
    }
    if ((Read-Server "tabpagenr('$') * winnr('$')") -ne '1' -or
        (Read-Server 'bufnr()') -ne $OriginalBuffer -or (Read-Server 'getline(1)') -ne $EditedLine -or
        (Read-Server '&modified') -ne '1') {
        throw 'Expected one window and tab, with the original buffer and its unsaved edits.'
    }
    Write-Host 'PASS: real Rio window, cold/warm/parallel open, literal paths, buffer reuse and unsaved edits.'
    if ($Shell) {
        for ($Attempt = 0; $Attempt -lt 20 -and [NeovimRioTest.Window]::IsIconic($Handle); $Attempt++) {
            Start-Sleep -Milliseconds 50
        }
        if ([NeovimRioTest.Window]::IsIconic($Handle)) { throw 'The targeted Rio window remained minimized.' }
        Write-Host 'PASS: installed Windows Shell verb opened the literal path and restored its Rio window.'
        if ([NeovimRioTest.Window]::GetForegroundWindow() -eq $Handle) { Write-Host 'PASS: the targeted Rio window is foreground.' }
    }
}
finally {
    foreach ($Process in $Processes) {
        if (-not $Process.HasExited) { $Process.Kill() }
        $Process.Dispose()
    }
    if ($Pipe) {
        $ErrorActionPreference = 'Continue'
        & $Nvim --headless --server $Pipe --remote-send '<Cmd>qa!<CR>' 2>$null | Out-Null
        $ErrorActionPreference = 'Stop'
        Start-Sleep -Milliseconds 500
    }
    if ($Title) {
        Get-Process -Name rio -ErrorAction SilentlyContinue | Where-Object MainWindowTitle -eq $Title |
            ForEach-Object { $_.Kill(); [void]$_.WaitForExit(2000) }
    }
    if ($ShellInstalled) {
        $env:LOCALAPPDATA = $Root
        try {
            & (Join-Path $PSScriptRoot 'uninstall.ps1')
            if ((Read-RegistryValue $RegisteredApps $AppName) -or
                (Read-RegistryValue $ChoiceKey 'ProgId') -ne $OriginalChoice -or
                (Test-Path -LiteralPath "HKCU:\$Verb") -or ($Launcher -and (Test-Path -LiteralPath $Launcher))) {
                throw 'Uninstall did not clean up or unexpectedly changed the user default.'
            }
            Write-Host 'PASS: uninstall removed integration and preserved the default app.'
        }
        finally { $env:LOCALAPPDATA = $LocalAppData }
    }
    [Console]::OutputEncoding = $OldEncoding
    foreach ($Name in $EnvironmentNames) { [Environment]::SetEnvironmentVariable($Name, $OldEnvironment[$Name]) }
    if (Test-Path -LiteralPath $Root) { Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction Continue }
}
