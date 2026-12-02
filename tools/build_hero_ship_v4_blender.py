"""
Build Hero_Ship_v4: the approved North Star Hero Ship v3 with its wingtip caps fixed.

v4 change (2026-11-29, found by the ps2-dreamcast-modeling QA gate): the clipped graphite wingtip caps
overlapped the outer wing cheeks by 0.2 m (x 10.4..10.6) with their top and bottom faces within ~1 cm of
the wing's, so they z-fought. The cap root now starts at x 10.1 and stands ~4 cm proud of the wing on both
faces, and its aft corner moved from y -6.0 to -6.3, so it wraps the wing end cleanly. The tip at x 11.4 (where the drive pylons meet) is unchanged.
Everything else is v3, byte for byte: same shapes, textures, material names and export frame.
v3 builder kept as tools/build_hero_ship_v3_blender.py.

Original v3 description ("Coalition Delta-Flyer x Python Corvette"):
  Combines:
    - Wide, sleek, low-profile 4:1 aerospace proportions (~26m long x ~22m wide x ~5.4m tall)
    - Smooth parabolic Starfleet central fuselage + terraced circular bridge dome + recessed Delta Flyer cockpit visor
    - Hard-edged, stepped Elite Python delta wing-cheeks with notched leading edge, recessed cyan RCS ports,
      flush dark hardpoint hatches, and clipped matte-graphite wingtip caps
    - 65% warm pearl-bone ceramic / 30% matte dark-graphite chassis / 5% crisp recessed cyan & crimson accents
    - Signature telescoping Alcubierre Warp Ring <-> curved TIE-Fighter Wings with 32-seg red-dome nacelles

Built natural horizontal in Blender (+Y = Nose Forward, +Z = Dorsal Up, +X = Starboard) for live viewport sculpting!
"""

import math
import os
import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_DIR = os.environ.get("HERO_OUT_DIR") or os.path.join(PROJECT_DIR, "assets/models/ships")
os.makedirs(OUT_DIR, exist_ok=True)
TEX_ALBEDO = os.path.join(OUT_DIR, "hero_v3_aztec.png")
TEX_ROUGH = os.path.join(OUT_DIR, "hero_v3_aztec_rough.png")
TEX_NORMAL = os.path.join(OUT_DIR, "hero_v3_aztec_normal.png")


def generate_clean_aztec_textures(size: int = 1024) -> None:
    """Clean, large-scale Starfleet Refit x Python directional ceramic hull plating (less noisy, crisper seams)."""
    rng = np.random.default_rng(74656)
    # Warm Starfleet bone / pearl-grey ceramic base
    albedo = np.ones((size, size, 4), dtype=np.float32)
    albedo[:, :, 0] = 0.88
    albedo[:, :, 1] = 0.87
    albedo[:, :, 2] = 0.84
    rough = np.full((size, size, 4), 0.38, dtype=np.float32)
    rough[:, :, 3] = 1.0
    height = np.full((size, size), 0.50, dtype=np.float32)

    # Large, calm longitudinal armor plates (8 columns x 12 rows -> big sleek aerospace panels, NOT graph paper!)
    cols, rows = 8, 12
    cw, ch = size // cols, size // rows
    for gy in range(rows):
        for gx in range(cols):
            x0, y0 = gx * cw, gy * ch
            span_y = 2 if rng.random() < 0.45 else 1
            x1 = min(size, x0 + cw)
            y1 = min(size, y0 + span_y * ch)
            tone = rng.choice([-0.035, -0.015, 0.0, 0.015, 0.03])
            r_shift = rng.choice([-0.10, -0.04, 0.0, 0.05, 0.10])
            h_shift = rng.choice([-0.04, 0.0, 0.04])
            albedo[y0:y1, x0:x1, 0] = np.clip(0.88 + tone, 0.74, 0.95)
            albedo[y0:y1, x0:x1, 1] = np.clip(0.87 + tone, 0.73, 0.94)
            albedo[y0:y1, x0:x1, 2] = np.clip(0.84 + tone, 0.70, 0.92)
            rough[y0:y1, x0:x1, :3] = np.clip(0.36 + r_shift, 0.22, 0.56)
            height[y0:y1, x0:x1] = 0.50 + h_shift

    # Subtle Delta-Flyer warm taupe/tan accent sub-panels (sparse & intentional!)
    for _ in range(18):
        gx = int(rng.integers(0, cols))
        gy = int(rng.integers(0, rows))
        x0, y0 = gx * cw + 12, gy * ch + 10
        pw, ph = cw - 24, ch - 20
        if x0 + pw < size and y0 + ph < size:
            albedo[y0:y0 + ph, x0:x0 + pw, :3] = np.array([0.74, 0.71, 0.66], dtype=np.float32)
            rough[y0:y0 + ph, x0:x0 + pw, :3] = 0.48
            height[y0:y0 + ph, x0:x0 + pw] = 0.44

    # Crisp thin dark aerospace panel seams (2px primary, 1px subtle)
    seam_col = np.array([0.42, 0.44, 0.48], dtype=np.float32)
    for gy in range(rows):
        y = gy * ch
        w_s = 2 if (gy % 2 == 0) else 1
        albedo[y:y + w_s, :, :3] = seam_col
        rough[y:y + w_s, :, :3] = 0.78
        height[y:y + w_s, :] = 0.18
    for gx in range(cols):
        x = gx * cw
        w_s = 2 if (gx % 2 == 0) else 1
        albedo[:, x:x + w_s, :3] = seam_col
        rough[:, x:x + w_s, :3] = 0.78
        height[:, x:x + w_s] = 0.18

    # Smooth 2px bevel shoulders -> OpenGL Tangent-Space Normal Map
    h_s = (
        height * 0.44
        + np.roll(height, 1, axis=0) * 0.14
        + np.roll(height, -1, axis=0) * 0.14
        + np.roll(height, 1, axis=1) * 0.14
        + np.roll(height, -1, axis=1) * 0.14
    )
    dx = (np.roll(h_s, -1, axis=1) - np.roll(h_s, 1, axis=1)) * 2.8
    dy = (np.roll(h_s, -1, axis=0) - np.roll(h_s, 1, axis=0)) * 2.8
    nx, ny, nz = -dx, -dy, np.ones_like(dx)
    inv_l = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    normal = np.ones((size, size, 4), dtype=np.float32)
    normal[:, :, 0] = np.clip(nx * inv_l * 0.5 + 0.5, 0.0, 1.0)
    normal[:, :, 1] = np.clip(ny * inv_l * 0.5 + 0.5, 0.0, 1.0)
    normal[:, :, 2] = np.clip(nz * inv_l * 0.5 + 0.5, 0.0, 1.0)

    for path, arr, cs in [(TEX_ALBEDO, albedo, "sRGB"), (TEX_ROUGH, rough, "Non-Color"), (TEX_NORMAL, normal, "Non-Color")]:
        img = bpy.data.images.new(os.path.basename(path), width=size, height=size, alpha=True)
        img.colorspace_settings.name = cs
        img.pixels.foreach_set(arr.ravel())
        img.filepath_raw = path
        img.file_format = "PNG"
        img.save()


def make_ceramic_mat(name: str, tint: tuple, metal: float = 0.18, norm_strength: float = 0.48) -> bpy.types.Material:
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
    nmap.inputs["Strength"].default_value = norm_strength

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


def make_solid_mat(name: str, color: tuple, metal: float = 0.45, rough: float = 0.44, emit: tuple = None, emit_energy: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_energy
    return mat


def add_loft(bm: bmesh.types.BMesh, rings: list, mat_idx: int, cap_ends: bool = True) -> None:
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


def apply_box_uv(bm: bmesh.types.BMesh, scale: float = 0.085) -> None:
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


def finish_obj(name: str, bm: bmesh.types.BMesh, mats: list, parent, smooth_deg: float = 34.0) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    thresh = math.radians(smooth_deg)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = (len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh)
    apply_box_uv(bm, 0.075)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def smooth_aerofoil_ring(y: float, rx: float, z_top: float, z_bot: float, z_chine: float, segs: int = 24) -> list:
    """Smooth Delta-Flyer / Intrepid parabolic fuselage cross-section at longitudinal station y."""
    pts = []
    for i in range(segs):
        t = i / float(segs) * math.tau
        ca = math.cos(t)
        sa = math.sin(t)
        x = ca * rx
        if sa >= 0.0:
            # Smooth arched dorsal fuselage deck
            z = z_chine + (z_top - z_chine) * (sa ** 0.78)
        else:
            # Slightly flatter aerodynamic ventral belly
            z = z_chine + (z_bot - z_chine) * ((-sa) ** 0.88)
        pts.append(Vector((x, y, z)))
    return pts


def build_hero_ship_v4() -> None:
    # Clear existing scene objects cleanly (works both live in MCP & headless!)
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.materials):
        for item in list(block):
            if item.users == 0:
                block.remove(item)

    generate_clean_aztec_textures(1024)

    # 65 / 30 / 5 Value Contrast Palette (standardized HS_* names so Godot Fleet Liveries tint live!)
    m_pri = make_ceramic_mat("HS_Aztec_Primary", (1.0, 1.0, 1.0), metal=0.16, norm_strength=0.45)
    m_sec = make_ceramic_mat("HS_Aztec_Secondary", (0.80, 0.79, 0.76), metal=0.22, norm_strength=0.42)
    m_acc = make_ceramic_mat("HS_Aztec_Accent", (0.76, 0.14, 0.16), metal=0.20, norm_strength=0.30)
    m_graph = make_solid_mat("HS_Dark_Metal", (0.14, 0.16, 0.20), metal=0.48, rough=0.52)
    m_gun = make_solid_mat("HS_Titanium_Frame", (0.24, 0.27, 0.32), metal=0.62, rough=0.38)
    m_glass = make_solid_mat("HS_Canopy_Glass", (0.06, 0.14, 0.22), metal=0.25, rough=0.06, emit=(0.08, 0.28, 0.44), emit_energy=0.45)
    m_cyan = make_solid_mat("HS_Alcubierre_Cyan", (0.28, 0.88, 1.0), metal=0.0, rough=0.18, emit=(0.28, 0.90, 1.0), emit_energy=3.8)
    m_buss = make_solid_mat("HS_Bussard_Red", (0.92, 0.10, 0.08), metal=0.10, rough=0.16, emit=(0.95, 0.10, 0.06), emit_energy=1.45)
    m_nav = make_solid_mat("HS_Headlight_White", (1.0, 0.98, 0.92), metal=0.0, rough=0.15, emit=(1.0, 0.98, 0.92), emit_energy=3.2)
    m_win = make_solid_mat("HS_Window_Warm", (1.0, 0.92, 0.72), metal=0.0, rough=0.15, emit=(1.0, 0.92, 0.72), emit_energy=2.6)

    mats = [m_pri, m_sec, m_acc, m_graph, m_gun, m_glass, m_cyan, m_buss, m_nav, m_win]
    PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, BUSS, NAV, WIN = range(10)

    root = bpy.data.objects.new("Hero_Ship_v4", None)
    bpy.context.collection.objects.link(root)

    # =========================================================================
    # 1. SMOOTH PARABOLIC DELTA-FLYER x STARFLEET CENTRAL FUSELAGE (4:1 sleek!)
    #    +Y = Nose Forward (-10.0 .. +15.4), +Z = Dorsal Up (-1.8 .. +3.2)
    # =========================================================================
    bm_fuse = bmesh.new()
    # Smooth curved fuselage stations (wide, flat, sleek parabolic taper!)
    # Rear/mid ceramic hull (y = -9.8 .. 13.4) + seamless razor-clean matte-graphite nose prow (y = 13.4 .. 16.0)
    fuse_stations = [
        # (y,     rx,   z_top, z_bot, z_chine, mat)
        (-9.8,  2.60,  1.25, -0.85,  0.10, PRI),
        (-7.2,  4.45,  2.15, -1.25,  0.15, PRI),
        (-3.0,  5.25,  2.55, -1.45,  0.15, PRI),
        ( 2.0,  5.15,  2.62, -1.45,  0.15, PRI),
        ( 6.8,  4.15,  2.25, -1.22,  0.12, PRI),
        (10.5,  2.85,  1.52, -0.88,  0.10, PRI),
        (13.4,  1.62,  0.86, -0.56,  0.06, PRI),
        (13.45, 1.59,  0.84, -0.55,  0.06, GRAPH),
        (15.2,  0.82,  0.44, -0.32,  0.03, GRAPH),
        (16.0,  0.42,  0.24, -0.20,  0.02, GRAPH),
    ]
    vert_rings = [[bm_fuse.verts.new(p) for p in smooth_aerofoil_ring(y, rx, zt, zb, zc, 32)] for (y, rx, zt, zb, zc, _m) in fuse_stations]
    n_seg = len(vert_rings[0])
    for r in range(len(vert_rings) - 1):
        r0, r1 = vert_rings[r], vert_rings[r + 1]
        m_seg = fuse_stations[r + 1][5]
        for i in range(n_seg):
            j = (i + 1) % n_seg
            f = bm_fuse.faces.new((r0[i], r0[j], r1[j], r1[i]))
            f.material_index = m_seg
    f_aft = bm_fuse.faces.new(list(reversed(vert_rings[0])))
    f_aft.material_index = PRI
    f_fwd = bm_fuse.faces.new(vert_rings[-1])
    f_fwd.material_index = GRAPH

    # Smooth Terraced Circular Starfleet Bridge Dome (y = +1.8, seamless saucer-style crown!)
    add_cyl(bm_fuse, Vector((0.0, 1.8, 2.52)), 3.15, 2.55, 0.36, 48, SEC)
    add_cyl(bm_fuse, Vector((0.0, 1.8, 2.82)), 2.35, 1.85, 0.28, 48, PRI)
    add_cyl(bm_fuse, Vector((0.0, 1.8, 3.04)), 1.45, 1.05, 0.22, 40, GUN)
    add_cyl(bm_fuse, Vector((0.0, 1.8, 3.16)), 0.72, 0.62, 0.14, 32, WIN)  # glowing warm bridge skylight!

    # Sleek Delta-Flyer Recessed Multi-Pane Wraparound Forward Cockpit Brow (y = +7.4 .. +11.8)
    cockpit_rings = [
        [Vector((-2.35, 7.6, 1.55)), Vector((-1.45, 7.6, 2.28)), Vector((1.45, 7.6, 2.28)), Vector((2.35, 7.6, 1.55)), Vector((2.15, 7.6, 1.10)), Vector((-2.15, 7.6, 1.10))],
        [Vector((-1.95, 9.8, 1.25)), Vector((-1.15, 9.8, 1.82)), Vector((1.15, 9.8, 1.82)), Vector((1.95, 9.8, 1.25)), Vector((1.75, 9.8, 0.85)), Vector((-1.75, 9.8, 0.85))],
        [Vector((-1.25, 11.9, 0.82)), Vector((-0.72, 11.9, 1.18)), Vector((0.72, 11.9, 1.18)), Vector((1.25, 11.9, 0.82)), Vector((1.05, 11.9, 0.55)), Vector((-1.05, 11.9, 0.55))],
    ]
    add_loft(bm_fuse, cockpit_rings, GUN, True)
    # Recessed dark-tinted panoramic canopy glass sitting cleanly inside the titanium brow (+0.03m offset, 0 z-fighting)
    glass_rings = [
        [Vector((-1.95, 7.95, 1.61)), Vector((-1.18, 7.95, 2.25)), Vector((1.18, 7.95, 2.25)), Vector((1.95, 7.95, 1.61)), Vector((1.75, 7.95, 1.28)), Vector((-1.75, 7.95, 1.28))],
        [Vector((-1.62, 9.92, 1.31)), Vector((-0.95, 9.92, 1.81)), Vector((0.95, 9.92, 1.81)), Vector((1.62, 9.92, 1.31)), Vector((1.45, 9.92, 1.01)), Vector((-1.45, 9.92, 1.01))],
        [Vector((-0.98, 11.68, 0.91)), Vector((-0.55, 11.68, 1.21)), Vector((0.55, 11.68, 1.21)), Vector((0.98, 11.68, 0.91)), Vector((0.85, 11.68, 0.68)), Vector((-0.85, 11.68, 0.68))],
    ]
    add_loft(bm_fuse, glass_rings, GLASS, True)
    # Crisp cockpit mullion ribs
    for mx in (-0.75, 0.0, 0.75):
        add_box(bm_fuse, Vector((mx, 9.9, 1.65)), Vector((0.12, 3.85, 0.14)), GRAPH, (-0.26, 0.0, 0.0))

    # Subtle Delta-Flyer thin dual crimson pinstripe running along the curved fuselage chines
    for sx in (-1.0, 1.0):
        stripe_pts = [
            (12.2, 2.15, 0.36),
            ( 8.5, 3.55, 0.42),
            ( 3.0, 5.10, 0.48),
            (-3.0, 5.26, 0.48),
            (-7.5, 4.35, 0.42),
        ]
        s_rings = []
        for (sy, srx, sz) in stripe_pts:
            s_rings.append([
                Vector((sx * (srx - 0.12), sy, sz - 0.09)),
                Vector((sx * (srx + 0.06), sy, sz - 0.07)),
                Vector((sx * (srx + 0.06), sy, sz + 0.07)),
                Vector((sx * (srx - 0.12), sy, sz + 0.09)),
            ])
        if sx < 0:
            s_rings = [list(reversed(r)) for r in s_rings]
        add_loft(bm_fuse, s_rings, ACC, True)

        # Micro human-scale warm cabin window row along the sleek fuselage cheek
        for i in range(6):
            t = i / 5.0
            wy = -1.5 + t * 7.2
            wrx = 5.18 - t * 1.15
            add_box(bm_fuse, Vector((sx * (wrx - 0.05), wy, 0.92)), Vector((0.28, 0.68, 0.24)), GRAPH, (0.0, sx * 0.25, -sx * 0.15))
            add_box(bm_fuse, Vector((sx * (wrx + 0.04), wy, 0.92)), Vector((0.18, 0.44, 0.14)), WIN, (0.0, sx * 0.25, -sx * 0.15))

    finish_obj("HeroV4_Fuselage", bm_fuse, mats, root, smooth_deg=48.0)

    # =========================================================================
    # 2. CRISP HARD-EDGED STEPPED ELITE PYTHON DELTA WING-CHEEKS (28 deg crisp!)
    #    Steps DOWN cleanly below the smooth curved fuselage!
    # =========================================================================
    bm_wings = bmesh.new()
    for sx in (-1.0, 1.0):
        # 2a. Inner Stepped Wing Deck (y = -7.8 .. +9.2, x = ±3.8 .. ±8.2, stepped below fuselage!)
        inner_wing = [
            # Root tucked inside fuselage
            [Vector((sx * 3.2, -7.8,  0.85)), Vector((sx * 3.2,  8.6,  0.65)), Vector((sx * 3.2,  9.2,  0.15)), Vector((sx * 3.2,  8.4, -0.55)), Vector((sx * 3.2, -7.8, -0.85))],
            # Mid-span deck (crisp flat top armor plane + beveled leading/trailing edge)
            [Vector((sx * 7.6, -7.2,  0.55)), Vector((sx * 7.6,  3.8,  0.42)), Vector((sx * 7.6,  4.4,  0.05)), Vector((sx * 7.6,  3.6, -0.45)), Vector((sx * 7.6, -7.2, -0.55))],
        ]
        if sx < 0:
            inner_wing = [list(reversed(r)) for r in inner_wing]
        add_loft(bm_wings, inner_wing, PRI, True)

        # 2b. Outer Notched Wing Cheek (Python signature step-in notch at y = +3.5 -> flares to ±10.8!)
        outer_wing = [
            [Vector((sx * 7.3, -6.4,  0.45)), Vector((sx * 7.3,  2.2,  0.34)), Vector((sx * 7.3,  2.8,  0.02)), Vector((sx * 7.3,  2.0, -0.38)), Vector((sx * 7.3, -6.4, -0.46))],
            [Vector((sx * 10.6, -5.8,  0.22)), Vector((sx * 10.6, -1.6,  0.18)), Vector((sx * 10.6, -1.1,  0.00)), Vector((sx * 10.6, -1.8, -0.22)), Vector((sx * 10.6, -5.8, -0.26))],
        ]
        if sx < 0:
            outer_wing = [list(reversed(r)) for r in outer_wing]
        add_loft(bm_wings, outer_wing, PRI, True)

        # 2c. Clipped Matte-Graphite Rear Wingtip Armor Cap (Python signature dark corner!)
        # v4: root moved inboard to x 10.1 and made ~4 cm proud of the wing (wing there is z +0.255/-0.29 aft,
        # +0.204/-0.244 fore), so cap and wing faces never share a plane. Root aft corner moved to y -6.3 so the
        # cap's swept trailing edge stays behind the wing's trailing edge (-5.8 at x 10.6). Tip ring at 11.4 unchanged.
        tip_cap = [
            [Vector((sx * 10.1, -6.3,  0.30)), Vector((sx * 10.1, -1.8,  0.25)), Vector((sx * 10.1, -1.8, -0.29)), Vector((sx * 10.1, -6.3, -0.34))],
            [Vector((sx * 11.4, -5.2,  0.14)), Vector((sx * 11.4, -2.6,  0.12)), Vector((sx * 11.4, -2.6, -0.14)), Vector((sx * 11.4, -5.2, -0.16))],
        ]
        if sx < 0:
            tip_cap = [list(reversed(r)) for r in tip_cap]
        add_loft(bm_wings, tip_cap, GRAPH, True)

        # 2d. Flush Recessed Dark Hardpoint Bay Door + Intake Louver Vents on Inner Wing Deck!
        add_box(bm_wings, Vector((sx * 5.8, 1.4, 0.62)), Vector((1.75, 2.55, 0.22)), GRAPH, (0.0, sx * 0.06, 0.0))
        add_box(bm_wings, Vector((sx * 5.8, 1.4, 0.72)), Vector((1.35, 2.10, 0.08)), GUN, (0.0, sx * 0.06, 0.0))
        # Recessed circular cyan RCS thruster ring tucked right at the wing-cheek notch!
        add_cyl(bm_wings, Vector((sx * 8.15, 2.35, 0.34)), 0.58, 0.54, 0.18, 24, GRAPH)
        add_cyl(bm_wings, Vector((sx * 8.15, 2.35, 0.42)), 0.38, 0.34, 0.10, 20, CYAN)
        # Tiny recessed forward white running light in the Python wing notch
        add_box(bm_wings, Vector((sx * 7.65, 3.85, 0.06)), Vector((0.68, 0.32, 0.22)), NAV, (0.0, 0.0, -sx * 0.35))
        # Flush Delta-Flyer style integrated crimson Bussard scoop & cyan warp plate on outer wing leading/trailing bays
        add_box(bm_wings, Vector((sx * 6.5, 5.2, 0.12)), Vector((0.85, 2.4, 0.36)), BUSS, (0.0, 0.0, sx * 0.56))
        add_box(bm_wings, Vector((sx * 8.8, -3.8, 0.28)), Vector((1.65, 1.45, 0.14)), CYAN, (0.0, sx * 0.06, 0.0))
        # Subtle dark heat-vent slits aft of the RCS port
        for vi in range(3):
            add_box(bm_wings, Vector((sx * (8.4 + vi * 0.35), -0.6, 0.32)), Vector((0.14, 0.95, 0.14)), GRAPH)

    finish_obj("HeroV4_DeltaWings", bm_wings, mats, root, smooth_deg=26.0)

    # =========================================================================
    # 3. MATTE DARK GRAPHITE CHASSIS, AFT RADIATOR HUMP & DRIVES
    # =========================================================================
    bm_chas = bmesh.new()
    # Recessed glowing forward sensor slit on the seamless graphite nose tip
    add_box(bm_chas, Vector((0.0, 16.02, 0.02)), Vector((0.52, 0.12, 0.14)), NAV)

    # Raised Dark-Graphite Louvered Aft Reactor / Radiator Hump behind the circular bridge dome (y = -7.2 .. -1.6)
    hump_rings = [
        [Vector((-2.15, -7.2, 1.55)), Vector((-1.65, -7.2, 2.55)), Vector((1.65, -7.2, 2.55)), Vector((2.15, -7.2, 1.55))],
        [Vector((-2.35, -3.8, 1.95)), Vector((-1.80, -3.8, 2.95)), Vector((1.80, -3.8, 2.95)), Vector((2.35, -3.8, 1.95))],
        [Vector((-1.95, -1.6, 2.05)), Vector((-1.45, -1.6, 2.82)), Vector((1.45, -1.6, 2.82)), Vector((1.95, -1.6, 2.05))],
    ]
    add_loft(bm_chas, hump_rings, GRAPH, True)
    # Radiator louver fins embedded flush along the sloped aft hump
    for li in range(7):
        t = li / 6.0
        ly = -6.6 + li * 0.72
        lz = 2.58 + 0.32 * math.sin(t * math.pi * 0.85)
        add_box(bm_chas, Vector((0.0, ly, lz)), Vector((3.15, 0.16, 0.28)), GUN)

    # Aft Recessed Main Epstein Drive + Twin Flanking Impulse Thrusters (at y = -9.8 .. -10.8)
    add_cyl(bm_chas, Vector((0.0, -9.8, 0.15)), 1.75, 1.45, 1.6, 32, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    add_cyl(bm_chas, Vector((0.0, -10.65, 0.15)), 1.42, 1.48, 0.35, 32, CYAN, (math.pi * 0.5, 0.0, 0.0))
    for sx in (-3.2, 3.2):
        add_box(bm_chas, Vector((sx, -9.2, 0.15)), Vector((2.2, 1.6, 1.15)), GRAPH)
        add_box(bm_chas, Vector((sx, -10.05, 0.15)), Vector((1.65, 0.25, 0.65)), CYAN)

    # Ventral Deck-2 Docking Collar (cleanly flush on belly)
    add_cyl(bm_chas, Vector((0.0, -1.0, -1.55)), 1.75, 1.55, 0.55, 24, GUN)
    add_cyl(bm_chas, Vector((0.0, -1.0, -1.82)), 1.25, 1.25, 0.12, 24, GRAPH)

    finish_obj("HeroV4_Chassis", bm_chas, mats, root, smooth_deg=30.0)

    # =========================================================================
    # 4. SIGNATURE TELESCOPING ALCUBIERRE WARP RING <-> CURVED TIE-WINGS
    #    Centered at y = -4.2 so the sleek Delta-Flyer x Python prow projects cleanly forward!
    # =========================================================================
    def build_ring_arc(bm_t, sx_dir: float, a0: float, a1: float, r_in: float, r_out: float, y_list: tuple, z_scale: float = 1.0) -> None:
        segs = 20
        for yr in y_list:
            outer_r, coil_r = [], []
            for i in range(segs + 1):
                t = i / float(segs)
                ang = a0 + t * (a1 - a0)
                ca, sa = math.cos(ang), math.sin(ang)
                r_sp = r_out - r_in
                r1, r2 = r_in + r_sp * 0.28, r_in + r_sp * 0.72
                yt_in = 0.36 * z_scale
                yt_m = 0.62 * z_scale
                yt_out = 0.26 * z_scale
                outer_r.append([
                    Vector((sx_dir * ca * r_in,  yr - yt_in,  sa * r_in)),
                    Vector((sx_dir * ca * r1,    yr - yt_m,   sa * r1)),
                    Vector((sx_dir * ca * r2,    yr - yt_m * 0.9, sa * r2)),
                    Vector((sx_dir * ca * r_out, yr - yt_out, sa * r_out)),
                    Vector((sx_dir * ca * r_out, yr + yt_out, sa * r_out)),
                    Vector((sx_dir * ca * r2,    yr + yt_m * 0.9, sa * r2)),
                    Vector((sx_dir * ca * r1,    yr + yt_m,   sa * r1)),
                    Vector((sx_dir * ca * r_in,  yr + yt_in,  sa * r_in)),
                ])
                c0 = r_in - 0.26
                yc = 0.18 * z_scale
                coil_r.append([
                    Vector((sx_dir * ca * c0,   yr - yc, sa * c0)),
                    Vector((sx_dir * ca * r_in, yr - yc, sa * r_in)),
                    Vector((sx_dir * ca * r_in, yr + yc, sa * r_in)),
                    Vector((sx_dir * ca * c0,   yr + yc, sa * c0)),
                ])
            add_loft(bm_t, outer_r, PRI, True)
            add_loft(bm_t, coil_r, CYAN, True)

    wing_half = math.radians(30.0)
    y_rings = (-5.6, -2.8)
    y_mid = -4.2
    for side_tag, sx in [("Starboard", 1.0), ("Port", -1.0)]:
        bm_hub = bmesh.new()
        build_ring_arc(bm_hub, sx, -wing_half, wing_half, 11.4, 12.8, y_rings, 1.0)
        # Sleek pylon connecting clipped wingtip (10.5) to ring hub (11.6)
        for yr in y_rings:
            add_box(bm_hub, Vector((sx * 10.6, yr, 0.0)), Vector((2.6, 0.55, 0.85)), GUN)
            add_box(bm_hub, Vector((sx * 10.6, yr, 0.45)), Vector((2.2, 0.22, 0.12)), ACC)
        # 32-seg Starfleet crimson-dome warp nacelle integrated on outer ring apex (x = ±12.6)
        nx = sx * 12.6
        add_cyl(bm_hub, Vector((nx, y_mid, 0.0)), 0.78, 0.78, 5.8, 32, PRI, (math.pi * 0.5, 0.0, 0.0))
        add_cyl(bm_hub, Vector((nx, y_mid - 0.3, 0.0)), 0.83, 0.83, 0.55, 32, ACC, (math.pi * 0.5, 0.0, 0.0))
        add_cyl(bm_hub, Vector((nx, y_mid + 2.95, 0.0)), 0.82, 0.78, 0.28, 32, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        add_box(bm_hub, Vector((nx, y_mid, 0.0)), Vector((1.62, 3.8, 0.34)), CYAN)
        for li in range(5):
            add_box(bm_hub, Vector((nx, y_mid - 1.4 + li * 0.7, 0.0)), Vector((1.66, 0.12, 0.38)), GRAPH)
        # Smooth 8-ring hemispherical crimson Bussard collector dome
        dome_y0 = y_mid + 3.08
        for di in range(8):
            t0, t1 = di / 8.0, (di + 1) / 8.0
            ra = 0.76 * math.sqrt(max(0.03, 1.0 - t0 * t0 * 0.97))
            rb = 0.76 * math.sqrt(max(0.01, 1.0 - t1 * t1 * 0.97))
            add_cyl(bm_hub, Vector((nx, dome_y0 + (t0 + t1) * 0.5 * 1.05, 0.0)), rb, ra, 1.05 / 8.0, 32, BUSS, (math.pi * 0.5, 0.0, 0.0))
        add_cyl(bm_hub, Vector((nx, y_mid - 3.55, 0.0)), 0.78, 0.36, 1.35, 28, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        add_cyl(bm_hub, Vector((nx, y_mid - 4.30, 0.0)), 0.32, 0.26, 0.28, 20, CYAN, (math.pi * 0.5, 0.0, 0.0))
        finish_obj(f"Alcubierre_Wing{side_tag}", bm_hub, mats, root, smooth_deg=36.0)

        bm_top = bmesh.new()
        build_ring_arc(bm_top, sx, math.radians(28.0), math.pi * 0.5, 11.62, 12.55, y_rings, 0.78)
        finish_obj(f"Alcubierre_Arc{side_tag}Top", bm_top, mats, root, smooth_deg=36.0)

        bm_bot = bmesh.new()
        build_ring_arc(bm_bot, sx, -math.pi * 0.5, math.radians(-28.0), 11.62, 12.55, y_rings, 0.78)
        finish_obj(f"Alcubierre_Arc{side_tag}Bot", bm_bot, mats, root, smooth_deg=36.0)

    # Add studio lighting in Blender so live viewport / Material Preview / Rendered look crisp immediately!
    sun_d = bpy.data.lights.new("KeySun", type="SUN")
    sun_d.energy = 3.2
    sun_o = bpy.data.objects.new("KeySun", sun_d)
    sun_o.rotation_euler = (math.radians(48), math.radians(12), math.radians(-35))
    bpy.context.collection.objects.link(sun_o)

    rim_d = bpy.data.lights.new("RimSun", type="SUN")
    rim_d.energy = 1.2
    rim_d.color = (0.45, 0.78, 1.0)
    rim_o = bpy.data.objects.new("RimSun", rim_d)
    rim_o.rotation_euler = (math.radians(125), math.radians(-15), math.radians(145))
    bpy.context.collection.objects.link(rim_o)

    if bpy.context.scene.world is None:
        bpy.context.scene.world = bpy.data.worlds.new("SpaceWorld")
    bpy.context.scene.world.use_nodes = True
    bg = bpy.context.scene.world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.015, 0.025, 0.055, 1.0)
        bg.inputs["Strength"].default_value = 0.65

    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH")
    print(f"BUILT Hero_Ship_v4 live in Blender: {len([o for o in bpy.data.objects if o.type == 'MESH'])} meshes, {tris} tris")


def export_modular_hull_wedge() -> None:
    """Exports Hero_Ship_v4's 3 hull meshes in Godot's upright frame (+Z nose, +Y dorsal, z_ring=0)
    directly to assets/models/ships/modular/hull_wedge.glb so it plugs into Dry Dock, Berth A-1, & Space Flight!"""
    build_hero_ship_v4()
    # Remove the preview Alcubierre rings & lights so modular drive_*.glb snaps cleanly onto the wingtips
    for obj in list(bpy.data.objects):
        if obj.name.startswith("Alcubierre_") or obj.type == "LIGHT":
            bpy.data.objects.remove(obj, do_unlink=True)
    # Bake proper right-handed upright transform: rot_z(180) @ rot_x(+90) then shift +4.2 along +Z so wingtips sit at z=0
    xf = Matrix.Translation((0.0, 0.0, 4.2)) @ Matrix.Rotation(math.pi, 4, 'Z') @ Matrix.Rotation(math.pi * 0.5, 4, 'X')
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            obj.data.transform(xf)
            obj.data.update()

    mod_dir = os.path.join(OUT_DIR, "modular")
    blend_dir = os.path.join(mod_dir, "blend")
    os.makedirs(blend_dir, exist_ok=True)
    blend_path = os.path.join(blend_dir, "Hero_Ship_v4.blend")
    glb_path = os.path.join(mod_dir, "hull_wedge.glb")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        export_format="GLB",
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
    )
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in meshes)
    print(f"EXPORTED {glb_path}: {len(meshes)} meshes, {tris} tris")


if __name__ == "__main__":
    if bpy.app.background:
        export_modular_hull_wedge()
    else:
        build_hero_ship_v4()
