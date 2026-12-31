#!/usr/bin/env python3
"""Checks the words of the app: every key the code uses exists, in both languages, with the
same places for values, and none is left over. The questions iOS asks are checked too."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).parent.parent / "App"


def read(language, file="Localizable"):
    text = (ROOT / f"Resources/{language}.lproj/{file}.strings").read_text(encoding="utf-8")
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    rest = re.sub(r'"((?:[^"\\]|\\.)+)" = "((?:[^"\\]|\\.)*)";', "", text).strip()
    if rest:
        sys.exit(f"{language}: can't read {rest[:80]!r}")
    pairs = re.findall(r'"((?:[^"\\]|\\.)+)" = "((?:[^"\\]|\\.)*)";', text)
    twice = {key for key, _ in pairs if [k for k, _ in pairs].count(key) > 1}
    if twice:
        sys.exit(f"{language}: twice {twice}")
    return dict(pairs)


def values(text):
    return sorted(re.sub(r"\d+\$", "", v) for v in re.findall(r"%(?:\d+\$)?[@d]", text))


english, french = read("en"), read("fr")
problems = [f"only in one language: {key}" for key in english.keys() ^ french.keys()]
problems += [f"other values: {key}" for key in english.keys() & french.keys() if values(english[key]) != values(french[key])]
problems += [f"straight apostrophe: {key}" for key in english if "'" in english[key] + french.get(key, "")]

# What iOS shows for Loopway, like the question about the location.
asked = {language: read(language, "InfoPlist") for language in ("en", "fr")}
problems += [f"only in one language, InfoPlist: {key}" for key in asked["en"].keys() ^ asked["fr"].keys()]
problems += [f"straight apostrophe, InfoPlist: {key}" for one in asked.values() for key in one if "'" in one[key]]

# The app names no other app and no VPN company, only kinds of files. Services for DNS are fine,
# because one has to pick them.
company = re.compile("mullvad|clash|mihomo|nordvpn|protonvpn|expressvpn|surfshark|tailscale|feather|sidestore|altstore|stikdebug|shadowrocket", re.I)
for one in (english, french, asked["en"], asked["fr"]):
    problems += [f"names another app or a VPN company: {key}" for key in one if company.search(one[key])]

code = "\n".join(path.read_text(encoding="utf-8") for path in ROOT.glob("Sources/**/*.swift"))
used, patterns = set(), []
for key in re.findall(r'"((?:[a-z]+)(?:\.(?:[A-Za-z0-9]+|\\\([^"]*?\)))*)"', code):
    if "\\(" in key:
        patterns.append(re.compile(re.sub(r"\\\\\\\(.*?\\\)(?=\\\.|$)", "[A-Za-z0-9]+", re.escape(key)) + "$"))
    else:
        used.add(key)
# Also the two keys in `t(isOn ? "one" : "other")`.
either = [key for pair in re.findall(r'\bt\([^"\n]*\? "([^"\\]+)" : "([^"\\]+)"', code) for key in pair]
for key in re.findall(r'\bt\("([^"\\]+)"', code) + either:
    if key not in english:
        problems.append(f"missing: {key}")
left = [key for key in english if key not in used and not any(p.match(key) for p in patterns)]
problems += [f"never used: {key}" for key in left]
# Keys put together from names have to exist for every name.
for start, names, end in [
    ("tab.", "home servers nextdns settings", ""), ("nextdns.part.", "dashboard log", ""), ("area.", "smart ca us all", ""), ("settings.", "mode location auto protection dns nextdns look files log about", ""),
    ("mode.", "vpnAndLoopback vpnOnly dnsAndLoopback dnsOnly loopbackOnly", ""), ("way.", "vpn dns loopback", ""), ("way.", "vpn dns loopback", ".text"), ("files.remove.last.", "vpn dns loopback", ""), ("color.", "lagoon sky fern iris rose ember honey mocha", ""),
    ("look.", "system light dark", ""), ("look.", "system light dark", ".inside"), ("language.", "system en fr", ""), ("welcome.", "bring allow connect", ".title"), ("welcome.", "bring allow connect", ".text"),
    ("trouble.", "entitlement extension denied keychain start silent nobody other", ".title"), ("trouble.", "entitlement extension denied keychain start silent nobody other", ".text"), ("kind.", "wireGuard configuration openVPN", ".title"), ("kind.", "wireGuard configuration openVPN", ".text"), ("kind.wireGuard.", "1 2 3", ""), ("kind.configuration.", "1 2 3", ""),
    ("blocking.", "ads trackers malware", ""), ("dns.", "cloudflare quad9 adguard google", ".text"), ("dns.way.", "https tls", ""), ("nextdns.range.", "day week month", ""),
]:
    problems += [f"missing: {start}{name}{end}" for name in names.split() if start + name + end not in english]
print("\n".join(problems) or f"{len(english)} texts, all in both languages")
sys.exit(bool(problems))
