#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

bundle="$PWD/build/Install/Keep Mac Awake.app"
mkdir -p "$bundle/Contents/MacOS"
xcrun swiftc -swift-version 5 -O -target arm64-apple-macos27.0 \
    App.swift AwakeTimerView.swift DurationRuler.swift Power.swift ClosedLid.swift -o "$bundle/Contents/MacOS/KeepMacAwake"
cp AppInfo.plist "$bundle/Contents/Info.plist"
/usr/bin/plutil -lint "$bundle/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --deep --strict "$bundle"
