#!/bin/bash
# Sourced by the simulator checks. Only remove the device created in this process.
create_test_iphone() {
    local runtime model
    read -r runtime model < <(xcrun simctl list devices available -j | python3 -c '
import json, os, sys
wanted = os.environ.get("SF_PHONE_NAME")
phones = [(r, d["deviceTypeIdentifier"]) for r, ds in json.load(sys.stdin)["devices"].items()
          if "iOS-" in r for d in ds if d["name"].startswith("iPhone")
          and (not wanted or d["name"] == wanted)]
if not phones:
    sys.exit("Kein passender iPhone-Simulator verfügbar.")
print(*phones[-1])')
    test_device=$(xcrun simctl create "Spurfalke $1 $$" "$model" "$runtime")
    [[ "$test_device" =~ ^[[:xdigit:]-]{36}$ ]] || return 1
    readonly test_device
    trap remove_test_iphone EXIT
}

remove_test_iphone() {
    xcrun simctl shutdown "$test_device" >/dev/null 2>&1 || true
    xcrun simctl delete "$test_device"
}
