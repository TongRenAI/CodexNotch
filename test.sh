#!/bin/bash
set -euo pipefail
export NOTCH_FIXTURE_LANGUAGE=zh-Hans
cd "$(dirname "$0")"
work="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/CodexNotchTests.XXXXXXXX")"
trap '/bin/rm -rf -- "$work"' EXIT
/usr/bin/xcrun swiftc -swift-version 5 -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}" \
    Sources/Recovery.swift Tests/RecoveryTests.swift -o "$work/recovery"
"$work/recovery"
/usr/bin/xcrun swiftc -D NOTCH_FIXTURES -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}" \
    Sources/{Language,Models,SessionStore,Waiting,SidebarReadState,QuotaClient,QuotaSnapshot,Geometry}.swift Tests/ModelTests.swift -lsqlite3 -o "$work/check"
"$work/check"
/usr/bin/xcrun swiftc -D NOTCH_FIXTURES -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}" \
    Sources/{Language,Models,SessionStore,Waiting,SidebarReadState,IndicatorMotion,QuotaSnapshot}.swift Tests/WaitingTests.swift -lsqlite3 -o "$work/waiting"
"$work/waiting"
/usr/bin/xcrun swiftc -D NOTCH_FIXTURES -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}" \
    Sources/{Language,Models,SessionStore,Waiting,SidebarReadState,Completion,SSHActivity,FireworkScene}.swift Tests/CompletionTests.swift -lsqlite3 -o "$work/completions"
"$work/completions"
mkdir -p "$work/handoff"
python3 -B Tests/HandoffTests.py "$work/handoff"
/usr/bin/xcrun swiftc -D NOTCH_FIXTURES -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}" \
    Sources/{Language,Models,CompletionEffect,IndicatorMotion,QuotaSnapshot,ResetFeed}.swift Tests/ReminderTests.swift -o "$work/reminders"
"$work/reminders" "$work/handoff/notch-v1.json" "$@"
/usr/bin/xcrun swiftc -D NOTCH_FIXTURES -swift-version 5 -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/cache}" \
    Sources/{Language,Models,QuotaSnapshot,ResetFeed,Notifications}.swift Tests/NotificationTests.swift -o "$work/alerts"
"$work/alerts"
NOTCH_FIXTURE_LANGUAGE=en "$work/alerts"
