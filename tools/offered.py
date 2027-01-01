#!/usr/bin/env python3
"""Loads what Feather would load, and checks that it is the file that was meant to be released:

tools/offered.py <Loopway.ipa>, or without a file to check only that list and download fit.
"""
import hashlib
import io
import json
import os
import plistlib
import sys
import time
import urllib.request
import zipfile
from pathlib import Path

# Other addresses only for trying this script.
LIST = os.environ.get("FEATHER_LIST", "https://raw.githubusercontent.com/TrapNewz/Loopway/main/feather.json")
# GitHub shows a changed file up to five minutes late.
TRIES, PAUSE = int(os.environ.get("TRIES", 24)), float(os.environ.get("PAUSE", 15))


def load(address: str) -> bytes:
    request = urllib.request.Request(address, headers={"Cache-Control": "no-cache"})
    with urllib.request.urlopen(request, timeout=60) as answer:
        return answer.read()


def about(ipa: bytes) -> tuple[str, str]:
    with zipfile.ZipFile(io.BytesIO(ipa)) as archive:
        info = plistlib.loads(archive.read("Payload/Loopway.app/Info.plist"))
    return info["CFBundleShortVersionString"], info["CFBundleVersion"]


def problems(wanted: bytes | None) -> list[str]:
    app = json.loads(load(LIST))["apps"][0]
    offer = app["versions"][0]
    if wanted and offer["version"] != about(wanted)[0]:
        return [f"the list still offers {offer['version']} first"]
    file = load(offer["downloadURL"])
    version, build = about(file)
    checks = {
        "version": offer["version"] == app["version"] == version,
        "build number": offer["buildVersion"] == build,
        "size": offer["size"] == app["size"] == len(file),
        "download link": offer["downloadURL"] == app["downloadURL"] and f"/v{version}/" in offer["downloadURL"],
        "file": wanted is None or hashlib.sha256(file).digest() == hashlib.sha256(wanted).digest(),
    }
    print(f"Feather offers {offer['version']} ({offer['buildVersion']}), {len(file)} bytes")
    return [f"{name} doesn't fit" for name, isRight in checks.items() if not isRight]


wanted = Path(sys.argv[1]).read_bytes() if len(sys.argv) > 1 else None
wrong = ["nothing was loaded"]
for one in range(TRIES):
    if one:
        time.sleep(PAUSE)
    try:
        wrong = problems(wanted)
    except (OSError, ValueError, KeyError, IndexError, zipfile.BadZipFile) as error:
        wrong = [f"{type(error).__name__}: {error}"]
    if not wrong:
        print("List and file fit.")
        sys.exit()
sys.exit("; ".join(wrong))
