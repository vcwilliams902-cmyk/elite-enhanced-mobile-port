"""
SUPERSEDED by build_ship_interior_v2_blender.py. Running this file overwrites the installed v2 model with the old one.
Build the 5-Deck Octagonal Star Trek TNG ("Space Hilton") x Expanse ("MCRN Tachi") Ship Interior
with the external Port-side Vertical Turbolift & Ladder Spine tower in Blender, and export to:
  - assets/models/ship_interior_tng.blend
  - assets/models/ship_interior_tng.glb

Coordinate convention:
- Blender: X = right (+X Starboard, -X Port), Y = depth (-Y Aft, +Y Fore), Z = vertical (+Z Up).
- When exported to glTF (+Y Up), Blender (x, y, z) maps to Godot (x, z_up, -y):
  - Blender +Z -> Godot +Y (Deck elevation: Deck 1 at 0.0m, Deck 2 at 3.8m, Deck 3 at 7.6m, Deck 4 at 11.4m, Deck 5 at 15.2m)
  - Blender +Y -> Godot -Z (Forward / Bow)
  - Blender -Y -> Godot +Z (Aft / Stern)
  - Blender +X -> Godot +X (Starboard), -X -> Port (External Side Turbolift/Ladder Spine on Port -X!)
"""

import os
import math
import bpy
import bmesh
from mathutils import Vector, Matrix

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
BLEND_PATH = os.path.join(PROJECT_DIR, "assets/models/ship_interior_tng.blend")
GLB_PATH = os.path.join(PROJECT_DIR, "assets/models/ship_interior_tng.glb")

# Clean existing scene objects without resetting the Blender MCP timer
for obj in list(bpy.data.objects):
    bpy.data.objects.remove(obj, do_unlink=True)
for m in list(bpy.data.meshes):
    if m.users == 0:
        bpy.data.meshes.remove(m)
for mat in list(bpy.data.materials):
    if mat.users == 0:
        bpy.data.materials.remove(mat)

scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'
scene.unit_settings.scale_length = 1.0

# Create Materials (named semantically for Godot PS2/Dreamcast + TNG shader styling)
def make_mat(name, base_col, rough=0.65, metal=0.0, emit_col=None, emit_str=0.0, alpha=1.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (base_col[0], base_col[1], base_col[2], 1.0)
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
        if emit_col is not None and "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (emit_col[0], emit_col[1], emit_col[2], 1.0)
            bsdf.inputs["Emission Strength"].default_value = emit_str
        if alpha < 1.0 and "Alpha" in bsdf.inputs:
            bsdf.inputs["Alpha"].default_value = alpha
    return mat

MATS = {
    "TNG_Beige_Rib": make_mat("TNG_Beige_Rib", (0.76, 0.68, 0.56), rough=0.55),
    "TNG_Cream_Wall": make_mat("TNG_Cream_Wall", (0.89, 0.84, 0.75), rough=0.50),
    "TNG_Slate_Pad": make_mat("TNG_Slate_Pad", (0.19, 0.24, 0.34), rough=0.72),
    "TNG_Carpet_Teal": make_mat("TNG_Carpet_Teal", (0.20, 0.37, 0.45), rough=0.88),
    "TNG_Carpet_Tan": make_mat("TNG_Carpet_Tan", (0.72, 0.63, 0.50), rough=0.85),
    "TNG_Carpet_Crimson": make_mat("TNG_Carpet_Crimson", (0.48, 0.12, 0.18), rough=0.85),
    "TNG_Door_Amber": make_mat("TNG_Door_Amber", (0.70, 0.42, 0.18), rough=0.45),
    "TNG_Wood_Walnut": make_mat("TNG_Wood_Walnut", (0.46, 0.28, 0.16), rough=0.40),
    "TNG_Console_Black": make_mat("TNG_Console_Black", (0.05, 0.06, 0.09), rough=0.22),
    "TNG_Metal_Dark": make_mat("TNG_Metal_Dark", (0.14, 0.17, 0.23), rough=0.40, metal=0.45),
    "TNG_Chrome": make_mat("TNG_Chrome", (0.82, 0.86, 0.92), rough=0.20, metal=0.85),
    "TNG_Deck_Grate": make_mat("TNG_Deck_Grate", (0.32, 0.36, 0.44), rough=0.55, metal=0.35),
    "TNG_Bed_Cream": make_mat("TNG_Bed_Cream", (0.94, 0.89, 0.76), rough=0.75),
    "TNG_Ceiling_Light": make_mat("TNG_Ceiling_Light", (0.98, 0.96, 0.90), rough=0.2, emit_col=(1.0, 0.96, 0.88), emit_str=2.2),
    "TNG_LCARS_Amber": make_mat("TNG_LCARS_Amber", (1.0, 0.64, 0.18), rough=0.2, emit_col=(1.0, 0.64, 0.18), emit_str=2.4),
    "TNG_LCARS_Cyan": make_mat("TNG_LCARS_Cyan", (0.24, 0.86, 1.0), rough=0.2, emit_col=(0.24, 0.86, 1.0), emit_str=2.4),
    "TNG_LCARS_Pink": make_mat("TNG_LCARS_Pink", (0.95, 0.38, 0.68), rough=0.2, emit_col=(0.95, 0.38, 0.68), emit_str=2.2),
    "TNG_Warp_Core_Glow": make_mat("TNG_Warp_Core_Glow", (0.28, 0.88, 1.0), rough=0.15, emit_col=(0.28, 0.88, 1.0), emit_str=3.2),
    "TNG_Glass": make_mat("TNG_Glass", (0.20, 0.58, 0.82), rough=0.1, alpha=0.28),
}

root_obj = bpy.data.objects.new("TNG_ShipInterior", None)
scene.collection.objects.link(root_obj)


def add_mesh_obj(name, bm, mat_name, parent=root_obj):
    bm.normal_update()
    # Box-project metre-scale UVs onto every face so Star Trek paneling, pleats, wood grain & carpet tile cleanly!
    uv_layer = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                # Floor / ceiling / horizontal surface: map (X, Y) in metres
                u = co.x * 0.5
                v = co.y * 0.5
            elif ax >= ay:
                # Port / Starboard wall: map (Y along wall, Z height)
                u = co.y * 0.5
                v = co.z * 0.5
            else:
                # Fore / Aft wall: map (X along wall, Z height)
                u = co.x * 0.5
                v = co.z * 0.5
            loop[uv_layer].uv = (u, v)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = False
    obj = bpy.data.objects.new(name, mesh)
    if mat_name in MATS:
        obj.data.materials.append(MATS[mat_name])
    scene.collection.objects.link(obj)
    if parent:
        obj.parent = parent
    return obj


def make_box_bm(center, size, rot_z=0.0, rot_x=0.0, rot_y=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    mat_scale = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    mat_rot = (
        Matrix.Rotation(rot_z, 4, 'Z')
        @ Matrix.Rotation(rot_y, 4, 'Y')
        @ Matrix.Rotation(rot_x, 4, 'X')
    )
    mat_trans = Matrix.Translation(center)
    bmesh.ops.transform(bm, matrix=mat_trans @ mat_rot @ mat_scale, verts=bm.verts)
    return bm


def add_box(name, center, size, mat_name, rot_z=0.0, rot_x=0.0, rot_y=0.0, parent=root_obj):
    bm = make_box_bm(center, size, rot_z, rot_x, rot_y)
    return add_mesh_obj(name, bm, mat_name, parent)


def add_cyl(name, center, radius, height, segs, mat_name, rot_x=0.0, rot_y=0.0, parent=root_obj):
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=radius,
        radius2=radius,
        depth=height,
    )
    mat_rot = Matrix.Rotation(rot_y, 4, 'Y') @ Matrix.Rotation(rot_x, 4, 'X')
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ mat_rot, verts=bm.verts)
    return add_mesh_obj(name, bm, mat_name, parent)


def make_oct_pts(rx, ry, chamfer=0.28, cx=0.0, cy=0.0):
    dx = rx * chamfer
    dy = ry * chamfer
    return [
        (cx - rx + dx, cy - ry),
        (cx + rx - dx, cy - ry),
        (cx + rx, cy - ry + dy),
        (cx + rx, cy + ry - dy),
        (cx + rx - dx, cy + ry),
        (cx - rx + dx, cy + ry),
        (cx - rx, cy + ry - dy),
        (cx - rx, cy - ry + dy),
    ]


def add_extruded_poly(name, pts_2d, z0, z1, mat_name, parent=root_obj):
    bm = bmesh.new()
    bot_verts = [bm.verts.new((p[0], p[1], z0)) for p in pts_2d]
    top_verts = [bm.verts.new((p[0], p[1], z1)) for p in pts_2d]
    n = len(pts_2d)
    for i in range(n):
        ni = (i + 1) % n
        bm.faces.new((bot_verts[i], bot_verts[ni], top_verts[ni], top_verts[i]))
    bm.faces.new(top_verts)
    bm.faces.new(list(reversed(bot_verts)))
    return add_mesh_obj(name, bm, mat_name, parent)


# ==============================================================================
# 5-DECK TNG "SPACE HILTON" x EXPANSE "TACHI" ARCHITECTURE
# ==============================================================================
# Port-side Vertical Turbolift & Ladder Spine runs along X = -6.5 .. -4.5, Y = -1.1 .. +1.1
# across all 5 decks (Z = 0.0 to Z = 19.0), with an open walk-in alcove on the Port (-X)
# wall of every deck!

DECK_H = 3.8
DECK_SPECS = [
    # (deck_num, z0, rx, ry, title, floor_mat, carpet_mat)
    (1, 0.0,  5.6, 5.4, "Engineering",   "TNG_Deck_Grate",     "TNG_Carpet_Teal"),
    (2, 3.8,  5.4, 5.2, "CargoAirlock",  "TNG_Deck_Grate",     "TNG_Carpet_Tan"),
    (3, 7.6,  5.2, 5.0, "OpsLounge",     "TNG_Carpet_Tan",     "TNG_Carpet_Teal"),
    (4, 11.4, 4.8, 4.6, "HabMedBay",     "TNG_Carpet_Tan",     "TNG_Carpet_Crimson"),
    (5, 15.2, 4.5, 4.4, "CommandBridge", "TNG_Carpet_Crimson", "TNG_Carpet_Teal"),
]

for d_idx, z0, rx, ry, title, floor_mat, runner_mat in DECK_SPECS:
    d_grp = bpy.data.objects.new(f"Deck{d_idx}_{title}", None)
    d_grp.parent = root_obj
    scene.collection.objects.link(d_grp)

    # 1. Octagonal Main Deck Floor Slab (with TNG inlaid carpet runner)
    oct_pts = make_oct_pts(rx, ry, 0.26)
    add_extruded_poly(f"D{d_idx}_FloorSlab", oct_pts, z0 - 0.18, z0, floor_mat, d_grp)

    inner_pts = make_oct_pts(rx - 0.95, ry - 0.95, 0.26)
    add_extruded_poly(f"D{d_idx}_CarpetRunner", inner_pts, z0, z0 + 0.025, runner_mat, d_grp)

    # Port-side bridge threshold slab connecting main octagon into the Side Lift Spine (X = -rx .. -4.7)
    # Note: Keep X > -4.85 so the vertical shaft at X = -6.4 .. -4.85 stays completely unobstructed for climbing!
    thresh_w = max(0.35, rx - 4.55)
    add_box(f"D{d_idx}_LiftThreshold", (-rx + thresh_w * 0.5 - 0.1, 0.0, z0 - 0.08), (thresh_w + 0.3, 2.2, 0.18), "TNG_Carpet_Tan", parent=d_grp)
    add_box(f"D{d_idx}_LiftThresholdStrip", (-rx + 0.12, 0.0, z0 + 0.015), (0.14, 2.0, 0.03), "TNG_LCARS_Amber", parent=d_grp)

    # 2. Octagonal Perimeter Bulkhead Walls + Canted TNG Structural Ribs
    wall_h = DECK_H - 0.18
    for si in range(8):
        p0 = Vector((oct_pts[si][0], oct_pts[si][1], 0.0))
        p1 = Vector((oct_pts[(si + 1) % 8][0], oct_pts[(si + 1) % 8][1], 0.0))
        seg_vec = p1 - p0
        seg_len = seg_vec.length
        mid = (p0 + p1) * 0.5
        ang = math.atan2(seg_vec.y, seg_vec.x)
        out_n = Vector((math.sin(ang), -math.cos(ang), 0.0)).normalized()

        # Corner TNG Canted Beige Rib Pillar at vertex si
        v_dir = p0.normalized()
        v_ang = math.atan2(v_dir.y, v_dir.x)
        add_box(
            f"D{d_idx}_CornerRib_{si}",
            (p0.x * 0.97, p0.y * 0.97, z0 + wall_h * 0.5),
            (0.36, 0.36, wall_h),
            "TNG_Beige_Rib",
            rot_z=v_ang,
            parent=d_grp
        )
        # Upper angled TNG cove haunch on rib
        add_box(
            f"D{d_idx}_RibHaunch_{si}",
            (p0.x * 0.89, p0.y * 0.89, z0 + wall_h - 0.38),
            (0.75, 0.34, 0.65),
            "TNG_Beige_Rib",
            rot_z=v_ang,
            rot_y=0.35,
            parent=d_grp
        )

        # Segment 6 is Port (-X): leave 2.2m open archway in center for the Side Lift & Ladder Spine
        if si == 6:
            wing_len = max(0.35, (seg_len - 2.2) * 0.5)
            dir_u = seg_vec.normalized()
            for side_s, tag in [(-1.0, "A"), (1.0, "B")]:
                w_center = mid + dir_u * (side_s * (1.1 + wing_len * 0.5))
                add_box(
                    f"D{d_idx}_PortWall_{tag}",
                    (w_center.x, w_center.y, z0 + wall_h * 0.5),
                    (wing_len, 0.22, wall_h),
                    "TNG_Cream_Wall",
                    rot_z=ang,
                    parent=d_grp
                )
            # Arch header over Lift Spine entry + vertical LCARS door panel
            add_box(
                f"D{d_idx}_LiftArchHeader",
                (mid.x, mid.y, z0 + wall_h - 0.38),
                (2.3, 0.32, 0.76),
                "TNG_Beige_Rib",
                rot_z=ang,
                parent=d_grp
            )
            add_box(
                f"D{d_idx}_LiftLCARSPanel",
                (mid.x + 0.14, mid.y - 1.32, z0 + 1.45),
                (0.06, 0.26, 1.35),
                "TNG_Console_Black",
                rot_z=ang,
                parent=d_grp
            )
            add_box(
                f"D{d_idx}_LiftLCARSGlow",
                (mid.x + 0.16, mid.y - 1.32, z0 + 1.45),
                (0.04, 0.18, 1.10),
                "TNG_LCARS_Amber",
                rot_z=ang,
                parent=d_grp
            )
            continue

        # Segment 2 is Starboard (+X) on Deck 2: leave 2.4m Airlock Boarding Doorway + Amber TNG Arch
        if d_idx == 2 and si == 2:
            wing_len = max(0.35, (seg_len - 2.4) * 0.5)
            dir_u = seg_vec.normalized()
            for side_s, tag in [(-1.0, "A"), (1.0, "B")]:
                w_center = mid + dir_u * (side_s * (1.2 + wing_len * 0.5))
                add_box(
                    f"D2_StbdAirlockWall_{tag}",
                    (w_center.x, w_center.y, z0 + wall_h * 0.5),
                    (wing_len, 0.22, wall_h),
                    "TNG_Cream_Wall",
                    rot_z=ang,
                    parent=d_grp
                )
            # TNG Amber Blast Door & Vestibule Frame at Starboard (+X)
            add_box("D2_AirlockHeader", (mid.x, mid.y, z0 + wall_h - 0.42), (2.5, 0.38, 0.84), "TNG_Beige_Rib", rot_z=ang, parent=d_grp)
            add_box("D2_AirlockDoorL", (mid.x + 0.08, mid.y - 0.58, z0 + 1.38), (1.12, 0.14, 2.75), "TNG_Door_Amber", rot_z=ang, parent=d_grp)
            add_box("D2_AirlockDoorR", (mid.x + 0.08, mid.y + 0.58, z0 + 1.38), (1.12, 0.14, 2.75), "TNG_Door_Amber", rot_z=ang, parent=d_grp)
            add_box("D2_AirlockSeamGlow", (mid.x + 0.02, mid.y, z0 + 1.38), (0.06, 0.18, 2.65), "TNG_LCARS_Cyan", rot_z=ang, parent=d_grp)
            continue

        # Deck 3, 4, 5 Panoramic Starboard / Fore Observation Windows
        is_window_seg = (
            (d_idx == 3 and si in (2, 4))
            or (d_idx == 4 and si == 2)
            or (d_idx == 5 and si in (3, 4, 5))
        )
        if is_window_seg:
            add_box(f"D{d_idx}_WinSill_{si}", (mid.x, mid.y, z0 + 0.52), (seg_len, 0.26, 1.04), "TNG_Beige_Rib", rot_z=ang, parent=d_grp)
            add_box(f"D{d_idx}_WinHeader_{si}", (mid.x, mid.y, z0 + wall_h - 0.38), (seg_len, 0.26, 0.76), "TNG_Beige_Rib", rot_z=ang, parent=d_grp)
            add_box(f"D{d_idx}_WinGlass_{si}", (mid.x, mid.y, z0 + 1.95), (seg_len - 0.2, 0.06, 1.85), "TNG_Glass", rot_z=ang, parent=d_grp)
            for m_off in (-seg_len * 0.22, seg_len * 0.22):
                m_p = mid + seg_vec.normalized() * m_off
                add_box(f"D{d_idx}_WinMullion_{si}_{m_off:.1f}", (m_p.x, m_p.y, z0 + 1.95), (0.14, 0.22, 1.90), "TNG_Metal_Dark", rot_z=ang, parent=d_grp)
        else:
            # Standard TNG Padded Bulkhead Wall: Cream outer frame + Cyan-Blue Pleated Cushion + Upper Recessed Storage Lockers + Lower kickplate
            add_box(f"D{d_idx}_Wall_{si}", (mid.x, mid.y, z0 + wall_h * 0.5), (seg_len, 0.22, wall_h), "TNG_Cream_Wall", rot_z=ang, parent=d_grp)
            in_p = mid - out_n * 0.13
            add_box(f"D{d_idx}_WallPad_{si}", (in_p.x, in_p.y, z0 + 1.32), (seg_len - 0.44, 0.08, 1.38), "TNG_Slate_Pad", rot_z=ang, parent=d_grp)
            add_box(f"D{d_idx}_WallKick_{si}", (in_p.x, in_p.y, z0 + 0.30), (seg_len - 0.44, 0.10, 0.52), "TNG_Beige_Rib", rot_z=ang, parent=d_grp)
            # Canted upper Star Trek storage locker cabinets + under-cabinet cove lighting (Reference 4!)
            cove_p = mid - out_n * 0.22
            add_box(f"D{d_idx}_UpperLocker_{si}", (cove_p.x, cove_p.y, z0 + 2.96), (seg_len - 0.48, 0.28, 0.72), "TNG_Cream_Wall", rot_z=ang, rot_x=0.18 if abs(out_n.y) > 0.5 else 0.0, parent=d_grp)
            add_box(f"D{d_idx}_UnderCabinetLight_{si}", (cove_p.x, cove_p.y, z0 + 2.56), (seg_len - 0.64, 0.12, 0.05), "TNG_Ceiling_Light", rot_z=ang, parent=d_grp)

            if si in (0, 1, 3, 5, 7):
                lcars_mat = "TNG_LCARS_Cyan" if (si + d_idx) % 2 == 0 else "TNG_LCARS_Amber"
                add_box(f"D{d_idx}_WallConsoleFrame_{si}", (in_p.x - out_n.x * 0.03, in_p.y - out_n.y * 0.03, z0 + 1.48), (seg_len * 0.46, 0.10, 0.64), "TNG_Console_Black", rot_z=ang, parent=d_grp)
                add_box(f"D{d_idx}_WallConsoleGlow_{si}", (in_p.x - out_n.x * 0.07, in_p.y - out_n.y * 0.07, z0 + 1.48), (seg_len * 0.40, 0.04, 0.48), lcars_mat, rot_z=ang, parent=d_grp)

    # 3. Overhead TNG Backlit Ceiling Light Grid Panels (like References 2 & 3)
    ceil_z = z0 + DECK_H - 0.22
    for cy_off in (-2.0, 0.0, 2.0):
        add_box(f"D{d_idx}_CeilBeam_{cy_off:.0f}", (0.2, cy_off, ceil_z - 0.04), (rx * 1.45, 0.30, 0.14), "TNG_Beige_Rib", parent=d_grp)
    for cy_panel in (-1.0, 1.0):
        add_box(f"D{d_idx}_CeilLight_{cy_panel:.0f}", (0.2, cy_panel, ceil_z), (rx * 1.25, 1.35, 0.06), "TNG_Ceiling_Light", parent=d_grp)


# ==============================================================================
# PORT-SIDE VERTICAL TURBOLIFT & LADDER SPINE (X = -6.5 .. -4.5, Z = 0 .. 19.2)
# ==============================================================================
spine_grp = bpy.data.objects.new("PortSide_LiftSpine", None)
spine_grp.parent = root_obj
scene.collection.objects.link(spine_grp)

SPINE_X = -5.55
SPINE_H = DECK_H * 5.0 + 0.4
add_box("Spine_WallPort", (SPINE_X - 0.95, 0.0, SPINE_H * 0.5 - 0.2), (0.22, 2.5, SPINE_H), "TNG_Metal_Dark", parent=spine_grp)
add_box("Spine_WallFore", (SPINE_X, 1.20, SPINE_H * 0.5 - 0.2), (1.95, 0.22, SPINE_H), "TNG_Cream_Wall", parent=spine_grp)
add_box("Spine_WallAft", (SPINE_X, -1.20, SPINE_H * 0.5 - 0.2), (1.95, 0.22, SPINE_H), "TNG_Cream_Wall", parent=spine_grp)
add_box("Spine_FloorBot", (SPINE_X, 0.0, -0.15), (2.1, 2.5, 0.22), "TNG_Deck_Grate", parent=spine_grp)
add_box("Spine_RoofTop", (SPINE_X, 0.0, SPINE_H - 0.1), (2.1, 2.5, 0.22), "TNG_Metal_Dark", parent=spine_grp)

for sy in (-0.88, 0.88):
    add_box(f"Spine_GlowTrack_{sy:.1f}", (SPINE_X - 0.78, sy, SPINE_H * 0.5 - 0.2), (0.10, 0.14, SPINE_H - 0.4), "TNG_LCARS_Cyan", parent=spine_grp)
    add_box(f"Spine_ChromeRail_{sy:.1f}", (SPINE_X - 0.48, sy * 0.48, SPINE_H * 0.5 - 0.2), (0.07, 0.07, SPINE_H - 0.4), "TNG_Chrome", parent=spine_grp)

rung_z = 0.40
r_idx = 0
while rung_z < SPINE_H - 0.5:
    add_box(f"Spine_Rung_{r_idx}", (SPINE_X - 0.48, 0.0, rung_z), (0.06, 0.78, 0.05), "TNG_Chrome", parent=spine_grp)
    rung_z += 0.42
    r_idx += 1


# ==============================================================================
# DECK 1 (Z = 0.0m): MAIN ENGINEERING & TNG WARP CORE CHAMBER (Reference 2!)
# ==============================================================================
d1_grp = bpy.data.objects.get("Deck1_Engineering")
add_cyl("D1_WarpCorePedestalBot", (0.0, -2.5, 0.35), 1.35, 0.70, 16, "TNG_Metal_Dark", parent=d1_grp)
add_cyl("D1_WarpCorePedestalTop", (0.0, -2.5, 3.30), 1.35, 0.65, 16, "TNG_Metal_Dark", parent=d1_grp)
add_cyl("D1_WarpCorePlasmaColumn", (0.0, -2.5, 1.85), 0.72, 2.80, 16, "TNG_Warp_Core_Glow", parent=d1_grp)
add_cyl("D1_WarpReactionChamber", (0.0, -2.5, 1.85), 1.18, 0.78, 16, "TNG_Metal_Dark", parent=d1_grp)
add_cyl("D1_WarpChamberWindow", (0.0, -2.5, 1.85), 1.21, 0.24, 16, "TNG_LCARS_Cyan", parent=d1_grp)
for rz_off in (0.85, 1.22, 2.48, 2.85):
    add_cyl(f"D1_WarpRing_{rz_off:.2f}", (0.0, -2.5, rz_off), 0.86, 0.10, 16, "TNG_Chrome", parent=d1_grp)
for sx in (-1.0, 1.0):
    add_box(f"D1_PowerConduit_{sx:.0f}", (sx * 2.55, -2.5, 1.85), (2.7, 0.62, 0.68), "TNG_Metal_Dark", parent=d1_grp)
    add_box(f"D1_PowerConduitGlow_{sx:.0f}", (sx * 2.55, -2.5, 1.85), (2.6, 0.66, 0.24), "TNG_LCARS_Pink", parent=d1_grp)

add_box("D1_PoolTablePedestal", (0.0, 1.35, 0.45), (1.35, 2.10, 0.90), "TNG_Beige_Rib", parent=d1_grp)
add_box("D1_PoolTableTop", (0.0, 1.35, 0.94), (1.85, 2.65, 0.14), "TNG_Beige_Rib", parent=d1_grp)
add_box("D1_PoolTableScreen", (0.0, 1.35, 1.02), (1.48, 2.28, 0.04), "TNG_Console_Black", parent=d1_grp)
add_box("D1_PoolTableLCARS", (0.0, 1.35, 1.045), (1.28, 2.02, 0.02), "TNG_LCARS_Cyan", parent=d1_grp)
add_box("D1_PoolTableCenterHump", (0.0, 1.35, 1.14), (0.48, 0.72, 0.22), "TNG_Beige_Rib", parent=d1_grp)


# ==============================================================================
# DECK 2 (Z = 3.8m): CARGO HOLD, OUTFITTING & STARBOARD BOARDING AIRLOCK
# ==============================================================================
d2_grp = bpy.data.objects.get("Deck2_CargoAirlock")
z2 = 3.8
add_box("D2_TradeConsoleBase", (-1.8, 2.5, z2 + 0.52), (2.2, 0.85, 1.04), "TNG_Beige_Rib", parent=d2_grp)
add_box("D2_TradeConsoleTop", (-1.8, 2.5, z2 + 1.08), (2.3, 0.92, 0.12), "TNG_Console_Black", rot_x=-0.22, parent=d2_grp)
add_box("D2_TradeConsoleGlow", (-1.8, 2.52, z2 + 1.14), (2.0, 0.68, 0.04), "TNG_LCARS_Amber", rot_x=-0.22, parent=d2_grp)

for pad_i, (cx, cy) in enumerate([(-2.2, -2.2), (0.0, -2.4), (2.2, -2.2)]):
    add_box(f"D2_CargoPad_{pad_i}", (cx, cy, z2 + 0.04), (1.75, 1.75, 0.08), "TNG_Metal_Dark", parent=d2_grp)
    add_box(f"D2_CargoPadRim_{pad_i}", (cx, cy, z2 + 0.085), (1.55, 1.55, 0.03), "TNG_LCARS_Amber", parent=d2_grp)


# ==============================================================================
# DECK 3 (Z = 7.6m): TEN-FORWARD LOUNGE, BRIEFING TABLE & REPLICATOR GALLEY (Ref 4!)
# ==============================================================================
d3_grp = bpy.data.objects.get("Deck3_OpsLounge")
z3 = 7.6
add_box("D3_BarCounter", (-0.8, -2.4, z3 + 0.55), (3.6, 0.85, 1.10), "TNG_Beige_Rib", parent=d3_grp)
add_box("D3_BarTop", (-0.8, -2.4, z3 + 1.12), (3.75, 0.98, 0.08), "TNG_Wood_Walnut", parent=d3_grp)
add_box("D3_BarGlowStrip", (-0.8, -1.94, z3 + 0.96), (3.55, 0.05, 0.08), "TNG_LCARS_Cyan", parent=d3_grp)
add_box("D3_ReplicatorFrame", (-0.8, -4.45, z3 + 1.65), (2.8, 0.35, 1.45), "TNG_Console_Black", parent=d3_grp)
add_box("D3_ReplicatorGlow", (-0.8, -4.25, z3 + 1.65), (2.4, 0.06, 1.10), "TNG_LCARS_Cyan", parent=d3_grp)

add_box("D3_LoungeSofaSeat", (2.8, 0.4, z3 + 0.28), (1.15, 3.2, 0.52), "TNG_Slate_Pad", parent=d3_grp)
add_box("D3_LoungeSofaBack", (3.28, 0.4, z3 + 0.72), (0.28, 3.2, 0.88), "TNG_Slate_Pad", parent=d3_grp)
add_box("D3_OpsTableBase", (1.35, 0.4, z3 + 0.40), (0.95, 1.85, 0.80), "TNG_Metal_Dark", parent=d3_grp)
add_box("D3_OpsTableTop", (1.35, 0.4, z3 + 0.84), (1.35, 2.25, 0.08), "TNG_Console_Black", parent=d3_grp)
add_box("D3_OpsTableWoodTrim", (1.35, 0.4, z3 + 0.82), (1.42, 2.32, 0.05), "TNG_Wood_Walnut", parent=d3_grp)
add_box("D3_OpsTableLCARS", (1.35, 0.4, z3 + 0.89), (1.10, 1.95, 0.03), "TNG_LCARS_Cyan", parent=d3_grp)
# 4 High-Back Starfleet Swivel Chairs around the Briefing Table (Reference 4!)
for ch_i, (ch_x, ch_y, ch_rz) in enumerate([
    (0.35, -0.25, 0.0),
    (0.35,  1.05, 0.0),
    (1.35, -0.95, math.pi * 0.5),
    (1.35,  1.75, -math.pi * 0.5),
]):
    add_cyl(f"D3_SwivelBase_{ch_i}", (ch_x, ch_y, z3 + 0.20), 0.24, 0.40, 8, "TNG_Metal_Dark", parent=d3_grp)
    add_box(f"D3_SwivelSeat_{ch_i}", (ch_x, ch_y, z3 + 0.44), (0.52, 0.52, 0.10), "TNG_Slate_Pad", rot_z=ch_rz, parent=d3_grp)
    add_box(f"D3_SwivelBack_{ch_i}", (ch_x - math.cos(ch_rz)*0.22, ch_y - math.sin(ch_rz)*0.22, z3 + 0.92), (0.10, 0.48, 0.88), "TNG_Slate_Pad", rot_z=ch_rz, parent=d3_grp)
    add_box(f"D3_SwivelHead_{ch_i}", (ch_x - math.cos(ch_rz)*0.20, ch_y - math.sin(ch_rz)*0.20, z3 + 1.38), (0.14, 0.44, 0.14), "TNG_Carpet_Teal", rot_z=ch_rz, parent=d3_grp)


# ==============================================================================
# DECK 4 (Z = 11.4m): CREW SLEEPER BUNK ALCOVES, CAPTAIN'S QUARTERS & SICKBAY (Ref 4!)
# ==============================================================================
d4_grp = bpy.data.objects.get("Deck4_HabMedBay")
z4 = 11.4
add_box("D4_DividerWall", (0.0, -0.8, z4 + 1.15), (0.22, 3.4, 2.30), "TNG_Cream_Wall", parent=d4_grp)
add_box("D4_DividerGlass", (0.0, -0.8, z4 + 2.65), (0.08, 3.2, 0.75), "TNG_Glass", parent=d4_grp)

add_box("D4_BiobedBase", (-1.85, -1.8, z4 + 0.36), (1.15, 2.25, 0.72), "TNG_Beige_Rib", parent=d4_grp)
add_box("D4_BiobedMattress", (-1.85, -1.8, z4 + 0.76), (1.05, 2.15, 0.14), "TNG_Bed_Cream", parent=d4_grp)
add_box("D4_BiobedScannerArch", (-1.85, -2.75, z4 + 1.35), (1.25, 0.32, 1.30), "TNG_Console_Black", parent=d4_grp)
add_box("D4_BiobedScannerScreen", (-1.85, -2.58, z4 + 1.55), (1.05, 0.05, 0.55), "TNG_LCARS_Cyan", parent=d4_grp)
add_box("D4_MedCabinet", (-1.85, 2.8, z4 + 1.25), (2.2, 0.55, 2.40), "TNG_Cream_Wall", parent=d4_grp)
add_box("D4_MedCabinetLCARS", (-1.85, 2.50, z4 + 1.45), (1.85, 0.05, 0.72), "TNG_LCARS_Cyan", parent=d4_grp)

# Stacked Starfleet Recessed Crew Bunk Alcoves with Reading Lights & Pleated Privacy Curtains (Reference 4!)
add_box("D4_BunkAlcoveHousing", (2.55, -1.6, z4 + 1.45), (1.55, 2.45, 2.85), "TNG_Cream_Wall", parent=d4_grp)
for b_tier, bz_base in enumerate([0.28, 1.58]):
    add_box(f"D4_BunkMattress_{b_tier}", (2.48, -1.6, z4 + bz_base + 0.12), (1.28, 2.15, 0.14), "TNG_Carpet_Teal", parent=d4_grp)
    add_box(f"D4_BunkPillow_{b_tier}", (2.48, -2.42, z4 + bz_base + 0.24), (1.05, 0.38, 0.10), "TNG_Bed_Cream", parent=d4_grp)
    add_box(f"D4_BunkReadingLight_{b_tier}", (3.08, -1.6, z4 + bz_base + 0.78), (0.06, 0.95, 0.14), "TNG_Ceiling_Light", parent=d4_grp)
    for sy_curt in (-2.42, -0.78):
        add_box(f"D4_BunkCurtain_{b_tier}_{sy_curt:.1f}", (1.82, sy_curt, z4 + bz_base + 0.52), (0.08, 0.48, 0.86), "TNG_Slate_Pad", parent=d4_grp)

add_box("D4_CaptDesk", (1.95, 1.85, z4 + 0.42), (1.65, 0.85, 0.84), "TNG_Wood_Walnut", parent=d4_grp)
add_box("D4_CaptTerminal", (1.95, 1.85, z4 + 0.96), (0.72, 0.22, 0.45), "TNG_LCARS_Cyan", rot_x=-0.25, parent=d4_grp)


# ==============================================================================
# DECK 5 (Z = 15.2m): STAR TREK TNG COMMAND BRIDGE (Reference 3!)
# ==============================================================================
d5_grp = bpy.data.objects.get("Deck5_CommandBridge")
z5 = 15.2
for bank_i, (bx, by, rot_deg, glow_mat) in enumerate([
    (-1.85, -3.25, -18.0, "TNG_LCARS_Amber"),
    ( 0.00, -3.55,   0.0, "TNG_LCARS_Cyan"),
    ( 1.85, -3.25,  18.0, "TNG_LCARS_Pink"),
    ( 3.25, -1.20,  75.0, "TNG_LCARS_Amber"),
]):
    rz = math.radians(rot_deg)
    add_box(f"D5_AftBankBase_{bank_i}", (bx, by, z5 + 0.50), (1.72, 0.68, 1.00), "TNG_Beige_Rib", rot_z=rz, parent=d5_grp)
    add_box(f"D5_AftBankDesk_{bank_i}", (bx, by + 0.12, z5 + 1.04), (1.68, 0.62, 0.10), "TNG_Console_Black", rot_z=rz, rot_x=0.28, parent=d5_grp)
    add_box(f"D5_AftBankScreen_{bank_i}", (bx, by - 0.14, z5 + 1.82), (1.68, 0.18, 1.38), "TNG_Console_Black", rot_z=rz, parent=d5_grp)
    add_box(f"D5_AftBankLCARS_{bank_i}", (bx, by - 0.03, z5 + 1.82), (1.50, 0.04, 1.12), glow_mat, rot_z=rz, parent=d5_grp)
    add_box(f"D5_AftBankSoffit_{bank_i}", (bx, by + 0.05, z5 + 2.74), (1.72, 0.58, 0.52), "TNG_Cream_Wall", rot_z=rz, rot_x=-0.38, parent=d5_grp)
    add_box(f"D5_AftBankCoveLight_{bank_i}", (bx, by + 0.22, z5 + 2.98), (1.64, 0.18, 0.06), "TNG_Ceiling_Light", rot_z=rz, parent=d5_grp)

add_box("D5_CommandDaisy", (0.0, -0.55, z5 + 0.08), (2.4, 2.2, 0.16), "TNG_Carpet_Tan", parent=d5_grp)
add_box("D5_CaptChairPed", (0.0, -0.55, z5 + 0.34), (0.55, 0.55, 0.38), "TNG_Metal_Dark", parent=d5_grp)
add_box("D5_CaptChairSeat", (0.0, -0.55, z5 + 0.56), (0.82, 0.78, 0.16), "TNG_Carpet_Crimson", parent=d5_grp)
add_box("D5_CaptChairBack", (0.0, -0.86, z5 + 0.98), (0.78, 0.18, 0.78), "TNG_Carpet_Crimson", parent=d5_grp)
for sx in (-0.46, 0.46):
    add_box(f"D5_CaptChairArm_{sx:.2f}", (sx, -0.55, z5 + 0.72), (0.14, 0.72, 0.12), "TNG_Beige_Rib", parent=d5_grp)
    add_box(f"D5_CaptChairMiniLCARS_{sx:.2f}", (sx, -0.22, z5 + 0.79), (0.10, 0.16, 0.03), "TNG_LCARS_Amber", parent=d5_grp)

add_box("D5_TacticalRailBack", (0.0, -1.55, z5 + 0.62), (2.55, 0.28, 0.95), "TNG_Wood_Walnut", parent=d5_grp)
add_box("D5_TacticalRailL", (-1.18, -0.75, z5 + 0.62), (0.24, 1.65, 0.88), "TNG_Wood_Walnut", parent=d5_grp)
add_box("D5_TacticalRailR", (1.18, -0.75, z5 + 0.62), (0.24, 1.65, 0.88), "TNG_Wood_Walnut", parent=d5_grp)
add_box("D5_TacticalConsoleGlow", (0.0, -1.50, z5 + 1.12), (2.15, 0.22, 0.05), "TNG_LCARS_Amber", rot_x=0.25, parent=d5_grp)

for sx, cname, cmat in [(-0.88, "ConnHelm", "TNG_LCARS_Cyan"), (0.88, "OpsNav", "TNG_LCARS_Amber")]:
    add_box(f"D5_{cname}_Base", (sx, 1.48, z5 + 0.46), (1.28, 0.75, 0.76), "TNG_Beige_Rib", parent=d5_grp)
    add_box(f"D5_{cname}_Top", (sx, 1.48, z5 + 0.88), (1.36, 0.82, 0.12), "TNG_Console_Black", rot_x=-0.26, parent=d5_grp)
    add_box(f"D5_{cname}_LCARS", (sx, 1.46, z5 + 0.95), (1.18, 0.64, 0.04), cmat, rot_x=-0.26, parent=d5_grp)
    add_box(f"D5_{cname}_ChairSeat", (sx, 0.65, z5 + 0.48), (0.64, 0.62, 0.14), "TNG_Carpet_Crimson", parent=d5_grp)
    add_box(f"D5_{cname}_ChairBack", (sx, 0.38, z5 + 0.82), (0.60, 0.14, 0.62), "TNG_Carpet_Crimson", parent=d5_grp)

# Save .blend and Export .glb
os.makedirs(os.path.dirname(BLEND_PATH), exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
bpy.ops.export_scene.gltf(
    filepath=GLB_PATH,
    export_format='GLB',
    export_apply=True,
    export_yup=True,
)
print(f"SUCCESS: Saved {BLEND_PATH} and exported {GLB_PATH} ({os.path.getsize(GLB_PATH)} bytes)")
