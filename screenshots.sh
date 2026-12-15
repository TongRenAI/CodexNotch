#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/CodexNotchScreens.XXXXXXXX")"
out="${1:-$PWD/Docs}"
trap '/bin/rm -rf -- "$work"' EXIT
/usr/bin/xcrun swiftc -swift-version 5 -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}" \
    Sources/{Language,Models,IndicatorMotion,QuotaSnapshot,CompletionEffect,ResetFeed,Geometry,Paint,MessageLight,Controls,RecentView,EffectShelf,ReminderView,IslandView}.swift \
    Tools/Screenshots.swift -o "$work/gallery"
"$work/gallery" "$out" en -AppleLanguages '(en)'
"$work/gallery" "$out" zh -AppleLanguages '(zh-Hans)'
