#!/bin/bash
# Use a disposable simulator for the UI tests. Leave all pre-existing devices untouched.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[[ "${1:-CAR}" == CAR ]] || { echo "Usage: bash ios/check-ui.sh CAR" >&2; exit 2; }
edition=CAR
target=Spurfalke
bundle=at.mlautner.spurfalke.ios
out="$PWD/ios/build/ui"
mkdir -p "$out"
source ios/temporary-iphone.sh
create_test_iphone "UI $edition"
device=$test_device
# Start iOS while Xcode builds. Wait for the home screen before installing.
xcrun simctl boot "$device"
args=(-project ios/Spurfalke.xcodeproj -scheme Spurfalke -destination "id=$device"
      -derivedDataPath "$out" -parallel-testing-enabled NO)
xcodebuild -quiet "${args[@]}" COPY_PHASE_STRIP=NO build-for-testing
# In CI, fuel and profile changes run in a separate simulator. A local run
# exercises all five cases, including the transitions between them.
expected=5
case "${SF_UI_SUITE:-all}" in
    all) ;;
    Fahrten) args+=(-skip-testing:SpurfalkeUITests/JournalUITests/testTankbuch); expected=4 ;;
    Tankbuch) args+=(-only-testing:SpurfalkeUITests/JournalUITests/testTankbuch); expected=1 ;;
    *) echo "Unbekannte Testsuite" >&2; exit 2 ;;
esac
xcrun simctl bootstatus "$device" -b
app="$out/Build/Products/Debug-iphonesimulator/$target.app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = "$bundle"
xcrun simctl install "$device" "$app"
xcrun simctl privacy "$device" grant location "$bundle"
xcrun simctl location "$device" start --speed=12 --interval=1 47.0700,15.4200 47.2000,15.4200
# Drive Core Location from the test host. The app runs without a test GPS provider.
xcodebuild "${args[@]}" test-without-building | tee "$out/ui.log" | while IFS= read -r line; do
    printf '%s\n' "$line"
    case "$line" in
        *SF-GPS-PAUSE*) xcrun simctl location "$device" clear ;;
        *SF-GPS-RESUME*) xcrun simctl location "$device" start --speed=12 --interval=1 47.1000,15.4200 47.2000,15.4200 ;;
    esac
done
grep -Eq "Executed $expected tests?, with 0 (unexpected )?failures" "$out/ui.log"
if grep -E 'Test Case .* skipped ' "$out/ui.log"; then exit 1; fi
