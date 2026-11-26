"""
Build 3 Human Alcubierre-Ring NPC ships matching hero_ship.glb's faceted PS2 aesthetic
(silver-white hull, cobalt/amber/violet faction trims, glowing cyan Alcubierre warp rings, NO nacelles):
  1. assets/models/ships/ship_terran_cutter.glb      (~24m Coalition Patrol Cutter)
  2. assets/models/ships/ship_freeport_freighter.glb (~52m Bulk Ring-Freighter)
  3. assets/models/ships/ship_erani_courier.glb      (~28m Erani Needle Courier)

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

# Material library matching HeroShip palette + faction trims
MAT_SPECS = {
    "hull_silver": ((0.78, 0.81, 0.86), 0.35, 0.42, None, 0.0, 1.0),
    "hull_pearl":  ((0.86, 0.86, 0.92), 0.30, 0.36, None, 0.0, 1.0),
    "hull_dark":   ((0.14, 0.16, 0.21), 0.45, 0.50, None, 0.0, 1.0),
    "trim_cobalt": ((0.18, 0.42, 0.82), 0.30, 0.40, None, 0.0, 1.0),
    "trim_amber":  ((0.88, 0.56, 0.14), 0.25, 0.45, None, 0.0, 1.0),
    "trim_violet": ((0.46, 0.26, 0.78), 0.35, 0.38, None, 0.0, 1.0),
    "crate_rust":  ((0.68, 0.34, 0.18), 0.20, 0.55, None, 0.0, 1.0),
    "crate_teal":  ((0.16, 0.48, 0.52), 0.20, 0.52, None, 0.0, 1.0),
    "ring_cyan":   ((0.20, 0.88, 1.00), 0.0,  0.25, (0.20, 0.90, 1.00), 5.5, 1.0),
    "ring_violet": ((0.65, 0.40, 1.00), 0.0,  0.25, (0.65, 0.40, 1.00), 5.5, 1.0),
    "engine_glow": ((0.35, 0.92, 1.00), 0.0,  0.20, (0.35, 0.92, 1.00), 7.0, 1.0),
    "amber_glow":  ((1.00, 0.66, 0.18), 0.0,  0.25, (1.00, 0.66, 0.18), 4.5, 1.0),
    "canopy":      ((0.18, 0.52, 0.68), 0.10, 0.12, (0.14, 0.42, 0.58), 0.8, 1.0),
}


def get_mat(name):
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    base, metal, rough, emit, strength, alpha = MAT_SPECS[name]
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
    mat.diffuse_color = (*base, alpha)
    return mat


class ShipBuilder:
    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []

    def mat_idx(self, mat_name):
        if mat_name not in self.mats:
            self.mats.append(mat_name)
        return self.mats.index(mat_name)

    def add_box(self, center, size, mat_name, rot_euler=(0.0, 0.0, 0.0)):
        mi = self.mat_idx(mat_name)
        m = Matrix.Translation(center) @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
        if rot_euler != (0.0, 0.0, 0.0):
            r = (
                Matrix.Rotation(rot_euler[2], 4, 'Z')
                @ Matrix.Rotation(rot_euler[1], 4, 'Y')
                @ Matrix.Rotation(rot_euler[0], 4, 'X')
            )
            m = Matrix.Translation(center) @ r @ Matrix.Diagonal((size[0], size[1], size[2], 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=m)
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    def add_loft(self, rings, mat_name, cap_start=True, cap_end=True):
        """rings: list of list of Vector (same length per ring)."""
        mi = self.mat_idx(mat_name)
        v_rings = [[self.bm.verts.new(p) for p in r] for r in rings]
        n = len(v_rings[0])
        for i in range(len(v_rings) - 1):
            r0, r1 = v_rings[i], v_rings[i + 1]
            for j in range(n):
                jn = (j + 1) % n
                try:
                    f = self.bm.faces.new((r0[j], r0[jn], r1[jn], r1[j]))
                    f.material_index = mi
                except ValueError:
                    pass
        if cap_start and n >= 3:
            try:
                f = self.bm.faces.new(list(reversed(v_rings[0])))
                f.material_index = mi
            except ValueError:
                pass
        if cap_end and n >= 3:
            try:
                f = self.bm.faces.new(v_rings[-1])
                f.material_index = mi
            except ValueError:
                pass

    def add_alcubierre_ring(self, y_pos, radius, tube_r, thickness_y, segs, outer_mat, emit_mat, tilt_x=0.0):
        """Build an Alcubierre warp ring in the XZ plane at y_pos with inner glowing emitter strip."""
        rot = Matrix.Rotation(tilt_x, 4, 'X')
        # Outer structural torus ring (4-sided rectangular cross-section for crisp PS2 look)
        profile_outer = [
            (radius + tube_r, -thickness_y * 0.5),
            (radius + tube_r,  thickness_y * 0.5),
            (radius - tube_r * 0.4, thickness_y * 0.5),
            (radius - tube_r * 0.4, -thickness_y * 0.5),
        ]
        # Inner glowing emitter strip
        profile_emit = [
            (radius - tube_r * 0.35, -thickness_y * 0.34),
            (radius - tube_r * 0.35,  thickness_y * 0.34),
            (radius - tube_r * 0.72,  thickness_y * 0.28),
            (radius - tube_r * 0.72, -thickness_y * 0.28),
        ]
        for prof, mname in ((profile_outer, outer_mat), (profile_emit, emit_mat)):
            mi = self.mat_idx(mname)
            rings = []
            for i in range(segs):
                a = 2.0 * math.pi * i / segs
                ca, sa = math.cos(a), math.sin(a)
                ring = []
                for rad, dy in prof:
                    p_local = Vector((ca * rad, dy, sa * rad))
                    p = Vector((0.0, y_pos, 0.0)) + (rot @ p_local)
                    ring.append(self.bm.verts.new(p))
                rings.append(ring)
            m = len(prof)
            for i in range(segs):
                r0 = rings[i]
                r1 = rings[(i + 1) % segs]
                for j in range(m):
                    jn = (j + 1) % m
                    try:
                        f = self.bm.faces.new((r0[j], r1[j], r1[jn], r0[jn]))
                        f.material_index = mi
                    except ValueError:
                        pass

    def add_cylinder(self, center, r1, r2, length, segs, mat_name, axis='Y'):
        mi = self.mat_idx(mat_name)
        rot = Matrix.Rotation(math.pi * 0.5, 4, 'X') if axis == 'Y' else Matrix.Identity(4)
        m = Matrix.Translation(center) @ rot
        res = bmesh.ops.create_cone(
            self.bm, cap_ends=True, cap_tris=False, segments=segs,
            radius1=r1, radius2=r2, depth=length, matrix=m
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    def finish(self, root_parent, offset=Vector((0, 0, 0))):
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


def hex_ring(y, rx, rz, z_off=0.0):
    pts = []
    for i in range(6):
        a = math.pi / 6.0 + i * (math.pi / 3.0)
        pts.append(Vector((math.cos(a) * rx, y, math.sin(a) * rz + z_off)))
    return pts


def build_terran_cutter(x_offset=0.0):
    """~24m Coalition Patrol Cutter: faceted dart hull + single canted Alcubierre ring + twin chin cannons."""
    root = bpy.data.objects.new("TerranCutter", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    sb = ShipBuilder("TerranCutter")
    # Faceted hex-dart fuselage along +Y (-10 to +13)
    sb.add_loft([
        hex_ring(-9.5, 2.2, 1.5, 0.0),
        hex_ring(-6.0, 3.8, 2.2, 0.0),
        hex_ring(-1.0, 4.4, 2.4, 0.1),
        hex_ring( 5.0, 2.9, 1.7, 0.0),
        hex_ring(10.5, 1.1, 0.7, -0.1),
        hex_ring(13.0, 0.3, 0.25, -0.15),
    ], "hull_silver")

    # Cobalt dorsal spine & side armor strakes
    sb.add_box((0.0, 1.0, 2.15), (1.4, 12.0, 0.75), "trim_cobalt")
    sb.add_box((0.0, 3.8, 2.25), (2.2, 4.2, 1.1), "canopy")
    sb.add_box((0.0, -5.5, 3.2), (0.35, 4.5, 2.4), "trim_cobalt")  # dorsal stabilizer fin
    sb.add_box((0.0, -7.2, 4.1), (0.5, 1.2, 0.4), "amber_glow")    # fin beacon

    # Swept stub wings & chin cannons
    for sx in (-1.0, 1.0):
        sb.add_box((sx * 4.8, -1.5, -0.2), (3.4, 5.2, 0.55), "hull_dark", (0.0, sx * 0.08, -sx * 0.22))
        sb.add_box((sx * 3.1, 6.2, -0.9), (0.65, 4.4, 0.65), "hull_dark")
        sb.add_cylinder((sx * 3.1, 8.8, -0.9), 0.22, 0.16, 2.6, 8, "trim_cobalt")

    # Signature single canted Alcubierre Warp Ring around the aft hull
    ring_r = 7.4
    ring_y = -4.2
    sb.add_alcubierre_ring(ring_y, ring_r, 0.62, 1.45, 28, "hull_dark", "ring_cyan", tilt_x=0.14)
    # 3 radial pylons + coil pods
    for ang_deg in (90, 210, 330):
        a = math.radians(ang_deg)
        mid = ring_r * 0.58
        px, pz = math.cos(a) * mid, math.sin(a) * mid
        sb.add_box((px, ring_y, pz), (0.55, 1.1, ring_r * 0.62), "trim_cobalt", (0.0, math.pi * 0.5 - a, 0.0))
        pod_r = ring_r + 0.45
        sb.add_box((math.cos(a) * pod_r, ring_y, math.sin(a) * pod_r), (1.1, 2.1, 1.1), "hull_silver")

    # Main stern drive bell + glow
    sb.add_cylinder((0.0, -10.3, 0.0), 1.4, 1.9, 1.6, 12, "hull_dark")
    sb.add_cylinder((0.0, -11.0, 0.0), 1.2, 1.2, 0.35, 12, "engine_glow")

    sb.finish(root)
    add_marker("Marker_MuzzleL", (-3.1, 10.2, -0.9), root)
    add_marker("Marker_MuzzleR", ( 3.1, 10.2, -0.9), root)
    add_marker("Marker_Center",  (0.0, 0.0, 0.0), root)
    add_col_box("TerranCutter-colonly", (15.0, 24.0, 15.0), (0.0, 1.0, 0.0), root)
    return root


def build_freeport_freighter(x_offset=0.0):
    """~52m Bulk Ring-Freighter: industrial spine, 6 modular cargo pods, twin Alcubierre rings aft."""
    root = bpy.data.objects.new("FreeportFreighter", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    sb = ShipBuilder("FreeportFreighter")
    # Central industrial spine (-22 to +22)
    sb.add_box((0.0, 0.0, 0.0), (4.2, 42.0, 3.8), "hull_dark")
    sb.add_box((0.0, 2.0, 2.3), (2.6, 34.0, 1.0), "hull_silver")

    # Forward armored bridge block (+18 to +26)
    sb.add_loft([
        hex_ring(17.5, 6.2, 4.2, 0.4),
        hex_ring(23.0, 5.4, 3.6, 0.2),
        hex_ring(26.0, 3.6, 2.2, -0.2),
    ], "hull_silver")
    sb.add_box((0.0, 22.8, 3.5), (6.4, 3.4, 1.6), "trim_amber")
    sb.add_box((0.0, 24.3, 3.5), (5.4, 0.8, 0.85), "amber_glow")  # bridge viewport strip

    # 6 modular cargo containers clamped along port & starboard flanks
    crate_mats = ["crate_rust", "trim_amber", "crate_teal"]
    for idx, cy in enumerate((-4.0, 4.5, 13.0)):
        for sx in (-1.0, 1.0):
            m = crate_mats[(idx + (0 if sx < 0 else 1)) % len(crate_mats)]
            sb.add_box((sx * 5.2, cy, -0.3), (4.6, 7.0, 5.2), m)
            sb.add_box((sx * 5.2, cy,  2.4), (4.8, 1.0, 0.5), "hull_dark")  # clamp strap
            sb.add_box((sx * 5.2, cy, -3.0), (4.8, 1.0, 0.5), "hull_dark")

    # Twin heavy Alcubierre Warp Rings aft (at y = -12.5 and -18.5)
    ring_r = 11.2
    for ry in (-12.5, -18.5):
        sb.add_alcubierre_ring(ry, ring_r, 0.85, 1.9, 28, "hull_dark", "ring_cyan")
    # 4 heavy industrial pylons tying both rings together
    for ang_deg in (45, 135, 225, 315):
        a = math.radians(ang_deg)
        ca, sa = math.cos(a), math.sin(a)
        for ry in (-12.5, -18.5):
            mid = ring_r * 0.56
            sb.add_box((ca * mid, ry, sa * mid), (0.9, 1.4, ring_r * 0.72), "trim_amber", (0.0, math.pi * 0.5 - a, 0.0))
        # Longitudinal coil-pod bridging the two rings
        pod_r = ring_r + 0.55
        sb.add_box((ca * pod_r, -15.5, sa * pod_r), (1.6, 8.6, 1.6), "hull_silver")

    # Twin stern drive bells
    for sx in (-2.4, 2.4):
        sb.add_cylinder((sx, -22.5, 0.0), 1.8, 2.4, 2.4, 12, "hull_dark")
        sb.add_cylinder((sx, -23.6, 0.0), 1.5, 1.5, 0.45, 12, "engine_glow")

    # Defensive forward chin turrets
    for sx in (-3.2, 3.2):
        sb.add_cylinder((sx, 24.5, -2.2), 0.35, 0.25, 2.8, 8, "hull_dark")

    sb.finish(root)
    add_marker("Marker_MuzzleL", (-3.2, 26.0, -2.2), root)
    add_marker("Marker_MuzzleR", ( 3.2, 26.0, -2.2), root)
    add_marker("Marker_Center",  (0.0, 0.0, 0.0), root)
    add_col_box("FreeportFreighter-colonly", (23.0, 50.0, 23.0), (0.0, 1.0, 0.0), root)
    return root


def build_erani_courier(x_offset=0.0):
    """~28m Erani Needle Courier: sleek pearl/violet needle + triple staggered Alcubierre halo rings."""
    root = bpy.data.objects.new("EraniCourier", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    sb = ShipBuilder("EraniCourier")
    # Ultra-sleek faceted needle hull (-12 to +16)
    sb.add_loft([
        hex_ring(-12.0, 1.6, 1.4, 0.0),
        hex_ring( -6.0, 2.8, 2.2, 0.0),
        hex_ring(  1.0, 3.0, 2.4, 0.1),
        hex_ring(  8.0, 1.8, 1.4, 0.0),
        hex_ring( 14.0, 0.7, 0.55, -0.05),
        hex_ring( 16.5, 0.18, 0.18, -0.08),
    ], "hull_pearl")

    # Vertical crescent dorsal/ventral keel (nod to Erani vertical styling, no nacelles!)
    sb.add_box((0.0, -1.5,  3.8), (0.45, 11.5, 4.2), "trim_violet")
    sb.add_box((0.0, -2.5, -3.5), (0.45,  9.5, 3.6), "trim_violet")
    sb.add_box((0.0,  5.8,  1.8), (1.7,   4.8, 0.9), "canopy")

    # Triple staggered thin Alcubierre rings (high-tech Enclave drive)
    ring_specs = [
        (-2.0, 8.2, 0.40, 0.85, "ring_violet"),
        (-5.2, 9.2, 0.45, 0.95, "ring_cyan"),
        (-8.4, 7.6, 0.40, 0.85, "ring_violet"),
    ]
    for ry, rr, tr, ty, emat in ring_specs:
        sb.add_alcubierre_ring(ry, rr, tr, ty, 32, "hull_dark", emat)

    # Dorsal & ventral keel struts connecting all 3 rings
    for sz in (-1.0, 1.0):
        sb.add_box((0.0, -5.2, sz * 8.4), (0.75, 8.2, 0.9), "hull_pearl")
        sb.add_box((0.0, -5.2, sz * 5.2), (0.40, 7.2, 5.2), "trim_violet")

    # Pointed twin forward emitter needles
    for sx in (-2.0, 2.0):
        sb.add_cylinder((sx, 7.5, -0.4), 0.25, 0.08, 6.0, 8, "trim_violet")

    # Stern engine core
    sb.add_cylinder((0.0, -12.8, 0.0), 1.1, 1.5, 1.5, 12, "hull_dark")
    sb.add_cylinder((0.0, -13.5, 0.0), 0.95, 0.95, 0.35, 12, "ring_violet")

    sb.finish(root)
    add_marker("Marker_MuzzleL", (-2.0, 10.6, -0.4), root)
    add_marker("Marker_MuzzleR", ( 2.0, 10.6, -0.4), root)
    add_marker("Marker_Center",  (0.0, 0.0, 0.0), root)
    add_col_box("EraniCourier-colonly", (18.0, 30.0, 19.0), (0.0, 1.0, 0.0), root)
    return root


def export_ship(root, filename):
    # Temporarily move to origin, select hierarchy, export glb, restore offset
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
    # Clear existing objects safely
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)

    # Studio lights
    sun_d = bpy.data.lights.new("Sun", type='SUN')
    sun_d.energy = 3.2
    sun = bpy.data.objects.new("Sun", sun_d)
    sun.rotation_euler = (0.65, 0.3, 0.75)
    bpy.context.scene.collection.objects.link(sun)

    fill_d = bpy.data.lights.new("Fill", type='SUN')
    fill_d.energy = 1.1
    fill_d.color = (0.65, 0.82, 1.0)
    fill = bpy.data.objects.new("Fill", fill_d)
    fill.rotation_euler = (-0.7, -0.4, -2.1)
    bpy.context.scene.collection.objects.link(fill)

    cutter = build_terran_cutter(x_offset=-28.0)
    freighter = build_freeport_freighter(x_offset=0.0)
    courier = build_erani_courier(x_offset=30.0)

    export_ship(cutter, "ship_terran_cutter.glb")
    export_ship(freighter, "ship_freeport_freighter.glb")
    export_ship(courier, "ship_erani_courier.glb")

    blend_path = os.path.join(OUT_DIR, "human_ships.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print("Saved blend:", blend_path)


if __name__ == "__main__":
    main()
