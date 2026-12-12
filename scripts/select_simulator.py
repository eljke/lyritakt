import json
import os
import sys

runtimes = json.load(sys.stdin)["devices"]
runtime = "com.apple.CoreSimulator.SimRuntime.iOS-" + os.environ["IOS_RUNTIME"]
model = os.environ["PHONE_MODEL"]
for device in runtimes.get(runtime, []):
    if device["isAvailable"] and device["name"] == model:
        print(device["udid"])
        break
else:
    sys.exit(f"Missing {model} simulator for {runtime}")
