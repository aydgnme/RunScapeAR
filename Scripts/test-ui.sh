#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# An explicit simulator ID is useful locally. CI uses the first available iPhone.
TEST_DEVICE_ID="${TEST_DEVICE_ID:-$(xcrun simctl list devices available --json | python3 -c '
import json, sys
for devices in json.load(sys.stdin)["devices"].values():
    for device in devices:
        if device.get("isAvailable") and device["name"].startswith("iPhone"):
            print(device["udid"])
            sys.exit(0)
raise SystemExit("No available iPhone simulator was found")
')}"

mkdir -p "$ROOT_DIR/TestResults"
RESULT_BUNDLE_PATH="$ROOT_DIR/TestResults/MVP-$(date +%Y%m%d-%H%M%S).xcresult"

xcodebuild \
    -project Apps/RunScapeAR/RunScapeAR.xcodeproj \
    -scheme RunScapeAR \
    -destination "platform=iOS Simulator,id=$TEST_DEVICE_ID" \
    -parallel-testing-enabled NO \
    -resultBundlePath "$RESULT_BUNDLE_PATH" \
    CODE_SIGNING_ALLOWED=NO \
    test
