#!/usr/bin/env python3
"""
Build the External Zero-G Capital Docking Ring (1:100 scale -> 1.24 km diameter in Godot)
in Blender 5.x with embedded Screaming Brain Studios 2000s photo-sourced industrial textures,
and export to assets/models/stations/zero_g_dock_ring.glb (+ .blend).

In Godot (OrbitalInfrastructure), this ring is instantiated at scale 100.0 around the moored
~950 m Coalition Capital Cruiser right outside Pacifica Station's mail slot.
"""

from __future__ import annotations

import math
import os
import bpy
import bmesh
from mathutils import Matrix, Vector

PROJECT_ROOT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
SBS_BASE = os.path.join(PROJECT_ROOT, "assets", "textures", "SBS Textures")
OUT_BLEND = os.path.join(PROJECT_ROOT, "assets", "models", "stations", "zero_g_dock_ring.blend")
OUT_GLB = os.path.join(PROJECT_ROOT, "assets", "models", "stations", "zero_g_dock_ring.glb")


def make_tex_mat(name: str, color: tuple[float, float, float], tex_rel: str | None = None,
                 metallic: float = 0.35, roughness: float = 0.48,
                 emission: tuple[float, float, float] | None = None,
                 emission_strength: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength

    if tex_rel:
        tex_path = os.path.join(SBS_BASE, tex_rel)
        if os.path.exists(tex_path):
            img = bpy.data.images.load(tex_path, check_existing=True)
            img.colorspace_settings.name = "sRGB"
            tex_node = nt.nodes.new("ShaderNodeTexImage")
            tex_node.image = img
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 0.85
            mix.inputs[6].default_value = (*color, 1.0)  # A
            nt.links.new(tex_node.outputs["Color"], mix.inputs[7])  # B
            nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
            return mat

    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    return mat


def _append_tmp(bm: bmesh.types.BMesh, tmp: bmesh.types.BMesh) -> None:
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    vmap = {v.index: bm.verts.new(v.co) for v in tmp.verts}
    for f in tmp.faces:
        try:
            nf = bm.faces.new([vmap[v.index] for v in f.verts])
            nf.material_index = f.material_index
            nf.smooth = f.smooth
        except ValueError:
            pass
    tmp.free()


def add_box(bm: bmesh.types.BMesh, center: tuple[float, float, float],
            size: tuple[float, float, float], mat_idx: int,
            rot_x: float = 0.0, rot_y: float = 0.0, rot_z: float = 0.0,
            bevel: float = 0.0) -> None:
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0)
    bmesh.ops.scale(tmp, vec=Vector(size), verts=tmp.verts)
    if bevel > 0.0:
        bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=1,
                        affect='EDGES', clamp_overlap=True)
        bmesh.ops.dissolve_degenerate(tmp, dist=1e-4, edges=tmp.edges)
        bmesh.ops.remove_doubles(tmp, verts=tmp.verts, dist=1e-4)
    rot = Matrix.Rotation(rot_z, 4, 'Z') @ Matrix.Rotation(rot_y, 4, 'Y') @ Matrix.Rotation(rot_x, 4, 'X')
    bmesh.ops.transform(tmp, matrix=Matrix.Translation(Vector(center)) @ rot, verts=tmp.verts)
    for f in tmp.faces:
        f.material_index = mat_idx
    _append_tmp(bm, tmp)


def add_cyl(bm: bmesh.types.BMesh, center: tuple[float, float, float],
            radius: float, depth: float, segs: int, mat_idx: int,
            axis: str = 'Z') -> None:
    tmp = bmesh.new()
    bmesh.ops.create_cone(tmp, cap_ends=True, cap_tris=False, segments=segs,
                          radius1=radius, radius2=radius, depth=depth)
    if axis == 'X':
        rot = Matrix.Rotation(math.pi * 0.5, 4, 'Y')
    elif axis == 'Y':
        rot = Matrix.Rotation(math.pi * 0.5, 4, 'X')
    else:
        rot = Matrix.Identity(4)
    bmesh.ops.transform(tmp, matrix=Matrix.Translation(Vector(center)) @ rot, verts=tmp.verts)
    for f in tmp.faces:
        f.material_index = mat_idx
        f.smooth = True
    _append_tmp(bm, tmp)


def add_sphere(bm: bmesh.types.BMesh, center: tuple[float, float, float],
               radius: float, mat_idx: int) -> None:
    tmp = bmesh.new()
    bmesh.ops.create_uvsphere(tmp, u_segments=16, v_segments=10, radius=radius)
    bmesh.ops.transform(tmp, matrix=Matrix.Translation(Vector(center)), verts=tmp.verts)
    for f in tmp.faces:
        f.material_index = mat_idx
        f.smooth = True
    _append_tmp(bm, tmp)


def add_revolved_y(bm: bmesh.types.BMesh, ry_pts: list[tuple[float, float]],
                   segs: int, mat_idx: int) -> None:
    """Revolve a closed 2D (radius_in_XZ, y) profile around the Y axis (ship axis in Blender)."""
    tmp = bmesh.new()
    n = len(ry_pts)
    rings = []
    for s in range(segs):
        a = math.tau * s / segs
        ca, sa = math.cos(a), math.sin(a)
        rings.append([tmp.verts.new(Vector((r * ca, y, r * sa))) for r, y in ry_pts])
    for s in range(segs):
        ns = (s + 1) % segs
        for i in range(n):
            ni = (i + 1) % n
            f = tmp.faces.new((rings[s][i], rings[ns][i], rings[ns][ni], rings[s][ni]))
            f.material_index = mat_idx
    _append_tmp(bm, tmp)


def finalize_mesh(bm: bmesh.types.BMesh, name: str, mats: list[bpy.types.Material],
                  col: bpy.types.Collection) -> bpy.types.Object:
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)
    used = sorted({f.material_index for f in bm.faces})
    remap = {old_i: new_i for new_i, old_i in enumerate(used)}
    for f in bm.faces:
        f.material_index = remap[f.material_index]

    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    uv_layer = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        n = poly.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for li in poly.loop_indices:
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            if az >= ax and az >= ay:
                uv_layer.data[li].uv = (co.x * 0.45, co.y * 0.45)
            elif ax >= ay:
                uv_layer.data[li].uv = (co.y * 0.45, co.z * 0.45)
            else:
                uv_layer.data[li].uv = (co.x * 0.45, co.z * 0.45)

    for old_i in used:
        mesh.materials.append(mats[old_i])
    obj = bpy.data.objects.new(name, mesh)
    col.objects.link(obj)
    return obj


def build_zero_g_dock() -> dict:
    for c in list(bpy.data.collections):
        if c.name == "ZeroGDockRing":
            for obj in list(c.objects):
                bpy.data.objects.remove(obj, do_unlink=True)
            bpy.data.collections.remove(c)

    col = bpy.data.collections.new("ZeroGDockRing")
    bpy.context.scene.collection.children.link(col)

    # Embedded Screaming Brain Studios 2000s photo-sourced industrial textures!
    mats = [
        make_tex_mat("M_Dock_Steel",  (0.82, 0.85, 0.90), "SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_01-256x256.png", 0.45, 0.38),
        make_tex_mat("M_Dock_Dark",   (0.32, 0.36, 0.42), "SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_05-256x256.png", 0.50, 0.48),
        make_tex_mat("M_Dock_Grate",  (0.28, 0.32, 0.36), "SBS - Tiny Texture Pack 3 - Medium/256x256/Grating/Grating_06-256x256.png", 0.55, 0.52),
        make_tex_mat("M_Dock_Tank",   (0.90, 0.91, 0.93), "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_03-512x512.png", 0.25, 0.42),
        make_tex_mat("M_Dock_Hazard", (0.96, 0.64, 0.14), None, 0.10, 0.40, (0.96, 0.64, 0.14), 0.35),
        make_tex_mat("M_Dock_Blue",   (0.18, 0.42, 0.78), "SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_01-256x256.png", 0.30, 0.38),
        make_tex_mat("M_Dock_Cyan",   (0.30, 0.92, 1.00), None, 0.0,  0.20, (0.30, 0.92, 1.00), 2.4),
        make_tex_mat("M_Dock_Amber",  (1.00, 0.66, 0.18), None, 0.0,  0.20, (1.00, 0.66, 0.18), 2.2),
        make_tex_mat("M_Dock_White",  (0.96, 0.98, 1.00), None, 0.0,  0.20, (0.96, 0.98, 1.00), 2.6),
    ]
    M_STEEL, M_DARK, M_GRATE, M_TANK, M_HAZ, M_BLUE, M_CYAN, M_AMBER, M_WHITE = range(9)

    bm = bmesh.new()
    SEGS = 32

    # 1. TWIN COAXIAL ZERO-G DOCKING RINGS (fore & aft rings at y = +-3.6, radius 5.4..6.2 = 1.24 km dia!)
    ring_prof = [
        (5.35, -0.52), (5.58, -0.78), (6.02, -0.78), (6.24, -0.50),
        (6.24,  0.50), (6.02,  0.78), (5.58,  0.78), (5.35,  0.52),
    ]
    for ry in (-3.6, 3.6):
        shifted = [(r, y + ry) for r, y in ring_prof]
        add_revolved_y(bm, shifted, SEGS, M_STEEL)
        # Glowing inner guide rail + outer cobalt accent trim
        cyan_p = [(5.24, ry - 0.14), (5.38, ry - 0.14), (5.38, ry + 0.14), (5.24, ry + 0.14)]
        add_revolved_y(bm, cyan_p, SEGS, M_CYAN)
        blue_p = [(6.18, ry - 0.24), (6.32, ry - 0.24), (6.32, ry + 0.24), (6.18, ry + 0.24)]
        add_revolved_y(bm, blue_p, SEGS, M_BLUE)

        # 16 heavy industrial rib clamps & warm crew window pods around each ring
        for k in range(16):
            ang = math.tau * k / 16.0
            ca, sa = math.cos(ang), math.sin(ang)
            add_box(bm, (ca * 5.82, ry, sa * 5.82), (1.05, 1.72, 0.36), M_DARK, rot_y=-ang, bevel=0.04)
            if k % 2 == 1:
                add_box(bm, (ca * 6.32, ry, sa * 6.32), (0.28, 0.56, 0.72), M_AMBER, rot_y=-ang)

    # 2. 4 HEAVY LONGITUDINAL MOORING SPINES & GRATING GANTRIES CONNECTING THE TWO RINGS --------------
    for k in range(4):
        ang = math.tau * k / 4.0 + math.pi * 0.25
        ca, sa = math.cos(ang), math.sin(ang)
        # Main longitudinal girder truss (y = -5.8 .. +5.8 = 1.16 km long!)
        add_box(bm, (ca * 5.85, 0.0, sa * 5.85), (0.72, 11.6, 0.85), M_DARK, rot_y=-ang, bevel=0.05)
        add_box(bm, (ca * 5.42, 0.0, sa * 5.42), (0.28, 10.8, 0.62), M_GRATE, rot_y=-ang)
        add_box(bm, (ca * 5.26, 0.0, sa * 5.26), (0.10, 10.2, 0.14), M_WHITE, rot_y=-ang)
        # End docking strobe pylons
        for sy in (-5.95, 5.95):
            add_box(bm, (ca * 5.85, sy, sa * 5.85), (0.45, 0.36, 0.45), M_HAZ, rot_y=-ang)
            add_box(bm, (ca * 5.85, sy + math.copysign(0.24, sy), sa * 5.85), (0.28, 0.18, 0.28), M_AMBER, rot_y=-ang)

    # 3. 6 ARTICULATED CAPITAL-SHIP MOORING UMBILICAL BOOMS (reaching inward toward the moored cruiser)
    for ry in (-3.6, 0.0, 3.6):
        for sx in (-1.0, 1.0):
            # Boom reaching inward from x = +-5.5 to x = +-2.0
            add_box(bm, (sx * 3.75, ry, 0.0), (3.50, 0.44, 0.48), M_STEEL, bevel=0.04)
            add_box(bm, (sx * 3.75, ry, 0.0), (3.10, 0.52, 0.18), M_DARK)
            # Hydraulic docking clamp collar at tip
            add_box(bm, (sx * 1.95, ry, 0.0), (0.48, 0.92, 0.96), M_HAZ, bevel=0.05)
            add_box(bm, (sx * 1.68, ry, 0.0), (0.14, 0.60, 0.60), M_CYAN)

    # 4. DORSAL ZERO-G CONTROL TOWER & COMMS ARRAY (perched atop the fore ring at z = +6.6) -----------
    add_box(bm, (0.0, 3.6, 6.75), (2.40, 2.20, 1.35), M_STEEL, bevel=0.08)
    add_box(bm, (0.0, 3.6, 7.65), (1.80, 1.65, 0.72), M_DARK, bevel=0.06)
    # Wrap-around glowing cyan ATC observation deck windows
    add_box(bm, (0.0, 3.6, 7.68), (1.88, 1.72, 0.24), M_CYAN)
    # Twin comms masts & radar dish
    for sx in (-0.65, 0.65):
        add_cyl(bm, (sx, 3.6, 8.85), 0.07, 1.90, 8, M_STEEL, axis='Z')
        add_box(bm, (sx, 3.6, 9.85), (0.16, 0.16, 0.16), M_AMBER)

    # 5. VENTRAL CRYOGENIC PROPELLANT SPHERES (4 pressurized tanks nestled under the rings) -----------
    for ry in (-3.6, 3.6):
        for sx in (-1.65, 1.65):
            add_sphere(bm, (sx, ry, -6.85), 0.92, M_TANK)
            add_box(bm, (sx, ry, -6.15), (0.36, 0.36, 0.65), M_HAZ)

    dock_obj = finalize_mesh(bm, "ZeroG_DockingRing", mats, col)

    bpy.context.view_layer.update()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)

    bpy.ops.object.select_all(action='DESELECT')
    dock_obj.select_set(True)
    bpy.context.view_layer.objects.active = dock_obj

    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_materials='EXPORT',
        export_normals=True,
        export_texcoords=True,
    )

    total_tris = sum(len(p.vertices) - 2 for p in dock_obj.data.polygons)
    return {
        "object": dock_obj.name,
        "dims": [round(x, 2) for x in dock_obj.dimensions],
        "tris": total_tris,
        "blend": OUT_BLEND,
        "glb": OUT_GLB,
        "glb_bytes": os.path.getsize(OUT_GLB) if os.path.exists(OUT_GLB) else 0,
    }


if __name__ == "__main__":
    print(build_zero_g_dock())
