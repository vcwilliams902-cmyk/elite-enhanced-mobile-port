#!/usr/bin/env python3
"""Bake the 80 light-year starmap data the game reads.

Inputs (not shipped in the game; point at your local copies):
  --hyg   HYG v4.1 star catalog CSV (hygdata_v41.csv), CC BY-SA 4.0
  --ps    NASA Exoplanet Archive planetary systems CSV (ps_default.csv)

Outputs in data/starmap/:
  stars.csv    one row per catalogued star within RADIUS_LY of Sol
  planets.csv  known planets whose host matches a star in stars.csv

Run: python3 tools/build_starmap_data.py --hyg PATH --ps PATH
"""
import argparse
import csv
import os
import re

PC_TO_LY = 3.26156
RADIUS_LY = 80.0
RADIUS_PC = RADIUS_LY / PC_TO_LY


def norm(s: str) -> str:
    return re.sub(r"[^A-Z0-9]", "", s.upper())


def star_keys(row: dict) -> list[str]:
    keys = []
    if row["proper"]:
        keys.append(norm(row["proper"]))
    if row["hd"]:
        keys.append("HD" + row["hd"])
    if row["hip"]:
        keys.append("HIP" + row["hip"])
    if row["gl"]:
        keys.append(norm(row["gl"]))
    if row["bf"]:
        keys.append(norm(row["bf"]))
    return keys


def star_name(row: dict) -> str:
    if row["proper"]:
        return row["proper"]
    if row["bf"]:
        return row["bf"].strip()
    if row["hd"]:
        return "HD " + row["hd"]
    if row["hip"]:
        return "HIP " + row["hip"]
    if row["gl"]:
        return "Gl " + row["gl"]
    return "HYG " + row["id"]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--hyg", required=True)
    ap.add_argument("--ps", required=True)
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "..", "data", "starmap"))
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)

    stars = []
    key_to_star = {}
    with open(args.hyg, newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            dist = row["dist"]
            if not dist:
                continue
            d = float(dist)
            is_sol = row["id"] == "0"
            if not is_sol and (d <= 0.0 or d > RADIUS_PC):
                continue
            star = {
                "id": row["id"],
                "name": "Sol" if is_sol else star_name(row),
                "x": float(row["x"]) * PC_TO_LY,
                "y": float(row["y"]) * PC_TO_LY,
                "z": float(row["z"]) * PC_TO_LY,
                "spect": row["spect"],
                "mag": row["mag"],
                "absmag": row["absmag"],
                "hip": row["hip"],
                "hd": row["hd"],
            }
            stars.append(star)
            for k in star_keys(row):
                key_to_star.setdefault(k, star)

    planets = []
    matched_hosts = set()
    unmatched_hosts = set()
    with open(args.ps, newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            sy = row["sy_dist"]
            if not sy or float(sy) > RADIUS_PC:
                continue
            host = row["hostname"]
            star = key_to_star.get(norm(host))
            if star is None:
                unmatched_hosts.add(host)
                continue
            matched_hosts.add(host)
            planets.append({
                "host_id": star["id"],
                "name": row["pl_name"],
                "orbsmax_au": row["pl_orbsmax"],
                "period_d": row["pl_orbper"],
                "rade": row["pl_rade"],
                "bmasse": row["pl_bmasse"],
                "eqt": row["pl_eqt"],
                "disc_year": row["disc_year"],
            })

    with open(os.path.join(args.out, "stars.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(stars[0].keys()))
        w.writeheader()
        for s in stars:
            w.writerow({k: (f"{v:.3f}" if isinstance(v, float) else v) for k, v in s.items()})
    with open(os.path.join(args.out, "planets.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(planets[0].keys()))
        w.writeheader()
        w.writerows(planets)

    print(f"stars: {len(stars)}")
    print(f"planets matched to a star: {len(planets)} across {len(matched_hosts)} hosts")
    print(f"planet hosts with no name match: {len(unmatched_hosts)}")


if __name__ == "__main__":
    main()
