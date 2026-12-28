#!/usr/bin/env python3
"""Baut rust/data/places.txt aus den Postleitzahl-Listen von GeoNames.

Aufruf: scripts/places.py DE.txt AT.txt CH.txt > rust/data/places.txt
Die Listen gibt es unter https://download.geonames.org/export/zip/ (CC BY 4.0).

Je Land und Region steht eine Zeile "# Land Region", darunter je Ort
"Postleitzahl Breite Laenge Name".
"""

import collections
import re
import sys

regions = collections.defaultdict(dict)
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as lines:
        for line in lines:
            row = line.rstrip("\n").split("\t")
            country, postcode, name, region, lat, lon = *row[:4], row[9], row[10]
            # Reine Postfaecher wie "Aarau 1" sind keine Orte.
            if country == "CH" and re.search(r" \d+( .*)?$", name):
                continue
            region = re.sub(r"^(Kanton|Canton d[eu]) ", "", region).strip() or "-"
            region = {"Berne": "Bern", "Valais": "Wallis"}.get(region, region)
            regions[country, region].setdefault((postcode, name), (float(lat), float(lon)))

print("# Quelle: GeoNames, https://www.geonames.org, CC BY 4.0. Gekuerzt durch scripts/places.py.")
for country, region in sorted(regions):
    print(f"# {country} {region}")
    for (postcode, name), (lat, lon) in sorted(
        regions[country, region].items(), key=lambda place: place[0][0]
    ):
        print(f"{postcode} {lat:.3f} {lon:.3f} {name}")
