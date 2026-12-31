#!/usr/bin/env python3
"""Adds a version to feather.json, the source for Feather, AltStore and SideStore:

tools/feather.py <Loopway.ipa>, or without a file to write a list without versions.
"""
import json
import plistlib
import re
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).parent.parent
HOME = "https://github.com/TrapNewz/Loopway"
RAW = "https://raw.githubusercontent.com/TrapNewz/Loopway/main"
LIST = ROOT / "feather.json"
ICON = f"{RAW}/App/Assets.xcassets/AppIcon.appiconset/light.png"

# What iOS shows when Loopway asks for the location. From the app itself if there is one.
KEY = "NSLocationWhenInUseUsageDescription"
location = re.search(rf"^\s*{KEY}:\s*(.+?)\s*$", (ROOT / "project.yml").read_text(encoding="utf-8"), re.M)[1]

versions = json.loads(LIST.read_text(encoding="utf-8"))["apps"][0]["versions"] if LIST.exists() else []
if len(sys.argv) > 1:
    ipa = Path(sys.argv[1])
    with zipfile.ZipFile(ipa) as archive:
        about = plistlib.loads(archive.read("Payload/Loopway.app/Info.plist"))
    location = about[KEY]
    number = about["CFBundleShortVersionString"]
    part = next(p for p in (ROOT / "NEWS.md").read_text(encoding="utf-8").split("\n## ") if p.split("\n", 1)[0].strip() == number)
    new = {
        "version": number,
        "buildVersion": about["CFBundleVersion"],
        "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "localizedDescription": part.split("\n", 1)[1].strip(),
        "downloadURL": f"{HOME}/releases/download/v{number}/Loopway.ipa",
        "size": ipa.stat().st_size,
        "minOSVersion": about["MinimumOSVersion"],
    }
    versions = [new] + [v for v in versions if v["version"] != number]

app = {
    "name": "Loopway",
    "bundleIdentifier": "com.trapnewz.loopway",
    "developerName": "TrapNewz",
    "subtitle": "VPN and sideloading loopback in one",
    "localizedDescription": (
        "A VPN that finds the quickest server near you by itself, with the WireGuard files of your own provider, the DNS you choose, and "
        "the loopback that sideloading tools need, in one connection. Your location is optional and stays on the iPhone. Free and open "
        "source, no ads, no tracking. The certificate needs Network Extensions. "
        "Not made by or connected to any VPN provider."
    ),
    "iconURL": ICON,
    "tintColor": "#1B6871",
    "category": "utilities",
    "screenshotURLs": [f"{RAW}/docs/pictures/{name}.png" for name in ("home-light", "servers-light", "city-dark")],
    "versions": versions,
    "appPermissions": {"entitlements": ["com.apple.developer.networking.networkextension"], "privacy": {KEY: location}},
}
if versions:
    # Older readers look for these here.
    newest = versions[0]
    app |= {"version": newest["version"], "versionDate": newest["date"], "versionDescription": newest["localizedDescription"],
            "downloadURL": newest["downloadURL"], "size": newest["size"]}
LIST.write_text(json.dumps({
    "name": "Loopway", "identifier": "com.trapnewz.loopway.source", "subtitle": "Loopway for iPhone", "iconURL": ICON,
    "website": HOME, "tintColor": "#1B6871", "apps": [app], "news": [],
}, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
print(len(versions), "versions")
