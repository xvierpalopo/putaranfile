<#
 The installer the way a person sees it: open Setup.exe, press Enter through the pages, tick nothing, and the app opens by itself. Every page is photographed into -Out.
 Works with any Setup.exe built from windows/installer/PutaranFile.iss (ci.yml uses one without the big runtime). Meant for CI, not for a PC you are using.

   pwsh windows/scripts/e2e-wizard.ps1 -Setup PutaranFile-Windows-x64-Setup.exe -Out wizard
#>
param([Parameter(Mandatory)][string]$Setup, [string]$Out = 'wizard', [string]$Lang = 'id')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class Win {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);
  delegate bool Each(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h, Each f, IntPtr p);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int max);
  // the captions of what can be pressed right now, without the & of the keyboard hint
  public static string[] Captions(IntPtr w) {
    var l = new List<string>();
    EnumChildWindows(w, (h, p) => { if (IsWindowVisible(h) && IsWindowEnabled(h)) { var s = new StringBuilder(256); GetWindowText(h, s, 256); if (s.Length > 0) l.Add(s.ToString().Replace("&", "")); } return true; }, IntPtr.Zero);
    return l.ToArray();
  }
}
'@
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
# the button that goes on; none while files are being copied (there Enter would mean Cancel)
$onward = 'Maju', 'Pasang', 'Selesai', 'Next', 'Install', 'Finish'
function Onward($w) { [bool]([Win]::Captions($w.MainWindowHandle) | Where-Object { $_ -in $onward }) }
$sw = [Diagnostics.Stopwatch]::StartNew(); $page = 0
while ($sw.Elapsed.TotalSeconds -lt 90) {
  $w = Wizard; if (-not $w) { break }
  if (-not (Onward $w)) { Start-Sleep -Milliseconds 300; continue }
  $page++; [void][Win]::SetForegroundWindow($w.MainWindowHandle); Start-Sleep -Milliseconds 400
  Shot "page-$page"
  [Windows.Forms.SendKeys]::SendWait('{ENTER}'); Start-Sleep -Milliseconds 1200
}
Check (-not (Wizard)) "Enter alone gets through every page ($page)"
Check (Test-Path $exe) 'the app is installed'
if ($script:failed) { Shot 'stuck'; $w = Wizard; if ($w) { Write-Host "still on: $([Win]::Captions($w.MainWindowHandle) -join ' | ')" }; exit 1 }
$app = Until { Get-Process PutaranFile -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq 'PutaranFile' } | Select-Object -First 1 } 30000
Check ([bool]$app) 'the app opens by itself, with its window'
Start-Sleep -Seconds 2; Shot 'app-first-run'
if ($app) {
  Check ($app.Path -eq $exe) 'and it is the copy that was just installed'
  $r = [Win+RECT]::new(); [void][Win]::DwmGetWindowAttribute($app.MainWindowHandle, 9, [ref]$r, 16)   # the frame one sees, without the invisible resize border
  $a = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  Check ($r.L -ge $a.Left -and $r.T -ge $a.Top -and $r.R -le $a.Right -and $r.B -le $a.Bottom) "the whole window is on the screen ($($r.L),$($r.T) to $($r.R),$($r.B) in $($a.Width)x$($a.Height))"
}
$un = Join-Path (Split-Path $exe) 'unins000.exe'
Start-Process $un -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES' -Wait
Check ([bool](Until { -not (Test-Path (Split-Path $exe)) } 30000)) 'uninstalling removes it, open window and all'
exit $(if ($script:failed) { 1 } else { 0 })
