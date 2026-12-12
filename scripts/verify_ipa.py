import plistlib
import struct
import sys
import zipfile


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_bundle(archive, path, identifier, kind):
    info = plistlib.loads(archive.read(path + "/Info.plist"))
    require(info["CFBundleIdentifier"] == identifier, "Unexpected bundle identifier")
    require(info["CFBundlePackageType"] == kind, "Unexpected package type")
    require(info["MinimumOSVersion"] == "26.0", "Unexpected deployment target")
    require(info["CFBundleSupportedPlatforms"] == ["iPhoneOS"], "Expected an iPhoneOS build")
    header = archive.read(path + "/" + info["CFBundleExecutable"])[:8]
    require(struct.unpack("<II", header) == (0xFEEDFACF, 0x0100000C), "Expected an arm64 Mach-O")
    print(f'{identifier}: arm64, iOS {info["MinimumOSVersion"]}, {kind}')
    return info


with zipfile.ZipFile(sys.argv[1]) as archive:
    require(archive.testzip() is None, "ZIP CRC verification failed")
    app = "Payload/YandexLyrics.app"
    root = {item.split("/")[1] for item in archive.namelist() if item.startswith("Payload/") and item != "Payload/"}
    require(root == {"YandexLyrics.app"}, "Unexpected Payload contents")
    info = verify_bundle(archive, app, "net.eljke.yandexlyrics", "APPL")
    require(info.get("NSSupportsLiveActivities") is True, "Live Activities registration missing")
    require("NSAppTransportSecurity" not in info, "Unexpected ATS overrides")
    require("UIApplicationSceneManifest" not in info, "Unexpected external scene declaration")
    require(info.get("UIBackgroundModes") == ["location"], "Only diagnostic location background mode is allowed")
    require(bool(info.get("NSLocationWhenInUseUsageDescription")), "Missing location purpose")
    require("NSLocationAlwaysAndWhenInUseUsageDescription" not in info, "Unexpected Always authorization")
    widget = verify_bundle(archive, app + "/PlugIns/LyricsActivity.appex", "net.eljke.yandexlyrics.activity", "XPC!")
    require(widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension", "Unexpected extension point")
    require(info["CFBundleVersion"] == widget["CFBundleVersion"], "Build versions differ")
    require(info["CFBundleShortVersionString"] == widget["CFBundleShortVersionString"], "Marketing versions differ")
    require(not any(item.endswith("embedded.mobileprovision") for item in archive.namelist()), "Unexpected provisioning profile")
    print("IPA ZIP, metadata and embedded WidgetKit extension verified")
