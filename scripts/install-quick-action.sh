#!/bin/bash
# Finder > right click > Quick Actions > "Remove BG Pro" (photos and videos). Installs a small Automator workflow in
# ~/Library/Services that hands the selected files to PutaranFile (`open -b app.putaranfile <files>`).
# Why a workflow: Finder's Quick Actions submenu lists workflows, not plain app services (verified on macOS 14). The app has no NSServices of its own: two entries with one title was the M3 ambiguity.
# Usage: scripts/install-quick-action.sh [--uninstall]
set -euo pipefail
NAME="Remove BG Pro"
DIR="$HOME/Library/Services/$NAME.workflow"
PBS=/System/Library/CoreServices/pbs

if [ "${1:-}" = "--uninstall" ]; then
  [ -d "$DIR" ] && rm -r "$DIR"
  $PBS -update >/dev/null 2>&1 || true
  echo "removed $DIR"; exit 0
fi

# The shell action gets the selected files as arguments and hands them to PutaranFile the way Finder's "Open With" does:
# `open -b <bundle id>` finds the app wherever it is installed, starts it if it is not running (cold start) or delivers
# the files to the running one, and passes every path through untouched: no URL-encoding, no perl, so spaces, quotes,
# parentheses, #, %, & and accents are all safe (verified with automator, docs/HANDOFF.md). PutaranFile validates the files again.
read -r -d '' SCRIPT <<'SH' || true
[ "$#" -gt 0 ] || exit 0
exec /usr/bin/open -g -b app.putaranfile "$@"
SH
# XML-escape it for the plist
SCRIPT_XML=$(printf '%s' "$SCRIPT" | /usr/bin/sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')

[ -d "$DIR" ] && rm -r "$DIR"
mkdir -p "$DIR/Contents"
cat > "$DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>NSServices</key><array><dict>
    <key>NSMenuItem</key><dict><key>default</key><string>$NAME</string></dict>
    <key>NSMessage</key><string>runWorkflowAsService</string>
    <key>NSRequiredContext</key><dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
    <key>NSSendFileTypes</key><array><string>public.image</string><string>public.movie</string></array>
  </dict></array>
</dict></plist>
PLIST
cat > "$DIR/Contents/document.wflow" <<WFLOW
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>AMApplicationBuild</key><string>523</string>
  <key>AMApplicationVersion</key><string>2.10</string>
  <key>AMDocumentVersion</key><string>2</string>
  <key>actions</key><array><dict><key>action</key><dict>
    <key>AMAccepts</key><dict><key>Container</key><string>List</string><key>Optional</key><true/><key>Types</key><array><string>com.apple.cocoa.string</string></array></dict>
    <key>AMActionVersion</key><string>2.0.3</string>
    <key>AMApplication</key><array><string>Automator</string></array>
    <key>AMParameterProperties</key><dict><key>COMMAND_STRING</key><dict/><key>CheckedForUserDefaultShell</key><dict/><key>inputMethod</key><dict/><key>shell</key><dict/><key>source</key><dict/></dict>
    <key>AMProvides</key><dict><key>Container</key><string>List</string><key>Types</key><array><string>com.apple.cocoa.string</string></array></dict>
    <key>ActionBundlePath</key><string>/System/Library/Automator/Run Shell Script.action</string>
    <key>ActionName</key><string>Run Shell Script</string>
    <key>ActionParameters</key><dict>
      <key>COMMAND_STRING</key><string>$SCRIPT_XML</string>
      <key>CheckedForUserDefaultShell</key><true/>
      <key>inputMethod</key><integer>1</integer>
      <key>shell</key><string>/bin/zsh</string>
      <key>source</key><string></string>
    </dict>
    <key>BundleIdentifier</key><string>com.apple.RunShellScript</string>
    <key>CFBundleVersion</key><string>2.0.3</string>
    <key>CanShowSelectedItemsWhenRun</key><false/>
    <key>CanShowWhenRun</key><true/>
    <key>Category</key><array><string>AMCategoryUtilities</string></array>
    <key>Class Name</key><string>RunShellScriptAction</string>
    <key>InputUUID</key><string>$(uuidgen)</string>
    <key>Keywords</key><array><string>Shell</string><string>Script</string></array>
    <key>OutputUUID</key><string>$(uuidgen)</string>
    <key>UUID</key><string>$(uuidgen)</string>
    <key>UnlocalizedApplications</key><array><string>Automator</string></array>
    <key>arguments</key><dict/>
    <key>isViewVisible</key><integer>1</integer>
  </dict></dict></array>
  <key>connectors</key><dict/>
  <key>workflowMetaData</key><dict>
    <key>serviceInputTypeIdentifier</key><string>com.apple.Automator.fileSystemObject</string>
    <key>serviceOutputTypeIdentifier</key><string>com.apple.Automator.nothing</string>
    <key>serviceProcessesInput</key><integer>0</integer>
    <key>workflowTypeIdentifier</key><string>com.apple.Automator.quickAction</string>
  </dict>
</dict></plist>
WFLOW
plutil -lint "$DIR/Contents/Info.plist" "$DIR/Contents/document.wflow" >/dev/null
# a workflow dropped in by hand starts switched off: enable it for the context menu and the Services menu
defaults write pbs NSServicesStatus -dict-add "\"(null) - $NAME - runWorkflowAsService\"" \
  '{ "enabled_context_menu" = 1; "enabled_services_menu" = 1; "presentation_modes" = { ContextMenu = 1; FinderPreview = 1; ServicesMenu = 1; TouchBar = 1; }; }'
$PBS -update >/dev/null 2>&1 || true
echo "installed $DIR"
echo "Finder: right click a photo/video > Services > $NAME. To list it under Quick Actions as well, open Quick Actions > Customize…"
echo "(System Settings > Extensions > Finder) and switch \"$NAME\" on: macOS 14 keeps that switch per user and it cannot be set from a script."
