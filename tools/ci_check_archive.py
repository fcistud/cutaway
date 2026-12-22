#!/usr/bin/env python3
"""Looks for what App Store Connect turns uploads away for, in an archive made by ci_archive.sh. Runs on a Mac.

    python3 tools/ci_check_archive.py Cutaway.xcarchive
"""
import os, plistlib, re, subprocess, sys

archive = sys.argv[1]
problems = []


def run(*a):
    return subprocess.run(a, capture_output=True, text=True).stdout


def plist(p):
    with open(p, "rb") as f:
        return plistlib.load(f)


def need(ok, why):
    if not ok:
        problems.append(why)


# an archive Xcode knows as an app's, not as a "generic" one, which can't be uploaded
info = plist(os.path.join(archive, "Info.plist"))
need("ApplicationProperties" in info, "the archive isn't an app archive (no ApplicationProperties)")
apps = os.listdir(os.path.join(archive, "Products", "Applications"))
need(apps == ["Cutaway.app"], f"the archive should hold one app, and has {apps}")
app = os.path.join(archive, "Products", "Applications", "Cutaway.app")
i = plist(os.path.join(app, "Info.plist"))
size = sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(app) for f in fs)
print(f"{i['CFBundleIdentifier']} {i['CFBundleShortVersionString']} ({i['CFBundleVersion']}), {size / 1e6:.0f} MB, built with {i.get('DTSDKName')}")

# ---- the app's own details
sdk = re.search(r"(\d+)\.", i.get("DTSDKName", "0."))
need(sdk and int(sdk[1]) >= 26, f"Apple wants the iOS 26 SDK or later; this is {i.get('DTSDKName')}")
need(i.get("UIDeviceFamily") == [1], f"it should be for iPhone only, and says {i.get('UIDeviceFamily')}")
need(i.get("MinimumOSVersion") == "17.0", f"it should run on iOS 17, and says {i.get('MinimumOSVersion')}")
need(bool(i.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {}).get("CFBundleIconName")), "no app icon")
need(i.get("ITSAppUsesNonExemptEncryption") is False, "the encryption question isn't answered")
need("UILaunchScreen" in i, "no launch screen")
need(i.get("CutawayLead") in ("video", "room"), "CutawayLead isn't set")

# ---- the stickers
stickers = os.path.join(app, "PlugIns", "CutawayStickers.appex")
s = plist(os.path.join(stickers, "Info.plist"))
need(s["CFBundleIdentifier"].startswith(i["CFBundleIdentifier"] + "."), "the stickers' bundle ID must start with the app's")
for k in ("CFBundleShortVersionString", "CFBundleVersion"):
    need(s[k] == i[k], f"the stickers' {k} is {s[k]}, the app's {i[k]}")
need(s.get("UIDeviceFamily") == [1], f"the stickers should be for iPhone only, and say {s.get('UIDeviceFamily')}")
need(s["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.message-payload-provider", "the stickers aren't a sticker pack")
need(os.path.exists(os.path.join(stickers, "Assets.car")), "the stickers have no icon")
pack = os.path.join(stickers, "Sticker Pack.stickerpack")
need(os.path.isdir(pack) and len(os.listdir(pack)) > 20, "the sticker pack is empty")

# ---- every binary: for iPhones only, and nothing used that has to be declared and isn't
CATEGORIES = {
    "FileTimestamp": r"^_(stat|fstat|fstatat|lstat|getattrlist|getattrlistbulk|fgetattrlist|getattrlistat|NSFileCreationDate|NSFileModificationDate"
                     r"|NSURLCreationDateKey|NSURLContentModificationDateKey)(\$\w+)?$|^(fileModificationDate|fileCreationDate)$|URLResourceValuesV.*(creationDate|contentModificationDate)",
    "SystemBootTime": r"^_mach_absolute_time$|^systemUptime$",
    "DiskSpace": r"^_(statfs|statvfs|fstatfs|fstatvfs|NSFileSystemFreeSize|NSFileSystemSize|NSURLVolumeAvailableCapacity\w*Key|NSURLVolumeTotalCapacityKey)(\$\w+)?$",
    "ActiveKeyboards": r"^activeInputModes$",
    "UserDefaults": r"^_OBJC_CLASS_\$_NSUserDefaults$",
}


def declared(folder):
    p = os.path.join(folder, "PrivacyInfo.xcprivacy")
    if not os.path.exists(p):
        return None
    d = plist(p)
    need(d.get("NSPrivacyTracking") is False, f"{p} says it tracks people")
    return {t["NSPrivacyAccessedAPIType"].replace("NSPrivacyAccessedAPICategory", "") for t in d.get("NSPrivacyAccessedAPITypes", []) if t["NSPrivacyAccessedAPITypeReasons"]}


own = declared(app)
need(own is not None, "no privacy manifest in the app")
binaries = [(os.path.join(app, "Cutaway"), app)]
frameworks = os.path.join(app, "Frameworks")
for f in sorted(os.listdir(frameworks)) if os.path.isdir(frameworks) else []:
    if f.endswith(".framework"):
        d = os.path.join(frameworks, f)
        binaries.append((os.path.join(d, f[:-10]), d))
        fi = plist(os.path.join(d, "Info.plist"))
        need(bool(fi.get("MinimumOSVersion")), f"{f} doesn't say which iOS it needs")
        need(bool(fi.get("CFBundleShortVersionString")) and bool(fi.get("CFBundleVersion")), f"{f} has no version")
        build = re.search(r"minos (\S+)", run("vtool", "-show-build", os.path.join(d, f[:-10])))
        print(f"  {f}: iOS {fi.get('MinimumOSVersion')} (its code: {build and build[1]})")
        if build and fi.get("MinimumOSVersion"):
            v = lambda t: [int(x) for x in t.split(".")]
            need(v(build[1]) <= v("17.0"), f"{f} needs iOS {build[1]}")
for path, folder in binaries:
    name = os.path.basename(path)
    arch = run("lipo", "-archs", path).split()
    need(arch == ["arm64"], f"{name} is built for {arch}, not just iPhones")
    names = set(run("nm", "-u", path).split())
    for section in ("__objc_methname", "__objc_methnames"):
        names |= {l.split(None, 1)[-1].strip() for l in run("otool", "-v", "-s", "__TEXT", section, path).splitlines()[2:] if l.strip()}
    used = {c: sorted(n for n in names if re.search(rx, n)) for c, rx in CATEGORIES.items()}
    used = {c: n for c, n in used.items() if n}
    said = (declared(folder) or set()) | (own or set())
    for c, n in used.items():
        print(f"  {name} uses {c}: {', '.join(n[:6])}{'' if c in said else '   NOT DECLARED'}")
        need(c in said, f"{name} uses {', '.join(n[:3])}, and the privacy manifest doesn't say why ({c})")

# ---- what it may ask for, and why
names = set(run("nm", "-u", binaries[0][0]).split())
for symbol, key in [("AVCaptureDevice", "NSCameraUsageDescription"), ("PHPhotoLibrary", "NSPhotoLibraryAddUsageDescription"), ("PHPhotoLibrary", "NSPhotoLibraryUsageDescription"),
                    ("AVCaptureDevice", "NSMicrophoneUsageDescription"), ("CLLocationManager", "NSLocationWhenInUseUsageDescription"), ("CNContactStore", "NSContactsUsageDescription"),
                    ("CMMotionManager", "NSMotionUsageDescription"), ("SFSpeechRecognizer", "NSSpeechRecognitionUsageDescription"), ("EKEventStore", "NSCalendarsUsageDescription")]:
    if any(n.endswith("_$_" + symbol) for n in names):
        need(len(i.get(key, "")) > 20, f"it uses {symbol} without {key}")

if problems:
    for p in problems:
        print("::error::" + p)
    sys.exit(1)
print("Nothing here that App Store Connect would turn away.")
