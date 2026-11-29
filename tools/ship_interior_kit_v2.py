#!/usr/bin/env python3
"""
Reusable pre-block-kit Blender v2 architectural & furniture library for
procedural ship interiors (and future Valheim-style 16-direction modular building).

Coordinate conventions:
  - Blender / builder space: +X starboard, +Y fore (toward canopy / nose), +Z up.
  - Godot export (`export_yup=True`): Blender (bx, by, bz) -> Godot (bx, bz, -by).

Standardized Modular Metrics (`KIT_METRICS`):
  - Deck floor-to-floor: 3.5 m (`SLAB_H = 0.18`, clear height `WALL_H = 3.32`). Was 3.75 / 3.57 before the
    2026-11-29 Trek switch; profiles near the ceiling are written as offsets (`HDZ`) from the old 3.57 so they follow.
  - Primary bay module width: 2.00 m (`HALF_W = 1.00 m`)
  - Valheim-style rotational increment: 16 directions (`22.5 deg`)

Material channels:
  - `SI_Paint`, `SI_Gloss`, `SI_Detail`, `SI_Screen`: atlas-mapped materials w/ baked cobalt AO
  - `TNG_Slate_Pad`, `TNG_Wood_Walnut`, `TNG_Deck_Grate`, `TNG_Carpet_Teal`,
    `TNG_Carpet_Crimson`, `TNG_Carpet_Tan`: metre-tiled game materials
  - `TNG_Warp_Core_Glow`: pulsing warp core column
  - `TNG_Glass`: exterior viewport glass (turned into live space portals by ShipWindows)
  - `TNG_Partition_Glass`: interior glass (showers, dividers, lab tanks - NEVER portalized)
"""

from __future__ import annotations

import json
import math
import os
import random
from typing import Any

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
TEX = os.path.join(PROJECT, "backups/ship_interior_work/tex")
CELLS = json.load(open(os.path.join(TEX, "cells.json"), "r", encoding="utf-8"))
PAL = CELLS["palette"]

PI = math.pi
DECK_HEIGHT = 3.5
SLAB_H = 0.18
WALL_H = DECK_HEIGHT - SLAB_H  # 3.32 m clear floor-to-ceiling
HDZ = WALL_H - 3.57  # shift for ceiling-hugging profiles authored against the old 3.57 m clear height
SPLIT = 0.75

# Standardized Valheim-style modular kit metrics & catalog (sockets in Blender local metres)
KIT_METRICS = {
    "deck_height_m": DECK_HEIGHT,
    "slab_h_m": SLAB_H,
    "wall_h_m": WALL_H,
    "module_w_m": 2.0,
    "half_w_m": 1.0,
    "snap_directions": 16,
    "snap_step_deg": 22.5,
    "rib_overlap_m": 0.14,
}

KIT_PIECES: dict[str, dict[str, Any]] = {
    "wall_pad_2m": {"size": [2.0, 0.28, WALL_H], "sockets": {"left": [-1.0, 0, 0], "right": [1.0, 0, 0], "top": [0, 0, DECK_HEIGHT]}},
    "wall_screen_2m": {"size": [2.0, 0.30, WALL_H], "sockets": {"left": [-1.0, 0, 0], "right": [1.0, 0, 0], "top": [0, 0, DECK_HEIGHT]}},
    "wall_panel_2m": {"size": [2.0, 0.24, WALL_H], "sockets": {"left": [-1.0, 0, 0], "right": [1.0, 0, 0], "top": [0, 0, DECK_HEIGHT]}},
    "wall_locker_2m": {"size": [2.0, 0.30, WALL_H], "sockets": {"left": [-1.0, 0, 0], "right": [1.0, 0, 0], "top": [0, 0, DECK_HEIGHT]}},
    "wall_pipes_2m": {"size": [2.0, 0.32, WALL_H], "sockets": {"left": [-1.0, 0, 0], "right": [1.0, 0, 0], "top": [0, 0, DECK_HEIGHT]}},
    "wall_window_2m": {"size": [2.0, 0.32, WALL_H], "sockets": {"left": [-1.0, 0, 0], "right": [1.0, 0, 0], "top": [0, 0, DECK_HEIGHT]}},
    "wall_door_tng_2m": {"size": [2.0, 0.32, WALL_H], "door_clear": [1.6, 2.48], "sockets": {"left": [-1.0, 0, 0], "right": [1.0, 0, 0], "center": [0, 0, 0]}},
    "wall_airlock_3m": {"size": [3.3, 0.56, WALL_H], "door_clear": [2.2, 2.65], "sockets": {"left": [-1.65, 0, 0], "right": [1.65, 0, 0], "center": [0, 0, 0]}},
    "rib_std": {"size": [0.22, 0.96, WALL_H], "sockets": {"center": [0, 0, 0], "top": [0, 0, WALL_H]}},
    "rib_corner_16dir": {"size": [0.34, 0.96, WALL_H], "sockets": {"center": [0, 0, 0]}},
    "stair_uturn_350": {"size": [3.5, 2.0, DECK_HEIGHT], "sockets": {"bottom": [0, 0, 0], "top": [0, 0, DECK_HEIGHT]}},
    "railing_2m": {"size": [2.0, 0.14, 1.02], "sockets": {"left": [-1.0, 0, 0], "right": [1.0, 0, 0]}},
    "head_unit": {"size": [1.8, 1.4, 2.6], "sockets": {"center": [0, 0, 0]}},
    "shower_unit": {"size": [1.3, 1.3, 2.5], "sockets": {"center": [0, 0, 0]}},
    "lab_bench": {"size": [2.2, 0.85, 2.2], "sockets": {"center": [0, 0, 0]}},
    "bunk_unit": {"size": [1.55, 2.6, 2.9], "sockets": {"center": [0, 0, 0]}},
    "captain_desk": {"size": [1.8, 0.96, 1.2], "sockets": {"center": [0, 0, 0]}},
    "biobed": {"size": [1.9, 2.4, 2.5], "sockets": {"center": [0, 0, 0]}},
    "bar_unit": {"size": [3.85, 1.1, 1.2], "sockets": {"center": [0, 0, 0]}},
    "galley_wall": {"size": [3.75, 0.8, 2.8], "sockets": {"center": [0, 0, 0]}},
}

# Material aliases matching Godot runtime material map
P = "SI_Paint"
GLOSS = "SI_Gloss"
DET = "SI_Detail"
SCR = "SI_Screen"
PADM = "TNG_Slate_Pad"
WOOD = "TNG_Wood_Walnut"
GRATE = "TNG_Deck_Grate"
CARPET_TEAL = "TNG_Carpet_Teal"
CARPET_CRIMSON = "TNG_Carpet_Crimson"
CARPET_TAN = "TNG_Carpet_Tan"
WARP_GLOW = "TNG_Warp_Core_Glow"
GLASS = "TNG_Glass"
PART_GLASS = "TNG_Partition_Glass"

DECK_PAINT_TIERS = {
    "eng": {"wall": "d1_wall", "wall2": "d1_wall2", "rib": "d1_rib"},
    "living": {"wall": "d3_wall", "wall2": "d3_wall2", "rib": "d3_rib"},
    "med": {"wall": "d3_wall", "wall2": "d4_wall2", "rib": "d3_rib"},
    "cmd": {"wall": "d5_wall", "wall2": "d5_wall2", "rib": "d5_rib"},
}

def tier_for_deck(d: int, deck_count: int = 14) -> str:
    if deck_count <= 10:
        if d <= 4:
            return "eng"
        if d == deck_count - 1:
            return "med"
        if d < deck_count:
            return "living"
        return "cmd"
    if d <= 6:
        return "eng"
    if d == 11:
        return "med"
    if d <= 10:
        return "living"
    return "cmd"

# Lazy mathutils / bpy imports so unit tests outside Blender can still import KIT_METRICS / KIT_PIECES
try:
    import bpy  # type: ignore
    from mathutils import Matrix, Vector  # type: ignore
    from mathutils.bvhtree import BVHTree  # type: ignore
    from mathutils.geometry import tessellate_polygon  # type: ignore
    HAS_BPY = True
except ImportError:
    bpy = None
    Matrix = None
    Vector = None
    BVHTree = None
    tessellate_polygon = None
    HAS_BPY = False

# Mesh & collision stores
G: dict[str, list[Any]] = {}
COL: dict[str, list[Any]] = {}
cur = {"g": "Deck1", "tier": "eng"}
STACK: list[Any] = []


def reset_stores() -> None:
    G.clear()
    COL.clear()
    cur["g"] = "Deck1"
    cur["tier"] = "eng"
    STACK.clear()
    if HAS_BPY:
        STACK.append(Matrix.Identity(4))


if HAS_BPY:
    reset_stores()


class at:
    """with at(x, y, z, rz=0, rx=0, ry=0): push local transform onto STACK."""
    def __init__(self, x: float = 0, y: float = 0, z: float = 0, rz: float = 0.0, rx: float = 0.0, ry: float = 0.0):
        self.m = (
            Matrix.Translation((x, y, z))
            @ Matrix.Rotation(rz, 4, "Z")
            @ Matrix.Rotation(ry, 4, "Y")
            @ Matrix.Rotation(rx, 4, "X")
        )

    def __enter__(self) -> "at":
        STACK.append(STACK[-1] @ self.m)
        return self

    def __exit__(self, *a: Any) -> None:
        STACK.pop()


def group(name: str, tier: str | None = None) -> None:
    cur["g"] = name
    if tier is not None:
        cur["tier"] = tier


def puv(col: str) -> tuple[float, float]:
    col = DECK_PAINT_TIERS.get(cur["tier"], {}).get(col, col)
    if col not in PAL:
        col = "wall"
    x, y, w, h = PAL[col]
    return ((x + w / 2) / 256.0, 1.0 - (y + h / 2) / 256.0)


def face_n(vs: list[Any], f: tuple[int, ...]) -> Any:
    n = Vector((0, 0, 0))
    a = vs[f[0]]
    for i in range(1, len(f) - 1):
        n += (vs[f[i]] - a).cross(vs[f[i + 1]] - a)
    return n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))


def outward(verts: list[Any], faces: list[tuple[int, ...]]) -> list[tuple[int, ...]]:
    c = sum((Vector(v) for v in verts), Vector((0, 0, 0))) / max(1, len(verts))
    V = [Vector(v) for v in verts]
    out = []
    for f in faces:
        fc = sum((V[i] for i in f), Vector((0, 0, 0))) / len(f)
        out.append(f if face_n(V, f).dot(fc - c) >= 0 else tuple(reversed(f)))
    return out


def emit(mat: str, verts: list[Any], faces: list[tuple[int, ...]], uvs: list[Any] | None = None,
         col: str | None = None, smooth: bool = False, shade: bool = True) -> None:
    if not faces:
        return
    M = STACK[-1]
    vs = [M @ Vector(v) for v in verts]
    if uvs is None:
        if col is not None and mat in (P, GLOSS):
            c = puv(col)
            uvs = [[c] * len(f) for f in faces]
        else:
            uvs = []
            for f in faces:
                n = face_n(vs, f)
                ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
                if az >= ax and az >= ay:
                    uvs.append([(vs[i].x * 0.5, vs[i].y * 0.5) for i in f])
                elif ax >= ay:
                    uvs.append([(vs[i].y * 0.5, vs[i].z * 0.5) for i in f])
                else:
                    uvs.append([(vs[i].x * 0.5, vs[i].z * 0.5) for i in f])
    G.setdefault(cur["g"], []).append((mat, vs, faces, uvs, smooth, shade))


# ---------------------------------------------------------------- primitives
def box(c: tuple[float, float, float], s: tuple[float, float, float], col: str | None = "wall",
        ch: float = 0.015, mat: str = P, rz: float = 0.0, rx: float = 0.0, ry: float = 0.0, skip: str = "") -> None:
    hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
    if hx < 1e-4 or hy < 1e-4 or hz < 1e-4:
        return
    ch = min(ch, hx * 0.8, hy * 0.8, hz * 0.8)
    if ch < 0.0135:
        ch = 0.0
    with at(*c, rz=rz, rx=rx, ry=ry):
        if ch <= 0.0:
            v = [(x, y, z) for x in (-hx, hx) for y in (-hy, hy) for z in (-hz, hz)]
            f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        else:
            v, idx = [], {}
            for sx in (-1, 1):
                for sy in (-1, 1):
                    for sz in (-1, 1):
                        for ax in range(3):
                            k = [ch, ch, ch]
                            k[ax] = 0.0
                            idx[sx, sy, sz, ax] = len(v)
                            v.append((sx * (hx - k[0]), sy * (hy - k[1]), sz * (hz - k[2])))
            f = []
            S = (-1, 1)
            Q = ((-1, -1), (1, -1), (1, 1), (-1, 1))
            for s_ in S:
                f.append(tuple(idx[s_, a, b, 0] for a, b in Q))
                f.append(tuple(idx[a, s_, b, 1] for a, b in Q))
                f.append(tuple(idx[a, b, s_, 2] for a, b in Q))
            for a in S:
                for b in S:
                    f.append((idx[-1, a, b, 1], idx[1, a, b, 1], idx[1, a, b, 2], idx[-1, a, b, 2]))
                    f.append((idx[a, -1, b, 0], idx[a, 1, b, 0], idx[a, 1, b, 2], idx[a, -1, b, 2]))
                    f.append((idx[a, b, -1, 0], idx[a, b, 1, 0], idx[a, b, 1, 1], idx[a, b, -1, 1]))
                    for c_ in S:
                        f.append((idx[a, b, c_, 0], idx[a, b, c_, 1], idx[a, b, c_, 2]))
        f = outward(v, f)
        if skip:
            V = [Vector(q) for q in v]
            keep = []
            for q in f:
                n = face_n(V, q)
                if ("b" in skip and n.z < -0.6) or ("t" in skip and n.z > 0.6) or ("k" in skip and n.y < -0.6):
                    continue
                keep.append(q)
            f = keep
        emit(mat, v, f, col=col if mat in (P, GLOSS) else None)


def extrude(profile: list[tuple[float, float]], x0: float, x1: float, col: str | None = "wall",
            mat: str = P, caps: bool = True, smooth: bool = False) -> None:
    if abs(x1 - x0) < 1e-4 or len(profile) < 3:
        return
    if x0 > x1:
        x0, x1 = x1, x0
    n = len(profile)
    area = sum(profile[i][0] * profile[(i + 1) % n][1] - profile[(i + 1) % n][0] * profile[i][1] for i in range(n))
    if area < 0:
        profile = profile[::-1]
    v = [(x0, y, z) for y, z in profile] + [(x1, y, z) for y, z in profile]
    f = [(i, i + n, (i + 1) % n + n, (i + 1) % n)[::-1] for i in range(n)]
    if caps:
        tri = tessellate_polygon([[Vector((y, z, 0)) for y, z in profile]])
        for a, b, c in tri:
            ar = (profile[b][0] - profile[a][0]) * (profile[c][1] - profile[a][1]) - (profile[c][0] - profile[a][0]) * (profile[b][1] - profile[a][1])
            if ar < 0:
                a, b, c = a, c, b
            f.append((a + n, b + n, c + n))
            f.append((c, b, a))
    emit(mat, v, f, col=col if mat in (P, GLOSS) else None, smooth=smooth)


def lathe(profile: list[tuple[float, float]], segs: int, col: str | None = "steel", mat: str = P,
          smooth: bool = True, sweep: float = 2 * PI, start: float = 0.0, sx: float = 1.0, sy: float = 1.0) -> None:
    runs, run = [], [profile[0]]
    for p in profile[1:]:
        if p == run[-1]:
            runs.append(run)
            run = [p]
        else:
            run.append(p)
    runs.append(run)
    full = abs(sweep - 2 * PI) < 1e-6
    for run in runs:
        if len(run) < 2:
            continue
        v, f = [], []
        cnt = segs if full else segs + 1
        for r, z in run:
            for k in range(cnt):
                a = start + sweep * k / segs
                v.append((r * math.cos(a) * sx, r * math.sin(a) * sy, z))
        for i in range(len(run) - 1):
            for k in range(segs):
                k2 = (k + 1) % cnt
                f.append((i * cnt + k, i * cnt + k2, (i + 1) * cnt + k2, (i + 1) * cnt + k))
        f = [q for q in f if len({tuple(round(c, 5) for c in v[i]) for i in q}) >= 3]
        emit(mat, v, f, col=col if mat in (P, GLOSS) else None, smooth=smooth)


def lathe_at(c: tuple[float, float, float], prof: list[tuple[float, float]], segs: int,
             col: str | None, mat: str = P) -> None:
    with at(*c):
        lathe(prof, segs, col, mat)


def cyl(c: tuple[float, float, float], r: float, h: float, col: str | None = "steel", segs: int = 10,
        mat: str = P, axis: str = "z", cap: bool = True, bev: float = 0.0, smooth: bool = True, r2: float | None = None) -> None:
    r2 = r if r2 is None else r2
    p = []
    b = min(bev, r * 0.6, h * 0.4)
    if cap:
        p += [(0, -h / 2), (r - b, -h / 2)]
    if b:
        p += [(r - b, -h / 2), (r, -h / 2 + b), (r, -h / 2 + b), (r2, h / 2 - b), (r2, h / 2 - b), (r2 - b, h / 2)]
    else:
        p += ([(r, -h / 2)] if cap else []) + [(r, -h / 2), (r2, h / 2)]
    if cap:
        p += [(r2 - b, h / 2), (r2 - b, h / 2), (0, h / 2)]
    rx, ry = {"z": (0.0, 0.0), "y": (-PI / 2, 0.0), "x": (0.0, PI / 2)}[axis]
    with at(*c, rx=rx, ry=ry):
        lathe(p, segs, col, mat, smooth)


def tube(pts: list[tuple[float, float, float]], r: float, col: str = "steel", segs: int = 6,
         mat: str = P, smooth: bool = True, cap: bool = True) -> None:
    pvec = [Vector(p) for p in pts]
    n = len(pvec)
    v, f = [], []
    up = None
    for i, p in enumerate(pvec):
        d0 = (p - pvec[i - 1]).normalized() if i else (pvec[1] - p).normalized()
        d1 = (pvec[i + 1] - p).normalized() if i < n - 1 else d0
        t = (d0 + d1).normalized()
        if t.length < 1e-6:
            t = Vector((0, 0, 1))
        if up is None:
            ref = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
            up = (ref - t * ref.dot(t)).normalized()
        else:
            up = (up - t * up.dot(t)).normalized()
        sd = t.cross(up)
        k = 1.0 / max(0.35, t.dot(d0))
        bend = d1 - d0
        for s in range(segs):
            a = 2 * PI * s / segs
            o = up * math.cos(a) + sd * math.sin(a)
            if bend.length > 1e-4:
                bn = bend - t * bend.dot(t)
                bn = bn.normalized() if bn.length > 1e-6 else bn
                o = o + bn * (o.dot(bn) * (k - 1))
            v.append(tuple(p + o * r))
    for i in range(n - 1):
        for s in range(segs):
            s2 = (s + 1) % segs
            f.append((i * segs + s, i * segs + s2, (i + 1) * segs + s2, (i + 1) * segs + s))
    if cap:
        f.append(tuple(range(segs))[::-1])
        f.append(tuple((n - 1) * segs + s for s in range(segs)))
    emit(mat, v, f, col=col if mat in (P, GLOSS) else None, smooth=smooth)


def arc(p0: tuple[float, float, float], p1: tuple[float, float, float], p2: tuple[float, float, float], k: int = 4) -> list[tuple[float, float, float]]:
    a, b, c = Vector(p0), Vector(p1), Vector(p2)
    return [tuple(a * (1 - t) ** 2 + b * 2 * t * (1 - t) + c * t * t) for t in [i / k for i in range(k + 1)]]


def pillow(c: tuple[float, float, float], s: tuple[float, float, float], col: str = "teal", bulge: float = 0.03,
           nx: int = 3, ny: int = 3, mat: str = P, rx: float = 0.0, rz: float = 0.0, ry: float = 0.0, r: float = 0.06) -> None:
    hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
    r = min(r, hx * 0.45, hy * 0.45, hz * 1.6)
    xs = [-hx, -hx + r * 0.35, -hx + r] + [(-hx + r) + (2 * hx - 2 * r) * i / nx for i in range(1, nx)] + [hx - r, hx - r * 0.35, hx]
    ys = [-hy, -hy + r * 0.35, -hy + r] + [(-hy + r) + (2 * hy - 2 * r) * i / ny for i in range(1, ny)] + [hy - r, hy - r * 0.35, hy]

    def drop(t: float, h: float) -> float:
        e = h - abs(t)
        return 0.0 if e >= r else r * (1.0 - math.sqrt(max(0.0, 1.0 - (1.0 - e / max(1e-5, r)) ** 2)))

    v, f = [], []
    nxv, nyv = len(xs), len(ys)
    for y in ys:
        for x in xs:
            z = hz - min(max(drop(x, hx), drop(y, hy)), 2 * hz * 0.9) + bulge * (1 - (x / hx) ** 2) * (1 - (y / hy) ** 2)
            v.append((x, y, z))
    for j in range(nyv - 1):
        for i in range(nxv - 1):
            f.append((j * nxv + i, j * nxv + i + 1, (j + 1) * nxv + i + 1, (j + 1) * nxv + i))
    base = len(v)
    rim = (
        [i for i in range(nxv)]
        + [j * nxv + nxv - 1 for j in range(1, nyv)]
        + [(nyv - 1) * nxv + i for i in range(nxv - 2, -1, -1)]
        + [j * nxv for j in range(nyv - 2, 0, -1)]
    )
    for i in rim:
        v.append((v[i][0], v[i][1], -hz))
    m = len(rim)
    for k in range(m):
        k2 = (k + 1) % m
        f.append((rim[k], base + k, base + k2, rim[k2]))
    f.append(tuple(base + k for k in range(m))[::-1])
    uv = None
    if mat not in (P, GLOSS):
        uv = [[(v[i][0] * 0.5, 0.5 + v[i][1] / max(1e-4, s[1]) * 0.94) for i in q] for q in f]
    with at(*c, rx=rx, rz=rz, ry=ry):
        emit(mat, v, f, uvs=uv, col=col if mat in (P, GLOSS) else None, smooth=True)


def decal(name: str, c: tuple[float, float, float], w: float, h: float, kind: str = "screen",
          rx: float = 0.0, rz: float = 0.0, ry: float = 0.0, reps: float = 1.0) -> None:
    if name not in CELLS[kind]:
        name = next(iter(CELLS[kind]))
    x, y, cw, ch = CELLS[kind][name]
    W, H = (2048.0, 1024.0) if kind == "screen" else (512.0, 512.0)
    e = 0.75
    u0, u1, v0, v1 = (x + e) / W, (x + cw - e) / W, 1.0 - (y + ch - e) / H, 1.0 - (y + e) / H
    n = max(1, int(round(reps)))
    with at(*c, rz=rz, rx=rx, ry=ry):
        v, f, uv = [], [], []
        for i in range(n):
            a, b = w / 2 - w * i / n, w / 2 - w * (i + 1) / n
            k = len(v)
            v += [(a, 0, -h / 2), (b, 0, -h / 2), (b, 0, h / 2), (a, 0, h / 2)]
            f.append((k, k + 1, k + 2, k + 3))
            uv.append([(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
        emit(SCR if kind == "screen" else DET, v, f, uvs=uv, shade=kind != "screen")


def flat(name: str, c: tuple[float, float, float], w: float, h: float, kind: str = "detail",
         rz: float = 0.0, reps: float = 1.0) -> None:
    with at(*c, rz=rz):
        with at(0, 0, 0, rx=PI / 2):
            decal(name, (0, 0, 0), w, h, kind, rz=0.0, reps=reps)


def decal_down(name: str, c: tuple[float, float, float], w: float, h: float) -> None:
    with at(*c, rx=-PI / 2):
        decal(name, (0, 0, 0), w, h, "detail")


def glow(col: str, c: tuple[float, float, float], s: tuple[float, float, float], rz: float = 0.0, rx: float = 0.0, ry: float = 0.0) -> None:
    x, y, w, h = CELLS["screen"]["glow_" + col]
    uvp = ((x + w / 2) / 2048.0, 1.0 - (y + h / 2) / 1024.0)
    hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
    v = [(a, b, d) for a in (-hx, hx) for b in (-hy, hy) for d in (-hz, hz)]
    f = outward(v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
    with at(*c, rz=rz, rx=rx, ry=ry):
        emit(SCR, v, f, uvs=[[uvp] * 4 for _ in f], shade=False)


def glow_ring(col: str, r0: float, r1: float, z: float, segs: int = 24, sweep: float = 2 * PI, start: float = 0.0) -> None:
    x, y, w, h = CELLS["screen"]["glow_" + col]
    uvp = ((x + w / 2) / 2048.0, 1.0 - (y + h / 2) / 1024.0)
    v, f = [], []
    for k in range(segs + 1):
        a = start + sweep * k / segs
        v += [(r0 * math.cos(a), r0 * math.sin(a), z), (r1 * math.cos(a), r1 * math.sin(a), z)]
    for k in range(segs):
        f.append((2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2))
    emit(SCR, v, f, uvs=[[uvp] * 4 for _ in f], shade=False)


def glow_ring_down(col: str, r0: float, r1: float, z: float, segs: int = 16) -> None:
    with at(0, 0, z, rx=PI):
        glow_ring(col, max(r0, 0.001), r1, 0.0, segs)


def col_box(c: tuple[float, float, float], s: tuple[float, float, float], rz: float = 0.0, rx: float = 0.0) -> None:
    hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
    if hx < 1e-4 or hy < 1e-4 or hz < 1e-4:
        return
    v = [(x, y, z) for x in (-hx, hx) for y in (-hy, hy) for z in (-hz, hz)]
    f = outward(v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
    with at(*c, rz=rz, rx=rx):
        COL.setdefault(cur["g"], []).append(([STACK[-1] @ Vector(q) for q in v], f))


def col_cyl(c: tuple[float, float, float], r: float, h: float, segs: int = 10) -> None:
    v = [(r * math.cos(2 * PI * k / segs), r * math.sin(2 * PI * k / segs), z) for z in (-h / 2, h / 2) for k in range(segs)]
    f = [(k, (k + 1) % segs, (k + 1) % segs + segs, k + segs) for k in range(segs)] + [tuple(range(segs))[::-1], tuple(range(segs, 2 * segs))]
    with at(*c):
        COL.setdefault(cur["g"], []).append(([STACK[-1] @ Vector(q) for q in v], f))


def col_prism(pts: list[tuple[float, float]], z0: float, z1: float) -> None:
    n = len(pts)
    if n < 3:
        return
    ar = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
    if ar < 0:
        pts = pts[::-1]
    v = [STACK[-1] @ Vector((x, y, z0)) for x, y in pts] + [STACK[-1] @ Vector((x, y, z1)) for x, y in pts]
    f = [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)] + [tuple(range(n, 2 * n)), tuple(range(n))[::-1]]
    COL.setdefault(cur["g"], []).append((v, f))


def col_ramp(p0: tuple[float, float, float], p1: tuple[float, float, float], width: float, thickness: float = 0.14) -> None:
    """Sloped collision prism whose top face runs flush along p0 -> p1 with horizontal width."""
    dx, dy, dz = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
    l_xy = math.hypot(dx, dy)
    if l_xy < 1e-4:
        return
    l_3d = math.hypot(l_xy, dz)
    mid = ((p0[0] + p1[0]) * 0.5, (p0[1] + p1[1]) * 0.5, (p0[2] + p1[2]) * 0.5)
    phi = math.atan2(dy, dx)
    rz = phi - PI * 0.5
    rx = math.atan2(dz, l_xy)
    with at(*mid, rz=rz, rx=rx):
        col_box((0.0, 0.0, -thickness * 0.5), (width, l_3d, thickness))


# ---------------------------------------------------------------- architectural modular wall bays & portals
RIB = [
    (0, 0), (0.30, 0), (0.30, 0.10), (0.25, 0.22), (0.20, 0.42),
    (0.17, 1.05), (0.175, 2.08), (0.24, 2.45 + HDZ * 0.5), (0.40, 2.84 + HDZ),
    (0.66, 3.18 + HDZ), (0.92, 3.38 + HDZ), (0.96, 3.45 + HDZ), (0.96, WALL_H), (0, WALL_H),
]
RIB_IN = [(y + 0.022, z) for y, z in RIB[2:11]]


def grab(c: tuple[float, float, float], col: str = "orange", L: float = 0.40, vertical: bool = True, out: float = 0.07) -> None:
    with at(*c):
        a = L / 2
        p = (
            [(0, 0, -a)]
            + arc((0, out * 0.5, -a), (0, out, -a), (0, out, -a + 0.05), 2)
            + arc((0, out, a - 0.05), (0, out, a), (0, out * 0.5, a), 2)
            + [(0, 0, a)]
        )
        if not vertical:
            p = [(z, y, 0) for _, y, z in p]
        tube(p, 0.019, col, 6)


def rib(w: float = 0.22, hold: str | None = None, accent: str = "rib_dk") -> None:
    extrude(RIB, -w / 2, w / 2, "rib")
    n = len(RIB_IN)
    a = w * 0.24
    v = [(-a, y, z) for y, z in RIB_IN] + [(a, y, z) for y, z in RIB_IN]
    f = [(i, i + 1, i + 1 + n, i + n) for i in range(n - 1)]
    emit(P, v, [q[::-1] for q in f], col=accent)
    for s in (-1, 1):
        vv = [(s * a, y, z) for y, z in RIB_IN] + [(s * a, y - 0.024, z) for y, z in RIB_IN]
        ff = [(i, i + 1, i + 1 + n, i + n) for i in range(n - 1)]
        emit(P, vv, ff if s > 0 else [q[::-1] for q in ff], col=accent)
    if hold:
        grab((0, 0.20, 1.30), hold)


def pipes_v(x0: float, x1: float, z0: float, z1: float, y: float = 0.10, seed: int = 0) -> None:
    rd = random.Random(seed)
    x = x0 + 0.10
    cols = ["steel", "orange", "steel_lt", "rib_dk", "brass", "steel", "bluecase"]
    while x < x1 - 0.06:
        r = rd.choice((0.035, 0.05, 0.065))
        c = rd.choice(cols)
        if x + r > x1 - 0.04:
            break
        if rd.random() < 0.3 and z1 - z0 > 1.6:
            zz = rd.uniform(z0 + 0.6, z1 - 0.8)
            o = rd.choice((0.1, 0.14))
            pts = (
                [(x, y, z0), (x, y, zz)]
                + arc((x, y, zz), (x, y + 0.02, zz + 0.10), (x, y + o, zz + 0.16), 3)[1:]
                + arc((x, y + o, zz + 0.34), (x, y + o, zz + 0.46), (x, y, zz + 0.50), 3)
                + [(x, y, z1)]
            )
            tube(pts, r, c, 7)
        else:
            tube([(x, y, z0), (x, y, z1)], r, c, 7)
        for zz in (z0 + rd.uniform(0.25, 0.5), z1 - rd.uniform(0.3, 0.7)):
            cyl((x, y, zz), r + 0.022, 0.06, "steel_lt", 8, GLOSS, bev=0.01)
        x += 2 * r + rd.choice((0.05, 0.07, 0.10))


def bay_base(w: float, kick: str = "rib_dk") -> None:
    h = w / 2
    extrude([(0, 0), (0.16, 0), (0.16, 0.16), (0.19, 0.20), (0.19, 0.30), (0.14, 0.36), (0, 0.36)], -h, h, kick, caps=False)
    glow("soft", (0, 0.168, 0.18), (max(0.12, w - 0.16), 0.012, 0.018))


def bay_top(w: float, lockers: int = 2, cove: str = "warm") -> None:
    h = w / 2
    extrude([(y, z + HDZ) for y, z in ((0, 2.44), (0.16, 2.44), (0.30, 2.52), (0.36, 2.58), (0.50, 3.08), (0.50, 3.14), (0.44, 3.20), (0, 3.20))], -h, h, "wall2", caps=False)
    a = math.atan2(0.14, 0.50)
    n = max(1, lockers)
    dw = (w - 0.10) / n
    if dw > 0.18:
        for i in range(n):
            x = -h + 0.05 + dw * (i + 0.5)
            with at(x, 0.435, 2.84 + HDZ, rx=-a):
                box((0, 0, 0), (dw - 0.05, 0.035, 0.42), "wall", 0.012)
                box((0, 0.022, -0.14), (min(0.16, dw * 0.5), 0.02, 0.035), "graphite", 0.006)
                box((dw * 0.28, 0.020, 0.12), (min(0.10, dw * 0.3), 0.006, 0.045), "teal_lt", 0)
    glow(cove, (0, 0.20, 2.432 + HDZ), (max(0.12, w - 0.12), 0.07, 0.02))
    extrude([(0, 3.20 + HDZ), (0.30, 3.20 + HDZ), (0.46, 3.36 + HDZ), (0.46, WALL_H), (0, WALL_H)], -h, h, "rib_dk", caps=False)


def bay_window(w: float, seed: int, d: int) -> None:
    h = w / 2
    bay_base(w)
    extrude([(0, 0.36), (0.14, 0.36), (0.14, 0.88), (0.30, 0.96), (0.32, 1.00), (0.30, 1.04), (-0.06, 1.06), (-0.06, 0.36)], -h, h, "wall2", caps=False)
    if w > 0.36 and d >= 5:
        box((0, 0.26, 1.035), (w - 0.06, 0.12, 0.038), None, 0.012, WOOD)
    if w > 0.40:
        box((0, 0.155, 0.62), (w - 0.16, 0.03, 0.40), "wall", 0.012)
        decal("vent", (0, 0.172, 0.62), min(0.34, w * 0.4), 0.17, "detail")
    extrude([(y, z + HDZ) for y, z in ((-0.06, 2.84), (0.10, 2.86), (0.22, 2.92), (0.40, 3.14), (0.40, 3.20), (-0.06, 3.20))], -h, h, "wall2", caps=False)
    glow("warm" if d >= 4 else "white", (0, 0.06, 2.842 + HDZ), (max(0.12, w - 0.12), 0.05, 0.02))
    extrude([(-0.06, 3.20 + HDZ), (0.30, 3.20 + HDZ), (0.46, 3.36 + HDZ), (0.46, WALL_H), (-0.06, WALL_H)], -h, h, "rib_dk", caps=False)
    emit(GLASS, [(-h, 0.0, 1.04), (h, 0.0, 1.04), (h, 0.0, 2.85 + HDZ), (-h, 0.0, 2.85 + HDZ)], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)


def mullion() -> None:
    box((0, 0.02, 1.94), (0.14, 0.20, 1.84), "graphite", 0.03)
    box((0, 0.13, 1.94), (0.06, 0.03, 1.80), "rib_dk", 0.01)


def screen_on(name: str, c: tuple[float, float, float], w: float, h: float, tilt: float = 0.0,
              bezel: str = "black", depth: float = 0.06, rz: float = 0.0) -> None:
    with at(*c, rz=rz, rx=tilt):
        box((0, -depth / 2, 0), (w + 0.09, depth, h + 0.09), bezel, 0.02, GLOSS)
        decal(name, (0, 0.004, 0), w, h)


def console(w: float, screen: str, keys: str, h: float = 2.0, side: str = "rib", body: str = "rib", skirt: str = "rib_dk") -> None:
    prof = [(0, 0), (0.36, 0), (0.40, 0.05), (0.40, 0.14), (0.36, 0.18), (0.40, 0.60), (0.58, 0.80),
            (0.60, 0.90), (0.57, 0.94), (0.30, 1.06), (0.22, 1.10), (0.14, h), (0.10, h + 0.06), (0, h + 0.06)]
    x0, x1 = -w / 2 + 0.05, w / 2 - 0.05
    extrude(prof, x0, x1, body, caps=False)
    cheek = [(0, 0), (0.40, 0), (0.44, 0.06), (0.43, 0.58), (0.62, 0.78), (0.645, 0.92), (0.60, 0.98),
             (0.33, 1.10), (0.26, 1.16), (0.18, h + 0.04), (0.14, h + 0.10), (0, h + 0.10)]
    for s in (-1, 1):
        a, b = sorted((s * w / 2, s * (w / 2 - 0.06)))
        extrude(cheek, a, b, side)
    ang = math.atan2(1.06 - 0.94, 0.57 - 0.30)
    with at(0, 0.435, 1.004, rx=-ang):
        box((0, 0, -0.012), (w - 0.2, 0.30, 0.03), "black", 0.008, GLOSS)
        flat(keys, (0, 0, 0.006), w - 0.26, 0.25, "screen", PI, max(1, round((w - 0.26) / 1.1)))
    tl = math.atan2(0.08, h - 1.10)
    with at(0, 0.18, (1.10 + h) / 2, rx=tl):
        sh = h - 1.10
        box((0, 0.005, 0), (w - 0.16, 0.05, sh - 0.06), "black", 0.015, GLOSS)
        if w > 1.45 and h > 1.75:
            decal(screen, (0, 0.034, 0.06), min(w - 0.28, (sh - 0.22) * 2), min(sh - 0.22, (w - 0.28) / 2))
            decal("bandA", (0, 0.034, -sh / 2 + 0.10), w - 0.30, 0.05)
        else:
            decal(screen, (0, 0.034, 0), w - 0.26, sh - 0.16)
    box((0, 0.30, 0.10), (w - 0.2, 0.12, 0.10), skirt, 0.01)
    glow("soft", (0, 0.372, 0.185), (w - 0.24, 0.012, 0.02))
    col_box((0, 0.30, 0.5), (w, 0.60, 1.0))
    col_box((0, 0.12, 1.5), (w, 0.25, 1.2))


def bay(kind: str, w: float, seed: int = 0, d: int = 1) -> None:
    if kind == "window":
        bay_window(w, seed, d)
        return
    if kind == "open":
        return
    h = w / 2
    rd = random.Random(seed * 7 + d)
    warm = d >= 4
    pad = "teal" if d <= 3 else ("burgundy" if d >= 8 else ("mauve" if d in (5, 6, 7) else "champagne"))
    bay_base(w)
    if kind in ("pad", "screen"):
        box((0, 0.06, 1.40), (w, 0.12, 2.08), "wall", 0)
        box((0, 0.125, 0.46), (w - 0.06, 0.03, 0.18), "wall2", 0.01)
        n = 2 if w > 1.1 else 1
        pw = (w - 0.12) / n
        if pw > 0.18:
            if kind == "pad":
                for i in range(n):
                    pillow((-h + 0.06 + pw * (i + 0.5), 0.13, 1.00), (pw - 0.03, 0.72, 0.11), pad, 0.024, 2, 2, rx=-PI / 2, mat=PADM if pad == "teal" else P, r=0.05)
                    pillow((-h + 0.06 + pw * (i + 0.5), 0.13, 1.72), (pw - 0.03, 0.64, 0.11), "champagne" if d >= 5 else pad, 0.022, 2, 2, rx=-PI / 2, mat=P, r=0.05)
                if w > 0.45:
                    if d >= 5:
                        box((0, 0.155, 1.385), (w - 0.12, 0.05, 0.055), None, 0.012, WOOD)
                    else:
                        tube([(-h + 0.10, 0.16, 1.385), (-h + 0.10, 0.235, 1.385), (h - 0.10, 0.235, 1.385), (h - 0.10, 0.16, 1.385)],
                             0.018, "orange" if d <= 2 else "steel_lt", 6, P if d <= 2 else GLOSS)
                box((0, 0.13, 2.20), (w - 0.06, 0.03, 0.28), "wall2", 0.01)
                if w > 0.45:
                    decal(rd.choice(("bandA", "bandB", "bandC")), (0, 0.148, 2.20), w - 0.30, 0.045)
            else:
                sw = min(max(0.35, w - 0.34), 1.25)
                for i in range(n):
                    pillow((-h + 0.06 + pw * (i + 0.5), 0.124, 0.92), (pw - 0.03, 0.56, 0.10), pad, 0.02, 2, 2, rx=-PI / 2, mat=PADM if pad == "teal" else P, r=0.05)
                box((0, 0.13, 1.70), (max(0.25, w - 0.10), 0.05, 0.84), "rib_dk", 0.02)
                scr = rd.choice(("reactor", "cargo", "nav", "systems_14", "tactical", "chart"))
                screen_on(scr, (0, 0.20, 1.74), sw, sw / 2)
                decal(rd.choice(("keysA", "keysB", "keysC")), (0, 0.162, 1.35), sw * 0.8, 0.09)
                box((0, 0.13, 2.24), (w - 0.06, 0.03, 0.22), "wall2", 0.01)
    elif kind == "panel":
        box((0, 0.05, 1.40), (w, 0.10, 2.08), "wall", 0)
        n = 2 if w > 1.1 else 1
        pw = (w - 0.10) / n
        for i in range(n):
            x = -h + 0.05 + pw * (i + 0.5)
            box((x, 0.10, 0.86), (max(0.15, pw - 0.04), 0.05, 0.90), "wall2", 0.015)
            box((x, 0.10, 1.84), (max(0.15, pw - 0.04), 0.05, 1.00), "wall", 0.015)
            if pw > 0.45:
                t = rd.choice(("hatch", "darkhatch", "vent", "hatch", "label_b", None))
                if t:
                    s = min(0.46, pw * 0.65) if t != "label_b" else min(0.34, pw * 0.65)
                    decal(t, (x, 0.128, rd.choice((0.80, 0.92))), s, s if t in ("hatch", "darkhatch") else s / (2 if t == "vent" else 4), "detail")
        box((0, 0.125, 1.35), (w - 0.04, 0.03, 0.05), "rib_dk", 0.008)
    elif kind == "locker":
        box((0, 0.05, 1.40), (w, 0.10, 2.08), "rib_dk", 0)
        n = max(1, int(round(w / 0.62)))
        pw = (w - 0.08) / n
        for i in range(n):
            x = -h + 0.04 + pw * (i + 0.5)
            box((x, 0.13, 1.38), (max(0.16, pw - 0.03), 0.12, 2.00), "wall2", 0.02)
            if pw > 0.30:
                decal("locker", (x, 0.194, 1.60), pw - 0.14, 1.08, "detail")
                box((x + pw * 0.28, 0.21, 1.18), (0.035, 0.03, 0.22), "graphite", 0.01)
    elif kind == "pipes":
        box((0, 0.02, 1.40), (w, 0.04, 2.08), "black2", 0)
        for s in (-1, 1):
            box((s * (h - 0.04), 0.12, 1.40), (0.08, 0.24, 2.08), "rib_dk", 0.015)
        box((0, 0.12, 2.40), (max(0.12, w - 0.16), 0.24, 0.10), "rib_dk", 0.015)
        if w > 0.55:
            pipes_v(-h + 0.10, h - 0.10 - min(0.42, w * 0.28), 0.36, 2.38, 0.11, seed)
            x = h - 0.10 - min(0.40, w * 0.26) / 2
            cw = min(0.34, w * 0.24)
            decal("cable", (x, 0.06, 1.40), cw, 1.98, "detail")
            box((x, 0.10, 1.62), (cw, 0.12, 0.44), "graphite", 0.02)
            decal("board", (x, 0.164, 1.62), cw * 0.85, 0.30, "detail")
            glow("amber", (x, 0.165, 1.30), (0.05, 0.02, 0.03))
    elif kind == "console":
        box((0, 0.05, 1.40), (w, 0.10, 2.08), "wall", 0)
        if w > 0.85:
            with at(0, 0.10, 0):
                scr = ("systems_14", "reactor", "cargo", "nav", "tactical")[d % 5]
                console(min(w - 0.10, 1.7), scr, ("keysA", "keysB", "keysC")[seed % 3], h=2.0)
    elif kind == "net":
        box((0, 0.03, 1.40), (w, 0.06, 2.08), "rib_dk", 0)
        if w > 0.50:
            for zz, cc in ((0.38, "bluecase"), (0.98, "tan"), (1.58, "olive")):
                box((0, 0.12, zz + 0.28), (w - 0.16, 0.20, 0.50), cc, 0.03)
                for s in (-0.3, 0.3):
                    box((s * w, 0.225, zz + 0.28), (0.06, 0.02, 0.52), "graphite", 0.005)
            for s in (-1, 1):
                box((s * (h - 0.04), 0.13, 1.40), (0.07, 0.26, 2.08), "steel", 0.015)
            box((0, 0.12, 2.40), (w - 0.10, 0.24, 0.10), "rib_dk", 0.015)
    bay_top(w, 2 if w > 1.1 else 1, "warm" if warm else "white")


def wall_run(d: int, si: int, p0: tuple[float, float], p1: tuple[float, float], kinds: list[str],
             ends: tuple[bool, bool] = (False, False), holds: bool = True, inward_hint: tuple[float, float] | None = None) -> None:
    """Place smooth v2 bays & ribs along perimeter segment p0 -> p1. Inward faces room."""
    z0 = (d - 1) * DECK_HEIGHT
    a, b = Vector(p0), Vector(p1)
    u = b - a
    L = u.length
    if L < 0.12:
        return
    u.normalize()
    n_in = Vector((-u.y, u.x))
    if inward_hint is not None:
        if n_in.dot(Vector(inward_hint)) < 0:
            n_in = -n_in
    elif n_in.dot(-(a + b) * 0.5) < 0:
        n_in = -n_in
    xdir = Vector((n_in.y, -n_in.x))
    start = a if xdir.dot(u) > 0 else b
    rz = math.atan2(xdir.y, xdir.x)
    n = len(kinds)
    ks = kinds if xdir.dot(u) > 0 else kinds[::-1]
    org = start
    w = L / n
    for i, k in enumerate(ks):
        c = org + xdir * (w * (i + 0.5))
        with at(c.x, c.y, z0, rz):
            bay(k, max(0.20, w - 0.18 if k != "window" else w), si * 13 + i, d)
            if k not in ("window", "open"):
                emit(P, [(-w / 2, 0.012, 0), (w / 2, 0.012, 0), (w / 2, 0.012, WALL_H), (-w / 2, 0.012, WALL_H)],
                     [(3, 2, 1, 0)], col="rib_dk")
    for i in range(n + 1):
        if (i == 0 and not ends[0]) or (i == n and not ends[1]):
            continue
        if i in (0, n) and not ends[0 if i == 0 else 1]:
            continue
        c = org + xdir * (w * i)
        with at(c.x, c.y, z0, rz):
            if 0 < i < n and ks[i - 1] == "window" and ks[i] == "window":
                mullion()
            else:
                rib(hold=("orange" if d <= 6 else "steel_lt") if holds and i % 2 else None,
                    accent="graphite" if d >= 12 else "rib_dk")
    m = (a + b) * 0.5
    if not all(k == "open" for k in kinds):
        c = m - n_in * 0.16
        with at(c.x, c.y, z0):
            col_box((0, 0, WALL_H * 0.5), (L, 0.32, WALL_H), rz=rz)


def corner_rib(x: float, y: float, z0: float, inx: float, iny: float) -> None:
    ln = math.hypot(inx, iny)
    if ln < 1e-5:
        return
    dx, dy = inx / ln, iny / ln
    with at(x + dx * 0.04, y + dy * 0.04, z0, math.atan2(dy, dx) - PI / 2):
        rib(0.28)


def portal_tng(w: float = 1.6, h: float = 2.48, wall_h: float = WALL_H, jamb_w: float = 0.24,
               depth: float = 0.28, door_sign: str | None = None, deck_num: int | None = None,
               accent: str = "amber", col: bool = True, sign_dual: bool = False) -> None:
    """Chamfered TNG arched doorway frame centered at local (0, 0, 0), clear passable opening [-w/2..+w/2] x [0..h]."""
    hw = w * 0.5
    jd = depth
    for s in (-1, 1):
        p_jamb = [(-jd * 0.5, 0), (jd * 0.5, 0), (jd * 0.5, 0.20), (jd * 0.38, 0.30),
                  (jd * 0.38, h - 0.14), (jd * 0.5, h), (jd * 0.5, wall_h), (-jd * 0.5, wall_h)]
        x0, x1 = sorted((s * hw, s * (hw + jamb_w)))
        extrude(p_jamb, x0, x1, "rib")
        # Chamfered upper octagon corner fillet
        cw = min(0.32, hw * 0.42)
        ch = 0.36
        v = [
            (s * hw, -jd * 0.36, h - ch), (s * hw, jd * 0.36, h - ch),
            (s * (hw - cw), jd * 0.36, h), (s * (hw - cw), -jd * 0.36, h),
            (s * hw, jd * 0.36, h), (s * hw, -jd * 0.36, h),
        ]
        emit(P, v, outward(v, [(0, 1, 2, 3), (1, 4, 2), (0, 3, 5), (3, 2, 4, 5)]), col="rib")
        for sy in (-1, 1):
            # Sleek recessed TNG LCARS door-chime bezel instead of huge neon pillar bar
            box((s * (hw + jamb_w * 0.5), sy * (jd * 0.5 + 0.012), 1.38), (0.13, 0.022, 0.68), "black", 0.008, GLOSS)
            glow(accent, (s * (hw + jamb_w * 0.5), sy * (jd * 0.5 + 0.025), 1.24), (0.075, 0.006, 0.32))
            if deck_num is not None and 1 <= deck_num <= 14:
                decal("num%d" % deck_num, (s * (hw + jamb_w * 0.5), sy * (jd * 0.5 + 0.026), 1.56), 0.12, 0.12, rz=PI if sy < 0 else 0.0)
        glow("warm", (s * (hw - 0.008), 0.0, 1.25), (0.010, jd * 0.28, 1.45))
    # Header fascia above doorway
    p_head = [(-jd * 0.5, h), (jd * 0.38, h), (jd * 0.52, h + 0.14), (jd * 0.52, h + 0.58),
              (jd * 0.40, h + 0.72), (jd * 0.40, wall_h), (-jd * 0.5, wall_h)]
    extrude(p_head, -(hw + jamb_w), (hw + jamb_w), "rib")
    # Also mirror header trim onto -Y side for two-sided doorways
    p_head_bk = [(-y, z) for y, z in p_head]
    extrude(p_head_bk, -(hw + jamb_w), (hw + jamb_w), "rib")
    if door_sign:
        sw = min(2.0, w + 0.3)
        sides = (1, -1) if sign_dual else (1,)
        for sy in sides:
            with at(0, sy * (jd * 0.52 + 0.015), h + 0.36, rz=PI if sy < 0 else 0.0):
                box((0, -0.012, 0), (sw + 0.14, 0.03, 0.30), "black", 0.01, GLOSS)
                decal(door_sign, (0, 0.008, 0), sw, 0.22)
    if col:
        for s in (-1, 1):
            col_box((s * (hw + jamb_w * 0.5), 0.0, wall_h * 0.5), (jamb_w, jd + 0.04, wall_h))
        hh = wall_h - h
        if hh > 0.08:
            col_box((0.0, 0.0, h + hh * 0.5), (w + jamb_w * 2, jd + 0.04, hh))


def partition_run(z0: float, p0: tuple[float, float], p1: tuple[float, float],
                  door_slots: list[dict[str, Any]] | None = None,
                  wall_col: str = "wall", col: bool = True) -> None:
    """
    Build a smooth double-sided chamfered interior partition along p0 -> p1 with kick-plates,
    padded/panel wainscot, cove trim, and clean portal_tng openings at each door slot.
    `door_slots`: list of dicts {"t": center_dist_m, "width": w, "sign": str|None, "deck_num": int|None, "accent": "amber"|"cyan", "style": str}.
    """
    a, b = Vector(p0), Vector(p1)
    dvec = b - a
    L = dvec.length
    if L < 0.08:
        return
    u = dvec / L
    rz = math.atan2(u.y, u.x)
    slots = sorted(door_slots or [], key=lambda s: float(s["t"]))
    # Merge/clamp intervals
    spans: list[tuple[float, float, dict[str, Any] | None]] = []
    pos_t = 0.0
    for sl in slots:
        w = float(sl.get("width", 1.6))
        jamb = float(sl.get("jamb_w", 0.20))
        d0 = max(pos_t, float(sl["t"]) - w * 0.5 - jamb)
        d1 = min(L, float(sl["t"]) + w * 0.5 + jamb)
        if d0 - pos_t > 0.08:
            spans.append((pos_t, d0, None))
        if d1 > d0 + 0.2:
            spans.append((d0, d1, sl))
        pos_t = max(pos_t, d1)
    if L - pos_t > 0.08:
        spans.append((pos_t, L, None))

    T_WALL = 0.18
    for s0, s1, sl in spans:
        slen = s1 - s0
        mid = a + u * ((s0 + s1) * 0.5)
        if sl is not None:
            dc = a + u * float(sl["t"])
            with at(dc.x, dc.y, z0, rz=rz):
                portal_tng(
                    w=float(sl.get("width", 1.6)),
                    h=float(sl.get("height", 2.48)),
                    wall_h=WALL_H,
                    jamb_w=float(sl.get("jamb_w", 0.20)),
                    depth=0.26,
                    door_sign=sl.get("sign"),
                    deck_num=sl.get("deck_num"),
                    accent=str(sl.get("accent", "amber")),
                    col=col,
                    sign_dual=bool(sl.get("sign_dual", True)),
                )
        else:
            with at(mid.x, mid.y, z0, rz=rz):
                is_hilton = (cur["tier"] in ("living", "med", "cmd"))
                # Core bulkhead + Space Hilton cambered bolsters, cherry dado rail & warm ceiling cove
                box((0, 0, WALL_H * 0.5), (slen, T_WALL, WALL_H), wall_col, 0.0)
                for sy in (-1, 1):
                    # Baseboard kickplate + warm floor cove strip
                    box((0, sy * (T_WALL * 0.5 + 0.014), 0.14), (slen, 0.028, 0.28), "rib_dk", 0.01)
                    glow("warm" if is_hilton else "soft", (0, sy * (T_WALL * 0.5 + 0.030), 0.275), (max(0.10, slen - 0.10), 0.008, 0.016))
                    # Lower chamfered sand wainscot (z = 0.29..0.98)
                    box((0, sy * (T_WALL * 0.5 + 0.010), 0.635), (max(0.08, slen - 0.04), 0.020, 0.66), "wall2", 0.01)
                    # Honey-cherry wood chair-rail dado on living/med/cmd decks (champagne rib on eng)
                    if is_hilton:
                        box((0, sy * (T_WALL * 0.5 + 0.022), 1.03), (slen, 0.042, 0.065), None, 0.012, WOOD)
                    else:
                        box((0, sy * (T_WALL * 0.5 + 0.020), 1.03), (slen, 0.038, 0.065), "rib", 0.01)
                    # Upholstered mid-wall TNG bolsters + rhythmic vertical pilasters + intermittent LCARS access pads
                    n_pan = max(1, int(round(slen / 1.55)))
                    pw = slen / n_pan
                    if pw > 0.42:
                        for i in range(n_pan):
                            px = -slen * 0.5 + pw * (i + 0.5)
                            has_lcars = (slen >= 2.6 and n_pan >= 2 and i == n_pan // 2)
                            if has_lcars and pw >= 0.85:
                                box((px, sy * (T_WALL * 0.5 + 0.014), 1.66), (pw - 0.12, 0.024, 1.12), "wall2", 0.012)
                                box((px, sy * (T_WALL * 0.5 + 0.028), 1.68), (min(0.66, pw - 0.24), 0.022, 0.52), "black", 0.008, GLOSS)
                                decal("systems_14" if cur["tier"] == "cmd" else "comms",
                                      (px, sy * (T_WALL * 0.5 + 0.041), 1.74), min(0.54, pw - 0.30), 0.27,
                                      rz=0.0 if sy > 0 else PI)
                                decal("keysA", (px, sy * (T_WALL * 0.5 + 0.041), 1.50), min(0.54, pw - 0.30), 0.10,
                                      rz=0.0 if sy > 0 else PI)
                            elif is_hilton:
                                pad_c = "champagne" if cur["tier"] != "cmd" else ("cream" if i % 2 == 0 else "mauve")
                                pillow((px, sy * (T_WALL * 0.5 + 0.018), 1.66), (pw - 0.12, 1.08, 0.045),
                                       pad_c, 0.016, 2, 2, rx=-PI * 0.5 if sy > 0 else PI * 0.5, r=0.04)
                            else:
                                box((px, sy * (T_WALL * 0.5 + 0.014), 1.66), (pw - 0.12, 0.026, 1.12), "wall2", 0.012)
                            if i > 0:
                                rx_p = -slen * 0.5 + pw * i
                                box((rx_p, sy * (T_WALL * 0.5 + 0.024), 1.76), (0.09, 0.046, 2.90), "rib", 0.012)
                    # Recessed warm upper cove light strip + canted TNG Space Hilton crown valence
                    box((0, sy * (T_WALL * 0.5 + 0.022), 2.34), (slen, 0.044, 0.08), "rib", 0.012)
                    glow("warm" if is_hilton else "white", (0, sy * (T_WALL * 0.5 + 0.028), 2.405), (max(0.10, slen - 0.10), 0.018, 0.022))
                    box((0, sy * (T_WALL * 0.5 + 0.028), 2.90), (max(0.08, slen - 0.04), 0.052, 0.88), "wall2", 0.016)
                    box((0, sy * (T_WALL * 0.5 + 0.034), WALL_H - 0.10), (slen, 0.064, 0.20), "rib", 0.01)
                if col:
                    col_box((0, 0, WALL_H * 0.5), (slen, T_WALL + 0.06, WALL_H))


# ---------------------------------------------------------------- continuous 14-deck Turbolift spine
def build_spine_14deck(tx0: float, tx1: float, ty0: float, ty1: float, deck_count: int = 14) -> None:
    """Continuous smooth v2 Turbolift & Ladder spine from Deck 1 to Deck N, open on South doorway (-Y Blender)."""
    group("Spine", "eng")
    top = deck_count * DECK_HEIGHT + 0.2
    cx = (tx0 + tx1) * 0.5
    w = tx1 - tx0
    d = ty1 - ty0
    # North (+Y), West (tx0), East (tx1) solid shaft enclosure
    emit(P, [(tx0, ty1, 0), (tx1, ty1, 0), (tx1, ty1, top), (tx0, ty1, top)], [(3, 2, 1, 0)], col="rib_dk")
    emit(P, [(tx0, ty0, 0), (tx0, ty1, 0), (tx0, ty1, top), (tx0, ty0, top)], [(3, 2, 1, 0)], col="wall_lo")
    emit(P, [(tx1, ty0, 0), (tx1, ty1, 0), (tx1, ty1, top), (tx1, ty0, top)], [(0, 1, 2, 3)], col="wall_lo")
    # Grate shaft floor at Deck 1 & lit cap at top
    emit(GRATE, [(tx0, ty0, 0.006), (tx1, ty0, 0.006), (tx1, ty1, 0.006), (tx0, ty1, 0.006)], [(0, 1, 2, 3)])
    emit(P, [(tx0, ty0, top), (tx1, ty0, top), (tx1, ty1, top), (tx0, ty1, top)], [(3, 2, 1, 0)], col="ceil")
    glow("white", (cx, (ty0 + ty1) * 0.5, top - 0.03), (w * 0.65, d * 0.65, 0.03))

    for dn in range(1, deck_count + 1):
        z0 = (dn - 1) * DECK_HEIGHT
        z1 = z0 + DECK_HEIGHT
        # Side deck ring ribs & backlit deck badges
        for sx in (-1, 1):
            px = tx0 if sx < 0 else tx1
            with at(px, (ty0 + ty1) * 0.5, z0, rz=-PI * 0.5 if sx < 0 else PI * 0.5):
                box((0, 0.035, 1.80), (d - 0.2, 0.04, 1.95), "wall2", 0.015)
                decal("num%d" % dn, (0, 0.062, 1.95), 0.52, 0.52)
                grab((d * 0.34 * (-sx), 0.02, 1.30), "orange", 0.70, out=0.08)
            box((px - sx * 0.06, (ty0 + ty1) * 0.5, z1 - 0.10), (0.12, d - 0.12, 0.20), "rib", 0.02)
        box((cx, ty1 - 0.05, z1 - 0.10), (w - 0.12, 0.10, 0.20), "rib", 0.02)
        glow("amber" if dn % 2 else "cyan", (cx, ty1 - 0.105, z1 - 0.10), (0.50, 0.012, 0.05))
        for sx in (-1, 1):
            px = tx0 + 0.04 if sx < 0 else tx1 - 0.04
            glow("cyan", (px, ty1 - 0.06, z0 + 1.8), (0.06, 0.04, 3.0))
        for rx_off, rad, pcol in ((-0.58, 0.035, "steel"), (0.58, 0.035, "orange"), (0.48, 0.024, "steel_lt")):
            tube([(cx + rx_off, ty1 - 0.07, z0), (cx + rx_off, ty1 - 0.07, z1)], rad, pcol, 7, cap=False)

    # Brushed steel climbing ladder along North shaft wall (ty1 - 0.18)
    ly = ty1 - 0.18
    for sx in (-0.34, 0.34):
        box((cx + sx, ly, top * 0.5), (0.05, 0.06, top - 0.1), "steel_lt", 0.015, GLOSS)
    rz_step = 0.32
    while rz_step < top - 0.3:
        tube([(cx - 0.34, ly, rz_step), (cx + 0.34, ly, rz_step)], 0.022,
             "hazard" if int(rz_step / 0.32) % 12 == 0 else "steel_lt", 6, GLOSS, cap=False)
        rz_step += 0.32

    # Clean enclosure collision on West, East, North walls + Floor + Top Cap (South face OPEN on every deck!)
    col_box((cx, ty1 + 0.12, top * 0.5), (w + 0.4, 0.24, top + 0.4))
    col_box((tx0 - 0.12, (ty0 + ty1) * 0.5, top * 0.5), (0.24, d + 0.2, top + 0.4))
    col_box((tx1 + 0.12, (ty0 + ty1) * 0.5, top * 0.5), (0.24, d + 0.2, top + 0.4))
    col_box((cx, (ty0 + ty1) * 0.5, -0.09), (w + 0.2, d + 0.2, 0.18))
    col_box((cx, (ty0 + ty1) * 0.5, top + 0.10), (w + 0.2, d + 0.2, 0.20))


# ---------------------------------------------------------------- U-turn companionway stairs & catwalk
def prop_uturn_stairs(z0: float, x_min: float, y_min: float, w_x: float = 3.5, d_y: float = 2.0,
                      deck_h: float = DECK_HEIGHT, dir_sign: int = 1,
                      landing_m: float | None = None, steps: int | None = None,
                      close_under: bool = False) -> None:
    """
    Walkable smooth v2 companionway stair assembly in a (w_x x d_y) stairwell:
    - West strip [x_min .. x_min + left_land] is the Left Landing on Deck d & Deck d+1.
    - Flight 1 (South lane): climbs West -> East (0 -> deck_h/2).
    - Mid-Landing (East strip [x_min+w_x-mid_land .. x_min+w_x], full d_y): sits at z0 + deck_h/2.
    - Flight 2 (North lane): climbs East -> West (deck_h/2 -> deck_h).
    Collision uses smooth sloped ramp slabs (col_ramp) so walking is silky smooth.
    """
    half_h = deck_h * 0.5
    left_land = min(1.30, w_x * 0.32) if w_x >= 3.8 else 1.0
    if landing_m is not None:
        left_land = landing_m  # 0 = the deck floors themselves are the landings (snap-kit stair)
    mid_land = min(1.10, w_x * 0.28) if w_x >= 3.8 else 1.0
    x_f0 = x_min + left_land
    x_f1 = x_min + w_x - mid_land
    mid_y = y_min + d_y * 0.5
    lane_w = d_y * 0.5
    y_s = y_min + lane_w * 0.5
    y_n = y_min + lane_w * 1.5

    n_steps = steps if steps is not None else 8

    def build_flight(ax0: float, az0: float, ax1: float, az1: float, cy: float, w_lane: float) -> None:
        steps = n_steps
        dx_f = ax1 - ax0
        dz_f = az1 - az0
        ang = math.atan2(dz_f, abs(dx_f))
        l3 = math.hypot(dx_f, dz_f)
        # Paired sculpted champagne-taupe Space Hilton cheek stringers + warm cove accent
        mx, mz = (ax0 + ax1) * 0.5, (az0 + az1) * 0.5
        s_yaw = 0.0 if dx_f > 0 else PI
        with at(mx, cy, mz - 0.06, rz=s_yaw, rx=0.0, ry=-ang):
            for sy in (-w_lane * 0.46, w_lane * 0.46):
                box((0.0, sy, 0.0), (l3 + 0.10, 0.065, 0.18), "rib", 0.016)
                glow("warm", (0.0, sy + (0.036 if sy < 0 else -0.036), 0.04), (l3 * 0.88, 0.008, 0.016))
        # Plush camel-carpeted treads with brushed brass nosings
        tw_step = abs(dx_f) / steps * 0.96
        nosing_sign = 1.0 if dx_f > 0 else -1.0
        for i in range(steps):
            t = (i + 0.5) / steps
            tx = ax0 + dx_f * t
            tz = az0 + dz_f * t
            box((tx, cy, tz - 0.025), (tw_step, w_lane - 0.12, 0.045), None, 0.01, CARPET_TAN)
            box((tx - nosing_sign * tw_step * 0.46, cy, tz - 0.006), (0.032, w_lane - 0.13, 0.018), "brass", 0.004, GLOSS)
        # Sleek cherry-wood handrails + frosted glass balustrade infill on brushed chrome posts
        for sy in (-w_lane * 0.46, w_lane * 0.46):
            hy = cy + sy
            with at(mx, hy, mz + 0.90, rz=s_yaw, rx=0.0, ry=-ang):
                box((0.0, 0.0, 0.0), (l3 + 0.08, 0.052, 0.038), None, 0.012, WOOD)
            emit(PART_GLASS,
                 [(ax0, hy, az0 + 0.12), (ax1, hy, az1 + 0.12), (ax1, hy, az1 + 0.84), (ax0, hy, az0 + 0.84)],
                 [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
            for px, pz in ((ax0, az0), (mx, mz), (ax1, az1)):
                cyl((px, hy, pz + 0.45), 0.018, 0.88, "chrome", 8, GLOSS)
        # Smooth sloped collision ramp flush with tread nosings
        col_ramp((ax0, cy, az0), (ax1, cy, az1), w_lane - 0.06, thickness=0.14)
        for sy in (-w_lane * 0.46, w_lane * 0.46):
            with at(0.0, cy + sy + 0.03, 0.0, rx=PI * 0.5):
                col_prism([(ax0, az0 - 0.05), (ax1, az1 - 0.05), (ax1, az1 + 1.0), (ax0, az0 + 1.0)], 0.0, 0.06)

    # Flight 1 (West -> East) & Flight 2 (East -> West)
    build_flight(x_f0, z0, x_f1, z0 + half_h, y_s, lane_w)
    # Carpeted mid-landing platform + cherry-wood & chrome guardrail
    lx = (x_f1 + x_min + w_x) * 0.5
    lw = x_min + w_x - x_f1
    box((lx, mid_y, z0 + half_h - 0.07), (lw, d_y, 0.14), None, 0.015, CARPET_TAN)
    box((lx, mid_y, z0 + half_h - 0.16), (lw - 0.04, d_y - 0.04, 0.06), "rib", 0.01)
    col_box((lx, mid_y, z0 + half_h - 0.07), (lw, d_y, 0.14))
    gx = x_min + w_x - 0.06
    box((gx, mid_y, z0 + half_h + 0.90), (0.052, d_y - 0.10, 0.038), None, 0.012, WOOD)
    build_flight(x_f1, z0 + half_h, x_f0, z0 + deck_h, y_n, lane_w)
    tube([(x_f0, mid_y, z0 + 0.05), (x_f1, mid_y, z0 + half_h + 0.90)], 0.02, "chrome", 8, GLOSS)
    # Closed space under the upper flight: solid collision plus skirt panels, so nobody walks into its underside.
    # Only for the lowest flight of a stack: higher up, that space is the headroom of the flight below.
    if not close_under:
        return
    y_top = y_min + d_y
    z_hi, z_lo = z0 + deck_h - 0.14, z0 + half_h - 0.14
    with at(0.0, y_top, 0.0, rx=PI * 0.5):
        col_prism([(x_f0, z0), (x_f1, z0), (x_f1, z_lo), (x_f0, z_hi)], 0.0, lane_w)
    emit(P, [(x_f0, mid_y + 0.004, z0), (x_f1, mid_y + 0.004, z0), (x_f1, mid_y + 0.004, z_lo), (x_f0, mid_y + 0.004, z_hi)],
         [(0, 1, 2, 3)], col="rib_dk")
    emit(P, [(x_f0 - 0.004, mid_y, z0), (x_f0 - 0.004, mid_y, z_hi), (x_f0 - 0.004, y_top, z_hi), (x_f0 - 0.004, y_top, z0)],
         [(0, 1, 2, 3)], col="rib_dk")


def prop_catwalk_railing(p0: tuple[float, float], p1: tuple[float, float], z0: float) -> None:
    a, b = Vector(p0), Vector(p1)
    d = b - a
    L = d.length
    if L < 0.25:
        return
    u = d / L
    rz = math.atan2(u.y, u.x)
    mid = (a + b) * 0.5
    with at(mid.x, mid.y, z0, rz=rz):
        box((0, 0, 0.05), (L, 0.08, 0.10), "rib_dk", 0.01)
        box((0, 0, 0.96), (L, 0.07, 0.045), None, 0.015, WOOD)
        tube([(-L * 0.5, 0, 0.52), (L * 0.5, 0, 0.52)], 0.016, "steel_lt", 6, GLOSS)
        n = max(2, int(round(L / 1.1)) + 1)
        for i in range(n):
            px = -L * 0.5 + L * i / max(1, n - 1)
            box((px, 0, 0.48), (0.045, 0.06, 0.94), "rib", 0.01)
        col_box((0, 0, 0.52), (L, 0.14, 1.04))


# ---------------------------------------------------------------- shared v2 furniture & new room modules
def chair(col: str = "teal", trim: str = "rib_dk", head: bool = True, arms: bool = True, base: str = "steel") -> None:
    lathe([(0.0, 0.0), (0.27, 0.0), (0.27, 0.0), (0.27, 0.025), (0.10, 0.06), (0.05, 0.09), (0.05, 0.09),
           (0.05, 0.36), (0.05, 0.36), (0.14, 0.40)], 10, base, GLOSS)
    box((0, 0, 0.42), (0.50, 0.48, 0.05), trim, 0.02)
    pillow((0, 0.01, 0.485), (0.50, 0.50, 0.10), col, 0.025)
    with at(0, -0.235, 0.50, rx=-0.10):
        box((0, -0.035, 0.36), (0.44, 0.05, 0.72), trim, 0.02)
        pillow((0, 0.02, 0.20), (0.43, 0.30, 0.08), col, 0.03, rx=-PI / 2)
        pillow((0, 0.02, 0.53), (0.43, 0.34, 0.08), col, 0.03, rx=-PI / 2)
        if head:
            pillow((0, 0.03, 0.80), (0.30, 0.17, 0.09), trim, 0.02, rx=-PI / 2, r=0.05)
    if arms:
        for s in (-1, 1):
            tube(arc((s * 0.24, -0.16, 0.42), (s * 0.33, -0.16, 0.42), (s * 0.33, -0.16, 0.56), 3) + [(s * 0.33, -0.14, 0.66)],
                 0.018, base, 6, GLOSS)
            box((s * 0.33, 0.03, 0.68), (0.075, 0.36, 0.045), trim, 0.018)


def crate(s: tuple[float, float, float], kind: str = "crate", col: str = "tan", rz: float = 0.0) -> None:
    x, y, z = s
    with at(0, 0, 0, rz=rz):
        box((0, 0, z / 2), (x - 0.04, y - 0.04, z - 0.04), col, 0.02)
        for sx in (-1, 1):
            for sy in (-1, 1):
                box((sx * (x / 2 - 0.05), sy * (y / 2 - 0.05), z / 2), (0.11, 0.11, z), "graphite", 0.025)
        for zz in (0.04, z - 0.04):
            for sy in (-1, 1):
                box((0, sy * (y / 2 - 0.04), zz), (x - 0.18, 0.08, 0.08), "graphite", 0.015)
            for sx in (-1, 1):
                box((sx * (x / 2 - 0.04), 0, zz), (0.08, y - 0.18, 0.08), "graphite", 0.015)
        for a, w in ((0, x), (PI, x), (PI / 2, y), (-PI / 2, y)):
            with at(0, 0, z / 2, rz=a):
                decal(kind, (0, (y if a in (0, PI) else x) / 2 - 0.012, 0), min(w, z) * 0.62, min(w, z) * 0.62, "detail")
        col_box((0, 0, z / 2), (x, y, z))


def bottle(x: float, y: float, z: float, col: str, h: float = 0.26, r: float = 0.04) -> None:
    with at(x, y, z):
        lathe([(0, 0), (r, 0), (r, 0), (r, h * 0.55), (r * 0.4, h * 0.72), (r * 0.4, h)], 7, col, GLOSS)


def plant(h: float = 0.9, r: float = 0.22, seed: int = 1) -> None:
    rd = random.Random(seed)
    lathe([(0, 0), (r * 0.8, 0), (r * 0.8, 0), (r, 0.38), (r, 0.38), (r * 0.84, 0.38), (r * 0.84, 0.34), (r * 0.84, 0.34), (0, 0.34)], 10, "wall", P)
    v, f = [], []
    for i in range(11):
        a = i * 2.4 + rd.uniform(-0.3, 0.3)
        L = h * rd.uniform(0.55, 1.0)
        sp = rd.uniform(0.16, 0.42)
        w = rd.uniform(0.05, 0.085)
        ca, sa = math.cos(a), math.sin(a)
        k = len(v)
        for t, ww in ((0, 0.2), (0.35, 1.0), (0.7, 0.85), (1.0, 0.05)):
            rr = 0.04 + sp * t ** 1.4
            zz = 0.34 + L * (t - 0.32 * t * t)
            v += [(ca * rr - sa * w * ww, sa * rr + ca * w * ww, zz),
                  (ca * rr + sa * w * ww, sa * rr - ca * w * ww, zz + 0.004)]
        for q in range(3):
            f.append((k + 2 * q, k + 2 * q + 1, k + 2 * q + 3, k + 2 * q + 2))
    emit(P, v, f, uvs=[[puv("leaf" if (i // 3) % 3 else "green")] * 4 for i in range(len(f))])


def prop_warp_core(height_m: float = 7.30) -> None:
    """Tall sculpted 2-deck Matter/Antimatter Warp Core + containment rings + overhead injectors."""
    glow_ring("cyan", 1.56, 1.66, 0.050, 28)
    lathe([(1.54, 0.04), (1.54, 0.10), (1.44, 0.16), (1.30, 0.16), (1.22, 0.48), (1.08, 0.62), (0.86, 0.62), (0.78, 0.78)],
          24, "graphite", P)
    mid_z = height_m * 0.50
    top_collar0 = height_m - 0.68
    lathe([(0.78, top_collar0), (0.88, top_collar0 + 0.14), (1.10, top_collar0 + 0.14), (1.22, top_collar0 + 0.28),
           (1.28, height_m)], 24, "graphite", P)
    # Lower and upper pulsing plasma columns straddling the reaction chamber
    for a, b in ((0.74, mid_z - 0.48), (mid_z + 0.48, top_collar0 + 0.04)):
        lathe([(0.56, a), (0.56, b)], 20, None, WARP_GLOW)
        n_rings = max(3, int((b - a) / 0.28))
        for i in range(n_rings):
            zz = a + (b - a) * (i + 0.5) / n_rings
            lathe([(0.56, zz - 0.035), (0.66, zz - 0.03), (0.68, zz), (0.66, zz + 0.03), (0.56, zz + 0.035)],
                  20, "steel_lt", GLOSS)
    # Reaction chamber drum at mid-height
    lathe([(0.68, mid_z - 0.50), (0.94, mid_z - 0.44), (1.10, mid_z - 0.28), (1.10, mid_z + 0.28),
           (0.94, mid_z + 0.44), (0.68, mid_z + 0.50)], 8, "rib_dk", P, smooth=False, start=PI / 8)
    for k in range(8):
        a = k * PI / 4
        with at(1.10 * math.cos(PI / 8) * math.cos(a), 1.10 * math.cos(PI / 8) * math.sin(a), mid_z, rz=a - PI / 2):
            box((0, 0.01, 0), (0.62, 0.05, 0.38), "rib", 0.02)
            for xx in (-0.16, 0, 0.16):
                glow("cyan", (xx, 0.038, 0), (0.08, 0.012, 0.20))
    # Twin horizontal Matter/Antimatter Transfer Conduits bridging directly from core injector collar into Port/Stbd pit walls!
    lathe([(0.56, 1.88), (0.76, 1.92), (0.76, 2.24), (0.56, 2.28)], 20, "rib_dk", P)
    for s in (-1, 1):
        p = [(s * 0.68, 0, 2.08), (s * 2.22, 0, 2.08)]
        tube(p, 0.21, "rib_dk", 12)
        for rx_c in (0.98, 1.56):
            cyl((s * rx_c, 0, 2.08), 0.27, 0.10, "chrome", 14, GLOSS, axis="x", bev=0.02)
        # Wall manifold socket flush against atrium pit bulkheads + glowing cyan plasma sight-glass!
        cyl((s * 2.08, 0, 2.08), 0.42, 0.22, "rib", 16, P, axis="x", bev=0.03)
        glow("cyan", (s * 1.27, 0.205, 2.08), (0.38, 0.016, 0.08))
        glow("cyan", (s * 1.27, -0.205, 2.08), (0.38, 0.016, 0.08))
    col_cyl((0, 0, height_m * 0.5), 1.24, height_m, 12)
    col_cyl((0, 0, 0.08), 1.54, 0.16, 12)


def prop_situation_table() -> None:
    prof = lambda w, h: [(-w, -h + 0.25), (-w + 0.25, -h), (w - 0.25, -h), (w, -h + 0.25),
                         (w, h - 0.25), (w - 0.25, h), (-w + 0.25, h), (-w, h - 0.25)]
    def tier(a: list[tuple[float, float]], b: list[tuple[float, float]], z0_: float, z1_: float, col: str, mat: str = P) -> None:
        v = [(x, y, z0_) for x, y in a] + [(x, y, z1_) for x, y in b]
        emit(mat, v, [(i, (i + 1) % 8, (i + 1) % 8 + 8, i + 8) for i in range(8)], col=col)
    o = [prof(0.55, 0.85), prof(0.55, 0.85), prof(0.50, 0.80), prof(0.50, 0.80), prof(0.72, 1.04),
         prof(0.84, 1.16), prof(0.84, 1.16), prof(0.80, 1.12), prof(0.72, 1.04)]
    zs = [0.0, 0.12, 0.16, 0.62, 0.78, 0.86, 0.92, 0.96, 1.005]
    cs = ["graphite", "graphite", "rib", "rib", "rib", "steel_lt", "steel_lt", "rib"]
    for i in range(8):
        tier(o[i], o[i + 1], zs[i], zs[i + 1], cs[i], GLOSS if cs[i] == "steel_lt" else P)
    v = [(x, y, 1.005) for x, y in prof(0.72, 1.04)]
    emit(GLOSS, v, [tuple(range(8))], col="black")
    flat("systems_14", (0, 0.54, 1.012), 1.02, 0.51, "screen", PI, 1)
    flat("reactor", (0, -0.54, 1.012), 1.02, 0.51, "screen", 0, 1)
    flat("keysB", (0.58, 0, 1.012), 1.3, 0.18, "screen", -PI / 2, 1)
    flat("keysA", (-0.58, 0, 1.012), 1.3, 0.18, "screen", PI / 2, 1)
    lathe([(0.30, 1.0), (0.30, 1.06), (0.30, 1.06), (0.24, 1.10), (0.18, 1.10)], 16, "rib", P)
    glow_ring("cyan", 0.05, 0.18, 1.095, 16)
    glow("cyan", (0, 0, 0.64), (1.02, 1.60, 0.015))
    col_box((0, 0, 0.5), (1.62, 2.28, 1.0))


def prop_bar() -> None:
    """Ten-Forward Space Hilton Bar: curved-end cream/burgundy counter + suspended cherry/warm-cove canopy."""
    # Curved/chamfered bar base + tufted burgundy front bolsters
    extrude([(-0.34, 0), (0.26, 0), (0.26, 0.14), (0.36, 0.20), (0.36, 0.92), (0.44, 1.06), (-0.42, 1.06), (-0.42, 0.12), (-0.34, 0.10)],
            -1.60, 1.60, "cream")
    for sx in (-1.60, 1.60):
        cyl((sx, -0.02, 0.53), 0.40, 1.06, "cream", 12, P, bev=0.03)
        cyl((sx, -0.02, 1.10), 0.52, 0.07, None, 14, WOOD, bev=0.02)
    for i in range(5):
        pillow((-1.3 + i * 0.65, 0.38, 0.56), (0.58, 0.56, 0.06), "burgundy", 0.025, 2, 2, rx=-PI / 2, r=0.05)
    box((0, -0.02, 1.10), (3.25, 1.04, 0.07), None, 0.03, WOOD)
    box((0, -0.02, 1.055), (3.35, 0.94, 0.03), "brass", 0.008, GLOSS)
    tube([(-1.65, 0.52, 0.20), (1.65, 0.52, 0.20)], 0.025, "brass", 8, GLOSS)
    glow("warm", (0, 0.42, 0.985), (3.3, 0.02, 0.03))
    # Illuminated Ten-Forward bottle & glassware display tray + colorful Aldebaran/ Saurian bottles
    box((0, -0.24, 1.15), (2.20, 0.24, 0.04), "black", 0.01, GLOSS)
    glow("cyan", (0, -0.24, 1.172), (2.06, 0.16, 0.008))
    for x, c, bh in ((-0.92, "green", 0.30), (-0.68, "teal_lt", 0.27), (-0.44, "brass", 0.24),
                     (0.42, "burgundy", 0.28), (0.68, "bluecase", 0.31), (0.92, "orange", 0.25)):
        bottle(x, -0.24, 1.175, c, h=bh)
    # Overhead suspended Ten-Forward cherry-wood & frosted warm-light canopy soffit (supported on slender end brass columns)
    for sx in (-1.48, 1.48):
        cyl((sx, -0.24, 1.82), 0.028, 1.38, "brass", 8, GLOSS)
    box((0, -0.04, 2.52), (3.55, 0.98, 0.12), None, 0.025, WOOD)
    box((0, -0.04, 2.61), (3.35, 0.82, 0.08), "rib", 0.015)
    glow("warm", (0, -0.04, 2.452), (3.25, 0.72, 0.016))
    col_box((0, 0, 0.57), (3.68, 1.00, 1.14))
    for x in (-1.20, -0.40, 0.40, 1.20):
        with at(x, 0.94, 0):
            lathe([(0, 0), (0.20, 0), (0.20, 0.02), (0.05, 0.06), (0.04, 0.62), (0.10, 0.66)], 10, "chrome", GLOSS)
            lathe([(0.10, 0.64), (0.21, 0.66), (0.22, 0.70), (0.21, 0.74), (0.12, 0.765), (0, 0.77)], 12, "burgundy")
            col_cyl((0, 0, 0.36), 0.20, 0.72, 8)


def prop_cocktail_table() -> None:
    """Intimate Ten-Forward panoramic window cocktail table + warm table lamp + 2 low lounge armchairs."""
    # Pedestal cocktail table
    lathe([(0, 0), (0.26, 0), (0.24, 0.03), (0.07, 0.08), (0.06, 0.64), (0.18, 0.70)], 12, "chrome", GLOSS)
    cyl((0, 0, 0.72), 0.48, 0.045, None, 18, WOOD, bev=0.015)
    cyl((0, 0, 0.748), 0.36, 0.014, "black", 18, GLOSS, bev=0.004)
    # Iconic glowing Ten-Forward mushroom table lamp at center
    lathe_at((0, 0, 0.755), [(0, 0), (0.06, 0), (0.025, 0.03), (0.02, 0.16)], 10, "brass", GLOSS)
    lathe_at((0, 0, 0.90), [(0.12, 0), (0.10, 0.07), (0.0, 0.09)], 14, "cream", P)
    glow_ring("warm", 0.01, 0.11, 0.895, 12)
    col_cyl((0, 0, 0.38), 0.48, 0.76, 10)
    for sx, yaw in ((-0.74, -PI * 0.42), (0.74, PI * 0.42)):
        with at(sx, -0.06, 0, rz=yaw):
            chair("burgundy", "champagne", head=False, arms=True, base="chrome")
            col_cyl((0, 0, 0.42), 0.26, 0.84, 8)


def prop_galley_wall() -> None:
    box((0, 0.28, 1.35), (3.4, 0.50, 2.30), "wall2", 0.04)
    for x in (-0.70, 0.70):
        box((x, 0.535, 1.52), (1.06, 0.06, 0.92), "rib_dk", 0.03)
        box((x, 0.56, 1.46), (0.84, 0.04, 0.66), "black", 0.02, GLOSS)
        decal("galley", (x, 0.582, 1.48), 0.56, 0.56)
        glow("cyan", (x, 0.585, 1.78), (0.68, 0.01, 0.03))
        box((x, 0.68, 1.12), (0.82, 0.26, 0.03), "steel_lt", 0.014, GLOSS)
        decal("keysC", (x, 0.584, 1.235), 0.60, 0.07)
    box((0, 0.56, 0.56), (3.3, 0.14, 0.60), "cream", 0.03)
    box((0, 0.50, 0.90), (3.45, 0.34, 0.05), None, 0.015, WOOD)
    box((0, 0.56, 2.66), (3.0, 0.10, 0.36), "rib_dk", 0.03)
    box((0, 0.612, 2.66), (2.7, 0.02, 0.28), "black", 0.006, GLOSS)
    decal("sign_galley", (0, 0.628, 2.66), 2.2, 0.26)
    glow("warm", (0, 0.50, 2.452), (3.0, 0.12, 0.015))
    col_box((0, 0.35, 1.4), (3.45, 0.80, 2.8))


def prop_sofa(length: float = 2.6) -> None:
    n = max(2, int(round(length / 0.95)))
    cw = (length - 0.16) / n
    box((0, 0, 0.14), (length, 0.96, 0.20), "rib_dk", 0.03)
    glow("soft", (0, 0.485, 0.06), (length - 0.2, 0.01, 0.02))
    for i in range(n):
        x = -length * 0.5 + 0.08 + cw * (i + 0.5)
        pillow((x, 0.06, 0.33), (cw - 0.03, 0.82, 0.20), "teal", 0.035, 3, 3, mat=PADM, r=0.07)
        pillow((x, -0.34, 0.66), (cw - 0.03, 0.50, 0.18), "teal", 0.035, 3, 3, rx=-PI / 2 + 0.16, mat=PADM, r=0.07)
    for s in (-1, 1):
        box((s * (length * 0.5 + 0.06), -0.02, 0.36), (0.14, 0.98, 0.60), "rib", 0.05)
        box((s * (length * 0.5 + 0.06), -0.02, 0.67), (0.16, 0.86, 0.04), None, 0.012, WOOD)
    col_box((0, 0, 0.38), (length + 0.16, 1.0, 0.76))


def prop_ops_table() -> None:
    lathe([(0.48, 0), (0.48, 0.05), (0.28, 0.14), (0.20, 0.40), (0.24, 0.66), (0.44, 0.78)], 14, "graphite", P, sx=1.0, sy=1.4)
    w, h = 0.66, 1.04
    pr = [(-w, -h + 0.28), (-w + 0.28, -h), (w - 0.28, -h), (w, -h + 0.28), (w, h - 0.28), (w - 0.28, h), (-w + 0.28, h), (-w, h - 0.28)]
    def slab(k: float, z0_: float, z1_: float, col: str | None, mat: str) -> None:
        q = [(x * k, y * k) for x, y in pr]
        v = [(x, y, z0_) for x, y in q] + [(x, y, z1_) for x, y in q]
        emit(mat, v, [(i, (i + 1) % 8, (i + 1) % 8 + 8, i + 8) for i in range(8)] + [tuple(range(8, 16)), tuple(range(8))[::-1]], col=col)
    slab(1.0, 0.78, 0.85, None, WOOD)
    slab(0.94, 0.85, 0.87, "brass", GLOSS)
    slab(0.90, 0.86, 0.88, "black", GLOSS)
    flat("nav", (0.0, 0.42, 0.884), 0.90, 0.45, "screen", 0.0, 1)
    flat("chart", (0.0, -0.42, 0.884), 0.90, 0.45, "screen", PI, 1)
    flat("table", (0.0, 0.0, 0.884), 0.94, 0.20, "screen", 0.0, 1)
    col_box((0, 0, 0.44), (1.32, 2.08, 0.88))


def prop_biobed() -> None:
    extrude([(-1.05, 0), (1.05, 0), (1.05, 0.10), (0.80, 0.16), (0.74, 0.46), (1.12, 0.58),
             (1.12, 0.68), (-1.12, 0.68), (-1.12, 0.58), (-0.74, 0.46), (-0.80, 0.16), (-1.05, 0.10)], -0.46, 0.46, "rib")
    box((0, 0, 0.68), (1.10, 2.28, 0.06), "wall", 0.025)
    pillow((0, -0.02, 0.76), (0.98, 2.12, 0.13), "sheet", 0.02, 3, 4, r=0.07)
    pillow((0, -0.82, 0.87), (0.62, 0.36, 0.12), "sheet", 0.03, 2, 2, r=0.08)
    pillow((0, 0.46, 0.80), (1.02, 1.10, 0.10), "blanket", 0.02, 3, 3, r=0.06)
    for s in (-1, 1):
        tube([(s * 0.56, -0.4, 0.70), (s * 0.60, -0.4, 0.92), (s * 0.60, 0.30, 0.92), (s * 0.56, 0.30, 0.70)], 0.018, "steel_lt", 6, GLOSS)
    glow("cyan", (0, 1.135, 0.62), (0.8, 0.02, 0.04))
    # Scanner headboard & overhead arm
    with at(0, -1.32, 0):
        box((0, 0.14, 1.30), (1.6, 0.24, 1.9), "rib", 0.04)
        box((0, 0.27, 1.64), (1.42, 0.04, 0.80), "black", 0.02, GLOSS)
        decal("bio", (-0.34, 0.294, 1.64), 0.64, 0.64)
        decal("systems", (0.36, 0.294, 1.76), 0.64, 0.32)
        decal("keysB", (0.36, 0.294, 1.44), 0.64, 0.14)
        box((0, 0.25, 2.52), (1.6, 0.08, 0.30), "black", 0.015, GLOSS)
        decal("sign_med", (0, 0.294, 2.52), 1.4, 0.20)
        tube([(0, 0.24, 2.22)] + arc((0, 0.65, 2.30), (0, 1.1, 2.36), (0, 1.2, 2.08), 4), 0.05, "steel_lt", 8, GLOSS)
        lathe_at((0, 1.2, 1.92), [(0, 0.20), (0.10, 0.18), (0.28, 0.08), (0.32, 0), (0.26, -0.02)], 14, "wall")
        with at(0, 1.2, 1.91, rx=PI):
            glow_ring("white", 0.001, 0.26, 0, 14)
    col_box((0, -0.15, 0.45), (1.15, 2.6, 0.90))


def prop_med_cabinet() -> None:
    box((0, 0.12, 1.25), (2.0, 0.48, 2.35), "wall2", 0.04)
    box((0, 0.37, 0.48), (1.88, 0.04, 0.72), "wall", 0.015)
    box((0, 0.40, 0.92), (2.0, 0.20, 0.05), "steel_lt", 0.012, GLOSS)
    box((-0.44, 0.365, 1.60), (0.94, 0.03, 0.92), "black", 0.015, GLOSS)
    decal("bio", (-0.44, 0.384, 1.62), 0.76, 0.76)
    box((0.48, 0.28, 1.60), (0.88, 0.18, 0.94), "black2", 0.015)
    for k, zz in enumerate((1.16, 1.48, 1.80)):
        box((0.48, 0.38, zz), (0.82, 0.14, 0.02), "steel_lt", 0.004, GLOSS)
        for i in range(5):
            bottle(0.18 + i * 0.14, 0.40, zz + 0.012, ("white", "green", "red", "bluecase", "brass")[(i + k) % 5], 0.15, 0.034)
    decal("aid", (0.0, 0.37, 2.22), 0.20, 0.20, "detail")
    col_box((0, 0.15, 1.25), (2.0, 0.56, 2.4))


def prop_bunk_unit(doubles: bool = True, sign_name: str = "sign_bunk") -> None:
    X, Y, H = 1.45, 2.45, 2.80
    box((0.65, 0, H / 2), (0.14, Y, H), "wall", 0.02)
    for s in (-1, 1):
        box((0, s * (Y / 2 - 0.06), H / 2), (X, 0.12, H), "wall", 0.03)
        box((-0.71, s * (Y / 2 - 0.06), H / 2), (0.08, 0.18, H), "rib", 0.03)
    levels = ((0.14, 0.28), (1.42, 0.14), (H - 0.08, 0.16)) if doubles else ((0.14, 0.28), (H - 0.08, 0.16))
    for zz, t in levels:
        box((0, 0, zz), (X, Y - 0.2, t), "wall2", 0.02)
        box((-0.72, 0, zz), (0.06, Y - 0.2, t + 0.02), "rib", 0.02)
    bunk_zs = (0.28, 1.49) if doubles else (0.28,)
    for zz in bunk_zs:
        pillow((-0.02, 0, zz + 0.09), (1.28, 2.18, 0.16), "sheet", 0.02, 3, 4, r=0.07)
        pillow((0.02, -0.82, zz + 0.22), (0.80, 0.38, 0.14), "sheet", 0.04, 2, 2, r=0.08)
        pillow((-0.02, 0.32, zz + 0.15), (1.30, 1.50, 0.12), "blanket", 0.02, 3, 3, r=0.06)
        box((0.55, -0.2, zz + 0.88), (0.06, 1.4, 0.10), "rib_dk", 0.015)
        glow("warm", (0.52, -0.2, zz + 0.825), (0.02, 1.3, 0.04))
        for k in range(4):
            box((-0.65 + 0.016 * (k % 2), -1.06 + k * 0.075, zz + 0.56), (0.05, 0.07, 1.00), "burgundy", 0.02)
    if doubles:
        for k in range(5):
            tube([(-0.79, 0.80, 0.42 + k * 0.28), (-0.79, 1.06, 0.42 + k * 0.28)], 0.016, "steel_lt", 6, GLOSS)
        for y in (0.80, 1.06):
            tube([(-0.74, y, 0.34), (-0.79, y, 0.38), (-0.79, y, 1.62), (-0.74, y, 1.66)], 0.018, "steel_lt", 6, GLOSS)
    with at(-0.76, 0, H + 0.20, rz=PI / 2):
        box((0, -0.10, 0), (2.0, 0.18, 0.36), "rib_dk", 0.03)
        box((0, -0.005, 0), (1.8, 0.02, 0.26), "black", 0.006, GLOSS)
        decal(sign_name, (0, 0.012, 0), 1.6, 0.22)
    col_box((0.02, 0, 1.5), (X, Y, 3.0))


def prop_captain_desk() -> None:
    for s in (-1, 1):
        box((s * 0.56, 0, 0.39), (0.44, 0.74, 0.76), None, 0.025, WOOD)
        for k in range(3):
            box((s * 0.56, -0.375, 0.20 + k * 0.24), (0.36, 0.02, 0.20), None, 0.01, WOOD)
            box((s * 0.56, -0.395, 0.22 + k * 0.24), (0.14, 0.02, 0.02), "brass", 0.004, GLOSS)
    box((0, 0.28, 0.42), (0.70, 0.05, 0.62), None, 0.01, WOOD)
    box((0, 0, 0.81), (1.72, 0.92, 0.07), None, 0.03, WOOD)
    box((0, 0, 0.85), (1.24, 0.54, 0.012), "green", 0)
    with at(0.08, 0.20, 0.85, rz=PI):
        box((0, 0, 0.02), (0.32, 0.18, 0.03), "graphite", 0.01)
        box((0, 0, 0.10), (0.06, 0.05, 0.16), "steel_lt", 0.01, GLOSS)
        screen_on("chart", (0, 0.04, 0.34), 0.62, 0.31, -0.14)
    with at(0.08, -0.16, 0.862):
        box((0, 0, 0.006), (0.50, 0.18, 0.02), "black", 0.006, GLOSS)
        flat("keysA", (0, 0, 0.018), 0.46, 0.14, "screen", 0, 1)
    # Banker's lamp
    lathe_at((-0.62, 0.16, 0.845), [(0, 0), (0.09, 0), (0.08, 0.02), (0.02, 0.04), (0.02, 0.34)], 10, "brass", GLOSS)
    lathe_at((-0.62, 0.16, 1.14), [(0.15, 0), (0.08, 0.14), (0.0, 0.15)], 12, "green")
    with at(-0.62, 0.16, 1.145, rx=PI):
        glow_ring("warm", 0.001, 0.13, 0, 12)
    col_box((0, 0, 0.42), (1.72, 0.92, 0.86))


def prop_head_unit() -> None:
    """Smooth v2 Crew Head: vanity sink + backlit mirror + privacy stall divider + chrome fixture."""
    # Vanity counter & basin
    box((-0.42, 0, 0.42), (0.76, 0.52, 0.82), "wall2", 0.025)
    box((-0.42, 0, 0.85), (0.80, 0.56, 0.05), "steel_lt", 0.015, GLOSS)
    lathe_at((-0.42, 0.02, 0.86), [(0.19, 0.0), (0.20, 0.05), (0.16, 0.05), (0.14, -0.02), (0.0, -0.02)], 14, "white", GLOSS)
    tube([(-0.42, -0.18, 0.87), (-0.42, -0.18, 1.02), (-0.42, -0.06, 1.02)], 0.016, "chrome", 6, GLOSS)
    # Mirror cabinet
    box((-0.42, -0.22, 1.48), (0.72, 0.05, 0.74), "graphite", 0.015)
    box((-0.42, -0.19, 1.48), (0.64, 0.02, 0.66), "steel_lt", 0.01, GLOSS)
    glow("white", (-0.42, -0.18, 1.88), (0.62, 0.04, 0.03))
    # Privacy stall partition + lathed commode
    box((0.06, 0.05, 1.15), (0.06, 1.05, 2.15), "wall", 0.02)
    with at(0.52, -0.08, 0):
        lathe([(0.0, 0.0), (0.16, 0.0), (0.12, 0.16), (0.19, 0.36), (0.22, 0.44), (0.22, 0.48), (0.0, 0.48)], 12, "white", GLOSS)
        box((0, -0.18, 0.62), (0.36, 0.16, 0.38), "white", 0.025, GLOSS)
        box((0.20, 0.0, 0.64), (0.04, 0.04, 0.025), "chrome", 0.004, GLOSS)
    box((0, -0.26, 2.52), (1.3, 0.05, 0.24), "black", 0.01, GLOSS)
    decal("sign_head", (0, -0.23, 2.52), 1.1, 0.18)
    col_box((-0.42, 0, 0.45), (0.80, 0.56, 0.90))
    col_box((0.52, -0.08, 0.40), (0.50, 0.65, 0.80))


def prop_shower_unit() -> None:
    """Smooth v2 Shower Booth using TNG_Partition_Glass (never TNG_Glass)."""
    box((0, 0, 0.06), (1.10, 1.10, 0.12), "tile_lt", 0.02)
    box((0, 0, 0.125), (0.24, 0.24, 0.015), "steel_lt", 0.004, GLOSS)
    for sx in (-0.52, 0.52):
        box((sx, 0, 1.16), (0.05, 1.06, 2.20), "chrome", 0.01, GLOSS)
    # Framed rear & one side in partition glass
    for p_v in (
        [(-0.48, -0.50, 0.14), (0.48, -0.50, 0.14), (0.48, -0.50, 2.15), (-0.48, -0.50, 2.15)],
        [(-0.50, -0.48, 0.14), (-0.50, 0.48, 0.14), (-0.50, 0.48, 2.15), (-0.50, -0.48, 2.15)],
    ):
        emit(PART_GLASS, p_v, [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
    tube([(0.0, -0.44, 0.85), (0.0, -0.44, 2.02), (0.0, -0.18, 2.02)], 0.018, "chrome", 8, GLOSS)
    lathe_at((0.0, -0.18, 1.94), [(0.02, 0.08), (0.09, 0.02), (0.09, 0.0), (0.0, 0.0)], 12, "chrome", GLOSS)
    col_box((-0.52, 0, 1.1), (0.08, 1.06, 2.2))
    col_box((0, -0.52, 1.1), (1.06, 0.08, 2.2))


def prop_lab_bench() -> None:
    """Science / Astrometrics / Hydroponics smooth v2 workstation + glowing specimen holo-tank."""
    box((0, 0, 0.44), (2.0, 0.72, 0.86), "rib", 0.025)
    box((0, 0, 0.89), (2.10, 0.80, 0.05), "black", 0.015, GLOSS)
    flat("bio", (-0.50, -0.04, 0.92), 0.72, 0.36, "screen", 0, 1)
    flat("keysB", (0.42, -0.06, 0.92), 0.78, 0.20, "screen", 0, 1)
    # Containment holo-tank using TNG_Partition_Glass
    with at(0.62, 0.12, 0.92):
        lathe([(0, 0), (0.18, 0), (0.18, 0.08), (0.14, 0.10)], 14, "graphite", P)
        lathe([(0.14, 0.10), (0.14, 0.62)], 14, None, PART_GLASS, smooth=True)
        glow("cyan", (0, 0, 0.36), (0.08, 0.08, 0.44))
        lathe([(0.14, 0.62), (0.18, 0.64), (0.18, 0.70), (0.0, 0.70)], 14, "graphite", P)
    box((0, 0.30, 1.62), (1.9, 0.06, 0.90), "rib_dk", 0.02)
    screen_on("systems", (-0.42, 0.25, 1.62), 0.88, 0.44)
    col_box((0, 0, 0.46), (2.10, 0.80, 0.92))


def prop_shuttle_bay(w_m: float = 6.5, d_m: float = 4.6) -> None:
    """2-deck Shuttle Bay dressing: unobstructed hazard pad, ceiling-hung crane gantry & sleek Coalition Type-6/Ares Shuttlepod."""
    pw = min(w_m - 1.0, 5.4)
    pd = min(d_m - 1.0, 3.6)
    # Deck hazard landing perimeter + recessed pad guide lights (zero floor-piercing pillars!)
    for sy in (-pd * 0.45, pd * 0.45):
        flat("hazard", (0, sy, 0.022), pw, 0.16, "detail", 0, max(2, int(round(pw / 0.8))))
    for sx in (-pw * 0.48, pw * 0.48):
        flat("hazard", (sx, 0, 0.022), pd * 0.9, 0.16, "detail", PI * 0.5, max(2, int(round(pd / 0.8))))
    for sx in (-pw * 0.42, 0.0, pw * 0.42):
        for sy in (-pd * 0.40, pd * 0.40):
            glow("amber", (sx, sy, 0.016), (0.18, 0.06, 0.012))

    # Overhead crane gantry suspended from upper atrium ceiling (Z = 5.6..7.28m — completely clear of floor!)
    for sx in (-pw * 0.44, pw * 0.44):
        box((sx, 0, 6.55), (0.18, 0.24, 1.45), "rib_dk", 0.02)
        box((sx, 0, 5.82), (0.22, 1.65, 0.16), "graphite", 0.02)
    box((0, 0, 5.95), (pw * 0.96, 0.26, 0.24), "hazard", 0.025)
    box((0, 0, 5.70), (0.62, 0.44, 0.24), "graphite", 0.02)
    glow("amber", (0, -0.23, 5.70), (0.40, 0.012, 0.06))

    # Sleek Coalition Type-6 / Ares Shuttlepod parked in center of pad (+X = nose, ±Y = outboard nacelles)
    with at(0, 0, 0.02):
        for sy in (-0.62, 0.62):
            box((-0.05, sy, 0.08), (2.15, 0.13, 0.14), "graphite", 0.02)
        # Sculpted tapered TNG/Coalition ceramic shuttle hull (extrude profile is (y,z), so rotate -90 deg around Z so nose = +X!)
        with at(0, 0, 0, rz=-PI * 0.5):
            extrude([
                (-1.38, 0.20), (1.18, 0.18), (1.52, 0.36), (1.44, 0.58),
                (0.95, 1.06), (0.42, 1.24), (-0.98, 1.22), (-1.36, 0.86), (-1.44, 0.48),
            ], -0.66, 0.66, "white")
        # Matte-graphite nose bumper, dorsal radiator louver hump & crimson livery pinstripe
        box((1.42, 0, 0.44), (0.28, 1.18, 0.26), "graphite", 0.03)
        box((-0.62, 0, 1.26), (0.98, 0.62, 0.12), "graphite", 0.02)
        box((0.05, 0, 1.255), (2.10, 0.12, 0.03), "red", 0.008)
        # Recessed wraparound dark-tinted cockpit visor + glowing interior LCARS flight console
        with at(1.06, 0, 0.84, ry=0.46):
            box((0, 0, 0), (0.10, 1.08, 0.54), "graphite", 0.015)
            box((0.045, 0, 0), (0.04, 0.98, 0.44), None, 0.01, PART_GLASS)
        glow("cyan", (0.86, 0, 0.72), (0.18, 0.62, 0.06))
        # Recessed aft impulse grille
        box((-1.40, 0, 0.66), (0.12, 0.88, 0.36), "graphite", 0.02)
        glow("amber", (-1.465, 0, 0.66), (0.016, 0.72, 0.18))
        # Canted outboard Alcubierre/Warp Nacelles on swept pylons with crimson Bussard domes & cyan warp grilles
        for sy in (-1.0, 1.0):
            box((-0.18, sy * 0.72, 0.46), (1.10, 0.26, 0.12), "rib_dk", 0.02, rx=sy * 0.18)
            ny = sy * 0.88
            box((-0.10, ny, 0.52), (2.10, 0.30, 0.30), "white", 0.05)
            box((-0.15, ny + sy * 0.152, 0.52), (1.42, 0.02, 0.11), "graphite", 0.004)
            glow("cyan", (-0.15, ny + sy * 0.164, 0.52), (1.28, 0.008, 0.065))
            # Crimson Bussard collector nose cap + aft cyan nozzle
            cyl((0.98, ny, 0.52), 0.14, 0.18, "red", 12, GLOSS, axis="x", bev=0.04)
            glow("red", (1.075, ny, 0.52), (0.016, 0.16, 0.16))
            cyl((-1.18, ny, 0.52), 0.13, 0.12, "graphite", 12, P, axis="x", bev=0.02)
            glow("cyan", (-1.245, ny, 0.52), (0.016, 0.16, 0.16))
        col_box((0.05, 0, 0.65), (2.9, 1.95, 1.30))


def prop_airlock_wall(z0: float, x_wall: float, y_center: float = 0.0, inward_sign: float = -1.0) -> None:
    """Heavy v2 Starboard Boarding Airlock bulkhead trim framing the Berth A-1 sliding doors."""
    rz = PI * 0.5 if inward_sign < 0 else -PI * 0.5
    with at(x_wall, y_center, z0, rz=rz):
        for s in (-1, 1):
            extrude([(-0.14, 0), (0.38, 0), (0.38, 0.24), (0.30, 0.34), (0.30, 2.30), (0.38, 2.42), (0.38, WALL_H), (-0.14, WALL_H)],
                    *sorted((s * 1.12, s * 1.56)), "rib")
            glow("amber", (s * 1.125, 0.20, 1.20), (0.02, 0.05, 1.9))
            grab((s * 1.32, 0.34, 1.85), "orange", 0.44)
        extrude([(-0.14, 2.66), (0.30, 2.66), (0.38, 2.74), (0.48, 2.84), (0.48, 3.20 + HDZ), (0.38, 3.34 + HDZ), (0.38, WALL_H), (-0.14, WALL_H)],
                -1.56, 1.56, "rib")
        box((0, 0.485, 2.97), (2.3, 0.03, 0.22), "black", 0.012, GLOSS)
        decal("sign_airlock", (0, 0.505, 2.97), 1.6, 0.20)
        flat("hazard", (0, 0.55, 0.030), 2.2, 0.18, "detail", 0, 4)
        glow("red", (-0.90, 0.44, 2.72), (0.14, 0.04, 0.05))
        glow("green", (0.90, 0.44, 2.72), (0.14, 0.04, 0.05))
        screen_on("warn", (1.32, 0.38, 1.38), 0.22, 0.18)


def prop_bridge_command(z0: float, chair_xy: tuple[float, float] = (-0.5, 0.58),
                        d_center_y: float = 0.0,
                        aft_banks: list[tuple[float, float, float, str, str]] | None = None) -> None:
    """
    Full pre-block-kit v2 TNG Command Bridge assembly positioned cleanly on Bridge deck:
    - Raised octagonal dais & Captain's Chair at `chair_xy` facing Fore (+Y Blender = -Z Godot)
    - Compact curved walnut/brass horseshoe tactical rail wrapping aft of dais
    - Twin angled Helm & Ops desks forward at (chair_x +- 0.84, chair_y + 1.38)
    - Center holographic projector at (chair_x, chair_y + 1.22) -> matches bridge_anchor.starmap_pos!
    - Aft curved LCARS banks & overhead round command luminaire
    """
    cx, cy = chair_xy
    # Grand Elliptical Enterprise-D Skylight Dome above the bridge
    with at(cx, cy + 0.35, z0 + WALL_H - 0.015):
        lathe([(2.25, 0), (2.25, -0.10), (2.02, -0.16), (1.88, -0.02)], 32, "rib", P, sx=1.18, sy=0.92)
        with at(0, 0, 0):
            lathe([(1.86, -0.02), (1.86, -0.08), (1.76, -0.10), (1.72, -0.02)], 32, None, WOOD, sx=1.18, sy=0.92)
        glow_ring_down("warm", 1.18, 1.72, -0.025, 32)
        lathe([(1.16, 0), (1.16, -0.10), (0.98, -0.12), (0.94, -0.02)], 28, "rib", P, sx=1.12, sy=0.92)
        glow_ring_down("warm", 0.34, 0.92, -0.03, 24)
        lathe([(0.34, 0), (0.34, -0.08), (0.0, -0.08)], 20, "champagne", P)

    # Aft bridge LCARS banks
    banks = aft_banks if aft_banks is not None else [
        (-1.85, cy - 1.68, 0.0, "systems_14", "keysA"),
        (1.45, cy - 1.68, 0.0, "nav", "keysB"),
    ]
    for bx, by, rot, scr, ky in banks:
        with at(bx, by, z0, rz=math.radians(rot)):
            console(1.15, scr, ky, 2.05)

    with at(cx, cy, z0):
        # Raised octagonal dais (low step up 0.06 m)
        pr = lambda w, h, c: [(-w, -h + c), (-w + c, -h), (w - c, -h), (w, -h + c), (w, h - c), (w - c, h), (-w + c, h), (-w, h - c)]
        pa, pb, pc = pr(1.12, 0.96, 0.36), pr(1.06, 0.90, 0.34), pr(1.00, 0.84, 0.32)
        for p_a, p_b, z_0, z_1, c_n, m_n in ((pa, pb, 0.01, 0.05, "graphite", P), (pb, pc, 0.05, 0.07, "steel_lt", GLOSS)):
            vv = [(x, y, z_0) for x, y in p_a] + [(x, y, z_1) for x, y in p_b]
            emit(m_n, vv, [(i, (i + 1) % 8, (i + 1) % 8 + 8, i + 8) for i in range(8)], col=c_n)
        vv_top = [(x, y, 0.07) for x, y in pc] + [(0, 0, 0.07)]
        emit(CARPET_CRIMSON, vv_top, [(i, (i + 1) % 8, 8) for i in range(8)])
        col_prism(pr(1.08, 0.92, 0.35), -0.10, 0.06)  # local: already inside at(cx, cy, z0)

        # Command Chair at local (0, 0, 0.07) facing +Y + XO & Counselor side chairs tucked cleanly inside dais arc
        with at(0, 0, 0.07):
            lathe([(0, 0), (0.40, 0), (0.36, 0.06), (0.18, 0.10), (0.14, 0.28), (0.22, 0.32)], 16, "rib_dk", P)
            glow_ring("warm", 0.365, 0.395, 0.044, 16)
            box((0, 0.02, 0.36), (0.74, 0.68, 0.10), "champagne", 0.04)
            pillow((0, 0.04, 0.45), (0.58, 0.62, 0.12), "burgundy", 0.03, 3, 3, r=0.07)
            with at(0, -0.30, 0.42, rx=-0.14):
                extrude([(-0.09, -0.06), (0, -0.06), (0, 0.72), (-0.04, 0.78), (-0.10, 0.68), (-0.12, 0.30)], -0.35, 0.35, "champagne")
                pillow((0, 0.03, 0.22), (0.56, 0.36, 0.11), "burgundy", 0.035, 3, 2, rx=-PI / 2, r=0.06)
                pillow((0, 0.03, 0.56), (0.56, 0.32, 0.11), "burgundy", 0.035, 3, 2, rx=-PI / 2, r=0.06)
                box((0, -0.125, 0.34), (0.46, 0.03, 0.44), "rib_dk", 0.02)
                glow("amber", (0, -0.143, 0.34), (0.18, 0.012, 0.03))
            for s in (-1, 1):
                extrude([(-0.28, 0.34), (0.32, 0.34), (0.36, 0.52), (0.38, 0.62), (0.32, 0.66), (-0.26, 0.64), (-0.30, 0.56)],
                        *sorted((s * 0.33, s * 0.48)), "champagne")
                box((s * 0.40, -0.04, 0.665), (0.14, 0.42, 0.04), None, 0.015, WOOD)
                decal("keysC", (s * 0.40, 0.10, 0.688), 0.10, 0.16, "screen")
            col_cyl((0, 0, 0.5), 0.44, 1.0, 10)
            # XO & Counselor low-profile contoured TNG side seats (tucking cleanly below the cherry horseshoe crest!)
            for s_xo in (-1, 1):
                with at(s_xo * 0.72, -0.04, 0.0, rz=-s_xo * 0.16):
                    lathe([(0, 0), (0.24, 0), (0.22, 0.03), (0.06, 0.08), (0.05, 0.34), (0.14, 0.38)], 10, "chrome", GLOSS)
                    pillow((0, 0.02, 0.44), (0.46, 0.46, 0.09), "mauve" if s_xo < 0 else "burgundy", 0.025, 2, 2, r=0.05)
                    with at(0, -0.20, 0.44, rx=-0.12):
                        box((0, -0.03, 0.18), (0.42, 0.04, 0.36), "champagne", 0.015)
                        pillow((0, 0.02, 0.18), (0.40, 0.32, 0.08), "mauve" if s_xo < 0 else "burgundy", 0.025, 2, 2, rx=-PI / 2, r=0.05)

        # Smooth 24-seg Enterprise-D Cherry-Wood Horseshoe Tactical Arch (with flush aft-facing LCARS tactical strip!)
        R = 1.18
        n = 24
        a0, a1 = math.radians(194), math.radians(346)
        pts = [(R * 1.14 * math.cos(a0 + (a1 - a0) * i / n), -0.05 + R * 0.86 * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]
        def sweep(prof: list[tuple[float, float]], col: str | None, mat: str = P, sm: bool = True) -> None:
            v, f = [], []
            m = len(prof)
            for x, y in pts:
                nrm = Vector((x / 1.14, (y + 0.05) / 0.86)).normalized()
                v += [(x + nrm.x * o, y + nrm.y * o, zz) for o, zz in prof]
            for i in range(n):
                for k in range(m):
                    k2 = (k + 1) % m
                    f.append((i * m + k, i * m + k2, (i + 1) * m + k2, (i + 1) * m + k))
            f += [tuple(range(m)), tuple(n * m + k for k in range(m))[::-1]]
            emit(mat, v, [q[::-1] for q in f], col=col, smooth=sm)
        # Sculpted canted sand/cream base + smooth sweeping honey-cherry wood arch crest
        sweep([(-0.09, 0.02), (0.09, 0.02), (0.10, 0.14), (0.08, 0.76), (0.12, 0.86), (-0.09, 0.86), (-0.07, 0.14)], "cream", P, sm=False)
        sweep([(-0.14, 0.85), (0.04, 0.85), (0.06, 0.96), (-0.02, 1.02), (-0.15, 0.98), (-0.17, 0.90)], None, WOOD, sm=False)
        sweep([(0.085, 0.12), (0.105, 0.12), (0.105, 0.16), (0.085, 0.16)], "brass", GLOSS, sm=False)
        # Flush Worf-style Tactical LCARS touch panels along the aft bevel of the horseshoe!
        for ti, scr_t in ((6, "keysA"), (11, "tactical"), (16, "keysB")):
            p_m = ((pts[ti][0] + pts[ti + 2][0]) * 0.5, (pts[ti][1] + pts[ti + 2][1]) * 0.5)
            dx_t, dy_t = pts[ti + 2][0] - pts[ti][0], pts[ti + 2][1] - pts[ti][1]
            nrm_t = Vector((p_m[0] / 1.14, (p_m[1] + 0.05) / 0.86)).normalized()
            with at(p_m[0] + nrm_t.x * 0.085, p_m[1] + nrm_t.y * 0.085, 0.905,
                    rz=math.atan2(dy_t, dx_t) + PI, rx=0.45):
                box((0, 0, -0.008), (0.34, 0.13, 0.016), "black", 0.004, GLOSS)
                flat(scr_t, (0, 0, 0.002), 0.30, 0.10, "screen", 0, 1)
        for i in range(0, n, 2):
            i2 = min(n, i + 2)
            x, y = (pts[i][0] + pts[i2][0]) * 0.5, (pts[i][1] + pts[i2][1]) * 0.5
            dx, dy = pts[i2][0] - pts[i][0], pts[i2][1] - pts[i][1]
            col_box((x, y, 0.52), (math.hypot(dx, dy) + 0.05, 0.20, 1.0), rz=math.atan2(dy, dx))

        # Twin angled Helm & Ops desks forward (straddling holographic projector at (0, 1.22))
        for s, scr, ky in ((-1, "chart", "keysB"), (1, "tactical", "keysA")):
            with at(s * 0.84, 1.38, 0, rz=s * 0.12):
                extrude([(0.36, 0), (0.40, 0.06), (0.40, 0.62), (0.36, 0.78), (0.30, 0.96), (0.18, 1.0),
                         (-0.34, 0.80), (-0.38, 0.74), (-0.32, 0.68), (0.10, 0.62), (0.14, 0.10), (0.10, 0)], -0.50, 0.50, "rib")
                box((0, 0.34, 0.985), (1.06, 0.11, 0.03), None, 0.012, WOOD)
                an = math.atan2(0.20, 0.60)
                with at(0, -0.08, 0.905, rx=an):
                    box((0, 0, 0), (0.96, 0.52, 0.03), "black", 0.01, GLOSS)
                    flat(scr if scr != "tactical" else "systems_14", (0, 0.09, 0.018), 0.54, 0.28, "screen", 0, 1)
                    flat(ky, (0, -0.16, 0.018), 0.88, 0.16, "screen", 0, 1)
                glow("soft", (0, 0.406, 0.075), (0.92, 0.012, 0.02))
                col_box((0, 0.10, 0.5), (1.08, 0.72, 1.0))
            with at(s * 0.84, 0.70, 0.02, rz=s * 0.08):
                chair("burgundy", "graphite", head=False, arms=False)
                col_cyl((0, -0.04, 0.45), 0.26, 0.9, 8)

        # Forward Holoprojector pedestal aligned to bridge_anchor.starmap_pos (y = +1.22 -> Godot -1.80!)
        with at(0, 1.22, 0):
            lathe([(0.18, 0), (0.18, 0.06), (0.12, 0.12), (0.10, 0.68), (0.16, 0.82), (0.16, 0.88), (0.14, 0.90)], 14, "graphite")
            glow_ring("cyan", 0.001, 0.13, 0.895, 14)
            lathe([(0.17, 0.82), (0.175, 0.85), (0.17, 0.88)], 14, "steel_lt", GLOSS)
            col_cyl((0, 0, 0.45), 0.18, 0.9, 8)


# ---------------------------------------------------------------- per-deck baking & GLB export
DIRS: list[tuple[float, float, float]] = []


def _init_dirs(n: int = 22) -> None:
    if DIRS:
        return
    g = (1.0 + 5.0 ** 0.5) / 2.0
    for i in range(n):
        u = (i + 0.5) / n
        r = math.sqrt(u)
        a = 2.0 * PI * i / g
        DIRS.append((r * math.cos(a), r * math.sin(a), math.sqrt(1.0 - u)))


def split_quad(vs: list[Any], f: tuple[int, ...], uv: list[Any], max_edge: float) -> tuple[list[Any], list[tuple[int, ...]], list[Any]] | None:
    if len(f) != 4:
        return None
    p = [vs[i] for i in f]
    nu = max(1, math.ceil(max((p[1] - p[0]).length, (p[2] - p[3]).length) / max_edge - 0.01))
    nv = max(1, math.ceil(max((p[3] - p[0]).length, (p[2] - p[1]).length) / max_edge - 0.01))
    if nu == 1 and nv == 1:
        return None
    V, UV, F = [], [], []
    for j in range(nv + 1):
        for i in range(nu + 1):
            s, t = i / nu, j / nv
            w = ((1 - s) * (1 - t), s * (1 - t), s * t, (1 - s) * t)
            V.append(sum((p[k] * w[k] for k in range(4)), Vector((0, 0, 0))))
            UV.append((sum(uv[k][0] * w[k] for k in range(4)), sum(uv[k][1] * w[k] for k in range(4))))
    for j in range(nv):
        for i in range(nu):
            F.append((j * (nu + 1) + i, j * (nu + 1) + i + 1, (j + 1) * (nu + 1) + i + 1, (j + 1) * (nu + 1) + i))
    return V, F, UV


def separate_deck(g_name: str, step: float = 0.0035, gap: float = 0.0034) -> int:
    if g_name not in G:
        return 0
    import preview_ship_interior_blender as pv  # type: ignore
    G[g_name] = [(m, list(v), [tuple(q) for q in f], list(u), sm, sh) for m, v, f, u, sm, sh in G[g_name]]
    moved = 0
    for _ in range(3):
        rows = pv.zfight({g_name: G[g_name]}, gap=gap, min_area=5e-5, ids=True)
        loose = lambda k: len(G[k[0]][k[1]][2]) == 1 and G[k[0]][k[1]][0] == P
        rows = [r for r in rows if r[4] or (abs(r[5]) < 0.001 and (loose(r[0]) or loose(r[1])))]
        if not rows:
            break
        area, over = {}, {}
        for a, b, da, db, same, dist in rows:
            area[a], area[b] = da, db
            if abs(dist) > 0.0008 and same:
                lo, hi = (a, b) if dist > 0 else (b, a)
            elif not same:
                lo, hi = (b, a) if loose(a) else (a, b)
            else:
                lo, hi = (a, b) if da >= db else (b, a)
            over.setdefault(hi, []).append((lo, same))
        layer = {}
        for f in sorted(area, key=lambda k: -area[k]):
            if f in over:
                layer[f] = min(3, 1 + max(layer.get(lo, 0) for lo, _ in over[f]))
        for (gg, pid, fi), l in layer.items():
            mat, vs, faces, uvs, sm, sh = G[gg][pid]
            if sm:
                continue
            n = face_n(vs, faces[fi]) * (step * l)
            k = len(vs)
            vs += [vs[i] + n for i in faces[fi]]
            faces[fi] = tuple(range(k, k + len(faces[fi])))
            moved += 1
    return moved


def _local_bvh_for_group(g_name: str) -> tuple[Any, list[bool]]:
    """Build BVH over target group + immediately adjacent decks + Spine for fast, accurate vertex AO."""
    related = {g_name, "Spine"}
    if g_name.startswith("Deck"):
        try:
            dn = int(g_name[4:])
            for adj in (dn - 1, dn + 1):
                if f"Deck{adj}" in G:
                    related.add(f"Deck{adj}")
        except ValueError:
            pass
    elif g_name == "Spine":
        for gg in G:
            related.add(gg)

    V, F, gl = [], [], []
    for gg in related:
        for mat, vs, faces, uvs, sm, sh in G.get(gg, []):
            if mat in (GLASS, PART_GLASS):
                continue
            k = len(V)
            V += vs
            F += [tuple(i + k for i in f) for f in faces]
            gl += [mat in (SCR, WARP_GLOW)] * len(faces)
    if not F:
        return None, []
    return BVHTree.FromPolygons(V, F, epsilon=0.0), gl


def _shade_vertex(bvh: Any, isglow: list[bool], o: Any, n: Any) -> tuple[float, float, float]:
    if bvh is None:
        return (0.96, 0.95, 0.93)
    t = n.orthogonal().normalized()
    b = n.cross(t)
    occ = 0.0
    R = 1.05
    for x, y, z in DIRS:
        h = bvh.ray_cast(o, t * x + b * y + n * z, R)
        if h[0] is None:
            continue
        if isglow[h[2]]:
            occ += 0.10 * (1.0 - h[3] / R)
        else:
            occ += (1.0 - h[3] / R) ** 0.85
    raw = max(0.0, min(1.0, 1.0 - occ / len(DIRS)))
    # Keep ceilings airy and bright, and give walls/floors warm Space Hilton soft bounce instead of dark cobalt crush
    lo = 0.78 if n.z < -0.45 else 0.54
    a = lo + (1.0 - lo) * (raw ** 0.95)
    return (a ** 0.95, a ** 0.99, a ** 1.04)


MATDEF = {
    P: ("ShipPalette", 0.55, 0.0),
    GLOSS: ("ShipPalette", 0.25, 0.35),
    DET: ("ShipDetail", 0.55, 0.0),
    SCR: ("ShipScreens", 0.35, 0.0),
}
FLATDEF = {
    "TNG_Slate_Pad": (0.24, 0.37, 0.46),
    "TNG_Wood_Walnut": (0.58, 0.33, 0.18),
    "TNG_Deck_Grate": (0.34, 0.36, 0.40),
    "TNG_Carpet_Teal": (0.17, 0.35, 0.43),
    "TNG_Carpet_Crimson": (0.42, 0.17, 0.22),
    "TNG_Carpet_Tan": (0.45, 0.38, 0.33),
    "TNG_Warp_Core_Glow": (0.28, 0.88, 1.0),
    "TNG_Glass": (0.20, 0.58, 0.82),
    "TNG_Partition_Glass": (0.24, 0.64, 0.82),
}


def export_mat(name: str) -> Any:
    m = bpy.data.materials.get(name)
    if m is not None:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    if name in MATDEF:
        f, ro, me = MATDEF[name]
        img_path = os.path.join(TEX, f + ".png")
        img = bpy.data.images.get(f)
        if img is not None:
            img.filepath = img_path
            img.reload()
        else:
            img = bpy.data.images.load(img_path)
            img.name = f
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = img
        nt.links.new(t.outputs[0], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = ro
        b.inputs["Metallic"].default_value = me
        if name == SCR:
            nt.links.new(t.outputs[0], b.inputs["Emission Color"])
            b.inputs["Emission Strength"].default_value = 1.0
    else:
        col = FLATDEF.get(name, (0.5, 0.5, 0.6))
        b.inputs["Base Color"].default_value = (*col, 1.0)
        if name in (GLASS, PART_GLASS):
            b.inputs["Alpha"].default_value = 0.28
        if name == WARP_GLOW:
            b.inputs["Emission Color"].default_value = (*col, 1.0)
            b.inputs["Emission Strength"].default_value = 2.0
    return m


def _drop_degenerate_corners(vs: list[Any], f: tuple[int, ...], uv: list[Any], smooth: bool) -> tuple[tuple[int, ...], list[Any]] | None:
    """Remove repeated corners (lathe profiles repeat points) and, on flat n-gons, corners lying on a straight
    rim, which the glTF fan triangulation turns into zero-area slivers. None if nothing with area is left."""
    keep = []
    n = len(f)
    for k in range(n):
        if (vs[f[k]] - vs[f[k - 1]]).length < 1e-6:
            continue
        keep.append(k)
    if not smooth and len(keep) > 4:
        changed = True
        while changed and len(keep) > 3:
            changed = False
            for j in range(len(keep)):
                a, b, c = vs[f[keep[j - 1]]], vs[f[keep[j]]], vs[f[keep[(j + 1) % len(keep)]]]
                if (b - a).cross(c - b).length < 1e-9:
                    keep.pop(j)
                    changed = True
                    break
    if len(keep) < 3:
        return None
    nf = tuple(f[k] for k in keep)
    a = vs[nf[0]]
    area = sum(((vs[nf[i]] - a).cross(vs[nf[i + 1]] - a)).length for i in range(1, len(nf) - 1))
    if area < 2e-9:
        return None
    return nf, [uv[k] for k in keep]


def clean_group(g: str, eps: float = 0.0015) -> dict[str, int]:
    """Geometric cleanup of one group before meshing (no visibility sampling, which removed visible faces once):
      - degenerate corners / zero-area faces,
      - faces pressed flat against an opposite-facing face over their whole area (two boxes touching),
      - flat faces lying fully inside a larger coplanar face of the same facing (flicker), lifted 2 mm."""
    if g not in G or os.environ.get("KIT_SKIP_CLEAN"):
        return {}
    stats = {"degenerate": 0, "hidden": 0, "lifted": 0}
    items = []
    for mat, vs, faces, uvs, sm, sh in G[g]:
        vs = list(vs)
        nf, nu = [], []
        for f, uv in zip(faces, uvs):
            r = _drop_degenerate_corners(vs, tuple(f), list(uv), sm)
            if r is None:
                stats["degenerate"] += 1
                continue
            nf.append(r[0])
            nu.append(r[1])
        items.append([mat, vs, nf, nu, sm, sh])

    # Flat list of every face for one BVH over the whole group.
    P, FL, ref = [], [], []
    for pi, (mat, vs, faces, uvs, sm, sh) in enumerate(items):
        base = len(P)
        P += vs
        for fi, f in enumerate(faces):
            FL.append(tuple(i + base for i in f))
            ref.append((pi, fi))
    if not FL:
        G[g] = [tuple(x) for x in items]
        return stats
    bvh = BVHTree.FromPolygons(P, FL, epsilon=0.0)
    norms = [face_n(P, f) for f in FL]
    see_through = (GLASS, PART_GLASS)

    convex_cache: dict[int, bool] = {}

    def convex(k: int) -> bool:
        if k not in convex_cache:
            f = FL[k]
            n = norms[k]
            m = len(f)
            convex_cache[k] = m == 3 or all(
                (P[f[(i + 1) % m]] - P[f[i]]).cross(P[f[(i + 2) % m]] - P[f[(i + 1) % m]]).dot(n) >= -1e-12 for i in range(m))
        return convex_cache[k]

    def cover(k: int, want: float) -> int | None:
        """A single convex face, within eps and facing `want`, that contains every corner of face k (hence all of
        it). Several faces each covering one sample is NOT enough: that deleted wall cores and floors between
        panels and left holes."""
        f = FL[k]
        n = norms[k]
        c = sum((P[i] for i in f), Vector((0, 0, 0))) / len(f)
        cands = None
        for p in [c] + [P[i].lerp(c, 0.001) for i in f]:
            here = set()
            for loc, nn, idx, dist in bvh.find_nearest_range(p, eps):
                if idx is None or idx == k:
                    continue
                d = n.dot(norms[idx])
                if (want < 0 and d > -0.999) or (want > 0 and d < 0.999):
                    continue
                off = loc - p
                if off.length > 1e-7 and abs(off.normalized().dot(n)) < 0.995:
                    continue  # p falls outside that face
                if want < 0 and off.dot(n) > 1e-6:
                    continue  # in FRONT of face k and turned away: back-face culled, so it hides nothing
                here.add(idx)
            cands = here if cands is None else (cands & here)
            if not cands:
                return None
        for idx in cands:
            if convex(idx):
                return idx
        return None

    def area(k: int) -> float:
        f = FL[k]
        a = P[f[0]]
        return sum(((P[f[i]] - a).cross(P[f[i + 1]] - a)).length for i in range(1, len(f) - 1)) * 0.5

    drop: set[tuple[int, int]] = set()
    lift: list[int] = []
    for k in range(len(FL)):
        pi, fi = ref[k]
        if items[pi][0] in see_through:
            continue
        o = cover(k, -1.0)
        if o is not None and items[ref[o][0]][0] not in see_through:
            drop.add((pi, fi))
            continue
        if not items[pi][4]:
            o = cover(k, 1.0)
            if o is not None and area(k) < area(o) - 1e-9:
                lift.append(k)
    for k in lift:
        pi, fi = ref[k]
        if (pi, fi) in drop:
            continue
        mat, vs, faces, uvs, sm, sh = items[pi]
        nrm = norms[k] * 0.002
        base = len(vs)
        vs += [vs[i] + nrm for i in faces[fi]]  # own copies, so neighbouring faces don't move
        faces[fi] = tuple(range(base, base + len(faces[fi])))
        stats["lifted"] += 1
    stats["hidden"] = len(drop)
    out = []
    for pi, (mat, vs, faces, uvs, sm, sh) in enumerate(items):
        keep = [i for i in range(len(faces)) if (pi, i) not in drop]
        if keep:
            out.append((mat, vs, [faces[i] for i in keep], [uvs[i] for i in keep], sm, sh))
    G[g] = out
    return stats


def build_group_visuals(g: str, col: Any, root: Any, edge_split: float = SPLIT) -> dict[str, int]:
    """Lift z-fights, clean hidden/degenerate faces, bake cobalt vertex AO and create one VIS_<g>_<mat>
    object per material under root."""
    stats: dict[str, int] = {}
    moved = separate_deck(g)
    if moved:
        print(f"  {g}: lifted {moved} z-fight faces")
    cs = clean_group(g)
    if cs:
        print(f"  {g}: cleanup {cs}")
    bvh, AG = _local_bvh_for_group(g)
    bymat: dict[str, list[Any]] = {}
    for mat, vs, faces, uvs, sm, sh in G[g]:
        bymat.setdefault(mat, []).append((vs, faces, uvs, sm, sh))
    for mat, items in bymat.items():
        V, F, UVS, SM, CO = [], [], [], [], []
        for vs, faces, uvs, sm, sh in items:
            if sm:
                k = len(V)
                V += vs
                F += [tuple(i + k for i in f) for f in faces]
                UVS += uvs
                SM += [True] * len(faces)
                CO += [sh] * len(faces)
            else:
                for f, uv in zip(faces, uvs):
                    sp = split_quad(vs, f, uv, edge_split) if sh else None
                    k = len(V)
                    if sp:
                        V += sp[0]
                        for q in sp[1]:
                            F.append(tuple(i + k for i in q))
                            UVS.append([sp[2][i] for i in q])
                            SM.append(False)
                            CO.append(sh)
                    else:
                        V += [vs[i] for i in f]
                        F.append(tuple(range(k, k + len(f))))
                        UVS.append(uv)
                        SM.append(False)
                        CO.append(sh)
        if not F:
            continue
        me = bpy.data.meshes.new(f"VIS_{g}_{mat}")
        me.from_pydata([tuple(v) for v in V], [], F)
        uvl = me.uv_layers.new(name="UVMap")
        ca = me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
        me.polygons.foreach_set("use_smooth", SM)
        flat_uv = [c for fu in UVS for p in fu for c in p]
        uvl.data.foreach_set("uv", flat_uv)
        me.update()
        vn = [v.normal.copy() for v in me.vertices]
        cache: dict[tuple[float, ...], tuple[float, float, float]] = {}
        buf: list[float] = []
        for p in me.polygons:
            fn = p.normal.copy()
            ctr = p.center.copy()
            for li in p.loop_indices:
                if not CO[p.index] or mat in (GLASS, PART_GLASS, SCR, WARP_GLOW):
                    buf += (1.0, 1.0, 1.0, 1.0)
                    continue
                vi = me.loops[li].vertex_index
                v = V[vi]
                n = vn[vi] if SM[p.index] else fn
                o = v + (ctr - v) * 0.06 + n * 0.012
                key = (round(o.x, 2), round(o.y, 2), round(o.z, 2), round(n.x, 1), round(n.y, 1), round(n.z, 1))
                c_col = cache.get(key)
                if c_col is None:
                    c_col = cache[key] = _shade_vertex(bvh, AG, o, n)
                buf += (c_col[0], c_col[1], c_col[2], 1.0)
        ca.data.foreach_set("color", buf)
        me.color_attributes.active_color = ca
        me.color_attributes.render_color_index = 0
        ob = bpy.data.objects.new(me.name, me)
        col.objects.link(ob)
        ob.parent = root
        me.materials.append(export_mat(mat))
        stats[me.name] = sum(len(p.vertices) - 2 for p in me.polygons)

    return stats


def build_group_collision(g: str, col: Any, root: Any) -> dict[str, int]:
    """Create the merged COL_<g>-colonly collision object for group g under root."""
    stats: dict[str, int] = {}
    V, F = [], []
    for vs, fs in COL[g]:
        k = len(V)
        V += vs
        F += [tuple(i + k for i in f) for f in fs]
    if not F:
        return stats
    me = bpy.data.meshes.new(f"COL_{g}")
    me.from_pydata([tuple(v) for v in V], [], F)
    ob = bpy.data.objects.new(f"COL_{g}-colonly", me)
    col.objects.link(ob)
    ob.parent = root
    ob.hide_render = True
    ob.display_type = "WIRE"
    stats[ob.name] = sum(len(p.vertices) - 2 for p in me.polygons)

    return stats


def finalize_and_export(glb_path: str, fast: bool = False) -> dict[str, int]:
    """Merge G & COL per deck group, bake per-deck cobalt vertex AO, and export .glb."""
    _init_dirs(8 if fast else 22)
    edge_split = 1.50 if fast else SPLIT

    for c in list(bpy.data.collections):
        if c.name == "SHIP_PROC_V2":
            for o in list(c.objects):
                bpy.data.objects.remove(o, do_unlink=True)
            bpy.data.collections.remove(c)
    for m in list(bpy.data.meshes):
        if m.users == 0:
            bpy.data.meshes.remove(m)
    for m_name in tuple(MATDEF.keys()) + tuple(FLATDEF.keys()):
        old_m = bpy.data.materials.get(m_name)
        if old_m is not None:
            bpy.data.materials.remove(old_m)

    col = bpy.data.collections.new("SHIP_PROC_V2")
    bpy.context.scene.collection.children.link(col)
    root = bpy.data.objects.new("TNG_ShipInterior", None)
    col.objects.link(root)

    stats: dict[str, int] = {}
    for g in sorted(G):
        stats.update(build_group_visuals(g, col, root, edge_split))
    for g in sorted(COL):
        stats.update(build_group_collision(g, col, root))

    os.makedirs(os.path.dirname(os.path.abspath(glb_path)), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in col.objects:
        o.hide_set(False)
        o.hide_render = False
        o.select_set(True)
        for sl in o.material_slots:
            sl.link = "DATA"
    import contextlib, io
    with contextlib.redirect_stdout(io.StringIO()):
        bpy.ops.export_scene.gltf(
            filepath=glb_path,
            export_format="GLB",
            use_selection=True,
            export_apply=True,
            export_yup=True,
            export_vertex_color="ACTIVE",
            export_animations=False,
        )
    for o in col.objects:
        if o.name.startswith("COL_"):
            o.hide_render = True
    return stats
