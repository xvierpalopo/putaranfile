<#
 Adds (or removes) "Remove BG Pro (PutaranFile)" to the Explorer right-click menu of images and videos.
 Writes only under HKEY_CURRENT_USER: no administrator rights, nothing machine-wide.

   .\install-context-menu.ps1                       # uses PutaranFile.exe next to this script's folder
   .\install-context-menu.ps1 -Exe "D:\Apps\PutaranFile.exe"
   .\install-context-menu.ps1 -Uninstall

 Windows 11 lists classic items under "Show more options" (Shift+F10).
#>
param([string]$Exe = (Join-Path (Split-Path -Parent $PSScriptRoot) 'PutaranFile.exe'), [switch]$Uninstall)
$ErrorActionPreference = 'Stop'
$verb = 'PutaranFileRemoveBG'
$keys = 'image', 'video' | ForEach-Object { "Software\Classes\SystemFileAssociations\$_\shell\$verb" }

if ($Uninstall) {
    foreach ($k in $keys) { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($k, $false) }
    Write-Host 'Menu klik kanan dihapus.'
    return
}

$Exe = (Resolve-Path -LiteralPath $Exe).Path
if ($Exe -match '["%]') { throw "Jalur aplikasi tidak aman untuk menu klik kanan: $Exe" }
foreach ($k in $keys) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($k)
    $key.SetValue('', 'Remove BG Pro (PutaranFile)')
    $key.SetValue('Icon', "`"$Exe`",0")
    $cmd = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$k\command")
    $cmd.SetValue('', "`"$Exe`" --removebg `"%1`"")
}
Write-Host "Menu klik kanan terpasang untuk: $Exe"
