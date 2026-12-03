#!/bin/bash
# Assembles the runtime that the macOS app package carries (Contents/Resources/bundled), so the app needs no Homebrew, Python or ffmpeg.
#   scripts/bundle-runtime.sh <output-dir> [standard|full]
#   standard = filee + static ffmpeg/ffprobe + Python 3.12 with the photo packages + BiRefNet   (conversion, compression, Remove BG for photos)
#   full     = standard + PyTorch (MPS) + MatAnyone + its model                                  (adds Remove BG for video)
# Everything is downloaded here and checked against a pinned SHA256 (nothing heavy is committed to git). PUTARANFILE_CACHE keeps the
# downloads between runs (default: a folder in $TMPDIR). The output is a `tools`-shaped folder:
#   bin/{ffmpeg,ffprobe}  filee/Filee.app  python/  smart-rembg/{smart-rembg,smart_rembg,requirements.*,models,vendor}  manifest.json
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?usage: bundle-runtime.sh <output-dir> [standard|full]}"
VARIANT="${2:-standard}"
case "$VARIANT" in standard|full) ;; *) echo "variant must be standard or full" >&2; exit 2 ;; esac
VERSION="${PUTARANFILE_VERSION:-0.0.0-dev}"
CACHE="${PUTARANFILE_CACHE:-${TMPDIR:-/tmp}/putaranfile-cache}"
SRC="$ROOT/tools/smart-rembg"
mkdir -p "$CACHE"

# ---- pins (python-build-standalone 3.12.16 / 2026-12-01; ffmpeg 9.1 static GPL build; Filee 2.5.0; models from Hugging Face)
PY_URL="https://github.com/astral-sh/python-build-standalone/releases/download/20261201/cpython-3.12.16%2B20261201-aarch64-apple-darwin-install_only_stripped.tar.gz"
PY_SHA=36a3944fac60849b70a557f7b3ae6bbe71ffd8776a903b836e9517067de83f65
FF_BASE="https://ffmpeg.martin-riedl.de/download/macos/arm64/1795207104_9.1"
FFMPEG_SHA=1f66e9a690a7f1c9e60b012379f8869c11818d1797f45b21dbb2f2564ba61ae1
FFPROBE_SHA=6ef2df5f575042923a28537ab37adf936f28bf3e7b85de23a1447ed447ec1dbd
FILEE_URL="https://github.com/KnifeLemon/Filee/releases/download/v2.5.0/Filee-2.5.0-osx-arm64.tar.gz"
FILEE_SHA=2944268a50470c0e0e262102440ccfa5cbeae683f46c7003758ba52325952bdc
HF=https://huggingface.co
BIREFNET_URL="$HF/onnx-community/BiRefNet-ONNX/resolve/main/onnx/model.onnx"; BIREFNET_SHA=58f621f00f5d756097615970a88a791584600dcf7c45b18a0a6267535a1ebd3c
MAT_W_URL="$HF/PeiqingYang/MatAnyone/resolve/main/model.safetensors"; MAT_W_SHA=07f2a00683e6aec3d62f1cb0b13b7bbe45622d06355443f2861767074a6ec7b1
MAT_C_URL="$HF/PeiqingYang/MatAnyone/resolve/main/config.json"; MAT_C_SHA=99160532e1f9ce3ca41b89d59949aebaa902ffbb67f30b23caff642201e6f32b
MAT_COMMIT=e5ddc534c1fff9bb9e54cf476095d29071b7cb4f
ONNXRUNTIME=onnxruntime==1.32.0
TORCH="torch==2.7.1 torchvision==0.22.1"

sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
# fetch <url> <sha256> -> prints the cached file path; resumes, and refuses (and deletes) a file whose SHA256 differs
fetch() {
  local url="$1" want="$2" f="$CACHE/$(echo "$1" | shasum -a 256 | cut -c1-12)-$(basename "${1%%\?*}")"
  if [ ! -f "$f" ] || [ "$(sha "$f")" != "$want" ]; then
    rm -f "$f"; curl -fL -sS --retry 3 --retry-delay 2 --connect-timeout 20 -C - -o "$f.part" "$url"
    [ "$(sha "$f.part")" = "$want" ] || { echo "SHA256 mismatch for $url" >&2; rm -f "$f.part"; exit 1; }
    mv "$f.part" "$f"
  fi
  echo "$f"
}

[ -d "$OUT" ] && rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/smart-rembg/models"

echo "== ffmpeg / ffprobe (static, no Homebrew)"
unzip -qo "$(fetch "$FF_BASE/ffmpeg.zip" $FFMPEG_SHA)" -d "$OUT/bin"
unzip -qo "$(fetch "$FF_BASE/ffprobe.zip" $FFPROBE_SHA)" -d "$OUT/bin"
chmod +x "$OUT/bin/ffmpeg" "$OUT/bin/ffprobe"

echo "== filee"
mkdir -p "$OUT/filee"
# the release also carries install.sh/uninstall.sh (system-wide installer): never unpacked, never run
tar -xzf "$(fetch "$FILEE_URL" $FILEE_SHA)" -C "$OUT/filee" --strip-components 1 --exclude '*/install.sh' --exclude '*/uninstall.sh'
[ -x "$OUT/filee/Filee.app/Contents/MacOS/filee-cli" ] || { echo "filee archive is not what was expected" >&2; exit 1; }
# filee.portable = "keep settings, logs and engines in a data/ folder beside me": inside the signed (and often read-only) app package that cannot work
# ("Filee cannot write to its portable data folder"). Without it filee uses the normal user profile.
rm -f "$OUT/filee/filee.portable"

echo "== Python 3.12 (python-build-standalone)"
tar -xzf "$(fetch "$PY_URL" $PY_SHA)" -C "$OUT"   # -> $OUT/python
PY="$OUT/python/bin/python3.12"
[ -x "$PY" ] || { echo "python archive is not what was expected" >&2; exit 1; }
REQ=(-r "$SRC/requirements.photo.lock.txt" $ONNXRUNTIME)
[ "$VARIANT" = full ] && REQ+=(-r "$SRC/requirements.video.lock.txt" $TORCH)
# pip installs INTO the standalone Python (a venv is not relocatable); binary wheels only, no build step, no cache
"$PY" -I -m pip install --no-cache-dir --disable-pip-version-check --only-binary=:all: "${REQ[@]}"

echo "== smart-rembg scripts + models"
cp "$SRC/smart-rembg" "$SRC/requirements.photo.lock.txt" "$SRC/requirements.video.lock.txt" "$OUT/smart-rembg/"
cp -R "$SRC/smart_rembg" "$OUT/smart-rembg/smart_rembg"
cp "$(fetch "$BIREFNET_URL" $BIREFNET_SHA)" "$OUT/smart-rembg/models/BiRefNet-general.onnx"
if [ "$VARIANT" = full ]; then
  mkdir -p "$OUT/smart-rembg/models/matanyone" "$OUT/smart-rembg/vendor/MatAnyone"
  cp "$(fetch "$MAT_W_URL" $MAT_W_SHA)" "$OUT/smart-rembg/models/matanyone/model.safetensors"
  cp "$(fetch "$MAT_C_URL" $MAT_C_SHA)" "$OUT/smart-rembg/models/matanyone/config.json"
  # MatAnyone (S-Lab License 1.0, non-commercial): the same 58 files at the same commit as the app's Setup, not the 70 MB repo
  CFG="$CACHE/matanyone-$MAT_COMMIT.curl"; : > "$CFG"
  while read -r f; do printf 'url = "https://raw.githubusercontent.com/pq-yang/MatAnyone/%s/%s"\noutput = "%s/smart-rembg/vendor/MatAnyone/%s"\n' "$MAT_COMMIT" "$f" "$OUT" "$f" >> "$CFG"; done < "$ROOT/scripts/matanyone-files.txt"
  curl -fL -sS --retry 3 --connect-timeout 20 --create-dirs -K "$CFG"
fi

echo "== trim the bloat (bytecode, tests, docs, headers, pip's cache, the parts of Python nobody here uses)"
SITE="$OUT/python/lib/python3.12/site-packages"
find "$OUT/python" "$OUT/smart-rembg" -type d -name __pycache__ -prune -exec rm -rf {} +
find "$OUT/python" "$OUT/smart-rembg" -name '*.pyc' -delete
find "$SITE" -type d \( -name tests -o -name docs \) -prune -exec rm -rf {} +
find "$SITE" \( -name '*.h' -o -name '*.hpp' -o -name '*.cuh' \) -delete
# (torch/bin stays: `import torch` needs torch_shm_manager from it)
rm -rf "$SITE/torch/include" "$SITE/torch/share" "$SITE/numpy/_core/include" "$SITE/pip/_vendor/distlib/"*.exe
cd "$OUT/python"
rm -rf include share lib/pkgconfig lib/tcl* lib/tk* lib/itcl* lib/thread* lib/libtcl* lib/libtk* \
  lib/python3.12/test lib/python3.12/idlelib lib/python3.12/tkinter lib/python3.12/turtledemo lib/python3.12/ensurepip \
  lib/python3.12/config-3.12-darwin lib/python3.12/lib-dynload/_tkinter*
# entry-point scripts carry an absolute shebang of THIS machine: only the interpreter stays
find bin -mindepth 1 ! -name 'python3.12' ! -name 'python3' ! -name 'python' -delete
cd "$ROOT"
find "$OUT" -name .DS_Store -delete

echo "== smoke test (the bundled Python alone, no system Python on PATH)"
# -B and a throw-away NUMBA_CACHE_DIR (pymatting's jitted functions would cache next to their sources): importing must not put anything back into the
# package we just trimmed; the app keeps its bytecode and numba caches in app data
NC="$(mktemp -d)"; trap 'rm -rf "$NC"' EXIT
env -i PATH=/usr/bin:/bin NUMBA_CACHE_DIR="$NC" "$PY" -I -B -c "import onnxruntime, cv2, numpy, scipy, numba, pymatting, PIL; print('photo packages import')"
[ "$VARIANT" = full ] && env -i PATH=/usr/bin:/bin NUMBA_CACHE_DIR="$NC" "$PY" -I -B -c "import torch, omegaconf, safetensors; print('torch', torch.__version__)"
# nothing but the (read-only) package: if a __pycache__ is back, the build is wrong
LEFT="$(find "$OUT" \( -name __pycache__ -o -name '*.pyc' \) | head -5)"
[ -z "$LEFT" ] || { echo "bytecode found in the package:" >&2; echo "$LEFT" >&2; exit 1; }

"$PY" -I -B "$ROOT/scripts/make-manifest.py" "$OUT" "$VARIANT" "$VERSION"
du -sh "$OUT" | sed 's/^/bundled runtime: /'
