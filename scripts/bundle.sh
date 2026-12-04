#!/bin/bash
# Builds PutaranFile.app (no Xcode needed): swift build -c release -> bundle -> ad-hoc codesign.
# Usage: scripts/bundle.sh [<output.app>]      default output: dist/PutaranFile.app
# PUTARANFILE_VERSION (default 0.1.0) and PUTARANFILE_BUILD (default 1) set the version shown in Finder.
#
# The app is portable and, when PUTARANFILE_BUNDLED_DIR points at a folder made by scripts/bundle-runtime.sh, self-sufficient: that folder
# (filee, static ffmpeg, Python 3.12 + packages, BiRefNet, and for the full variant PyTorch + MatAnyone) becomes Contents/Resources/bundled.
# Without it the app carries only the small Python scripts (Contents/Resources/smart-rembg) and First-Run Setup downloads the rest into
# ~/Library/Application Support/PutaranFile (a developer build). No path of the build machine is written into the bundle.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${PUTARANFILE_VERSION:-0.1.0}"
BUILD="${PUTARANFILE_BUILD:-1}"
APP="${1:-$ROOT/dist/PutaranFile.app}"
case "$APP" in *.app) ;; *) echo "output must end in .app: $APP" >&2; exit 2 ;; esac
SRC="$ROOT/tools/smart-rembg"
[ -x "$SRC/smart-rembg" ] && [ -d "$SRC/smart_rembg" ] && [ -f "$SRC/requirements.photo.lock.txt" ] && [ -f "$SRC/requirements.video.lock.txt" ] || { echo "missing sidecar scripts in $SRC" >&2; exit 1; }

cd "$ROOT"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/PutaranFile"

[ -d "$APP" ] && rm -r "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PutaranFile"
if [ -n "${PUTARANFILE_BUNDLED_DIR:-}" ]; then
  [ -f "$PUTARANFILE_BUNDLED_DIR/manifest.json" ] || { echo "not a bundled runtime: $PUTARANFILE_BUNDLED_DIR" >&2; exit 1; }
  # the scripts are already inside it (smart-rembg/); ditto keeps symlinks and modes, and leaves quarantine/extended attributes behind
  ditto --norsrc --noextattr --noqtn "$PUTARANFILE_BUNDLED_DIR" "$APP/Contents/Resources/bundled"
  # Filee.app arrives ad-hoc signed by its authors and stays byte-identical (the manifest and the duplicate check rely on that); the outer seal accepts it as is
else
  mkdir -p "$APP/Contents/Resources/smart-rembg"
  # sidecar scripts only (no .venv, models, vendor, out, caches)
  cp "$SRC/smart-rembg" "$SRC/requirements.photo.lock.txt" "$SRC/requirements.video.lock.txt" "$APP/Contents/Resources/smart-rembg/"
  cp -R "$SRC/smart_rembg" "$APP/Contents/Resources/smart-rembg/smart_rembg"
  find "$APP/Contents/Resources/smart-rembg" \( -name __pycache__ -o -name '*.pyc' \) -prune -exec rm -rf {} +
fi
# the logo: AppIcon.icns is the Dock/Finder icon, logo.png the sidebar header and the About card (rebuild both with scripts/make-macos-icons.sh)
for f in AppIcon.icns logo.png; do
  [ -f "$ROOT/assets/macos/$f" ] || { echo "missing assets/macos/$f: run scripts/make-macos-icons.sh" >&2; exit 1; }
  cp "$ROOT/assets/macos/$f" "$APP/Contents/Resources/$f"
done
for f in LICENSE THIRD-PARTY-NOTICES.md; do if [ -f "$ROOT/$f" ]; then cp "$ROOT/$f" "$APP/Contents/Resources/$f"; fi; done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>PutaranFile</string>
  <key>CFBundleDisplayName</key><string>PutaranFile</string>
  <key>CFBundleIdentifier</key><string>app.putaranfile</string>
  <key>CFBundleExecutable</key><string>PutaranFile</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>PutaranFile membaca file yang sedang terpilih di Finder untuk membuka Donut dengan pintasan keyboard atau klik tengah/kanan. Tidak ada yang diubah di Finder.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>app.putaranfile.removebg</string>
    <key>CFBundleURLSchemes</key><array><string>putaranfile</string></array>
  </dict></array>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
# Register with LaunchServices so `open -b app.putaranfile` finds this copy (the Quick Action relies on it). A throw-away build (.dmg
# staging, CI, tests) sets PUTARANFILE_REGISTER=0: two registered paths for one bundle id make `open -b` ambiguous.
if [ "${PUTARANFILE_REGISTER:-1}" != "0" ]; then
  LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$LSR" -f "$APP" >/dev/null 2>&1 || true
  # a Filee.app sitting in a dev checkout's tools/ gets registered as a Services provider ("Convert with Filee") that would start
  # its GUI (with its own Option+drag Donut); we only ever run its CLI, so keep it unregistered
  if [ -d "$ROOT/tools/filee/Filee.app" ]; then "$LSR" -u "$ROOT/tools/filee/Filee.app" >/dev/null 2>&1 || true; fi
  /System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true
fi
echo "built $APP"
