#!/bin/bash
set -euo pipefail
export NOTCH_FIXTURE_LANGUAGE=zh-Hans
cd "$(dirname "$0")"
work="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/CodexNotchFireworks.XXXXXXXX")"
trap '/bin/rm -rf -- "$work"' EXIT
cache="${SWIFT_MODULECACHE_PATH:-$work/cache}"
compiler=(/usr/bin/xcrun swiftc -D NOTCH_FIXTURES -O -swift-version 5 -module-cache-path "$cache")
graphics=(Sources/{Language,Moon,FireworkScene,CompletionEffect,DivineSword,MythicRenderer,FireworkRenderer}.swift)
"${compiler[@]}" "${graphics[@]}" Tools/FireworksPreview.swift -o "$work/preview"
if [[ $# -gt 0 ]]; then
    destination="$1"
    if [[ -e "$destination" ]]; then
        echo '请指定尚不存在的预览目录，避免覆盖已有文件。' >&2
        exit 1
    fi
    "${compiler[@]}" -parse-as-library Tests/VideoProbe.swift -o "$work/decode"
else
    destination="$work/stills"
fi
for style in fireworks aurora orbit blossom lycoris sakura sword convergence thunder landscape rainbow; do
    echo "Rendering $style"
    out="$destination"
    if [[ "$style" != fireworks ]]; then out="$destination/$style"; fi
    if [[ $# -gt 0 ]]; then
        "$work/preview" Assets "$out" "--$style" --thumbnail --movie
        "$work/decode" "$out/$style.mp4"
    else
        "$work/preview" Assets "$out" "--$style" --thumbnail
    fi
    "$work/preview" Assets "$work/portrait/$style" "--$style" --portrait
done
"${compiler[@]}" "${graphics[@]}" Sources/{Models,SessionStore,Waiting,SidebarReadState,Completion,FireworksPlayer}.swift \
    Tests/FireworkPlayback.swift -o "$work/playback" -lsqlite3
for style in fireworks aurora orbit blossom lycoris sakura sword convergence thunder landscape rainbow random; do
    "$work/playback" Assets "$style"
done
