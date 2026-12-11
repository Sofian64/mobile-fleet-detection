#!/usr/bin/env python3
"""Convert a GTFS feed into the compact bus-line file used by the app.

Usage:
    python3 tools/gtfs_to_json.py <unzipped GTFS folder> <output JSON file>

Only the network geometry is kept: lines, route shapes (one per distinct
variant) and the ordered list of stops of each variant. Timetables
(arrival and departure times) are deliberately left out: the project must
estimate times without knowing the schedules.

The output is deterministic: the same feed always gives the same file.
"""

import csv
import json
import sys
from collections import defaultdict
from pathlib import Path


def read(folder: Path, name: str):
    with open(folder / name, encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def main(folder: Path, output: Path) -> None:
    routes = read(folder, "routes.txt")
    trips = read(folder, "trips.txt")
    stops = read(folder, "stops.txt")

    # Shape points, in sequence order, rounded to 6 decimals (about 10 cm).
    shape_points = defaultdict(list)
    for row in read(folder, "shapes.txt"):
        shape_points[row["shape_id"]].append(
            (int(row["shape_pt_sequence"]),
             round(float(row["shape_pt_lat"]), 6),
             round(float(row["shape_pt_lon"]), 6)))
    for points in shape_points.values():
        points.sort()

    # Stop order of each trip (only the sequence is used, never the times).
    trip_stops = defaultdict(list)
    for row in read(folder, "stop_times.txt"):
        trip_stops[row["trip_id"]].append((int(row["stop_sequence"]), row["stop_id"]))

    # One variant per distinct (route, direction, points, stops):
    # the feed repeats identical shapes for different service periods.
    lines = []
    used_stops = set()
    for route in sorted(routes, key=lambda r: r["route_id"]):
        route_trips = sorted((t for t in trips if t["route_id"] == route["route_id"]),
                             key=lambda t: t["trip_id"])
        variants = {}
        for shape_id in sorted({t["shape_id"] for t in route_trips}):
            shape_trips = [t for t in route_trips if t["shape_id"] == shape_id]
            # Reference trip: the one serving the most stops (smallest id on a tie).
            reference = max(shape_trips, key=lambda t: (len(trip_stops[t["trip_id"]]),
                                                        [-ord(c) for c in t["trip_id"]]))
            stop_ids = [s for _, s in sorted(trip_stops[reference["trip_id"]])]
            points = [[lat, lon] for _, lat, lon in shape_points[shape_id]]
            if len(points) < 2:
                continue
            key = (reference["direction_id"], json.dumps(points), tuple(stop_ids))
            if key in variants:
                continue
            variants[key] = {
                "id": shape_id,
                "direction": int(reference["direction_id"] or 0),
                "headsign": reference["trip_headsign"],
                "stopIds": stop_ids,
                "points": points,
            }
            used_stops.update(stop_ids)
        if variants:
            lines.append({
                "id": route["route_id"],
                "name": route["route_short_name"],
                "longName": route["route_long_name"],
                "color": route["route_color"] or "808080",
                "isSchool": route["route_type"] == "712",
                "variants": sorted(variants.values(), key=lambda v: (v["direction"], v["id"])),
            })

    network = {
        "source": "Réseau TIC urbain, Agglomération de la Région de Compiègne "
                  "(transport.data.gouv.fr, Licence Ouverte v2.0)",
        "lines": lines,
        "stops": sorted(({"id": s["stop_id"], "name": s["stop_name"],
                          "lat": round(float(s["stop_lat"]), 6),
                          "lon": round(float(s["stop_lon"]), 6)}
                         for s in stops if s["stop_id"] in used_stops),
                        key=lambda s: s["id"]),
    }
    with open(output, "w", encoding="utf-8") as f:
        json.dump(network, f, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
        f.write("\n")

    n_variants = sum(len(line["variants"]) for line in lines)
    print(f"{len(lines)} lines, {n_variants} variants, {len(network['stops'])} stops -> {output}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(Path(sys.argv[1]), Path(sys.argv[2]))
