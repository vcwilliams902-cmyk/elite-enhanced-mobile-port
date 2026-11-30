#!/usr/bin/env python3
"""
Trek-orientation hero interior: deckplan JSON -> smooth v2 kit GLB + interior meta.

Reads `data/deckplans/gemini_corvette_deckplan_trek.json` (written by tools/deckplan_trek.py) and builds every deck
from its polygons instead of the 0.5 m grid: floors and ceilings are the room / corridor outlines (tessellated with
their holes), walls are the deckplan's shared wall segments (0 / 45 / 90 deg, whole-metre runs) dressed with the
ship_interior_kit_v2 partitions, hull bays and TNG portals.

Decks are numbered from the top (Deck 1 = bridge dome), but the geometry is stacked from the bottom: level
L = deck_count + 1 - deck sits at height (L - 1) * DECK_HEIGHT. Plan (x, z) maps to Blender (x, -z) and to Godot
(x, height, z), so the nose is Blender +Y / Godot -Z.

Outputs:
  assets/models/interiors/gemini_trek_5deck.glb
  data/deckplans/gemini_trek_interior_meta.json

Usage:
  blender --background --factory-startup --python tools/build_trek_interior_blender.py -- [--fast] [--previews]
"""

from __future__ import annotations

import argparse
import datetime
import json
import math
import os
import sys
from collections import defaultdict
from typing import Any

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
TOOLS = os.path.join(PROJECT, "tools")
if TOOLS not in sys.path:
    sys.path.insert(0, TOOLS)

import ship_interior_kit_v2 as kit  # noqa: E402
from mathutils import Vector  # type: ignore  # noqa: E402
from mathutils.geometry import tessellate_polygon  # type: ignore  # noqa: E402

PI = math.pi
DECK_H = kit.DECK_HEIGHT
WALL_H = kit.WALL_H
SLAB_H = kit.SLAB_H
PLAN = os.path.join(PROJECT, "data/deckplans/gemini_corvette_deckplan_trek.json")
OUT_GLB = os.path.join(PROJECT, "assets/models/interiors/gemini_trek_5deck.glb")
OUT_META = os.path.join(PROJECT, "data/deckplans/gemini_trek_interior_meta.json")
SHUTTLE_GLB = "res://assets/models/ships/modular/hull_shuttle.glb"
# Rooms built bespoke by their own v4 builders (deck number, room id). Everything inside or on the edge of such a
# room is theirs: floors, ceilings, every wall run on or inside its outline (partitions and lift surrounds too),
# doors, lift trim and furniture. No kit piece is left in or around them (2026-11-30: the user retired the kit).
# (3, 41) = Ten-Forward, tools/build_v4_lounge_blender.py; (1, 3) = Main Bridge, tools/build_v4_bridge_blender.py.
V4_ROOMS: set[tuple[int, int]] = {(3, 41), (1, 3)}


def _v4_test(polys: list[list[tuple[float, float]]]):
    """in_v4(point) for one deck: inside a v4 room's outline, or within 6 cm of its edge."""
    def in_v4(p: tuple[float, float]) -> bool:
        for poly in polys:
            n_ = len(poly)
            inside = False
            for i in range(n_):
                (x0, y0), (x1, y1) = poly[i], poly[(i + 1) % n_]
                if (y0 > p[1]) != (y1 > p[1]) and p[0] < x0 + (p[1] - y0) * (x1 - x0) / (y1 - y0):
                    inside = not inside
                if point_seg(p, (x0, y0), (x1, y1))[0] < 0.06:
                    return True
            if inside:
                return True
        return False
    return in_v4


def parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", default=PLAN)
    ap.add_argument("--out-glb", default=OUT_GLB)
    ap.add_argument("--out-meta", default=OUT_META)
    ap.add_argument("--fast", action="store_true")
    ap.add_argument("--previews", action="store_true")
    ap.add_argument("--no-v4", action="store_true", help="build the v4 rooms here too (the old kit versions)")
    return ap.parse_args(argv)


# ---------------------------------------------------------------------------------------------- small geometry
def bl(p: list[float] | tuple[float, float]) -> tuple[float, float]:
    """Plan (x, z) -> Blender (x, y)."""
    return (float(p[0]), -float(p[1]))


def g3(x: float, h: float, z: float) -> list[float]:
    """Plan x, height, plan z -> Godot position."""
    return [round(x, 3), round(h, 3), round(z, 3)]


def area2(poly: list[tuple[float, float]]) -> float:
    s = 0.0
    for (x0, y0), (x1, y1) in zip(poly, poly[1:] + poly[:1]):
        s += x0 * y1 - x1 * y0
    return s * 0.5


def centroid(poly: list[tuple[float, float]]) -> tuple[float, float]:
    a = area2(poly)
    if abs(a) < 1e-9:
        return (sum(p[0] for p in poly) / len(poly), sum(p[1] for p in poly) / len(poly))
    cx = cy = 0.0
    for (x0, y0), (x1, y1) in zip(poly, poly[1:] + poly[:1]):
        f = x0 * y1 - x1 * y0
        cx += (x0 + x1) * f
        cy += (y0 + y1) * f
    return (cx / (6 * a), cy / (6 * a))


def rect_bl(x0: float, x1: float, zp0: float, zp1: float) -> list[tuple[float, float]]:
    """Axis box given in plan coords, returned in Blender coords."""
    return [bl((x0, zp0)), bl((x1, zp0)), bl((x1, zp1)), bl((x0, zp1))]


def circle_bl(cx: float, cy: float, r: float, n: int = 16) -> list[tuple[float, float]]:
    return [(cx + r * math.cos(2 * PI * i / n), cy + r * math.sin(2 * PI * i / n)) for i in range(n)]


def emit_slab(loops: list[list[tuple[float, float]]], z: float, mat: str, col: str | None, up: bool, add_col: bool) -> None:
    """Tessellate an outline with holes and emit it as one flat face set (floor if up, ceiling if not)."""
    loops = [lp for lp in loops if len(lp) >= 3 and abs(area2(lp)) > 1e-4]
    if not loops:
        return
    vecs = [[Vector((x, y, z)) for x, y in lp] for lp in loops]
    tris = tessellate_polygon(vecs)
    flat = [v for lp in vecs for v in lp]
    verts = [(v.x, v.y, v.z) for v in flat]
    faces = []
    for t in tris:
        a, b, c = flat[t[0]], flat[t[1]], flat[t[2]]
        n = (b - a).cross(c - a)
        if n.length < 1e-9:
            continue
        if (n.z > 0) == up:
            faces.append((t[0], t[1], t[2]))
        else:
            faces.append((t[0], t[2], t[1]))
    if not faces:
        return
    kit.emit(mat, verts, faces, col=col)
    if add_col:
        for f in faces:
            tri = [(verts[i][0], verts[i][1]) for i in f]
            if abs(area2(tri)) < 1e-4:
                continue
            if area2(tri) < 0:
                tri = tri[::-1]
            kit.col_prism(tri, z - SLAB_H, z)


def floor_mat(room: dict[str, Any] | None) -> tuple[str, str | None]:
    if room is None:
        return kit.CARPET_TAN, None
    fix, dept = room["fixture"], room["dept"]
    if fix == "turbolift":
        return kit.GRATE, None
    if fix in ("head", "showers"):
        return kit.P, "tile_lt"
    if dept in ("engineering", "hangar", "utility", "locker", "security") or fix in ("cargo", "shuttle_bay", "airlock"):
        return kit.GRATE, None
    if fix in ("bridge", "lounge", "mess") or dept == "lounge":
        return kit.CARPET_CRIMSON, None
    if fix in ("bunk2", "officer_cabin") or dept in ("quarters", "command"):
        return kit.CARPET_TAN, None
    return kit.CARPET_TEAL, None


def tier_for(deck: int) -> str:
    return {1: "cmd", 2: "cmd", 3: "living", 4: "eng", 5: "eng"}.get(deck, "living")


# ---------------------------------------------------------------------------------------------- wall runs
def merge_walls(walls: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Join collinear touching segments that separate the same two regions into single runs (Blender coords)."""
    groups: dict[tuple, list[tuple[float, float, tuple[float, float], tuple[float, float]]]] = defaultdict(list)
    for w in walls:
        a, b = bl(w["pts_m"][0]), bl(w["pts_m"][1])
        dx, dy = b[0] - a[0], b[1] - a[1]
        L = math.hypot(dx, dy)
        if L < 1e-6:
            continue
        ux, uy = dx / L, dy / L
        if ux < -1e-9 or (abs(ux) < 1e-9 and uy < 0):
            ux, uy, a, b = -ux, -uy, b, a
        off = round(-uy * a[0] + ux * a[1], 3)
        key = (int(w["between"][0]), int(w["between"][1]), round(ux, 4), round(uy, 4), off)
        s0 = ux * a[0] + uy * a[1]
        s1 = ux * b[0] + uy * b[1]
        groups[key].append((s0, s1, a, b))
    runs = []
    for (l, r, ux, uy, _off), segs in groups.items():
        segs.sort()
        cur = None
        for s0, s1, a, b in segs:
            if cur is not None and s0 <= cur[1] + 1e-3:
                if s1 > cur[1]:
                    cur = (cur[0], s1, cur[2], b)
            else:
                if cur is not None:
                    runs.append({"l": l, "r": r, "a": cur[2], "b": cur[3]})
                cur = (s0, s1, a, b)
        if cur is not None:
            runs.append({"l": l, "r": r, "a": cur[2], "b": cur[3]})
    return runs


def point_seg(p: tuple[float, float], a: tuple[float, float], b: tuple[float, float]) -> tuple[float, float]:
    """(distance, t along a->b in metres)."""
    ax, ay = a
    dx, dy = b[0] - ax, b[1] - ay
    L2 = dx * dx + dy * dy
    if L2 < 1e-12:
        return (math.hypot(p[0] - ax, p[1] - ay), 0.0)
    t = max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - ay) * dy) / L2))
    return (math.hypot(p[0] - (ax + t * dx), p[1] - (ay + t * dy)), t * math.sqrt(L2))


# ---------------------------------------------------------------------------------------------- furniture
def place(cx: float, cy: float, z0: float, face_to: tuple[float, float], fn, back: float = 0.0, side: float = 0.0) -> None:
    """Call a kit prop builder at (cx, cy) turned so its front (+Y) faces `face_to`, pushed `back` metres away."""
    ang = math.atan2(face_to[1] - cy, face_to[0] - cx)
    rz = ang - PI * 0.5
    ox = -math.cos(ang) * back + math.cos(ang + PI * 0.5) * side
    oy = -math.sin(ang) * back + math.sin(ang + PI * 0.5) * side
    with kit.at(cx + ox, cy + oy, z0, rz=rz):
        fn()


def furnish(room: dict[str, Any], poly: list[tuple[float, float]], z0: float, door_bl: tuple[float, float] | None,
            meta: dict[str, Any], level: int) -> None:
    fix = room["fixture"]
    cx, cy = centroid(poly)
    face = door_bl if door_bl is not None else (cx, cy + 1.0)
    xs = [p[0] for p in poly]
    ys = [p[1] for p in poly]
    span = min(max(xs) - min(xs), max(ys) - min(ys))
    big = abs(area2(poly)) >= 30
    # Keep a clear 1.6 m in front of the door: shallow rooms get wall-hugging props or none at all.
    door_d = math.hypot(face[0] - cx, face[1] - cy) if door_bl is not None else 9.0
    if door_d < 2.4 and fix not in ("bunk2", "bunk4", "head", "showers", "galley"):
        return
    if fix in ("bunk2", "bunk4"):
        place(cx, cy, z0, face, kit.prop_bunk_unit, back=max(0.0, span * 0.5 - 0.9))
    elif fix == "officer_cabin":
        place(cx, cy, z0, face, kit.prop_captain_desk, back=max(0.0, span * 0.5 - 0.8))
    elif fix == "sickbay":
        for s in (-1.2, 1.2):
            place(cx, cy, z0, face, kit.prop_biobed, back=0.6, side=s)
    elif fix in ("lab", "astrometrics"):
        place(cx, cy, z0, face, kit.prop_lab_bench, back=max(0.0, span * 0.5 - 0.8))
        if big and fix == "astrometrics":
            place(cx, cy, z0, face, kit.prop_situation_table, back=-0.8)
    elif fix in ("lounge", "mess"):
        if fix == "lounge":
            place(cx, cy, z0, face, kit.prop_bar, back=max(0.0, span * 0.5 - 1.6))
        n = 4 if big else 2
        for i in range(n):
            ang = 2 * PI * i / n + 0.4
            r = min(3.2, span * 0.32)
            with kit.at(cx + math.cos(ang) * r, cy + math.sin(ang) * r, z0):
                kit.prop_cocktail_table()
    elif fix == "galley":
        place(cx, cy, z0, face, kit.prop_galley_wall, back=max(0.0, span * 0.5 - 0.5))
    elif fix in ("head",):
        place(cx, cy, z0, face, kit.prop_head_unit, back=max(0.0, span * 0.5 - 0.6))
    elif fix == "showers":
        for s in (-0.8, 0.8):
            place(cx, cy, z0, face, kit.prop_shower_unit, back=max(0.0, span * 0.5 - 0.6), side=s)
    elif fix in ("briefing", "tactical", "flight_ctrl", "computer"):
        place(cx, cy, z0, face, kit.prop_ops_table, back=min(1.0, max(0.0, door_d - 2.6)))
    elif fix in ("workshop", "eps", "lifesupport"):
        if big:
            place(cx, cy, z0, face, kit.prop_situation_table)
    elif fix == "cargo":
        k = 0
        for dx in (-1.5, 0.0, 1.5):
            for dy in (-1.2, 1.2):
                k += 1
                if abs(dx) > span * 0.4 or abs(dy) > span * 0.4:
                    continue
                if math.hypot(cx + dx - face[0], cy + dy - face[1]) < 2.4:
                    continue  # keep the doorway clear
                with kit.at(cx + dx, cy + dy, z0):
                    kit.crate((1.1, 1.1, 0.9 + 0.3 * (k % 2)), "crate", "tan" if k % 2 else "orange", rz=0.1 * k)
    elif fix == "brig":
        place(cx, cy, z0, face, kit.prop_bunk_unit, back=max(0.0, span * 0.5 - 0.9))


# ---------------------------------------------------------------------------------------------- build
def build(plan: dict[str, Any], out_glb: str, out_meta: str, fast: bool) -> dict[str, Any]:
    kit.reset_stores()
    decks = sorted(plan["decks"], key=lambda d: int(d["deck"]))
    n = len(decks)
    core = plan["core"]
    lift_z, stair_z = core["lift_z"], core["stair_z"]
    lift_x, stair_x = core["lift_x"], core["stair_x"]
    landing = float(core["stair_landing_m"])
    lift_decks, stair_decks, ladder_decks = core["lift_decks"], core["stair_decks"], core["ladder_decks"]

    def level(deck: int) -> int:
        return n + 1 - deck

    lift_lv = sorted(level(d) for d in lift_decks)
    stair_lv = sorted(level(d) for d in stair_decks)
    ladder_lv = sorted(level(d) for d in ladder_decks)

    meta: dict[str, Any] = {
        "ship_name": "GEMINI-CLASS CORVETTE", "registry": "CS-04", "orientation": "trek_horizontal",
        "deck_count": n, "deck_height_m": DECK_H, "deck_numbers_from_top": True,
        "deck_spawns": {}, "deck_titles": {}, "deck_hull_y": [], "stations": [], "sliding_doors": [],
        "lights": [], "trinket_anchors": [], "turbolift_boxes": [], "ladder_boxes": [], "windows": {},
        "kit_metrics": kit.KIT_METRICS,
    }
    warp: dict[str, Any] = {}
    stats = {"rooms": 0, "doors": 0, "runs": 0}

    # Warp core sits on the lowest deck that has a warp_core room, and rises through the one above it.
    core_rooms: dict[int, tuple[float, float]] = {}
    for dk in decks:
        regs = dk["region_outlines_m"]
        for r in dk["rooms"]:
            if r["fixture"] == "warp_core":
                core_rooms[level(int(dk["deck"]))] = centroid([bl(p) for p in regs[str(r["id"])][0]])
    core_base_lv = min(core_rooms) if core_rooms else None

    # Ladder from the sensor dome up into Deck 4's spine, through a 1 x 1 m hatch.
    ladder_xy_plan = (0.0, -16.5)
    ladder_box = rect_bl(ladder_xy_plan[0] - 0.5, ladder_xy_plan[0] + 0.5, ladder_xy_plan[1] - 0.5, ladder_xy_plan[1] + 0.5)

    for dk in decks:
        dn = int(dk["deck"])
        L = level(dn)
        z0 = (L - 1) * DECK_H
        zc = z0 + WALL_H
        kit.group(f"Deck{L}", tier_for(dn))
        regions = {int(k): [[bl(p) for p in lp] for lp in v] for k, v in dk["region_outlines_m"].items()}
        rooms = {int(r["id"]): r for r in dk["rooms"]}
        in_v4 = _v4_test([regions[rid_][0] for (d_, rid_) in V4_ROOMS if d_ == dn and rid_ in regions])
        meta["deck_titles"][str(L)] = f"DECK {dn:02d}: {dk['title']}"
        meta["deck_hull_y"].append(round(float(dk["z_range_m"][0]), 3))
        # Lit panes on the outside of the hull matching this deck's windows (x, height above this floor, z).
        meta.setdefault("hull_panes", []).extend({"level": L, "pts": q} for q in dk.get("hull_panes_m", []))
        # Window anchor: this deck's floor (ventral side of the slice) in hull-model units, plan origin.
        meta.setdefault("deck_anchor_by_level", {})[str(L)] = [0.0, 0.0, round(float(dk["z_range_m"][1]) / float(plan["world_scale"]), 4)]

        # ---- floors and ceilings -------------------------------------------------------------------------
        # The corridor is the ring octagon minus every module inside it. Tessellating that with its holes fails
        # where holes share edges, so the octagon is floored whole (only real openings cut out) and the modules
        # inside it lay their own floor 4 mm higher, with no collision of their own.
        ring_o = regions[0][0] if 0 in regions else None
        f_holes: list[list[tuple[float, float]]] = []
        c_holes: list[list[tuple[float, float]]] = []
        for rid, loops in regions.items():
            room = rooms.get(rid)
            if room is None:
                continue
            if room["fixture"] == "turbolift":
                if L != lift_lv[0]:
                    f_holes.append(loops[0][::-1])
                if L != lift_lv[-1]:
                    c_holes.append(loops[0][::-1])
            elif room["fixture"] in ("main_stairs", "aux_stairs"):
                xs_ = [p[0] for p in loops[0]]
                flights = rect_bl(min(xs_), max(xs_), stair_z[0] + landing, stair_z[1])
                if L != stair_lv[0]:
                    f_holes.append(flights[::-1])
                if L != stair_lv[-1]:
                    c_holes.append(flights[::-1])
        if core_base_lv is not None and L in core_rooms:
            cxy = core_rooms[core_base_lv]
            if L > core_base_lv:
                f_holes.append(circle_bl(cxy[0], cxy[1], 1.75)[::-1])
            if L < max(core_rooms):
                c_holes.append(circle_bl(cxy[0], cxy[1], 1.75)[::-1])
        if L == ladder_lv[-1]:
            f_holes.append(ladder_box[::-1])
        if ring_o is not None:
            emit_slab([ring_o] + f_holes, z0, kit.CARPET_TAN, None, up=True, add_col=True)
            emit_slab([ring_o] + c_holes, zc, kit.P, "ceil", up=False, add_col=False)

        def in_ring(poly: list[tuple[float, float]]) -> bool:
            if ring_o is None:
                return False
            c = centroid(poly)
            inside = False
            n_ = len(ring_o)
            for i in range(n_):
                (x0_, y0_), (x1_, y1_) = ring_o[i], ring_o[(i + 1) % n_]
                if (y0_ > c[1]) != (y1_ > c[1]) and c[0] < x0_ + (c[1] - y0_) * (x1_ - x0_) / (y1_ - y0_):
                    inside = not inside
            return inside

        for rid, loops in regions.items():
            if rid == 0 or (dn, rid) in V4_ROOMS or in_v4(centroid(loops[0])):
                continue
            room = rooms.get(rid)
            fix = room["fixture"] if room else "corridor"
            if room is not None and room.get("void") and fix != "avionics":
                continue
            inner = in_ring(loops[0])
            f_loops = [list(lp) for lp in loops]
            c_loops = [list(lp) for lp in loops]
            floor_on, ceil_on = True, not inner
            if fix == "turbolift":
                floor_on = L == lift_lv[0]
                ceil_on = L == lift_lv[-1]
            if fix in ("main_stairs", "aux_stairs"):
                xs_ = [p[0] for p in loops[0]]
                x0_, x1_ = min(xs_), max(xs_)
                if L != stair_lv[0]:
                    # Upper levels keep only the fore landing strip; the flights below come up through the rest.
                    f_loops = [rect_bl(x0_, x1_, stair_z[0], stair_z[0] + landing)]
            if fix == "warp_core" and core_base_lv is not None:
                cxy = core_rooms[core_base_lv]
                hole = circle_bl(cxy[0], cxy[1], 1.75)[::-1]
                if L > core_base_lv:
                    f_loops.append(hole)
                if L < max(core_rooms):
                    c_loops.append(hole)
            if floor_on:
                fm, fc = floor_mat(room)
                emit_slab(f_loops, z0 + (0.004 if inner else 0.0), fm, fc, up=True, add_col=not inner)
            if ceil_on:
                emit_slab(c_loops, zc, kit.P, "ceil", up=False, add_col=False)

        # ---- doors -----------------------------------------------------------------------------------------
        door_list = []   # (point_bl, room_id, width, room)
        for rid, room in rooms.items():
            if not room.get("door"):
                continue
            dx, dz, _ang = room["door"]
            loops = regions.get(rid)
            big = loops is not None and abs(area2(loops[0])) >= 120
            w = 2.4 if big else 1.6
            if loops is not None:
                xs_ = [q[0] for q in loops[0]]
                ys_ = [q[1] for q in loops[0]]
                if min(max(xs_) - min(xs_), max(ys_) - min(ys_)) <= 2.2:
                    w = 1.2  # 2 m closets side by side: narrow doors, so open leaves stay out of the next doorway
            if room["fixture"] in ("main_stairs", "aux_stairs"):
                continue  # the fore landing is open to the mid spoke
            door_list.append((bl((dx, dz)), rid, w, room))

        # ---- walls -----------------------------------------------------------------------------------------
        runs = merge_walls(dk["walls"])
        # Windows only where deckplan_trek.py found the wall at the hull skin with hull glass beside it (2026-11-29).
        win_spans = [(bl(w[0]), bl(w[1])) for w in dk.get("window_walls_m", [])]
        # Each door goes on one wall run: one that separates its room from the corridor if possible, else the
        # longest run through the door point. Doors near a run's end slide along it until the frame fits.
        door_run: dict[int, tuple[int, float]] = {}
        for di, (p, rid, w, room) in enumerate(door_list):
            best = None
            for ri, run in enumerate(runs):
                if rid not in (run["l"], run["r"]) or run["l"] < 0 or run["r"] < 0:
                    continue
                d, t = point_seg(p, run["a"], run["b"])
                if d > 0.12:
                    continue
                Lr = math.hypot(run["b"][0] - run["a"][0], run["b"][1] - run["a"][1])
                if Lr < w + 0.3:
                    continue
                lo_t, hi_t = w * 0.5 + 0.15, Lr - w * 0.5 - 0.15
                t = min(max(t, lo_t), hi_t)
                score = (1 if 0 in (run["l"], run["r"]) else 0, Lr)
                if best is None or score > best[0]:
                    best = (score, ri, t)
            if best is None and w > 1.2:
                # No run takes a door this wide (Ten-Forward's doorway is a 2 m gap between the sickbay walls, so it
                # had no door at all before 2026-11-30): narrow it until one fits.
                door_list[di] = (p, rid, 1.6 if w > 1.6 else 1.2, room)
                w = door_list[di][2]
                for ri, run in enumerate(runs):
                    if rid not in (run["l"], run["r"]) or run["l"] < 0 or run["r"] < 0:
                        continue
                    d, t = point_seg(p, run["a"], run["b"])
                    Lr = math.hypot(run["b"][0] - run["a"][0], run["b"][1] - run["a"][1])
                    if d > 0.12 or Lr < w + 0.3:
                        continue
                    t = min(max(t, w * 0.5 + 0.15), Lr - w * 0.5 - 0.15)
                    score = (1 if 0 in (run["l"], run["r"]) else 0, Lr)
                    if best is None or score > best[0]:
                        best = (score, ri, t)
            if best is not None:
                door_run[di] = (best[1], best[2])
            if os.environ.get("TREK_DOOR_DEBUG", "") in room["name"] and os.environ.get("TREK_DOOR_DEBUG"):
                cands = []
                for ri, run in enumerate(runs):
                    if rid in (run["l"], run["r"]):
                        d_, t_ = point_seg(p, run["a"], run["b"])
                        cands.append((ri, run["l"], run["r"], round(d_, 3), round(t_, 2), run["a"], run["b"]))
                print("[doordbg]", room["name"], p, "chosen", door_run.get(di), [c for c in cands if c[3] < 0.5])
        si = 0
        for run in runs:
            l, r = run["l"], run["r"]
            a, b = run["a"], run["b"]
            Lr = math.hypot(b[0] - a[0], b[1] - a[1])
            if Lr < 0.15:
                continue
            if in_v4(((a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5)):
                continue  # a v4 room builds this wall (and its door) itself
            ra, rb = rooms.get(l), rooms.get(r)
            fixes = {x["fixture"] for x in (ra, rb) if x}
            # Stair wells are open on their fore face (the landing) toward the mid spoke.
            if fixes & {"main_stairs", "aux_stairs"} and abs(a[1] - b[1]) < 1e-3 and abs(-a[1] - stair_z[0]) < 1e-3:
                continue
            si += 1
            stats["runs"] += 1
            if l < 0 or r < 0:
                inside = r if l < 0 else l
                if (dn, inside) in V4_ROOMS:
                    continue
                loops = regions.get(inside)
                if loops is None:
                    continue
                c = centroid(loops[0])
                mid = ((a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5)
                hint = (c[0] - mid[0], c[1] - mid[1])
                room = rooms.get(inside)
                if room is not None and room.get("void") and room["fixture"] != "avionics":
                    continue
                nb = max(1, int(round(Lr / 2.0)))
                base = ["pad", "panel", "screen", "locker"] if dn <= 3 else ["panel", "pipes", "locker", "pad"]
                kinds = []
                for i in range(nb):
                    t = (i + 0.5) / nb
                    c = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
                    kinds.append("window" if any(point_seg(c, wa, wb)[0] < 0.3 for wa, wb in win_spans) else base[(si + i) % len(base)])
                stats["window_bays"] = stats.get("window_bays", 0) + kinds.count("window")
                kit.wall_run(L, si, a, b, kinds, ends=(True, True), inward_hint=hint)
                continue
            slots = []
            run_i = runs.index(run)
            for di, (p, rid, w, room) in enumerate(door_list):
                if door_run.get(di, (-1, 0.0))[0] != run_i:
                    continue
                t = door_run[di][1]
                slots.append({"t": t, "width": w, "deck_num": dn, "accent": "cyan" if room["dept"] in ("command", "medical", "science") else "amber"})
                u = ((b[0] - a[0]) / Lr, (b[1] - a[1]) / Lr)
                dc = (a[0] + u[0] * t, a[1] + u[1] * t)
                meta["sliding_doors"].append({
                    "label": f"D{dn:02d}_{room['name'][:18]}_{rid}", "deck": L, "room": room["name"],
                    "style": "turbolift" if room["fixture"] == "turbolift" else "standard",
                    "pos": g3(dc[0], z0, -dc[1]), "rot_y": round(math.atan2(u[1], u[0]), 4),
                    "width": w + 0.25, "height": 2.45, "open_radius": 1.7 if w < 1.5 else (2.6 if w < 2 else 3.4),
                })
                stats["doors"] += 1
            kit.partition_run(z0, a, b, door_slots=slots)

        # ---- shafts, stairs, ladder -------------------------------------------------------------------------
        if L in lift_lv:
            for sgn in (-1, 1):
                x0_, x1_ = sorted((sgn * lift_x[0], sgn * lift_x[1]))
                c = bl(((x0_ + x1_) * 0.5, (lift_z[0] + lift_z[1]) * 0.5))
                if in_v4(c):
                    continue
                kit.glow("white", (c[0], c[1], zc - 0.04), (1.2, 2.0, 0.03))
                with kit.at(c[0], -lift_z[1] + 0.35, z0 + 2.9):
                    kit.decal("num%d" % dn, (0, 0, 0), 0.40, 0.40)
        if L in stair_lv and L != stair_lv[-1]:
            for sgn in (-1, 1):
                x0_, x1_ = sorted((sgn * stair_x[0], sgn * stair_x[1]))
                # Kit stair local frame: +x runs aft (Blender -Y), +y across the beam (Blender +X), landing at x = 0.
                with kit.at(x0_, -stair_z[0], 0.0, rz=-PI * 0.5):
                    kit.prop_uturn_stairs(z0, 0.0, 0.0, stair_z[1] - stair_z[0], x1_ - x0_, DECK_H,
                                          landing_m=landing, steps=10, close_under=(L == stair_lv[0]))
        if L == stair_lv[-1]:
            # Top of the stairs: guard the lane where a next flight would have started.
            for sgn in (-1, 1):
                x0_, x1_ = sorted((sgn * stair_x[0], sgn * stair_x[1]))
                lane = (x0_, (x0_ + x1_) * 0.5)
                zr = -(stair_z[0] + landing)
                kit.prop_catwalk_railing((lane[0] + 0.05, zr), (lane[1], zr), z0)
                kit.col_box(((lane[0] + lane[1]) * 0.5, zr, z0 + 0.55), (lane[1] - lane[0], 0.08, 1.1))
        if L in ladder_lv:
            lx, ly = bl(ladder_xy_plan)
            top = (ladder_lv[-1] - 1) * DECK_H + 1.2
            if L == ladder_lv[0]:
                bot = z0
                for sx in (-0.3, 0.3):
                    kit.box((lx + sx, ly - 0.45, (bot + top) * 0.5), (0.05, 0.06, top - bot), "steel_lt", 0.015, kit.GLOSS)
                zz = bot + 0.3
                while zz < top - 0.2:
                    kit.tube([(lx - 0.3, ly - 0.45, zz), (lx + 0.3, ly - 0.45, zz)], 0.02, "steel_lt", 6, kit.GLOSS, cap=False)
                    zz += 0.3
            else:
                kit.prop_catwalk_railing((lx - 0.5, ly + 0.55), (lx + 0.5, ly + 0.55), z0)
                kit.prop_catwalk_railing((lx + 0.55, ly - 0.5), (lx + 0.55, ly + 0.5), z0)
                kit.prop_catwalk_railing((lx - 0.55, ly - 0.5), (lx - 0.55, ly + 0.5), z0)

        # ---- warp core ---------------------------------------------------------------------------------------
        if core_base_lv is not None and L == core_base_lv:
            cxy = core_rooms[L]
            with kit.at(cxy[0], cxy[1], z0):
                kit.prop_warp_core(height_m=DECK_H * (max(core_rooms) - core_base_lv + 1) - 0.25)
            warp = {"pos": g3(cxy[0], z0, -cxy[1])}
        if core_base_lv is not None and L in core_rooms and L > core_base_lv:
            cxy = core_rooms[L]
            ring = circle_bl(cxy[0], cxy[1], 2.05, 12)
            for p0, p1 in zip(ring, ring[1:] + ring[:1]):
                kit.prop_catwalk_railing(p0, p1, z0)

        # ---- room dressing, stations, lights, spawns ------------------------------------------------------
        bridge_room = None
        for rid, room in rooms.items():
            loops = regions.get(rid)
            if not loops:
                continue
            stats["rooms"] += 1
            poly = loops[0]
            door_bl = bl(room["door"][:2]) if room.get("door") else None
            if room["fixture"] == "bridge":
                bridge_room = (room, poly)
                continue
            if (dn, rid) in V4_ROOMS:
                meta.setdefault("v4_rooms", []).append({"deck": dn, "level": L, "room": rid, "name": room["name"]})
                continue
            furnish(room, poly, z0, door_bl, meta, L)
            c = centroid(poly)
            if abs(area2(poly)) >= 12 and not room.get("shaft"):
                meta["lights"].append({"deck": L, "color": "warm" if dn in (2, 3) else "cool",
                                       "pos": g3(c[0], z0 + 3.0, -c[1]), "range": 9.0 if abs(area2(poly)) < 60 else 16.0,
                                       "energy": 1.1, "col": [1.0, 0.9, 0.8] if dn in (2, 3) else [0.88, 0.94, 1.0]})
            sid = {"cargo": "cargo_trade", "lounge": "lounge_bbs", "workshop": "eng_pool", "eps": "eng_pool",
                   "warp_core": "eng_pool", "officer_cabin": "capt_codex", "sickbay": "capt_codex"}.get(room["fixture"])
            if sid and not any(s["id"] == sid for s in meta["stations"]):
                labels = {
                    "cargo_trade": "CARGO MANIFEST CONSOLE\n[E] Commodities Market & Hold",
                    "lounge_bbs": "TEN-FORWARD OPS & BBS TABLE\n[E] Coalition Contracts & Replicator",
                    "eng_pool": "ENGINEERING SITUATION TABLE\n[E] Warp Core, Repairs & Outfitting",
                    "capt_codex": "CAPTAIN'S DESK & SHIP LOG\n[E] Ship Log, Crew & DCT Codex",
                }
                meta["stations"].append({"id": sid, "label": labels[sid], "pos": g3(c[0], z0 + 1.1, -c[1]), "radius": 2.8})
            if room["fixture"] == "shuttle_bay":
                xs_ = [p[0] for p in poly]
                ys_ = [p[1] for p in poly]
                aft_y = min(ys_)
                meta["parked_shuttle"] = {"glb": SHUTTLE_GLB, "pos": g3(c[0], z0 + 0.02, -(c[1] - 1.0)), "rot_y": round(PI, 4),
                                          "scale": 1.0}
                # Stern ramp: a hinged plate dropping out of the aft bulkhead, and the walk-off point at its top.
                ramp_w = min(8.0, (max(xs_) - min(xs_)) * 0.4)
                kit.box((0.0, aft_y + 0.35, z0 + 0.04), (ramp_w, 0.7, 0.08), "hazard", 0.01)
                kit.glow("amber", (0.0, aft_y + 0.72, z0 + 0.09), (ramp_w, 0.04, 0.02))
                for s in (-1, 1):
                    kit.glow("amber", (s * (ramp_w * 0.5 + 0.2), aft_y + 0.1, z0 + 1.5), (0.06, 0.06, 2.6))
                meta["stern_ramp"] = {"top": g3(0.0, z0, -(aft_y + 0.8)), "width": round(ramp_w, 2), "deck_level": L,
                                      "aft_z": round(-aft_y, 3)}
                meta["stations"].append({"id": "airlock_exit", "label": "STERN RAMP", "pos": g3(0.0, z0 + 1.1, -(aft_y + 1.6)),
                                         "radius": 3.2})
                meta["airlock_spawn"] = g3(0.0, z0 + 0.15, -(aft_y + 4.0))
                meta["default_boarding_deck"] = L

        if bridge_room is not None:
            room, poly = bridge_room
            # Chair sits fore of the lifts, facing the nose (+Y Blender = -Z Godot).
            chair = (0.0, -lift_z[0] + 2.3)
            if (dn, int(room["id"])) in V4_ROOMS:
                meta.setdefault("v4_rooms", []).append({"deck": dn, "level": L, "room": int(room["id"]), "name": room["name"]})
            else:
                kit.prop_bridge_command(z0, chair_xy=chair, aft_banks=[(-2.2, chair[1] - 1.4, 0.0, "systems_14", "keysA"),
                                                                        (2.2, chair[1] - 1.4, 0.0, "nav", "keysB")])
            cx_b, cy_b = chair
            meta["bridge_anchor"] = {
                "bridge_deck": L,
                "eye": g3(cx_b, z0 + 1.36, -cy_b),
                "stand_pos": g3(cx_b + 0.62, z0 + 0.15, -cy_b),
                "screen_pos": g3(cx_b, z0 + 2.05, -(cy_b + 1.82)),
                "radar_pos": g3(cx_b, z0 + 1.05, -(cy_b + 1.25)),
                "starmap_pos": g3(cx_b, z0 + 1.02, -(cy_b + 1.22)),
                "faces": "nose",
            }
            meta["bridge_deck"] = L
            meta["stations"].append({"id": "captain_chair", "label": "CAPTAIN'S CHAIR\n[E] Take the Helm",
                                     "pos": g3(cx_b, z0 + 1.05, -cy_b), "radius": 1.65})
            meta["stations"].append({"id": "bridge_helm", "label": "BRIDGE CONN & OPS CONSOLE\n[E] Star Chart, Course Plotter & Launch",
                                     "pos": g3(cx_b, z0 + 1.0, -(cy_b + 1.4)), "radius": 2.6})
            meta["lights"].append({"deck": L, "color": "cool", "pos": g3(0.0, z0 + 3.0, -cy_b), "range": 9.0, "energy": 1.2,
                                   "col": [0.88, 0.94, 1.0]})

        # Corridor lights every ~8 m along the ring, and spawn points
        if 0 in regions:
            ring = regions[0][0]
            c = centroid(ring)
            for i, (p0, p1) in enumerate(zip(ring, ring[1:] + ring[:1])):
                if i % 2:
                    continue
                m = ((p0[0] + p1[0]) * 0.5 * 0.82 + c[0] * 0.18, (p0[1] + p1[1]) * 0.5 * 0.82 + c[1] * 0.18)
                meta["lights"].append({"deck": L, "color": "cool", "pos": g3(m[0], z0 + 3.0, -m[1]), "range": 12.0,
                                       "energy": 0.9, "col": [0.92, 0.95, 1.0]})
        if L in lift_lv and L != lift_lv[-1]:
            spawn = g3(0.0, z0 + 0.15, (lift_z[1] + stair_z[0]) * 0.5)
        elif L == lift_lv[-1]:
            spawn = g3(0.0, z0 + 0.15, lift_z[1] + 1.0)
        else:
            reg = regions.get(1) or next(iter(regions.values()))
            c = centroid(reg[0])
            spawn = g3(c[0], z0 + 0.15, -c[1])
        meta["deck_spawns"][str(L)] = spawn
        if L in lift_lv:
            meta["stations"].append({"id": "turbolift", "label": "TURBOLIFT (DECK %d)\n[E] Select Deck  |  [ / ] Step Deck" % dn,
                                     "pos": g3(0.0, z0 + 1.2, lift_z[1] + 0.6), "radius": 2.6})

    # Lift and ladder climb volumes (Godot), turbolift boxes in Godot coords
    for sgn in (-1, 1):
        x0_, x1_ = sorted((sgn * lift_x[0], sgn * lift_x[1]))
        meta["turbolift_boxes"].append({"x_min_m": x0_, "x_max_m": x1_, "z_min_m": lift_z[0], "z_max_m": lift_z[1],
                                        "y_min_m": (lift_lv[0] - 1) * DECK_H, "y_max_m": (lift_lv[-1] - 1) * DECK_H + WALL_H})
    meta["turbolift_box"] = dict(meta["turbolift_boxes"][1])
    meta["ladder_boxes"].append({"x_min_m": ladder_xy_plan[0] - 0.5, "x_max_m": ladder_xy_plan[0] + 0.5,
                                 "z_min_m": ladder_xy_plan[1] - 0.5, "z_max_m": ladder_xy_plan[1] + 0.5,
                                 "y_min_m": (ladder_lv[0] - 1) * DECK_H, "y_max_m": (ladder_lv[-1] - 1) * DECK_H + 1.4})
    meta["main_stairs_box"] = {"x_min_m": -stair_x[1], "x_max_m": -stair_x[0], "z_min_m": stair_z[0], "z_max_m": stair_z[1],
                               "land_w_m": landing}
    if warp:
        meta["warp_core_pos"] = warp["pos"]
    by_lv = meta.pop("deck_anchor_by_level", {})
    meta["deck_anchor"] = [by_lv[str(L)] for L in range(1, n + 1)]
    meta["deck_hull_y"] = [a[2] for a in meta["deck_anchor"]]
    meta["room_basis"] = "trek"
    meta["generated_at_utc"] = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")

    st = kit.finalize_and_export(out_glb, fast=fast)
    os.makedirs(os.path.dirname(out_meta), exist_ok=True)
    with open(out_meta, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=1)
    tris = sum(v for k, v in st.items() if "tri" in k.lower()) if isinstance(st, dict) else 0
    print(f"[trek] built {n} decks: {stats['rooms']} rooms, {stats['doors']} doors, {stats['runs']} wall runs; export stats {st if len(str(st)) < 400 else '...'}")
    return meta


def previews(meta: dict[str, Any]) -> None:
    import preview_ship_interior_blender as pv  # type: ignore
    import bpy  # type: ignore
    pv.add_space()
    mm = pv.v2_materials(kit.TEX)
    mm[kit.PART_GLASS] = pv.game_mat("2PartGlass", (0.24, 0.64, 0.82), em=(0.24, 0.64, 0.82), em_e=0.18, alpha=0.28)
    pv.apply(mm, "SHIP_PROC_V2")
    cam = pv.setup_scene()
    out = os.path.join(PROJECT, "docs/screens")

    def lv_z(L: int) -> float:
        return (L - 1) * DECK_H

    ba = meta.get("bridge_anchor", {})
    bL = int(meta.get("bridge_deck", 5))
    sr = meta.get("stern_ramp", {})
    sL = int(sr.get("deck_level", 2))
    views = [
        ("trek_interior_bridge.png", (0.0, 19.5, lv_z(bL) + 1.7), (0.0, 27.0, lv_z(bL) + 1.0)),
        ("trek_interior_lift_lobby.png", (0.0, 13.0, lv_z(3) + 1.65), (0.0, 22.0, lv_z(3) + 1.2)),
        ("trek_interior_lounge.png", (0.0, 34.0, lv_z(3) + 1.65), (0.0, 50.0, lv_z(3) + 1.0)),
        ("trek_interior_crew_corridor.png", (9.0, 30.0, lv_z(3) + 1.65), (9.0, 0.0, lv_z(3) + 1.3)),
        ("trek_interior_engineering.png", (6.0, 4.0, lv_z(2) + 1.65), (0.0, 7.0, lv_z(2) + 2.2)),
        ("trek_interior_shuttle_bay.png", (6.0, -1.0, lv_z(sL) + 2.6), (0.0, -14.0, lv_z(sL) + 0.6)),
    ]
    for fname, eye, tgt in views:
        cam.location = eye
        cam.rotation_euler = (Vector(tgt) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
        bpy.context.scene.render.filepath = os.path.join(out, fname)
        bpy.ops.render.render(write_still=True)
        print("[trek] preview", fname)


def main() -> None:
    args = parse_args()
    plan = json.load(open(args.plan, "r", encoding="utf-8"))
    if args.no_v4:
        V4_ROOMS.clear()
    meta = build(plan, args.out_glb, args.out_meta, args.fast)
    if args.previews:
        previews(meta)


if __name__ == "__main__":
    main()
