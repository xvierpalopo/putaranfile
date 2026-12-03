# Assembles the runtime that the Windows package carries (bundled\ next to PutaranFile.exe), so the app needs no winget, Python or ffmpeg.
#   pwsh windows/scripts/bundle-runtime.ps1 -Out <dir> [-Variant standard|full]
#   standard = filee + static ffmpeg/ffprobe + Python 3.12 with the photo packages (onnxruntime-directml, CPU fallback) + BiRefNet
#   full     = standard + PyTorch (CPU wheel) + MatAnyone + its model
# Everything is downloaded here and checked against a pinned SHA256 (nothing heavy is committed to git). $env:PUTARANFILE_CACHE keeps the
# downloads between runs. The output is a `tools`-shaped folder, like macOS:
#   bin\{ffmpeg,ffprobe}.exe  filee\  python\  smart-rembg\{smart_rembg,requirements.*,models,vendor}  manifest.json
param(
  [Parameter(Mandatory)][string]$Out,
  [ValidateSet('standard', 'full')][string]$Variant = 'standard'
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$Src = Join-Path $Root 'tools\smart-rembg'
$Version = if ($env:PUTARANFILE_VERSION) { $env:PUTARANFILE_VERSION } else { '0.0.0-dev' }
$Cache = if ($env:PUTARANFILE_CACHE) { $env:PUTARANFILE_CACHE } else { Join-Path ([IO.Path]::GetTempPath()) 'putaranfile-cache' }
New-Item -ItemType Directory -Force $Cache | Out-Null

# ---- pins (python-build-standalone 3.12.16 / 2026-12-01; Gyan ffmpeg 9.1 essentials; Filee 2.5.0; models from Hugging Face)
$PyUrl = 'https://github.com/astral-sh/python-build-standalone/releases/download/20261201/cpython-3.12.16%2B20261201-x86_64-pc-windows-msvc-install_only_stripped.tar.gz'
$PySha = '952f83b16f7e8023bac5e1c48dba9e4c1b9a14d63341eb5433c05869093acb97'
$FfUrl = 'https://github.com/GyanD/codexffmpeg/releases/download/9.1/ffmpeg-9.1-essentials_build.zip'
$FfSha = 'b9bbbb3acece000cbeec994f856649354e52c773807841e78908374b24d658fd'
$FileeUrl = 'https://github.com/KnifeLemon/Filee/releases/download/v2.5.0/Filee-2.5.0-win-Portable.zip'
$FileeSha = 'a0e6c5f6b623f100c6ed6d4afae96f6efbee6c6e1ad790fe3e789fa4a9bfdf4f'
$HF = 'https://huggingface.co'
$BirefnetUrl = "$HF/onnx-community/BiRefNet-ONNX/resolve/main/onnx/model.onnx"; $BirefnetSha = '58f621f00f5d756097615970a88a791584600dcf7c45b18a0a6267535a1ebd3c'
$MatWUrl = "$HF/PeiqingYang/MatAnyone/resolve/main/model.safetensors"; $MatWSha = '07f2a00683e6aec3d62f1cb0b13b7bbe45622d06355443f2861767074a6ec7b1'
$MatCUrl = "$HF/PeiqingYang/MatAnyone/resolve/main/config.json"; $MatCSha = '99160532e1f9ce3ca41b89d59949aebaa902ffbb67f30b23caff642201e6f32b'
$MatCommit = 'e5ddc534c1fff9bb9e54cf476095d29071b7cb4f'
$OnnxRuntime = 'onnxruntime-directml==1.24.4'   # DirectML runs on NVIDIA, AMD and Intel GPUs and falls back to the CPU; one onnxruntime package, ever
$TorchIndex = 'https://download.pytorch.org/whl/cpu'

# fetch <url> <sha256> -> the cached file's path; refuses (and deletes) a file whose SHA256 differs
function Fetch([string]$Url, [string]$Sha) {
  $hash = [BitConverter]::ToString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Url))).Replace('-', '').Substring(0, 12).ToLower()
  $f = Join-Path $Cache ($hash + '-' + [IO.Path]::GetFileName(($Url -split '\?')[0]))
  if (-not (Test-Path $f) -or (Get-FileHash $f -Algorithm SHA256).Hash.ToLower() -ne $Sha) {
    Remove-Item $f -ErrorAction SilentlyContinue
    for ($i = 1; $i -le 3; $i++) { try { Invoke-WebRequest -Uri $Url -OutFile "$f.part" -TimeoutSec 3600; break } catch { if ($i -eq 3) { throw }; Start-Sleep 3 } }
    if ((Get-FileHash "$f.part" -Algorithm SHA256).Hash.ToLower() -ne $Sha) { Remove-Item "$f.part"; throw "SHA256 mismatch for $Url" }
    Move-Item "$f.part" $f
  }
  return $f
}
function Run([string]$Exe, [string[]]$Arguments) { & $Exe @Arguments; if ($LASTEXITCODE -ne 0) { throw "$Exe failed ($LASTEXITCODE)" } }

if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
New-Item -ItemType Directory -Force "$Out\bin", "$Out\smart-rembg\models", "$Out\filee" | Out-Null

Write-Host '== ffmpeg / ffprobe (static, no winget)'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead((Fetch $FfUrl $FfSha))
try {
  foreach ($e in $zip.Entries) { if ($e.FullName -match '/bin/(ffmpeg|ffprobe)\.exe$') { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, "$Out\bin\$($e.Name)", $true) } }
} finally { $zip.Dispose() }
if (-not ((Test-Path "$Out\bin\ffmpeg.exe") -and (Test-Path "$Out\bin\ffprobe.exe"))) { throw 'ffmpeg archive is not what was expected' }

Write-Host '== filee'
$zip = [IO.Compression.ZipFile]::OpenRead((Fetch $FileeUrl $FileeSha))
try {
  $fileeRoot = [IO.Path]::GetFullPath("$Out\filee") + [IO.Path]::DirectorySeparatorChar  # (not $root: PowerShell variables are case-insensitive and $Root is the repository)
  foreach ($e in $zip.Entries) {
    # never the Explorer-menu package or debug symbols, and nothing that would land outside the folder
    if ($e.FullName.EndsWith('/') -or $e.Name.EndsWith('.msix') -or $e.Name.EndsWith('.pdb')) { continue }
    $dest = [IO.Path]::GetFullPath((Join-Path "$Out\filee" $e.FullName))
    if (-not $dest.StartsWith($fileeRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'unsafe path in the filee archive' }
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true)
  }
} finally { $zip.Dispose() }
if (-not (Test-Path "$Out\filee\filee-cli.exe")) { throw 'filee archive is not what was expected' }
# filee.portable = "keep settings, logs and engines in a data\ folder beside me": that cannot work in a package someone may unzip into a read-only place; without it filee uses the user profile
Remove-Item "$Out\filee\filee.portable" -ErrorAction SilentlyContinue

Write-Host '== Python 3.12 (python-build-standalone)'
# Windows' own bsdtar by full path: a GNU tar earlier on PATH (Git for Windows) reads "D:\..." as a host name
Run "$env:SystemRoot\System32\tar.exe" @('-xzf', (Fetch $PyUrl $PySha), '-C', (Resolve-Path $Out).Path)   # -> $Out\python
$Py = "$Out\python\python.exe"
if (-not (Test-Path $Py)) { throw 'python archive is not what was expected' }
# pip installs INTO the standalone Python (a venv is not relocatable); binary wheels only, no build step, no cache
$pip = @('-I', '-m', 'pip', 'install', '--no-cache-dir', '--disable-pip-version-check', '--only-binary=:all:')
$req = @('-r', "$Src\requirements.photo.lock.txt", $OnnxRuntime)
if ($Variant -eq 'full') { $req += @('-r', "$Src\requirements.video.lock.txt") }
Run $Py ($pip + $req)
# PyTorch from its own index (the CPU wheel) and without dependencies: those are in the video lock
if ($Variant -eq 'full') { Run $Py ($pip + @('--no-deps', '--index-url', $TorchIndex, 'torch==2.7.1', 'torchvision==0.22.1')) }

Write-Host '== smart-rembg scripts + models'
Copy-Item "$Src\requirements.photo.lock.txt", "$Src\requirements.video.lock.txt" "$Out\smart-rembg"
Copy-Item "$Src\smart_rembg" "$Out\smart-rembg\smart_rembg" -Recurse
Copy-Item (Fetch $BirefnetUrl $BirefnetSha) "$Out\smart-rembg\models\BiRefNet-general.onnx"
if ($Variant -eq 'full') {
  New-Item -ItemType Directory -Force "$Out\smart-rembg\models\matanyone", "$Out\smart-rembg\vendor\MatAnyone" | Out-Null
  Copy-Item (Fetch $MatWUrl $MatWSha) "$Out\smart-rembg\models\matanyone\model.safetensors"
  Copy-Item (Fetch $MatCUrl $MatCSha) "$Out\smart-rembg\models\matanyone\config.json"
  # MatAnyone (S-Lab License 1.0, non-commercial): the same 58 files at the same commit as the app's Setup, not the 70 MB repo
  foreach ($f in Get-Content "$Root\scripts\matanyone-files.txt") {
    if (-not $f) { continue }
    $dest = Join-Path "$Out\smart-rembg\vendor\MatAnyone" $f
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    Invoke-WebRequest -Uri "https://raw.githubusercontent.com/pq-yang/MatAnyone/$MatCommit/$f" -OutFile $dest
  }
}

Write-Host '== trim the bloat (bytecode, tests, docs, headers, the parts of Python nobody here uses)'
$site = "$Out\python\Lib\site-packages"
Get-ChildItem "$Out\python", "$Out\smart-rembg" -Recurse -Directory -Filter __pycache__ -Force | Remove-Item -Recurse -Force
Get-ChildItem "$Out\python", "$Out\smart-rembg" -Recurse -File -Filter *.pyc -Force | Remove-Item -Force
Get-ChildItem $site -Recurse -Directory -Force | Where-Object { $_.Name -in 'tests', 'docs' } | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object { if (Test-Path $_.FullName) { Remove-Item $_.FullName -Recurse -Force } }
Get-ChildItem $site -Recurse -File -Force | Where-Object { $_.Extension -in '.h', '.hpp', '.cuh', '.lib' } | Remove-Item -Force
foreach ($d in "$site\torch\include", "$site\torch\share", "$site\numpy\_core\include", "$Out\python\include", "$Out\python\libs", "$Out\python\tcl", "$Out\python\Doc",
               "$Out\python\Lib\test", "$Out\python\Lib\idlelib", "$Out\python\Lib\tkinter", "$Out\python\Lib\turtledemo", "$Out\python\Lib\ensurepip") {
  if (Test-Path $d) { Remove-Item $d -Recurse -Force }
}
# the entry-point launchers (pip.exe...) carry the path of THIS machine: only the interpreter stays
if (Test-Path "$Out\python\Scripts") { Remove-Item "$Out\python\Scripts" -Recurse -Force }

Write-Host '== smoke test (the bundled Python alone, no system Python on PATH)'
# -B: importing must not put bytecode back into the package we just trimmed (the app keeps its bytecode cache in app data)
$oldPath = $env:PATH; $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
$env:NUMBA_CACHE_DIR = Join-Path ([IO.Path]::GetTempPath()) ('pf-numba-' + [guid]::NewGuid().ToString('N').Substring(0, 8))  # pymatting's jitted functions would cache next to their sources
try {
  Run $Py @('-I', '-B', '-c', "import onnxruntime, cv2, numpy, scipy, numba, pymatting, PIL; print('photo packages import:', onnxruntime.get_available_providers())")
  if ($Variant -eq 'full') { Run $Py @('-I', '-B', '-c', "import torch, omegaconf, safetensors; print('torch', torch.__version__)") }
} finally { $env:PATH = $oldPath; Remove-Item $env:NUMBA_CACHE_DIR -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item Env:\NUMBA_CACHE_DIR }

if (Get-ChildItem $Out -Recurse -Force | Where-Object { $_.Name -eq '__pycache__' -or $_.Extension -eq '.pyc' } | Select-Object -First 1) { throw 'bytecode found in the package' }
Run $Py @('-I', '-B', "$Root\scripts\make-manifest.py", $Out, $Variant, $Version)
'{0:N0} MB bundled runtime' -f ((Get-ChildItem $Out -Recurse -File | Measure-Object Length -Sum).Sum / 1MB)
