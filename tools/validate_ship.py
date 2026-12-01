#!/usr/bin/env python3
"""Check a .ship file against the format in docs/ship_designer_prompt.md.

Usage: python3 tools/validate_ship.py ships/linnet.ship [more.ship ...]
Prints errors, warnings and the module list. Exit code 1 if any file has errors.
This is the reference for the rules; the external designer and the game loader follow the same ones.
"""
import json
import sys

# char: (id, walkable, module kind or None, exterior rule or None)
# exterior rule: "aft", "fore", "any" (error if missing), "any_warn" (warning if missing)
CATALOG = {
    ".": ("empty", False, None, None),
    "#": ("structure", False, None, None),
    "c": ("corridor", True, None, None),
    "T": ("lift", True, None, None),
    "^": ("ladder", True, None, None),
    "B": ("bridge", True, None, "any_warn"),
    "S": ("sensors", False, "sensors", None),
    "R": ("reactor", True, "power_plant", None),
    "P": ("power_distributor", False, "power_dist", None),
    "E": ("engine_room", True, "thrusters", "aft"),
    "J": ("jump_drive", True, "jump_drive", None),
    "L": ("life_support", True, "life_support", None),
    "F": ("fuel_tank", False, "fuel_tank", None),
    "C": ("cargo_hold", True, "cargo", None),
    "H": ("shield_generator", True, "shield", None),
    "O": ("fuel_scoop", False, "scoop", "fore"),
    "K": ("probe_launcher", False, "probes", "any"),
    "N": ("survey_scanner", False, "scanner", None),
    "W": ("hardpoint", False, "hardpoint", "any"),
    "A": ("airlock", True, None, "any"),
    "V": ("shuttle_bay", True, None, "any"),
    "Q": ("crew_quarters", True, None, None),
    "M": ("medbay", True, None, None),
    "G": ("galley", True, None, None),
    "U": ("utility", True, None, None),
}
CORE = {"power_plant", "thrusters", "jump_drive", "life_support", "power_dist", "sensors", "fuel_tank"}
OPEN = {"c", "T", "^"}          # these connect to each other without doors
VERTICAL = {"T", "^"}
REQUIRED = {"B": "bridge", "R": "reactor", "E": "engine room", "A": "airlock", "L": "life support", "F": "fuel tank"}
OPTIONAL_CORE = {"J": "No jump drive: this ship can't leave its system.",
                 "P": "No power distributor: the game fits a size 1 one in the bridge.",
                 "S": "No sensors: the game fits a size 1 set in the bridge."}
HULL_STYLES = {"streamlined", "wedge", "cylinder", "saucer", "box", "dispersed"}
DRIVES = {"warp_ring", "none"}
DIRS = {"n": (0, -1), "s": (0, 1), "e": (1, 0), "w": (-1, 0)}


def module_size(cells):
    for size, top in ((1, 3), (2, 7), (3, 15), (4, 31), (5, 63)):
        if cells <= top:
            return size
    return 6


def hardpoint_size(cells):
    return 1 if cells == 1 else 2 if cells == 2 else 3 if cells <= 4 else 4


def check(data):
    errors, warnings = [], []
    if data.get("format") != "2kspace.ship":
        errors.append('format must be "2kspace.ship"')
    if data.get("version") != 1:
        errors.append("version must be 1")
    meta = data.get("meta", {})
    if not meta.get("id") or not str(meta["id"]).replace("_", "").isalnum() or meta["id"] != str(meta["id"]).lower():
        errors.append("meta.id must be lower case letters, digits and underscores")
    if not meta.get("name"):
        errors.append("meta.name is empty")
    grid = data.get("grid", {})
    L, Bm = grid.get("length_cells", 0), grid.get("beam_cells", 0)
    if not (isinstance(L, int) and isinstance(Bm, int) and 1 <= L <= 1024 and 1 <= Bm <= 1024):
        return ["grid.length_cells and grid.beam_cells must be whole numbers 1..1024"], warnings, []
    hull = data.get("hull", {})
    if hull.get("style") not in HULL_STYLES:
        errors.append(f"hull.style must be one of {sorted(HULL_STYLES)}")
    if hull.get("drive", "none") not in DRIVES:
        errors.append(f"hull.drive must be one of {sorted(DRIVES)}")

    decks = data.get("decks", [])
    if not decks:
        return errors + ["no decks"], warnings, []
    levels = sorted(d.get("level") for d in decks)
    if levels != list(range(levels[0], levels[0] + len(levels))):
        errors.append("deck levels must be unique whole numbers with no gaps")
    grids = {}
    for d in decks:
        lv, rows = d.get("level"), d.get("rows", [])
        if len(rows) != Bm or any(len(r) != L for r in rows):
            errors.append(f"deck {lv}: needs {Bm} rows of {L} characters")
            continue
        for y, r in enumerate(rows):
            for x, ch in enumerate(r):
                if ch not in CATALOG:
                    errors.append(f"deck {lv} ({x},{y}): unknown character {ch!r}")
        grids[lv] = rows
    if errors:
        return errors, warnings, []

    def cell(lv, x, y):
        if lv not in grids or not (0 <= x < L and 0 <= y < Bm):
            return None
        return grids[lv][y][x]

    # Exterior: empty cells joined to the grid edge, plus everything outside the grid.
    exterior = {}
    for lv, rows in grids.items():
        ext, stack = set(), [(x, y) for x in range(L) for y in range(Bm)
                             if (x in (0, L - 1) or y in (0, Bm - 1)) and rows[y][x] == "."]
        while stack:
            p = stack.pop()
            if p in ext:
                continue
            ext.add(p)
            for dx, dy in DIRS.values():
                q = (p[0] + dx, p[1] + dy)
                if cell(lv, *q) == "." and q not in ext:
                    stack.append(q)
        exterior[lv] = ext
        holes = sum(1 for y in range(Bm) for x in range(L) if rows[y][x] == "." and (x, y) not in ext)
        if holes:
            warnings.append(f"deck {lv}: {holes} enclosed empty cells will be filled as structure")

    def is_ext(lv, x, y):
        return not (0 <= x < L and 0 <= y < Bm) or (x, y) in exterior[lv]

    # Regions: same character, 4-connected, per deck.
    regions, region_of = [], {}
    for lv, rows in grids.items():
        for y in range(Bm):
            for x in range(L):
                ch = rows[y][x]
                if ch in ".#" or (lv, x, y) in region_of:
                    continue
                cells, stack = [], [(x, y)]
                region_of[(lv, x, y)] = len(regions)
                while stack:
                    p = stack.pop()
                    cells.append(p)
                    for dx, dy in DIRS.values():
                        q = (p[0] + dx, p[1] + dy)
                        if cell(lv, *q) == ch and (lv, *q) not in region_of:
                            region_of[(lv, *q)] = len(regions)
                            stack.append(q)
                regions.append({"deck": lv, "ch": ch, "cells": cells})

    for r in regions:
        rule = CATALOG[r["ch"]][3]
        name = CATALOG[r["ch"]][0]
        lv, x0, y0 = r["deck"], *r["cells"][0]
        if rule == "aft" and not any(is_ext(lv, x - 1, y) for x, y in r["cells"]):
            errors.append(f"deck {lv} {name} at ({x0},{y0}): must touch the hull at the stern (empty space aft of it)")
        elif rule == "fore" and not any(is_ext(lv, x + 1, y) for x, y in r["cells"]):
            errors.append(f"deck {lv} {name} at ({x0},{y0}): must touch the hull at the bow")
        elif rule in ("any", "any_warn"):
            touches = any(is_ext(lv, x + dx, y + dy) for x, y in r["cells"] for dx, dy in DIRS.values())
            if not touches and rule == "any":
                errors.append(f"deck {lv} {name} at ({x0},{y0}): must touch the outside of the hull")
            elif not touches:
                warnings.append(f"deck {lv} {name} at ({x0},{y0}): has no windows (viewscreen only)")

    # Walkable graph.
    links = {}

    def link(a, b):
        links.setdefault(a, set()).add(b)
        links.setdefault(b, set()).add(a)

    for lv, rows in grids.items():
        for y in range(Bm):
            for x in range(L):
                ch = rows[y][x]
                if not CATALOG[ch][1]:
                    continue
                links.setdefault((lv, x, y), set())
                for dx, dy in ((1, 0), (0, 1)):
                    o = cell(lv, x + dx, y + dy)
                    if o and CATALOG[o][1] and (o == ch or (ch in OPEN and o in OPEN)):
                        link((lv, x, y), (lv, x + dx, y + dy))
                if ch in VERTICAL:
                    up, down = cell(lv + 1, x, y), cell(lv - 1, x, y)
                    if up == ch:
                        link((lv, x, y), (lv + 1, x, y))
                    if up != ch and down != ch and len(grids) > 1:
                        errors.append(f"deck {lv} {CATALOG[ch][0]} at ({x},{y}): needs the same cell on the deck above or below")
    for d in decks:
        lv = d["level"]
        for i, door in enumerate(d.get("doors", [])):
            x, y, dr = door.get("x"), door.get("y"), door.get("dir")
            if dr not in ("e", "s"):
                errors.append(f"deck {lv} door {i}: dir must be \"e\" or \"s\"")
                continue
            dx, dy = DIRS[dr]
            a, b = cell(lv, x, y), cell(lv, x + dx, y + dy)
            if not (a and b and CATALOG[a][1] and CATALOG[b][1]):
                errors.append(f"deck {lv} door at ({x},{y},{dr}): must sit between two walkable cells")
            elif a == b or (a in OPEN and b in OPEN):
                warnings.append(f"deck {lv} door at ({x},{y},{dr}): both sides are already open to each other")
            else:
                link((lv, x, y), (lv, x + dx, y + dy))
        for lab in d.get("labels", []):
            if cell(lv, lab.get("x", -1), lab.get("y", -1)) is None:
                errors.append(f"deck {lv} label {lab.get('text')!r}: outside the grid")

    present = {r["ch"] for r in regions}
    for ch, name in REQUIRED.items():
        if ch not in present:
            errors.append(f"ship has no {name}")
    for ch, msg in OPTIONAL_CORE.items():
        if ch not in present:
            warnings.append(msg)

    starts = [k for k in links if cell(*k) == "A"]
    seen, stack = set(starts), list(starts)
    while stack:
        for q in links[stack.pop()]:
            if q not in seen:
                seen.add(q)
                stack.append(q)
    if starts:
        for r in regions:
            if CATALOG[r["ch"]][1] and (r["deck"], *r["cells"][0]) not in seen:
                x0, y0 = r["cells"][0]
                errors.append(f"deck {r['deck']} {CATALOG[r['ch']][0]} at ({x0},{y0}): can't be reached from an airlock (add a door)")

    # Modules: core kinds summed across the ship, others one per region.
    modules, core_cells = [], {}
    for r in regions:
        kind = CATALOG[r["ch"]][2]
        if kind in CORE:
            core_cells[kind] = core_cells.get(kind, 0) + len(r["cells"])
        elif kind == "hardpoint":
            modules.append(("hardpoint", hardpoint_size(len(r["cells"])), len(r["cells"])))
        elif kind:
            modules.append((kind, module_size(len(r["cells"])), len(r["cells"])))
    for kind, n in sorted(core_cells.items()):
        modules.insert(0, (kind, module_size(n), n))
    return errors, warnings, modules


def main(paths):
    bad = False
    for p in paths:
        try:
            with open(p, encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError) as e:
            print(f"{p}: can't read: {e}")
            bad = True
            continue
        errors, warnings, modules = check(data)
        print(f"{p}: {len(errors)} errors, {len(warnings)} warnings")
        for e in errors:
            print("  ERROR  ", e)
        for w in warnings:
            print("  warning", w)
        for kind, size, n in modules:
            extra = f"  ({2 ** size} t)" if kind == "cargo" else ""
            print(f"  module  {kind:<13} size {size}  from {n} cells{extra}")
        bad |= bool(errors)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]) if len(sys.argv) > 1 else print(__doc__) or 2)
