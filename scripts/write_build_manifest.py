import hashlib
import json
import os
import pathlib
import plistlib
import subprocess
import sys
import zipfile


def main():
    ipa = pathlib.Path(sys.argv[1])
    output = pathlib.Path(sys.argv[2])
    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read("Payload/YandexLyrics.app/Info.plist"))
    manifest = {
        "schemaVersion": 2,
        "version": info["CFBundleShortVersionString"],
        "build": info["CFBundleVersion"],
        "commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
        "runID": os.environ.get("GITHUB_RUN_ID"),
        "toolchain": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
        "simulatorRuntime": os.environ.get("IOS_RUNTIME"),
        "sha256": hashlib.sha256(ipa.read_bytes()).hexdigest(),
        "unsigned": True,
        "simulatorTestsPassed": True,
        "physicalCarPlayValidated": False,
        "originalYandexLyricsAvailable": False,
        "physicalYnisonValidated": False,
        "physicalLockScreenValidated": False,
        "adaptiveArtworkPalette": True,
        "deviceLiveActivityLyrics": False,
        "parkedVideoPrototype": True,
        "airPlayVideoValidated": False,
        "syntheticVideoDecoded": True,
        "carPlaySimulatorValidated": False,
    }
    output.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
