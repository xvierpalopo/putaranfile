#!/bin/bash
# Packs a .dmg with hdiutil (built into macOS, no Xcode): PutaranFile.app, a link to /Applications and "Install Quick Action.command".
#   scripts/make-dmg.sh [<output.dmg>] [standard|full|none]
#   standard (default) = app + the runtime for conversion, compression and Remove BG for photos        -> PutaranFile-macOS-arm64.dmg
#   full               = standard + PyTorch (MPS) + MatAnyone for Remove BG for video                    -> PutaranFile-macOS-arm64-Full.dmg
#   none               = the small developer build: First-Run Setup downloads the runtime (what v0.2.0 shipped)
# PUTARANFILE_BUNDLED_DIR reuses a folder already made by scripts/bundle-runtime.sh. PUTARANFILE_VERSION / PUTARANFILE_BUILD go to bundle.sh.
# The image is LZFSE-compressed (ULFO). GitHub Releases takes files below 2 GiB: the caller checks the size (this script prints it).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VARIANT="${2:-standard}"
case "$VARIANT" in standard|full|none) ;; *) echo "variant must be standard, full or none" >&2; exit 2 ;; esac
DEFAULT="PutaranFile-macOS-arm64.dmg"; [ "$VARIANT" = full ] && DEFAULT="PutaranFile-macOS-arm64-Full.dmg"
DMG="${1:-$ROOT/dist/$DEFAULT}"
case "$DMG" in *.dmg) ;; *) echo "output must end in .dmg: $DMG" >&2; exit 2 ;; esac
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/putaranfile-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

if [ "$VARIANT" != none ] && [ -z "${PUTARANFILE_BUNDLED_DIR:-}" ]; then
  "$ROOT/scripts/bundle-runtime.sh" "$STAGE/runtime" "$VARIANT"
  export PUTARANFILE_BUNDLED_DIR="$STAGE/runtime"
elif [ "$VARIANT" = none ]; then
  unset PUTARANFILE_BUNDLED_DIR
fi
mkdir "$STAGE/image"
PUTARANFILE_REGISTER=0 "$ROOT/scripts/bundle.sh" "$STAGE/image/PutaranFile.app"
rm -rf "$STAGE/runtime"   # it now lives inside the app: free the disk before the image is made
ln -s /Applications "$STAGE/image/Applications"
# the installer only touches ~/Library/Services, so it runs from the mounted image as is
cp "$ROOT/scripts/install-quick-action.sh" "$STAGE/image/Install Quick Action.command"
chmod +x "$STAGE/image/Install Quick Action.command"

mkdir -p "$(dirname "$DMG")"
[ -f "$DMG" ] && rm "$DMG"
hdiutil create -volname "PutaranFile" -srcfolder "$STAGE/image" -fs HFS+ -format ULFO -ov "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null
echo "built $DMG ($(stat -f%z "$DMG") bytes, $(du -h "$DMG" | cut -f1))"
