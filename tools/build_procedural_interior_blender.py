#!/usr/bin/env python3
"""
Procedural Deckplan -> Smooth Pre-Block-Kit Blender v2 GLB Interior Compiler.

Reads `data/deckplans/gemini_corvette_deckplan.json` (or any compatible deckplan JSON)
and generates:
  - `assets/models/interiors/gemini_corvette_14deck.glb` (merged VIS_Deck<N>_<Mat> + COL_Deck<N>-colonly)
  - `data/deckplans/gemini_corvette_interior_meta.json` (spawns, sliding_doors, stations, bridge_anchor, trinket_anchors)
  - Optional preview renders in `docs/screens/interior_14deck_v2_*.png` (--render-previews)

Usage:
  blender --background --python tools/build_procedural_interior_blender.py -- --bake --render-previews
"""

from __future__ import annotations

import argparse
import collections
import datetime
import json
import math
import os
import sys
from typing import Any

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
TOOLS_DIR = os.path.join(PROJECT, "tools")
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

import ship_interior_kit_v2 as kit  # noqa: E402
from mathutils import Vector  # type: ignore
from mathutils.bvhtree import BVHTree  # type: ignore

PI = math.pi
BP_CELL_M = 0.50
DECK_HEIGHT = kit.DECK_HEIGHT  # 3.75
WALL_H = kit.WALL_H            # 3.57
SLAB_H = kit.SLAB_H            # 0.18
MAX_DECKS = 14


def parse_args() -> argparse.Namespace:
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = []
    ap = argparse.ArgumentParser(description="Compile procedural deckplan JSON into smooth Blender v2 GLB")
    ap.add_argument("--deckplan", default=os.path.join(PROJECT, "data/deckplans/gemini_corvette_deckplan.json"))
    ap.add_argument("--out-glb", default=os.path.join(PROJECT, "assets/models/interiors/gemini_corvette_14deck.glb"))
    ap.add_argument("--out-meta", default=os.path.join(PROJECT, "data/deckplans/gemini_corvette_interior_meta.json"))
    ap.add_argument("--fast", action="store_true", help="Faster AO bake for iteration")
    ap.add_argument("--bake", action="store_true", help="Full 22-ray cobalt vertex AO bake (default)")
    ap.add_argument("--render-previews", action="store_true", help="Render EEVEE preview PNGs under docs/screens/")
    return ap.parse_args(argv)


# ---------------------------------------------------------------- 2D geometry & polygon contour helpers
def rdp_closed(pts: list[tuple[float, float]], eps: float = 0.34) -> list[tuple[float, float]]:
    """Simplify a closed polygon with Ramer-Douglas-Peucker while preserving major turns."""
    n = len(pts)
    if n <= 4:
        return pts

    def perp_dist(p: tuple[float, float], a: tuple[float, float], b: tuple[float, float]) -> float:
        vx, vy = b[0] - a[0], b[1] - a[1]
        ln2 = vx * vx + vy * vy
        if ln2 < 1e-9:
            return math.hypot(p[0] - a[0], p[1] - a[1])
        t = ((p[0] - a[0]) * vx + (p[1] - a[1]) * vy) / ln2
        px, py = a[0] + t * vx, a[1] + t * vy
        return math.hypot(p[0] - px, p[1] - py)

    def rdp_open(arr: list[tuple[float, float]]) -> list[tuple[float, float]]:
        if len(arr) <= 2:
            return arr
        a, b = arr[0], arr[-1]
        best_i, best_d = -1, -1.0
        for i in range(1, len(arr) - 1):
            d = perp_dist(arr[i], a, b)
            if d > best_d:
                best_d, best_i = d, i
        if best_d > eps:
            l = rdp_open(arr[: best_i + 1])
            r = rdp_open(arr[best_i:])
            return l[:-1] + r
        return [a, b]

    # Split at two most separated points around the loop
    i0 = min(range(n), key=lambda i: (pts[i][0], pts[i][1]))
    i1 = max(range(n), key=lambda i: (pts[i][0] - pts[i0][0]) ** 2 + (pts[i][1] - pts[i0][1]) ** 2)
    if i0 > i1:
        i0, i1 = i1, i0
    if i1 == i0:
        return pts
    seg_a = rdp_open(pts[i0 : i1 + 1])
    seg_b = rdp_open(pts[i1:] + pts[: i0 + 1])
    out = seg_a[:-1] + seg_b[:-1]
    # Remove near-duplicate vertices
    cleaned: list[tuple[float, float]] = []
    for p in out:
        if not cleaned or math.hypot(p[0] - cleaned[-1][0], p[1] - cleaned[-1][1]) > 0.12:
            cleaned.append(p)
    if len(cleaned) >= 3 and math.hypot(cleaned[0][0] - cleaned[-1][0], cleaned[0][1] - cleaned[-1][1]) <= 0.12:
        cleaned.pop()
    return cleaned if len(cleaned) >= 3 else pts


def extract_outer_loops(occ: set[tuple[int, int]], ox_m: float, oz_m: float) -> list[list[tuple[float, float]]]:
    """
    Extract CCW exterior boundary loops around occupied 0.50m cells in Blender (bx, by) coords.
    Interior lies to the LEFT of every directed edge p0 -> p1.
    """
    edges: dict[tuple[float, float], list[tuple[float, float]]] = {}

    def q(x: float, y: float) -> tuple[float, float]:
        return (round(x, 4), round(y, 4))

    for ix, iz in occ:
        x0 = ox_m + ix * BP_CELL_M
        x1 = x0 + BP_CELL_M
        y1 = -(oz_m + iz * BP_CELL_M)
        y0 = y1 - BP_CELL_M
        # South (-Y Blender, iz+1 empty) -> right (+X)
        if (ix, iz + 1) not in occ:
            edges.setdefault(q(x0, y0), []).append(q(x1, y0))
        # East (+X, ix+1 empty) -> up (+Y)
        if (ix + 1, iz) not in occ:
            edges.setdefault(q(x1, y0), []).append(q(x1, y1))
        # North (+Y, iz-1 empty) -> left (-X)
        if (ix, iz - 1) not in occ:
            edges.setdefault(q(x1, y1), []).append(q(x0, y1))
        # West (-X, ix-1 empty) -> down (-Y)
        if (ix - 1, iz) not in occ:
            edges.setdefault(q(x0, y1), []).append(q(x0, y0))

    loops: list[list[tuple[float, float]]] = []
    while edges:
        start = min(edges.keys())
        nxt_list = edges[start]
        nxt = nxt_list.pop(0)
        if not nxt_list:
            del edges[start]
        poly = [start]
        prev = start
        cur_p = nxt
        guard = 0
        while cur_p != start and guard < 10000:
            guard += 1
            poly.append(cur_p)
            cands = edges.get(cur_p)
            if not cands:
                break
            if len(cands) == 1:
                chosen = cands.pop(0)
                del edges[cur_p]
            else:
                # Choose sharpest right turn so diagonally touching corners stay separate CCW outer loops
                vx, vy = cur_p[0] - prev[0], cur_p[1] - prev[1]
                ang_in = math.atan2(vy, vx)
                def turn_key(cand: tuple[float, float]) -> float:
                    ux, uy = cand[0] - cur_p[0], cand[1] - cur_p[1]
                    da = (math.atan2(uy, ux) - ang_in + PI) % (2 * PI) - PI
                    return da  # most negative = sharpest right turn
                cands.sort(key=turn_key)
                chosen = cands.pop(0)
                if not cands:
                    del edges[cur_p]
            prev = cur_p
            cur_p = chosen
        if len(poly) >= 4:
            # Drop collinear points
            simp: list[tuple[float, float]] = []
            m = len(poly)
            for i in range(m):
                a, b, c = poly[(i - 1) % m], poly[i], poly[(i + 1) % m]
                cross = (b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0])
                if abs(cross) > 1e-6:
                    simp.append(b)
            # Only keep positive-area outer perimeter loops (ignore any accidental pinhole if < 1.5 m2)
            area = 0.0
            for i in range(len(simp)):
                a, b = simp[i], simp[(i + 1) % len(simp)]
                area += a[0] * b[1] - b[0] * a[1]
            if area > 1.0:
                loops.append(rdp_closed(simp, eps=0.33))
    return loops


def poly_signed_area(poly: list[tuple[float, float]]) -> float:
    n = len(poly)
    if n < 3:
        return 0.0
    return 0.5 * sum(poly[i][0] * poly[(i + 1) % n][1] - poly[(i + 1) % n][0] * poly[i][1] for i in range(n))


def ensure_ccw(poly: list[tuple[float, float]]) -> list[tuple[float, float]]:
    return list(poly) if poly_signed_area(poly) >= 0.0 else list(reversed(poly))


def point_in_convex_poly(x: float, y: float, clip_ccw: list[tuple[float, float]], margin: float = 0.0) -> bool:
    n = len(clip_ccw)
    for i in range(n):
        ax, ay = clip_ccw[i]
        bx, by = clip_ccw[(i + 1) % n]
        ex, ey = bx - ax, by - ay
        elen = math.hypot(ex, ey)
        if elen < 1e-8:
            continue
        cross = (ex * (y - ay) - ey * (x - ax)) / elen
        if cross < margin - 1e-6:
            return False
    return True


def clip_poly_to_convex(subj: list[tuple[float, float]], clip_ccw: list[tuple[float, float]]) -> list[tuple[float, float]]:
    """Sutherland-Hodgman polygon clip against a strictly CCW convex polygon."""
    out = list(subj)
    m = len(clip_ccw)
    for i in range(m):
        if len(out) < 3:
            return []
        ax, ay = clip_ccw[i]
        bx, by = clip_ccw[(i + 1) % m]
        ex, ey = bx - ax, by - ay

        def inside(p: tuple[float, float]) -> float:
            return ex * (p[1] - ay) - ey * (p[0] - ax)

        def intersect(p0: tuple[float, float], p1: tuple[float, float]) -> tuple[float, float]:
            d0 = inside(p0)
            d1 = inside(p1)
            denom = d0 - d1
            t = 0.5 if abs(denom) < 1e-12 else (d0 / denom)
            t = max(0.0, min(1.0, t))
            return (p0[0] + t * (p1[0] - p0[0]), p0[1] + t * (p1[1] - p0[1]))

        inp = out
        out = []
        s = inp[-1]
        s_in = inside(s) >= -1e-7
        for e in inp:
            e_in = inside(e) >= -1e-7
            if e_in:
                if not s_in:
                    out.append(intersect(s, e))
                out.append(e)
            elif s_in:
                out.append(intersect(s, e))
            s, s_in = e, e_in

    cleaned: list[tuple[float, float]] = []
    for p in out:
        if not cleaned or math.hypot(p[0] - cleaned[-1][0], p[1] - cleaned[-1][1]) > 1e-4:
            cleaned.append(p)
    if len(cleaned) >= 3 and math.hypot(cleaned[0][0] - cleaned[-1][0], cleaned[0][1] - cleaned[-1][1]) <= 1e-4:
        cleaned.pop()
    return cleaned if len(cleaned) >= 3 and abs(poly_signed_area(cleaned)) > 1e-4 else []


def clip_segment_to_convex(p0: tuple[float, float], p1: tuple[float, float],
                           clip_ccw: list[tuple[float, float]]) -> tuple[tuple[float, float], tuple[float, float]] | None:
    """Cyrus-Beck line segment clip against a strictly CCW convex polygon."""
    t0, t1 = 0.0, 1.0
    dx, dy = p1[0] - p0[0], p1[1] - p0[1]
    m = len(clip_ccw)
    for i in range(m):
        ax, ay = clip_ccw[i]
        bx, by = clip_ccw[(i + 1) % m]
        # Inward normal for CCW edge a->b is (-ey, ex)
        nx, ny = -(by - ay), (bx - ax)
        num = nx * (p0[0] - ax) + ny * (p0[1] - ay)
        den = nx * dx + ny * dy
        if abs(den) < 1e-11:
            if num < -1e-6:
                return None
        elif den > 0.0:
            t0 = max(t0, -num / den)
        else:
            t1 = min(t1, -num / den)
        if t0 > t1 + 1e-6:
            return None
    if t1 - t0 < 1e-4:
        return None
    q0 = (p0[0] + t0 * dx, p0[1] + t0 * dy)
    q1 = (p0[0] + t1 * dx, p0[1] + t1 * dy)
    return (q0, q1)


def offset_polygon_outward(poly: list[tuple[float, float]], offset_m: float = 0.06) -> list[tuple[float, float]]:
    """Nudge a CCW polygon slightly outward so wall kickplates don't crowd perimeter cells."""
    n = len(poly)
    out: list[tuple[float, float]] = []
    for i in range(n):
        p_prev = poly[(i - 1) % n]
        p_curr = poly[i]
        p_next = poly[(i + 1) % n]
        e0 = Vector((p_curr[0] - p_prev[0], p_curr[1] - p_prev[1]))
        e1 = Vector((p_next[0] - p_curr[0], p_next[1] - p_curr[1]))
        if e0.length < 1e-5 or e1.length < 1e-5:
            out.append(p_curr)
            continue
        n0 = Vector((e0.y, -e0.x)).normalized()  # outward right-hand normal for CCW loop
        n1 = Vector((e1.y, -e1.x)).normalized()
        bis = n0 + n1
        if bis.length < 1e-4:
            bis = n0
        else:
            bis.normalize()
        # Clamp miter stretch at sharp acute wingtips
        denom = max(0.45, bis.dot(n0))
        d = min(offset_m * 1.8, offset_m / denom)
        out.append((round(p_curr[0] + bis.x * d, 4), round(p_curr[1] + bis.y * d, 4)))
    return out


def greedy_rects(cell_set: set[tuple[int, int]]) -> list[tuple[int, int, int, int]]:
    """Merge 2D grid cells (ix, iz) into maximal rectangles [(ix0, iz0, ix1_excl, iz1_excl), ...]."""
    rem = set(cell_set)
    rects: list[tuple[int, int, int, int]] = []
    while rem:
        iz0, ix0 = min((z, x) for x, z in rem)
        ix1 = ix0 + 1
        while (ix1, iz0) in rem:
            ix1 += 1
        iz1 = iz0 + 1
        while all((x, iz1) in rem for x in range(ix0, ix1)):
            iz1 += 1
        for z in range(iz0, iz1):
            for x in range(ix0, ix1):
                rem.remove((x, z))
        rects.append((ix0, iz0, ix1, iz1))
    return rects


def stair_hole_filler(box_bl: tuple[float, float, float, float], edge_x: float, ox_m: float, z: float, mat: str,
                      col: str | None, up: bool, add_col: bool) -> None:
    """Floor / ceiling strip from the last whole 0.5 m cell kept beside a stairwell to the exact opening edge."""
    g = ox_m + math.floor((edge_x - ox_m) / BP_CELL_M + 1e-6) * BP_CELL_M
    if edge_x - g > 1e-3:
        emit_floor_rect(g, box_bl[2], edge_x, box_bl[3], z, mat, col, up=up, add_col=add_col)


def stair_hole_fascia(box_bl: tuple[float, float, float, float], edge_x: float, z_floor: float, inset: float = 0.09) -> None:
    """Close the 0.18 m slab band around a stairwell opening. Each deck is a floor on top and a ceiling below with a
    hollow slab between, and the shaft walls stop at ceiling height, so without these you looked into the gap
    between decks from the stairs. Faces point into the opening; the walled sides sit flush with the shaft's inner
    wall faces (`inset` inside the box line), the open side on the floor edge itself."""
    x1 = box_bl[1] - inset
    y0 = box_bl[2] + inset
    y1 = box_bl[3] - inset
    zb = z_floor - SLAB_H - 0.03   # dips just behind the wall-top cornice so no sliver shows
    zt = z_floor
    ex = edge_x
    for verts in (
        [(ex, y0, zb), (ex, y1, zb), (ex, y1, zt), (ex, y0, zt)],      # floor edge, facing +X
        [(x1, y1, zb), (x1, y0, zb), (x1, y0, zt), (x1, y1, zt)],      # far wall, facing -X
        [(x1, y0, zb), (ex, y0, zb), (ex, y0, zt), (x1, y0, zt)],      # facing +Y
        [(ex, y1, zb), (x1, y1, zb), (x1, y1, zt), (ex, y1, zt)],      # facing -Y
    ):
        kit.emit(kit.P, verts, [(0, 1, 2, 3)], col="rib_dk")


def emit_floor_rect(x0: float, y0: float, x1: float, y1: float, z: float, mat: str, col: str | None = None,
                    up: bool = True, add_col: bool = False) -> None:
    if x1 - x0 < 1e-4 or y1 - y0 < 1e-4:
        return
    verts = [(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)]
    faces = [(0, 1, 2, 3)] if up else [(3, 2, 1, 0)]
    kit.emit(mat, verts, faces, col=col)
    if add_col:
        kit.col_box(((x0 + x1) * 0.5, (y0 + y1) * 0.5, z - SLAB_H * 0.5), (x1 - x0, y1 - y0, SLAB_H))


def emit_floor_poly(poly: list[tuple[float, float]], z: float, mat: str, col: str | None = None,
                    up: bool = True, add_col: bool = False) -> None:
    if len(poly) < 3:
        return
    p_ccw = ensure_ccw(poly)
    if poly_signed_area(p_ccw) < 1e-4:
        return
    verts = [(x, y, z) for x, y in p_ccw]
    faces = [(0, i, i + 1) if up else (0, i + 1, i) for i in range(1, len(p_ccw) - 1)]
    kit.emit(mat, verts, faces, col=col)
    if add_col:
        kit.col_prism(p_ccw, z - SLAB_H, z)


def emit_clipped_strips(
    cset: set[tuple[int, int]],
    g2d: list[list[int]],
    ox_m: float,
    oz_m: float,
    occ_ix_min: int,
    occ_ix_max: int,
    z: float,
    fmat: str,
    fcol: str | None,
    clip_ccw: list[tuple[float, float]] | None,
    up: bool = True,
    add_col: bool = False,
) -> None:
    """
    Emit zero-overlap, zero-gap curved-perimeter floor/ceiling polygons by extending
    outer-hull-facing grid edges cleanly and clipping against the curved CCW polygon.
    """
    if clip_ccw is None:
        for ix0, iz0, ix1, iz1 in greedy_rects(cset):
            rx0 = ox_m + ix0 * BP_CELL_M
            rx1 = ox_m + ix1 * BP_CELL_M
            ry1 = -(oz_m + iz0 * BP_CELL_M)
            ry0 = -(oz_m + iz1 * BP_CELL_M)
            emit_floor_rect(rx0, ry0, rx1, ry1, z, fmat, fcol, up=up, add_col=add_col)
        return

    h_g, w_g = len(g2d), len(g2d[0])
    by_col: dict[int, list[int]] = {}
    for ix, iz in cset:
        by_col.setdefault(ix, []).append(iz)

    # Group per-column vertical runs (iz0, iz1, exp_top, exp_bot)
    col_runs: dict[int, list[tuple[int, int, bool, bool]]] = {}
    for ix, izs in by_col.items():
        s = sorted(set(izs))
        runs: list[tuple[int, int, bool, bool]] = []
        r0 = prev = s[0]
        for zv in s[1:] + [None]:
            if zv is not None and zv == prev + 1:
                prev = zv
            else:
                iz1 = prev + 1
                exp_top = (r0 == 0 or g2d[r0 - 1][ix] < 0)
                exp_bot = (iz1 >= h_g or g2d[iz1][ix] < 0)
                runs.append((r0, iz1, exp_top, exp_bot))
                if zv is not None:
                    r0 = prev = zv
        col_runs[ix] = runs

    # Merge identical vertical runs across adjacent interior columns to keep polygon count compact
    cols_sorted = sorted(col_runs.keys())
    active_runs: dict[tuple[int, int, bool, bool], int] = {}

    def flush_rect(ix0: int, ix1: int, iz0: int, iz1: int, exp_top: bool, exp_bot: bool) -> None:
        rx0 = -100.0 if (ix0 == occ_ix_min and all(g2d[zz][ix0 - 1] < 0 for zz in range(iz0, iz1)) if ix0 > 0 else ix0 == occ_ix_min) else (ox_m + ix0 * BP_CELL_M)
        rx1 = +100.0 if (ix1 - 1 == occ_ix_max and (ix1 >= w_g or all(g2d[zz][ix1] < 0 for zz in range(iz0, iz1)))) else (ox_m + ix1 * BP_CELL_M)
        ry1 = +100.0 if exp_top else -(oz_m + iz0 * BP_CELL_M)
        ry0 = -100.0 if exp_bot else -(oz_m + iz1 * BP_CELL_M)
        if not exp_top and not exp_bot and rx0 > -50.0 and rx1 < 50.0:
            # Interior rect possibly already inside clip_ccw, still safe to clip in case corners touch curve
            pass
        clipped = clip_poly_to_convex([(rx0, ry0), (rx1, ry0), (rx1, ry1), (rx0, ry1)], clip_ccw)
        if clipped:
            emit_floor_poly(clipped, z, fmat, fcol, up=up, add_col=add_col)

    prev_ix: int | None = None
    for ix in cols_sorted:
        cur_set = set(col_runs[ix])
        is_cap = (ix == occ_ix_min or ix == occ_ix_max)
        if prev_ix is None or ix != prev_ix + 1 or is_cap:
            for sig, start_ix in list(active_runs.items()):
                flush_rect(start_ix, (prev_ix + 1) if prev_ix is not None else start_ix + 1, *sig)
            active_runs.clear()
            if is_cap:
                for sig in cur_set:
                    flush_rect(ix, ix + 1, *sig)
            else:
                for sig in cur_set:
                    active_runs[sig] = ix
        else:
            for sig in list(active_runs.keys()):
                if sig not in cur_set:
                    start_ix = active_runs.pop(sig)
                    flush_rect(start_ix, ix, *sig)
            for sig in cur_set:
                if sig not in active_runs:
                    active_runs[sig] = ix
        prev_ix = ix
    for sig, start_ix in active_runs.items():
        flush_rect(start_ix, (prev_ix + 1) if prev_ix is not None else start_ix + 1, *sig)


# ---------------------------------------------------------------- helpers for deck layout & furnishing
def short_sign(name: str, fix: str) -> str:
    if fix in ("shuttle_bay", "hangar_void"):
        return "sign_shuttle"
    if fix in ("lab", "astrometrics", "hydroponics"):
        return "sign_lab"
    if fix in ("head", "showers"):
        return "sign_head"
    if fix in ("bunk4", "bunk2", "officer_cabin"):
        return "sign_quarters"
    if fix in ("lounge", "mess"):
        return "sign_lounge"
    if fix == "galley":
        return "sign_galley"
    if fix == "cargo":
        return "sign_cargo"
    if fix == "sickbay":
        return "sign_med"
    if fix == "bridge":
        return "sign_bridge"
    if fix == "airlock":
        return "sign_airlock"
    if fix in ("warp_core", "core_void"):
        return "sign_core"
    return "sign_ops"


def floor_mat_for(rm: dict[str, Any] | None) -> tuple[str, str | None]:
    if rm is None:
        return kit.CARPET_TAN, None
    fix = rm["fixture"]
    dept = rm["department"]
    if fix == "turbolift":
        return kit.GRATE, None
    if fix in ("main_stairs", "aux_stairs", "corridor"):
        return kit.CARPET_TAN, None
    if fix in ("head", "showers"):
        return kit.P, "tile_lt"
    if dept in ("engineering", "hangar", "utility", "locker", "security") or fix in ("cargo", "shuttle_bay", "airlock"):
        return kit.GRATE, None
    if fix in ("bridge", "lounge", "mess") or dept == "lounge":
        return kit.CARPET_CRIMSON, None
    if fix in ("bunk4", "bunk2", "officer_cabin") or dept in ("crew", "command"):
        return kit.CARPET_TAN, None
    return kit.CARPET_TEAL, None


def room_at_xy(grid: list[list[int]], ox_m: float, oz_m: float, bx: float, by: float) -> int:
    gz = -by
    ix = int(math.floor((bx - ox_m) / BP_CELL_M))
    iz = int(math.floor((gz - oz_m) / BP_CELL_M))
    if 0 <= iz < len(grid) and 0 <= ix < len(grid[0]):
        return int(grid[iz][ix])
    return -1


def compute_box_bl(shaft: dict[str, Any] | None) -> tuple[float, float, float, float] | None:
    """Convert deckplan shaft x_range_m, z_range_m to Blender (x_min, x_max, y_min, y_max)."""
    if not shaft:
        return None
    x0, x1 = float(shaft["x_range_m"][0]), float(shaft["x_range_m"][1])
    z0, z1 = float(shaft["z_range_m"][0]), float(shaft["z_range_m"][1])
    return (x0, x1, -z1, -z0)


class RoomPlacer:
    """Tracks solid-floor & keepout availability inside a deck so furniture never blocks doors or spawns."""
    def __init__(self, floor_rects_bl: list[tuple[float, float, float, float]], keepouts: list[tuple[float, float, float]],
                 outer_poly_bl: list[tuple[float, float]] | None = None) -> None:
        self.floor_rects = floor_rects_bl
        self.keepouts = keepouts  # (bx, by, radius_m)
        self.outer_poly_bl = outer_poly_bl
        self.placed: list[tuple[float, float, float, float]] = []  # (x0, y0, x1, y1)

    def _check_footprint(self, pts: list[tuple[float, float]], bx: float, by: float,
                         aabb: tuple[float, float, float, float],
                         hull_margin: float = 0.24, pad: float = 0.28) -> bool:
        for sx, sy in pts:
            if self.outer_poly_bl is not None and not point_in_convex_poly(sx, sy, self.outer_poly_bl, margin=hull_margin):
                return False
            if not any(x0 - 0.05 <= sx <= x1 + 0.05 and y0 - 0.05 <= sy <= y1 + 0.05 for x0, y0, x1, y1 in self.floor_rects):
                return False
        ax0, ay0, ax1, ay1 = aabb
        for kx, ky, kr in self.keepouts:
            cx = max(ax0, min(kx, ax1))
            cy = max(ay0, min(ky, ay1))
            if math.hypot(kx - cx, ky - cy) < kr:
                return False
        for px0, py0, px1, py1 in self.placed:
            if not (ax1 + pad <= px0 or px1 + pad <= ax0 or ay1 + pad <= py0 or py1 + pad <= ay0):
                return False
        return True

    def can_place(self, bx: float, by: float, rx: float, ry: float, hull_margin: float = 0.35) -> bool:
        pts = [(bx, by), (bx - rx, by - ry), (bx + rx, by - ry), (bx - rx, by + ry), (bx + rx, by + ry)]
        return self._check_footprint(pts, bx, by, (bx - rx, by - ry, bx + rx, by + ry), hull_margin=hull_margin, pad=0.35)

    def can_place_oriented(self, bx: float, by: float, hx: float, hy: float, rz: float = 0.0,
                           local_y_min: float | None = None, local_y_max: float | None = None,
                           hull_margin: float = 0.22, pad: float = 0.26) -> tuple[bool, tuple[float, float, float, float]]:
        ly0 = -hy if local_y_min is None else local_y_min
        ly1 = hy if local_y_max is None else local_y_max
        c, s = math.cos(rz), math.sin(rz)
        local_corners = [(-hx, ly0), (hx, ly0), (-hx, ly1), (hx, ly1)]
        world_corners = [(bx + lx * c - ly * s, by + lx * s + ly * c) for lx, ly in local_corners]
        xs = [p[0] for p in world_corners]
        ys = [p[1] for p in world_corners]
        aabb = (min(xs), min(ys), max(xs), max(ys))
        pts = [(bx, by)] + world_corners
        ok = self._check_footprint(pts, bx, by, aabb, hull_margin=hull_margin, pad=pad)
        return ok, aabb

    def find_spot(self, bbox_bl: tuple[float, float, float, float], rx: float, ry: float,
                  prefer: tuple[float, float] | None = None, margin: float = 0.45) -> tuple[float, float] | None:
        x0, y0, x1, y1 = bbox_bl
        ix0, iy0 = x0 + margin + rx, y0 + margin + ry
        ix1, iy1 = x1 - margin - rx, y1 - margin - ry
        if ix0 > ix1 or iy0 > iy1:
            return None
        px, py = prefer if prefer is not None else ((x0 + x1) * 0.5, (y0 + y1) * 0.5)
        cands: list[tuple[float, float, float]] = []
        ny = max(1, int((iy1 - iy0) / 0.35) + 1)
        nx = max(1, int((ix1 - ix0) / 0.35) + 1)
        for j in range(ny):
            yy = iy0 + (iy1 - iy0) * j / max(1, ny - 1) if ny > 1 else (iy0 + iy1) * 0.5
            for i in range(nx):
                xx = ix0 + (ix1 - ix0) * i / max(1, nx - 1) if nx > 1 else (ix0 + ix1) * 0.5
                if self.can_place(xx, yy, rx, ry):
                    cands.append((math.hypot(xx - px, yy - py), xx, yy))
        if not cands:
            return None
        cands.sort()
        _, bx, by = cands[0]
        self.placed.append((bx - rx, by - ry, bx + rx, by + ry))
        return bx, by

    def find_hull_spot(
        self,
        bbox_bl: tuple[float, float, float, float],
        hx: float,
        hy: float,
        back_dir_local: tuple[float, float],
        prefer: tuple[float, float] | None = None,
        hull_margin: float = 0.24,
        wall_margin: float = 0.20,
        local_y_min: float | None = None,
        local_y_max: float | None = None,
    ) -> tuple[float, float, float] | None:
        """Snap a prop flush against the curved outer hull wall inside bbox_bl, rotated to face inward."""
        if not self.outer_poly_bl or len(self.outer_poly_bl) < 3:
            return None
        x0, y0, x1, y1 = bbox_bl
        px, py = prefer if prefer is not None else ((x0 + x1) * 0.5, (y0 + y1) * 0.5)
        bdx, bdy = back_dir_local
        back_ang = math.atan2(bdy, bdx)
        if abs(bdx) > abs(bdy):
            back_d = hx
        else:
            back_d = (local_y_max if (bdy > 0 and local_y_max is not None)
                      else (-local_y_min if (bdy < 0 and local_y_min is not None) else hy))

        cands: list[tuple[float, float, float, float, tuple[float, float, float, float]]] = []
        n_pts = len(self.outer_poly_bl)
        for idx in range(n_pts):
            ax, ay = self.outer_poly_bl[idx]
            bx_e, by_e = self.outer_poly_bl[(idx + 1) % n_pts]
            ex, ey = bx_e - ax, by_e - ay
            L = math.hypot(ex, ey)
            if L < 0.8:
                continue
            # CCW polygon: inward normal is (-ey/L, ex/L), outward normal is (ey/L, -ex/L)
            nx_in, ny_in = -ey / L, ex / L
            rz = math.atan2(-ny_in, -nx_in) - back_ang
            steps = max(2, int(L / 0.40) + 1)
            for s_i in range(steps):
                t = (s_i + 0.5) / steps
                ex_p = ax + ex * t
                ey_p = ay + ey * t
                # Try snug against hull, then slight inward nudges for curved corners
                for extra in (0.04, 0.16, 0.30):
                    cx_p = ex_p + nx_in * (hull_margin + back_d + extra)
                    cy_p = ey_p + ny_in * (hull_margin + back_d + extra)
                    if not (x0 + wall_margin <= cx_p <= x1 - wall_margin and y0 + wall_margin <= cy_p <= y1 - wall_margin):
                        continue
                    ok, aabb = self.can_place_oriented(
                        cx_p, cy_p, hx, hy, rz,
                        local_y_min=local_y_min, local_y_max=local_y_max,
                        hull_margin=hull_margin,
                    )
                    if ok:
                        # Ensure rotated AABB stays inside room's partition walls
                        if (aabb[0] >= x0 + wall_margin - 0.05 and aabb[2] <= x1 - wall_margin + 0.05
                                and aabb[1] >= y0 + wall_margin - 0.05 and aabb[3] <= y1 - wall_margin + 0.05):
                            score = math.hypot(cx_p - px, cy_p - py) + extra * 1.5
                            cands.append((score, cx_p, cy_p, rz, aabb))
                            break
        if not cands:
            return None
        cands.sort(key=lambda c: c[0])
        _, bx, by, rz, aabb = cands[0]
        self.placed.append(aabb)
        return bx, by, rz

    def find_wall_spot(
        self,
        bbox_bl: tuple[float, float, float, float],
        hx: float,
        hy: float,
        wall_side: str,
        back_dir_local: tuple[float, float],
        prefer_t: float = 0.5,
        wall_margin: float = 0.18,
        hull_margin: float = 0.24,
        local_y_min: float | None = None,
        local_y_max: float | None = None,
    ) -> tuple[float, float, float] | None:
        """Snap a prop flush against a straight partition wall ('-X', '+X', '-Y', '+Y') of bbox_bl."""
        x0, y0, x1, y1 = bbox_bl
        out_dirs = {"-X": (-1.0, 0.0), "+X": (1.0, 0.0), "-Y": (0.0, -1.0), "+Y": (0.0, 1.0)}
        ox, oy = out_dirs[wall_side]
        bdx, bdy = back_dir_local
        rz = math.atan2(oy, ox) - math.atan2(bdy, bdx)
        if abs(bdx) > abs(bdy):
            back_d = hx
            span_h = max(abs(local_y_min) if local_y_min is not None else hy,
                         abs(local_y_max) if local_y_max is not None else hy)
        else:
            back_d = (local_y_max if (bdy > 0 and local_y_max is not None)
                      else (-local_y_min if (bdy < 0 and local_y_min is not None) else hy))
            span_h = hx

        cands: list[tuple[float, float, float, tuple[float, float, float, float]]] = []
        if wall_side in ("-X", "+X"):
            fx = (x0 + wall_margin + back_d) if wall_side == "-X" else (x1 - wall_margin - back_d)
            sy0, sy1 = y0 + wall_margin + span_h, y1 - wall_margin - span_h
            if sy0 > sy1:
                return None
            target_y = sy0 + (sy1 - sy0) * prefer_t
            steps = max(1, int((sy1 - sy0) / 0.35) + 1)
            for i in range(steps):
                yy = sy0 + (sy1 - sy0) * i / max(1, steps - 1) if steps > 1 else (sy0 + sy1) * 0.5
                ok, aabb = self.can_place_oriented(fx, yy, hx, hy, rz, local_y_min=local_y_min, local_y_max=local_y_max, hull_margin=hull_margin)
                if ok:
                    cands.append((abs(yy - target_y), fx, yy, aabb))
        else:
            fy = (y0 + wall_margin + back_d) if wall_side == "-Y" else (y1 - wall_margin - back_d)
            sx0, sx1 = x0 + wall_margin + span_h, x1 - wall_margin - span_h
            if sx0 > sx1:
                return None
            target_x = sx0 + (sx1 - sx0) * prefer_t
            steps = max(1, int((sx1 - sx0) / 0.35) + 1)
            for i in range(steps):
                xx = sx0 + (sx1 - sx0) * i / max(1, steps - 1) if steps > 1 else (sx0 + sx1) * 0.5
                ok, aabb = self.can_place_oriented(xx, fy, hx, hy, rz, local_y_min=local_y_min, local_y_max=local_y_max, hull_margin=hull_margin)
                if ok:
                    cands.append((abs(xx - target_x), xx, fy, aabb))
        if not cands:
            return None
        cands.sort(key=lambda c: c[0])
        _, bx, by, aabb = cands[0]
        self.placed.append(aabb)
        return bx, by, rz


def furnish_deck_rooms(
    dn: int,
    deck_count: int,
    z0: float,
    rooms: list[dict[str, Any]],
    room_cells_bp: dict[int, set[tuple[int, int]]],
    ox_m: float,
    oz_m: float,
    placer: RoomPlacer,
    meta_stations: list[dict[str, Any]],
    meta_crates_pos: list[float] | None,
    meta_trinkets: list[dict[str, Any]],
    meta_warp_core_pos: list[float] | None = None,
) -> None:
    """Populate rooms with smooth v2 furniture snapped sensibly against hull/partition walls."""
    cy_floor = z0
    for rm in sorted(rooms, key=lambda r: -float(r.get("area_m2", 0.0))):
        rid = int(rm["id"])
        fix = str(rm["fixture"])
        if fix in ("turbolift", "main_stairs", "aux_stairs", "wet_riser", "core_void", "hangar_void", "bridge"):
            continue
        cells = room_cells_bp.get(rid)
        if not cells:
            continue
        bx0_g, bz0_g, bx1_g, bz1_g = [float(v) for v in rm["bbox_m"]]
        # Blender coords: by in [-bz1_g, -bz0_g]
        bbox_bl = (bx0_g, -bz1_g, bx1_g, -bz0_g)
        x0, y0, x1, y1 = bbox_bl
        cx = (x0 + x1) * 0.5
        cy = (y0 + y1) * 0.5
        w_m = x1 - x0
        d_m = y1 - y0

        # Warp Core (Decks 1..2 tall atrium)
        if fix == "warp_core":
            spot = placer.find_spot(bbox_bl, 1.35, 1.35, prefer=(cx, cy + 0.3), margin=0.25)
            if spot is None:
                spot = (cx, cy + 0.3)
            with kit.at(spot[0], spot[1], z0):
                kit.prop_warp_core(height_m=7.30)
            if meta_warp_core_pos is not None:
                meta_warp_core_pos[:] = [round(spot[0], 2), round(z0 + DECK_HEIGHT, 2), round(-spot[1], 2)]
            continue

        # Cargo Hold: manifest console against partition wall, freight crates lined along outer hull
        if fix == "cargo":
            if rm["name"] == "MAIN CARGO HOLD":
                sp_cr = placer.find_spot(bbox_bl, 1.8, 1.3, prefer=(cx, cy), margin=0.5)
                cr_x, cr_y = sp_cr if sp_cr else (cx, cy)
                if meta_crates_pos is not None:
                    meta_crates_pos[:] = [round(cr_x, 2), round(cy_floor, 2), round(-cr_y, 2)]
                sp_cons = (placer.find_wall_spot(bbox_bl, 0.85, 0.36, "-X", (0.0, -1.0), prefer_t=0.35, local_y_min=0.0, local_y_max=0.65)
                           or placer.find_hull_spot(bbox_bl, 0.85, 0.36, (0.0, -1.0), prefer=(x0 + 3.0, y1), local_y_min=0.0, local_y_max=0.65))
                if sp_cons:
                    st_x, st_y, st_rz = sp_cons
                    with kit.at(st_x, st_y, z0, rz=st_rz):
                        kit.console(1.6, "cargo", "keysA", 1.75)
                else:
                    st_x, st_y = (cr_x - 1.5, cr_y + 0.8)
                meta_stations.append({
                    "id": "cargo_trade",
                    "label": "CARGO BAY MANIFEST CONSOLE\n[E] Commodities Market & Hold",
                    "pos": [round(st_x, 2), round(cy_floor + 1.0, 2), round(-st_y, 2)],
                    "radius": 2.9,
                })
            # Line tall strapped freight containers neatly along the curved outer hull wall
            for k, pref in enumerate(((cx - 2.0, y1), (cx + 2.5, y1), (x1, cy))):
                sp = placer.find_hull_spot(bbox_bl, 0.52, 0.46, (0.0, -1.0), prefer=pref)
                if sp:
                    with kit.at(sp[0], sp[1], z0, rz=sp[2]):
                        kit.crate((0.95, 0.85, 0.85), "crate" if k % 2 == 0 else "darkhatch", "tan" if k % 2 == 0 else "bluecase")
            continue

        # 2-Deck Shuttle Bay
        if fix == "shuttle_bay":
            sp = placer.find_spot(bbox_bl, 2.2, 1.5, prefer=(cx + 1.2, cy), margin=0.45)
            if sp:
                with kit.at(sp[0], sp[1], z0):
                    kit.prop_shuttle_bay(w_m, d_m)
                meta_stations.append({
                    "id": "shuttle_ops",
                    "label": f"SHUTTLE BAY LAUNCH CONTROL\n[E] Deck {dn} Flight Deck Status",
                    "pos": [round(sp[0] + 2.2, 2), round(cy_floor + 1.0, 2), round(-sp[1], 2)],
                    "radius": 2.9,
                })
            continue

        # Berth A-1 Airlock: console against inner partition wall, crate tucked against hull
        if fix == "airlock":
            sp_c = (placer.find_wall_spot(bbox_bl, 0.82, 0.36, "-X", (0.0, -1.0), prefer_t=0.45, local_y_min=0.0, local_y_max=0.65)
                    or placer.find_hull_spot(bbox_bl, 0.82, 0.36, (0.0, -1.0), prefer=(cx, y1), local_y_min=0.0, local_y_max=0.65))
            if sp_c:
                with kit.at(sp_c[0], sp_c[1], z0, rz=sp_c[2]):
                    kit.console(1.5, "warn", "keysA", 1.6)
            sp_cr = placer.find_hull_spot(bbox_bl, 0.48, 0.44, (0.0, -1.0), prefer=(cx - 2.0, y1))
            if sp_cr:
                with kit.at(sp_cr[0], sp_cr[1], z0, rz=sp_cr[2]):
                    kit.crate((0.85, 0.75, 0.70), "crate", "bluecase")
            continue

        # Ten-Forward Lounge: curved bar + overhead canopy, panoramic window sofa & intimate window cocktail tables!
        if fix == "lounge":
            sp_b = placer.find_spot(bbox_bl, 1.90, 0.98, prefer=(cx, cy - 0.8), margin=0.45)
            if sp_b:
                with kit.at(sp_b[0], sp_b[1], z0):
                    kit.prop_bar()
            sp_s = placer.find_hull_spot(bbox_bl, 1.32, 0.52, (0.0, -1.0), prefer=(cx - 2.2, y1))
            if sp_s:
                with kit.at(sp_s[0], sp_s[1], z0, rz=sp_s[2]):
                    kit.prop_sofa(2.4)
            # Intimate round Ten-Forward cocktail table + glowing lamp + armchairs near forward starboard windows
            sp_ct = placer.find_spot(bbox_bl, 1.05, 0.56, prefer=(cx + 2.4, y1 - 1.45), margin=0.42)
            if sp_ct:
                with kit.at(sp_ct[0], sp_ct[1], z0):
                    kit.prop_cocktail_table()
            for px_pref in (cx + 4.2, cx - 4.4):
                sp_p = placer.find_hull_spot(bbox_bl, 0.34, 0.34, (0.0, -1.0), prefer=(px_pref, y1))
                if sp_p:
                    with kit.at(sp_p[0], sp_p[1], z0):
                        kit.plant(1.10, 0.25, seed=dn * 11 + int(abs(px_pref)))
                        kit.col_cyl((0, 0, 0.4), 0.25, 0.8, 8)
            continue

        if fix == "mess":
            sp_t = placer.find_spot(bbox_bl, 0.95, 1.25, prefer=(cx - 0.6, cy), margin=0.45)
            if sp_t:
                with kit.at(sp_t[0], sp_t[1], z0):
                    kit.prop_ops_table()
                    for ox_c, oy_c, rz_c in ((-0.92, 0.0, -PI / 2), (0.92, 0.0, PI / 2), (0.0, -1.25, 0.0), (0.0, 1.25, PI)):
                        with kit.at(ox_c, oy_c, 0, rz=rz_c):
                            kit.chair("burgundy", "walnut_dk")
                            kit.col_cyl((0, -0.04, 0.45), 0.28, 0.9, 8)
                meta_stations.append({
                    "id": "lounge_bbs",
                    "label": "TEN-FORWARD OPS & BBS TERMINAL\n[E] Contracts Board",
                    "pos": [round(sp_t[0], 2), round(cy_floor + 1.0, 2), round(-sp_t[1], 2)],
                    "radius": 2.9,
                })
            sp_s = placer.find_hull_spot(bbox_bl, 1.32, 0.52, (0.0, -1.0), prefer=(cx + 1.5, y1))
            if sp_s:
                with kit.at(sp_s[0], sp_s[1], z0, rz=sp_s[2]):
                    kit.prop_sofa(2.4)
            continue

        # Galley Kitchen: replicator/galley wall flush against inner partition wall (or outer hull)
        if fix == "galley":
            sp_g = (placer.find_wall_spot(bbox_bl, 1.74, 0.42, "+X", (0.0, -1.0), prefer_t=0.55, local_y_min=0.0, local_y_max=0.72)
                    or placer.find_hull_spot(bbox_bl, 1.74, 0.42, (0.0, -1.0), prefer=(cx, y1), local_y_min=0.0, local_y_max=0.72))
            if sp_g:
                with kit.at(sp_g[0], sp_g[1], z0, rz=sp_g[2]):
                    kit.prop_galley_wall()
            continue

        # Sickbay: biobed headboard against outer hull/wall, med cabinet flush against partition wall
        if fix == "sickbay":
            sp_cab = (placer.find_wall_spot(bbox_bl, 1.04, 0.34, "+X", (0.0, -1.0), prefer_t=0.55, local_y_min=-0.14, local_y_max=0.45)
                      or placer.find_hull_spot(bbox_bl, 1.04, 0.34, (0.0, -1.0), prefer=(cx + 1.8, y1), local_y_min=-0.14, local_y_max=0.45))
            if sp_cab:
                with kit.at(sp_cab[0], sp_cab[1], z0, rz=sp_cab[2]):
                    kit.prop_med_cabinet()
            sp_m = (placer.find_hull_spot(bbox_bl, 0.80, 1.42, (0.0, -1.0), prefer=(cx - 0.5, y1), local_y_min=-1.48, local_y_max=1.18)
                    or placer.find_wall_spot(bbox_bl, 0.80, 1.42, "+X", (0.0, -1.0), prefer_t=0.30, local_y_min=-1.48, local_y_max=1.18))
            if sp_m:
                with kit.at(sp_m[0], sp_m[1], z0, rz=sp_m[2]):
                    kit.prop_biobed()
                meta_stations.append({
                    "id": "capt_codex",
                    "label": "SICKBAY BIOBED & AUTODOC\n[E] Crew Health & Medical Log",
                    "pos": [round(sp_m[0], 2), round(cy_floor + 1.0, 2), round(-sp_m[1], 2)],
                    "radius": 2.8,
                })
            continue

        # Crew Bunks & Officer / Captain Suites: bunks snapped flush against the outer hull wall!
        if fix in ("bunk4", "bunk2", "officer_cabin"):
            is_captain = ("CAPTAIN" in rm["name"].upper()) or (dn in (deck_count - 1, deck_count - 2) and fix == "officer_cabin")
            # Prefer port hull for port suites, starboard hull for starboard suites, forward hull for center suite
            bunk_pref = (x0 + 1.5, y1 - 1.5) if cx < -2.0 else ((x1 - 1.5, y1 - 1.5) if cx > 2.0 else (cx + 1.5, y1))
            sp_b = (placer.find_hull_spot(bbox_bl, 0.76, 1.24, (1.0, 0.0), prefer=bunk_pref, hull_margin=0.22)
                    or placer.find_wall_spot(bbox_bl, 0.76, 1.24, "+X" if cx >= 0 else "-X", (1.0, 0.0), prefer_t=0.65))
            if sp_b:
                with kit.at(sp_b[0], sp_b[1], z0, rz=sp_b[2]):
                    kit.prop_bunk_unit(doubles=(fix in ("bunk4", "bunk2")),
                                       sign_name="sign_quarters" if fix == "officer_cabin" else "sign_bunk")
            # For 4-berth suites, place a second double bunk along the opposite side of the hull/partition
            if fix == "bunk4":
                sp_b2 = (placer.find_hull_spot(bbox_bl, 0.76, 1.24, (1.0, 0.0), prefer=(cx - 2.5, y1), hull_margin=0.22)
                         or placer.find_wall_spot(bbox_bl, 0.76, 1.24, "-X", (1.0, 0.0), prefer_t=0.60))
                if sp_b2:
                    with kit.at(sp_b2[0], sp_b2[1], z0, rz=sp_b2[2]):
                        kit.prop_bunk_unit(doubles=True, sign_name="sign_bunk")
            # Desk snapped neatly against an interior partition wall (back at +Y, chair at -Y)
            desk_wall = "+X" if cx < -2.0 else "-X"
            sp_d = (placer.find_wall_spot(bbox_bl, 0.90, 0.52, desk_wall, (0.0, 1.0), prefer_t=0.45, local_y_min=-1.08, local_y_max=0.48)
                    or placer.find_hull_spot(bbox_bl, 0.90, 0.52, (0.0, 1.0), prefer=(cx, y1), local_y_min=-1.08, local_y_max=0.48))
            if sp_d:
                with kit.at(sp_d[0], sp_d[1], z0, rz=sp_d[2]):
                    kit.prop_captain_desk()
                    with kit.at(0.0, -0.78, 0.0):
                        kit.chair("burgundy", "walnut_dk")
                        kit.col_cyl((0, 0, 0.45), 0.26, 0.9, 8)
                meta_trinkets.append({
                    "id": f"desk_d{dn}_{rid}",
                    "room": rm["name"],
                    "deck": dn,
                    "pos": [round(sp_d[0] - 0.45 * math.cos(sp_d[2]), 2), round(cy_floor + 0.85, 2),
                            round(-(sp_d[1] - 0.45 * math.sin(sp_d[2])), 2)],
                    "rot_y": round(sp_d[2], 3),
                })
                if is_captain:
                    meta_stations.append({
                        "id": "capt_codex",
                        "label": "CAPTAIN'S READY TERMINAL\n[E] Ship's Log & Codex",
                        "pos": [round(sp_d[0], 2), round(cy_floor + 1.0, 2), round(-sp_d[1], 2)],
                        "radius": 2.8,
                    })
            continue

        # Heads & Showers: snapped flush against the aft/outer hull wall facing toward the door
        if fix in ("head", "showers"):
            # Bridge Head (Deck 8) has outer hull on +X; all other heads/showers have outer hull on -Y
            head_pref = (x1, cy) if (dn == deck_count and x0 > 4.0) else (cx - 1.2, y0)
            sp_h = (placer.find_hull_spot(bbox_bl, 0.90, 0.55, (0.0, -1.0), prefer=head_pref, hull_margin=0.22, local_y_min=-0.35, local_y_max=0.60)
                    or placer.find_wall_spot(bbox_bl, 0.90, 0.55, "-Y", (0.0, -1.0), prefer_t=0.35, local_y_min=-0.35, local_y_max=0.60))
            if sp_h:
                with kit.at(sp_h[0], sp_h[1], z0, rz=sp_h[2]):
                    kit.prop_head_unit()
            if fix == "showers" or w_m > 3.5:
                sh_pref = (x1 - 0.8, y0) if not (dn == deck_count and x0 > 4.0) else (cx, y0)
                sp_sh = (placer.find_hull_spot(bbox_bl, 0.58, 0.58, (0.0, -1.0), prefer=sh_pref, hull_margin=0.22)
                         or placer.find_wall_spot(bbox_bl, 0.58, 0.58, "-Y", (0.0, -1.0), prefer_t=0.78))
                if sp_sh:
                    with kit.at(sp_sh[0], sp_sh[1], z0, rz=sp_sh[2]):
                        kit.prop_shower_unit()
            continue

        # Labs / Astrometrics / Hydroponics: lab bench flush against outer hull wall (facing hull/window)
        if fix in ("lab", "astrometrics", "hydroponics"):
            lab_pref = (cx, y0) if cy < 0.0 else (cx, y1)
            sp_l = (placer.find_hull_spot(bbox_bl, 1.08, 0.45, (0.0, 1.0), prefer=lab_pref, local_y_min=-1.08, local_y_max=0.45)
                    or placer.find_wall_spot(bbox_bl, 1.08, 0.45, "-Y" if cy < 0.0 else "+Y", (0.0, 1.0), prefer_t=0.5, local_y_min=-1.08, local_y_max=0.45))
            if sp_l:
                with kit.at(sp_l[0], sp_l[1], z0, rz=sp_l[2]):
                    kit.prop_lab_bench()
                    with kit.at(0.0, -0.78, 0.0):
                        kit.chair("teal", "graphite")
                        kit.col_cyl((0, 0, 0.45), 0.26, 0.9, 8)
            sp_p = placer.find_hull_spot(bbox_bl, 0.34, 0.34, (0.0, 1.0), prefer=(cx - 2.2, lab_pref[1]))
            if sp_p:
                with kit.at(sp_p[0], sp_p[1], z0):
                    kit.plant(1.15, 0.25, seed=dn * 19 + rid)
                    kit.col_cyl((0, 0, 0.4), 0.25, 0.8, 8)
            continue

        # Briefing / Tactical / Flight Ctrl / EPS / Workshop / Life Support: consoles against walls/hull
        if fix in ("briefing", "tactical", "drone_ctrl", "flight_ctrl", "avionics", "eps", "workshop", "lifesupport"):
            if fix == "briefing":
                sp_b = placer.find_spot(bbox_bl, 0.95, 1.25, prefer=(cx, cy), margin=0.45)
                if sp_b:
                    with kit.at(sp_b[0], sp_b[1], z0):
                        kit.prop_ops_table()
                        for ox_c, oy_c, rz_c in ((-0.90, 0.0, -PI / 2), (0.90, 0.0, PI / 2)):
                            with kit.at(ox_c, oy_c, 0, rz=rz_c):
                                kit.chair("teal", "graphite")
                                kit.col_cyl((0, -0.04, 0.45), 0.26, 0.9, 8)
            else:
                scr = "reactor" if fix in ("eps", "lifesupport") else ("tactical" if fix == "tactical" else "nav")
                cons_pref = (cx, y0) if cy < 0.0 else (cx, y1)
                sp_w = (placer.find_hull_spot(bbox_bl, 0.82, 0.36, (0.0, -1.0), prefer=cons_pref, local_y_min=0.0, local_y_max=0.65)
                        or placer.find_wall_spot(bbox_bl, 0.82, 0.36, "-Y" if cy < 0.0 else "+Y", (0.0, -1.0), prefer_t=0.5, local_y_min=0.0, local_y_max=0.65))
                if sp_w:
                    with kit.at(sp_w[0], sp_w[1], z0, rz=sp_w[2]):
                        kit.console(1.5, scr, ("keysA", "keysB", "keysC")[(dn + rid) % 3], 1.75)
            continue

        # Fallback: crate tucked neatly against outer hull wall for storage/armory/eva rooms
        fb_pref = (cx, y0) if cy < 0.0 else (cx, y1)
        sp_f = (placer.find_hull_spot(bbox_bl, 0.45, 0.42, (0.0, -1.0), prefer=fb_pref)
                or placer.find_spot(bbox_bl, 0.50, 0.50, prefer=(cx, cy), margin=0.30))
        if sp_f:
            rz_f = sp_f[2] if len(sp_f) == 3 else 0.0
            with kit.at(sp_f[0], sp_f[1], z0, rz=rz_f):
                kit.crate((0.75, 0.70, 0.65), "darkhatch" if fix in ("armory", "brig") else "crate", "bluecase")


# ---------------------------------------------------------------- Main Procedural GLB Compiler
def build_interior(plan: dict[str, Any], out_glb: str, out_meta: str, fast: bool = False) -> dict[str, int]:
    kit.reset_stores()
    decks = [d for d in plan["decks"] if int(d["deck"]) <= MAX_DECKS]
    decks.sort(key=lambda d: int(d["deck"]))
    deck_count = len(decks)
    shafts_m = plan["vertical_shafts"]
    tl_bl = compute_box_bl(shafts_m.get("turbolift"))
    ms_bl = compute_box_bl(shafts_m.get("main_stairs"))
    aux_bl = compute_box_bl(shafts_m.get("aux_stairs"))
    wet_bl = compute_box_bl(shafts_m.get("wet_riser"))
    aux_decks_set = set(shafts_m.get("aux_decks", []))

    assert tl_bl is not None and ms_bl is not None, "Missing primary vertical shafts in deckplan JSON"

    ms_w = ms_bl[1] - ms_bl[0]
    stair_land_w = min(1.30, ms_w * 0.32) if ms_w >= 3.8 else 1.0

    # Detect Bridge & Boarding Airlock decks dynamically from deckplan rooms
    bridge_dn = deck_count
    boarding_dn = min(4, deck_count) if deck_count <= 10 else min(6, deck_count)
    for dk in decks:
        for r in dk["rooms"]:
            if r["fixture"] == "bridge":
                bridge_dn = int(dk["deck"])
            elif r["fixture"] == "airlock":
                boarding_dn = int(dk["deck"])

    # Build continuous Turbolift Spine (open on South face -Y Blender / +Z Godot)
    kit.build_spine_14deck(tl_bl[0], tl_bl[1], tl_bl[2], tl_bl[3], deck_count=deck_count)

    # Pre-build occupied 0.5m maps and smooth curved polygons per deck
    deck_occ: dict[int, set[tuple[int, int]]] = {}
    deck_polys_bl: dict[int, list[tuple[float, float]] | None] = {}
    for dk in decks:
        dn = int(dk["deck"])
        g2d = dk["grid"]
        occ: set[tuple[int, int]] = set()
        for iz, row in enumerate(g2d):
            for ix, val in enumerate(row):
                if val >= 0:
                    occ.add((ix, iz))
        deck_occ[dn] = occ
        oc_raw = dk.get("outer_contour_m")
        if oc_raw and len(oc_raw) >= 6:
            poly_bl = ensure_ccw([(float(pt[0]), -float(pt[1])) for pt in oc_raw])
            deck_polys_bl[dn] = offset_polygon_outward(poly_bl, offset_m=0.06)
        else:
            deck_polys_bl[dn] = None

    meta_spawns: dict[str, list[float]] = {}
    meta_titles: dict[str, str] = {}
    meta_hull_y: list[float] = []
    meta_lights: list[dict[str, Any]] = []
    meta_stations: list[dict[str, Any]] = []
    meta_sliding_doors: list[dict[str, Any]] = []
    meta_trinkets: list[dict[str, Any]] = []
    meta_crates_pos: list[float] = [0.25, DECK_HEIGHT, -3.5]
    meta_warp_core_pos: list[float] = [-1.25, DECK_HEIGHT, -5.0]
    world_scale = float(plan.get("world_scale", 3.80))

    bridge_cx_bl = round(0.5 * (tl_bl[1] + ms_bl[0]), 2)
    bridge_chair_xy = (bridge_cx_bl, 2.00)  # Centered in wide bay between TL & Stairs facing curved forward canopy (+Y)
    bridge_meta: dict[str, Any] = {}
    airlock_spawn_default = [12.0, (boarding_dn - 1) * DECK_HEIGHT + 0.15, 0.0]

    for dk in decks:
        dn = int(dk["deck"])
        z0 = (dn - 1) * DECK_HEIGHT
        z1 = z0 + DECK_HEIGHT
        tier = kit.tier_for_deck(dn, deck_count)
        kit.group(f"Deck{dn}", tier)

        # grid_origin_m is the center of cell (0, 0); shift by -0.25 m to obtain corner (0, 0) bounds
        ox_m = float(dk["grid_origin_m"][0]) - 0.5 * BP_CELL_M
        oz_m = float(dk["grid_origin_m"][1]) - 0.5 * BP_CELL_M
        g2d = dk["grid"]
        h_g, w_g = len(g2d), len(g2d[0])
        occ = deck_occ[dn]
        occ_ix_min = min(ix for ix, _ in occ)
        occ_ix_max = max(ix for ix, _ in occ)
        lp_out = deck_polys_bl[dn]
        rbyid: dict[int, dict[str, Any]] = {int(r["id"]): r for r in dk["rooms"]}
        meta_titles[str(dn)] = f"DECK {dn:02d}: {dk['title']}"
        hull_y_val = round(float(dk["y_min_m"]) / world_scale, 4)
        if dn == bridge_dn:
            hull_y_val = max(hull_y_val, 13.85)
        meta_hull_y.append(hull_y_val)

        def find_rid(fx: str) -> int | None:
            for rk, rv in rbyid.items():
                if rv["fixture"] == fx:
                    return rk
            return None

        rid_tl = find_rid("turbolift")
        rid_ms = find_rid("main_stairs")
        rid_aux = find_rid("aux_stairs")
        rid_wet = find_rid("wet_riser")
        rid_void = find_rid("hangar_void") or find_rid("core_void")

        room_cells: dict[int, set[tuple[int, int]]] = {}
        for ix, iz in occ:
            rid = int(g2d[iz][ix])
            room_cells.setdefault(rid, set()).add((ix, iz))

        # --- 1. Curved Floor Slabs (zero-overlap clipped strips), leaving shafts & voids OPEN ---
        cells_by_mat: dict[tuple[str, str | None], set[tuple[int, int]]] = {}
        floor_cells_all: set[tuple[int, int]] = set()
        for ix, iz in occ:
            rid = int(g2d[iz][ix])
            cx_m = ox_m + (ix + 0.5) * BP_CELL_M
            if rid == rid_void:
                continue
            if rid == rid_tl and dn > 1:
                continue
            if rid == rid_ms and dn > 1 and cx_m + BP_CELL_M * 0.5 > ms_bl[0] + stair_land_w + 1e-3:
                continue
            if rid == rid_aux and dn > 2 and aux_bl is not None and cx_m + BP_CELL_M * 0.5 > aux_bl[0] + 1.0 + 1e-3:
                continue
            fm = floor_mat_for(rbyid.get(rid))
            cells_by_mat.setdefault(fm, set()).add((ix, iz))
            floor_cells_all.add((ix, iz))

        deck_floor_rects_bl: list[tuple[float, float, float, float]] = []
        # The stairwell opening ends exactly where the flight tops out, not on the 0.5 m cell grid: a grid edge
        # left a 0.22 m lip of slab over the top flight that the walker's head and body ran into.
        if rid_ms is not None and dn > 1:
            fm_ms = floor_mat_for(rbyid.get(rid_ms))
            stair_hole_filler(ms_bl, ms_bl[0] + stair_land_w, ox_m, z0, fm_ms[0], fm_ms[1], up=True, add_col=True)
            stair_hole_fascia(ms_bl, ms_bl[0] + stair_land_w, z0)
        if dn > 1 and tl_bl is not None:
            # Same slab band above each turbolift doorway (the shaft opens to the south, -Y): close it toward the deck.
            ty = tl_bl[2] - 0.09
            zb, zt = z0 - SLAB_H - 0.03, z0
            kit.emit(kit.P, [(tl_bl[0], ty, zb), (tl_bl[1], ty, zb), (tl_bl[1], ty, zt), (tl_bl[0], ty, zt)],  # winding faces -Y
                     [(0, 1, 2, 3)], col="rib_dk")
        if rid_aux is not None and dn > 2 and aux_bl is not None:
            fm_aux = floor_mat_for(rbyid.get(rid_aux))
            stair_hole_filler(aux_bl, aux_bl[0] + 1.0, ox_m, z0, fm_aux[0], fm_aux[1], up=True, add_col=True)
            stair_hole_fascia(aux_bl, aux_bl[0] + 1.0, z0)
        for (fmat, fcol), cset in cells_by_mat.items():
            emit_clipped_strips(cset, g2d, ox_m, oz_m, occ_ix_min, occ_ix_max, z0, fmat, fcol, lp_out, up=True, add_col=True)
            for ix0, iz0, ix1, iz1 in greedy_rects(cset):
                deck_floor_rects_bl.append((ox_m + ix0 * BP_CELL_M, -(oz_m + iz1 * BP_CELL_M), ox_m + ix1 * BP_CELL_M, -(oz_m + iz0 * BP_CELL_M)))

        # Underside hull cap where Deck d-1 doesn't cover beneath Deck d (Deck 1 bottom + hull step overhangs)
        prev_occ = deck_occ.get(dn - 1, set())
        overhang_under: set[tuple[int, int]] = set()
        for ix, iz in floor_cells_all:
            if dn == 1 or (ix, iz) not in prev_occ:
                overhang_under.add((ix, iz))
        if overhang_under:
            emit_clipped_strips(overhang_under, g2d, ox_m, oz_m, occ_ix_min, occ_ix_max, z0 - SLAB_H, kit.P, "graphite", lp_out, up=False, add_col=False)

        # --- 2. Curved Ceilings & Multi-Deck Void Openings ---
        ceil_cells: set[tuple[int, int]] = set()
        next_dk = decks[dn] if dn < deck_count else None
        next_g = next_dk["grid"] if next_dk is not None else None
        next_rbyid = {int(r["id"]): r for r in next_dk["rooms"]} if next_dk is not None else {}
        for ix, iz in occ:
            rid = int(g2d[iz][ix])
            cx_m = ox_m + (ix + 0.5) * BP_CELL_M
            if rid == rid_tl and dn < deck_count:
                continue
            if rid == rid_ms and dn < deck_count and cx_m + BP_CELL_M * 0.5 > ms_bl[0] + stair_land_w + 1e-3:
                continue
            if rid == rid_aux and dn in aux_decks_set and (dn + 1) in aux_decks_set and aux_bl is not None and cx_m + BP_CELL_M * 0.5 > aux_bl[0] + 1.0 + 1e-3:
                continue
            if next_g is not None:
                n_rid = int(next_g[iz][ix])
                if n_rid >= 0:
                    n_fix = next_rbyid.get(n_rid, {}).get("fixture", "")
                    if n_fix in ("core_void", "hangar_void"):
                        continue  # Open atrium above Warp Core and Shuttle Bay!
            ceil_cells.add((ix, iz))

        if rid_ms is not None and dn < deck_count:
            stair_hole_filler(ms_bl, ms_bl[0] + stair_land_w, ox_m, z0 + WALL_H, kit.P, "ceil", up=False, add_col=False)
        if rid_aux is not None and aux_bl is not None and dn in aux_decks_set and (dn + 1) in aux_decks_set:
            stair_hole_filler(aux_bl, aux_bl[0] + 1.0, ox_m, z0 + WALL_H, kit.P, "ceil", up=False, add_col=False)
        emit_clipped_strips(ceil_cells, g2d, ox_m, oz_m, occ_ix_min, occ_ix_max, z0 + WALL_H, kit.P, "ceil", lp_out, up=False, add_col=(dn == deck_count))
        if dn == deck_count:
            emit_clipped_strips(ceil_cells, g2d, ox_m, oz_m, occ_ix_min, occ_ix_max, z0 + DECK_HEIGHT, kit.P, "graphite", lp_out, up=True, add_col=False)

        # --- 3. Space Hilton Recessed Ceiling Skylight Coffers & Warm Deck Lighting ---
        warm_deck = (tier in ("living", "med", "cmd"))
        cove_col = "warm" if warm_deck else "white"
        xs_c = [ox_m + ix * BP_CELL_M for ix, _ in ceil_cells]
        ys_c = [-(oz_m + iz * BP_CELL_M) for _, iz in ceil_cells]
        if xs_c and ys_c:
            min_x, max_x = min(xs_c), max(xs_c)
            min_y, max_y = min(ys_c), max(ys_c)
            n_cx = max(3, min(7, int((max_x - min_x) / 3.9)))
            n_cy = max(1, min(4, int((max_y - min_y) / 3.6)))
            for cj in range(n_cy):
                ly = min_y + (max_y - min_y) * (cj + 0.5) / n_cy
                for ci in range(n_cx):
                    lx = min_x + (max_x - min_x) * (ci + 0.5) / n_cx
                    # Leave room around the central Elliptical Bridge Skylight Dome on Bridge deck
                    if dn == bridge_dn and math.hypot(lx - bridge_chair_xy[0], ly - (bridge_chair_xy[1] + 0.35)) < 3.4:
                        continue
                    if tl_bl[0] - 0.6 <= lx <= tl_bl[1] + 0.6 and tl_bl[2] - 0.6 <= ly <= tl_bl[3] + 0.6:
                        continue
                    ix_l = int(math.floor((lx - ox_m) / BP_CELL_M))
                    iz_l = int(math.floor(((-ly) - oz_m) / BP_CELL_M))
                    has_ceil_patch = all((ix_l + dx, iz_l + dz) in ceil_cells for dx in (-2, -1, 0, 1, 2) for dz in (-1, 0, 1))
                    if has_ceil_patch:
                        # Champagne outer coffer bezel + cherry-wood inner trim + unobstructed glowing frosted diffuser on bottom!
                        kit.box((lx, ly, z0 + WALL_H - 0.026), (1.88, 0.90, 0.048), "rib", 0.014)
                        if warm_deck:
                            kit.box((lx, ly, z0 + WALL_H - 0.044), (1.72, 0.74, 0.022), None, 0.008, kit.WOOD)
                        kit.glow(cove_col, (lx, ly, z0 + WALL_H - 0.060), (1.54, 0.58, 0.014))
            n_c = max(3, min(6, int((max_x - min_x) / 4.2)))
            for ci in range(n_c):
                lx = min_x + (max_x - min_x) * (ci + 0.5) / n_c
                # Always emit well-distributed Omni lights across Port/Center/Stbd inside the curved deck
                if lp_out is None or point_in_convex_poly(lx, 0.0, lp_out, margin=1.0):
                    meta_lights.append({
                        "deck": dn,
                        "color": "warm" if warm_deck else "cool",
                        "pos": [round(lx, 2), round(z0 + 3.05, 2), 0.0],
                        "col": [1.0, 0.92, 0.82] if warm_deck else [0.88, 0.94, 1.0],
                        "range": 19.0,
                        "energy": 1.40 if warm_deck else 1.28,
                    })
        if dn <= (deck_count // 2) and rid_void is None:
            kit.tube([(-3.5, -1.15, z0 + WALL_H - 0.08), (4.5, -1.15, z0 + WALL_H - 0.08)], 0.045, "orange" if dn <= 2 else "steel_lt", 7, cap=False)

        # --- 4. Sealed Wet Riser & Walkable Companionway Stairwells ---
        if rid_wet is not None and wet_bl is not None:
            wx0, wx1, wy0, wy1 = wet_bl
            kit.box(((wx0 + wx1) * 0.5, (wy0 + wy1) * 0.5, z0 + WALL_H * 0.5),
                    (wx1 - wx0, wy1 - wy0, WALL_H), "rib_dk", 0.02)
            kit.col_box(((wx0 + wx1) * 0.5, (wy0 + wy1) * 0.5, z0 + WALL_H * 0.5),
                        (wx1 - wx0, wy1 - wy0, WALL_H))

        if dn < deck_count and rid_ms is not None:
            kit.prop_uturn_stairs(z0, ms_bl[0], ms_bl[2], ms_bl[1] - ms_bl[0], ms_bl[3] - ms_bl[2], DECK_HEIGHT,
                                  close_under=(dn == 1))
        if dn in aux_decks_set and (dn + 1) in aux_decks_set and aux_bl is not None and rid_aux is not None:
            kit.prop_uturn_stairs(z0, aux_bl[0], aux_bl[2], aux_bl[1] - aux_bl[0], aux_bl[3] - aux_bl[2], DECK_HEIGHT,
                                  close_under=(dn == min(aux_decks_set)))

        # --- 5. Sweeping Curved Exterior Bulkheads & Panoramic Live Windows (`TNG_Glass`) ---
        win_allowed_deck = (dn >= boarding_dn)
        loops = [lp_out] if lp_out is not None else [offset_polygon_outward(l_ext, offset_m=0.06) for l_ext in extract_outer_loops(occ, ox_m, oz_m)]
        for loop_pts in loops:
            if loop_pts is None:
                continue
            m = len(loop_pts)
            seg_is_win: list[bool] = [False] * m
            seg_valid: list[bool] = [False] * m
            for si in range(m):
                p0, p1 = loop_pts[si], loop_pts[(si + 1) % m]
                dx, dy = p1[0] - p0[0], p1[1] - p0[1]
                L = math.hypot(dx, dy)
                if L < 0.14:
                    continue
                seg_valid[si] = True
                ux, uy = dx / L, dy / L
                n_in = (-uy, ux)  # CCW loop -> left vector points strictly into deck interior!
                mx, my = (p0[0] + p1[0]) * 0.5, (p0[1] + p1[1]) * 0.5
                adj_rid = room_at_xy(g2d, ox_m, oz_m, mx + n_in[0] * 0.35, my + n_in[1] * 0.35)
                if adj_rid < 0:
                    adj_rid = room_at_xy(g2d, ox_m, oz_m, mx + n_in[0] * 0.75, my + n_in[1] * 0.75)
                adj_rm = rbyid.get(adj_rid)
                adj_fix = adj_rm["fixture"] if adj_rm else ""

                # Forward curved window arc (+Y Blender = -Z Godot -> n_in.y < -0.25)
                is_win = (
                    win_allowed_deck
                    and n_in[1] < -0.25
                    and adj_fix not in ("turbolift", "main_stairs", "aux_stairs", "wet_riser", "head", "showers")
                )
                seg_is_win[si] = is_win
                n_bays = max(1, int(round(L / 2.05)))
                if is_win:
                    kinds = ["window"] * n_bays
                else:
                    if dn <= 2 or adj_fix in ("eps", "workshop", "lifesupport"):
                        pat = ["pipes", "panel", "screen", "locker"]
                    elif dn <= boarding_dn or adj_fix in ("cargo", "shuttle_bay", "storage", "airlock"):
                        pat = ["net", "locker", "panel", "screen"]
                    elif tier in ("cmd", "living") or adj_fix in ("bridge", "lounge", "mess"):
                        pat = ["pad", "screen", "pad", "panel"]
                    else:
                        pat = ["pad", "locker", "screen", "panel"]
                    kinds = [pat[(si + k) % len(pat)] for k in range(n_bays)]

                kit.wall_run(dn, si, p0, p1, kinds, ends=(False, False), holds=(not is_win and L > 1.2), inward_hint=n_in)

            # Structural vertex ribs or sleek window mullions along curved joints
            for si in range(m):
                p_prev = loop_pts[(si - 1) % m]
                p_curr = loop_pts[si]
                p_next = loop_pts[(si + 1) % m]
                u0 = Vector((p_curr[0] - p_prev[0], p_curr[1] - p_prev[1]))
                u1 = Vector((p_next[0] - p_curr[0], p_next[1] - p_curr[1]))
                if u0.length > 0.1 and u1.length > 0.1:
                    n0 = Vector((-u0.y, u0.x)).normalized()
                    n1 = Vector((-u1.y, u1.x)).normalized()
                    navg = n0 + n1
                    if navg.length > 1e-4:
                        if seg_is_win[(si - 1) % m] and seg_is_win[si]:
                            with kit.at(p_curr[0], p_curr[1], z0, rz=math.atan2(navg.y, navg.x) - PI * 0.5):
                                kit.mullion()
                        else:
                            kit.corner_rib(p_curr[0], p_curr[1], z0, navg.x, navg.y)

        # Starboard Boarding Airlock heavy bulkhead frame + twin "airlock" sliding doors on boarding deck
        if dn == boarding_dn:
            air_x = max(p[0] for p in loop_pts) if lp_out is not None else 18.2
            air_x_in = round(air_x - 0.10, 2)
            kit.prop_airlock_wall(z0, air_x_in, 0.0, inward_sign=-1.0)
            meta_sliding_doors.append({
                "label": f"D{dn:02d}_Airlock_Exit",
                "deck": dn,
                "room": "BERTH A-1 AIRLOCK",
                "style": "airlock",
                "pos": [round(air_x_in - 0.12, 3), round(z0, 3), 0.0],
                "rot_y": round(PI * 0.5, 4),
                "width": 2.30,
                "height": 2.55,
                "open_radius": 2.8,
            })
            meta_stations.append({
                "id": "airlock_exit",
                "label": "STARBOARD AIRLOCK // BERTH A-1\n[E] Step Out to Promenade",
                "pos": [round(air_x_in - 1.2, 2), round(z0 + 1.2, 2), 0.0],
                "radius": 3.4,
            })
            airlock_spawn_default = [round(air_x_in - 1.85, 2), round(z0 + 0.15, 2), 0.0]

        # --- 6. Interior Partitions (clipped flush to curved hull), Wide TNG Portals & Sliding Doors ---
        h_segs: dict[tuple[int, int, int], list[int]] = {}
        v_segs: dict[tuple[int, int, int], list[int]] = {}
        for iz in range(h_g):
            for ix in range(w_g):
                a = int(g2d[iz][ix])
                if a < 0:
                    continue
                if iz + 1 < h_g:
                    b = int(g2d[iz + 1][ix])
                    if b >= 0 and b != a:
                        pair = (a, b) if a < b else (b, a)
                        h_segs.setdefault((iz + 1, pair[0], pair[1]), []).append(ix)
                if ix + 1 < w_g:
                    b = int(g2d[iz][ix + 1])
                    if b >= 0 and b != a:
                        pair = (a, b) if a < b else (b, a)
                        v_segs.setdefault((ix + 1, pair[0], pair[1]), []).append(iz)

        def group_runs(indices: list[int]) -> list[tuple[int, int]]:
            s = sorted(set(indices))
            runs: list[tuple[int, int]] = []
            for k in s:
                if not runs or k != runs[-1][1]:
                    runs.append((k, k + 1))
                else:
                    runs[-1] = (runs[-1][0], k + 1)
            return runs

        pair_doors: dict[tuple[int, int], list[tuple[float, float, str, dict[str, Any]]]] = {}
        for dr in dk["doors"]:
            r0, r1 = int(dr["connects"][0]), int(dr["connects"][1])
            dx_m, dz_m = float(dr["x_m"]), float(dr["z_m"])
            ori = str(dr["orientation"])
            pair = (min(r0, r1), max(r0, r1))
            pair_doors.setdefault(pair, []).append((dx_m, -dz_m, ori, dr))

        door_keepouts: list[tuple[float, float, float]] = []

        def emit_partition_segment(raw_p0: tuple[float, float], raw_p1: tuple[float, float],
                                   r_a: int, r_b: int, seg_ori: str) -> None:
            if lp_out is not None:
                clipped_seg = clip_segment_to_convex(raw_p0, raw_p1, lp_out)
                if clipped_seg is None:
                    return
                p0, p1 = clipped_seg
            else:
                p0, p1 = raw_p0, raw_p1

            fix_a = rbyid.get(r_a, {}).get("fixture", "corridor")
            fix_b = rbyid.get(r_b, {}).get("fixture", "corridor")
            pair = (min(r_a, r_b), max(r_a, r_b))

            if rid_tl in pair:
                if seg_ori == "H" and abs(p0[1] - tl_bl[2]) < 0.15:
                    L_seg = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
                    t_c = ((tl_bl[0] + tl_bl[1]) * 0.5 - p0[0]) / max(1e-4, p1[0] - p0[0]) * L_seg
                    dw_tl = min(1.75, max(1.25, L_seg - 0.36))
                    kit.partition_run(z0, p0, p1, door_slots=[{
                        "t": max(dw_tl * 0.5 + 0.18, min(L_seg - dw_tl * 0.5 - 0.18, t_c)),
                        "width": dw_tl,
                        "jamb_w": 0.18,
                        "height": 2.48,
                        "sign": "sign_lift",
                        "deck_num": dn,
                        "accent": "amber",
                        "sign_dual": False,
                    }], wall_col="wall")
                    tl_cx = 0.5 * (tl_bl[0] + tl_bl[1])
                    door_keepouts.append((tl_cx, tl_bl[2] - 0.7, 1.40))
                    meta_stations.append({
                        "id": "turbolift",
                        "label": f"PORT TURBOLIFT SPINE (DECK {dn})\n[E] Select Deck  |  [ / ] Step Deck",
                        "pos": [round(tl_cx, 2), round(z0 + 1.2, 2), round(-tl_bl[2] + 0.65, 2)],
                        "radius": 2.6,
                    })
                return

            if fix_a in ("hangar_void", "core_void") or fix_b in ("hangar_void", "core_void"):
                other_fix = fix_b if fix_a in ("hangar_void", "core_void") else fix_a
                if other_fix in ("head", "showers", "bunk2", "bunk4", "officer_cabin", "sickbay"):
                    kit.partition_run(z0, p0, p1, door_slots=[], wall_col="wall")
                    return
                kit.prop_catwalk_railing(p0, p1, z0)
                if other_fix == "flight_ctrl":
                    kit.emit(kit.PART_GLASS,
                             [(p0[0], p0[1], z0 + 1.02), (p1[0], p1[1], z0 + 1.02),
                              (p1[0], p1[1], z0 + WALL_H - 0.18), (p0[0], p0[1], z0 + WALL_H - 0.18)],
                             [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
                return

            st_box = ms_bl if rid_ms in pair else (aux_bl if rid_aux in pair else None)
            if st_box is not None:
                L_seg = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
                if seg_ori == "H" and abs(p0[1] - st_box[2]) < 0.15 and min(p0[0], p1[0]) < st_box[0] + stair_land_w * 0.9:
                    lx_mid = st_box[0] + stair_land_w * 0.5
                    t_c = (lx_mid - p0[0]) / max(1e-4, p1[0] - p0[0]) * L_seg
                    dw_st = min(1.20, max(1.00, stair_land_w - 0.16))
                    jw_st = 0.08 if stair_land_w <= 1.35 else 0.14
                    if 0.0 <= t_c <= L_seg and L_seg >= dw_st:
                        kit.partition_run(z0, p0, p1, door_slots=[{
                            "t": max(dw_st * 0.5 + jw_st * 0.5, min(L_seg - dw_st * 0.5 - jw_st * 0.5, t_c)),
                            "width": dw_st,
                            "jamb_w": jw_st,
                            "height": 2.48,
                            "accent": "cyan",
                        }], wall_col="wall")
                        door_keepouts.append((lx_mid, st_box[2] - 0.7, 1.35))
                        return
                kit.partition_run(z0, p0, p1, door_slots=[], wall_col="wall")
                return

            a_v, b_v = Vector(p0), Vector(p1)
            dvec = b_v - a_v
            L_seg = dvec.length
            if L_seg < 0.12:
                return
            u = dvec / L_seg
            rz = math.atan2(u.y, u.x)
            slots: list[dict[str, Any]] = []
            for d_x, d_y, _d_ori, _dr in pair_doors.get(pair, []):
                proj_t = (d_x - p0[0]) * u.x + (d_y - p0[1]) * u.y
                perp = abs((d_x - p0[0]) * (-u.y) + (d_y - p0[1]) * u.x)
                if -0.45 <= proj_t <= L_seg + 0.45 and perp <= 0.65:
                    non_corr_id = r_b if r_a == 0 else r_a
                    target_rm = rbyid.get(non_corr_id, {})
                    t_fix = str(target_rm.get("fixture", ""))
                    t_name = str(target_rm.get("name", ""))
                    dw = 1.48 if t_fix in ("head", "showers") else 1.85
                    dw = min(dw, max(1.35, L_seg - 0.36))
                    tc = max(dw * 0.5 + 0.18, min(L_seg - dw * 0.5 - 0.18, proj_t))
                    dc = a_v + u * tc
                    dstyle = "head" if t_fix in ("head", "showers") else "standard"
                    slots.append({
                        "t": tc,
                        "width": dw,
                        "jamb_w": 0.18,
                        "height": 2.48,
                        "sign": short_sign(t_name, t_fix),
                        "deck_num": None,
                        "accent": "cyan" if dstyle == "head" else "amber",
                        "sign_dual": True,
                    })
                    door_keepouts.append((dc.x, dc.y, 1.80))
                    meta_sliding_doors.append({
                        "label": f"D{dn:02d}_{t_fix}_{r_a}_{r_b}",
                        "deck": dn,
                        "room": t_name,
                        "style": dstyle,
                        "pos": [round(dc.x, 3), round(z0, 3), round(-dc.y, 3)],
                        "rot_y": round(rz, 4),
                        "width": round(dw, 3),
                        "height": 2.45,
                        "open_radius": 2.65,
                    })
            kit.partition_run(z0, p0, p1, door_slots=slots, wall_col="wall")

        for (iz_e, r0, r1), ixs in sorted(h_segs.items()):
            y_m = -(oz_m + iz_e * BP_CELL_M)
            for ia, ib in group_runs(ixs):
                # Slight overshoot beyond boundary grid cells so Cyrus-Beck clips flush into curved lp_out
                x_a = (ox_m + ia * BP_CELL_M) - (1.0 if ia == 0 or g2d[iz_e][ia - 1] < 0 or g2d[iz_e - 1][ia - 1] < 0 else 0.0)
                x_b = (ox_m + ib * BP_CELL_M) + (1.0 if ib >= w_g or g2d[iz_e][ib] < 0 or g2d[iz_e - 1][ib] < 0 else 0.0)
                emit_partition_segment((x_a, y_m), (x_b, y_m), r0, r1, "H")

        for (ix_e, r0, r1), izs in sorted(v_segs.items()):
            x_m = ox_m + ix_e * BP_CELL_M
            for ia, ib in group_runs(izs):
                y_bot = -(oz_m + ib * BP_CELL_M) - (1.0 if ib >= h_g or g2d[ib][ix_e] < 0 or g2d[ib][ix_e - 1] < 0 else 0.0)
                y_top = -(oz_m + ia * BP_CELL_M) + (1.0 if ia == 0 or g2d[ia - 1][ix_e] < 0 or g2d[ia - 1][ix_e - 1] < 0 else 0.0)
                emit_partition_segment((x_m, y_bot), (x_m, y_top), r0, r1, "V")

        # --- 7. Compute Clean Deck Spawn Point (strictly on solid floor, clear of walls/doors/furniture) ---
        if dn == boarding_dn:
            sp_gx, sp_gz = airlock_spawn_default[0], airlock_spawn_default[2]
        elif dn == bridge_dn:
            sp_gx, sp_gz = bridge_cx_bl, 0.25  # Behind Bridge horseshoe rail in open center promenade
        else:
            sp_gx, sp_gz = round(0.5 * (tl_bl[1] + ms_bl[0]), 2), 0.15  # Center of wide 2.5m corridor between TL & Stairs
        meta_spawns[str(dn)] = [round(sp_gx, 2), round(z0 + 0.15, 2), round(sp_gz, 2)]

        # Build Bridge Command furniture centered cleanly on Bridge deck
        if dn == bridge_dn:
            aft_l = round(bridge_cx_bl - 2.6, 2)
            aft_r = round(bridge_cx_bl + 2.6, 2)
            kit.prop_bridge_command(z0, chair_xy=bridge_chair_xy, aft_banks=[
                (aft_l, -1.65, 0.0, "systems_14", "keysA"),
                (aft_r, -1.65, 0.0, "nav", "keysB"),
            ])
            cx_b, cy_b = bridge_chair_xy
            bridge_meta = {
                "bridge_deck": bridge_dn,
                "eye": [round(cx_b, 2), round(z0 + 1.36, 2), round(-cy_b, 2)],
                "stand_pos": [round(cx_b + 0.62, 2), round(z0 + 0.15, 2), round(-cy_b, 2)],
                "screen_pos": [round(cx_b, 2), round(z0 + 2.05, 2), round(-(cy_b + 1.82), 2)],
                "radar_pos": [round(cx_b, 2), round(z0 + 1.05, 2), round(-(cy_b + 1.25), 2)],
                "starmap_pos": [round(cx_b, 2), round(z0 + 1.02, 2), round(-(cy_b + 1.22), 2)],
            }
            meta_stations.append({
                "id": "captain_chair",
                "label": "CAPTAIN'S CHAIR\n[E] Take the Helm",
                "pos": [round(cx_b, 2), round(z0 + 1.05, 2), round(-cy_b, 2)],
                "radius": 1.65,
            })
            meta_stations.append({
                "id": "bridge_helm",
                "label": "BRIDGE CONN & STARMAP CONSOLE\n[E] Plot Jump Route / Launch",
                "pos": [round(cx_b, 2), round(z0 + 1.05, 2), round(-(cy_b + 1.22), 2)],
                "radius": 2.6,
            })
            meta_stations.append({
                "id": "bridge_aft_lcars",
                "label": "BRIDGE ENGINEERING SUB-SYSTEMS\n[E] Warp Core & Repairs",
                "pos": [aft_l, round(z0 + 1.05, 2), 1.65],
                "radius": 2.6,
            })

        # Keepout bubbles around spawns, doors, and stair throats
        keepouts = list(door_keepouts)
        keepouts.append((sp_gx, -sp_gz, 1.45))
        keepouts.append((0.5 * (tl_bl[0] + tl_bl[1]), tl_bl[2] - 0.90, 1.40))
        keepouts.append((ms_bl[0] + stair_land_w * 0.5, ms_bl[2] - 0.90, 1.35))

        placer = RoomPlacer(deck_floor_rects_bl, keepouts, outer_poly_bl=lp_out)
        # Add Situation Table on Deck 1 Engineering (inside Warp Core chamber in front of core, or in EPS bay)
        if dn == 1:
            wc_rm = next((r for r in dk["rooms"] if r["fixture"] == "warp_core"), None)
            eps_rm = next((r for r in dk["rooms"] if r["fixture"] == "eps"), None)
            sp_st = None
            if wc_rm is not None:
                wb = wc_rm["bbox_m"]
                sp_st = placer.find_spot((wb[0], -wb[3], wb[2], -wb[1]), 0.85, 1.18, prefer=(0.5 * (wb[0] + wb[2]), 2.6), margin=0.35)
            if sp_st is None and eps_rm is not None:
                eb = eps_rm["bbox_m"]
                sp_st = placer.find_spot((eb[0], -eb[3], eb[2], -eb[1]), 0.85, 1.18, prefer=(0.5 * (eb[0] + eb[2]), -0.5 * (eb[1] + eb[3])), margin=0.45)
            if sp_st is not None:
                with kit.at(sp_st[0], sp_st[1], z0):
                    kit.prop_situation_table()
                sit_pos = [round(sp_st[0], 2), round(z0 + 1.0, 2), round(-sp_st[1], 2)]
            else:
                sit_pos = [bridge_cx_bl, round(z0 + 1.0, 2), -2.5]
            meta_stations.append({
                "id": "eng_pool",
                "label": "ENGINEERING SITUATION TABLE\n[E] Warp Core, Repairs & Outfitting",
                "pos": sit_pos,
                "radius": 2.9,
            })
        furnish_deck_rooms(dn, deck_count, z0, dk["rooms"], room_cells, ox_m, oz_m, placer,
                           meta_stations, meta_crates_pos, meta_trinkets, meta_warp_core_pos)

    # Verify geometry, curved floors, 100% capsule reachability & doorway apertures BEFORE baking/exporting
    verify_collisions_in_python(decks, meta_spawns, tl_bl, ms_bl, deck_polys_bl, meta_sliding_doors, stair_land_w)

    stats = kit.finalize_and_export(out_glb, fast=fast)
    glass_tris = {g: t for g, t in stats.items() if kit.GLASS in g}
    print(f"Exported {out_glb}: {len(stats)} mesh/col objects, glass_tris={glass_tris}, doors={len(meta_sliding_doors)}, stations={len(meta_stations)}")

    airlock_spawn = meta_spawns.get(str(boarding_dn), airlock_spawn_default)
    tl_c_gx = round(0.5 * (tl_bl[0] + tl_bl[1]), 2)
    tl_c_gz = round(-0.5 * (tl_bl[2] + tl_bl[3]), 2)

    meta = {
        "ship_name": plan.get("ship_name", "GEMINI-CLASS CORVETTE"),
        "registry": plan.get("registry", "CS-04"),
        "deck_count": deck_count,
        "deck_height_m": DECK_HEIGHT,
        "default_boarding_deck": boarding_dn,
        "bridge_deck": bridge_dn,
        "turbolift_box": {
            "x_min_m": round(tl_bl[0], 2),
            "x_max_m": round(tl_bl[1], 2),
            "z_min_m": round(-tl_bl[3], 2),
            "z_max_m": round(-tl_bl[2], 2),
        },
        "main_stairs_box": {
            "x_min_m": round(ms_bl[0], 2),
            "x_max_m": round(ms_bl[1], 2),
            "z_min_m": round(-ms_bl[3], 2),
            "z_max_m": round(-ms_bl[2], 2),
            "land_w_m": round(stair_land_w, 2),
        },
        "deck_spawns": meta_spawns,
        "deck_titles": meta_titles,
        "deck_hull_y": meta_hull_y,
        "bridge_anchor": bridge_meta,
        "warp_core_pos": meta_warp_core_pos,
        "cargo_crate_origin": meta_crates_pos,
        "airlock_spawn": airlock_spawn,
        "stations": meta_stations,
        "sliding_doors": meta_sliding_doors,
        "trinket_anchors": meta_trinkets,
        "lights": meta_lights,
        "kit_metrics": kit.KIT_METRICS,
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    }
    os.makedirs(os.path.dirname(os.path.abspath(out_meta)), exist_ok=True)
    with open(out_meta, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)
    print(f"Wrote metadata {out_meta} (turbolift center Godot XZ=({tl_c_gx}, {tl_c_gz}))")
    return stats


def _pt_seg_dist2_2d(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    vx, vy = bx - ax, by - ay
    l2 = vx * vx + vy * vy
    if l2 < 1e-12:
        return (px - ax) ** 2 + (py - ay) ** 2
    t = max(0.0, min(1.0, ((px - ax) * vx + (py - ay) * vy) / l2))
    return (px - (ax + t * vx)) ** 2 + (py - (ay + t * vy)) ** 2


def _pt_in_tri_2d(px: float, py: float, a: tuple[float, float], b: tuple[float, float], c: tuple[float, float]) -> bool:
    def s(p1: tuple[float, float], p2: tuple[float, float], p3: tuple[float, float]) -> float:
        return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])
    d1, d2, d3 = s((px, py), a, b), s((px, py), b, c), s((px, py), c, a)
    return not (((d1 < 0) or (d2 < 0) or (d3 < 0)) and ((d1 > 0) or (d2 > 0) or (d3 > 0)))


def _tri_hits_cyl_bl(tri: tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]],
                     px: float, py: float, z_lo: float, z_hi: float, r: float) -> bool:
    zs = (tri[0][2], tri[1][2], tri[2][2])
    if max(zs) <= z_lo or min(zs) >= z_hi:
        return False
    xs = (tri[0][0], tri[1][0], tri[2][0])
    ys = (tri[0][1], tri[1][1], tri[2][1])
    if px + r < min(xs) or px - r > max(xs) or py + r < min(ys) or py - r > max(ys):
        return False
    a, b, c = (tri[0][0], tri[0][1]), (tri[1][0], tri[1][1]), (tri[2][0], tri[2][1])
    if _pt_in_tri_2d(px, py, a, b, c):
        return True
    r2 = r * r
    return (
        _pt_seg_dist2_2d(px, py, a[0], a[1], b[0], b[1]) < r2
        or _pt_seg_dist2_2d(px, py, b[0], b[1], c[0], c[1]) < r2
        or _pt_seg_dist2_2d(px, py, c[0], c[1], a[0], a[1]) < r2
    )


def verify_collisions_in_python(
    decks: list[dict[str, Any]],
    meta_spawns: dict[str, list[float]],
    tl_bl: tuple[float, float, float, float],
    ms_bl: tuple[float, float, float, float],
    deck_polys_bl: dict[int, list[tuple[float, float]] | None],
    meta_sliding_doors: list[dict[str, Any]],
    stair_land_w: float = 1.0,
) -> None:
    """Validate floor support, standing clearance, curved floor coverage, Turbolift, windows, 100% reachability & doorways."""
    deck_count = len(decks)
    V, F = [], []
    all_col_tris: list[tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]]] = []
    for _g, items in kit.COL.items():
        for vs, fs in items:
            k = len(V)
            V += vs
            for f in fs:
                F.append(tuple(i + k for i in f))
                if len(f) == 3:
                    v0, v1, v2 = vs[f[0]], vs[f[1]], vs[f[2]]
                    all_col_tris.append(((v0.x, v0.y, v0.z), (v1.x, v1.y, v1.z), (v2.x, v2.y, v2.z)))
                else:
                    for ti in range(1, len(f) - 1):
                        v0, v1, v2 = vs[f[0]], vs[f[ti]], vs[f[ti + 1]]
                        all_col_tris.append(((v0.x, v0.y, v0.z), (v1.x, v1.y, v1.z), (v2.x, v2.y, v2.z)))
    bvh = BVHTree.FromPolygons(V, F, epsilon=0.0)

    # 1. Deck spawns stand on solid floor & capsule has room
    for d in range(1, deck_count + 1):
        gx, gy, gz = meta_spawns[str(d)]
        bx, by, bz = gx, -gz, gy
        hit = bvh.ray_cast(Vector((bx, by, bz + 0.5)), Vector((0, 0, -1)), 1.2)
        assert hit[0] is not None, f"Deck {d} spawn ({gx},{gy},{gz}) has no floor below!"
        floor_z = hit[0].z
        assert abs(floor_z - (bz - 0.15)) < 0.08, f"Deck {d} floor mismatch: {floor_z} vs {bz - 0.15}"
        for hz in (0.35, 0.70, 1.10, 1.50):
            near = bvh.find_nearest(Vector((bx, by, floor_z + hz)), 0.30)
            assert near[0] is None, f"Deck {d} spawn collides at +{hz}m: dist={near[3]:.3f} pos={near[0]}"

    # 2. Turbolift spine continuous open + south doorways clear
    tl_cx = 0.5 * (tl_bl[0] + tl_bl[1])
    tl_cy = 0.5 * (tl_bl[2] + tl_bl[3])
    top_z = (deck_count - 1) * DECK_HEIGHT + 2.2
    up = bvh.ray_cast(Vector((tl_cx, tl_cy, 0.3)), Vector((0, 0, 1)), top_z)
    assert up[0] is None, f"Turbolift shaft blocked at z={up[0].z:.2f}"
    for d in range(1, deck_count + 1):
        z_chest = (d - 1) * DECK_HEIGHT + 1.2
        h = bvh.ray_cast(Vector((tl_cx, tl_cy - 0.5, z_chest)), Vector((0, -1, 0)), 1.6)
        assert h[0] is None, f"Deck {d} Turbolift south doorway blocked at {h[0]}"

    # 3. Main stairs Deck 1 bottom landing + flight ramp supported
    st_hit = bvh.ray_cast(Vector((ms_bl[0] + 0.5, 0.5 * (ms_bl[2] + ms_bl[3]), 0.5)), Vector((0, 0, -1)), 1.0)
    assert st_hit[0] is not None, "main_stairs bottom landing lacks floor!"
    ramp_hit = bvh.ray_cast(Vector((ms_bl[0] + stair_land_w + 0.8, ms_bl[2] + 0.6, 1.8)), Vector((0, 0, -1)), 1.6)
    assert ramp_hit[0] is not None and ramp_hit[0].z > 0.25, "main_stairs Deck 1 mid-flight ramp lacks support!"

    # 4. Windows exist on living / observation / bridge decks
    win_decks = set()
    for g, items in kit.G.items():
        if not g.startswith("Deck"):
            continue
        dn = int(g[4:])
        for mat, *_ in items:
            if mat == kit.GLASS:
                win_decks.add(dn)
    expected_wins = {d for d in range(max(1, deck_count - 4), deck_count + 1)} if deck_count <= 10 else {6, 7, 8, 9, 10, 11, 12, 14}
    assert expected_wins.issubset(win_decks), f"Missing windows: {sorted(win_decks)} vs {sorted(expected_wins)}"

    # 5. Full 3D Capsule Reachability (r=0.34m, stricter than Player r=0.28m) & Interior Doorway Aperture Audit
    R_AUDIT = 0.34
    STEP = 0.22
    doors_by_deck: dict[int, list[dict[str, Any]]] = collections.defaultdict(list)
    for dr in meta_sliding_doors:
        doors_by_deck[int(dr["deck"])].append(dr)

    def door_leaf_hits_bl(doors: list[dict[str, Any]], bx: float, by: float, r: float) -> bool:
        for dr in doors:
            dx, dy_bl, _ = dr["pos"][0], -dr["pos"][2], dr["pos"][1]
            rz = float(dr["rot_y"])
            w = float(dr["width"])
            th = 0.14
            ux, uy = math.cos(rz), math.sin(rz)
            nx, ny = -uy, ux
            lx = (bx - dx) * ux + (by - dy_bl) * uy
            ly = (bx - dx) * nx + (by - dy_bl) * ny
            leaf_hx = max(0.2, w * 0.5 - 0.02) * 0.5
            leaf_hy = th * 0.5
            slide = w * 0.48
            for s in (-1.0, 1.0):
                lcx = s * (w * 0.25 + slide)
                clx = max(lcx - leaf_hx, min(lx, lcx + leaf_hx))
                cly = max(-leaf_hy, min(ly, leaf_hy))
                if (lx - clx) ** 2 + (ly - cly) ** 2 < r * r:
                    return True
        return False

    total_rooms = 0
    for dk in decks:
        dn = int(dk["deck"])
        z0 = (dn - 1) * DECK_HEIGHT
        z_lo, z_hi = z0 + 0.18, z0 + 1.65
        d_tris = [tr for tr in all_col_tris if max(tr[0][2], tr[1][2], tr[2][2]) > z_lo and min(tr[0][2], tr[1][2], tr[2][2]) < z_hi]
        sh: dict[tuple[int, int], list[Any]] = collections.defaultdict(list)
        for tr in d_tris:
            xs_t = (tr[0][0], tr[1][0], tr[2][0])
            ys_t = (tr[0][1], tr[1][1], tr[2][1])
            for ix in range(int(math.floor(min(xs_t) - 0.8)), int(math.floor(max(xs_t) + 0.8)) + 1):
                for iy in range(int(math.floor(min(ys_t) - 0.8)), int(math.floor(max(ys_t) + 0.8)) + 1):
                    sh[(ix, iy)].append(tr)

        ox_m = float(dk["grid_origin_m"][0]) - 0.5 * BP_CELL_M
        oz_m = float(dk["grid_origin_m"][1]) - 0.5 * BP_CELL_M
        g2d = dk["grid"]
        h_g, w_g = len(g2d), len(g2d[0])
        lp = deck_polys_bl.get(dn)

        def is_free(bx: float, by: float, r: float = R_AUDIT) -> bool:
            if lp is not None and not point_in_convex_poly(bx, by, lp, margin=r * 0.5):
                return False
            gz = -by
            ix = int(math.floor((bx - ox_m) / BP_CELL_M))
            iz = int(math.floor((gz - oz_m) / BP_CELL_M))
            if not (0 <= iz < h_g and 0 <= ix < w_g) or g2d[iz][ix] < 0:
                return False
            for tr in sh.get((int(math.floor(bx)), int(math.floor(by))), ()):
                if _tri_hits_cyl_bl(tr, bx, by, z_lo, z_hi, r):
                    return False
            if door_leaf_hits_bl(doors_by_deck[dn], bx, by, r):
                return False
            return True

        sp = meta_spawns[str(dn)]
        start_i = (round(sp[0] / STEP), round(-sp[2] / STEP))
        assert is_free(start_i[0] * STEP, start_i[1] * STEP, R_AUDIT), f"Deck {dn} spawn fails R={R_AUDIT} clearance"
        q = collections.deque([start_i])
        vis = {start_i}
        reached_rids: collections.Counter[int] = collections.Counter()
        while q:
            cx_i, cy_i = q.popleft()
            bx, by = cx_i * STEP, cy_i * STEP
            ix = int(math.floor((bx - ox_m) / BP_CELL_M))
            iz = int(math.floor(((-by) - oz_m) / BP_CELL_M))
            if 0 <= iz < h_g and 0 <= ix < w_g:
                reached_rids[int(g2d[iz][ix])] += 1
            for dx_i, dy_i in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                ni = (cx_i + dx_i, cy_i + dy_i)
                if ni not in vis and is_free(ni[0] * STEP, ni[1] * STEP, R_AUDIT):
                    vis.add(ni)
                    q.append(ni)

        for rm in dk["rooms"]:
            if rm["fixture"] in ("turbolift", "main_stairs", "aux_stairs", "wet_riser", "core_void", "hangar_void"):
                continue
            total_rooms += 1
            cnt = reached_rids.get(int(rm["id"]), 0)
            assert cnt >= 15, f"Deck {dn} room {rm['name']} unreachable or too tight (reached={cnt} points at r={R_AUDIT}m)!"

        # Check every interior sliding door passes >= 0.36m capsule cleanly
        for dr in doors_by_deck[dn]:
            if "Airlock_Exit" in dr["label"]:
                continue
            dx, dy_bl = float(dr["pos"][0]), -float(dr["pos"][2])
            rz = float(dr["rot_y"])
            ux, uy = math.cos(rz), math.sin(rz)
            nx, ny = -uy, ux
            passed = False
            for ti in range(-4, 5):
                t = ti * 0.08
                ok_s = True
                for si in range(-5, 6):
                    s = si * 0.11
                    px, py = dx + ux * t + nx * s, dy_bl + uy * t + ny * s
                    for tr in sh.get((int(math.floor(px)), int(math.floor(py))), ()):
                        if _tri_hits_cyl_bl(tr, px, py, z_lo, z_hi, 0.36):
                            ok_s = False
                            break
                    if not ok_s:
                        break
                if ok_s:
                    passed = True
                    break
            assert passed, f"Door {dr['label']} ({dr['room']}) blocks R=0.36m capsule!"

    print(f"Python geometry/collision checks PASSED (all {deck_count} spawns clear, shaft open, windows={sorted(win_decks)}, 100% of {total_rooms} rooms reachable at R={R_AUDIT}m, all doors pass R=0.36m!)")


def render_preview_stills(plan: dict[str, Any] | None = None) -> None:
    """Render EEVEE preview stills using game-accurate v2 preview shaders."""
    import preview_ship_interior_blender as pv  # type: ignore
    import bpy  # type: ignore

    pv.add_space()
    mm = pv.v2_materials(kit.TEX)
    mm[kit.PART_GLASS] = pv.game_mat("2PartGlass", (0.24, 0.64, 0.82), em=(0.24, 0.64, 0.82), em_e=0.18, alpha=0.28)
    miss = pv.apply(mm, "SHIP_PROC_V2")
    if miss:
        print("Preview material note:", miss)

    cam = pv.setup_scene()
    outdir = os.path.join(PROJECT, "docs/screens")
    os.makedirs(outdir, exist_ok=True)
    n_decks = len(plan["decks"]) if plan else 8
    d_bridge = max(1, n_decks)
    d_lounge = min(6, n_decks) if n_decks <= 10 else 10
    d_suite = min(5, n_decks) if n_decks <= 10 else 13
    d_stairs = min(7, n_decks) if n_decks <= 10 else 11
    d_hangar_top = min(4, n_decks) if n_decks <= 10 else 6
    d_hangar_bot = max(1, d_hangar_top - 1)
    views = [
        ("interior_14deck_v2_bridge.png", (-3.2, 0.15, (d_bridge - 1) * DECK_HEIGHT + 1.65), (-0.8, 3.8, (d_bridge - 1) * DECK_HEIGHT + 1.05)),
        ("interior_14deck_v2_warp_core.png", (-1.25, 1.5, DECK_HEIGHT + 1.5), (-1.25, 5.2, 2.5)),
        ("interior_14deck_v2_shuttle_bay.png", (-8.0, -0.4, (d_hangar_top - 1) * DECK_HEIGHT + 1.65), (-13.5, 1.5, (d_hangar_bot - 1) * DECK_HEIGHT + 1.1)),
        ("interior_14deck_v2_lounge.png", (-4.5, 4.6, (d_lounge - 1) * DECK_HEIGHT + 1.65), (1.5, 6.8, (d_lounge - 1) * DECK_HEIGHT + 1.05)),
        ("interior_14deck_v2_quarters_head.png", (7.5, 0.2, (d_suite - 1) * DECK_HEIGHT + 1.65), (12.5, 3.8, (d_suite - 1) * DECK_HEIGHT + 1.1)),
        ("interior_14deck_v2_stairs_lift.png", (-1.5, -0.6, (d_stairs - 1) * DECK_HEIGHT + 1.65), (2.2, 2.2, (d_stairs - 1) * DECK_HEIGHT + 1.4)),
    ]
    for fname, eye, tgt in views:
        cam.location = eye
        cam.rotation_euler = (Vector(tgt) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
        fpath = os.path.join(outdir, fname)
        bpy.context.scene.render.filepath = fpath
        bpy.ops.render.render(write_still=True)
        print("Rendered preview:", fpath)


def main() -> None:
    args = parse_args()
    with open(args.deckplan, "r", encoding="utf-8") as f:
        plan = json.load(f)
    fast = bool(args.fast and not args.bake)
    build_interior(plan, args.out_glb, args.out_meta, fast=fast)
    if args.render_previews:
        render_preview_stills(plan)


if __name__ == "__main__":
    main()
