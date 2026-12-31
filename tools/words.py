#!/usr/bin/env python3
"""Checks the words of the app: every key the code uses exists, in both languages, with the
same places for values, and none is left over."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).parent.parent / "App"


def read(language):
    text = (ROOT / f"Resources/{language}.lproj/Localizable.strings").read_text(encoding="utf-8")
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

code = "\n".join(path.read_text(encoding="utf-8") for path in ROOT.glob("Sources/**/*.swift"))
used, patterns = set(), []
for key in re.findall(r'"((?:[a-z]+)(?:\.(?:[A-Za-z0-9]+|\\\([^"]*?\)))*)"', code):
    if "\\(" in key:
        patterns.append(re.compile(re.sub(r"\\\\\\\(.*?\\\)(?=\\\.|$)", "[A-Za-z0-9]+", re.escape(key)) + "$"))
    else:
        used.add(key)
for key in re.findall(r'\bt\("([^"\\]+)"', code):
    if key not in english:
        problems.append(f"missing: {key}")
left = [key for key in english if key not in used and not any(p.match(key) for p in patterns)]
problems += [f"never used: {key}" for key in left]
# Keys put together from names have to exist for every name.
for start, names, end in [
    ("tab.", "home servers settings", ""), ("area.", "smart ca us all", ""), ("settings.", "mode blocking auto protection look files log about", ""),
    ("mode.", "vpnAndLoopback vpnOnly loopbackOnly", ""), ("mode.", "vpnAndLoopback vpnOnly loopbackOnly", ".text"), ("color.", "lagoon sky fern iris rose ember honey mocha", ""),
    ("look.", "system light dark", ""), ("language.", "system en fr", ""), ("welcome.", "bring allow connect", ".title"), ("welcome.", "bring allow connect", ".text"),
    ("trouble.", "entitlement extension denied keychain start silent nobody other", ".title"), ("trouble.", "entitlement extension denied keychain start silent nobody other", ".text"), ("how.", "1 2 3 4", ""),
]:
    problems += [f"missing: {start}{name}{end}" for name in names.split() if start + name + end not in english]
print("\n".join(problems) or f"{len(english)} texts, all in both languages")
sys.exit(bool(problems))
