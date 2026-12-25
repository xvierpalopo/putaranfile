<#
 What a person does with the installer, on a real Windows desktop: install, drag files, update while the app is running, drag again, uninstall.
 It installs into the current user's profile, moves the mouse and removes the app again: meant for CI, not for a PC you are using.

   pwsh windows/scripts/e2e-setup.ps1 -Setup PutaranFile-Windows-x64-Setup.exe -Out setup-e2e [-Full]
#>
param([Parameter(Mandatory)][string]$Setup, [string]$Out = 'setup-e2e', [switch]$Full)
$ErrorActionPreference = 'Stop'
$Setup = (Resolve-Path $Setup).Path
New-Item -ItemType Directory -Force $Out | Out-Null; $Out = (Resolve-Path $Out).Path
$app = Join-Path $env:LOCALAPPDATA 'Programs\PutaranFile'; $exe = Join-Path $app 'PutaranFile.exe'
$menu = 'HKCU:\Software\Classes\SystemFileAssociations\image\shell\PutaranFileRemoveBG'
$script:failed = 0
function Check([bool]$ok, $what) { $l = "{0}  {1}" -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $what; Write-Host $l; Add-Content (Join-Path $Out 'report.txt') $l; if (-not $ok) { $script:failed++ } }
function Timed($what, [scriptblock]$do) { $sw = [Diagnostics.Stopwatch]::StartNew(); $r = & $do; $l = "      $what took $([int]$sw.Elapsed.TotalSeconds) s"; Write-Host $l; Add-Content (Join-Path $Out 'report.txt') $l; $r }
function Install($log) { (Start-Process $Setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=`"$Out\$log`"" -Wait -PassThru).ExitCode }
function Doctor($name) {
  $a = @('--doctor', "`"$Out\$name`""); if ($Full) { $a += '--full' }
  # PATH without anything a developer machine has: what is found must come from the installer
  $old = $env:PATH; $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
  try { $code = (Start-Process $exe -ArgumentList $a -Wait -PassThru).ExitCode } finally { $env:PATH = $old }
  Get-Content "$Out\$name" | Write-Host
  return $code
}
function Drag($name, $cases) { & (Join-Path $PSScriptRoot 'e2e-ui.ps1') -Exe $exe -Out (Join-Path $Out $name) -Case $cases | Out-Host; return $LASTEXITCODE }

Write-Host '== 1. install'
Check ((Timed 'install' { Install 'install.log' }) -eq 0) 'the installer finishes without questions or administrator rights'
Check (Test-Path $exe) "installed in $app"
Check (Test-Path (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\PutaranFile.lnk')) 'it is in the Start menu'
Check ((Get-ItemProperty -LiteralPath "$menu\command" -ErrorAction SilentlyContinue).'(default)' -eq "`"$exe`" --removebg `"%1`"") 'the right-click menu points at the installed app'
$entry = Get-ChildItem HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall | Get-ItemProperty | Where-Object DisplayName -eq 'PutaranFile'
Check ([bool]$entry) "it is in Windows' list of apps ($($entry.DisplayVersion))"
Check ((Doctor 'doctor-1.txt') -eq 0) 'every engine of the package is found, nothing left to download'

Write-Host '== 2. first use'
Check ((Drag 'ui-1' 'zip,compress,removebg') -eq 0) 'drags from Explorer work: ZIP, Kompres, Remove BG'

Write-Host '== 3. update while it runs'
$running = Start-Process $exe -ArgumentList '--background' -PassThru; Start-Sleep -Seconds 4
Set-Content (Join-Path $app 'bundled\sisa-versi-lama.txt') 'x'
$settings = Join-Path $env:LOCALAPPDATA 'PutaranFile\settings.json'; if (-not (Test-Path $settings)) { Set-Content $settings '{ "donutSize": "besar" }' }; $before = Get-Content $settings -Raw
Check ((Timed 'update' { Install 'update.log' }) -eq 0) 'installing over a running copy works'
Check $running.HasExited 'the running copy was closed first'
Check (-not (Test-Path (Join-Path $app 'bundled\sisa-versi-lama.txt'))) 'no file of the previous runtime is left behind'
Check ((Get-Content $settings -Raw) -eq $before) 'the settings are kept'
Check ((Doctor 'doctor-2.txt') -eq 0) 'every engine is still found after the update'

Write-Host '== 4. second use'
Check ((Drag 'ui-2' 'gestures,removebg') -eq 0) 'drags still work after the update: gestures, Remove BG'

Write-Host '== 5. uninstall while it runs'
$running = Start-Process $exe -ArgumentList '--background' -PassThru; Start-Sleep -Seconds 4
$un = ($entry.UninstallString).Trim('"')
Timed 'uninstall' { Start-Process $un -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait } | Out-Null
for ($i = 0; $i -lt 60 -and (Test-Path $app); $i++) { Start-Sleep -Milliseconds 500 }   # the uninstaller finishes from a copy of itself
Check $running.HasExited 'the running copy was closed'
Check (-not (Test-Path $app)) 'the program folder is gone'
Check (-not (Test-Path $menu)) 'the right-click menu is gone'
Check (-not (Get-ChildItem HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall | Get-ItemProperty | Where-Object DisplayName -eq 'PutaranFile')) "it is gone from Windows' list of apps"
Check (Test-Path $settings) 'the settings are kept (a silent uninstall never deletes user data)'

Write-Host $(if ($script:failed) { "$($script:failed) check(s) failed" } else { 'all checks passed' })
exit $(if ($script:failed) { 1 } else { 0 })
