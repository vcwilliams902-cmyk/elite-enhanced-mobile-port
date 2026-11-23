"""
Build the A->B jump gate and export:
  - assets/models/jump_gate.blend       (gate + a preview set: hero ship for scale, sign text, camera)
  - assets/models/jump_gate.glb         (gate only)
  - assets/models/jump_gate_vortex.png  (greyscale swirl, also embedded in the glb)

One gate links one system to one star (Sol -> Wolf 359, Sol -> Alpha Centauri, ...). Gates sit at the
edge of a system. The same mesh is used for every gate; the destination is shown at runtime by
tinting the "accent", "emitter" and "vortex" materials with the destination star's colour (for "vortex",
set the emission colour: the texture is greyscale and is multiplied by it) and by putting the star's name
on the "dest_sign" panel (UVs 0..1 across the panel, text reads left to right).

Shape: a flat-bottomed hexagon of straight armoured beams joined by six heavy corner nodes. The vortex is
a shallow funnel that sinks towards the rear, hexagonal at its rim and round at its eye. Its UVs are
polar (u = angle 0..1 around the gate, v = 0 at the eye .. 1 at the rim), so spinning it is either
rotating Gate_Vortex about its axis or scrolling u.

Run inside Blender (MCP or `blender -b -P tools/build_jump_gate_blender.py`).

Coordinates: Blender (x, y, z) = Godot (x, -z, y). The gate's axis is Godot Z. The entry face (light
bars, sign, nav lights) faces Godot +Z, so a ship flies through travelling Godot -Z, like the hero ship's
forward. Rear radiators face Godot -Z. Metres; the opening is ~250 m across flats, the gate ~440 m tall.

Node names (glTF):
  JumpGate                     root
    Gate_Structure             hull: "hull", "hull_dark", "accent", "radiator", "window" slots
    Gate_Emitters              "emitter" slot: inner hex rim and the 6 corner spikes (pulse these)
    Gate_Vortex                "vortex" slot: the swirl funnel, polar UVs (spin or swap in a shader)
    Gate_DestSign              "dest_sign" slot: the destination name panel on the hub
    Gate_NavLights             "nav_red", "nav_green", "nav_white" (port, starboard, mast strobes)
    Gate_Ring-colonly          trimesh collision for frame, hub and mast
    Marker_Approach            where ships line up, 900 m out on the entry side
    Marker_Exit                where a ship arriving through this gate's partner appears, 500 m behind
"""

import math
import os
import random

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_BLEND = os.path.join(PROJECT_DIR, "assets/models/jump_gate.blend")
OUT_GLB = os.path.join(PROJECT_DIR, "assets/models/jump_gate.glb")
OUT_VORTEX_PNG = os.path.join(PROJECT_DIR, "assets/models/jump_gate_vortex.png")
HERO_SHIP = os.path.join(PROJECT_DIR, "assets/models/hero_ship.glb")

A = 140.0                      # hexagon apothem of the beam centreline (flat sides at top and bottom)
RC = A / math.cos(math.pi / 6)  # corner radius of the centreline (~161.7)
HALF_SIDE = RC / 2             # half length of a side
W = 14.0                       # half radial thickness of a beam (inner face at 126, outer at 154)
D = 16.0                       # half axial depth
CH = 4.0                       # chamfer
NODE_R = 26.0                  # corner node radius
A_EMIT = A - W - 1.5           # inner emitter rim apothem
A_VORTEX = 121.0               # vortex rim apothem
VORTEX_DEPTH = 34.0            # how far the eye sinks towards the rear
CORNERS = [0.0, 60.0, 120.0, 180.0, 240.0, 300.0]
SIDES = [30.0, 90.0, 150.0, 210.0, 270.0, 330.0]  # 90 = mast on top, 270 = hub underneath
SEED = 359

# Star tints for the preview variants (also the suggested runtime colours by spectral class).
VARIANTS = {
    "wolf_359": {"label": "WOLF 359", "spect": "M6", "tint": (1.0, 0.22, 0.06)},
    "alpha_centauri": {"label": "ALPHA CENTAURI", "spect": "G2V", "tint": (1.0, 0.78, 0.35)},
}

MATS = {
    # name: (base rgb, metallic, roughness, emission rgb, emission strength, alpha)
    "hull": ((0.62, 0.64, 0.66), 0.55, 0.45, None, 0.0, 1.0),
    "hull_dark": ((0.16, 0.17, 0.19), 0.6, 0.5, None, 0.0, 1.0),
    "accent": ((1.0, 0.36, 0.16), 0.0, 0.4, (1.0, 0.36, 0.16), 2.5, 1.0),
    "radiator": ((0.30, 0.22, 0.18), 0.8, 0.35, None, 0.0, 1.0),
    "window": ((1.0, 0.85, 0.6), 0.0, 0.3, (1.0, 0.8, 0.55), 3.0, 1.0),
    "emitter": ((0.85, 0.95, 1.0), 0.0, 0.2, (0.6, 0.85, 1.0), 6.0, 1.0),
    "dest_sign": ((0.03, 0.04, 0.05), 0.0, 0.6, None, 0.0, 1.0),
    "nav_red": ((1.0, 0.1, 0.08), 0.0, 0.3, (1.0, 0.1, 0.08), 12.0, 1.0),
    "nav_green": ((0.1, 1.0, 0.25), 0.0, 0.3, (0.1, 1.0, 0.25), 12.0, 1.0),
    "nav_white": ((1.0, 1.0, 1.0), 0.0, 0.3, (1.0, 1.0, 1.0), 16.0, 1.0),
}


# ---------------------------------------------------------------- helpers

def make_material(name, spec):
    base, metal, rough, emit, strength, alpha = spec
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*base, 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    if emit:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    else:
        bsdf.inputs["Emission Strength"].default_value = 0.0
    bsdf.inputs["Alpha"].default_value = alpha
    mat.diffuse_color = (*base, alpha)
    return mat


def make_vortex_texture():
    """Greyscale swirl in polar layout: x = angle (wraps), y = 0 at the eye .. 1 at the rim."""
    w, h = 1024, 256
    u = (np.arange(w) / w)[None, :]
    v = ((np.arange(h) + 0.5) / h)[:, None]
    lv = np.log(v + 0.04)
    arms = 0.5 + 0.5 * np.cos(2 * np.pi * (4 * u - 1.1 * lv))
    fine = 0.5 + 0.5 * np.cos(2 * np.pi * (11 * u - 2.6 * lv) + 1.3)
    wisp = 0.5 + 0.5 * np.cos(2 * np.pi * (23 * u - 4.0 * lv) + 0.4 * np.sin(2 * np.pi * 3 * u))
    streak = arms ** 3 * 0.75 + fine ** 6 * 0.4 + wisp ** 10 * 0.25
    core = np.exp(-(v / 0.11) ** 2) * 1.3
    rim = np.exp(-((1 - v) / 0.05) ** 2) * 0.8
    val = core + streak * (0.25 + 0.75 * v) + rim
    val = np.clip(val, 0.0, 1.0) ** 1.8
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[..., 0] = rgba[..., 1] = rgba[..., 2] = val
    img = bpy.data.images.get("jump_gate_vortex")
    if img:
        bpy.data.images.remove(img)
    img = bpy.data.images.new("jump_gate_vortex", w, h, alpha=False)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = OUT_VORTEX_PNG
    img.file_format = "PNG"
    img.save()
    return img


def make_vortex_material(img):
    mat = bpy.data.materials.new("vortex")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.location = (-500, 100)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Base Color"].default_value = (0.0, 0.0, 0.0, 1.0)
    bsdf.inputs["Roughness"].default_value = 1.0
    bsdf.inputs["Emission Strength"].default_value = 3.0
    mat.use_backface_culling = False
    mat.diffuse_color = (0.8, 0.4, 0.2, 1.0)
    return mat


def polar(r, a_deg, y):
    a = math.radians(a_deg)
    return Vector((r * math.cos(a), y, r * math.sin(a)))


def frame(a_deg):
    """Right-handed basis at angle a: local x = radial out, y = gate axis, z = tangent."""
    a = math.radians(a_deg)
    u = Vector((math.cos(a), 0.0, math.sin(a)))
    y = Vector((0.0, 1.0, 0.0))
    t = Vector((-math.sin(a), 0.0, math.cos(a)))
    return Matrix((u, y, t)).transposed()


def side_point(c_deg, n_off, s, y):
    """Point on the side centred at c: n_off out from the centreline, s along it, y along the axis."""
    a = math.radians(c_deg)
    n = Vector((math.cos(a), 0.0, math.sin(a)))
    t = Vector((-math.sin(a), 0.0, math.cos(a)))
    return n * (A + n_off) + t * s + Vector((0.0, y, 0.0))


def hex_radius(apothem, a_deg):
    """Distance to a flat-top/bottom hexagon of the given apothem at angle a."""
    d = (a_deg % 60.0) - 30.0
    return apothem / math.cos(math.radians(d))


class Builder:
    def __init__(self, mat_names):
        self.bm = bmesh.new()
        self.mat_index = {n: i for i, n in enumerate(mat_names)}
        self.mat_names = mat_names

    def _tag(self, faces, mat):
        idx = self.mat_index[mat]
        for f in faces:
            f.material_index = idx

    def beam(self, profile, c_deg, s0, s1, mat, n_base=0.0):
        """Straight extrusion of a closed (dn, dy) profile along the side centred at c, from s0 to s1."""
        bm = self.bm
        r0 = [bm.verts.new(side_point(c_deg, n_base + dn, s0, dy)) for dn, dy in profile]
        r1 = [bm.verts.new(side_point(c_deg, n_base + dn, s1, dy)) for dn, dy in profile]
        m = len(profile)
        faces = [bm.faces.new((r0[j], r0[(j + 1) % m], r1[(j + 1) % m], r1[j])) for j in range(m)]
        faces.append(bm.faces.new(r0))
        faces.append(bm.faces.new(list(reversed(r1))))
        self._tag(faces, mat)
        return faces

    def box(self, center, size, mat, basis=None):
        m = Matrix.Translation(center) @ (basis or Matrix.Identity(3)).to_4x4() @ Matrix.Diagonal((*size, 1.0))
        verts = bmesh.ops.create_cube(self.bm, size=1.0, matrix=m)["verts"]
        faces = {f for v in verts for f in v.link_faces}
        self._tag(faces, mat)
        return faces

    def cylinder(self, center, radius1, radius2, depth, segs, mat, basis=None):
        m = Matrix.Translation(center) @ (basis or Matrix.Identity(3)).to_4x4()
        verts = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segs,
                                      radius1=radius1, radius2=radius2, depth=depth, matrix=m)["verts"]
        faces = {f for v in verts for f in v.link_faces}
        self._tag(faces, mat)
        return faces

    def sphere(self, center, radius, mat):
        verts = bmesh.ops.create_icosphere(self.bm, subdivisions=1, radius=radius,
                                           matrix=Matrix.Translation(center))["verts"]
        faces = {f for v in verts for f in v.link_faces}
        self._tag(faces, mat)
        return faces

    def to_object(self, name, collection, recalc=True):
        bm = self.bm
        if recalc:
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        for mn in self.mat_names:
            me.materials.append(bpy.data.materials[mn])
        ob = bpy.data.objects.new(name, me)
        collection.objects.link(ob)
        return ob


def planar_uv(ob, axis_u, axis_v, u_range, v_range):
    me = ob.data
    uv = me.uv_layers.new(name="UVMap")
    for loop in me.loops:
        co = me.vertices[loop.vertex_index].co
        u = (co.dot(axis_u) - u_range[0]) / (u_range[1] - u_range[0])
        v = (co.dot(axis_v) - v_range[0]) / (v_range[1] - v_range[0])
        uv.data[loop.index].uv = (u, v)


# Axis-along-Y rotation for cylinders (create_cone builds along Z).
ROT_AXIS_Y = Matrix.Rotation(math.radians(-90), 3, "X")
ROT_AXIS_X = Matrix.Rotation(math.radians(90), 3, "Y")


# ---------------------------------------------------------------- parts

def build_structure(col):
    rnd = random.Random(SEED)
    b = Builder(["hull", "hull_dark", "accent", "radiator", "window"])
    prof = [(W - CH, -D), (W, -D + CH), (W, D - CH), (W - CH, D),
            (-W + CH, D), (-W, D - CH), (-W, -D + CH), (-W + CH, -D)]
    s_end = HALF_SIDE - 6.0  # beams run into the corner nodes
    for c in SIDES:
        b.beam(prof, c, -s_end, s_end, "hull")
        # dark recessed band on the outer face
        b.beam([(W + 0.8, -6.0), (W + 0.8, 6.0), (W - 1.0, 6.0), (W - 1.0, -6.0)], c, -s_end + 14, s_end - 14,
               "hull_dark")
        # reinforcing collars wrapping the beam
        collar = [(W + 1.5, -D - 1.5), (W + 1.5, D + 1.5), (-W - 1.5, D + 1.5), (-W - 1.5, -D - 1.5)]
        for s in (-HALF_SIDE * 0.42, 0.0, HALF_SIDE * 0.42):
            b.beam(collar, c, s - 3.0, s + 3.0, "hull_dark")
        # twin light bars on the entry face, broken by the collars
        for dn in (-7.5, 7.5):
            for s0, s1 in ((-s_end + 16, -HALF_SIDE * 0.42 - 5), (-HALF_SIDE * 0.42 + 5, -5.0),
                           (5.0, HALF_SIDE * 0.42 - 5), (HALF_SIDE * 0.42 + 5, s_end - 16)):
                b.beam([(dn + 1.1, -D - 0.5), (dn + 1.1, -D + 0.3), (dn - 1.1, -D + 0.3), (dn - 1.1, -D - 0.5)],
                       c, s0, s1, "accent")
        # greebles on the outer face and the rear
        f = frame(c)
        for _ in range(5):
            s = rnd.uniform(-s_end + 10, s_end - 10)
            side = rnd.choice((-1, 1))
            b.box(side_point(c, W + 0.9, s, side * rnd.uniform(8.0, 12.0)),
                  (1.8, rnd.uniform(2.0, 4.0), rnd.uniform(5.0, 14.0)), rnd.choice(("hull", "hull_dark")), f)
        for _ in range(4):
            s = rnd.uniform(-s_end + 10, s_end - 10)
            b.box(side_point(c, rnd.uniform(-8.0, 8.0), s, D + 0.8),
                  (rnd.uniform(3.0, 7.0), 1.8, rnd.uniform(4.0, 12.0)), "hull_dark", f)
    # corner nodes: hexagonal drums along the gate axis, with a cap and an entry-face ring light
    for a in CORNERS:
        centre = polar(RC, a, 0.0)
        spin = Matrix.Rotation(math.radians(-a), 3, "Y")  # put a flat of the drum facing outward
        b.cylinder(centre, NODE_R, NODE_R, 2 * D + 10.0, 6, "hull_dark", spin @ ROT_AXIS_Y)
        b.cylinder(centre + Vector((0, -D - 6.5, 0)), NODE_R * 0.72, NODE_R * 0.55, 3.0, 6, "hull",
                   spin @ ROT_AXIS_Y)
        b.cylinder(centre + Vector((0, D + 6.0, 0)), NODE_R * 0.8, NODE_R * 0.6, 3.0, 6, "hull", spin @ ROT_AXIS_Y)
        b.box(polar(RC - NODE_R * 0.35, a, -D - 8.2), (6.0, 1.0, 14.0), "accent", frame(a))
        b.box(polar(RC + NODE_R + 3.0, a, 0.0), (8.0, 2 * D, 14.0), "hull", frame(a))
    # rear radiator clusters on the four slanted sides
    for c in (30.0, 150.0, 210.0, 330.0):
        f = frame(c)
        for s in (-24.0, -12.0, 0.0, 12.0, 24.0):
            b.box(side_point(c, W + 18.0, s, 7.0), (34.0, 18.0, 1.2), "radiator", f)
        b.box(side_point(c, W + 1.5, 0.0, 7.0), (3.0, 20.0, 56.0), "hull_dark", f)
    # top mast on the upper flat
    b.box(polar(A + W + 22.0, 90.0, 0.0), (44.0, 8.0, 8.0), "hull", frame(90.0))
    b.box(polar(A + W + 36.0, 90.0, 0.0), (2.0, 4.0, 36.0), "hull_dark", frame(90.0))
    b.box(polar(A + W + 8.0, 90.0, 0.0), (16.0, 20.0, 20.0), "hull_dark", frame(90.0))
    # hub under the lower flat
    hz = -(A + W) - 26.0
    b.box(Vector((0, 0, -(A + W) - 5.0)), (34.0, 30.0, 14.0), "hull_dark")         # pylon
    b.box(Vector((0, 0, hz)), (76.0, 46.0, 30.0), "hull")                         # main block
    b.box(Vector((0, 0, hz - 17.0)), (60.0, 38.0, 6.0), "hull_dark")              # belly plate
    b.box(Vector((0, 3.0, hz + 15.5)), (70.0, 36.0, 2.0), "hull_dark")            # roof deck
    for sx in (-1, 1):
        b.box(Vector((sx * 41.0, 0, hz)), (6.0, 40.0, 24.0), "hull_dark")         # end caps
        b.box(Vector((sx * 38.4, 0, hz + 4.0)), (0.6, 30.0, 2.2), "window")        # side windows
    b.box(Vector((0, -23.4, hz + 9.5)), (54.0, 0.8, 2.0), "window")               # front windows above sign
    b.box(Vector((0, -23.6, hz - 4.0)), (60.0, 1.2, 18.0), "hull_dark")           # sign bezel
    b.box(Vector((0, -24.6, hz + 5.6)), (60.0, 1.2, 1.2), "accent")
    b.box(Vector((0, -24.6, hz - 13.6)), (60.0, 1.2, 1.2), "accent")
    # habitation drum and dish on the rear
    b.cylinder(Vector((0, 8.0, hz - 26.0)), 9.0, 9.0, 96.0, 16, "hull", ROT_AXIS_X)
    for sx in (-1, 1):
        b.cylinder(Vector((sx * 49.0, 8.0, hz - 26.0)), 10.5, 10.5, 3.0, 16, "hull_dark", ROT_AXIS_X)
        b.box(Vector((sx * 30.0, 8.0, hz - 21.0)), (4.0, 4.0, 10.0), "hull_dark")
    b.cylinder(Vector((0, 32.0, hz + 2.0)), 2.0, 2.0, 16.0, 8, "hull_dark", ROT_AXIS_Y)
    b.cylinder(Vector((0, 42.0, hz + 2.0)), 3.0, 16.0, 5.0, 20, "hull", ROT_AXIS_Y)
    return b.to_object("Gate_Structure", col)


def build_emitters(col):
    b = Builder(["emitter"])
    half = A_EMIT * math.tan(math.pi / 6) - 4.0
    for c in SIDES:  # inner hex rim
        b.beam([(1.5, -3.0), (1.5, 3.0), (-1.5, 3.0), (-1.5, -3.0)], c, -half, half, "emitter",
               n_base=A_EMIT - A)
    for a in CORNERS:  # spikes from each corner node pointing at the eye
        f = frame(a)
        rot = f @ Matrix.Rotation(math.radians(-90), 3, "Y")
        r_out, r_in = RC - NODE_R * 0.8, A_VORTEX / math.cos(math.pi / 6) - 4.0
        b.cylinder(polar((r_out + r_in) / 2, a, 0.0), 7.0, 0.8, r_out - r_in, 6, "emitter", rot)
    return b.to_object("Gate_Emitters", col)


def build_vortex(col):
    bm = bmesh.new()
    steps, rings = 96, 28  # 96 = 16 per hex side, so the rim's corners land on vertices
    t_eye = 0.025
    grid = []
    for k in range(rings + 1):
        t = t_eye + (1.0 - t_eye) * k / rings
        row = []
        for j in range(steps + 1):  # +1: duplicate seam column for the polar UVs
            a = 360.0 * j / steps
            r = t * (A_VORTEX + (hex_radius(A_VORTEX, a) - A_VORTEX) * t ** 3)
            y = VORTEX_DEPTH * (1.0 - t) ** 2
            row.append(bm.verts.new(polar(r, a, y)))
        grid.append(row)
    eye = bm.verts.new(Vector((0.0, VORTEX_DEPTH * 1.02, 0.0)))
    uv_of = {}
    for k in range(rings):
        tk0 = k / rings
        tk1 = (k + 1) / rings
        for j in range(steps):
            f = bm.faces.new((grid[k][j], grid[k + 1][j], grid[k + 1][j + 1], grid[k][j + 1]))
            uv_of[f] = [(j / steps, tk0), (j / steps, tk1), ((j + 1) / steps, tk1), ((j + 1) / steps, tk0)]
    for j in range(steps):
        f = bm.faces.new((eye, grid[0][j], grid[0][j + 1]))
        uv_of[f] = [((j + 0.5) / steps, 0.0), (j / steps, 0.0), ((j + 1) / steps, 0.0)]
    # face the entry side (-Y): flip if the first quad points the wrong way
    bm.normal_update()
    first = next(iter(uv_of))
    if first.normal.y > 0:
        for f in list(uv_of):
            uvs = uv_of.pop(f)
            f.normal_flip()
            uv_of[f] = [uvs[0]] + list(reversed(uvs[1:]))
    uvl = bm.loops.layers.uv.new("UVMap")
    for f, uvs in uv_of.items():
        for loop, uv in zip(f.loops, uvs):
            loop[uvl].uv = uv
    for f in bm.faces:
        f.smooth = True
    me = bpy.data.meshes.new("Gate_Vortex")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(bpy.data.materials["vortex"])
    ob = bpy.data.objects.new("Gate_Vortex", me)
    col.objects.link(ob)
    return ob


def build_sign(col):
    hz = -(A + W) - 26.0
    w, h = 56.0, 15.0
    bm = bmesh.new()
    y = -24.3
    vs = [bm.verts.new(p) for p in (Vector((-w / 2, y, hz - 4.0 - h / 2)), Vector((w / 2, y, hz - 4.0 - h / 2)),
                                    Vector((w / 2, y, hz - 4.0 + h / 2)), Vector((-w / 2, y, hz - 4.0 + h / 2)))]
    bm.faces.new(vs)  # normal faces -Y (entry side)
    me = bpy.data.meshes.new("Gate_DestSign")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(bpy.data.materials["dest_sign"])
    ob = bpy.data.objects.new("Gate_DestSign", me)
    col.objects.link(ob)
    planar_uv(ob, Vector((1, 0, 0)), Vector((0, 0, 1)), (-w / 2, w / 2), (hz - 4.0 - h / 2, hz - 4.0 + h / 2))
    return ob


def build_navlights(col):
    b = Builder(["nav_red", "nav_green", "nav_white"])
    for a, mat in ((180.0, "nav_red"), (0.0, "nav_green")):  # port = Godot -X = Blender -X
        for dz in (-14.0, 0.0, 14.0):
            b.sphere(polar(RC + NODE_R + 1.5, a, -D - 2.0) + Vector((0, 0, dz)), 2.2, mat)
    b.sphere(polar(A + W + 56.0, 90.0, 0.0), 3.5, "nav_white")
    hz = -(A + W) - 26.0
    for sx in (-1, 1):
        b.sphere(Vector((sx * 44.5, 0, hz)), 1.8, "nav_white")
    return b.to_object("Gate_NavLights", col)


def build_collision(col):
    b = Builder(["hull"])
    for c in SIDES:
        b.beam([(W + 2, -D - 2), (W + 2, D + 2), (-W - 2, D + 2), (-W - 2, -D - 2)], c,
               -HALF_SIDE, HALF_SIDE, "hull")
    for a in CORNERS:
        b.box(polar(RC, a, 0.0), (2 * NODE_R, 2 * D + 10.0, 2 * NODE_R), "hull", frame(a))
    hz = -(A + W) - 26.0
    b.box(Vector((0, 0, hz - 4.0)), (88.0, 50.0, 46.0), "hull")
    b.box(Vector((0, 0, -(A + W) - 5.0)), (34.0, 30.0, 14.0), "hull")
    b.box(polar(A + W + 28.0, 90.0, 0.0), (56.0, 10.0, 10.0), "hull", frame(90.0))
    ob = b.to_object("Gate_Ring-colonly", col)
    ob.display_type = "WIRE"
    ob.hide_render = True
    return ob


# ---------------------------------------------------------------- preview set

def set_tint(rgb):
    """Preview only: recolour accent, emitter and vortex as the game would for a destination star."""
    for name, strength in (("accent", 2.5), ("emitter", 6.0)):
        mat = bpy.data.materials[name]
        bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        col = rgb if name != "emitter" else tuple(0.55 + 0.45 * c for c in rgb)
        bsdf.inputs["Base Color"].default_value = (*col, 1.0)
        bsdf.inputs["Emission Color"].default_value = (*col, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
        mat.diffuse_color = (*col, mat.diffuse_color[3])
    nt = bpy.data.materials["vortex"].node_tree
    mix = nt.nodes.get("PreviewTint")
    if mix is None:
        tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        mix = nt.nodes.new("ShaderNodeMix")
        mix.name = "PreviewTint"
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.location = (-250, 100)
        mix.inputs[0].default_value = 1.0
        ins = [i for i in mix.inputs if i.type == "RGBA"]
        nt.links.new(tex.outputs["Color"], ins[0])
        nt.links.new(next(o for o in mix.outputs if o.type == "RGBA"), bsdf.inputs["Emission Color"])
    ins = [i for i in mix.inputs if i.type == "RGBA"]
    ins[1].default_value = (*(0.04 + 0.96 * c for c in rgb), 1.0)


def build_preview(prev_col):
    scene = bpy.context.scene
    hz = -(A + W) - 26.0
    curve = bpy.data.curves.new("Preview_SignText", "FONT")
    curve.body = VARIANTS["wolf_359"]["label"]
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    curve.size = 8.0
    txt = bpy.data.objects.new("Preview_SignText", curve)
    txt.location = (0, -24.5, hz - 4.0)
    txt.rotation_euler = (math.radians(90), 0, 0)
    tm = bpy.data.materials.new("preview_sign_text")
    tm.use_nodes = True
    bsdf = next(n for n in tm.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Emission Color"].default_value = (1.0, 0.9, 0.8, 1.0)
    bsdf.inputs["Emission Strength"].default_value = 4.0
    curve.materials.append(tm)
    prev_col.objects.link(txt)
    if os.path.exists(HERO_SHIP):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=HERO_SHIP)
        new = [o for o in bpy.data.objects if o not in before]
        for o in new:
            for c in list(o.users_collection):
                c.objects.unlink(o)
            prev_col.objects.link(o)
        roots = [o for o in new if o.parent is None]
        for o in roots:
            o.location = (40.0, -200.0, -30.0)
            o.name = "Preview_HeroShip" if len(roots) == 1 else o.name
    world = bpy.data.worlds.get("GateSpace") or bpy.data.worlds.new("GateSpace")
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    tex = nt.nodes.new("ShaderNodeTexVoronoi")
    tex.inputs["Scale"].default_value = 400.0
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (1, 1, 1, 1)
    ramp.color_ramp.elements[1].position = 0.04
    ramp.color_ramp.elements[1].color = (0.0, 0.0, 0.004, 1)
    nt.links.new(tex.outputs["Distance"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])
    scene.world = world
    sun_data = bpy.data.lights.new("Preview_Sun", "SUN")
    sun_data.energy = 3.5
    sun = bpy.data.objects.new("Preview_Sun", sun_data)
    sun.rotation_euler = (math.radians(58), 0, math.radians(-38))
    prev_col.objects.link(sun)
    rim_data = bpy.data.lights.new("Preview_Rim", "SUN")
    rim_data.energy = 1.2
    rim_data.color = (0.6, 0.7, 1.0)
    rim = bpy.data.objects.new("Preview_Rim", rim_data)
    rim.rotation_euler = Vector((0.35, -0.85, -0.4)).to_track_quat("-Z", "Y").to_euler()
    prev_col.objects.link(rim)
    cam_data = bpy.data.cameras.new("Preview_Camera")
    cam_data.lens = 35
    cam_data.clip_end = 20000
    cam = bpy.data.objects.new("Preview_Camera", cam_data)
    cam.location = (-470.0, -720.0, -110.0)
    prev_col.objects.link(cam)
    target = Vector((-5, 0, -40))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    return txt


def main():
    scene = bpy.context.scene
    for ob in list(scene.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for c in list(scene.collection.children):
        bpy.data.collections.remove(c)
    bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    for m in [m for m in bpy.data.materials if m.users == 0 or m.name in MATS or m.name.startswith("vortex")]:
        bpy.data.materials.remove(m)
    for name, spec in MATS.items():
        make_material(name, spec)
    make_vortex_material(make_vortex_texture())

    gate_col = bpy.data.collections.new("JumpGate")
    prev_col = bpy.data.collections.new("Preview")
    scene.collection.children.link(gate_col)
    scene.collection.children.link(prev_col)

    root = bpy.data.objects.new("JumpGate", None)
    root.empty_display_type = "CIRCLE"
    root.empty_display_size = A
    gate_col.objects.link(root)

    parts = [build_structure(gate_col), build_emitters(gate_col), build_vortex(gate_col),
             build_sign(gate_col), build_navlights(gate_col), build_collision(gate_col)]
    for name, loc in (("Marker_Approach", (0, -900.0, 0)), ("Marker_Exit", (0, 500.0, 0))):
        m = bpy.data.objects.new(name, None)
        m.empty_display_type = "SINGLE_ARROW"
        m.empty_display_size = 40.0
        m.location = loc
        m.rotation_euler = (math.radians(90), 0, 0)
        gate_col.objects.link(m)
        parts.append(m)
    for p in parts:
        p.parent = root

    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        pass
    views = [i.identifier for i in bpy.types.ColorManagedViewSettings.bl_rna.properties["view_transform"].enum_items]
    if "Standard" in views:  # closer to Godot's default tonemap than AgX
        scene.view_settings.view_transform = "Standard"

    # export the gate only, before the preview tint touches the materials
    bpy.ops.object.select_all(action="DESELECT")
    for ob in gate_col.objects:
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=False, export_extras=True, export_lights=False, export_cameras=False)

    set_tint(VARIANTS["wolf_359"]["tint"])
    build_preview(prev_col)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)

    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in gate_col.objects
               if o.type == "MESH" and not o.name.endswith("-colonly"))
    print(f"jump gate built: {tris} triangles (visual), glb -> {OUT_GLB}")


if __name__ == "__main__":
    main()
