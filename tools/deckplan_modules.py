#!/usr/bin/env python3
"""
Module-first, port/stbd-symmetric deck layout for generate_ship_blueprint.py.

In-lore idea: the interior is assembled from standard modules rotated into place,
and the hull is built around them. So instead of carving space, every deck is a set
of module polygons on the snap kit's grid (2 m wall pieces, 1 m half pieces), mirrored
about the centreline:

  core spine   centre module | turbolift P/S | stairs P/S | core closets (2 m bays)
  ring         2 m corridor around the core, 1 m 45 deg chamfers at the outer corners
  bands        dorsal / ventral rooms in 2 m bays, depth 4/3/2 m, fit to the hull
  caps         port / stbd end rooms (or the paired shuttle bays), chamfered to fit

Module walls land on the 1 m grid. Angles are 0/45/90 deg here because only those land
back on a square grid; 22.5 deg stays available in the kit's 16-direction corner rib.

Used with:  python3 tools/generate_ship_blueprint.py --layout modules
"""

from __future__ import annotations

import math
from typing import Any

import numpy as np
from matplotlib.path import Path as MPath

import generate_ship_blueprint as gsb
from deckplan_rings import SYSTEMS, verify_rings  # noqa: F401  (re-exported for main)

POCHE_M = 0.5
CORR_W = 2.0
CORE_Z0, CORE_Z1 = -4.0, -1.0      # core spine depth band (3 m), same on every deck
CENTRE_HALF = 2.0                  # centre column x in [-2, 2]: twin turbolifts (decks 3+) / warp core (decks 1-2)
ST_X = (2.0, 6.0)                  # stair pair: 4 m x 3 m well (kit stair 3.6 x 2.0)
CORE_BASE = 6.0
BAY = 2.0
CORNER_LEG = 1.0                   # corridor outer corner chamfer (1 m x 1 m diagonal)

CORE_CLOSETS = [
    ("HEAD", "utility", "head"),
    ("ODN JUNCTION", "utility", "eps"),
    ("JEFFERIES ACCESS", "utility", "jefferies"),
    ("DAMAGE CTRL LOCKER", "locker", "locker"),
    ("EMERGENCY STORES", "locker", "storage"),
]


def _programs_8() -> list[dict[str, Any]]:
    stores = [("STORES P", "STORES S", "locker", "storage", "fill:2")]
    return [
        {"title": "MAIN ENGINEERING & WARP CORE", "subtitle": "WARP CORE / EPS DISTRIBUTION / DAMAGE CONTROL",
         "centre": ("WARP CORE CHAMBER", "engineering", "warp_core"),
         "caps": [("AUX REACTOR CTRL", "DAMAGE CONTROL", "engineering", "tactical|workshop"),
                  ("EPS DISTRIBUTION P", "EPS DISTRIBUTION S", "engineering", "eps")],
         "dorsal": [("TOOL CRIB P", "TOOL CRIB S", "locker", "locker", "fill:2")],
         "ventral": [("TOOL CRIB P", "TOOL CRIB S", "locker", "locker", "fill:2")]},
        {"title": "CARGO HOLD & CORE MEZZANINE", "subtitle": "WARP CORE GALLERY / CARGO / LIFE SUPPORT",
         "centre": ("WARP CORE ATRIUM (OPEN BELOW)", "void", "core_void"),
         "caps": [("LIFE SUPPORT", "FAB BAY", "utility|engineering", "lifesupport|workshop"),
                  ("ATMOS RECYCLER", "CARGO OFFICE", "utility|hangar", "lifesupport|tactical")],
         "dorsal": [("CARGO HOLD P", "CARGO HOLD S", "hangar", "cargo", "2")] + stores,
         "ventral": stores},
        {"title": "PAIRED SHUTTLE BAYS (2-DECK HIGH)", "subtitle": "PORT & STBD RUNABOUT BAYS / FLIGHT OPS / EVA PREP",
         "hangar": True, "centre": "lifts",
         "caps": [("PORT SHUTTLE BAY", "STBD SHUTTLE BAY", "hangar", "shuttle_bay")],
         "dorsal": [("SHUTTLE MAINT", "FLIGHT CREW READY", "engineering|hangar", "workshop|briefing", "2"),
                    ("PARTS STORES P", "PARTS STORES S", "locker", "storage", "fill:2")],
         "ventral": [("EVA PRE-BREATHE", "SUIT LOCKERS", "hangar|locker", "eva", "2"),
                     ("SUIT LOCKERS P", "SUIT LOCKERS S", "locker", "eva", "fill:2")]},
        {"title": "SHUTTLE BAY MEZZANINE & AIRLOCK", "subtitle": "BAY GALLERIES / FLIGHT CONTROL / BERTH A-1",
         "hangar": True, "centre": "lifts",
         "caps": [("PORT BAY (OPEN BELOW)", "STBD BAY (OPEN BELOW)", "void", "hangar_void")],
         "dorsal": [("FLIGHT CONTROL", "CUSTOMS & SECURITY", "hangar|security", "flight_ctrl|armory", "2"),
                    ("SECURITY LOCKERS P", "SECURITY LOCKERS S", "locker", "locker", "fill:2")],
         "ventral": [("BERTH A-1 AIRLOCK", "EVA AIRLOCK", "hangar", "airlock", "2")] + stores},
        {"title": "CREW QUARTERS", "subtitle": "CREW CABINS / OFFICER CABINS / LAUNDRY",
         "centre": "lifts",
         "dorsal": [("CREW CABIN 05-P{n}", "CREW CABIN 05-S{n}", "quarters", "bunk2", "fill:2")],
         "caps": [("OFFICER CABIN 05-P", "OFFICER CABIN 05-S", "quarters", "officer_cabin"),
                  ("CREW SHOWERS P", "CREW SHOWERS S", "utility", "showers")],
         "ventral": [("CREW STORES", "LAUNDRY", "locker|utility", "storage|laundry", "fill:2")]},
        {"title": "TEN-FORWARD LOUNGE & MESS", "subtitle": "OBSERVATION LOUNGE / CREW MESS / GALLEY",
         "centre": "lifts",
         "caps": [("OBSERVATION LOUNGE", "CREW MESS", "lounge", "lounge|mess")],
         "dorsal": [("GALLEY", "PANTRY", "lounge|locker", "galley|storage", "2")] + stores,
         "ventral": stores},
        {"title": "SICKBAY, SCIENCE & CAPTAIN", "subtitle": "SICKBAY / ASTROMETRICS / READY ROOM",
         "centre": "lifts",
         "caps": [("SICKBAY", "ASTROMETRICS", "medical|science", "sickbay|astrometrics"),
                  ("CMO OFFICE", "CAPTAIN'S READY ROOM", "medical|command", "tactical|officer_cabin")],
         "dorsal": stores, "ventral": stores},
        {"title": "COMMAND BRIDGE", "subtitle": "HELM / CONN / TACTICAL / PANORAMIC CANOPY",
         "bridge": True, "centre": "lifts"},
    ]


# ---------------------------------------------------------------------------
# Polygon helpers (metres, x = beam, z = dorsal(-)/ventral(+))
# ---------------------------------------------------------------------------

def crect(x0: float, x1: float, z0: float, z1: float, c: dict[str, float] | None = None) -> list[tuple[float, float]]:
    """Rectangle with optional 45 deg chamfers: c = {'tl','tr','br','bl': leg}."""
    c = c or {}
    tl, tr, br, bl = c.get("tl", 0), c.get("tr", 0), c.get("br", 0), c.get("bl", 0)
    pts: list[tuple[float, float]] = []
    pts += [(x0, z0 + tl), (x0 + tl, z0)] if tl else [(x0, z0)]
    pts += [(x1 - tr, z0), (x1, z0 + tr)] if tr else [(x1, z0)]
    pts += [(x1, z1 - br), (x1 - br, z1)] if br else [(x1, z1)]
    pts += [(x0 + bl, z1), (x0, z1 - bl)] if bl else [(x0, z1)]
    out = []
    for p in pts:
        if not out or (abs(out[-1][0] - p[0]) > 1e-9 or abs(out[-1][1] - p[1]) > 1e-9):
            out.append(p)
    return out


def mirror(poly: list[tuple[float, float]]) -> list[tuple[float, float]]:
    return [(-x, z) for x, z in reversed(poly)]


def area(poly: list[tuple[float, float]]) -> float:
    s = 0.0
    for (x0, z0), (x1, z1) in zip(poly, poly[1:] + poly[:1]):
        s += x0 * z1 - x1 * z0
    return abs(s) * 0.5


def clip_z(poly: list[tuple[float, float]], zcut: float, keep_below: bool) -> list[tuple[float, float]]:
    """Clip a convex polygon by the line z = zcut; keep z <= zcut (keep_below=False) or z >= zcut."""
    def inside(p): return (p[1] >= zcut - 1e-9) if keep_below else (p[1] <= zcut + 1e-9)
    out = []
    n = len(poly)
    for i in range(n):
        a, b = poly[i], poly[(i + 1) % n]
        ia, ib = inside(a), inside(b)
        if ia:
            out.append(a)
        if ia != ib:
            t = (zcut - a[1]) / (b[1] - a[1])
            out.append((a[0] + t * (b[0] - a[0]), zcut))
    return out


class HullFit:
    """Exact test: is a point inside the deck's hab contour, at least POCHE_M from its edge?"""

    def __init__(self, contour: list[list[float]]) -> None:
        self.c = [(float(p[0]), float(p[1])) for p in contour]
        self.path = MPath(self.c + [self.c[0]])

    def ok(self, x: float, z: float, margin: float = POCHE_M) -> bool:
        if not self.path.contains_point((x, z)):
            return False
        for (x0, z0), (x1, z1) in zip(self.c, self.c[1:] + self.c[:1]):
            dx, dz = x1 - x0, z1 - z0
            L2 = dx * dx + dz * dz
            t = 0.0 if L2 < 1e-12 else max(0.0, min(1.0, ((x - x0) * dx + (z - z0) * dz) / L2))
            if math.hypot(x - (x0 + t * dx), z - (z0 + t * dz)) < margin - 1e-6:
                return False
        return True

    def poly_ok(self, poly: list[tuple[float, float]], margin: float = POCHE_M) -> bool:
        return all(self.ok(x, z, margin) and self.ok(-x, z, margin) for x, z in poly)


def fit_chamfered(fits: list[HullFit], x0: float, x1_opts, z0_opts, z1_opts, legs=(0, 1, 2, 3, 4),
                  outer=("tr", "br"), min_area=6.0):
    """Largest chamfered rect that fits every hull in `fits` (chamfers only on `outer` corners)."""
    best = None
    for x1 in x1_opts:
        for z0 in z0_opts:
            for z1 in z1_opts:
                if x1 - x0 < 2 or z1 - z0 < 2:
                    continue
                for la in legs:
                    for lb in legs:
                        if la * 2 > (z1 - z0) or lb * 2 > (z1 - z0) or max(la, lb) > (x1 - x0):
                            continue
                        c = {outer[0]: la, outer[1]: lb}
                        poly = crect(x0, x1, z0, z1, c)
                        a = area(poly)
                        if best is not None and a <= best[0]:
                            continue
                        if all(f.poly_ok(poly) for f in fits):
                            best = (a, poly, (x1, z0, z1, c))
    if best is None or best[0] < min_area:
        return None
    return best


# ---------------------------------------------------------------------------
# Deck assembly
# ---------------------------------------------------------------------------

class _Deck:
    def __init__(self, dn: int) -> None:
        self.dn = dn
        self.mods: list[dict[str, Any]] = []   # {name, dept, fixture, loops, door:(x,z,ang), shaft, void}

    def add(self, name, dept, fixture, poly, door=None, shaft=False, void=False, holes=None):
        self.mods.append({"name": name, "dept": dept, "fixture": fixture, "loops": [poly] + (holes or []),
                          "door": door, "shaft": shaft, "void": void})


def _pair(v: str) -> tuple[str, str]:
    a, _, b = v.partition("|")
    return a, (b or a)


def _band(deck: _Deck, fits: list[HullFit], items, C: float, side: str, deck_note: list[str]) -> None:
    """Fill one long side (dorsal or ventral) with mirrored rooms in 2 m bays."""
    zc = CORE_Z0 - CORR_W if side == "dorsal" else CORE_Z1 + CORR_W
    sgn = -1 if side == "dorsal" else 1
    nb = int(round((C + CORR_W) / BAY))
    # Expand items into (port, stbd, dept, fix, bays)
    plan = []
    left = nb
    for it in items:
        np_, ns, dept, fix, spec = it
        if spec.startswith("fill:"):
            k = int(spec.split(":")[1])
            i = 0
            while left > 0:
                take = min(k, left)
                plan.append((np_.replace("{n}", chr(65 + i)), ns.replace("{n}", chr(65 + i)), dept, fix, take))
                left -= take
                i += 1
        else:
            take = min(int(spec), left)
            if take > 0:
                plan.append((np_, ns, dept, fix, take))
                left -= take
    x = 0.0
    for np_, ns, dept, fix, take in plan:
        xa, xb = x, x + take * BAY
        x = xb
        outer_corner = ("tr" if side == "dorsal" else "br")
        best = None
        for d in (4, 3, 2):
            z0, z1 = (zc - d, zc) if side == "dorsal" else (zc, zc + d)
            for leg in (0, 1, 2):
                if leg > min(d, xb - xa):
                    continue
                poly = crect(xa, xb, z0, z1, {outer_corner: leg} if leg else None)
                if all(f.poly_ok(poly) for f in fits):
                    a = area(poly)
                    if best is None or a > best[0] + 1e-6:
                        best = (a, poly, d)
            if best:
                break
        if not best:
            continue
        _, poly, d = best
        dp_, ds = _pair(dept)
        fp, fs = _pair(fix)
        if d < 3 and dp_ != "locker":
            deck_note.append(f"D{deck.dn}: {np_} / {ns} only {d} m deep -> stores")
            np_, ns, dp_, ds, fp, fs = "STORES P", "STORES S", "locker", "locker", "storage", "storage"
        dx = min(0.5 * (xa + xb), C + 0.5)
        deck.add(ns, ds, fs, poly, door=(dx, zc, 0.0))
        deck.add(np_, dp_, fp, mirror(poly), door=(-dx, zc, 0.0))


def build_modules(raw_decks: list[dict[str, Any]], xs: np.ndarray, zs: np.ndarray, cell: float):
    if len(raw_decks) != 8:
        raise RuntimeError("--layout modules has programs for the 8-deck hero only so far")
    progs = _programs_8()
    fits = [HullFit(d["outer_contour_m"]) for d in raw_decks]
    notes: list[str] = []

    # Core length per deck: as many closet bays as leave >= 3 m caps; hangar decks share one
    def max_c(f: HullFit, need_cap: float) -> float:
        C = CORE_BASE
        while True:
            Cn = C + BAY
            ring = crect(-(Cn + CORR_W), Cn + CORR_W, CORE_Z0 - CORR_W, CORE_Z1 + CORR_W,
                         {k: 2.0 for k in ("tl", "tr", "br", "bl")})
            cap_pt_ok = f.ok(Cn + CORR_W + need_cap, -2.5)
            if not (f.poly_ok(ring) and cap_pt_ok):
                return C
            C = Cn

    decks_out = []
    for i, (dd, pg) in enumerate(zip(raw_decks, progs)):
        f = fits[i]
        deck = _Deck(dd["deck_num"])
        hangar_fits = [fits[2], fits[3]] if pg.get("hangar") else [f]
        C = CORE_BASE if (pg.get("hangar") or pg.get("bridge")) else max_c(f, 4.0)

        # --- core spine ---
        if pg["centre"] == "lifts":
            for sgn, tag in ((-1, "P"), (1, "S")):
                car = crect(*sorted((0.0, sgn * CENTRE_HALF)), CORE_Z0, CORE_Z1)
                deck.add(f"TURBOLIFT {tag}", "shaft", "turbolift", car,
                         door=(sgn * 1.0, CORE_Z0, 0.0), shaft=True)
        else:
            cn, cd, cf = pg["centre"]
            deck.add(cn, cd, cf, crect(-CENTRE_HALF, CENTRE_HALF, CORE_Z0, CORE_Z1),
                     door=None if cf == "core_void" else (0.0, CORE_Z1, 0.0), void=(cf == "core_void"))
        for sgn in (-1, 1):
            st = crect(*sorted((sgn * ST_X[0], sgn * ST_X[1])), CORE_Z0, CORE_Z1)
            deck.add("MAIN STAIRS" if sgn < 0 else "AUX STAIRS", "shaft",
                     "main_stairs" if sgn < 0 else "aux_stairs", st, door=(sgn * 4.0, CORE_Z0, 0.0), shaft=True)
        k = 0
        x = CORE_BASE
        while x < C - 1e-6:
            name, dept, fix = CORE_CLOSETS[k % len(CORE_CLOSETS)]
            zdoor = CORE_Z0 if k % 2 == 0 else CORE_Z1
            k += 1
            box = crect(x, x + BAY, CORE_Z0, CORE_Z1)
            deck.add(name, dept, fix, box, door=(x + 1.0, zdoor, 0.0))
            deck.add(name, dept, fix, mirror(box), door=(-(x + 1.0), zdoor, 0.0))
            x += BAY

        if pg.get("bridge"):
            # Open bridge wraps the core; fit the largest symmetric chamfered plate
            best = None
            for x1 in np.arange(C + 0.5, C + 8, 0.5):
                for z0 in np.arange(CORE_Z0 - 0.5, CORE_Z0 - 7, -0.5):
                    for z1 in np.arange(CORE_Z1 + 0.5, CORE_Z1 + 6, 0.5):
                        for leg in (0, 1, 2, 3, 4):
                            c = {k2: leg for k2 in ("tl", "tr", "br", "bl")}
                            poly = crect(-x1, x1, z0, z1, c)
                            a = area(poly)
                            if (best is None or a > best[0]) and f.poly_ok(poly):
                                best = (a, poly)
            if best:
                hole = list(reversed(crect(-C, C, CORE_Z0, CORE_Z1)))
                deck.add("CONN & HELM BRIDGE", "command", "bridge", best[1], holes=[hole])
            else:
                notes.append(f"D{deck.dn}: bridge plate does not fit")
            decks_out.append((deck, C, pg))
            continue

        # --- ring corridor (region 0) ---
        for leg in (CORNER_LEG, 2.0):
            ring = crect(-(C + CORR_W), C + CORR_W, CORE_Z0 - CORR_W, CORE_Z1 + CORR_W,
                         {k2: leg for k2 in ("tl", "tr", "br", "bl")})
            if f.poly_ok(ring):
                break
        if not f.poly_ok(ring):
            notes.append(f"D{deck.dn}: corridor ring clipped by hull")
        deck.corridor = [ring, list(reversed(crect(-C, C, CORE_Z0, CORE_Z1)))]

        # --- long sides ---
        _band(deck, [f], pg.get("dorsal", []), C, "dorsal", notes)
        _band(deck, [f], pg.get("ventral", []), C, "ventral", notes)

        # --- caps (paired shuttle bays on hangar decks) ---
        x0 = C + CORR_W
        caps = pg.get("caps", [])
        if caps:
            np_, ns, dept, fix = caps[0]
            res = fit_chamfered(hangar_fits, x0, np.arange(x0 + 3, x0 + 14, 1.0),
                                np.arange(-13.0, CORE_Z0 + 1.0, 1.0), np.arange(CORE_Z1 - 1.0, 8.0, 1.0),
                                outer=("tr", "br"), min_area=9.0)
            if res is None:
                notes.append(f"D{deck.dn}: no room for end caps")
            else:
                _, poly, (x1c, z0c, z1c, _) = res
                parts = [(caps[0], poly, z0c, z1c)]
                if len(caps) > 1 and (z1c - z0c) >= 7:
                    zs_ = float(round((z0c + z1c) / 2.0))
                    top = clip_z(poly, zs_, keep_below=False)
                    bot = clip_z(poly, zs_, keep_below=True)
                    parts = [(caps[0], top, z0c, zs_), (caps[1], bot, zs_, z1c)]
                elif len(caps) > 1:
                    notes.append(f"D{deck.dn}: cap too short to split; dropped {caps[1][0]} / {caps[1][1]}")
                for (np_, ns, dept, fix), pp, za, zb in parts:
                    dp_, ds = _pair(dept)
                    fp, fs = _pair(fix)
                    void = "void" in fp
                    lo_c = CORE_Z0 - CORR_W + 1.0
                    hi_c = CORE_Z1 + CORR_W - 1.0
                    zd = min(max(0.5 * (za + zb), max(za, lo_c) + 0.5), min(zb, hi_c) - 0.5)
                    deck.add(ns, ds, fs, pp, door=None if void else (x0, zd, math.pi / 2), void=void)
                    deck.add(np_, dp_, fp, mirror(pp), door=None if void else (-x0, zd, math.pi / 2), void=void)
        decks_out.append((deck, C, pg))
    return decks_out, notes


# ---------------------------------------------------------------------------
# Rasterise to the 0.5 m grid + DeckPlan
# ---------------------------------------------------------------------------

def _rasterise(loops: list[list[tuple[float, float]]], cx: np.ndarray, cz: np.ndarray) -> np.ndarray:
    verts, codes = [], []
    for lp in loops:
        verts += lp + [lp[0]]
        codes += [MPath.MOVETO] + [MPath.LINETO] * (len(lp) - 1) + [MPath.CLOSEPOLY]
    path = MPath(verts, codes)
    pts = np.stack([cx.ravel(), cz.ravel()], axis=1)
    return path.contains_points(pts).reshape(cx.shape)


def _walls_from_loops(regions: dict[int, list[list[tuple[float, float]]]]) -> list[dict[str, Any]]:
    """Shared wall segments: split every edge at any vertex lying on it, then dedupe."""
    verts = {(round(x, 4), round(z, 4)) for lps in regions.values() for lp in lps for x, z in lp}
    segs: dict[tuple, set[int]] = {}
    for rid, lps in regions.items():
        for lp in lps:
            for a, b in zip(lp, lp[1:] + lp[:1]):
                a = (round(a[0], 4), round(a[1], 4))
                b = (round(b[0], 4), round(b[1], 4))
                dx, dz = b[0] - a[0], b[1] - a[1]
                L2 = dx * dx + dz * dz
                if L2 < 1e-10:
                    continue
                ts = [0.0, 1.0]
                for v in verts:
                    t = ((v[0] - a[0]) * dx + (v[1] - a[1]) * dz) / L2
                    if 1e-6 < t < 1 - 1e-6:
                        px, pz = a[0] + t * dx, a[1] + t * dz
                        if abs(px - v[0]) < 1e-4 and abs(pz - v[1]) < 1e-4:
                            ts.append(t)
                ts.sort()
                for t0, t1 in zip(ts, ts[1:]):
                    p0 = (round(a[0] + t0 * dx, 4), round(a[1] + t0 * dz, 4))
                    p1 = (round(a[0] + t1 * dx, 4), round(a[1] + t1 * dz, 4))
                    key = tuple(sorted((p0, p1)))
                    segs.setdefault(key, set()).add(rid)
    walls = []
    for (p0, p1), rs in segs.items():
        rl = sorted(rs)
        left = rl[0]
        right = rl[1] if len(rl) > 1 else -1
        walls.append({"left": min(left, right), "right": max(left, right), "pts": [p0, p1]})
    return walls


def to_deckplans(decks_out, raw_decks, xs, zs, cell):
    Room = gsb.Room
    H, W = raw_decks[0]["hab_mask"].shape
    X, Z = np.meshgrid(xs, zs)
    cx = X - np.sign(X) * 1e-4          # mirror-consistent tie-break on wall lines
    cz = Z + 1e-4
    plans = []
    for (deck, C, pg), dd in zip(decks_out, raw_decks):
        hab = dd["hab_mask"]
        grid = np.where(hab, SYSTEMS, -1).astype(np.int32)
        regions: dict[int, list[list[tuple[float, float]]]] = {}
        rooms: dict[int, Any] = {}
        if getattr(deck, "corridor", None):
            m = _rasterise(deck.corridor, cx, cz) & hab
            grid[m] = 0
            regions[0] = deck.corridor
        doors = []
        door_dirs = []
        for rid, mod in enumerate(deck.mods, start=1):
            m = _rasterise(mod["loops"], cx, cz) & hab
            grid[m] = rid
            cells = [(int(z), int(x)) for z, x in zip(*np.where(m))]
            regions[rid] = mod["loops"]
            rooms[rid] = Room(rid, gsb.DEPT_STYLE[mod["dept"]]["tag"], mod["name"], mod["dept"], cells,
                              fixture=mod["fixture"], is_shaft=mod["shaft"], is_void=mod["void"])
        for rid, mod in enumerate(deck.mods, start=1):
            if mod["door"] is None:
                continue
            dx, dz, ang = mod["door"]
            other = 0 if regions.get(0) else None
            if other is None:  # bridge deck: shafts open onto the bridge
                other = next((r for r, mm in enumerate(deck.mods, start=1) if mm["fixture"] == "bridge"), None)
            if other is None or other == rid:
                continue
            doors.append((dx, dz, "H" if abs(math.cos(ang)) > 0.5 else "V", rid, other))
            door_dirs.append(ang)
        # Drop modules the grid could not hold (fully clipped)
        for rid in [r for r, rm in rooms.items() if not rm.cells]:
            del rooms[rid]
            regions.pop(rid, None)
        doors_kept = [(d, a) for d, a in zip(doors, door_dirs) if d[3] in rooms]
        dp = gsb.DeckPlan(
            deck_num=dd["deck_num"], y0=dd["y0"], y1=dd["y1"], title=pg["title"], subtitle=pg["subtitle"],
            raw_mask=dd["raw_mask"], hab_mask=hab, wing_mask=dd["raw_mask"] & (~hab), hull_segs=dd["hull_segs"],
            grid=grid, rooms=rooms, doors=[d for d, _ in doors_kept], win_xs=dd["win_xs"], canopy_xs=dd["canopy_xs"],
            bussard_xs=dd["bussard_xs"], win_spans=dd["win_spans"], canopy_spans=dd["canopy_spans"],
            hull_area_m2=dd["raw_area"], hab_area_m2=dd["hab_area"], outer_contour_m=dd.get("outer_contour_m", []),
        )
        dp.door_dirs = [a for _, a in doors_kept]
        dp.region_loops = regions
        dp.walls = _walls_from_loops(regions)
        plans.append(dp)
    return plans


def shafts_for_export(xs: np.ndarray, zs: np.ndarray, cell: float, n_decks: int) -> dict[str, Any]:
    def box(xa, xb, za, zb):
        ix = lambda v: int(round((v - (xs[0] - cell * 0.5)) / cell))
        iz = lambda v: int(round((v - (zs[0] - cell * 0.5)) / cell))
        return (ix(xa), ix(xb), iz(za), iz(zb))
    decks = list(range(1, n_decks + 1))
    return {
        "primary_decks": decks, "wet_decks": [], "aux_decks": decks,
        "corr_z0": box(0, 0, CORE_Z0 - CORR_W, 0)[2], "corr_z1": box(0, 0, CORE_Z0, 0)[2],
        "turbolift": box(-CENTRE_HALF, CENTRE_HALF, CORE_Z0, CORE_Z1),
        "main_stairs": box(-ST_X[1], -ST_X[0], CORE_Z0, CORE_Z1),
        "aux_stairs": box(ST_X[0], ST_X[1], CORE_Z0, CORE_Z1),
        "wet_riser": None,
    }


def check_symmetry(plans, xs: np.ndarray) -> list[str]:
    """Port/stbd mirror test on module ids by kind (name-independent)."""
    out = []
    i0 = int(np.argmin(np.abs(xs)))
    if abs(xs[i0]) > 1e-6:
        return ["x = 0 is not a cell centre; symmetry not checked"]
    k = min(i0, len(xs) - 1 - i0)
    for dp in plans:
        g = dp.grid[:, i0 - k:i0 + k + 1]
        kind = np.full(g.shape, -9, dtype=np.int32)
        kind[g == 0] = 0
        kind[g == SYSTEMS] = SYSTEMS
        for rid, rm in dp.rooms.items():
            kind[g == rid] = 100 + (1 if rm.is_shaft else 0) + (2 if rm.is_void else 0)
        kind[(g >= 0) & (kind == -9)] = 50
        diff = int((kind != kind[:, ::-1]).sum())
        if diff:
            out.append(f"D{dp.deck_num}: {diff} cells differ from their mirror")
    return out


def check_wall_lengths(plans) -> list[str]:
    """Interior walls (between two regions) should be whole 1 m kit lengths or 1 m diagonals."""
    out = []
    for dp in plans:
        bad = 0
        for w in dp.walls:
            (x0, z0), (x1, z1) = w["pts"]
            L = math.hypot(x1 - x0, z1 - z0)
            diag = abs(abs(x1 - x0) - abs(z1 - z0)) < 1e-6
            unit = (abs(x1 - x0) if diag else L)
            if abs(unit - round(unit)) > 1e-3:
                bad += 1
        if bad:
            out.append(f"D{dp.deck_num}: {bad} wall pieces off the 1 m kit grid")
    return out
