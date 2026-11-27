"""Hero ship primitives (copied from the 2kSpace hero builder, build_hero_ship_v3_blender.py).
Minimal set ship_polish.install() needs. Frame: +Y nose, +Z up, +X starboard.
make_ceramic_mat expects the hero Aztec textures at TEX_ALBEDO / TEX_ROUGH / TEX_NORMAL;
point those at your own copies (see SKILL.md, "Hull texture")."""

import math
import os
import bmesh
import bpy
from mathutils import Matrix, Vector

TEX_DIR = os.environ.get("SHIP_TEX_DIR", os.path.dirname(os.path.abspath(__file__)))
TEX_ALBEDO = os.path.join(TEX_DIR, "hero_v3_aztec.png")
TEX_ROUGH = os.path.join(TEX_DIR, "hero_v3_aztec_rough.png")
TEX_NORMAL = os.path.join(TEX_DIR, "hero_v3_aztec_normal.png")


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

