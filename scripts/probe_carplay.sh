#!/usr/bin/env bash
set -eu
udid=$(cat build/logs/simulator.txt)
echo "iOS runtime $IOS_RUNTIME"
echo "CarPlay Simulator installations"
for directory in /Applications "$DEVELOPER_DIR/Applications"; do
    if [[ -d "$directory/CarPlay Simulator.app" ]]; then echo "Found CarPlay Simulator"; fi
done
# A device entry alone does not establish a physical connection
if xcrun devicectl list devices --json-output "$RUNNER_TEMP/connected.json" >/dev/null; then
python3 - "$RUNNER_TEMP/connected.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as source:
    devices = json.load(source)["result"]["devices"]
print("iPhone entries (physical connection unverified):", sum(d.get("hardwareProperties", {}).get("deviceType") == "iPhone" for d in devices))
PY
else
    echo "Connected hardware inventory unavailable"
fi
if [[ "$IOS_RUNTIME" != 26-* ]]; then
    echo "BLOCKED: no verified physical iPhone session for iOS 27 CarPlay Simulator"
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

xcrun swiftc scripts/dashboard.swift -o "$RUNNER_TEMP/dashboard"
# Exercise the installed simulator app without rebuilding or resolving packages
xcrun simctl launch --terminate-running-process "$udid" net.eljke.yandexlyrics --carplay-demo
sleep 5
capture() {
    xcrun simctl io "$udid" screenshot --display=external "build/logs/external-$1.png"
}
capture home
xcrun simctl io "$udid" screenshot build/logs/phone-activity.png
# Restrict input to the CarPlay window of this CI simulator
if bounds=$(osascript <<'APPLESCRIPT'
tell application "System Events"
    tell process "Simulator"
        set frontmost to true
        repeat with w in windows
            set {px, py} to position of w
            set {sx, sy} to size of w
            log {name of w, px, py, sx, sy}
            if name of w contains "CarPlay" or (sx > sy and name of w contains "External") then
                perform action "AXRaise" of w
                return (px as text) & " " & py & " " & sx & " " & sy
            end if
        end repeat
    end tell
end tell
error "No CarPlay window"
APPLESCRIPT
); then
    echo "Target: $bounds"
    verified_bounds=$bounds
    "$RUNNER_TEMP/dashboard" tap $bounds
    sleep 3
    capture tap
    "$RUNNER_TEMP/dashboard" swipe $bounds
else
    echo "No verified display window. Skipping pointer input"
fi
for i in 1 2 3 4 5; do
    sleep 3
    capture "$i"
done
xcrun simctl io "$udid" screenshot build/logs/phone-later.png
if [[ -n "${verified_bounds:-}" ]]; then
    "$RUNNER_TEMP/dashboard" control $verified_bounds
    sleep 3
    capture control
fi
echo "REVIEW: inspect external screenshots for Dashboard and visible cue transitions"
