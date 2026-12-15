#!/bin/bash
set -euo pipefail
export NOTCH_FIXTURE_LANGUAGE=zh-Hans
cd "$(dirname "$0")"
work="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/CodexNotchIndicators.XXXXXXXX")"
trap '/bin/rm -rf -- "$work"' EXIT
compiler=(/usr/bin/xcrun swiftc -D NOTCH_FIXTURES -swift-version 5 -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}")
sources=(Sources/{Language,Models,IndicatorMotion,QuotaSnapshot,CompletionEffect,ResetFeed,Geometry,Paint,MessageLight,Controls,RecentView,EffectShelf,ReminderView,IslandView}.swift)
if [[ $# -gt 0 && -e "$1" ]]; then
    echo '请指定尚不存在的预览目录，避免覆盖已有文件。' >&2
    exit 1
fi
"${compiler[@]}" "${sources[@]}" Tests/{WaitingScenario,LightScenario,IndicatorPlayback,LightPlayback}.swift -o "$work/indicator-check"
"$work/indicator-check" "$work/samples.csv" "$work/waiting.csv" "$work/lights.csv"
if [[ $# -gt 0 ]]; then
    "${compiler[@]}" -O "${sources[@]}" Tests/{WaitingScenario,LightScenario}.swift Tools/IndicatorPreview.swift -o "$work/replay"
    "$work/replay" "$work/samples.csv" "$1"
    "${compiler[@]}" -parse-as-library Tests/VideoProbe.swift -o "$work/decode"
    "$work/replay" "$work/waiting.csv" "$1" --waiting
    "$work/replay" "$work/lights.csv" "$1" --lights
    "$work/decode" "$1/indicators.mp4" "$1/waiting.mp4" "$1/lights.mp4"
fi
