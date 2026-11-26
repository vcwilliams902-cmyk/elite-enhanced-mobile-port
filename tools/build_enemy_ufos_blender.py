"""
Build 3 pop-fiction enemy UFO ships (complementing assets/models/saucer.glb):
  1. assets/models/ships/ufo_triangle.glb  (~28m TR-3B Black Triangle stealth interceptor)
  2. assets/models/ships/ufo_cigar.glb     (~42m Cigar / Tic-Tac heavy gunship)
  3. assets/models/ships/ufo_bell.glb      (~18m Adamski / Haunebu Bell scout)

Convention (matches saucer.glb):
  - Nose forward = Blender +Y (exports to Godot -Z)
  - Dorsal up    = Blender +Z (exports to Godot +Y)
  - Metres scale, centered at origin
  - Markers: Marker_MuzzleL, Marker_MuzzleR, Marker_Center
  - Collision: <Name>-colonly
"""

import math
import os
import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_DIR = os.path.join(PROJECT_DIR, "assets/models/ships")
os.makedirs(OUT_DIR, exist_ok=True)

MAT_SPECS = {
    "obsidian":     ((0.06, 0.07, 0.09), 0.55, 0.34, None, 0.0),
    "obsidian_rib": ((0.14, 0.16, 0.20), 0.60, 0.42, None, 0.0),
    "chrome":       ((0.82, 0.85, 0.90), 0.72, 0.24, None, 0.0),
    "gunmetal":     ((0.28, 0.31, 0.36), 0.62, 0.38, None, 0.0),
    "brass_dark":   ((0.42, 0.38, 0.30), 0.65, 0.36, None, 0.0),
    "glow_red":     ((1.00, 0.14, 0.10), 0.0,  0.20, (1.00, 0.14, 0.10), 8.0),
    "glow_orb":     ((1.00, 0.92, 0.74), 0.0,  0.18, (1.00, 0.90, 0.68), 7.0),
    "glow_amber":   ((1.00, 0.60, 0.12), 0.0,  0.22, (1.00, 0.60, 0.12), 6.5),
    "glow_teal":    ((0.18, 0.96, 0.76), 0.0,  0.20, (0.18, 0.96, 0.76), 7.5),
}


def get_mat(name):
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    base, metal, rough, emit, strength = MAT_SPECS[name]
    mat = bpy.data.materials.new(name)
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
    mat.diffuse_color = (*base, 1.0)
    return mat


class UfoBuilder:
    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []

    def mat_idx(self, mat_name):
        if mat_name not in self.mats:
            self.mats.append(mat_name)
        return self.mats.index(mat_name)

    def add_sphere(self, center, radius, segs, rings, mat_name, scale=(1.0, 1.0, 1.0)):
        mi = self.mat_idx(mat_name)
        m = Matrix.Translation(center) @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=radius, matrix=m)
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    def add_box(self, center, size, mat_name, rot_euler=(0.0, 0.0, 0.0)):
        mi = self.mat_idx(mat_name)
        r = (
            Matrix.Rotation(rot_euler[2], 4, 'Z')
            @ Matrix.Rotation(rot_euler[1], 4, 'Y')
            @ Matrix.Rotation(rot_euler[0], 4, 'X')
        )
        m = Matrix.Translation(center) @ r @ Matrix.Diagonal((*size, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=m)
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    def add_cylinder(self, center, r1, r2, depth, segs, mat_name, axis='Z'):
        mi = self.mat_idx(mat_name)
        if axis == 'Y':
            rot = Matrix.Rotation(math.pi * 0.5, 4, 'X')
        elif axis == 'X':
            rot = Matrix.Rotation(math.pi * 0.5, 4, 'Y')
        else:
            rot = Matrix.Identity(4)
        m = Matrix.Translation(center) @ rot
        res = bmesh.ops.create_cone(
            self.bm, cap_ends=True, cap_tris=False, segments=segs,
            radius1=r1, radius2=r2, depth=depth, matrix=m
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    def add_lathe(self, profile_rz, segs, mat_name, axis='Z', y_scale=1.0):
        """Revolve list of (radius, height) points around Z or Y axis."""
        mi = self.mat_idx(mat_name)
        rings = []
        for r, h in profile_rz:
            ring = []
            for i in range(segs):
                a = 2.0 * math.pi * i / segs
                if axis == 'Z':
                    p = Vector((math.cos(a) * r, math.sin(a) * r * y_scale, h))
                else:
                    p = Vector((math.cos(a) * r, h, math.sin(a) * r))
                ring.append(self.bm.verts.new(p))
            rings.append(ring)
        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for j in range(segs):
                jn = (j + 1) % segs
                try:
                    f = self.bm.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
                    f.material_index = mi
                except ValueError:
                    pass
        # Cap ends
        try:
            f0 = self.bm.faces.new(list(reversed(rings[0])))
            f0.material_index = mi
        except ValueError:
            pass
        try:
            f1 = self.bm.faces.new(rings[-1])
            f1.material_index = mi
        except ValueError:
            pass

    def finish(self, root_parent):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(self.name + "_Mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mname in self.mats:
            mesh.materials.append(get_mat(mname))
        obj = bpy.data.objects.new(self.name + "_Hull", mesh)
        obj.parent = root_parent
        bpy.context.scene.collection.objects.link(obj)
        return obj


def add_marker(name, pos, parent):
    em = bpy.data.objects.new(name, None)
    em.empty_display_type = 'PLAIN_AXES'
    em.empty_display_size = 1.0
    em.location = pos
    em.parent = parent
    bpy.context.scene.collection.objects.link(em)
    return em


def add_col_box(name, size, center, parent):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0)))
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.parent = parent
    obj.display_type = 'WIRE'
    bpy.context.scene.collection.objects.link(obj)
    return obj


def build_ufo_triangle(x_offset=0.0):
    """~28m TR-3B Black Triangle: obsidian stealth delta, 3 corner orbs, crimson ventral core."""
    root = bpy.data.objects.new("UfoTriangle", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    ub = UfoBuilder("UfoTriangle")
    # 3-corner beveled delta prism: nose at +15, rear corners at (-14, -9.5) and (+14, -9.5)
    corners_outer = [
        Vector((  0.0,  15.0, 0.0)),
        Vector((-14.0,  -9.5, 0.0)),
        Vector(( 14.0,  -9.5, 0.0)),
    ]
    mi_obs = ub.mat_idx("obsidian")
    mi_rib = ub.mat_idx("obsidian_rib")

    def tri_ring(scale, z):
        return [ub.bm.verts.new(Vector((c.x * scale, c.y * scale, z))) for c in corners_outer]

    r_bot_in  = tri_ring(0.68, -1.1)
    r_bot_out = tri_ring(0.96, -0.45)
    r_mid     = tri_ring(1.00,  0.0)
    r_top_out = tri_ring(0.92,  0.55)
    r_top_in  = tri_ring(0.55,  1.45)
    rings = [r_bot_in, r_bot_out, r_mid, r_top_out, r_top_in]

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for j in range(3):
            jn = (j + 1) % 3
            f = ub.bm.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
            f.material_index = mi_rib if i == 1 or i == 2 else mi_obs
    f_bot = ub.bm.faces.new(list(reversed(r_bot_in)))
    f_bot.material_index = mi_obs
    f_top = ub.bm.faces.new(r_top_in)
    f_top.material_index = mi_obs

    # Dorsal stealth spine & raised sensor cap
    ub.add_box((0.0, 1.0, 1.55), (2.4, 11.5, 0.7), "obsidian_rib")
    ub.add_cylinder((0.0, -0.5, 1.85), 2.2, 1.4, 0.6, 6, "obsidian")
    ub.add_cylinder((0.0, -0.5, 2.20), 0.7, 0.7, 0.2, 12, "glow_red")

    # 3 glowing corner field orbs (ventral & edge-visible)
    for c in corners_outer:
        p = Vector((c.x * 0.76, c.y * 0.76, -0.65))
        ub.add_cylinder((p.x, p.y, -0.4), 1.65, 1.45, 0.5, 12, "obsidian_rib", 'Z')
        ub.add_sphere(p, 1.15, 14, 10, "glow_orb")

    # Central crimson gravitic core (ventral)
    ub.add_cylinder((0.0, -0.5, -1.1), 3.4, 2.8, 0.55, 16, "obsidian_rib", 'Z')
    ub.add_sphere((0.0, -0.5, -1.35), 2.1, 16, 10, "glow_red", scale=(1.0, 1.0, 0.55))

    # Recessed twin forward laser slits
    for sx in (-3.2, 3.2):
        ub.add_box((sx, 7.8, 0.0), (0.8, 2.2, 0.45), "glow_red")

    ub.finish(root)
    add_marker("Marker_MuzzleL", (-3.2, 9.2, 0.0), root)
    add_marker("Marker_MuzzleR", ( 3.2, 9.2, 0.0), root)
    add_marker("Marker_Center",  (0.0, 0.0, 0.0), root)
    add_col_box("UfoTriangle-colonly", (28.0, 25.0, 4.0), (0.0, 2.5, 0.0), root)
    return root


def build_ufo_cigar(x_offset=0.0):
    """~42m Cigar / Tic-Tac Gunship: seamless metallic lozenge, glowing porthole belt, turret blisters."""
    root = bpy.data.objects.new("UfoCigar", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    ub = UfoBuilder("UfoCigar")
    # Smooth lozenge along +Y (-21 to +21), radius ~5.2m
    prof = [
        (0.6, -21.0),
        (2.8, -19.5),
        (4.5, -16.5),
        (5.2, -11.0),
        (5.4,   0.0),
        (5.2,  11.0),
        (4.5,  16.5),
        (2.8,  19.5),
        (0.6,  21.0),
    ]
    ub.add_lathe(prof, 24, "chrome", axis='Y')

    # Dark recessed equatorial sensor ribs & glowing porthole strips along both flanks
    for sx in (-1.0, 1.0):
        ub.add_box((sx * 5.25, 0.0, 0.0), (0.45, 28.0, 1.35), "gunmetal")
        for py in range(-12, 13, 3):
            ub.add_box((sx * 5.48, float(py), 0.0), (0.22, 1.35, 0.48), "glow_amber")

    # End-cap crimson field rings
    for sy in (-17.8, 17.8):
        ub.add_cylinder((0.0, sy, 0.0), 3.9, 3.9, 0.85, 20, "gunmetal", 'Y')
        ub.add_cylinder((0.0, sy, 0.0), 4.08, 4.08, 0.32, 20, "glow_red", 'Y')

    # Dorsal & ventral recessed turret blisters
    for sz in (-1.0, 1.0):
        for py in (-7.0, 7.0):
            ub.add_cylinder((0.0, py, sz * 5.2), 2.1, 1.5, 1.1, 12, "gunmetal", 'Z')
            ub.add_sphere((0.0, py, sz * 5.75), 0.85, 12, 8, "glow_red")

    ub.finish(root)
    add_marker("Marker_MuzzleL", (-4.8, 14.0, 0.0), root)
    add_marker("Marker_MuzzleR", ( 4.8, 14.0, 0.0), root)
    add_marker("Marker_Center",  (0.0, 0.0, 0.0), root)
    add_col_box("UfoCigar-colonly", (11.5, 42.0, 12.0), (0.0, 0.0, 0.0), root)
    return root


def build_ufo_bell(x_offset=0.0):
    """~18m Adamski / Haunebu Bell Scout: tall bell dome, flared rim, 3 underside spheres, teal emitter."""
    root = bpy.data.objects.new("UfoBell", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    ub = UfoBuilder("UfoBell")
    # Classic bell / Adamski dome profile revolved around Z
    prof = [
        (4.2, -2.4),
        (8.8, -1.6),
        (9.2, -0.7),
        (7.4,  0.4),
        (5.6,  1.2),
        (4.8,  3.2),
        (3.6,  5.0),
        (1.6,  6.1),
        (0.2,  6.4),
    ]
    ub.add_lathe(prof, 24, "brass_dark", axis='Z')

    # Dark collar band with 8 glowing teal portholes around the bell crown
    ub.add_cylinder((0.0, 0.0, 2.5), 5.25, 4.95, 1.25, 24, "gunmetal", 'Z')
    for i in range(8):
        a = 2.0 * math.pi * i / 8.0
        ub.add_sphere((math.cos(a) * 5.1, math.sin(a) * 5.1, 2.5), 0.55, 10, 8, "glow_teal")

    # Top antenna spire + beacon
    ub.add_cylinder((0.0, 0.0, 7.2), 0.35, 0.12, 1.8, 8, "gunmetal", 'Z')
    ub.add_sphere((0.0, 0.0, 8.2), 0.45, 10, 8, "glow_teal")

    # 3 classic Adamski suspended underside spheres
    for i in range(3):
        a = math.pi / 2.0 + i * (2.0 * math.pi / 3.0)
        ub.add_sphere((math.cos(a) * 5.4, math.sin(a) * 5.4, -3.1), 1.95, 14, 10, "chrome")

    # Central teal gravitic emitter
    ub.add_cylinder((0.0, 0.0, -2.6), 2.5, 1.8, 0.6, 16, "gunmetal", 'Z')
    ub.add_sphere((0.0, 0.0, -2.95), 1.5, 14, 10, "glow_teal", scale=(1.0, 1.0, 0.5))

    ub.finish(root)
    add_marker("Marker_MuzzleL", (-3.5, 8.8, -1.0), root)
    add_marker("Marker_MuzzleR", ( 3.5, 8.8, -1.0), root)
    add_marker("Marker_Center",  (0.0, 0.0, 1.0), root)
    add_col_box("UfoBell-colonly", (18.5, 18.5, 12.0), (0.0, 0.0, 1.5), root)
    return root


def export_ship(root, filename):
    saved_loc = root.location.copy()
    root.location = (0.0, 0.0, 0.0)
    bpy.ops.object.select_all(action='DESELECT')
    objs = [root] + list(root.children_recursive)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = root
    out_path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format='GLB',
        use_selection=True,
        export_yup=True,
        export_apply=True,
    )
    root.location = saved_loc
    print("Exported:", out_path)


def main():
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)

    sun_d = bpy.data.lights.new("Sun", type='SUN')
    sun_d.energy = 3.2
    sun = bpy.data.objects.new("Sun", sun_d)
    sun.rotation_euler = (0.65, 0.3, 0.75)
    bpy.context.scene.collection.objects.link(sun)

    fill_d = bpy.data.lights.new("Fill", type='SUN')
    fill_d.energy = 1.2
    fill_d.color = (0.65, 0.85, 1.0)
    fill = bpy.data.objects.new("Fill", fill_d)
    fill.rotation_euler = (-0.8, -0.4, -2.0)
    bpy.context.scene.collection.objects.link(fill)

    tri = build_ufo_triangle(x_offset=-30.0)
    cigar = build_ufo_cigar(x_offset=0.0)
    bell = build_ufo_bell(x_offset=28.0)

    export_ship(tri, "ufo_triangle.glb")
    export_ship(cigar, "ufo_cigar.glb")
    export_ship(bell, "ufo_bell.glb")

    blend_path = os.path.join(OUT_DIR, "enemy_ufos.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print("Saved blend:", blend_path)


if __name__ == "__main__":
    main()
