$Classes = 'Software\Classes'
$ProgId = 'NeovimRio.File'
$AppName = 'NeovimRio'
$RegisteredApps = 'Software\RegisteredApplications'
$Verb = "$Classes\*\shell\$AppName"

function Set-ShellValue {
    param([string]$Key, [string]$Name, [object]$Value,
        [Microsoft.Win32.RegistryValueKind]$Kind = 'String')

    $Item = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($Key)
    try { $Item.SetValue($Name, $Value, $Kind) }
    finally { $Item.Dispose() }
}

function Remove-ShellValue {
    param([string]$Key, [string]$Name)

    $Item = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Key, $true)
    if ($null -eq $Item) { return }
    try { $Item.DeleteValue($Name, $false) }
    finally { $Item.Dispose() }
}

function Remove-OpenWith {
    param([string[]]$Keep = @())

    $Item = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($Classes)
    if ($null -eq $Item) { return }
    try { $Keys = $Item.GetSubKeyNames() }
    finally { $Item.Dispose() }

    foreach ($Key in $Keys) {
        if ($Key.StartsWith('.') -and $Key -notin $Keep) {
            Remove-ShellValue "$Classes\$Key\OpenWithProgids" $ProgId
        }
    }
}

function Send-AssociationChange {
    if (-not ('NeovimRio.Shell' -as [type])) {
        Add-Type -Namespace NeovimRio -Name Shell -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("shell32.dll")]
public static extern void SHChangeNotify(uint id, uint flags, System.IntPtr item1, System.IntPtr item2);
'@
    }
    [NeovimRio.Shell]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
}

function Register-NeovimRio {
    param([string]$Launcher, [string]$Nvim, [string[]]$Extensions)

    $Command = '"{0}" "%1"' -f $Launcher
    $Icon = '"{0}",0' -f $Nvim
    $DisplayName = 'Neovim (Rio Terminal)'
    $Capabilities = "Software\$AppName\Capabilities"
    $User = [Microsoft.Win32.Registry]::CurrentUser

    Set-ShellValue $Verb '' 'Open with Neovim (Rio)'
    Set-ShellValue $Verb 'Icon' $Icon
    Set-ShellValue $Verb 'MultiSelectModel' 'Document'
    Set-ShellValue "$Verb\command" '' $Command

    Set-ShellValue "$Classes\$ProgId" '' $DisplayName
    Set-ShellValue "$Classes\$ProgId" 'FriendlyTypeName' $DisplayName
    Set-ShellValue "$Classes\$ProgId\DefaultIcon" '' $Icon
    Set-ShellValue "$Classes\$ProgId\shell\open" 'MultiSelectModel' 'Document'
    Set-ShellValue "$Classes\$ProgId\shell\open\command" '' $Command

    Set-ShellValue $Capabilities 'ApplicationName' $DisplayName
    Set-ShellValue $Capabilities 'ApplicationDescription' 'Neovim running in Rio Terminal'
    Set-ShellValue $Capabilities 'ApplicationIcon' $Icon
    Set-ShellValue $RegisteredApps $AppName "$Capabilities"

    # 重新安装时精确更新候选扩展名，不触碰默认值、UserChoice 或其他应用。
    $Associations = "$Capabilities\FileAssociations"
    $User.DeleteSubKeyTree($Associations, $false)
    foreach ($Extension in $Extensions) {
        Set-ShellValue $Associations $Extension $ProgId
        Set-ShellValue "$Classes\$Extension\OpenWithProgids" $ProgId ([byte[]]@()) None
    }
    Remove-OpenWith $Extensions
    Send-AssociationChange
}

function Unregister-NeovimRio {
    $User = [Microsoft.Win32.Registry]::CurrentUser
    Remove-OpenWith
    Remove-ShellValue $RegisteredApps $AppName
    $User.DeleteSubKeyTree($Verb, $false)
    $User.DeleteSubKeyTree("$Classes\$ProgId", $false)
    $User.DeleteSubKeyTree("Software\$AppName", $false)
    Send-AssociationChange
}
