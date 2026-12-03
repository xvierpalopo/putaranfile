#!/bin/bash
# Packs dist/PutaranFile-macOS-arm64.dmg with hdiutil (built into macOS, no Xcode): PutaranFile.app, a link to /Applications and
# "Install Quick Action.command". The AI models and Python engine are NOT inside: First-Run Setup downloads them (keeps the .dmg small).
# Usage: scripts/make-dmg.sh [<output.dmg>]      PUTARANFILE_VERSION / PUTARANFILE_BUILD are passed on to bundle.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DMG="${1:-$ROOT/dist/PutaranFile-macOS-arm64.dmg}"
case "$DMG" in *.dmg) ;; *) echo "output must end in .dmg: $DMG" >&2; exit 2 ;; esac
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/putaranfile-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

PUTARANFILE_REGISTER=0 "$ROOT/scripts/bundle.sh" "$STAGE/PutaranFile.app"
ln -s /Applications "$STAGE/Applications"
# the installer only touches ~/Library/Services, so it runs from the mounted image as is
cp "$ROOT/scripts/install-quick-action.sh" "$STAGE/Install Quick Action.command"
chmod +x "$STAGE/Install Quick Action.command"

mkdir -p "$(dirname "$DMG")"
[ -f "$DMG" ] && rm "$DMG"
hdiutil create -volname "PutaranFile" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null
echo "built $DMG ($(du -h "$DMG" | cut -f1))"
