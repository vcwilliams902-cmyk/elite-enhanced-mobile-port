"""
Build the classic flying saucer (the enemy faction's ship) and export:
  - assets/models/saucer.blend   (a copy of the scene: the saucer, with the hero ship's size in mind)
  - assets/models/saucer.glb     (saucer only)

Shape: the 1950s-70s Japanese tokusatsu / anime saucer. A smooth lens-shaped hull with a glass dome on top and a
dark rim band of glowing portholes, a red accent stripe, concentric belly rings, a red emitter cup under the
middle and three ball-footed landing pods. Two short cannons sit on the front of the rim. It is 24.7 m across
and 6.6 m tall, a little smaller than the hero ship (26 x 35 x 26 m), so it reads as a quick fighter.

Run inside Blender (MCP or `blender -b -P tools/build_saucer_blender.py`).

Coordinates: Blender (x, y, z) = Godot (x, z, -y) once exported with +Y up. The saucer's front is Blender +Y, so
Godot -Z, like the hero ship. Metres.

Node names (glTF):
  Saucer                root
    Saucer_Hull         "hull", "hull_dark", "accent" slots: lens, belly rings, vents, landing pods, cannon housings
    Saucer_Rim          "hull_dark", "light" slots: the band and its 32 portholes. Spin this about Godot Y.
    Saucer_Dome         "glass" slot, and "hull_dark" for its frame; "light" for the antenna bead
    Saucer_Emitter      "emitter" slot: the red cup under the middle (pulse it when the saucer fires or dies)
    Saucer-colonly      convex-ish collision lens
    Marker_MuzzleL/R    where shots leave
    Marker_Dome         the middle of the dome, for the pilot's eye or a lock-on reticle
"""

import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_BLEND = os.path.join(PROJECT_DIR, "assets/models/saucer.blend")
OUT_GLB = os.path.join(PROJECT_DIR, "assets/models/saucer.glb")

SEGS = 48                 # steps round the hull
PORTHOLES = 32
CANNON_X = 2.4           # cannons sit either side of the nose, on the rim
CANNON_Y = 12.1
BARREL_LEN = 3.2

# (base, metallic, roughness, emission, strength, alpha)
MATS = {
    "hull": ((0.70, 0.74, 0.80), 0.55, 0.42, None, 0.0, 1.0),
    "hull_dark": ((0.08, 0.09, 0.12), 0.35, 0.55, None, 0.0, 1.0),
    "accent": ((0.78, 0.10, 0.06), 0.2, 0.5, None, 0.0, 1.0),
    "light": ((1.0, 0.62, 0.15), 0.0, 0.4, (1.0, 0.58, 0.12), 6.0, 1.0),
    "emitter": ((0.9, 0.08, 0.04), 0.0, 0.3, (1.0, 0.10, 0.04), 8.0, 1.0),
    "glass": ((0.28, 0.85, 0.78), 0.0, 0.08, (0.2, 0.9, 0.8), 0.6, 0.5),
}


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
    if alpha < 1.0:
        try:
            mat.surface_render_method = "BLENDED"
        except (AttributeError, TypeError):
            mat.blend_method = "BLEND"
    return mat


class Builder:
    """One bmesh with a list of material names; faces are tagged as they are made."""

    def __init__(self, mat_names):
        self.bm = bmesh.new()
        self.mats = list(mat_names)

    def _tag(self, faces, mat):
        i = self.mats.index(mat)
        for f in faces:
            f.material_index = i

    def revolve(self, profile, mat, closed=False, segs=SEGS, z_off=0.0):
        """Spin a (radius, height) profile about the vertical axis. closed joins the last point to the first."""
        rings = []
        for r, z in profile:
            ring = []
            for s in range(segs):
                a = 2.0 * math.pi * s / segs
                ring.append(self.bm.verts.new((r * math.cos(a), r * math.sin(a), z + z_off)))
            rings.append(ring)
        faces = []
        pairs = len(profile) if closed else len(profile) - 1
        for k in range(pairs):
            a, b = rings[k], rings[(k + 1) % len(profile)]
            for s in range(segs):
                t = (s + 1) % segs
                quad = [a[s], a[t], b[t], b[s]]
                if len(set(quad)) < 3:
                    continue
                try:
                    faces.append(self.bm.faces.new(self._dedupe(quad)))
                except ValueError:
                    pass
        self._tag(faces, mat)
        return rings

    @staticmethod
    def _dedupe(quad):
        out = []
        for v in quad:
            if v not in out:
                out.append(v)
        return out

    def cap(self, ring, mat, flip=False):
        face = self.bm.faces.new(list(reversed(ring)) if flip else ring)
        self._tag([face], mat)

    def box(self, center, size, mat, rot_z=0.0, tilt=0.0):
        m = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = m["verts"]
        bmesh.ops.scale(self.bm, vec=Vector(size), verts=verts)
        bmesh.ops.rotate(self.bm, cent=(0, 0, 0), matrix=Matrix.Rotation(tilt, 3, "X"), verts=verts)
        bmesh.ops.rotate(self.bm, cent=(0, 0, 0), matrix=Matrix.Rotation(rot_z, 3, "Z"), verts=verts)
        bmesh.ops.translate(self.bm, vec=Vector(center), verts=verts)
        self._tag({f for v in verts for f in v.link_faces}, mat)

    def sphere(self, center, radius, mat, scale=(1, 1, 1), segs=16, rings=10, top_only=False):
        m = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=radius)
        verts = m["verts"]
        bmesh.ops.scale(self.bm, vec=Vector(scale), verts=verts)
        bmesh.ops.translate(self.bm, vec=Vector(center), verts=verts)
        if top_only:
            below = [v for v in verts if v.co.z < center[2] - 1e-4]
            bmesh.ops.delete(self.bm, geom=below, context="VERTS")
            verts = [v for v in verts if v.is_valid]
        self._tag({f for v in verts for f in v.link_faces}, mat)

    def cylinder(self, center, radius, depth, mat, axis="Z", segs=12):
        m = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=radius, radius2=radius, depth=depth)
        verts = m["verts"]
        if axis == "Y":
            bmesh.ops.rotate(self.bm, cent=(0, 0, 0), matrix=Matrix.Rotation(math.pi / 2, 3, "X"), verts=verts)
        bmesh.ops.translate(self.bm, vec=Vector(center), verts=verts)
        self._tag({f for v in verts for f in v.link_faces}, mat)

    def to_object(self, name, collection, smooth=True, sharp_deg=50.0):
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-4)
        for e in bm.edges:
            if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(sharp_deg):
                e.smooth = False
        for f in bm.faces:
            f.smooth = smooth
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        for m in self.mats:
            mesh.materials.append(bpy.data.materials[m])
        ob = bpy.data.objects.new(name, mesh)
        collection.objects.link(ob)
        return ob


def build_hull(col):
    b = Builder(["hull", "hull_dark", "accent"])
    # the lens, belly to top. Flat belly in the middle, a step out to the belly ring, the rim, then the crown.
    lens = [(0.0, -1.0), (2.0, -1.0), (3.0, -0.75), (6.0, -1.15), (9.0, -1.3), (11.0, -0.95), (11.9, -0.4),
            (12.0, 0.0), (11.9, 0.4), (10.5, 0.95), (8.0, 1.5), (5.0, 1.95), (3.3, 2.15), (0.0, 2.15)]
    rings = b.revolve(lens, "hull")
    b.cap(rings[0], "hull", flip=True)
    b.cap(rings[-1], "hull")
    # belly ring grooves and the red stripe round the crown
    b.revolve([(4.7, -1.05), (5.0, -1.2), (5.3, -1.05)], "hull_dark")
    b.revolve([(7.7, -1.25), (8.0, -1.42), (8.3, -1.25)], "hull_dark")
    b.revolve([(9.9, 1.02), (10.1, 1.17), (10.5, 1.12), (10.9, 0.86), (10.9, 0.8), (10.5, 1.0), (10.1, 1.06)], "accent", closed=True)
    # twelve vents on the crown
    for i in range(12):
        a = 2.0 * math.pi * (i + 0.5) / 12
        r = 7.6
        z = 1.68
        b.box((r * math.cos(a), r * math.sin(a), z), (1.5, 0.34, 0.14), "hull_dark", rot_z=a + math.pi / 2, tilt=0.0)
    # three landing pods, one at the back and two forward
    for deg in (270.0, 30.0, 150.0):
        a = math.radians(deg)
        x, y = 8.3 * math.cos(a), 8.3 * math.sin(a)
        b.cylinder((x, y, -1.55), 0.18, 0.9, "hull_dark", segs=8)
        b.sphere((x, y, -2.05), 0.62, "hull_dark", segs=14, rings=8)
    # the two cannon housings and barrels on the front of the rim
    for sx in (-1.0, 1.0):
        x, y = CANNON_X * sx, CANNON_Y
        b.sphere((x, y, -0.15), 0.85, "hull_dark", scale=(1, 1.2, 0.85), segs=14, rings=8)
        b.cylinder((x, y + BARREL_LEN / 2, -0.15), 0.3, BARREL_LEN, "hull_dark", axis="Y", segs=10)
        b.cylinder((x, y + BARREL_LEN, -0.15), 0.36, 0.35, "accent", axis="Y", segs=10)
    return b.to_object("Saucer_Hull", col)


def build_rim(col):
    b = Builder(["hull_dark", "light"])
    b.revolve([(11.45, -0.55), (12.3, -0.40), (12.45, 0.0), (12.3, 0.40), (11.45, 0.55)], "hull_dark", closed=True)
    for i in range(PORTHOLES):
        a = 2.0 * math.pi * (i + 0.5) / PORTHOLES
        r = 12.42
        b.box((r * math.cos(a), r * math.sin(a), 0.0), (0.22, 0.95, 0.36), "light", rot_z=a)
    return b.to_object("Saucer_Rim", col)


def build_dome(col):
    glass = Builder(["glass", "hull_dark", "light"])
    glass.sphere((0.0, 0.0, 2.15), 1.0, "glass", scale=(3.0, 3.0, 2.4), segs=24, rings=12, top_only=True)
    glass.revolve([(2.95, 2.05), (3.25, 2.2), (3.2, 2.45), (2.9, 2.5)], "hull_dark", closed=True, segs=24)
    glass.cylinder((0.0, 0.0, 4.75), 0.05, 0.5, "hull_dark", segs=6)
    glass.sphere((0.0, 0.0, 5.05), 0.14, "light", segs=8, rings=6)
    return glass.to_object("Saucer_Dome", col)


def build_emitter(col):
    b = Builder(["emitter", "hull_dark"])
    ring = b.revolve([(2.3, -1.0), (2.0, -1.55), (1.1, -1.9), (0.0, -1.98)], "emitter")
    b.cap(ring[0], "emitter", flip=True)
    b.revolve([(2.4, -0.98), (2.55, -1.1), (2.4, -1.22)], "hull_dark", segs=SEGS)
    return b.to_object("Saucer_Emitter", col)


def build_collision(col):
    b = Builder(["hull"])
    lens = [(0.0, -1.0), (6.0, -1.15), (11.0, -0.95), (12.4, 0.0), (10.5, 0.95), (5.0, 1.95), (0.0, 2.2)]
    rings = b.revolve(lens, "hull", segs=16)
    b.cap(rings[0], "hull", flip=True)
    b.cap(rings[-1], "hull")
    ob = b.to_object("Saucer-colonly", col, smooth=False)
    return ob


def empty(name, loc, col, parent):
    e = bpy.data.objects.new(name, None)
    e.empty_display_type = "ARROWS"
    e.empty_display_size = 0.8
    e.location = loc
    col.objects.link(e)
    e.parent = parent
    return e


def main():
    for name, spec in MATS.items():
        make_material(name, spec)
    col = bpy.data.collections.get("Saucer") or bpy.data.collections.new("Saucer")
    if col.name not in bpy.context.scene.collection.children:
        bpy.context.scene.collection.children.link(col)
    for ob in list(col.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for me in list(bpy.data.meshes):
        if me.name.startswith("Saucer") and me.users == 0:
            bpy.data.meshes.remove(me)

    root = bpy.data.objects.new("Saucer", None)
    root.empty_display_type = "PLAIN_AXES"
    col.objects.link(root)
    parts = [build_hull(col), build_rim(col), build_dome(col), build_emitter(col), build_collision(col)]
    for p in parts:
        p.parent = root
    tip_y = CANNON_Y + BARREL_LEN + 0.2
    empty("Marker_MuzzleL", (-CANNON_X, tip_y, -0.15), col, root)
    empty("Marker_MuzzleR", (CANNON_X, tip_y, -0.15), col, root)
    empty("Marker_Dome", (0.0, 0.0, 3.0), col, root)

    sel = [root] + [o for o in col.objects if o is not root]
    bpy.ops.object.select_all(action="DESELECT")
    for o in sel:
        o.select_set(True)
    bpy.context.view_layer.objects.active = root
    bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=False, export_extras=True, export_lights=False, export_cameras=False)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND, copy=True)
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in parts if o.name != "Saucer-colonly")
    print(f"saucer built: {tris} triangles (visual), glb -> {OUT_GLB}")


if __name__ == "__main__":
    main()
