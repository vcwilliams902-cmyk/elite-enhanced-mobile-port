#!/usr/bin/env python3
"""
Build the Hero Pacifica Station exterior (Babylon 5 + Elite Orbis O'Neill Cylinder fusion)
in Blender 5.x and export to assets/models/b5_oneill.glb (+ assets/models/stations/pacifica_exterior.blend).

Coordinate conventions:
  Model units = 100 m (OrbitalStationExterior applies station_scale = 100.0 and rotation.x = PI/2).
  Blender +Z -> glTF +Y -> Godot +Z (toward the mail slot at z = +168..+170).
  Exact compatibility with OrbitalStationExterior:
    - Objects: B5_ONeill_Hull (spinning drum) and B5_ONeill_Counterweight (counter-rotating Orbis wheel)
    - Materials: B5_Hull, B5_Dark, B5_TrimBlue, B5_AccentOrange
    - Drum radius = 42.0 (matches ExteriorSolariumSkylights at r=42.42, ForeShoulder at z=114..135)
    - Counterweight rim = 52.0..57.5 (matches CounterweightRimWindows at r=56.48, z=-5.8..+5.8)
    - Fore hub bore kept open inside r = 2.35 at z = 158..162 for StationPort!
"""

from __future__ import annotations

import math
import os
import bpy
import bmesh
from mathutils import Matrix, Vector

PROJECT_ROOT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_BLEND = os.path.join(PROJECT_ROOT, "assets", "models", "stations", "pacifica_exterior.blend")
OUT_GLB = os.path.join(PROJECT_ROOT, "assets", "models", "b5_oneill.glb")


def make_mat(name: str, color: tuple[float, float, float], metallic: float = 0.25,
             roughness: float = 0.55, emission: tuple[float, float, float] | None = None,
             emission_strength: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        bsdf = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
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


def add_revolved_profile(bm: bmesh.types.BMesh, rz_pts: list[tuple[float, float]],
                         segs: int, mat_idx: int, closed_profile: bool = True,
                         smooth: bool = False) -> None:
    """Revolve a 2D (radius, z) profile around the Z axis as a clean closed manifold solid."""
    tmp = bmesh.new()
    n = len(rz_pts)
    rings = []
    for s in range(segs):
        a = math.tau * s / segs
        ca, sa = math.cos(a), math.sin(a)
        rings.append([tmp.verts.new(Vector((r * ca, r * sa, z))) for r, z in rz_pts])
    limit = n if closed_profile else n - 1
    for s in range(segs):
        ns = (s + 1) % segs
        for i in range(limit):
            ni = (i + 1) % n
            f = tmp.faces.new((rings[s][i], rings[ns][i], rings[ns][ni], rings[s][ni]))
            f.material_index = mat_idx
            f.smooth = smooth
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

    # Box-projection UVs (avoids zero-area UVs on Z-facing end caps)
    uv_layer = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        n = poly.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for li in poly.loop_indices:
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            if az >= ax and az >= ay:
                uv_layer.data[li].uv = (co.x * 0.04, co.y * 0.04)
            elif ax >= ay:
                uv_layer.data[li].uv = (co.y * 0.04, co.z * 0.04)
            else:
                uv_layer.data[li].uv = (co.x * 0.04, co.z * 0.04)

    for old_i in used:
        mesh.materials.append(mats[old_i])
    obj = bpy.data.objects.new(name, mesh)
    col.objects.link(obj)
    return obj


def build_station() -> dict:
    # Replace our own collection if re-running, and clear other scene collections so the viewport shows the station cleanly
    for c in list(bpy.data.collections):
        if c.name in ("PacificaExterior", "JetOrbitalCar"):
            for obj in list(c.objects):
                bpy.data.objects.remove(obj, do_unlink=True)
            bpy.data.collections.remove(c)
    if bpy.data.objects.get("Cube"):
        bpy.data.objects.remove(bpy.data.objects["Cube"], do_unlink=True)

    col = bpy.data.collections.new("PacificaExterior")
    bpy.context.scene.collection.children.link(col)

    # Exact material names expected by OrbitalStationExterior._build_station()
    mats = [
        make_mat("B5_Hull",         (0.86, 0.88, 0.92), metallic=0.25, roughness=0.45),  # 0 ceramic/steel hull
        make_mat("B5_Dark",         (0.20, 0.24, 0.30), metallic=0.45, roughness=0.50),  # 1 dark armor/trusses
        make_mat("B5_TrimBlue",     (0.16, 0.38, 0.74), metallic=0.30, roughness=0.40),  # 2 Coalition cobalt trim
        make_mat("B5_AccentOrange", (0.96, 0.52, 0.16), metallic=0.10, roughness=0.35,
                 emission=(0.96, 0.52, 0.16), emission_strength=1.4),                    # 3 glowing Orbis orange rings
    ]
    M_HULL, M_DARK, M_BLUE, M_ORANGE = 0, 1, 2, 3

    # =================================================================================================
    # 1. B5_ONeill_Hull (Spinning Habitat Drum + Fore Orbis Docking Bulb + Aft Reactor Section)
    # =================================================================================================
    bm_hull = bmesh.new()
    SEGS = 48

    # Main armored hollow-shell cylinder (outer r = 42.0, inner r = 39.2 so it never intrudes into habitat r=35.6!)
    # Sculpted with stepped fore shoulder (z=114..135) -> Orbis armored docking bulb (z=135..160) -> aft reactor cone (z=-114..-162)
    drum_profile = [
        # Outer wall from aft to fore
        (8.0,  -164.0),
        (16.0, -160.0),
        (24.0, -148.0),
        (34.0, -135.0),
        (41.2, -124.0),
        (42.0, -114.0),
        (42.0,  114.0),
        (36.6,  135.0),   # Fore shoulder taper (matches ForeShoulderObservationDecks)
        (37.4,  138.0),   # Orbis fore bulb step-out
        (37.4,  151.0),
        (31.0,  159.0),
        (14.5,  160.5),
        # Inner bore lip (stays cleanly outside StationPort HUB_R = 2.3!)
        (14.5,  158.0),
        (29.0,  156.5),
        (35.0,  148.0),
        (35.0,  135.0),
        (39.4,  114.0),
        (39.4, -114.0),
        (32.0, -135.0),
        (14.0, -156.0),
        (8.0,  -160.0),
    ]
    add_revolved_profile(bm_hull, drum_profile, SEGS, M_HULL, closed_profile=True)

    # Raised stepped armor bands & glowing Orbis orange accent rings around the hull (Image 8 signature!)
    for bz, bw, br, bmat in [
        (-138.0, 5.0, 35.8, M_DARK),
        (-120.0, 4.2, 42.3, M_DARK),
        (-68.0,  6.5, 42.5, M_DARK),
        (-68.0,  1.2, 42.9, M_ORANGE),
        (0.0,   14.0, 42.4, M_DARK),
        (68.0,   6.5, 42.5, M_DARK),
        (68.0,   1.2, 42.9, M_ORANGE),
        (138.0,  3.2, 38.2, M_BLUE),
        (144.5,  1.4, 38.4, M_ORANGE),
        (151.0,  3.2, 38.2, M_DARK),
    ]:
        prof = [(br - 1.2, bz - bw * 0.5), (br, bz - bw * 0.42), (br, bz + bw * 0.42), (br - 1.2, bz + bw * 0.5)]
        add_revolved_profile(bm_hull, prof, SEGS, bmat, closed_profile=True)

    # 12 heavy longitudinal structural armor spines along the drum (between the 3 skylight strips & 3 midship window ribs)
    for k in range(12):
        # Offset angles so they frame the 3 skylight strips cleanly without covering them
        ang = math.tau * (k + 0.5) / 12.0
        ca, sa = math.cos(ang), math.sin(ang)
        # Main longitudinal spine beam (fore & aft bays)
        for z_mid in (-64.0, 64.0):
            add_box(bm_hull, (ca * 42.6, sa * 42.6, z_mid), (1.35, 2.2, 76.0), M_DARK, rot_z=ang, bevel=0.15)
            add_box(bm_hull, (ca * 43.2, sa * 43.2, z_mid), (0.55, 1.1, 72.0), M_HULL, rot_z=ang)

    # 12 Orbis-style forward armored radiator fins & antennae around the fore docking bulb (Image 8!)
    for k in range(12):
        ang = math.tau * k / 12.0
        ca, sa = math.cos(ang), math.sin(ang)
        add_box(bm_hull, (ca * 36.2, sa * 36.2, 146.5), (4.6, 1.5, 18.0), M_DARK, rot_z=ang, bevel=0.15)
        add_box(bm_hull, (ca * 38.4, sa * 38.4, 146.5), (0.8, 0.7, 15.0), M_HULL, rot_z=ang)
        # Forward sensor/docking guide prong extending past the bulb rim
        if k % 2 == 0:
            add_box(bm_hull, (ca * 26.0, sa * 26.0, 163.5), (1.2, 1.2, 10.0), M_HULL, rot_z=ang)
            add_box(bm_hull, (ca * 26.0, sa * 26.0, 169.0), (0.7, 0.7, 1.6), M_ORANGE, rot_z=ang)

    # 8 heavy aft reactor buttresses + aft central sensor/exhaust core
    for k in range(8):
        ang = math.tau * k / 8.0
        ca, sa = math.cos(ang), math.sin(ang)
        add_box(bm_hull, (ca * 25.0, sa * 25.0, -146.0), (14.0, 2.6, 22.0), M_DARK, rot_z=ang, bevel=0.2)
        add_box(bm_hull, (ca * 27.5, sa * 27.5, -146.0), (10.0, 1.0, 18.0), M_BLUE, rot_z=ang)
    # Aft central reactor dome
    aft_dome = [(0.5, -172.0), (6.5, -170.0), (10.5, -163.0), (10.5, -158.0), (0.5, -158.0)]
    add_revolved_profile(bm_hull, aft_dome, 24, M_DARK, closed_profile=True)

    hull_obj = finalize_mesh(bm_hull, "B5_ONeill_Hull", mats, col)

    # =================================================================================================
    # 2. B5_ONeill_Counterweight (Colossal Spoked Elite Orbis Habitation Wheel)
    # =================================================================================================
    bm_cw = bmesh.new()

    # Chamfered octagonal Orbis habitation ring (r = 52.0..56.5, z = -6.8..+6.8, matches CounterweightRimWindows at r=56.48!)
    wheel_prof = [
        (51.8, -4.6), (53.0, -6.8), (55.4, -6.8), (56.4, -4.8),
        (56.4,  4.8), (55.4,  6.8), (53.0,  6.8), (51.8,  4.6),
    ]
    add_revolved_profile(bm_cw, wheel_prof, SEGS, M_HULL, closed_profile=True)

    # Inner & outer Orbis structural trim bands + glowing orange accent rails
    for r_b, z_b, h_b, mat_b in [
        (52.1, -6.9, 0.8, M_BLUE),
        (52.1,  6.9, 0.8, M_BLUE),
        (56.6, -6.1, 0.7, M_ORANGE),
        (56.6,  6.1, 0.7, M_ORANGE),
        (51.5,  0.0, 3.2, M_DARK),
    ]:
        p = [(r_b - 0.8, z_b - h_b * 0.5), (r_b + 0.4, z_b - h_b * 0.5),
             (r_b + 0.4, z_b + h_b * 0.5), (r_b - 0.8, z_b + h_b * 0.5)]
        add_revolved_profile(bm_cw, p, SEGS, mat_b, closed_profile=True)

    # 24 raised radial structural rib arches wrapping the Orbis wheel
    for k in range(24):
        ang = math.tau * k / 24.0
        ca, sa = math.cos(ang), math.sin(ang)
        add_box(bm_cw, (ca * 54.2, sa * 54.2, 0.0), (5.6, 1.35, 14.4), M_DARK, rot_z=ang, bevel=0.15)
        add_box(bm_cw, (ca * 57.1, sa * 57.1, 0.0), (0.6, 0.75, 12.2), M_HULL, rot_z=ang)

    # Central counter-rotating collar ring hugging outside the drum (r = 43.2..45.2)
    collar_prof = [(43.2, -5.5), (45.4, -4.6), (45.4, 4.6), (43.2, 5.5)]
    add_revolved_profile(bm_cw, collar_prof, SEGS, M_DARK, closed_profile=True)

    # 4 colossal trussed spokes linking collar (r=44.5) to Orbis wheel (r=52.2) + hub docking blisters
    for k in range(4):
        ang = math.tau * k / 4.0
        ca, sa = math.cos(ang), math.sin(ang)
        add_box(bm_cw, (ca * 48.4, sa * 48.4, 0.0), (9.2, 4.6, 6.2), M_HULL, rot_z=ang, bevel=0.2)
        add_box(bm_cw, (ca * 48.4, sa * 48.4, 0.0), (8.6, 5.2, 2.2), M_DARK, rot_z=ang)
        # Side truss ribs along each spoke
        for sz in (-3.2, 3.2):
            add_box(bm_cw, (ca * 48.4, sa * 48.4, sz), (8.2, 2.4, 0.9), M_BLUE, rot_z=ang)

    cw_obj = finalize_mesh(bm_cw, "B5_ONeill_Counterweight", mats, col)

    bpy.context.view_layer.update()
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)

    # Select ONLY our two station objects and export to assets/models/b5_oneill.glb
    bpy.ops.object.select_all(action='DESELECT')
    hull_obj.select_set(True)
    cw_obj.select_set(True)
    bpy.context.view_layer.objects.active = hull_obj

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

    total_tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in (hull_obj, cw_obj))
    return {
        "objects": [hull_obj.name, cw_obj.name],
        "hull_dims": [round(x, 2) for x in hull_obj.dimensions],
        "cw_dims": [round(x, 2) for x in cw_obj.dimensions],
        "tris": total_tris,
        "blend": OUT_BLEND,
        "glb": OUT_GLB,
        "glb_bytes": os.path.getsize(OUT_GLB) if os.path.exists(OUT_GLB) else 0,
    }


if __name__ == "__main__":
    print(build_station())
