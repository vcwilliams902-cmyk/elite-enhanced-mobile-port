"""
Build the complete 8-ship Non-Human Hostile Armada (complementing assets/models/saucer.glb):

Row 1 — Pop-Fiction / Tokusatsu Alien UFO Armada:
  1. assets/models/ships/ufo_bell.glb       (~19m Haunebu Stepped Bell Scout)
  2. assets/models/ships/ufo_triangle.glb   (~30m Aurora Stepped Stealth Delta)
  3. assets/models/ships/ufo_manta.glb      (~29m Devil-Ray Bio-Metallic Interceptor)
  4. assets/models/ships/ufo_tripod.glb     (~31m Martian Tripod Harvester Gunship)
  5. assets/models/ships/ufo_cigar.glb      (~44m Nautilus Fluted Torpedo Dreadnought)

Row 2 — Precursor / Ancient Ring-World Automatons:
  6. assets/models/ships/auto_sentinel.glb  (~22m Orrery Gyroscopic Armillary Sentinel)
  7. assets/models/ships/auto_seraph.glb    (~28m Ophanim 6-Wing Geometric Interceptor)
  8. assets/models/ships/auto_obelisk.glb   (~40m Split-Monolith Railgun Platform)

Conventions (matches saucer.glb & Saucer.gd):
  - Nose forward = Blender +Y (exports to Godot -Z)
  - Dorsal up    = Blender +Z (exports to Godot +Y)
  - Starboard    = Blender +X (exports to Godot +X)
  - Dynamic spin nodes recognised by Saucer.gd:
      * Saucer_Rim    -> spins around Godot Y (Blender Z vertical axis)
      * Saucer_RotorZ -> spins around Godot Z (Blender Y longitudinal axis)
      * Saucer_RotorX -> spins around Godot X (Blender X lateral axis)
  - Markers: Marker_MuzzleL, Marker_MuzzleR, Marker_Center
  - Collision: <Name>-colonly
"""

from __future__ import annotations

import math
import os
import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_DIR = os.path.join(PROJECT_DIR, "assets/models/ships")
os.makedirs(OUT_DIR, exist_ok=True)

# (base_rgb, metallic, roughness, emit_rgb, emit_strength, alpha)
MAT_SPECS: dict[str, tuple] = {
    # UFO Armada materials
    "ufo_obsidian":   ((0.06, 0.07, 0.10), 0.52, 0.32, None, 0.0, 1.0),
    "ufo_slate":      ((0.16, 0.19, 0.24), 0.58, 0.38, None, 0.0, 1.0),
    "ufo_chrome":     ((0.76, 0.80, 0.86), 0.78, 0.22, None, 0.0, 1.0),
    "ufo_titanium":   ((0.46, 0.50, 0.56), 0.65, 0.34, None, 0.0, 1.0),
    "ufo_bronze":     ((0.46, 0.36, 0.24), 0.68, 0.34, None, 0.0, 1.0),
    "ufo_verdigris":  ((0.18, 0.34, 0.32), 0.42, 0.44, None, 0.0, 1.0),
    "ufo_crimson":    ((0.76, 0.10, 0.08), 0.25, 0.45, None, 0.0, 1.0),
    "ufo_glass_teal": ((0.22, 0.82, 0.78), 0.00, 0.10, (0.16, 0.78, 0.74), 0.65, 0.58),
    "ufo_glass_ruby": ((0.85, 0.14, 0.20), 0.00, 0.10, (0.85, 0.12, 0.16), 0.85, 0.62),
    "glow_red":       ((1.00, 0.14, 0.10), 0.00, 0.22, (1.00, 0.14, 0.08), 5.5, 1.0),
    "glow_amber":     ((1.00, 0.62, 0.14), 0.00, 0.24, (1.00, 0.60, 0.12), 4.8, 1.0),
    "glow_orb":       ((1.00, 0.92, 0.72), 0.00, 0.20, (1.00, 0.90, 0.68), 5.0, 1.0),
    "glow_teal":      ((0.16, 0.96, 0.78), 0.00, 0.20, (0.16, 0.96, 0.78), 5.2, 1.0),
    # Ancient Ring-World Automaton materials
    "anc_basalt":     ((0.08, 0.10, 0.14), 0.38, 0.46, None, 0.0, 1.0),
    "anc_ivory":      ((0.85, 0.82, 0.74), 0.18, 0.36, None, 0.0, 1.0),
    "anc_gold":       ((0.82, 0.62, 0.26), 0.84, 0.24, None, 0.0, 1.0),
    "anc_bronze":     ((0.48, 0.36, 0.20), 0.72, 0.34, None, 0.0, 1.0),
    "glow_crystal":   ((0.16, 0.96, 0.92), 0.00, 0.15, (0.14, 0.94, 0.90), 5.6, 1.0),
    "glow_solar":     ((1.00, 0.76, 0.22), 0.00, 0.18, (1.00, 0.74, 0.18), 5.0, 1.0),
}


def get_mat(name: str) -> bpy.types.Material:
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name)
    base, metal, rough, emit, strength, alpha = MAT_SPECS[name]
    bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        bsdf = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (*base, 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    if emit is not None:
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
            pass
    return mat


def box_project_uv(bm: bmesh.types.BMesh, scale: float = 0.12) -> None:
    uv_layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for lp in f.loops:
            co = lp.vert.co
            if az >= ax and az >= ay:
                lp[uv_layer].uv = (co.x * scale, co.y * scale)
            elif ax >= ay:
                lp[uv_layer].uv = (co.y * scale, co.z * scale)
            else:
                lp[uv_layer].uv = (co.x * scale, co.z * scale)


class PartBuilder:
    """Clean manifold BMesh builder with automatic material slots, sharp-edge tagging, and box UVs."""

    def __init__(self, obj_name: str):
        self.obj_name = obj_name
        self.bm = bmesh.new()
        self.mats: list[str] = []

    def mi(self, mat_name: str) -> int:
        if mat_name not in self.mats:
            self.mats.append(mat_name)
        return self.mats.index(mat_name)

    def _tag_verts(self, verts: list[bmesh.types.BMVert], mat_name: str) -> None:
        idx = self.mi(mat_name)
        vset = set(verts)
        for v in verts:
            for f in v.link_faces:
                if all(fv in vset for fv in f.verts):
                    f.material_index = idx

    def _tag_faces(self, faces: list[bmesh.types.BMFace], mat_name: str) -> None:
        idx = self.mi(mat_name)
        for f in faces:
            f.material_index = idx

    def add_box(self, center: tuple[float, float, float], size: tuple[float, float, float],
                mat_name: str, rot_euler: tuple[float, float, float] = (0.0, 0.0, 0.0),
                bevel: float = 0.0) -> None:
        r = (
            Matrix.Rotation(rot_euler[2], 4, "Z")
            @ Matrix.Rotation(rot_euler[1], 4, "Y")
            @ Matrix.Rotation(rot_euler[0], 4, "X")
        )
        m = Matrix.Translation(center) @ r @ Matrix.Diagonal((*size, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=m)
        verts = res["verts"]
        if bevel > 0.0:
            vset = set(verts)
            edges = [e for e in self.bm.edges if e.verts[0] in vset and e.verts[1] in vset]
            b_res = bmesh.ops.bevel(self.bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=1, profile=0.5)
            verts = list(vset | set(b_res["verts"]))
            self._tag_faces(b_res["faces"], mat_name)
        self._tag_verts([v for v in verts if v.is_valid], mat_name)

    def add_cyl(self, center: tuple[float, float, float], r1: float, r2: float, depth: float,
                segs: int, mat_name: str, axis: str = "Z", rot_euler: tuple[float, float, float] | None = None) -> None:
        if rot_euler is not None:
            rot = (
                Matrix.Rotation(rot_euler[2], 4, "Z")
                @ Matrix.Rotation(rot_euler[1], 4, "Y")
                @ Matrix.Rotation(rot_euler[0], 4, "X")
            )
        elif axis == "Y":
            rot = Matrix.Rotation(math.pi * 0.5, 4, "X")
        elif axis == "X":
            rot = Matrix.Rotation(math.pi * 0.5, 4, "Y")
        else:
            rot = Matrix.Identity(4)
        m = Matrix.Translation(center) @ rot
        res = bmesh.ops.create_cone(
            self.bm, cap_ends=True, cap_tris=False, segments=segs,
            radius1=r1, radius2=r2, depth=depth, matrix=m
        )
        self._tag_verts(res["verts"], mat_name)

    def add_sphere(self, center: tuple[float, float, float], radius: float, segs: int, rings: int,
                   mat_name: str, scale: tuple[float, float, float] = (1.0, 1.0, 1.0),
                   top_only: bool = False) -> None:
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=radius)
        verts = res["verts"]
        if top_only:
            below = [v for v in verts if v.co.z < -1e-4]
            bmesh.ops.delete(self.bm, geom=below, context="VERTS")
            verts = [v for v in verts if v.is_valid]
            # Cap bottom boundary loop so hemisphere is watertight!
            b_edges = [e for e in self.bm.edges if e.is_boundary and all(v in verts for v in e.verts)]
            if b_edges:
                bmesh.ops.contextual_create(self.bm, geom=b_edges)
        bmesh.ops.scale(self.bm, vec=Vector(scale), verts=verts)
        bmesh.ops.translate(self.bm, vec=Vector(center), verts=verts)
        self._tag_verts(verts, mat_name)

    def add_octahedron(self, center: tuple[float, float, float], rx: float, ry: float, rz: float, mat_name: str) -> None:
        cx, cy, cz = center
        pts = [
            (cx, cy, cz + rz),
            (cx + rx, cy, cz),
            (cx, cy + ry, cz),
            (cx - rx, cy, cz),
            (cx, cy - ry, cz),
            (cx, cy, cz - rz),
        ]
        vs = [self.bm.verts.new(p) for p in pts]
        tris = [
            (0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 1),
            (5, 2, 1), (5, 3, 2), (5, 4, 3), (5, 1, 4),
        ]
        faces = [self.bm.faces.new((vs[a], vs[b], vs[c])) for a, b, c in tris]
        self._tag_faces(faces, mat_name)

    def add_lathe(self, profile_rh: list[tuple[float, float, str | None]], segs: int,
                  default_mat: str, axis: str = "Z", closed_loop: bool = False,
                  xy_scale: tuple[float, float] = (1.0, 1.0), center: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> None:
        """
        Revolve (radius, height[, band_mat]) around Z, Y, or X.
        If closed_loop=False, caps first & last rings cleanly when r > 1e-4 (merges pole when r == 0).
        """
        cx, cy, cz = center
        rings: list[list[bmesh.types.BMVert] | bmesh.types.BMVert] = []
        band_mats: list[str] = []
        for item in profile_rh:
            r = float(item[0])
            h = float(item[1])
            bmat = item[2] if len(item) > 2 and item[2] else default_mat
            band_mats.append(bmat)
            if r <= 1e-5 and not closed_loop:
                if axis == "Z":
                    p = Vector((cx, cy, cz + h))
                elif axis == "Y":
                    p = Vector((cx, cy + h, cz))
                else:
                    p = Vector((cx + h, cy, cz))
                rings.append(self.bm.verts.new(p))
            else:
                ring = []
                for s in range(segs):
                    a = 2.0 * math.pi * s / segs
                    ca, sa = math.cos(a) * xy_scale[0], math.sin(a) * xy_scale[1]
                    if axis == "Z":
                        p = Vector((cx + r * ca, cy + r * sa, cz + h))
                    elif axis == "Y":
                        p = Vector((cx + r * ca, cy + h, cz + r * sa))
                    else:
                        p = Vector((cx + h, cy + r * ca, cz + r * sa))
                    ring.append(self.bm.verts.new(p))
                rings.append(ring)

        pairs = len(rings) if closed_loop else len(rings) - 1
        for k in range(pairs):
            r0 = rings[k]
            r1 = rings[(k + 1) % len(rings)]
            bmat = band_mats[k]
            faces = []
            if isinstance(r0, bmesh.types.BMVert) and isinstance(r1, list):
                for s in range(segs):
                    sn = (s + 1) % segs
                    faces.append(self.bm.faces.new((r0, r1[sn], r1[s])))
            elif isinstance(r0, list) and isinstance(r1, bmesh.types.BMVert):
                for s in range(segs):
                    sn = (s + 1) % segs
                    faces.append(self.bm.faces.new((r0[s], r0[sn], r1)))
            elif isinstance(r0, list) and isinstance(r1, list):
                for s in range(segs):
                    sn = (s + 1) % segs
                    faces.append(self.bm.faces.new((r0[s], r0[sn], r1[sn], r1[s])))
            self._tag_faces(faces, bmat)

        if not closed_loop:
            if isinstance(rings[0], list):
                f0 = self.bm.faces.new(list(reversed(rings[0])))
                self._tag_faces([f0], band_mats[0])
            if isinstance(rings[-1], list):
                f1 = self.bm.faces.new(rings[-1])
                self._tag_faces([f1], band_mats[-1])

    def add_loft(self, stations: list[list[tuple[float, float, float]]], mat_name: str | list[str],
                 cap_ends: bool = True) -> None:
        """Loft equal-count vertex rings cleanly."""
        v_rings = [[self.bm.verts.new(p) for p in st] for st in stations]
        m = len(v_rings[0])
        for i in range(len(v_rings) - 1):
            r0, r1 = v_rings[i], v_rings[i + 1]
            m_name = mat_name[i] if isinstance(mat_name, list) else mat_name
            faces = []
            for j in range(m):
                jn = (j + 1) % m
                faces.append(self.bm.faces.new((r0[j], r0[jn], r1[jn], r1[j])))
            self._tag_faces(faces, m_name)
        if cap_ends:
            m0 = mat_name[0] if isinstance(mat_name, list) else mat_name
            m1 = mat_name[-1] if isinstance(mat_name, list) else mat_name
            f0 = self.bm.faces.new(list(reversed(v_rings[0])))
            f1 = self.bm.faces.new(v_rings[-1])
            self._tag_faces([f0], m0)
            self._tag_faces([f1], m1)

    def finish(self, parent: bpy.types.Object, col: bpy.types.Collection,
               smooth: bool = True, sharp_deg: float = 42.0) -> bpy.types.Object:
        bmesh.ops.remove_doubles(self.bm, verts=self.bm.verts[:], dist=1e-4)
        bmesh.ops.dissolve_degenerate(self.bm, dist=1e-4, edges=self.bm.edges[:])
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces[:])
        # Triangulate n-gons > 4 verts so game/glTF export is 100% clean quads & tris
        ngons = [f for f in self.bm.faces if len(f.verts) > 4]
        if ngons:
            bmesh.ops.triangulate(self.bm, faces=ngons)
        box_project_uv(self.bm, scale=0.12)
        for f in self.bm.faces:
            f.smooth = smooth
        if smooth:
            thresh = math.radians(sharp_deg)
            for e in self.bm.edges:
                if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > thresh:
                    e.smooth = False
        mesh = bpy.data.meshes.new(self.obj_name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mname in self.mats:
            mesh.materials.append(get_mat(mname))
        obj = bpy.data.objects.new(self.obj_name, mesh)
        obj.parent = parent
        col.objects.link(obj)
        return obj


def make_root(name: str, loc: tuple[float, float, float], col: bpy.types.Collection) -> bpy.types.Object:
    root = bpy.data.objects.new(name, None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 1.5
    root.location = loc
    col.objects.link(root)
    return root


def add_marker(name: str, pos: tuple[float, float, float], parent: bpy.types.Object, col: bpy.types.Collection) -> None:
    em = bpy.data.objects.new(name, None)
    em.empty_display_type = "ARROWS"
    em.empty_display_size = 0.8
    em.location = pos
    em.parent = parent
    col.objects.link(em)


def add_col_box(name: str, size: tuple[float, float, float], center: tuple[float, float, float],
                parent: bpy.types.Object, col: bpy.types.Collection) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(center) @ Matrix.Diagonal((*size, 1.0)))
    box_project_uv(bm)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(get_mat("ufo_obsidian"))
    obj = bpy.data.objects.new(name, mesh)
    obj.parent = parent
    obj.display_type = "WIRE"
    obj.hide_render = True
    col.objects.link(obj)
    return obj


# ==============================================================================
# ROW 1: ALIEN / POP-FICTION UFO ARMADA
# ==============================================================================

def build_ufo_bell(col: bpy.types.Collection, loc: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    """~19m Haunebu / Adamski Stepped Bell Scout with spinning porthole collar & 3 condenser spheres."""
    root = make_root("UfoBell", loc, col)

    # 1. Stepped bronze & obsidian bell hull
    b = PartBuilder("UfoBell_Hull")
    prof = [
        (0.0, -2.55, "ufo_obsidian"),
        (3.2, -2.55, "ufo_obsidian"),
        (3.6, -2.15, "ufo_slate"),
        (7.2, -2.10, "ufo_bronze"),
        (9.2, -1.35, "ufo_bronze"),
        (9.6, -0.75, "ufo_slate"),
        (9.4, -0.25, "ufo_crimson"),
        (8.0,  0.35, "ufo_bronze"),
        (6.4,  1.25, "ufo_bronze"),
        (5.6,  2.15, "ufo_slate"),
        (5.4,  3.15, "ufo_slate"),
        (4.6,  4.45, "ufo_bronze"),
        (3.4,  5.35, "ufo_obsidian"),
        (2.4,  5.55, "ufo_obsidian"),
        (0.0,  5.55, "ufo_obsidian"),
    ]
    b.add_lathe(prof, 36, "ufo_bronze", axis="Z")

    # 12 radial cooling strakes on flared skirt
    for i in range(12):
        a = 2.0 * math.pi * (i + 0.5) / 12.0
        r = 7.4
        b.add_box((r * math.cos(a), r * math.sin(a), 0.72), (0.36, 1.85, 0.24), "ufo_obsidian",
                  rot_euler=(-0.38, 0.0, a - math.pi * 0.5), bevel=0.04)

    # 3 suspended Adamski chrome condenser spheres seated cleanly into ventral wells
    for i in range(3):
        a = math.pi * 0.5 + i * (2.0 * math.pi / 3.0)
        sx, sy = 5.5 * math.cos(a), 5.5 * math.sin(a)
        b.add_cyl((sx, sy, -2.15), 2.15, 1.85, 0.70, 18, "ufo_obsidian", "Z")
        b.add_sphere((sx, sy, -2.85), 1.65, 18, 12, "ufo_chrome")

    # Twin forward rim needle cannons
    for sx in (-3.6, 3.6):
        b.add_sphere((sx, 8.5, -0.80), 0.78, 14, 10, "ufo_obsidian", scale=(1.0, 1.35, 0.85))
        b.add_cyl((sx, 9.8, -0.80), 0.24, 0.18, 2.40, 12, "ufo_titanium", "Y")
        b.add_cyl((sx, 10.9, -0.80), 0.30, 0.26, 0.36, 12, "glow_teal", "Y")
    b.finish(root, col, sharp_deg=40.0)

    # 2. Spinning porthole collar (`Saucer_Rim`)
    rim = PartBuilder("Saucer_Rim")
    rim.add_lathe([
        (5.35, 2.05, "ufo_obsidian"),
        (5.82, 2.22, "ufo_obsidian"),
        (5.88, 2.65, "ufo_obsidian"),
        (5.82, 3.08, "ufo_obsidian"),
        (5.35, 3.22, "ufo_obsidian"),
    ], 32, "ufo_obsidian", axis="Z", closed_loop=True)
    for i in range(16):
        a = 2.0 * math.pi * (i + 0.5) / 16.0
        r = 5.86
        rim.add_box((r * math.cos(a), r * math.sin(a), 2.65), (0.82, 0.24, 0.46),
                    "glow_teal" if i % 2 == 0 else "glow_amber", rot_euler=(0.0, 0.0, a + math.pi * 0.5))
    rim.finish(root, col, sharp_deg=38.0)

    # 3. Glass cupola + spire + ventral emitter
    dome = PartBuilder("UfoBell_Dome")
    dome.add_sphere((0.0, 0.0, 5.50), 2.35, 24, 12, "ufo_glass_teal", scale=(1.0, 1.0, 0.82), top_only=True)
    dome.add_cyl((0.0, 0.0, 8.05), 0.22, 0.07, 1.65, 10, "ufo_chrome", "Z")
    dome.add_sphere((0.0, 0.0, 8.95), 0.36, 12, 8, "glow_teal")
    # Ventral stepped emitter dish (clean convex-ish lens, zero coplanar cap overlap)
    dome.add_lathe([
        (0.0, -3.15, "glow_teal"),
        (1.85, -2.95, "glow_teal"),
        (2.55, -2.52, "ufo_obsidian"),
        (2.45, -2.32, "ufo_obsidian"),
        (0.0, -2.32, "ufo_obsidian"),
    ], 24, "glow_teal", axis="Z")
    dome.finish(root, col, sharp_deg=42.0)

    add_marker("Marker_MuzzleL", (-3.6, 11.1, -0.80), root, col)
    add_marker("Marker_MuzzleR", ( 3.6, 11.1, -0.80), root, col)
    add_marker("Marker_Center", (0.0, 0.0, 1.4), root, col)
    add_col_box("UfoBell-colonly", (19.2, 20.5, 11.5), (0.0, 0.5, 2.5), root, col)
    return root


def build_ufo_triangle(col: bpy.types.Collection, loc: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    """~30m Aurora Black Triangle: stepped stealth chevron delta, ruby canopy, 3 corner orbs & spinning field core."""
    root = make_root("UfoTriangle", loc, col)
    b = PartBuilder("UfoTriangle_Hull")

    # 6-point clipped chevron delta (notched nose & clipped wingtips so silhouette is razor-sharp)
    def delta_ring(sx: float, sy: float, z: float) -> list[tuple[float, float, float]]:
        pts_2d = [
            ( -1.1,  15.6),
            (-14.8,  -8.2),
            (-13.2, -10.8),
            (  0.0,  -7.6),  # swept W-notch trailing edge!
            ( 13.2, -10.8),
            ( 14.8,  -8.2),
            (  1.1,  15.6),
        ]
        return [(x * sx, y * sy, z) for x, y in pts_2d]

    b.add_loft([
        delta_ring(0.72, 0.72, -1.15),
        delta_ring(0.96, 0.96, -0.45),
        delta_ring(1.00, 1.00,  0.05),
        delta_ring(0.90, 0.90,  0.65),
        delta_ring(0.56, 0.58,  1.35),
    ], ["ufo_obsidian", "ufo_slate", "ufo_slate", "ufo_obsidian"], cap_ends=True)

    # Dorsal stepped stealth spine & radiator louvers
    b.add_box((0.0, 1.8, 1.55), (3.2, 13.5, 0.65), "ufo_slate", bevel=0.08)
    for k in range(6):
        yy = -3.8 + k * 1.45
        b.add_box((0.0, yy, 1.92), (2.3, 0.42, 0.22), "ufo_obsidian", bevel=0.03)
        b.add_box((0.0, yy, 1.98), (1.6, 0.12, 0.14), "glow_red")

    # Wing-chord recessed dark trenches + crimson trim strips
    for sx in (-1.0, 1.0):
        ang = sx * 0.52
        b.add_box((sx * 6.4, 1.2, 1.02), (1.15, 13.0, 0.34), "ufo_obsidian", rot_euler=(0.0, sx * 0.08, ang), bevel=0.04)
        b.add_box((sx * 6.4, 1.2, 1.18), (0.24, 11.4, 0.10), "ufo_crimson", rot_euler=(0.0, sx * 0.08, ang))

    # 3 recessed ventral field-condenser orbs (nose + port/starboard wingtips)
    orb_pts = [(0.0, 10.2), (-9.6, -6.2), (9.6, -6.2)]
    for ox, oy in orb_pts:
        b.add_cyl((ox, oy, -0.82), 1.85, 1.55, 0.68, 18, "ufo_slate", "Z")
        b.add_sphere((ox, oy, -1.12), 1.28, 16, 10, "glow_orb", scale=(1.0, 1.0, 0.65))

    # Twin forward mandible pulse lances
    for sx in (-3.2, 3.2):
        b.add_box((sx, 11.4, -0.05), (1.15, 4.2, 0.58), "ufo_slate", bevel=0.06)
        b.add_cyl((sx, 13.8, -0.05), 0.26, 0.20, 1.4, 10, "ufo_titanium", "Y")
        b.add_cyl((sx, 14.55, -0.05), 0.30, 0.26, 0.28, 10, "glow_red", "Y")

    b.finish(root, col, sharp_deg=32.0)

    # Faceted smoked-ruby dorsal sensor canopy
    dome = PartBuilder("UfoTriangle_Dome")
    dome.add_cyl((0.0, 3.6, 1.98), 2.05, 1.15, 0.62, 6, "ufo_glass_ruby", "Z")
    dome.add_sphere((0.0, -0.6, -1.32), 2.15, 20, 10, "glow_red", scale=(1.0, 1.0, 0.45))
    dome.finish(root, col, sharp_deg=34.0)

    # Spinning ventral gravitic turbine ring (`Saucer_Rim`)
    rim = PartBuilder("Saucer_Rim")
    rim.add_lathe([
        (2.45, -1.32, "ufo_obsidian"),
        (3.65, -1.25, "ufo_slate"),
        (3.75, -0.95, "ufo_slate"),
        (2.45, -0.95, "ufo_obsidian"),
    ], 24, "ufo_slate", axis="Z", closed_loop=True)
    for i in range(8):
        a = 2.0 * math.pi * i / 8.0
        rim.add_box((3.10 * math.cos(a), 3.10 * math.sin(a), -1.32), (0.45, 0.85, 0.18), "glow_red", rot_euler=(0, 0, a))
    rim.finish(root, col, sharp_deg=36.0)

    add_marker("Marker_MuzzleL", (-3.2, 14.8, -0.05), root, col)
    add_marker("Marker_MuzzleR", ( 3.2, 14.8, -0.05), root, col)
    add_marker("Marker_Center", (0.0, 1.0, 0.2), root, col)
    add_col_box("UfoTriangle-colonly", (29.6, 26.8, 4.2), (0.0, 2.2, 0.3), root, col)
    return root


def build_ufo_manta(col: bpy.types.Collection, loc: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    """~29m Devil-Ray Bio-Metallic Interceptor: arched crescent wings, cephalic horn cannons & tail stinger."""
    root = make_root("UfoManta", loc, col)
    b = PartBuilder("UfoManta_Hull")

    # Central bio-armored fuselage loft (-Y tail root to +Y brow)
    def body_ring(y: float, rx: float, zt: float, zb: float, segs: int = 16) -> list[tuple[float, float, float]]:
        pts = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ca, sa = math.cos(a), math.sin(a)
            z = (zt * sa) if sa >= 0 else (-zb * sa)
            pts.append((rx * ca, y, z))
        return pts

    b.add_loft([
        body_ring(-9.8, 0.85, 0.65, -0.50),
        body_ring(-5.5, 2.85, 1.45, -0.95),
        body_ring( 0.5, 4.65, 2.05, -1.25),
        body_ring( 5.8, 4.10, 1.65, -0.95),
        body_ring( 9.2, 2.55, 0.95, -0.55),
        body_ring(10.6, 1.10, 0.42, -0.25),
    ], ["ufo_slate", "ufo_verdigris", "ufo_verdigris", "ufo_slate", "ufo_obsidian"], cap_ends=True)

    # Swept arched devil-ray wings (cambered upward at mid-span, curving sharply downward at wingtips!)
    for sx in (-1.0, 1.0):
        w_stations = []
        # (x_abs, y_lead, y_trail, z_arch, thick)
        specs = [
            ( 3.2,  6.2, -5.8,  0.35, 0.95),
            ( 7.6,  4.8, -6.6,  1.15, 0.68),
            (11.4,  1.6, -8.2,  0.75, 0.42),
            (14.4, -3.2, -9.8, -0.85, 0.18),
        ]
        for x_a, yl, yt, za, th in specs:
            ym = 0.5 * (yl + yt)
            ring = [
                (sx * x_a, yl, za),
                (sx * x_a, ym + 0.22 * (yl - yt), za + th),
                (sx * x_a, yt, za + th * 0.15),
                (sx * x_a, ym - 0.15 * (yl - yt), za - th * 0.65),
            ]
            if sx < 0:
                ring = list(reversed(ring))
            w_stations.append(ring)
        b.add_loft(w_stations, ["ufo_verdigris", "ufo_slate", "ufo_obsidian"], cap_ends=True)

        # Glowing teal gill-slits along mid-wing dorsal shoulder
        for k in range(4):
            gy = 2.4 - k * 1.65
            b.add_box((sx * 5.8, gy, 1.08 - k * 0.04), (1.55, 0.28, 0.18), "glow_teal",
                      rot_euler=(0.0, sx * (-0.12), sx * (-0.28)))

        # Forward cephalic horn mandible + plasma tip
        horn_rings = []
        for hy, hr, hz, hox in [
            ( 7.6, 0.85,  0.10, 2.35),
            (10.5, 0.58,  0.05, 3.05),
            (13.2, 0.32, -0.05, 3.15),
        ]:
            ring = []
            for s in range(10):
                a = 2.0 * math.pi * s / 10
                ring.append((sx * hox + hr * math.cos(a), hy, hz + hr * 0.85 * math.sin(a)))
            if sx < 0:
                ring = list(reversed(ring))
            horn_rings.append(ring)
        b.add_loft(horn_rings, ["ufo_obsidian", "ufo_bronze"], cap_ends=True)
        b.add_sphere((sx * 3.15, 13.45, -0.05), 0.34, 12, 8, "glow_teal")

    # Articulated segmented whip-tail & glowing crimson stinger (-Y aft)
    for k in range(5):
        ty = -10.2 - k * 1.35
        tz = 0.15 + k * 0.18
        r_seg = 0.68 - k * 0.09
        b.add_cyl((0.0, ty, tz), r_seg, r_seg * 0.84, 1.15, 12, "ufo_obsidian" if k % 2 == 0 else "ufo_bronze", "Y")
    b.add_octahedron((0.0, -16.8, 1.05), 0.48, 1.25, 0.42, "glow_red")

    b.finish(root, col, sharp_deg=42.0)

    # Cyclops teal visor dome
    dome = PartBuilder("UfoManta_Dome")
    dome.add_sphere((0.0, 5.2, 1.48), 2.10, 22, 12, "ufo_glass_teal", scale=(1.15, 1.55, 0.58), top_only=True)
    dome.finish(root, col, sharp_deg=44.0)

    # Spinning ventral vortex ring (`Saucer_Rim`)
    rim = PartBuilder("Saucer_Rim")
    rim.add_lathe([
        (1.85, -1.28, "ufo_obsidian"),
        (2.85, -1.18, "ufo_bronze"),
        (2.92, -0.92, "ufo_bronze"),
        (1.85, -0.92, "ufo_obsidian"),
    ], 24, "ufo_bronze", axis="Z", closed_loop=True)
    for i in range(10):
        a = 2.0 * math.pi * i / 10.0
        rim.add_box((2.40 * math.cos(a), 2.40 * math.sin(a), -1.28), (0.36, 0.72, 0.16), "glow_teal", rot_euler=(0, 0, a))
    rim.finish(root, col, sharp_deg=38.0)

    add_marker("Marker_MuzzleL", (-3.15, 13.9, -0.05), root, col)
    add_marker("Marker_MuzzleR", ( 3.15, 13.9, -0.05), root, col)
    add_marker("Marker_Center", (0.0, 1.5, 0.4), root, col)
    add_col_box("UfoManta-colonly", (28.8, 29.0, 4.8), (0.0, -1.2, 0.2), root, col)
    return root


def build_ufo_tripod(col: bpy.types.Collection, loc: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    """~31m Martian Tripod Harvester: bronze/verdigris hooded carapace, crimson heat-ray eye & 3 swept talon booms."""
    root = make_root("UfoTripod", loc, col)
    b = PartBuilder("UfoTripod_Hull")

    # Sculpted 3-lobed asymmetric-organic war-hood (-Y aft to +Y prow cowl)
    hood_stations = []
    for y, rx, zt, zb in [
        ( -6.8, 2.6, 1.8, -1.1),
        ( -2.2, 5.8, 3.4, -1.6),
        (  3.5, 6.8, 3.8, -1.8),
        (  8.8, 5.2, 2.6, -1.5),
        ( 12.2, 2.8, 1.2, -0.9),
        ( 13.4, 1.1, 0.4, -0.3),
    ]:
        ring = []
        for s in range(20):
            a = 2.0 * math.pi * s / 20
            ca, sa = math.cos(a), math.sin(a)
            # Subtle 3-lobed armoured crest ridge on top
            ridge = 1.0 + 0.12 * max(0.0, math.cos(3.0 * a - math.pi * 0.5))
            z = (zt * sa * ridge) if sa >= 0 else (-zb * sa)
            ring.append((rx * ca, y, z))
        hood_stations.append(ring)
    b.add_loft(hood_stations, ["ufo_obsidian", "ufo_bronze", "ufo_verdigris", "ufo_bronze", "ufo_obsidian"], cap_ends=True)

    # Three swept articulated Harvester Talon-Booms trailing aft (1 dorsal-keel + 2 wide lateral legs)
    leg_angles = [math.pi * 0.5, math.pi * 0.5 + 2.0 * math.pi / 3.0, math.pi * 0.5 + 4.0 * math.pi / 3.0]
    for li, ang in enumerate(leg_angles):
        ca, sa = math.cos(ang), math.sin(ang)
        leg_pts = [
            (3.8 * ca,  0.5, 1.2 * sa, 1.15),
            (7.8 * ca, -3.5, 3.8 * sa, 0.92),
            (9.6 * ca, -9.8, 4.6 * sa, 0.68),
            (7.2 * ca, -15.8, 3.0 * sa, 0.42),
            (4.8 * ca, -18.4, 1.6 * sa, 0.16),
        ]
        l_rings = []
        for lx, ly, lz, lr in leg_pts:
            ring = []
            for s in range(8):
                a = 2.0 * math.pi * s / 8
                ring.append((lx + lr * math.cos(a), ly, lz + lr * math.sin(a)))
            l_rings.append(ring)
        b.add_loft(l_rings, ["ufo_obsidian", "ufo_bronze", "ufo_verdigris", "ufo_obsidian"], cap_ends=True)
        # Joint collar + glowing teal plasma node at each knee
        b.add_sphere((7.8 * ca, -3.5, 3.8 * sa), 1.12, 12, 8, "ufo_obsidian")
        b.add_sphere((9.6 * ca, -9.8, 4.6 * sa), 0.85, 12, 8, "glow_teal")

    # Twin forward cowl blasters flanking the heat-ray eye
    for sx in (-3.5, 3.5):
        b.add_cyl((sx, 11.4, -0.60), 0.55, 0.38, 3.0, 12, "ufo_obsidian", "Y")
        b.add_cyl((sx, 13.0, -0.60), 0.34, 0.30, 0.40, 12, "glow_red", "Y")

    b.finish(root, col, sharp_deg=40.0)

    # Burning cyclopean crimson Heat-Ray Eye under prow brow + emerald dorsal sensor dome
    eye = PartBuilder("UfoTripod_Emitter")
    eye.add_cyl((0.0, 12.2, -0.35), 1.75, 1.45, 1.10, 20, "ufo_obsidian", "Y")
    eye.add_sphere((0.0, 12.65, -0.35), 1.32, 18, 12, "glow_red", scale=(1.1, 0.55, 0.85))
    eye.add_sphere((0.0, 2.2, 3.55), 2.15, 20, 10, "ufo_glass_teal", scale=(1.0, 1.35, 0.65), top_only=True)
    eye.finish(root, col, sharp_deg=42.0)

    # Spinning ventral harvester iris (`Saucer_Rim`)
    rim = PartBuilder("Saucer_Rim")
    rim.add_lathe([
        (1.65, -1.95, "ufo_obsidian"),
        (3.15, -1.85, "ufo_bronze"),
        (3.25, -1.45, "ufo_bronze"),
        (1.65, -1.45, "ufo_obsidian"),
    ], 24, "ufo_bronze", axis="Z", closed_loop=True)
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0
        rim.add_box((2.50 * math.cos(a), 2.50 * math.sin(a), -1.95), (0.52, 0.95, 0.22), "glow_teal", rot_euler=(0, 0, a))
    rim.finish(root, col, sharp_deg=38.0)

    add_marker("Marker_MuzzleL", (-3.5, 13.4, -0.60), root, col)
    add_marker("Marker_MuzzleR", ( 3.5, 13.4, -0.60), root, col)
    add_marker("Marker_Center", (0.0, 1.0, 0.8), root, col)
    add_col_box("UfoTripod-colonly", (20.5, 31.5, 10.5), (0.0, -2.5, 1.2), root, col)
    return root


def build_ufo_cigar(col: bpy.types.Collection, loc: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    """~44m Nautilus Torpedo Dreadnought: brushed chrome hull, amber gallery, blister turrets & axial spinning collar."""
    root = make_root("UfoCigar", loc, col)
    b = PartBuilder("UfoCigar_Hull")

    # Stepped torpedo hull along +Y (-22 to +22)
    prof = [
        (0.0, -22.0, "glow_red"),
        (2.1, -21.6, "glow_red"),
        (2.6, -20.8, "ufo_obsidian"),
        (4.1, -18.5, "ufo_slate"),
        (4.9, -14.5, "ufo_chrome"),
        (5.4,  -7.5, "ufo_chrome"),
        (5.4,   7.5, "ufo_chrome"),
        (4.9,  14.5, "ufo_chrome"),
        (4.1,  18.5, "ufo_slate"),
        (2.6,  20.8, "ufo_obsidian"),
        (2.1,  21.6, "glow_red"),
        (0.0,  22.0, "glow_red"),
    ]
    b.add_lathe(prof, 32, "ufo_chrome", axis="Y")

    # Dorsal & ventral swept stabilizer fins at stern
    for sz in (-1.0, 1.0):
        b.add_box((0.0, -14.8, sz * 5.2), (0.55, 8.8, 2.6), "ufo_slate",
                  rot_euler=(sz * (-0.18), 0.0, 0.0), bevel=0.08)
        b.add_box((0.0, -14.8, sz * 6.55), (0.24, 7.2, 0.22), "ufo_crimson")

    # Recessed dark equatorial observation galleries + warm amber portholes along both flanks
    for sx in (-1.0, 1.0):
        b.add_box((sx * 5.18, 0.0, 0.0), (0.65, 27.5, 1.55), "ufo_obsidian", bevel=0.06)
        for py in range(-12, 13, 3):
            if abs(py) <= 2:
                continue  # Leave clearance for spinning central gravitic collar!
            b.add_box((sx * 5.52, float(py), 0.0), (0.16, 1.45, 0.52), "glow_amber")
        # Forward cheek heavy laser pods
        b.add_box((sx * 4.65, 13.6, 0.0), (1.15, 4.4, 1.05), "ufo_slate", bevel=0.08)
        b.add_cyl((sx * 4.85, 16.2, 0.0), 0.34, 0.26, 1.6, 12, "ufo_titanium", "Y")
        b.add_cyl((sx * 4.85, 17.05, 0.0), 0.38, 0.34, 0.32, 12, "glow_red", "Y")

    # Dorsal & ventral twin-barrelled blister turrets fore & aft
    for sz in (-1.0, 1.0):
        for py in (-8.5, 8.5):
            b.add_cyl((0.0, py, sz * 5.05), 2.15, 1.55, 1.05, 16, "ufo_slate", "Z")
            b.add_sphere((0.0, py, sz * 5.55), 1.15, 14, 10, "ufo_obsidian", scale=(1.0, 1.2, 0.7))
            for bx in (-0.48, 0.48):
                b.add_cyl((bx, py + 1.45, sz * 5.65), 0.16, 0.12, 1.85, 8, "ufo_titanium", "Y")

    b.finish(root, col, sharp_deg=40.0)

    # Axial barrel-rolling gravitic field ring (`Saucer_RotorZ` -> spins around ship's +Y / Godot -Z axis!)
    rot_z = PartBuilder("Saucer_RotorZ")
    rot_z.add_lathe([
        (5.85, -1.45, "ufo_obsidian"),
        (6.85, -1.10, "ufo_slate"),
        (7.05,  0.00, "ufo_bronze"),
        (6.85,  1.10, "ufo_slate"),
        (5.85,  1.45, "ufo_obsidian"),
    ], 32, "ufo_slate", axis="Y", closed_loop=True)
    for i in range(12):
        a = 2.0 * math.pi * i / 12.0
        r = 7.06
        rot_z.add_box((r * math.cos(a), 0.0, r * math.sin(a)), (0.55, 1.25, 0.32),
                      "glow_red" if i % 2 == 0 else "glow_amber", rot_euler=(0.0, -a, 0.0))
    rot_z.finish(root, col, sharp_deg=38.0)

    add_marker("Marker_MuzzleL", (-4.85, 17.4, 0.0), root, col)
    add_marker("Marker_MuzzleR", ( 4.85, 17.4, 0.0), root, col)
    add_marker("Marker_Center", (0.0, 0.0, 0.0), root, col)
    add_col_box("UfoCigar-colonly", (14.2, 44.0, 13.5), (0.0, 0.0, 0.0), root, col)
    return root


# ==============================================================================
# ROW 2: ANCIENT RING-WORLD AUTOMATONS (PRECURSOR SENTINELS)
# ==============================================================================

def _add_ring_band(pb: PartBuilder, r_in: float, r_out: float, half_h: float, segs: int,
                   mat_body: str, mat_trim: str, mat_glow: str, axis: str = "Z", n_slits: int = 12) -> None:
    """Build a bevelled ancient armillary ring along Z, Y, or X with gold rims & glowing rune slits."""
    prof = [
        (r_in, -half_h * 0.72, mat_trim),
        (r_in + (r_out - r_in) * 0.25, -half_h, mat_body),
        (r_out - (r_out - r_in) * 0.18, -half_h, mat_body),
        (r_out, -half_h * 0.55, mat_trim),
        (r_out,  half_h * 0.55, mat_trim),
        (r_out - (r_out - r_in) * 0.18,  half_h, mat_body),
        (r_in + (r_out - r_in) * 0.25,  half_h, mat_body),
        (r_in,  half_h * 0.72, mat_trim),
    ]
    pb.add_lathe(prof, segs, mat_body, axis=axis, closed_loop=True)
    for i in range(n_slits):
        a = 2.0 * math.pi * (i + 0.5) / n_slits
        r_m = r_out + 0.02
        if axis == "Z":
            pb.add_box((r_m * math.cos(a), r_m * math.sin(a), 0.0), (0.22, 0.95, half_h * 0.72),
                       mat_glow, rot_euler=(0.0, 0.0, a))
        elif axis == "Y":
            pb.add_box((r_m * math.cos(a), 0.0, r_m * math.sin(a)), (0.22, half_h * 0.72, 0.95),
                       mat_glow, rot_euler=(0.0, -a, 0.0))
        else:
            pb.add_box((0.0, r_m * math.cos(a), r_m * math.sin(a)), (half_h * 0.72, 0.22, 0.95),
                       mat_glow, rot_euler=(a, 0.0, 0.0))


def build_auto_sentinel(col: bpy.types.Collection, loc: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    """~22m Orrery Gyro-Sentinel: Core Crystal octahedron inside twin counter-spinning astrolabe rings & lance prongs."""
    root = make_root("AutoSentinel", loc, col)

    # 1. Static polar basalt/ivory frame + Core Crystal + twin forward tuning-fork lance prongs
    b = PartBuilder("AutoSentinel_Hull")
    # Faceted Core Crystal singularity at origin + polar containment needles
    b.add_octahedron((0.0, 0.0, 0.0), 2.35, 2.35, 3.45, "glow_crystal")
    for sz in (-1.0, 1.0):
        b.add_cyl((0.0, 0.0, sz * 4.8), 1.05, 0.45, 2.2, 8, "anc_gold", "Z")
        b.add_box((0.0, -1.8, sz * 6.35), (1.28, 6.8, 0.72), "anc_ivory", bevel=0.06)
    # Aft crescent spine joining top & bottom polar crowns
    for k in range(5):
        a = math.radians(-52 + k * (104.0 / 4.0))
        ry, rz = -8.6 * math.cos(a), 6.2 * math.sin(a)
        b.add_box((0.0, ry, rz), (1.62, 2.0, 1.55), "anc_basalt" if k % 2 else "anc_ivory",
                  rot_euler=(-a, 0.0, 0.0), bevel=0.06)
    # Single continuous cross-arm bridging both tuning-fork lances to aft spine
    b.add_box((0.0, -5.2, 0.0), (7.2, 1.25, 0.84), "anc_basalt", bevel=0.06)
    for sx in (-3.6, 3.6):
        b.add_box((sx, 3.2, 0.0), (1.02, 13.5, 1.18), "anc_ivory", bevel=0.08)
        b.add_box((sx, 3.6, 0.0), (1.22, 8.2, 0.44), "anc_basalt", bevel=0.04)
        b.add_box((sx, 9.8, 0.0), (0.62, 2.6, 0.62), "anc_gold", bevel=0.04)
        b.add_octahedron((sx, 11.4, 0.0), 0.36, 0.85, 0.36, "glow_crystal")
    b.finish(root, col, sharp_deg=36.0)

    # 2. Outer horizontal astrolabe ring (`Saucer_Rim` -> spins around vertical Z!)
    rim = PartBuilder("Saucer_Rim")
    _add_ring_band(rim, 9.2, 10.6, 0.68, 36, "anc_ivory", "anc_gold", "glow_crystal", axis="Z", n_slits=16)
    rim.finish(root, col, sharp_deg=36.0)

    # 3. Inner barrel-rolling armillary ring (`Saucer_RotorZ` -> spins around longitudinal Y!)
    rot_z = PartBuilder("Saucer_RotorZ")
    _add_ring_band(rot_z, 5.4, 6.35, 0.52, 28, "anc_basalt", "anc_gold", "glow_solar", axis="Y", n_slits=12)
    rot_z.finish(root, col, sharp_deg=36.0)

    add_marker("Marker_MuzzleL", (-3.6, 12.2, 0.0), root, col)
    add_marker("Marker_MuzzleR", ( 3.6, 12.2, 0.0), root, col)
    add_marker("Marker_Center", (0.0, 0.0, 0.0), root, col)
    add_col_box("AutoSentinel-colonly", (21.2, 22.8, 13.5), (0.0, 1.0, 0.0), root, col)
    return root


def build_auto_seraph(col: bpy.types.Collection, loc: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    """~28m Ophanim 6-Wing Seraph Interceptor: radial geometric blade-wings around a Solar-Crystal Eye & spinning halo."""
    root = make_root("AutoSeraph", loc, col)

    b = PartBuilder("AutoSeraph_Hull")
    # Central Ophanim Eye Core
    b.add_sphere((0.0, 0.0, 0.0), 3.15, 24, 16, "anc_ivory", scale=(1.0, 1.15, 1.0))
    b.add_cyl((0.0, 2.85, 0.0), 2.15, 1.75, 1.2, 20, "anc_gold", "Y")
    b.add_sphere((0.0, 3.35, 0.0), 1.55, 18, 12, "glow_solar", scale=(1.0, 0.55, 1.0))
    b.add_octahedron((0.0, -3.8, 0.0), 1.15, 2.2, 1.15, "glow_crystal")

    # 6 swept geometric Seraph blade-wings arranged radially around the Y axis
    for i in range(6):
        ang = math.radians(30.0 + i * 60.0)
        rot_y = Matrix.Rotation(ang, 4, "Y")
        # Loft a sleek forward-swept blade along local +X, then transform by rot_y
        stations_local = [
            [( 2.8,  1.8, -0.32), ( 2.8,  1.8,  0.32), ( 2.8, -2.2,  0.24), ( 2.8, -2.2, -0.24)],
            [( 7.8,  4.8, -0.26), ( 7.8,  4.8,  0.26), ( 7.8, -0.8,  0.18), ( 7.8, -0.8, -0.18)],
            [(12.2,  3.2, -0.16), (12.2,  3.2,  0.16), (12.2, -2.6,  0.12), (12.2, -2.6, -0.12)],
            [(14.4, -0.8, -0.06), (14.4, -0.8,  0.06), (14.4, -3.8,  0.05), (14.4, -3.8, -0.05)],
        ]
        stations_world = [
            [tuple(rot_y @ Vector(p)) for p in st]
            for st in stations_local
        ]
        b.add_loft(stations_world, ["anc_gold", "anc_ivory", "anc_basalt"], cap_ends=True)
        # Glowing turquoise vein along mid-blade
        vp = rot_y @ Vector((8.4, 1.8, 0.0))
        b.add_box(tuple(vp), (7.6, 0.36, 0.58), "glow_crystal", rot_euler=(0.0, ang, 0.28))

    # Twin forward lance emitters flanking the eye
    for sx in (-4.2, 4.2):
        b.add_cyl((sx, 5.2, 0.0), 0.62, 0.38, 6.8, 8, "anc_basalt", "Y")
        b.add_cyl((sx, 8.8, 0.0), 0.45, 0.32, 0.9, 8, "anc_gold", "Y")
        b.add_octahedron((sx, 9.6, 0.0), 0.34, 0.75, 0.34, "glow_solar")

    b.finish(root, col, sharp_deg=34.0)

    # Spinning brass & crystal halo (`Saucer_Rim`)
    rim = PartBuilder("Saucer_Rim")
    _add_ring_band(rim, 5.2, 6.2, 0.44, 32, "anc_basalt", "anc_gold", "glow_crystal", axis="Z", n_slits=12)
    rim.finish(root, col, sharp_deg=36.0)

    add_marker("Marker_MuzzleL", (-4.2, 10.4, 0.0), root, col)
    add_marker("Marker_MuzzleR", ( 4.2, 10.4, 0.0), root, col)
    add_marker("Marker_Center", (0.0, 0.5, 0.0), root, col)
    add_col_box("AutoSeraph-colonly", (27.5, 18.5, 25.5), (0.0, 1.0, 0.0), root, col)
    return root


def build_auto_obelisk(col: bpy.types.Collection, loc: tuple[float, float, float] = (0, 0, 0)) -> bpy.types.Object:
    """~40m Split-Monolith Railgun: parallel carved ivory/basalt tuning-fork slabs, crystal accelerator & spinning halo."""
    root = make_root("AutoObelisk", loc, col)

    b = PartBuilder("AutoObelisk_Hull")
    # Sculpted stepped trapezoidal aft citadel shrine joining the twin monolith prongs
    b.add_loft([
        [(-3.6, -19.8, -1.8), ( 3.6, -19.8, -1.8), ( 3.2, -19.8,  1.8), (-3.2, -19.8,  1.8)],
        [(-6.2, -16.2, -2.9), ( 6.2, -16.2, -2.9), ( 5.4, -16.2,  3.1), (-5.4, -16.2,  3.1)],
        [(-5.8, -10.0, -2.7), ( 5.8, -10.0, -2.7), ( 5.0, -10.0,  2.8), (-5.0, -10.0,  2.8)],
        [(-4.6,  -8.2, -2.1), ( 4.6,  -8.2, -2.1), ( 4.0,  -8.2,  2.1), (-4.0,  -8.2,  2.1)],
    ], ["anc_gold", "anc_basalt", "anc_ivory"], cap_ends=True)
    b.add_box((0.0, -13.4, 3.35), (5.8, 5.4, 0.85), "anc_gold", bevel=0.08)
    b.add_octahedron((0.0, -20.4, 0.0), 1.85, 2.2, 1.65, "glow_solar")

    # Twin parallel carved monolith railgun slabs (-16m to +19.5m)
    for sx in (-1.0, 1.0):
        px = sx * 3.55
        slabs = [
            [(px - sx * 0.9, -15.5, -2.4), (px + sx * 1.4, -15.5, -2.1), (px + sx * 1.4, -15.5,  2.1), (px - sx * 0.9, -15.5,  2.4)],
            [(px - sx * 0.8,   4.0, -2.1), (px + sx * 1.2,   4.0, -1.8), (px + sx * 1.2,   4.0,  1.8), (px - sx * 0.8,   4.0,  2.1)],
            [(px - sx * 0.6,  16.5, -1.3), (px + sx * 0.8,  16.5, -1.1), (px + sx * 0.8,  16.5,  1.1), (px - sx * 0.6,  16.5,  1.3)],
            [(px - sx * 0.4,  19.6, -0.6), (px + sx * 0.4,  19.6, -0.5), (px + sx * 0.4,  19.6,  0.5), (px - sx * 0.4,  19.6,  0.6)],
        ]
        if sx < 0:
            slabs = [list(reversed(r)) for r in slabs]
        b.add_loft(slabs, ["anc_ivory", "anc_ivory", "anc_gold"], cap_ends=True)

        # Carved basalt & glowing turquoise exterior relief channels along each monolith flank
        b.add_box((px + sx * 1.15, 0.5, 0.0), (0.45, 26.0, 1.15), "anc_basalt", bevel=0.05)
        for ky in range(-9, 14, 4):
            b.add_box((px + sx * 1.40, float(ky), 0.0), (0.14, 2.2, 0.44), "glow_crystal")
        # Inner accelerator rail glow
        b.add_box((px - sx * 0.82, 2.5, 0.0), (0.24, 30.0, 0.48), "glow_crystal")

    # 5 suspended Core-Crystal accelerator rings down the central tuning-fork trench (buried into monoliths)
    for ky in (-5.0, 0.0, 5.0, 10.0, 15.0):
        b.add_box((0.0, ky, 0.0), (6.6, 0.55, 0.55), "anc_gold", bevel=0.04)
        b.add_cyl((0.0, ky, 0.0), 1.55, 1.55, 0.42, 8, "anc_basalt", "Y")
        b.add_octahedron((0.0, ky, 0.0), 0.72, 0.55, 0.72, "glow_crystal")

    b.finish(root, col, sharp_deg=32.0)

    # Axial barrel-rolling Astrolabe Halo encircling BOTH monolith slabs (`Saucer_RotorZ`)
    rot_z = PartBuilder("Saucer_RotorZ")
    _add_ring_band(rot_z, 6.8, 8.1, 0.65, 36, "anc_basalt", "anc_gold", "glow_solar", axis="Y", n_slits=16)
    rot_z.finish(root, col, sharp_deg=36.0)

    add_marker("Marker_MuzzleL", (-3.55, 20.2, 0.0), root, col)
    add_marker("Marker_MuzzleR", ( 3.55, 20.2, 0.0), root, col)
    add_marker("Marker_Center", (0.0, 0.0, 0.0), root, col)
    add_col_box("AutoObelisk-colonly", (16.5, 40.5, 16.2), (0.0, 0.0, 0.0), root, col)
    return root


# ==============================================================================
# BUILD & EXPORT PIPELINE
# ==============================================================================

SHIP_BUILDERS = [
    # (func, filename, showcase_xyz)
    (build_ufo_bell,      "ufo_bell.glb",      (-32.0,   0.0, 0.0)),
    (build_ufo_triangle,  "ufo_triangle.glb",  (  0.0,   0.0, 0.0)),
    (build_ufo_manta,     "ufo_manta.glb",     ( 34.0,   0.0, 0.0)),
    (build_ufo_tripod,    "ufo_tripod.glb",    ( 66.0,   0.0, 0.0)),
    (build_ufo_cigar,     "ufo_cigar.glb",     ( 96.0,   0.0, 0.0)),
    (build_auto_sentinel, "auto_sentinel.glb", (  0.0, -42.0, 0.0)),
    (build_auto_seraph,   "auto_seraph.glb",   ( 34.0, -42.0, 0.0)),
    (build_auto_obelisk,  "auto_obelisk.glb",  ( 68.0, -42.0, 0.0)),
]


def export_ship_root(root: bpy.types.Object, filename: str) -> dict:
    saved_loc = root.location.copy()
    root.location = (0.0, 0.0, 0.0)

    # Temporarily ensure clean canonical node names (Saucer_Rim, Saucer_RotorZ, Marker_*) inside exported GLB
    swapped_names: list[tuple[bpy.types.Object, str]] = []
    canonical_prefixes = ("Saucer_Rim", "Saucer_RotorZ", "Saucer_RotorX", "Marker_MuzzleL", "Marker_MuzzleR", "Marker_Center")
    objs = [root] + list(root.children_recursive)
    for o in objs:
        for pref in canonical_prefixes:
            if o.name.startswith(pref + "."):
                blocker = bpy.data.objects.get(pref)
                if blocker and blocker not in objs:
                    swapped_names.append((blocker, blocker.name))
                    blocker.name = f"__tmp_{pref}"
                swapped_names.append((o, o.name))
                o.name = pref
                break

    bpy.context.view_layer.update()

    bpy.ops.object.select_all(action="DESELECT")
    vis_tris = 0
    for o in objs:
        was_hide = o.hide_render
        o.hide_set(False)
        o.select_set(True)
        if o.type == "MESH" and not o.name.endswith("-colonly"):
            vis_tris += sum(len(p.vertices) - 2 for p in o.data.polygons)
        o.hide_render = was_hide

    bpy.context.view_layer.objects.active = root
    out_path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_extras=True,
        export_lights=False,
        export_cameras=False,
    )
    # Restore scene-unique names
    for o, orig_name in reversed(swapped_names):
        o.name = orig_name
    root.location = saved_loc
    bpy.context.view_layer.update()
    return {"file": filename, "root": root.name, "tris": vis_tris, "bytes": os.path.getsize(out_path)}


def build_all(export: bool = True, save_blend: bool = True) -> list[dict]:
    col = bpy.data.collections.get("ENEMY_ARMADA")
    if col is not None:
        for o in list(col.objects):
            bpy.data.objects.remove(o, do_unlink=True)
    else:
        col = bpy.data.collections.new("ENEMY_ARMADA")
        bpy.context.scene.collection.children.link(col)

    for m in list(bpy.data.meshes):
        if m.users == 0:
            bpy.data.meshes.remove(m)

    # Ensure crisp showcase lighting exists if none present
    if not any(o.type == "LIGHT" for o in bpy.context.scene.objects):
        sun_d = bpy.data.lights.new("Armada_KeySun", type="SUN")
        sun_d.energy = 3.2
        sun_d.color = (1.0, 0.96, 0.90)
        sun = bpy.data.objects.new("Armada_KeySun", sun_d)
        sun.rotation_euler = (0.72, 0.25, 0.65)
        col.objects.link(sun)

        fill_d = bpy.data.lights.new("Armada_FillSun", type="SUN")
        fill_d.energy = 1.35
        fill_d.color = (0.62, 0.84, 1.0)
        fill = bpy.data.objects.new("Armada_FillSun", fill_d)
        fill.rotation_euler = (-0.75, -0.35, -2.1)
        col.objects.link(fill)

    report = []
    for fn, fname, pos in SHIP_BUILDERS:
        r = fn(col, pos)
        if export:
            info = export_ship_root(r, fname)
            report.append(info)
        else:
            tris = sum(
                sum(len(p.vertices) - 2 for p in o.data.polygons)
                for o in r.children_recursive
                if o.type == "MESH" and not o.name.endswith("-colonly")
            )
            report.append({"file": fname, "root": r.name, "tris": tris, "bytes": 0})

    if save_blend:
        blend_path = os.path.join(OUT_DIR, "enemy_ufos.blend")
        bpy.ops.wm.save_as_mainfile(filepath=blend_path, copy=True)

    return report


if __name__ == "__main__":
    rep = build_all(export=True, save_blend=True)
    for row in rep:
        print(f"  {row['root']:16s} -> {row['file']:20s} | {row['tris']:5d} tris | {row['bytes']//1024:4d} KB")
