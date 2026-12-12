import json
import sys

runtimes = json.load(sys.stdin)["devices"]
for runtime in sorted(runtimes, key=lambda value: tuple(map(int, value.split("iOS-")[-1].split("-"))) if "iOS-" in value else (), reverse=True):
    if not runtime.startswith("com.apple.CoreSimulator.SimRuntime.iOS-26-"):
        continue
    for device in runtimes[runtime]:
        if device["isAvailable"] and device["name"].startswith("iPhone"):
            print(device["udid"])
            sys.exit(0)
sys.exit("No iOS 26 iPhone simulator is available")
