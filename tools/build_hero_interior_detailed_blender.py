#!/usr/bin/env python3
"""
Detailed Bespoke 3-Deck Hero Ship Interior (Gemini-Class CS-04).

Conforms to the arched/sloped hull cross-section of the Gemini Corvette:
- Deep arched dark-navy structural hull ribs + vaulted warm wood-veneer ceilings
- Recessed warm-amber indirect cove uplighting + exposed overhead ducts, steel conduits & copper pipes
- Bespoke procedural 2D textures packed into the GLB (walnut grain, vaulted wood, studded rubber deck,
  woven terracotta/indigo runner rug, JET ORBITAL telemetry screens, backlit signage, Mahjong table)
- Deck 2 Hero Living & Ops Hall: Port sloped window seat with pillows, sunken curved L-banquette
  Mahjong lounge, glass-mullioned glowing Reactor Core vista, Starboard walnut credenza with
  tangerine/sage mushroom lamps & shoji lantern, padded bench, dual-tier JET ORBITAL consoles,
  and 4 furnished Crew Cabins.
- Deck 1 Upper Command Bridge Dome (10 m envelope) + Captain's Study.
- Deck 3 Lower Engineering, Cargo Hold, Hydroponics & Boarding Airlock.

Coordinate convention:
  Blender: +X starboard, +Y nose (forward), +Z up.
  glTF (export_yup=True) -> Godot: +X starboard, +Y up, -Z nose (forward).

Outputs:
  assets/models/interiors/gemini_saucer_3deck.blend
  assets/models/interiors/gemini_saucer_3deck.glb
  data/deckplans/gemini_saucer_interior_meta.json
"""

from __future__ import annotations

import datetime
import json
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
TEX_DIR = os.path.join(PROJECT, "assets/textures/interior_hero")
OUT_DIR = os.path.join(PROJECT, "assets/models/interiors")
OUT_BLEND = os.path.join(OUT_DIR, "gemini_saucer_3deck.blend")
OUT_GLB = os.path.join(OUT_DIR, "gemini_saucer_3deck.glb")
OUT_META = os.path.join(PROJECT, "data/deckplans/gemini_saucer_interior_meta.json")

DECK_H = 3.6
SLAB_H = 0.24
CLEAR_H = DECK_H - SLAB_H  # 3.36 m

Z_D3 = 0.0
Z_D2 = DECK_H
Z_D1 = DECK_H * 2.0


def to_godot(x: float, y: float, z: float) -> list[float]:
    return [round(x, 3), round(z, 3), round(-y, 3)]


# --------------------------------------------------------------------------- Materials (with real 2D textures!)
def load_image(filename: str) -> bpy.types.Image:
    path = os.path.join(TEX_DIR, filename)
    img = bpy.data.images.load(path, check_existing=True)
    img.pack()
    return img


def make_mat(
    name: str,
    color: tuple[float, float, float] = (0.8, 0.8, 0.8),
    roughness: float = 0.88,
    metallic: float = 0.0,
    specular: float = 0.18,
    tex_file: str | None = None,
    emission_color: tuple[float, float, float] | None = None,
    emission_strength: float = 0.0,
    emission_from_tex: bool = False,
    alpha: float = 1.0,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = specular
    if tex_file:
        tex_node = nt.nodes.new("ShaderNodeTexImage")
        tex_node.image = load_image(tex_file)
        nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Base Color"])
        if emission_from_tex and emission_strength > 0.0:
            nt.links.new(tex_node.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    else:
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        if emission_color is not None and emission_strength > 0.0:
            bsdf.inputs["Emission Color"].default_value = (*emission_color, 1.0)
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    if alpha < 0.999:
        bsdf.inputs["Alpha"].default_value = alpha
        if hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
    return mat


def build_materials() -> dict[str, bpy.types.Material]:
    return {
        # Matte Screaming Brain Studios photo-textured architectural surfaces (zero plastic shine!)
        "navy_rib": make_mat("M_Hero_NavyRib", roughness=0.86, metallic=0.12, specular=0.18, tex_file="T_NavyMetal.png"),
        "duct_steel": make_mat("M_Hero_DuctSteel", roughness=0.82, metallic=0.18, specular=0.22, tex_file="T_NavyMetal.png"),
        "pipe_chrome": make_mat("M_Hero_PipeChrome", (0.50, 0.54, 0.58), roughness=0.58, metallic=0.55, specular=0.32),
        "pipe_copper": make_mat("M_Hero_PipeCopper", (0.66, 0.38, 0.22), roughness=0.60, metallic=0.45, specular=0.30),
        "brass": make_mat("M_Hero_Brass", (0.72, 0.54, 0.24), roughness=0.58, metallic=0.50, specular=0.30),
        "walnut": make_mat("M_Hero_Walnut", roughness=0.84, metallic=0.0, specular=0.16, tex_file="T_WalnutWood.png"),
        "vault_wood": make_mat("M_Hero_VaultWood", roughness=0.88, metallic=0.0, specular=0.12, tex_file="T_VaultWood.png"),
        "rubber_deck": make_mat("M_Hero_RubberDeck", roughness=0.90, metallic=0.05, specular=0.14, tex_file="T_RubberDeck.png"),
        "runner_rug": make_mat("M_Hero_RunnerRug", roughness=0.96, metallic=0.0, specular=0.08, tex_file="T_RunnerRug.png"),
        "mahjong_top": make_mat("M_Hero_MahjongTop", roughness=0.88, metallic=0.0, specular=0.12, tex_file="T_MahjongTop.png"),
        "plaster_warm": make_mat("M_Hero_PlasterWarm", roughness=0.92, metallic=0.0, specular=0.10, tex_file="T_PlasterWall.png"),
        "cushion_oat": make_mat("M_Hero_CushionOat", roughness=0.95, metallic=0.0, specular=0.08, tex_file="T_FabricOat.png"),
        "cushion_tan": make_mat("M_Hero_CushionTan", (0.48, 0.30, 0.18), roughness=0.84, metallic=0.0, specular=0.14),
        "pillow_rust": make_mat("M_Hero_PillowRust", (0.54, 0.24, 0.16), roughness=0.95, metallic=0.0, specular=0.08),
        "pillow_sage": make_mat("M_Hero_PillowSage", (0.38, 0.46, 0.40), roughness=0.95, metallic=0.0, specular=0.08),
        "leather_navy": make_mat("M_Hero_LeatherNavy", (0.10, 0.14, 0.21), roughness=0.78, metallic=0.0, specular=0.16),
        "bed_cream": make_mat("M_Hero_BedCream", roughness=0.95, metallic=0.0, specular=0.08, tex_file="T_FabricOat.png"),
        "bed_indigo": make_mat("M_Hero_BedIndigo", (0.14, 0.20, 0.32), roughness=0.95, metallic=0.0, specular=0.08),
        "cobalt": make_mat("M_Hero_Cobalt", (0.14, 0.32, 0.56), roughness=0.82, metallic=0.08, specular=0.16),
        "crimson": make_mat("M_Hero_Crimson", (0.54, 0.15, 0.16), roughness=0.82, metallic=0.08, specular=0.16),
        "emerald": make_mat("M_Hero_Emerald", (0.11, 0.36, 0.24), roughness=0.82, metallic=0.05, specular=0.16),
        "hazard": make_mat("M_Hero_Hazard", (0.76, 0.52, 0.14), roughness=0.86, metallic=0.05, specular=0.14),
        "ceramic_white": make_mat("M_Hero_Ceramic", (0.86, 0.84, 0.80), roughness=0.52, metallic=0.0, specular=0.25),
        "plant_leaf": make_mat("M_Hero_Plant", (0.16, 0.40, 0.20), roughness=0.88, metallic=0.0, specular=0.10),
        # Signature emissives & matte-tinted glass
        "cove_warm": make_mat("M_Hero_CoveWarm", (1.0, 0.80, 0.50), roughness=0.5, specular=0.1, emission_color=(1.0, 0.76, 0.42), emission_strength=2.8),
        "lamp_orange": make_mat("M_Hero_LampOrange", (0.94, 0.36, 0.12), roughness=0.55, specular=0.18, emission_color=(1.0, 0.44, 0.12), emission_strength=2.4),
        "lamp_green": make_mat("M_Hero_LampGreen", (0.34, 0.76, 0.36), roughness=0.55, specular=0.18, emission_color=(0.40, 0.86, 0.42), emission_strength=2.0),
        "shoji_paper": make_mat("M_Hero_ShojiPaper", (1.0, 0.90, 0.72), roughness=0.85, specular=0.08, emission_color=(1.0, 0.84, 0.56), emission_strength=2.2),
        "screen_tex": make_mat("M_Hero_ScreenTex", roughness=0.45, specular=0.18, tex_file="T_ConsoleScreen.png", emission_from_tex=True, emission_strength=1.8),
        "sign_orbital": make_mat("M_Hero_SignOrbital", roughness=0.65, specular=0.10, tex_file="T_SignageOrbital.png", emission_from_tex=True, emission_strength=0.95),
        "sign_exit": make_mat("M_Hero_SignExit", roughness=0.65, specular=0.10, tex_file="T_SignageExit.png", emission_from_tex=True, emission_strength=0.95),
        "core_cyan": make_mat("M_Hero_CoreCyan", (0.28, 0.86, 1.0), roughness=0.35, specular=0.15, emission_color=(0.30, 0.88, 1.0), emission_strength=4.2),
        "glass_clear": make_mat("M_Hero_Glass", (0.62, 0.82, 0.94), roughness=0.25, metallic=0.05, specular=0.25, alpha=0.18),
        "viewport_space": make_mat("M_Hero_ViewportSpace", (0.03, 0.06, 0.14), roughness=0.25, specular=0.18, emission_color=(0.06, 0.13, 0.28), emission_strength=0.50, alpha=0.38),
    }


# --------------------------------------------------------------------------- Geometry Primitives
def commit_bm(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, col: bpy.types.Collection, uv_scale: float = 0.45, smooth_angle_deg: float = 38.0) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        has_uv = any(loop[uv_layer].uv.length_squared > 1e-6 for loop in f.loops)
        if not has_uv:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for loop in f.loops:
                co = loop.vert.co
                if az >= ax and az >= ay:
                    loop[uv_layer].uv = (co.x * uv_scale, co.y * uv_scale)
                elif ax >= ay:
                    loop[uv_layer].uv = (co.y * uv_scale, co.z * uv_scale)
                else:
                    loop[uv_layer].uv = (co.x * uv_scale, co.z * uv_scale)
        # Smooth-shade curved/beveled surfaces while keeping crisp architectural creases
        f.smooth = True
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    # Mark sharp edges beyond smooth_angle_deg so flat panels stay crisp and bevels/curves look silky
    bm2 = bmesh.new()
    bm2.from_mesh(mesh)
    thresh = math.radians(smooth_angle_deg)
    for e in bm2.edges:
        if len(e.link_faces) == 2:
            ang = e.calc_face_angle(0.0)
            e.smooth = ang <= thresh
        else:
            e.smooth = False
    bm2.to_mesh(mesh)
    bm2.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    col.objects.link(obj)
    return obj


def add_box(bm: bmesh.types.BMesh, center: tuple[float, float, float], size: tuple[float, float, float], rot_z_deg: float = 0.0, rot_x_deg: float = 0.0, rot_y_deg: float = 0.0, bevel: float = 0.0, bevel_segs: int = 2) -> None:
    res = bmesh.ops.create_cube(bm, size=1.0)
    verts = res["verts"]
    # Scale first so bevel width is in real metres (uniform across X/Y/Z!)
    scale_m = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.transform(bm, matrix=scale_m, verts=verts)
    if bevel > 0.001:
        vset = set(verts)
        edges = [e for e in bm.edges if e.verts[0] in vset and e.verts[1] in vset]
        b_amt = min(bevel, min(size) * 0.42)
        b_res = bmesh.ops.bevel(bm, geom=edges, offset=b_amt, segments=bevel_segs, affect="EDGES", clamp_overlap=True)
        verts = [v for v in (vset | set(b_res["verts"])) if v.is_valid]
    xform = (
        Matrix.Translation(Vector(center))
        @ Matrix.Rotation(math.radians(rot_z_deg), 4, "Z")
        @ Matrix.Rotation(math.radians(rot_y_deg), 4, "Y")
        @ Matrix.Rotation(math.radians(rot_x_deg), 4, "X")
    )
    bmesh.ops.transform(bm, matrix=xform, verts=verts)


def add_quad_uv(
    bm: bmesh.types.BMesh,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    p2: tuple[float, float, float],
    p3: tuple[float, float, float],
    uv0: tuple[float, float] = (0.0, 0.0),
    uv1: tuple[float, float] = (1.0, 0.0),
    uv2: tuple[float, float] = (1.0, 1.0),
    uv3: tuple[float, float] = (0.0, 1.0),
) -> None:
    """Single UV-mapped quad (for crisp console screens, signs, Mahjong top, runner rugs)."""
    uv_layer = bm.loops.layers.uv.verify()
    vs = [bm.verts.new(p) for p in (p0, p1, p2, p3)]
    f = bm.faces.new(vs)
    for loop, uv in zip(f.loops, (uv0, uv1, uv2, uv3)):
        loop[uv_layer].uv = uv


def add_cyl(bm: bmesh.types.BMesh, center: tuple[float, float, float], radius: float, height: float, segs: int = 16, axis: str = "Z") -> None:
    rot = Matrix.Identity(4)
    if axis == "X":
        rot = Matrix.Rotation(math.radians(90.0), 4, "Y")
    elif axis == "Y":
        rot = Matrix.Rotation(math.radians(90.0), 4, "X")
    mat = Matrix.Translation(Vector(center)) @ rot
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=radius, radius2=radius, depth=height, matrix=mat)


def add_dome(bm: bmesh.types.BMesh, center: tuple[float, float, float], rx: float, ry: float, rz: float, segs: int = 14) -> None:
    """Half-sphere shade for iconic mid-century mushroom lamps."""
    res = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=8, radius=1.0)
    verts = res["verts"]
    for v in verts:
        if v.co.z < 0.0:
            v.co.z = 0.0
        v.co.x = v.co.x * rx + center[0]
        v.co.y = v.co.y * ry + center[1]
        v.co.z = v.co.z * rz + center[2]


# --------------------------------------------------------------------------- Smooth High-Poly Arched Hull Rib & Vault
def arch_profile(half_w: float, height: float) -> list[tuple[float, float]]:
    """
    Smooth 19-point arched starship hull cross-section:
    Sloped hull lower flanks curving seamlessly into a rounded vaulted ceiling!
    """
    pts: list[tuple[float, float]] = [
        (-half_w, 0.0),
        (-half_w * 0.96, height * 0.24),
        (-half_w * 0.80, height * 0.68),
    ]
    # Smooth 13-point elliptical arch across the vaulted ceiling (-w_shld..+w_shld)
    w_shld = half_w * 0.80
    z_shld = height * 0.68
    z_rise = height - z_shld
    for i in range(1, 13):
        t = i / 13.0
        ang = math.pi * (1.0 - t)  # pi -> 0
        x = w_shld * math.cos(ang)
        z = z_shld + z_rise * math.sin(ang)
        pts.append((x, z))
    pts.extend([
        (half_w * 0.80, height * 0.68),
        (half_w * 0.96, height * 0.24),
        (half_w, 0.0),
    ])
    return pts


def add_arched_rib(bm: bmesh.types.BMesh, y: float, z0: float, half_w: float, height: float, depth_y: float = 0.34, thick_in: float = 0.32) -> None:
    """Deep beveled smooth-arched dark-navy hull rib with stepped inner flange."""
    outer = arch_profile(half_w + 0.04, height + 0.06)
    inner = []
    for x, z in outer:
        v = Vector((-x, height * 0.32 - z))
        if v.length > 1e-4:
            v.normalize()
        inner.append((x + v.x * thick_in, max(0.0, z + v.y * thick_in)))

    y0 = y - depth_y * 0.5
    y1 = y + depth_y * 0.5
    n = len(outer)
    v_f_out = [bm.verts.new((x, y0, z0 + z)) for x, z in outer]
    v_b_out = [bm.verts.new((x, y1, z0 + z)) for x, z in outer]
    v_f_in = [bm.verts.new((x, y0, z0 + z)) for x, z in inner]
    v_b_in = [bm.verts.new((x, y1, z0 + z)) for x, z in inner]

    for i in range(n - 1):
        bm.faces.new((v_f_out[i], v_f_out[i + 1], v_f_in[i + 1], v_f_in[i]))
        bm.faces.new((v_b_out[i], v_b_in[i], v_b_in[i + 1], v_b_out[i + 1]))
        bm.faces.new((v_f_in[i], v_f_in[i + 1], v_b_in[i + 1], v_b_in[i]))
        bm.faces.new((v_f_out[i], v_b_out[i], v_b_out[i + 1], v_f_out[i + 1]))
    bm.faces.new((v_f_out[0], v_f_in[0], v_b_in[0], v_b_out[0]))
    bm.faces.new((v_f_out[-1], v_b_out[-1], v_b_in[-1], v_f_in[-1]))


def add_vault_shell(bm: bmesh.types.BMesh, y0: float, y1: float, z0: float, half_w: float, height: float, start_idx: int = 2, end_idx: int = 15) -> None:
    """Smoothly curved warm wood-veneer ceiling vault spanning cleanly between ribs."""
    pts = arch_profile(half_w + 0.02, height + 0.02)[start_idx:end_idx + 1]
    thick = 0.08
    v0_in = [bm.verts.new((x, y0, z0 + z)) for x, z in pts]
    v1_in = [bm.verts.new((x, y1, z0 + z)) for x, z in pts]
    v0_out = [bm.verts.new((x * 1.01, y0, z0 + z + thick)) for x, z in pts]
    v1_out = [bm.verts.new((x * 1.01, y1, z0 + z + thick)) for x, z in pts]
    for i in range(len(pts) - 1):
        bm.faces.new((v0_in[i], v1_in[i], v1_in[i + 1], v0_in[i + 1]))
        bm.faces.new((v0_out[i], v0_out[i + 1], v1_out[i + 1], v1_out[i]))


def add_sloped_window_bay(
    bm_rib: bmesh.types.BMesh,
    bm_wood: bmesh.types.BMesh,
    bm_glass: bmesh.types.BMesh,
    bm_cushion: bmesh.types.BMesh,
    bm_p1: bmesh.types.BMesh,
    bm_p2: bmesh.types.BMesh,
    side: float,  # -1 = port (-X), +1 = starboard (+X)
    y0: float,
    y1: float,
    z0: float,
    half_w: float,
    height: float,
    with_seat: bool = True,
) -> None:
    """Sloped recessed panoramic hull window following the arch cant, with cushioned window seat & throw pillows."""
    ymid = 0.5 * (y0 + y1)
    bay_len = (y1 - y0) - 0.36
    x_bot = side * (half_w * 0.96)
    x_top = side * (half_w * 0.79)
    z_sill = z0 + height * 0.25
    z_head = z0 + height * 0.69
    # Knee wall below sill
    add_box(bm_rib, (side * (half_w * 0.97), ymid, z0 + height * 0.125), (0.28, bay_len, height * 0.25))
    # Sloped glass pane (angled ~18 deg inward matching the arch!)
    x_mid = 0.5 * (x_bot + x_top)
    z_mid = 0.5 * (z_sill + z_head)
    slope_len = math.hypot(x_top - x_bot, z_head - z_sill)
    tilt_y = side * math.degrees(math.atan2(abs(x_bot - x_top), z_head - z_sill))
    add_box(bm_glass, (x_mid, ymid, z_mid), (0.05, bay_len - 0.14, slope_len - 0.10), rot_y_deg=-tilt_y)
    # Beveled inner window frame sill & head valance
    add_box(bm_wood, (side * (half_w * 0.91), ymid, z_sill - 0.03), (0.58, bay_len, 0.08))
    add_box(bm_wood, (side * (half_w * 0.77), ymid, z_head + 0.06), (0.34, bay_len, 0.14))
    if with_seat:
        # Deep built-in window seat + plush beveled cushion + plump rounded throw pillows!
        seat_x = side * (half_w * 0.87)
        add_box(bm_rib, (seat_x, ymid, z0 + 0.24), (0.95, bay_len - 0.08, 0.48), bevel=0.025, bevel_segs=2)
        add_box(bm_cushion, (seat_x, ymid, z0 + 0.54), (0.90, bay_len - 0.12, 0.15), bevel=0.055, bevel_segs=3)
        # Plump beveled throw pillows leaning at both ends of the window seat
        add_box(bm_p1, (seat_x + side * 0.16, y0 + 0.48, z0 + 0.74), (0.22, 0.44, 0.36), rot_z_deg=side * 22.0, rot_y_deg=-side * 18.0, bevel=0.08, bevel_segs=3)
        add_box(bm_p2, (seat_x + side * 0.12, y0 + 0.74, z0 + 0.71), (0.18, 0.38, 0.32), rot_z_deg=side * 12.0, rot_y_deg=-side * 14.0, bevel=0.07, bevel_segs=3)
        add_box(bm_p2, (seat_x + side * 0.15, y1 - 0.50, z0 + 0.73), (0.22, 0.42, 0.35), rot_z_deg=-side * 20.0, rot_y_deg=-side * 16.0, bevel=0.08, bevel_segs=3)


def add_overhead_utility_spine(bm_duct: bmesh.types.BMesh, bm_chrome: bmesh.types.BMesh, bm_copper: bmesh.types.BMesh, bm_cove: bmesh.types.BMesh, y0: float, y1: float, z0: float, half_w: float, height: float) -> None:
    """Exposed beveled ceiling air duct with clamp straps, twin conduits, copper pipes & shoulder coves."""
    ymid = 0.5 * (y0 + y1)
    length = y1 - y0
    z_ridge = z0 + height - 0.22
    # Beveled central air duct + structural mounting straps every 2.4 m
    add_box(bm_duct, (0.35, ymid, z_ridge), (0.58, length, 0.32), bevel=0.06, bevel_segs=2)
    n_straps = max(2, int(length / 2.4))
    for i in range(n_straps):
        sy = y0 + (i + 0.5) * (length / n_straps)
        add_box(bm_duct, (0.35, sy, z_ridge - 0.01), (0.64, 0.12, 0.36), bevel=0.02, bevel_segs=1)
    # Twin parallel steel conduit pipes running beside the duct
    add_cyl(bm_chrome, (-0.18, ymid, z_ridge + 0.04), 0.055, length, segs=16, axis="Y")
    add_cyl(bm_chrome, (-0.34, ymid, z_ridge + 0.04), 0.045, length, segs=16, axis="Y")
    # Warm copper coolant pipe on the starboard shoulder + transverse branch feeders
    add_cyl(bm_copper, (half_w * 0.46, ymid, z0 + height * 0.87), 0.044, length, segs=14, axis="Y")
    for i in range(max(2, int(length / 5.0))):
        by = y0 + (i + 0.5) * (length / max(2, int(length / 5.0)))
        add_cyl(bm_copper, (half_w * 0.62, by, z0 + height * 0.84), 0.032, half_w * 0.32, segs=12, axis="X")
    # Recessed warm amber cove light strips tucked along BOTH upper shoulders!
    for side in (-1.0, 1.0):
        add_box(bm_cove, (side * (half_w * 0.74), ymid, z0 + height * 0.73), (0.09, length - 0.4, 0.06), bevel=0.015, bevel_segs=1)


# --------------------------------------------------------------------------- Signature Hero Props
def add_mushroom_lamp(bm_shade: bmesh.types.BMesh, bm_brass: bmesh.types.BMesh, pos: tuple[float, float, float], scale: float = 1.0) -> None:
    """Iconic glowing mid-century mushroom lamp (tangerine orange or sage green)."""
    x, y, z = pos
    add_cyl(bm_brass, (x, y, z + 0.02 * scale), 0.09 * scale, 0.04 * scale, segs=12)
    add_cyl(bm_brass, (x, y, z + 0.14 * scale), 0.032 * scale, 0.22 * scale, segs=10)
    add_dome(bm_shade, (x, y, z + 0.22 * scale), 0.19 * scale, 0.19 * scale, 0.15 * scale, segs=14)


def add_shoji_lantern(bm_wood: bmesh.types.BMesh, bm_paper: bmesh.types.BMesh, pos: tuple[float, float, float]) -> None:
    """Warm Japanese wood-and-paper bedside/credenza table lantern from the concept art."""
    x, y, z = pos
    add_box(bm_wood, (x, y, z + 0.025), (0.28, 0.28, 0.05))
    add_box(bm_wood, (x, y, z + 0.44), (0.28, 0.28, 0.04))
    add_box(bm_paper, (x, y, z + 0.23), (0.22, 0.22, 0.37))
    for sx in (-0.12, 0.12):
        for sy in (-0.12, 0.12):
            add_box(bm_wood, (x + sx, y + sy, z + 0.23), (0.03, 0.03, 0.42))


def add_dual_tier_console(
    bm_rib: bmesh.types.BMesh,
    bm_accent: bmesh.types.BMesh,
    bm_wood: bmesh.types.BMesh,
    bm_screen: bmesh.types.BMesh,
    bm_brass: bmesh.types.BMesh,
    pos: tuple[float, float, float],
    rot_z_deg: float,
    width: float = 2.2,
) -> None:
    """Recessed dual-tier JET ORBITAL console: lower sloped touch deck + upper angled monitor bank + brass trim."""
    cx, cy, z0 = pos
    rad = math.radians(rot_z_deg)
    fwd = Vector((-math.sin(rad), math.cos(rad), 0.0))  # facing away from operator
    right = Vector((math.cos(rad), math.sin(rad), 0.0))

    # Console housing pedestal + beveled side cheeks + chamfered walnut desktop
    add_box(bm_rib, (cx, cy, z0 + 0.44), (width, 0.72, 0.88), rot_z_deg, bevel=0.04, bevel_segs=2)
    add_box(bm_accent, (cx - fwd.x * 0.35, cy - fwd.y * 0.35, z0 + 0.42), (width - 0.14, 0.06, 0.72), rot_z_deg, bevel=0.02, bevel_segs=2)
    add_box(bm_wood, (cx, cy, z0 + 0.90), (width + 0.08, 0.82, 0.07), rot_z_deg, bevel=0.022, bevel_segs=2)

    # Beveled upper hood housing + louvered vent slats along top!
    u_pos = Vector((cx, cy, z0 + 1.56)) + fwd * 0.18
    add_box(bm_rib, (u_pos.x, u_pos.y, u_pos.z), (width + 0.06, 0.44, 0.78), rot_z_deg, bevel=0.05, bevel_segs=2)
    add_box(bm_brass, (u_pos.x - fwd.x * 0.22, u_pos.y - fwd.y * 0.22, z0 + 1.18), (width + 0.08, 0.04, 0.04), rot_z_deg, bevel=0.01, bevel_segs=1)
    for k in range(3):
        vz = z0 + 1.98 + k * 0.055
        add_box(bm_rib, (u_pos.x - fwd.x * 0.10, u_pos.y - fwd.y * 0.10, vz), (width * 0.82, 0.08, 0.025), rot_z_deg)

    # Crisp UV-mapped LOWER sloped screen quad
    hw = width * 0.43
    p_lb = Vector((cx, cy, z0 + 0.94)) - fwd * 0.26
    p_lt = Vector((cx, cy, z0 + 1.14)) + fwd * 0.14
    add_quad_uv(
        bm_screen,
        tuple(p_lb - right * hw),
        tuple(p_lb + right * hw),
        tuple(p_lt + right * hw),
        tuple(p_lt - right * hw),
    )
    # Crisp UV-mapped UPPER angled monitor quad (proud of upper hood front face at -fwd * 0.04!)
    p_ub = Vector((cx, cy, z0 + 1.26)) - fwd * 0.06
    p_ut = Vector((cx, cy, z0 + 1.84)) - fwd * 0.14
    add_quad_uv(
        bm_screen,
        tuple(p_ub - right * hw),
        tuple(p_ub + right * hw),
        tuple(p_ut + right * hw),
        tuple(p_ut - right * hw),
    )


def add_swivel_chair(bm_leather: bmesh.types.BMesh, bm_wood: bmesh.types.BMesh, bm_brass: bmesh.types.BMesh, pos: tuple[float, float, float], rot_z_deg: float, scale: float = 1.0) -> None:
    """Sculpted mid-century command/crew swivel chair: 5-spoke star base, plush beveled seat & contoured backrest."""
    cx, cy, z0 = pos
    rad = math.radians(rot_z_deg)
    fwd = Vector((-math.sin(rad), math.cos(rad), 0.0))
    right = Vector((math.cos(rad), math.sin(rad), 0.0))
    # 5-spoke brass star base + central pneumatic column
    add_cyl(bm_brass, (cx, cy, z0 + 0.08 * scale), 0.10 * scale, 0.10 * scale, segs=16)
    for k in range(5):
        ang = rot_z_deg + k * 72.0
        ar = math.radians(ang)
        sp_dir = Vector((math.cos(ar), math.sin(ar), 0.0))
        sp = Vector((cx, cy, z0 + 0.055 * scale)) + sp_dir * (0.17 * scale)
        add_box(bm_brass, (sp.x, sp.y, sp.z), (0.30 * scale, 0.045 * scale, 0.04 * scale), rot_z_deg=ang, bevel=0.012, bevel_segs=2)
    add_cyl(bm_brass, (cx, cy, z0 + 0.26 * scale), 0.055 * scale, 0.34 * scale, segs=16)
    # Plush beveled seat cushion + walnut cradle
    add_box(bm_wood, (cx, cy, z0 + 0.42 * scale), (0.64 * scale, 0.58 * scale, 0.05 * scale), rot_z_deg, bevel=0.02, bevel_segs=2)
    add_box(bm_leather, (cx, cy, z0 + 0.49 * scale), (0.60 * scale, 0.55 * scale, 0.12 * scale), rot_z_deg, bevel=0.048, bevel_segs=3)
    # Slightly reclined contoured backrest cushion + curved walnut outer shell + headrest bolster
    bp = Vector((cx, cy, z0 + 0.85 * scale)) - fwd * (0.26 * scale)
    add_box(bm_leather, (bp.x, bp.y, bp.z), (0.58 * scale, 0.12 * scale, 0.64 * scale), rot_z_deg, rot_x_deg=-9.0, bevel=0.045, bevel_segs=3)
    wp = bp - fwd * (0.065 * scale)
    add_box(bm_wood, (wp.x, wp.y, wp.z), (0.63 * scale, 0.055 * scale, 0.68 * scale), rot_z_deg, rot_x_deg=-9.0, bevel=0.022, bevel_segs=2)
    # Beveled walnut armrests with brass supports
    for side in (-1.0, 1.0):
        ap = Vector((cx, cy, z0 + 0.66 * scale)) + right * (side * 0.32 * scale)
        add_box(bm_wood, (ap.x, ap.y, ap.z), (0.075 * scale, 0.46 * scale, 0.055 * scale), rot_z_deg, bevel=0.02, bevel_segs=2)
        sp_post = Vector((cx, cy, z0 + 0.54 * scale)) + right * (side * 0.31 * scale) - fwd * (0.04 * scale)
        add_cyl(bm_brass, (sp_post.x, sp_post.y, sp_post.z), 0.022 * scale, 0.22 * scale, segs=10)


def add_pony_railing(bm_wood: bmesh.types.BMesh, bm_brass: bmesh.types.BMesh, p0: tuple[float, float], p1: tuple[float, float], z0: float, height: float = 0.92) -> None:
    """Warm walnut half-wall / slatted pony railing with brushed brass top cap."""
    v0 = Vector((p0[0], p0[1], 0.0))
    v1 = Vector((p1[0], p1[1], 0.0))
    dv = v1 - v0
    length = dv.length
    if length < 0.05:
        return
    rot_z = math.degrees(math.atan2(dv.y, dv.x))
    mid = 0.5 * (v0 + v1)
    # Lower wood wainscot panel
    add_box(bm_wood, (mid.x, mid.y, z0 + height * 0.32), (length, 0.10, height * 0.64), rot_z_deg=rot_z)
    # Top rail + brass handrail bar
    add_box(bm_wood, (mid.x, mid.y, z0 + height - 0.04), (length + 0.04, 0.14, 0.08), rot_z_deg=rot_z)
    add_box(bm_brass, (mid.x, mid.y, z0 + height + 0.015), (length + 0.02, 0.04, 0.025), rot_z_deg=rot_z)
    # Vertical balusters in upper gap
    posts = max(2, int(length / 0.45))
    for i in range(posts + 1):
        t = i / float(posts)
        p = v0.lerp(v1, t)
        add_box(bm_wood, (p.x, p.y, z0 + height * 0.78), (0.05, 0.05, height * 0.32), rot_z_deg=rot_z)


def add_crew_bunk(bm_wood: bmesh.types.BMesh, bm_cream: bmesh.types.BMesh, bm_indigo: bmesh.types.BMesh, bm_lamp: bmesh.types.BMesh, pos: tuple[float, float, float], rot_z_deg: float) -> None:
    cx, cy, z0 = pos
    rad = math.radians(rot_z_deg)
    fwd = Vector((-math.sin(rad), math.cos(rad), 0.0))
    add_box(bm_wood, (cx, cy, z0 + 0.22), (1.16, 2.04, 0.44), rot_z_deg)
    hb = Vector((cx, cy, z0 + 0.72)) - fwd * 0.96
    add_box(bm_wood, (hb.x, hb.y, hb.z), (1.22, 0.10, 0.86), rot_z_deg)
    add_box(bm_cream, (cx, cy, z0 + 0.52), (1.06, 1.92, 0.18), rot_z_deg)
    bl = Vector((cx, cy, z0 + 0.56)) + fwd * 0.32
    add_box(bm_indigo, (bl.x, bl.y, bl.z), (1.08, 1.18, 0.14), rot_z_deg)
    pl = Vector((cx, cy, z0 + 0.66)) - fwd * 0.66
    add_box(bm_cream, (pl.x, pl.y, pl.z), (0.72, 0.36, 0.14), rot_z_deg)
    sc = Vector((cx, cy, z0 + 1.04)) - fwd * 0.88
    add_box(bm_lamp, (sc.x, sc.y, sc.z), (0.44, 0.08, 0.08), rot_z_deg)


def add_stair_flight(bm_wood: bmesh.types.BMesh, bm_brass: bmesh.types.BMesh, bm_rib: bmesh.types.BMesh, x_center: float, y_start: float, y_end: float, z_from: float, z_to: float, width: float = 1.6, steps: int = 16) -> None:
    dy = (y_end - y_start) / float(steps)
    dz = (z_to - z_from) / float(steps)
    for i in range(steps):
        ym = y_start + dy * (i + 0.5)
        zt = z_from + dz * (i + 1)
        zb = max(z_from, zt - dz - 0.04)
        add_box(bm_wood, (x_center, ym, 0.5 * (zb + zt)), (width, abs(dy) + 0.03, zt - zb))
        add_box(bm_brass, (x_center, y_start + dy * i + (0.04 if dy > 0 else -0.04), zt + 0.008), (width - 0.08, 0.05, 0.014))
    # Side stringers
    for s in (-1.0, 1.0):
        add_box(bm_rib, (x_center + s * (width * 0.5 + 0.05), 0.5 * (y_start + y_end), 0.5 * (z_from + z_to) + 0.45), (0.08, abs(y_end - y_start), 0.14), rot_x_deg=math.degrees(math.atan2(z_to - z_from, y_end - y_start)))


# --------------------------------------------------------------------------- Main Build
def build_interior() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0

    col = bpy.data.collections.new("GeminiHeroInterior")
    scene.collection.children.link(col)
    mats = build_materials()

    bms: dict[str, bmesh.types.BMesh] = {k: bmesh.new() for k in mats}
    # Separate VIS_ non-colliding buckets for screens, glass, signs, coves, lamps, rugs, ceiling vaults
    vis_keys = {
        "vault_wood", "runner_rug", "cove_warm", "lamp_orange", "lamp_green",
        "shoji_paper", "screen_tex", "sign_orbital", "sign_exit", "core_cyan",
        "glass_clear", "viewport_space",
    }

    lights: list[dict] = []
    stations: list[dict] = []
    crew_slots: list[dict] = []

    def add_light(deck_num: int, bx: float, by: float, bz: float, color: tuple[float, float, float], energy: float = 1.5, rng: float = 11.0) -> None:
        lights.append({
            "deck": deck_num,
            "pos": to_godot(bx, by, bz),
            "range": rng,
            "energy": energy,
            "col": [round(color[0], 3), round(color[1], 3), round(color[2], 3)],
        })

    # =========================================================================
    # DECK 2 (Z = 3.6 m) — HERO LIVING & OPS HALL (THE CONCEPT-ART SHOWPIECE!)
    # Dimensions: half_w = 5.6 m (11.2 m wide), y = -11.0..+11.0 (22 m long)
    # Fits cleanly inside Gemini Corvette Deck 2/3 hull envelope!
    # =========================================================================
    HW2 = 5.6
    Y2_AFT = -11.0
    Y2_FWD = 11.0

    # Studded dark-navy marine rubber deck floor (leave aft-starboard stair opening x=2.8..4.6, y=-10.2..-6.2)
    add_box(bms["rubber_deck"], (0.0, 2.4, Z_D2 - SLAB_H * 0.5), (HW2 * 2.0, 17.2, SLAB_H))
    add_box(bms["rubber_deck"], (-1.4, -8.6, Z_D2 - SLAB_H * 0.5), (HW2 * 2.0 - 2.8, 4.8, SLAB_H))

    # Woven terracotta/indigo runner rug straight down the central walkway!
    add_quad_uv(
        bms["runner_rug"],
        (-0.92, -6.2, Z_D2 + 0.012),
        (0.92, -6.2, Z_D2 + 0.012),
        (0.92, 6.2, Z_D2 + 0.012),
        (-0.92, 6.2, Z_D2 + 0.012),
        (0.0, 0.0), (1.0, 0.0), (1.0, 6.0), (0.0, 6.0),
    )

    # Arched dark-navy structural ribs every 3.6 m along Deck 2
    rib_ys_2 = [-10.8, -7.2, -3.6, 0.0, 3.6, 7.2, 10.8]
    for ry in rib_ys_2:
        add_arched_rib(bms["navy_rib"], ry, Z_D2, HW2, CLEAR_H, depth_y=0.34, thick_in=0.34)
    # Warm vaulted wood ceiling spanning smoothly between the ribs!
    add_vault_shell(bms["vault_wood"], Y2_AFT, Y2_FWD, Z_D2, HW2, CLEAR_H, start_idx=2, end_idx=15)
    # Exposed ceiling utility duct, twin steel conduits, copper pipe & warm shoulder cove lights!
    add_overhead_utility_spine(bms["duct_steel"], bms["pipe_chrome"], bms["pipe_copper"], bms["cove_warm"], Y2_AFT + 0.2, Y2_FWD - 0.2, Z_D2, HW2, CLEAR_H)

    # Sloped panoramic hull windows on Port side (with deep cushioned window seats & throw pillows!)
    add_sloped_window_bay(bms["navy_rib"], bms["walnut"], bms["viewport_space"], bms["cushion_oat"], bms["pillow_rust"], bms["pillow_sage"], -1.0, -3.6, 0.0, Z_D2, HW2, CLEAR_H, with_seat=True)
    add_sloped_window_bay(bms["navy_rib"], bms["walnut"], bms["viewport_space"], bms["cushion_oat"], bms["pillow_rust"], bms["pillow_sage"], -1.0, 0.0, 3.6, Z_D2, HW2, CLEAR_H, with_seat=True)
    # Starboard side sloped upper hull backing behind consoles & credenza
    add_sloped_window_bay(bms["navy_rib"], bms["walnut"], bms["viewport_space"], bms["cushion_oat"], bms["pillow_rust"], bms["pillow_sage"], 1.0, -3.6, 0.0, Z_D2, HW2, CLEAR_H, with_seat=False)
    add_sloped_window_bay(bms["navy_rib"], bms["walnut"], bms["viewport_space"], bms["cushion_oat"], bms["pillow_rust"], bms["pillow_sage"], 1.0, 0.0, 3.6, Z_D2, HW2, CLEAR_H, with_seat=False)

    # -- PORT SIDE HERO LOUNGE: Curved L-Banquette + Mahjong Table + Foreground Desk + Orange Lamp --
    # Walnut pony-wall railing separating Lounge from central walkway (x = -1.35, y = -3.2..+4.2)
    add_pony_railing(bms["walnut"], bms["brass"], (-1.35, -3.2), (-1.35, 3.6), Z_D2, height=0.88)
    add_pony_railing(bms["walnut"], bms["brass"], (-4.2, 3.6), (-1.35, 3.6), Z_D2, height=0.88)
    # L-Shaped upholstered banquette sofa with plush beveled seat & backrest cushions + throw pillows
    add_box(bms["walnut"], (-2.95, 2.95, Z_D2 + 0.22), (2.4, 0.82, 0.44), bevel=0.02, bevel_segs=2)
    add_box(bms["cushion_oat"], (-2.95, 2.95, Z_D2 + 0.51), (2.34, 0.78, 0.16), bevel=0.06, bevel_segs=3)
    add_box(bms["cushion_oat"], (-2.95, 3.28, Z_D2 + 0.79), (2.34, 0.18, 0.54), rot_x_deg=-8.0, bevel=0.06, bevel_segs=3)
    add_box(bms["walnut"], (-1.85, 1.45, Z_D2 + 0.22), (0.78, 2.3, 0.44), bevel=0.02, bevel_segs=2)
    add_box(bms["cushion_oat"], (-1.85, 1.45, Z_D2 + 0.51), (0.74, 2.24, 0.16), bevel=0.06, bevel_segs=3)
    add_box(bms["cushion_oat"], (-1.52, 1.45, Z_D2 + 0.79), (0.18, 2.24, 0.54), rot_y_deg=-8.0, bevel=0.06, bevel_segs=3)
    # Plump beveled throw pillows on the L-banquette
    add_box(bms["pillow_rust"], (-2.05, 2.85, Z_D2 + 0.74), (0.36, 0.22, 0.34), rot_z_deg=35.0, bevel=0.08, bevel_segs=3)
    add_box(bms["pillow_sage"], (-3.55, 2.95, Z_D2 + 0.74), (0.38, 0.22, 0.32), rot_z_deg=-15.0, bevel=0.08, bevel_segs=3)
    # Green-felt Mahjong Table (beveled walnut rim + UV-mapped tiles + mugs!)
    add_cyl(bms["duct_steel"], (-3.15, 1.45, Z_D2 + 0.32), 0.14, 0.64, segs=18)
    add_box(bms["walnut"], (-3.15, 1.45, Z_D2 + 0.66), (1.36, 1.36, 0.08), bevel=0.025, bevel_segs=2)
    add_quad_uv(
        bms["mahjong_top"],
        (-3.78, 0.82, Z_D2 + 0.706),
        (-2.52, 0.82, Z_D2 + 0.706),
        (-2.52, 2.08, Z_D2 + 0.706),
        (-3.78, 2.08, Z_D2 + 0.706),
    )
    # Tiny ceramic mugs on Mahjong table corners
    for mx, my in [(-3.68, 0.92), (-2.62, 1.98), (-2.62, 0.94)]:
        add_cyl(bms["ceramic_white"], (mx, my, Z_D2 + 0.76), 0.042, 0.10, segs=10)
    # Glowing tangerine mushroom lamp on the lounge rear credenza ledge + foreground desk!
    add_mushroom_lamp(bms["lamp_orange"], bms["brass"], (-2.4, 3.45, Z_D2 + 0.90), scale=0.88)
    # Foreground Port Walnut Desk (-3.1, -2.2) with tangerine mushroom lamp & mugs
    add_box(bms["walnut"], (-3.1, -2.2, Z_D2 + 0.42), (2.2, 0.85, 0.84))
    add_box(bms["walnut"], (-3.1, -2.2, Z_D2 + 0.86), (2.32, 0.94, 0.06))
    add_mushroom_lamp(bms["lamp_orange"], bms["brass"], (-3.55, -2.15, Z_D2 + 0.89), scale=1.05)
    add_cyl(bms["ceramic_white"], (-2.75, -2.05, Z_D2 + 0.94), 0.045, 0.10, segs=10)
    stations.append({"id": "ops_table", "label": "LOUNGE MAHJONG & OPS\n[E] Contracts & Crew Roster", "pos": to_godot(-2.6, 1.45, Z_D2 + 1.0), "radius": 2.4})
    crew_slots.append({"role": "lounge_offduty_1", "deck": 2, "pos": to_godot(-2.95, 2.95, Z_D2), "rot_y": 180.0})

    # -- FORWARD-PORT GLASS-MULLIONED REACTOR CORE VISTA (y = 5.4..10.6, x = -4.6..-1.0) --
    # Curved/angled glass bulkhead wall with dark-navy mullions right behind the Lounge!
    add_box(bms["glass_clear"], (-2.8, 5.2, Z_D2 + 1.55), (3.4, 0.06, 2.7))
    for gx in (-4.4, -3.3, -2.2, -1.1):
        add_box(bms["navy_rib"], (gx, 5.2, Z_D2 + 1.55), (0.14, 0.18, 2.95))
    add_box(bms["navy_rib"], (-2.8, 5.2, Z_D2 + 0.25), (3.5, 0.22, 0.50))
    # Glowing cyan Reactor Core column visible right through the glass!
    add_cyl(bms["core_cyan"], (-2.75, 7.6, Z_D2 + 1.5), 0.48, 3.2, segs=20)
    for cz in (0.5, 1.2, 1.9, 2.6):
        add_cyl(bms["brass"], (-2.75, 7.6, Z_D2 + cz), 0.62, 0.10, segs=20)
    for px in (-3.6, -1.9):
        add_cyl(bms["duct_steel"], (px, 7.4, Z_D2 + 1.5), 0.16, 3.1, segs=12)
        add_cyl(bms["pipe_copper"], (px + 0.28, 7.9, Z_D2 + 1.5), 0.07, 3.1, segs=10)

    # -- STARBOARD SIDE: Walnut Credenza + Shoji Lantern + Green Lamp + Bench + Dual-Tier JET ORBITAL Consoles --
    # Foreground Starboard Credenza (x = 3.2, y = -2.4) with drawer faces, brass pulls, green mushroom lamp & shoji lantern!
    add_box(bms["walnut"], (3.4, -2.4, Z_D2 + 0.44), (1.0, 2.5, 0.88))
    for dy in (-3.1, -2.4, -1.7):
        add_box(bms["brass"], (2.88, dy, Z_D2 + 0.64), (0.04, 0.22, 0.03))
        add_box(bms["brass"], (2.88, dy, Z_D2 + 0.34), (0.04, 0.22, 0.03))
    add_mushroom_lamp(bms["lamp_green"], bms["brass"], (3.25, -1.85, Z_D2 + 0.89), scale=0.95)
    add_shoji_lantern(bms["walnut"], bms["shoji_paper"], (3.35, -3.15, Z_D2 + 0.89))
    # Starboard built-in padded bench + pony rail (x = 2.0, y = -1.6..+0.6)
    add_pony_railing(bms["walnut"], bms["brass"], (1.45, -1.6), (1.45, 0.8), Z_D2, height=0.88)
    add_box(bms["walnut"], (2.05, -0.4, Z_D2 + 0.22), (0.82, 2.2, 0.44), bevel=0.02, bevel_segs=2)
    add_box(bms["cushion_tan"], (2.05, -0.4, Z_D2 + 0.51), (0.78, 2.14, 0.15), bevel=0.055, bevel_segs=3)

    # TWO Recessed Dual-Tier JET ORBITAL Consoles on Starboard (y = 2.0 and y = 5.4)!
    add_dual_tier_console(bms["navy_rib"], bms["cobalt"], bms["walnut"], bms["screen_tex"], bms["brass"], (4.15, 2.0, Z_D2), -90.0, width=2.2)
    add_swivel_chair(bms["leather_navy"], bms["walnut"], bms["brass"], (2.95, 2.0, Z_D2), -90.0, scale=0.95)
    add_dual_tier_console(bms["navy_rib"], bms["emerald"], bms["walnut"], bms["screen_tex"], bms["brass"], (4.15, 5.4, Z_D2), -90.0, width=2.2)
    add_swivel_chair(bms["leather_navy"], bms["walnut"], bms["brass"], (2.95, 5.4, Z_D2), -90.0, scale=0.95)
    crew_slots.append({"role": "ops_specialist", "deck": 2, "pos": to_godot(2.95, 2.0, Z_D2), "rot_y": -90.0})
    crew_slots.append({"role": "science_officer", "deck": 2, "pos": to_godot(2.95, 5.4, Z_D2), "rot_y": -90.0})

    # Forward Bulkhead Wall (y = 7.2, central doorway x = -0.9..+0.9) + Backlit Signage (`JET ORBITAL` & `AIRLOCK/CORE`)!
    add_box(bms["plaster_warm"], (-2.9, 7.2, Z_D2 + 1.6), (4.0, 0.24, 3.2))
    add_box(bms["plaster_warm"], (2.9, 7.2, Z_D2 + 1.6), (4.0, 0.24, 3.2))
    add_box(bms["plaster_warm"], (0.0, 7.2, Z_D2 + 2.85), (2.0, 0.24, 0.74))
    # Backlit overhead corridor sign above central doorway!
    add_box(bms["navy_rib"], (0.0, 7.04, Z_D2 + 2.72), (1.42, 0.10, 0.48))
    add_quad_uv(
        bms["sign_orbital"],
        (-0.66, 6.98, Z_D2 + 2.52),
        (0.66, 6.98, Z_D2 + 2.52),
        (0.66, 6.98, Z_D2 + 2.92),
        (-0.66, 6.98, Z_D2 + 2.92),
    )
    add_box(bms["navy_rib"], (1.65, 7.04, Z_D2 + 2.15), (0.98, 0.08, 0.36))
    add_quad_uv(
        bms["sign_exit"],
        (1.20, 6.99, Z_D2 + 2.00),
        (2.10, 6.99, Z_D2 + 2.00),
        (2.10, 6.99, Z_D2 + 2.30),
        (1.20, 6.99, Z_D2 + 2.30),
    )

    # -- AFT CREW CABINS ON DECK 2 (4 Cozy Sleeper Berths tucked at y = -4.2..-10.6) --
    cabin_specs = [
        (-3.7, -5.6, 90.0, "CABIN_PORT_1"),
        (-3.7, -9.2, 90.0, "CABIN_PORT_2"),
        (3.7, -5.6, -90.0, "CABIN_STBD_1"),
    ]
    for idx, (cx, cy, crot, cname) in enumerate(cabin_specs):
        side = -1.0 if cx < 0 else 1.0
        add_box(bms["plaster_warm"], (cx - side * 1.65, cy, Z_D2 + 1.55), (0.18, 1.4, 3.1))
        add_crew_bunk(bms["walnut"], bms["bed_cream"], bms["bed_indigo"], bms["cove_warm"], (cx + side * 0.55, cy, Z_D2), 0.0)
        add_box(bms["walnut"], (cx - side * 0.55, cy - 0.9, Z_D2 + 0.42), (0.7, 1.0, 0.84))
        add_shoji_lantern(bms["walnut"], bms["shoji_paper"], (cx - side * 0.55, cy - 0.9, Z_D2 + 0.86))
        crew_slots.append({"role": f"crew_cabin_{idx + 1}", "cabin": cname, "deck": 2, "pos": to_godot(cx - side * 0.2, cy + 0.6, Z_D2), "rot_y": crot})

    # Aft Med-Bay alcove (y = 8.8, x = 0.0, forward of bulkhead)
    add_box(bms["plaster_warm"], (0.0, 9.2, Z_D2 + 0.44), (1.05, 2.1, 0.88))
    add_box(bms["emerald"], (0.0, 9.2, Z_D2 + 0.92), (0.94, 1.98, 0.10))
    stations.append({"id": "medbay", "label": "MED-BAY BIOBED\n[E] Medical & Stasis", "pos": to_godot(0.0, 8.2, Z_D2 + 1.0), "radius": 2.2})

    # Aft End Bulkhead on Deck 2
    add_box(bms["navy_rib"], (0.0, Y2_AFT, Z_D2 + 1.65), (HW2 * 2.0, 0.30, 3.3))
    add_box(bms["navy_rib"], (0.0, Y2_FWD, Z_D2 + 1.65), (HW2 * 2.0, 0.30, 3.3))

    add_light(2, 0.0, 0.5, Z_D2 + 2.8, (1.0, 0.84, 0.62), 1.65, 14.0)
    add_light(2, -2.8, 1.8, Z_D2 + 2.4, (1.0, 0.78, 0.52), 1.45, 10.0)
    add_light(2, -2.7, 7.2, Z_D2 + 1.8, (0.35, 0.88, 1.0), 1.5, 10.0)
    add_light(2, 3.2, 3.6, Z_D2 + 2.6, (0.76, 0.90, 1.0), 1.35, 11.0)
    add_light(2, 0.0, -7.2, Z_D2 + 2.8, (1.0, 0.86, 0.68), 1.25, 11.0)

    # =========================================================================
    # DECK 1 (Z = 7.2 m) — COMMAND BRIDGE DOME & CAPTAIN'S STUDY (W = 9.4 m)
    # =========================================================================
    HW1 = 4.7
    Y1_AFT = -7.2
    Y1_FWD = 7.2
    # Floor slab (leave aft-port stair landing x=-4.4..-2.6, y=-6.8..-3.0)
    add_box(bms["rubber_deck"], (0.0, 2.0, Z_D1 - SLAB_H * 0.5), (HW1 * 2.0, 10.4, SLAB_H))
    add_box(bms["rubber_deck"], (1.2, -5.2, Z_D1 - SLAB_H * 0.5), (HW1 * 2.0 - 2.4, 4.0, SLAB_H))
    # Bridge runner rug
    add_quad_uv(
        bms["runner_rug"],
        (-0.85, -2.2, Z_D1 + 0.012),
        (0.85, -2.2, Z_D1 + 0.012),
        (0.85, 3.6, Z_D1 + 0.012),
        (-0.85, 3.6, Z_D1 + 0.012),
        (0.0, 0.0), (1.0, 0.0), (1.0, 3.0), (0.0, 3.0),
    )

    for ry in (-7.2, -3.6, 0.0, 3.6, 7.2):
        add_arched_rib(bms["navy_rib"], ry, Z_D1, HW1, CLEAR_H, depth_y=0.32, thick_in=0.32)
    add_vault_shell(bms["vault_wood"], Y1_AFT, Y1_FWD, Z_D1, HW1, CLEAR_H, start_idx=2, end_idx=15)
    add_overhead_utility_spine(bms["duct_steel"], bms["pipe_chrome"], bms["pipe_copper"], bms["cove_warm"], Y1_AFT + 0.2, Y1_FWD - 0.2, Z_D1, HW1, CLEAR_H)

    # Sloped panoramic side windows in Bridge + wide forward viewport at y = 7.2
    add_sloped_window_bay(bms["navy_rib"], bms["walnut"], bms["viewport_space"], bms["cushion_oat"], bms["pillow_rust"], bms["pillow_sage"], -1.0, 0.0, 7.2, Z_D1, HW1, CLEAR_H, with_seat=False)
    add_sloped_window_bay(bms["navy_rib"], bms["walnut"], bms["viewport_space"], bms["cushion_oat"], bms["pillow_rust"], bms["pillow_sage"], 1.0, 0.0, 7.2, Z_D1, HW1, CLEAR_H, with_seat=False)
    add_box(bms["navy_rib"], (0.0, Y1_FWD, Z_D1 + 0.45), (HW1 * 2.0, 0.30, 0.90))
    add_box(bms["viewport_space"], (0.0, Y1_FWD - 0.04, Z_D1 + 1.85), (HW1 * 1.75, 0.06, 1.90))
    add_box(bms["navy_rib"], (0.0, Y1_FWD, Z_D1 + 3.08), (HW1 * 2.0, 0.30, 0.58))
    add_box(bms["navy_rib"], (0.0, Y1_AFT, Z_D1 + 1.65), (HW1 * 2.0, 0.30, 3.3))

    # Elevated brass-trimmed Command Dais + Captain's Chair + 3 Dual-Tier Department Consoles
    add_cyl(bms["brass"], (0.0, 1.4, Z_D1 + 0.07), 1.65, 0.14, segs=28)
    add_cyl(bms["rubber_deck"], (0.0, 1.4, Z_D1 + 0.08), 1.56, 0.14, segs=28)
    add_swivel_chair(bms["leather_navy"], bms["walnut"], bms["brass"], (0.0, 1.4, Z_D1 + 0.15), 0.0, scale=1.12)
    # Forward Helm (Cobalt), Port Tactical (Crimson), Starboard Comms (Emerald)
    add_dual_tier_console(bms["navy_rib"], bms["cobalt"], bms["walnut"], bms["screen_tex"], bms["brass"], (0.0, 4.9, Z_D1), 0.0, width=2.4)
    add_swivel_chair(bms["leather_navy"], bms["walnut"], bms["brass"], (0.0, 3.7, Z_D1), 0.0, scale=0.95)
    add_dual_tier_console(bms["navy_rib"], bms["crimson"], bms["walnut"], bms["screen_tex"], bms["brass"], (-3.1, 3.6, Z_D1), 32.0, width=2.0)
    add_swivel_chair(bms["leather_navy"], bms["walnut"], bms["brass"], (-2.4, 2.6, Z_D1), 32.0, scale=0.92)
    add_dual_tier_console(bms["navy_rib"], bms["emerald"], bms["walnut"], bms["screen_tex"], bms["brass"], (3.1, 3.6, Z_D1), -32.0, width=2.0)
    add_swivel_chair(bms["leather_navy"], bms["walnut"], bms["brass"], (2.4, 2.6, Z_D1), -32.0, scale=0.92)

    # Captain's Study (aft of y = -2.4, with desk, green lamp, shoji lantern & bunk)
    add_pony_railing(bms["walnut"], bms["brass"], (-3.8, -2.4), (-1.1, -2.4), Z_D1, height=0.92)
    add_pony_railing(bms["walnut"], bms["brass"], (1.1, -2.4), (3.8, -2.4), Z_D1, height=0.92)
    add_box(bms["walnut"], (1.2, -5.2, Z_D1 + 0.42), (2.2, 0.9, 0.84))
    add_mushroom_lamp(bms["lamp_green"], bms["brass"], (0.5, -5.1, Z_D1 + 0.85), scale=0.95)
    add_shoji_lantern(bms["walnut"], bms["shoji_paper"], (1.9, -5.2, Z_D1 + 0.85))
    add_swivel_chair(bms["cushion_tan"], bms["walnut"], bms["brass"], (1.2, -4.1, Z_D1), 180.0, scale=0.98)
    add_crew_bunk(bms["walnut"], bms["bed_cream"], bms["bed_indigo"], bms["cove_warm"], (3.2, -5.2, Z_D1), 0.0)

    stations.append({"id": "captain_chair", "label": "CAPTAIN'S CHAIR\n[E] Take the Helm", "pos": to_godot(0.0, 1.4, Z_D1 + 1.05), "radius": 2.1})
    stations.append({"id": "captain_desk", "label": "CAPTAIN'S STUDY DESK\n[E] Ship Log & Codex", "pos": to_godot(1.2, -4.7, Z_D1 + 1.0), "radius": 2.2})
    crew_slots.append({"role": "helm_officer", "deck": 3, "pos": to_godot(0.0, 3.7, Z_D1), "rot_y": 0.0})
    crew_slots.append({"role": "tactical_officer", "deck": 3, "pos": to_godot(-2.4, 2.6, Z_D1), "rot_y": -32.0})
    crew_slots.append({"role": "comms_officer", "deck": 3, "pos": to_godot(2.4, 2.6, Z_D1), "rot_y": 32.0})

    add_light(3, 0.0, 3.2, Z_D1 + 2.8, (0.86, 0.94, 1.0), 1.65, 13.0)
    add_light(3, 1.2, -4.8, Z_D1 + 2.7, (1.0, 0.86, 0.66), 1.4, 10.0)

    # =========================================================================
    # DECK 3 (Z = 0.0 m) — WORKING SHIP: ENGINEERING, CARGO HOLD & AIRLOCK
    # =========================================================================
    add_box(bms["rubber_deck"], (0.0, 0.0, Z_D3 - SLAB_H * 0.5), (HW2 * 2.0, 22.0, SLAB_H))
    for ry in rib_ys_2:
        add_arched_rib(bms["navy_rib"], ry, Z_D3, HW2, CLEAR_H, depth_y=0.36, thick_in=0.36)
    add_vault_shell(bms["duct_steel"], Y2_AFT, Y2_FWD, Z_D3, HW2, CLEAR_H, start_idx=2, end_idx=15)
    add_overhead_utility_spine(bms["duct_steel"], bms["pipe_chrome"], bms["pipe_copper"], bms["cove_warm"], Y2_AFT + 0.2, Y2_FWD - 0.2, Z_D3, HW2, CLEAR_H)
    add_box(bms["navy_rib"], (0.0, Y2_AFT, Z_D3 + 1.65), (HW2 * 2.0, 0.30, 3.3))
    add_box(bms["navy_rib"], (0.0, Y2_FWD, Z_D3 + 1.65), (HW2 * 2.0, 0.30, 3.3))

    # Lower Reactor Core column + Chief Engineer dual-tier console (forward)
    add_cyl(bms["core_cyan"], (-2.75, 7.6, Z_D3 + 1.65), 0.52, 3.3, segs=20)
    for cz in (0.4, 1.2, 2.0, 2.8):
        add_cyl(bms["brass"], (-2.75, 7.6, Z_D3 + cz), 0.68, 0.12, segs=20)
    add_dual_tier_console(bms["navy_rib"], bms["crimson"], bms["walnut"], bms["screen_tex"], bms["brass"], (0.0, 6.2, Z_D3), 0.0, width=2.4)
    add_swivel_chair(bms["leather_navy"], bms["walnut"], bms["brass"], (0.0, 4.9, Z_D3), 0.0, scale=0.95)
    stations.append({"id": "engineering_console", "label": "DRIVE CORE CONTROL\n[E] Reactor & Power", "pos": to_godot(0.0, 5.2, Z_D3 + 1.0), "radius": 2.4})
    crew_slots.append({"role": "chief_engineer", "deck": 1, "pos": to_godot(0.0, 4.9, Z_D3), "rot_y": 0.0})

    # Cargo Hold hazard pads + Boarding Airlock (aft)
    for cx in (-2.6, 0.0, 2.6):
        add_box(bms["hazard"], (cx, -2.5, Z_D3 + 0.012), (2.0, 2.0, 0.02))
    add_box(bms["crimson"], (0.0, -10.8, Z_D3 + 1.25), (2.2, 0.14, 2.45))
    add_quad_uv(
        bms["sign_exit"],
        (-0.62, -10.68, Z_D3 + 2.55),
        (0.62, -10.68, Z_D3 + 2.55),
        (0.62, -10.68, Z_D3 + 2.92),
        (-0.62, -10.68, Z_D3 + 2.92),
    )
    stations.append({"id": "boarding_airlock", "label": "BOARDING AIRLOCK\n[E] Disembark to Station", "pos": to_godot(0.0, -9.6, Z_D3 + 1.1), "radius": 2.6})
    stations.append({"id": "cargo_manifest", "label": "CARGO MANIFEST\n[E] Inspect Hold", "pos": to_godot(-3.6, -2.5, Z_D3 + 1.0), "radius": 2.2})

    # Hydroponics troughs (starboard mid)
    for hy in (1.2, 3.4):
        add_box(bms["walnut"], (3.9, hy, Z_D3 + 0.45), (1.1, 1.8, 0.90))
        add_box(bms["plant_leaf"], (3.9, hy, Z_D3 + 1.02), (0.95, 1.65, 0.32))

    # Connecting Stair Flights (Deck 3->2 aft-starboard, Deck 2->1 aft-port)
    add_stair_flight(bms["walnut"], bms["brass"], bms["navy_rib"], 3.7, -6.2, -10.0, Z_D3, Z_D2, width=1.6, steps=16)
    add_stair_flight(bms["walnut"], bms["brass"], bms["navy_rib"], -3.5, -3.0, -6.8, Z_D2, Z_D1, width=1.6, steps=16)

    add_light(1, 0.0, 5.8, Z_D3 + 2.8, (0.65, 0.90, 1.0), 1.6, 13.0)
    add_light(1, 0.0, -5.5, Z_D3 + 2.8, (1.0, 0.86, 0.68), 1.5, 14.0)

    # =========================================================================
    # COMMIT & EXPORT
    # =========================================================================
    created: list[bpy.types.Object] = []
    for k, bm in bms.items():
        if len(bm.verts) == 0:
            bm.free()
            continue
        prefix = "VIS_" if k in vis_keys else ""
        uv_s = 0.65 if k in ("rubber_deck", "walnut", "vault_wood") else 0.45
        created.append(commit_bm(f"{prefix}{k}", bm, mats[k], col, uv_scale=uv_s))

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

    meta = {
        "ship_name": "GEMINI-CLASS CORVETTE",
        "registry": "CS-04",
        "orientation": "arched_hull_3deck",
        "deck_count": 3,
        "deck_height_m": DECK_H,
        "deck_numbers_from_top": True,
        "bridge_deck": 3,
        "default_boarding_deck": 1,
        "deck_titles": {
            "3": "DECK 01: COMMAND BRIDGE & CAPTAIN'S STUDY",
            "2": "DECK 02: LIVING HALL, MAHJONG LOUNGE & CREW CABINS",
            "1": "DECK 03: ENGINEERING, CARGO HOLD & AIRLOCK",
        },
        "deck_spawns": {
            "3": to_godot(0.0, -0.5, Z_D1 + 0.15),
            "2": to_godot(0.0, -4.2, Z_D2 + 0.15),
            "1": to_godot(0.0, -5.5, Z_D3 + 0.15),
        },
        "deck_hull_y": [1.4, 0.2, -1.0],
        "deck_anchor": [[0.0, 0.0, 1.4], [0.0, 0.0, 0.2], [0.0, 0.0, -1.0]],
        "airlock_spawn": to_godot(0.0, -9.0, Z_D3 + 0.15),
        "warp_core_pos": to_godot(-2.75, 7.6, Z_D3 + 2.6),
        "turbolift_box": {
            "x_min_m": -1.1,
            "x_max_m": 1.1,
            "z_min_m": 6.2,
            "z_max_m": 8.0,
            "y_min_m": Z_D3,
            "y_max_m": Z_D1 + CLEAR_H,
        },
        "turbolift_boxes": [
            {"x_min_m": -1.1, "x_max_m": 1.1, "z_min_m": 6.2, "z_max_m": 8.0, "y_min_m": Z_D3, "y_max_m": Z_D1 + CLEAR_H}
        ],
        "bridge_anchor": {
            "bridge_deck": 3,
            "eye": to_godot(0.0, 1.4, Z_D1 + 1.55),
            "stand_pos": to_godot(0.0, 0.0, Z_D1 + 0.15),
            "screen_pos": to_godot(0.0, 7.0, Z_D1 + 1.85),
            "radar_pos": to_godot(0.0, 4.4, Z_D1 + 1.1),
            "starmap_pos": to_godot(0.0, 3.2, Z_D1 + 1.1),
            "faces": [0.0, 0.0, -1.0],
        },
        "stations": stations,
        "crew_slots": crew_slots,
        "sliding_doors": [],
        "lights": lights,
        "room_basis": "arched_3deck",
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    }
    with open(OUT_META, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    total_tris = sum(len(o.data.polygons) * 2 for o in created)
    print(f"HERO_INTERIOR_OK objects={len(created)} materials={len(mats)} est_tris={total_tris}")
    print(f"  GLB: {OUT_GLB} ({os.path.getsize(OUT_GLB)} bytes)")


if __name__ == "__main__":
    build_interior()
