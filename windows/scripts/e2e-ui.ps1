<#
 Drives the real app the way a person does: a real Explorer window, a real mouse drag with Shift held, a real drop on a Slice of the Donut.
 Needs an interactive desktop (GitHub's hosted Windows runners have one). It moves the mouse and presses keys: do not run it on a PC you are using.

   pwsh windows/scripts/e2e-ui.ps1 -Exe <PutaranFile.exe> -Out ui-e2e -Case zip                    # needs no engine (zip runs inside the app)
   pwsh windows/scripts/e2e-ui.ps1 -Exe <installed exe>   -Out ui-e2e -Case zip,compress,removebg  # the packaged app, with its bundled runtime

 Screenshots and the app's own ui-debug.log land in -Out. Exit code 0 = every check passed.
#>
param([Parameter(Mandatory)][string]$Exe, [string]$Out = 'ui-e2e', [string[]]$Case = @('zip'))
$ErrorActionPreference = 'Stop'
$Case = $Case | ForEach-Object { $_ -split ',' } | Where-Object { $_ }
Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Hand {
  [StructLayout(LayoutKind.Sequential)] struct MI { public int dx, dy; public uint data, flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] struct KI { public ushort vk, scan; public uint flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Explicit)] struct U { [FieldOffset(0)] public MI m; [FieldOffset(0)] public KI k; }
  [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public U u; }
  [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] a, int size);
  [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  static void Send(INPUT i) { if (SendInput(1, new[] { i }, Marshal.SizeOf<INPUT>()) != 1) throw new Exception("SendInput refused: " + Marshal.GetLastWin32Error()); }
  static void Mouse(int x, int y, uint f) { Send(new INPUT { type = 0, u = new U { m = new MI { dx = x, dy = y, flags = f } } }); }
  public static void Move(int x, int y) { int w = GetSystemMetrics(0), h = GetSystemMetrics(1); Mouse((int)Math.Ceiling(x * 65536.0 / w), (int)Math.Ceiling(y * 65536.0 / h), 0x8001); }
  public static void Down() { Mouse(0, 0, 0x0002); }
  public static void Up() { Mouse(0, 0, 0x0004); }
  public static void Key(ushort vk, bool down) { Send(new INPUT { type = 1, u = new U { k = new KI { vk = vk, flags = down ? 0u : 2u } } }); }
}
'@
[void][Hand]::SetProcessDPIAware()
$VK_SHIFT = 0x10; $VK_ESCAPE = 0x1B; $VK_TAB = 0x09
New-Item -ItemType Directory -Force $Out | Out-Null; $Out = (Resolve-Path $Out).Path
$log = Join-Path $env:LOCALAPPDATA 'PutaranFile\logs\ui-debug.log'
$script:failed = 0
function Say($t) { Write-Host $t; Add-Content (Join-Path $Out 'report.txt') $t }
function Check([bool]$ok, $what) { Say ("{0}  {1}" -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $what); if (-not $ok) { $script:failed++ } }
function Shot($name) {
  $b = [Windows.Forms.SystemInformation]::VirtualScreen; $bmp = [Drawing.Bitmap]::new($b.Width, $b.Height)
  $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size); $g.Dispose()
  $bmp.Save((Join-Path $Out "$name.png")); $bmp.Dispose()
}
function LogText { if (-not (Test-Path $log)) { return '' }; $s = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite'); try { [IO.StreamReader]::new($s).ReadToEnd() } finally { $s.Dispose() } }
function Until([scriptblock]$test, [int]$ms = 8000) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt $ms) { $r = & $test; if ($r) { return $r }; Start-Sleep -Milliseconds 80 }; return $null }

function New-Photo($path) {  # a red disc on white: the subject the Remove BG check expects
  $b = [Drawing.Bitmap]::new(320, 320); $g = [Drawing.Graphics]::FromImage($b); $g.Clear('White'); $g.SmoothingMode = 'AntiAlias'
  $g.FillEllipse([Drawing.Brushes]::Firebrick, 60, 60, 200, 200); $g.Dispose(); $b.Save($path, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
}

function New-Busy($path) {  # thousands of colours: a PNG that Kompres can really shrink
  $b = [Drawing.Bitmap]::new(420, 420); $g = [Drawing.Graphics]::FromImage($b); $rnd = [Random]::new(7)
  for ($i = 0; $i -lt 2600; $i++) { $br = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(90, $rnd.Next(256), $rnd.Next(256), $rnd.Next(256))); $g.FillEllipse($br, $rnd.Next(-30, 420), $rnd.Next(-30, 420), 60, 60); $br.Dispose() }
  $g.Dispose(); $b.Save($path, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
}
function Tap($vk) { [Hand]::Key($vk, $true); Start-Sleep -Milliseconds 40; [Hand]::Key($vk, $false) }
function Logged($word, $from, $ms = 4000) { [bool](Until { $t = LogText; $t.Length -gt $from -and $t.Substring($from) -match $word } $ms) }

# a real Explorer window on $dir, big icons, at a fixed place
function Open-Folder($dir) {
  $shell = New-Object -ComObject Shell.Application
  Start-Process explorer.exe "`"$dir`""
  $w = Until { $shell.Windows() | Where-Object { try { $_.Document.Folder.Self.Path -eq $dir } catch { $false } } | Select-Object -First 1 } 20000
  if (-not $w) { throw "Explorer did not open $dir" }
  $w.Left = 0; $w.Top = 0; $w.Width = 1000; $w.Height = 700
  $w.Document.CurrentViewMode = 1; $w.Document.IconSize = 96
  [void][Hand]::SetForegroundWindow([IntPtr]$w.HWND); Start-Sleep -Milliseconds 900
  return $w
}
function Item-Center($w, $file) {
  $root = [Windows.Automation.AutomationElement]::FromHandle([IntPtr]$w.HWND)
  $isItem = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::ListItem)
  $stem = [IO.Path]::GetFileNameWithoutExtension($file)
  $el = Until { $root.FindAll('Descendants', $isItem) | Where-Object { $_.Current.Name -eq $stem -or $_.Current.Name -eq $file } | Select-Object -First 1 } 10000
  if (-not $el) { throw "$file is not visible in Explorer" }
  $r = $el.Current.BoundingRectangle
  return [Drawing.Point]::new([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height * 0.35))  # the icon, above the label
}
function Glide($x0, $y0, $x1, $y1, $steps = 14) { for ($i = 1; $i -le $steps; $i++) { [Hand]::Move([int]($x0 + ($x1 - $x0) * $i / $steps), [int]($y0 + ($y1 - $y0) * $i / $steps)); Start-Sleep -Milliseconds 18 } }

# press on the file, start the drag, then hold Shift; returns what the app says about the Donut it opened (centre, how many Slices)
function Start-Drag($w, $file, [switch]$ShiftFirst) {
  $p = Item-Center $w $file; $before = (LogText).Length
  [Hand]::Move($p.X, $p.Y); Start-Sleep -Milliseconds 250
  if ($ShiftFirst) { [Hand]::Key($VK_SHIFT, $true); Start-Sleep -Milliseconds 60 }
  [Hand]::Down(); Start-Sleep -Milliseconds 120
  Glide $p.X $p.Y ($p.X + 8) ($p.Y + 6) 4
  if (-not $ShiftFirst) { [Hand]::Key($VK_SHIFT, $true); Start-Sleep -Milliseconds 60 }
  Glide ($p.X + 8) ($p.Y + 6) ($p.X + 40) ($p.Y + 24)
  $m = Until { $t = LogText; if ($t.Length -gt $before) { $all = [regex]::Matches($t.Substring($before), 'show: cursor=\((-?\d+),(-?\d+)\) dpi=(\d+).*slicesA=(\d+)'); if ($all.Count) { $all[$all.Count - 1] } } } 8000
  if (-not $m) { return $null }
  Start-Sleep -Milliseconds 500  # the appear animation
  return @{ X = [int]$m.Groups[1].Value; Y = [int]$m.Groups[2].Value; Scale = [int]$m.Groups[3].Value / 96; N = [int]$m.Groups[4].Value; Files = [int]([regex]::Match($m.Value, 'files=(\d+)').Groups[1].Value); At = [Drawing.Point]::new($p.X + 40, $p.Y + 24) }
}
# the middle of Slice $i of $n: the numbers of DonutGeometry.Radii
function Slice-Point($d, $i) {
  $t = ([Math]::Min([Math]::Max($d.N, 1), 6) - 1) / 5.0; $mid = ((26 + 18 * $t) + (74 + 48 * $t)) / 2 * $d.Scale; $a = 2 * [Math]::PI * $i / $d.N
  return [Drawing.Point]::new([int]($d.X + $mid * [Math]::Sin($a)), [int]($d.Y - $mid * [Math]::Cos($a)))
}
function Release { [Hand]::Up(); Start-Sleep -Milliseconds 60; [Hand]::Key($VK_SHIFT, $false) }

function Drop-On($w, $file, [int]$index, $shot) {
  $d = Start-Drag $w $file
  Check ([bool]$d) "Shift + drag of $file opens the Donut"
  if (-not $d) { Shot "$shot-no-donut"; Release; return $null }
  $to = Slice-Point $d $index
  Glide $d.At.X $d.At.Y $to.X $to.Y; Start-Sleep -Milliseconds 300
  Shot $shot
  Release
  return $d
}

Remove-Item $log -ErrorAction SilentlyContinue
$work = Join-Path $env:PUBLIC ('PutaranFile uji & coba ' + [guid]::NewGuid().ToString('N').Substring(0, 6))   # spaces and & on purpose
New-Item -ItemType Directory $work | Out-Null
$app = Start-Process $Exe -ArgumentList '--background' -PassThru
try {
  Start-Sleep -Seconds 4
  Check (-not $app.HasExited) 'the app keeps running after a silent start'
  if ($app.HasExited) { exit 1 }

  if ($Case -contains 'zip') {
    $dir = Join-Path $work 'zip'; New-Item -ItemType Directory $dir | Out-Null
    New-Photo "$dir\foto.png"; Set-Content "$dir\catatan.txt" 'catatan'
    $sums = Get-ChildItem $dir | Get-FileHash
    $w = Open-Folder $dir
    foreach ($i in $w.Document.Folder.Items()) { $w.Document.SelectItem($i, 1) }  # both files selected
    $d = Start-Drag $w 'foto.png'
    Check ([bool]$d) 'Shift + drag of two selected files opens the Donut'
    if ($d) {
      $to = Slice-Point $d ($d.N - 1)   # Kompres ZIP is the last pinned Slice
      Glide $d.At.X $d.At.Y $to.X $to.Y; Start-Sleep -Milliseconds 300; Shot 'zip-hover'
    } else { Shot 'zip-no-donut' }
    Release
    $zip = Until { Get-Item "$dir\Arsip.zip" -ErrorAction SilentlyContinue } 10000
    Shot 'zip-after'
    Check ([bool]$zip) 'the drop on Kompres ZIP made Arsip.zip'
    if ($zip) { Start-Sleep -Milliseconds 500; $z = [IO.Compression.ZipFile]::OpenRead($zip.FullName); $n = @($z.Entries.Name | Sort-Object); $z.Dispose(); Check (($n -join ',') -eq 'catatan.txt,foto.png') "Arsip.zip holds both files: $($n -join ', ')" }
    Start-Sleep -Seconds 2
    foreach ($s in $sums) { Check ((Test-Path $s.Path) -and (Get-FileHash $s.Path).Hash -eq $s.Hash) "the original $(Split-Path $s.Path -Leaf) is still there, untouched" }
    $w.Quit()
  }

  if ($Case -contains 'compress') {
    $dir = Join-Path $work 'kompres'; New-Item -ItemType Directory $dir | Out-Null; New-Busy "$dir\foto.png"; $h = (Get-FileHash "$dir\foto.png").Hash
    $w = Open-Folder $dir; [void](Drop-On $w 'foto.png' 1 'compress-hover')  # Remove BG, Kompres, JPG, WEBP, PDF
    $r = Until { Get-Item "$dir\foto_compressed.png" -ErrorAction SilentlyContinue } 30000
    Check ([bool]$r) 'the drop on Kompres made foto_compressed.png'
    Check ((Test-Path "$dir\foto.png") -and (Get-FileHash "$dir\foto.png").Hash -eq $h) 'the original photo is untouched'
    $w.Quit()
  }

  if ($Case -contains 'removebg') {
    $dir = Join-Path $work 'removebg'; New-Item -ItemType Directory $dir | Out-Null; New-Photo "$dir\foto.png"; $h = (Get-FileHash "$dir\foto.png").Hash
    $w = Open-Folder $dir; [void](Drop-On $w 'foto.png' 0 'removebg-hover')
    $r = Until { Get-Item "$dir\foto_removebg.png" -ErrorAction SilentlyContinue } 240000
    Check ([bool]$r) 'the drop on Remove BG made foto_removebg.png'
    if ($r) { Start-Sleep -Seconds 1; $b = [Drawing.Bitmap]::new($r.FullName); $corner = $b.GetPixel(4, 4).A; $mid = $b.GetPixel(160, 160).A; $b.Dispose(); Check ($corner -lt 20 -and $mid -gt 235) "the background is transparent and the subject is not (alpha: corner $corner, middle $mid)" }
    Check ((Test-Path "$dir\foto.png") -and (Get-FileHash "$dir\foto.png").Hash -eq $h) 'the original photo is untouched'
    $w.Quit()
  }

  if ($Case -contains 'gestures') {
    $dir = Join-Path $work 'gestur'; New-Item -ItemType Directory "$dir\folder lain" -Force | Out-Null; 'a', 'b', 'c' | ForEach-Object { New-Photo "$dir\$_.png" }
    $before = (Get-ChildItem $dir -Recurse -Name | Sort-Object) -join '|'
    $w = Open-Folder $dir

    $d = Start-Drag $w 'b.png'; Check ([bool]$d -and $d.Files -eq 1) "drag first, then Shift: exactly the dragged file ($($d.Files))"
    $n = (LogText).Length; Tap $VK_TAB; Check (Logged 'flip' $n) 'Tab turns the Donut'; Start-Sleep -Milliseconds 500; Shot 'gestures-side-b'
    $n = (LogText).Length; Tap $VK_ESCAPE; Check (Logged 'hide' $n) 'Esc closes the Donut'
    Release; Start-Sleep -Milliseconds 600

    $d = Start-Drag $w 'b.png'; $n = (LogText).Length   # let go in the hole: that means "no thanks"
    if ($d) { Glide $d.At.X $d.At.Y $d.X $d.Y 6 }; Start-Sleep -Milliseconds 200; Release
    Check (Logged 'hide' $n) 'letting go in the hole closes the Donut'; Start-Sleep -Milliseconds 800

    $w.Document.SelectItem(($w.Document.Folder.Items() | Select-Object -First 1), 29)  # only the first item selected and focused
    $d = Start-Drag $w 'c.png' -ShiftFirst
    Say "INFO  Shift held before the press, on the last item: Explorer drags $($d.Files) item(s)"
    Tap $VK_ESCAPE; Release; Start-Sleep -Milliseconds 800
    Check (((Get-ChildItem $dir -Recurse -Name | Sort-Object) -join '|') -eq $before) 'three cancelled drags changed nothing in the folder'
    $w.Quit()
  }

  Check (-not $app.HasExited) 'the app is still running at the end'
  $err = Join-Path (Split-Path $log) 'error.log'
  Check (-not (Test-Path $err)) 'no unexpected error was logged'
  if (Test-Path $err) { Copy-Item $err (Join-Path $Out 'error.log'); Get-Content $err | Select-Object -First 30 }
  $q = Start-Process $Exe -ArgumentList '--quit' -Wait -PassThru
  Check ($q.ExitCode -eq 0 -and $app.HasExited) '--quit closes the running app'
}
finally {
  [Hand]::Up(); [Hand]::Key($VK_SHIFT, $false)
  if (-not $app.HasExited) { Stop-Process -Id $app.Id -Force }
  if (Test-Path $log) { Copy-Item $log (Join-Path $Out 'ui-debug.log') }
  Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
Say $(if ($script:failed) { "$($script:failed) check(s) failed" } else { 'all checks passed' })
exit $(if ($script:failed) { 1 } else { 0 })
