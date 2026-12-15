#!/bin/bash
set -euo pipefail
export NOTCH_FIXTURE_LANGUAGE=zh-Hans
cd "$(dirname "$0")"
work="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/CodexNotchPreview.XXXXXXXX")"
trap '/bin/rm -rf -- "$work"' EXIT
/usr/bin/xcrun swiftc -D NOTCH_FIXTURES -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}" \
   Sources/{Language,Models,IndicatorMotion,QuotaSnapshot,CompletionEffect,ResetFeed,Geometry,Paint,MessageLight,Controls,RecentView,EffectShelf,ReminderView,IslandView}.swift Tests/Preview.swift -o "$work/preview"
"$work/preview" "${1:-$PWD/Previews}"
