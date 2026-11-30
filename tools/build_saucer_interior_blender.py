#!/usr/bin/env python3
"""
Bespoke 3-Deck Concentric Circular-Saucer Hero Ship Interior (Gemini-Class CS-04).

Layout inspired by classic concentric ring-and-spoke saucer deckplans (central core hub,
circular ring corridor, radial spokes, wedge-shaped outer rooms curving along the hull),
styled as "modern comfortable architectural design meets working research starship"
harmonized with the crew uniform palette (navy-slate, warm travertine, walnut/teak,
brushed brass, terracotta/indigo rugs, emerald/cobalt/crimson console accents).

Coordinate convention:
  Blender: +X starboard, +Y nose (forward), +Z up.
  glTF (export_yup=True) -> Godot: +X starboard, +Y up, -Z nose (forward).
  So Blender (x, y, z) maps to Godot (x, z, -y).

Outputs:
  assets/models/interiors/gemini_saucer_3deck.blend
  assets/models/interiors/gemini_saucer_3deck.glb
  data/deckplans/gemini_saucer_interior_meta.json

Usage:
  blender --background --factory-startup --python-exit-code 1 --python tools/build_saucer_interior_blender.py
"""

from __future__ import annotations

import datetime
import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_DIR = os.path.join(PROJECT, "assets/models/interiors")
OUT_BLEND = os.path.join(OUT_DIR, "gemini_saucer_3deck.blend")
OUT_GLB = os.path.join(OUT_DIR, "gemini_saucer_3deck.glb")
OUT_META = os.path.join(PROJECT, "data/deckplans/gemini_saucer_interior_meta.json")

DECK_H = 3.6
SLAB_H = 0.28
CLEAR_H = DECK_H - SLAB_H  # 3.32 m interior headroom

# Deck Z floors (Blender Z = Godot Y):
# Deck 3 (bottom, working): Z = 0.0
# Deck 2 (middle, habitation): Z = 3.6
# Deck 1 (top, command dome): Z = 7.2
Z_D3 = 0.0
Z_D2 = DECK_H
Z_D1 = DECK_H * 2.0

R_HUB_INNER = 1.65      # central drive-core / atrium glass column
R_HUB_OUTER = 3.55      # inner edge of concentric ring corridor
R_RING_OUTER = 6.15     # outer edge of concentric ring corridor
R_SAUCER = 14.2         # outer hull radius on Decks 2 & 3
R_BRIDGE = 8.8          # upper command dome radius on Deck 1

TAU = math.tau


def to_godot(x: float, y: float, z: float) -> list[float]:
    """Blender (x, y, z) -> Godot (x, z, -y)."""
    return [round(x, 3), round(z, 3), round(-y, 3)]


def polar(r: float, deg: float) -> tuple[float, float]:
    """Angle 0 deg = +Y (forward/nose), +90 deg = +X (starboard), -90 deg = -X (port)."""
    rad = math.radians(deg)
    return (r * math.sin(rad), r * math.cos(rad))


# --------------------------------------------------------------------------- Materials
def make_mat(
    name: str,
    color: tuple[float, float, float],
    roughness: float = 0.65,
    metallic: float = 0.0,
    emission: tuple[float, float, float] | None = None,
    emission_strength: float = 0.0,
    alpha: float = 1.0,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    if alpha < 0.999:
        bsdf.inputs["Alpha"].default_value = alpha
        if hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
    return mat


def build_materials() -> dict[str, bpy.types.Material]:
    return {
        # Architectural surfaces (harmonized with navy/gold/emerald/crimson/off-white uniforms)
        "navy_rib": make_mat("M_Ship_NavyRib", (0.11, 0.14, 0.21), roughness=0.48, metallic=0.35),
        "slate_deck": make_mat("M_Ship_SlateDeck", (0.15, 0.17, 0.21), roughness=0.72, metallic=0.18),
        "work_grate": make_mat("M_Ship_WorkGrate", (0.18, 0.19, 0.21), roughness=0.62, metallic=0.45),
        "travertine": make_mat("M_Ship_Travertine", (0.76, 0.72, 0.65), roughness=0.78, metallic=0.0),
        "offwhite": make_mat("M_Ship_OffWhite", (0.84, 0.83, 0.80), roughness=0.64, metallic=0.05),
        "ceiling": make_mat("M_Ship_Ceiling", (0.20, 0.22, 0.27), roughness=0.75, metallic=0.10),
        "walnut": make_mat("M_Ship_Walnut", (0.29, 0.18, 0.11), roughness=0.52, metallic=0.0),
        "brass": make_mat("M_Ship_Brass", (0.78, 0.60, 0.26), roughness=0.32, metallic=0.85),
        "charcoal_metal": make_mat("M_Ship_CharcoalMetal", (0.12, 0.13, 0.15), roughness=0.45, metallic=0.55),
        # Textiles & comfort
        "rug_indigo": make_mat("M_Ship_RugIndigo", (0.13, 0.19, 0.32), roughness=0.92, metallic=0.0),
        "rug_terra": make_mat("M_Ship_RugTerracotta", (0.56, 0.26, 0.18), roughness=0.90, metallic=0.0),
        "fabric_cream": make_mat("M_Ship_FabricCream", (0.82, 0.78, 0.71), roughness=0.88, metallic=0.0),
        "leather_navy": make_mat("M_Ship_LeatherNavy", (0.10, 0.15, 0.24), roughness=0.46, metallic=0.05),
        "leather_tan": make_mat("M_Ship_LeatherTan", (0.52, 0.32, 0.18), roughness=0.52, metallic=0.0),
        "emerald": make_mat("M_Ship_Emerald", (0.09, 0.38, 0.24), roughness=0.58, metallic=0.05),
        "crimson": make_mat("M_Ship_Crimson", (0.62, 0.14, 0.16), roughness=0.50, metallic=0.12),
        "cobalt": make_mat("M_Ship_Cobalt", (0.12, 0.36, 0.68), roughness=0.50, metallic=0.12),
        "plant_leaf": make_mat("M_Ship_PlantLeaf", (0.15, 0.42, 0.20), roughness=0.72, metallic=0.0),
        "hazard": make_mat("M_Ship_HazardAmber", (0.82, 0.56, 0.12), roughness=0.55, metallic=0.10),
        # Emissives & Glass
        "cove_warm": make_mat("M_Ship_CoveWarm", (1.0, 0.86, 0.64), roughness=0.25, emission=(1.0, 0.82, 0.54), emission_strength=2.4),
        "lamp_warm": make_mat("M_Ship_LampWarm", (1.0, 0.90, 0.72), roughness=0.2, emission=(1.0, 0.86, 0.62), emission_strength=3.2),
        "screen_cyan": make_mat("M_Ship_ScreenCyan", (0.18, 0.76, 0.92), roughness=0.15, emission=(0.24, 0.82, 1.0), emission_strength=2.2),
        "screen_amber": make_mat("M_Ship_ScreenAmber", (0.95, 0.62, 0.22), roughness=0.15, emission=(1.0, 0.64, 0.22), emission_strength=2.0),
        "core_glow": make_mat("M_Ship_CoreGlow", (0.28, 0.78, 1.0), roughness=0.1, emission=(0.30, 0.82, 1.0), emission_strength=4.0),
        "glass_clear": make_mat("M_Ship_GlassClear", (0.68, 0.84, 0.96), roughness=0.08, metallic=0.1, alpha=0.24),
        "viewport_sky": make_mat("M_Ship_ViewportSky", (0.04, 0.08, 0.18), roughness=0.05, emission=(0.08, 0.16, 0.34), emission_strength=0.65, alpha=0.45),
    }


# --------------------------------------------------------------------------- Mesh Builders
def new_mesh_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, col: bpy.types.Collection) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # Generate simple box-projected UVs so every mesh has a valid UVMap
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                loop[uv_layer].uv = (co.x * 0.25, co.y * 0.25)
            elif ax >= ay:
                loop[uv_layer].uv = (co.y * 0.25, co.z * 0.25)
            else:
                loop[uv_layer].uv = (co.x * 0.25, co.z * 0.25)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    col.objects.link(obj)
    return obj


def add_box(bm: bmesh.types.BMesh, center: tuple[float, float, float], size: tuple[float, float, float], rot_z_deg: float = 0.0) -> None:
    mat = Matrix.Translation(Vector(center)) @ Matrix.Rotation(math.radians(rot_z_deg), 4, "Z") @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def add_cylinder(bm: bmesh.types.BMesh, center: tuple[float, float, float], radius: float, height: float, segs: int = 24) -> None:
    mat = Matrix.Translation(Vector(center))
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=radius,
        radius2=radius,
        depth=height,
        matrix=mat,
    )


def add_annulus_sector(
    bm: bmesh.types.BMesh,
    r0: float,
    r1: float,
    z0: float,
    z1: float,
    deg0: float,
    deg1: float,
    segs: int = 24,
) -> None:
    """Solid curved ring sector from r0..r1, z0..z1, deg0..deg1 (0 = +Y, clockwise toward +X)."""
    if abs(deg1 - deg0) < 0.01 or r1 <= r0 or z1 <= z0:
        return
    full = abs((deg1 - deg0) - 360.0) < 0.05
    n = max(2, segs)
    ring_pts = n if full else n + 1

    v_bi = []
    v_bo = []
    v_ti = []
    v_to = []
    for i in range(ring_pts):
        t = i / float(n)
        ang = deg0 + (deg1 - deg0) * t
        xi, yi = polar(r0, ang)
        xo, yo = polar(r1, ang)
        v_bi.append(bm.verts.new((xi, yi, z0)))
        v_bo.append(bm.verts.new((xo, yo, z0)))
        v_ti.append(bm.verts.new((xi, yi, z1)))
        v_to.append(bm.verts.new((xo, yo, z1)))

    for i in range(n):
        j = (i + 1) % n if full else i + 1
        # Top
        bm.faces.new((v_ti[i], v_to[i], v_to[j], v_ti[j]))
        # Bottom
        bm.faces.new((v_bi[i], v_bi[j], v_bo[j], v_bo[i]))
        # Outer
        bm.faces.new((v_bo[i], v_bo[j], v_to[j], v_to[i]))
        # Inner
        bm.faces.new((v_bi[i], v_ti[i], v_ti[j], v_bi[j]))

    if not full:
        # Start cap
        bm.faces.new((v_bi[0], v_bo[0], v_to[0], v_ti[0]))
        # End cap
        bm.faces.new((v_bi[-1], v_ti[-1], v_to[-1], v_bo[-1]))


def add_radial_wall(
    bm: bmesh.types.BMesh,
    deg: float,
    r0: float,
    r1: float,
    z0: float,
    z1: float,
    thickness: float = 0.24,
) -> None:
    """Solid radial partition wall along angle `deg` from r0..r1."""
    rmid = 0.5 * (r0 + r1)
    length = r1 - r0
    cx, cy = polar(rmid, deg)
    # In polar(deg): forward vector is (sin, cos), so local Y aligns with radial direction when rot_z = -deg
    add_box(bm, (cx, cy, 0.5 * (z0 + z1)), (thickness, length, z1 - z0), rot_z_deg=-deg)


def add_curved_wall_with_door(
    bm_wall: bmesh.types.BMesh,
    bm_trim: bmesh.types.BMesh,
    r_inner: float,
    thickness: float,
    z_floor: float,
    wall_h: float,
    deg0: float,
    deg1: float,
    door_deg: float | None = None,
    door_w_m: float = 2.2,
    door_h: float = 2.45,
) -> None:
    """Curved ring wall with an optional centered doorway and brass/navy door lintel."""
    r_outer = r_inner + thickness
    r_mid = r_inner + thickness * 0.5
    if door_deg is None:
        segs = max(6, int(abs(deg1 - deg0) / 5.0))
        add_annulus_sector(bm_wall, r_inner, r_outer, z_floor, z_floor + wall_h, deg0, deg1, segs=segs)
        return

    half_door_deg = math.degrees((door_w_m * 0.5) / max(r_mid, 1.0))
    d0 = max(deg0, door_deg - half_door_deg)
    d1 = min(deg1, door_deg + half_door_deg)
    if d0 - deg0 > 0.4:
        add_annulus_sector(bm_wall, r_inner, r_outer, z_floor, z_floor + wall_h, deg0, d0, segs=max(3, int((d0 - deg0) / 5.0)))
    if deg1 - d1 > 0.4:
        add_annulus_sector(bm_wall, r_inner, r_outer, z_floor, z_floor + wall_h, d1, deg1, segs=max(3, int((deg1 - d1) / 5.0)))
    # Transom header above the doorway
    if wall_h > door_h + 0.05:
        add_annulus_sector(bm_wall, r_inner, r_outer, z_floor + door_h, z_floor + wall_h, d0, d1, segs=4)
    # Brass doorway frame lintel & jamb accents (proud of wall by 3 cm to avoid coplanar z-fighting)
    add_annulus_sector(bm_trim, r_inner - 0.035, r_outer + 0.035, z_floor + door_h - 0.06, z_floor + door_h + 0.04, d0 - 0.4, d1 + 0.4, segs=4)
    for edge_deg in (d0, d1):
        cx, cy = polar(r_mid, edge_deg)
        add_box(bm_trim, (cx, cy, z_floor + door_h * 0.5 - 0.03), (0.10, thickness + 0.07, door_h - 0.06), rot_z_deg=-edge_deg)


def add_hull_window_bay(
    bm_wall: bmesh.types.BMesh,
    bm_rib: bmesh.types.BMesh,
    bm_glass: bmesh.types.BMesh,
    r_outer: float,
    z_floor: float,
    wall_h: float,
    deg0: float,
    deg1: float,
    sill_h: float = 0.85,
    head_h: float = 2.65,
    mullion_step_deg: float = 15.0,
) -> None:
    """Outer circular hull wall with panoramic horizontal viewport ribbon and navy structural mullions."""
    r_in = r_outer - 0.32
    segs = max(6, int(abs(deg1 - deg0) / 5.0))
    # Lower knee wall (window seat backing)
    add_annulus_sector(bm_wall, r_in, r_outer, z_floor, z_floor + sill_h, deg0, deg1, segs=segs)
    # Upper soffit header
    add_annulus_sector(bm_wall, r_in, r_outer, z_floor + head_h, z_floor + wall_h, deg0, deg1, segs=segs)
    # Window glass ribbon (inset cleanly between sill and head)
    add_annulus_sector(bm_glass, r_outer - 0.16, r_outer - 0.10, z_floor + sill_h + 0.02, z_floor + head_h - 0.02, deg0 + 0.2, deg1 - 0.2, segs=segs)
    # Structural mullions proud of the wall so they never z-fight the sill/header
    span = deg1 - deg0
    count = max(1, int(round(span / mullion_step_deg)))
    for i in range(count + 1):
        a = deg0 + span * (i / float(count))
        cx, cy = polar(r_outer - 0.16, a)
        add_box(bm_rib, (cx, cy, z_floor + 0.5 * wall_h), (0.20, 0.40, wall_h - 0.02), rot_z_deg=-a)


def add_curved_rib_frame(
    bm_rib: bmesh.types.BMesh,
    bm_cove: bmesh.types.BMesh,
    r0: float,
    r1: float,
    z_floor: float,
    wall_h: float,
    deg: float,
) -> None:
    """Overhead radial structural rib + warm indirect cove light tucked along the ceiling."""
    rmid = 0.5 * (r0 + r1)
    length = (r1 - r0) - 0.06
    cx, cy = polar(rmid, deg)
    # Overhead ceiling beam (sits below ceiling soffit)
    add_box(bm_rib, (cx, cy, z_floor + wall_h - 0.18), (0.22, length, 0.24), rot_z_deg=-deg)
    # Warm indirect cove glow strip attached cleanly to side of the beam
    cx_c, cy_c = polar(rmid, deg + 1.4)
    add_box(bm_cove, (cx_c, cy_c, z_floor + wall_h - 0.11), (0.06, length * 0.86, 0.05), rot_z_deg=-deg)


# --------------------------------------------------------------------------- Furniture Helpers
def add_console(
    bm_wood: bmesh.types.BMesh,
    bm_metal: bmesh.types.BMesh,
    bm_screen: bmesh.types.BMesh,
    bm_brass: bmesh.types.BMesh,
    pos: tuple[float, float, float],
    rot_z_deg: float,
    width: float = 1.9,
) -> None:
    """Modern angled walnut-and-steel console with glowing edge-lit glass display."""
    cx, cy, z0 = pos
    # Pedestal base
    add_box(bm_metal, (cx, cy, z0 + 0.44), (width * 0.88, 0.62, 0.88), rot_z_deg)
    # Walnut desktop wrap
    add_box(bm_wood, (cx, cy, z0 + 0.90), (width, 0.78, 0.08), rot_z_deg)
    # Brass front edge lip (offset cleanly forward of desktop)
    rad = math.radians(rot_z_deg)
    fwd = Vector((-math.sin(rad), math.cos(rad), 0.0))
    c_lip = Vector((cx, cy, z0 + 0.90)) - fwd * 0.41
    add_box(bm_brass, (c_lip.x, c_lip.y, c_lip.z), (width + 0.02, 0.03, 0.06), rot_z_deg)
    # Angled glass display panel seated cleanly into the rear walnut desktop
    c_scr = Vector((cx, cy, z0 + 1.12)) + fwd * 0.16
    mat = (
        Matrix.Translation(c_scr)
        @ Matrix.Rotation(rad, 4, "Z")
        @ Matrix.Rotation(math.radians(-22.0), 4, "X")
        @ Matrix.Diagonal((width * 0.86, 0.04, 0.52, 1.0))
    )
    bmesh.ops.create_cube(bm_screen, size=1.0, matrix=mat)


def add_chair(
    bm_leather: bmesh.types.BMesh,
    bm_wood: bmesh.types.BMesh,
    bm_brass: bmesh.types.BMesh,
    pos: tuple[float, float, float],
    rot_z_deg: float,
    scale: float = 1.0,
) -> None:
    """Tailored mid-century command/crew swivel chair with walnut back shell and brass base."""
    cx, cy, z0 = pos
    rad = math.radians(rot_z_deg)
    fwd = Vector((-math.sin(rad), math.cos(rad), 0.0))
    right = Vector((math.cos(rad), math.sin(rad), 0.0))
    # Pedestal & base ring
    add_cylinder(bm_brass, (cx, cy, z0 + 0.05 * scale), 0.30 * scale, 0.08 * scale, segs=12)
    add_cylinder(bm_brass, (cx, cy, z0 + 0.25 * scale), 0.07 * scale, 0.38 * scale, segs=10)
    # Seat cushion
    add_box(bm_leather, (cx, cy, z0 + 0.48 * scale), (0.62 * scale, 0.58 * scale, 0.12 * scale), rot_z_deg)
    # Backrest cushion + walnut outer shell
    b_pos = Vector((cx, cy, z0 + 0.86 * scale)) - fwd * (0.25 * scale)
    add_box(bm_leather, (b_pos.x, b_pos.y, b_pos.z), (0.60 * scale, 0.11 * scale, 0.68 * scale), rot_z_deg)
    w_pos = b_pos - fwd * (0.06 * scale)
    add_box(bm_wood, (w_pos.x, w_pos.y, w_pos.z), (0.64 * scale, 0.05 * scale, 0.72 * scale), rot_z_deg)
    # Armrests
    for side in (-1.0, 1.0):
        a_pos = Vector((cx, cy, z0 + 0.66 * scale)) + right * (side * 0.32 * scale)
        add_box(bm_wood, (a_pos.x, a_pos.y, a_pos.z), (0.07 * scale, 0.46 * scale, 0.06 * scale), rot_z_deg)


def add_crew_bunk(
    bm_wood: bmesh.types.BMesh,
    bm_cream: bmesh.types.BMesh,
    bm_indigo: bmesh.types.BMesh,
    bm_lamp: bmesh.types.BMesh,
    pos: tuple[float, float, float],
    rot_z_deg: float,
) -> None:
    """Cozy built-in walnut captain/crew bed with crisp bedding, indigo throw, and warm sconce."""
    cx, cy, z0 = pos
    rad = math.radians(rot_z_deg)
    fwd = Vector((-math.sin(rad), math.cos(rad), 0.0))
    # Walnut bed platform + headboard
    add_box(bm_wood, (cx, cy, z0 + 0.22), (1.18, 2.08, 0.44), rot_z_deg)
    hb = Vector((cx, cy, z0 + 0.72)) - fwd * 0.98
    add_box(bm_wood, (hb.x, hb.y, hb.z), (1.24, 0.10, 0.85), rot_z_deg)
    # Mattress (cream) + folded indigo blanket
    add_box(bm_cream, (cx, cy, z0 + 0.52), (1.08, 1.94, 0.18), rot_z_deg)
    bl = Vector((cx, cy, z0 + 0.56)) + fwd * 0.34
    add_box(bm_indigo, (bl.x, bl.y, bl.z), (1.10, 1.18, 0.14), rot_z_deg)
    # Pillow
    pl = Vector((cx, cy, z0 + 0.66)) - fwd * 0.68
    add_box(bm_cream, (pl.x, pl.y, pl.z), (0.72, 0.38, 0.14), rot_z_deg)
    # Warm bedside reading sconce mounted directly on the headboard
    sc = Vector((cx, cy, z0 + 1.06)) - fwd * 0.91
    add_box(bm_lamp, (sc.x, sc.y, sc.z), (0.48, 0.08, 0.08), rot_z_deg)


def add_spiral_stairs(
    bm_wood: bmesh.types.BMesh,
    bm_brass: bmesh.types.BMesh,
    bm_metal: bmesh.types.BMesh,
    z_from: float,
    z_to: float,
    r_inner: float,
    r_outer: float,
    deg_start: float,
    deg_end: float,
    steps: int = 16,
) -> None:
    """Smooth curved stair flight hugging the central core ring so the player can jog between decks."""
    dz = (z_to - z_from) / float(steps)
    d_ang = (deg_end - deg_start) / float(steps)
    for i in range(steps):
        a0 = deg_start + d_ang * i
        a1 = deg_start + d_ang * (i + 1) + 0.4
        z_top = z_from + dz * (i + 1)
        z_bot = max(z_from, z_top - dz - 0.06)
        add_annulus_sector(bm_wood, r_inner, r_outer, z_bot, z_top, a0, a1, segs=2)
        # Brass stair nose bar proud of the leading edge
        add_annulus_sector(bm_brass, r_inner + 0.02, r_outer - 0.02, z_top + 0.006, z_top + 0.022, a0 + 0.1, a0 + 0.9, segs=2)
        # Outer handrail post every 4th step
        if i % 4 == 0 or i == steps - 1:
            px, py = polar(r_outer - 0.06, a0 + 0.5)
            add_cylinder(bm_metal, (px, py, z_top + 0.46), 0.03, 0.96, segs=8)


# --------------------------------------------------------------------------- Scene Assembly
def build_interior() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0

    col = bpy.data.collections.new("GeminiSaucerInterior")
    scene.collection.children.link(col)
    mats = build_materials()

    # Buckets: solid collision meshes vs VIS_ non-colliding decorative meshes
    bms_col: dict[str, bmesh.types.BMesh] = {
        "Floor_Slate": bmesh.new(),
        "Floor_WorkGrate": bmesh.new(),
        "Wall_Travertine": bmesh.new(),
        "Wall_OffWhite": bmesh.new(),
        "Ribs_Navy": bmesh.new(),
        "Trim_Brass": bmesh.new(),
        "Furniture_Walnut": bmesh.new(),
        "Furniture_Metal": bmesh.new(),
        "Seat_LeatherNavy": bmesh.new(),
        "Seat_LeatherTan": bmesh.new(),
        "Bed_Cream": bmesh.new(),
        "Bed_Indigo": bmesh.new(),
        "Accent_Emerald": bmesh.new(),
        "Accent_Crimson": bmesh.new(),
        "Accent_Cobalt": bmesh.new(),
        "Floor_Hazard": bmesh.new(),
        "Planter_Leaves": bmesh.new(),
    }
    bms_vis: dict[str, bmesh.types.BMesh] = {
        "VIS_Ceiling": bmesh.new(),
        "VIS_CoveGlow": bmesh.new(),
        "VIS_LampGlow": bmesh.new(),
        "VIS_ScreenCyan": bmesh.new(),
        "VIS_ScreenAmber": bmesh.new(),
        "VIS_CoreGlow": bmesh.new(),
        "VIS_Glass": bmesh.new(),
        "VIS_ViewportSky": bmesh.new(),
        "VIS_RugIndigo": bmesh.new(),
        "VIS_RugTerra": bmesh.new(),
    }

    mat_for_col = {
        "Floor_Slate": mats["slate_deck"],
        "Floor_WorkGrate": mats["work_grate"],
        "Wall_Travertine": mats["travertine"],
        "Wall_OffWhite": mats["offwhite"],
        "Ribs_Navy": mats["navy_rib"],
        "Trim_Brass": mats["brass"],
        "Furniture_Walnut": mats["walnut"],
        "Furniture_Metal": mats["charcoal_metal"],
        "Seat_LeatherNavy": mats["leather_navy"],
        "Seat_LeatherTan": mats["leather_tan"],
        "Bed_Cream": mats["fabric_cream"],
        "Bed_Indigo": mats["rug_indigo"],
        "Accent_Emerald": mats["emerald"],
        "Accent_Crimson": mats["crimson"],
        "Accent_Cobalt": mats["cobalt"],
        "Floor_Hazard": mats["hazard"],
        "Planter_Leaves": mats["plant_leaf"],
    }
    mat_for_vis = {
        "VIS_Ceiling": mats["ceiling"],
        "VIS_CoveGlow": mats["cove_warm"],
        "VIS_LampGlow": mats["lamp_warm"],
        "VIS_ScreenCyan": mats["screen_cyan"],
        "VIS_ScreenAmber": mats["screen_amber"],
        "VIS_CoreGlow": mats["core_glow"],
        "VIS_Glass": mats["glass_clear"],
        "VIS_ViewportSky": mats["viewport_sky"],
        "VIS_RugIndigo": mats["rug_indigo"],
        "VIS_RugTerra": mats["rug_terra"],
    }

    lights: list[dict] = []
    stations: list[dict] = []
    crew_slots: list[dict] = []

    def add_light(deck_num: int, bx: float, by: float, bz: float, color: tuple[float, float, float], energy: float = 1.4, rng: float = 11.0) -> None:
        lights.append({
            "deck": deck_num,
            "pos": to_godot(bx, by, bz),
            "range": rng,
            "energy": energy,
            "col": [round(color[0], 3), round(color[1], 3), round(color[2], 3)],
        })

    # =========================================================================
    # CENTRAL DRIVE CORE & TURBOLIFT COLUMN (spans Decks 3 -> 2 -> 1)
    # =========================================================================
    # Glowing vertical drive core at (0, 0) on Deck 3 rising up through Deck 2 glass oculus
    add_cylinder(bms_vis["VIS_CoreGlow"], (0.0, 0.0, Z_D3 + 3.4), 0.72, 6.6, segs=24)
    for rz in (0.6, 1.4, 2.2, 3.0, 4.1, 5.0, 5.9):
        add_annulus_sector(bms_col["Trim_Brass"], 0.70, 0.96, rz - 0.07, rz + 0.07, 0.0, 360.0, segs=24)
    # Protective glass cylinder around the core on Decks 3 & 2
    add_annulus_sector(bms_vis["VIS_Glass"], R_HUB_INNER - 0.06, R_HUB_INNER, Z_D3 + 0.2, Z_D2 + CLEAR_H - 0.1, 0.0, 360.0, segs=32)
    # Structural core mullions (6 radial posts around the glass core)
    for k in range(6):
        ang = k * 60.0 + 30.0
        px, py = polar(R_HUB_INNER, ang)
        add_box(bms_col["Ribs_Navy"], (px, py, Z_D3 + DECK_H), (0.14, 0.14, DECK_H * 2.0), rot_z_deg=-ang)

    # Central Turbolift Bay tucked at aft of core (180 deg, Y = -2.65)
    # Curved alcove walls around the lift on all 3 decks (open toward +Y / ring corridor)
    for zf in (Z_D3, Z_D2, Z_D1):
        add_annulus_sector(bms_col["Ribs_Navy"], R_HUB_INNER + 0.1, R_HUB_OUTER - 0.05, zf, zf + CLEAR_H, 152.0, 162.0, segs=3)
        add_annulus_sector(bms_col["Ribs_Navy"], R_HUB_INNER + 0.1, R_HUB_OUTER - 0.05, zf, zf + CLEAR_H, 198.0, 208.0, segs=3)
        add_annulus_sector(bms_col["Trim_Brass"], R_HUB_OUTER - 0.12, R_HUB_OUTER + 0.04, zf + 2.42, zf + 2.52, 162.0, 198.0, segs=6)

    # Spiral staircases hugging the starboard core arc (between R=2.05 and R=3.35)
    # Deck 3 -> Deck 2 (angles 45..135 deg)
    add_spiral_stairs(bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], bms_col["Furniture_Metal"], Z_D3, Z_D2, 2.05, 3.35, 42.0, 136.0, steps=16)
    # Deck 2 -> Deck 1 (angles -135..-45 deg on port side so staircases never stack awkwardly)
    add_spiral_stairs(bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], bms_col["Furniture_Metal"], Z_D2, Z_D1, 2.05, 3.35, -136.0, -42.0, steps=16)

    # =========================================================================
    # DECK 3 (Z = 0.0 m) — WORKING SHIP: ENGINEERING, CARGO, EVA & HYDROPONICS
    # =========================================================================
    # Solid circular floor slab (full saucer)
    add_annulus_sector(bms_col["Floor_WorkGrate"], R_HUB_INNER, R_SAUCER, Z_D3 - SLAB_H, Z_D3, 0.0, 360.0, segs=64)
    # Ring corridor brass inlay guide rings
    add_annulus_sector(bms_col["Trim_Brass"], R_HUB_OUTER + 0.18, R_HUB_OUTER + 0.28, Z_D3, Z_D3 + 0.015, 0.0, 360.0, segs=48)
    add_annulus_sector(bms_col["Trim_Brass"], R_RING_OUTER - 0.28, R_RING_OUTER - 0.18, Z_D3, Z_D3 + 0.015, 0.0, 360.0, segs=48)

    # Ceiling acoustic soffit (sits 2 cm below Deck 2 floor slab underside so zero z-fighting!)
    add_annulus_sector(bms_vis["VIS_Ceiling"], R_HUB_OUTER, R_SAUCER - 0.34, Z_D3 + CLEAR_H - 0.06, Z_D3 + CLEAR_H - 0.02, 0.0, 360.0, segs=64)
    add_annulus_sector(bms_vis["VIS_Ceiling"], R_HUB_INNER + 0.02, R_HUB_OUTER, Z_D3 + CLEAR_H - 0.06, Z_D3 + CLEAR_H - 0.02, 138.0, 400.0, segs=40)

    # Outer saucer hull wall (Deck 3: structural wall + panoramic bay windows in Engineering & Cargo)
    add_hull_window_bay(bms_col["Ribs_Navy"], bms_col["Furniture_Metal"], bms_vis["VIS_ViewportSky"], R_SAUCER, Z_D3, CLEAR_H, -48.0, 48.0, sill_h=0.95, head_h=2.55, mullion_step_deg=16.0)
    add_annulus_sector(bms_col["Ribs_Navy"], R_SAUCER - 0.35, R_SAUCER, Z_D3, Z_D3 + CLEAR_H, 48.0, 140.0, segs=18)
    add_hull_window_bay(bms_col["Ribs_Navy"], bms_col["Furniture_Metal"], bms_vis["VIS_ViewportSky"], R_SAUCER, Z_D3, CLEAR_H, 140.0, 220.0, sill_h=0.95, head_h=2.55, mullion_step_deg=16.0)
    add_annulus_sector(bms_col["Ribs_Navy"], R_SAUCER - 0.35, R_SAUCER, Z_D3, Z_D3 + CLEAR_H, 220.0, 312.0, segs=18)

    # Concentric ring inner partition separating ring corridor from outer sectors (4 doorways: N, E, S, W)
    add_curved_wall_with_door(bms_col["Wall_OffWhite"], bms_col["Trim_Brass"], R_RING_OUTER, 0.24, Z_D3, CLEAR_H, -48.0, 48.0, door_deg=0.0, door_w_m=2.8)
    add_curved_wall_with_door(bms_col["Wall_OffWhite"], bms_col["Trim_Brass"], R_RING_OUTER, 0.24, Z_D3, CLEAR_H, 48.0, 138.0, door_deg=90.0, door_w_m=2.2)
    add_curved_wall_with_door(bms_col["Wall_OffWhite"], bms_col["Trim_Brass"], R_RING_OUTER, 0.24, Z_D3, CLEAR_H, 138.0, 222.0, door_deg=180.0, door_w_m=3.2)
    add_curved_wall_with_door(bms_col["Wall_OffWhite"], bms_col["Trim_Brass"], R_RING_OUTER, 0.24, Z_D3, CLEAR_H, 222.0, 312.0, door_deg=270.0, door_w_m=2.2)

    # Radial partition walls dividing the 4 outer sectors
    for deg in (48.0, 138.0, 222.0, 312.0):
        add_radial_wall(bms_col["Ribs_Navy"], deg, R_RING_OUTER, R_SAUCER - 0.3, Z_D3, Z_D3 + CLEAR_H, thickness=0.26)

    # Radial overhead ribs + warm indirect coves around the ring corridor
    for k in range(12):
        add_curved_rib_frame(bms_col["Ribs_Navy"], bms_vis["VIS_CoveGlow"], R_HUB_OUTER, R_RING_OUTER, Z_D3, CLEAR_H, k * 30.0)

    # -- Deck 3 Forward (0 deg): Main Engineering & Master Drive Console --
    add_console(bms_col["Furniture_Walnut"], bms_col["Furniture_Metal"], bms_vis["VIS_ScreenCyan"], bms_col["Trim_Brass"], (0.0, 9.6, Z_D3), 180.0, width=2.8)
    add_chair(bms_col["Seat_LeatherNavy"], bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], (0.0, 8.3, Z_D3), 0.0)
    # Auxiliary coolant/capacitor cylinders flanking Engineering
    for side in (-1.0, 1.0):
        add_cylinder(bms_col["Accent_Crimson"], (side * 4.2, 10.2, Z_D3 + 1.5), 0.52, 3.0, segs=16)
        add_cylinder(bms_col["Trim_Brass"], (side * 4.2, 10.2, Z_D3 + 0.15), 0.64, 0.30, segs=16)
        add_cylinder(bms_col["Furniture_Metal"], (side * 2.8, 11.6, Z_D3 + 1.5), 0.38, 3.0, segs=14)
    stations.append({"id": "engineering_console", "label": "DRIVE CORE CONTROL\n[E] Reactor & Power", "pos": to_godot(0.0, 8.6, Z_D3 + 1.0), "radius": 2.4})
    crew_slots.append({"role": "chief_engineer", "deck": 1, "pos": to_godot(0.0, 8.3, Z_D3), "rot_y": 0.0})

    # -- Deck 3 Aft (180 deg): Cargo Hold & Boarding Airlock --
    # Hazard-striped cargo pad markings
    for cx in (-3.2, 0.0, 3.2):
        add_box(bms_col["Floor_Hazard"], (cx, -9.8, Z_D3 + 0.01), (2.2, 2.2, 0.02), 0.0)
    # Aft airlock frame
    add_box(bms_col["Ribs_Navy"], (0.0, -13.4, Z_D3 + 1.35), (3.0, 0.45, 2.7), 0.0)
    add_box(bms_col["Accent_Crimson"], (0.0, -13.16, Z_D3 + 1.25), (2.2, 0.08, 2.4), 0.0)
    stations.append({"id": "boarding_airlock", "label": "BOARDING AIRLOCK\n[E] Disembark to Station", "pos": to_godot(0.0, -12.1, Z_D3 + 1.1), "radius": 2.6})
    stations.append({"id": "cargo_manifest", "label": "CARGO MANIFEST\n[E] Inspect Hold", "pos": to_godot(-3.6, -8.2, Z_D3 + 1.0), "radius": 2.2})
    add_console(bms_col["Furniture_Walnut"], bms_col["Furniture_Metal"], bms_vis["VIS_ScreenAmber"], bms_col["Trim_Brass"], (-4.2, -8.2, Z_D3), -90.0, width=1.6)

    # -- Deck 3 Starboard (90 deg): Hydroponics Alcove --
    for hy in (-2.4, 0.0, 2.4):
        add_box(bms_col["Wall_Travertine"], (10.2, hy, Z_D3 + 0.48), (1.3, 1.9, 0.96), 0.0)
        add_box(bms_col["Planter_Leaves"], (10.2, hy, Z_D3 + 1.08), (1.1, 1.7, 0.36), 0.0)
        add_box(bms_vis["VIS_LampGlow"], (10.2, hy, Z_D3 + 2.35), (0.7, 1.6, 0.06), 0.0)
        add_cylinder(bms_col["Trim_Brass"], (10.2, hy, Z_D3 + 2.82), 0.025, 0.92, segs=8)

    # -- Deck 3 Port (-90 deg): EVA & Armory Lockers --
    for ly in (-3.0, -1.5, 0.0, 1.5, 3.0):
        add_box(bms_col["Ribs_Navy"], (-11.2, ly, Z_D3 + 1.15), (0.85, 1.15, 2.3), 0.0)
        add_box(bms_col["Accent_Cobalt"], (-10.76, ly, Z_D3 + 1.15), (0.04, 0.96, 2.0), 0.0)

    add_light(1, 0.0, 9.5, Z_D3 + 2.9, (0.76, 0.90, 1.0), 1.6, 13.0)
    add_light(1, 0.0, -9.8, Z_D3 + 2.9, (1.0, 0.88, 0.72), 1.5, 14.0)
    add_light(1, 9.8, 0.0, Z_D3 + 2.8, (0.88, 1.0, 0.86), 1.3, 11.0)
    add_light(1, -9.8, 0.0, Z_D3 + 2.8, (0.84, 0.90, 1.0), 1.2, 11.0)

    # =========================================================================
    # DECK 2 (Z = 3.6 m) — HABITATION: OBSERVATION LOUNGE, 4 CREW CABINS, MED-BAY
    # =========================================================================
    # Floor slab (leave stairwell opening 40..138 deg at R=1.9..3.5 open for Deck 3->2 stairs!)
    add_annulus_sector(bms_col["Floor_Slate"], R_HUB_OUTER, R_SAUCER, Z_D2 - SLAB_H, Z_D2, 0.0, 360.0, segs=64)
    add_annulus_sector(bms_col["Floor_Slate"], R_HUB_INNER, R_HUB_OUTER, Z_D2 - SLAB_H, Z_D2, 138.0, 400.0, segs=40)
    # Protective walnut + brass balustrade around the Deck 3->2 stair well & core oculus
    add_annulus_sector(bms_col["Furniture_Walnut"], R_HUB_OUTER - 0.14, R_HUB_OUTER, Z_D2, Z_D2 + 0.96, 40.0, 138.0, segs=16)
    add_annulus_sector(bms_col["Trim_Brass"], R_HUB_OUTER - 0.16, R_HUB_OUTER + 0.02, Z_D2 + 0.96, Z_D2 + 1.02, 40.0, 138.0, segs=16)
    # Woven indigo & terracotta curved carpet runner seated on the floor
    add_annulus_sector(bms_vis["VIS_RugIndigo"], R_HUB_OUTER + 0.35, R_RING_OUTER - 0.35, Z_D2 + 0.008, Z_D2 + 0.024, 0.0, 360.0, segs=48)
    add_annulus_sector(bms_vis["VIS_RugTerra"], R_HUB_OUTER + 0.52, R_HUB_OUTER + 0.66, Z_D2 + 0.026, Z_D2 + 0.036, 0.0, 360.0, segs=48)
    add_annulus_sector(bms_vis["VIS_RugTerra"], R_RING_OUTER - 0.66, R_RING_OUTER - 0.52, Z_D2 + 0.026, Z_D2 + 0.036, 0.0, 360.0, segs=48)

    # Deck 2 Ceiling acoustic soffit (sits 2 cm below Deck 1 floor slab underside)
    add_annulus_sector(bms_vis["VIS_Ceiling"], R_HUB_OUTER, R_SAUCER - 0.34, Z_D2 + CLEAR_H - 0.06, Z_D2 + CLEAR_H - 0.02, 0.0, 360.0, segs=64)
    add_annulus_sector(bms_vis["VIS_Ceiling"], R_HUB_INNER + 0.02, R_HUB_OUTER, Z_D2 + CLEAR_H - 0.06, Z_D2 + CLEAR_H - 0.02, -40.0, 222.0, segs=40)

    # Outer saucer panoramic hull windows around ALL of Deck 2 (lounge + cabins + med-bay!)
    add_hull_window_bay(bms_col["Wall_Travertine"], bms_col["Ribs_Navy"], bms_vis["VIS_ViewportSky"], R_SAUCER, Z_D2, CLEAR_H, -55.0, 55.0, sill_h=0.68, head_h=2.78, mullion_step_deg=11.0)
    add_hull_window_bay(bms_col["Wall_Travertine"], bms_col["Ribs_Navy"], bms_vis["VIS_ViewportSky"], R_SAUCER, Z_D2, CLEAR_H, 55.0, 155.0, sill_h=0.88, head_h=2.55, mullion_step_deg=16.6)
    add_hull_window_bay(bms_col["Wall_OffWhite"], bms_col["Ribs_Navy"], bms_vis["VIS_ViewportSky"], R_SAUCER, Z_D2, CLEAR_H, 155.0, 205.0, sill_h=0.95, head_h=2.55, mullion_step_deg=16.6)
    add_hull_window_bay(bms_col["Wall_Travertine"], bms_col["Ribs_Navy"], bms_vis["VIS_ViewportSky"], R_SAUCER, Z_D2, CLEAR_H, 205.0, 305.0, sill_h=0.88, head_h=2.55, mullion_step_deg=16.6)

    # Concentric ring wall separating ring corridor from Lounge, 4 Crew Cabins, and Med-Bay
    # Forward Lounge (-55..55 deg): wide open twin archways at -22 deg and +22 deg
    add_curved_wall_with_door(bms_col["Wall_Travertine"], bms_col["Trim_Brass"], R_RING_OUTER, 0.24, Z_D2, CLEAR_H, -55.0, 0.0, door_deg=-24.0, door_w_m=2.6)
    add_curved_wall_with_door(bms_col["Wall_Travertine"], bms_col["Trim_Brass"], R_RING_OUTER, 0.24, Z_D2, CLEAR_H, 0.0, 55.0, door_deg=24.0, door_w_m=2.6)
    # 4 Crew Cabins: Stbd Fwd (55..105), Stbd Aft (105..155), Port Aft (205..255), Port Fwd (255..305)
    cabin_arcs = [(55.0, 105.0, 80.0, "CABIN_STBD_1"), (105.0, 155.0, 130.0, "CABIN_STBD_2"),
                  (205.0, 255.0, 230.0, "CABIN_PORT_2"), (255.0, 305.0, 280.0, "CABIN_PORT_1")]
    for a0, a1, door_a, _cname in cabin_arcs:
        add_curved_wall_with_door(bms_col["Wall_Travertine"], bms_col["Trim_Brass"], R_RING_OUTER, 0.24, Z_D2, CLEAR_H, a0, a1, door_deg=door_a, door_w_m=1.8)
    # Aft Med-Bay (155..205 deg)
    add_curved_wall_with_door(bms_col["Wall_OffWhite"], bms_col["Trim_Brass"], R_RING_OUTER, 0.24, Z_D2, CLEAR_H, 155.0, 205.0, door_deg=180.0, door_w_m=2.4)

    # Radial walls dividing Lounge, 4 Crew Cabins, and Med-Bay
    for deg in (55.0, 105.0, 155.0, 205.0, 255.0, 305.0):
        add_radial_wall(bms_col["Wall_Travertine"], deg, R_RING_OUTER, R_SAUCER - 0.3, Z_D2, Z_D2 + CLEAR_H, thickness=0.24)

    # Overhead curved ribs + warm cove lights on Deck 2
    for k in range(16):
        add_curved_rib_frame(bms_col["Ribs_Navy"], bms_vis["VIS_CoveGlow"], R_HUB_OUTER, R_RING_OUTER, Z_D2, CLEAR_H, k * 22.5)

    # -- Deck 2 Forward: Panoramic Observation Lounge & Galley --
    # Deep curved walnut window seat along the panoramic hull window (-50..50 deg)
    add_annulus_sector(bms_col["Furniture_Walnut"], R_SAUCER - 1.15, R_SAUCER - 0.32, Z_D2, Z_D2 + 0.44, -52.0, 52.0, segs=24)
    add_annulus_sector(bms_col["Seat_LeatherTan"], R_SAUCER - 1.12, R_SAUCER - 0.36, Z_D2 + 0.44, Z_D2 + 0.56, -51.0, 51.0, segs=24)
    # Curved terracotta lounge area rug + low walnut Mahjong / briefing table at (0, 10.2)
    add_annulus_sector(bms_vis["VIS_RugTerra"], 7.8, 12.2, Z_D2 + 0.01, Z_D2 + 0.024, -36.0, 36.0, segs=18)
    add_box(bms_col["Furniture_Walnut"], (0.0, 10.2, Z_D2 + 0.56), (2.2, 2.2, 0.08), 0.0)
    add_box(bms_col["Accent_Emerald"], (0.0, 10.2, Z_D2 + 0.61), (1.7, 1.7, 0.03), 0.0)
    add_cylinder(bms_col["Trim_Brass"], (0.0, 10.2, Z_D2 + 0.28), 0.42, 0.56, segs=14)
    # Warm pendant light over the lounge table
    add_cylinder(bms_col["Trim_Brass"], (0.0, 10.2, Z_D2 + 2.75), 0.55, 0.14, segs=16)
    add_cylinder(bms_vis["VIS_LampGlow"], (0.0, 10.2, Z_D2 + 2.66), 0.46, 0.06, segs=16)
    # 4 lounge chairs around the table
    for lx, ly, lrot in [(0.0, 8.6, 0.0), (0.0, 11.8, 180.0), (-1.65, 10.2, -90.0), (1.65, 10.2, 90.0)]:
        add_chair(bms_col["Seat_LeatherTan"], bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], (lx, ly, Z_D2), lrot, scale=0.92)
    # Curved Galley / Espresso Bar tucked along the inner Lounge arc (R = 6.7..7.5, -16..16 deg)
    add_annulus_sector(bms_col["Furniture_Walnut"], 6.7, 7.45, Z_D2, Z_D2 + 1.02, -16.0, 16.0, segs=10)
    add_annulus_sector(bms_col["Wall_Travertine"], 6.65, 7.52, Z_D2 + 1.02, Z_D2 + 1.08, -16.5, 16.5, segs=10)
    stations.append({"id": "ops_table", "label": "LOUNGE OPS TABLE\n[E] Contracts & Crew Roster", "pos": to_godot(0.0, 10.2, Z_D2 + 0.9), "radius": 2.6})
    crew_slots.append({"role": "lounge_offduty_1", "deck": 2, "pos": to_godot(-1.65, 10.2, Z_D2), "rot_y": -90.0})
    crew_slots.append({"role": "lounge_offduty_2", "deck": 2, "pos": to_godot(1.65, 10.2, Z_D2), "rot_y": 90.0})

    # -- Deck 2 Wedge Crew Cabins (4 furnished quarters!) --
    for idx, (a0, a1, door_a, cname) in enumerate(cabin_arcs):
        mid_a = 0.5 * (a0 + a1)
        # Bunk against the forward/aft radial wall at R = 10.6
        bunk_a = a0 + 13.0
        bx, by = polar(10.6, bunk_a)
        add_crew_bunk(bms_col["Furniture_Walnut"], bms_col["Bed_Cream"], bms_col["Bed_Indigo"], bms_vis["VIS_LampGlow"], (bx, by, Z_D2), -bunk_a)
        # Desk + chair under the outer hull window at R = 12.2
        desk_a = a1 - 15.0
        dx, dy = polar(12.0, desk_a)
        add_console(bms_col["Furniture_Walnut"], bms_col["Furniture_Metal"], bms_vis["VIS_ScreenAmber"], bms_col["Trim_Brass"], (dx, dy, Z_D2), -desk_a, width=1.45)
        cx_s, cy_s = polar(10.9, desk_a)
        add_chair(bms_col["Seat_LeatherNavy"], bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], (cx_s, cy_s, Z_D2), -desk_a, scale=0.88)
        # Wardrobe cabinet near the inner door corner
        wx, wy = polar(7.6, a1 - 9.0)
        add_box(bms_col["Furniture_Walnut"], (wx, wy, Z_D2 + 1.1), (0.65, 1.15, 2.2), rot_z_deg=-a1)
        # Warm ceiling light per cabin
        lx, ly = polar(10.2, mid_a)
        add_light(2, lx, ly, Z_D2 + 2.85, (1.0, 0.86, 0.68), 1.15, 9.5)
        crew_slots.append({"role": f"crew_cabin_{idx + 1}", "cabin": cname, "deck": 2, "pos": to_godot(cx_s, cy_s, Z_D2), "rot_y": round(desk_a, 1)})

    # -- Deck 2 Aft (155..205 deg): Med-Bay Alcove --
    add_box(bms_col["Wall_OffWhite"], (0.0, -10.5, Z_D2 + 0.45), (1.1, 2.2, 0.90), 0.0)
    add_box(bms_col["Accent_Emerald"], (0.0, -10.5, Z_D2 + 0.94), (0.98, 2.06, 0.10), 0.0)
    add_console(bms_col["Wall_OffWhite"], bms_col["Accent_Emerald"], bms_vis["VIS_ScreenCyan"], bms_col["Trim_Brass"], (2.2, -10.4, Z_D2), 90.0, width=1.5)
    stations.append({"id": "medbay", "label": "MED-BAY BIOBED\n[E] Medical & Stasis", "pos": to_godot(0.0, -9.2, Z_D2 + 1.0), "radius": 2.4})
    crew_slots.append({"role": "medical_officer", "deck": 2, "pos": to_godot(1.3, -10.4, Z_D2), "rot_y": -90.0})

    add_light(2, 0.0, 10.2, Z_D2 + 2.9, (1.0, 0.88, 0.70), 1.65, 14.0)
    add_light(2, 0.0, -10.2, Z_D2 + 2.9, (0.86, 0.98, 0.94), 1.4, 11.0)

    # =========================================================================
    # DECK 1 (Z = 7.2 m, R = 8.8 m) — COMMAND BRIDGE & CAPTAIN'S READY CABIN
    # =========================================================================
    # Solid circular bridge deck (leave port stairwell opening -138..-40 deg at R=1.9..3.5 open!)
    add_annulus_sector(bms_col["Floor_Slate"], R_HUB_OUTER, R_BRIDGE, Z_D1 - SLAB_H, Z_D1, 0.0, 360.0, segs=56)
    add_annulus_sector(bms_col["Floor_Slate"], R_HUB_INNER, R_HUB_OUTER, Z_D1 - SLAB_H, Z_D1, -40.0, 222.0, segs=40)
    # Center fill over core oculus (solid brass-inlaid bridge floor dais)
    add_cylinder(bms_col["Floor_Slate"], (0.0, 0.0, Z_D1 - SLAB_H * 0.5), R_HUB_INNER + 0.05, SLAB_H, segs=32)
    # Protective walnut + brass balustrade around the Deck 2->1 stair opening on port side
    add_annulus_sector(bms_col["Furniture_Walnut"], R_HUB_OUTER - 0.14, R_HUB_OUTER, Z_D1, Z_D1 + 0.96, -138.0, -40.0, segs=16)
    add_annulus_sector(bms_col["Trim_Brass"], R_HUB_OUTER - 0.16, R_HUB_OUTER + 0.02, Z_D1 + 0.96, Z_D1 + 1.02, -138.0, -40.0, segs=16)

    # Bridge dome ceiling + glowing circular overhead skylight cove ring
    add_annulus_sector(bms_vis["VIS_Ceiling"], 0.01, R_BRIDGE, Z_D1 + CLEAR_H, Z_D1 + DECK_H, 0.0, 360.0, segs=56)
    add_annulus_sector(bms_vis["VIS_CoveGlow"], 4.6, 5.0, Z_D1 + CLEAR_H - 0.08, Z_D1 + CLEAR_H, -85.0, 85.0, segs=24)

    # Outer dome hull: Wide panoramic forward bridge viewport (-68..+68 deg) + aft Captain's Study window (150..210 deg)
    add_hull_window_bay(bms_col["Ribs_Navy"], bms_col["Furniture_Metal"], bms_vis["VIS_ViewportSky"], R_BRIDGE, Z_D1, CLEAR_H, -68.0, 68.0, sill_h=0.78, head_h=2.72, mullion_step_deg=17.0)
    add_annulus_sector(bms_col["Wall_Travertine"], R_BRIDGE - 0.34, R_BRIDGE, Z_D1, Z_D1 + CLEAR_H, 68.0, 150.0, segs=14)
    add_hull_window_bay(bms_col["Wall_Travertine"], bms_col["Ribs_Navy"], bms_vis["VIS_ViewportSky"], R_BRIDGE, Z_D1, CLEAR_H, 150.0, 210.0, sill_h=0.82, head_h=2.58, mullion_step_deg=15.0)
    add_annulus_sector(bms_col["Wall_Travertine"], R_BRIDGE - 0.34, R_BRIDGE, Z_D1, Z_D1 + CLEAR_H, 210.0, 292.0, segs=14)

    # Radial overhead bridge ribs
    for deg in (-60.0, -30.0, 0.0, 30.0, 60.0, 120.0, 180.0, 240.0):
        add_curved_rib_frame(bms_col["Ribs_Navy"], bms_vis["VIS_CoveGlow"], 2.0, R_BRIDGE - 0.3, Z_D1, CLEAR_H, deg)

    # Partition separating Bridge from Aft Captain's Ready Cabin (along Y = -3.8 m, with central 2.2 m doorway)
    add_box(bms_col["Wall_Travertine"], (-4.5, -3.8, Z_D1 + CLEAR_H * 0.5), (6.6, 0.24, CLEAR_H), 0.0)
    add_box(bms_col["Wall_Travertine"], (4.5, -3.8, Z_D1 + CLEAR_H * 0.5), (6.6, 0.24, CLEAR_H), 0.0)
    add_box(bms_col["Wall_Travertine"], (0.0, -3.8, Z_D1 + 2.9), (2.4, 0.24, CLEAR_H - 2.48), 0.0)
    add_box(bms_col["Trim_Brass"], (0.0, -3.8, Z_D1 + 2.46), (2.5, 0.30, 0.08), 0.0)

    # -- Bridge Furniture: Elevated Command Dais + Captain's Chair + 3 Crew Consoles --
    # Raised walnut-edged circular command dais at (0.0, 2.2) (Z + 0.16 m)
    add_cylinder(bms_col["Trim_Brass"], (0.0, 2.2, Z_D1 + 0.08), 1.92, 0.16, segs=32)
    add_cylinder(bms_col["Floor_Slate"], (0.0, 2.2, Z_D1 + 0.09), 1.84, 0.16, segs=32)
    # Bridge indigo carpet inlay
    add_annulus_sector(bms_vis["VIS_RugIndigo"], 2.1, 7.6, Z_D1 + 0.01, Z_D1 + 0.022, -62.0, 62.0, segs=24)
    # Captain's Chair (facing forward +Y, hero scale 1.12)
    add_chair(bms_col["Seat_LeatherNavy"], bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], (0.0, 2.2, Z_D1 + 0.16), 0.0, scale=1.12)
    # Forward Helm Console (center-front, cobalt trim)
    add_console(bms_col["Furniture_Walnut"], bms_col["Accent_Cobalt"], bms_vis["VIS_ScreenCyan"], bms_col["Trim_Brass"], (0.0, 5.6, Z_D1), 0.0, width=2.4)
    add_chair(bms_col["Seat_LeatherNavy"], bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], (0.0, 4.45, Z_D1), 0.0, scale=0.95)
    # Port Tactical / Sensors Console (crimson trim)
    add_console(bms_col["Furniture_Walnut"], bms_col["Accent_Crimson"], bms_vis["VIS_ScreenAmber"], bms_col["Trim_Brass"], (-4.3, 4.1, Z_D1), 36.0, width=2.1)
    add_chair(bms_col["Seat_LeatherNavy"], bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], (-3.55, 3.2, Z_D1), 36.0, scale=0.92)
    # Starboard Comms / Ops Console (emerald trim)
    add_console(bms_col["Furniture_Walnut"], bms_col["Accent_Emerald"], bms_vis["VIS_ScreenCyan"], bms_col["Trim_Brass"], (4.3, 4.1, Z_D1), -36.0, width=2.1)
    add_chair(bms_col["Seat_LeatherNavy"], bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], (3.55, 3.2, Z_D1), -36.0, scale=0.92)

    stations.append({"id": "captain_chair", "label": "CAPTAIN'S CHAIR\n[E] Take the Helm", "pos": to_godot(0.0, 2.2, Z_D1 + 1.05), "radius": 2.1})
    crew_slots.append({"role": "helm_officer", "deck": 3, "pos": to_godot(0.0, 4.45, Z_D1), "rot_y": 0.0})
    crew_slots.append({"role": "tactical_officer", "deck": 3, "pos": to_godot(-3.55, 3.2, Z_D1), "rot_y": -36.0})
    crew_slots.append({"role": "comms_officer", "deck": 3, "pos": to_godot(3.55, 3.2, Z_D1), "rot_y": 36.0})

    # -- Deck 1 Aft: Captain's Ready Cabin & Study --
    add_box(bms_vis["VIS_RugTerra"], (0.0, -6.1, Z_D1 + 0.015), (4.6, 3.2, 0.02), 0.0)
    add_console(bms_col["Furniture_Walnut"], bms_col["Furniture_Metal"], bms_vis["VIS_ScreenAmber"], bms_col["Trim_Brass"], (0.0, -6.4, Z_D1), 180.0, width=2.2)
    add_chair(bms_col["Seat_LeatherTan"], bms_col["Furniture_Walnut"], bms_col["Trim_Brass"], (0.0, -5.2, Z_D1), 180.0, scale=1.0)
    add_crew_bunk(bms_col["Furniture_Walnut"], bms_col["Bed_Cream"], bms_col["Bed_Indigo"], bms_vis["VIS_LampGlow"], (-3.4, -5.8, Z_D1), -25.0)
    # Bookshelf credenza on starboard side
    add_box(bms_col["Furniture_Walnut"], (3.4, -5.6, Z_D1 + 0.95), (0.55, 2.4, 1.9), 20.0)
    stations.append({"id": "captain_desk", "label": "CAPTAIN'S STUDY DESK\n[E] Ship Log & Codex", "pos": to_godot(0.0, -5.8, Z_D1 + 1.0), "radius": 2.2})

    add_light(3, 0.0, 3.8, Z_D1 + 2.9, (0.86, 0.93, 1.0), 1.6, 13.0)
    add_light(3, 0.0, -6.0, Z_D1 + 2.8, (1.0, 0.86, 0.66), 1.35, 10.0)

    # =========================================================================
    # COMMIT ALL BMESHES TO OBJECTS
    # =========================================================================
    created_objs: list[bpy.types.Object] = []
    for name, bm in bms_col.items():
        if len(bm.verts) > 0:
            created_objs.append(new_mesh_obj(name, bm, mat_for_col[name], col))
        else:
            bm.free()
    for name, bm in bms_vis.items():
        if len(bm.verts) > 0:
            created_objs.append(new_mesh_obj(name, bm, mat_for_vis[name], col))
        else:
            bm.free()

    # Ensure output dir exists & save .blend + export .glb
    os.makedirs(OUT_DIR, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)

    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_normals=True,
        export_texcoords=True,
    )

    # =========================================================================
    # WRITE INTERIOR METADATA JSON (Godot TNGShipInteriorScene contract)
    # =========================================================================
    # Note: In Godot TNGShipInteriorScene, deck numbers 1..deck_count index bottom-to-top
    # (deck 1 = Z=0.0, deck 2 = Z=3.6, deck 3 = Z=7.2).
    meta = {
        "ship_name": "GEMINI-CLASS CORVETTE",
        "registry": "CS-04",
        "orientation": "saucer_concentric_3deck",
        "deck_count": 3,
        "deck_height_m": DECK_H,
        "deck_numbers_from_top": True,
        "bridge_deck": 3,
        "default_boarding_deck": 1,
        "deck_titles": {
            "3": "DECK 01: COMMAND BRIDGE & CAPTAIN'S STUDY",
            "2": "DECK 02: OBSERVATION LOUNGE, CREW CABINS & MED-BAY",
            "1": "DECK 03: ENGINEERING, CARGO BAY & AIRLOCK",
        },
        "deck_spawns": {
            "3": to_godot(0.0, -0.4, Z_D1 + 0.15),
            "2": to_godot(0.0, 4.8, Z_D2 + 0.15),
            "1": to_godot(0.0, -4.8, Z_D3 + 0.15),
        },
        "deck_hull_y": [1.4, 0.2, -1.0],
        "deck_anchor": [[0.0, 0.0, 1.4], [0.0, 0.0, 0.2], [0.0, 0.0, -1.0]],
        "airlock_spawn": to_godot(0.0, -11.4, Z_D3 + 0.15),
        "warp_core_pos": to_godot(0.0, 0.0, Z_D3 + 3.4),
        "turbolift_box": {
            "x_min_m": -1.1,
            "x_max_m": 1.1,
            "z_min_m": 1.75,   # Godot +Z = Blender -Y (aft of hub)
            "z_max_m": 3.55,
            "y_min_m": Z_D3,
            "y_max_m": Z_D1 + CLEAR_H,
        },
        "turbolift_boxes": [
            {
                "x_min_m": -1.1,
                "x_max_m": 1.1,
                "z_min_m": 1.75,
                "z_max_m": 3.55,
                "y_min_m": Z_D3,
                "y_max_m": Z_D1 + CLEAR_H,
            }
        ],
        "bridge_anchor": {
            "bridge_deck": 3,
            "eye": to_godot(0.0, 2.2, Z_D1 + 1.55),
            "stand_pos": to_godot(0.0, 0.6, Z_D1 + 0.15),
            "screen_pos": to_godot(0.0, 8.2, Z_D1 + 1.8),
            "radar_pos": to_godot(0.0, 4.9, Z_D1 + 1.1),
            "starmap_pos": to_godot(0.0, 3.6, Z_D1 + 1.1),
            "faces": [0.0, 0.0, -1.0],
        },
        "stations": stations,
        "crew_slots": crew_slots,
        "sliding_doors": [],
        "lights": lights,
        "room_basis": "saucer_3deck",
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    }
    os.makedirs(os.path.dirname(OUT_META), exist_ok=True)
    with open(OUT_META, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    total_tris = sum(len(o.data.polygons) * 2 for o in created_objs)
    print(f"BUILT_OK objects={len(created_objs)} materials={len(mats)} est_tris={total_tris}")
    print(f"  BLEND: {OUT_BLEND}")
    print(f"  GLB:   {OUT_GLB} ({os.path.getsize(OUT_GLB)} bytes)")
    print(f"  META:  {OUT_META} ({len(stations)} stations, {len(crew_slots)} crew_slots, {len(lights)} lights)")


if __name__ == "__main__":
    build_interior()
