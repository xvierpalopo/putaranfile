<#
 The installer the way a person sees it: open Setup.exe, press Enter through the pages, tick nothing, and the app opens by itself. Every page is photographed into -Out.
 Works with any Setup.exe built from windows/installer/PutaranFile.iss (ci.yml uses one without the big runtime). Meant for CI, not for a PC you are using.

   pwsh windows/scripts/e2e-wizard.ps1 -Setup PutaranFile-Windows-x64-Setup.exe -Out wizard
#>
param([Parameter(Mandatory)][string]$Setup, [string]$Out = 'wizard', [string]$Lang = 'id')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type 'using System; using System.Runtime.InteropServices; public static class Win { [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h); [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }'
[void][Win]::SetProcessDPIAware()
New-Item -ItemType Directory -Force $Out | Out-Null; $Out = (Resolve-Path $Out).Path
$exe = Join-Path $env:LOCALAPPDATA 'Programs\PutaranFile\PutaranFile.exe'
$script:failed = 0
function Check([bool]$ok, $what) { $l = "{0}  {1}" -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $what; Write-Host $l; Add-Content (Join-Path $Out 'report.txt') $l; if (-not $ok) { $script:failed++ } }
function Shot($name) {
  $b = [Windows.Forms.SystemInformation]::VirtualScreen; $bmp = [Drawing.Bitmap]::new($b.Width, $b.Height); $g = [Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size); $g.Dispose(); $bmp.Save((Join-Path $Out "$name.png")); $bmp.Dispose()
}
function Wizard { Get-Process | Where-Object { $_.ProcessName -like '*Setup*' -and $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle -like '*PutaranFile*' } | Select-Object -First 1 }
function Until([scriptblock]$test, [int]$ms) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt $ms) { $r = & $test; if ($r) { return $r }; Start-Sleep -Milliseconds 200 }; return $null }

Start-Process (Resolve-Path $Setup).Path -ArgumentList "/LANG=$Lang"
Check ([bool](Until { Wizard } 60000)) 'Setup.exe opens its wizard'
for ($page = 1; $page -le 8; $page++) {
  Start-Sleep -Milliseconds 1200
  $w = Wizard; if (-not $w) { break }
  [void][Win]::SetForegroundWindow($w.MainWindowHandle); Start-Sleep -Milliseconds 250
  Shot "page-$page"
  [Windows.Forms.SendKeys]::SendWait('{ENTER}')
}
Check (-not (Wizard)) "Enter alone gets through every page ($($page - 1))"
Check (Test-Path $exe) 'the app is installed'
$app = Until { Get-Process PutaranFile -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq 'PutaranFile' } | Select-Object -First 1 } 30000
Check ([bool]$app) 'the app opens by itself, with its window'
Start-Sleep -Seconds 2; Shot 'app-first-run'
if ($app) { Check ($app.Path -eq $exe) 'and it is the copy that was just installed' }
$un = Join-Path (Split-Path $exe) 'unins000.exe'
Start-Process $un -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES' -Wait
Check ([bool](Until { -not (Test-Path (Split-Path $exe)) } 30000)) 'uninstalling removes it, open window and all'
exit $(if ($script:failed) { 1 } else { 0 })
