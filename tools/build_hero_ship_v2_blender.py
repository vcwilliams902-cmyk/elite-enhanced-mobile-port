"""
Build Hero Ship v2 (assets/models/ships/hero_ship_v2.glb):
  - Sleek Traveller x Elite x Federation faceted wedge hull
  - Two-layer construction:
      1. HeroShip_Skeleton : dark titanium internal frame, engine housing, docking collar, sensor lance
      2. HeroShip_Panels   : UV-mapped Starfleet Aztec + panel-line hull plating (512x512 procedural
                             albedo + roughness variation textures embedded in the GLB)
  - Folding Alcubierre Warp Rings <-> TIE-Fighter Wings:
      - Alcubierre_WingPort & Alcubierre_WingStarboard: hinged 180-deg semicircular warp ring halves
        with integrated cylindrical red-dome Star Trek warp nacelles.
        At 0 deg they form a full 360-deg swept Alcubierre ring; folded ~78 deg inward they flank
        the hull like curved TIE-Fighter / TIE-Interceptor wings for mail-slot docking & combat!

Coordinate convention (matches hero_ship.glb in Godot):
  - Blender +Z -> Godot +Y (Nose forward in flight / Tower UP when landed on Berth A-1)
  - Blender +Y -> Godot -Z (Dorsal / Canopy side)
  - Blender +X -> Godot +X (Starboard)

Run:
  blender -b --factory-startup --python-exit-code 1 -P tools/build_hero_ship_v2_blender.py
"""

import math
import os
import random
import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_DIR = os.path.join(PROJECT_DIR, "assets/models/ships")
os.makedirs(OUT_DIR, exist_ok=True)
GLB_PATH = os.path.join(OUT_DIR, "hero_ship_v2.glb")
BLEND_PATH = os.path.join(OUT_DIR, "hero_ship_v2.blend")
TEX_ALBEDO = os.path.join(OUT_DIR, "hero_ship_aztec.png")
TEX_ROUGH = os.path.join(OUT_DIR, "hero_ship_aztec_rough.png")
TEX_NORMAL = os.path.join(OUT_DIR, "hero_ship_aztec_normal.png")


# ------------------------------------------------------------------ Procedural Aztec Hull Textures (1024x1024 + Normal Map)

def generate_aztec_textures(size: int = 1024) -> None:
    """Generates 1024x1024 tileable Starfleet Aztec + Freelancer panel-line Albedo, Roughness, and OpenGL Normal maps."""
    rng = np.random.default_rng(1701)
    albedo = np.ones((size, size, 4), dtype=np.float32)
    albedo[:, :, 0] = 0.85
    albedo[:, :, 1] = 0.87
    albedo[:, :, 2] = 0.90
    rough = np.full((size, size, 4), 0.38, dtype=np.float32)
    rough[:, :, 3] = 1.0
    height = np.full((size, size), 0.50, dtype=np.float32)

    # 1. Interlocking Aztec rectangular sub-plates (albedo + roughness + stepped height)
    grid_x = 16
    grid_y = 16
    cell_w = size // grid_x
    cell_h = size // grid_y
    for gy in range(grid_y):
        for gx in range(grid_x):
            x0, y0 = gx * cell_w, gy * cell_h
            span_x = 1 if rng.random() > 0.35 else 2
            span_y = 1 if rng.random() > 0.40 else 2
            x1 = min(size, x0 + span_x * cell_w)
            y1 = min(size, y0 + span_y * cell_h)
            tone = rng.choice([-0.065, -0.032, 0.0, 0.028, 0.055])
            r_shift = rng.choice([-0.15, -0.07, 0.0, 0.08, 0.16])
            h_shift = rng.choice([-0.08, -0.04, 0.0, 0.04, 0.09])
            albedo[y0:y1, x0:x1, 0] = np.clip(0.85 + tone, 0.62, 0.96)
            albedo[y0:y1, x0:x1, 1] = np.clip(0.87 + tone, 0.64, 0.97)
            albedo[y0:y1, x0:x1, 2] = np.clip(0.90 + tone * 0.8, 0.68, 0.98)
            rough[y0:y1, x0:x1, :3] = np.clip(0.36 + r_shift, 0.16, 0.66)
            height[y0:y1, x0:x1] = np.clip(0.50 + h_shift, 0.25, 0.82)

    # 2. Inner stepped Aztec chevrons & notched armor plates (Refit / Freelancer layered plating)
    for _ in range(140):
        px = int(rng.integers(0, size - 96))
        py = int(rng.integers(0, size - 64))
        pw = int(rng.integers(24, 96))
        ph = int(rng.integers(14, 52))
        tone = rng.choice([-0.07, 0.035, 0.06])
        albedo[py:py + ph, px:px + pw, 0] = np.clip(0.85 + tone, 0.60, 0.96)
        albedo[py:py + ph, px:px + pw, 1] = np.clip(0.87 + tone, 0.62, 0.97)
        albedo[py:py + ph, px:px + pw, 2] = np.clip(0.91 + tone, 0.66, 0.98)
        rough[py:py + ph, px:px + pw, :3] = 0.22 if tone > 0 else 0.54
        height[py:py + ph, px:px + pw] = 0.66 if tone > 0 else 0.36

    # 3. Crisp primary structural trenches + secondary sub-panel seams (beveled in height map!)
    seam_col = np.array([0.40, 0.44, 0.52], dtype=np.float32)
    sub_seam_col = np.array([0.58, 0.62, 0.68], dtype=np.float32)
    for gy in range(grid_y):
        y = gy * cell_h
        w_seam = 3 if (gy % 4 == 0) else 2
        albedo[y:y + w_seam, :, :3] = seam_col
        rough[y:y + w_seam, :, :3] = 0.80
        height[y:y + w_seam, :] = 0.12 if w_seam == 3 else 0.24
        # Secondary mid-cell sub-seam
        ym = y + cell_h // 2
        if ym + 1 < size:
            albedo[ym:ym + 1, :, :3] = sub_seam_col
            height[ym:ym + 1, :] = 0.36
    for gx in range(grid_x):
        x = gx * cell_w
        w_seam = 3 if (gx % 4 == 0) else 2
        albedo[:, x:x + w_seam, :3] = seam_col
        rough[:, x:x + w_seam, :3] = 0.80
        height[:, x:x + w_seam] = 0.12 if w_seam == 3 else 0.24

    # 4. Freelancer / Traveller recessed maintenance hatches, louver vents & corner fastener dimples
    for _ in range(42):
        hx = int(rng.integers(1, grid_x - 1)) * cell_w + 8
        hy = int(rng.integers(1, grid_y - 1)) * cell_h + 8
        hw, hh = 28, 16
        if hx + hw < size and hy + hh < size:
            albedo[hy:hy + hh, hx:hx + hw, :3] = np.array([0.46, 0.50, 0.58], dtype=np.float32)
            height[hy:hy + hh, hx:hx + hw] = 0.20
            # Louver slats inside hatch
            for sy in range(hy + 3, hy + hh - 2, 4):
                albedo[sy:sy + 2, hx + 3:hx + hw - 3, :3] = np.array([0.68, 0.72, 0.78], dtype=np.float32)
                height[sy:sy + 2, hx + 3:hx + hw - 3] = 0.58
            rough[hy:hy + hh, hx:hx + hw, :3] = 0.62

    # 5. Compute seamless tileable OpenGL Tangent-Space Normal Map from height field
    # Slight box blur on height gives smooth 2px bevel shoulders along every seam!
    h_smooth = (
        height * 0.40
        + np.roll(height, 1, axis=0) * 0.15
        + np.roll(height, -1, axis=0) * 0.15
        + np.roll(height, 1, axis=1) * 0.15
        + np.roll(height, -1, axis=1) * 0.15
    )
    dx = (np.roll(h_smooth, -1, axis=1) - np.roll(h_smooth, 1, axis=1)) * 3.8
    dy = (np.roll(h_smooth, -1, axis=0) - np.roll(h_smooth, 1, axis=0)) * 3.8
    nx = -dx
    ny = -dy
    nz = np.ones_like(nx)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    normal = np.ones((size, size, 4), dtype=np.float32)
    normal[:, :, 0] = np.clip(nx * inv_len * 0.5 + 0.5, 0.0, 1.0)
    normal[:, :, 1] = np.clip(ny * inv_len * 0.5 + 0.5, 0.0, 1.0)
    normal[:, :, 2] = np.clip(nz * inv_len * 0.5 + 0.5, 0.0, 1.0)
    normal[:, :, 3] = 1.0

    # Save via Blender's native Image API
    for path, arr, cs in [
        (TEX_ALBEDO, albedo, "sRGB"),
        (TEX_ROUGH, rough, "Non-Color"),
        (TEX_NORMAL, normal, "Non-Color"),
    ]:
        img = bpy.data.images.new(os.path.basename(path), width=size, height=size, alpha=True)
        img.colorspace_settings.name = cs
        img.pixels.foreach_set(arr.ravel())
        img.filepath_raw = path
        img.file_format = "PNG"
        img.save()


# ------------------------------------------------------------------ Materials

def make_aztec_material(name: str, tint: tuple, metal: float = 0.30) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = metal

    tex_a = nt.nodes.new("ShaderNodeTexImage")
    tex_a.image = bpy.data.images.load(TEX_ALBEDO, check_existing=True)
    tex_a.image.colorspace_settings.name = "sRGB"
    tex_a.image.pack()

    tex_r = nt.nodes.new("ShaderNodeTexImage")
    tex_r.image = bpy.data.images.load(TEX_ROUGH, check_existing=True)
    tex_r.image.colorspace_settings.name = "Non-Color"
    tex_r.image.pack()

    tex_n = nt.nodes.new("ShaderNodeTexImage")
    tex_n.image = bpy.data.images.load(TEX_NORMAL, check_existing=True)
    tex_n.image.colorspace_settings.name = "Non-Color"
    tex_n.image.pack()

    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = 0.65

    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    mix.inputs["B"].default_value = (*tint, 1.0)

    nt.links.new(tex_a.outputs["Color"], mix.inputs["A"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    nt.links.new(tex_r.outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(tex_n.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_solid_material(name: str, color: tuple, metal: float = 0.35, rough: float = 0.42, emit: tuple = None, emit_energy: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_energy
    return mat


# ------------------------------------------------------------------ Geometry Helpers

def apply_box_uv(bm: bmesh.types.BMesh, scale: float = 0.14) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * scale, co.y * scale
            elif ax >= ay and ax >= az:
                u, v = co.y * scale, co.z * scale
            else:
                u, v = co.x * scale, co.z * scale
            loop[uv_layer].uv = (u, v)


def add_loft(bm: bmesh.types.BMesh, rings: list, mat_idx: int, cap_ends: bool = True) -> None:
    """Lofts a closed hull through a list of 2D/3D vertex rings (each ring same vertex count)."""
    vert_rings = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(vert_rings[0])
    for r in range(len(vert_rings) - 1):
        r0, r1 = vert_rings[r], vert_rings[r + 1]
        for i in range(n):
            j = (i + 1) % n
            try:
                f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
                f.material_index = mat_idx
            except ValueError:
                pass
    if cap_ends:
        try:
            f0 = bm.faces.new(list(reversed(vert_rings[0])))
            f0.material_index = mat_idx
        except ValueError:
            pass
        try:
            f1 = bm.faces.new(vert_rings[-1])
            f1.material_index = mat_idx
        except ValueError:
            pass


def chamfer_rect_ring(z: float, rx: float, ry_dorsal: float, ry_ventral: float, chamf: float = 0.28) -> list:
    """8-point aerodynamic Traveller/Elite faceted cross-section at height z."""
    cx = rx * (1.0 - chamf)
    cd = ry_dorsal * (1.0 - chamf)
    cv = ry_ventral * (1.0 - chamf)
    return [
        Vector((-cx,  ry_dorsal, z)),
        Vector(( cx,  ry_dorsal, z)),
        Vector(( rx,  cd, z)),
        Vector(( rx, -cv, z)),
        Vector(( cx, -ry_ventral, z)),
        Vector((-cx, -ry_ventral, z)),
        Vector((-rx, -cv, z)),
        Vector((-rx,  cd, z)),
    ]


def add_box(bm: bmesh.types.BMesh, center: Vector, size: Vector, mat_idx: int, rot_euler=(0.0, 0.0, 0.0)) -> None:
    m = Matrix.Translation(center)
    if rot_euler != (0.0, 0.0, 0.0):
        m = m @ Matrix.Rotation(rot_euler[2], 4, 'Z') @ Matrix.Rotation(rot_euler[1], 4, 'Y') @ Matrix.Rotation(rot_euler[0], 4, 'X')
    m = m @ Matrix.Diagonal((size.x, size.y, size.z, 1.0))
    ret = bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    for v in ret["verts"]:
        for f in v.link_faces:
            f.material_index = mat_idx


def add_cyl(bm: bmesh.types.BMesh, center: Vector, r0: float, r1: float, depth: float, segs: int, mat_idx: int, rot_euler=(0.0, 0.0, 0.0)) -> None:
    m = Matrix.Translation(center)
    if rot_euler != (0.0, 0.0, 0.0):
        m = m @ Matrix.Rotation(rot_euler[2], 4, 'Z') @ Matrix.Rotation(rot_euler[1], 4, 'Y') @ Matrix.Rotation(rot_euler[0], 4, 'X')
    ret = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r0, radius2=r1, depth=depth, matrix=m)
    for v in ret["verts"]:
        for f in v.link_faces:
            f.material_index = mat_idx


def sculpted_hull_ring(z: float, rx: float, ry_dorsal: float, ry_ventral: float, chamf: float = 0.28, crown: float = 0.14) -> list:
    """16-point Freelancer-era sculpted aerodynamic hull cross-section with soft crowned deck & beveled chines."""
    cx = rx * (1.0 - chamf)
    mx = rx * (1.0 - chamf * 0.45)
    cd = ry_dorsal * (1.0 - chamf)
    md = ry_dorsal * (1.0 - chamf * 0.42)
    cv = ry_ventral * (1.0 - chamf)
    mv = ry_ventral * (1.0 - chamf * 0.42)
    d_crown = ry_dorsal * (1.0 + crown)
    v_crown = ry_ventral * (1.0 + crown * 0.65)
    return [
        Vector((0.0,  d_crown, z)),
        Vector((cx * 0.58, ry_dorsal * (1.0 + crown * 0.45), z)),
        Vector((cx,  ry_dorsal, z)),
        Vector((mx,  md, z)),
        Vector((rx,  cd, z)),
        Vector((rx * 1.03, 0.0, z)),
        Vector((rx, -cv, z)),
        Vector((mx, -mv, z)),
        Vector((cx, -ry_ventral, z)),
        Vector((cx * 0.58, -ry_ventral * (1.0 + crown * 0.28), z)),
        Vector((0.0, -v_crown, z)),
        Vector((-cx * 0.58, -ry_ventral * (1.0 + crown * 0.28), z)),
        Vector((-cx, -ry_ventral, z)),
        Vector((-mx, -mv, z)),
        Vector((-rx, -cv, z)),
        Vector((-rx * 1.03, 0.0, z)),
        Vector((-rx,  cd, z)),
        Vector((-mx,  md, z)),
        Vector((-cx,  ry_dorsal, z)),
        Vector((-cx * 0.58, ry_dorsal * (1.0 + crown * 0.45), z)),
    ]


def finish_object(name: str, bm: bmesh.types.BMesh, mats: list, parent=None, location=(0, 0, 0), smooth_angle_deg: float = 36.0) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # Smooth-by-angle shading: smooth curved surfaces, crisp sharp creases above smooth_angle_deg (manifold-safe!)
    thresh = math.radians(smooth_angle_deg)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2:
            ang = e.calc_face_angle(0.0)
            e.smooth = ang <= thresh
        else:
            e.smooth = False
    apply_box_uv(bm, 0.11)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = location
    bpy.context.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


# ------------------------------------------------------------------ Build Ship Layers

def build_hero_ship_v2() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    generate_aztec_textures(512)

    m_aztec_white = make_aztec_material("HS_Aztec_White", (1.0, 1.0, 1.0), metal=0.28)
    m_aztec_red = make_aztec_material("HS_Aztec_Crimson", (0.78, 0.16, 0.15), metal=0.22)
    m_aztec_cobalt = make_aztec_material("HS_Aztec_Cobalt", (0.18, 0.38, 0.78), metal=0.25)
    m_skel = make_solid_material("HS_Dark_Metal", (0.16, 0.19, 0.25), metal=0.55, rough=0.48)
    m_canopy = make_solid_material("HS_Canopy_Glass", (0.12, 0.44, 0.68), metal=0.1, rough=0.08, emit=(0.14, 0.48, 0.72), emit_energy=0.65)
    m_coil = make_solid_material("HS_Alcubierre_Cyan", (0.28, 0.90, 1.0), metal=0.0, rough=0.2, emit=(0.28, 0.90, 1.0), emit_energy=4.5)
    m_drive = make_solid_material("HS_Drive_Glow", (0.32, 0.88, 1.0), metal=0.0, rough=0.2, emit=(0.32, 0.88, 1.0), emit_energy=6.0)
    m_bussard = make_solid_material("HS_Bussard_Red", (0.95, 0.12, 0.08), metal=0.1, rough=0.18, emit=(0.95, 0.10, 0.06), emit_energy=1.35)
    m_amber = make_solid_material("HS_Accent_Amber", (0.96, 0.64, 0.18), metal=0.15, rough=0.32, emit=(1.0, 0.68, 0.20), emit_energy=2.2)
    m_win = make_solid_material("HS_Window_Warm", (0.95, 0.92, 0.82), metal=0.0, rough=0.2, emit=(1.0, 0.95, 0.80), emit_energy=2.8)

    mats = [m_aztec_white, m_aztec_red, m_aztec_cobalt, m_skel, m_canopy, m_coil, m_drive, m_bussard, m_amber, m_win]
    WHITE, RED, COBALT, SKEL, CANOPY, COIL, DRIVE, BUSSARD, AMBER, WIN = range(10)

    root = bpy.data.objects.new("HeroShipV2", None)
    bpy.context.collection.objects.link(root)

    # ===== 1. SKELETON LAYER (Dark internal titanium frame, drives, collar, hinge mounts) =====
    bm_skel = bmesh.new()
    # Slightly inset dark structural spine so seams & recessed trenches show crisp dark framing
    skel_rings = [
        chamfer_rect_ring(-5.4, 3.8, 2.2, 2.2, 0.30),
        chamfer_rect_ring(-1.0, 6.4, 3.3, 3.1, 0.28),
        chamfer_rect_ring( 5.5, 5.6, 3.0, 2.8, 0.28),
        chamfer_rect_ring(14.5, 2.9, 1.9, 1.8, 0.26),
        chamfer_rect_ring(20.5, 1.1, 0.8, 0.8, 0.25),
    ]
    add_loft(bm_skel, skel_rings, SKEL, True)

    # Main Epstein drive bell + twin flanking thrusters
    add_cyl(bm_skel, Vector((0.0, 0.0, -6.7)), 2.8, 1.9, 2.8, 20, SKEL)
    add_cyl(bm_skel, Vector((0.0, 0.0, -8.15)), 2.25, 2.35, 0.55, 20, DRIVE)
    for sx in (-4.1, 4.1):
        add_cyl(bm_skel, Vector((sx, 0.0, -5.2)), 1.45, 1.65, 3.0, 16, SKEL)
        add_cyl(bm_skel, Vector((sx, 0.0, -6.95)), 1.12, 1.18, 0.65, 16, DRIVE)

    # Long Traveller / Sagan nose sensor lance + chin sensor pod
    add_cyl(bm_skel, Vector((0.0, 0.15, 23.0)), 0.14, 0.06, 5.0, 10, SKEL)
    add_cyl(bm_skel, Vector((0.0, 0.15, 25.6)), 0.08, 0.04, 0.5, 10, AMBER)
    add_cyl(bm_skel, Vector((0.0, -1.0, 19.6)), 0.42, 0.35, 2.2, 12, SKEL)

    # Ventral Deck 2 Docking Collar (-Y side, z = 1.4 .. 4.2) for Berth A-1 gangway
    add_box(bm_skel, Vector((0.0, -3.55, 2.7)), Vector((3.4, 1.1, 2.8)), SKEL)
    add_box(bm_skel, Vector((0.0, -4.05, 4.05)), Vector((3.5, 0.35, 0.35)), AMBER)
    add_box(bm_skel, Vector((0.0, -4.05, 1.35)), Vector((3.5, 0.35, 0.35)), AMBER)

    # Sturdy Wing-Hinge Pivot Housings on port & starboard shoulders (where the folding rings attach!)
    for sx in (-1.0, 1.0):
        add_box(bm_skel, Vector((sx * 6.5, 0.0, 0.0)), Vector((1.6, 2.4, 5.2)), SKEL)
        add_cyl(bm_skel, Vector((sx * 7.2, 0.0, 0.0)), 0.9, 0.9, 5.8, 14, SKEL)

    finish_object("HeroShip_Skeleton", bm_skel, mats, root)

    # ===== 2. AZTEC PANEL LAYER (Sleek Traveller x Elite x Starfleet armor plating) =====
    bm_pan = bmesh.new()
    # Main sleek faceted wedge armor shell over the skeleton
    hull_rings = [
        chamfer_rect_ring(-4.8, 4.5, 2.5, 2.4, 0.28),
        chamfer_rect_ring(-0.8, 7.2, 3.7, 3.4, 0.26),
        chamfer_rect_ring( 5.8, 6.2, 3.3, 3.0, 0.25),
        chamfer_rect_ring(14.8, 3.3, 2.2, 1.9, 0.24),
        chamfer_rect_ring(19.8, 1.4, 1.05, 0.95, 0.24),
        chamfer_rect_ring(20.9, 0.85, 0.65, 0.60, 0.22),
    ]
    add_loft(bm_pan, hull_rings, WHITE, True)

    # Traveller-style painted crimson livery chevron stripes & shoulder bands (flush-sloped)
    # Dorsal crimson pennant stripe along the wedge spine (+Y)
    dorsal_stripe = [
        [Vector((-0.55, 3.74, -0.4)), Vector((0.55, 3.74, -0.4)), Vector((0.55, 3.45, -0.4)), Vector((-0.55, 3.45, -0.4))],
        [Vector((-0.55, 3.34,  5.8)), Vector((0.55, 3.34,  5.8)), Vector((0.55, 3.05,  5.8)), Vector((-0.55, 3.05,  5.8))],
        [Vector((-0.45, 2.58, 12.2)), Vector((0.45, 2.58, 12.2)), Vector((0.45, 2.28, 12.2)), Vector((-0.45, 2.28, 12.2))],
    ]
    add_loft(bm_pan, dorsal_stripe, RED, True)

    # Port & starboard bold Traveller crimson wing-shoulder wedges + illuminated cabin window clusters
    for sx in (-1.0, 1.0):
        # Shoulder armor flare
        add_box(bm_pan, Vector((sx * 6.95, 0.1, 1.8)), Vector((0.55, 2.4, 4.4)), RED, (0.0, sx * 0.14, 0.0))
        # Micro window clusters along the sloped flanks (sell huge scale!)
        for i in range(5):
            t = i / 4.0
            z = 6.2 + t * 7.8
            rx = 6.0 - t * 2.55
            add_box(bm_pan, Vector((sx * (rx + 0.08), 0.5, z)), Vector((0.18, 1.3, 0.32)), SKEL, (0.0, sx * 0.30, 0.0))
            add_box(bm_pan, Vector((sx * (rx + 0.14), 0.5, z)), Vector((0.12, 0.85, 0.18)), WIN, (0.0, sx * 0.30, 0.0))

    # Forward tucked bridge canopy (+Y, z = 14.6 .. 18.2) + glowing cyan main deflector below it
    add_box(bm_pan, Vector((0.0, 2.05, 16.4)), Vector((3.2, 0.9, 3.6)), SKEL, (0.24, 0.0, 0.0))
    add_box(bm_pan, Vector((0.0, 2.22, 16.45)), Vector((2.7, 0.7, 3.0)), CANOPY, (0.24, 0.0, 0.0))
    add_box(bm_pan, Vector((0.0, 2.48, 16.45)), Vector((0.22, 0.35, 3.1)), SKEL, (0.24, 0.0, 0.0))
    # Glowing cyan main deflector dish recessed under the bridge brow
    add_box(bm_pan, Vector((0.0, 2.52, 13.0)), Vector((2.8, 0.55, 1.65)), SKEL, (0.14, 0.0, 0.0))
    add_box(bm_pan, Vector((0.0, 2.70, 13.0)), Vector((2.2, 0.40, 1.15)), COIL, (0.14, 0.0, 0.0))
    add_box(bm_pan, Vector((0.0, 2.84, 13.0)), Vector((0.55, 0.25, 0.48)), AMBER, (0.14, 0.0, 0.0))

    finish_object("HeroShip_Panels", bm_pan, mats, root)

    # ===== 3. RETRACTABLE ALCUBIERRE RINGS <-> TIE-FIGHTER WINGS =====
    # Matches the front-view sketch:
    #   - Fixed Port & Starboard curved TIE-wing panels (-32..+32 deg) + pylons + red-dome nacelles
    #   - 4 telescoping curved ring arcs (PortTop, PortBot, StarboardTop, StarboardBot) pivoted at (0,0,0)
    #     so at fold=0 they meet at 12 & 6 o'clock for a full 360-deg Alcubierre ring, and at fold=1
    #     they rotate ±58 deg around the ship's centerline to retract cleanly INSIDE the TIE-wing panels!
    def build_arc_strip(bm_target, sx_dir: float, ang_start: float, ang_end: float, r_in_v: float, r_out_v: float, z_list: tuple, segs_n: int, z_scale: float = 1.0) -> None:
        for z_ring in z_list:
            outer_rings = []
            coil_rings = []
            for i in range(segs_n + 1):
                t = i / segs_n
                ang = ang_start + t * (ang_end - ang_start)
                ca = math.cos(ang)
                sa = math.sin(ang)
                px_in = sx_dir * ca * r_in_v
                px_out = sx_dir * ca * r_out_v
                py_in = sa * r_in_v
                py_out = sa * r_out_v
                r_mid = (r_in_v + r_out_v) * 0.5
                px_m = sx_dir * ca * r_mid
                py_m = sa * r_mid
                outer_rings.append([
                    Vector((px_in, py_in, z_ring - 0.42 * z_scale)),
                    Vector((px_m,  py_m,  z_ring - 0.68 * z_scale)),
                    Vector((px_out, py_out, z_ring - 0.35 * z_scale)),
                    Vector((px_out, py_out, z_ring + 0.35 * z_scale)),
                    Vector((px_m,  py_m,  z_ring + 0.68 * z_scale)),
                    Vector((px_in, py_in, z_ring + 0.42 * z_scale)),
                ])
                px_c0 = sx_dir * ca * (r_in_v - 0.30)
                py_c0 = sa * (r_in_v - 0.30)
                coil_rings.append([
                    Vector((px_c0, py_c0, z_ring - 0.22 * z_scale)),
                    Vector((px_in, py_in, z_ring - 0.22 * z_scale)),
                    Vector((px_in, py_in, z_ring + 0.22 * z_scale)),
                    Vector((px_c0, py_c0, z_ring + 0.22 * z_scale)),
                ])
            add_loft(bm_target, outer_rings, WHITE, True)
            add_loft(bm_target, coil_rings, COIL, True)

    wing_half = math.radians(32.0)  # Fixed curved TIE-wing span: -32..+32 deg
    for side_tag, sx in [("Starboard", 1.0), ("Port", -1.0)]:
        # 3a. Fixed TIE-Wing housing + radial pylon + integrated Star Trek red-dome nacelle
        bm_hub = bmesh.new()
        build_arc_strip(bm_hub, sx, -wing_half, wing_half, 11.2, 12.9, (-2.0, 1.8), 10)
        # Wingtip dark armor end-caps framing the telescoping slot
        for end_a in (-wing_half, wing_half):
            ca, sa = math.cos(end_a), math.sin(end_a)
            add_box(bm_hub, Vector((sx * ca * 12.05, sa * 12.05, -0.1)), Vector((1.85, 0.38, 5.2)), SKEL, (0.0, 0.0, sx * end_a))
        # Radial pylons from hull (6.6) to TIE-wing hub (11.4)
        for z_ring in (-2.0, 1.8):
            add_box(bm_hub, Vector((sx * 9.0, 0.0, z_ring)), Vector((4.8, 1.10, 0.65)), WHITE)
            add_box(bm_hub, Vector((sx * 9.0, 0.0, z_ring + 0.35)), Vector((4.3, 0.54, 0.16)), RED)
        # Integrated cylindrical Star Trek warp nacelle at outer apex (x = sx * 12.4)
        nx = sx * 12.4
        add_cyl(bm_hub, Vector((nx, 0.0, -0.1)), 0.94, 0.94, 6.4, 18, WHITE)
        add_cyl(bm_hub, Vector((nx, 0.0, -0.4)), 1.00, 1.00, 0.65, 18, RED)
        add_cyl(bm_hub, Vector((nx, 0.0,  3.15)), 0.98, 0.98, 0.35, 18, SKEL)
        add_box(bm_hub, Vector((nx, 0.0, -0.1)), Vector((1.98, 0.42, 4.2)), COIL)
        dome_z0 = 3.30
        for di in range(5):
            t0 = di / 5.0
            t1 = (di + 1) / 5.0
            r_a = 0.94 * math.sqrt(max(0.05, 1.0 - t0 * t0 * 0.95))
            r_b = 0.94 * math.sqrt(max(0.02, 1.0 - t1 * t1 * 0.95))
            add_cyl(bm_hub, Vector((nx, 0.0, dome_z0 + (t0 + t1) * 0.5 * 1.15)), r_a, r_b, 1.15 / 5.0, 18, BUSSARD)
        add_cyl(bm_hub, Vector((nx, 0.0, -3.9)), 0.45, 0.94, 1.25, 16, SKEL)
        add_cyl(bm_hub, Vector((nx, 0.0, -4.65)), 0.32, 0.38, 0.35, 14, COIL)
        finish_object(f"Alcubierre_Wing{side_tag}", bm_hub, mats, root, location=(0.0, 0.0, 0.0))

        # 3b. Retractable Top Dorsal Arc (+30..+90 deg) — slides inside the TIE-wing when rotated around Z!
        bm_top = bmesh.new()
        build_arc_strip(bm_top, sx, math.radians(30.0), math.pi * 0.5, 11.45, 12.55, (-2.0, 1.8), 10, 0.78)
        finish_object(f"Alcubierre_Arc{side_tag}Top", bm_top, mats, root, location=(0.0, 0.0, 0.0))

        # 3c. Retractable Bottom Ventral Arc (-90..-30 deg) — slides inside the TIE-wing when rotated around Z!
        bm_bot = bmesh.new()
        build_arc_strip(bm_bot, sx, -math.pi * 0.5, math.radians(-30.0), 11.45, 12.55, (-2.0, 1.8), 10, 0.78)
        finish_object(f"Alcubierre_Arc{side_tag}Bot", bm_bot, mats, root, location=(0.0, 0.0, 0.0))

    # Save .blend and export .glb with embedded Aztec textures
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    bpy.ops.export_scene.gltf(
        filepath=GLB_PATH,
        export_format="GLB",
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )
    tris = sum(len(o.data.polygons) for o in bpy.data.objects if o.type == "MESH")
    print(f"BUILT {GLB_PATH}: {len([o for o in bpy.data.objects if o.type == 'MESH'])} meshes, {tris} polys")


if __name__ == "__main__":
    build_hero_ship_v2()
