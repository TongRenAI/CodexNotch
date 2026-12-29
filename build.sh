#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/CodexNotchBuild.XXXXXXXX")"
trap '/bin/rm -rf -- "$work"' EXIT
cache="${SWIFT_MODULECACHE_PATH:-$work/cache}"
app="$work/CodexNotch.app"
out="${BUILD_OUTPUT_DIR:-$PWD}/CodexNotch.app"
/bin/mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/AppIcon.iconset" "$cache"
/usr/bin/ditto Assets "$app/Contents/Resources/Fireworks"
/usr/bin/ditto Resources "$app/Contents/Resources"
/bin/cp LICENSE "$app/Contents/Resources/LICENSE"
/bin/cp Info.plist "$app/Contents/Info.plist"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
if [[ -n "${ICON_FILE:-}" ]]; then
    /bin/cp "$ICON_FILE" "$app/Contents/Resources/AppIcon.icns"
else
    /usr/bin/xcrun swiftc -module-cache-path "$cache" Tools/Icon.swift -o "$work/makeicon"
    "$work/makeicon" "$work/AppIcon.iconset"
    /usr/bin/iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
fi
/usr/bin/xcrun swiftc -O -swift-version 5 -module-cache-path "$cache" -target "$(uname -m)-apple-macosx13.0" \
    -file-prefix-map "$PWD=." -debug-prefix-map "$PWD=." Sources/*.swift -o "$app/Contents/MacOS/CodexNotch" -lsqlite3
/bin/mkdir -p "$app/Contents/Helpers"
helper="$app/Contents/Helpers/NotchRecovery"
/usr/bin/xcrun swiftc -O -swift-version 5 -module-cache-path "$cache" -target "$(uname -m)-apple-macosx13.0" \
    -file-prefix-map "$PWD=." -debug-prefix-map "$PWD=." Sources/Recovery.swift Tools/RecoveryHelper.swift -o "$helper"
/usr/bin/codesign --force --sign - --timestamp=none "$helper"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --deep --strict "$app"
if [[ -e "$out" ]]; then
  if [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$out/Contents/Info.plist")" != io.github.codexnotch.app ]]; then
    echo 'Build stopped. The output path belongs to a different app.' >&2
    exit 1
  fi
  /bin/mv "$out" "$work/previous.app"
fi
/bin/mv "$app" "$out" || { if [[ -d "$work/previous.app" ]]; then /bin/mv "$work/previous.app" "$out"; fi; exit 1; }
echo "$out"
