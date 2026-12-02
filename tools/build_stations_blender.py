"""
Block out 3 new orbital station exteriors (complementing b5_oneill.glb):
  1. assets/models/stations/station_coriolis.glb  (Classic Elite spinning cuboctahedron / platonic solid)
  2. assets/models/stations/station_ring.glb      (Von Braun / Stanford Ring station)
  3. assets/models/stations/station_outpost.glb   (Zero-G modular industrial outpost)

Scale & alignment (matches OrbitalStationExterior at station_scale = 100.0):
  - 1 Blender unit = 100 metres.
  - Station spin axis = Blender +Y (which maps to Godot -Z, so we align front docking face along Blender -Y -> Godot +Z!).
  - Wait: glTF +Y up maps Blender (x, y, z) -> Godot (x, z, -y).
    So Blender -Y maps directly to Godot +Z (the StationPort mail-slot axis at z = +170.0 units = +17000 m)!
  - Every station's front docking face / collar sits at Blender y = -168.0 (Godot z = +16800 m) with a clear axial
    opening around the center (radius >= 12 units = 1200 m) so StationPort's mail slot & funnel are never occluded.
"""

import math
import os
import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_DIR = os.path.join(PROJECT_DIR, "assets/models/stations")
os.makedirs(OUT_DIR, exist_ok=True)

MAT_SPECS = {
    "hull_light":   ((0.88, 0.87, 0.84), 0.20, 0.48, None, 0.0),
    "hull_mid":     ((0.52, 0.56, 0.62), 0.35, 0.50, None, 0.0),
    "hull_dark":    ((0.26, 0.29, 0.34), 0.45, 0.55, None, 0.0),
    "trim_cobalt":  ((0.18, 0.40, 0.76), 0.28, 0.44, None, 0.0),
    "trim_crimson": ((0.76, 0.16, 0.15), 0.22, 0.42, None, 0.0),
    "trim_amber":   ((0.88, 0.54, 0.14), 0.25, 0.45, None, 0.0),
    "trim_rust":    ((0.62, 0.32, 0.20), 0.25, 0.55, None, 0.0),
    "solar_panel":  ((0.10, 0.22, 0.46), 0.60, 0.24, None, 0.0),
    "win_cyan":     ((0.35, 0.88, 1.00), 0.0,  0.22, (0.35, 0.88, 1.00), 2.2),
    "win_warm":     ((1.00, 0.82, 0.48), 0.0,  0.25, (1.00, 0.82, 0.48), 2.0),
    "beacon_red":   ((1.00, 0.18, 0.14), 0.0,  0.20, (1.00, 0.18, 0.14), 2.4),
    "beacon_green": ((0.18, 1.00, 0.42), 0.0,  0.20, (0.18, 1.00, 0.42), 2.4),
}


TEX_ALBEDO = os.path.join(PROJECT_DIR, "assets/models/ships/hero_v3_aztec.png")
TEX_ROUGH  = os.path.join(PROJECT_DIR, "assets/models/ships/hero_v3_aztec_rough.png")
TEX_NORMAL = os.path.join(PROJECT_DIR, "assets/models/ships/hero_v3_aztec_normal.png")
DARK_ALBEDO = os.path.join(PROJECT_DIR, "assets/models/ships/dark_plate.png")
DARK_ROUGH  = os.path.join(PROJECT_DIR, "assets/models/ships/dark_plate_rough.png")
DARK_NORMAL = os.path.join(PROJECT_DIR, "assets/models/ships/dark_plate_normal.png")
AZTEC_MATS = {"hull_light", "hull_mid", "trim_cobalt", "trim_crimson", "trim_amber", "trim_rust"}
DARK_MATS  = {"hull_dark"}


def _wire_pbr_tex(nt, bsdf, base, alb_p, rgh_p, nrm_p, nrm_strength=0.60):
    tex_a = nt.nodes.new("ShaderNodeTexImage")
    tex_a.image = bpy.data.images.load(alb_p, check_existing=True)
    tex_a.image.colorspace_settings.name = "sRGB"
    tex_a.image.pack()
    tex_r = nt.nodes.new("ShaderNodeTexImage")
    tex_r.image = bpy.data.images.load(rgh_p, check_existing=True)
    tex_r.image.colorspace_settings.name = "Non-Color"
    tex_r.image.pack()
    tex_n = nt.nodes.new("ShaderNodeTexImage")
    tex_n.image = bpy.data.images.load(nrm_p, check_existing=True)
    tex_n.image.colorspace_settings.name = "Non-Color"
    tex_n.image.pack()
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = nrm_strength
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    mix.inputs["B"].default_value = (*base, 1.0)
    nt.links.new(tex_a.outputs["Color"], mix.inputs["A"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    nt.links.new(tex_r.outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(tex_n.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])


def get_mat(name):
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    base, metal, rough, emit, strength = MAT_SPECS[name]
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Metallic"].default_value = metal
    if name in AZTEC_MATS and os.path.exists(TEX_ALBEDO) and os.path.exists(TEX_NORMAL):
        _wire_pbr_tex(nt, bsdf, base, TEX_ALBEDO, TEX_ROUGH, TEX_NORMAL, 0.58)
    elif name in DARK_MATS and os.path.exists(DARK_ALBEDO) and os.path.exists(DARK_NORMAL):
        _wire_pbr_tex(nt, bsdf, base, DARK_ALBEDO, DARK_ROUGH, DARK_NORMAL, 0.72)
    else:
        bsdf.inputs["Base Color"].default_value = (*base, 1.0)
        bsdf.inputs["Roughness"].default_value = rough
    if emit:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    else:
        bsdf.inputs["Emission Strength"].default_value = 0.0
    mat.diffuse_color = (*base, 1.0)
    return mat


class StationBuilder:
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

    def add_cylinder(self, center, r1, r2, depth, segs, mat_name, axis='Y', cap=True):
        mi = self.mat_idx(mat_name)
        if axis == 'Y':
            rot = Matrix.Rotation(math.pi * 0.5, 4, 'X')
        elif axis == 'X':
            rot = Matrix.Rotation(math.pi * 0.5, 4, 'Y')
        else:
            rot = Matrix.Identity(4)
        m = Matrix.Translation(center) @ rot
        res = bmesh.ops.create_cone(
            self.bm, cap_ends=cap, cap_tris=False, segments=segs,
            radius1=r1, radius2=r2, depth=depth, matrix=m
        )
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    def add_sphere(self, center, radius, segs, rings, mat_name):
        mi = self.mat_idx(mat_name)
        m = Matrix.Translation(center)
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=radius, matrix=m)
        for v in res["verts"]:
            for f in v.link_faces:
                f.material_index = mi

    def add_torus(self, y_pos, radius, tube_rx, tube_ry, segs, mat_name, window_mat=None):
        """Octagonal-section torus in XZ plane centered at (0, y_pos, 0)."""
        mi = self.mat_idx(mat_name)
        mi_win = self.mat_idx(window_mat) if window_mat else mi
        prof_n = 8
        prof = []
        for k in range(prof_n):
            a = 2.0 * math.pi * k / prof_n + math.pi / 8.0
            prof.append((radius + math.cos(a) * tube_rx, math.sin(a) * tube_ry))
        rings = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ca, sa = math.cos(a), math.sin(a)
            ring = []
            for rad, dy in prof:
                ring.append(self.bm.verts.new(Vector((ca * rad, y_pos + dy, sa * rad))))
            rings.append(ring)
        for i in range(segs):
            r0, r1 = rings[i], rings[(i + 1) % segs]
            for j in range(prof_n):
                jn = (j + 1) % prof_n
                f = self.bm.faces.new((r0[j], r1[j], r1[jn], r0[jn]))
                # Inner/outer equatorial strips get glowing windows
                if window_mat and (j == 3 or j == 7) and (i % 2 == 0):
                    f.material_index = mi_win
                else:
                    f.material_index = mi

    def finish(self, root_parent):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        # 1-segment structural chamfer on sharp edges between large faces (matching ship_polish.py)
        sharp_thresh = math.radians(48.0)
        min_face_area = 18.0
        bevel_edges = [
            e for e in self.bm.edges
            if len(e.link_faces) == 2
            and e.calc_face_angle(0.0) > sharp_thresh
            and min(f.calc_area() for f in e.link_faces) >= min_face_area
        ]
        if bevel_edges:
            bmesh.ops.bevel(
                self.bm, geom=bevel_edges, offset=0.45, offset_type='OFFSET',
                segments=1, profile=0.5, affect='EDGES', clamp_overlap=True
            )
            bmesh.ops.dissolve_degenerate(self.bm, dist=1e-4, edges=self.bm.edges)
            bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        # Smooth-by-angle (42 deg) + megastructure-scale box UVs for Aztec / dark-plate normal maps
        thresh = math.radians(42.0)
        for f in self.bm.faces:
            f.smooth = True
        for e in self.bm.edges:
            e.smooth = (len(e.link_faces) == 2 and e.calc_face_angle(0.0) <= thresh)
        uv_layer = self.bm.loops.layers.uv.verify()
        uv_sc = 0.020
        for f in self.bm.faces:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for loop in f.loops:
                co = loop.vert.co
                if az >= ax and az >= ay:
                    u, v = co.x * uv_sc, co.y * uv_sc
                elif ax >= ay and ax >= az:
                    u, v = co.y * uv_sc, co.z * uv_sc
                else:
                    u, v = co.x * uv_sc, co.z * uv_sc
                loop[uv_layer].uv = (u, v)
        mesh = bpy.data.meshes.new(self.name + "_Mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mname in self.mats:
            mesh.materials.append(get_mat(mname))
        obj = bpy.data.objects.new(self.name + "_Exterior", mesh)
        obj.parent = root_parent
        bpy.context.scene.collection.objects.link(obj)
        wn = obj.modifiers.new("WeightedNormal", 'WEIGHTED_NORMAL')
        wn.keep_sharp = True
        return obj


def build_station_coriolis(x_offset=0.0):
    """
    Classic Elite Spinning d20 (Icosahedron) station, oriented with one flat triangular face
    pointing straight along -Y (Godot +Z) at y = -168 so StationPort's mail slot sits cleanly in it.
    Radius ~106 units (~21 km across when scaled x100, large enough to enclose full interior docking pads).
    """
    root = bpy.data.objects.new("StationCoriolis", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    sb = StationBuilder("StationCoriolis")
    R = 108.0  # circumradius; inradius (face distance) = R * 0.79465 ~= 85.8
    inradius = R * 0.7946545
    cy = -168.0 + inradius  # front face sits right at y = -168.0!

    bm_ico = bmesh.new()
    bmesh.ops.create_icosphere(bm_ico, subdivisions=1, radius=R)
    bm_ico.faces.ensure_lookup_table()
    # Rotate icosahedron so face 0's normal points straight along -Y (0, -1, 0)
    f0_n = bm_ico.faces[0].normal.copy()
    rot_q = f0_n.rotation_difference(Vector((0.0, -1.0, 0.0)))
    rot_m = rot_q.to_matrix().to_4x4()
    bmesh.ops.transform(bm_ico, matrix=Matrix.Translation((0.0, cy, 0.0)) @ rot_m, verts=bm_ico.verts)
    bm_ico.normal_update()

    mi_light = sb.mat_idx("hull_light")
    mi_mid   = sb.mat_idx("hull_mid")
    mi_dark  = sb.mat_idx("hull_dark")
    mi_win   = sb.mat_idx("win_warm")
    mi_cyan  = sb.mat_idx("win_cyan")

    # Copy all 20 faces into sb.bm, skipping the front (-Y) docking face so the slot is open
    vmap = {}
    for v in bm_ico.verts:
        vmap[v] = sb.bm.verts.new(v.co)

    front_verts = []
    for idx, f in enumerate(bm_ico.faces):
        if f.normal.y < -0.98:
            front_verts = [v.co.copy() for v in f.verts]
            continue
        nf = sb.bm.faces.new([vmap[v] for v in f.verts])
        # Alternating light/mid armor panels; rear cap dark
        if f.normal.y > 0.9:
            nf.material_index = mi_dark
        else:
            nf.material_index = mi_light if (idx % 2 == 0) else mi_mid

    # Add raised dark structural ribs along every icosahedron edge + corner beacons
    for e in bm_ico.edges:
        p0, p1 = e.verts[0].co, e.verts[1].co
        mid = (p0 + p1) * 0.5
        vec = p1 - p0
        length = vec.length
        q = Vector((0.0, 0.0, 1.0)).rotation_difference(vec.normalized())
        m = Matrix.Translation(mid) @ q.to_matrix().to_4x4() @ Matrix.Diagonal((2.8, 2.8, length, 1.0))
        res = bmesh.ops.create_cube(sb.bm, size=1.0, matrix=m)
        for v in res["verts"]:
            for lf in v.link_faces:
                lf.material_index = mi_dark

    # Framed glowing window galleries + radiator louvers + thin crimson pinstripes on equatorial faces
    mi_crimson = sb.mat_idx("trim_crimson")
    for idx_f, f in enumerate(bm_ico.faces):
        if abs(f.normal.y) < 0.65:
            fc = f.calc_center_median()
            q = Vector((0.0, 0.0, 1.0)).rotation_difference(f.normal)
            qm = q.to_matrix().to_4x4()
            # Dark graphite armored window bezel + warm glowing observation strip
            m_fr = Matrix.Translation(fc + f.normal * 0.6) @ qm @ Matrix.Diagonal((28.0, 10.5, 2.2, 1.0))
            res_fr = bmesh.ops.create_cube(sb.bm, size=1.0, matrix=m_fr)
            for v in res_fr["verts"]:
                for lf in v.link_faces:
                    lf.material_index = mi_dark
            m_win = Matrix.Translation(fc + f.normal * 1.35) @ qm @ Matrix.Diagonal((23.0, 5.2, 1.4, 1.0))
            res_w = bmesh.ops.create_cube(sb.bm, size=1.0, matrix=m_win)
            for v in res_w["verts"]:
                for lf in v.link_faces:
                    lf.material_index = mi_win if (idx_f % 3 != 0) else mi_cyan
            # Thin Coalition crimson/cobalt livery pinstripe framing the gallery
            m_st = Matrix.Translation(fc + f.normal * 0.9 + (qm @ Vector((0.0, 7.6, 0.0)))) @ qm @ Matrix.Diagonal((26.0, 1.4, 1.2, 1.0))
            res_s = bmesh.ops.create_cube(sb.bm, size=1.0, matrix=m_st)
            for v in res_s["verts"]:
                for lf in v.link_faces:
                    lf.material_index = mi_crimson
    for i, v in enumerate(bm_ico.verts):
        # Armored vertex bumper collar + aviation beacon
        sb.add_sphere(v.co * 0.995, 5.2, 10, 8, "hull_dark")
        sb.add_sphere(v.co + v.co.normalized() * 3.8, 2.4, 10, 8, "beacon_red" if (i % 2 == 0) else "beacon_green")

    bm_ico.free()

    # Frame the open front (-Y) triangular face around an unobstructed central docking collar at y = -168
    face_y = -168.0
    sb.add_torus(face_y, 20.5, 3.6, 3.6, 32, "hull_dark", "win_cyan")
    sb.add_torus(face_y + 3.5, 27.0, 2.2, 1.8, 32, "trim_crimson")
    if len(front_verts) == 3:
        for fv in front_verts:
            dir_v = (Vector((fv.x, face_y, fv.z)) - Vector((0.0, face_y, 0.0)))
            dist_v = dir_v.length
            if dist_v > 22.0:
                u = dir_v.normalized()
                mid_p = Vector((0.0, face_y, 0.0)) + u * ((20.0 + dist_v) * 0.5)
                q = Vector((0.0, 0.0, 1.0)).rotation_difference(u)
                m = Matrix.Translation(mid_p) @ q.to_matrix().to_4x4() @ Matrix.Diagonal((6.5, 4.8, dist_v - 20.0, 1.0))
                res = bmesh.ops.create_cube(sb.bm, size=1.0, matrix=m)
                for v in res["verts"]:
                    for lf in v.link_faces:
                        lf.material_index = mi_mid

    # Multi-stage aft reactor & comms spire with glowing cyan radiator fins
    sb.add_cylinder((0.0, cy + inradius + 14.0, 0.0), 18.0, 8.0, 28.0, 16, "hull_dark", 'Y')
    sb.add_torus(cy + inradius + 12.0, 16.0, 2.0, 2.0, 24, "trim_cobalt", "win_cyan")
    sb.add_cylinder((0.0, cy + inradius + 34.0, 0.0), 4.5, 1.4, 20.0, 10, "trim_amber", 'Y')
    sb.add_sphere((0.0, cy + inradius + 45.0, 0.0), 2.4, 10, 8, "beacon_red")

    sb.finish(root)
    return root


def build_station_ring(x_offset=0.0):
    """
    Von Braun / Stanford Ring Station: twin rotating habitation rings, 4 radial spoke tunnels,
    central axial hub meeting the docking slot at y = -168, and aft solar/radiator wings.
    """
    root = bpy.data.objects.new("StationRing", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    sb = StationBuilder("StationRing")

    # Main primary habitation torus at y = -100, radius 96 (19.2 km diameter!) + outer armor pinstripe & ribs
    sb.add_torus(-100.0, 96.0, 10.8, 9.2, 48, "hull_light", "win_cyan")
    sb.add_torus(-100.0, 105.5, 1.6, 1.6, 48, "trim_crimson")
    sb.add_torus(-100.0, 86.2, 1.6, 1.8, 48, "hull_dark")
    # Secondary counter-ring at y = -40, radius 64
    sb.add_torus(-40.0, 64.0, 7.8, 6.6, 40, "hull_mid", "win_warm")
    sb.add_torus(-40.0, 71.2, 1.3, 1.3, 40, "trim_cobalt")

    # 4 radial spoke tunnels on the main ring + armored junction boxes + beacons
    for ang_deg in (0, 90, 180, 270):
        a = math.radians(ang_deg)
        ca, sa = math.cos(a), math.sin(a)
        sb.add_box((ca * 52.0, -100.0, sa * 52.0), (84.0, 6.8, 6.8) if abs(ca) > 0.5 else (6.8, 6.8, 84.0), "hull_mid")
        sb.add_box((ca * 52.0, -100.0, sa * 52.0), (80.0, 7.6, 1.6) if abs(ca) > 0.5 else (1.6, 7.6, 80.0), "trim_cobalt")
        sb.add_box((ca * 52.0, -100.0, sa * 52.0), (74.0, 2.0, 7.4) if abs(ca) > 0.5 else (7.4, 2.0, 74.0), "hull_dark")
        # Outer spoke junction radiator housing & aviation strobe
        sb.add_box((ca * 96.0, -100.0, sa * 96.0), (14.0, 13.5, 14.0), "hull_dark")
        sb.add_sphere((ca * 108.5, -100.0, sa * 108.5), 2.5, 10, 8, "beacon_green" if ang_deg in (0, 180) else "beacon_red")

    for ang_deg in (45, 135, 225, 315):
        a = math.radians(ang_deg)
        ca, sa = math.cos(a), math.sin(a)
        sb.add_box((ca * 36.0, -40.0, sa * 36.0), (5.2, 5.2, 54.0), "hull_dark", (0.0, math.pi * 0.5 - a, 0.0))

    # Central axial spine & docking neck (hollow/open front collar at y = -168)
    sb.add_cylinder((0.0, -138.0, 0.0), 16.0, 22.0, 58.0, 24, "hull_dark", 'Y', cap=False)
    sb.add_cylinder((0.0, -70.0, 0.0), 22.0, 18.0, 80.0, 24, "hull_light", 'Y')
    sb.add_torus(-100.0, 22.5, 2.2, 2.2, 24, "hull_dark", "win_warm")
    sb.add_cylinder((0.0, -12.0, 0.0), 18.0, 10.0, 40.0, 16, "hull_dark", 'Y')

    # Docking collar accent ring at y = -166
    sb.add_torus(-166.0, 17.8, 2.6, 2.6, 32, "trim_cobalt", "win_cyan")
    sb.add_torus(-162.0, 20.5, 1.5, 1.5, 32, "trim_crimson")

    # Aft radiator / solar wing arrays with dark graphite truss frames & tip beacons
    for sx in (-1.0, 1.0):
        sb.add_box((sx * 44.0, -8.0, 0.0), (62.0, 24.0, 1.5), "solar_panel")
        sb.add_box((sx * 44.0, -8.0, 0.0), (64.0, 2.4, 2.8), "hull_dark")
        sb.add_box((sx * 44.0,  4.5, 0.0), (64.0, 1.6, 2.2), "hull_dark")
        sb.add_box((sx * 44.0, -20.5, 0.0), (64.0, 1.6, 2.2), "hull_dark")
        sb.add_sphere((sx * 76.5, -8.0, 0.0), 2.2, 10, 8, "beacon_green" if sx > 0 else "beacon_red")

    sb.finish(root)
    return root


def build_station_outpost(x_offset=0.0):
    """
    Zero-G Modular Industrial Outpost: heavy girder spine, spherical fuel tanks,
    ribbed habitat boxes, amber work-lights, external gantry arms, and comms tower.
    """
    root = bpy.data.objects.new("StationOutpost", None)
    root.location = (x_offset, 0.0, 0.0)
    bpy.context.scene.collection.objects.link(root)

    sb = StationBuilder("StationOutpost")

    # Central modular truss spine (y = -156 to -20, leaving y = -168 docking face clear)
    sb.add_box((0.0, -88.0, 0.0), (14.0, 132.0, 14.0), "hull_dark")
    sb.add_box((0.0, -88.0, 0.0), (15.6, 124.0, 1.8), "trim_amber")
    for yy in (-130.0, -104.0, -78.0, -52.0):
        sb.add_box((0.0, yy, 0.0), (16.8, 3.6, 16.8), "hull_mid")

    # Open docking gantry arms framing the front port at y = -168
    for sx in (-1.0, 1.0):
        sb.add_box((sx * 22.0, -148.0, 0.0), (6.5, 44.0, 12.5), "hull_mid")
        sb.add_box((sx * 22.0, -148.0, 0.0), (7.2, 38.0, 2.0), "hull_dark")
        sb.add_box((sx * 22.0, -169.0, 0.0), (7.5, 3.2, 14.5), "trim_amber")
        sb.add_sphere((sx * 22.0, -171.5, 8.0), 2.4, 10, 8, "beacon_green" if sx > 0 else "beacon_red")
        sb.add_sphere((sx * 22.0, -171.5, -8.0), 2.4, 10, 8, "beacon_green" if sx > 0 else "beacon_red")
    sb.add_box((0.0, -132.0,  18.0), (48.0, 8.0, 6.0), "hull_dark")
    sb.add_box((0.0, -132.0, -18.0), (48.0, 8.0, 6.0), "hull_dark")

    # Clustered industrial habitat pods with graphite window frames, rooftop louvers & amber stripes
    sb.add_box((-26.0, -96.0,  14.0), (28.0, 36.0, 18.0), "hull_light")
    sb.add_box((-40.2, -96.0,  14.0), (2.2,  30.0,  6.5), "hull_dark")
    sb.add_box((-41.2, -96.0,  14.0), (1.2,  26.0,  3.6), "win_warm")
    sb.add_box((-26.0, -96.0,  23.6), (14.0, 24.0,  2.2), "hull_dark")
    sb.add_box(( 28.0, -82.0, -12.0), (32.0, 42.0, 20.0), "trim_rust")
    sb.add_box(( 44.2, -82.0, -12.0), (2.2,  32.0,  6.5), "hull_dark")
    sb.add_box(( 45.2, -82.0, -12.0), (1.2,  28.0,  3.6), "win_warm")
    sb.add_box(( 28.0, -82.0,  -1.4), (16.0, 28.0,  2.2), "hull_dark")
    sb.add_box((  0.0, -64.0,  22.0), (24.0, 30.0, 16.0), "hull_mid")
    sb.add_box((  0.0, -64.0,  30.2), (20.0, 22.0,  1.8), "hull_dark")
    sb.add_box((  0.0, -64.0,  31.0), (16.5, 18.5,  1.0), "win_cyan")

    # 4 huge spherical refinery / fuel tanks aft with equatorial collars & connecting struts
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            sb.add_sphere((sx * 22.0, -34.0, sz * 22.0), 15.5, 20, 14, "hull_light")
            sb.add_cylinder((sx * 22.0, -34.0, sz * 22.0), 16.3, 16.3, 3.0, 20, "trim_amber", 'Y')
            sb.add_box((sx * 11.0, -34.0, sz * 11.0), (20.0, 4.5, 4.5), "hull_dark")

    # Towering dorsal comms mast & parabolic dish
    sb.add_box((0.0, -108.0, 48.0), (4.5, 4.5, 58.0), "hull_dark")
    sb.add_box((0.0, -108.0, 34.0), (10.0, 10.0, 3.0), "hull_mid")
    sb.add_cylinder((0.0, -108.0, 74.0), 16.0, 3.0, 6.0, 24, "hull_light", 'Z')
    sb.add_sphere((0.0, -108.0, 80.5), 2.6, 10, 8, "beacon_red")

    # Asymmetric solar/radiator arrays with dark graphite structural frames
    sb.add_box((-52.0, -50.0, 0.0), (46.0, 20.0, 1.5), "solar_panel")
    sb.add_box((-52.0, -50.0, 0.0), (48.0,  2.2, 2.6), "hull_dark")
    sb.add_box(( 54.0, -112.0, 14.0), (42.0, 18.0, 1.5), "solar_panel")
    sb.add_box(( 54.0, -112.0, 14.0), (44.0,  2.2, 2.6), "hull_dark")

    sb.finish(root)
    return root


def export_station(root, filename):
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
    fill_d.color = (0.65, 0.82, 1.0)
    fill = bpy.data.objects.new("Fill", fill_d)
    fill.rotation_euler = (-0.8, -0.4, -2.0)
    bpy.context.scene.collection.objects.link(fill)

    coriolis = build_station_coriolis(x_offset=-260.0)
    ring = build_station_ring(x_offset=0.0)
    outpost = build_station_outpost(x_offset=260.0)

    export_station(coriolis, "station_coriolis.glb")
    export_station(ring, "station_ring.glb")
    export_station(outpost, "station_outpost.glb")

    blend_path = os.path.join(OUT_DIR, "stations_pack.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print("Saved blend:", blend_path)


if __name__ == "__main__":
    main()
