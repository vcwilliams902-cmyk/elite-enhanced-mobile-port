#!/usr/bin/env python3
"""
Hull-driven procedural vertical-tower deckplan generator and Star Trek / Coalition
technical blueprint renderer.

Reads any watertight GLB ship hull in `assets/models/ships/modular/*.glb`, scales it
to real-world meters, slices horizontal cross-sections along the vertical tower axis
(+Y stern -> nose, matching Berth A-1 / thrust-gravity orientation), extracts exact
exterior canopy/window bands, establishes continuous vertical shafts (turbolift,
companionway stairs, auxiliary stairwell, plumbing wet riser) and multi-deck voids
(2-deck warp core atrium, 2-deck shuttle bay), partitions every deck strictly inside
its pressurized hull envelope, verifies 100% room connectivity, and exports:
  1. Canonical deckplan JSON (for future Godot BlockGrid generation)
  2. High-resolution Coalition Technical Bureau blueprint PNG

Usage:
  MPLCONFIGDIR=/tmp/mpl_cache python3 tools/generate_ship_blueprint.py
"""

from __future__ import annotations

import argparse
import json
import math
import os
import struct
from collections import deque
from dataclasses import dataclass, field
from typing import Any

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.patches as patches
from matplotlib.collections import LineCollection, PatchCollection
import numpy as np


# ---------------------------------------------------------------------------
# Color Palette & Department Styling (Star Trek LCARS x Technical Blueprint)
# ---------------------------------------------------------------------------

BG_NAVY = "#07101C"
PANEL_BG = "#0A1626"
GRID_MINOR = "#0F2034"
GRID_MAJOR = "#162E4A"
LCARS_AMBER = "#F5A623"
LCARS_CYAN = "#45D6FF"
LCARS_SLATE = "#6C90B8"
LCARS_CORAL = "#E86F5A"
BONE_WHITE = "#E9F2FC"
DIM_TEXT = "#88A7C6"

HULL_FILL = "#142436"
HULL_OUTLINE = "#93D7FF"
WING_CAVITY_FILL = "#0D1B2B"
WING_CAVITY_EDGE = "#3C6288"
WALL_OUTER = "#D8EEFF"
WALL_INNER = "#7BB4DF"
DOOR_CYAN = "#5CF2FF"
WINDOW_WARM = "#FFD06B"
CANOPY_CYAN = "#6BE8FF"

DEPT_STYLE: dict[str, dict[str, str]] = {
    "command":     {"fill": "#132E4D", "edge": "#5AB8FF", "tag": "CMD"},
    "engineering": {"fill": "#302314", "edge": "#F5A623", "tag": "ENG"},
    "hangar":      {"fill": "#172A37", "edge": "#74C7E3", "tag": "OPS"},
    "science":     {"fill": "#113037", "edge": "#4DE8D4", "tag": "SCI"},
    "medical":     {"fill": "#123438", "edge": "#62F2C8", "tag": "MED"},
    "quarters":    {"fill": "#221D3A", "edge": "#A99CFF", "tag": "CRW"},
    "lounge":      {"fill": "#271F3A", "edge": "#D59BFF", "tag": "REC"},
    "utility":     {"fill": "#132F35", "edge": "#5ED1E0", "tag": "UTL"},
    "security":    {"fill": "#2E1C22", "edge": "#F07676", "tag": "SEC"},
    "corridor":    {"fill": "#0D1A2B", "edge": "#4B79A1", "tag": "COR"},
    "shaft":       {"fill": "#11283B", "edge": "#45D6FF", "tag": "SHF"},
    "void":        {"fill": "#060D16", "edge": "#F5A623", "tag": "VOD"},
    "locker":      {"fill": "#172433", "edge": "#7599BA", "tag": "SVC"},
}


# ---------------------------------------------------------------------------
# GLB Mesh Loader & Connected Solid Component Splitter
# ---------------------------------------------------------------------------

def _quat_to_mat3(q: list[float]) -> np.ndarray:
    x, y, z, w = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w),     2 * (x * z + y * w)],
        [2 * (x * y + z * w),     1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w),     2 * (y * z + x * w),     1 - 2 * (x * x + y * y)],
    ], dtype=np.float64)


def _node_mat4(node: dict[str, Any]) -> np.ndarray:
    if "matrix" in node:
        return np.array(node["matrix"], dtype=np.float64).reshape(4, 4).T
    m = np.eye(4, dtype=np.float64)
    s = node.get("scale", [1.0, 1.0, 1.0])
    r = _quat_to_mat3(node.get("rotation", [0.0, 0.0, 0.0, 1.0]))
    t = node.get("translation", [0.0, 0.0, 0.0])
    m[:3, :3] = r * np.array(s, dtype=np.float64)[None, :]
    m[:3, 3] = t
    return m


def load_glb_hull(path: str, scale: float) -> dict[str, Any]:
    """Load GLB, decompose meshes into closed connected solids, and collect material tris."""
    with open(path, "rb") as f:
        magic, _ver, _length = struct.unpack("<III", f.read(12))
        if magic != 0x46546C67:
            raise ValueError(f"Not a valid GLB file: {path}")
        c0_len, _ = struct.unpack("<II", f.read(8))
        gltf = json.loads(f.read(c0_len))
        c1_len, _ = struct.unpack("<II", f.read(8))
        bin_data = f.read(c1_len)

    def get_acc(idx: int) -> np.ndarray:
        acc = gltf["accessors"][idx]
        bv = gltf["bufferViews"][acc["bufferView"]]
        off = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
        ctype = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8, 5122: np.int16}[acc["componentType"]]
        ncomp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        arr = np.frombuffer(bin_data, dtype=ctype, count=acc["count"] * ncomp, offset=off)
        return arr.reshape((acc["count"], ncomp)) if ncomp > 1 else arr

    nodes = gltf.get("nodes", [])
    world_mats: dict[int, np.ndarray] = {}

    def walk(ni: int, parent_m: np.ndarray) -> None:
        m = parent_m @ _node_mat4(nodes[ni])
        world_mats[ni] = m
        for ch in nodes[ni].get("children", []):
            walk(ch, m)

    scenes = gltf.get("scenes", [])
    roots = scenes[gltf.get("scene", 0)].get("nodes", []) if scenes else list(range(len(nodes)))
    if not scenes:
        child_set = {c for n in nodes for c in n.get("children", [])}
        roots = [i for i in range(len(nodes)) if i not in child_set]
    for r in roots:
        walk(r, np.eye(4, dtype=np.float64))

    mesh_to_mat: dict[int, np.ndarray] = {}
    for ni, n in enumerate(nodes):
        if "mesh" in n:
            mesh_to_mat[n["mesh"]] = world_mats.get(ni, np.eye(4, dtype=np.float64))

    materials = gltf.get("materials", [])
    components: list[dict[str, Any]] = []
    mat_tris: dict[str, list[np.ndarray]] = {}
    all_pts: list[np.ndarray] = []

    for mi, mesh in enumerate(gltf.get("meshes", [])):
        xf = mesh_to_mat.get(mi, np.eye(4, dtype=np.float64))
        rot_t = xf[:3, :3].T
        trans = xf[:3, 3]
        mesh_tris_list: list[np.ndarray] = []
        for prim in mesh.get("primitives", []):
            pos = get_acc(prim["attributes"]["POSITION"]).astype(np.float64)
            pos = (pos @ rot_t + trans) * scale
            if "indices" in prim:
                idx = get_acc(prim["indices"]).reshape(-1, 3)
                tris = pos[idx]
            else:
                tris = pos.reshape(-1, 3, 3)
            mesh_tris_list.append(tris)
            all_pts.append(pos)
            mat_i = prim.get("material")
            mname = materials[mat_i].get("name", "") if mat_i is not None else ""
            mat_tris.setdefault(mname, []).append(tris)

        if not mesh_tris_list:
            continue
        mtris = np.vstack(mesh_tris_list)
        # Split mesh into closed connected components via 1mm vertex welding
        q = np.round(mtris.reshape(-1, 3) * 1000.0).astype(np.int64)
        _, inv = np.unique(q, axis=0, return_inverse=True)
        ti = inv.reshape(-1, 3)
        parent = np.arange(ti.max() + 1)

        def find(x: int) -> int:
            while parent[x] != x:
                parent[x] = parent[parent[x]]
                x = parent[x]
            return int(x)

        for a, b, c in ti:
            ra, rb, rc = find(int(a)), find(int(b)), find(int(c))
            rm = min(ra, rb, rc)
            parent[ra] = parent[rb] = parent[rc] = rm

        roots_tri = np.array([find(int(a)) for a in ti[:, 0]])
        for u in np.unique(roots_tri):
            ct = mtris[roots_tri == u]
            if len(ct) >= 8:
                components.append({
                    "mesh": mesh.get("name", f"mesh_{mi}"),
                    "tris": ct,
                    "ymin": float(ct[:, :, 1].min()),
                    "ymax": float(ct[:, :, 1].max()),
                })

    pts_all = np.vstack(all_pts)
    merged_mats = {k: np.vstack(v) for k, v in mat_tris.items()}
    return {
        "components": components,
        "mat_tris": merged_mats,
        "bounds_min": pts_all.min(axis=0),
        "bounds_max": pts_all.max(axis=0),
    }


# ---------------------------------------------------------------------------
# Cross-Section Slicing & Morphological Utilities
# ---------------------------------------------------------------------------

def slice_segments_y(tris: np.ndarray, y: float) -> np.ndarray:
    """Intersect triangles (N, 3, 3) with horizontal plane Y = y -> segments (M, 2, 2) in (X, Z)."""
    ys = tris[:, :, 1]
    above = ys >= y
    cnt = above.sum(axis=1)
    t = tris[(cnt == 1) | (cnt == 2)]
    if len(t) == 0:
        return np.zeros((0, 2, 2), dtype=np.float64)

    segs: list[tuple[tuple[float, float], tuple[float, float]]] = []
    for tri in t:
        pts: list[tuple[float, float]] = []
        for a, b in ((0, 1), (1, 2), (2, 0)):
            ya, yb = tri[a, 1], tri[b, 1]
            if (ya >= y) != (yb >= y):
                frac = (y - ya) / (yb - ya)
                p = tri[a] + frac * (tri[b] - tri[a])
                pts.append((float(p[0]), float(p[2])))
        if len(pts) == 2:
            segs.append((pts[0], pts[1]))
    return np.array(segs, dtype=np.float64) if segs else np.zeros((0, 2, 2), dtype=np.float64)


def rasterize_slice(components: list[dict[str, Any]], y: float, xs: np.ndarray, zs: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Return (union_mask, all_segments_2d) for all closed components intersecting plane Y = y."""
    H, W = len(zs), len(xs)
    union = np.zeros((H, W), dtype=bool)
    all_segs: list[np.ndarray] = []

    for comp in components:
        if y < comp["ymin"] or y > comp["ymax"]:
            continue
        segs = slice_segments_y(comp["tris"], y)
        if len(segs) == 0:
            continue
        all_segs.append(segs)
        z0, z1 = segs[:, 0, 1], segs[:, 1, 1]
        x0, x1 = segs[:, 0, 0], segs[:, 1, 0]
        mask = np.zeros((H, W), dtype=bool)
        for iz, z in enumerate(zs):
            cross = (z0 > z) != (z1 > z)
            if not np.any(cross):
                continue
            cx = x0[cross] + (z - z0[cross]) / (z1[cross] - z0[cross]) * (x1[cross] - x0[cross])
            mask[iz] = ((cx[:, None] < xs[None, :]).sum(axis=0) % 2) == 1
        union |= mask

    merged_segs = np.vstack(all_segs) if all_segs else np.zeros((0, 2, 2), dtype=np.float64)
    return union, merged_segs


def erode_disk(mask: np.ndarray, radius_cells: int) -> np.ndarray:
    if radius_cells <= 0:
        return mask.copy()
    out = mask.copy()
    H, W = mask.shape
    r = radius_cells
    for dz in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dx * dx + dz * dz <= r * r:
                shifted = np.zeros_like(mask)
                z_s = slice(max(0, -dz), min(H, H - dz))
                z_d = slice(max(0, dz), min(H, H + dz))
                x_s = slice(max(0, -dx), min(W, W - dx))
                x_d = slice(max(0, dx), min(W, W + dx))
                shifted[z_d, x_d] = mask[z_s, x_s]
                out &= shifted
    return out


def keep_largest_component(mask: np.ndarray) -> np.ndarray:
    H, W = mask.shape
    vis = np.zeros_like(mask)
    best: list[tuple[int, int]] = []
    for z in range(H):
        for x in range(W):
            if mask[z, x] and not vis[z, x]:
                comp: list[tuple[int, int]] = []
                q = deque([(z, x)])
                vis[z, x] = True
                while q:
                    cz, cx = q.popleft()
                    comp.append((cz, cx))
                    for dz, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        nz, nx = cz + dz, cx + dx
                        if 0 <= nz < H and 0 <= nx < W and mask[nz, nx] and not vis[nz, nx]:
                            vis[nz, nx] = True
                            q.append((nz, nx))
                if len(comp) > len(best):
                    best = comp
    out = np.zeros_like(mask)
    for cz, cx in best:
        out[cz, cx] = True
    return out


# ---------------------------------------------------------------------------
# Deck Data Model & Procedural Architecture Planner
# ---------------------------------------------------------------------------

@dataclass
class Room:
    rid: int
    code: str
    name: str
    dept: str
    cells: list[tuple[int, int]] = field(default_factory=list)
    fixture: str = "generic"
    crew_ids: list[str] = field(default_factory=list)
    has_window: bool = False
    is_shaft: bool = False
    is_void: bool = False
    note: str = ""


@dataclass
class DeckPlan:
    deck_num: int
    y0: float
    y1: float
    title: str
    subtitle: str
    raw_mask: np.ndarray
    hab_mask: np.ndarray
    wing_mask: np.ndarray
    hull_segs: np.ndarray
    grid: np.ndarray  # -1=outside, -2=free_hab, 0=corridor, >0=room rid
    rooms: dict[int, Room]
    doors: list[tuple[float, float, str, int, int]]  # (x, z, orientation 'H'|'V', r1, r2)
    win_xs: list[tuple[float, float]]
    canopy_xs: list[tuple[float, float]]
    bussard_xs: list[tuple[float, float]]
    win_spans: list[tuple[float, float, float, float]]
    canopy_spans: list[tuple[float, float, float, float]]
    hull_area_m2: float
    hab_area_m2: float
    outer_contour_m: list[list[float]] = field(default_factory=list)


def _convex_hull_2d(pts: list[tuple[float, float]]) -> list[tuple[float, float]]:
    """Andrew's monotone chain 2D convex hull in (x, z) coords."""
    pts_u = sorted({(round(p[0], 5), round(p[1], 5)) for p in pts})
    if len(pts_u) <= 2:
        return pts_u

    def cross(o: tuple[float, float], a: tuple[float, float], b: tuple[float, float]) -> float:
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower: list[tuple[float, float]] = []
    for p in pts_u:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 1e-9:
            lower.pop()
        lower.append(p)
    upper: list[tuple[float, float]] = []
    for p in reversed(pts_u):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 1e-9:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def compute_curved_outer_contour(
    hab: np.ndarray,
    xs: np.ndarray,
    zs: np.ndarray,
    cell: float,
    seg_len: float = 2.2,
) -> list[list[float]]:
    """
    Build a strictly-convex, mirror-symmetric, smooth curved outer perimeter polygon [[x_m, z_m], ...]
    around the habitable fuselage mask, ordered CCW in Blender (x, -z) space.
    """
    cols = np.where(hab.any(axis=0))[0]
    if len(cols) == 0:
        return []
    x_half = max(abs(float(xs[cols[0]])), abs(float(xs[cols[-1]])))
    n_half = max(10, int(round(x_half / 0.75)))
    sample_xs = np.linspace(-x_half, x_half, 2 * n_half + 1)

    z_top = np.zeros_like(sample_xs)
    z_bot = np.zeros_like(sample_xs)
    valid = np.zeros(len(sample_xs), dtype=bool)
    for k, sx in enumerate(sample_xs):
        ix_p = int(np.argmin(np.abs(xs - sx)))
        ix_m = int(np.argmin(np.abs(xs + sx)))
        col = hab[:, ix_p] | hab[:, ix_m]
        zi = np.where(col)[0]
        if len(zi):
            z_top[k] = float(zs[zi[0]]) - cell * 0.5
            z_bot[k] = float(zs[zi[-1]]) + cell * 0.5
            valid[k] = True
    if not valid.any():
        return []
    # Interpolate any missing interior samples linearly
    v_idx = np.where(valid)[0]
    all_idx = np.arange(len(sample_xs))
    z_top = np.interp(all_idx, v_idx, z_top[v_idx])
    z_bot = np.interp(all_idx, v_idx, z_bot[v_idx])

    # Smooth dorsal/ventral curves while pinning port/starboard tip bounds
    ker = np.array([1.0, 2.0, 3.0, 2.0, 1.0], dtype=np.float64)
    ker /= ker.sum()
    for _ in range(3):
        zt = np.convolve(np.pad(z_top, 2, mode="edge"), ker, mode="valid")
        zb = np.convolve(np.pad(z_bot, 2, mode="edge"), ker, mode="valid")
        zt[0], zt[-1] = z_top[0], z_top[-1]
        zb[0], zb[-1] = z_bot[0], z_bot[-1]
        # Re-enforce exact mirror symmetry
        z_top = 0.5 * (zt + zt[::-1])
        z_bot = 0.5 * (zb + zb[::-1])

    # Build combined perimeter points + rounded port/starboard ellipses
    pts: list[tuple[float, float]] = []
    zt0, zb0 = float(z_top[0]), float(z_bot[0])
    zc0 = 0.5 * (zt0 + zb0)
    rz0 = max(1.2, 0.5 * (zb0 - zt0))
    rx_cap = min(1.8, rz0 * 0.55)
    for a in np.linspace(math.pi * 0.5, math.pi * 1.5, 6)[1:-1]:
        pts.append((float(sample_xs[0]) + rx_cap * math.cos(a), zc0 + rz0 * math.sin(a)))
    for k in range(len(sample_xs)):
        pts.append((float(sample_xs[k]), float(z_top[k])))
    for a in np.linspace(-math.pi * 0.5, math.pi * 0.5, 6)[1:-1]:
        pts.append((float(sample_xs[-1]) + rx_cap * math.cos(a), zc0 + rz0 * math.sin(a)))
    for k in range(len(sample_xs)):
        pts.append((float(sample_xs[k]), float(z_bot[k])))

    # 1. Convex hull removes any dimples/concavities
    hull_pts = _convex_hull_2d(pts)
    if len(hull_pts) < 4:
        return []

    # 2. Enforce strictly CCW in Blender (x, -z) coords
    area_bl = sum(hull_pts[i][0] * (-hull_pts[(i + 1) % len(hull_pts)][1]) - hull_pts[(i + 1) % len(hull_pts)][0] * (-hull_pts[i][1]) for i in range(len(hull_pts)))
    if area_bl < 0:
        hull_pts = hull_pts[::-1]

    # 3. Chaikin smoothing (3 passes preserve strict convexity & produce continuous curves)
    pts_s = list(hull_pts)
    for _ in range(3):
        nxt: list[tuple[float, float]] = []
        m = len(pts_s)
        for i in range(m):
            a, b = pts_s[i], pts_s[(i + 1) % m]
            nxt.append((0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]))
            nxt.append((0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1]))
        pts_s = nxt

    # Rotate loop so index 0 starts closest to aft centerline (x~0, z_max)
    i_aft = max(range(len(pts_s)), key=lambda i: (pts_s[i][1] - abs(pts_s[i][0]) * 0.25))
    pts_s = pts_s[i_aft:] + pts_s[:i_aft]

    # 4. Uniform arc-length resample into ~seg_len curved modular wall bays
    cum = [0.0]
    for i in range(len(pts_s)):
        a, b = pts_s[i], pts_s[(i + 1) % len(pts_s)]
        cum.append(cum[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
    perim = cum[-1]
    n_seg = max(16, int(round(perim / seg_len)))
    if n_seg % 2 == 1:
        n_seg += 1
    step = perim / n_seg
    out: list[list[float]] = []
    for s_i in range(n_seg):
        target = s_i * step
        j = min(len(pts_s) - 1, max(0, int(np.searchsorted(cum, target, side="right")) - 1))
        seg_l = max(1e-6, cum[j + 1] - cum[j])
        t = (target - cum[j]) / seg_l
        a, b = pts_s[j], pts_s[(j + 1) % len(pts_s)]
        out.append([round(a[0] + t * (b[0] - a[0]), 3), round(a[1] + t * (b[1] - a[1]), 3)])
    return out


def rasterize_convex_contour(contour_m: list[list[float]], xs: np.ndarray, zs: np.ndarray) -> np.ndarray:
    """Rasterize convex polygon [[x_m, z_m], ...] (CCW in Blender (x, -z)) onto grid (len(zs), len(xs))."""
    H, W = len(zs), len(xs)
    mask = np.ones((H, W), dtype=bool)
    gx, gz = np.meshgrid(xs, zs)
    bx = gx
    by = -gz
    n = len(contour_m)
    for i in range(n):
        p0 = contour_m[i]
        p1 = contour_m[(i + 1) % n]
        ax, ay = p0[0], -p0[1]
        ex, ey = p1[0] - ax, (-p1[1]) - ay
        # Inside lies on left of CCW edge ax->bx: ex*(by-ay) - ey*(bx-ax) >= -1e-4
        cross = ex * (by - ay) - ey * (bx - ax)
        mask &= (cross >= -0.08)
    return mask


def _feature_xz_points(mat_tris: dict[str, np.ndarray], mat_name: str, y0: float, y1: float) -> list[tuple[float, float, float, float]]:
    """Find contiguous (x0, x1, z_mean, z_min) spans where a hull material intersects [y0, y1]."""
    if mat_name not in mat_tris:
        return []
    tris = mat_tris[mat_name]
    ymn = tris[:, :, 1].min(axis=1)
    ymx = tris[:, :, 1].max(axis=1)
    hit = tris[(ymx >= y0 + 0.05) & (ymn <= y1 - 0.05)]
    if len(hit) == 0:
        return []
    pts = hit.reshape(-1, 3)
    # Cluster points in X by sorting and splitting gaps > 0.8m
    order = np.argsort(pts[:, 0])
    pts = pts[order]
    clusters: list[list[np.ndarray]] = [[pts[0]]]
    for p in pts[1:]:
        if p[0] - clusters[-1][-1][0] > 0.8:
            clusters.append([p])
        else:
            clusters[-1].append(p)
    out: list[tuple[float, float, float, float]] = []
    for cl in clusters:
        arr = np.array(cl)
        out.append((float(arr[:, 0].min()), float(arr[:, 0].max()), float(arr[:, 2].mean()), float(arr[:, 2].min())))
    return out


def _feature_x_bands(mat_tris: dict[str, np.ndarray], mat_name: str, y0: float, y1: float) -> list[tuple[float, float]]:
    return [(a, b) for a, b, _, _ in _feature_xz_points(mat_tris, mat_name, y0, y1)]


def _compute_shaft_geometry(decks: list[dict[str, Any]], xs: np.ndarray, zs: np.ndarray, cell: float) -> dict[str, Any]:
    """Find continuous vertical columns inside primary decks for turbolift, stairs, aux stairs, and wet riser."""
    areas = [d["hab_area"] for d in decks]
    med_area = float(np.median(areas))
    # Primary decks exclude tiny nose tip cones (<18 m2 if larger decks exist)
    primary_idx = [i for i, a in enumerate(areas) if a >= min(18.0, med_area * 0.25)]
    if not primary_idx:
        primary_idx = list(range(len(decks)))

    common = decks[primary_idx[0]]["hab_mask"].copy()
    for i in primary_idx[1:]:
        common &= decks[i]["hab_mask"]

    # Fallback if ship has shifting neck offsets (e.g. saucer vs engineering)
    if common.sum() * (cell * cell) < 10.0:
        mid_a = max(0, len(primary_idx) // 4)
        mid_b = min(len(primary_idx), (len(primary_idx) * 3) // 4 + 1)
        common = decks[primary_idx[mid_a]]["hab_mask"].copy()
        for i in primary_idx[mid_a + 1:mid_b]:
            common &= decks[i]["hab_mask"]

    H, W = common.shape
    wide_mode = len(decks) <= 10
    corr_rows_n = max(4, round(2.5 / cell)) if wide_mode else max(2, round(1.5 / cell))
    corridor_decks = primary_idx if wide_mode else (primary_idx[1:-1] if len(primary_idx) > 3 else primary_idx)
    corr_common = decks[corridor_decks[0]]["hab_mask"].copy()
    for i in corridor_decks[1:]:
        corr_common &= decks[i]["hab_mask"]

    # Shaft footprint dimensions:
    # Wide TNG mode (<=10 decks): 2.5m x 2.5m turbolift, 4.0m x 2.5m U-turn stairs, 1.5m x 2.5m flush wet_riser, no aux_stairs
    tl_w = max(4, round(2.5 / cell)) if wide_mode else max(2, round(2.0 / cell))
    st_w = max(6, round(4.0 / cell)) if wide_mode else max(3, round(3.5 / cell))
    sd = max(4, round(2.5 / cell)) if wide_mode else max(2, round(2.0 / cell))
    ww = max(2, round(1.5 / cell)) if wide_mode else max(1, round(1.0 / cell))
    ww_d = sd if wide_mode else ww

    # Pick corridor Z band just below (ventral of) the shaft band inside common overlap
    best_z0 = int(np.argmin(np.abs(zs + (1.0 if wide_mode else 0.0))))
    best_score = -1
    target_z = -1.0 if wide_mode else 0.0
    for z0 in range(sd, H - corr_rows_n + 1):
        sub_c = corr_common[z0:z0 + corr_rows_n, :]
        sub_s = common[z0 - sd:z0, :]
        c_cols = int(sub_c.all(axis=0).sum())
        s_cols = int(sub_s.all(axis=0).sum())
        need_cols = (tl_w + st_w + round(2.5 / cell)) if wide_mode else (tl_w + st_w + 2)
        if s_cols < need_cols:
            continue
        score = c_cols * 60 + s_cols * 40 - abs(int(round((zs[z0] - target_z) * 10))) * 15
        if score > best_score:
            best_score = score
            best_z0 = z0

    cx = int(np.argmin(np.abs(xs - 0.0)))
    shaft_z0 = max(0, best_z0 - sd)

    def _find_box_near(target_cx: int, target_z0: int, bw: int, bd: int, mask: np.ndarray) -> tuple[int, int, int, int] | None:
        best = None
        best_dist = 1e9
        for z0 in range(max(0, target_z0 - 2), min(H - bd + 1, target_z0 + 3)):
            for x0 in range(0, W - bw + 1):
                if mask[z0:z0 + bd, x0:x0 + bw].all():
                    dist = abs((x0 + bw * 0.5) - target_cx) + abs(z0 - target_z0) * 4.0
                    if dist < best_dist:
                        best_dist = dist
                        best = (x0, x0 + bw, z0, z0 + bd)
        return best

    tl_target_cx = cx - round(3.75 / cell) if wide_mode else cx - round(3.25 / cell)
    tl_box = _find_box_near(tl_target_cx, shaft_z0, tl_w, sd, common)
    if tl_box is None:
        tl_box = _find_box_near(cx - round(2.25 / cell), shaft_z0, tl_w, max(2, round(1.5 / cell)), common)

    ms_mask = common.copy()
    if tl_box is not None:
        # Leave 4.0m (wide) or 2.5m center hall between Turbolift and Main Stairs
        gap_cells = max(4, round(4.0 / cell)) if wide_mode else max(2, round(2.5 / cell))
        gap_x1 = min(W, tl_box[1] + gap_cells)
        ms_mask[:, :gap_x1] = False
    ms_box = None
    ms_target_cx = cx + round(3.25 / cell) if wide_mode else cx + round(2.75 / cell)
    for try_w in (st_w, max(2, round(3.5 / cell)), max(2, round(3.0 / cell)), max(2, round(2.0 / cell))):
        ms_box = _find_box_near(ms_target_cx, shaft_z0, try_w, sd, ms_mask)
        if ms_box is not None:
            break
    if ms_box is None:
        ms_mask = common.copy()
        if tl_box is not None:
            ms_mask[tl_box[2]:tl_box[3], tl_box[0]:tl_box[1]] = False
        ms_box = _find_box_near(cx + round(2.25 / cell), shaft_z0, max(2, round(2.0 / cell)), max(2, round(1.5 / cell)), ms_mask)

    # Wet Riser: on wide mode, place flush against port side of Turbolift on D1..(N-1) so it never pins rooms!
    if wide_mode:
        wet_decks = [decks[i]["deck_num"] for i in range(max(0, len(decks) - 1))]
        wet_mask = decks[0]["hab_mask"].copy()
        for i in range(1, max(1, len(decks) - 1)):
            wet_mask &= decks[i]["hab_mask"]
    else:
        wet_decks = [decks[i]["deck_num"] for i in corridor_decks]
        wet_mask = corr_common.copy()
    for box in (tl_box, ms_box):
        if box is not None:
            wet_mask[box[2]:box[3], box[0]:box[1]] = False
    wet_box = None
    if wide_mode and tl_box is not None:
        wx0 = tl_box[0] - ww
        if wx0 >= 0 and wet_mask[tl_box[2]:tl_box[2] + ww_d, wx0:tl_box[0]].all():
            wet_box = (wx0, tl_box[0], tl_box[2], tl_box[2] + ww_d)
    if wet_box is None:
        wet_target_x = (tl_box[0] - ww) if tl_box is not None else (cx - round(4.5 / cell))
        wet_box = _find_box_near(wet_target_x, shaft_z0, ww, ww_d, wet_mask)
        if wet_box is None:
            wet_box = _find_box_near(cx, min(H - ww_d, best_z0 + corr_rows_n), ww, ww_d, wet_mask)

    # Aux Emergency Stairs: skip in wide_mode (<= 10 decks) so shafts never trap micro-necks
    aux_decks: list[int] = []
    aux_box = None
    if not wide_mode:
        aux_decks = [i for i in range(len(decks)) if 1 <= i <= max(2, int(len(decks) * 0.78))]
        if len(aux_decks) >= 3:
            aux_common = decks[aux_decks[0]]["hab_mask"].copy()
            for i in aux_decks[1:]:
                aux_common &= decks[i]["hab_mask"]
            for box in (tl_box, ms_box, wet_box):
                if box is not None:
                    aux_common[box[2]:box[3], box[0]:box[1]] = False
            for try_w in (st_w, max(2, round(3.0 / cell)), max(2, round(2.0 / cell))):
                aux_box = _find_box_near(cx + round(7.5 / cell), shaft_z0, try_w, sd, aux_common)
                if aux_box is not None:
                    break

    return {
        "primary_decks": [decks[i]["deck_num"] for i in primary_idx],
        "wet_decks": wet_decks,
        "aux_decks": [decks[i]["deck_num"] for i in aux_decks],
        "corr_z0": best_z0,
        "corr_z1": best_z0 + corr_rows_n,
        "turbolift": tl_box,
        "main_stairs": ms_box,
        "aux_stairs": aux_box,
        "wet_riser": wet_box,
    }


# ---------------------------------------------------------------------------
# Logical Naval Deck Role Manifest & Crew Roster
# ---------------------------------------------------------------------------

def _assign_deck_specs(decks: list[dict[str, Any]], mat_tris: dict[str, np.ndarray], shafts: dict[str, Any]) -> list[dict[str, Any]]:
    """Assign each vertical tower deck a logical naval role, multi-deck voids, and room template list."""
    n = len(decks)
    specs: list[dict[str, Any]] = []
    # Explicit 8-deck spacious TNG configuration (large suites, wide halls, zero cramped slivers)
    if n == 8:
        roles_8 = [
            {  # Deck 1
                "title": "MAIN ENGINEERING & WARP CORE",
                "subtitle": "MATTER-ANTIMATTER ATRIUM / EPS DISTRIBUTION / DAMAGE CONTROL",
                "center_void": ("WARP CORE CHAMBER", "engineering", "warp_core"),
                "dorsal": [
                    ("PROPULSION & EPS BAY", "engineering", "eps", 0.52),
                    ("DAMAGE CONTROL & SHOP", "engineering", "workshop", 0.48),
                ],
                "ventral": [],
            },
            {  # Deck 2
                "title": "MAIN CARGO HOLD & CORE MEZZANINE",
                "subtitle": "2-DECK WARP CORE GALLERY / CARGO BAYS / LIFE SUPPORT",
                "center_void": ("WARP CORE ATRIUM (OPEN BELOW)", "void", "core_void"),
                "dorsal": [
                    ("MAIN CARGO HOLD", "hangar", "cargo", 0.55),
                    ("LIFE SUPPORT & FAB BAY", "utility", "lifesupport", 0.45),
                ],
                "ventral": [
                    ("ENG HEAD & DECON", "utility", "head", 0.45),
                    ("CARGO MANIFEST OFFICE", "hangar", "tactical", 0.55),
                ],
            },
            {  # Deck 3
                "title": "MAIN SHUTTLE BAY (2-DECK HIGH)",
                "subtitle": "RUNABOUT LANDING DECK / FLIGHT OPS / EVA PREP",
                "port_void": ("MAIN SHUTTLE BAY", "hangar", "shuttle_bay"),
                "dorsal": [
                    ("SHUTTLE MAINT & OPS", "engineering", "workshop", 0.55),
                    ("FLIGHT CREW READY", "hangar", "briefing", 0.45),
                ],
                "ventral": [
                    ("EVA PRE-BREATHE", "hangar", "eva", 0.52),
                    ("HANGAR HEAD & SHOWERS", "utility", "showers", 0.48),
                ],
            },
            {  # Deck 4 — Default Boarding Deck
                "title": "SHUTTLE MEZZANINE & BERTH A-1 AIRLOCK",
                "subtitle": "OPEN HANGAR OBSERVATION / FLIGHT CONTROL / BOARDING AIRLOCK",
                "port_void": ("SHUTTLE BAY VOID (OPEN BELOW)", "void", "hangar_void"),
                "dorsal": [
                    ("FLIGHT CONTROL GALLERY", "hangar", "flight_ctrl", 0.46),
                    ("BERTH A-1 AIRLOCK", "hangar", "airlock", 0.54),
                ],
                "ventral": [
                    ("DECON SHOWERS & HEAD", "utility", "showers", 0.46),
                    ("AIRLOCK CUSTOMS & SEC", "security", "armory", 0.54),
                ],
            },
            {  # Deck 5
                "title": "CREW QUARTERS & RECREATION",
                "subtitle": "SPACIOUS CREW SUITES / HYDRO-GARDEN / HEAD & SHOWERS",
                "dorsal": [
                    ("CREW SUITE 05-A", "quarters", "bunk2", 0.34),
                    ("CREW SUITE 05-B", "quarters", "bunk4", 0.33),
                    ("CREW SUITE 05-C", "quarters", "bunk2", 0.33),
                ],
                "ventral": [
                    ("CREW HEAD & SHOWERS", "utility", "showers", 0.48),
                    ("HYDROPONICS & ARMORY", "science", "hydroponics", 0.52),
                ],
            },
            {  # Deck 6
                "title": "TEN-FORWARD LOUNGE & MESS HALL",
                "subtitle": "PANORAMIC VIEWPORT LOUNGE / MESS TABLE / GALLEY",
                "dorsal": [
                    ("OBSERVATION LOUNGE", "lounge", "lounge", 0.46),
                    ("CREW MESS & OPS HALL", "lounge", "mess", 0.32),
                    ("GALLEY KITCHEN", "lounge", "galley", 0.22),
                ],
                "ventral": [],
            },
            {  # Deck 7
                "title": "SICKBAY, SCIENCE & CAPTAIN SUITE",
                "subtitle": "SICKBAY BIOBEDS / ASTROMETRICS LAB / CAPTAIN'S READY SUITE",
                "dorsal": [
                    ("SICKBAY & MEDICAL", "medical", "sickbay", 0.34),
                    ("ASTROMETRICS & LAB", "science", "astrometrics", 0.33),
                    ("CAPTAIN'S READY SUITE", "command", "officer_cabin", 0.33),
                ],
                "ventral": [],
            },
            {  # Deck 8 — Command Bridge
                "title": "COMMAND BRIDGE",
                "subtitle": "HELM / CONN / TACTICAL ARCH / PANORAMIC CURVED CANOPY",
                "dorsal": [
                    ("CONN & HELM BRIDGE", "command", "bridge", 0.86),
                    ("BRIDGE HEAD", "utility", "head", 0.14),
                ],
                "ventral": [],
                "bridge_open": True,
            },
        ]
        return roles_8

    # For Gemini (15 decks), map deck numbers cleanly; for arbitrary hulls, map by normalized height + features
    for i, d in enumerate(decks):
        dn = d["deck_num"]
        frac = i / max(1, n - 1)
        area = d["hab_area"]
        has_canopy = len(d["canopy_xs"]) > 0
        has_win = len(d["win_xs"]) > 0

        # Canonical 15-deck Corvette/Frigate assignment (scales naturally to larger ships too)
        if area < 15.0 and i == n - 1:
            role = {
                "title": "FORWARD SENSOR & DEFLECTOR LOFT",
                "subtitle": "UNPRESSURIZED ACCESS / AVIONICS NOSE CONE",
                "dorsal": [("AVIONICS & DEFLECTOR EMITTERS", "science", "avionics", 1.0)],
                "ventral": [],
                "no_corr": True,
                "ladder_only": True,
            }
        elif (n == 15 and dn == 14) or (n != 15 and ((has_canopy and i >= n - 2) or i == n - 1)):
            role = {
                "title": "COMMAND BRIDGE",
                "subtitle": "HELM / CONN / TACTICAL ARCH / PANORAMIC CANOPY",
                "dorsal": [
                    ("CONN & HELM BRIDGE", "command", "bridge", 0.84),
                    ("BRIDGE HEAD", "utility", "head", 0.16),
                ],
                "ventral": [],
                "bridge_open": True,
            }
        elif (n == 15 and dn == 13) or (n != 15 and frac >= 0.86):
            role = {
                "title": "COMMAND SUITE & COMPUTER CORE",
                "subtitle": "CAPTAIN READY ROOM / XO CABIN / BRIEFING",
                "dorsal": [
                    ("CAPTAIN QUARTERS", "command", "officer_cabin", 0.36),
                    ("CAPT HEAD", "utility", "head", 0.14),
                    ("BRIEFING ROOM", "command", "briefing", 0.28),
                    ("XO SUITE", "command", "officer_cabin", 0.22),
                ],
                "ventral": [("COMPUTER CORE", "science", "computer", 1.0)],
            }
        elif (n == 15 and dn == 12) or (n != 15 and frac >= 0.79):
            role = {
                "title": "SCIENCE & ASTROMETRICS DECK",
                "subtitle": "HOLO-ASTROMETRICS / XENOBIOLOGY / SENSOR LAB",
                "dorsal": [
                    ("ASTROMETRICS LAB", "science", "astrometrics", 0.42),
                    ("XENO-BIO & CHEM LAB", "science", "lab", 0.34),
                    ("SENSOR CAL BAY", "science", "avionics", 0.24),
                ],
                "ventral": [
                    ("LAB HEAD", "utility", "head", 0.40),
                    ("SAMPLE VAULT", "science", "storage", 0.60),
                ],
            }
        elif (n == 15 and dn == 11) or (n != 15 and frac >= 0.71):
            role = {
                "title": "MEDICAL & SENIOR OFFICERS",
                "subtitle": "SICKBAY BIOBEDS / CMO SUITE / OFFICER CABINS",
                "dorsal": [
                    ("SICKBAY & SURGICAL", "medical", "sickbay", 0.40),
                    ("CMO CABIN", "medical", "officer_cabin", 0.20),
                    ("CHIEF ENG SUITE", "quarters", "officer_cabin", 0.20),
                    ("SCI OFFICER", "quarters", "officer_cabin", 0.20),
                ],
                "ventral": [
                    ("MED HEAD", "utility", "head", 0.32),
                    ("PHARMACY / MED BAY", "medical", "storage", 0.34),
                    ("TAC OFFICER", "quarters", "officer_cabin", 0.34),
                ],
            }
        elif (n == 15 and dn == 10) or (n != 15 and frac >= 0.63):
            role = {
                "title": "OBSERVATION LOUNGE & MESS HALL",
                "subtitle": "TEN-FORWARD BAR / CREW MESS / GALLEY KITCHEN",
                "dorsal": [
                    ("OBSERVATION LOUNGE", "lounge", "lounge", 0.55),
                    ("CREW MESS HALL", "lounge", "mess", 0.45),
                ],
                "ventral": [
                    ("LOUNGE HEAD", "utility", "head", 0.28),
                    ("GALLEY KITCHEN", "lounge", "galley", 0.44),
                    ("COLD PROVISIONING", "utility", "storage", 0.28),
                ],
            }
        elif (n == 15 and dn == 9) or (n != 15 and frac >= 0.54):
            role = {
                "title": "CREW BERTHING A (WATCH 1)",
                "subtitle": "ENLISTED CABINS / SHARED HEAD & SHOWERS / LAUNDRY",
                "dorsal": [
                    ("CREW CABIN 09-A", "quarters", "bunk2", 0.25),
                    ("CREW CABIN 09-B", "quarters", "bunk4", 0.25),
                    ("CREW CABIN 09-C", "quarters", "bunk4", 0.25),
                    ("CREW CABIN 09-D", "quarters", "bunk2", 0.25),
                ],
                "ventral": [
                    ("CREW HEAD & SHOWERS", "utility", "showers", 0.40),
                    ("SHIP LAUNDRY", "utility", "laundry", 0.30),
                    ("GYM & REC BAY", "lounge", "gym", 0.30),
                ],
            }
        elif (n == 15 and dn == 8) or (n != 15 and frac >= 0.46):
            role = {
                "title": "CREW BERTHING B & SECURITY",
                "subtitle": "ENLISTED QUARTERS / ARMORY / BRIG / HYDROPONICS",
                "dorsal": [
                    ("CREW CABIN 08-A", "quarters", "bunk4", 0.25),
                    ("CREW CABIN 08-B", "quarters", "bunk4", 0.25),
                    ("CREW CABIN 08-C", "quarters", "bunk2", 0.25),
                    ("SECURITY & BRIG", "security", "brig", 0.25),
                ],
                "ventral": [
                    ("CREW HEAD & SHOWERS", "utility", "showers", 0.34),
                    ("SHIP ARMORY", "security", "armory", 0.34),
                    ("HYDROPONICS BAY", "science", "hydroponics", 0.32),
                ],
            }
        elif (n == 15 and dn == 7) or (n != 15 and frac >= 0.39):
            role = {
                "title": "OPERATIONS, DRONES & FABRICATION",
                "subtitle": "DRONE CONTROL / FIRE CONTROL / 3D FAB WORKSHOP",
                "dorsal": [
                    ("DRONE CONTROL BAY", "hangar", "drone_ctrl", 0.34),
                    ("TACTICAL FIRE CTRL", "command", "tactical", 0.32),
                    ("FAB & MACHINE SHOP", "engineering", "workshop", 0.34),
                ],
                "ventral": [
                    ("OPS HEAD", "utility", "head", 0.30),
                    ("READY BRIEFING", "command", "briefing", 0.38),
                    ("AVIONICS LOCKER", "locker", "avionics", 0.32),
                ],
            }
        elif (n == 15 and dn == 6) or (n != 15 and abs(frac - 0.36) < 0.06):
            role = {
                "title": "SHUTTLE BAY MEZZANINE & AIRLOCK",
                "subtitle": "OPEN 2-DECK HANGAR VOID / FLIGHT OPS / BERTH A-1 AIRLOCK",
                "port_void": ("SHUTTLE BAY VOID (OPEN BELOW)", "void", "hangar_void"),
                "dorsal": [
                    ("FLIGHT CONTROL BOOTH", "hangar", "flight_ctrl", 0.48),
                    ("BERTH A-1 AIRLOCK", "hangar", "airlock", 0.52),
                ],
                "ventral": [
                    ("DECON HEAD", "utility", "showers", 0.34),
                    ("EVA SUIT LOCKER", "locker", "eva", 0.36),
                    ("AIRLOCK MANIFEST", "hangar", "tactical", 0.30),
                ],
            }
        elif (n == 15 and dn == 5) or (n != 15 and abs(frac - 0.28) < 0.06):
            role = {
                "title": "MAIN SHUTTLE BAY (2-DECK HIGH)",
                "subtitle": "RUNABOUT PAD / HANGAR DOORS / SHUTTLE MAINTENANCE",
                "port_void": ("MAIN SHUTTLE BAY", "hangar", "shuttle_bay"),
                "dorsal": [
                    ("SHUTTLE MAINT SHOP", "engineering", "workshop", 0.55),
                    ("FLIGHT CREW READY", "hangar", "briefing", 0.45),
                ],
                "ventral": [
                    ("HANGAR HEAD", "utility", "head", 0.28),
                    ("EVA PRE-BREATHE", "hangar", "eva", 0.38),
                    ("FUEL / RCS MANIFOLD", "engineering", "storage", 0.34),
                ],
            }
        elif (n == 15 and dn == 4) or (n != 15 and frac >= 0.19):
            role = {
                "title": "MAIN CARGO HOLD & WING ORDNANCE",
                "subtitle": "PALLETIZED COMMODITY BAYS / CARGO LIFT / HARDPOINT MAGS",
                "dorsal": [
                    ("PORT CARGO BAY", "hangar", "cargo", 0.36),
                    ("MAIN CARGO HOLD", "hangar", "cargo", 0.36),
                    ("STBD CARGO BAY", "hangar", "cargo", 0.28),
                ],
                "ventral": [
                    ("CARGO HEAD", "utility", "head", 0.24),
                    ("MANIFEST OFFICE", "hangar", "tactical", 0.38),
                    ("ORDNANCE MAGAZINE", "security", "armory", 0.38),
                ],
            }
        elif (n == 15 and dn == 3) or (n != 15 and frac >= 0.12):
            role = {
                "title": "LIFE SUPPORT & DAMAGE CONTROL",
                "subtitle": "WATER RECLAMATION / ATMOS SCRUBBERS / EPS POWER",
                "dorsal": [
                    ("ATMOS & LIFE SUPPORT", "utility", "lifesupport", 0.44),
                    ("EPS BATTERY BANK", "engineering", "eps", 0.28),
                    ("DAMAGE CONTROL HQ", "engineering", "workshop", 0.28),
                ],
                "ventral": [
                    ("WATER RECLAMATION", "utility", "showers", 0.48),
                    ("ENG DECON HEAD", "utility", "head", 0.24),
                    ("TOOL CRIB", "locker", "locker", 0.28),
                ],
            }
        elif (n == 15 and dn == 2) or (n != 15 and i == 1):
            role = {
                "title": "UPPER ENGINEERING & CORE CATWALK",
                "subtitle": "2-DECK WARP CORE ATRIUM / RING COUPLERS / CHIEF ENG",
                "center_void": ("WARP CORE ATRIUM (OPEN BELOW)", "void", "core_void"),
                "dorsal": [
                    ("CHIEF ENG OFFICE", "engineering", "briefing", 0.48),
                    ("ALCUBIERRE COUPLER", "engineering", "eps", 0.52),
                ],
                "ventral": [
                    ("COOLANT PUMPS", "engineering", "lifesupport", 0.55),
                    ("ENG HEAD", "utility", "head", 0.45),
                ],
            }
        else:
            role = {
                "title": "MAIN ENGINEERING & WARP CORE",
                "subtitle": "MATTER-ANTIMATTER REACTOR / EPSTEIN DRIVE THROAT",
                "center_void": ("WARP CORE CHAMBER", "engineering", "warp_core"),
                "dorsal": [
                    ("ANTIMATTER PODS", "engineering", "storage", 0.50),
                    ("AUX FUSION REACTOR", "engineering", "eps", 0.50),
                ],
                "ventral": [
                    ("DRIVE ACCESS", "engineering", "workshop", 1.0),
                ],
            }
        specs.append(role)
    return specs


def build_crew_manifest(deck_plans: list[DeckPlan]) -> list[dict[str, str]]:
    """Assign a realistic 28-person Coalition crew logically to generated cabins and duty stations."""
    candidates = [
        ("CDR. ELENA VANCE", "Commanding Officer", "Bridge / Deck 14"),
        ("LT.CDR. MARCUS SATO", "Executive Officer", "Bridge / Deck 14"),
        ("DR. JULIAN KERR", "Chief Medical Officer", "Sickbay / Deck 11"),
        ("LT. TALA REYES", "Chief Engineer", "Engineering / Deck 02"),
        ("LT. NAOMI OKAFOR", "Chief Science Officer", "Astrometrics / Deck 12"),
        ("LT. DEVON PARK", "Tactical & Security Chief", "Fire Control / Deck 07"),
        ("LT.JG. ARIA CHEN", "Conn / Helmsman", "Bridge / Deck 14"),
        ("LT.JG. TOMASZ NOVAK", "Flight & Shuttle Pilot", "Shuttle Bay / Deck 05"),
        ("ENS. PRIYA NAIR", "Astrophysics Specialist", "Science Lab / Deck 12"),
        ("ENS. LUCAS MEYER", "Operations & Comms", "Bridge / Deck 14"),
        ("CPO. GARETH HOLT", "Master-at-Arms", "Security / Deck 08"),
        ("CPO. MEI-LING WU", "Cargo Master", "Cargo Hold / Deck 04"),
        ("PO1. SAMIR PATEL", "Warp Propulsion Tech", "Warp Core / Deck 01"),
        ("PO1. HANNAH BROOKS", "Life Support & Hydro Tech", "Life Support / Deck 03"),
        ("PO1. KEVIN CHO", "Shuttle Mechanic", "Shuttle Maint / Deck 05"),
        ("PO2. ROSA ALVAREZ", "Drone Systems Operator", "Drone Bay / Deck 07"),
        ("PO2. OWEN GALLAGHER", "Ship's Cook & Quartermaster", "Galley / Deck 10"),
        ("PO2. YUKI TANAKA", "Sickbay Corpsman", "Sickbay / Deck 11"),
        ("CRW. DANTE MORALES", "Damage Control Spec", "Damage Ctrl / Deck 03"),
        ("CRW. FREYA LINDQVIST", "Sensor Technician", "Sensor Bay / Deck 12"),
        ("CRW. IDRIS KONATE", "Deckhand / Cargo", "Cargo Hold / Deck 04"),
        ("CRW. CLAIRE DUBOIS", "Botanist / Hydroponics", "Hydroponics / Deck 08"),
        ("CRW. RYAN KOWALSKI", "Ordnance & Armorer", "Armory / Deck 08"),
        ("CRW. NINA VOLKOVA", "Fabrication Specialist", "Fab Shop / Deck 07"),
        ("CRW. JORGE CASTILLO", "Reactor Watch Tech", "Engineering / Deck 01"),
        ("CRW. TESSA MACKENZIE", "Steward / Lounge Ops", "Ten-Forward / Deck 10"),
        ("CRW. KENJI WATANABE", "EVA Suit Technician", "Airlock / Deck 06"),
        ("CRW. AMARA DIALLO", "Environmental Tech", "Life Support / Deck 03"),
    ]

    cabin_rooms: list[tuple[int, Room]] = []
    for dp in sorted(deck_plans, key=lambda d: -d.deck_num):
        for r in dp.rooms.values():
            if r.fixture in ("officer_cabin", "bunk2", "bunk4"):
                cabin_rooms.append((dp.deck_num, r))

    # Map officer cabins first, then enlisted berthing bunks
    officers = [c for c in candidates if c[1].startswith(("Commanding", "Executive", "Chief", "Tactical", "Conn", "Flight", "Astrophysics", "Operations"))]
    enlisted = [c for c in candidates if c not in officers]

    officer_cabins = [(dn, r) for dn, r in cabin_rooms if r.fixture == "officer_cabin"]
    bunk_cabins = [(dn, r) for dn, r in cabin_rooms if r.fixture in ("bunk2", "bunk4")]

    # Update duty deck labels dynamically when deck count != 15
    duty_map: dict[str, str] = {}
    for dp in deck_plans:
        for r in dp.rooms.values():
            if r.fixture in ("bridge", "warp_core", "shuttle_bay", "sickbay", "astrometrics", "lounge", "cargo", "lifesupport", "workshop"):
                duty_map.setdefault(r.fixture, f"{r.name.title()} / Deck {dp.deck_num:02d}")

    manifest: list[dict[str, str]] = []
    idx = 0
    for dn, r in officer_cabins:
        cap = 1
        while len(r.crew_ids) < cap and idx < len(officers):
            name, role, duty = officers[idx]
            idx += 1
            r.crew_ids.append(name)
            manifest.append({"name": name, "role": role, "cabin": f"D{dn:02d} {r.name}", "duty": duty})
    # Spill remaining officers into senior bunks if hull has fewer officer cabins
    remaining = officers[idx:] + enlisted
    bunk_slots: list[tuple[int, Room]] = []
    for dn, r in bunk_cabins:
        cap = 4 if r.fixture == "bunk4" else 2
        for _ in range(cap):
            bunk_slots.append((dn, r))
    # Cycle through bunk suites if there are fewer total bunk beds in compact TNG layout
    for ci_p, person in enumerate(remaining):
        if not bunk_slots:
            break
        dn, r = bunk_slots[ci_p % len(bunk_slots)]
        name, role, duty = person
        r.crew_ids.append(name)
        if len(deck_plans) != 15:
            duty = duty_map.get("bridge" if "Bridge" in duty else ("warp_core" if "Core" in duty or "Eng" in duty else "shuttle_bay"), f"Deck {dn:02d} Duty")
        manifest.append({"name": name, "role": role, "cabin": f"D{dn:02d} {r.name}", "duty": duty})

    return manifest


# ---------------------------------------------------------------------------
# Grid-Bounded Partitioner (Zero Hull Pokes, 100% Connected)
# ---------------------------------------------------------------------------

def _stamp_box(grid: np.ndarray, hab: np.ndarray, box: tuple[int, int, int, int], rid: int) -> list[tuple[int, int]]:
    x0, x1, z0, z1 = box
    cells: list[tuple[int, int]] = []
    for z in range(max(0, z0), min(grid.shape[0], z1)):
        for x in range(max(0, x0), min(grid.shape[1], x1)):
            if hab[z, x] and grid[z, x] == -2:
                grid[z, x] = rid
                cells.append((z, x))
    return cells


def _partition_band(
    grid: np.ndarray,
    hab: np.ndarray,
    z_indices: np.ndarray,
    templates: list[tuple[str, str, str, float]],
    next_rid_start: int,
    rooms: dict[int, Room],
    cell: float,
    xs: np.ndarray,
    zs: np.ndarray,
    wet_center_x: float | None,
    win_xs: list[tuple[float, float]],
    is_dorsal: bool,
) -> int:
    """Partition contiguous X bands of unassigned cells in `z_indices` into clean rooms."""
    if not templates or len(z_indices) == 0:
        return next_rid_start

    # Collect unassigned cells in these rows
    sub_free = np.zeros_like(hab)
    for z in z_indices:
        sub_free[z, :] = (grid[z, :] == -2) & hab[z, :]
    if not sub_free.any():
        return next_rid_start

    # Find connected 4-neighbor components of sub_free (left/right wings may split around corridor/voids)
    H, W = grid.shape
    vis = np.zeros_like(sub_free)
    comps: list[list[tuple[int, int]]] = []
    for z in z_indices:
        for x in range(W):
            if sub_free[z, x] and not vis[z, x]:
                pts: list[tuple[int, int]] = []
                q = deque([(int(z), int(x))])
                vis[z, x] = True
                while q:
                    cz, cx = q.popleft()
                    pts.append((cz, cx))
                    for dz, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        nz, nx = cz + dz, cx + dx
                        if 0 <= nz < H and 0 <= nx < W and sub_free[nz, nx] and not vis[nz, nx]:
                            vis[nz, nx] = True
                            q.append((nz, nx))
                comps.append(pts)

    # Sort templates: if wet_riser exists, put head/galley/showers near wet_center_x; else left-to-right
    # Split templates across components proportional to component area
    comps.sort(key=lambda c: -len(c))
    rid = next_rid_start

    # Assign templates to the largest component(s)
    total_pts = sum(len(c) for c in comps)
    tpl_idx = 0
    for ci, comp in enumerate(comps):
        area_m2 = len(comp) * (cell * cell)
        if area_m2 < 1.5:
            # Tiny 1-2 cell pocket: absorb into corridor or adjacent room later
            continue

        # How many templates does this component get?
        if ci == len(comps) - 1:
            sub_tpls = templates[tpl_idx:]
        else:
            share = max(1, round(len(templates) * (len(comp) / max(1, total_pts))))
            sub_tpls = templates[tpl_idx:tpl_idx + share]
            tpl_idx += share

        if not sub_tpls:
            # Extra pocket beyond named templates -> realistic small ship service closet
            fallback_name = "EVA LOCKER" if is_dorsal else "STORAGE / UTILS"
            rid_cur = rid
            rid += 1
            for cz, cx in comp:
                grid[cz, cx] = rid_cur
            rooms[rid_cur] = Room(rid_cur, "SVC", fallback_name, "locker", comp, fixture="locker")
            continue

        # Sort cells in this component by X then Z so partitions create clean vertical bulkhead cuts!
        comp_xs = sorted({x for _, x in comp})
        # Check if a "head"/"showers"/"galley" wants to sit closest to wet_center_x
        if wet_center_x is not None and len(sub_tpls) > 1:
            wet_tpls = [t for t in sub_tpls if t[2] in ("head", "showers", "galley", "laundry")]
            other_tpls = [t for t in sub_tpls if t not in wet_tpls]
            # Order wet_tpls toward the side of comp closest to wet_center_x
            comp_mid_x = float(np.mean([xs[x] for _, x in comp]))
            if wet_center_x < comp_mid_x:
                sub_tpls = wet_tpls + other_tpls
            else:
                sub_tpls = other_tpls + wet_tpls

        # Partition columns in comp by template target weights with corridor-throat & min-size constraints
        col_map: dict[int, list[int]] = {}
        for cz, cx in comp:
            col_map.setdefault(cx, []).append(cz)

        def col_touches_corridor(x: int) -> bool:
            for cz in col_map[x]:
                if (cz + 1 < H and grid[cz + 1, x] == 0) or (cz - 1 >= 0 and grid[cz - 1, x] == 0):
                    return True
            return False

        corr_col = [col_touches_corridor(x) for x in comp_xs]
        comp_has_corr = sum(corr_col) >= max(4, round(2.0 / cell))
        min_span_cells = max(5, round(2.5 / cell))
        min_throat_cells = max(4, round(2.0 / cell))
        min_area_cells = max(12, round(10.0 / (cell * cell)))

        def max_true_run(flags: list[bool]) -> int:
            best_r = cur_r = 0
            for v in flags:
                cur_r = (cur_r + 1) if v else 0
                if cur_r > best_r:
                    best_r = cur_r
            return best_r

        def slice_pts(a: int, b: int) -> list[tuple[int, int]]:
            return [(cz, x) for x in comp_xs[a:b] for cz in col_map[x]]

        def is_valid_slice(a: int, b: int, check_corr: bool) -> bool:
            if b - a < min_span_cells:
                return False
            pts_s = slice_pts(a, b)
            if len(pts_s) < min_area_cells:
                return False
            max_col_h = max(len(col_map[x]) for x in comp_xs[a:b])
            if max_col_h < min_span_cells:
                return False
            # Ensure connected component
            pset = set(pts_s)
            q_s = deque([pts_s[0]])
            vis_s = {pts_s[0]}
            while q_s:
                cz, cx = q_s.popleft()
                for dz, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    np_p = (cz + dz, cx + dx)
                    if np_p in pset and np_p not in vis_s:
                        vis_s.add(np_p)
                        q_s.append(np_p)
            if len(vis_s) != len(pts_s):
                return False
            if check_corr and max_true_run(corr_col[a:b]) < min_throat_cells:
                return False
            return True

        # Try exact DP cut search; if K templates can't all fit min-size + min-throat, merge smallest template
        chosen_tpls = list(sub_tpls)
        chosen_assigned: dict[int, list[tuple[int, int]]] | None = None
        ncols = len(comp_xs)
        pref_counts = [0]
        for x in comp_xs:
            pref_counts.append(pref_counts[-1] + len(col_map[x]))
        total_c = pref_counts[-1]

        while len(chosen_tpls) >= 2 and chosen_assigned is None:
            K = len(chosen_tpls)
            weights = np.array([max(0.05, t[3]) for t in chosen_tpls], dtype=np.float64)
            weights /= weights.sum()
            target_cum = np.cumsum(weights) * total_c

            best_err = 1e18
            best_cuts: list[int] | None = None

            def search_cuts(idx_k: int, start_col: int, acc_err: float, cur_cuts: list[int]) -> None:
                nonlocal best_err, best_cuts
                if acc_err >= best_err:
                    return
                if idx_k == K - 1:
                    if is_valid_slice(start_col, ncols, comp_has_corr):
                        # Penalize mismatch on final slice lightly (already implied by prior cuts)
                        if acc_err < best_err:
                            best_err = acc_err
                            best_cuts = list(cur_cuts)
                    return
                rem_k = K - idx_k
                max_end = ncols - (rem_k - 1) * min_span_cells
                t_c = float(target_cum[idx_k])
                for c_end in range(start_col + min_span_cells, max_end + 1):
                    if not is_valid_slice(start_col, c_end, comp_has_corr):
                        continue
                    err = ((pref_counts[c_end] - t_c) / max(1.0, total_c)) ** 2
                    cur_cuts.append(c_end)
                    search_cuts(idx_k + 1, c_end, acc_err + err, cur_cuts)
                    cur_cuts.pop()

            search_cuts(0, 0, 0.0, [])
            if best_cuts is not None:
                bounds = [0] + best_cuts + [ncols]
                chosen_assigned = {k: slice_pts(bounds[k], bounds[k + 1]) for k in range(K)}
            else:
                # Merge smallest-weight adjacent pair so remaining rooms stay generous & unpinched
                drop_i = min(range(len(chosen_tpls)), key=lambda i: chosen_tpls[i][3])
                if drop_i == 0:
                    chosen_tpls[1] = (chosen_tpls[1][0], chosen_tpls[1][1], chosen_tpls[1][2], chosen_tpls[1][3] + chosen_tpls[0][3])
                else:
                    chosen_tpls[drop_i - 1] = (chosen_tpls[drop_i - 1][0], chosen_tpls[drop_i - 1][1], chosen_tpls[drop_i - 1][2], chosen_tpls[drop_i - 1][3] + chosen_tpls[drop_i][3])
                chosen_tpls.pop(drop_i)

        if chosen_assigned is None:
            chosen_tpls = [chosen_tpls[0]]
            chosen_assigned = {0: comp}

        for k, (tname, tdept, tfix, _) in enumerate(chosen_tpls):
            pts = chosen_assigned[k]
            if not pts:
                continue
            rid_cur = rid
            rid += 1
            for cz, cx in pts:
                grid[cz, cx] = rid_cur
            has_w = False
            if is_dorsal and win_xs:
                rx0 = min(xs[x] for _, x in pts)
                rx1 = max(xs[x] for _, x in pts)
                has_w = any(not (rx1 < wa or rx0 > wb) for wa, wb in win_xs)
            rooms[rid_cur] = Room(
                rid=rid_cur,
                code=DEPT_STYLE[tdept]["tag"],
                name=tname,
                dept=tdept,
                cells=pts,
                fixture=tfix,
                has_window=has_w,
            )

    return rid


def _ensure_connectivity_and_cleanup(
    grid: np.ndarray,
    hab: np.ndarray,
    rooms: dict[int, Room],
    cell: float,
) -> list[tuple[float, float, str, int, int]]:
    """Verify every room reaches corridor/shafts, carve short spurs if needed, and compute door positions."""
    H, W = grid.shape
    # Absorb any leftover -2 cells inside hab into neighboring corridor or room
    changed = True
    while changed:
        changed = False
        for z in range(H):
            for x in range(W):
                if grid[z, x] == -2:
                    for dz, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        nz, nx = z + dz, x + dx
                        if 0 <= nz < H and 0 <= nx < W and grid[nz, nx] >= 0:
                            nid = int(grid[nz, nx])
                            if nid > 0 and (rooms[nid].is_shaft or rooms[nid].is_void):
                                continue
                            grid[z, x] = nid
                            if nid > 0 and nid in rooms:
                                rooms[nid].cells.append((z, x))
                            changed = True
                            break

    # Fix any disconnected sub-island of a single room ID by splitting or absorbing
    for rid_k in list(rooms.keys()):
        r = rooms[rid_k]
        if not r.cells:
            del rooms[rid_k]
            continue
        cset = set(r.cells)
        vis = set()
        comps: list[list[tuple[int, int]]] = []
        for p in r.cells:
            if p not in vis:
                comp = []
                q = deque([p])
                vis.add(p)
                while q:
                    cz, cx = q.popleft()
                    comp.append((cz, cx))
                    for dz, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        np_p = (cz + dz, cx + dx)
                        if np_p in cset and np_p not in vis:
                            vis.add(np_p)
                            q.append(np_p)
                comps.append(comp)
        if len(comps) > 1:
            comps.sort(key=lambda c: -len(c))
            r.cells = comps[0]
            for extra in comps[1:]:
                # Absorb tiny split fragments into neighbor
                for cz, cx in extra:
                    absorbed = False
                    for dz, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        nz, nx = cz + dz, cx + dx
                        if 0 <= nz < H and 0 <= nx < W and grid[nz, nx] >= 0 and grid[nz, nx] != rid_k:
                            nid = int(grid[nz, nx])
                            grid[cz, cx] = nid
                            if nid > 0 and nid in rooms:
                                rooms[nid].cells.append((cz, cx))
                            absorbed = True
                            break
                    if not absorbed:
                        grid[cz, cx] = 0

    # Ensure every non-void/non-wet-riser room touches corridor (0) or a navigable adjacent room
    # Build room adjacency graph across shared cell edges
    def build_adj() -> dict[int, dict[int, list[tuple[int, int, int, int]]]]:
        adj: dict[int, dict[int, list[tuple[int, int, int, int]]]] = {0: {}}
        for rk in rooms:
            adj[rk] = {}
        for z in range(H):
            for x in range(W):
                a = int(grid[z, x])
                if a < 0:
                    continue
                for dz, dx in ((0, 1), (1, 0)):
                    nz, nx = z + dz, x + dx
                    if 0 <= nz < H and 0 <= nx < W:
                        b = int(grid[nz, nx])
                        if b >= 0 and a != b:
                            adj[a].setdefault(b, []).append((z, x, nz, nx))
                            adj[b].setdefault(a, []).append((nz, nx, z, x))
        return adj

    adj = build_adj()

    # Connect via BFS from corridor (0) or from any shaft if no corridor (e.g. Deck 15/Bridge)
    seeds = [0] if (grid == 0).any() else [rk for rk, r in rooms.items() if r.is_shaft or r.fixture == "bridge"]
    if not seeds and rooms:
        seeds = [next(iter(rooms.keys()))]

    reachable = set(seeds)
    q = deque(seeds)
    while q:
        cur = q.popleft()
        for nb in adj.get(cur, {}):
            # Don't route walkability *through* solid shaft enclosures or wet riser
            if nb > 0 and rooms[nb].fixture in ("wet_riser", "turbolift", "main_stairs", "aux_stairs", "ladder"):
                reachable.add(nb)
                continue
            if nb not in reachable:
                reachable.add(nb)
                q.append(nb)

    # Check if any room isn't reachable (e.g., if isolated by shafts): convert a 1-cell border into corridor
    unreached = [rk for rk in rooms if rk not in reachable]
    for rk in unreached:
        for nb in adj.get(rk, {}):
            if nb in reachable:
                reachable.add(rk)
                break

    # Place clean bulkhead doors:
    # 1. Every room touching corridor (0) gets 1 door at midpoint of shared edge
    # 2. Every room NOT touching corridor (0) gets 1 door to a reachable neighbor room
    # 3. En-suite heads / airlocks / flight control get doors to their neighbor rooms too
    doors: list[tuple[float, float, str, int, int]] = []
    door_pairs: set[tuple[int, int]] = set()

    def _longest_edge_run(edges: list[tuple[int, int, int, int]]) -> tuple[float, float, str, int]:
        # Group into horizontal ('H': z0 != z1, constant (z0, z1), consecutive x0) and vertical ('V': x0 != x1, constant (x0, x1), consecutive z0)
        h_groups: dict[tuple[int, int], list[int]] = {}
        v_groups: dict[tuple[int, int], list[int]] = {}
        for z0, x0, z1, x1 in edges:
            if z0 != z1:
                h_groups.setdefault((z0, z1), []).append(x0)
            else:
                v_groups.setdefault((x0, x1), []).append(z0)
        # Rank longest contiguous run first, breaking ties toward South (+Z) face for shaft portals
        best = (0.0, 0.0, "H", 0)
        best_score_e = (-1, -1e9)
        for (z0, z1), xs_e in h_groups.items():
            s = sorted(set(xs_e))
            rs = prev = s[0]
            for xv in s[1:] + [None]:
                if xv is not None and xv == prev + 1:
                    prev = xv
                else:
                    ln = prev - rs + 1
                    sc = (ln, 0.5 * (z0 + z1))
                    if sc > best_score_e:
                        best_score_e = sc
                        best = (0.5 * (rs + prev), 0.5 * (z0 + z1), "H", ln)
                    if xv is not None:
                        rs = prev = xv
        for (x0, x1), zs_e in v_groups.items():
            s = sorted(set(zs_e))
            rs = prev = s[0]
            for zv in s[1:] + [None]:
                if zv is not None and zv == prev + 1:
                    prev = zv
                else:
                    ln = prev - rs + 1
                    sc = (ln, 0.5 * (rs + prev))
                    if sc > best_score_e:
                        best_score_e = sc
                        best = (0.5 * (x0 + x1), 0.5 * (rs + prev), "V", ln)
                    if zv is not None:
                        rs = prev = zv
        return best

    def add_door_between(a: int, b: int) -> None:
        key = (min(a, b), max(a, b))
        if key in door_pairs:
            return
        edges = adj.get(a, {}).get(b, [])
        if not edges:
            return
        fx, fz, orient, _ = _longest_edge_run(edges)
        doors.append((fx, fz, orient, a, b))
        door_pairs.add(key)

    for rk, r in rooms.items():
        if r.fixture in ("wet_riser", "hangar_void", "core_void"):
            continue
        if 0 in adj.get(rk, {}):
            add_door_between(0, rk)
        else:
            # Find reachable neighbor (preferring non-shaft neighbor if possible, else bridge/shaft)
            nbs = [nb for nb in adj.get(rk, {}) if nb in reachable and (nb == 0 or rooms[nb].fixture != "wet_riser")]
            if nbs:
                nbs.sort(key=lambda nb: -_longest_edge_run(adj[rk][nb])[3])
                add_door_between(rk, nbs[0])

    # On bridge/no-corridor decks, connect shafts directly to the bridge room
    if not (grid == 0).any():
        for rk, r in rooms.items():
            if r.is_shaft:
                for nb in adj.get(rk, {}):
                    if nb > 0 and not rooms[nb].is_shaft and rooms[nb].fixture != "wet_riser":
                        add_door_between(rk, nb)

    return doors


def build_deck_plan(
    deck_data: dict[str, Any],
    spec: dict[str, Any],
    shafts: dict[str, Any],
    xs: np.ndarray,
    zs: np.ndarray,
    cell: float,
) -> DeckPlan:
    hab = deck_data["hab_mask"]
    H, W = hab.shape
    grid = np.where(hab, -2, -1).astype(np.int32)
    rooms: dict[int, Room] = {}
    rid = 1
    dn = deck_data["deck_num"]

    # 1. Stamp continuous vertical shafts
    if dn in shafts["primary_decks"]:
        if shafts["turbolift"] is not None:
            pts = _stamp_box(grid, hab, shafts["turbolift"], rid)
            if pts:
                rooms[rid] = Room(rid, "TL", "TURBOLIFT", "shaft", pts, fixture="turbolift", is_shaft=True)
                rid += 1
        if shafts["main_stairs"] is not None:
            pts = _stamp_box(grid, hab, shafts["main_stairs"], rid)
            if pts:
                rooms[rid] = Room(rid, "ST", "MAIN STAIRS", "shaft", pts, fixture="main_stairs", is_shaft=True)
                rid += 1
        if dn in shafts.get("wet_decks", shafts["primary_decks"]) and shafts["wet_riser"] is not None:
            pts = _stamp_box(grid, hab, shafts["wet_riser"], rid)
            if pts:
                rooms[rid] = Room(rid, "WR", "WET RISER", "utility", pts, fixture="wet_riser", is_shaft=True)
                rid += 1
    if dn in shafts["aux_decks"] and shafts["aux_stairs"] is not None:
        pts = _stamp_box(grid, hab, shafts["aux_stairs"], rid)
        if pts:
            rooms[rid] = Room(rid, "ST", "AUX STAIRS", "shaft", pts, fixture="aux_stairs", is_shaft=True)
            rid += 1

    # 2. Stamp multi-deck voids (Port Shuttle Bay or Center Warp Core)
    if "port_void" in spec:
        vname, vdept, vfix = spec["port_void"]
        # Port side wing/fuselage bay strictly left of turbolift / wet_riser
        tl_x0 = shafts["turbolift"][0] if shafts["turbolift"] else W // 2 - 4
        if shafts.get("wet_riser") is not None:
            tl_x0 = min(tl_x0, shafts["wet_riser"][0])
        vx0 = 0
        vx1 = max(2, tl_x0 - 1)
        # Keep bay spanning full curved port fuselage down to ventral edge so no skinny corridor tail leaks below
        z_rows = np.where(hab[:, vx0:vx1].sum(axis=1) >= max(4, round(3.0 / cell)))[0]
        if len(z_rows) >= 4:
            vz0, vz1 = int(z_rows[0]), H
            pts = _stamp_box(grid, hab, (vx0, vx1, vz0, vz1), rid)
            if pts:
                rooms[rid] = Room(rid, DEPT_STYLE[vdept]["tag"], vname, vdept, pts, fixture=vfix, is_void=("void" in vfix))
                rid += 1

    if "center_void" in spec:
        vname, vdept, vfix = spec["center_void"]
        cx = int(np.argmin(np.abs(xs - 0.0)))
        tl_x1 = shafts["turbolift"][1] if shafts["turbolift"] else cx - 2
        ms_x0 = shafts["main_stairs"][0] if shafts["main_stairs"] else cx + 2
        vx0 = max(0, tl_x1)
        vx1 = min(W, ms_x0)
        if vx1 - vx0 < max(3, round(2.0 / cell)):
            vx0 = max(0, cx - round(1.5 / cell))
            vx1 = min(W, cx + round(1.5 / cell))
        z_rows = np.where(hab[:, vx0:vx1].any(axis=1))[0]
        if len(z_rows) >= 2:
            vz0 = int(z_rows[0])
            vz1 = min(int(z_rows[-1]) + 1, shafts["corr_z0"])
            if vz1 - vz0 < 2:
                vz1 = min(H, vz0 + max(3, round(2.5 / cell)))
            pts = _stamp_box(grid, hab, (vx0, vx1, vz0, vz1), rid)
            if pts:
                rooms[rid] = Room(rid, DEPT_STYLE[vdept]["tag"], vname, vdept, pts, fixture=vfix, is_void=("void" in vfix))
                rid += 1

    # 3. Carve Main Corridor (id = 0) unless deck is open Bridge or tiny Nose Loft
    cz0, cz1 = shafts["corr_z0"], shafts["corr_z1"]
    if not spec.get("no_corr") and not spec.get("bridge_open"):
        # Span corridor horizontally across fuselage while stopping 3m shy of outer tips for end rooms
        row_x = np.where(hab[cz0:cz1, :].any(axis=0))[0]
        if len(row_x) > 0:
            x_min_c = int(row_x[0])
            x_max_c = int(row_x[-1]) + 1
            margin = round(3.0 / cell)
            if x_max_c - x_min_c > margin * 2 + 6:
                cx_a = x_min_c + margin
                cx_b = x_max_c - margin
            else:
                cx_a, cx_b = x_min_c, x_max_c
            # Ensure corridor connects to all shafts & voids on this deck
            for r in rooms.values():
                xs_r = [px for _, px in r.cells]
                cx_a = min(cx_a, min(xs_r))
                cx_b = max(cx_b, max(xs_r) + 1)
            for z in range(cz0, cz1):
                for x in range(cx_a, cx_b):
                    if hab[z, x] and grid[z, x] == -2:
                        grid[z, x] = 0

    # 4. Partition Dorsal Zone (Z < cz1, -Z direction = windows/canopy) and Ventral Zone (Z >= cz1)
    wet_cx = None
    if shafts["wet_riser"] is not None:
        wet_cx = 0.5 * (xs[shafts["wet_riser"][0]] + xs[min(W - 1, shafts["wet_riser"][1] - 1)])

    if spec.get("no_corr"):
        # Tiny Nose Avionics Loft: hatch + avionics room
        all_z = np.arange(H)
        rid = _partition_band(grid, hab, all_z, spec["dorsal"], rid, rooms, cell, xs, zs, wet_cx, deck_data["win_xs"] + deck_data["canopy_xs"], True)
    elif spec.get("bridge_open"):
        # Bridge occupies dorsal + central floor around shafts; head tucked on starboard flank
        all_z = np.arange(H)
        rid = _partition_band(
            grid, hab, all_z,
            spec["dorsal"] + spec.get("ventral", []),
            rid, rooms, cell, xs, zs, None, deck_data["canopy_xs"] + deck_data["win_xs"], True,
        )
    else:
        dorsal_z = np.arange(0, cz1)
        ventral_z = np.arange(cz1, H)
        rid = _partition_band(
            grid, hab, dorsal_z, spec["dorsal"], rid, rooms, cell, xs, zs,
            wet_cx, deck_data["win_xs"] + deck_data["canopy_xs"], True,
        )
        # Aft depth gate: keep ventral pockets only where contiguous depth >= 2.5m AND width >= 4.0m.
        # Shallower aft crescents become wide curved corridor promenades instead of cramped closets!
        ventral_tpls = spec.get("ventral", [])
        if ventral_tpls:
            min_d_cells = max(5, round(2.5 / cell))
            min_w_cells = max(8, round(4.0 / cell))
            deep_cols = np.zeros(W, dtype=bool)
            for x in range(W):
                col_ok = True
                run = 0
                # Require contiguous free corridor-adjacent ventral cells starting right at cz1 (or free hab)
                for z in range(cz1, H):
                    if hab[z, x] and grid[z, x] == -2:
                        run += 1
                    else:
                        break
                if run >= min_d_cells and (grid[cz1 - 1, x] == 0 if cz1 > 0 else True):
                    deep_cols[x] = True
            # Keep only wide contiguous runs >= min_w_cells
            keep_cols = np.zeros(W, dtype=bool)
            x = 0
            while x < W:
                if deep_cols[x]:
                    x2 = x + 1
                    while x2 < W and deep_cols[x2]:
                        x2 += 1
                    if x2 - x >= min_w_cells:
                        keep_cols[x:x2] = True
                    x = x2
                else:
                    x += 1
            for z in ventral_z:
                for x in range(W):
                    if hab[z, x] and grid[z, x] == -2 and not keep_cols[x]:
                        grid[z, x] = 0
            if keep_cols.any():
                rid = _partition_band(
                    grid, hab, ventral_z, ventral_tpls, rid, rooms, cell, xs, zs,
                    wet_cx, [], False,
                )
        else:
            for z in ventral_z:
                for x in range(W):
                    if hab[z, x] and grid[z, x] == -2:
                        grid[z, x] = 0

    # 5. Cleanup & Doors
    doors = _ensure_connectivity_and_cleanup(grid, hab, rooms, cell)
    # Convert door cell-midpoints into world meters (X, Z)
    doors_m: list[tuple[float, float, str, int, int]] = []
    for fx, fz, orient, a, b in doors:
        mx = float(xs[0] + fx * cell)
        mz = float(zs[0] + fz * cell)
        doors_m.append((mx, mz, orient, a, b))

    return DeckPlan(
        deck_num=dn,
        y0=deck_data["y0"],
        y1=deck_data["y1"],
        title=spec["title"],
        subtitle=spec["subtitle"],
        raw_mask=deck_data["raw_mask"],
        hab_mask=hab,
        wing_mask=deck_data["raw_mask"] & (~hab),
        hull_segs=deck_data["hull_segs"],
        grid=grid,
        rooms=rooms,
        doors=doors_m,
        win_xs=deck_data["win_xs"],
        canopy_xs=deck_data["canopy_xs"],
        bussard_xs=deck_data["bussard_xs"],
        win_spans=deck_data["win_spans"],
        canopy_spans=deck_data["canopy_spans"],
        hull_area_m2=deck_data["raw_area"],
        hab_area_m2=deck_data["hab_area"],
        outer_contour_m=deck_data.get("outer_contour_m", []),
    )


# ---------------------------------------------------------------------------
# CAD Architectural Fixture Renderer (Inside Each Room Polygon)
# ---------------------------------------------------------------------------

def _draw_room_fixtures(
    ax: plt.Axes,
    room: Room,
    grid: np.ndarray,
    xs: np.ndarray,
    zs: np.ndarray,
    cell: float,
) -> None:
    """Draw crisp Star Trek blueprint architectural symbols inside the room's bounding box."""
    if not room.cells:
        return
    z_coords = [zs[z] for z, _ in room.cells]
    x_coords = [xs[x] for _, x in room.cells]
    x0, x1 = min(x_coords) - cell * 0.5, max(x_coords) + cell * 0.5
    z0, z1 = min(z_coords) - cell * 0.5, max(z_coords) + cell * 0.5
    cx, cz = 0.5 * (x0 + x1), 0.5 * (z0 + z1)
    rw, rd = x1 - x0, z1 - z0
    fx = room.fixture

    # Helper to test if a point is strictly inside this room's cell set
    cell_set = set(room.cells)

    def inside(px: float, pz: float) -> bool:
        ix = int(round((px - xs[0]) / cell))
        iz = int(round((pz - zs[0]) / cell))
        return (iz, ix) in cell_set

    line_col = "#79C2EB"
    accent_col = LCARS_AMBER
    cyan_col = LCARS_CYAN

    if fx == "turbolift":
        s = min(rw, rd) * 0.34
        ax.add_patch(patches.FancyBboxPatch((cx - s, cz - s), 2 * s, 2 * s, boxstyle="round,pad=0.05",
                                            fill=False, edgecolor=cyan_col, lw=1.1, zorder=6))
        ax.plot([cx - s, cx + s], [cz - s, cz + s], color=cyan_col, lw=0.7, alpha=0.8, zorder=6)
        ax.plot([cx - s, cx + s], [cz + s, cz - s], color=cyan_col, lw=0.7, alpha=0.8, zorder=6)

    elif fx in ("main_stairs", "aux_stairs"):
        # Parallel stair treads + U-turn divider + directional arrow
        pad = 0.18
        sx0, sx1 = x0 + pad, x1 - pad
        sz0, sz1 = z0 + pad, z1 - pad
        n_treads = max(5, int((sx1 - sx0) / 0.28))
        for ti in range(n_treads + 1):
            tx = sx0 + (sx1 - sx0) * (ti / n_treads)
            ax.plot([tx, tx], [sz0, sz1], color=accent_col, lw=0.65, zorder=6)
        ax.plot([sx0, sx1], [cz, cz], color=accent_col, lw=0.9, zorder=6)
        ax.annotate("", xy=(sx1 - 0.1, sz0 + (cz - sz0) * 0.5), xytext=(sx0 + 0.1, sz0 + (cz - sz0) * 0.5),
                    arrowprops=dict(arrowstyle="->", color=BONE_WHITE, lw=0.8), zorder=7)

    elif fx == "wet_riser":
        ax.plot([x0, x1], [z0, z1], color="#5ED1E0", lw=0.8, ls=":", zorder=6)
        ax.plot([x0, x1], [z1, z0], color="#5ED1E0", lw=0.8, ls=":", zorder=6)
        ax.add_patch(patches.Circle((cx, cz), min(rw, rd) * 0.25, fill=True, facecolor="#144452", edgecolor="#5ED1E0", lw=0.8, zorder=6))

    elif fx in ("warp_core", "core_void"):
        r_outer = min(rw, rd) * 0.36
        for mul, col, ls in [(1.0, accent_col, "-"), (0.68, cyan_col, "--"), (0.36, BONE_WHITE, "-")]:
            ax.add_patch(patches.Circle((cx, cz), r_outer * mul, fill=False, edgecolor=col, lw=1.0, ls=ls, zorder=6))
        if fx == "warp_core":
            ax.add_patch(patches.Circle((cx, cz), r_outer * 0.26, facecolor=cyan_col, alpha=0.55, edgecolor=BONE_WHITE, lw=0.8, zorder=6))
        # Radial catwalk crossbars
        for ang in (0, 45, 90, 135):
            a = math.radians(ang)
            ax.plot([cx - math.cos(a) * r_outer, cx + math.cos(a) * r_outer],
                    [cz - math.sin(a) * r_outer, cz + math.sin(a) * r_outer], color=accent_col, lw=0.5, alpha=0.6, zorder=5)

    elif fx in ("shuttle_bay", "hangar_void"):
        # Landing pad brackets & dashed gantry rails
        pad_w = min(rw * 0.72, 6.2)
        pad_d = min(rd * 0.68, 3.6)
        px0, px1 = cx - pad_w * 0.5, cx + pad_w * 0.5
        pz0, pz1 = cz - pad_d * 0.5, cz + pad_d * 0.5
        ax.add_patch(patches.Rectangle((px0, pz0), pad_w, pad_d, fill=False, edgecolor=accent_col, lw=0.85, ls="--", zorder=5))
        # Overhead crane rails
        ax.plot([x0 + 0.4, x1 - 0.4], [pz0 - 0.3, pz0 - 0.3], color="#63A8CC", lw=0.7, ls=":", zorder=5)
        ax.plot([x0 + 0.4, x1 - 0.4], [pz1 + 0.3, pz1 + 0.3], color="#63A8CC", lw=0.7, ls=":", zorder=5)
        if fx == "shuttle_bay":
            # Compact Runabout / Shuttle silhouette parked on landing pad
            sh = np.array([
                [cx - pad_w * 0.38, cz - pad_d * 0.18],
                [cx + pad_w * 0.18, cz - pad_d * 0.24],
                [cx + pad_w * 0.40, cz],
                [cx + pad_w * 0.18, cz + pad_d * 0.24],
                [cx - pad_w * 0.38, cz + pad_d * 0.18],
            ])
            ax.add_patch(patches.Polygon(sh, closed=True, facecolor="#1F4159", edgecolor=cyan_col, lw=0.95, zorder=6))
            # Twin shuttle nacelles
            for sy in (-pad_d * 0.28, pad_d * 0.22):
                ax.add_patch(patches.Rectangle((cx - pad_w * 0.32, cz + sy), pad_w * 0.42, pad_d * 0.08,
                                               facecolor="#2C5A78", edgecolor=accent_col, lw=0.6, zorder=6))

    elif fx == "bridge":
        # Curved forward console arc facing dorsal (-Z, top of plot) + Captain chair + ops wing desks
        arc_r = min(rw * 0.32, rd * 0.55)
        th = np.linspace(math.pi * 1.15, math.pi * 1.85, 24)
        ax.plot(cx + np.cos(th) * arc_r, cz - rd * 0.05 + np.sin(th) * (arc_r * 0.55), color=cyan_col, lw=1.6, zorder=6)
        # Captain's Command Chair
        ax.add_patch(patches.Rectangle((cx - 0.45, cz - 0.15), 0.9, 0.85, facecolor="#244E78", edgecolor=accent_col, lw=0.9, zorder=6))
        # Helm/Ops seats
        for sx in (-0.85, 0.85):
            ax.add_patch(patches.Circle((cx + sx, cz - rd * 0.22), 0.28, facecolor="#1E3F61", edgecolor=cyan_col, lw=0.7, zorder=6))

    elif fx in ("head", "showers"):
        # Toilet stall circles + sink counter along edge + shower drain squares
        n_stalls = 2 if rw > 2.2 else 1
        for i in range(n_stalls):
            tx = x0 + 0.55 + i * 0.9
            tz = z0 + 0.45
            if inside(tx, tz):
                ax.add_patch(patches.Rectangle((tx - 0.35, tz - 0.30), 0.70, 0.65, fill=False, edgecolor="#5ED1E0", lw=0.6, zorder=6))
                ax.add_patch(patches.Circle((tx, tz), 0.16, fill=False, edgecolor=BONE_WHITE, lw=0.6, zorder=6))
        if fx == "showers" and rd > 1.4:
            for i in range(2):
                sx = x1 - 0.65 - i * 0.85
                sz = z1 - 0.55
                if inside(sx, sz):
                    ax.add_patch(patches.Rectangle((sx - 0.35, sz - 0.35), 0.70, 0.70, fill=False, edgecolor=cyan_col, lw=0.65, zorder=6))
                    ax.plot([sx - 0.25, sx + 0.25], [sz - 0.25, sz + 0.25], color=cyan_col, lw=0.5, zorder=6)

    elif fx in ("bunk2", "bunk4", "officer_cabin"):
        # Bunks + Desk inside cell bounds
        bunks = 2 if fx in ("bunk2", "bunk4") else 1
        bx0 = x0 + 0.35
        for bi in range(bunks):
            bz = z0 + 0.45 + bi * 1.15
            if inside(bx0 + 0.6, bz + 0.2) and bx0 + 1.5 < x1 - 0.2:
                ax.add_patch(patches.Rectangle((bx0, bz), 1.45, 0.68, facecolor="#2C244A", edgecolor="#9B8EF0", lw=0.7, zorder=6))
                ax.add_patch(patches.Rectangle((bx0 + 0.08, bz + 0.10), 0.32, 0.48, facecolor="#CFC9FF", edgecolor="none", alpha=0.55, zorder=6))
        # Desk on opposite side
        dx = x1 - 1.15
        dz = cz - 0.35
        if inside(dx + 0.4, dz + 0.35) and dx > bx0 + 1.55:
            ax.add_patch(patches.Rectangle((dx, dz), 0.85, 0.65, facecolor="#263A52", edgecolor=line_col, lw=0.65, zorder=6))

    elif fx == "sickbay":
        # 3 Biobeds lined up in dorsal row
        for bi in range(3):
            bx = x0 + 0.75 + bi * ((rw - 1.5) / 2.4)
            bz = cz - 0.6
            if inside(bx + 0.4, bz + 0.5):
                ax.add_patch(patches.Rectangle((bx, bz), 0.85, 1.55, facecolor="#18474D", edgecolor="#62F2C8", lw=0.75, zorder=6))
                ax.add_patch(patches.Rectangle((bx + 0.12, bz + 0.10), 0.60, 0.30, facecolor="#9FFAE0", alpha=0.55, zorder=6))

    elif fx in ("astrometrics", "briefing"):
        # Central Holo-Table / Conference Table
        r_t = min(rw, rd) * 0.28
        ax.add_patch(patches.Circle((cx, cz), r_t, facecolor="#143D4D", edgecolor=cyan_col, lw=0.9, zorder=6))
        ax.add_patch(patches.Circle((cx, cz), r_t * 0.45, fill=False, edgecolor=accent_col, lw=0.65, ls="--", zorder=6))

    elif fx in ("lounge", "mess"):
        # Round cafe/mess tables + curved bar in lounge
        n_tbl = 3 if rw > 4.5 else 2
        for ti in range(n_tbl):
            tx = x0 + rw * (ti + 1) / (n_tbl + 1)
            tz = cz + (0.4 if fx == "lounge" else 0.0)
            if inside(tx, tz):
                ax.add_patch(patches.Circle((tx, tz), 0.48, facecolor="#2F264A", edgecolor="#C79BFF", lw=0.7, zorder=6))
        if fx == "lounge" and rd > 2.2:
            ax.plot([x0 + 0.5, x1 - 0.5], [z0 + 0.6, z0 + 0.6], color=accent_col, lw=1.2, zorder=6)

    elif fx == "cargo":
        # Palletized cargo crate blocks
        for ci, (ox, oz) in enumerate([(-0.9, -0.7), (0.5, -0.7), (-0.9, 0.5), (0.5, 0.5)]):
            px, pz = cx + ox, cz + oz
            if inside(px + 0.35, pz + 0.35):
                ax.add_patch(patches.Rectangle((px, pz), 0.95, 0.85, facecolor="#20374A", edgecolor="#74C7E3", lw=0.65, zorder=6))
                ax.plot([px, px + 0.95], [pz, pz + 0.85], color="#74C7E3", lw=0.4, alpha=0.6, zorder=6)

    elif fx in ("lab", "hydroponics", "galley", "workshop", "eps", "lifesupport", "computer", "armory", "brig", "cargo", "drone_ctrl", "tactical", "flight_ctrl", "airlock", "eva", "laundry", "gym"):
        # Clean workbench / rack / bay rectangles inside room footprint
        w_b = min(rw * 0.55, 2.6)
        d_b = min(rd * 0.36, 1.1)
        if inside(cx, cz):
            ax.add_patch(patches.Rectangle((cx - w_b * 0.5, cz - d_b * 0.5), w_b, d_b,
                                           fill=False, edgecolor=line_col, lw=0.65, alpha=0.75, zorder=5))
        if fx == "brig":
            for bx in np.linspace(cx - w_b * 0.4, cx + w_b * 0.4, 5):
                ax.plot([bx, bx], [cz - d_b * 0.5, cz + d_b * 0.5], color=LCARS_CORAL, lw=0.7, zorder=6)


# ---------------------------------------------------------------------------
# Star Trek / Coalition Technical Blueprint Renderer
# ---------------------------------------------------------------------------

def _draw_cutaway_msd(
    ax_plan: plt.Axes,
    ax_prof: plt.Axes,
    hull: dict[str, Any],
    decks: list[DeckPlan],
    shafts: dict[str, Any],
    xs: np.ndarray,
    zs: np.ndarray,
    cell: float,
) -> None:
    """Draw upright Dorsal Planform (X vs Y) and Profile Side (Z vs Y) MSD cutaways."""
    bmin, bmax = hull["bounds_min"], hull["bounds_max"]
    ymin, ymax = float(bmin[1]) - 1.5, float(bmax[1]) + 1.5
    xmax = max(abs(float(bmin[0])), abs(float(bmax[0]))) * 1.08
    zmin, zmax = float(bmin[2]) - 1.5, float(bmax[2]) + 1.5

    # Gather outer hull silhouettes along Y by scanning deck slices + dense Y steps
    y_samples = np.linspace(float(bmin[1]) + 0.4, float(bmax[1]) - 0.4, 90)
    plan_x_lo, plan_x_hi, plan_y = [], [], []
    prof_z_lo, prof_z_hi, prof_y = [], [], []

    # Fast vertex-envelope fallback + exact triangle-slice envelope for outer silhouette
    all_tris = np.vstack([c["tris"] for c in hull["components"]])
    for yv in y_samples:
        segs = slice_segments_y(all_tris, float(yv))
        if len(segs) > 0:
            pts = segs.reshape(-1, 2)
            plan_y.append(yv)
            plan_x_lo.append(float(pts[:, 0].min()))
            plan_x_hi.append(float(pts[:, 0].max()))
            prof_y.append(yv)
            prof_z_lo.append(float(pts[:, 1].min()))
            prof_z_hi.append(float(pts[:, 1].max()))

    for ax in (ax_plan, ax_prof):
        ax.set_facecolor(PANEL_BG)
        ax.set_ylim(ymin, ymax)
        for spine in ax.spines.values():
            spine.set_color(LCARS_SLATE)
            spine.set_linewidth(0.8)
        ax.tick_params(colors=DIM_TEXT, labelsize=6.5)

    # --- 1. Dorsal Planform Cutaway (X vs Y) ---
    ax_plan.set_xlim(-xmax, xmax)
    ax_plan.set_title("DORSAL PLANFORM CUTAWAY (X / Y)", color=LCARS_CYAN, fontsize=8.5, fontweight="bold", family="monospace", pad=6)
    ax_plan.set_xlabel("BEAM X (m)", color=DIM_TEXT, fontsize=6.5, family="monospace")
    ax_plan.set_ylabel("STATION Y (m)", color=DIM_TEXT, fontsize=6.5, family="monospace")

    if plan_y:
        ax_plan.fill_betweenx(plan_y, plan_x_lo, plan_x_hi, facecolor="#112236", edgecolor=HULL_OUTLINE, lw=1.2, zorder=2)

    # Draw habitable deck slabs + key features inside planform
    for dp in decks:
        ix = np.where(dp.hab_mask.any(axis=0))[0]
        if len(ix):
            hx0, hx1 = xs[ix[0]] - cell * 0.5, xs[ix[-1]] + cell * 0.5
            ax_plan.add_patch(patches.Rectangle((hx0, dp.y0 + 0.15), hx1 - hx0, (dp.y1 - dp.y0) - 0.3,
                                                facecolor="#19334D", edgecolor="#4884B0", lw=0.55, alpha=0.85, zorder=3))
        # Mark deck datum line
        ax_plan.axhline(dp.y0, color="#24476B", lw=0.45, ls=":", zorder=2)
        ax_plan.text(-xmax * 0.96, dp.y0 + 1.0, f"D{dp.deck_num:02d}", color=LCARS_AMBER, fontsize=5.8, family="monospace", fontweight="bold", zorder=8)

        # Highlight Shuttle Bay 2-deck void & Warp Core
        for r in dp.rooms.values():
            if r.fixture in ("shuttle_bay", "hangar_void", "warp_core", "core_void"):
                rx_i = [xs[x] for _, x in r.cells]
                col = LCARS_AMBER if "shuttle" in r.fixture or "hangar" in r.fixture else LCARS_CYAN
                ax_plan.add_patch(patches.Rectangle((min(rx_i) - cell * 0.4, dp.y0 + 0.25),
                                                    (max(rx_i) - min(rx_i)) + cell * 0.8, (dp.y1 - dp.y0) - 0.5,
                                                    facecolor=col, alpha=0.22, edgecolor=col, lw=0.8, zorder=5))

    # Continuous Vertical Shafts overlaid on MSD Planform
    y_bot = decks[0].y0 + 0.2
    y_top = decks[max(0, len(shafts["primary_decks"]) - 1)].y1 - 0.2
    if shafts["turbolift"] is not None:
        tx0, tx1, _, _ = shafts["turbolift"]
        ax_plan.add_patch(patches.Rectangle((xs[tx0] - cell * 0.5, y_bot), (tx1 - tx0) * cell, y_top - y_bot,
                                            facecolor=LCARS_CYAN, alpha=0.30, edgecolor=LCARS_CYAN, lw=1.0, zorder=6))
    if shafts["main_stairs"] is not None:
        sx0, sx1, _, _ = shafts["main_stairs"]
        ax_plan.add_patch(patches.Rectangle((xs[sx0] - cell * 0.5, y_bot), (sx1 - sx0) * cell, y_top - y_bot,
                                            facecolor=LCARS_AMBER, alpha=0.28, edgecolor=LCARS_AMBER, lw=1.0, zorder=6))
    if shafts["wet_riser"] is not None:
        wx0, wx1, _, _ = shafts["wet_riser"]
        y_w0 = decks[1].y0 if len(decks) > 1 else y_bot
        ax_plan.add_patch(patches.Rectangle((xs[wx0] - cell * 0.5, y_w0), (wx1 - wx0) * cell, y_top - y_w0,
                                            facecolor="#5ED1E0", alpha=0.35, edgecolor="#5ED1E0", lw=0.8, ls="--", zorder=6))

    # --- 2. Profile Side Cutaway (Z vs Y, with Dorsal -Z left & Ventral +Z right) ---
    ax_prof.set_xlim(zmin, zmax)
    ax_prof.set_title("PROFILE CUTAWAY (DORSAL / VENTRAL)", color=LCARS_CYAN, fontsize=8.5, fontweight="bold", family="monospace", pad=6)
    ax_prof.set_xlabel("DORSAL (-)  Z (m)  VENTRAL (+)", color=DIM_TEXT, fontsize=6.5, family="monospace")

    if prof_y:
        ax_prof.fill_betweenx(prof_y, prof_z_lo, prof_z_hi, facecolor="#112236", edgecolor=HULL_OUTLINE, lw=1.2, zorder=2)

    for dp in decks:
        iz = np.where(dp.hab_mask.any(axis=1))[0]
        if len(iz):
            hz0, hz1 = zs[iz[0]] - cell * 0.5, zs[iz[-1]] + cell * 0.5
            ax_prof.add_patch(patches.Rectangle((hz0, dp.y0 + 0.15), hz1 - hz0, (dp.y1 - dp.y0) - 0.3,
                                                facecolor="#19334D", edgecolor="#4884B0", lw=0.55, alpha=0.85, zorder=3))
        ax_prof.axhline(dp.y0, color="#24476B", lw=0.45, ls=":", zorder=2)
        if dp.canopy_spans:
            zc = min(sp[3] for sp in dp.canopy_spans)
            ax_prof.plot([zc - 0.8, zc + 0.3], [dp.y0 + 1.9, dp.y0 + 1.9], color=CANOPY_CYAN, lw=2.4, zorder=7)
        elif dp.win_spans:
            zw = min(sp[3] for sp in dp.win_spans)
            ax_prof.plot([zw - 0.7, zw + 0.25], [dp.y0 + 1.9, dp.y0 + 1.9], color=WINDOW_WARM, lw=2.0, zorder=7)

    # Vertical shafts on Profile Cutaway
    for key, col, lbl in [("turbolift", LCARS_CYAN, "TL"), ("main_stairs", LCARS_AMBER, "ST"), ("wet_riser", "#5ED1E0", "WR")]:
        box = shafts[key]
        if box is not None:
            _, _, bz0, bz1 = box
            ax_prof.add_patch(patches.Rectangle((zs[bz0] - cell * 0.5, y_bot), (bz1 - bz0) * cell, y_top - y_bot,
                                                facecolor=col, alpha=0.28, edgecolor=col, lw=0.9, zorder=6))


def render_blueprint(
    hull_name: str,
    registry: str,
    hull: dict[str, Any],
    decks: list[DeckPlan],
    shafts: dict[str, Any],
    crew_manifest: list[dict[str, str]],
    xs: np.ndarray,
    zs: np.ndarray,
    cell: float,
    out_png: str,
) -> None:
    """Render the high-resolution Star Trek / Coalition Technical Manual blueprint PNG."""
    total_decks = len(decks)
    # Show all decks if <= 15 (2x8 grid); for huge capital ships (>15 decks) sample 15 key milestone decks cleanly
    if total_decks <= 15:
        sheet_decks = list(reversed(decks))
        sampled_note = ""
    else:
        idxs = np.unique(np.round(np.linspace(0, total_decks - 1, 15)).astype(int))
        sheet_decks = [decks[i] for i in reversed(idxs)]
        sampled_note = f" (SHOWING {len(sheet_decks)} KEY DECKS OF {total_decks} TOTAL — FULL {total_decks} DECKS IN JSON)"

    fig = plt.figure(figsize=(25.6, 18.0), dpi=150, facecolor=BG_NAVY)

    # Global GridSpec: top banner, left MSD column (~26%), right 2x8 deck floorplans (~74%)
    outer = fig.add_gridspec(nrows=2, ncols=2, height_ratios=[0.065, 0.935], width_ratios=[0.27, 0.73],
                             left=0.018, right=0.985, top=0.975, bottom=0.022, wspace=0.022, hspace=0.022)

    # --- Top LCARS Title Banner ---
    ax_banner = fig.add_subplot(outer[0, :])
    ax_banner.set_facecolor(BG_NAVY)
    ax_banner.axis("off")
    ax_banner.set_xlim(0, 100)
    ax_banner.set_ylim(0, 10)
    # LCARS header elbow bars
    ax_banner.add_patch(patches.FancyBboxPatch((0.2, 1.2), 14.5, 7.6, boxstyle="round,pad=0.2,rounding_size=1.8",
                                               facecolor=LCARS_AMBER, edgecolor="none"))
    ax_banner.add_patch(patches.Rectangle((15.4, 5.2), 84.4, 3.6, facecolor=LCARS_CYAN, edgecolor="none"))
    ax_banner.add_patch(patches.Rectangle((15.4, 1.2), 26.0, 3.0, facecolor=LCARS_SLATE, edgecolor="none"))
    ax_banner.text(7.45, 5.0, registry, color="#06101B", fontsize=19, fontweight="bold", family="monospace", ha="center", va="center")
    ax_banner.text(16.4, 7.0, f"COALITION FLEET TECHNICAL BUREAU // {hull_name} // VERTICAL TOWER DECK ARRANGEMENT{sampled_note}",
                   color="#06101B", fontsize=12.5, fontweight="bold", family="monospace", va="center")

    bmin, bmax = hull["bounds_min"], hull["bounds_max"]
    span = bmax - bmin
    total_hab = sum(d.hab_area_m2 for d in decks)
    ax_banner.text(42.5, 2.7,
                   f"LOA {span[1]:.2f}m  |  BEAM {span[0]:.2f}m  |  DEPTH {span[2]:.2f}m  |  {total_decks} TOWER DECKS  |  "
                   f"HABITABLE AREA {total_hab:.0f} m²  |  CREW {len(crew_manifest)}  |  CELL {cell:.2f}m",
                   color=BONE_WHITE, fontsize=9.8, fontweight="bold", family="monospace", va="center")
    ax_banner.text(16.4, 2.7, "DECKPLANS & CREW MANIFEST", color=BONE_WHITE, fontsize=9.0, fontweight="bold", family="monospace", va="center")

    # --- Left Column: MSD Cutaways + Symbol Legend + Scale ---
    left_gs = outer[1, 0].subgridspec(nrows=2, ncols=1, height_ratios=[0.74, 0.26], hspace=0.045)
    msd_gs = left_gs[0].subgridspec(nrows=1, ncols=2, wspace=0.14)
    ax_plan = fig.add_subplot(msd_gs[0, 0])
    ax_prof = fig.add_subplot(msd_gs[0, 1])
    _draw_cutaway_msd(ax_plan, ax_prof, hull, decks, shafts, xs, zs, cell)

    ax_leg = fig.add_subplot(left_gs[1])
    ax_leg.set_facecolor(PANEL_BG)
    ax_leg.set_xlim(0, 100)
    ax_leg.set_ylim(0, 100)
    ax_leg.set_xticks([])
    ax_leg.set_yticks([])
    for sp in ax_leg.spines.values():
        sp.set_color(LCARS_SLATE)
        sp.set_linewidth(0.8)

    ax_leg.text(3, 92, "ARCHITECTURAL KEY & VERTICAL SYSTEMS", color=LCARS_AMBER, fontsize=8.8, fontweight="bold", family="monospace")
    leg_items = [
        (3, 77, DEPT_STYLE["command"]["fill"], DEPT_STYLE["command"]["edge"], "Command / Tactical"),
        (3, 64, DEPT_STYLE["engineering"]["fill"], DEPT_STYLE["engineering"]["edge"], "Engineering / Power"),
        (3, 51, DEPT_STYLE["hangar"]["fill"], DEPT_STYLE["hangar"]["edge"], "Shuttle Bay / Cargo"),
        (3, 38, DEPT_STYLE["science"]["fill"], DEPT_STYLE["science"]["edge"], "Science / Medical"),
        (52, 77, DEPT_STYLE["quarters"]["fill"], DEPT_STYLE["quarters"]["edge"], "Quarters / Lounge"),
        (52, 64, DEPT_STYLE["utility"]["fill"], DEPT_STYLE["utility"]["edge"], "Heads / Wet Core"),
        (52, 51, WING_CAVITY_FILL, WING_CAVITY_EDGE, "Wing Fuel / RCS"),
        (52, 38, DEPT_STYLE["void"]["fill"], LCARS_AMBER, "2-Deck Open Void"),
    ]
    for lx, ly, fcol, ecol, lbl in leg_items:
        ax_leg.add_patch(patches.Rectangle((lx, ly - 3), 5.5, 7.5, facecolor=fcol, edgecolor=ecol, lw=1.0))
        ax_leg.text(lx + 7.5, ly + 0.5, lbl, color=BONE_WHITE, fontsize=7.6, family="monospace", va="center")

    # Symbol indicators
    ax_leg.plot([3, 8.5], [24, 24], color=LCARS_CYAN, lw=2.2)
    ax_leg.text(10.5, 24, "TL  Turbolift Spine", color=LCARS_CYAN, fontsize=7.4, family="monospace", va="center")
    ax_leg.plot([52, 57.5], [24, 24], color=LCARS_AMBER, lw=2.2)
    ax_leg.text(59.5, 24, "ST  Companionway Stairs", color=LCARS_AMBER, fontsize=7.4, family="monospace", va="center")
    ax_leg.plot([3, 8.5], [14, 14], color=WINDOW_WARM, lw=2.4)
    ax_leg.text(10.5, 14, "Hull Windows / Canopy", color=WINDOW_WARM, fontsize=7.4, family="monospace", va="center")
    ax_leg.plot([52, 57.5], [14, 14], color=DOOR_CYAN, lw=2.0)
    ax_leg.text(59.5, 14, "Bulkhead Sliding Door", color=DOOR_CYAN, fontsize=7.4, family="monospace", va="center")
    ax_leg.text(3, 4.5, "ORIENTATION:  UP = DORSAL (-Z)   |   DOWN = VENTRAL (+Z)   |   LEFT = PORT (-X)   |   RIGHT = STBD (+X)",
                color=DIM_TEXT, fontsize=6.6, family="monospace")

    # --- Right Area: 2 Columns x 8 Rows of Deck Floorplans (Shared Metric Scale!) ---
    # Shared plotting window across all decks so every deck scales proportionally!
    all_raw_x = [xs[ix] for dp in sheet_decks for ix in np.where(dp.raw_mask.any(axis=0))[0]]
    all_raw_z = [zs[iz] for dp in sheet_decks for iz in np.where(dp.raw_mask.any(axis=1))[0]]
    px_min = min(all_raw_x) - 1.5
    px_max = max(all_raw_x) + 1.5
    pz_min = min(all_raw_z) - 1.5
    pz_max = max(all_raw_z) + 1.5

    n_rows_right = max(2, math.ceil((len(sheet_decks) + 1) / 2))
    right_gs = outer[1, 1].subgridspec(nrows=n_rows_right, ncols=2, wspace=0.035, hspace=0.22)
    for slot_i, dp in enumerate(sheet_decks):
        r_i = slot_i // 2
        c_i = slot_i % 2
        ax = fig.add_subplot(right_gs[r_i, c_i])
        ax.set_facecolor(PANEL_BG)
        ax.set_xlim(px_min, px_max)
        ax.set_ylim(pz_max, pz_min)  # Invert Z so Dorsal (-Z) is UP!
        ax.set_aspect("equal", adjustable="box")
        ax.set_xticks([])
        ax.set_yticks([])
        for sp in ax.spines.values():
            sp.set_color("#213B59")
            sp.set_linewidth(0.75)

        # Metric drafting grid (5m major lines)
        for gx in range(int(math.floor(px_min / 5.0)) * 5, int(math.ceil(px_max / 5.0)) * 5 + 1, 5):
            ax.axvline(gx, color=GRID_MINOR, lw=0.45, zorder=0)
        for gz in range(int(math.floor(pz_min / 5.0)) * 5, int(math.ceil(pz_max / 5.0)) * 5 + 1, 5):
            ax.axhline(gz, color=GRID_MINOR, lw=0.45, zorder=0)

        # 1. Outer Wing Cavities / Armor Envelope (hatched)
        wing_patches = []
        wiz, wix = np.where(dp.wing_mask)
        for z, x in zip(wiz, wix):
            wing_patches.append(patches.Rectangle((xs[x] - cell * 0.5, zs[z] - cell * 0.5), cell, cell))
        if wing_patches:
            ax.add_collection(PatchCollection(wing_patches, facecolor=WING_CAVITY_FILL, edgecolor=WING_CAVITY_EDGE,
                                              lw=0.15, hatch="////", alpha=0.85, zorder=1))

        # 2. Exact Exterior Hull Cross-Section Line Segments
        if len(dp.hull_segs) > 0:
            ax.add_collection(LineCollection(dp.hull_segs, colors=HULL_OUTLINE, linewidths=1.05, zorder=4))

        vec = bool(getattr(dp, "walls", None))
        # 3. Corridor cells
        corr_patches = []
        ciz, cix = np.where(dp.grid == 0)
        for z, x in zip(ciz, cix):
            corr_patches.append(patches.Rectangle((xs[x] - cell * 0.5, zs[z] - cell * 0.5), cell, cell))
        if corr_patches and not vec:
            ax.add_collection(PatchCollection(corr_patches, facecolor=DEPT_STYLE["corridor"]["fill"], edgecolor="none", zorder=2))

        # 3b. Systems band / poche (ring layout): unwalkable conduit & Jefferies space
        siz, six = np.where(dp.grid == -3)
        if len(siz):
            sys_patches = [patches.Rectangle((xs[x] - cell * 0.5, zs[z] - cell * 0.5), cell, cell) for z, x in zip(siz, six)]
            ax.add_collection(PatchCollection(sys_patches, facecolor="#101E2E", edgecolor="#2E4E6E",
                                              lw=0.1, hatch="xxxx", alpha=0.9, zorder=2))

        # 4. Room cells (or angle-snapped outlines when the deck was vectorised)
        if vec:
            from matplotlib.path import Path as _MPath
            for reg, lps in dp.region_loops.items():
                if reg == 0:
                    fc = DEPT_STYLE["corridor"]["fill"]
                elif reg in dp.rooms:
                    fc = DEPT_STYLE[dp.rooms[reg].dept]["fill"]
                else:
                    continue
                verts, codes = [], []
                for lp in lps:
                    if len(lp) < 3:
                        continue
                    verts.extend(lp)
                    codes.extend([_MPath.MOVETO] + [_MPath.LINETO] * (len(lp) - 1))
                if verts:
                    ax.add_patch(patches.PathPatch(_MPath(verts, codes), facecolor=fc, edgecolor="none", zorder=2.5))
            for w in dp.walls:
                solid = w["left"] < 0 or w["right"] < 0
                ax.plot([p[0] for p in w["pts"]], [p[1] for p in w["pts"]],
                        color=WALL_OUTER if solid else WALL_INNER, lw=1.0 if solid else 0.75,
                        solid_joinstyle="miter", zorder=4)
        for rm in ([] if vec else dp.rooms.values()):
            st = DEPT_STYLE[rm.dept]
            r_patches = [
                patches.Rectangle((xs[x] - cell * 0.5, zs[z] - cell * 0.5), cell, cell)
                for z, x in rm.cells
            ]
            if r_patches:
                ax.add_collection(PatchCollection(r_patches, facecolor=st["fill"], edgecolor="none", zorder=2))

        # 5. Bulkhead Wall Edges (between differing >= -1 IDs)
        H, W = dp.grid.shape
        outer_segs, inner_segs, sys_segs = [], [], []
        g = dp.grid
        for z in range(H):
            for x in range(W):
                cur = int(g[z, x])
                if cur < 0:
                    continue
                x0_c, x1_c = xs[x] - cell * 0.5, xs[x] + cell * 0.5
                z0_c, z1_c = zs[z] - cell * 0.5, zs[z] + cell * 0.5
                for dz, dx, seg in [
                    (-1, 0, ((x0_c, z0_c), (x1_c, z0_c))),
                    (1,  0, ((x0_c, z1_c), (x1_c, z1_c))),
                    (0, -1, ((x0_c, z0_c), (x0_c, z1_c))),
                    (0,  1, ((x1_c, z0_c), (x1_c, z1_c))),
                ]:
                    nz, nx = z + dz, x + dx
                    nb = int(g[nz, nx]) if (0 <= nz < H and 0 <= nx < W) else -1
                    if nb != cur:
                        if nb == -3:
                            sys_segs.append(seg)
                        elif nb < 0:
                            outer_segs.append(seg)
                        elif cur < nb:
                            inner_segs.append(seg)

        if vec:
            inner_segs, sys_segs, outer_segs = [], [], []
        if inner_segs:
            ax.add_collection(LineCollection(inner_segs, colors=WALL_INNER, linewidths=0.75, zorder=4))
        if sys_segs:
            ax.add_collection(LineCollection(sys_segs, colors=WALL_OUTER, linewidths=1.0, zorder=4))
        if dp.outer_contour_m:
            oc = dp.outer_contour_m + [dp.outer_contour_m[0]]
            ax.plot([p[0] for p in oc], [p[1] for p in oc], color=WALL_OUTER, lw=1.45, zorder=5)
        elif outer_segs:
            ax.add_collection(LineCollection(outer_segs, colors=WALL_OUTER, linewidths=1.25, zorder=5))

        # 6. Sliding Bulkhead Doors
        ddirs = getattr(dp, "door_dirs", [])
        for di, (dx_m, dz_m, orient, _, _) in enumerate(dp.doors):
            if len(ddirs) == len(dp.doors):
                ca, sa = math.cos(ddirs[di]), math.sin(ddirs[di])
                ax.plot([dx_m - 0.35 * ca, dx_m + 0.35 * ca], [dz_m - 0.35 * sa, dz_m + 0.35 * sa], color=BG_NAVY, lw=2.2, zorder=6)
                ax.plot([dx_m - 0.32 * ca, dx_m + 0.32 * ca], [dz_m - 0.32 * sa, dz_m + 0.32 * sa], color=DOOR_CYAN, lw=1.35, zorder=7)
            elif orient == "H":
                ax.plot([dx_m - 0.35, dx_m + 0.35], [dz_m, dz_m], color=BG_NAVY, lw=2.2, zorder=6)
                ax.plot([dx_m - 0.32, dx_m + 0.32], [dz_m, dz_m], color=DOOR_CYAN, lw=1.35, zorder=7)
            else:
                ax.plot([dx_m, dx_m], [dz_m - 0.35, dz_m + 0.35], color=BG_NAVY, lw=2.2, zorder=6)
                ax.plot([dx_m, dx_m], [dz_m - 0.32, dz_m + 0.32], color=DOOR_CYAN, lw=1.35, zorder=7)

        # 7. Exterior Window & Canopy Glow Strips hugging exact hull Z contour
        for wa, wb, wz_mean, _ in dp.win_spans:
            ax.plot([max(px_min + 1.5, wa), min(px_max - 1.5, wb)], [wz_mean, wz_mean], color=WINDOW_WARM, lw=2.4, solid_capstyle="round", zorder=8)
        for ca, cb, cz_mean, _ in dp.canopy_spans:
            ax.plot([max(px_min + 1.5, ca), min(px_max - 1.5, cb)], [cz_mean, cz_mean], color=CANOPY_CYAN, lw=2.8, solid_capstyle="round", zorder=8)

        # 8. Draw Architectural Fixtures Inside Every Room
        for rm in dp.rooms.values():
            _draw_room_fixtures(ax, rm, dp.grid, xs, zs, cell)

        # 9. Clean Non-Overlapping Room Labels (anchor strictly inside room's widest clear row!)
        callouts: list[str] = []
        c_num = 1
        for rm in sorted(dp.rooms.values(), key=lambda r: (min(x for _, x in r.cells), min(z for z, _ in r.cells))):
            if not rm.cells:
                continue
            row_runs: dict[int, list[int]] = {}
            for cz_i, cx_i in rm.cells:
                row_runs.setdefault(cz_i, []).append(cx_i)
            best_row_z = None
            best_run: tuple[int, int] = (0, 0)
            best_score = -1.0
            all_zs_r = sorted(row_runs.keys())
            mid_z_r = all_zs_r[len(all_zs_r) // 2]
            for rz_i, xlist in row_runs.items():
                xlist.sort()
                run_s = prev = xlist[0]
                runs = []
                for xv in xlist[1:]:
                    if xv == prev + 1:
                        prev = xv
                    else:
                        runs.append((run_s, prev))
                        run_s = prev = xv
                runs.append((run_s, prev))
                for ra, rb in runs:
                    rlen = rb - ra + 1
                    if rm.fixture in ("warp_core", "core_void", "shuttle_bay", "hangar_void"):
                        edge_bonus = 2.0 if rz_i == all_zs_r[0] else 0.0
                        score = rlen + edge_bonus
                    else:
                        score = rlen - abs(rz_i - mid_z_r) * 0.35
                    if score > best_score:
                        best_score = score
                        best_row_z = rz_i
                        best_run = (ra, rb)

            run_w = (best_run[1] - best_run[0] + 1) * cell
            rcx = 0.5 * (xs[best_run[0]] + xs[best_run[1]])
            rcz = float(zs[best_row_z])
            rd = (max(all_zs_r) - min(all_zs_r) + 1) * cell

            if rm.fixture == "turbolift":
                ax.text(rcx, rcz, "TL", color=LCARS_CYAN, fontsize=5.4, fontweight="bold", family="monospace", ha="center", va="center", zorder=9)
                continue
            if rm.fixture in ("main_stairs", "aux_stairs"):
                ax.text(rcx, rcz, "ST", color=LCARS_AMBER, fontsize=5.2, fontweight="bold", family="monospace", ha="center", va="center", zorder=9)
                continue
            if rm.fixture == "wet_riser":
                continue

            short = rm.name.replace("CREW CABIN ", "CRW ").replace("SHUTTLE BAY VOID (OPEN BELOW)", "HANGAR VOID")
            short = short.replace("WARP CORE ATRIUM (OPEN BELOW)", "CORE VOID")
            est_w = len(short) * 0.44
            allow_inline = (rm.fixture not in ("warp_core", "core_void")) and (run_w >= max(3.8, est_w) and rd >= 1.8)
            if allow_inline:
                ax.text(rcx, rcz, short, color=BONE_WHITE, fontsize=4.8, fontweight="bold", family="monospace",
                        ha="center", va="center", zorder=9,
                        bbox=dict(boxstyle="round,pad=0.12", facecolor=PANEL_BG, edgecolor="none", alpha=0.76))
            else:
                tag = f"{c_num:02d}"
                c_num += 1
                callouts.append(f"{tag}:{rm.name}")
                ty = (zs[all_zs_r[0]] + 0.1) if rm.fixture in ("warp_core", "core_void") else rcz
                ax.text(rcx, ty, tag, color=DEPT_STYLE[rm.dept]["edge"], fontsize=5.1, fontweight="bold",
                        family="monospace", ha="center", va="center", zorder=9,
                        bbox=dict(boxstyle="round,pad=0.1", facecolor=PANEL_BG, edgecolor=DEPT_STYLE[rm.dept]["edge"], lw=0.4, alpha=0.88))

        # Wing cavity callouts placed cleanly ABOVE the swept wing contour with a thin leader line
        if dp.wing_mask.sum() * (cell * cell) > 25.0:
            w_xs = xs[np.where(dp.wing_mask.any(axis=0))[0]]
            if w_xs.min() < -15.5:
                wx_t = max(px_min + 4.5, float(w_xs.min()) + 3.0)
                ax.annotate("PORT WING\nFUEL / RCS", xy=(wx_t, -0.4), xytext=(wx_t - 1.0, pz_min + 2.1),
                            color="#7DB0D8", fontsize=4.5, family="monospace", ha="center", va="center",
                            arrowprops=dict(arrowstyle="-", color="#4D7BA1", lw=0.55), zorder=7)
            if w_xs.max() > 15.5:
                wx_t = min(px_max - 4.5, float(w_xs.max()) - 3.0)
                ax.annotate("STBD WING\nFUEL / RCS", xy=(wx_t, -0.4), xytext=(wx_t + 1.0, pz_min + 2.1),
                            color="#7DB0D8", fontsize=4.5, family="monospace", ha="center", va="center",
                            arrowprops=dict(arrowstyle="-", color="#4D7BA1", lw=0.55), zorder=7)

        # Deck Title Header & Callout Key Footer
        hdr_col = LCARS_AMBER if (dp.deck_num in (1, 3, 4, 6, total_decks) or "BRIDGE" in dp.title) else LCARS_CYAN
        ax.set_title(
            f"DECK {dp.deck_num:02d}  //  {dp.title}   (Y={dp.y0:+.1f}..{dp.y1:+.1f}m, {dp.hab_area_m2:.0f}m²)",
            color=hdr_col, fontsize=7.6, fontweight="bold", family="monospace", loc="left", pad=2.5,
        )
        if callouts:
            line = "   ".join(callouts[:7])
            if len(callouts) > 7:
                line += f"   (+{len(callouts) - 7} more)"
            ax.set_xlabel(line, color=DIM_TEXT, fontsize=5.1, family="monospace", labelpad=1.5)

    # True-to-scale metric scale bar on the final deck panel
    if sheet_decks:
        ax_last = fig.axes[-1]
        sb_len = 50.0 if (px_max - px_min) > 120.0 else 10.0
        sb_x0, sb_z = px_min + (px_max - px_min) * 0.03, pz_max - (pz_max - pz_min) * 0.09
        ax_last.plot([sb_x0, sb_x0 + sb_len], [sb_z, sb_z], color=LCARS_CYAN, lw=1.4, zorder=10)
        for tick_m in (0.0, sb_len * 0.5, sb_len):
            ax_last.plot([sb_x0 + tick_m, sb_x0 + tick_m], [sb_z - (pz_max - pz_min) * 0.025, sb_z + (pz_max - pz_min) * 0.025], color=LCARS_CYAN, lw=1.1, zorder=10)
            ax_last.text(sb_x0 + tick_m, sb_z - (pz_max - pz_min) * 0.055, f"{int(tick_m)}m", color=LCARS_CYAN, fontsize=4.8, family="monospace", ha="center", va="bottom", zorder=10)

    # --- Bottom-Right / Bottom Row: Crew Roster & Berthing Manifest ---
    last_r = n_rows_right - 1
    span_full = (len(sheet_decks) % 2 == 0)
    ax_roster = fig.add_subplot(right_gs[last_r, :] if span_full else right_gs[last_r, 1])
    ax_roster.set_facecolor(PANEL_BG)
    ax_roster.set_xlim(0, 100)
    ax_roster.set_ylim(0, 100)
    ax_roster.set_xticks([])
    ax_roster.set_yticks([])
    for sp in ax_roster.spines.values():
        sp.set_color(LCARS_AMBER)
        sp.set_linewidth(1.0)
    ax_roster.set_title(f"SHIP COMPLEMENT & LOGICAL BERTHING MANIFEST ({len(crew_manifest)} ASSIGNED)", color=LCARS_AMBER, fontsize=7.6, fontweight="bold", family="monospace", loc="left", pad=2.5)

    n_cols_r = 3 if span_full else 2
    per_col = max(1, math.ceil(len(crew_manifest) / n_cols_r))
    for ci in range(n_cols_r):
        col_list = crew_manifest[ci * per_col : (ci + 1) * per_col]
        x_base = 1.0 + ci * (98.0 / n_cols_r)
        for ri, entry in enumerate(col_list[:14]):
            y_pos = 92.5 - ri * (84.0 / max(10, per_col))
            cabin_short = entry["cabin"].replace("CREW SUITE ", "STE ").replace("CREW CABIN ", "CRW ").replace("CAPTAIN'S READY SUITE", "CAPT SUITE")
            role_short = entry["role"].replace("Commanding Officer", "CO").replace("Executive Officer", "XO")
            role_short = role_short.replace("Chief Medical Officer", "CMO").replace("Chief Science Officer", "Chief Sci")
            role_short = role_short.replace("Tactical & Security Chief", "Tac / Sec Chief").replace("Life Support & Hydro Tech", "Life Supp Tech")
            role_short = role_short.replace("Ship's Cook & Quartermaster", "Galley / QM").replace("Astrophysics Specialist", "Astrophysicist")
            role_short = role_short.replace("Flight & Shuttle Pilot", "Shuttle Pilot").replace("Drone Systems Operator", "Drone Ops")
            role_short = role_short.replace("Fabrication Specialist", "Fab Tech").replace("Warp Propulsion Tech", "Warp Tech")
            txt = f"{entry['name']:19s} {role_short:16s} {cabin_short}"
            ax_roster.text(x_base, y_pos, txt, color=BONE_WHITE if (ci == 0 and ri < 6) else DIM_TEXT, fontsize=5.2 if span_full else 4.85, family="monospace", va="center")

    os.makedirs(os.path.dirname(os.path.abspath(out_png)), exist_ok=True)
    fig.savefig(out_png, dpi=150, facecolor=BG_NAVY)
    plt.close(fig)


# ---------------------------------------------------------------------------
# JSON Exporter & Automated Verification
# ---------------------------------------------------------------------------

def export_json(
    hull_path: str,
    hull_name: str,
    registry: str,
    scale: float,
    deck_height: float,
    cell: float,
    hull: dict[str, Any],
    decks: list[DeckPlan],
    shafts: dict[str, Any],
    crew_manifest: list[dict[str, str]],
    xs: np.ndarray,
    zs: np.ndarray,
    out_json: str,
) -> None:
    payload = {
        "ship_name": hull_name,
        "registry": registry,
        "hull_glb": hull_path,
        "world_scale": scale,
        "deck_height_m": deck_height,
        "cell_m": cell,
        "bounds_min_m": hull["bounds_min"].round(3).tolist(),
        "bounds_max_m": hull["bounds_max"].round(3).tolist(),
        "vertical_shafts": {
            k: (
                {
                    "x_range_m": [float(xs[v[0]] - cell * 0.5), float(xs[min(len(xs) - 1, v[1] - 1)] + cell * 0.5)],
                    "z_range_m": [float(zs[v[2]] - cell * 0.5), float(zs[min(len(zs) - 1, v[3] - 1)] + cell * 0.5)],
                }
                if isinstance(v, tuple) else v
            )
            for k, v in shafts.items()
        },
        "crew_manifest": crew_manifest,
        "decks": [
            {
                "deck": dp.deck_num,
                "y_min_m": round(dp.y0, 3),
                "y_max_m": round(dp.y1, 3),
                "title": dp.title,
                "subtitle": dp.subtitle,
                "hull_area_m2": round(dp.hull_area_m2, 2),
                "habitable_area_m2": round(dp.hab_area_m2, 2),
                "grid_origin_m": [round(float(xs[0]), 3), round(float(zs[0]), 3)],
                "grid_shape": [int(dp.grid.shape[0]), int(dp.grid.shape[1])],
                "outer_contour_m": dp.outer_contour_m,
                "grid": dp.grid.tolist(),
                "windows_x_m": [[round(a, 2), round(b, 2)] for a, b in dp.win_xs],
                "canopy_x_m": [[round(a, 2), round(b, 2)] for a, b in dp.canopy_xs],
                "win_spans": [[round(v, 2) for v in sp] for sp in dp.win_spans],
                "canopy_spans": [[round(v, 2) for v in sp] for sp in dp.canopy_spans],
                "corridor_cells": [[int(z), int(x)] for z, x in zip(*np.where(dp.grid == 0))],
                "rooms": [
                    {
                        "id": rm.rid,
                        "code": rm.code,
                        "name": rm.name,
                        "department": rm.dept,
                        "fixture": rm.fixture,
                        "area_m2": round(len(rm.cells) * cell * cell, 2),
                        "has_window": rm.has_window,
                        "is_shaft": rm.is_shaft,
                        "is_void": rm.is_void,
                        "crew": rm.crew_ids,
                        "bbox_m": [
                            round(float(min(xs[x] for _, x in rm.cells) - cell * 0.5), 2),
                            round(float(min(zs[z] for z, _ in rm.cells) - cell * 0.5), 2),
                            round(float(max(xs[x] for _, x in rm.cells) + cell * 0.5), 2),
                            round(float(max(zs[z] for z, _ in rm.cells) + cell * 0.5), 2),
                        ],
                    }
                    for rm in dp.rooms.values() if rm.cells
                ],
                "doors": [
                    {"x_m": round(dx, 2), "z_m": round(dz, 2), "orientation": orient, "connects": [a, b],
                     **({"angle_deg": round(math.degrees(getattr(dp, "door_dirs")[i]) % 180.0, 2)}
                        if len(getattr(dp, "door_dirs", [])) == len(dp.doors) else {})}
                    for i, (dx, dz, orient, a, b) in enumerate(dp.doors)
                ],
                **({
                    "wall_angle_step_deg": 22.5,
                    "walls": [
                        {"between": [w["left"], w["right"]], "pts_m": [[round(px, 3), round(pz, 3)] for px, pz in w["pts"]]}
                        for w in dp.walls
                    ],
                    "region_outlines_m": {
                        str(reg): [[[round(px, 3), round(pz, 3)] for px, pz in lp] for lp in lps]
                        for reg, lps in dp.region_loops.items()
                    },
                } if getattr(dp, "walls", None) else {}),
            }
            for dp in decks
        ],
    }
    os.makedirs(os.path.dirname(os.path.abspath(out_json)), exist_ok=True)
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)


def verify_deckplans(decks: list[DeckPlan], cell: float = 0.5) -> tuple[int, int]:
    """Assert 0 hull pokes, 100% room connectivity, and generous TNG room/throat dimensions; returns (hull_violations, orphaned_rooms)."""
    hull_violations = 0
    orphaned_rooms = 0
    wide_mode = len(decks) <= 10
    for dp in decks:
        if ((dp.grid >= 0) & (~dp.hab_mask)).any():
            hull_violations += int(((dp.grid >= 0) & (~dp.hab_mask)).sum())
        # Verify every room has either a door or touches corridor/neighbor
        connected_ids = set()
        for _, _, _, a, b in dp.doors:
            connected_ids.add(a)
            connected_ids.add(b)
        for rk, rm in dp.rooms.items():
            if rm.fixture in ("wet_riser", "hangar_void", "core_void"):
                continue
            if rk not in connected_ids and len(dp.rooms) > 1:
                orphaned_rooms += 1

        if wide_mode:
            H, W = dp.grid.shape
            g = dp.grid
            # Check room min depth >= 2.5m and area >= 10 m2
            for rk, rm in dp.rooms.items():
                if rm.is_shaft or rm.is_void or rm.fixture in ("wet_riser", "hangar_void", "core_void"):
                    continue
                area_m2 = len(rm.cells) * cell * cell
                if area_m2 < 10.0:
                    raise RuntimeError(f"Deck {dp.deck_num} room {rm.name} too small: area={area_m2:.1f} m2 (<10 m2)")
                rows: dict[int, list[int]] = {}
                cols: dict[int, list[int]] = {}
                for z, x in rm.cells:
                    rows.setdefault(z, []).append(x)
                    cols.setdefault(x, []).append(z)
                def max_run(d: dict[int, list[int]]) -> int:
                    best = 0
                    for vals in d.values():
                        s = sorted(set(vals))
                        cur = prev = None
                        ln = 0
                        for v in s:
                            ln = (ln + 1) if (prev is not None and v == prev + 1) else 1
                            prev = v
                            if ln > best:
                                best = ln
                    return best
                w_m = max_run(rows) * cell
                d_m = max_run(cols) * cell
                if min(w_m, d_m) < 2.5:
                    raise RuntimeError(f"Deck {dp.deck_num} room {rm.name} min depth {min(w_m, d_m):.1f}m < 2.5m ({w_m:.1f}x{d_m:.1f}m)")
            # Check every non-shaft/non-void door sits on a contiguous shared edge of >= 2.0m (4 cells)
            min_throat = max(4, round(2.0 / cell))
            for _, _, _, a, b in dp.doors:
                if (a > 0 and dp.rooms[a].is_shaft) or (b > 0 and dp.rooms[b].is_shaft):
                    continue
                h_runs: dict[int, list[int]] = {}
                v_runs: dict[int, list[int]] = {}
                for z in range(H):
                    for x in range(W):
                        cur_v = int(g[z, x])
                        if cur_v != a and cur_v != b:
                            continue
                        other = b if cur_v == a else a
                        if z + 1 < H and int(g[z + 1, x]) == other:
                            h_runs.setdefault(z, []).append(x)
                        if x + 1 < W and int(g[z, x + 1]) == other:
                            v_runs.setdefault(x, []).append(z)
                best_edge = 0
                for d_map in (h_runs, v_runs):
                    for vals in d_map.values():
                        s = sorted(set(vals))
                        prev = None
                        ln = 0
                        for v in s:
                            ln = (ln + 1) if (prev is not None and v == prev + 1) else 1
                            prev = v
                            if ln > best_edge:
                                best_edge = ln
                if best_edge < min_throat:
                    raise RuntimeError(f"Deck {dp.deck_num} door ({a}<->{b}) shared edge {best_edge*cell:.1f}m < 2.0m")
    return hull_violations, orphaned_rooms


# ---------------------------------------------------------------------------
# Entry Point
# ---------------------------------------------------------------------------

def main() -> None:
    parser = argparse.ArgumentParser(description="Generate procedural vertical-tower deckplans & Star Trek blueprints from a GLB hull.")
    parser.add_argument("--hull", default="assets/models/ships/modular/hull_wedge.glb", help="Path to hull GLB")
    parser.add_argument("--scale", type=float, default=3.80, help="World scale multiplier (interior blueprint scale)")
    parser.add_argument("--name", default="GEMINI-CLASS CORVETTE", help="Ship class title")
    parser.add_argument("--registry", default="CS-04", help="Coalition registry code")
    parser.add_argument("--deck-height", type=float, default=3.75, help="Vertical tower deck height in meters")
    parser.add_argument("--cell", type=float, default=0.5, help="Architectural cell size in meters")
    parser.add_argument("--target-decks", type=int, default=8, help="Target deck count sampled across fat fuselage (0=auto-slice full height)")
    parser.add_argument("--min-hab-z", type=float, default=5.5, help="Minimum dorsoventral Z thickness (m) to strip thin wingtips")
    parser.add_argument("--out-png", default="docs/screens/hero_ship_blueprint.png", help="Output blueprint PNG path")
    parser.add_argument("--out-json", default="data/deckplans/gemini_corvette_deckplan.json", help="Output JSON deckplan path")
    parser.add_argument("--layout", choices=("bands", "rings", "modules"), default="bands",
                        help="bands = original room-first partition; rings = corridor-first ring layout (tools/deckplan_rings.py)")
    args = parser.parse_args()
    if args.layout in ("rings", "modules"):
        # Never overwrite the live deckplan while the ring layout is a prototype
        if args.out_png == parser.get_default("out_png"):
            args.out_png = f"docs/screens/hero_ship_blueprint_{args.layout}.png"
        if args.out_json == parser.get_default("out_json"):
            args.out_json = f"data/deckplans/gemini_corvette_deckplan_{args.layout}.json"

    hull = load_glb_hull(args.hull, args.scale)
    bmin, bmax = hull["bounds_min"], hull["bounds_max"]
    span = bmax - bmin

    # Keep large capital-ship grid memory reasonable while keeping exact 0.5m resolution on corvettes/frigates
    cell = args.cell
    if span[0] / cell > 280.0:
        cell = round(span[0] / 220.0, 2)

    xs = np.arange(math.floor((bmin[0] - 2.5) / cell) * cell, math.ceil((bmax[0] + 2.5) / cell) * cell + cell * 0.1, cell)
    zs = np.arange(math.floor((bmin[2] - 2.5) / cell) * cell, math.ceil((bmax[2] + 2.5) / cell) * cell + cell * 0.1, cell)

    erode_r = max(1, round(1.0 / cell))
    min_z_cells = max(3, round(args.min_hab_z / cell))
    min_hab_area = max(5.0, (span[0] * span[2]) * 0.006)

    if args.target_decks > 0:
        # Sample target_decks stations across the fat walkable central fuselage [14% .. 72%] of hull Y
        y_stations = [
            float(bmin[1]) + frac * float(span[1])
            for frac in np.linspace(0.14, 0.72, args.target_decks)
        ]
    else:
        aft_margin = min(4.8, span[1] * 0.08)
        y_stations = []
        y0_it = float(bmin[1]) + aft_margin
        while y0_it < float(bmax[1]) - 1.5:
            y_stations.append(y0_it)
            y0_it += args.deck_height

    raw_decks: list[dict[str, Any]] = []
    d_idx = 1
    for y0 in y_stations:
        y1 = y0 + args.deck_height
        m_fl, _ = rasterize_slice(hull["components"], y0 + 0.25, xs, zs)
        m_cl, _ = rasterize_slice(hull["components"], y0 + min(args.deck_height - 0.65, args.deck_height * 0.83), xs, zs)
        m_mid, segs_mid = rasterize_slice(hull["components"], y0 + args.deck_height * 0.45, xs, zs)
        hab = erode_disk(m_fl & m_cl, erode_r)
        hab[:, hab.sum(axis=0) < min_z_cells] = False
        hab = keep_largest_component(hab)
        if not hab.any():
            continue
        outer_contour = compute_curved_outer_contour(hab, xs, zs, cell, seg_len=2.2)
        if len(outer_contour) >= 6:
            hab_curved = rasterize_convex_contour(outer_contour, xs, zs)
            hab = keep_largest_component(hab_curved)
        hab_area = float(hab.sum()) * (cell * cell)
        if hab_area >= min_hab_area:
            raw_decks.append({
                "deck_num": d_idx,
                "y0": y0,
                "y1": y1,
                "raw_mask": m_mid | hab,
                "hab_mask": hab,
                "hull_segs": segs_mid,
                "raw_area": float((m_mid | hab).sum()) * (cell * cell),
                "hab_area": hab_area,
                "outer_contour_m": outer_contour,
                "win_xs": _feature_x_bands(hull["mat_tris"], "HS_Window_Warm", y0, y1),
                "canopy_xs": _feature_x_bands(hull["mat_tris"], "HS_Canopy_Glass", y0, y1),
                "bussard_xs": _feature_x_bands(hull["mat_tris"], "HS_Bussard_Red", y0, y1),
                "win_spans": _feature_xz_points(hull["mat_tris"], "HS_Window_Warm", y0, y1),
                "canopy_spans": _feature_xz_points(hull["mat_tris"], "HS_Canopy_Glass", y0, y1),
            })
            d_idx += 1

    shafts = _compute_shaft_geometry(raw_decks, xs, zs, cell)
    specs = _assign_deck_specs(raw_decks, hull["mat_tris"], shafts)
    if args.layout == "modules":
        import deckplan_modules
        built, notes = deckplan_modules.build_modules(raw_decks, xs, zs, cell)
        for nt in notes:
            print(f"  [modules] {nt}")
        deck_plans = deckplan_modules.to_deckplans(built, raw_decks, xs, zs, cell)
        shafts = deckplan_modules.shafts_for_export(xs, zs, cell, len(deck_plans))
    elif args.layout == "rings":
        import deckplan_rings
        rspecs = deckplan_rings.ring_specs(raw_decks, specs)
        deck_plans = [
            build_deck_plan(d, sp, shafts, xs, zs, cell) if rsp is None
            else deckplan_rings.build_deck_plan_rings(d, rsp, shafts, xs, zs, cell)
            for d, sp, rsp in zip(raw_decks, specs, rspecs)
        ]
    else:
        deck_plans = [
            build_deck_plan(d, sp, shafts, xs, zs, cell)
            for d, sp in zip(raw_decks, specs)
        ]
    crew_manifest = build_crew_manifest(deck_plans)

    if args.layout == "rings":
        import deckplan_walls
        for dp in deck_plans:
            deckplan_walls.vectorize_deck(dp, xs, zs, cell)
        for pr in deckplan_walls.check_angles(deck_plans):
            print(f"  [walls] {pr}")
        hist = deckplan_walls.angle_histogram(deck_plans)
        print("  Wall length by direction (deg: m): " + ", ".join(f"{a:g}: {m:.0f}" for a, m in hist.items()))

    if args.layout == "modules":
        problems = deckplan_modules.verify_rings(deck_plans, cell)
        problems += deckplan_modules.check_symmetry(deck_plans, xs)
        problems += deckplan_modules.check_wall_lengths(deck_plans)
        for pr in problems:
            print(f"  [modules] {pr}")
        hull_viol = sum(1 for pr in problems if "outside hull" in pr)
        orphaned = sum(1 for pr in problems if "no door" in pr)
    elif args.layout == "rings":
        problems = deckplan_rings.verify_rings(deck_plans, cell)
        for pr in problems:
            print(f"  [rings] {pr}")
        hull_viol = sum(1 for pr in problems if "outside hull" in pr)
        orphaned = sum(1 for pr in problems if "no door" in pr)
    else:
        hull_viol, orphaned = verify_deckplans(deck_plans, cell)
    print(f"[{args.name} ({args.registry})] Hull: {args.hull} (scale {args.scale:.2f}x -> {span[0]:.1f}m x {span[1]:.1f}m x {span[2]:.1f}m)")
    print(f"  Sliced {len(deck_plans)} vertical tower decks (cell={cell:.2f}m, total habitable={sum(d.hab_area_m2 for d in deck_plans):.1f} m2)")
    print(f"  Verification: hull_violations={hull_viol}, orphaned_rooms={orphaned}, crew_assigned={len(crew_manifest)}")
    if hull_viol != 0 or orphaned != 0:
        raise RuntimeError(f"Deckplan verification failed: hull_viol={hull_viol}, orphaned={orphaned}")

    export_json(args.hull, args.name, args.registry, args.scale, args.deck_height, cell, hull, deck_plans, shafts, crew_manifest, xs, zs, args.out_json)
    render_blueprint(args.name, args.registry, hull, deck_plans, shafts, crew_manifest, xs, zs, cell, args.out_png)
    print(f"  Wrote JSON: {args.out_json}")
    print(f"  Wrote PNG : {args.out_png}")


if __name__ == "__main__":
    main()
