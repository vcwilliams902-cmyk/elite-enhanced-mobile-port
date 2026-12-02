"""Coalition_Bridge_Core: standard bridge module for 2kSpace (PS2 / Dreamcast finish).

Headless:
  blender -b --factory-startup --python tools/build_coalition_bridge_blender.py -- [--no-render] [--qa]

Builds the Bridge_Module collection (forward +Y, up +Z, 6.0 m wide, 6.5 m long, 2.8 m ceiling),
exports assets/models/interiors/coalition_bridge_3d.glb, saves coalition_bridge.blend, and renders the
2D flight-deck overlay set from Cam_Captain_Flight into assets/textures/bridge_2d/:
  bridge_2d_albedo.png    lit colour, viewscreen alpha 0
  bridge_2d_emissive.png  amber/teal emitters only, on black (additive glow layer)
  bridge_2d_normal.png    camera-space normals as RGB (x right, y up, z toward viewer), alpha 0 in the viewscreen
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

SK = os.path.expanduser("~/.claude/skills/ps2-dreamcast-modeling/scripts")
if SK not in sys.path:
    sys.path.insert(0, SK)
import ps2_build as B  # noqa: E402
import ps2_finish as F  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
MODEL_DIR = os.path.join(ROOT, "assets", "models", "interiors")
TEX_DIR = os.path.join(ROOT, "assets", "textures", "bridge_2d")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

# --------------------------------------------------------------------------- scene
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
for c in list(bpy.data.collections):
    bpy.data.collections.remove(c)
scene = bpy.context.scene
COLL = bpy.data.collections.new("Bridge_Module")
scene.collection.children.link(COLL)


# --------------------------------------------------------------------------- materials
def srgb(hexstr):
    h = hexstr.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return tuple(out)


def principled(name, hexcol, rough, metal=0.0, emit=None, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    col = srgb(hexcol)
    bsdf.inputs["Base Color"].default_value = (*col, 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (*col, 1)
        bsdf.inputs["Emission Strength"].default_value = emit
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        for attr, val in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
            try:
                setattr(m, attr, val)
            except (AttributeError, TypeError):
                pass
        m.use_backface_culling = False
    m.diffuse_color = (*col, alpha)
    m["emissive"] = emit is not None
    return m


M_HULL = principled("Mat_Hull_Charcoal", "#16181D", 0.65)
M_SLATE = principled("Mat_Console_Slate", "#22262E", 0.45, metal=0.2)
M_BEIGE = principled("Mat_Bulkhead_Beige", "#8C7A6B", 0.55)
M_AMBER = principled("Mat_Trim_Amber", "#F5A623", 0.4, emit=2.5)
M_TEAL = principled("Mat_Radar_Teal", "#2EC4B6", 0.2, emit=1.5, alpha=0.35)


# --------------------------------------------------------------------------- helpers
def cham_rect(w, h, c, cx=0.0, cy=0.0):
    """8-point rectangle with 45-degree chamfered corners."""
    hw, hh = w / 2, h / 2
    return [(cx + hw - c, cy - hh), (cx + hw, cy - hh + c), (cx + hw, cy + hh - c), (cx + hw - c, cy + hh),
            (cx - hw + c, cy + hh), (cx - hw, cy + hh - c), (cx - hw, cy - hh + c), (cx - hw + c, cy - hh)]


def frame_slab(name, outer, inner, height, z, mats):
    """Slab with one hole: outer and inner outlines need the same point count and order."""
    outer, inner = B.polygon_from(outer), B.polygon_from(inner)
    bm = bmesh.new()
    ob = [bm.verts.new((x, y, z)) for x, y in outer]
    ot = [bm.verts.new((x, y, z + height)) for x, y in outer]
    ib = [bm.verts.new((x, y, z)) for x, y in inner]
    it = [bm.verts.new((x, y, z + height)) for x, y in inner]
    n = len(outer)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((ob[i], ob[j], ot[j], ot[i]))
        bm.faces.new((ib[j], ib[i], it[i], it[j]))
        bm.faces.new((ot[i], ot[j], it[j], it[i]))
        bm.faces.new((ob[j], ob[i], ib[i], ib[j]))
    return B.new_object(name, bm, COLL, mats)


ROT_WALL = Matrix.Rotation(math.radians(90), 4, "X")  # (x, y, z) -> (x, -z, y): outline y becomes Z, extrusion becomes -Y


def to_wall(obj):
    obj.data.transform(ROT_WALL)
    return obj


def yz_station(profile, x, sx=1.0, sy=1.0, dy=0.0, dz=0.0):
    """Section in the YZ plane at X=x; profile points are (y, z)."""
    return [Vector((x, u * sx + dy, v * sy + dz)) for u, v in profile]


def xz_station(profile, y, cx=0.0, cz=0.0, sx=1.0, sz=1.0):
    return [Vector((cx + u * sx, y, cz + v * sz)) for u, v in profile]


def xy_station(profile, z, cx=0.0, cy=0.0, sx=1.0, sy=1.0):
    return [Vector((cx + u * sx, cy + v * sy, z)) for u, v in profile]


def add_slab_to_bm(bm, outline, z0, z1, xform, mat_index):
    pts = B.polygon_from(outline)
    bot = [bm.verts.new(xform @ Vector((x, y, z0))) for x, y in pts]
    top = [bm.verts.new(xform @ Vector((x, y, z1))) for x, y in pts]
    n = len(pts)
    faces = [bm.faces.new((bot[i], bot[(i + 1) % n], top[(i + 1) % n], top[i])) for i in range(n)]
    faces += [bm.faces.new(top), bm.faces.new(bot[::-1])]
    for f in faces:
        f.material_index = mat_index
    return faces


def finish(obj, kind="hard", width=None):
    F.finish(obj, kind, chamfer_width=width, apply=True)
    return obj


# --------------------------------------------------------------------------- 1. shell
# floor deck (charcoal), oversized so the walls sink into it with no shared planes
floor = B.slab("Deck_Floor", cham_rect(6.5, 7.0, 0.05), height=0.12, z=-0.12, collection=COLL, materials=[M_HULL, M_AMBER])
# amber guide strips from the door to the dais, set 6 mm proud and 6 mm into the deck
bm = bmesh.new(); bm.from_mesh(floor.data)
for sx in (-0.55, 0.55):
    add_slab_to_bm(bm, cham_rect(0.05, 1.72, 0.01, sx, -2.40), -0.006, 0.006, Matrix(), 1)
bm.to_mesh(floor.data); bm.free()
finish(floor, "arch", 0.01)

ceiling = B.slab("Deck_Ceiling", cham_rect(6.5, 7.0, 0.05), height=0.15, z=2.8, collection=COLL, materials=[M_BEIGE])
B.inset_faces(ceiling, lambda f: f.normal.z < -0.9, thickness=0.75, depth=-0.05)  # recessed ceiling coffer
finish(ceiling, "arch", 0.01)

side_walls = []
for sgn in (1, -1):
    w = B.slab(f"Wall_Side_{'R' if sgn > 0 else 'L'}", cham_rect(0.15, 6.9, 0.01, sgn * 3.075, 0.0), height=2.9, z=-0.05,
               collection=COLL, materials=[M_BEIGE])
    side_walls.append(w)
B.join_into(side_walls[0], side_walls[1:])
walls = side_walls[0]
walls.name = "Wall_Sides"
finish(walls, "arch", 0.01)

# rear bulkhead with a 1.4 m doorway (opening cut 2 cm wider so the frame covers the edges)
rear = B.slab("Wall_Rear", [(-3.08, -0.05), (-0.72, -0.05), (-0.72, 2.12), (0.72, 2.12), (0.72, -0.05), (3.08, -0.05),
                            (3.08, 2.85), (-3.08, 2.85)], height=0.15, z=3.25, collection=COLL, materials=[M_BEIGE])
to_wall(rear)
finish(rear, "arch", 0.01)
door = B.slab("Door_Frame", [(-0.86, -0.02), (-0.70, -0.02), (-0.70, 2.10), (0.70, 2.10), (0.70, -0.02), (0.86, -0.02),
                             (0.86, 2.18), (0.78, 2.26), (-0.78, 2.26), (-0.86, 2.18)], height=0.30, z=3.17,
              collection=COLL, materials=[M_SLATE])
to_wall(door)
finish(door, "hard", 0.012)

# forward bulkhead: 4.4 x 1.9 m opening, bottom edge Z 0.75, inner face at Y +3.1
front = frame_slab("Wall_Front", cham_rect(6.16, 2.9, 0.01, 0.0, 1.40), cham_rect(4.4, 1.9, 0.10, 0.0, 1.70),
                   height=0.15, z=-3.25, mats=[M_BEIGE])
to_wall(front)
finish(front, "arch", 0.01)

# airliner wall ribs: dado rail, mid rib and upper cove on both side walls, sunk into the end bulkheads
rib_prof = B.rounded_rect(0.12, 0.08, 0.025, seg=1)
ribs = []
for sgn in (1, -1):
    for z, sc in ((0.85, 1.0), (1.55, 0.7), (2.15, 1.0)):
        prof = [(sgn * 3.0 + u * sc, v * sc + z) for u, v in rib_prof]
        st = [[Vector((x, y, zz)) for x, zz in prof] for y in (-3.30, 3.15)]
        ribs.append(B.loft(f"Rib_{sgn}_{z}", st, cap_start="ngon", cap_end="ngon", collection=COLL, materials=[M_HULL]))
    # kick panel along the floor
    kick = [(sgn * 3.0 + u, v) for u, v in B.rounded_rect(0.10, 0.24, 0.02, seg=1)]
    ribs.append(B.loft(f"Kick_{sgn}", [[Vector((x, y, zz + 0.10)) for x, zz in kick] for y in (-3.30, 3.15)],
                       cap_start="ngon", cap_end="ngon", collection=COLL, materials=[M_HULL]))
    # angled cove where wall meets ceiling (airliner overhead-bin line)
    cove = [(sgn * 3.02, 2.82), (sgn * 2.70, 2.82), (sgn * 3.02, 2.42)]
    ribs.append(B.loft(f"Cove_{sgn}", [[Vector((x, y, zz)) for x, zz in cove] for y in (-3.30, 3.15)],
                       cap_start="ngon", cap_end="ngon", collection=COLL, materials=[M_BEIGE, M_AMBER]))
ribs_obj = ribs[0]
B.join_into(ribs_obj, ribs[1:])
ribs_obj.name = "Wall_Ribs"
# amber cove light: the downward-facing cove faces glow
B.inset_faces(ribs_obj, lambda f: f.normal.z < -0.5 and abs(f.normal.x) > 0.5 and f.calc_center_median().z > 2.4,
              thickness=0.04, depth=-0.01, material_index=1)
finish(ribs_obj, "hard", 0.008)

# --------------------------------------------------------------------------- 2. command dais
DAIS_Y0, DAIS_Y1 = -1.55, 0.65
dais = B.slab("Command_Dais", [(-1.2, DAIS_Y0), (1.2, DAIS_Y0), (1.2, DAIS_Y1 - 0.35), (0.85, DAIS_Y1),
                               (-0.85, DAIS_Y1), (-1.2, DAIS_Y1 - 0.35)], height=0.17, z=-0.02,
              collection=COLL, materials=[M_HULL, M_AMBER])
# recessed perimeter light strip on every riser face
B.inset_faces(dais, lambda f: abs(f.normal.z) < 0.1, thickness=0.05, depth=-0.012, material_index=1)
finish(dais, "hard", 0.01)


# --------------------------------------------------------------------------- 3. forward consoles
# side profile (y, z): back at +Y, top slopes 35 degrees down toward the captain, amber header lip, kick recess
CON_PROF = [(0.35, -0.01), (0.35, 0.90), (0.30, 0.965), (-0.25, 0.58), (-0.32, 0.55), (-0.32, 0.46),
            (-0.17, 0.34), (-0.17, -0.01)]
CON_HALF = 0.50
A2 = Vector((0.0, -0.25, 0.58))
D2 = (Vector((0.0, 0.30, 0.965)) - A2)
SLOPE_LEN = D2.length
D2.normalize()
N2 = Vector((1, 0, 0)).cross(D2)  # outward panel normal (up and toward the captain)


def build_console(name):
    c = B.loft(name, [yz_station(CON_PROF, -CON_HALF), yz_station(CON_PROF, CON_HALF)], cap_start="ngon",
               cap_end="ngon", collection=COLL, materials=[M_SLATE, M_AMBER, M_TEAL, M_HULL])
    # amber header lip facing the chair
    B.inset_faces(c, lambda f: f.normal.y < -0.95 and f.calc_center_median().z > 0.45, thickness=0.015,
                  depth=-0.006, material_index=1)
    # service panel on the back face
    B.inset_faces(c, lambda f: f.normal.y > 0.95, thickness=0.06, depth=-0.012, material_index=3)
    # recessed control deck on the 35-degree slope
    B.inset_faces(c, lambda f: f.normal.z > 0.7 and f.normal.y < -0.4, thickness=0.035, depth=-0.008,
                  material_index=3)
    # buttons + display grown on the recessed deck (sunk 4 mm into it)
    bm = bmesh.new(); bm.from_mesh(c.data)

    def deck_xform(x, s):
        o = Vector((x, 0, 0)) + A2 + D2 * s - N2 * 0.008
        return Matrix(((1, D2.x, N2.x, o.x), (0, D2.y, N2.y, o.y), (0, D2.z, N2.z, o.z), (0, 0, 0, 1)))

    for row in range(3):
        for col in range(4):
            x = -0.40 + col * 0.11
            s = 0.10 + row * 0.085
            mat = 2 if (row == 2 and col in (1, 2)) else 1
            add_slab_to_bm(bm, cham_rect(0.08, 0.055, 0.012), -0.004, 0.012, deck_xform(x, s), mat)
    add_slab_to_bm(bm, cham_rect(0.30, 0.25, 0.03), -0.004, 0.006, deck_xform(0.25, 0.25), 2)  # tactical display
    add_slab_to_bm(bm, cham_rect(0.86, 0.035, 0.008), -0.004, 0.008, deck_xform(0.0, 0.59), 1)  # status bar
    bm.to_mesh(c.data); bm.free()
    return c


con_l = build_console("Console_Helm")
con_l.data.transform(Matrix.Translation((-0.85, 1.4, 0)) @ Matrix.Rotation(math.radians(12), 4, "Z"))
# right console = mirror image of the helm console, angled -12 degrees
con_r = build_console("Console_Ops")
con_r.data.transform(Matrix.Scale(-1, 4, (1, 0, 0)))
bmr = bmesh.new(); bmr.from_mesh(con_r.data); bmesh.ops.reverse_faces(bmr, faces=bmr.faces); bmr.to_mesh(con_r.data); bmr.free()
con_r.data.transform(Matrix.Translation((0.85, 1.4, 0)) @ Matrix.Rotation(math.radians(-12), 4, "Z"))
for c in (con_l, con_r):
    finish(c, "hard", 0.008)

# --------------------------------------------------------------------------- 4. radar pedestal + dome
RY = 1.55
radar = B.lathe("Radar_Pedestal", [(0.22, -0.01), (0.22, 0.04), (0.13, 0.10), (0.11, 0.13), (0.11, 0.62), (0.24, 0.72),
                                   (0.31, 0.76), (0.32, 0.80), (0.32, 0.90), (0.30, 0.95), (0.0, 0.95)], segments=20,
                collection=COLL, materials=[M_SLATE, M_AMBER])
B.inset_faces(radar, lambda f: abs(f.normal.z) < 0.3 and 0.80 < f.calc_center_median().z < 0.90, thickness=0.02,
              depth=-0.006, material_index=1)
radar.data.transform(Matrix.Translation((0, RY, 0)))
# pedestal bridge: cross beam tying the column into both consoles
beam_prof = B.rounded_rect(0.12, 0.10, 0.025, seg=1)
beam = B.loft("Radar_Beam", [[Vector((x, RY - 0.05 + u, 0.62 + v)) for u, v in beam_prof] for x in (-0.45, 0.45)],
              cap_start="ngon", cap_end="ngon", collection=COLL, materials=[M_SLATE])
B.join_into(radar, [beam])
finish(radar, "hard", 0.008)

grid = B.lathe("Radar_Grid", [(0.26, 0.945), (0.26, 0.965), (0.245, 0.965), (0.245, 0.956), (0.185, 0.956), (0.185, 0.966),
                              (0.17, 0.966), (0.17, 0.956), (0.105, 0.956), (0.105, 0.966), (0.09, 0.966), (0.09, 0.956),
                              (0.03, 0.956), (0.03, 0.97), (0.0, 0.97)], segments=24, collection=COLL, materials=[M_TEAL])
bm = bmesh.new(); bm.from_mesh(grid.data)
for rot in (0, 90):
    add_slab_to_bm(bm, cham_rect(0.012, 0.50, 0.002), 0.950, 0.963, Matrix.Rotation(math.radians(rot), 4, "Z"), 0)
bm.to_mesh(grid.data); bm.free()
grid.data.transform(Matrix.Translation((0, RY, 0)))
F.clean(grid); F.shade(grid, 30)

DOME_R = 0.28
dome_prof = [(DOME_R, 0.925)] + [(DOME_R * math.cos(math.radians(a)), 0.95 + DOME_R * math.sin(math.radians(a)))
                                 for a in range(0, 90, 15)] + [(0.0, 0.95 + DOME_R)]
dome = B.lathe("Radar_Dome", dome_prof, segments=24, collection=COLL, materials=[M_TEAL])
dome.data.transform(Matrix.Translation((0, RY, 0)))
F.clean(dome); F.shade(dome, 60, weighted=False)

radar_anchor = bpy.data.objects.new("Radar_Center", None)  # spawn point for the vertical target stalks
radar_anchor.empty_display_type = "CIRCLE"
radar_anchor.empty_display_size = 0.24
radar_anchor.location = (0.0, RY, 0.97)
COLL.objects.link(radar_anchor)

# --------------------------------------------------------------------------- 5. captain's chair
CX, CY, CZ = 0.0, -0.6, 0.15
chair_parts = []
ped = B.lathe("Chair_Pedestal", [(0.24, CZ - 0.01), (0.24, CZ + 0.03), (0.15, CZ + 0.07), (0.09, CZ + 0.11),
                                 (0.08, CZ + 0.33), (0.14, CZ + 0.38), (0.0, CZ + 0.40)], segments=16,
              collection=COLL, materials=[M_HULL])
ped.data.transform(Matrix.Translation((CX, CY, 0)))
seat_prof = B.superellipse(0.56, 0.13, n=20, power=3.0)
seat = B.loft("Chair_Seat", [xz_station(seat_prof, CY - 0.27, cz=CZ + 0.43, sx=0.94, sz=0.85),
                             xz_station(seat_prof, CY - 0.22, cz=CZ + 0.43),
                             xz_station(seat_prof, CY + 0.20, cz=CZ + 0.45),
                             xz_station(seat_prof, CY + 0.27, cz=CZ + 0.43, sx=0.95, sz=0.75)],
              collection=COLL, materials=[M_BEIGE])
back_prof = B.superellipse(0.54, 0.14, n=20, power=3.0)
back = B.loft("Chair_Back", [xy_station(back_prof, CZ + 0.42, cy=CY - 0.25),
                             xy_station(back_prof, CZ + 0.62, cy=CY - 0.29),
                             xy_station(back_prof, CZ + 0.92, cy=CY - 0.33, sx=1.02),
                             xy_station(back_prof, CZ + 1.04, cy=CY - 0.35, sx=0.80),
                             xy_station(back_prof, CZ + 1.10, cy=CY - 0.36, sx=0.58, sy=0.9),
                             xy_station(back_prof, CZ + 1.15, cy=CY - 0.365, sx=0.64),
                             xy_station(back_prof, CZ + 1.30, cy=CY - 0.385, sx=0.64),
                             xy_station(back_prof, CZ + 1.34, cy=CY - 0.39, sx=0.52, sy=0.75)],
              collection=COLL, materials=[M_BEIGE])
arm_prof = B.rounded_rect(0.09, 0.07, 0.02, seg=1)
arm = B.loft("Chair_Arm", [xz_station(arm_prof, CY - 0.26, cx=0.33, cz=CZ + 0.61),
                           xz_station(arm_prof, CY - 0.10, cx=0.335, cz=CZ + 0.62),
                           xz_station(arm_prof, CY + 0.18, cx=0.345, cz=CZ + 0.65),
                           xz_station(arm_prof, CY + 0.30, cx=0.35, cz=CZ + 0.65)],
             cap_start="ngon", cap_end="ngon", collection=COLL, materials=[M_SLATE, M_AMBER])
# miniature inset control pads on the armrest top, front two segments
B.inset_faces(arm, lambda f: f.normal.z > 0.9 and f.calc_center_median().y > CY - 0.05, thickness=0.012, depth=-0.004,
              material_index=1)
post = B.loft("Chair_ArmPost", [xy_station(B.rounded_rect(0.06, 0.08, 0.015, seg=1), CZ + 0.42, cx=0.30, cy=CY),
                                xy_station(B.rounded_rect(0.06, 0.08, 0.015, seg=1), CZ + 0.63, cx=0.33, cy=CY)],
              cap_start="ngon", cap_end="ngon", collection=COLL, materials=[M_HULL])
B.join_into(arm, [post])
B.mirror_x(arm)
chair = seat
B.join_into(chair, [back, arm, ped])
chair.name = "Captain_Chair"
finish(chair, "hard", 0.006)

# --------------------------------------------------------------------------- 6. viewscreen surround
pil_prof = cham_rect(0.38, 0.34, 0.07)
pil = B.loft("Viewscreen_Pillars", [xy_station(pil_prof, z, cx=2.38, cy=3.02, sx=s, sy=s) for z, s in
                                    ((-0.02, 1.15), (0.12, 1.15), (0.20, 1.0), (2.45, 1.0), (2.60, 1.12), (2.83, 1.12))],
             collection=COLL, materials=[M_SLATE, M_AMBER, M_HULL])
# recessed light channel on the outboard face of each pillar
chan = B.loft("Pillar_Channel", [xy_station(cham_rect(0.12, 0.10, 0.015), z, cx=2.61, cy=3.06) for z in (0.30, 2.40)],
              cap_start="ngon", cap_end="ngon", collection=COLL, materials=[M_HULL, M_AMBER])
B.inset_faces(chan, lambda f: f.normal.y < -0.95, thickness=0.02, depth=-0.03, material_index=1)
B.join_into(pil, [chan])
B.mirror_x(pil)
finish(pil, "hard", 0.012)

cowl_prof = [(3.13, 2.83), (2.66, 2.83), (2.58, 2.74), (2.70, 2.58), (3.13, 2.54)]
cowl = B.loft("Viewscreen_Cowling", [yz_station(cowl_prof, x) for x in (-2.32, 2.32)], cap_start="ngon",
              cap_end="ngon", collection=COLL, materials=[M_SLATE, M_AMBER])
B.inset_faces(cowl, lambda f: f.normal.z < -0.5 and f.normal.y < -0.3, thickness=0.03, depth=-0.008, material_index=1)
finish(cowl, "hard", 0.012)

sill_prof = [(3.13, 0.69), (2.93, 0.69), (2.88, 0.735), (2.93, 0.78), (3.13, 0.78)]
sill = B.loft("Viewscreen_Sill", [yz_station(sill_prof, x) for x in (-2.32, 2.32)], cap_start="ngon",
              cap_end="ngon", collection=COLL, materials=[M_SLATE])
finish(sill, "hard", 0.01)

opening = bpy.data.objects.new("Viewscreen_Opening", None)
opening.empty_display_type = "CUBE"
opening.location = (0.0, 3.175, 1.70)
opening.scale = (2.2, 0.075, 0.95)
opening["size_m"] = [4.4, 1.9]
COLL.objects.link(opening)

# --------------------------------------------------------------------------- 7. camera + lights
cam_data = bpy.data.cameras.new("Cam_Captain_Flight")
cam_data.lens = 22.0  # spec said 32 mm; 22 mm from the same seat brings the pillars and cowling into frame
cam_data.sensor_width = 36.0
cam_data.sensor_fit = "HORIZONTAL"
cam_data.clip_start = 0.05
cam_data.clip_end = 200.0
cam = bpy.data.objects.new("Cam_Captain_Flight", cam_data)
cam.location = (0.0, -0.35, 1.38)
cam.rotation_euler = (Vector((0.0, 2.2, 1.15)) - cam.location).to_track_quat("-Z", "Y").to_euler()
COLL.objects.link(cam)
scene.camera = cam


def add_light(name, kind, loc, hexcol, energy, **kw):
    ld = bpy.data.lights.new(name, kind)
    ld.color = srgb(hexcol)
    ld.energy = energy
    for k, v in kw.items():
        setattr(ld, k, v)
    lo = bpy.data.objects.new(name, ld)
    lo.location = loc
    COLL.objects.link(lo)
    return lo


add_light("Light_Dais_Area", "AREA", (0.0, -0.45, 2.70), "#FFE8D6", 220.0, shape="RECTANGLE", size=1.8, size_y=1.6)
add_light("Light_Console_L", "POINT", (-0.85, 0.95, 1.30), "#F5A623", 18.0, shadow_soft_size=0.15)
add_light("Light_Console_R", "POINT", (0.85, 0.95, 1.30), "#F5A623", 18.0, shadow_soft_size=0.15)
sun = add_light("Sun_External_Star", "SUN", (0.0, 10.0, 3.2), "#FFF4E8", 4.0, angle=math.radians(1.0))
sun.rotation_euler = Vector((0.0, -1.0, -0.32)).to_track_quat("-Z", "Y").to_euler()

world = bpy.data.worlds.new("Bridge_World")
world.use_nodes = True
bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs["Color"].default_value = (0.012, 0.014, 0.022, 1)
bg.inputs["Strength"].default_value = 1.0
scene.world = world

bpy.context.view_layer.update()

# --------------------------------------------------------------------------- QA + review
if "--qa" in ARGS:
    import ps2_qa as Q
    import ps2_review as R
    Q.run(collection=COLL, budget_tris=12000)
    furn = [bpy.data.objects[n] for n in ("Captain_Chair", "Console_Helm", "Console_Ops", "Radar_Pedestal",
                                          "Radar_Dome", "Radar_Grid", "Command_Dais")]
    out_dir = os.path.join(ROOT, "tools", "_review")
    os.makedirs(out_dir, exist_ok=True)
    print("SHEET", R.sheet(furn, os.path.join(out_dir, "coalition_bridge_furniture.png"), front="+Y"))
    print("SHEET", R.sheet([o for o in COLL.objects if o.type == "MESH"],
                           os.path.join(out_dir, "coalition_bridge_shell.png"), front="+Y"))

tris = sum(F.tri_count(o) for o in COLL.objects if o.type == "MESH")
print(f"TRIS total {tris}")
for o in COLL.objects:
    if o.type == "MESH":
        print(f"  {o.name:22s} {F.tri_count(o):6d} tris  mats={[m.name for m in o.data.materials]}")

# --------------------------------------------------------------------------- export
os.makedirs(MODEL_DIR, exist_ok=True)
os.makedirs(TEX_DIR, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODEL_DIR, "coalition_bridge.blend"))
bpy.ops.object.select_all(action="DESELECT")
for o in COLL.objects:
    if o.type in {"MESH", "CAMERA", "EMPTY"}:
        o.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(MODEL_DIR, "coalition_bridge_3d.glb"), export_format="GLB",
                          use_selection=True, export_cameras=True, export_lights=False, export_apply=True,
                          export_yup=True, export_extras=True)
print("GLB", os.path.join(MODEL_DIR, "coalition_bridge_3d.glb"))

if "--no-render" in ARGS:
    raise SystemExit(0)

# --------------------------------------------------------------------------- 2D overlay renders
r = scene.render
eng_ids = [i.identifier for i in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items]
r.engine = next(e for e in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "CYCLES") if e in eng_ids)
r.resolution_x, r.resolution_y, r.resolution_percentage = 1920, 1080, 100
r.film_transparent = True
r.image_settings.file_format = "PNG"
r.image_settings.color_mode = "RGBA"
r.image_settings.color_depth = "8"
if r.engine.startswith("BLENDER_EEVEE"):
    scene.eevee.taa_render_samples = 64
    for attr, val in (("use_shadows", True), ("use_raytracing", True)):
        if hasattr(scene.eevee, attr):
            setattr(scene.eevee, attr, val)
else:
    scene.cycles.samples = 128
# The GLB keeps the spec emission strengths (amber 2.5, teal 1.5). In an 8-bit PNG those clip to yellow
# (Standard) or bleach to peach (AgX), so the 2D passes render emitters at 1.0: the PNGs hold the exact
# palette hues and the game shader multiplies the emissive layer back up (amber x2.5, teal x1.5).
scene.view_settings.view_transform = "Standard"
scene.view_settings.look = "None"
for m in (M_AMBER, M_TEAL):
    eb = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    eb.inputs["Emission Strength"].default_value = 1.0
    eb.inputs["Base Color"].default_value = (0.0, 0.0, 0.0, 1.0)  # lit diffuse on top of the glow would clip again
r.dither_intensity = 0.0  # keep the emissive layer's black at a true 0


def render_to(name):
    r.filepath = os.path.join(TEX_DIR, name)
    bpy.ops.render.render(write_still=True)
    print("RENDER", r.filepath)


# a) albedo: lit colour, viewscreen alpha 0
render_to("bridge_2d_albedo.png")

# b) emissive only, on black: lights and world off, every non-emissive slot swapped to flat black
lights = [o for o in COLL.objects if o.type == "LIGHT"]
for lo in lights:
    lo.hide_render = True
bg.inputs["Strength"].default_value = 0.0
r.film_transparent = False
black = bpy.data.materials.new("Mat_Black_Matte")
black.use_nodes = True
bb = next(n for n in black.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
bb.inputs["Base Color"].default_value = (0, 0, 0, 1)
bb.inputs["Roughness"].default_value = 1.0
bb.inputs["Specular IOR Level"].default_value = 0.0
saved = {}
for o in COLL.objects:
    if o.type != "MESH":
        continue
    saved[o.name] = [s.material for s in o.material_slots]
    for s in o.material_slots:
        if not (s.material and s.material.get("emissive")):
            s.material = black
render_to("bridge_2d_emissive.png")
for name, mats in saved.items():
    for s, m in zip(bpy.data.objects[name].material_slots, mats):
        s.material = m
for lo in lights:
    lo.hide_render = False
bg.inputs["Strength"].default_value = 1.0

# c) normals: camera-space normal -> RGB (n * 0.5 + 0.5), written raw (no display transform)
nm = bpy.data.materials.new("Mat_NormalOut")
nm.use_nodes = True
nt = nm.node_tree
for n in list(nt.nodes):
    nt.nodes.remove(n)
geo = nt.nodes.new("ShaderNodeNewGeometry")
vt = nt.nodes.new("ShaderNodeVectorTransform")
vt.vector_type = "NORMAL"
vt.convert_from = "WORLD"
vt.convert_to = "CAMERA"
mad = nt.nodes.new("ShaderNodeVectorMath")
mad.operation = "MULTIPLY_ADD"
mad.inputs[1].default_value = (0.5, 0.5, 0.5)
mad.inputs[2].default_value = (0.5, 0.5, 0.5)
em = nt.nodes.new("ShaderNodeEmission")
out = nt.nodes.new("ShaderNodeOutputMaterial")
nt.links.new(geo.outputs["Normal"], vt.inputs["Vector"])  # 5.x has a hidden LightIndex input at [0]
nt.links.new(vt.outputs[0], mad.inputs[0])
nt.links.new(mad.outputs[0], em.inputs["Color"])
nt.links.new(em.outputs[0], out.inputs["Surface"])
# Blender's camera space looks down +Z; flip Z so surfaces facing the viewer come out blue (OpenGL normal-map convention)
mad.inputs[1].default_value = (0.5, 0.5, -0.5)
bpy.context.view_layer.material_override = nm
r.film_transparent = True
scene.view_settings.view_transform = "Raw" if "Raw" in [i.identifier for i in bpy.types.ColorManagedViewSettings.bl_rna.properties["view_transform"].enum_items] else "Standard"
render_to("bridge_2d_normal.png")
bpy.context.view_layer.material_override = None
print("DONE")
