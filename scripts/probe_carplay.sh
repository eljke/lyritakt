#!/usr/bin/env bash
set -eu
udid=$(cat build/logs/simulator.txt)
echo "iOS runtime $IOS_RUNTIME"
echo "CarPlay Simulator installations"
find /Applications "$DEVELOPER_DIR/Applications" -name 'CarPlay Simulator.app' -prune -print 2>/dev/null || true
# Record only the number of connected devices, never hardware identifiers
if xcrun devicectl list devices --json-output "$RUNNER_TEMP/connected.json" >/dev/null; then
python3 - "$RUNNER_TEMP/connected.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as source:
    devices = json.load(source)["result"]["devices"]
print("Connected iPhones:", sum(d.get("hardwareProperties", {}).get("deviceType") == "iPhone" for d in devices))
PY
else
    echo "Connected hardware inventory unavailable"
fi
if [[ "$IOS_RUNTIME" != 26-* ]]; then
    echo "BLOCKED: iOS 27 CarPlay Simulator requires a connected iPhone"
    exit 0
fi

open "$DEVELOPER_DIR/Applications/Simulator.app" --args -CurrentDeviceUDID "$udid"
sleep 5
# Request the standard external display through Simulator's menu if permitted
if ! osascript <<'APPLESCRIPT'
with timeout of 15 seconds
    tell application "System Events"
        tell process "Simulator"
            set frontmost to true
            set ioMenu to menu "I/O" of menu bar item "I/O" of menu bar 1
            set displays to menu 1 of menu item "External Displays" of ioMenu
            set choices to name of every menu item of displays
            log choices
            repeat with choice in choices
                if (choice as text) starts with "CarPlay" then
                    click menu item (choice as text) of displays
                    return "Requested CarPlay display"
                end if
            end repeat
            error "No CarPlay display listed"
        end tell
    end tell
end timeout
APPLESCRIPT
then
    echo "Simulator menu unavailable. Checking existing external display"
fi
sleep 4
if ! xcrun simctl io "$udid" screenshot --display=external build/logs/external-initial.png; then
    echo "BLOCKED: no capturable external simulator display"
    exit 0
fi

# An external display capture still requires human identification of Dashboard
xcodebuild -project YandexLyrics.xcodeproj -scheme YandexLyrics \
    -destination "platform=iOS Simulator,id=$udid,arch=arm64" -parallel-testing-enabled NO \
    -derivedDataPath build/DerivedData -only-testing:PlayerUITests/PlayerUITests/testLabPublishesRealActivityContent \
    CODE_SIGNING_ALLOWED=NO test-without-building > build/logs/external-test.txt 2>&1 &
test_pid=$!
for ((i=1; i<=60; i++)); do
    kill -0 "$test_pid" 2>/dev/null || break
    sleep 2
    xcrun simctl io "$udid" screenshot --display=external "build/logs/external-$i.png" || break
done
wait "$test_pid"
echo "REVIEW: inspect external screenshots for Dashboard and visible cue transitions"
