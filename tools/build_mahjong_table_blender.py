"""
Build the promenade mahjong table and its shared tile mesh, then export:
  - assets/models/mahjong_table.blend
  - assets/models/mahjong_table.glb
Plan: Pacific Mahjong docs/3d-table-plan.md.

Coordinates are the same as build_promenade_kit_blender.py: authored in Godot space (metres, Y up,
seat 0 at +Z) and converted on the way in: Blender (x, y, z) = (gx, -gz, gy).

Seats go round counter-clockwise seen from above, in turn order: seat i sits at angle i * 90 deg,
measured from +Z towards +X (seat 1 on seat 0's right). Each seat has empties in its own frame:
local +X runs to that player's right, local +Z points at the player.
  Seat{i}_HAND   centre of the hand row on the felt. Tiles stand up, face towards local +Z.
  Seat{i}_WALL   centre of the 17-stack wall in front of the player, on the felt.
  Seat{i}_POND   inner-left corner of the first discard. Rows of 6 run along +X, new rows go to +Z.
  Seat{i}_MELD   right end of the meld area, on the felt. Melds grow towards -X.
  Seat{i}_SEAT   stool position on the floor.
  Seat{i}_CAM    seated eye. Its Godot -Z looks at the table, as a Camera3D expects.

Objects:
  MahjongTable            root. Every layout number is also in its custom props (glTF extras).
    Table                 felt, rim, cabinet, pedestal, console
    ConsoleScreen         quad on the console, UV 0..1, for a SubViewport score screen
    Stool{i}              one shared stool mesh
    Tile                  the shared tile, lying face up, centred on the origin. Face UV 0..1 covers
                          the flat top, so a shader maps it into one atlas cell (tile_atlas.json).
    COL_Table-convcolonly collision
Material slots are named MJ_*. Godot swaps them for PS2MaterialLib materials. The tile face texture
is assets/textures/mahjong/tile_atlas.png (from Pacific Mahjong scripts/build_tile_atlas.py).
Images are not embedded in the GLB.
Vertex colour: RGB = baked AO (linear), A = 0 (no grime).

PREVIEW = True also builds a "Mahjong_Preview" scene with a dealt-looking table, for checking the
layout in Blender. It is never exported.
"""

import json
import logging
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_BLEND = os.path.join(PROJECT_DIR, "assets/models/mahjong_table.blend")
OUT_GLB = os.path.join(PROJECT_DIR, "assets/models/mahjong_table.glb")
ATLAS_PNG = os.path.join(PROJECT_DIR, "assets/textures/mahjong/tile_atlas.png")
ATLAS_JSON = os.path.join(PROJECT_DIR, "assets/textures/mahjong/tile_atlas.json")
SCENE_NAME = "Mahjong_Table"
PREVIEW_SCENE = "Mahjong_Preview"
TAU = math.tau

# ---------------------------------------------------------------- layout (Godot metres)
TILE_W = 0.026                 # face width
TILE_L = TILE_W / 0.762        # face height, the atlas cell aspect (256x336)
TILE_T = 0.020                 # thickness
TILE_BACK = 0.38               # share of the thickness that is the jade back
TILE_BEVEL = 0.0028

FELT_Y = 0.76                  # felt surface
FELT_HALF = 0.44
RIM_HALF = 0.50
RIM_TOP = 0.78
CONSOLE_HALF = 0.09
CONSOLE_TOP = FELT_Y + 0.026

HAND_Z = 0.405                 # centre line of the standing hand
WALL_Z = 0.30                  # centre line of the wall (tiles lie face down, length along Z)
WALL_STACKS = 17
POND_Z = CONSOLE_HALF + 0.022  # inner edge of the first discard row
POND_COLS = 6
MELD_Z = 0.418
MELD_X = FELT_HALF - 0.012
SEAT_Z = 0.80
CAM_POS = (0.0, 1.07, 0.70)
CAM_LOOK = (0.0, FELT_Y, 0.20)

PREVIEW = {  # preview colours only; Godot supplies the real materials by slot name
    "MJ_Felt": (.12, .40, .44), "MJ_Rim": (.93, .88, .78), "MJ_Body": (.20, .23, .32),
    "MJ_Chrome": (.82, .86, .91), "MJ_Console": (.10, .11, .15), "MJ_Screen": (.08, .20, .26),
    "MJ_Cushion": (.95, .55, .62), "MJ_TileFace": (1., 1., 1.), "MJ_TileIvory": (.97, .95, .88),
    "MJ_TileBack": (.25, .62, .42),
}


def g2b(p):
    return Vector((p[0], -p[2], p[1]))


def rot_y(p, a):
    """Turn a Godot point about +Y by a (0 = +Z, towards +X)."""
    c, s = math.cos(a), math.sin(a)
    return (p[0] * c + p[2] * s, p[1], -p[0] * s + p[2] * c)


def get_mat(key):
    mat = bpy.data.materials.get(key)
    if mat is None:
        mat = bpy.data.materials.new(key)
        mat.use_nodes = True
        nt = mat.node_tree
        b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        c = PREVIEW[key]
        b.inputs["Base Color"].default_value = (*[x ** 2.2 for x in c], 1)
        b.inputs["Roughness"].default_value = .3 if key in ("MJ_Chrome", "MJ_TileFace", "MJ_TileIvory", "MJ_TileBack") else .85
        if key == "MJ_Chrome":
            b.inputs["Metallic"].default_value = 1.0
        if key == "MJ_Screen":
            b.inputs["Emission Color"].default_value = (*[x ** 2.2 for x in (.2, .8, .9)], 1)
            b.inputs["Emission Strength"].default_value = .4
        if key == "MJ_TileFace" and os.path.exists(ATLAS_PNG):
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = bpy.data.images.load(ATLAS_PNG, check_existing=True)
            tex.interpolation = "Linear"
            nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
        mat.diffuse_color = (*c, 1)
    return mat


# ---------------------------------------------------------------- mesh helpers (bmesh in Blender space)
class Builder:
    def __init__(self):
        self.bm = bmesh.new()
        self.mats = []

    def slot(self, key):
        if key not in self.mats:
            self.mats.append(key)
        return self.mats.index(key)

    def _finish(self, faces, key, bevel=0.0, segs=1, edges=None):
        idx = self.slot(key)
        for f in faces:
            f.material_index = idx
        if bevel > 0:
            es = edges if edges is not None else list({e for f in faces for e in f.edges})
            bmesh.ops.bevel(self.bm, geom=es, offset=bevel, segments=segs, affect="EDGES",
                            profile=.5, clamp_overlap=True, material=-1)

    def box(self, key, c, size, bevel=0.0, segs=1):
        """Axis-aligned box. c and size in Godot space."""
        m = Matrix.Translation(g2b(c)) @ Matrix.Diagonal((size[0], size[2], size[1], 1))
        r = bmesh.ops.create_cube(self.bm, size=1.0, matrix=m)
        faces = list({f for v in r["verts"] for f in v.link_faces})
        self._finish(faces, key, bevel, segs)
        return faces

    def frame(self, key, outer, inner, y0, y1, bevel=0.0):
        """Square ring around Y, half-widths outer/inner."""
        bm = self.bm
        sq = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        vs = {}
        for name, h, y in (("ob", outer, y0), ("ib", inner, y0), ("ot", outer, y1), ("it", inner, y1)):
            vs[name] = [bm.verts.new(g2b((x * h, y, z * h))) for x, z in sq]
        faces = []
        for i in range(4):
            j = (i + 1) % 4
            for a, b in (("ob", "ot"), ("it", "ib"), ("ot", "it"), ("ib", "ob")):
                faces.append(bm.faces.new((vs[a][i], vs[a][j], vs[b][j], vs[b][i])))
        bmesh.ops.recalc_face_normals(bm, faces=faces)
        top = list({e for f in faces for e in f.edges if all(abs(v.co.z - y1) < 1e-6 for v in e.verts)})
        self._finish(faces, key, bevel, 2, top)
        return faces

    def cyl(self, key, c, r0, r1, y0, y1, segs=16, bevel=0.0):
        m = Matrix.Translation(g2b((c[0], (y0 + y1) / 2, c[1])))
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segs,
                                    radius1=r0, radius2=r1, depth=y1 - y0, matrix=m)
        faces = list({f for v in res["verts"] for f in v.link_faces})
        self._finish(faces, key, bevel, 1)
        return faces

    def to_mesh(self, name, ao_fn=None, smooth_angle=None):
        bm = self.bm
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        bm.normal_update()
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        for k in self.mats:
            me.materials.append(get_mat(k))
        if smooth_angle is not None:
            for p in me.polygons:
                p.use_smooth = True
            me.set_sharp_from_angle(angle=smooth_angle)
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        col = []
        for p in me.polygons:
            for li in p.loop_indices:
                v = me.vertices[me.loops[li].vertex_index].co
                ao = ao_fn(v, p.normal) if ao_fn else 1.0
                lin = max(0.0, min(1.0, ao)) ** 2.2
                col += [lin, lin, lin, 0.0]
        ca.data.foreach_set("color", col)
        me.color_attributes.active_color = ca
        if not me.uv_layers:
            me.uv_layers.new(name="UVMap")
        me.validate()
        me.update()
        return me


def furniture_ao(v, n):
    """Lit from above: up faces bright, sides a little darker, undersides dark; dimmer near the floor."""
    up = .6 + .4 * max(0.0, n.z) if n.z > -.5 else .5
    floor = .7 + .3 * min(1.0, v.z / .6)
    return up * floor


# ---------------------------------------------------------------- parts
def table_mesh():
    b = Builder()
    # felt slab (only its top shows) and the rim around it
    for f in b.box("MJ_Felt", (0, FELT_Y - .03, 0), (FELT_HALF * 2, .06, FELT_HALF * 2)):
        if f.normal.z < .9:
            f.material_index = b.slot("MJ_Body")
    b.frame("MJ_Rim", RIM_HALF, FELT_HALF, FELT_Y - .06, RIM_TOP, bevel=.008)
    # cabinet, chrome band, pedestal, base
    b.box("MJ_Body", (0, .63, 0), (.96, .14, .96), bevel=.012)
    b.frame("MJ_Chrome", .4825, .47, .615, .632)
    b.box("MJ_Body", (0, .31, 0), (.34, .52, .34), bevel=.01)
    b.box("MJ_Body", (0, .03, 0), (.70, .06, .70), bevel=.015)
    # centre console with a dice well in each corner
    b.box("MJ_Console", (0, (FELT_Y + CONSOLE_TOP) / 2, 0), (CONSOLE_HALF * 2, CONSOLE_TOP - FELT_Y, CONSOLE_HALF * 2), bevel=.006, segs=2)
    for sx in (-1, 1):
        for sz in (-1, 1):
            b.cyl("MJ_Chrome", (sx * .068, sz * .068), .011, .011, CONSOLE_TOP - .001, CONSOLE_TOP + .002, segs=12)
    return b.to_mesh("Table", furniture_ao, smooth_angle=math.radians(35))


def screen_mesh():
    h = CONSOLE_HALF - .022
    y = CONSOLE_TOP + .0008
    me = bpy.data.meshes.new("ConsoleScreen")
    # seat 0 reads it the right way up: image top towards -Z
    me.from_pydata([g2b((-h, y, h)), g2b((h, y, h)), g2b((h, y, -h)), g2b((-h, y, -h))], [], [(0, 1, 2, 3)])
    me.uv_layers.new(name="UVMap").data.foreach_set("uv", [0, 0, 1, 0, 1, 1, 0, 1])
    me.materials.append(get_mat("MJ_Screen"))
    me.update()
    return me


def stool_mesh():
    b = Builder()
    b.cyl("MJ_Body", (0, 0), .2, .18, 0, .035, segs=20, bevel=.006)
    b.cyl("MJ_Chrome", (0, 0), .03, .03, .035, .42, segs=10)
    b.cyl("MJ_Cushion", (0, 0), .19, .19, .42, .48, segs=20, bevel=.015)
    return b.to_mesh("Stool", furniture_ao, smooth_angle=math.radians(40))


def tile_mesh():
    """Lying face up, centred. Top layer ivory (face on top), bottom layer jade."""
    b = Builder()
    bm = b.bm
    m = Matrix.Diagonal((TILE_W, TILE_L, TILE_T, 1))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=TILE_BEVEL, segments=2, affect="EDGES", profile=.5, clamp_overlap=True)
    split = -TILE_T / 2 + TILE_T * TILE_BACK
    bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), dist=1e-7,
                           plane_co=(0, 0, split), plane_no=(0, 0, 1))
    bm.normal_update()
    face, ivory, back = b.slot("MJ_TileFace"), b.slot("MJ_TileIvory"), b.slot("MJ_TileBack")
    hw, hl = TILE_W / 2 - TILE_BEVEL, TILE_L / 2 - TILE_BEVEL
    uv = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        c = f.calc_center_median()
        if f.normal.z > .999 and c.z > TILE_T / 2 - 1e-6:
            f.material_index = face
            for lp in f.loops:
                p = lp.vert.co
                lp[uv].uv = ((p.x + hw) / (2 * hw), (p.y + hl) / (2 * hl))  # image top at +Y (Godot -Z)
        else:
            f.material_index = back if c.z < split else ivory
    return b.to_mesh("Tile", lambda v, n: .72 if n.z < -.5 else 1.0, smooth_angle=math.radians(50))


def collision_mesh():
    b = Builder()
    b.box("MJ_Body", (0, RIM_TOP / 2, 0), (RIM_HALF * 2, RIM_TOP, RIM_HALF * 2))
    return b.to_mesh("COL_Table")


# ---------------------------------------------------------------- scene
def seat_markers():
    """name -> (local Godot position, look target or None) in seat 0's frame."""
    return {
        "HAND": ((0, FELT_Y, HAND_Z), None),
        "WALL": ((0, FELT_Y, WALL_Z), None),
        "POND": ((-POND_COLS / 2 * TILE_W, FELT_Y, POND_Z), None),
        "MELD": ((MELD_X, FELT_Y, MELD_Z), None),
        "SEAT": ((0, 0, SEAT_Z), None),
        "CAM": (CAM_POS, CAM_LOOK),
    }


LAYOUT = {
    "tile_w": TILE_W, "tile_l": TILE_L, "tile_t": TILE_T, "felt_y": FELT_Y, "felt_half": FELT_HALF,
    "rim_half": RIM_HALF, "rim_top": RIM_TOP, "console_half": CONSOLE_HALF, "console_top": CONSOLE_TOP,
    "hand_z": HAND_Z, "wall_z": WALL_Z, "wall_stacks": WALL_STACKS, "pond_z": POND_Z, "pond_cols": POND_COLS,
    "meld_z": MELD_Z, "meld_x": MELD_X, "seat_z": SEAT_Z, "atlas": "res://assets/textures/mahjong/tile_atlas.png",
}


def _scene(name):
    sc = bpy.data.scenes.get(name)
    if sc:
        for o in list(sc.objects):
            bpy.data.objects.remove(o, do_unlink=True)
    else:
        sc = bpy.data.scenes.new(name)
    sc.unit_settings.system = "METRIC"
    return sc


def build(export=True):
    sc = _scene(SCENE_NAME)
    if bpy.context.window:
        bpy.context.window.scene = sc
    for coll in (bpy.data.meshes, bpy.data.materials):
        for d in [d for d in coll if d.users == 0]:
            coll.remove(d)

    def link(name, data, parent=None, loc=(0, 0, 0), rot=0.0):
        o = bpy.data.objects.new(name, data)
        sc.collection.objects.link(o)
        o.parent = parent
        o.location = g2b(loc)
        o.rotation_euler = (0, 0, rot)
        return o

    root = link("MahjongTable", None)
    for k, v in LAYOUT.items():
        root["mj_" + k] = v
    link("Table", table_mesh(), root)
    link("ConsoleScreen", screen_mesh(), root)
    stool = stool_mesh()
    tile = link("Tile", tile_mesh(), root, loc=(0, 1.2, 0))  # parked above the table, Godot reads its mesh
    tile["mj_note"] = "shared tile mesh; place instances by the seat markers"
    col = link("COL_Table-convcolonly", collision_mesh(), root)
    col.display_type, col.hide_render = "WIRE", True

    for i in range(4):
        a = TAU * i / 4
        link(f"Stool{i}", stool, root, rot_y((0, 0, SEAT_Z), a), a)
        for nm, (p, look) in seat_markers().items():
            e = link(f"Seat{i}_{nm}", None, root, rot_y(p, a), a)
            e.empty_display_type, e.empty_display_size = "ARROWS", .05
            if look:
                d = g2b(rot_y(look, a)) - g2b(rot_y(p, a))
                # Blender local +Y becomes Godot local -Z after export
                e.rotation_euler = d.to_track_quat("Y", "Z").to_euler()

    tris = lambda o: sum(len(p.vertices) - 2 for p in o.data.polygons)
    for o in sc.objects:
        if o.type == "MESH":
            print(f"{o.name}: {tris(o)} tris, slots {[m.name for m in o.data.materials]}")

    if export:
        for o in sc.objects:
            o.hide_set(False)
        props = bpy.ops.export_scene.gltf.get_rna_type().properties
        img_fmt = [i.identifier for i in props["export_image_format"].enum_items]
        logging.disable(logging.WARNING)
        bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_active_scene=True, export_yup=True,
                                  export_apply=False, export_extras=True, export_vertex_color="ACTIVE",
                                  export_active_vertex_color_when_no_material=True, export_lights=False,
                                  export_cameras=False,
                                  export_image_format="NONE" if "NONE" in img_fmt else img_fmt[0])
        logging.disable(logging.NOTSET)
        bpy.data.libraries.write(OUT_BLEND, {sc}, fake_user=True, compress=True)
        print("wrote", OUT_GLB, os.path.getsize(OUT_GLB), OUT_BLEND, os.path.getsize(OUT_BLEND))
    return sc


# ---------------------------------------------------------------- preview (never exported)
def preview():
    src = bpy.data.scenes[SCENE_NAME]
    sc = _scene(PREVIEW_SCENE)
    for o in src.objects:
        if not o.name.startswith(("COL_", "Tile")):
            sc.collection.objects.link(o)
    if bpy.context.window:
        bpy.context.window.scene = sc
    atlas = json.load(open(ATLAS_JSON))["tiles"]
    base = bpy.data.meshes["Tile"]
    cache = {}

    def mesh_for(code):
        if code not in cache:
            me = base.copy()
            me.name = f"TilePreview_{code}"
            u0, v0, u1, v1 = atlas[code]["uv"]
            fi = [i for i, m in enumerate(me.materials) if m.name == "MJ_TileFace"][0]
            uvl = me.uv_layers[0].data
            for p in me.polygons:
                if p.material_index == fi:
                    for li in p.loop_indices:
                        u, v = uvl[li].uv
                        uvl[li].uv = (u0 + u * (u1 - u0), (1 - v1) + v * (v1 - v0))
            cache[code] = me
        return cache[code]

    def place(code, pos, a, pose):
        """pose: 'up' face up, 'down' face down, 'stand' upright facing the seat."""
        o = bpy.data.objects.new(f"pv_{code}", mesh_for(code))
        sc.collection.objects.link(o)
        r = Matrix.Rotation(a, 4, "Z")
        if pose == "down":
            r = r @ Matrix.Rotation(math.pi, 4, "Y")
        elif pose == "stand":
            r = r @ Matrix.Rotation(math.pi / 2, 4, "X")  # face turns from Godot +Y to +Z, glyph top up
        o.matrix_world = Matrix.Translation(g2b(pos)) @ r

    codes = [f"{s}{n}" for s in "pbd" for n in range(1, 10)] + ["We", "Ws", "Ww", "Wn", "Dr", "Dg", "Dw"]
    k = 0
    for i in range(4):
        a = TAU * i / 4
        # wall: 17 stacks of 2, face down
        for s in range(WALL_STACKS):
            x = (s - (WALL_STACKS - 1) / 2) * TILE_W
            for lvl in range(2):
                place("back", rot_y((x, FELT_Y + TILE_T * (lvl + .5), WALL_Z), a), a, "down")
        # hand: 13 standing (seat 0 face out to the player, the rest show their backs to the camera anyway)
        for h in range(13):
            x = (h - 6) * TILE_W
            place(codes[(k + h * 2) % len(codes)], rot_y((x, FELT_Y + TILE_L / 2, HAND_Z), a), a, "stand")
        # pond: 8 discards
        for d in range(8):
            r, c = divmod(d, POND_COLS)
            x = (c - POND_COLS / 2 + .5) * TILE_W
            place(codes[(k * 3 + d * 5) % len(codes)], rot_y((x, FELT_Y + TILE_T / 2, POND_Z + (r + .5) * TILE_L), a), a, "up")
        k += 7
    # a pung for seat 0
    for m in range(3):
        place("Dr", (MELD_X - (m + .5) * TILE_W, FELT_Y + TILE_T / 2, MELD_Z), 0.0, "up")
    print("preview tiles", len([o for o in sc.objects if o.name.startswith("pv_")]))
    return sc


if __name__ == "__main__":
    build(export=globals().get("MJ_EXPORT", True))
    if globals().get("MJ_PREVIEW", True):
        preview()
