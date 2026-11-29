#!/usr/bin/env python3
"""
Trek-orientation deckplans: decks are horizontal (floors run nose to tail), numbered
from the top like Starfleet ships, and laid out as symmetric modules on the kit grid.

Per deck:
  hull band   0.5 m systems space inside the habitable outline
  outer rooms extruded outward from each side of an octagonal ring corridor
              (sides, 45 deg chamfers, fore and aft ends); depth fitted to the hull
  ring        2 m corridor, octagon inscribed so outer rooms get >= 4 m depth
  inner zone  centreline spine + fore/aft cross spokes around the lift core,
              inner rooms in four quadrants; 'span' rooms swallow the spine
              (main engineering, the stern shuttle bay)

Every wall is a whole metre long, or a 45 deg run whose legs are whole metres.

  MPLCONFIGDIR=/tmp/mpl python3 tools/deckplan_trek.py
writes docs/screens/hero_ship_blueprint_trek.png and data/deckplans/gemini_corvette_deckplan_trek.json
"""

from __future__ import annotations

import json
import math
import os
import sys
from typing import Any

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_ship_blueprint as gsb  # noqa: E402
from deckplan_modules import crect, mirror, area, _rasterise, _walls_from_loops  # noqa: E402
from deckplan_rings import _dist_to  # noqa: E402

import matplotlib  # noqa: E402
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import matplotlib.patches as patches  # noqa: E402
from matplotlib.path import Path as MPath  # noqa: E402

HULL = "assets/models/ships/modular/hull_wedge.glb"
SCALE = 3.8
CELL = 0.5
DECK_H = 3.5
POCHE = 0.5
CORR = 2.0
ROOM_D = 4.0
CORE_Z = (-24.0, -14.0)        # whole lift + stair core (plan z = -ship Y; nose is negative / top of sheet)
LIFT_Z = (-24.0, -21.0)        # twin lifts, doors on their aft face onto the mid spoke
STAIR_Z = (-19.0, -14.0)       # stairwells aft of the mid spoke, flights running fore-aft
LIFT_X = (1.0, 3.0)
STAIR_X = (1.0, 4.0)           # 3 x 5 m well: 1.5 m landing (fore), 2.5 m flights, 1 m mid landing (~35 deg)
STAIR_LANDING = 1.5
# Hull fit (2026-11-29): outer rooms grow out toward the hull in 1 m strips so their outer walls follow it, and
# windows only go where a wall really is at the hull skin.
GROW_MARGIN = 0.15             # Fit margin for grown strips (the hab mask is already 1 m inside the skin)
GROW_MAX = 6.0                 # how much deeper a room may grow, metres
GROW_MAX_BIG = 14.0            # lounges, the bridge, cargo, stores, the shuttle bay
GROW_BIG = {"lounge", "bridge", "cargo", "storage"}   # not the stern ramp: the bay code needs its exact box
WIN_GAP = 3.0                  # a window needs the hull skin within this, at eye height (1.6 m) or just under the ceiling
WIN_FEAT_R = 3.0               # ... and hull window glass within this, unless the room is a view room
VIEW_ROOMS = {"bridge", "lounge"}
SQ2 = math.sqrt(2.0)

PROGRAMS: dict[int, dict[str, Any]] = {
    1: {"title": "MAIN BRIDGE", "subtitle": "DORSAL BRIDGE MODULE / HELM / CONN / TACTICAL / VIEWSCREEN",
        "kind": "dome", "room": ("MAIN BRIDGE", "command", "bridge"), "lifts": True, "stairs": False},
    2: {"title": "COMMAND & OFFICERS", "subtitle": "OBSERVATION LOUNGE / OFFICER COUNTRY / BRIEFING / COMPUTER CORE",
        "fore": [("OBSERVATION LOUNGE", None, "lounge", "lounge", 99, 14)],
        "fore_diag": [("CAPTAIN'S QUARTERS", "XO QUARTERS", "command", "officer_cabin", 99, 5)],
        "side": [("OFFICER CABIN 2-P{n}", "OFFICER CABIN 2-S{n}", "quarters", "officer_cabin", 4, 5, "fill")],
        "aft_diag": [("ODN HUB P", "ODN HUB S", "utility", "eps", 99, 4)],
        "aft": [("COMPUTER CORE", None, "science", "computer", 99, 8)],
        "inner_fore": [("BRIEFING ROOM", "CAPTAIN'S READY ROOM", "command", "briefing|officer_cabin", 6),
                       ("COMMS & OPS", "CONFERENCE ROOM", "command", "tactical|briefing", 99)],
        "inner_aft": [("SECURITY OFFICE", "BRIG", "security", "armory|brig", 6),
                      ("ENV CONTROL P", "ENV CONTROL S", "utility", "lifesupport", 99)]},
    3: {"title": "CREW DECK", "subtitle": "TEN-FORWARD CREW LOUNGE AT THE BOW / CREW QUARTERS ON THE WINDOW LINE / SICKBAY / UPPER ENGINEERING",
        "lounge": ("CREW LOUNGE (TEN-FORWARD)", "lounge", "lounge", 7),
        "fore": [("FORWARD STORES", None, "locker", "storage", 99, 10)],
        "fore_diag": [("STORES P", "STORES S", "locker", "storage", 99, 5)],
        "side": [("CREW CABIN 3-P{n}", "CREW CABIN 3-S{n}", "quarters", "bunk2", 4, 5, "fill")],
        "aft_diag": [("CREW HEAD P", "CREW HEAD S", "utility", "showers", 99, 4)],
        "aft": [("PLASMA MANIFOLD", None, "engineering", "eps", 99, 6)],
        "inner_fore": [("SICKBAY", "MED LAB", "medical", "sickbay|lab", 7),
                       ("GALLEY", "CMO OFFICE", "lounge|medical", "galley|tactical", 99)],
        "inner_aft": [("UPPER ENGINEERING", None, "engineering", "warp_core", 10, "span"),
                      ("DAMAGE CONTROL", "EPS CONTROL", "engineering", "workshop|eps", 99)]},
    4: {"title": "OPERATIONS, CARGO & SHUTTLE BAY", "subtitle": "CARGO HOLDS / MAIN ENGINEERING / STERN SHUTTLE BAY & RAMP",
        "fore": [("FORWARD CARGO HOLD", None, "hangar", "cargo", 99, 12)],
        "fore_diag": [("ASTROMETRICS", "SCIENCE LAB", "science", "astrometrics|lab", 99, 12)],
        "side": [("BERTH A-1 AIRLOCK", "BERTH A-2 AIRLOCK", "hangar", "airlock", 4, 5),
                 ("CARGO BAY P{n}", "CARGO BAY S{n}", "hangar", "cargo", 6, 14, "fill")],
        "aft_diag": [("EVA PREP", "SUIT LOCKERS", "hangar|locker", "eva", 99, 5)],
        "aft": [("STERN RAMP", None, "hangar", "shuttle_bay", 99, 16)],
        "bay": ("MAIN SHUTTLE BAY & STERN RAMP", "hangar", "shuttle_bay"),
        "inner_fore": [("CARGO HOLD P", "CARGO HOLD S", "hangar", "cargo", 99)],
        "inner_aft": [("MAIN ENGINEERING", None, "engineering", "warp_core", 10, "span")]},
    5: {"title": "VENTRAL SENSOR DOME", "subtitle": "LADDER ACCESS FROM DECK 4 / DEFLECTOR & SENSOR PALLETS",
        "kind": "dome", "room": ("SENSOR DOME", "science", "avionics"), "lifts": False, "stairs": False},
}


def _pair(v: str) -> tuple[str, str]:
    a, _, b = v.partition("|")
    return a, (b or a)


# ---------------------------------------------------------------------------
# Hull slicing (horizontal decks)
# ---------------------------------------------------------------------------

def slice_decks() -> tuple[list[dict[str, Any]], np.ndarray, np.ndarray, dict[str, Any]]:
    hull = gsb.load_glb_hull(HULL, SCALE)
    comps = []
    for c in hull["components"]:
        t = np.stack([c["tris"][:, :, 0], c["tris"][:, :, 2], -c["tris"][:, :, 1]], axis=2)
        comps.append({**c, "tris": t, "ymin": float(t[:, :, 1].min()), "ymax": float(t[:, :, 1].max())})
    bmin, bmax = hull["bounds_min"], hull["bounds_max"]
    xs = np.arange(math.floor(bmin[0]) - 2.0, math.ceil(bmax[0]) + 2.0 + 1e-6, CELL)
    xs = xs - xs[np.argmin(np.abs(xs))]  # x = 0 exactly on a cell centre for mirror checks
    zs = np.arange(math.floor(-bmax[1]) - 2.0, math.ceil(-bmin[1]) + 2.0 + 1e-6, CELL)
    decks = []
    top = float(bmin[2]) + 1.0     # dorsal is -Z: start at the top of the ship
    dn = 1
    lo = top
    while lo + DECK_H <= float(bmax[2]) - 0.5:
        fl, _ = gsb.rasterize_slice(comps, lo + 0.25, xs, zs)
        cl, _ = gsb.rasterize_slice(comps, lo + DECK_H - 0.65, xs, zs)
        _, segs = gsb.rasterize_slice(comps, lo + DECK_H * 0.45, xs, zs)
        hab = gsb.keep_largest_component(gsb.erode_disk(fl & cl, max(1, round(1.0 / CELL))))
        a = float(hab.sum()) * CELL * CELL
        if a > 20:
            feats = {}
            for name in ("HS_Window_Warm", "HS_Canopy_Glass"):
                t = hull["mat_tris"].get(name)
                if t is None:
                    continue
                m = (t[:, :, 2].max(1) >= lo) & (t[:, :, 2].min(1) <= lo + DECK_H)
                cen = t[m].mean(1)
                feats[name] = [(float(p[0]), float(-p[1])) for p in cen]
            decks.append({"deck": dn, "z_lo": lo, "z_hi": lo + DECK_H, "hab": hab, "segs": segs,
                          "area": a, "feats": feats})
            dn += 1
        lo += DECK_H
    hull["comps_t"] = comps
    return decks, xs, zs, hull


# ---------------------------------------------------------------------------
# Fitting
# ---------------------------------------------------------------------------

class Fit:
    def __init__(self, hab: np.ndarray, xs: np.ndarray, zs: np.ndarray) -> None:
        self.hab, self.xs, self.zs = hab, xs, zs
        self.d = _dist_to(~hab, CELL) - CELL * 0.5

    def ok(self, x: float, z: float, margin: float) -> bool:
        ix = int(round((x - self.xs[0]) / CELL))
        iz = int(round((z - self.zs[0]) / CELL))
        if not (0 <= iz < self.hab.shape[0] and 0 <= ix < self.hab.shape[1]):
            return False
        return bool(self.hab[iz, ix]) and self.d[iz, ix] - 0.36 >= margin - 1e-6

    def poly_ok(self, poly, margin: float = POCHE) -> bool:
        for (x0, z0), (x1, z1) in zip(poly, poly[1:] + poly[:1]):
            n = max(1, int(math.hypot(x1 - x0, z1 - z0) / 0.5))
            for k in range(n + 1):
                t = k / n
                x, z = x0 + t * (x1 - x0), z0 + t * (z1 - z0)
                if not (self.ok(x, z, margin) and self.ok(-x, z, margin)):
                    return False
        return True


def octagon(a: float, zf: float, za: float, cf: float, ca: float) -> list[tuple[float, float]]:
    """Symmetric octagon: half-width a, fore end zf (smaller z), aft end za, chamfer legs cf / ca."""
    pts = [(-(a - cf), zf), (a - cf, zf), (a, zf + cf), (a, za - ca), (a - ca, za), (-(a - ca), za), (-a, za - ca), (-a, zf + cf)]
    out = []
    for p in pts:
        if not out or (abs(out[-1][0] - p[0]) > 1e-9 or abs(out[-1][1] - p[1]) > 1e-9):
            out.append(p)
    if len(out) > 1 and abs(out[0][0] - out[-1][0]) < 1e-9 and abs(out[0][1] - out[-1][1]) < 1e-9:
        out.pop()
    return out


def fit_ring(fit: Fit, zc0: float, zc1: float):
    """Largest symmetric octagon (integer planes) whose every point keeps ROOM_D + POCHE from the hull."""
    m = POCHE + ROOM_D
    best = None
    for a in range(30, 6, -1):
        if not (fit.ok(a, zc0, m) and fit.ok(a, zc1, m)):
            continue
        fore = None
        for cf in range(0, a - 1):
            for zf in range(int(zc0) - 2, -90, -1):
                if not (fit.ok(a - cf, zf, m) and fit.ok(a, zf + cf, m)
                        and fit.poly_ok([(a - cf, zf), (a, zf + cf)], m)
                        and fit.poly_ok([(0.0, zf), (a - cf, zf)], m)):
                    break
                sc = 2 * a * (zc0 - zf) - cf * cf
                if fore is None or sc > fore[0]:
                    fore = (sc, zf, cf)
        aft = None
        for ca in range(0, a - 1):
            for za in range(int(zc1) + 2, 60):
                if not (fit.ok(a - ca, za, m) and fit.ok(a, za - ca, m)
                        and fit.poly_ok([(a, za - ca), (a - ca, za)], m)
                        and fit.poly_ok([(0.0, za), (a - ca, za)], m)):
                    break
                sc = 2 * a * (za - zc1) - ca * ca
                if aft is None or sc > aft[0]:
                    aft = (sc, za, ca)
        if fore is None or aft is None:
            continue
        _, zf, cf = fore
        _, za, ca = aft
        if not fit.poly_ok([(a, zf + cf), (a, za - ca)], m):
            continue
        poly = octagon(a, zf, za, cf, ca)
        ar = area(poly)
        if best is None or ar > best[0]:
            best = (ar, (a, zf, za, cf, ca))
    return best[1] if best else None


# ---------------------------------------------------------------------------
# Deck builder
# ---------------------------------------------------------------------------

class Deck:
    def __init__(self, dn: int) -> None:
        self.dn = dn
        self.mods: list[dict[str, Any]] = []
        self.corridor: list[list[tuple[float, float]]] = []
        self.notes: list[str] = []

    def add(self, name, dept, fix, poly, door=None, shaft=False, void=False, holes=None, window=False):
        self.mods.append({"name": name, "dept": dept, "fixture": fix, "loops": [poly] + (holes or []),
                          "door": door, "shaft": shaft, "void": void, "window": window})


def _edge_rooms(deck: Deck, fit: Fit, p0, p1, items, mirror_it: bool, centred: bool, windows) -> None:
    """Rooms extruded outward from edge p0 -> p1 (outward normal on the right of travel for stbd edges)."""
    ex, ez = p1[0] - p0[0], p1[1] - p0[1]
    L = math.hypot(ex, ez)
    if L < 1.0:
        return
    ux, uz = ex / L, ez / L
    nx, nz = -uz, ux                  # left-hand normal; edges are ordered so this points out of the ring
    diag = abs(abs(ux) - abs(uz)) < 1e-6
    unit = SQ2 if diag else 1.0      # 45 deg edges are measured in 1 m-leg diagonal units
    n_units = int(round(L / unit))
    # Expand items into (name_a, name_b, dept, fix, units, dmax)
    plan = []
    left = n_units if not centred else n_units
    for it in items:
        na, nb, dept, fix, w, dmax = it[:6]
        fill = len(it) > 6 and it[6] == "fill"
        wu = w * (1 if not diag else 1)
        if fill:
            i = 0
            while left > 0:
                take = min(wu, left)
                plan.append((na.replace("{n}", chr(65 + i)), (nb or na).replace("{n}", chr(65 + i)), dept, fix, take, dmax))
                left -= take
                i += 1
        else:
            take = min(wu, left)
            if take > 0:
                plan.append((na, nb, dept, fix, take, dmax))
                left -= take
    if left > 0 and plan:
        na, nb, dept, fix, take, dmax = plan[-1]
        plan[-1] = (na, nb, dept, fix, take + left, dmax)
    s = 0.0
    for na, nb, dept, fix, take, dmax in plan:
        s0, s1 = s, s + take * unit
        s = s1
        a0 = (p0[0] + ux * s0, p0[1] + uz * s0)
        a1 = (p0[0] + ux * s1, p0[1] + uz * s1)
        best = None
        for d in range(int(min(dmax, 30)), 1, -1):
            poly = [a0, a1, (a1[0] + nx * d, a1[1] + nz * d), (a0[0] + nx * d, a0[1] + nz * d)]
            if fit.poly_ok(poly):
                best = (d, poly)
                break
        if best is None:
            deck.notes.append(f"D{deck.dn}: {na} does not fit")
            continue
        d, poly = best
        dp_, ds = _pair(dept)
        fp, fs = _pair(fix)
        if (d >= 3 or dp_ == "locker") and fp != "shuttle_bay":
            big = fp in GROW_BIG or fs in GROW_BIG
            poly = _grow_edge(poly, 2, fit, GROW_MAX_BIG if big else GROW_MAX)
        if d < 3 and dp_ != "locker":
            deck.notes.append(f"D{deck.dn}: {na} only {d} m deep -> stores")
            na, nb, dp_, ds, fp, fs = "STORES", "STORES", "locker", "locker", "storage", "storage"
        mid = ((a0[0] + a1[0]) / 2, (a0[1] + a1[1]) / 2)
        ang = math.atan2(uz, ux)
        win = any(_near_poly(w, poly, 1.6) for w in windows)
        if centred:
            deck.add(na, dp_, fp, poly, door=(mid[0], mid[1], ang), window=win)
            deck.mods[-1]["outer"] = True
        else:
            deck.add(nb or na, ds, fs, poly, door=(mid[0], mid[1], ang), window=win)
            deck.mods[-1]["outer"] = True
            if mirror_it:
                deck.add(na, dp_, fp, mirror(poly), door=(-mid[0], mid[1], ang), window=win)
                deck.mods[-1]["outer"] = True


def _signed_area(poly) -> float:
    return 0.5 * sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(poly, poly[1:] + poly[:1]))


def _grow_edge(poly, i: int, fit: "Fit", max_extra: float, blocked=None):
    """Push edge i (poly[i] -> poly[i+1]) outward toward the hull in strips one kit unit wide (1 m, or a 1 m-leg
    diagonal on 45 deg edges), in whole metres of depth. Each strip goes as deep as the hull allows, up to
    max_extra; on square edges a 1 m change in depth between neighbouring strips becomes a 45 deg cut, bigger ones
    a step. Returns the new polygon."""
    n_v = len(poly)
    p, q = poly[i], poly[(i + 1) % n_v]
    ex, ez = q[0] - p[0], q[1] - p[1]
    L = math.hypot(ex, ez)
    if L < 0.9:
        return poly
    ux, uz = ex / L, ez / L
    diag = abs(abs(ux) - abs(uz)) < 1e-6
    if not diag and abs(ux) > 1e-6 and abs(uz) > 1e-6:
        return poly                                     # only 0 / 45 / 90 deg edges grow
    unit = SQ2 if diag else 1.0
    N = int(round(L / unit))
    if N < 1 or abs(N * unit - L) > 1e-3:
        return poly
    # outward normal: away from the polygon's inside
    nx, nz = (uz, -ux) if _signed_area(poly) > 0 else (-uz, ux)
    kmax = int(max_extra + 1e-6)                        # depth goes in whole metres along the normal

    def P(sj: float, k: float):
        return (p[0] + ux * sj * unit + nx * k, p[1] + uz * sj * unit + nz * k)

    ks = []
    for j in range(N):
        k = 0
        while k < kmax and fit.poly_ok([P(j, 0), P(j + 1, 0), P(j + 1, k + 1), P(j, k + 1)], GROW_MARGIN) and not (
                blocked is not None and blocked([P(j + a_, k + b_) for a_ in (0.1, 0.5, 0.9) for b_ in (0.1, 0.5, 0.9)])):
            k += 1
        ks.append(k)
    if not any(ks):
        return poly
    # 45 deg cuts between strips whose depth differs by one unit; a strip is cut on one side at most
    top = [[k, k] for k in ks]                          # (left, right) top heights per strip
    claimed = [False] * N
    for j in range(N - 1 if not diag else 0):          # on 45 deg edges a cut would be off-angle: steps only
        a, b = ks[j], ks[j + 1]
        if b == a + 1 and not claimed[j + 1]:
            top[j + 1][0] = a                           # rise across strip j+1
            claimed[j + 1] = True
        elif b == a - 1 and not claimed[j]:
            top[j][1] = b                               # fall across strip j
            claimed[j] = True
    pts = []
    for j in range(N):
        for v in (P(j, top[j][0]), P(j + 1, top[j][1])):
            v = (round(v[0], 4), round(v[1], 4))
            if not pts or abs(pts[-1][0] - v[0]) > 1e-6 or abs(pts[-1][1] - v[1]) > 1e-6:
                pts.append(v)
    new = list(poly[:i + 1]) + pts + list(poly[i + 1:])
    # drop duplicate and collinear points
    out = []
    for v in new:
        if out and abs(out[-1][0] - v[0]) < 1e-6 and abs(out[-1][1] - v[1]) < 1e-6:
            continue
        out.append(v)
    if len(out) > 1 and abs(out[0][0] - out[-1][0]) < 1e-6 and abs(out[0][1] - out[-1][1]) < 1e-6:
        out.pop()
    changed = True
    while changed and len(out) > 3:
        changed = False
        for k in range(len(out)):
            a, b, c = out[k - 1], out[k], out[(k + 1) % len(out)]
            cr = (b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0])
            dot = (b[0] - a[0]) * (c[0] - b[0]) + (b[1] - a[1]) * (c[1] - b[1])
            if abs(cr) < 1e-6 and dot > 0:
                out.pop(k)
                changed = True
                break
    return out


def _grow_all(poly, fit: "Fit", max_extra: float, skip=lambda a, b: False, blocked=None):
    """Grow every edge of poly (except the ones skip(a, b) names) toward the hull."""
    edges = [(poly[k], poly[(k + 1) % len(poly)]) for k in range(len(poly))]
    for a, b in edges:
        if skip(a, b):
            continue
        cur = None
        for k in range(len(poly)):
            if poly[k] == a and poly[(k + 1) % len(poly)] == b:
                cur = k
                break
        if cur is not None:
            poly = _grow_edge(poly, cur, fit, max_extra, blocked)
    return poly


def _near_poly(pt, poly, r) -> bool:
    x, z = abs(pt[0]), pt[1]
    xs_ = [p[0] for p in poly]
    zs_ = [p[1] for p in poly]
    return min(xs_) - r <= x <= max(xs_) + r and min(zs_) - r <= z <= max(zs_) + r


def _clip(poly, a, b, c):
    """Keep a*x + b*z <= c (convex polygon clip)."""
    out = []
    n = len(poly)
    for i in range(n):
        p, q = poly[i], poly[(i + 1) % n]
        fp = a * p[0] + b * p[1] - c
        fq = a * q[0] + b * q[1] - c
        if fp <= 1e-9:
            out.append(p)
        if (fp < -1e-9 and fq > 1e-9) or (fp > 1e-9 and fq < -1e-9):
            t = fp / (fp - fq)
            out.append((p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])))
    return out


def _inner_rooms(deck: Deck, inner, items, z_start: float, z_end: float, direction: int, side_x: float) -> None:
    """Fill a fore (direction=-1) or aft (+1) inner zone outward from the spoke at z_start."""
    z = z_start
    spine_open = True
    for it in items:
        na, nb, dept, fix, depth = it[:5]
        span = len(it) > 5 and it[5] == "span"
        z1 = z + direction * depth
        if direction < 0:
            z1 = max(z1, z_end)
            za, zb = z1, z
        else:
            z1 = min(z1, z_end)
            za, zb = z, z1
        if abs(zb - za) < 2:
            break
        slab = _clip(_clip(inner, 0, 1, zb), 0, -1, -za)
        dp_, ds = _pair(dept)
        fp, fs = _pair(fix)
        door_z = z
        if span:
            if len(slab) >= 3:
                deck.add(na, dp_, fp, slab, door=(0.0, door_z, 0.0) if spine_open else (side_x, (za + zb) / 2, math.pi / 2))
            spine_open = False
        else:
            stbd = _clip(slab, -1, 0, -1.0)
            if len(stbd) >= 3 and area(stbd) >= 6:
                door = (1.0, (za + zb) / 2, math.pi / 2) if spine_open else (side_x, (za + zb) / 2, math.pi / 2)
                deck.add(nb or na, ds, fs, stbd, door=door)
                deck.add(na, dp_, fp, mirror(stbd), door=(-door[0], door[1], door[2]))
        z = z1
        if (direction < 0 and z <= z_end) or (direction > 0 and z >= z_end):
            break
    deck.spine_cut = getattr(deck, "spine_cut", []) + ([] if spine_open else [direction])


def build_deck(dd: dict[str, Any], prog: dict[str, Any], xs, zs) -> Deck:
    deck = Deck(dd["deck"])
    fit = Fit(dd["hab"], xs, zs)
    zc0, zc1 = CORE_Z
    windows = dd["feats"].get("HS_Window_Warm", [])
    if prog.get("kind") == "dome":
        hz, hx = np.where(dd["hab"])
        zlo, zhi = int(math.ceil(zs[hz].min())), int(math.floor(zs[hz].max()))
        lift_box = crect(-LIFT_X[1], LIFT_X[1], LIFT_Z[0], LIFT_Z[1]) if prog.get("lifts") else None
        best = None
        for a in range(1, 12):
            if lift_box and a < LIFT_X[1]:
                continue
            for zf in range(zlo, zhi):
                for za in range(zf + 4, zhi + 1):
                    if lift_box and not (zf <= LIFT_Z[0] - 1 and za >= LIFT_Z[1] + 2):
                        continue  # the bridge must wrap the lifts with floor in front of their doors
                    for c in range(0, a):
                        poly = octagon(a, zf, za, c, c)
                        if lift_box and not all(MPath(poly + [poly[0]]).contains_point(q, radius=-1e-6) or
                                                any(abs(q[0] - v[0]) < 1e-6 and abs(q[1] - v[1]) < 1e-6 for v in poly)
                                                for q in lift_box):
                            continue
                        ar = area(poly)
                        if (best is None or ar > best[0]) and fit.poly_ok(poly):
                            best = (ar, poly)
        if best is None:
            deck.notes.append(f"D{deck.dn}: dome room does not fit")
            return deck
        holes = []
        if prog.get("lifts"):
            for sgn, tag in ((1, "S"), (-1, "P")):
                car = crect(*sorted((sgn * LIFT_X[0], sgn * LIFT_X[1])), LIFT_Z[0], LIFT_Z[1])
                deck.add(f"TURBOLIFT {tag}", "shaft", "turbolift", car, door=(sgn * 2.0, LIFT_Z[1], 0.0), shaft=True)
                holes.append(list(reversed(car)))
        name, dept, fix = prog["room"]
        door = None  # entered from the lifts, whose doors open onto it
        dome = [(float(x), float(z)) for x, z in best[1]]
        if prog.get("lifts"):
            dome = _grow_all(dome, fit, GROW_MAX_BIG)
        deck.add(name, dept, fix, dome, holes=holes, void=not prog.get("lifts"), door=door)
        return deck

    ring = fit_ring(fit, zc0 - CORR, zc1 + CORR)
    if ring is None:
        deck.notes.append(f"D{deck.dn}: no ring fits")
        return deck
    a, zf, za, cf, ca = ring
    O = octagon(a, zf, za, cf, ca)
    I = octagon(a - CORR, zf + CORR, za - CORR, max(0, cf - 1), max(0, ca - 1))
    deck.ring = ring

    # --- outer rooms on each ring edge (stbd half, mirrored) ---
    _edge_rooms(deck, fit, (a - cf, zf), (-(a - cf), zf), prog.get("fore", []), False, True, windows)
    if cf > 0:
        _edge_rooms(deck, fit, (a, zf + cf), (a - cf, zf), prog.get("fore_diag", []), True, False, windows)
    _edge_rooms(deck, fit, (a, za - ca), (a, zf + cf), prog.get("side", []), True, False, windows)
    if ca > 0:
        _edge_rooms(deck, fit, (a - ca, za), (a, za - ca), prog.get("aft_diag", []), True, False, windows)
    _edge_rooms(deck, fit, (-(a - ca), za), (a - ca, za), prog.get("aft", []), False, True, windows)

    # Big outer rooms (lounges, cargo, stores) also widen sideways into empty space beside them, out to the hull,
    # never into another room or the ring corridor.
    ring_path = MPath(O + [O[0]])
    def _on_ring(pt) -> bool:
        return ring_path.contains_point(pt, radius=0.02) or ring_path.contains_point(pt, radius=-0.02)
    for m in list(deck.mods):
        if m["fixture"] not in GROW_BIG or m["shaft"] or not m.get("outer"):
            continue
        others = [MPath(o["loops"][0] + [o["loops"][0][0]]) for o in deck.mods if o is not m]
        def blocked(pts, others=others) -> bool:
            return any(ring_path.contains_point(q) or any(op.contains_point(q) for op in others) for q in pts)
        poly = m["loops"][0]
        base = (poly[0], poly[1])
        m["loops"][0] = _grow_all(poly, fit, GROW_MAX_BIG, skip=lambda a, b, base=base: (a, b) == base or (_on_ring(a) and _on_ring(b)), blocked=blocked)

    # --- core: twin lifts, mid spoke, paired stairwells, closets either side of the centreline spine ---
    inner_side = a - CORR
    for sgn, tag in ((1, "S"), (-1, "P")):
        car = crect(*sorted((sgn * LIFT_X[0], sgn * LIFT_X[1])), LIFT_Z[0], LIFT_Z[1])
        deck.add(f"TURBOLIFT {tag}", "shaft", "turbolift", car, door=(sgn * 2.0, LIFT_Z[1], 0.0), shaft=True)
        st = crect(*sorted((sgn * STAIR_X[0], sgn * STAIR_X[1])), STAIR_Z[0], STAIR_Z[1])
        deck.add("MAIN STAIRS" if sgn < 0 else "AUX STAIRS", "shaft", "main_stairs" if sgn < 0 else "aux_stairs",
                 st, door=(sgn * 0.5 * (STAIR_X[0] + STAIR_X[1]), STAIR_Z[0], 0.0), shaft=True)
    closets = [("HEAD", "utility", "head"), ("JEFFERIES ACCESS", "utility", "jefferies"),
               ("ODN JUNCTION", "utility", "eps"), ("DAMAGE CTRL LOCKER", "locker", "locker")]
    k = 0
    for (bz0, bz1), x_start, zdoor in ((LIFT_Z, LIFT_X[1], LIFT_Z[0]), (STAIR_Z, STAIR_X[1], STAIR_Z[1])):
        x = x_start
        while x + 2 <= inner_side + 1e-6:
            nm, dp_, fx = closets[k % len(closets)]
            box = crect(x, x + 2, bz0, bz1)
            deck.add(nm, dp_, fx, box, door=(x + 1, zdoor, 0.0))
            deck.add(nm, dp_, fx, mirror(box), door=(-(x + 1), zdoor, 0.0))
            x += 2
            k += 1
        if inner_side - x >= 1:
            box = _clip(crect(x, inner_side + 3, bz0, bz1), *(1, 0, inner_side))
            deck.add("STORES", "locker", "storage", box, door=(x + (inner_side - x) / 2, zdoor, 0.0))
            deck.add("STORES", "locker", "storage", mirror(box), door=(-(x + (inner_side - x) / 2), zdoor, 0.0))

    # --- inner quadrants beyond the fore / aft spokes ---
    _inner_rooms(deck, I, prog.get("inner_fore", []), zc0 - CORR, zf + CORR, -1, inner_side)
    _inner_rooms(deck, I, prog.get("inner_aft", []), zc1 + CORR, za - CORR, +1, inner_side)

    # Bow crew lounge: everything fore of a line (ring included) becomes one room out to the hull
    if prog.get("lounge"):
        lname, ldept, lfix, gap = prog["lounge"]
        zl = zc0 - CORR - gap
        best = None
        for la in range(4, 30):
            for cf2 in range(0, la):
                for zf2 in range(int(zl) - 4, -90, -1):
                    poly = [(-(la - cf2), zf2), (la - cf2, zf2), (la, zf2 + cf2), (la, zl), (-la, zl), (-la, zf2 + cf2)]
                    if zf2 + cf2 > zl:
                        break
                    if not fit.poly_ok(poly):
                        break
                    ar = area(poly)
                    if best is None or ar > best[0]:
                        best = (ar, poly)
        if best is None:
            deck.notes.append(f"D{deck.dn}: bow lounge does not fit")
        else:
            lounge = [(float(x), float(z)) for x, z in best[1]]
            lounge = _grow_all(lounge, fit, GROW_MAX_BIG, skip=lambda a, b: abs(a[1] - zl) < 1e-6 and abs(b[1] - zl) < 1e-6)
            kept = []
            for m in deck.mods:
                if m["shaft"]:
                    kept.append(m)
                    continue
                poly = m["loops"][0]
                cz = sum(q[1] for q in poly) / len(poly)
                if cz < zl:
                    continue
                cut = _clip(poly, 0, -1, -zl)
                if len(cut) < 3 or area(cut) < 6:
                    continue
                m["loops"][0] = cut
                if m["door"] and m["door"][1] < zl:
                    zmax = max(q[1] for q in cut)
                    m["door"] = (m["door"][0], (zl + zmax) / 2, m["door"][2])
                kept.append(m)
            deck.mods = kept
            deck.add(lname, ldept, lfix, lounge, door=(0.0, zl, 0.0),
                     window=any(_near_poly(w, lounge, 1.6) for w in windows))
            O = _clip(O, 0, -1, -zl)

    # Stern shuttle bay: everything aft of engineering, ring included, plus the aft edge room (the ramp)
    if prog.get("bay"):
        eng = [m for m in deck.mods if m["fixture"] == "warp_core"]
        zb = max(p[1] for p in eng[0]["loops"][0]) if eng else zc1 + CORR
        ramp = [m for m in deck.mods if m["name"] == "STERN RAMP"]
        bay = _clip(O, 0, -1, -zb)
        if ramp:
            rp = ramp[0]["loops"][0]                     # a0, a1, a1+n*d, a0+n*d along the aft edge
            outer = [rp[2], rp[3]]
            i = next(k for k, q in enumerate(bay) if abs(q[0] - (a - ca)) < 1e-6 and abs(q[1] - za) < 1e-6)
            bay = bay[:i + 1] + outer + bay[i + 1:]
            deck.mods.remove(ramp[0])
        else:
            deck.notes.append(f"D{deck.dn}: stern ramp does not reach the hull")
        # Rooms inside the bay footprint go; side rooms beside it now open onto the bay floor
        bay_path = MPath(bay + [bay[0]])
        deck.mods = [m for m in deck.mods if not bay_path.contains_point(
            (sum(q[0] for q in m["loops"][0]) / len(m["loops"][0]), sum(q[1] for q in m["loops"][0]) / len(m["loops"][0])))]
        name, dept, fix = prog["bay"]
        deck.add(name, dept, fix, bay, door=(0.0, zb, 0.0))
        O = _clip(O, 0, 1, zb)

    # Corridor = ring octagon minus every module inside it
    holes = []
    for m in deck.mods:
        poly = m["loops"][0]
        cx = sum(p[0] for p in poly) / len(poly)
        cz = sum(p[1] for p in poly) / len(poly)
        # Only modules inside the (possibly lounge- or bay-clipped) ring octagon are holes in the corridor
        if MPath(O + [O[0]]).contains_point((cx, cz)) and MPath(I + [I[0]]).contains_point((cx, cz)):
            holes.append(list(reversed(poly)))
    deck.corridor = [O] + holes
    return deck


# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

DEPT = gsb.DEPT_STYLE


def to_plan(deck: Deck, dd, xs, zs) -> dict[str, Any]:
    hab = dd["hab"]
    X, Z = np.meshgrid(xs, zs)
    cx, cz = X - np.sign(X) * 1e-4, Z + 1e-4
    grid = np.where(hab, -3, -1).astype(np.int32)
    regions: dict[int, list] = {}
    if deck.corridor:
        grid[_rasterise(deck.corridor, cx, cz) & hab] = 0
        regions[0] = deck.corridor
    rooms = []
    for rid, m in enumerate(deck.mods, start=1):
        mask = _rasterise(m["loops"], cx, cz) & hab
        grid[mask] = rid
        regions[rid] = m["loops"]
        rooms.append({"id": rid, **{k: m[k] for k in ("name", "dept", "fixture", "shaft", "void", "window")},
                      "area_m2": round(area(m["loops"][0]) - sum(area(h) for h in m["loops"][1:]), 1),
                      "cells": int(mask.sum()), "door": m["door"]})
    walls = _walls_from_loops(regions)
    return {"deck": deck.dn, "grid": grid, "regions": regions, "rooms": rooms, "walls": walls,
            "notes": deck.notes, "ring": getattr(deck, "ring", None)}


def _ray_first(segs: np.ndarray, o, u) -> float | None:
    if len(segs) == 0:
        return None
    a = segs[:, 0, :]
    e = segs[:, 1, :] - a
    den = u[0] * e[:, 1] - u[1] * e[:, 0]
    ok = np.abs(den) > 1e-9
    w = a - np.asarray(o)
    t = (w[:, 0] * e[:, 1] - w[:, 1] * e[:, 0]) / np.where(ok, den, 1.0)
    sp = (w[:, 0] * u[1] - w[:, 1] * u[0]) / np.where(ok, den, 1.0)
    m = ok & (t > 0.01) & (sp >= 0.0) & (sp <= 1.0)
    return float(t[m].min()) if m.any() else None


def window_walls(plan: dict[str, Any], dd: dict[str, Any], hull: dict[str, Any]) -> tuple[list, dict]:
    """Outer wall pieces that get windows: hull skin within WIN_GAP at eye height, and hull window glass nearby
    (or a view room: bridge, lounge). Returns ([[a, b], ...] in plan metres, stats)."""
    def _segs(y: float) -> np.ndarray:
        o = []
        for c in hull["comps_t"]:
            if c["ymin"] <= y <= c["ymax"]:
                sg = gsb.slice_segments_y(c["tris"], y)
                if len(sg):
                    o.append(sg)
        return np.vstack(o) if o else np.zeros((0, 2, 2))
    # the floor is the ventral (+) side of the slice
    seg_sets = [_segs(dd["z_hi"] - 1.6), _segs(dd["z_lo"] + 0.5)]
    low_segs, high_segs = _segs(dd["z_hi"] - 0.95), _segs(dd["z_hi"] - 2.35)
    panes: list = []
    feats = list(dd["feats"].get("HS_Window_Warm", [])) + list(dd["feats"].get("HS_Canopy_Glass", []))
    rooms = {r["id"]: r for r in plan["rooms"]}
    out = []
    st = {"outer_m": 0.0, "window_m": 0.0, "near_hull_m": 0.0}
    for w in plan["walls"]:
        l, r = w["left"], w["right"]
        if min(l, r) >= 0:
            continue
        inside = r if l < 0 else l
        room = rooms.get(inside)
        (x0, z0), (x1, z1) = w["pts"]
        L = math.hypot(x1 - x0, z1 - z0)
        if L < 0.2:
            continue
        st["outer_m"] += L
        if room is None or room["shaft"] or (room["void"] and room["fixture"] != "avionics"):
            continue
        ux, uz = (x1 - x0) / L, (z1 - z0) / L
        mx, mz = (x0 + x1) * 0.5, (z0 + z1) * 0.5
        n = (uz, -ux)
        loops = plan["regions"][inside]
        if MPath(loops[0] + [loops[0][0]]).contains_point((mx + n[0] * 0.05, mz + n[1] * 0.05)):
            n = (-n[0], -n[1])
        # sample along the piece: every part must be at the skin
        k = max(1, int(round(L / 0.5)))
        near = True
        for i in range(k):
            t = (i + 0.5) / k
            o = (x0 + (x1 - x0) * t, z0 + (z1 - z0) * t)
            gs = [g for g in (_ray_first(sg, o, n) for sg in seg_sets) if g is not None]
            if not gs or min(gs) > WIN_GAP:
                near = False
                break
        if not near:
            continue
        st["near_hull_m"] += L
        view = room["fixture"] in VIEW_ROOMS
        glass = any(math.hypot(fx - mx, fz - mz) < WIN_FEAT_R + L * 0.5 for fx, fz in feats)
        if view or glass:
            out.append([[round(x0, 3), round(z0, 3)], [round(x1, 3), round(z1, 3)]])
            st["window_m"] += L
            # The matching pane on the outside: where the window's lower and upper edges meet the hull skin.
            nb = max(1, int(round(L / 2.0)))
            for i in range(nb):
                ta, tb = (i + 0.06) / nb, (i + 0.94) / nb
                quad = []
                ok = True
                for h, sg in ((0.95, low_segs), (2.35, high_segs)):
                    row = []
                    for t in (ta, tb):
                        o = (x0 + (x1 - x0) * t, z0 + (z1 - z0) * t)
                        g = _ray_first(sg, o, n)
                        if g is None or g > WIN_GAP + 2.0:
                            ok = False
                            break
                        row.append([round(o[0] + n[0] * (g + 0.03), 3), round(h, 3), round(o[1] + n[1] * (g + 0.03), 3)])
                    if not ok:
                        break
                    quad += row
                if ok:
                    panes.append(quad)       # low a, low b, high a, high b (x, height above the floor, z)
    st["panes"] = panes
    return out, st


def checks(plans, xs) -> list[str]:
    out = []
    i0 = int(np.argmin(np.abs(xs)))
    k = min(i0, len(xs) - 1 - i0)
    for p in plans:
        g = p["grid"]
        # doors
        for r in p["rooms"]:
            if r["door"] is None and not r["void"] and not r["shaft"] and r["fixture"] != "bridge":
                out.append(f"D{p['deck']}: {r['name']} has no door")
            if r["cells"] == 0:
                out.append(f"D{p['deck']}: {r['name']} has no floor cells")
        # walls: whole metres, or 45 deg with whole-metre legs
        bad = 0
        for w in p["walls"]:
            (x0, z0), (x1, z1) = w["pts"]
            dx, dz = abs(x1 - x0), abs(z1 - z0)
            L = math.hypot(dx, dz)
            ok = abs(L - round(L)) < 1e-3 or (abs(dx - dz) < 1e-3 and abs(dx - round(dx)) < 1e-3)
            if dx > 1e-6 and dz > 1e-6 and abs(dx - dz) > 1e-3:
                ok = False  # only 0 / 45 / 90 deg
            bad += 0 if ok else 1
        if bad:
            out.append(f"D{p['deck']}: {bad} wall pieces off the kit lengths")
        # mirror (walkable / systems pattern)
        sub = g[:, i0 - k:i0 + k + 1]
        kind = np.where(sub >= 0, 1, sub)
        diff = int((kind != kind[:, ::-1]).sum())
        if diff:
            out.append(f"D{p['deck']}: {diff} cells differ from mirror (hull mesh asymmetry)")
    return out


def render(plans, decks, xs, zs, out_png: str) -> None:
    n = len(plans)
    widths = []
    ext = []
    for dd in decks:
        hz, hx = np.where(dd["hab"])
        segs = dd["segs"]
        allx = list(xs[hx]) + (list(segs[:, :, 0].ravel()) if len(segs) else [])
        allz = list(zs[hz]) + (list(segs[:, :, 1].ravel()) if len(segs) else [])
        ext.append((min(allx) - 2, max(allx) + 2, min(allz) - 2, max(allz) + 2))
    x0 = min(e[0] for e in ext); x1 = max(e[1] for e in ext)
    z0 = min(e[2] for e in ext); z1 = max(e[3] for e in ext)
    fig = plt.figure(figsize=(4.2 * n + 1, 4.2 * (z1 - z0) / (x1 - x0) * 1.12 + 2.2), facecolor=gsb.BG_NAVY)
    fig.text(0.012, 0.975, "CS-04  //  GEMINI-CLASS CORVETTE  //  TREK ORIENTATION DECKPLANS (PROTOTYPE)",
             color=gsb.LCARS_AMBER, fontsize=15, fontweight="bold", family="monospace", va="top")
    fig.text(0.012, 0.952, "Decks numbered from the top. Floors run nose (top of sheet) to stern. "
             "Symmetric modules on the 1 m / 2 m kit grid, 0/45/90 deg walls. Hatched = hull systems band.",
             color=gsb.DIM_TEXT, fontsize=9, family="monospace", va="top")
    for i, (p, dd) in enumerate(zip(plans, decks)):
        ax = fig.add_axes([0.01 + i * (0.98 / n), 0.17, 0.98 / n - 0.008, 0.72])
        ax.set_facecolor(gsb.PANEL_BG)
        ax.set_xlim(x0, x1); ax.set_ylim(z1, z0); ax.set_aspect("equal")
        ax.set_xticks([]); ax.set_yticks([])
        for sp in ax.spines.values():
            sp.set_color("#213B59")
        for gx in range(int(x0 // 5) * 5, int(x1) + 1, 5):
            ax.axvline(gx, color=gsb.GRID_MINOR, lw=0.4, zorder=0)
        for gz in range(int(z0 // 5) * 5, int(z1) + 1, 5):
            ax.axhline(gz, color=gsb.GRID_MINOR, lw=0.4, zorder=0)
        g = p["grid"]
        siz, six = np.where(g == -3)
        if len(siz):
            from matplotlib.collections import PatchCollection, LineCollection
            ax.add_collection(PatchCollection([patches.Rectangle((xs[x] - CELL / 2, zs[z] - CELL / 2), CELL, CELL)
                                               for z, x in zip(siz, six)], facecolor="#101E2E", edgecolor="#2E4E6E",
                                              lw=0.1, hatch="xxxx", alpha=0.9, zorder=1))
        from matplotlib.collections import LineCollection
        if len(dd["segs"]):
            ax.add_collection(LineCollection(dd["segs"], colors=gsb.HULL_OUTLINE, linewidths=1.0, zorder=5))
        rooms_by = {r["id"]: r for r in p["rooms"]}
        for rid, loops in p["regions"].items():
            fc = DEPT["corridor"]["fill"] if rid == 0 else DEPT[rooms_by[rid]["dept"]]["fill"]
            verts, codes = [], []
            for lp in loops:
                verts += lp + [lp[0]]
                codes += [MPath.MOVETO] + [MPath.LINETO] * (len(lp) - 1) + [MPath.CLOSEPOLY]
            ax.add_patch(patches.PathPatch(MPath(verts, codes), facecolor=fc, edgecolor="none", zorder=2))
        for w in p["walls"]:
            solid = w["left"] < 0
            ax.plot([w["pts"][0][0], w["pts"][1][0]], [w["pts"][0][1], w["pts"][1][1]],
                    color=gsb.WALL_OUTER if solid else gsb.WALL_INNER, lw=0.9 if solid else 0.6, zorder=4)
        for r in p["rooms"]:
            if r["door"] is None:
                continue
            dx, dz, ang = r["door"]
            ca, sa = math.cos(ang), math.sin(ang)
            ax.plot([dx - 0.5 * ca, dx + 0.5 * ca], [dz - 0.5 * sa, dz + 0.5 * sa], color=gsb.DOOR_CYAN, lw=1.6, zorder=7)
        for name, col in (("HS_Window_Warm", gsb.WINDOW_WARM), ("HS_Canopy_Glass", gsb.CANOPY_CYAN)):
            pts = dd["feats"].get(name, [])
            if pts:
                ax.plot([q[0] for q in pts], [q[1] for q in pts], ".", color=col, ms=2.2, zorder=8)
        # labels
        legend = []
        num = 1
        for r in sorted(p["rooms"], key=lambda r: (r["door"][1] if r["door"] else 0, r["door"][0] if r["door"] else 0)):
            loops = p["regions"][r["id"]]
            poly = loops[0]
            cx = sum(q[0] for q in poly) / len(poly)
            cz = sum(q[1] for q in poly) / len(poly)
            if r["fixture"] == "turbolift":
                ax.text(cx, cz, "TL", color=gsb.LCARS_CYAN, fontsize=5, ha="center", va="center", family="monospace", zorder=9)
                continue
            if r["fixture"] in ("main_stairs", "aux_stairs"):
                ax.text(cx, cz, "ST", color=gsb.LCARS_AMBER, fontsize=5, ha="center", va="center", family="monospace", zorder=9)
                continue
            w = max(q[0] for q in poly) - min(q[0] for q in poly)
            if w >= len(r["name"]) * 0.62 and r["area_m2"] >= 25:
                ax.text(cx, cz, r["name"], color=gsb.BONE_WHITE, fontsize=5.2, fontweight="bold", ha="center",
                        va="center", family="monospace", zorder=9)
            elif r["fixture"] not in ("head", "jefferies", "eps", "locker", "storage") or r["area_m2"] >= 12:
                if r["name"] in [l.split(":", 1)[1] for l in legend]:
                    tag = [l.split(":", 1)[0] for l in legend if l.split(":", 1)[1] == r["name"]][0]
                else:
                    tag = f"{num:02d}"
                    num += 1
                    legend.append(f"{tag}:{r['name']}")
                ax.text(cx, cz, tag, color=DEPT[r["dept"]]["edge"], fontsize=4.8, ha="center", va="center",
                        family="monospace", zorder=9)
        prog = PROGRAMS.get(p["deck"], {})
        tot = sum(r["area_m2"] for r in p["rooms"])
        ax.set_title(f"DECK {p['deck']:02d}  //  {prog.get('title', '')}", color=gsb.LCARS_AMBER if p["deck"] in (1, 4) else gsb.LCARS_CYAN,
                     fontsize=8.5, fontweight="bold", family="monospace", loc="left")
        foot = [prog.get("subtitle", ""), f"{len(p['rooms'])} modules, {dd['area']:.0f} m2 habitable"]
        foot += ["  ".join(legend[j:j + 3]) for j in range(0, len(legend), 3)]
        ax.text(0.01, -0.005, "\n".join(foot), transform=ax.transAxes, color=gsb.DIM_TEXT, fontsize=4.6,
                family="monospace", va="top")
    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    fig.savefig(out_png, dpi=170, facecolor=gsb.BG_NAVY)
    plt.close(fig)


def main() -> None:
    decks, xs, zs, hull = slice_decks()
    plans = []
    for dd in decks:
        prog = PROGRAMS.get(dd["deck"])
        if prog is None:
            continue
        deck = build_deck(dd, prog, xs, zs)
        plans.append(to_plan(deck, dd, xs, zs))
    for p, dd in zip(plans, decks):
        p["window_walls"], wst = window_walls(p, dd, hull)
        p["hull_panes"] = wst["panes"]
        print(f"  Deck {p['deck']}: outer wall {wst['outer_m']:.0f} m, at the hull {wst['near_hull_m']:.0f} m, windows {wst['window_m']:.0f} m")
    for p in plans:
        for nt in p["notes"]:
            print("  [trek]", nt)
    for pr in checks(plans, xs):
        print("  [check]", pr)
    for p, dd in zip(plans, decks):
        rs = [r for r in p["rooms"] if not r["shaft"]]
        cabins = sum(1 for r in rs if r["fixture"] in ("bunk2", "officer_cabin"))
        print(f"  Deck {p['deck']}: {dd['area']:.0f} m2 hab, ring {p['ring']}, {len(rs)} rooms, {cabins} cabins")
    out_png = "docs/screens/hero_ship_blueprint_trek.png"
    render(plans, decks, xs, zs, out_png)
    out_json = "data/deckplans/gemini_corvette_deckplan_trek.json"
    payload = {
        "orientation": "trek_horizontal", "hull_glb": HULL, "world_scale": SCALE, "deck_height_m": DECK_H,
        "cell_m": CELL, "grid_origin_m": [float(xs[0]), float(zs[0])],
        "plane_axes": "x = beam (stbd +), z = -ship_Y (nose negative)",
        "core": {"z": list(CORE_Z), "lift_z": list(LIFT_Z), "stair_z": list(STAIR_Z), "lift_x": list(LIFT_X), "stair_x": list(STAIR_X), "stair_landing_m": STAIR_LANDING,
                 "corridor_w_m": CORR, "lift_decks": [1, 2, 3, 4], "stair_decks": [2, 3, 4], "ladder_decks": [4, 5]},
        "decks": [{
            "deck": p["deck"], "title": PROGRAMS[p["deck"]]["title"],
            "z_range_m": [round(dd["z_lo"], 2), round(dd["z_hi"], 2)],
            "subtitle": PROGRAMS[p["deck"]].get("subtitle", ""),
            "ring": p["ring"],
            "windows_m": [[round(a, 2), round(b, 2)] for a, b in dd["feats"].get("HS_Window_Warm", [])],
            "canopy_m": [[round(a, 2), round(b, 2)] for a, b in dd["feats"].get("HS_Canopy_Glass", [])],
            "window_walls_m": p["window_walls"],
            "hull_panes_m": p["hull_panes"],
            "rooms": [{k: v for k, v in r.items()} for r in p["rooms"]],
            "walls": [{"between": [w["left"], w["right"]], "pts_m": w["pts"]} for w in p["walls"]],
            "region_outlines_m": {str(k): v for k, v in p["regions"].items()},
            "grid": p["grid"].tolist(),
        } for p, dd in zip(plans, decks)],
    }
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(payload, f)
    print("  Wrote", out_png, "and", out_json)


if __name__ == "__main__":
    main()
