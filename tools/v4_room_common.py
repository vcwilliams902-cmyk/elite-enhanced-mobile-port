"""Shared code for the bespoke ship interior v4 room builders (tools/build_v4_*_blender.py).

Plain helpers, not a parts kit: every room models its own surfaces. What lives here is the plumbing every room needs
the same way - procedural 128-256 px textures, materials, bmesh prisms, the vertex-light bake, glTF export and the
game-look preview renders.

Pipeline (art direction doc, 2026-11-30):
  pass 1  silhouette   - geometry only, objects carry a material key ("v4mat"), drawn as clay
  pass 2  detail       - insets, trims, screens, greebles
  pass 3  uv + texture - materials assigned; tiling surfaces get world box UVs (slats stay vertical, texel density
                          constant), props get Smart UV Project scaled to ~1 tile per metre, screens keep 0..1 UVs.
                          Filtering stays linear (Dreamcast look, user's choice 2026-11-30).
  bake    Cycles diffuse light -> per-corner colour "Light" / light_scale (glTF clamps colours to 0..1)
  export  lit (one baked mesh), VIS_ glows, TNG_Glass panes, *-colonly collision, DoorLeaf_* movers (V4_Dyn_
          materials: lit at runtime, never baked, because they move)

Roles (object custom property "v4role"): lit | glow | glass | col | door
"""
from __future__ import annotations

import json
import math
import os

import bmesh
import bpy
import numpy as np
from mathutils import Vector

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
TEX_DIR = os.path.join(PROJECT, "assets/textures/interior_v4")
ROLE = "v4role"
MATKEY = "v4mat"

MATS: dict[str, bpy.types.Material] = {}
TILE: dict[str, float] = {}           # tiling materials: metres per repeat (box UV)
SMART: set[str] = set()               # prop materials: Smart UV Project
COL: list[tuple] = []
BAKE_LIGHTS: list = []
RUNTIME_LIGHTS: list[dict] = []


def reset() -> None:
    MATS.clear()
    TILE.clear()
    SMART.clear()
    COL.clear()
    BAKE_LIGHTS.clear()
    RUNTIME_LIGHTS.clear()


# ------------------------------------------------------------------------------------------------ textures

def _rng(seed):
    return np.random.default_rng(seed)


def _blur(a, k=2):
    for _ in range(k):
        a = (a + np.roll(a, 1, 0) + np.roll(a, -1, 0) + np.roll(a, 1, 1) + np.roll(a, -1, 1)) / 5.0
    return a


def _noise(n, seed, scale=1, blur=2, m=None):
    m = m or n
    r = _rng(seed).random((n // scale, m // scale))
    r = np.kron(r, np.ones((scale, scale)))
    return _blur(r, blur)


def tex_walnut_slats(n=256):
    base = np.array([0.30, 0.17, 0.09])
    grain = _noise(n, 1, 1, 1)
    streak = _blur(_rng(2).random((1, n)).repeat(n, 0), 1)
    col = base * (0.80 + 0.25 * grain[..., None] + 0.18 * (streak[..., None] - 0.5))
    u = np.arange(n)
    col = np.where(((u % 32) < 3)[None, :, None], col * 0.45, col)
    return np.where(((u % 32) == 3)[None, :, None], col * 1.18, col)


def tex_walnut_grain(n=128):
    base = np.array([0.30, 0.17, 0.09])
    g = _noise(n, 3, 1, 1)
    s = _blur(_rng(4).random((1, n)).repeat(n, 0), 1)
    return base * (0.82 + 0.22 * g[..., None] + 0.2 * (s[..., None] - 0.5))


def tex_carpet(n=128, base=(0.52, 0.18, 0.06), seed=5):
    b = np.array(base)
    g = _noise(n, seed, 1, 0) * 0.5 + _noise(n, seed + 1, 4, 2) * 0.5
    col = b * (0.88 + 0.22 * g[..., None])
    y, x = np.mgrid[0:n, 0:n]
    loz = ((np.abs((x % 16) - 8) + np.abs((y % 16) - 8)) == 6)[..., None]
    return np.where(loz, col * 0.86, col)


def tex_flat(n, rgb, seed, amp=0.06):
    return np.array(rgb) * (1.0 - amp + 2 * amp * _noise(n, seed, 1, 1)[..., None])


def tex_fabric(n=64):
    y, x = np.mgrid[0:n, 0:n]
    weave = (((x // 2) + (y // 2)) % 2)[..., None]
    return np.array([0.83, 0.76, 0.63]) * (0.92 + 0.08 * weave) * (0.96 + 0.08 * _noise(n, 9, 1, 1)[..., None])


def tex_trim(n=128):
    """Console fascia: black lacquer panels with seams, a brass band, painted amber/teal indicator dots, light grime."""
    col = np.array([0.085, 0.068, 0.058]) * (0.9 + 0.2 * _noise(n, 41, 1, 1)[..., None])
    grime = _noise(n, 42, 8, 3)[..., None]
    col *= 0.92 + 0.16 * grime
    y, x = np.mgrid[0:n, 0:n]
    seam = ((x % 64) < 1) | ((y % 64) < 1)
    col[seam] *= 0.35
    edge = ((x % 64) == 1) | ((y % 64) == 1)
    col[edge] = col[edge] * 0.6 + 0.04
    band = (y % 64 >= 50) & (y % 64 < 54)
    col[band] = [0.70, 0.53, 0.24]
    for k, (cx, cy, c) in enumerate(((12, 40, (1.0, 0.62, 0.18)), (20, 40, (0.30, 0.85, 0.80)), (28, 40, (1.0, 0.62, 0.18)),
                                     (76, 104, (0.30, 0.85, 0.80)), (84, 104, (1.0, 0.30, 0.16)))):
        dot = (x - cx) ** 2 + (y - cy) ** 2 < 5
        col[dot] = c
    return col


def tex_screen(n=128, seed=51):
    """Shibuya-transit style panel graphic: black glass, rounded colour bars, a ring gauge, a grid of small readouts."""
    rng = _rng(seed)
    col = np.zeros((n, n, 3)) + np.array([0.02, 0.03, 0.05])
    y, x = np.mgrid[0:n, 0:n]
    amber, teal, coral, cream = (1.0, 0.62, 0.16), (0.25, 0.85, 0.80), (1.0, 0.38, 0.26), (0.95, 0.88, 0.70)
    for k in range(5):                       # left: bars of different length
        y0 = 14 + k * 14
        L = rng.integers(26, 58)
        col[(y >= y0) & (y < y0 + 8) & (x >= 8) & (x < 8 + L)] = (amber, teal, amber, coral, teal)[k]
    r = np.hypot(x - 94, y - 40)              # right: ring gauge with a sweep
    ang = (np.arctan2(y - 40, x - 94) + np.pi) / (2 * np.pi)
    col[(r > 18) & (r < 24)] = (0.12, 0.30, 0.30)
    col[(r > 18) & (r < 24) & (ang < 0.68)] = teal
    col[r < 4] = amber
    for i in range(6):                        # bottom: readout grid
        for j in range(3):
            if rng.random() < 0.8:
                col[(x >= 10 + i * 18) & (x < 24 + i * 18) & (y >= 90 + j * 10) & (y < 96 + j * 10)] = (cream, amber, teal)[(i + j) % 3]
    col[(y == 82) & (x > 6) & (x < n - 6)] = cream
    return col


def tex_plaque(w=128, h=64):
    col = np.array([0.72, 0.55, 0.26]) * (0.92 + 0.12 * _noise(128, 61, 1, 1)[:h, :w, None])
    y, x = np.mgrid[0:h, 0:w]
    border = (x < 4) | (x >= w - 4) | (y < 4) | (y >= h - 4)
    col[border] *= 0.62
    col[((x - 20) ** 2 + (y - 32) ** 2 < 140) & ((x - 20) ** 2 + (y - 32) ** 2 > 90)] *= 0.5   # emblem ring
    col[(np.abs(x - 20) < 2) & (np.abs(y - 32) < 9)] *= 0.5
    rng = _rng(62)
    for k in range(5):                                                                       # engraved text lines
        L = rng.integers(40, 82)
        col[(y >= 12 + k * 9) & (y < 15 + k * 9) & (x >= 38) & (x < 38 + L)] *= 0.45
    return col


def save_tex(name, arr):
    h, w = arr.shape[:2]
    img = bpy.data.images.get(name) or bpy.data.images.new(name, w, h, alpha=False)
    if tuple(img.size) != (w, h):
        img.scale(w, h)
    px = np.ones((h, w, 4))
    px[..., :3] = np.clip(arr, 0, 1)
    img.pixels = px[::-1].ravel()
    os.makedirs(TEX_DIR, exist_ok=True)
    img.filepath_raw = os.path.join(TEX_DIR, name + ".png")
    img.file_format = "PNG"
    img.save()
    return img


# ------------------------------------------------------------------------------------------------ materials

def _tex_node(nt, img):
    tx = nt.nodes.new("ShaderNodeTexImage")
    tx.image = img
    tx.interpolation = "Linear"
    return tx


def lit_mat(key, img, tile=None, rough=0.85, prefix="V4_"):
    m = bpy.data.materials.new(prefix + key)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    nt.links.new(_tex_node(nt, img).outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.1
    MATS[key] = m
    if tile:
        TILE[key] = tile
    else:
        SMART.add(key)
    return m


def glow_mat(key, rgb, strength, img=None):
    m = bpy.data.materials.new("V4_Glow_" + key)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Emission Color"].default_value = (*rgb, 1)
    if img is not None:
        tx = _tex_node(nt, img)
        nt.links.new(tx.outputs["Color"], bsdf.inputs["Base Color"])
        nt.links.new(tx.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = strength
    MATS["glow_" + key] = m
    return m


def make_materials():
    """The Okura x Trek palette shared by every v4 room (same seeds -> same PNGs as Ten-Forward)."""
    lit_mat("walnut_slats", save_tex("T_V4_WalnutSlats", tex_walnut_slats()), 0.8)
    lit_mat("walnut", save_tex("T_V4_Walnut", tex_walnut_grain()), 1.0, 0.6)
    lit_mat("carpet", save_tex("T_V4_CarpetOrange", tex_carpet()), 1.0, 0.95)
    lit_mat("carpet_dk", save_tex("T_V4_CarpetPit", tex_carpet(base=(0.40, 0.13, 0.05), seed=21)), 1.0, 0.95)
    lit_mat("plaster", save_tex("T_V4_Plaster", tex_flat(128, (0.90, 0.86, 0.78), 13, 0.04)), 2.0, 0.9)
    lit_mat("cream", save_tex("T_V4_Cream", tex_fabric()), 0.5, 0.95)
    lit_mat("lacquer", save_tex("T_V4_Lacquer", tex_flat(64, (0.075, 0.058, 0.05), 14, 0.15)), 1.0, 0.3)
    lit_mat("brass", save_tex("T_V4_Brass", tex_flat(32, (0.76, 0.58, 0.27), 15, 0.05)), 1.0, 0.35)
    lit_mat("trim", save_tex("T_V4_ConsoleTrim", tex_trim()), None, 0.5)
    lit_mat("plaque", save_tex("T_V4_Plaque", tex_plaque()), None, 0.4)
    for k in ("lacquer", "walnut", "brass"):     # moving door leaves: same look, runtime-lit
        m = MATS[k].copy()
        m.name = "V4_Dyn_" + k
        MATS["dyn_" + k] = m
        SMART.add("dyn_" + k)
    glow_mat("lantern", (1.0, 0.74, 0.45), 2.2)
    glow_mat("paper", (1.0, 0.84, 0.60), 1.7)
    glow_mat("cove", (1.0, 0.76, 0.46), 3.0)
    glow_mat("amber", (1.0, 0.50, 0.14), 1.3)
    glow_mat("teal", (0.25, 0.85, 0.80), 1.4)
    glow_mat("lift", (0.95, 0.92, 0.85), 2.0)
    glow_mat("screen", (1.0, 1.0, 1.0), 1.3, save_tex("T_V4_Screen", tex_screen()))
    glow_mat("screen2", (1.0, 1.0, 1.0), 1.3, save_tex("T_V4_Screen2", tex_screen(seed=77)))
    g = bpy.data.materials.new("TNG_Glass")     # ShipWindows finds window panes by this name
    g.use_nodes = True
    bsdf = next(n for n in g.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.05, 0.08, 0.14, 1)
    bsdf.inputs["Alpha"].default_value = 0.3
    MATS["glass"] = g


# ------------------------------------------------------------------------------------------------ geometry

def link(ob, role, mat_key=None, uv_fixed=False):
    bpy.context.scene.collection.objects.link(ob)
    ob[ROLE] = role
    if mat_key:
        ob[MATKEY] = mat_key
    if uv_fixed:
        ob["v4uvfixed"] = True
    return ob


def grid_cut(bm, step):
    for axis in range(3):
        cs = [v.co[axis] for v in bm.verts]
        lo, hi = min(cs), max(cs)
        if hi - lo <= step:
            continue
        k = math.floor(lo / step) + 1
        while k * step < hi - 1e-4:
            no = [0.0, 0.0, 0.0]
            no[axis] = 1.0
            co = [0.0, 0.0, 0.0]
            co[axis] = k * step
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=co, plane_no=no)
            k += 1


def to_object(bm, name, mat_key, role="lit", grid=0.0, uv_fixed=False):
    bm.normal_update()
    if grid > 0:
        grid_cut(bm, grid)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False   # flat shading, PS2 style
    return link(bpy.data.objects.new(name, me), role, mat_key, uv_fixed)


def prism(poly, z0, z1, mat_key, role="lit", name="part", grid=0.0, caps=(True, True)):
    a = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(poly, poly[1:] + poly[:1]))
    if a < 0:
        poly = poly[::-1]
    bm = bmesh.new()
    bot = [bm.verts.new((x, y, z0)) for x, y in poly]
    top = [bm.verts.new((x, y, z1)) for x, y in poly]
    if caps[0]:
        bm.faces.new(bot[::-1])
    if caps[1]:
        bm.faces.new(top)
    n = len(poly)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    return to_object(bm, name, mat_key, role, grid)


def quad(pts, mat_key, role, name, uv=((0, 0), (1, 0), (1, 1), (0, 1))):
    """A single face with fixed 0..1 UVs (screens, plaques, glass)."""
    bm = bmesh.new()
    f = bm.faces.new([bm.verts.new(p) for p in pts])
    lay = bm.loops.layers.uv.verify()
    for lp, t in zip(f.loops, uv):
        lp[lay].uv = t
    return to_object(bm, name, mat_key, role, uv_fixed=True)


def circle(cx, cy, r, segs=24, a0=0.0, a1=2 * math.pi):
    full = abs(a1 - a0 - 2 * math.pi) < 1e-6
    k = segs if full else segs + 1
    return [(cx + r * math.cos(a0 + (a1 - a0) * i / segs), cy + r * math.sin(a0 + (a1 - a0) * i / segs)) for i in range(k)]


def annulus(cx, cy, r0, r1, a0, a1, segs=24):
    return circle(cx, cy, r1, segs, a0, a1) + circle(cx, cy, r0, segs, a0, a1)[::-1]


def rrect(cx, cy, w, d, r, ang=0.0, segs=2):
    r = min(r, w / 2 - 1e-3, d / 2 - 1e-3)
    if r < 0.03:
        pts = [(w / 2, d / 2), (-w / 2, d / 2), (-w / 2, -d / 2), (w / 2, -d / 2)]
    else:
        pts = []
        for qx, qy, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
            ox, oy = qx * (w / 2 - r), qy * (d / 2 - r)
            for i in range(segs + 1):
                a = math.radians(a0 + 90 * i / segs)
                pts.append((ox + r * math.cos(a), oy + r * math.sin(a)))
    c, s = math.cos(ang), math.sin(ang)
    return [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]


def rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def strip(p, q, o0, o1, z0, z1, mat_key, role="lit", name="wall", grid=0.0):
    """A slab along p->q between offsets o0..o1 on the right-hand normal (outward for a counter-clockwise outline)."""
    dx, dy = q[0] - p[0], q[1] - p[1]
    L = math.hypot(dx, dy)
    nx, ny = dy / L, -dx / L
    poly = [(p[0] + nx * o0, p[1] + ny * o0), (q[0] + nx * o0, q[1] + ny * o0),
            (q[0] + nx * o1, q[1] + ny * o1), (p[0] + nx * o1, p[1] + ny * o1)]
    return prism(poly, z0, z1, mat_key, role, name, grid)


def col(poly, z0, z1):
    COL.append((poly, z0, z1))


def window_wall(p, q, i, z0, ceil, sill, glass_top, grid=0.6):
    """Okura window bay: walnut sill and ledge, glass (TNG_Glass), walnut mullions, lit shoji transom with kumiko."""
    L = math.hypot(q[0] - p[0], q[1] - p[1])
    dx, dy = (q[0] - p[0]) / L, (q[1] - p[1]) / L
    nx, ny = dy, -dx
    strip(p, q, 0.0, 0.3, z0, z0 + sill, "walnut_slats", name=f"Sill{i}", grid=grid)
    strip(p, q, -0.16, 0.3, z0 + sill, z0 + sill + 0.05, "walnut", name=f"Ledge{i}")
    strip(p, q, -0.04, 0.3, z0 + glass_top, z0 + glass_top + 0.06, "walnut", name=f"Rail{i}")
    strip(p, q, -0.04, 0.3, ceil - 0.06, ceil, "walnut", name=f"TopRail{i}")
    strip(p, q, 0.12, 0.3, z0 + glass_top + 0.06, ceil - 0.06, "glow_paper", role="glow", name=f"VIS_Transom{i}")
    g0 = (p[0] + nx * 0.1, p[1] + ny * 0.1)
    g1 = (q[0] + nx * 0.1, q[1] + ny * 0.1)
    quad([(g0[0], g0[1], z0 + sill + 0.05), (g1[0], g1[1], z0 + sill + 0.05),
          (g1[0], g1[1], z0 + glass_top), (g0[0], g0[1], z0 + glass_top)], "glass", "glass", f"VIS_Glass{i}")
    k = max(1, round(L / 1.5))
    for j in range(k + 1):
        t = j / k * L
        c = (p[0] + dx * t, p[1] + dy * t)
        hw = 0.05 if 0 < j < k else 0.09
        strip((c[0] - dx * hw, c[1] - dy * hw), (c[0] + dx * hw, c[1] + dy * hw), -0.06, 0.14,
              z0 + sill + 0.05, z0 + glass_top, "walnut", name=f"Mullion{i}_{j}")
    return (p, q)


def window_kumiko(p, q, i, z0, ceil, glass_top):
    """Pass 2 detail for a window bay: vertical kumiko bars and one rail across the transom."""
    L = math.hypot(q[0] - p[0], q[1] - p[1])
    dx, dy = (q[0] - p[0]) / L, (q[1] - p[1]) / L
    kb = max(2, round(L / 0.36))
    for j in range(1, kb):
        t = j / kb * L
        c = (p[0] + dx * t, p[1] + dy * t)
        strip((c[0] - dx * 0.012, c[1] - dy * 0.012), (c[0] + dx * 0.012, c[1] + dy * 0.012), 0.02, 0.08,
              z0 + glass_top + 0.06, ceil - 0.06, "walnut", name=f"Kumiko{i}_{j}")
    mid = z0 + (glass_top + 0.06 + (ceil - z0 - 0.06)) / 2
    strip(p, q, 0.02, 0.08, mid - 0.012, mid + 0.012, "walnut", name=f"KumikoH{i}")


# ------------------------------------------------------------------------------------------------ pass 3: uv + materials

def _box_uv(me, tile):
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.normal_update()
    lay = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for lp in f.loops:
            co = lp.vert.co
            u, v = ((co.y, co.z), (co.x, co.z), (co.x, co.y))[ax]
            lp[lay].uv = (u / tile, v / tile)
    bm.to_mesh(me)
    bm.free()


def _smart_uv(ob):
    me = ob.data
    try:
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = ob
        ob.select_set(True)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.02, scale_to_bounds=False)
        bpy.ops.object.mode_set(mode="OBJECT")
        ob.select_set(False)
    except RuntimeError:
        if bpy.context.object and bpy.context.object.mode != "OBJECT":
            bpy.ops.object.mode_set(mode="OBJECT")
        _box_uv(me, 1.0)
        return "box"
    # Smart UV packs into 0..1; scale back to ~1 texture repeat per metre so props share a texel density.
    area = sum(p.area for p in me.polygons)
    uv = me.uv_layers.active.data
    s = max(0.25, math.sqrt(area))
    for d in uv:
        d.uv = d.uv * s
    return "smart"


def assign_materials():
    counts = {"box": 0, "smart": 0, "fixed": 0}
    for ob in list(bpy.context.scene.objects):
        key = ob.get(MATKEY)
        if ob.type != "MESH" or not key:
            continue
        me = ob.data
        if ob.get("v4uvfixed"):
            counts["fixed"] += 1
        elif key in TILE:
            _box_uv(me, TILE[key])
            counts["box"] += 1
        elif key in SMART or "|" in key:
            r = _smart_uv(ob)
            counts[r] = counts.get(r, 0) + 1
        mats = key.split("|")
        me.materials.clear()
        for k in mats:
            me.materials.append(MATS[k])
    return counts


def clay():
    """Pass 1/2 look: one plain clay material on everything that has no material yet."""
    m = bpy.data.materials.get("V4_Clay") or bpy.data.materials.new("V4_Clay")
    m.diffuse_color = (0.72, 0.70, 0.66, 1)
    for ob in bpy.context.scene.objects:
        if ob.type == "MESH" and len(ob.data.materials) == 0:
            ob.data.materials.append(m)


# ------------------------------------------------------------------------------------------------ join, cull, bake

def join_role(role, name):
    obs = [o for o in bpy.context.scene.objects if o.get(ROLE) == role and o.type == "MESH"]
    if not obs:
        return None
    # One UV layer called "UVMap" on every part before joining: bmesh calls its layer "Float2" in Blender 5.3 and
    # Smart UV makes "UVMap"; join matches layers by name, so mixed names would drop the UVs of some parts.
    for o in obs:
        layers = o.data.uv_layers
        if len(layers) == 0:
            layers.new(name="UVMap")
        else:
            while len(layers) > 1:
                layers.remove(layers[-1])
            layers[0].name = "UVMap"
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    if len(obs) > 1:
        bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    ob[ROLE] = role
    ob.select_set(False)
    return ob


def outside_by(segs, x, y):
    inside = False
    for (x0, y0), (x1, y1) in segs:
        if (y0 > y) != (y1 > y) and x < x0 + (y - y0) * (x1 - x0) / (y1 - y0):
            inside = not inside
    if inside:
        return 0.0
    best = 1e9
    for (x0, y0), (x1, y1) in segs:
        dx, dy = x1 - x0, y1 - y0
        t = max(0.0, min(1.0, ((x - x0) * dx + (y - y0) * dy) / (dx * dx + dy * dy)))
        best = min(best, math.hypot(x - x0 - dx * t, y - y0 - dy * t))
    return best


def drop_hidden_faces(ob, outline, floors, margin=0.2):
    n = len(outline)
    segs = [(outline[i], outline[(i + 1) % n]) for i in range(n)]
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    dead = []
    for f in bm.faces:
        c = f.calc_center_median()
        if outside_by(segs, c.x, c.y) > margin or (f.normal.z < -0.9 and any(abs(c.z - z) < 0.06 for z in floors)):
            dead.append(f)
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bm.to_mesh(ob.data)
    bm.free()
    return len(dead)


def tris(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def add_light(kind, loc, energy, color, size=0.3, rot=(0, 0, 0), runtime=None, size_y=None):
    bpy.ops.object.light_add(type=kind, location=loc, rotation=rot)
    ob = bpy.context.active_object
    ob.data.energy = energy
    ob.data.color = color
    if kind == "AREA":
        if size_y:
            ob.data.shape = "RECTANGLE"
            ob.data.size, ob.data.size_y = size, size_y
        else:
            ob.data.size = size
    else:
        ob.data.shadow_soft_size = size
    BAKE_LIGHTS.append(ob)
    if runtime:
        RUNTIME_LIGHTS.append({"pos": [round(loc[0], 3), round(loc[2], 3), round(-loc[1], 3)], **runtime})
    return ob


def space_world(strength):
    w = bpy.data.worlds.new("Space")
    bpy.context.scene.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.025, 0.04, 0.10, 1)
    bg.inputs["Strength"].default_value = strength
    return w


def bake(lit_ob, samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.max_bounces = 4
    sc.cycles.diffuse_bounces = 3
    space_world(0.6)
    me = lit_ob.data
    ca = me.color_attributes.new("Light", "FLOAT_COLOR", "CORNER")
    me.color_attributes.active_color = ca
    hidden = [o for o in sc.objects if o.get(ROLE) in ("glass", "col", "door")]
    for o in hidden:
        o.hide_render = True
    # Bake against desaturated albedo so coloured floors don't tint the ceilings; export keeps the real textures.
    hs_nodes = []
    for key, m in MATS.items():
        if key.startswith(("glow_", "dyn_")) or key == "glass":
            continue
        nt = m.node_tree
        tx = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        hs = nt.nodes.new("ShaderNodeHueSaturation")
        hs.inputs["Saturation"].default_value = 0.35
        nt.links.new(tx.outputs["Color"], hs.inputs["Color"])
        nt.links.new(hs.outputs["Color"], bsdf.inputs["Base Color"])
        hs_nodes.append((nt, hs, tx, bsdf))
    bk = sc.render.bake
    bk.target = "VERTEX_COLORS"
    bk.use_pass_direct = True
    bk.use_pass_indirect = True
    bk.use_pass_color = False
    bpy.ops.object.select_all(action="DESELECT")
    lit_ob.select_set(True)
    bpy.context.view_layer.objects.active = lit_ob
    print(f"[v4] baking vertex light: {len(me.loops)} corners, {samples} samples")
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"DIRECT", "INDIRECT"})
    for nt, hs, tx, bsdf in hs_nodes:
        nt.nodes.remove(hs)
        nt.links.new(tx.outputs["Color"], bsdf.inputs["Base Color"])
    for o in hidden:
        o.hide_render = False
    data = np.empty(len(me.loops) * 4, dtype=np.float32)
    ca.data.foreach_get("color", data)
    rgb = data.reshape(-1, 4)[:, :3]
    lum = rgb.max(1)
    scale = float(max(0.05, np.percentile(lum, 99.5) / 0.95))
    rgb /= scale
    np.clip(rgb, 0.0, 1.0, out=rgb)
    data.reshape(-1, 4)[:, :3] = rgb
    data.reshape(-1, 4)[:, 3] = 1.0
    ca.data.foreach_set("color", data)
    print(f"[v4] light_scale {scale:.3f} (p50 {np.percentile(lum, 50):.3f}, p99.5 {np.percentile(lum, 99.5):.3f})")
    return scale


# ------------------------------------------------------------------------------------------------ export + previews

def export(glb_path, meta_path, meta):
    bpy.ops.object.select_all(action="DESELECT")
    roles = {}
    for o in bpy.context.scene.objects:
        r = o.get(ROLE)
        if r in ("lit", "glow", "glass", "col", "door"):
            o.select_set(True)
            if o.type == "MESH" and r != "col":
                roles[r] = roles.get(r, 0) + tris(o)
    os.makedirs(os.path.dirname(glb_path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_materials="EXPORT", export_vertex_color="ACTIVE",
                              export_lights=False, export_cameras=False)
    meta = dict(meta)
    meta["tris"] = roles
    meta["lights"] = RUNTIME_LIGHTS
    with open(meta_path, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=1)
    print("[v4] exported", glb_path, roles)
    return meta


def preview_materials(scale):
    """Game look: texture x baked light x light_scale, unlit (as shaders/v4_vertex_lit.gdshader)."""
    for key, m in MATS.items():
        if key.startswith(("glow_", "dyn_")) or key == "glass":
            continue
        nt = m.node_tree
        tx = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        attr = nt.nodes.new("ShaderNodeVertexColor")
        attr.layer_name = "Light"
        mul = nt.nodes.new("ShaderNodeMix")
        mul.data_type = "RGBA"
        mul.blend_type = "MULTIPLY"
        mul.inputs[0].default_value = 1.0
        nt.links.new(tx.outputs["Color"], mul.inputs[6])
        nt.links.new(attr.outputs["Color"], mul.inputs[7])
        em = nt.nodes.new("ShaderNodeEmission")
        em.inputs["Strength"].default_value = scale
        nt.links.new(mul.outputs[2], em.inputs["Color"])
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])


def renders(shots, out_dir, prefix, scale):
    sc = bpy.context.scene
    for o in BAKE_LIGHTS:
        o.hide_render = True
    for o in sc.objects:
        if o.get(ROLE) in ("glass", "col"):
            o.hide_render = True
    preview_materials(scale)
    # Doors are runtime-lit in game; light them flat here so they read.
    for k in ("dyn_lacquer", "dyn_walnut", "dyn_brass"):
        nt = MATS[k].node_tree
        tx = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        em = nt.nodes.new("ShaderNodeEmission")
        em.inputs["Strength"].default_value = 0.9
        nt.links.new(tx.outputs["Color"], em.inputs["Color"])
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    w = space_world(1.0)
    nt = w.node_tree
    bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 260.0
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (1, 1, 1, 1)
    ramp.color_ramp.elements[1].position = 0.035
    ramp.color_ramp.elements[1].color = (0.012, 0.02, 0.06, 1)
    nt.links.new(tc.outputs["Generated"], vor.inputs["Vector"])
    nt.links.new(vor.outputs["Distance"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.eevee.taa_render_samples = 32
    sc.render.resolution_x, sc.render.resolution_y = 1280, 720
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    os.makedirs(out_dir, exist_ok=True)
    paths = []
    for tag, (loc, look) in shots.items():
        cam = bpy.data.cameras.new(tag)
        cam.lens = 18
        ob = bpy.data.objects.new("cam_" + tag, cam)
        sc.collection.objects.link(ob)
        ob.location = loc
        ob.rotation_euler = (Vector(look) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.camera = ob
        sc.render.filepath = os.path.join(out_dir, f"{prefix}_{tag}.png")
        bpy.ops.render.render(write_still=True)
        paths.append(sc.render.filepath)
    return paths


def door_leaves(name, cx, cy, z0, width, height, rot=0.0, thick=0.14):
    """Two pocket-door leaves (closed) as their own objects: lacquer slab, walnut slat inlay, brass edge, amber seam.
    Godot slides them along the door's local x (TNGSlidingDoor visual 'v4')."""
    c, s = math.cos(rot), math.sin(rot)
    out = []
    for side, sx in (("L", -1), ("R", 1)):
        lw = width * 0.5 - 0.008
        lc = sx * width * 0.25
        parts = [
            (rrect(lc, 0, lw, thick, 0.0), 0.0, height, "dyn_lacquer"),
            (rrect(lc, 0, lw * 0.42, thick + 0.012, 0.0), 0.25, height - 0.25, "dyn_walnut"),
            (rrect(lc, 0, lw, thick + 0.01, 0.0), height * 0.46, height * 0.46 + 0.05, "dyn_brass"),
            (rrect(lc - sx * (lw * 0.5 - 0.012), 0, 0.024, thick + 0.016, 0.0), 0.1, height - 0.1, "glow_amber"),
        ]
        bm = bmesh.new()
        mat_index = {"dyn_lacquer": 0, "dyn_walnut": 1, "dyn_brass": 2, "glow_amber": 3}
        for poly, a, b, key in parts:
            poly = [(cx + x * c - y * s, cy + x * s + y * c) for x, y in poly]
            bot = [bm.verts.new((x, y, z0 + a)) for x, y in poly]
            top = [bm.verts.new((x, y, z0 + b)) for x, y in poly]
            fs = [bm.faces.new(bot[::-1]), bm.faces.new(top)]
            for i in range(4):
                j = (i + 1) % 4
                fs.append(bm.faces.new((bot[i], bot[j], top[j], top[i])))
            for f in fs:
                f.material_index = mat_index[key]
        ob = to_object(bm, f"DoorLeaf_{name}_{side}", "dyn_lacquer|dyn_walnut|dyn_brass|glow_amber", role="door")
        out.append(ob.name)
    return out
