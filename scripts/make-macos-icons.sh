#!/bin/bash
# Builds the macOS icon files from the master logo: assets/macos/AppIcon.icns (every size macOS asks for) and assets/macos/logo.png.
# Usage: scripts/make-macos-icons.sh [master.png]     default master: assets/PutaranFile-icon.png
# Only sips, iconutil and swiftc (all part of macOS / the Command Line Tools). Writes inside assets/macos and a temp folder only.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MASTER="${1:-$ROOT/assets/PutaranFile-icon.png}"
OUT="$ROOT/assets/macos"
[ -f "$MASTER" ] || { echo "master logo not found: $MASTER" >&2; exit 1; }
TMP="$(mktemp -d)"; trap 'rm -r "$TMP"' EXIT

swiftc -O "$ROOT/scripts/make-macos-icons.swift" -o "$TMP/mkicons"
"$TMP/mkicons" "$MASTER" "$OUT"

SET="$TMP/AppIcon.iconset"; mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$OUT/AppIcon-1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$OUT/AppIcon-1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$OUT/AppIcon.icns"
echo "built $OUT/AppIcon.icns ($(wc -c < "$OUT/AppIcon.icns" | tr -d ' ') bytes), $OUT/logo.png"
