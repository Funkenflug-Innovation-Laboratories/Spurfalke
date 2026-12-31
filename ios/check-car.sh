#!/bin/bash
# CAR release check. Build unsigned for hardware and test on a new simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
out="$PWD/ios/build/car"
mkdir -p "$out"
test -s ios/Resources/austria.tunnels.json
test -s ios/Resources/austria.roads.bin
for asset in austria.limits austria.addr austria.lanes.bin; do
    test -s "app/src/main/assets/$asset" || { echo "Fehlende Kartendatei: $asset" >&2; exit 1; }
done
swift test --package-path ios
xcodebuild -quiet -project ios/Spurfalke.xcodeproj -scheme Spurfalke \
    -destination 'generic/platform=iOS' -configuration Release \
    -derivedDataPath "$out" CODE_SIGNING_ALLOWED=NO build
app="$out/Build/Products/Release-iphoneos/Spurfalke.app"
plist="$app/Info.plist"
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = 1.0.3
test "$(plutil -extract CFBundleVersion raw "$plist")" = 26
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = at.mlautner.spurfalke.ios
test "$(plutil -extract CFBundleDisplayName raw "$plist")" = "Spurfalke CAR"
test "$(plutil -extract UIBackgroundModes.0 raw "$plist")" = location
test -n "$(plutil -extract NSLocationWhenInUseUsageDescription raw "$plist")"
test -n "$(plutil -extract NSBluetoothAlwaysUsageDescription raw "$plist")"
test -n "$(plutil -extract NSMotionUsageDescription raw "$plist")"
test -n "$(plutil -extract NSLocalNetworkUsageDescription raw "$plist")"
test "$(xcrun lipo -archs "$app/Spurfalke")" = arm64
cmp vehicles/catalog.json "$app/catalog.json"
cmp app/src/main/assets/austria.limits "$app/austria.limits"
cmp app/src/main/assets/austria.addr "$app/austria.addr"
cmp app/src/main/assets/austria.lanes.bin "$app/austria.lanes.bin"
cmp ios/Resources/austria.tunnels.json "$app/austria.tunnels.json"
cmp ios/Resources/austria.roads.bin "$app/austria.roads.bin"
echo "CAR $(plutil -extract CFBundleShortVersionString raw "$plist") ($(plutil -extract CFBundleVersion raw "$plist")) · iPhoneOS arm64"
if [[ "${1:-}" != --device-only ]]; then bash ios/check-ui.sh CAR; fi
