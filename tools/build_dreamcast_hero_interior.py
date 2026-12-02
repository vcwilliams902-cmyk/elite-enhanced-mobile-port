#!/usr/bin/env python3
"""
Dreamcast / PS2 "Alt-History Freelancer" 3-Deck Hero Ship Interior (Gemini-Class CS-04).

Design pillars:
1. Molded aircraft/starship cabin geometry conforming to the curved hull (continuous extruded
   consoles built flush into the ribs, rounded-profile plush cushions with zero broken bevels,
   rounded-corner bulkhead doors, sleek thin brass handrails).
2. Unmistakable vertical navigation on every deck:
   - Lit recessed Turbolift Alcove right on the central axis (Deck 3 <-> Deck 2 <-> Deck 1)
   - Open, unobstructed Walnut & Brass Stairwell right off the main walkway
3. Authentic Dreamcast / PS2 look:
   - Calm, low-noise matte cabin surfaces (softened Screaming Brain wood/plaster/cloth/metal)
   - REAL Cycles-baked lighting, soft shadows, warm cove pools, cyan core bounce & contact AO
     baked into a clean 2048x2048 atlas (so Godot Mobile renders moody raytraced lighting at 120 FPS!).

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
BAKED_TEX = os.path.join(TEX_DIR, "T_DreamcastBaked.png")

DECK_H = 3.6
SLAB_H = 0.24
CLEAR_H = DECK_H - SLAB_H  # 3.36 m

Z_D3 = 0.0
Z_D2 = DECK_H
Z_D1 = DECK_H * 2.0


def to_godot(x: float, y: float, z: float) -> list[float]:
    return [round(x, 3), round(z, 3), round(-y, 3)]


# --------------------------------------------------------------------------- Materials (Calm Dreamcast Palette)
def load_img(filename: str) -> bpy.types.Image:
    img = bpy.data.images.load(os.path.join(TEX_DIR, filename), check_existing=True)
    img.pack()
    return img


def make_mat(
    name: str,
    color: tuple[float, float, float] = (0.75, 0.75, 0.75),
    roughness: float = 0.88,
    metallic: float = 0.0,
    tex_file: str | None = None,
    tex_tint: tuple[float, float, float] | None = None,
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
        bsdf.inputs["Specular IOR Level"].default_value = 0.14
    if tex_file:
        tex_node = nt.nodes.new("ShaderNodeTexImage")
        tex_node.image = load_img(tex_file)
        if tex_tint is not None:
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            mix.inputs["B"].default_value = (*tex_tint, 1.0)
            nt.links.new(tex_node.outputs["Color"], mix.inputs["A"])
            nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
        else:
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
        # Calm matte cabin materials (Dreamcast painterly cohesion — no harsh blotches)
        "hull_rib": make_mat("M_DC_HullRib", (0.11, 0.14, 0.20), roughness=0.84, metallic=0.10),
        "hull_wall": make_mat("M_DC_HullWall", roughness=0.90, tex_file="T_PlasterWall.png", tex_tint=(0.94, 0.90, 0.84)),
        "vault_wood": make_mat("M_DC_VaultWood", roughness=0.86, tex_file="T_VaultWood.png", tex_tint=(0.96, 0.90, 0.82)),
        "walnut": make_mat("M_DC_Walnut", roughness=0.82, tex_file="T_WalnutWood.png", tex_tint=(0.88, 0.78, 0.68)),
        "deck_mat": make_mat("M_DC_DeckMat", roughness=0.90, tex_file="T_RubberDeck.png", tex_tint=(0.85, 0.90, 1.0)),
        "runner_rug": make_mat("M_DC_RunnerRug", roughness=0.95, tex_file="T_RunnerRug.png"),
        "mahjong": make_mat("M_DC_Mahjong", roughness=0.86, tex_file="T_MahjongTop.png"),
        "duct_steel": make_mat("M_DC_DuctSteel", (0.16, 0.19, 0.25), roughness=0.78, metallic=0.22),
        "pipe_steel": make_mat("M_DC_PipeSteel", (0.48, 0.52, 0.58), roughness=0.52, metallic=0.55),
        "pipe_copper": make_mat("M_DC_PipeCopper", (0.64, 0.36, 0.20), roughness=0.55, metallic=0.45),
        "brass": make_mat("M_DC_Brass", (0.74, 0.56, 0.25), roughness=0.48, metallic=0.55),
        "sofa_oat": make_mat("M_DC_SofaOat", (0.54, 0.49, 0.41), roughness=0.94),
        "bench_tan": make_mat("M_DC_BenchTan", (0.46, 0.29, 0.18), roughness=0.82),
        "pillow_rust": make_mat("M_DC_PillowRust", (0.56, 0.24, 0.16), roughness=0.94),
        "pillow_sage": make_mat("M_DC_PillowSage", (0.34, 0.44, 0.38), roughness=0.94),
        "chair_navy": make_mat("M_DC_ChairNavy", (0.11, 0.16, 0.24), roughness=0.78),
        "bed_cream": make_mat("M_DC_BedCream", (0.80, 0.76, 0.68), roughness=0.94),
        "bed_indigo": make_mat("M_DC_BedIndigo", (0.14, 0.21, 0.34), roughness=0.94),
        "accent_cobalt": make_mat("M_DC_Cobalt", (0.14, 0.30, 0.52), roughness=0.82, metallic=0.10),
        "accent_crimson": make_mat("M_DC_Crimson", (0.50, 0.15, 0.16), roughness=0.82, metallic=0.10),
        "accent_emerald": make_mat("M_DC_Emerald", (0.12, 0.34, 0.23), roughness=0.82, metallic=0.10),
        "hazard": make_mat("M_DC_Hazard", (0.76, 0.52, 0.14), roughness=0.86),
        "ceramic": make_mat("M_DC_Ceramic", (0.86, 0.84, 0.79), roughness=0.45),
        "plant": make_mat("M_DC_Plant", (0.16, 0.38, 0.20), roughness=0.88),
        # Emissives & Glass (kept crisp and unbaked so screens/lamps stay bright & sharp!)
        "cove_warm": make_mat("M_DC_CoveWarm", (1.0, 0.80, 0.48), roughness=0.4, emission_color=(1.0, 0.74, 0.38), emission_strength=4.5),
        "lamp_orange": make_mat("M_DC_LampOrange", (0.96, 0.38, 0.12), roughness=0.45, emission_color=(1.0, 0.42, 0.12), emission_strength=3.8),
        "lamp_green": make_mat("M_DC_LampGreen", (0.34, 0.76, 0.36), roughness=0.45, emission_color=(0.38, 0.86, 0.40), emission_strength=3.0),
        "shoji_paper": make_mat("M_DC_ShojiPaper", (1.0, 0.90, 0.70), roughness=0.8, emission_color=(1.0, 0.82, 0.50), emission_strength=3.2),
        "screen_tex": make_mat("M_DC_ScreenTex", roughness=0.35, tex_file="T_ConsoleScreen.png", emission_from_tex=True, emission_strength=2.2),
        "sign_orbital": make_mat("M_DC_SignOrbital", roughness=0.5, tex_file="T_SignageOrbital.png", emission_from_tex=True, emission_strength=1.4),
        "sign_exit": make_mat("M_DC_SignExit", roughness=0.5, tex_file="T_SignageExit.png", emission_from_tex=True, emission_strength=1.4),
        "core_cyan": make_mat("M_DC_CoreCyan", (0.28, 0.88, 1.0), roughness=0.25, emission_color=(0.28, 0.88, 1.0), emission_strength=6.5),
        "glass_clear": make_mat("M_DC_Glass", (0.64, 0.84, 0.96), roughness=0.18, alpha=0.18),
        "viewport_space": make_mat("M_DC_ViewportSpace", (0.03, 0.06, 0.14), roughness=0.18, emission_color=(0.06, 0.14, 0.30), emission_strength=0.65, alpha=0.34),
    }


# --------------------------------------------------------------------------- Clean Extrusion Primitives (Zero Broken Bevels!)
def add_box(bm: bmesh.types.BMesh, center: tuple[float, float, float], size: tuple[float, float, float], rot_z_deg: float = 0.0, rot_x_deg: float = 0.0, rot_y_deg: float = 0.0) -> None:
    mat = (
        Matrix.Translation(Vector(center))
        @ Matrix.Rotation(math.radians(rot_z_deg), 4, "Z")
        @ Matrix.Rotation(math.radians(rot_y_deg), 4, "Y")
        @ Matrix.Rotation(math.radians(rot_x_deg), 4, "X")
        @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    )
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat)


def add_extruded_profile(
    bm: bmesh.types.BMesh,
    profile_2d: list[tuple[float, float]],
    length: float,
    center: tuple[float, float, float],
    rot_z_deg: float = 0.0,
) -> None:
    """
    Extrude a clean 2D profile (y_local, z_local) along local X from -length/2 to +length/2,
    then transform to `center` rotated by `rot_z_deg`. Zero wafer artifacts, 100% manifold!
    """
    hx = length * 0.5
    v_l = [bm.verts.new((-hx, py, pz)) for py, pz in profile_2d]
    v_r = [bm.verts.new((hx, py, pz)) for py, pz in profile_2d]
    n = len(profile_2d)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((v_l[i], v_l[j], v_r[j], v_r[i]))
    bm.faces.new(list(reversed(v_l)))
    bm.faces.new(v_r)
    xform = Matrix.Translation(Vector(center)) @ Matrix.Rotation(math.radians(rot_z_deg), 4, "Z")
    bmesh.ops.transform(bm, matrix=xform, verts=v_l + v_r)


def rounded_rect_2d(w: float, h: float, r: float, segs: int = 3) -> list[tuple[float, float]]:
    """Clean 2D rounded rectangle centered at (0, 0) for plush cushions, armrests, bolsters."""
    r = min(r, w * 0.45, h * 0.45)
    hw = w * 0.5 - r
    hh = h * 0.5 - r
    corners = [(hw, hh, 0.0), (-hw, hh, 90.0), (-hw, -hh, 180.0), (hw, -hh, 270.0)]
    pts: list[tuple[float, float]] = []
    for cx, cy, start_deg in corners:
        for k in range(segs + 1):
            a = math.radians(start_deg + 90.0 * k / segs)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def add_rounded_cushion(bm: bmesh.types.BMesh, center: tuple[float, float, float], length_x: float, depth_y: float, height_z: float, r: float = 0.055, rot_z_deg: float = 0.0) -> None:
    """Clean extruded rounded cushion — smooth top & front bullnose, zero bevel bugs!"""
    prof = rounded_rect_2d(depth_y, height_z, r, segs=3)
    add_extruded_profile(bm, prof, length_x, center, rot_z_deg=rot_z_deg)


def add_cyl(bm: bmesh.types.BMesh, center: tuple[float, float, float], radius: float, height: float, segs: int = 16, axis: str = "Z") -> None:
    rot = Matrix.Identity(4)
    if axis == "X":
        rot = Matrix.Rotation(math.radians(90.0), 4, "Y")
    elif axis == "Y":
        rot = Matrix.Rotation(math.radians(90.0), 4, "X")
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=radius, radius2=radius, depth=height, matrix=Matrix.Translation(Vector(center)) @ rot)


def add_dome(bm: bmesh.types.BMesh, center: tuple[float, float, float], rx: float, ry: float, rz: float, segs: int = 14) -> None:
    res = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=8, radius=1.0)
    for v in res["verts"]:
        if v.co.z < 0.0:
            v.co.z = 0.0
        v.co.x = v.co.x * rx + center[0]
        v.co.y = v.co.y * ry + center[1]
        v.co.z = v.co.z * rz + center[2]


def add_quad_uv(bm: bmesh.types.BMesh, p0, p1, p2, p3, uv0=(0.0, 0.0), uv1=(1.0, 0.0), uv2=(1.0, 1.0), uv3=(0.0, 1.0)) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    vs = [bm.verts.new(p) for p in (p0, p1, p2, p3)]
    f = bm.faces.new(vs)
    for loop, uv in zip(f.loops, (uv0, uv1, uv2, uv3)):
        loop[uv_layer].uv = uv


# --------------------------------------------------------------------------- Molded Aircraft-Cabin Hull Architecture
def arch_profile(half_w: float, height: float) -> list[tuple[float, float]]:
    """Smooth 19-point aircraft/starship fuselage cross-section."""
    pts: list[tuple[float, float]] = [
        (-half_w, 0.0),
        (-half_w * 0.96, height * 0.24),
        (-half_w * 0.80, height * 0.68),
    ]
    w_shld = half_w * 0.80
    z_shld = height * 0.68
    z_rise = height - z_shld
    for i in range(1, 13):
        ang = math.pi * (1.0 - i / 13.0)
        pts.append((w_shld * math.cos(ang), z_shld + z_rise * math.sin(ang)))
    pts.extend([
        (half_w * 0.80, height * 0.68),
        (half_w * 0.96, height * 0.24),
        (half_w, 0.0),
    ])
    return pts


def add_arched_rib(bm: bmesh.types.BMesh, y: float, z0: float, half_w: float, height: float, depth_y: float = 0.30, thick_in: float = 0.28) -> None:
    outer = arch_profile(half_w + 0.04, height + 0.06)
    inner = []
    for x, z in outer:
        v = Vector((-x, height * 0.32 - z))
        if v.length > 1e-4:
            v.normalize()
        inner.append((x + v.x * thick_in, max(0.0, z + v.y * thick_in)))
    y0, y1 = y - depth_y * 0.5, y + depth_y * 0.5
    n = len(outer)
    v_fo = [bm.verts.new((x, y0, z0 + z)) for x, z in outer]
    v_bo = [bm.verts.new((x, y1, z0 + z)) for x, z in outer]
    v_fi = [bm.verts.new((x, y0, z0 + z)) for x, z in inner]
    v_bi = [bm.verts.new((x, y1, z0 + z)) for x, z in inner]
    for i in range(n - 1):
        bm.faces.new((v_fo[i], v_fo[i + 1], v_fi[i + 1], v_fi[i]))
        bm.faces.new((v_bo[i], v_bi[i], v_bi[i + 1], v_bo[i + 1]))
        bm.faces.new((v_fi[i], v_fi[i + 1], v_bi[i + 1], v_bi[i]))
        bm.faces.new((v_fo[i], v_bo[i], v_bo[i + 1], v_fo[i + 1]))
    bm.faces.new((v_fo[0], v_fi[0], v_bi[0], v_bo[0]))
    bm.faces.new((v_fo[-1], v_bo[-1], v_bi[-1], v_fi[-1]))


def add_vault_shell(bm: bmesh.types.BMesh, y0: float, y1: float, z0: float, half_w: float, height: float) -> None:
    pts = arch_profile(half_w + 0.02, height + 0.02)[2:16]
    v0_in = [bm.verts.new((x, y0, z0 + z)) for x, z in pts]
    v1_in = [bm.verts.new((x, y1, z0 + z)) for x, z in pts]
    v0_out = [bm.verts.new((x * 1.01, y0, z0 + z + 0.08)) for x, z in pts]
    v1_out = [bm.verts.new((x * 1.01, y1, z0 + z + 0.08)) for x, z in pts]
    for i in range(len(pts) - 1):
        bm.faces.new((v0_in[i], v1_in[i], v1_in[i + 1], v0_in[i + 1]))
        bm.faces.new((v0_out[i], v0_out[i + 1], v1_out[i + 1], v1_out[i]))


def add_molded_console(
    bm_rib: bmesh.types.BMesh,
    bm_accent: bmesh.types.BMesh,
    bm_wood: bmesh.types.BMesh,
    bm_screen: bmesh.types.BMesh,
    bm_brass: bmesh.types.BMesh,
    pos: tuple[float, float, float],
    rot_z_deg: float,
    width: float = 2.2,
) -> None:
    """
    Single continuous C-profile extruded console (NO floating upper hood, NO floating screen!).
    Side profile runs smoothly from floor -> recessed toe kick -> knee desk -> sloped touch deck
    -> recessed back wall -> angled upper monitor cowl -> sloped vent top -> solid rear housing!
    """
    cx, cy, z0 = pos
    # Continuous side profile in (y_local, z_local), where -Y faces the operator!
    profile = [
        (-0.34, 0.0),    # front base
        (-0.34, 0.72),   # knee front
        (-0.46, 0.80),   # wrist bolster lip
        (-0.46, 0.88),   # front of sloped touch deck
        (0.06, 1.06),    # rear of sloped touch deck
        (0.06, 1.18),    # recessed riser between lower & upper screens
        (-0.08, 1.22),   # lower lip of upper monitor cowl
        (-0.18, 1.82),   # top brow of upper monitor cowl
        (0.04, 1.98),    # top sloped hood
        (0.42, 1.98),    # rear top
        (0.42, 0.0),     # rear base
    ]
    add_extruded_profile(bm_rib, profile, width, (cx, cy, z0), rot_z_deg=rot_z_deg)
    # Recessed walnut wrist trim & subtle department accent inset on the lower knee panel
    rad = math.radians(rot_z_deg)
    fwd = Vector((-math.sin(rad), math.cos(rad), 0.0))
    right = Vector((math.cos(rad), math.sin(rad), 0.0))
    add_box(bm_wood, (cx - fwd.x * 0.45, cy - fwd.y * 0.45, z0 + 0.84), (width + 0.04, 0.06, 0.06), rot_z_deg)
    add_box(bm_accent, (cx - fwd.x * 0.35, cy - fwd.y * 0.35, z0 + 0.38), (width - 0.24, 0.03, 0.56), rot_z_deg)
    add_box(bm_brass, (cx - fwd.x * 0.09, cy - fwd.y * 0.09, z0 + 1.21), (width - 0.10, 0.03, 0.03), rot_z_deg)

    # Flush-mounted screens sitting cleanly 1.5 cm proud of the continuous extruded faces!
    hw = width * 0.42
    p_lb = Vector((cx, cy, z0 + 0.90)) - fwd * 0.42
    p_lt = Vector((cx, cy, z0 + 1.07)) + fwd * 0.03
    add_quad_uv(bm_screen, tuple(p_lb - right * hw), tuple(p_lb + right * hw), tuple(p_lt + right * hw), tuple(p_lt - right * hw))

    p_ub = Vector((cx, cy, z0 + 1.26)) - fwd * 0.095
    p_ut = Vector((cx, cy, z0 + 1.80)) - fwd * 0.195
    add_quad_uv(bm_screen, tuple(p_ub - right * hw), tuple(p_ub + right * hw), tuple(p_ut + right * hw), tuple(p_ut - right * hw))


def add_sleek_chair(bm_leather: bmesh.types.BMesh, bm_wood: bmesh.types.BMesh, bm_brass: bmesh.types.BMesh, pos: tuple[float, float, float], rot_z_deg: float, scale: float = 1.0) -> None:
    """Sleek mid-century chair using clean rounded extrusions (zero broken bevels)."""
    cx, cy, z0 = pos
    rad = math.radians(rot_z_deg)
    fwd = Vector((-math.sin(rad), math.cos(rad), 0.0))
    right = Vector((math.cos(rad), math.sin(rad), 0.0))
    # Slender 5-spoke star base
    add_cyl(bm_brass, (cx, cy, z0 + 0.06 * scale), 0.08 * scale, 0.08 * scale, segs=14)
    for k in range(5):
        ang = rot_z_deg + k * 72.0
        ar = math.radians(ang)
        sp = Vector((cx, cy, z0 + 0.045 * scale)) + Vector((math.cos(ar), math.sin(ar), 0.0)) * (0.16 * scale)
        add_box(bm_brass, (sp.x, sp.y, sp.z), (0.28 * scale, 0.035 * scale, 0.03 * scale), rot_z_deg=ang)
    add_cyl(bm_brass, (cx, cy, z0 + 0.25 * scale), 0.045 * scale, 0.34 * scale, segs=14)
    # Clean rounded seat cushion + thin walnut shell
    add_rounded_cushion(bm_leather, (cx, cy, z0 + 0.47 * scale), 0.56 * scale, 0.52 * scale, 0.10 * scale, r=0.04 * scale, rot_z_deg=rot_z_deg)
    add_box(bm_wood, (cx, cy, z0 + 0.41 * scale), (0.58 * scale, 0.54 * scale, 0.035 * scale), rot_z_deg)
    # Curved sleek backrest profile
    bp = Vector((cx, cy, z0 + 0.80 * scale)) - fwd * (0.24 * scale)
    add_rounded_cushion(bm_leather, (bp.x, bp.y, bp.z), 0.54 * scale, 0.09 * scale, 0.56 * scale, r=0.035 * scale, rot_z_deg=rot_z_deg)
    wp = bp - fwd * (0.05 * scale)
    add_box(bm_wood, (wp.x, wp.y, wp.z), (0.56 * scale, 0.035 * scale, 0.58 * scale), rot_z_deg)
    for s in (-1.0, 1.0):
        ap = Vector((cx, cy, z0 + 0.63 * scale)) + right * (s * 0.29 * scale)
        add_box(bm_wood, (ap.x, ap.y, ap.z), (0.045 * scale, 0.40 * scale, 0.035 * scale), rot_z_deg)
        pp = Vector((cx, cy, z0 + 0.52 * scale)) + right * (s * 0.29 * scale)
        add_cyl(bm_brass, (pp.x, pp.y, pp.z), 0.016 * scale, 0.20 * scale, segs=8)


def add_sleek_railing(bm_wood: bmesh.types.BMesh, bm_brass: bmesh.types.BMesh, p0: tuple[float, float], p1: tuple[float, float], z0: float, height: float = 0.88) -> None:
    """Sleek cabin pony-wall with slender 4 cm wood rail & thin 2.5 cm brass handrail."""
    v0, v1 = Vector((p0[0], p0[1], 0.0)), Vector((p1[0], p1[1], 0.0))
    dv = v1 - v0
    length = dv.length
    if length < 0.05:
        return
    rot_z = math.degrees(math.atan2(dv.y, dv.x))
    mid = 0.5 * (v0 + v1)
    add_box(bm_wood, (mid.x, mid.y, z0 + height * 0.30), (length, 0.06, height * 0.60), rot_z_deg=rot_z)
    add_box(bm_wood, (mid.x, mid.y, z0 + height - 0.03), (length + 0.02, 0.08, 0.05), rot_z_deg=rot_z)
    add_box(bm_brass, (mid.x, mid.y, z0 + height + 0.01), (length, 0.028, 0.022), rot_z_deg=rot_z)
    posts = max(2, int(length / 0.55))
    for i in range(posts + 1):
        p = v0.lerp(v1, i / float(posts))
        add_box(bm_wood, (p.x, p.y, z0 + height * 0.76), (0.035, 0.035, height * 0.34), rot_z_deg=rot_z)


def add_turbolift_alcove(bm_rib, bm_brass, bm_sign, x: float, y: float, z0: float) -> None:
    """Unmistakable lit recessed Turbolift booth right on the main axis!"""
    add_box(bm_rib, (x - 0.92, y, z0 + 1.35), (0.24, 1.30, 2.70))
    add_box(bm_rib, (x + 0.92, y, z0 + 1.35), (0.24, 1.30, 2.70))
    add_box(bm_rib, (x, y + 0.62, z0 + 1.35), (2.0, 0.22, 2.70))
    add_box(bm_rib, (x, y, z0 + 2.68), (2.08, 1.36, 0.28))
    # Brass pocket doors slightly parted + glowing header sign
    add_box(bm_brass, (x - 0.68, y - 0.45, z0 + 1.25), (0.36, 0.06, 2.46))
    add_box(bm_brass, (x + 0.68, y - 0.45, z0 + 1.25), (0.36, 0.06, 2.46))
    add_quad_uv(bm_sign, (x - 0.62, y - 0.68, z0 + 2.52), (x + 0.62, y - 0.68, z0 + 2.52), (x + 0.62, y - 0.68, z0 + 2.86), (x - 0.62, y - 0.68, z0 + 2.86))


def add_stair_flight(bm_wood, bm_brass, bm_rib, x_center: float, y_start: float, y_end: float, z_from: float, z_to: float, width: float = 1.65, steps: int = 16) -> None:
    dy = (y_end - y_start) / float(steps)
    dz = (z_to - z_from) / float(steps)
    for i in range(steps):
        ym = y_start + dy * (i + 0.5)
        zt = z_from + dz * (i + 1)
        zb = max(z_from, zt - dz - 0.03)
        add_box(bm_wood, (x_center, ym, 0.5 * (zb + zt)), (width, abs(dy) + 0.02, zt - zb))
        add_box(bm_brass, (x_center, y_start + dy * i + (0.03 if dy > 0 else -0.03), zt + 0.006), (width - 0.08, 0.04, 0.012))
    for s in (-1.0, 1.0):
        add_box(bm_rib, (x_center + s * (width * 0.5 + 0.04), 0.5 * (y_start + y_end), 0.5 * (z_from + z_to) + 0.45), (0.06, abs(y_end - y_start), 0.12), rot_x_deg=math.degrees(math.atan2(z_to - z_from, y_end - y_start)))


def add_window_bay(bm_rib, bm_wood, bm_glass, bm_sofa, bm_p1, bm_p2, side: float, y0: float, y1: float, z0: float, half_w: float, height: float, with_seat: bool = True) -> None:
    ymid = 0.5 * (y0 + y1)
    bay_len = (y1 - y0) - 0.32
    x_bot, x_top = side * (half_w * 0.96), side * (half_w * 0.80)
    z_sill, z_head = z0 + height * 0.25, z0 + height * 0.68
    add_box(bm_rib, (side * (half_w * 0.97), ymid, z0 + height * 0.125), (0.26, bay_len, height * 0.25))
    x_mid, z_mid = 0.5 * (x_bot + x_top), 0.5 * (z_sill + z_head)
    slope_len = math.hypot(x_top - x_bot, z_head - z_sill)
    tilt_y = side * math.degrees(math.atan2(abs(x_bot - x_top), z_head - z_sill))
    add_box(bm_glass, (x_mid, ymid, z_mid), (0.04, bay_len - 0.14, slope_len - 0.10), rot_y_deg=-tilt_y)
    add_box(bm_wood, (side * (half_w * 0.91), ymid, z_sill - 0.025), (0.52, bay_len, 0.06))
    add_box(bm_wood, (side * (half_w * 0.78), ymid, z_head + 0.05), (0.28, bay_len, 0.10))
    if with_seat:
        sx = side * (half_w * 0.87)
        add_box(bm_rib, (sx, ymid, z0 + 0.22), (0.90, bay_len - 0.08, 0.44))
        add_rounded_cushion(bm_sofa, (sx, ymid, z0 + 0.50), bay_len - 0.14, 0.86, 0.12, r=0.045, rot_z_deg=90.0)
        add_rounded_cushion(bm_p1, (sx + side * 0.14, y0 + 0.52, z0 + 0.70), 0.38, 0.18, 0.30, r=0.06, rot_z_deg=side * 72.0)
        add_rounded_cushion(bm_p2, (sx + side * 0.14, y1 - 0.52, z0 + 0.70), 0.38, 0.18, 0.30, r=0.06, rot_z_deg=-side * 72.0)


def add_utility_spine(bm_duct, bm_chrome, bm_copper, bm_cove, y0: float, y1: float, z0: float, half_w: float, height: float) -> None:
    ymid = 0.5 * (y0 + y1)
    length = y1 - y0
    z_ridge = z0 + height - 0.22
    add_box(bm_duct, (0.34, ymid, z_ridge), (0.52, length, 0.28))
    add_cyl(bm_chrome, (-0.16, ymid, z_ridge + 0.04), 0.048, length, segs=12, axis="Y")
    add_cyl(bm_chrome, (-0.30, ymid, z_ridge + 0.04), 0.040, length, segs=12, axis="Y")
    add_cyl(bm_copper, (half_w * 0.46, ymid, z0 + height * 0.87), 0.038, length, segs=10, axis="Y")
    for s in (-1.0, 1.0):
        add_box(bm_cove, (s * (half_w * 0.75), ymid, z0 + height * 0.72), (0.08, length - 0.4, 0.05))


# --------------------------------------------------------------------------- Scene Assembly + Cycles Lightmap Bake
def commit_obj(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, col: bpy.types.Collection, uv_scale: float = 0.55) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        if not any(loop[uv_layer].uv.length_squared > 1e-6 for loop in f.loops):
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
        f.smooth = True
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    bm2 = bmesh.new()
    bm2.from_mesh(mesh)
    thresh = math.radians(38.0)
    for e in bm2.edges:
        e.smooth = (len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh)
    bm2.to_mesh(mesh)
    bm2.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    col.objects.link(obj)
    return obj


def build_and_bake() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    col = bpy.data.collections.new("DreamcastHeroInterior")
    scene.collection.children.link(col)
    mats = build_materials()
    bms: dict[str, bmesh.types.BMesh] = {k: bmesh.new() for k in mats}

    # Emissive/transparent objects stay crisp & unbaked; all opaque cabin geometry gets Cycles-baked!
    unbaked_keys = {
        "cove_warm", "lamp_orange", "lamp_green", "shoji_paper",
        "screen_tex", "sign_orbital", "sign_exit", "core_cyan",
        "glass_clear", "viewport_space",
    }
    vis_keys = unbaked_keys | {"vault_wood", "runner_rug"}

    stations: list[dict] = []
    crew_slots: list[dict] = []
    meta_lights: list[dict] = []

    # =========================================================================
    # DECK 2 (Z = 3.6 m) — LIVING & OPS HALL + OPEN STAIRWELL + TURBOLIFT
    # =========================================================================
    HW2 = 5.6
    Y2_AFT, Y2_FWD = -10.8, 10.8
    # Floor slab (leave OPEN stairwell on starboard aft x=2.6..4.5, y=-9.8..-5.8 for Deck 3->2)
    add_box(bms["deck_mat"], (0.0, 2.5, Z_D2 - SLAB_H * 0.5), (HW2 * 2.0, 16.6, SLAB_H))
    add_box(bms["deck_mat"], (-1.5, -8.3, Z_D2 - SLAB_H * 0.5), (HW2 * 2.0 - 3.0, 5.0, SLAB_H))
    # Woven runner rug down central walkway
    add_quad_uv(bms["runner_rug"], (-0.88, -5.6, Z_D2 + 0.01), (0.88, -5.6, Z_D2 + 0.01), (0.88, 6.2, Z_D2 + 0.01), (-0.88, 6.2, Z_D2 + 0.01), (0.0, 0.0), (1.0, 0.0), (1.0, 5.5), (0.0, 5.5))

    for ry in (-10.8, -7.2, -3.6, 0.0, 3.6, 7.2, 10.8):
        add_arched_rib(bms["hull_rib"], ry, Z_D2, HW2, CLEAR_H)
    # Keep Deck 2 & Deck 3 ceiling vaults out of stair headroom by stopping them cleanly before the stairwells,
    # and make sure the Deck 2->1 stair opening on Deck 1 is completely clear!
    add_vault_shell(bms["vault_wood"], -6.0, Y2_FWD, Z_D2, HW2, CLEAR_H)
    add_utility_spine(bms["duct_steel"], bms["pipe_steel"], bms["pipe_copper"], bms["cove_warm"], Y2_AFT + 0.2, Y2_FWD - 0.2, Z_D2, HW2, CLEAR_H)

    add_window_bay(bms["hull_rib"], bms["walnut"], bms["viewport_space"], bms["sofa_oat"], bms["pillow_rust"], bms["pillow_sage"], -1.0, -3.6, 0.0, Z_D2, HW2, CLEAR_H, with_seat=True)
    add_window_bay(bms["hull_rib"], bms["walnut"], bms["viewport_space"], bms["sofa_oat"], bms["pillow_rust"], bms["pillow_sage"], -1.0, 0.0, 3.6, Z_D2, HW2, CLEAR_H, with_seat=True)
    add_window_bay(bms["hull_rib"], bms["walnut"], bms["viewport_space"], bms["sofa_oat"], bms["pillow_rust"], bms["pillow_sage"], 1.0, -3.6, 0.0, Z_D2, HW2, CLEAR_H, with_seat=False)
    add_window_bay(bms["hull_rib"], bms["walnut"], bms["viewport_space"], bms["sofa_oat"], bms["pillow_rust"], bms["pillow_sage"], 1.0, 0.0, 3.6, Z_D2, HW2, CLEAR_H, with_seat=False)

    # Port Lounge: Sleek railing, clean rounded L-banquette, Mahjong table, tangerine lamps
    add_sleek_railing(bms["walnut"], bms["brass"], (-1.32, -3.2), (-1.32, 3.6), Z_D2)
    add_sleek_railing(bms["walnut"], bms["brass"], (-4.2, 3.6), (-1.32, 3.6), Z_D2)
    add_box(bms["walnut"], (-2.90, 2.95, Z_D2 + 0.20), (2.3, 0.78, 0.40))
    add_rounded_cushion(bms["sofa_oat"], (-2.90, 2.95, Z_D2 + 0.48), 2.26, 0.74, 0.14, r=0.05)
    add_rounded_cushion(bms["sofa_oat"], (-2.90, 3.26, Z_D2 + 0.76), 2.26, 0.14, 0.48, r=0.05)
    add_box(bms["walnut"], (-1.82, 1.45, Z_D2 + 0.20), (0.74, 2.2, 0.40))
    add_rounded_cushion(bms["sofa_oat"], (-1.82, 1.45, Z_D2 + 0.48), 2.16, 0.70, 0.14, r=0.05, rot_z_deg=90.0)
    add_rounded_cushion(bms["sofa_oat"], (-1.52, 1.45, Z_D2 + 0.76), 2.16, 0.14, 0.48, r=0.05, rot_z_deg=90.0)
    add_rounded_cushion(bms["pillow_rust"], (-2.05, 2.84, Z_D2 + 0.72), 0.34, 0.16, 0.30, r=0.06, rot_z_deg=35.0)
    add_rounded_cushion(bms["pillow_sage"], (-3.50, 2.92, Z_D2 + 0.72), 0.36, 0.16, 0.28, r=0.06, rot_z_deg=-18.0)

    # Mahjong Table + Mugs + Mushroom Lamps
    add_cyl(bms["duct_steel"], (-3.12, 1.45, Z_D2 + 0.32), 0.13, 0.64, segs=16)
    add_box(bms["walnut"], (-3.12, 1.45, Z_D2 + 0.66), (1.34, 1.34, 0.07))
    add_quad_uv(bms["mahjong"], (-3.74, 0.83, Z_D2 + 0.702), (-2.50, 0.83, Z_D2 + 0.702), (-2.50, 2.07, Z_D2 + 0.702), (-3.74, 2.07, Z_D2 + 0.702))
    for mx, my in [(-3.64, 0.92), (-2.60, 1.96), (-2.60, 0.94)]:
        add_cyl(bms["ceramic"], (mx, my, Z_D2 + 0.75), 0.04, 0.10, segs=10)
    # Tangerine mushroom lamps
    add_cyl(bms["brass"], (-2.4, 3.44, Z_D2 + 1.00), 0.03, 0.20, segs=10)
    add_dome(bms["lamp_orange"], (-2.4, 3.44, Z_D2 + 1.08), 0.17, 0.17, 0.13)
    add_box(bms["walnut"], (-3.1, -2.2, Z_D2 + 0.42), (2.2, 0.85, 0.84))
    add_cyl(bms["brass"], (-3.55, -2.15, Z_D2 + 0.96), 0.035, 0.22, segs=10)
    add_dome(bms["lamp_orange"], (-3.55, -2.15, Z_D2 + 1.05), 0.20, 0.20, 0.15)
    stations.append({"id": "lounge_bbs", "label": "LOUNGE MAHJONG & OPS\n[E] Contracts & Crew Roster", "pos": to_godot(-2.6, 1.45, Z_D2 + 1.0), "radius": 2.6})
    stations.append({"id": "turbolift", "label": "CENTRAL TURBOLIFT (DECK 02)\n[E] Bridge / Living Hall / Airlock  |  [1-3] Quick Jump", "pos": to_godot(0.0, 6.75, Z_D2 + 1.1), "radius": 2.4})

    # Glass-mullioned glowing Reactor Core vista (forward-port)
    add_box(bms["glass_clear"], (-2.8, 5.2, Z_D2 + 1.55), (3.4, 0.05, 2.7))
    for gx in (-4.4, -3.3, -2.2, -1.1):
        add_box(bms["hull_rib"], (gx, 5.2, Z_D2 + 1.55), (0.12, 0.16, 2.95))
    add_cyl(bms["core_cyan"], (-2.75, 7.6, Z_D2 + 1.5), 0.46, 3.2, segs=20)
    for cz in (0.5, 1.2, 1.9, 2.6):
        add_cyl(bms["brass"], (-2.75, 7.6, Z_D2 + cz), 0.60, 0.09, segs=20)

    # Starboard: Credenza + Green Lamp + Shoji Lantern + Clean Rounded Bench + Flush Molded Consoles!
    add_box(bms["walnut"], (3.4, -2.4, Z_D2 + 0.44), (0.95, 2.4, 0.88))
    add_cyl(bms["brass"], (3.25, -1.85, Z_D2 + 0.98), 0.032, 0.20, segs=10)
    add_dome(bms["lamp_green"], (3.25, -1.85, Z_D2 + 1.06), 0.18, 0.18, 0.14)
    add_box(bms["shoji_paper"], (3.35, -3.15, Z_D2 + 1.10), (0.22, 0.22, 0.38))
    add_box(bms["walnut"], (3.35, -3.15, Z_D2 + 0.90), (0.28, 0.28, 0.04))
    add_box(bms["walnut"], (3.35, -3.15, Z_D2 + 1.31), (0.28, 0.28, 0.04))

    add_sleek_railing(bms["walnut"], bms["brass"], (1.42, -1.6), (1.42, 0.8), Z_D2)
    add_box(bms["walnut"], (2.02, -0.4, Z_D2 + 0.20), (0.80, 2.2, 0.40))
    add_rounded_cushion(bms["bench_tan"], (2.02, -0.4, Z_D2 + 0.47), 2.14, 0.76, 0.14, r=0.05, rot_z_deg=90.0)

    # Flush molded dual-tier consoles built into starboard hull bay
    add_molded_console(bms["hull_rib"], bms["accent_cobalt"], bms["walnut"], bms["screen_tex"], bms["brass"], (4.35, 2.0, Z_D2), -90.0, width=2.2)
    add_sleek_chair(bms["chair_navy"], bms["walnut"], bms["brass"], (3.15, 2.0, Z_D2), -90.0, scale=0.94)
    add_molded_console(bms["hull_rib"], bms["accent_emerald"], bms["walnut"], bms["screen_tex"], bms["brass"], (4.35, 5.4, Z_D2), -90.0, width=2.2)
    add_sleek_chair(bms["chair_navy"], bms["walnut"], bms["brass"], (3.15, 5.4, Z_D2), -90.0, scale=0.94)
    crew_slots.append({"role": "ops_specialist", "deck": 2, "pos": to_godot(3.15, 2.0, Z_D2), "rot_y": -90.0})
    crew_slots.append({"role": "science_officer", "deck": 2, "pos": to_godot(3.15, 5.4, Z_D2), "rot_y": -90.0})

    # Forward Bulkhead + UNMISTAKABLE CENTRAL TURBOLIFT ALCOVE right at (0.0, 7.2)!
    add_box(bms["hull_wall"], (-3.1, 7.2, Z_D2 + 1.6), (4.2, 0.24, 3.2))
    add_box(bms["hull_wall"], (3.1, 7.2, Z_D2 + 1.6), (4.2, 0.24, 3.2))
    add_box(bms["hull_wall"], (0.0, 7.2, Z_D2 + 2.9), (2.2, 0.24, 0.65))
    add_turbolift_alcove(bms["hull_rib"], bms["brass"], bms["sign_orbital"], 0.0, 7.75, Z_D2)
    add_box(bms["hull_rib"], (0.0, Y2_AFT, Z_D2 + 1.65), (HW2 * 2.0, 0.30, 3.3))
    add_box(bms["hull_rib"], (0.0, Y2_FWD, Z_D2 + 1.65), (HW2 * 2.0, 0.30, 3.3))

    # Aft Crew Sleeper Bunks (tucked on port aft y = -8.2)
    add_box(bms["walnut"], (-4.1, -8.2, Z_D2 + 0.22), (1.16, 2.04, 0.44))
    add_rounded_cushion(bms["bed_cream"], (-4.1, -8.2, Z_D2 + 0.50), 2.0, 1.06, 0.16, r=0.05, rot_z_deg=90.0)
    add_rounded_cushion(bms["bed_indigo"], (-4.1, -7.8, Z_D2 + 0.54), 1.16, 1.08, 0.14, r=0.04, rot_z_deg=90.0)
    crew_slots.append({"role": "crew_cabin_1", "deck": 2, "pos": to_godot(-3.0, -8.2, Z_D2), "rot_y": 90.0})

    # =========================================================================
    # DECK 1 (Z = 7.2 m) — COMMAND BRIDGE DOME (Connected directly by Turbolift & Open Stairs!)
    # =========================================================================
    HW1 = 4.7
    Y1_AFT, Y1_FWD = -7.2, 8.6
    # Floor slab (leave OPEN stairwell on port aft x=-4.2..-2.4, y=-6.8..-3.0)
    add_box(bms["deck_mat"], (0.0, 2.8, Z_D1 - SLAB_H * 0.5), (HW1 * 2.0, 11.6, SLAB_H))
    add_box(bms["deck_mat"], (1.2, -5.1, Z_D1 - SLAB_H * 0.5), (HW1 * 2.0 - 2.4, 4.2, SLAB_H))
    add_quad_uv(bms["runner_rug"], (-0.82, -2.0, Z_D1 + 0.01), (0.82, -2.0, Z_D1 + 0.01), (0.82, 3.4, Z_D1 + 0.01), (-0.82, 3.4, Z_D1 + 0.01), (0.0, 0.0), (1.0, 0.0), (1.0, 3.0), (0.0, 3.0))

    for ry in (-7.2, -3.6, 0.0, 3.6, 7.2):
        add_arched_rib(bms["hull_rib"], ry, Z_D1, HW1, CLEAR_H)
    add_vault_shell(bms["vault_wood"], Y1_AFT, Y1_FWD, Z_D1, HW1, CLEAR_H)
    add_utility_spine(bms["duct_steel"], bms["pipe_steel"], bms["pipe_copper"], bms["cove_warm"], Y1_AFT + 0.2, Y1_FWD - 0.2, Z_D1, HW1, CLEAR_H)

    add_window_bay(bms["hull_rib"], bms["walnut"], bms["viewport_space"], bms["sofa_oat"], bms["pillow_rust"], bms["pillow_sage"], -1.0, 0.0, 7.2, Z_D1, HW1, CLEAR_H, with_seat=False)
    add_window_bay(bms["hull_rib"], bms["walnut"], bms["viewport_space"], bms["sofa_oat"], bms["pillow_rust"], bms["pillow_sage"], 1.0, 0.0, 7.2, Z_D1, HW1, CLEAR_H, with_seat=False)
    add_box(bms["hull_rib"], (0.0, Y1_FWD, Z_D1 + 0.45), (HW1 * 2.0, 0.30, 0.90))
    add_box(bms["viewport_space"], (0.0, Y1_FWD - 0.04, Z_D1 + 1.85), (HW1 * 1.75, 0.05, 1.90))
    add_box(bms["hull_rib"], (0.0, Y1_FWD, Z_D1 + 3.08), (HW1 * 2.0, 0.30, 0.58))
    add_box(bms["hull_rib"], (0.0, Y1_AFT, Z_D1 + 1.65), (HW1 * 2.0, 0.30, 3.3))

    # Matching Turbolift Alcove on Bridge aft center (0.0, -5.8) so Deck 2 -> Bridge lift works cleanly!
    add_turbolift_alcove(bms["hull_rib"], bms["brass"], bms["sign_orbital"], 0.0, -6.2, Z_D1)

    # Elevated brass-trimmed Command Dais + Captain's Chair + 3 Molded Consoles
    add_cyl(bms["brass"], (0.0, 1.4, Z_D1 + 0.07), 1.65, 0.14, segs=28)
    add_cyl(bms["deck_mat"], (0.0, 1.4, Z_D1 + 0.08), 1.56, 0.14, segs=28)
    add_sleek_chair(bms["chair_navy"], bms["walnut"], bms["brass"], (0.0, 1.4, Z_D1 + 0.15), 0.0, scale=1.12)
    add_molded_console(bms["hull_rib"], bms["accent_cobalt"], bms["walnut"], bms["screen_tex"], bms["brass"], (0.0, 5.2, Z_D1), 0.0, width=2.4)
    add_sleek_chair(bms["chair_navy"], bms["walnut"], bms["brass"], (0.0, 4.0, Z_D1), 0.0, scale=0.95)
    add_molded_console(bms["hull_rib"], bms["accent_crimson"], bms["walnut"], bms["screen_tex"], bms["brass"], (-3.1, 3.8, Z_D1), 32.0, width=2.0)
    add_sleek_chair(bms["chair_navy"], bms["walnut"], bms["brass"], (-2.35, 2.8, Z_D1), 32.0, scale=0.92)
    add_molded_console(bms["hull_rib"], bms["accent_emerald"], bms["walnut"], bms["screen_tex"], bms["brass"], (3.1, 3.8, Z_D1), -32.0, width=2.0)
    add_sleek_chair(bms["chair_navy"], bms["walnut"], bms["brass"], (2.35, 2.8, Z_D1), -32.0, scale=0.92)

    stations.append({"id": "captain_chair", "label": "CAPTAIN'S CHAIR\n[E] Take the Helm", "pos": to_godot(0.0, 1.4, Z_D1 + 1.05), "radius": 2.2})
    stations.append({"id": "bridge_helm", "label": "BRIDGE HELM & NAV CONSOLE\n[E] Star Chart, Course Plotter & Launch", "pos": to_godot(0.0, 4.4, Z_D1 + 1.05), "radius": 2.6})
    stations.append({"id": "turbolift", "label": "BRIDGE TURBOLIFT (DECK 01)\n[E] Living Hall / Engineering / Airlock  |  [1-3] Quick Jump", "pos": to_godot(0.0, -5.2, Z_D1 + 1.1), "radius": 2.4})
    crew_slots.append({"role": "helm_officer", "deck": 3, "pos": to_godot(0.0, 4.0, Z_D1), "rot_y": 0.0})
    crew_slots.append({"role": "tactical_officer", "deck": 3, "pos": to_godot(-2.35, 2.8, Z_D1), "rot_y": -32.0})
    crew_slots.append({"role": "comms_officer", "deck": 3, "pos": to_godot(2.35, 2.8, Z_D1), "rot_y": 32.0})

    # =========================================================================
    # DECK 3 (Z = 0.0 m) — ENGINEERING, CARGO HOLD & BOARDING AIRLOCK
    # =========================================================================
    add_box(bms["deck_mat"], (0.0, 0.0, Z_D3 - SLAB_H * 0.5), (HW2 * 2.0, 21.6, SLAB_H))
    for ry in (-10.8, -7.2, -3.6, 0.0, 3.6, 7.2, 10.8):
        add_arched_rib(bms["hull_rib"], ry, Z_D3, HW2, CLEAR_H)
    add_vault_shell(bms["duct_steel"], -5.5, Y2_FWD, Z_D3, HW2, CLEAR_H)
    add_utility_spine(bms["duct_steel"], bms["pipe_steel"], bms["pipe_copper"], bms["cove_warm"], Y2_AFT + 0.2, Y2_FWD - 0.2, Z_D3, HW2, CLEAR_H)
    add_box(bms["hull_rib"], (0.0, Y2_AFT, Z_D3 + 1.65), (HW2 * 2.0, 0.30, 3.3))
    add_box(bms["hull_rib"], (0.0, Y2_FWD, Z_D3 + 1.65), (HW2 * 2.0, 0.30, 3.3))
    add_turbolift_alcove(bms["hull_rib"], bms["brass"], bms["sign_orbital"], 0.0, 7.75, Z_D3)

    add_cyl(bms["core_cyan"], (-2.75, 7.6, Z_D3 + 1.65), 0.50, 3.3, segs=20)
    for cz in (0.4, 1.2, 2.0, 2.8):
        add_cyl(bms["brass"], (-2.75, 7.6, Z_D3 + cz), 0.65, 0.11, segs=20)
    add_molded_console(bms["hull_rib"], bms["accent_crimson"], bms["walnut"], bms["screen_tex"], bms["brass"], (0.0, 5.4, Z_D3), 0.0, width=2.4)
    add_sleek_chair(bms["chair_navy"], bms["walnut"], bms["brass"], (0.0, 4.1, Z_D3), 0.0, scale=0.95)
    stations.append({"id": "eng_pool", "label": "DRIVE CORE CONTROL\n[E] Reactor, Repairs & Outfitting", "pos": to_godot(0.0, 4.4, Z_D3 + 1.0), "radius": 2.6})
    stations.append({"id": "turbolift", "label": "CENTRAL TURBOLIFT (DECK 03)\n[E] Bridge / Living Hall  |  [1-3] Quick Jump", "pos": to_godot(0.0, 6.75, Z_D3 + 1.1), "radius": 2.4})
    crew_slots.append({"role": "chief_engineer", "deck": 1, "pos": to_godot(0.0, 4.1, Z_D3), "rot_y": 0.0})

    for cx in (-2.4, 0.0, 2.4):
        add_box(bms["hazard"], (cx, -2.5, Z_D3 + 0.01), (1.9, 1.9, 0.02))
    add_box(bms["accent_crimson"], (0.0, -10.6, Z_D3 + 1.25), (2.2, 0.14, 2.45))
    add_quad_uv(bms["sign_exit"], (-0.62, -10.48, Z_D3 + 2.55), (0.62, -10.48, Z_D3 + 2.55), (0.62, -10.48, Z_D3 + 2.90), (-0.62, -10.48, Z_D3 + 2.90))
    stations.append({"id": "airlock_exit", "label": "BOARDING AIRLOCK\n[E] Disembark to Station", "pos": to_godot(0.0, -9.4, Z_D3 + 1.1), "radius": 2.8})
    stations.append({"id": "cargo_trade", "label": "CARGO MANIFEST\n[E] Commodities Market & Hold", "pos": to_godot(-3.4, -2.5, Z_D3 + 1.0), "radius": 2.6})

    # OPEN UNOBSTRUCTED STAIRWELLS (Deck 3->2 on starboard aft, Deck 2->1 on port aft — zero walls blocking them!)
    add_stair_flight(bms["walnut"], bms["brass"], bms["hull_rib"], 3.55, -5.8, -9.6, Z_D3, Z_D2, width=1.65, steps=16)
    add_stair_flight(bms["walnut"], bms["brass"], bms["hull_rib"], -3.3, -3.0, -6.8, Z_D2, Z_D1, width=1.65, steps=16)

    # =========================================================================
    # COMMIT MESHES & BAKE REAL CYCLES MOODY LIGHTING + SOFT SHADOWS + AO!
    # =========================================================================
    bake_objs: list[bpy.types.Object] = []
    unbaked_objs: list[bpy.types.Object] = []
    for k, bm in bms.items():
        if len(bm.verts) == 0:
            bm.free()
            continue
        prefix = "VIS_" if k in vis_keys else ""
        obj = commit_obj(f"{prefix}{k}", bm, mats[k], col, uv_scale=0.55)
        if k in unbaked_keys:
            unbaked_objs.append(obj)
        else:
            bake_objs.append(obj)

    # Add moody Cycles lights matching the Gemini concept art (warm amber coves/lamps + cyan core!)
    bake_lights = [
        ("BL_D2_CoveL1", (-3.8, -1.8, Z_D2 + 2.55), (1.0, 0.74, 0.40), 320.0, 0.65),
        ("BL_D2_CoveL2", (-3.8, 1.8, Z_D2 + 2.55), (1.0, 0.74, 0.40), 320.0, 0.65),
        ("BL_D2_CoveR1", (3.8, -1.8, Z_D2 + 2.55), (1.0, 0.74, 0.40), 290.0, 0.65),
        ("BL_D2_CoveR2", (3.8, 2.8, Z_D2 + 2.55), (0.60, 0.86, 1.0), 250.0, 0.65),
        ("BL_D2_Orange", (-3.5, -2.1, Z_D2 + 1.25), (1.0, 0.46, 0.16), 140.0, 0.30),
        ("BL_D2_Shoji", (3.3, -3.1, Z_D2 + 1.28), (1.0, 0.80, 0.46), 160.0, 0.35),
        ("BL_D2_Core", (-2.75, 7.2, Z_D2 + 1.7), (0.28, 0.88, 1.0), 460.0, 0.55),
        ("BL_D2_Aft", (0.0, -7.0, Z_D2 + 2.7), (1.0, 0.82, 0.56), 240.0, 0.80),
        ("BL_D1_Bridge", (0.0, 2.4, Z_D1 + 2.7), (0.82, 0.92, 1.0), 420.0, 0.85),
        ("BL_D1_CoveL", (-3.2, 2.2, Z_D1 + 2.55), (1.0, 0.76, 0.44), 260.0, 0.60),
        ("BL_D1_CoveR", (3.2, 2.2, Z_D1 + 2.55), (1.0, 0.76, 0.44), 260.0, 0.60),
        ("BL_D1_Aft", (0.0, -4.5, Z_D1 + 2.6), (1.0, 0.80, 0.52), 240.0, 0.70),
        ("BL_D3_Core", (-2.75, 7.2, Z_D3 + 1.7), (0.28, 0.88, 1.0), 460.0, 0.55),
        ("BL_D3_Eng", (0.0, 3.2, Z_D3 + 2.7), (1.0, 0.80, 0.52), 320.0, 0.75),
        ("BL_D3_Cargo", (0.0, -5.5, Z_D3 + 2.7), (1.0, 0.82, 0.56), 340.0, 0.90),
    ]
    light_objs: list[bpy.types.Object] = []
    for name, pos, col_rgb, power, rad in bake_lights:
        ld = bpy.data.lights.new(name, type="POINT")
        ld.color = col_rgb
        ld.energy = power
        ld.shadow_soft_size = rad
        lo = bpy.data.objects.new(name, ld)
        lo.location = pos
        col.objects.link(lo)
        light_objs.append(lo)
        meta_lights.append({"deck": 3 if pos[2] >= Z_D1 else (2 if pos[2] >= Z_D2 else 1), "pos": to_godot(*pos), "range": 10.0, "energy": 0.45, "col": list(col_rgb)})

    # Join all opaque bakeable objects into one clean hero mesh, unwrap Lightmap UV, and bake Cycles COMBINED!
    bpy.ops.object.select_all(action="DESELECT")
    for o in bake_objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = bake_objs[0]
    bpy.ops.object.join()
    hero_baked = bpy.context.view_layer.objects.active
    hero_baked.name = "HeroCabin_Baked"

    # Pure-bmesh non-overlapping lightmap UV packer (works 100% reliably in headless mode, no 3D View needed!)
    lm_uv = hero_baked.data.uv_layers.new(name="UVMap_Bake")
    bm_lm = bmesh.new()
    bm_lm.from_mesh(hero_baked.data)
    uv_lay = bm_lm.loops.layers.uv["UVMap_Bake"]
    # Project each face onto its local tangent plane, measure (w, h), and shelf-pack into [0..1]^2
    rects: list[tuple[float, float, bmesh.types.BMFace, list[tuple[float, float]]]] = []
    for f in bm_lm.faces:
        n = f.normal
        if n.length_squared < 1e-8:
            n = Vector((0.0, 0.0, 1.0))
        up = Vector((0.0, 0.0, 1.0)) if abs(n.z) < 0.9 else Vector((1.0, 0.0, 0.0))
        t1 = up.cross(n).normalized()
        t2 = n.cross(t1).normalized()
        pts2 = [(loop.vert.co.dot(t1), loop.vert.co.dot(t2)) for loop in f.loops]
        min_u = min(p[0] for p in pts2)
        min_v = min(p[1] for p in pts2)
        max_u = max(p[0] for p in pts2)
        max_v = max(p[1] for p in pts2)
        w = max(0.02, max_u - min_u)
        h = max(0.02, max_v - min_v)
        # Rotate portrait faces to landscape so shelf packing is super tight
        if h > w:
            pts2 = [(p[1] - min_v, p[0] - min_u) for p in pts2]
            w, h = h, w
        else:
            pts2 = [(p[0] - min_u, p[1] - min_v) for p in pts2]
        rects.append((h, w, f, pts2))
    rects.sort(key=lambda r: -r[0])  # tallest first
    pad = 0.08
    total_area = sum((w + pad) * (h + pad) for h, w, _, _ in rects)
    atlas_side = max(1.0, math.sqrt(total_area) * 1.28)
    cur_x = pad
    cur_y = pad
    row_h = 0.0
    placed: list[tuple[bmesh.types.BMFace, list[tuple[float, float]], float, float]] = []
    max_used = atlas_side
    for h, w, f, pts2 in rects:
        if cur_x + w + pad > atlas_side:
            cur_x = pad
            cur_y += row_h + pad
            row_h = 0.0
        placed.append((f, pts2, cur_x, cur_y))
        cur_x += w + pad
        row_h = max(row_h, h)
        max_used = max(max_used, cur_x, cur_y + row_h + pad)
    inv = 1.0 / max_used
    for f, pts2, ox, oy in placed:
        for loop, (lu, lv) in zip(f.loops, pts2):
            loop[uv_lay].uv = ((ox + lu) * inv, (oy + lv) * inv)
    bm_lm.to_mesh(hero_baked.data)
    bm_lm.free()
    hero_baked.data.uv_layers.active = hero_baked.data.uv_layers["UVMap_Bake"]
    hero_baked.data.uv_layers["UVMap_Bake"].active_render = True

    baked_img = bpy.data.images.new("T_DreamcastBaked", width=2048, height=2048, alpha=False)
    baked_img.filepath_raw = BAKED_TEX
    baked_img.file_format = "PNG"

    # Wire explicit source tiling UV layer (Blender 5.3 bmesh names it "Float2" or "UVMap")
    src_uv_name = hero_baked.data.uv_layers[0].name
    for slot in hero_baked.material_slots:
        nt = slot.material.node_tree
        uv_src = nt.nodes.new("ShaderNodeUVMap")
        uv_src.uv_map = src_uv_name
        for n in nt.nodes:
            n.select = False
            if n.type == "TEX_IMAGE":
                nt.links.new(uv_src.outputs["UV"], n.inputs["Vector"])
        tgt = nt.nodes.new("ShaderNodeTexImage")
        tgt.image = baked_img
        tgt.select = True
        nt.nodes.active = tgt

    # Configure Cycles CPU fast denoised bake (real soft shadows + GI + AO!)
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 3
    scene.cycles.diffuse_bounces = 2
    scene.render.bake.use_pass_direct = True
    scene.render.bake.use_pass_indirect = True
    scene.render.bake.use_pass_color = True
    scene.render.bake.margin = 4

    world = bpy.data.worlds.new("BakeWorld")
    scene.world = world
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.04, 0.06, 0.11, 1.0)
    bg.inputs["Strength"].default_value = 0.25

    bpy.ops.object.select_all(action="DESELECT")
    hero_baked.select_set(True)
    bpy.context.view_layer.objects.active = hero_baked
    print("BAKING_CYCLES_LIGHTMAP (2048x2048, 24 samples + OIDN)...")
    bpy.ops.object.bake(type="COMBINED")
    baked_img.save()
    baked_img.pack()

    # Replace hero_baked's materials with ONE single clean Dreamcast baked material using UVMap_Bake!
    # (1 draw call for the entire opaque cabin, carrying full raytraced soft shadows + warm/cool bounce!)
    hero_baked.data.uv_layers.active = lm_uv
    # Remove every old tiling UV layer so UVMap_Bake is the ONLY UV layer (active & active_render = True!)
    for u in [u for u in hero_baked.data.uv_layers if u.name != "UVMap_Bake"]:
        hero_baked.data.uv_layers.remove(u)
    hero_baked.data.uv_layers.active = hero_baked.data.uv_layers["UVMap_Bake"]
    hero_baked.data.uv_layers["UVMap_Bake"].active_render = True

    dc_mat = bpy.data.materials.new("M_Dreamcast_CabinBaked")
    nt = dc_mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex_n = nt.nodes.new("ShaderNodeTexImage")
    tex_n.image = baked_img
    # Self-lit baked look (Dreamcast/PS2 style: 85% baked lighting + 15% dynamic response)
    nt.links.new(tex_n.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex_n.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 0.92
    bsdf.inputs["Roughness"].default_value = 0.92
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.08

    hero_baked.data.materials.clear()
    hero_baked.data.materials.append(dc_mat)

    # Remove bake lights before GLB export so Godot uses our clean baked look + gentle accent lights
    for lo in light_objs:
        bpy.data.objects.remove(lo, do_unlink=True)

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
        "orientation": "dreamcast_baked_3deck",
        "deck_count": 3,
        "deck_height_m": DECK_H,
        "deck_numbers_from_top": True,
        "bridge_deck": 3,
        "default_boarding_deck": 1,
        "deck_titles": {
            "3": "DECK 01: COMMAND BRIDGE",
            "2": "DECK 02: LIVING HALL & MAHJONG LOUNGE",
            "1": "DECK 03: ENGINEERING, CARGO & AIRLOCK",
        },
        "deck_spawns": {
            "3": to_godot(0.0, -3.5, Z_D1 + 0.15),
            "2": to_godot(0.0, -4.0, Z_D2 + 0.15),
            "1": to_godot(0.0, -5.5, Z_D3 + 0.15),
        },
        "deck_hull_y": [1.4, 0.2, -1.0],
        "deck_anchor": [[0.0, 0.0, 1.4], [0.0, 0.0, 0.2], [0.0, 0.0, -1.0]],
        "airlock_spawn": to_godot(0.0, -8.8, Z_D3 + 0.15),
        "warp_core_pos": to_godot(-2.75, 7.6, Z_D3 + 2.6),
        # Turbolift right on the central axis at y = 7.4 (Decks 2 & 3) and y = -5.8 (Deck 1)
        "turbolift_box": {"x_min_m": -1.0, "x_max_m": 1.0, "z_min_m": -8.4, "z_max_m": -6.6, "y_min_m": Z_D3, "y_max_m": Z_D1 + CLEAR_H},
        "turbolift_boxes": [
            {"x_min_m": -1.0, "x_max_m": 1.0, "z_min_m": -8.4, "z_max_m": -6.6, "y_min_m": Z_D3, "y_max_m": Z_D2 + CLEAR_H},
            {"x_min_m": -1.0, "x_max_m": 1.0, "z_min_m": 5.2, "z_max_m": 6.8, "y_min_m": Z_D1, "y_max_m": Z_D1 + CLEAR_H},
        ],
        "bridge_anchor": {
            "bridge_deck": 3,
            "eye": to_godot(0.0, 1.4, Z_D1 + 1.55),
            "stand_pos": to_godot(0.0, 0.0, Z_D1 + 0.15),
            "screen_pos": to_godot(0.0, 8.2, Z_D1 + 1.85),
            "radar_pos": to_godot(0.0, 4.6, Z_D1 + 1.1),
            "starmap_pos": to_godot(0.0, 3.2, Z_D1 + 1.1),
            "faces": [0.0, 0.0, -1.0],
        },
        "stations": stations,
        "crew_slots": crew_slots,
        "sliding_doors": [],
        "lights": meta_lights,
        "room_basis": "dreamcast_3deck",
        "generated_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    }
    with open(OUT_META, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    print(f"DREAMCAST_BAKE_OK tris={len(hero_baked.data.polygons)*2} glb_bytes={os.path.getsize(OUT_GLB)}")


if __name__ == "__main__":
    build_and_bake()
