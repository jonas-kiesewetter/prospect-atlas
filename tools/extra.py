#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build optional Olympus map metadata, or import user-supplied points offline.

build --miner MINER_OUTPUT --caves CAVES_DATA --output ATLAS_DATA
import points.csv --prospect "MyProspect" --unit cm --output ATLAS_DATA

CSV columns: name,x,y,z,icon,description (last three optional). A GeoJSON
FeatureCollection can use the same properties with local Point coordinates.
Coordinates are the game's signed X,Y[,Z], never GPS or web tile coordinates.
Import merges with previous points. At equal X/Y the new record replaces the
previous one in that prospect, preserving its journal key.
"""
import argparse
import csv
import json
import math
import os
import re
import tempfile
from collections import Counter
from pathlib import Path

WORLD = "Terrain_016"
ICON_NAMES = {
    "imported": "pin marker wegpunkt ort imported",
    "crate": "crate kiste kisten truhe loot chest",
    "danger": "danger gefahr warnung warning",
    "resource": "resource resources ressource ressourcen rohstoff erz mine",
    "animal": "animal animals tier tiere fauna",
    "camp": "camp lager basis base",
    "food": "food nahrung essen",
    "fish": "fish fisch fische angelplatz",
    "wood": "wood holz",
    "plant": "plant plants pflanze pflanzen flora",
}
ALIASES = {a: k for k, names in ICON_NAMES.items() for a in names.split()}


def clean(value, limit=160):
    if not isinstance(value, str):
        raise ValueError("Text erwartet")
    value = " ".join(value.split())
    if not value or len(value) > limit or any(ord(c) < 32 or ord(c) == 127 for c in value):
        raise ValueError(f"Text fehlt oder ist ungültig (maximal {limit} Zeichen)")
    return value


def xyz(values, factor=1):
    if len(values) not in (2, 3) or any(type(v) not in (int, float, str) for v in values):
        raise ValueError("X,Y[,Z] erwartet")
    coords = [float(v) * factor for v in values]
    if not all(math.isfinite(v) for v in coords):
        raise ValueError("Ungültige Koordinaten")
    x, y, z = (round(v) for v in (coords + [0])[:3])
    if not (-403200 <= x < 403200 and -403200 <= y < 403200 and abs(z) <= 1000000):
        raise ValueError("Koordinaten außerhalb von Olympus")
    return x, y, z


def table(path):
    with path.open(encoding="utf-8-sig", newline="") as src:
        yield from csv.DictReader(src, strict=True)


def details(row, prefix, doors, nodes=None):
    pos = xyz([row[prefix + axis] for axis in "XYZ"])
    text = "1 Eingang" if doors == 1 else f"{doors} Eingänge"
    desc = "Sonderhöhle"
    if nodes is not None:
        text = f"{nodes} Erzstellen · {text}"
        biome = row["Template"].split("_")[1]
        tags = [{"CF": "Nadelwald", "AC": "Arktis", "DC": "Wüste"}.get(biome, biome)]
        for field, tag in (("Water", "Wasser"), ("Lava", "Lava"), ("Mushrooms", "Pilze"),
                           ("Bee Max", "Bienen"), ("Spider Max", "Spinnen"),
                           ("Worm Max", "Höhlenwürmer"), ("Landshark Max", "Landhaie")):
            if int(row[field] or 0) > 0:
                tags.append(tag)
        desc = "Vorlage · " + " · ".join(tags)
    return (WORLD, "*", "cave", *pos, row["ID"], "-", text, desc,
            "-" if nodes is None else str(nodes), doors)


def metadata(miner, caves):
    for row in table(caves / f"{WORLD}.csv"):
        nodes = sum(int(row[f"Ore Count {i}"] or 0) for i in (1, 2))
        yield details(row, "Entrance ", 1, nodes)
    for row in table(caves / f"{WORLD}_Custom.csv"):
        doors = [k[:-1] for k, v in row.items() if re.fullmatch(r"Entrance \d+ X", k) and v]
        for prefix in doors:
            yield details(row, prefix, len(doors))
    deposits = {}
    for row in table(miner / "Exotics" / f"{WORLD}.csv"):
        if row["Type"] != "Deposit":
            continue
        x, y, z = xyz([row["LocationX"], row["LocationY"]])
        deposits.setdefault((x, y, z), []).append(row["Node ID"])
    for pos, keys in deposits.items():
        yield (WORLD, "*", "potential", *pos, keys[0], "Exoten möglich",
               "Möglicher Fundort", "Exotic · " + " / ".join(keys) + " · Aktivität unbekannt", "-", "-")
    for row in table(miner / "Drops" / "Data" / f"{WORLD}.csv"):
        pos = xyz([row["Center" + axis] for axis in "XYZ"])
        label = "Standard" if row["Default"] == "True" else (
            "Wählbar" if row["Selectable"] == "True" else "Nicht frei wählbar")
        name = re.sub(r"(?<=[a-z])(?=[A-Z])", " ", row["Name"]).replace("_", " ")
        yield (WORLD, "*", "drop", *pos, row["Name"], "Landezone · " + name,
               "Zonenmitte · " + label, "Drop · " + row["Name"], "-", "-")


def personal(path):
    if path.stat().st_size > 4194304:
        raise ValueError("Eingabedatei größer als 4 MiB")
    with path.open(encoding="utf-8-sig", newline="") as src:
        if path.suffix.casefold() == ".csv":
            header = src.readline()
            src.seek(0)
            reader = csv.DictReader(src, delimiter=";" if ";" in header else ",", strict=True)
            keys = [k.strip().casefold() for k in reader.fieldnames or []]
            if not {"x", "y", "name"} <= set(keys) or len(keys) != len(set(keys)):
                raise ValueError("CSV benötigt eindeutige Spalten name, x, y")
            reader.fieldnames = keys
            for row in reader:
                if None in row or None in row.values():
                    raise ValueError(f"Falsche Spaltenzahl in Zeile {reader.line_num}")
                yield row, [row["x"], row["y"], row.get("z") or 0]
        elif path.suffix.casefold() in (".geojson", ".json"):
            obj = json.load(src)
            if (not isinstance(obj, dict) or obj.get("type") != "FeatureCollection"
                    or not isinstance(obj.get("features"), list) or "crs" in obj):
                raise ValueError("FeatureCollection in lokalen Spielkoordinaten erwartet")
            for item in obj["features"]:
                if not isinstance(item, dict) or item.get("type") != "Feature":
                    raise ValueError("Ungültiges Feature")
                geom, props = item.get("geometry"), item.get("properties")
                if (not isinstance(geom, dict) or geom.get("type") != "Point"
                        or not isinstance(geom.get("coordinates"), list) or not isinstance(props, dict)):
                    raise ValueError("Nur Point mit properties unterstützt")
                yield props, geom["coordinates"]
        else:
            raise ValueError("CSV oder GeoJSON erwartet")


def merge(path, args):
    prospect = clean(args.prospect, 128)
    if prospect == "*" or prospect != args.prospect:
        raise ValueError("Exakten Weltnamen angeben")
    records = {}
    if path.exists():
        if path.stat().st_size > 4194304:
            raise ValueError("Bestehender Import zu groß")
        for line in path.read_text(encoding="utf-8-sig").splitlines():
            row = line.split("\t")
            if len(row) != 12 or row[0] != WORLD or row[2] != "imported":
                raise ValueError("Bestehende imports.tsv hat ein unbekanntes Format")
            records[row[1], *xyz(row[3:6])[:2]] = row
    incoming = set()
    for i, (props, coords) in enumerate(personal(args.source), 1):
        try:
            x, y, z = xyz(coords, 100 if args.unit == "m" else 1)
            key = prospect, x, y
            if key in incoming:
                raise ValueError("Doppelte X/Y-Koordinaten")
            incoming.add(key)
            icon = ALIASES[clean(props.get("icon") or props.get("category") or "pin", 32).casefold()]
            name = clean(props.get("name"), 64)
            desc = clean(props.get("description") or "Eigener Ort")
            records[key] = WORLD, prospect, "imported", x, y, z, icon, name, desc, "Import · " + icon, "-", "-"
        except (ValueError, KeyError) as error:
            raise ValueError(f"Punkt {i} ungültig oder unbekanntes Symbol: {error}") from error
    if not incoming or len(records) > 5000:
        raise ValueError("Mindestens 1 Punkt, maximal 5000 insgesamt")
    return list(records.values())


def write(path, rows):
    data = "".join("\t".join(map(str, row)) + "\n" for row in rows).encode("utf-8")
    if len(data) > 4194304 or not rows:
        raise ValueError("Leere oder zu große Ausgabe")
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = tempfile.NamedTemporaryFile(dir=path.parent, delete=False)
    try:
        with tmp:
            tmp.write(data)
        os.replace(tmp.name, path)
    finally:
        Path(tmp.name).unlink(missing_ok=True)
    print(path, dict(Counter(r[2] for r in rows)))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="action", required=True)
    build = sub.add_parser("build")
    build.add_argument("--miner", type=Path, required=True)
    build.add_argument("--caves", type=Path, required=True)
    points = sub.add_parser("import", help="Icons: " + ", ".join(ICON_NAMES))
    points.add_argument("source", type=Path)
    points.add_argument("--unit", choices=("cm", "m"), default="cm")
    points.add_argument("--prospect", required=True)
    for p in (points, build):
        p.add_argument("--output", type=Path, required=True, help="Atlas data directory")
    args = parser.parse_args()
    try:
        if args.action == "build":
            write(args.output / "extra.tsv", list(metadata(args.miner, args.caves)))
        else:
            path = args.output / "imports.tsv"
            write(path, merge(path, args))
    except (csv.Error, ValueError, OSError, KeyError, OverflowError, RecursionError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
