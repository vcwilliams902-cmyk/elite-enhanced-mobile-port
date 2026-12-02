#!/usr/bin/env python3
"""
Build the JET ORBITAL walkable Japanese commuter 'densha' rail car in Blender 5.x
and export to assets/models/transit/jet_orbital_car.glb (+ .blend).

Coordinate conventions (Blender Z-up -> glTF/Godot Y-up):
  Blender X -> Godot X (across car, HALF_W = 1.47 m, IN_HALF_W = 1.33 m)
  Blender Z -> Godot Y (up, floor = 0.0 m, ROOF_Y = 2.42 m, BODY_TOP = 3.05 m)
  Blender Y -> Godot -Z (along car, LEN = 20.0 m, DOOR_Y = [-6.4, 0.0, 6.4])

Named objects exported for TransitCar (scripts/transit_car.gd):
  Car_Body           - hull, sloped cabs, bogies, roof AC/pantograph, interior walls/floor/ceiling, seats, poles, straps
  Car_Glass          - side & cab-bulkhead window glass (swapped to portal material during rides)
  DoorLeaf_{L|R}{0|1|2}_{A|B}  - 12 animated sliding door leaves, origin at closed center
    └── DoorGlass_{L|R}{0|1|2}_{A|B} - door window pane (also swapped to portal material)
"""

from __future__ import annotations

import math
import os
import bpy
import bmesh
from mathutils import Matrix, Vector

LEN = 20.0
HALF_L = LEN * 0.5            # 10.0 m
HALF_W = 1.47                 # outside half width
IN_HALF_W = 1.33              # inside wall face
ROOF_Z = 2.42                 # inside ceiling
BODY_TOP = 3.05               # exterior roof crown
DOOR_Y = (-6.4, 0.0, 6.4)     # 3 double doors per side
DOOR_W = 1.30
DOOR_H = 1.95
WIN_Z0 = 0.95
WIN_Z1 = 1.95

PROJECT_ROOT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "models", "transit")
OUT_BLEND = os.path.join(OUT_DIR, "jet_orbital_car.blend")
OUT_GLB = os.path.join(OUT_DIR, "jet_orbital_car.glb")


def make_mat(name: str, color: tuple[float, float, float], metallic: float = 0.0,
             roughness: float = 0.5, emission: tuple[float, float, float] | None = None,
             emission_strength: float = 0.0, alpha: float = 1.0) -> bpy.types.Material:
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
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
    return mat


def _append_tmp(bm: bmesh.types.BMesh, tmp: bmesh.types.BMesh) -> None:
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    vert_map = {v.index: bm.verts.new(v.co) for v in tmp.verts}
    for f in tmp.faces:
        try:
            nf = bm.faces.new([vert_map[v.index] for v in f.verts])
            nf.material_index = f.material_index
            nf.smooth = f.smooth
        except ValueError:
            pass
    tmp.free()


def add_box(bm: bmesh.types.BMesh, center: tuple[float, float, float],
            size: tuple[float, float, float], mat_idx: int,
            rot_x: float = 0.0, rot_y: float = 0.0, rot_z: float = 0.0,
            bevel: float = 0.0,
            outer_x_mat: tuple[float, int] | None = None) -> None:
    tmp = bmesh.new()
    bmesh.ops.create_cube(tmp, size=1.0)
    bmesh.ops.scale(tmp, vec=Vector(size), verts=tmp.verts)
    if bevel > 0.0:
        bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=1,
                        affect='EDGES', clamp_overlap=True)
        bmesh.ops.dissolve_degenerate(tmp, dist=1e-4, edges=tmp.edges)
        bmesh.ops.remove_doubles(tmp, verts=tmp.verts, dist=1e-4)
    rot = Matrix.Rotation(rot_z, 4, 'Z') @ Matrix.Rotation(rot_y, 4, 'Y') @ Matrix.Rotation(rot_x, 4, 'X')
    mat = Matrix.Translation(Vector(center)) @ rot
    bmesh.ops.transform(tmp, matrix=mat, verts=tmp.verts)
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    for f in tmp.faces:
        f.material_index = mat_idx
        if outer_x_mat is not None:
            sx_dir, ext_mat = outer_x_mat
            if f.normal.x * sx_dir > 0.7:
                f.material_index = ext_mat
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


def add_extruded_profile_y(bm: bmesh.types.BMesh, pts_xz: list[tuple[float, float]],
                           y0: float, y1: float, mat_idx: int,
                           cap_ends: bool = True, smooth: bool = False) -> None:
    """Extrude a closed 2D (x, z) polygon along Y from y0 to y1 as a clean closed solid."""
    tmp = bmesh.new()
    n = len(pts_xz)
    v0 = [tmp.verts.new(Vector((x, y0, z))) for x, z in pts_xz]
    v1 = [tmp.verts.new(Vector((x, y1, z))) for x, z in pts_xz]
    for i in range(n):
        j = (i + 1) % n
        f = tmp.faces.new((v0[i], v0[j], v1[j], v1[i]))
        f.material_index = mat_idx
        f.smooth = smooth
    if cap_ends and n >= 3:
        fa = tmp.faces.new(list(reversed(v0)))
        fa.material_index = mat_idx
        fb = tmp.faces.new(v1)
        fb.material_index = mat_idx
    _append_tmp(bm, tmp)


def add_prism_y(bm: bmesh.types.BMesh, x0: float, x1: float,
                pts_yz: list[tuple[float, float]], mat_idx: int) -> None:
    """Extrude a closed 2D (y, z) polygon along X from x0 to x1 as a clean closed solid."""
    tmp = bmesh.new()
    n = len(pts_yz)
    v0 = [tmp.verts.new(Vector((x0, y, z))) for y, z in pts_yz]
    v1 = [tmp.verts.new(Vector((x1, y, z))) for y, z in pts_yz]
    for i in range(n):
        j = (i + 1) % n
        f = tmp.faces.new((v0[i], v1[i], v1[j], v0[j]))
        f.material_index = mat_idx
    if n >= 3:
        fa = tmp.faces.new(v0)
        fa.material_index = mat_idx
        fb = tmp.faces.new(list(reversed(v1)))
        fb.material_index = mat_idx
    _append_tmp(bm, tmp)


def wall_spans() -> list[tuple[float, float]]:
    out = []
    y = -HALF_L + 0.45
    for dy in DOOR_Y:
        out.append((y, dy - DOOR_W * 0.5 - 0.05))
        y = dy + DOOR_W * 0.5 + 0.05
    out.append((y, HALF_L - 0.45))
    return out


def finalize_mesh(bm: bmesh.types.BMesh, name: str, mats: list[bpy.types.Material],
                  col: bpy.types.Collection, loc: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> bpy.types.Object:
    # Triangulate any n-gons so topology is strictly quads + tris
    ngons = [f for f in bm.faces if len(f.verts) > 4]
    if ngons:
        bmesh.ops.triangulate(bm, faces=ngons)

    # Compact material slots to ONLY the materials actually referenced by faces
    used_indices = sorted({f.material_index for f in bm.faces})
    remap = {old_i: new_i for new_i, old_i in enumerate(used_indices)}
    for f in bm.faces:
        f.material_index = remap[f.material_index]

    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    # Box-projection UVs
    uv_layer = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        n = poly.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for li in poly.loop_indices:
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            if az >= ax and az >= ay:
                uv_layer.data[li].uv = (co.x * 0.25, co.y * 0.25)
            elif ax >= ay:
                uv_layer.data[li].uv = (co.y * 0.25, co.z * 0.25)
            else:
                uv_layer.data[li].uv = (co.x * 0.25, co.z * 0.25)

    for old_i in used_indices:
        mesh.materials.append(mats[old_i])
    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(loc)
    col.objects.link(obj)
    return obj


def build_train() -> dict:
    old_col = bpy.data.collections.get("JetOrbitalCar")
    if old_col is not None:
        for obj in list(old_col.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.collections.remove(old_col)
    if not bpy.data.filepath and bpy.data.objects.get("Cube"):
        bpy.data.objects.remove(bpy.data.objects["Cube"], do_unlink=True)

    col = bpy.data.collections.new("JetOrbitalCar")
    bpy.context.scene.collection.children.link(col)

    mats = [
        make_mat("M_Train_Steel",      (0.76, 0.79, 0.83), metallic=0.65, roughness=0.32),   # 0
        make_mat("M_Train_SteelDark",  (0.24, 0.27, 0.32), metallic=0.55, roughness=0.48),   # 1
        make_mat("M_Train_Livery",     (0.08, 0.58, 0.34), metallic=0.15, roughness=0.35),   # 2
        make_mat("M_Train_Accent",     (0.95, 0.62, 0.14), metallic=0.10, roughness=0.35),   # 3
        make_mat("M_Train_Cream",      (0.90, 0.88, 0.82), metallic=0.0,  roughness=0.55),   # 4
        make_mat("M_Train_Floor",      (0.36, 0.38, 0.42), metallic=0.05, roughness=0.65),   # 5
        make_mat("M_Train_SeatBlue",   (0.16, 0.34, 0.66), metallic=0.0,  roughness=0.78),   # 6
        make_mat("M_Train_SeatDark",   (0.10, 0.20, 0.42), metallic=0.0,  roughness=0.80),   # 7
        make_mat("M_Train_Rubber",     (0.06, 0.07, 0.09), metallic=0.05, roughness=0.50),   # 8
        make_mat("M_Train_Yellow",     (0.96, 0.78, 0.12), metallic=0.0,  roughness=0.45),   # 9
        make_mat("M_Train_Strap",      (0.92, 0.91, 0.88), metallic=0.0,  roughness=0.40),   # 10
        make_mat("M_Train_Light",      (0.96, 0.98, 1.00), metallic=0.0,  roughness=0.20,
                 emission=(0.96, 0.98, 1.00), emission_strength=2.6),                         # 11
        make_mat("M_Train_TailRed",    (0.95, 0.16, 0.12), metallic=0.0,  roughness=0.25,
                 emission=(0.95, 0.18, 0.12), emission_strength=2.2),                         # 12
        make_mat("M_Train_LED",        (1.00, 0.64, 0.14), metallic=0.0,  roughness=0.25,
                 emission=(1.00, 0.64, 0.14), emission_strength=2.2),                         # 13
        make_mat("M_Train_Glass",      (0.45, 0.72, 0.86), metallic=0.10, roughness=0.08,
                 alpha=0.55),                                                                 # 14
    ]
    M_STEEL, M_DARK, M_LIVERY, M_ACCENT, M_CREAM, M_FLOOR = 0, 1, 2, 3, 4, 5
    M_SEAT, M_SEAT_DK, M_RUBBER, M_YELLOW, M_STRAP, M_LIGHT, M_RED, M_LED, M_GLASS = 6, 7, 8, 9, 10, 11, 12, 13, 14

    bm = bmesh.new()
    bm_glass = bmesh.new()

    # 1. FLOOR, LOWER SKIRT & UNDERFRAME CHASSIS -------------------------------------------------------
    add_box(bm, (0.0, 0.0, -0.055), (IN_HALF_W * 2.02, LEN - 0.88, 0.11), M_FLOOR)
    # Recessed aisle runner strip sitting cleanly 5 mm above floor
    add_box(bm, (0.0, 0.0, 0.005), (0.84, LEN - 1.30, 0.010), M_DARK)
    # Tapered lower body skirt (z from -0.01 down to -0.27, cleanly below floor top and walls)
    skirt_prof = [
        (-HALF_W + 0.006, -0.01), (HALF_W - 0.006, -0.01),
        (HALF_W - 0.065, -0.27), (-HALF_W + 0.065, -0.27),
    ]
    add_extruded_profile_y(bm, skirt_prof, -HALF_L + 0.42, HALF_L - 0.42, M_DARK)
    # Underframe inverter/battery equipment boxes between bogies (slightly embedded into skirt bottom)
    for ey in (-3.2, -1.3, 1.3, 3.2):
        add_box(bm, (0.62, ey, -0.45), (0.82, 1.45, 0.44), M_DARK, bevel=0.03)
        add_box(bm, (-0.62, ey, -0.45), (0.82, 1.45, 0.44), M_DARK, bevel=0.03)
    for sx in (-0.42, 0.42):
        add_cyl(bm, (sx, 0.0, -0.42), 0.16, 1.80, 12, M_STEEL, axis='Y')

    # 2. RAIL BOGIES (TRUCKS) AT y = +-6.4 m -----------------------------------------------------------
    for by in (-6.4, 6.4):
        add_box(bm, (0.0, by, -0.39), (2.10, 0.55, 0.30), M_DARK, bevel=0.02)
        for sx in (-1.02, 1.02):
            add_box(bm, (sx, by, -0.54), (0.16, 2.55, 0.24), M_DARK, bevel=0.02)
            for sy in (-0.32, 0.32):
                add_cyl(bm, (sx, by + sy, -0.42), 0.11, 0.32, 10, M_ACCENT, axis='Z')
        for ay in (-0.95, 0.95):
            add_cyl(bm, (0.0, by + ay, -0.60), 0.07, 1.98, 10, M_DARK, axis='X')
            for sx in (-0.78, 0.78):
                add_cyl(bm, (sx, by + ay, -0.60), 0.34, 0.12, 16, M_STEEL, axis='X')
                add_cyl(bm, (sx - math.copysign(0.068, sx), by + ay, -0.60), 0.38, 0.028, 16, M_STEEL, axis='X')
                add_box(bm, (sx + math.copysign(0.24, sx), by + ay, -0.58), (0.14, 0.26, 0.24), M_DARK, bevel=0.02)

    # 3. CHAMFERED ROOF SHELL, INTERIOR COVED CEILING, HVAC PODS & PANTOGRAPH --------------------------
    roof_prof = [
        (-HALF_W - 0.004, 2.45), (-HALF_W + 0.16, 2.77), (-HALF_W + 0.52, 2.98), (-0.45, BODY_TOP),
        (0.45, BODY_TOP), (HALF_W - 0.52, 2.98), (HALF_W - 0.16, 2.77), (HALF_W + 0.004, 2.45),
    ]
    add_extruded_profile_y(bm, roof_prof, -HALF_L + 0.42, HALF_L - 0.42, M_STEEL, smooth=False)
    # Dark roof crown center runner sitting proud by 15 mm
    add_box(bm, (0.0, 0.0, BODY_TOP + 0.015), (1.30, LEN - 1.30, 0.04), M_DARK)
    # Interior ceiling center slab
    add_box(bm, (0.0, 0.0, ROOF_Z + 0.045), (IN_HALF_W * 1.48, LEN - 0.92, 0.09), M_CREAM)
    for sx in (-1.0, 1.0):
        # Angled ceiling cove transitions (non-coplanar with wall top & ceiling center)
        cove_prof = [
            (sx * (IN_HALF_W - 0.005), 2.18), (sx * (IN_HALF_W - 0.29), ROOF_Z + 0.005),
            (sx * (IN_HALF_W - 0.29), ROOF_Z + 0.11), (sx * (IN_HALF_W + 0.05), 2.25),
        ]
        if sx < 0:
            cove_prof.reverse()
        add_extruded_profile_y(bm, cove_prof, -HALF_L + 0.48, HALF_L - 0.48, M_CREAM)
        # Twin continuous LED light troughs proud of ceiling by 18 mm
        add_box(bm, (sx * 0.48, 0.0, ROOF_Z - 0.018), (0.16, LEN - 1.80, 0.04), M_LIGHT)
        # Overhead luggage rack rail
        add_box(bm, (sx * (IN_HALF_W - 0.16), 0.0, 1.98), (0.28, LEN - 1.60, 0.03), M_STEEL)

    # Roof HVAC / AC pods & folded pantograph
    for ay in (-4.2, 4.2):
        add_box(bm, (0.0, ay, BODY_TOP + 0.16), (1.42, 3.40, 0.34), M_STEEL, bevel=0.07)
        for sx in (-0.72, 0.72):
            add_box(bm, (sx, ay, BODY_TOP + 0.16), (0.04, 2.40, 0.14), M_DARK)
    add_box(bm, (0.0, 0.0, BODY_TOP + 0.08), (1.10, 1.40, 0.18), M_DARK, bevel=0.02)
    for sy in (-0.42, 0.42):
        add_box(bm, (0.0, sy, BODY_TOP + 0.26), (1.28, 0.06, 0.06), M_ACCENT)
    for sx in (-0.42, 0.42):
        add_box(bm, (sx, 0.0, BODY_TOP + 0.18), (0.06, 0.95, 0.22), M_STEEL)

    # 4. SIDE WALLS, WINDOWS, EXTERIOR FLUTING, LIVERY STRIPE & BENCHES --------------------------------
    spans = wall_spans()
    for sx in (-1.0, 1.0):
        wx_in = sx * IN_HALF_W
        wx_out = sx * HALF_W
        wx_mid = sx * ((IN_HALF_W + HALF_W) * 0.5)
        thick = HALF_W - IN_HALF_W  # 0.14 m
        for y0, y1 in spans:
            yc = (y0 + y1) * 0.5
            ln = y1 - y0
            # Single solid wall boxes (cream interior, stainless steel exterior face — ZERO z-fighting!)
            add_box(bm, (wx_mid, yc, WIN_Z0 * 0.5), (thick, ln, WIN_Z0), M_CREAM, outer_x_mat=(sx, M_STEEL))
            up_h = 2.44 - WIN_Z1
            add_box(bm, (wx_mid, yc, WIN_Z1 + up_h * 0.5), (thick, ln, up_h), M_CREAM, outer_x_mat=(sx, M_STEEL))
            # Proud green livery belt stripe + upper stripe + stainless flutes (embedded 4 mm into wall -> seated, zero z-fight)
            add_box(bm, (wx_out + sx * 0.008, yc, WIN_Z0 - 0.14), (0.024, ln - 0.01, 0.20), M_LIVERY)
            add_box(bm, (wx_out + sx * 0.008, yc, 2.26), (0.024, ln - 0.01, 0.08), M_LIVERY)
            for rib_z in (0.24, 0.42, 0.58):
                add_box(bm, (wx_out + sx * 0.005, yc, rib_z), (0.018, ln - 0.02, 0.024), M_DARK)

            # Window bays with dark rubber gaskets & mullions (proud of wall faces by 10 mm -> no coplanar clash)
            n_win = max(1, int(round(ln / 1.55)))
            win_h = WIN_Z1 - WIN_Z0
            win_zc = (WIN_Z0 + WIN_Z1) * 0.5
            add_box(bm, (wx_mid, yc, WIN_Z0 + 0.028), (thick + 0.020, ln - 0.01, 0.064), M_RUBBER)
            add_box(bm, (wx_mid, yc, WIN_Z1 - 0.028), (thick + 0.020, ln - 0.01, 0.064), M_RUBBER)
            for k in range(n_win):
                wy0 = y0 + ln * k / n_win
                wy1 = y0 + ln * (k + 1) / n_win
                # Mullion pillar (embedded into top/bottom sills)
                add_box(bm, (wx_mid, wy0 + 0.055 if k == 0 else wy0, win_zc),
                        (thick + 0.018, 0.10, win_h - 0.07), M_RUBBER)
                # Glass pane (seated into rubber sills & mullions, in Car_Glass for portal swapping!)
                add_box(bm_glass, (wx_out - sx * 0.045, (wy0 + wy1) * 0.5, win_zc),
                        (0.022, (wy1 - wy0) - 0.08, win_h - 0.08), M_GLASS)
            add_box(bm, (wx_mid, y1 - 0.055, win_zc), (thick + 0.018, 0.10, win_h - 0.07), M_RUBBER)

            # Long plush densha bench seats along long wall spans (seated cleanly into floor & wall)
            if ln > 2.0:
                bx = sx * (IN_HALF_W - 0.27)
                seat_len = ln - 0.44
                add_box(bm, (sx * (IN_HALF_W - 0.28), yc, 0.16), (0.40, seat_len - 0.04, 0.34), M_DARK)
                add_box(bm, (bx, yc, 0.39), (0.48, seat_len, 0.14), M_SEAT, bevel=0.03)
                add_box(bm, (sx * (IN_HALF_W - 0.07), yc, 0.70), (0.14, seat_len, 0.50), M_SEAT_DK,
                        rot_y=sx * 0.10, bevel=0.025)
                for ey_b in (y0 + 0.19, y1 - 0.19):
                    add_box(bm, (bx, ey_b, 0.49), (0.48, 0.05, 1.00), M_STEEL, bevel=0.012)

        # Doorway headers, yellow tactile sills, LED board housings, and grab poles
        for dy in DOOR_Y:
            add_box(bm, (sx * (IN_HALF_W + 0.035), dy, 0.008), (0.20, DOOR_W - 0.04, 0.022), M_YELLOW)
            up_dh = 2.43 - DOOR_H
            add_box(bm, (wx_mid, dy, DOOR_H + up_dh * 0.5), (thick - 0.004, DOOR_W + 0.08, up_dh), M_CREAM,
                    outer_x_mat=(sx, M_STEEL))
            add_box(bm, (wx_out + sx * 0.009, dy, 2.26), (0.024, DOOR_W + 0.06, 0.08), M_LIVERY)
            add_box(bm, (wx_in - sx * 0.018, dy, DOOR_H + 0.20), (0.04, 1.18, 0.16), M_RUBBER)
            for py in (dy - DOOR_W * 0.5 - 0.16, dy + DOOR_W * 0.5 + 0.16):
                add_cyl(bm, (sx * (IN_HALF_W - 0.24), py, ROOF_Z * 0.5), 0.022, ROOF_Z + 0.02, 8, M_STEEL, axis='Z')

        # Ceiling hand-strap rail + hanging straps
        rx = sx * (IN_HALF_W - 0.46)
        add_cyl(bm, (rx, 0.0, ROOF_Z - 0.12), 0.016, LEN - 1.40, 8, M_STEEL, axis='Y')
        y = -HALF_L + 0.90
        while y < HALF_L - 0.90:
            if not any(abs(y - dy) < DOOR_W * 0.5 + 0.22 for dy in DOOR_Y):
                add_box(bm, (rx, y, ROOF_Z - 0.27), (0.018, 0.022, 0.28), M_STRAP)
                add_box(bm, (rx, y, ROOF_Z - 0.46), (0.024, 0.11, 0.11), M_STRAP, bevel=0.02)
            y += 0.48

    # 5. SLEEK SLOPED JAPANESE COMMUTER CAB NOSES AT BOTH ENDS -----------------------------------------
    for ey in (-1.0, 1.0):
        y_bulk = ey * (HALF_L - 0.45)
        add_box(bm, (0.0, y_bulk, ROOF_Z * 0.5), (IN_HALF_W * 2.00, 0.14, ROOF_Z), M_CREAM)
        add_box(bm, (0.0, y_bulk - ey * 0.085, 1.45), (0.76, 0.03, 0.86), M_RUBBER)
        add_box(bm_glass, (0.0, y_bulk - ey * 0.105, 1.45), (0.64, 0.02, 0.74), M_GLASS)

        # Aerodynamic sloped cab nose profile in (y, z), extruded across X
        y_base = ey * (HALF_L - 0.40)
        y_tip_lo = ey * (HALF_L + 0.48)
        y_tip_mid = ey * (HALF_L + 0.54)
        y_tip_hi = ey * (HALF_L + 0.18)
        y_roof = ey * (HALF_L - 0.22)
        nose_yz = [
            (y_base, -0.24), (y_tip_lo, -0.18), (y_tip_mid, 0.92),
            (y_tip_hi, 2.52), (y_roof, BODY_TOP), (y_base, BODY_TOP),
        ]
        if ey < 0:
            nose_yz.reverse()
        add_prism_y(bm, -HALF_W + 0.04, HALF_W - 0.04, nose_yz, M_STEEL)

        slope_angle = ey * 0.22
        add_box(bm, (0.0, ey * (HALF_L + 0.34), 1.82), (HALF_W * 1.82, 0.10, 1.06), M_RUBBER,
                rot_x=slope_angle, bevel=0.02)
        for sx in (-0.64, 0.64):
            add_box(bm_glass, (sx, ey * (HALF_L + 0.39), 1.74), (1.04, 0.03, 0.76), M_GLASS,
                    rot_x=slope_angle)
        add_box(bm, (0.0, ey * (HALF_L + 0.28), 2.24), (1.35, 0.07, 0.16), M_LED, rot_x=slope_angle)
        add_box(bm, (0.0, ey * (HALF_L + 0.52), 0.92), (HALF_W * 1.94, 0.10, 0.26), M_LIVERY, bevel=0.02)
        # Headlights & taillights cleanly embedded into the sloped nose face
        for sx in (-0.98, 0.98):
            add_box(bm, (sx, ey * (HALF_L + 0.51), 0.58), (0.44, 0.10, 0.20), M_RUBBER, bevel=0.02)
            add_box(bm, (sx, ey * (HALF_L + 0.555), 0.58), (0.32, 0.05, 0.12), M_LIGHT)
            add_box(bm, (sx, ey * (HALF_L + 0.51), 0.36), (0.28, 0.08, 0.08), M_RED)
        # Front anti-climber skirt & coupler
        add_box(bm, (0.0, ey * (HALF_L + 0.42), -0.26), (HALF_W * 1.72, 0.34, 0.34), M_DARK, bevel=0.04)
        add_box(bm, (0.0, ey * (HALF_L + 0.64), -0.34), (0.34, 0.38, 0.22), M_DARK, bevel=0.03)

    body_obj = finalize_mesh(bm, "Car_Body", mats, col)
    glass_obj = finalize_mesh(bm_glass, "Car_Glass", mats, col)

    # 6. 12 ANIMATED SLIDING DOOR LEAVES (origin at closed center, zero coplanar clash) ----------------
    door_objs = []
    for sx, side_ch in ((-1.0, "L"), (1.0, "R")):
        x_leaf = sx * (IN_HALF_W + 0.068)  # centered cleanly inside the 0.14 m wall pocket
        for di, dy in enumerate(DOOR_Y):
            for side_s, leaf_ch in ((-1.0, "A"), (1.0, "B")):
                closed_y = dy + side_s * (DOOR_W * 0.25)
                lw = DOOR_W * 0.5 - 0.026  # crisp gap between closed meeting leaves
                bm_d = bmesh.new()
                # Lower & upper stainless panels + side stiles + embedded livery & meeting seal
                add_box(bm_d, (0.0, 0.0, 0.51), (0.046, lw, 1.00), M_STEEL, bevel=0.006)
                add_box(bm_d, (0.0, 0.0, 1.88), (0.046, lw, 0.12), M_STEEL, bevel=0.006)
                for sy_s in (-1.0, 1.0):
                    add_box(bm_d, (0.0, sy_s * (lw * 0.5 - 0.047), 1.415), (0.042, 0.088, 0.84), M_STEEL)
                # Green livery stripe embedded cleanly into outer face
                add_box(bm_d, (sx * 0.024, 0.0, WIN_Z0 - 0.14), (0.014, lw - 0.02, 0.20), M_LIVERY)
                # Black rubber meeting seal (sits cleanly on the meeting edge, leaves gap between A and B)
                add_box(bm_d, (0.0, -side_s * (lw * 0.5 + 0.002), DOOR_H * 0.5), (0.052, 0.014, DOOR_H - 0.02), M_RUBBER)
                # Window rubber gasket top/bottom
                add_box(bm_d, (0.0, 0.0, 1.025), (0.054, lw - 0.14, 0.05), M_RUBBER)
                add_box(bm_d, (0.0, 0.0, 1.805), (0.054, lw - 0.14, 0.05), M_RUBBER)

                leaf_name = f"DoorLeaf_{side_ch}{di}_{leaf_ch}"
                leaf_obj = finalize_mesh(bm_d, leaf_name, mats, col, loc=(x_leaf, closed_y, 0.0))
                door_objs.append(leaf_obj)

                bm_dg = bmesh.new()
                add_box(bm_dg, (0.0, 0.0, 1.415), (0.022, lw - 0.14, 0.76), M_GLASS)
                dg_obj = finalize_mesh(bm_dg, f"DoorGlass_{side_ch}{di}_{leaf_ch}", mats, col, loc=(0.0, 0.0, 0.0))
                dg_obj.parent = leaf_obj

    bpy.context.view_layer.update()
    os.makedirs(OUT_DIR, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)

    bpy.ops.object.select_all(action='DESELECT')
    for obj in col.objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = body_obj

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

    total_tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in col.objects if o.type == 'MESH')
    return {
        "objects": [o.name for o in col.objects],
        "body_dims": [round(x, 3) for x in body_obj.dimensions],
        "tris": total_tris,
        "blend": OUT_BLEND,
        "glb": OUT_GLB,
        "glb_bytes": os.path.getsize(OUT_GLB) if os.path.exists(OUT_GLB) else 0,
    }


if __name__ == "__main__":
    print(build_train())
