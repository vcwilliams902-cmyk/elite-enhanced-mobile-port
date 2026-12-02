#!/usr/bin/env python3
"""
Angle-snapped wall vectoriser for deckplans.

The layout itself stays on the 0.5 m cell grid (that is what keeps navigation and
connectivity checks simple). This pass turns the grid's staircase boundaries into
kit-ready walls:

  1. Trace every boundary between two regions (room / corridor / solid) into a chain
     that runs between junctions, so two rooms always share the exact same wall.
  2. Simplify each chain (Ramer-Douglas-Peucker), which turns stair-steps into lines.
  3. Snap every segment to a multiple of ANGLE_STEP_DEG (22.5 deg) from the ship's
     X axis. Junction points stay fixed; a segment that is too far off a legal angle
     is split into two legs on the two neighbouring legal angles, so the chain still
     lands exactly on its end point.
  4. Rebuild each region's outline loops from its chains and re-seat doors onto the
     snapped wall between the two rooms they join.

Every wall therefore points in one of 16 directions, which maps onto a building kit
with straight, 22.5, 45, 67.5 and 90 degree pieces.
"""

from __future__ import annotations

import math
from collections import defaultdict
from typing import Any

import numpy as np

ANGLE_STEP_DEG = 22.5
SNAP_TOL_DEG = 7.0       # segments this close to a legal angle are rotated onto it
RDP_EPS_M = 0.55         # staircase tolerance (cell is 0.5 m); also chamfers solid-side corners
MIN_LEG_M = 0.12         # legs shorter than this are folded into their neighbour
SOLID = -1               # outside, hull band and systems band all count as solid


# ---------------------------------------------------------------------------
# 1. Boundary tracing
# ---------------------------------------------------------------------------

def _labels(grid: np.ndarray) -> np.ndarray:
    lab = grid.copy()
    lab[lab < 0] = SOLID
    return lab


def _trace_chains(lab: np.ndarray) -> list[dict[str, Any]]:
    """Return chains of lattice vertices; each chain separates `left` from `right` region."""
    H, W = lab.shape
    # Directed boundary edges with the region `a` on the left when walking v0 -> v1.
    # Lattice vertex (iz, ix) is the top-left corner of cell (iz, ix).
    edges: dict[tuple[int, int, int, int], dict[tuple[int, int], list[tuple[int, int]]]] = defaultdict(lambda: defaultdict(list))

    def lab_at(z: int, x: int) -> int:
        if 0 <= z < H and 0 <= x < W:
            return int(lab[z, x])
        return SOLID

    for z in range(-1, H):
        for x in range(-1, W):
            a = lab_at(z, x)
            # vertical edge between (z,x) and (z,x+1): lattice x+1, from row z to z+1
            b = lab_at(z, x + 1)
            if a != b and z >= 0:
                # walking +z (down the sheet) with cell (z,x) on the right-hand... pick convention:
                # direction (z, x+1) -> (z+1, x+1): left side is +x side = b
                lo, hi = (a, b) if a < b else (b, a)
                v0, v1 = (z, x + 1), (z + 1, x + 1)
                if lo == b:
                    edges[(lo, hi, 0, 0)][v0].append(v1)
                else:
                    edges[(lo, hi, 0, 0)][v1].append(v0)
            c = lab_at(z + 1, x)
            if a != c and x >= 0:
                # horizontal edge between (z,x) and (z+1,x): lattice row z+1, from col x to x+1
                # direction (z+1, x) -> (z+1, x+1) walking +x: left side (in screen coords, -z up) is -z = a
                lo, hi = (a, c) if a < c else (c, a)
                v0, v1 = (z + 1, x), (z + 1, x + 1)
                if lo == a:
                    edges[(lo, hi, 0, 0)][v0].append(v1)
                else:
                    edges[(lo, hi, 0, 0)][v1].append(v0)

    # Junction vertices: 3+ regions around a lattice vertex, or a diagonal checkerboard
    def is_junction(vz: int, vx: int) -> bool:
        quad = [lab_at(vz - 1, vx - 1), lab_at(vz - 1, vx), lab_at(vz, vx - 1), lab_at(vz, vx)]
        if len(set(quad)) >= 3:
            return True
        return quad[0] == quad[3] and quad[1] == quad[2] and quad[0] != quad[1]

    chains: list[dict[str, Any]] = []
    for (lo, hi, _, _), nxt in edges.items():
        indeg: dict[tuple[int, int], int] = defaultdict(int)
        for v0, outs in nxt.items():
            for v1 in outs:
                indeg[v1] += 1

        def walk(s: tuple[int, int]) -> list[tuple[int, int]]:
            pts = [s]
            cur = s
            while nxt.get(cur):
                cur = nxt[cur].pop()
                pts.append(cur)
                if cur == s or is_junction(*cur) or indeg[cur] != 1:
                    break
            return pts

        # Open chains start at junctions or where the boundary begins
        starts = [v for v in list(nxt.keys()) if is_junction(*v) or indeg[v] != 1]
        for s0 in starts:
            while nxt.get(s0):
                pts = walk(s0)
                if len(pts) >= 2:
                    chains.append({"left": lo, "right": hi, "pts": pts, "closed": pts[-1] == pts[0]})
        # Whatever is left is a closed loop with no junction (an island)
        for s0 in list(nxt.keys()):
            while nxt.get(s0):
                pts = walk(s0)
                if len(pts) >= 3:
                    chains.append({"left": lo, "right": hi, "pts": pts, "closed": pts[-1] == pts[0]})
    return chains


# ---------------------------------------------------------------------------
# 2-3. Simplify and snap
# ---------------------------------------------------------------------------

def _rdp(pts: list[tuple[float, float]], eps: float) -> list[tuple[float, float]]:
    if len(pts) < 3:
        return list(pts)
    a, b = np.array(pts[0]), np.array(pts[-1])
    ab = b - a
    L = float(np.hypot(*ab))
    best_d, best_i = -1.0, -1
    for i in range(1, len(pts) - 1):
        p = np.array(pts[i])
        if L < 1e-9:
            d = float(np.hypot(*(p - a)))
        else:
            d = abs(ab[0] * (p - a)[1] - ab[1] * (p - a)[0]) / L
        if d > best_d:
            best_d, best_i = d, i
    if best_d <= eps:
        return [pts[0], pts[-1]]
    left = _rdp(pts[:best_i + 1], eps)
    right = _rdp(pts[best_i:], eps)
    return left[:-1] + right


def _snap_polyline(pts: list[tuple[float, float]]) -> list[tuple[float, float]]:
    """Snap segment directions to ANGLE_STEP multiples, keeping both end points exact."""
    step = math.radians(ANGLE_STEP_DEG)
    tol = math.radians(SNAP_TOL_DEG)
    out = [pts[0]]
    cx, cz = pts[0]
    n = len(pts)
    for i in range(1, n):
        tx, tz = pts[i]
        vx, vz = tx - cx, tz - cz
        L = math.hypot(vx, vz)
        if L < 1e-9:
            continue
        ang = math.atan2(vz, vx)
        k = round(ang / step)
        err = ang - k * step
        last = (i == n - 1)
        if abs(err) < 1e-6:
            cx, cz = tx, tz
            out.append((cx, cz))
        elif not last and abs(err) <= tol:
            # Rotate onto the legal angle; the next segment absorbs the small offset
            l2 = L * math.cos(err)
            cx, cz = cx + l2 * math.cos(k * step), cz + l2 * math.sin(k * step)
            out.append((cx, cz))
        else:
            # Two legs on the bracketing legal directions: a*d1 + b*d2 = v
            k1 = math.floor(ang / step)
            d1 = (math.cos(k1 * step), math.sin(k1 * step))
            d2 = (math.cos((k1 + 1) * step), math.sin((k1 + 1) * step))
            det = d1[0] * d2[1] - d1[1] * d2[0]
            a = (vx * d2[1] - vz * d2[0]) / det
            b = (d1[0] * vz - d1[1] * vx) / det
            # Put the longer leg first so the wall reads as a line with a short return
            legs = [(a, d1), (b, d2)] if a >= b else [(b, d2), (a, d1)]
            for ln, d in legs:
                if ln > 1e-9:
                    cx, cz = cx + ln * d[0], cz + ln * d[1]
                    out.append((cx, cz))
            cx, cz = tx, tz
            out[-1] = (cx, cz)
    return _clean(out)


def _clean(pts: list[tuple[float, float]]) -> list[tuple[float, float]]:
    """Merge collinear legs and fold tiny legs into neighbours (end points kept)."""
    if len(pts) <= 2:
        return pts
    changed = True
    while changed and len(pts) > 2:
        changed = False
        out = [pts[0]]
        for i in range(1, len(pts) - 1):
            p0, p1, p2 = out[-1], pts[i], pts[i + 1]
            d1 = (p1[0] - p0[0], p1[1] - p0[1])
            d2 = (p2[0] - p1[0], p2[1] - p1[1])
            cross = d1[0] * d2[1] - d1[1] * d2[0]
            dot = d1[0] * d2[0] + d1[1] * d2[1]
            if abs(cross) < 1e-6 and dot > 0:
                changed = True
                continue
            out.append(p1)
        out.append(pts[-1])
        pts = out
    return pts


def _seg_angles_ok(pts: list[tuple[float, float]]) -> bool:
    step = math.radians(ANGLE_STEP_DEG)
    for (x0, z0), (x1, z1) in zip(pts, pts[1:]):
        if math.hypot(x1 - x0, z1 - z0) < 1e-6:
            continue
        a = math.atan2(z1 - z0, x1 - x0) / step
        if abs(a - round(a)) > 1e-4:
            return False
    return True


# ---------------------------------------------------------------------------
# 4. Public entry
# ---------------------------------------------------------------------------

def vectorize_deck(dp: Any, xs: np.ndarray, zs: np.ndarray, cell: float) -> None:
    """Attach dp.walls, dp.region_loops, dp.door_dirs and re-seat dp.doors (in place)."""
    lab = _labels(dp.grid)
    ox = float(xs[0]) - cell * 0.5
    oz = float(zs[0]) - cell * 0.5

    def to_m(v: tuple[int, int]) -> tuple[float, float]:
        return (round(ox + v[1] * cell, 4), round(oz + v[0] * cell, 4))

    walls: list[dict[str, Any]] = []
    for ch in _trace_chains(lab):
        pm = [to_m(v) for v in ch["pts"]]
        if ch["closed"]:
            # Split a junction-free loop at its two most distant points so ends stay fixed
            arr = np.array(pm[:-1])
            i0 = 0
            d = np.hypot(arr[:, 0] - arr[i0, 0], arr[:, 1] - arr[i0, 1])
            i1 = int(np.argmax(d))
            halves = [pm[:i1 + 1], pm[i1:]]
        else:
            halves = [pm]
        for h in halves:
            simp = _rdp(h, RDP_EPS_M)
            snapped = _snap_polyline(simp)
            walls.append({"left": ch["left"], "right": ch["right"], "pts": snapped})

    # Region loops: join a region's chains end-to-start (reverse those where it is on the right)
    loops: dict[int, list[list[tuple[float, float]]]] = {}
    by_region: dict[int, list[list[tuple[float, float]]]] = defaultdict(list)
    for w in walls:
        by_region[w["left"]].append(list(w["pts"]))
        by_region[w["right"]].append(list(reversed(w["pts"])))
    for reg, segs in by_region.items():
        if reg == SOLID:
            continue
        start_map: dict[tuple[float, float], list[int]] = defaultdict(list)
        for i, sg in enumerate(segs):
            start_map[sg[0]].append(i)
        used = [False] * len(segs)
        reg_loops = []
        for i in range(len(segs)):
            if used[i]:
                continue
            used[i] = True
            loop = list(segs[i])
            guard = 0
            while loop[-1] != loop[0] and guard < len(segs) + 2:
                guard += 1
                nxt = [j for j in start_map.get(loop[-1], []) if not used[j]]
                if not nxt:
                    break
                j = nxt[0]
                used[j] = True
                loop.extend(segs[j][1:])
            reg_loops.append(loop)
        loops[reg] = reg_loops

    # Re-seat doors onto the snapped wall shared by the two regions they connect
    new_doors = []
    door_dirs = []
    for dx, dz, orient, a, b in dp.doors:
        lo, hi = (a, b) if a < b else (b, a)
        best = None
        for w in walls:
            if (w["left"], w["right"]) != (lo, hi):
                continue
            for (x0, z0), (x1, z1) in zip(w["pts"], w["pts"][1:]):
                sx, sz = x1 - x0, z1 - z0
                L2 = sx * sx + sz * sz
                if L2 < 1e-9:
                    continue
                # Keep the door away from leg ends so it sits on a straight run
                L = math.sqrt(L2)
                t = ((dx - x0) * sx + (dz - z0) * sz) / L2
                margin = min(0.5, 0.45 * L) / L
                t = min(1.0 - margin, max(margin, t))
                px, pz = x0 + t * sx, z0 + t * sz
                score = math.hypot(px - dx, pz - dz) - 0.25 * L  # prefer long, near legs
                if best is None or score < best[0]:
                    best = (score, px, pz, math.atan2(sz, sx))
        if best is None:
            new_doors.append((dx, dz, orient, a, b))
            door_dirs.append(0.0 if orient == "H" else math.pi / 2)
            continue
        _, px, pz, ang = best
        o = "H" if abs(math.cos(ang)) >= abs(math.sin(ang)) else "V"
        new_doors.append((px, pz, o, a, b))
        door_dirs.append(ang)

    dp.walls = walls
    dp.region_loops = loops
    dp.doors = new_doors
    dp.door_dirs = door_dirs


def check_angles(decks: list[Any]) -> list[str]:
    bad = []
    for dp in decks:
        n_off = sum(1 for w in getattr(dp, "walls", []) if not _seg_angles_ok(w["pts"]))
        if n_off:
            bad.append(f"D{dp.deck_num}: {n_off} walls off the {ANGLE_STEP_DEG} deg grid")
    return bad


def angle_histogram(decks: list[Any]) -> dict[float, float]:
    """Total wall length (m) per direction, folded to 0..180 deg."""
    hist: dict[float, float] = defaultdict(float)
    for dp in decks:
        for w in getattr(dp, "walls", []):
            for (x0, z0), (x1, z1) in zip(w["pts"], w["pts"][1:]):
                L = math.hypot(x1 - x0, z1 - z0)
                if L < 1e-6:
                    continue
                a = math.degrees(math.atan2(z1 - z0, x1 - x0)) % 180.0
                hist[round(round(a / ANGLE_STEP_DEG) * ANGLE_STEP_DEG % 180.0, 1)] += L
    return dict(sorted(hist.items()))
