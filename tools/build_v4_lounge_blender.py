"""Ship interior v4, first room: the Ten-Forward crew lounge (Deck 3, room 41) in the approved Okura look.

Look (art direction doc, 2026-11-30): the Hotel Okura lobby - dark walnut slat walls, kumiko lattice, kiriko-style
lantern strands, burnt orange carpet, cream upholstery, low plum-blossom chair sets, a sunken conversation pit.
Anchor renders: docs/screens/interior_v4_style/okura_a.png / okura_b.png.

Lighting is baked in Cycles into a per-corner vertex colour ("Light"), PS2 style: in game every lit surface is its
tiling texture x that colour, unshaded (shaders/v4_vertex_lit.gdshader). Lantern beads, the shoji transoms, cove
strips and bottles are unbaked emissive VIS_ meshes. Glass uses TNG_Glass so ShipWindows turns it into live views.

Frame: the same as tools/build_trek_interior_blender.py - plan (x, z) -> Blender (x, -z), Deck 3 = level 3, floor
at (3 - 1) * 3.5 = 7.0 m. Exported Y-up, so Godot gets (x, height, plan z), the same as gemini_trek_5deck.glb. The
Trek builder leaves this room's floor, ceiling, hull walls and furniture out (V4_ROOMS) and keeps the partition and
door to the corridor.

  blender -b --factory-startup -P tools/build_v4_lounge_blender.py -- [--samples N] [--no-bake] [--no-renders]

Outputs:
  assets/models/interiors/v4_ten_forward.glb
  assets/textures/interior_v4/T_V4_*.png
  data/deckplans/v4_ten_forward_meta.json
  docs/screens/interior_v4/ten_forward_*.png       (game-look previews: texture x baked light, unlit)
  backups/interior_v4_work/v4_ten_forward.blend
"""
from __future__ import annotations

import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import v4_room_common as R  # noqa: E402  (door leaves; this room's own geometry stays here)

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_GLB = os.path.join(PROJECT, "assets/models/interiors/v4_ten_forward.glb")
OUT_META = os.path.join(PROJECT, "data/deckplans/v4_ten_forward_meta.json")
TEX_DIR = os.path.join(PROJECT, "assets/textures/interior_v4")
SHOT_DIR = os.path.join(PROJECT, "docs/screens/interior_v4")
BLEND = os.path.join(PROJECT, "backups/interior_v4_work/v4_ten_forward.blend")

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SAMPLES = int(ARGV[ARGV.index("--samples") + 1]) if "--samples" in ARGV else 128
DO_BAKE = "--no-bake" not in ARGV
DO_RENDERS = "--no-renders" not in ARGV

DECK = 3
LEVEL = 3
Z0 = (LEVEL - 1) * 3.5          # deck floor
WALL_H = 3.32                    # clear height (ship_interior_kit_v2.WALL_H)
CEIL = Z0 + WALL_H
RISE = 0.18                      # one step
MAIN = Z0 + 2 * RISE             # the lounge floor; the door, bar and pit stay at deck level
STEP_Y = 37.4                    # first riser, across the room
PIT_C = (0.0, 47.0)
PIT_R = 3.75
GAP = math.radians(44)           # pit entry, facing the door
SILL = 0.81                      # window sill above the deck
GLASS_TOP = 2.80

# Room 41's outline smoothed inside the deckplan's 1 m staircase (Blender x, y), aft-right to the bow.
RIGHT = [(14.0, 33.0), (14.0, 36.0), (13.0, 37.0), (9.0, 49.0), (6.0, 52.0), (6.0, 56.0), (5.0, 57.0), (1.0, 61.0)]
OUTLINE = RIGHT + [(-x, y) for x, y in reversed(RIGHT)]          # counter-clockwise; the aft edge closes it
# Which outline edges get glass (deckplan window_walls_m: hull glass beside the wall). Index i = OUTLINE[i] -> [i+1].
WINDOW_EDGES = set()
for i in range(len(OUTLINE) - 1):
    a, b = OUTLINE[i], OUTLINE[i + 1]
    solid = {((14.0, 36.0), (13.0, 37.0)), ((9.0, 49.0), (6.0, 52.0)), ((6.0, 56.0), (5.0, 57.0))}
    key = ((abs(a[0]), a[1]), (abs(b[0]), b[1]))
    if key not in solid and (key[1], key[0]) not in solid:
        WINDOW_EDGES.add(i)

ROLE = "v4role"   # object custom property: lit | glow | glass | col


# ------------------------------------------------------------------------------------------------ textures

def _rng(seed):
    return np.random.default_rng(seed)


def _blur(a, k=2):
    for _ in range(k):
        a = (a + np.roll(a, 1, 0) + np.roll(a, -1, 0) + np.roll(a, 1, 1) + np.roll(a, -1, 1)) / 5.0
    return a


def _noise(n, seed, scale=1, blur=2):
    r = _rng(seed).random((n // scale, n // scale))
    r = np.kron(r, np.ones((scale, scale)))
    return _blur(r, blur)


def tex_walnut_slats(n=256):
    base = np.array([0.30, 0.17, 0.09])
    grain = _noise(n, 1, 1, 1)
    streak = _blur(_rng(2).random((1, n)).repeat(n, 0), 1)  # vertical streaks along v
    col = base * (0.80 + 0.25 * grain[..., None] + 0.18 * (streak[..., None] - 0.5))
    u = np.arange(n)
    groove = ((u % 32) < 3)[None, :, None]
    col = np.where(groove, col * 0.45, col)
    edge = ((u % 32) == 3)[None, :, None]
    return np.where(edge, col * 1.18, col)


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


def tex_floorboards(n=256):
    rng = _rng(7)
    col = np.zeros((n, n, 3))
    board = n // 4
    for k in range(4):
        tone = 0.78 + 0.3 * rng.random()
        g = _noise(n, 10 + k, 1, 1)
        col[:, k * board:(k + 1) * board] = np.array([0.24, 0.13, 0.07]) * tone * (0.85 + 0.25 * g[:, k * board:(k + 1) * board, None])
        col[:, k * board] *= 0.5
        cut = rng.integers(0, n)
        col[cut:cut + 2, k * board:(k + 1) * board] *= 0.55
    return col


def tex_flat(n, rgb, seed, amp=0.06):
    g = _noise(n, seed, 1, 1)
    return np.array(rgb) * (1.0 - amp + 2 * amp * g[..., None])


def tex_fabric(n=64):
    y, x = np.mgrid[0:n, 0:n]
    weave = (((x // 2) + (y // 2)) % 2)[..., None]
    return np.array([0.83, 0.76, 0.63]) * (0.92 + 0.08 * weave) * (0.96 + 0.08 * _noise(n, 9, 1, 1)[..., None])


def tex_scroll(w=64, h=160):
    col = np.ones((h, w, 3)) * np.array([0.90, 0.85, 0.72])
    col *= (0.95 + 0.08 * _noise(160, 11, 1, 1)[:h, :w, None])
    y, x = np.mgrid[0:h, 0:w]
    sun = ((x - 32) ** 2 + (y - 112) ** 2) < 13 ** 2
    col[sun] = [0.72, 0.16, 0.10]
    rng = _rng(12)
    for k in range(3):          # three ink strokes
        x0 = 18 + k * 13
        y0 = rng.integers(20, 40)
        col[y0:y0 + rng.integers(30, 60), x0:x0 + 3] = [0.08, 0.07, 0.06]
    col[:6] = col[-6:] = [0.30, 0.17, 0.09]     # rollers
    return col


def save_tex(name, arr):
    h, w = arr.shape[:2]
    img = bpy.data.images.new(name, w, h, alpha=False)
    px = np.ones((h, w, 4))
    px[..., :3] = np.clip(arr, 0, 1)
    img.pixels = px[::-1].ravel()       # Blender rows run bottom-up
    os.makedirs(TEX_DIR, exist_ok=True)
    img.filepath_raw = os.path.join(TEX_DIR, name + ".png")
    img.file_format = "PNG"
    img.save()
    return img


# ------------------------------------------------------------------------------------------------ materials

MATS: dict[str, bpy.types.Material] = {}
TILE: dict[str, float] = {}     # metres per texture repeat


def lit_mat(key, img, tile, rough=0.85):
    m = bpy.data.materials.new("V4_" + key)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tx = nt.nodes.new("ShaderNodeTexImage")
    tx.image = img
    tx.interpolation = "Linear"
    nt.links.new(tx.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.1
    MATS[key] = m
    TILE[key] = tile
    return m


def glow_mat(key, rgb, strength):
    m = bpy.data.materials.new("V4_Glow_" + key)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Emission Color"].default_value = (*rgb, 1)
    bsdf.inputs["Emission Strength"].default_value = strength
    MATS["glow_" + key] = m
    return m


def make_materials():
    lit_mat("walnut_slats", save_tex("T_V4_WalnutSlats", tex_walnut_slats()), 0.8)
    lit_mat("walnut", save_tex("T_V4_Walnut", tex_walnut_grain()), 1.0, 0.6)
    lit_mat("carpet", save_tex("T_V4_CarpetOrange", tex_carpet()), 1.0, 0.95)
    lit_mat("carpet_pit", save_tex("T_V4_CarpetPit", tex_carpet(base=(0.40, 0.13, 0.05), seed=21)), 1.0, 0.95)
    lit_mat("rug", save_tex("T_V4_RugGold", tex_carpet(base=(0.66, 0.48, 0.20), seed=31)), 1.2, 0.95)
    lit_mat("boards", save_tex("T_V4_Floorboards", tex_floorboards()), 1.6, 0.5)
    lit_mat("plaster", save_tex("T_V4_Plaster", tex_flat(128, (0.90, 0.86, 0.78), 13, 0.04)), 2.0, 0.9)
    lit_mat("cream", save_tex("T_V4_Cream", tex_fabric()), 0.5, 0.95)
    lit_mat("lacquer", save_tex("T_V4_Lacquer", tex_flat(64, (0.075, 0.058, 0.05), 14, 0.15)), 1.0, 0.3)
    lit_mat("brass", save_tex("T_V4_Brass", tex_flat(32, (0.76, 0.58, 0.27), 15, 0.05)), 1.0, 0.35)
    lit_mat("celadon", save_tex("T_V4_Celadon", tex_flat(32, (0.56, 0.68, 0.58), 16, 0.05)), 1.0, 0.3)
    lit_mat("scroll", save_tex("T_V4_Scroll", tex_scroll()), 1.0, 0.9)
    glow_mat("lantern", (1.0, 0.74, 0.45), 2.2)
    glow_mat("paper", (1.0, 0.84, 0.60), 1.7)
    glow_mat("cove", (1.0, 0.76, 0.46), 3.0)
    glow_mat("amber", (1.0, 0.50, 0.14), 1.3)
    glow_mat("shelf", (1.0, 0.66, 0.30), 1.2)
    for k in ("lacquer", "walnut", "brass", "plaster"):   # runtime-lit copies: door leaves, the wall's far face
        m = MATS[k].copy()
        m.name = "V4_Dyn_" + k
        MATS["dyn_" + k] = m
    R.MATS.update(MATS)
    glow_mat("green", (0.30, 0.70, 0.36), 1.1)
    g = bpy.data.materials.new("TNG_Glass")     # ShipWindows finds window panes by this name
    g.use_nodes = True
    bsdf = next(n for n in g.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.05, 0.08, 0.14, 1)
    bsdf.inputs["Alpha"].default_value = 0.3
    MATS["glass"] = g


# ------------------------------------------------------------------------------------------------ geometry

def link(ob, role):
    bpy.context.scene.collection.objects.link(ob)
    ob[ROLE] = role
    return ob


def _box_uv(bm, tile):
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for lp in f.loops:
            co = lp.vert.co
            if ax == 2:
                u, v = co.x, co.y
            elif ax == 0:
                u, v = co.y, co.z
            else:
                u, v = co.x, co.z
            lp[uv].uv = (u / tile, v / tile)


def prism(poly, z0, z1, mat_key, role="lit", name="part", grid=0.0, caps=(True, True)):
    """Extrude a 2D polygon from z0 to z1. grid > 0 cuts big faces for the vertex-light bake."""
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
    return finish(bm, name, mat_key, role, grid)


def finish(bm, name, mat_key, role, grid=0.0):
    bm.normal_update()
    if grid > 0:
        grid_cut(bm, grid)
    if mat_key in TILE:
        _box_uv(bm, TILE[mat_key])
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if mat_key:
        me.materials.append(MATS[mat_key])
    return link(bpy.data.objects.new(name, me), role)


def grid_cut(bm, step):
    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    for axis, lo, hi in ((0, min(xs), max(xs)), (1, min(ys), max(ys)), (2, min(zs), max(zs))):
        if hi - lo <= step:
            continue
        k = math.floor(lo / step) + 1
        while k * step < hi - 1e-4:
            no = [0.0, 0.0, 0.0]
            no[axis] = 1.0
            co = [0.0, 0.0, 0.0]
            co[axis] = k * step
            geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
            bmesh.ops.bisect_plane(bm, geom=geom, plane_co=co, plane_no=no)
            k += 1


def circle(cx, cy, r, segs=24, a0=0.0, a1=2 * math.pi):
    full = abs(a1 - a0 - 2 * math.pi) < 1e-6
    k = segs if full else segs + 1
    return [(cx + r * math.cos(a0 + (a1 - a0) * i / segs), cy + r * math.sin(a0 + (a1 - a0) * i / segs)) for i in range(k)]


def annulus(cx, cy, r0, r1, a0, a1, segs=24):
    return circle(cx, cy, r1, segs, a0, a1) + circle(cx, cy, r0, segs, a0, a1)[::-1]


def rrect(cx, cy, w, d, r, ang=0.0, segs=2):
    pts = []
    r = min(r, w / 2 - 1e-3, d / 2 - 1e-3)
    if r < 0.03:   # thin bars and slabs: a plain box reads the same and costs a fifth
        pts = [(w / 2, d / 2), (-w / 2, d / 2), (-w / 2, -d / 2), (w / 2, -d / 2)]
        c, s = math.cos(ang), math.sin(ang)
        return [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]
    for qx, qy, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        ox, oy = qx * (w / 2 - r), qy * (d / 2 - r)
        for i in range(segs + 1):
            a = math.radians(a0 + 90 * i / segs)
            pts.append((ox + r * math.cos(a), oy + r * math.sin(a)))
    c, s = math.cos(ang), math.sin(ang)
    return [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]


def clip_y(poly, y, keep_below):
    out = []
    n = len(poly)
    for i in range(n):
        p, q = poly[i], poly[(i + 1) % n]
        pin = (p[1] <= y) if keep_below else (p[1] >= y)
        qin = (q[1] <= y) if keep_below else (q[1] >= y)
        if pin:
            out.append(p)
        if pin != qin:
            t = (y - p[1]) / (q[1] - p[1])
            out.append((p[0] + (q[0] - p[0]) * t, y))
    return out


def half_width(y):
    """Inner half-width of the smoothed outline at y."""
    for (x0, y0), (x1, y1) in zip(RIGHT, RIGHT[1:]):
        if y0 <= y <= y1 and y1 > y0:
            return x0 + (x1 - x0) * (y - y0) / (y1 - y0)
    return RIGHT[-1][0]


def strip(p, q, o0, o1, z0, z1, mat_key, role="lit", name="wall", grid=0.0):
    """A slab along p->q between offsets o0..o1 on the outward normal (outline is counter-clockwise)."""
    dx, dy = q[0] - p[0], q[1] - p[1]
    L = math.hypot(dx, dy)
    nx, ny = dy / L, -dx / L
    poly = [(p[0] + nx * o0, p[1] + ny * o0), (q[0] + nx * o0, q[1] + ny * o0),
            (q[0] + nx * o1, q[1] + ny * o1), (p[0] + nx * o1, p[1] + ny * o1)]
    return prism(poly, z0, z1, mat_key, role, name, grid)


def quad(pts, mat_key, role, name):
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in pts]
    bm.faces.new(vs)
    return finish(bm, name, mat_key, role)


def bead(cx, cy, zc, r=0.07, h=0.17):
    bm = bmesh.new()
    ring = [bm.verts.new((cx + r * math.cos(i * math.pi / 3), cy + r * math.sin(i * math.pi / 3), zc)) for i in range(6)]
    top = bm.verts.new((cx, cy, zc + h / 2))
    bot = bm.verts.new((cx, cy, zc - h / 2))
    for i in range(6):
        j = (i + 1) % 6
        bm.faces.new((ring[i], ring[j], top))
        bm.faces.new((ring[j], ring[i], bot))
    return bm


COL: list[tuple] = []       # collision prisms: (poly, z0, z1)


def col(poly, z0, z1):
    COL.append((poly, z0, z1))


# ------------------------------------------------------------------------------------------------ the room

def build_shell():
    # Floors: deck-level entry (boards) up to the first riser, two steps, the raised lounge floor, the pit floor.
    entry = clip_y(OUTLINE, STEP_Y, True)
    prism(entry, Z0 - 0.06, Z0, "boards", name="EntryFloor", grid=0.8, caps=(False, True))
    col(entry, Z0 - 0.3, Z0)
    tread = clip_y(clip_y(OUTLINE, STEP_Y, False), STEP_Y + 0.35, True)
    prism(tread, Z0, Z0 + RISE, "carpet", name="Step1", grid=0.8)
    col(tread, Z0, Z0 + RISE)
    w1 = half_width(STEP_Y)   # brass nosing on both risers
    prism([(-w1 + 0.02, STEP_Y), (w1 - 0.02, STEP_Y), (w1 - 0.02, STEP_Y + 0.03), (-w1 + 0.02, STEP_Y + 0.03)],
          Z0 + RISE - 0.03, Z0 + RISE + 0.004, "brass", name="Nosing")
    w2 = half_width(STEP_Y + 0.35)
    prism([(-w2 + 0.02, STEP_Y + 0.35), (w2 - 0.02, STEP_Y + 0.35), (w2 - 0.02, STEP_Y + 0.38), (-w2 + 0.02, STEP_Y + 0.38)],
          MAIN - 0.03, MAIN + 0.004, "brass", name="Nosing2")

    main = clip_y(OUTLINE, STEP_Y + 0.35, False)
    plat = prism(main, Z0, MAIN, "carpet", name="Platform")
    cut = prism(circle(*PIT_C, PIT_R, 48), Z0 - 0.5, MAIN + 0.5, "carpet_pit", name="PitCut")
    mod = plat.modifiers.new("pit", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.object = cut
    mod.solver = "EXACT"
    try:
        mod.material_mode = "TRANSFER"
    except (AttributeError, TypeError):
        pass
    plat.data.materials.append(MATS["carpet_pit"])
    bpy.context.view_layer.objects.active = plat
    plat.select_set(True)
    bpy.ops.object.modifier_apply(modifier="pit")
    plat.select_set(False)
    bpy.data.objects.remove(cut, do_unlink=True)
    bm = bmesh.new()
    bm.from_mesh(plat.data)
    # drop the hidden underside
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.normal.z < -0.9], context="FACES")
    grid_cut(bm, 0.8)
    _box_uv(bm, 1.0)
    bm.to_mesh(plat.data)
    bm.free()
    col_mesh_from(plat)

    prism(circle(*PIT_C, PIT_R + 0.01, 48), Z0 - 0.06, Z0, "carpet_pit", name="PitFloor", grid=0.7, caps=(False, True))
    col(circle(*PIT_C, PIT_R, 24), Z0 - 0.3, Z0)

    # Ceiling
    prism(OUTLINE, CEIL, CEIL + 0.06, "plaster", name="Ceiling", grid=1.2, caps=(True, False))

    # Hull walls: windows with a lit shoji transom above, or solid walnut slats.
    n = len(OUTLINE)
    for i in range(n - 1):
        p, q = OUTLINE[i], OUTLINE[i + 1]
        L = math.hypot(q[0] - p[0], q[1] - p[1])
        col([p, q, (q[0] + (q[1] - p[1]) / L * 0.3, q[1] - (q[0] - p[0]) / L * 0.3),
             (p[0] + (q[1] - p[1]) / L * 0.3, p[1] - (q[0] - p[0]) / L * 0.3)], Z0 - 0.3, CEIL)
        if i not in WINDOW_EDGES:
            strip(p, q, 0.0, 0.3, Z0, CEIL, "walnut_slats", name=f"Wall{i}", grid=1.1)
            continue
        strip(p, q, 0.0, 0.3, Z0, Z0 + SILL, "walnut_slats", name=f"Sill{i}")
        strip(p, q, -0.16, 0.3, Z0 + SILL, Z0 + SILL + 0.05, "walnut", name=f"Ledge{i}")
        strip(p, q, -0.04, 0.3, Z0 + GLASS_TOP, Z0 + GLASS_TOP + 0.06, "walnut", name=f"Rail{i}")
        strip(p, q, -0.04, 0.3, CEIL - 0.06, CEIL, "walnut", name=f"TopRail{i}")
        strip(p, q, 0.12, 0.3, Z0 + GLASS_TOP + 0.06, CEIL - 0.06, None, role="glow", name=f"VIS_Transom{i}")
        bpy.data.objects[f"VIS_Transom{i}"].data.materials.append(MATS["glow_paper"])
        dx, dy = (q[0] - p[0]) / L, (q[1] - p[1]) / L
        nx, ny = dy, -dx
        g0 = (p[0] + nx * 0.1, p[1] + ny * 0.1)
        g1 = (q[0] + nx * 0.1, q[1] + ny * 0.1)
        quad([(g0[0], g0[1], Z0 + SILL + 0.05), (g1[0], g1[1], Z0 + SILL + 0.05),
              (g1[0], g1[1], Z0 + GLASS_TOP), (g0[0], g0[1], Z0 + GLASS_TOP)], "glass", "glass", f"VIS_Glass{i}")
        k = max(1, round(L / 1.5))
        for j in range(k + 1):
            t = j / k * L
            c = (p[0] + dx * t, p[1] + dy * t)
            hw = 0.05 if 0 < j < k else 0.09
            a = (c[0] - dx * hw, c[1] - dy * hw)
            b = (c[0] + dx * hw, c[1] + dy * hw)
            strip(a, b, -0.06, 0.14, Z0 + SILL + 0.05, Z0 + GLASS_TOP, "walnut", name=f"Mullion{i}_{j}")
        # kumiko bars across the transom
        kb = max(2, round(L / 0.36))
        for j in range(1, kb):
            t = j / kb * L
            c = (p[0] + dx * t, p[1] + dy * t)
            a = (c[0] - dx * 0.012, c[1] - dy * 0.012)
            b = (c[0] + dx * 0.012, c[1] + dy * 0.012)
            strip(a, b, 0.02, 0.08, Z0 + GLASS_TOP + 0.06, CEIL - 0.06, "walnut", name=f"Kumiko{i}_{j}")
        strip(p, q, 0.02, 0.08, Z0 + 3.04, Z0 + 3.065, "walnut", name=f"KumikoH{i}")

    # The whole aft wall is this room's (no kit partition behind it since 2026-11-30): walnut slats on the lounge
    # face, cream plaster on the corridor / sickbay face (V4_Dyn_: lit at runtime, the bake never sees those rooms),
    # a 1.8 m doorway with brass-and-walnut casings both sides, and the door's own leaves.
    ya, yb, yc = AFT_BACK, AFT_BACK + 0.02, 33.22
    dw = DOOR_W / 2 + 0.1
    for x0, x1 in ((-14.0, -dw), (dw, 14.0)):
        prism([(x0, yb), (x1, yb), (x1, yc), (x0, yc)], Z0, CEIL, "walnut_slats", name="AftWall", grid=1.1)
        dyn([(x0, ya), (x1, ya), (x1, yb), (x0, yb)], Z0, CEIL, "dyn_plaster", "AftWallBack")
        col([(x0, ya), (x1, ya), (x1, yc), (x0, yc)], Z0 - 0.3, CEIL)
    prism([(-dw, yb), (dw, yb), (dw, yc), (-dw, yc)], Z0 + 2.55, CEIL, "walnut_slats", name="AftWallHead")
    dyn([(-dw, ya), (dw, ya), (dw, yb), (-dw, yb)], Z0 + 2.55, CEIL, "dyn_plaster", "AftWallHeadBack")
    col([(-dw, ya), (dw, ya), (dw, yc), (-dw, yc)], Z0 + 2.55, CEIL)
    for sx in (-1, 1):
        prism(rrect(sx * (dw + 0.06), yc + 0.03, 0.14, 0.12, 0.02), Z0, Z0 + 2.62, "walnut", name="Casing")
        prism(rrect(sx * (dw - 0.01), yc + 0.012, 0.04, 0.05, 0.0), Z0, Z0 + 2.56, "brass", name="CasingBrass")
        dyn(rrect(sx * (dw + 0.06), ya - 0.04, 0.14, 0.08, 0.02), Z0, Z0 + 2.62, "dyn_walnut", "CasingBack")
    prism(rrect(0.0, yc + 0.03, 2 * dw + 0.26, 0.12, 0.02), Z0 + 2.55, Z0 + 2.68, "walnut", name="CasingHead")
    dyn(rrect(0.0, ya - 0.04, 2 * dw + 0.26, 0.08, 0.02), Z0 + 2.55, Z0 + 2.68, "dyn_walnut", "CasingHeadBack")
    # a lit paper lantern-strip over the door, lounge side
    o = prism(rrect(0.0, yc + 0.05, 1.3, 0.04, 0.0), Z0 + 2.74, Z0 + 2.9, None, "glow", "VIS_DoorLantern")
    o.data.materials.append(MATS["glow_paper"])
    DOOR_LEAVES.extend(R.door_leaves("TenForward", 0.0, DOOR_Y, Z0, DOOR_W, 2.45))
    for name in DOOR_LEAVES:
        ob = bpy.data.objects[name]
        for k in ob[R.MATKEY].split("|"):
            ob.data.materials.append(MATS[k])
        R._smart_uv(ob)


AFT_BACK = 32.83
DOOR_W = 1.6
DOOR_Y = (AFT_BACK + 33.22) / 2
DOOR_LEAVES: list[str] = []


def dyn(poly, z0, z1, mat_key, name):
    """Static but runtime-lit (faces another room the bake does not contain)."""
    o = prism(poly, z0, z1, None, "dyn", name)
    o.data.materials.append(MATS[mat_key])
    bm = bmesh.new()
    bm.from_mesh(o.data)
    _box_uv(bm, 1.0 if "walnut" in mat_key else 2.0)
    bm.to_mesh(o.data)
    bm.free()
    return o


def col_mesh_from(ob):
    me = ob.data.copy()
    co = bpy.data.objects.new("ColPlatform", me)
    link(co, "col")


def build_ceiling_features():
    # Valance ring over the pit with a cove washing the ceiling.
    prism(annulus(*PIT_C, 4.4, 4.62, 0, 2 * math.pi, 48), CEIL - 0.26, CEIL, "walnut", name="Valance")
    o = prism(annulus(*PIT_C, 4.2, 4.38, 0, 2 * math.pi, 48), CEIL - 0.08, CEIL - 0.05, None, "glow", "VIS_Cove")
    o.data.materials.append(MATS["glow_cove"])


def lantern(cx, cy, rings, beads, top_drop=0.45, name="Lantern"):
    """Kiriko-style strands of faceted glass beads hanging from a walnut canopy."""
    bms = []
    for r, k in rings:
        for s in range(k):
            a = 2 * math.pi * s / k + (0.3 if r < 0.5 else 0.0)
            x, y = cx + r * math.cos(a), cy + r * math.sin(a)
            for b in range(beads):
                bms.append(bead(x, y, CEIL - top_drop - b * 0.24 - (0.12 if s % 2 else 0.0)))
    me = bpy.data.meshes.new("VIS_" + name)
    out = bmesh.new()
    for b in bms:
        tmp = bpy.data.meshes.new("tmp")
        b.to_mesh(tmp)
        b.free()
        out.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
    out.to_mesh(me)
    out.free()
    me.materials.append(MATS["glow_lantern"])
    link(bpy.data.objects.new("VIS_" + name, me), "glow")
    rmax = max(r for r, _ in rings) + 0.15
    prism(circle(cx, cy, rmax, 18), CEIL - 0.08, CEIL, "walnut", name=name + "Canopy")
    # cords: one thin brass rod per ring point would cost tris; a single stem reads fine from below
    prism(circle(cx, cy, 0.02, 6), CEIL - top_drop + 0.1, CEIL - 0.08, "brass", name=name + "Stem")


def chair(cx, cy, face, z):
    """Okura-style low lounge chair facing `face` (radians, direction of the sitter's view)."""
    back = face + math.pi
    bx, by = math.cos(back), math.sin(back)
    prism(rrect(cx, cy, 0.62, 0.60, 0.05, face - math.pi / 2), z + 0.04, z + 0.20, "walnut", name="ChairBase")
    prism(rrect(cx - bx * 0.02, cy - by * 0.02, 0.60, 0.58, 0.12, face - math.pi / 2), z + 0.20, z + 0.40, "cream", name="ChairSeat")
    prism(rrect(cx + bx * 0.24, cy + by * 0.24, 0.60, 0.14, 0.06, face - math.pi / 2), z + 0.40, z + 0.82, "cream", name="ChairBack")
    px, py = -by, bx
    for s in (-1, 1):
        prism(rrect(cx + px * s * 0.33, cy + py * s * 0.33, 0.06, 0.62, 0.02, face - math.pi / 2), z + 0.20, z + 0.56, "walnut", name="ChairArm")
    col(rrect(cx, cy, 0.7, 0.66, 0.05, face - math.pi / 2), z, z + 0.45)


def plum_set(cx, cy, z, toward=0.0):
    prism(circle(cx, cy, 1.95, 20), z, z + 0.012, "rug", name="SetRug", caps=(False, True))
    prism(circle(cx, cy, 0.46, 14), z + 0.05, z + 0.40, "lacquer", name="SetTable")
    prism(circle(cx, cy, 0.50, 14), z + 0.40, z + 0.43, "walnut", name="SetTableTop")
    col(circle(cx, cy, 0.5, 12), z, z + 0.43)
    for k in range(5):
        a = toward + 2 * math.pi * k / 5
        chair(cx + 1.12 * math.cos(a), cy + 1.12 * math.sin(a), a + math.pi, z)
    lantern(cx, cy, [(0.32, 6)], 4, top_drop=0.40, name=f"Lantern_{cx:+.0f}_{cy:.0f}")


def build_pit():
    cx, cy = PIT_C
    a0, a1 = -math.pi / 2 + GAP / 2, 1.5 * math.pi - GAP / 2
    prism(annulus(cx, cy, PIT_R - 0.72, PIT_R - 0.18, a0, a1, 40), Z0, Z0 + 0.40, "cream", name="PitSeat")
    prism(annulus(cx, cy, PIT_R - 0.18, PIT_R, a0, a1, 40), Z0, MAIN + 0.30, "cream", name="PitBack")
    prism(annulus(cx, cy, PIT_R, PIT_R + 0.08, a0, a1, 40), MAIN, MAIN + 0.34, "walnut", name="PitBackCap")
    col(annulus(cx, cy, PIT_R - 0.72, PIT_R + 0.08, a0, a1, 20), Z0, Z0 + 0.42)
    col(annulus(cx, cy, PIT_R - 0.18, PIT_R + 0.08, a0, a1, 20), Z0, MAIN + 0.34)
    for k in range(12):   # back cushions leaning on the pit wall
        a = a0 + (a1 - a0) * (k + 0.5) / 12
        prism(rrect(cx + (PIT_R - 0.30) * math.cos(a), cy + (PIT_R - 0.30) * math.sin(a), 0.20, 0.62, 0.08, a),
              Z0 + 0.40, Z0 + 0.86, "cream", name="Cushion")
    # one step down at the entry
    step = annulus(cx, cy, PIT_R - 0.72, PIT_R, -math.pi / 2 - GAP / 2 + 0.03, -math.pi / 2 + GAP / 2 - 0.03, 8)
    prism(step, Z0, Z0 + RISE, "carpet", name="PitStep")
    col(step, Z0, Z0 + RISE)
    prism(circle(cx, cy, 1.15, 40), Z0, Z0 + 0.34, "lacquer", name="PitTable")
    prism(annulus(cx, cy, 1.10, 1.17, 0, 2 * math.pi, 40), Z0 + 0.34, Z0 + 0.37, "brass", name="PitTableRim")
    col(circle(cx, cy, 1.17, 16), Z0, Z0 + 0.37)
    lantern(cx, cy, [(0.78, 12), (0.38, 6)], 5, top_drop=0.45, name="LanternPit")


def build_lattice():
    for sx in (-1, 1):
        x0, y0 = sx * 5.4, 44.0
        prism(rrect(x0, y0, 0.12, 3.5, 0.02), MAIN, MAIN + 0.08, "walnut", name="LatticeFoot")
        prism(rrect(x0, y0, 0.12, 3.5, 0.02), MAIN + 2.32, MAIN + 2.42, "walnut", name="LatticeTop")
        for e in (-1, 1):
            prism(rrect(x0, y0 + e * 1.72, 0.12, 0.08, 0.01), MAIN, MAIN + 2.42, "walnut", name="LatticePost")
        for k in range(1, 10):
            prism(rrect(x0, y0 - 1.72 + k * 0.344, 0.035, 0.035, 0.005), MAIN + 0.08, MAIN + 2.32, "walnut", name="LatticeV")
        for h in range(1, 16):
            prism(rrect(x0, y0, 0.04, 3.44, 0.005), MAIN + 0.08 + h * 0.14, MAIN + 0.10 + h * 0.14, "walnut", name="LatticeH")
        col(rrect(x0, y0, 0.14, 3.5, 0.02), MAIN, MAIN + 2.42)


def build_bar():
    y_front, y_back = 35.3, 34.6
    for sx in (-1, 1):
        x0, x1 = sorted((sx * 2.1, sx * 9.2))
        cx, w = (x0 + x1) / 2, x1 - x0
        prism(rrect(cx, (y_front + y_back) / 2, w, y_front - y_back, 0.18), Z0, Z0 + 1.04, "walnut_slats", name="BarBody")
        prism(rrect(cx, (y_front + y_back) / 2 + 0.05, w + 0.16, 0.86, 0.22), Z0 + 1.04, Z0 + 1.10, "lacquer", name="BarTop")
        prism(rrect(cx, y_front + 0.16, w - 0.3, 0.04, 0.01), Z0 + 0.20, Z0 + 0.24, "brass", name="FootRail")
        col(rrect(cx, (y_front + y_back) / 2, w + 0.16, 0.86, 0.1), Z0, Z0 + 1.1)
        # back shelves on the aft wall, bottles in front of a glow strip
        for zz in (1.30, 1.78):
            prism([(x0 + 0.3, 33.22), (x1 - 0.3, 33.22), (x1 - 0.3, 33.55), (x0 + 0.3, 33.55)], Z0 + zz, Z0 + zz + 0.04, "lacquer", name="Shelf")
        o = prism([(x0 + 0.4, 33.23), (x1 - 0.4, 33.23), (x1 - 0.4, 33.26), (x0 + 0.4, 33.26)], Z0 + 1.34, Z0 + 1.76, None, "glow", "VIS_ShelfGlow")
        o.data.materials.append(MATS["glow_shelf"])
        k = 0
        x = x0 + 0.5
        while x < x1 - 0.45:
            for zz in (1.34, 1.82):
                o = prism(circle(x, 33.40, 0.045, 6), Z0 + zz, Z0 + zz + 0.30 + 0.04 * (k % 3), None, "glow", "VIS_Bottle")
                o.data.materials.append(MATS["glow_amber" if k % 3 else "glow_green"])
            x += 0.26
            k += 1
        for j in range(6):
            sxp = x0 + 0.6 + j * (w - 1.2) / 5
            prism(circle(sxp, 35.85, 0.045, 6), Z0, Z0 + 0.72, "brass", name="StoolPost")
            prism(circle(sxp, 35.85, 0.22, 10), Z0, Z0 + 0.03, "brass", name="StoolFoot")
            prism(circle(sxp, 35.85, 0.21, 10), Z0 + 0.72, Z0 + 0.80, "cream", name="StoolSeat")
            col(circle(sxp, 35.85, 0.22, 8), Z0, Z0 + 0.8)


def build_tokonoma():
    """A display alcove on each solid diagonal wall: lacquer plinth, celadon vase with a branch, hanging scroll."""
    for sx in (-1, 1):
        p, q = (sx * 9.0, 49.0), (sx * 6.0, 52.0)
        if sx < 0:
            p, q = q, p
        L = math.hypot(q[0] - p[0], q[1] - p[1])
        dx, dy = (q[0] - p[0]) / L, (q[1] - p[1]) / L
        nx, ny = dy, -dx
        strip(p, q, -0.45, 0.0, MAIN, MAIN + 0.16, "lacquer", name="TokoPlinth")
        col([(p[0] - nx * 0.45, p[1] - ny * 0.45), (q[0] - nx * 0.45, q[1] - ny * 0.45), q, p], MAIN, MAIN + 0.16)
        c = ((p[0] + q[0]) / 2 - nx * 0.22, (p[1] + q[1]) / 2 - ny * 0.22)
        vx, vy = c[0] + dx * 0.55, c[1] + dy * 0.55
        prism(circle(vx, vy, 0.11, 8), MAIN + 0.16, MAIN + 0.52, "celadon", name="Vase")
        prism(circle(vx, vy, 0.06, 8), MAIN + 0.52, MAIN + 0.60, "celadon", name="VaseNeck")
        for b, (ox, oz, h) in enumerate(((0.0, 0.6, 0.7), (0.12, 1.0, 0.45), (-0.10, 0.9, 0.4))):
            prism(rrect(vx + dx * ox, vy + dy * ox, 0.025, 0.025, 0.005, 0), MAIN + oz, MAIN + oz + h, "walnut", name="Branch")
        # scroll flat on the wall, a little left of centre
        s0 = (c[0] - dx * 0.55 + nx * 0.2, c[1] - dy * 0.55 + ny * 0.2)
        a = (s0[0] - dx * 0.26 - nx * 0.01, s0[1] - dy * 0.26 - ny * 0.01)
        b = (s0[0] + dx * 0.26 - nx * 0.01, s0[1] + dy * 0.26 - ny * 0.01)
        bm = bmesh.new()
        vs = [bm.verts.new((a[0], a[1], MAIN + 0.55)), bm.verts.new((b[0], b[1], MAIN + 0.55)),
              bm.verts.new((b[0], b[1], MAIN + 1.85)), bm.verts.new((a[0], a[1], MAIN + 1.85))]
        f = bm.faces.new(vs)
        uv = bm.loops.layers.uv.verify()
        for lp, t in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
            lp[uv].uv = t
        me = bpy.data.meshes.new("Scroll")
        bm.to_mesh(me)
        bm.free()
        me.materials.append(MATS["scroll"])
        link(bpy.data.objects.new("Scroll", me), "lit")


def build_collision():
    bm = bmesh.new()
    for poly, z0, z1 in COL:
        a = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(poly, poly[1:] + poly[:1]))
        if a < 0:
            poly = poly[::-1]
        bot = [bm.verts.new((x, y, z0)) for x, y in poly]
        top = [bm.verts.new((x, y, z1)) for x, y in poly]
        bm.faces.new(bot[::-1])
        bm.faces.new(top)
        n = len(poly)
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((bot[i], bot[j], top[j], top[i]))
    me = bpy.data.meshes.new("V4_TenForward-colonly")
    bm.to_mesh(me)
    bm.free()
    link(bpy.data.objects.new("V4_TenForward-colonly", me), "col")
    plat = bpy.data.objects.get("ColPlatform")
    if plat is not None:
        plat.name = "V4_TenForwardPlatform-colonly"


# ------------------------------------------------------------------------------------------------ bake

def join_role(role, name):
    obs = [o for o in bpy.context.scene.objects if o.get(ROLE) == role and o.type == "MESH"]
    if not obs:
        return None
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
    return ob


def drop_hidden_faces(ob):
    """Faces outside the room (backs and tops of the hull walls) and undersides resting on a floor are never seen."""
    n = len(OUTLINE)
    segs = [(OUTLINE[i], OUTLINE[(i + 1) % n]) for i in range(n)]

    def outside_by(x, y):
        # The outline is not convex (the 13, 37 corner turns in), so: ray-cast inside test + distance to the edges.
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

    floors = (Z0, Z0 + RISE, MAIN)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    dead = []
    for f in bm.faces:
        c = f.calc_center_median()
        if outside_by(c.x, c.y) > 0.2 or (f.normal.z < -0.9 and any(abs(c.z - z) < 0.06 for z in floors)):
            dead.append(f)
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bm.to_mesh(ob.data)
    bm.free()
    print(f"[v4] dropped {len(dead)} hidden faces")


BAKE_LIGHTS: list[bpy.types.Object] = []
RUNTIME_LIGHTS: list[dict] = []


def add_light(kind, loc, energy, color, size=0.3, rot=(0, 0, 0), runtime=None):
    bpy.ops.object.light_add(type=kind, location=loc, rotation=rot)
    ob = bpy.context.active_object
    ob.data.energy = energy
    ob.data.color = color
    if kind == "AREA":
        ob.data.size = size
    else:
        ob.data.shadow_soft_size = size
    BAKE_LIGHTS.append(ob)
    if runtime:
        RUNTIME_LIGHTS.append({"pos": [round(loc[0], 3), round(loc[2], 3), round(-loc[1], 3)], **runtime})
    return ob


def bake_lights():
    warm = (1.0, 0.80, 0.58)
    add_light("POINT", (PIT_C[0], PIT_C[1], CEIL - 1.1), 220, warm, 0.6, runtime={"range": 7.0, "energy": 1.2})
    for cx, cy in SET_POS:
        add_light("POINT", (cx, cy, CEIL - 0.95), 90, warm, 0.35, runtime={"range": 4.5, "energy": 0.8})
    # general recessed light: broad, soft, from the ceiling
    for y in (35.0, 41.0, 47.0, 53.0):
        hw = half_width(y)
        bpy.ops.object.light_add(type="AREA", location=(0, y, CEIL - 0.04))
        a = bpy.context.active_object
        a.data.shape = "RECTANGLE"
        a.data.size, a.data.size_y = max(2.0, hw * 1.6), 4.5
        a.data.energy = 60 * hw
        a.data.color = warm
        BAKE_LIGHTS.append(a)
    for sx in (-1, 1):   # tokonoma downlights
        add_light("SPOT", (sx * 7.3, 50.4, CEIL - 0.1), 60, (1.0, 0.85, 0.65), 0.1)
        BAKE_LIGHTS[-1].data.spot_size = math.radians(55)
    # bar back glow
    for sx in (-1, 1):
        add_light("AREA", (sx * 5.65, 33.5, Z0 + 1.55), 40, (1.0, 0.6, 0.25), 3.0, rot=(math.radians(-90), 0, 0))
    RUNTIME_LIGHTS.append({"pos": [0.0, round(Z0 + 2.6, 3), -35.5], "range": 6.0, "energy": 0.7})


def space_world(strength):
    w = bpy.data.worlds.new("Space")
    bpy.context.scene.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.025, 0.04, 0.10, 1)
    bg.inputs["Strength"].default_value = strength
    return w


def bake(lit_ob):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.max_bounces = 4
    sc.cycles.diffuse_bounces = 3
    space_world(0.6)
    me = lit_ob.data
    ca = me.color_attributes.new("Light", "FLOAT_COLOR", "CORNER")
    me.color_attributes.active_color = ca
    for o in sc.objects:
        if o.get(ROLE) in ("glass", "col"):
            o.hide_render = True
    # Bake against desaturated albedo so the orange carpet does not paint the ceiling orange (the bounce stays warm,
    # just not carpet-coloured); the export keeps the real textures.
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
    print(f"[v4] baking vertex light: {len(me.loops)} corners, {SAMPLES} samples")
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"DIRECT", "INDIRECT"})
    for nt, hs, tx, bsdf in hs_nodes:
        nt.nodes.remove(hs)
        nt.links.new(tx.outputs["Color"], bsdf.inputs["Base Color"])
    for o in sc.objects:
        if o.get(ROLE) in ("glass", "col"):
            o.hide_render = False
    # Store light / scale so it fits glTF's 0..1 colours; the game multiplies by light_scale back.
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

def export(lit, scale):
    for o in BAKE_LIGHTS:
        o.select_set(False)
    bpy.ops.object.select_all(action="DESELECT")
    for o in bpy.context.scene.objects:
        if o.get(ROLE) in ("lit", "glow", "glass", "col", "door", "dyn"):
            o.select_set(True)
    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_materials="EXPORT", export_vertex_color="ACTIVE",
                              export_lights=False, export_cameras=False)
    tris = {}
    for o in bpy.context.scene.objects:
        if o.get(ROLE) in ("lit", "glow", "glass") and o.type == "MESH":
            tris[o.get(ROLE)] = tris.get(o.get(ROLE), 0) + sum(len(p.vertices) - 2 for p in o.data.polygons)
    meta = {
        "room": "CREW LOUNGE (TEN-FORWARD)", "deck": DECK, "level": LEVEL, "room_id": 41,
        "glb": "res://assets/models/interiors/v4_ten_forward.glb", "light_scale": round(scale, 4),
        "floor_y": Z0, "lounge_floor_y": MAIN, "tris": tris, "lights": RUNTIME_LIGHTS,
        "doors": [{"label": "D03_TEN_FORWARD_V4", "deck": LEVEL, "room": "CREW LOUNGE (TEN-FORWARD)", "style": "standard",
                   "visual": "v4", "pos": [0.0, Z0, round(-DOOR_Y, 3)], "rot_y": 0.0, "width": DOOR_W, "height": 2.45,
                   "open_radius": 2.6, "leaves": DOOR_LEAVES}],
        "station": {"id": "lounge_bbs", "label": "TEN-FORWARD BAR\n[E] Coalition Contracts & Replicator",
                    "pos": [0.0, round(Z0 + 1.1, 3), -36.2], "radius": 2.4},
        "look": "okura", "built_by": "tools/build_v4_lounge_blender.py",
    }
    with open(OUT_META, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=1)
    print("[v4] exported", OUT_GLB, tris)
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


def renders(scale):
    sc = bpy.context.scene
    for o in BAKE_LIGHTS:
        o.hide_render = True
    for o in sc.objects:
        if o.get(ROLE) in ("glass", "col"):
            o.hide_render = True
    preview_materials(scale)
    for k in ("dyn_lacquer", "dyn_walnut", "dyn_brass", "dyn_plaster"):   # runtime-lit in game: flat here
        nt = MATS[k].node_tree
        tx = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        em = nt.nodes.new("ShaderNodeEmission")
        em.inputs["Strength"].default_value = 0.9
        nt.links.new(tx.outputs["Color"], em.inputs["Color"])
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    w = space_world(1.0)
    # stars + a planet so the windows read as windows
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
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=260, location=(-140, 620, -120))
    pl = bpy.context.active_object
    pm = bpy.data.materials.new("planet")
    pm.use_nodes = True
    pb = next(n for n in pm.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    pb.inputs["Base Color"].default_value = (0, 0, 0, 1)
    pb.inputs["Emission Color"].default_value = (0.12, 0.36, 0.66, 1)
    pb.inputs["Emission Strength"].default_value = 1.2
    pl.data.materials.append(pm)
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
    os.makedirs(SHOT_DIR, exist_ok=True)
    shots = {
        "a_door": ((0.0, 38.2, MAIN + 1.65), (0.0, 58.0, MAIN + 0.6)),
        "b_bow": ((2.2, 56.5, MAIN + 1.65), (-3.0, 37.0, Z0 + 0.9)),
        "c_pit": ((-1.6, 45.3, Z0 + 1.15), (9.0, 44.0, Z0 + 1.6)),
        "d_bar": ((6.5, 38.6, MAIN + 1.6), (3.0, 33.4, Z0 + 1.2)),
    }
    for tag, (loc, look) in shots.items():
        cam = bpy.data.cameras.new(tag)
        cam.lens = 18
        ob = bpy.data.objects.new("cam_" + tag, cam)
        sc.collection.objects.link(ob)
        ob.location = loc
        ob.rotation_euler = (Vector(look) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.camera = ob
        sc.render.filepath = os.path.join(SHOT_DIR, f"ten_forward_{tag}.png")
        bpy.ops.render.render(write_still=True)


SET_POS = [(9.4, 41.0), (-9.4, 41.0), (7.4, 47.6), (-7.4, 47.6), (0.0, 56.3)]


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    make_materials()
    build_shell()
    build_ceiling_features()
    build_pit()
    build_lattice()
    build_bar()
    build_tokonoma()
    for (cx, cy) in SET_POS:
        toward = math.atan2(cy - PIT_C[1], cx - PIT_C[0]) if (cx, cy) != (0.0, 56.3) else -math.pi / 2
        plum_set(cx, cy, MAIN, toward + math.pi / 5)
    build_collision()
    lit = join_role("lit", "V4_TenForward_Lit")
    drop_hidden_faces(lit)
    join_role("glow", "VIS_V4_TenForward_Glow")
    join_role("glass", "VIS_V4_TenForward_Glass")
    bake_lights()
    scale = bake(lit) if DO_BAKE else 1.0
    meta = export(lit, scale)
    os.makedirs(os.path.dirname(BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND)
    if DO_RENDERS:
        renders(scale)
    print("V4_LOUNGE_DONE", json.dumps(meta["tris"]))


main()
