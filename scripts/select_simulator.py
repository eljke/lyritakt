import json
import sys

runtimes = json.load(sys.stdin)["devices"]
runtime = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
for device in runtimes.get(runtime, []):
    if device["isAvailable"] and device["name"] == "iPhone 18 Pro Max":
        print(device["udid"])
        break
else:
    sys.exit("Missing iPhone 18 Pro Max simulator with iOS 27.2")
