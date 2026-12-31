#!/usr/bin/env python3
"""Writes Core/Sources/LoopwayCore/PlaceTable.swift, the cities Mullvad has servers in.

tools/places.py <relays.json>, a list like ios/MullvadREST/Assets/relays-test-data.json in
Mullvad's open source app. Only names and rough coordinates are taken, rounded to 0.1 degrees.
"""
import json
import sys
from pathlib import Path

FRENCH = {
    "al-tia": "Tirana", "at-vie": "Vienne", "be-bru": "Bruxelles", "bg-sof": "Sofia", "ca-mtr": "Montréal",
    "ch-zrh": "Zurich", "co-bog": "Bogota", "cy-nic": "Nicosie", "de-ber": "Berlin", "de-fra": "Francfort",
    "dk-cph": "Copenhague", "es-bcn": "Barcelone", "es-vlc": "Valence", "gb-lon": "Londres", "gr-ath": "Athènes",
    "hr-zag": "Zagreb", "hu-bud": "Budapest", "it-mil": "Milan", "it-pmo": "Palerme", "mx-qro": "Querétaro",
    "nl-ams": "Amsterdam", "ph-mnl": "Manille", "pl-waw": "Varsovie", "pt-lis": "Lisbonne", "ro-buh": "Bucarest",
    "rs-beg": "Belgrade", "se-got": "Göteborg", "sg-sin": "Singapour", "sk-bts": "Bratislava", "th-bkk": "Bangkok",
    "tr-ist": "Istanbul", "ua-iev": "Kyiv", "us-nyc": "New York", "us-phl": "Philadelphie", "us-was": "Washington",
    "co-bog": "Bogota", "br-sao": "São Paulo", "cz-prg": "Prague", "il-tlv": "Tel-Aviv", "pe-lim": "Lima",
}

places = json.loads(Path(sys.argv[1]).read_text())["locations"]
lines = []
for code in sorted(places):
    place = places[code]
    name, _, region = place["city"].partition(", ")
    french = FRENCH.get(code, name)
    lines.append(
        f'    Place("{code}", "{name}", {json.dumps(french, ensure_ascii=False)}, "{region}", '
        f'{round(place["latitude"], 1)}, {round(place["longitude"], 1)}),'
    )
out = Path(__file__).parent.parent / "Core/Sources/LoopwayCore/PlaceTable.swift"
out.write_text(
    "// Made by tools/places.py. Don't change it by hand.\n\nlet placeTable: [Place] = [\n" + "\n".join(lines) + "\n]\n"
)
print(len(lines), "places")
