"""Hero_Ship_v4-Grade Unified Exterior + Lofted Airline-Cabin 3-Room Interior Starter Ship (~26m).

Combines the approved Hero_Ship_v4 exterior baseline (32-seg smooth_aerofoil_ring parabolic fuselage,
stepped chamfered Python delta wings, 4-tier Bridge Dome, matte-graphite prow, louvered radiator hump)
with a continuous lofted 14-vertex curved airline-cabin 3-room interior:

  - Continuous 14-vertex curved airline-cabin profile with structural overhead ribs every 1.8m
  - Flush warm shoulder cove lighting between every rib + central ceiling spine beam
  - 45-degree chamfered octagonal bulkhead doorways between Bridge <-> Lounge <-> Cargo Bay
  - 1-segment angle-limited Bevel (0.025m) + smooth shading with sharp trim seams on all furniture
  - Sculpted Pilot Chair with tapered winged headrest + curved wraparound Bridge console + overhead gauges
  - Curved hull-conforming lounge banquette, rounded Mahjong/dining table, tubular-frame chairs, curved walnut bunks
  - Dark slate-steel Cargo Bay with structural ribs, recessed equipment bays, 6 cargo pads & lowered stern ramp
  - Vertex-color baked Ambient Occlusion + warm lighting multiplied into Base Color, Closest texture filtering,
    and all furniture/pallets snapped flush to deck floor via world bound_box minimums.

Usage:
  blender -b --factory-startup -P tools/build_starter_ship_blender.py -- [--samples 24] [--no-bake] [--no-renders]
"""
from __future__ import annotations

import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

import build_hero_ship_v4_blender as v4
import ship_polish
import v4_room_common as C

PROJECT = C.PROJECT
TEX_DIR = os.path.join(PROJECT, "assets/textures/starter_ship")
GLB_PATH = os.path.join(PROJECT, "assets/models/starter_ship.glb")
BLEND_PATH = os.path.join(PROJECT, "assets/models/starter_ship.blend")
META_PATH = os.path.join(PROJECT, "data/deckplans/starter_ship_meta.json")
RENDERS_DIR = os.path.join(PROJECT, "docs/screens/starter_ship")

Z_OFF = 2.05       # lifts Hero_Ship_v4 belly cleanly above landing gear at z=0.0
FLOOR_Z = 1.05     # single flat interior deck height
CEIL_Z = 3.50      # vaulted airline-cabin crown height inside Hero_Ship_v4 fuselage

EXT_OBJS: list[bpy.types.Object] = []
LIT_PARTS: list[bpy.types.Object] = []
GLOW_PARTS: list[bpy.types.Object] = []
GLASS_PARTS: list[bpy.types.Object] = []
FURNITURE_PARTS: list[bpy.types.Object] = []


# ------------------------------------------------------------------------------------------------ textures & materials

def _save_tex(name: str, arr: np.ndarray):
    h, w = arr.shape[:2]
    img = bpy.data.images.get(name) or bpy.data.images.new(name, w, h, alpha=False)
    if tuple(img.size) != (w, h):
        img.scale(w, h)
    px = np.ones((h, w, 4), dtype=np.float32)
    px[..., :3] = np.clip(arr, 0.0, 1.0)
    img.pixels = px[::-1].ravel()
    os.makedirs(TEX_DIR, exist_ok=True)
    img.filepath_raw = os.path.join(TEX_DIR, name + ".png")
    img.file_format = "PNG"
    img.save()
    return img


def tex_hazard(n=128):
    y, x = np.mgrid[0:n, 0:n]
    stripe = (((x + y) // 16) % 2) == 0
    col = np.zeros((n, n, 3), dtype=np.float32)
    col[stripe] = (0.92, 0.68, 0.14)
    col[~stripe] = (0.14, 0.16, 0.20)
    return col


def tex_slate_panel(n=128, base=(0.24, 0.28, 0.34), seed=230):
    col = np.array(base) * (0.90 + 0.18 * C._noise(n, seed, 2, 1)[..., None])
    y, x = np.mgrid[0:n, 0:n]
    seam = ((x % 64) < 2) | ((y % 64) < 2)
    col[seam] *= 0.62
    rivet = (((x % 32) == 4) | ((x % 32) == 28)) & (((y % 32) == 4) | ((y % 32) == 28))
    col[rivet] *= 0.72
    return np.clip(col, 0.0, 1.0)


def tex_cabin_liner(n=128, base=(0.76, 0.71, 0.62), seed=235):
    col = np.array(base) * (0.93 + 0.12 * C._noise(n, seed, 2, 1)[..., None])
    y, x = np.mgrid[0:n, 0:n]
    seam = ((y % 64) < 1)
    col[seam] *= 0.80
    return np.clip(col, 0.0, 1.0)


def setup_interior_materials():
    """Warm airline-cabin x Dreamcast retro-futurist palette with Closest texture filtering."""
    C.make_materials()
    # Warm cabin liner, ribbed walnut, terracotta upholstery, ochre runner, dark slate-steel cargo
    C.lit_mat("cabin_liner", _save_tex("T_SS_CabinLiner", tex_cabin_liner(base=(0.78, 0.73, 0.64), seed=235)), 2.2, 0.86)
    C.lit_mat("cabin_rib", _save_tex("T_SS_CabinRib", tex_cabin_liner(base=(0.52, 0.48, 0.42), seed=236)), 1.8, 0.78)
    C.lit_mat("bulkhead_steel", _save_tex("T_SS_BulkSteel", tex_slate_panel(base=(0.40, 0.43, 0.46), seed=237)), 2.0, 0.70)
    C.lit_mat("slate_cargo", _save_tex("T_SS_SlateCargo", tex_slate_panel(base=(0.20, 0.24, 0.30), seed=238)), 2.2, 0.72)
    C.lit_mat("slate_rib", _save_tex("T_SS_SlateRib", tex_slate_panel(base=(0.30, 0.35, 0.42), seed=239)), 1.8, 0.68)
    C.lit_mat("cargo_deck", _save_tex("T_SS_CargoDeck", tex_slate_panel(base=(0.22, 0.26, 0.31), seed=240)), 2.4, 0.80)
    C.lit_mat("wood_warm", _save_tex("T_SS_WoodWarm", C.tex_walnut_slats(128)), 1.1, 0.68)
    C.lit_mat("wood_trim", _save_tex("T_SS_WoodTrim", C.tex_walnut_grain(128)), 1.2, 0.58)
    C.lit_mat("leather_terra", _save_tex("T_SS_LeatherTerra", C.tex_flat(64, (0.64, 0.31, 0.16), 241, 0.06)), 0.8, 0.72)
    C.lit_mat("chair_tan", _save_tex("T_SS_ChairTan", C.tex_flat(64, (0.62, 0.52, 0.38), 242, 0.06)), 0.8, 0.74)
    C.lit_mat("rug_ochre", _save_tex("T_SS_RugOchre", C.tex_carpet(base=(0.74, 0.54, 0.18), seed=243)), 1.2, 0.94)
    C.lit_mat("bunk_teal", _save_tex("T_SS_BunkTeal", C.tex_flat(64, (0.16, 0.48, 0.44), 244, 0.06)), 0.8, 0.90)
    C.lit_mat("chrome_tube", _save_tex("T_SS_ChromeTube", C.tex_flat(32, (0.68, 0.70, 0.72), 245, 0.04)), 1.0, 0.30)
    C.lit_mat("hazard", _save_tex("T_SS_Hazard", tex_hazard()), 1.0, 0.76)

    # Flush warm amber/cream cove lighting (#FFF0D4, uncapped below 1.2 so it never clips to pure white!)
    C.glow_mat("cove_flush", (1.0, 0.90, 0.68), 1.15)
    C.glow_mat("viewport_pane", (0.64, 0.78, 0.88), 0.92)
    C.glow_mat("warp_cyan", (0.28, 0.88, 1.0), 1.65)
    C.glow_mat("equip_led", (1.0, 0.60, 0.16), 1.45)
    C.glow_mat("headlight", (0.98, 0.94, 0.84), 1.25)

    # Force 'Closest' interpolation on EVERY image texture node across all interior materials (user spec!)
    for m in C.MATS.values():
        if m.use_nodes:
            for n in m.node_tree.nodes:
                if n.type == "TEX_IMAGE":
                    n.interpolation = "Closest"

    g = C.MATS["glass"]
    bsdf = next(n for n in g.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.06, 0.16, 0.24, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.08
    bsdf.inputs["Alpha"].default_value = 0.26


# ------------------------------------------------------------------------------------------------ 1. Hero_Ship_v4 Exterior

def build_hero_v4_exterior():
    """Approved Hero_Ship_v4 exterior wrapping cleanly around the curved 14-vertex cabin interior."""
    ship_polish.install(v4)
    v4.generate_clean_aztec_textures(1024)

    m_pri = v4.make_ceramic_mat("HS_Aztec_Primary", (1.0, 1.0, 1.0), metal=0.16, norm_strength=0.45)
    m_sec = v4.make_ceramic_mat("HS_Aztec_Secondary", (0.80, 0.79, 0.76), metal=0.22, norm_strength=0.42)
    m_acc = v4.make_ceramic_mat("HS_Aztec_Accent", (0.76, 0.14, 0.16), metal=0.20, norm_strength=0.30)
    m_graph = v4.make_solid_mat("HS_Dark_Metal", (0.14, 0.16, 0.20), metal=0.48, rough=0.52)
    m_gun = v4.make_solid_mat("HS_Titanium_Frame", (0.24, 0.27, 0.32), metal=0.62, rough=0.38)
    m_glass = C.MATS["glass"]
    m_cyan = v4.make_solid_mat("HS_Alcubierre_Cyan", (0.28, 0.88, 1.0), metal=0.0, rough=0.18, emit=(0.28, 0.90, 1.0), emit_energy=2.2)
    m_buss = v4.make_solid_mat("HS_Bussard_Red", (0.92, 0.10, 0.08), metal=0.10, rough=0.16, emit=(0.95, 0.10, 0.06), emit_energy=1.42)
    m_nav = v4.make_solid_mat("HS_Headlight_White", (1.0, 0.98, 0.92), metal=0.0, rough=0.15, emit=(1.0, 0.98, 0.92), emit_energy=2.4)
    m_win = v4.make_solid_mat("HS_Window_Warm", (1.0, 0.92, 0.72), metal=0.0, rough=0.15, emit=(1.0, 0.92, 0.72), emit_energy=2.2)
    mats = [m_pri, m_sec, m_acc, m_graph, m_gun, m_glass, m_cyan, m_buss, m_nav, m_win]
    PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, BUSS, NAV, WIN = range(10)

    def _shift(v: Vector) -> Vector:
        return Vector((v.x, v.y, v.z + Z_OFF))

    def _shift_rings(rings):
        return [[_shift(p) for p in r] for r in rings]

    bm_fuse = bmesh.new()
    fuse_stations = [
        (-9.6,  3.75,  1.92, -1.25,  0.12, PRI),
        (-7.2,  4.65,  2.25, -1.32,  0.15, PRI),
        (-3.0,  5.25,  2.55, -1.45,  0.15, PRI),
        ( 2.0,  5.15,  2.62, -1.45,  0.15, PRI),
        ( 6.8,  4.25,  2.30, -1.25,  0.12, PRI),
        (10.5,  2.95,  1.58, -1.08,  0.10, PRI),
        (13.4,  1.62,  0.86, -0.56,  0.06, PRI),
        (13.45, 1.59,  0.84, -0.55,  0.06, GRAPH),
        (15.2,  0.82,  0.44, -0.32,  0.03, GRAPH),
        (16.0,  0.42,  0.24, -0.20,  0.02, GRAPH),
    ]
    vert_rings = [
        [bm_fuse.verts.new(_shift(p)) for p in v4.smooth_aerofoil_ring(y, rx, zt, zb, zc, 32)]
        for (y, rx, zt, zb, zc, _m) in fuse_stations
    ]
    n_seg = len(vert_rings[0])
    for r in range(len(vert_rings) - 1):
        r0, r1 = vert_rings[r], vert_rings[r + 1]
        m_seg = fuse_stations[r + 1][5]
        y_mid = 0.5 * (fuse_stations[r][0] + fuse_stations[r + 1][0])
        for i in range(n_seg):
            j = (i + 1) % n_seg
            c = (r0[i].co + r0[j].co + r1[j].co + r1[i].co) * 0.25
            if 7.2 <= y_mid <= 11.2 and abs(c.x) < 2.2 and c.z > 2.25:
                continue
            f = bm_fuse.faces.new((r0[i], r0[j], r1[j], r1[i]))
            f.material_index = m_seg
    f_fwd = bm_fuse.faces.new(vert_rings[-1])
    f_fwd.material_index = GRAPH

    # Stern Cargo Bay Portal Collar
    for sx in (-1.0, 1.0):
        v4.add_box(bm_fuse, Vector((sx * 2.75, -9.55, 2.25)), Vector((1.55, 0.55, 2.65)), GUN)
    v4.add_box(bm_fuse, Vector((0.0, -9.55, 3.65)), Vector((6.8, 0.55, 0.45)), GUN)
    v4.add_box(bm_fuse, Vector((0.0, -9.55, 0.92)), Vector((6.8, 0.55, 0.28)), GRAPH)

    # 4-Tier Bridge Dome
    v4.add_cyl(bm_fuse, _shift(Vector((0.0, 1.8, 2.52))), 3.15, 2.55, 0.36, 48, SEC)
    v4.add_cyl(bm_fuse, _shift(Vector((0.0, 1.8, 2.82))), 2.35, 1.85, 0.28, 48, PRI)
    v4.add_cyl(bm_fuse, _shift(Vector((0.0, 1.8, 3.04))), 1.45, 1.05, 0.22, 40, GUN)
    v4.add_cyl(bm_fuse, _shift(Vector((0.0, 1.8, 3.16))), 0.72, 0.62, 0.14, 32, WIN)

    # Delta-Flyer Cockpit Brow Rails + Mullions
    for sx in (-1.0, 1.0):
        brow_rail = _shift_rings([
            [Vector((sx * 2.05, 7.3, 1.50)), Vector((sx * 2.45, 7.3, 1.50)), Vector((sx * 2.25, 7.3, 2.15)), Vector((sx * 1.90, 7.3, 2.15))],
            [Vector((sx * 1.72, 9.6, 1.18)), Vector((sx * 2.08, 9.6, 1.18)), Vector((sx * 1.90, 9.6, 1.72)), Vector((sx * 1.55, 9.6, 1.72))],
            [Vector((sx * 1.10, 11.6, 0.78)), Vector((sx * 1.42, 11.6, 0.78)), Vector((sx * 1.28, 11.6, 1.14)), Vector((sx * 0.98, 11.6, 1.14))],
        ])
        if sx < 0:
            brow_rail = [list(reversed(r)) for r in brow_rail]
        v4.add_loft(bm_fuse, brow_rail, GUN, True)
    for mx in (-0.82, 0.82):
        v4.add_box(bm_fuse, _shift(Vector((mx, 9.5, 1.62))), Vector((0.12, 3.9, 0.14)), GRAPH, (-0.27, 0.0, 0.0))

    # Dual Curved Crimson Chine Pinstripes + Exterior Cheek Windows
    for sx in (-1.0, 1.0):
        stripe_pts = [(12.2, 2.15, 0.36), (8.5, 3.60, 0.42), (3.0, 5.10, 0.48), (-3.0, 5.26, 0.48), (-7.5, 4.45, 0.42)]
        s_rings = []
        for (sy, srx, sz) in stripe_pts:
            s_rings.append(_shift_rings([[
                Vector((sx * (srx - 0.12), sy, sz - 0.09)), Vector((sx * (srx + 0.06), sy, sz - 0.07)),
                Vector((sx * (srx + 0.06), sy, sz + 0.07)), Vector((sx * (srx - 0.12), sy, sz + 0.09)),
            ]])[0])
        if sx < 0:
            s_rings = [list(reversed(r)) for r in s_rings]
        v4.add_loft(bm_fuse, s_rings, ACC, True)
        for i in range(6):
            t = i / 5.0
            wy = -1.5 + t * 7.2
            wrx = 5.18 - t * 1.12
            v4.add_box(bm_fuse, _shift(Vector((sx * (wrx - 0.05), wy, 0.92))), Vector((0.28, 0.68, 0.24)), GRAPH, (0.0, sx * 0.25, -sx * 0.15))
            v4.add_box(bm_fuse, _shift(Vector((sx * (wrx + 0.04), wy, 0.92))), Vector((0.18, 0.44, 0.14)), WIN, (0.0, sx * 0.25, -sx * 0.15))

    ob_fuse = v4.finish_obj("StarterShip_Fuselage", bm_fuse, mats, None, smooth_deg=48.0)
    ob_fuse[C.ROLE] = "ext"
    EXT_OBJS.append(ob_fuse)

    # Transparent Bridge Canopy Glass
    bm_gl = bmesh.new()
    gl_pts = [
        _shift_rings([[Vector((-1.95, 7.45, 1.56)), Vector((-1.15, 7.45, 2.22)), Vector((1.15, 7.45, 2.22)), Vector((1.95, 7.45, 1.56))]])[0],
        _shift_rings([[Vector((-1.62, 9.60, 1.24)), Vector((-0.95, 9.60, 1.76)), Vector((0.95, 9.60, 1.76)), Vector((1.62, 9.60, 1.24))]])[0],
        _shift_rings([[Vector((-1.02, 11.45, 0.84)), Vector((-0.58, 11.45, 1.16)), Vector((0.58, 11.45, 1.16)), Vector((1.02, 11.45, 0.84))]])[0],
    ]
    vrings = [[bm_gl.verts.new(p) for p in r] for r in gl_pts]
    for r in range(len(vrings) - 1):
        for i in range(3):
            bm_gl.faces.new((vrings[r][i], vrings[r][i + 1], vrings[r + 1][i + 1], vrings[r + 1][i]))
    bmesh.ops.recalc_face_normals(bm_gl, faces=bm_gl.faces)
    GLASS_PARTS.append(C.to_object(bm_gl, "Bridge_CanopyGlass", "glass", role="glass"))

    # Stepped Elite Python Delta Wings
    bm_wings = bmesh.new()
    for sx in (-1.0, 1.0):
        inner_wing = _shift_rings([
            [Vector((sx * 3.4, -7.8,  0.85)), Vector((sx * 3.4,  8.6,  0.65)), Vector((sx * 3.4,  9.2,  0.15)), Vector((sx * 3.4,  8.4, -0.55)), Vector((sx * 3.4, -7.8, -0.85))],
            [Vector((sx * 7.6, -7.2,  0.55)), Vector((sx * 7.6,  3.8,  0.42)), Vector((sx * 7.6,  4.4,  0.05)), Vector((sx * 7.6,  3.6, -0.45)), Vector((sx * 7.6, -7.2, -0.55))],
        ])
        if sx < 0:
            inner_wing = [list(reversed(r)) for r in inner_wing]
        v4.add_loft(bm_wings, inner_wing, PRI, True)

        outer_wing = _shift_rings([
            [Vector((sx * 7.3, -6.4,  0.45)), Vector((sx * 7.3,  2.2,  0.34)), Vector((sx * 7.3,  2.8,  0.02)), Vector((sx * 7.3,  2.0, -0.38)), Vector((sx * 7.3, -6.4, -0.46))],
            [Vector((sx * 10.6, -5.8,  0.22)), Vector((sx * 10.6, -1.6,  0.18)), Vector((sx * 10.6, -1.1,  0.00)), Vector((sx * 10.6, -1.8, -0.22)), Vector((sx * 10.6, -5.8, -0.26))],
        ])
        if sx < 0:
            outer_wing = [list(reversed(r)) for r in outer_wing]
        v4.add_loft(bm_wings, outer_wing, PRI, True)

        tip_cap = _shift_rings([
            [Vector((sx * 10.1, -6.3,  0.30)), Vector((sx * 10.1, -1.8,  0.25)), Vector((sx * 10.1, -1.8, -0.29)), Vector((sx * 10.1, -6.3, -0.34))],
            [Vector((sx * 11.4, -5.2,  0.14)), Vector((sx * 11.4, -2.6,  0.12)), Vector((sx * 11.4, -2.6, -0.14)), Vector((sx * 11.4, -5.2, -0.16))],
        ])
        if sx < 0:
            tip_cap = [list(reversed(r)) for r in tip_cap]
        v4.add_loft(bm_wings, tip_cap, GRAPH, True)

        v4.add_box(bm_wings, _shift(Vector((sx * 5.8, 1.4, 0.62))), Vector((1.75, 2.55, 0.22)), GRAPH, (0.0, sx * 0.06, 0.0))
        v4.add_box(bm_wings, _shift(Vector((sx * 5.8, 1.4, 0.72))), Vector((1.35, 2.10, 0.08)), GUN, (0.0, sx * 0.06, 0.0))
        v4.add_cyl(bm_wings, _shift(Vector((sx * 8.15, 2.35, 0.34))), 0.58, 0.54, 0.18, 24, GRAPH)
        v4.add_cyl(bm_wings, _shift(Vector((sx * 8.15, 2.35, 0.42))), 0.38, 0.34, 0.10, 20, CYAN)
        v4.add_box(bm_wings, _shift(Vector((sx * 7.65, 3.85, 0.06))), Vector((0.68, 0.32, 0.22)), NAV, (0.0, 0.0, -sx * 0.35))
        v4.add_box(bm_wings, _shift(Vector((sx * 6.5, 5.2, 0.12))), Vector((0.85, 2.4, 0.36)), BUSS, (0.0, 0.0, sx * 0.56))
        v4.add_box(bm_wings, _shift(Vector((sx * 8.8, -3.8, 0.28))), Vector((1.65, 1.45, 0.14)), CYAN, (0.0, sx * 0.06, 0.0))
        for vi in range(3):
            v4.add_box(bm_wings, _shift(Vector((sx * (8.4 + vi * 0.35), -0.6, 0.32))), Vector((0.14, 0.95, 0.14)), GRAPH)

    ob_wings = v4.finish_obj("StarterShip_DeltaWings", bm_wings, mats, None, smooth_deg=26.0)
    ob_wings[C.ROLE] = "ext"
    EXT_OBJS.append(ob_wings)

    # Chassis, Radiator Hump, Flanking Thrusters & Landing Gear
    bm_chas = bmesh.new()
    v4.add_box(bm_chas, _shift(Vector((0.0, 16.02, 0.02))), Vector((0.52, 0.12, 0.14)), NAV)
    hump_rings = _shift_rings([
        [Vector((-2.15, -7.2, 1.55)), Vector((-1.65, -7.2, 2.55)), Vector((1.65, -7.2, 2.55)), Vector((2.15, -7.2, 1.55))],
        [Vector((-2.35, -3.8, 1.95)), Vector((-1.80, -3.8, 2.95)), Vector((1.80, -3.8, 2.95)), Vector((2.35, -3.8, 1.95))],
        [Vector((-1.95, -1.6, 2.05)), Vector((-1.45, -1.6, 2.82)), Vector((1.45, -1.6, 2.82)), Vector((1.95, -1.6, 2.05))],
    ])
    v4.add_loft(bm_chas, hump_rings, GRAPH, True)
    for li in range(7):
        t = li / 6.0
        ly = -6.6 + li * 0.72
        lz = 2.58 + 0.32 * math.sin(t * math.pi * 0.85)
        v4.add_box(bm_chas, _shift(Vector((0.0, ly, lz))), Vector((3.15, 0.16, 0.28)), GUN)
    for sx in (-4.15, 4.15):
        v4.add_box(bm_chas, _shift(Vector((sx, -8.8, 0.15))), Vector((2.1, 1.8, 1.18)), GRAPH)
        v4.add_box(bm_chas, _shift(Vector((sx, -9.75, 0.15))), Vector((1.62, 0.25, 0.68)), CYAN)
    for gx, gy in ((0.0, 9.6), (-4.8, -5.8), (4.8, -5.8)):
        v4.add_cyl(bm_chas, Vector((gx, gy, 0.11)), 0.88, 0.78, 0.22, 12, GRAPH)
        v4.add_cyl(bm_chas, Vector((gx, gy, 0.75)), 0.24, 0.30, 1.25, 10, GUN)

    ob_chas = v4.finish_obj("StarterShip_Chassis", bm_chas, mats, None, smooth_deg=30.0)
    ob_chas[C.ROLE] = "ext"
    EXT_OBJS.append(ob_chas)


# ------------------------------------------------------------------------------------------------ 2. 14-Vertex Lofted Airline Cabin

def airline_cabin_profile_14(rx: float, z_floor: float, h: float) -> list[tuple[float, float]]:
    """14-vertex symmetric curved airline-cabin cross-section (x, z), counter-clockwise from port floor."""
    # Exact 14-vertex arch: flat cabin deck -> flared lower wall -> curved shoulder -> vaulted ceiling -> spine
    pts = [
        (-rx * 0.86, z_floor),                # 0: port floor edge
        ( rx * 0.86, z_floor),                # 1: stbd floor edge
        ( rx * 0.98, z_floor + h * 0.22),     # 2: stbd lower knee
        ( rx * 1.00, z_floor + h * 0.44),     # 3: stbd beltline
        ( rx * 0.92, z_floor + h * 0.66),     # 4: stbd upper shoulder
        ( rx * 0.74, z_floor + h * 0.84),     # 5: stbd cove shoulder
        ( rx * 0.46, z_floor + h * 0.95),     # 6: stbd ceiling arch
        ( rx * 0.18, z_floor + h * 1.00),     # 7: stbd spine edge
        (-rx * 0.18, z_floor + h * 1.00),     # 8: port spine edge
        (-rx * 0.46, z_floor + h * 0.95),     # 9: port ceiling arch
        (-rx * 0.74, z_floor + h * 0.84),     # 10: port cove shoulder
        (-rx * 0.92, z_floor + h * 0.66),     # 11: port upper shoulder
        (-rx * 1.00, z_floor + h * 0.44),     # 12: port beltline
        (-rx * 0.98, z_floor + h * 0.22),     # 13: port lower knee
    ]
    return pts


def _finish_furniture(ob: bpy.types.Object, bevel_width: float = 0.025, snap_floor: bool = True):
    """Apply 1-segment angle-limited Bevel (0.025m), smooth shading with sharp trim seams, and snap flush to FLOOR_Z."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    sharp = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(32)]
    if sharp and bevel_width > 0.0:
        bmesh.ops.bevel(bm, geom=sharp, offset=bevel_width, segments=1, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = (len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= math.radians(36))
    bm.to_mesh(ob.data)
    bm.free()
    if snap_floor:
        bpy.context.view_layer.update()
        min_z = min((ob.matrix_world @ Vector(c)).z for c in ob.bound_box)
        ob.location.z += (FLOOR_Z - min_z)
        bpy.context.view_layer.update()
        # Bake location into mesh data so join_role preserves exact snapped Z
        me = ob.data
        me.transform(ob.matrix_world)
        ob.matrix_world = Matrix.Identity(4)
    return ob


def _add_loft_inward(name, y_stations, mat_key, role="lit", cap_start=False, cap_end=False):
    """Loft a 14-vertex cabin shell facing INWARD (for interior walls & vaulted ceiling)."""
    bm = bmesh.new()
    vrings = []
    for y, rx, zf, h in y_stations:
        prof = airline_cabin_profile_14(rx, zf, h)
        vrings.append([bm.verts.new((x, y, z)) for x, z in prof])
    n = len(vrings[0])
    for r in range(len(vrings) - 1):
        a, b = vrings[r], vrings[r + 1]
        for i in range(n):
            j = (i + 1) % n
            # Winding faces INWARD toward cabin center!
            bm.faces.new((a[i], b[i], b[j], a[j]))
    if cap_start:
        bm.faces.new(vrings[0])
    if cap_end:
        bm.faces.new(vrings[-1][::-1])
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = (len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= math.radians(42))
    ob = C.to_object(bm, name, mat_key, role=role)
    (LIT_PARTS if role == "lit" else GLOW_PARTS).append(ob)
    return ob


def _add_curved_rib(name, y_center, rx, z_floor, h, depth=0.18, width_y=0.22, mat_key="cabin_rib"):
    """Continuous curved structural overhead rib hugging the 14-vertex airline-cabin profile (skipping floor segment)."""
    outer = airline_cabin_profile_14(rx + 0.02, z_floor, h + 0.02)
    inner = airline_cabin_profile_14(rx - depth, z_floor, h - depth)
    # Use indices 1..13..0 (wall-to-wall arch over ceiling, skipping floor segment 0->1)
    arch_idx = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 0]
    y0, y1 = y_center - width_y * 0.5, y_center + width_y * 0.5
    bm = bmesh.new()
    o0 = [bm.verts.new((outer[i][0], y0, outer[i][1])) for i in arch_idx]
    o1 = [bm.verts.new((outer[i][0], y1, outer[i][1])) for i in arch_idx]
    n0 = [bm.verts.new((inner[i][0], y0, inner[i][1])) for i in arch_idx]
    n1 = [bm.verts.new((inner[i][0], y1, inner[i][1])) for i in arch_idx]
    for k in range(len(arch_idx) - 1):
        # Front face (y0), back face (y1), inner soffit face
        bm.faces.new((o0[k], o0[k + 1], n0[k + 1], n0[k]))
        bm.faces.new((o1[k + 1], o1[k], n1[k], n1[k + 1]))
        bm.faces.new((n0[k], n0[k + 1], n1[k + 1], n1[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = (len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= math.radians(36))
    ob = C.to_object(bm, name, mat_key, role="lit")
    LIT_PARTS.append(ob)
    return ob


def _add_octagonal_bulkhead(name, y_pos, rx, z_floor, h, door_w=2.0, door_h=2.12, chamfer=0.46, thick=0.28, wall_mat="bulkhead_steel", trim_mat="wood_warm"):
    """Full-profile curved cabin bulkhead with a true 45-degree chamfered octagonal doorway cutout + proud steel frame!"""
    # Outer boundary = 14-vertex cabin profile
    outer = airline_cabin_profile_14(rx + 0.04, z_floor, h + 0.04)
    # Inner 8-vertex 45-degree octagonal doorway (ordered CCW to match outer)
    hw = door_w * 0.5
    c = chamfer
    oct_pts = [
        (-hw + c, z_floor),                # bottom-left chamfer start
        ( hw - c, z_floor),                # bottom-right chamfer start
        ( hw,     z_floor + c),            # lower-right
        ( hw,     z_floor + door_h - c),   # upper-right
        ( hw - c, z_floor + door_h),       # top-right
        (-hw + c, z_floor + door_h),       # top-left
        (-hw,     z_floor + door_h - c),   # upper-left
        (-hw,     z_floor + c),            # lower-left
    ]
    # Map each outer vertex to its nearest inner octagon vertex to build clean quads/tris around the hole
    y0, y1 = y_pos - thick * 0.5, y_pos + thick * 0.5
    bm = bmesh.new()
    # Bridge outer ring (14 pts) -> resampled 14-pt octagon ring so every face is a clean non-overlapping quad!
    # Map indices 0..13 cleanly onto the 8 octagon vertices:
    oct_map = [0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7]
    o_f = [bm.verts.new((x, y0, z)) for x, z in outer]
    o_b = [bm.verts.new((x, y1, z)) for x, z in outer]
    i_f = [bm.verts.new((oct_pts[k][0], y0, oct_pts[k][1])) for k in range(8)]
    i_b = [bm.verts.new((oct_pts[k][0], y1, oct_pts[k][1])) for k in range(8)]
    n = 14
    for idx in range(n):
        nxt = (idx + 1) % n
        k0, k1 = oct_map[idx], oct_map[nxt]
        if k0 == k1:
            bm.faces.new((o_f[idx], o_f[nxt], i_f[k0]))
            bm.faces.new((o_b[nxt], o_b[idx], i_b[k0]))
        else:
            bm.faces.new((o_f[idx], o_f[nxt], i_f[k1], i_f[k0]))
            bm.faces.new((o_b[nxt], o_b[idx], i_b[k0], i_b[k1]))
    # Inner octagonal doorway jamb reveal (connects front i_f to back i_b)
    for k in range(8):
        kn = (k + 1) % 8
        bm.faces.new((i_f[k], i_f[kn], i_b[kn], i_b[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = C.to_object(bm, name, wall_mat, role="lit")
    LIT_PARTS.append(ob)

    # Proud beveled 45-degree octagonal steel frame collar around the doorway!
    bm_fr = bmesh.new()
    frame_w = 0.14
    fr_out = []
    for k in range(8):
        px, pz = oct_pts[k]
        cx_d, cz_d = 0.0, z_floor + door_h * 0.5
        dx, dz = px - cx_d, pz - cz_d
        L = math.hypot(dx, dz) + 1e-6
        fr_out.append((px + dx / L * frame_w, max(z_floor, pz + dz / L * frame_w)))
    fy0, fy1 = y_pos - (thick * 0.5 + 0.06), y_pos + (thick * 0.5 + 0.06)
    fi0 = [bm_fr.verts.new((x, fy0, z)) for x, z in oct_pts]
    fi1 = [bm_fr.verts.new((x, fy1, z)) for x, z in oct_pts]
    fo0 = [bm_fr.verts.new((x, fy0, z)) for x, z in fr_out]
    fo1 = [bm_fr.verts.new((x, fy1, z)) for x, z in fr_out]
    for k in range(8):
        kn = (k + 1) % 8
        bm_fr.faces.new((fo0[k], fo0[kn], fi0[kn], fi0[k]))
        bm_fr.faces.new((fi1[k], fi1[kn], fo1[kn], fo1[k]))
        bm_fr.faces.new((fo0[k], fo1[k], fo1[kn], fo0[kn]))
        bm_fr.faces.new((fi0[kn], fi1[kn], fi1[k], fi0[k]))
    bmesh.ops.recalc_face_normals(bm_fr, faces=bm_fr.faces)
    ob_fr = C.to_object(bm_fr, name + "_OctFrame", "slate_rib", role="lit")
    _finish_furniture(ob_fr, bevel_width=0.025, snap_floor=False)
    LIT_PARTS.append(ob_fr)
    return ob


def _add_box(name, cx, cy, z0, sx, sy, sz, mat_key, yaw=0.0, role="lit", subdiv_z=1, furniture=False, snap_floor=False):
    c, s = math.cos(yaw), math.sin(yaw)
    hx, hy = sx * 0.5, sy * 0.5
    pts = [(-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy)]
    wpts = [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]
    bm = bmesh.new()
    layers = [[bm.verts.new((x, y, z0 + sz * k / float(subdiv_z))) for x, y in wpts] for k in range(subdiv_z + 1)]
    bm.faces.new(layers[0][::-1])
    bm.faces.new(layers[-1])
    for k in range(subdiv_z):
        a, b = layers[k], layers[k + 1]
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = C.to_object(bm, name, mat_key, role=role)
    if furniture:
        _finish_furniture(ob, bevel_width=0.025, snap_floor=snap_floor)
        FURNITURE_PARTS.append(ob)
    (LIT_PARTS if role == "lit" else GLOW_PARTS).append(ob)
    return ob


def _add_loft_solid(name, rings, mat_key, role="lit", furniture=False, snap_floor=False):
    bm = bmesh.new()
    vrings = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(vrings[0])
    for r in range(len(vrings) - 1):
        a, b = vrings[r], vrings[r + 1]
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(vrings[0][::-1])
    bm.faces.new(vrings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = C.to_object(bm, name, mat_key, role=role)
    if furniture:
        _finish_furniture(ob, bevel_width=0.025, snap_floor=snap_floor)
        FURNITURE_PARTS.append(ob)
    (LIT_PARTS if role == "lit" else GLOW_PARTS).append(ob)
    return ob


def _add_prism(name, poly2d, z0, z1, mat_key, role="lit", furniture=False, snap_floor=False):
    bm = bmesh.new()
    bot = [bm.verts.new((x, y, z0)) for x, y in poly2d]
    top = [bm.verts.new((x, y, z1)) for x, y in poly2d]
    n = len(poly2d)
    bm.faces.new(bot[::-1])
    bm.faces.new(top)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = C.to_object(bm, name, mat_key, role=role)
    if furniture:
        _finish_furniture(ob, bevel_width=0.025, snap_floor=snap_floor)
        FURNITURE_PARTS.append(ob)
    (LIT_PARTS if role == "lit" else GLOW_PARTS).append(ob)
    return ob


def _add_subdiv_floor(name, x0, x1, y0, y1, z_top, mat_key, nx=10, ny=16):
    bm = bmesh.new()
    grid = [[bm.verts.new((x0 + (x1 - x0) * i / float(nx), y0 + (y1 - y0) * j / float(ny), z_top)) for i in range(nx + 1)] for j in range(ny + 1)]
    for j in range(ny):
        for i in range(nx):
            bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
    ob = C.to_object(bm, name, mat_key, role="lit")
    LIT_PARTS.append(ob)
    return ob


def _add_screen_quad(name, cx, cy, z0, w, h, yaw, mat_key, tilt_x=0.0):
    c, s = math.cos(yaw), math.sin(yaw)
    ct, st = math.cos(tilt_x), math.sin(tilt_x)
    hw = w * 0.5
    local = [(-hw, 0.0, 0.0), (hw, 0.0, 0.0), (hw, -h * st, h * ct), (-hw, -h * st, h * ct)]
    wpts = [(cx + lx * c - ly * s, cy + lx * s + ly * c, z0 + lz) for lx, ly, lz in local]
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in wpts]
    f = bm.faces.new(vs)
    uv = bm.loops.layers.uv.new("UVMap")
    for lp, u in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        lp[uv].uv = u
    ob = C.to_object(bm, name, mat_key, role="glow")
    ob["v4uvfixed"] = True
    GLOW_PARTS.append(ob)
    return ob


def _add_col_box(name, cx, cy, z0, sx, sy, sz, yaw=0.0):
    c, s = math.cos(yaw), math.sin(yaw)
    hx, hy = sx * 0.5, sy * 0.5
    pts = [(-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy)]
    wpts = [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]
    bm = bmesh.new()
    bot = [bm.verts.new((x, y, z0)) for x, y in wpts]
    top = [bm.verts.new((x, y, z0 + sz)) for x, y in wpts]
    bm.faces.new(bot[::-1])
    bm.faces.new(top)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    C.to_object(bm, name + "-colonly", "plaster", role="col")


def _circle_pts(cx, cy, r, n=16):
    return [(cx + r * math.cos(2 * math.pi * i / n), cy + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def _rrect_pts(cx, cy, sx, sy, r, segs=4):
    hx, hy = sx * 0.5 - r, sy * 0.5 - r
    pts = []
    for k, (sx_c, sy_c) in enumerate(((hx, -hy), (hx, hy), (-hx, hy), (-hx, -hy))):
        a0 = -math.pi * 0.5 + k * math.pi * 0.5
        for i in range(segs + 1):
            a = a0 + (math.pi * 0.5) * i / segs
            pts.append((cx + sx_c + r * math.cos(a), cy + sy_c + r * math.sin(a)))
    return pts


def _build_sculpted_pilot_chair(cx, cy):
    """Sculpted Pilot Chair with tapered backrest, flared winged headrest, angled armrests & pedestal (snapped to FLOOR_Z!)."""
    # Heavy metallic pedestal + base plate
    _add_box("Pilot_BasePlate", cx, cy, FLOOR_Z, 0.58, 0.58, 0.08, "slate_rib", furniture=True, snap_floor=True)
    _add_box("Pilot_Pedestal", cx, cy, FLOOR_Z + 0.08, 0.24, 0.24, 0.34, "slate_cargo", furniture=True)
    # Contoured seat cushion
    seat_rings = [
        [(cx - 0.34, cy - 0.28, FLOOR_Z + 0.40), (cx + 0.34, cy - 0.28, FLOOR_Z + 0.40),
         (cx + 0.36, cy + 0.28, FLOOR_Z + 0.40), (cx - 0.36, cy + 0.28, FLOOR_Z + 0.40)],
        [(cx - 0.36, cy - 0.30, FLOOR_Z + 0.52), (cx + 0.36, cy - 0.30, FLOOR_Z + 0.52),
         (cx + 0.38, cy + 0.30, FLOOR_Z + 0.52), (cx - 0.38, cy + 0.30, FLOOR_Z + 0.52)],
    ]
    _add_loft_solid("Pilot_Seat", seat_rings, "chair_tan", furniture=True)
    # Tapered sculpted backrest -> narrow neck -> flared winged headrest (exact reference silhouette!)
    back_rings = [
        # Lower lumbar (wide)
        [(cx - 0.33, cy - 0.32, FLOOR_Z + 0.50), (cx + 0.33, cy - 0.32, FLOOR_Z + 0.50),
         (cx + 0.33, cy - 0.18, FLOOR_Z + 0.50), (cx - 0.33, cy - 0.18, FLOOR_Z + 0.50)],
        # Mid torso (slight taper)
        [(cx - 0.28, cy - 0.36, FLOOR_Z + 0.88), (cx + 0.28, cy - 0.36, FLOOR_Z + 0.88),
         (cx + 0.28, cy - 0.22, FLOOR_Z + 0.88), (cx - 0.28, cy - 0.22, FLOOR_Z + 0.88)],
        # Narrow neck
        [(cx - 0.14, cy - 0.38, FLOOR_Z + 1.12), (cx + 0.14, cy - 0.38, FLOOR_Z + 1.12),
         (cx + 0.14, cy - 0.26, FLOOR_Z + 1.12), (cx - 0.14, cy - 0.26, FLOOR_Z + 1.12)],
        # Flared winged headrest!
        [(cx - 0.29, cy - 0.36, FLOOR_Z + 1.32), (cx + 0.29, cy - 0.36, FLOOR_Z + 1.32),
         (cx + 0.26, cy - 0.22, FLOOR_Z + 1.32), (cx - 0.26, cy - 0.22, FLOOR_Z + 1.32)],
        # Top cap
        [(cx - 0.22, cy - 0.34, FLOOR_Z + 1.44), (cx + 0.22, cy - 0.34, FLOOR_Z + 1.44),
         (cx + 0.20, cy - 0.24, FLOOR_Z + 1.44), (cx - 0.20, cy - 0.24, FLOOR_Z + 1.44)],
    ]
    _add_loft_solid("Pilot_WingedBack", back_rings, "chair_tan", furniture=True)
    # Angled side armrests
    for side, sx in (("L", -0.42), ("R", 0.42)):
        _add_box(f"Pilot_Arm_{side}", cx + sx, cy - 0.04, FLOOR_Z + 0.62, 0.10, 0.46, 0.08, "slate_rib", furniture=True)
        _add_box(f"Pilot_ArmPost_{side}", cx + sx, cy - 0.18, FLOOR_Z + 0.44, 0.06, 0.08, 0.20, "slate_rib", furniture=True)


def build_interior_airline_cabin():
    """Continuous 14-vertex curved airline-cabin 3-room interior matching the user's exact reference & spec."""
    H = CEIL_Z - FLOOR_Z  # 2.45m vaulted height

    # ---- 1. CONTINUOUS LOFTED 14-VERTEX CABIN SHELLS (3 Rooms) ----
    # Living Space / Lounge (y = -3.0 .. +4.8, warm airline-cabin liner)
    _add_loft_inward("Shell_Living", [
        (-3.0, 3.05, FLOOR_Z, H),
        (-1.2, 3.08, FLOOR_Z, H),
        ( 0.9, 3.10, FLOOR_Z, H),
        ( 3.0, 3.08, FLOOR_Z, H),
        ( 4.8, 3.02, FLOOR_Z, H),
    ], "cabin_liner")
    # Bridge (y = +4.8 .. +10.2, tapering smoothly into the Delta-Flyer nose!)
    _add_loft_inward("Shell_Bridge", [
        ( 4.8, 2.95, FLOOR_Z, H),
        ( 6.8, 2.52, FLOOR_Z, H - 0.08),
        ( 8.6, 2.02, FLOOR_Z, H - 0.24),
        (10.0, 1.55, FLOOR_Z, H - 0.55),
    ], "cabin_liner")
    # Cargo Bay (y = -9.6 .. -3.0, dark slate-steel curved shell — NO pure black!)
    _add_loft_inward("Shell_Cargo", [
        (-9.6, 2.86, FLOOR_Z, H - 0.08),
        (-7.6, 2.94, FLOOR_Z, H - 0.04),
        (-5.4, 2.98, FLOOR_Z, H),
        (-3.0, 2.98, FLOOR_Z, H),
    ], "slate_cargo")

    # ---- 2. SUBDIVIDED DECK FLOORS + OCHRE RUNNER & CIRCULAR RUG ----
    _add_subdiv_floor("Floor_Living", -2.70, 2.70, -3.0, 4.8, FLOOR_Z + 0.004, "carpet", nx=10, ny=14)
    _add_subdiv_floor("Floor_Bridge", -2.25, 2.25, 4.8, 9.8, FLOOR_Z + 0.004, "carpet", nx=8, ny=8)
    _add_subdiv_floor("Floor_Cargo",  -2.55, 2.55, -9.6, -3.0, FLOOR_Z + 0.004, "cargo_deck", nx=8, ny=10)
    # Warm ochre lounge runner + circular center rug (exact reference image detail!)
    _add_prism("Living_OchreRunner", _rrect_pts(0.0, 0.9, 2.55, 6.8, 0.55), FLOOR_Z + 0.005, FLOOR_Z + 0.015, "rug_ochre")
    _add_prism("Living_CenterRug", _circle_pts(0.0, 0.5, 1.15, 24), FLOOR_Z + 0.012, FLOOR_Z + 0.022, "rug_ochre")
    _add_prism("Bridge_OchreRug", _rrect_pts(0.0, 7.2, 2.10, 3.2, 0.45), FLOOR_Z + 0.005, FLOOR_Z + 0.015, "rug_ochre")

    # ---- 3. CURVED STRUCTURAL OVERHEAD RIBS EVERY 1.8m + CENTRAL CEILING SPINE + FLUSH COVE LIGHTING ----
    # Central ceiling spine beam running continuously from Cargo -> Lounge -> Bridge!
    _add_box("Cabin_CeilingSpine_L", 0.0, 0.9, CEIL_Z - 0.14, 0.82, 7.8, 0.16, "cabin_rib")
    _add_box("Cabin_CeilingSpine_B", 0.0, 6.6, CEIL_Z - 0.14, 0.72, 3.6, 0.16, "cabin_rib")
    _add_box("Cabin_CeilingSpine_C", 0.0, -6.3, CEIL_Z - 0.16, 0.78, 6.6, 0.16, "slate_rib")

    # Curved overhead ribs every 1.8m!
    rib_ys = [-8.7, -6.9, -5.1, -3.3, -1.5, 0.3, 2.1, 3.9, 5.7, 7.5]
    for idx, ry in enumerate(rib_ys):
        is_cargo = ry < -3.0
        is_bridge = ry > 4.8
        rx = 2.94 if is_cargo else (2.42 if ry > 6.5 else (2.82 if is_bridge else 3.06))
        rh = H - (0.04 if is_cargo else (0.14 if ry > 6.5 else 0.0))
        mat = "slate_rib" if is_cargo else "cabin_rib"
        _add_curved_rib(f"Rib_{idx}", ry, rx, FLOOR_Z, rh, depth=0.16, width_y=0.22, mat_key=mat)

    # Flush warm shoulder cove lighting tucked neatly between every pair of Lounge & Bridge ribs!
    for y0, y1 in ((-2.8, -1.65), (-1.35, 0.15), (0.45, 1.95), (2.25, 3.75), (4.05, 4.65), (5.0, 5.55), (5.85, 7.35)):
        ym = 0.5 * (y0 + y1)
        yl = (y1 - y0) - 0.08
        rx = 2.65 if ym > 5.0 else 3.05
        for side, sx in (("P", -1.0), ("S", 1.0)):
            _add_box(f"CoveFlush_{side}_{ym:.1f}", sx * (rx * 0.44), ym, CEIL_Z - 0.16, 0.28, yl, 0.05, "glow_cove_flush", role="glow")

    # Curved pale-blue viewport panes along the port (left) Lounge hull curve above the banquette (between ribs!)
    prof_vp = airline_cabin_profile_14(3.02, FLOOR_Z, H)
    # Use port beltline (idx 12) -> port upper shoulder (idx 11) -> port cove shoulder (idx 10) for authentic curved panes!
    for y0, y1 in ((-2.75, -1.72), (-1.28, 0.08), (0.52, 1.88), (2.32, 3.68)):
        for seg_tag, (i0, i1) in (("Low", (12, 11)), ("Up", (11, 10))):
            x0, z0 = prof_vp[i0]
            x1, z1 = prof_vp[i1]
            # Slightly inset (+0.04m toward cabin center) so viewport panes sit cleanly inside the curved bays
            p0 = (x0 + 0.04, y0, z0 + 0.06)
            p1 = (x0 + 0.04, y1, z0 + 0.06)
            p2 = (x1 + 0.04, y1, z1 - 0.06)
            p3 = (x1 + 0.04, y0, z1 - 0.06)
            bm_vp = bmesh.new()
            vs = [bm_vp.verts.new(p) for p in (p0, p1, p2, p3)]
            bm_vp.faces.new(vs)
            ob_vp = C.to_object(bm_vp, f"Lounge_PortViewport_{seg_tag}_{y0:.1f}", "glow_viewport_pane", role="glow")
            ob_vp["v4uvfixed"] = True
            GLOW_PARTS.append(ob_vp)

    # ---- 4. 45-DEGREE OCTAGONAL BULKHEAD DOORWAYS (Bridge <-> Lounge & Lounge <-> Cargo) ----
    _add_octagonal_bulkhead("Bulkhead_Bridge",  4.8, 3.00, FLOOR_Z, H, door_w=2.05, door_h=2.12, chamfer=0.46, thick=0.28, wall_mat="wood_warm")
    _add_octagonal_bulkhead("Bulkhead_Cargo",  -3.0, 3.00, FLOOR_Z, H, door_w=2.20, door_h=2.16, chamfer=0.48, thick=0.30, wall_mat="bulkhead_steel")
    # Sliding pocket doors (hidden in interior sightline renders so you see straight through!)
    C.door_leaves("Bridge", 0.0,  4.8, FLOOR_Z, 1.98, 2.08, rot=0.0, thick=0.10)
    C.door_leaves("Cargo",  0.0, -3.0, FLOOR_Z, 2.12, 2.12, rot=0.0, thick=0.12)
    _add_col_box("Col_Bulk1_L", -2.05,  4.8, FLOOR_Z, 2.10, 0.36, 2.5)
    _add_col_box("Col_Bulk1_R",  2.05,  4.8, FLOOR_Z, 2.10, 0.36, 2.5)
    _add_col_box("Col_Bulk2_L", -2.12, -3.0, FLOOR_Z, 2.04, 0.38, 2.5)
    _add_col_box("Col_Bulk2_R",  2.12, -3.0, FLOOR_Z, 2.04, 0.38, 2.5)

    # ---- 5. ROOM 1: THE BRIDGE (Sculpted Winged Pilot Chair + Wraparound Console + Overhead Panel) ----
    # Full-width sealed forward cockpit bulkhead & glare-shield closing the nose below the canopy glass
    shroud_rings = [
        [(-1.82, 9.50, FLOOR_Z), (1.82, 9.50, FLOOR_Z), (1.72, 9.50, 2.48), (-1.72, 9.50, 2.48)],
        [(-1.35, 10.70, FLOOR_Z), (1.35, 10.70, FLOOR_Z), (1.15, 10.70, 2.84), (-1.15, 10.70, 2.84)],
    ]
    _add_loft_solid("Bridge_FwdShroud", shroud_rings, "slate_rib")
    # Sweeping wraparound Bridge console (beveled, flush-snapped!)
    cons_pts = []
    segs = 14
    for i in range(segs + 1):
        a = math.radians(24) + math.radians(132) * (i / float(segs))
        cons_pts.append((1.90 * math.cos(a), 7.45 + 1.90 * math.sin(a)))
    for i in range(segs, -1, -1):
        a = math.radians(24) + math.radians(132) * (i / float(segs))
        cons_pts.append((1.25 * math.cos(a), 7.45 + 1.25 * math.sin(a)))
    _add_prism("Bridge_ConsoleBase", cons_pts, FLOOR_Z, FLOOR_Z + 0.78, "slate_rib", furniture=True, snap_floor=True)
    _add_prism("Bridge_ConsoleTop",  cons_pts, FLOOR_Z + 0.78, FLOOR_Z + 0.88, "wood_trim", furniture=True)
    # Angled inset Shibuya/LCARS flight screens along the curved console
    _add_screen_quad("Bridge_ScrC",  0.00, 8.95, FLOOR_Z + 0.90, 0.98, 0.36, 0.0, "glow_screen", tilt_x=0.35)
    _add_screen_quad("Bridge_ScrL", -0.92, 8.68, FLOOR_Z + 0.90, 0.68, 0.32, math.radians(-28), "glow_screen2", tilt_x=0.35)
    _add_screen_quad("Bridge_ScrR",  0.92, 8.68, FLOOR_Z + 0.90, 0.68, 0.32, math.radians(28), "glow_screen2", tilt_x=0.35)
    # Overhead cockpit instrument panel (just like the reference image!)
    _add_box("Bridge_OverheadPanel", 0.0, 8.35, CEIL_Z - 0.38, 1.85, 0.42, 0.24, "slate_rib", furniture=True)
    _add_screen_quad("Bridge_OverheadScr", 0.0, 8.13, CEIL_Z - 0.34, 1.55, 0.16, 0.0, "glow_screen2")
    # Sculpted Pilot Chair with tapered winged headrest!
    _build_sculpted_pilot_chair(0.0, 7.45)

    # ---- 6. ROOM 2: LIVING SPACE / LOUNGE (Curved Banquette + Rounded Table + Hull-Conforming Curved Bunks) ----
    # Port Side (x < 0): Curved Molded Banquette + Rounded Dining/Mahjong Table + Tubular-Frame Chair!
    banq_pts = []
    bsegs = 12
    for i in range(bsegs + 1):
        a = math.radians(108) + math.radians(144) * (i / float(bsegs))
        banq_pts.append((-1.45 + 1.38 * math.cos(a), 1.35 + 1.55 * math.sin(a)))
    for i in range(bsegs, -1, -1):
        a = math.radians(108) + math.radians(144) * (i / float(bsegs))
        banq_pts.append((-1.45 + 0.78 * math.cos(a), 1.35 + 0.95 * math.sin(a)))
    _add_prism("Lounge_BanquetteBase", banq_pts, FLOOR_Z, FLOOR_Z + 0.42, "leather_terra", furniture=True, snap_floor=True)
    # Curved backrest hugging the outer edge of the banquette
    back_pts = []
    for i in range(bsegs + 1):
        a = math.radians(108) + math.radians(144) * (i / float(bsegs))
        back_pts.append((-1.45 + 1.42 * math.cos(a), 1.35 + 1.58 * math.sin(a)))
    for i in range(bsegs, -1, -1):
        a = math.radians(108) + math.radians(144) * (i / float(bsegs))
        back_pts.append((-1.45 + 1.18 * math.cos(a), 1.35 + 1.34 * math.sin(a)))
    _add_prism("Lounge_BanquetteBack", back_pts, FLOOR_Z + 0.40, FLOOR_Z + 0.94, "leather_terra", furniture=True)
    # Rounded Dining / Mahjong Table on central pedestal (snapped flush to FLOOR_Z!)
    _add_prism("Lounge_TableBase", _circle_pts(-1.45, 1.35, 0.34, 16), FLOOR_Z, FLOOR_Z + 0.06, "slate_rib", furniture=True, snap_floor=True)
    _add_prism("Lounge_TablePed",  _circle_pts(-1.45, 1.35, 0.11, 12), FLOOR_Z + 0.06, FLOOR_Z + 0.72, "slate_rib", furniture=True)
    _add_prism("Lounge_TableTop",  _rrect_pts(-1.45, 1.35, 1.25, 1.15, 0.22), FLOOR_Z + 0.72, FLOOR_Z + 0.80, "wood_trim", furniture=True)
    _add_prism("Lounge_TableFelt", _rrect_pts(-1.45, 1.35, 0.95, 0.88, 0.14), FLOOR_Z + 0.79, FLOOR_Z + 0.82, "bunk_teal", furniture=True)
    # Sculpted Tubular-Frame Lounge Chair facing the table (exact reference detail!)
    cx_ch, cy_ch = -1.45, -0.18
    _add_box("Chair_Seat", cx_ch, cy_ch, FLOOR_Z + 0.40, 0.64, 0.56, 0.11, "leather_terra", furniture=True)
    _add_box("Chair_Back", cx_ch, cy_ch - 0.24, FLOOR_Z + 0.48, 0.64, 0.11, 0.46, "leather_terra", furniture=True)
    for sx in (-0.30, 0.30):
        _add_box(f"Chair_LegF_{sx:+.2f}", cx_ch + sx, cy_ch + 0.22, FLOOR_Z, 0.04, 0.04, 0.42, "chrome_tube", furniture=True, snap_floor=True)
        _add_box(f"Chair_LegB_{sx:+.2f}", cx_ch + sx, cy_ch - 0.24, FLOOR_Z, 0.04, 0.04, 0.48, "chrome_tube", furniture=True, snap_floor=True)
        _add_box(f"Chair_Runner_{sx:+.2f}", cx_ch + sx, cy_ch - 0.01, FLOOR_Z, 0.04, 0.50, 0.04, "chrome_tube", furniture=True, snap_floor=True)

    # Starboard Side (x > 0): Hull-Conforming Curved Walnut 2-Tier Crew Bunks with Teal Mattresses & Cove Lights!
    for tag, by in (("Head", 2.95), ("Foot", -0.25)):
        # Curved walnut bunk side-frame tapering inward at the top to match the arched airline-cabin wall!
        b_side = [
            (1.62, FLOOR_Z), (2.78, FLOOR_Z), (2.94, FLOOR_Z + 0.55), (2.96, FLOOR_Z + 1.15),
            (2.74, FLOOR_Z + 1.65), (2.30, FLOOR_Z + 2.08), (1.75, FLOOR_Z + 2.08), (1.62, FLOOR_Z + 1.45),
        ]
        bm_bs = bmesh.new()
        f0 = [bm_bs.verts.new((x, by - 0.07, z)) for x, z in b_side]
        f1 = [bm_bs.verts.new((x, by + 0.07, z)) for x, z in b_side]
        bm_bs.faces.new(f0[::-1])
        bm_bs.faces.new(f1)
        for k in range(len(b_side)):
            kn = (k + 1) % len(b_side)
            bm_bs.faces.new((f0[k], f0[kn], f1[kn], f1[k]))
        bmesh.ops.recalc_face_normals(bm_bs, faces=bm_bs.faces)
        ob_bs = C.to_object(bm_bs, f"Bunk_CurvedSide_{tag}", "wood_trim", role="lit")
        _finish_furniture(ob_bs, bevel_width=0.025, snap_floor=True)
        LIT_PARTS.append(ob_bs)
    # Lower & upper bunk rails, teal mattresses, and recessed warm bunk strip lights!
    _add_box("Bunk_BaseDrawer", 2.22, 1.35, FLOOR_Z, 1.16, 3.12, 0.28, "wood_trim", furniture=True, snap_floor=True)
    for tag, bz in (("Lower", FLOOR_Z + 0.28), ("Upper", FLOOR_Z + 1.24)):
        _add_box(f"Bunk_Deck_{tag}", 2.24, 1.35, bz, 1.18, 3.16, 0.10, "wood_trim", furniture=True)
        _add_box(f"Bunk_Rail_{tag}", 1.66, 1.35, bz + 0.04, 0.08, 3.16, 0.14, "wood_trim", furniture=True)
        _add_box(f"Bunk_Mattress_{tag}", 2.28, 1.35, bz + 0.09, 1.04, 2.98, 0.18, "bunk_teal", furniture=True)
        _add_box(f"Bunk_Pillow_{tag}", 2.28, 2.55, bz + 0.25, 0.72, 0.38, 0.12, "cabin_liner", furniture=True)
        _add_box(f"Bunk_CoveLight_{tag}", 2.55, 1.35, bz + 0.84, 0.22, 2.60, 0.05, "glow_cove_flush", role="glow")

    # ---- 7. ROOM 3: DARK SLATE-STEEL CARGO BAY (Recessed Equipment Bays + 6 Cargo Pallets + Lowered Ramp) ----
    # Recessed equipment bays tucked neatly between every pair of cargo ribs along both walls!
    for side, sx in (("P", -1.0), ("S", 1.0)):
        for idx, ey in enumerate((-4.2, -6.0, -7.8)):
            # Recessed steel equipment cabinet frame sitting cleanly along the lower-mid cargo wall
            _add_box(f"Cargo_EquipFrame_{side}_{idx}", sx * 2.74, ey, FLOOR_Z + 0.52, 0.22, 1.15, 1.12, "slate_rib", furniture=True)
            _add_box(f"Cargo_EquipFace_{side}_{idx}",  sx * 2.66, ey, FLOOR_Z + 0.62, 0.10, 0.92, 0.88, "bulkhead_steel")
            _add_box(f"Cargo_EquipLED_{side}_{idx}",   sx * 2.60, ey + 0.24, FLOOR_Z + 1.28, 0.04, 0.18, 0.08, "glow_equip_led", role="glow")
            _add_box(f"Cargo_EquipGlow_{side}_{idx}",  sx * 2.60, ey - 0.18, FLOOR_Z + 1.28, 0.04, 0.26, 0.08, "glow_warp_cyan", role="glow")
        # 6 Hazard-framed Cargo Container Pallets (snapped flush to FLOOR_Z!)
        for idx, cy in enumerate((-4.3, -6.3, -8.3)):
            _add_box(f"Cargo_Pallet_{side}_{idx}", sx * 1.72, cy, FLOOR_Z, 1.38, 1.38, 0.06, "hazard", furniture=True, snap_floor=True)
            _add_box(f"Cargo_PalletTop_{side}_{idx}", sx * 1.72, cy, FLOOR_Z + 0.04, 1.12, 1.12, 0.04, "cargo_deck")
    # Overhead Cargo Bay flush work-light strips
    for cy in (-4.2, -6.0, -7.8):
        _add_box(f"Cargo_WorkLight_{cy:.1f}", 0.0, cy, CEIL_Z - 0.20, 0.56, 1.25, 0.05, "glow_headlight", role="glow")

    # Lowered Stern Boarding Ramp (5-ring subdivided sloped deck with hazard side trim)
    bm_ramp = bmesh.new()
    r_rows = []
    for k in range(5):
        t = k / 4.0
        yy = -9.5 + (-13.9 - (-9.5)) * t
        zt = FLOOR_Z + (0.08 - FLOOR_Z) * t
        zb = zt - 0.14
        r_rows.append([
            bm_ramp.verts.new((-1.68, yy, zb)), bm_ramp.verts.new((1.68, yy, zb)),
            bm_ramp.verts.new((1.68, yy, zt)), bm_ramp.verts.new((-1.68, yy, zt)),
        ])
    for k in range(4):
        a, b = r_rows[k], r_rows[k + 1]
        for i in range(4):
            j = (i + 1) % 4
            bm_ramp.faces.new((a[i], b[i], b[j], a[j]))
    bm_ramp.faces.new(r_rows[0])
    bm_ramp.faces.new(r_rows[-1][::-1])
    bmesh.ops.recalc_face_normals(bm_ramp, faces=bm_ramp.faces)
    bm_ramp.normal_update()
    if any(f.normal.z < -0.5 and f.calc_center_median().z > 0.35 for f in bm_ramp.faces):
        bmesh.ops.reverse_faces(bm_ramp, faces=bm_ramp.faces)
    LIT_PARTS.append(C.to_object(bm_ramp, "BoardingRamp_Deck", "cargo_deck", role="lit"))
    for side, sx in (("P", -1.62), ("S", 1.62)):
        rail_rings = [
            [(sx - 0.10, -9.5, FLOOR_Z), (sx + 0.10, -9.5, FLOOR_Z), (sx + 0.10, -9.5, FLOOR_Z + 0.14), (sx - 0.10, -9.5, FLOOR_Z + 0.14)],
            [(sx - 0.10, -13.9, 0.04), (sx + 0.10, -13.9, 0.04), (sx + 0.10, -13.9, 0.18), (sx - 0.10, -13.9, 0.18)],
        ]
        _add_loft_solid(f"BoardingRamp_Hazard_{side}", rail_rings, "hazard")

    # ---- 8. WARM COVE & CARGO LIGHTING FOR CYCLES VERTEX-COLOR BAKE ----
    # Warm shoulder cove area lights along Lounge & Bridge (gives rich soft ceiling/floor AO gradients!)
    C.add_light("AREA", (0.0,  1.0, CEIL_Z - 0.32), 260.0, (1.0, 0.84, 0.58), size=2.4, size_y=6.2)
    C.add_light("AREA", (0.0,  1.0, FLOOR_Z + 1.25), 140.0, (1.0, 0.86, 0.64), size=2.2, size_y=5.6, rot=(math.pi, 0.0, 0.0))
    C.add_light("AREA", (0.0,  7.2, CEIL_Z - 0.35), 180.0, (1.0, 0.86, 0.62), size=2.0, size_y=3.0)
    C.add_light("AREA", (0.0,  7.2, FLOOR_Z + 1.25), 95.0,  (1.0, 0.86, 0.64), size=1.8, size_y=2.6, rot=(math.pi, 0.0, 0.0))
    # Crisp cool-slate Cargo Bay work lights + ramp fill
    C.add_light("AREA", (0.0, -6.3, CEIL_Z - 0.32), 240.0, (0.82, 0.92, 1.0), size=2.2, size_y=5.4)
    C.add_light("AREA", (0.0, -6.3, FLOOR_Z + 1.25), 120.0, (0.82, 0.92, 1.0), size=2.0, size_y=4.8, rot=(math.pi, 0.0, 0.0))
    C.add_light("AREA", (0.0, -11.8, 2.85), 240.0, (1.0, 0.95, 0.86), size=3.4, size_y=4.0)

    # Clean walkable colliders
    _add_col_box("Col_CabinFloor", 0.0, 0.5, FLOOR_Z - 0.25, 5.6, 20.4, 0.25)
    _add_col_box("Col_WallPort", -2.95, 0.5, FLOOR_Z, 0.40, 20.0, 2.6)
    _add_col_box("Col_WallStbd",  2.95, 0.5, FLOOR_Z, 0.40, 20.0, 2.6)
    _add_col_box("Col_NoseCanopy", 0.0, 10.2, FLOOR_Z, 4.4, 0.9, 2.6)
    bm_r = bmesh.new()
    v0 = [bm_r.verts.new(p) for p in ((-1.68, -9.5, FLOOR_Z - 0.16), (1.68, -9.5, FLOOR_Z - 0.16), (1.68, -9.5, FLOOR_Z), (-1.68, -9.5, FLOOR_Z))]
    v1 = [bm_r.verts.new(p) for p in ((-1.68, -13.9, -0.06), (1.68, -13.9, -0.06), (1.68, -13.9, 0.08), (-1.68, -13.9, 0.08))]
    bm_r.faces.new(v0[::-1])
    bm_r.faces.new(v1)
    for i in range(4):
        j = (i + 1) % 4
        bm_r.faces.new((v0[i], v0[j], v1[j], v1[i]))
    bmesh.ops.recalc_face_normals(bm_r, faces=bm_r.faces)
    C.to_object(bm_r, "Col_BoardingRamp-colonly", "plaster", role="col")


def bake_ao_and_light(lit_ob, samples: int) -> float:
    """Bake Cycles diffuse light + floor/corner Ambient Occlusion into Vertex Color 'Light' multiplied into Base Color."""
    # 1. Bake Cycles diffuse direct+indirect light via v4_room_common
    scale = C.bake(lit_ob, samples)
    me = lit_ob.data
    ca_light = me.color_attributes["Light"]
    light_data = np.empty(len(me.loops) * 4, dtype=np.float32)
    ca_light.data.foreach_get("color", light_data)

    # 2. Bake Cycles Ambient Occlusion into a temporary vertex color layer & multiply into Light for crisp corner AO!
    ca_ao = me.color_attributes.new("AO_Temp", "FLOAT_COLOR", "CORNER")
    me.color_attributes.active_color = ca_ao
    sc = bpy.context.scene
    sc.cycles.samples = max(16, samples // 2)
    bpy.ops.object.select_all(action="DESELECT")
    lit_ob.select_set(True)
    bpy.context.view_layer.objects.active = lit_ob
    bpy.ops.object.bake(type="AO")
    ao_data = np.empty(len(me.loops) * 4, dtype=np.float32)
    ca_ao.data.foreach_get("color", ao_data)
    me.color_attributes.remove(ca_ao)
    me.color_attributes.active_color = ca_light

    # Blend AO (0.45..1.0 contact darkening in corners & under furniture) + subtle floor lift so nothing goes pure black!
    rgb_l = light_data.reshape(-1, 4)[:, :3]
    ao_v = ao_data.reshape(-1, 4)[:, :3]
    ao_factor = 0.38 + 0.62 * np.clip(ao_v, 0.0, 1.0)
    rgb_combined = np.clip((rgb_l * 0.85 + 0.14) * ao_factor, 0.04, 1.0)
    out = np.ones((len(me.loops), 4), dtype=np.float32)
    out[:, :3] = rgb_combined
    ca_light.data.foreach_set("color", out.ravel())

    # Wire Vertex Color 'Light' multiplied into Base Color on every interior material for both Blender & glTF!
    for key, m in C.MATS.items():
        if key.startswith(("glow_", "dyn_")) or key == "glass":
            continue
        nt = m.node_tree
        tx = next((n for n in nt.nodes if n.type == "TEX_IMAGE"), None)
        bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if tx is None or bsdf is None:
            continue
        tx.interpolation = "Closest"
        vc = nt.nodes.new("ShaderNodeVertexColor")
        vc.layer_name = "Light"
        mul = nt.nodes.new("ShaderNodeMix")
        mul.data_type = "RGBA"
        mul.blend_type = "MULTIPLY"
        mul.inputs[0].default_value = 1.0
        nt.links.new(tx.outputs["Color"], mul.inputs[6])
        nt.links.new(vc.outputs["Color"], mul.inputs[7])
        nt.links.new(mul.outputs[2], bsdf.inputs["Base Color"])
    return scale


def build_meta(light_scale: float) -> dict:
    def gpos(x, y, z=FLOOR_Z):
        return [round(x, 3), round(z, 3), round(-y, 3)]

    return {
        "name": "StarterShip_HeroV4_AirlineCabin",
        "length_m": 25.8,
        "wingspan_m": 22.8,
        "height_m": 5.3,
        "deck_y": FLOOR_Z,
        "light_scale": round(light_scale, 4),
        "pilot_seat": {"pos": gpos(0.0, 7.45, FLOOR_Z), "yaw_deg": 0.0},
        "player_spawn": {"pos": gpos(0.0, 2.8, FLOOR_Z), "look_at": gpos(0.0, 8.5, FLOOR_Z + 1.2)},
        "crew_slots": [
            {"role": "lounge_1", "pos": gpos(-1.45, 2.35, FLOOR_Z), "yaw_deg": 180.0},
            {"role": "lounge_2", "pos": gpos(-2.35, 1.35, FLOOR_Z), "yaw_deg": -90.0},
            {"role": "bunk_1",   "pos": gpos(2.25, 1.35, FLOOR_Z + 0.45), "yaw_deg": 90.0},
        ],
        "mahjong_table": {"pos": gpos(-1.45, 1.35, FLOOR_Z), "yaw_deg": 0.0},
        "cargo_slots": [
            {"id": "port_1", "pos": gpos(-1.72, -4.3, FLOOR_Z + 0.08)},
            {"id": "port_2", "pos": gpos(-1.72, -6.3, FLOOR_Z + 0.08)},
            {"id": "port_3", "pos": gpos(-1.72, -8.3, FLOOR_Z + 0.08)},
            {"id": "stbd_1", "pos": gpos( 1.72, -4.3, FLOOR_Z + 0.08)},
            {"id": "stbd_2", "pos": gpos( 1.72, -6.3, FLOOR_Z + 0.08)},
            {"id": "stbd_3", "pos": gpos( 1.72, -8.3, FLOOR_Z + 0.08)},
        ],
        "doors": [
            {"name": "Bridge", "pos": gpos(0.0,  4.8, FLOOR_Z), "width": 1.98},
            {"name": "Cargo",  "pos": gpos(0.0, -3.0, FLOOR_Z), "width": 2.12},
        ],
        "ramp_exit": {"pos": gpos(0.0, -14.2, 0.0), "hinge_pos": gpos(0.0, -9.5, FLOOR_Z)},
    }


def export_unified(meta: dict):
    bpy.ops.object.select_all(action="DESELECT")
    roles = {}
    for o in bpy.context.scene.objects:
        r = o.get(C.ROLE)
        if r in ("ext", "lit", "glow", "glass", "col", "door"):
            o.select_set(True)
            if o.type == "MESH" and r != "col":
                roles[r] = roles.get(r, 0) + C.tris(o)
    os.makedirs(os.path.dirname(GLB_PATH), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=GLB_PATH, export_format="GLB", use_selection=True, export_yup=True,
        export_apply=True, export_materials="EXPORT", export_vertex_color="ACTIVE",
        export_lights=False, export_cameras=False,
    )
    meta = dict(meta)
    meta["tris"] = roles
    with open(META_PATH, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=1)
    print("[starter_ship] exported", GLB_PATH, roles)
    return meta


def render_previews(scale: float):
    sc = bpy.context.scene
    for o in C.BAKE_LIGHTS:
        o.hide_render = True
    for o in sc.objects:
        if o.get(C.ROLE) == "col":
            o.hide_render = True
    # Unlit vertex-color x Closest-texture preview for interior (matches v4_vertex_lit.gdshader)
    C.preview_materials(min(scale, 1.85))
    for m in C.MATS.values():
        if m.use_nodes:
            for n in m.node_tree.nodes:
                if n.type == "TEX_IMAGE":
                    n.interpolation = "Closest"

    sun = bpy.data.lights.new("PreviewSun", type="SUN")
    sun.energy = 3.2
    sun.color = (1.0, 0.96, 0.88)
    sun_ob = bpy.data.objects.new("PreviewSun", sun)
    sc.collection.objects.link(sun_ob)
    sun_ob.rotation_euler = (math.radians(44), math.radians(-16), math.radians(-38))

    w = bpy.data.worlds.new("ShipPreviewSky")
    sc.world = w
    w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.34, 0.62, 0.88, 1.0)
    bg.inputs["Strength"].default_value = 0.95

    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.eevee.taa_render_samples = 24
    sc.render.resolution_x, sc.render.resolution_y = 1280, 720
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    os.makedirs(RENDERS_DIR, exist_ok=True)

    ext_shots = {
        "ext_front_34": ((17.5, 19.5, 9.2), (0.0, 1.0, 2.2)),
        "ext_rear_ramp": ((11.5, -20.5, 6.2), (0.0, -5.5, 1.8)),
        "ext_top": ((0.0, 1.0, 34.0), (0.0, 1.0, 2.0)),
    }
    int_shots = {
        # Exact reference camera: standing aft in Lounge looking forward at Octagonal Bridge Door, Banquette & Bunks!
        "int_lounge_to_bridge": ((0.15, -2.2, FLOOR_Z + 1.48), (0.0, 6.5, FLOOR_Z + 1.25)),
        "int_bridge": ((0.0, 5.8, FLOOR_Z + 1.42), (0.0, 10.5, FLOOR_Z + 1.10)),
        "int_living_spine": ((0.0, 4.1, FLOOR_Z + 1.48), (0.0, -9.5, FLOOR_Z + 1.15)),
        "int_cargo_to_ramp": ((0.0, -3.5, FLOOR_Z + 1.48), (0.0, -14.5, 0.45)),
    }

    paths = []
    for group_open, shots in ((False, ext_shots), (True, int_shots)):
        for o in sc.objects:
            if o.get(C.ROLE) == "door":
                o.hide_render = group_open
        for tag, (loc, look) in shots.items():
            cam = bpy.data.cameras.new(tag)
            cam.lens = 24 if not group_open else 18
            ob = bpy.data.objects.new("cam_" + tag, cam)
            sc.collection.objects.link(ob)
            ob.location = loc
            ob.rotation_euler = (Vector(look) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
            sc.camera = ob
            sc.render.filepath = os.path.join(RENDERS_DIR, f"ship_{tag}.png")
            bpy.ops.render.render(write_still=True)
            paths.append(sc.render.filepath)
    return paths


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    samples = 24
    do_bake = "--no-bake" not in argv
    do_renders = "--no-renders" not in argv
    if "--samples" in argv:
        samples = int(argv[argv.index("--samples") + 1])

    bpy.ops.wm.read_factory_settings(use_empty=True)
    C.reset()
    EXT_OBJS.clear()
    LIT_PARTS.clear()
    GLOW_PARTS.clear()
    GLASS_PARTS.clear()
    FURNITURE_PARTS.clear()

    setup_interior_materials()
    build_hero_v4_exterior()
    build_interior_airline_cabin()

    C.assign_materials()
    lit_ob = C.join_role("lit", "StarterShip_Interior_Lit")
    glow_ob = C.join_role("glow", "VIS_StarterShip_Interior_Glow")
    glass_ob = C.join_role("glass", "TNG_Glass")

    scale = 1.0
    if do_bake and lit_ob is not None:
        scale = bake_ao_and_light(lit_ob, samples)
    elif lit_ob is not None:
        me = lit_ob.data
        ca = me.color_attributes.new("Light", "FLOAT_COLOR", "CORNER")
        me.color_attributes.active_color = ca
        ca.data.foreach_set("color", np.ones(len(me.loops) * 4, dtype=np.float32))

    meta = build_meta(scale)
    export_unified(meta)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    print("[starter_ship] saved blend:", BLEND_PATH)

    if do_renders:
        paths = render_previews(scale)
        print("[starter_ship] previews:", paths)


if __name__ == "__main__":
    main()
