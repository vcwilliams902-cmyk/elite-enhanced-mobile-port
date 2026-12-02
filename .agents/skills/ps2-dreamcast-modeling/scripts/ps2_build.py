"""ps2_build: shape builders that make ONE connected mesh instead of stacked primitives.

Every builder returns a real mesh object with outward normals and no loose geometry.
Units are metres. Convention: an object that will be attached to something else is
built "standing" on the XY plane, growing up +Z, with its origin at the base centre
(see ps2_attach.attach).

Main tools
  profiles:  circle, rounded_rect, superellipse, polygon_from   -> lists of 2D points
  loft:      sweep a cross-section through stations            -> hulls, bodies, limbs, bottles, pipes
  lathe:     spin a (radius, z) profile around Z               -> barrels, columns, lamps, wheels
  slab:      extrude a 2D outline straight up                  -> floors, walls, panels, blades
  extrude_faces / inset_faces / bevel_edges: grow detail out of the same mesh
  mirror_x, union, apply_modifiers, join_into, new_object
"""
import math
import bmesh
import bpy
from mathutils import Vector, Matrix


# ----------------------------------------------------------------------------- profiles
def circle(r=1.0, n=16, start_deg=0.0):
    """n points on a circle, counter-clockwise."""
    a0 = math.radians(start_deg)
    return [(r * math.cos(a0 + 2 * math.pi * i / n), r * math.sin(a0 + 2 * math.pi * i / n)) for i in range(n)]


def superellipse(w=2.0, h=1.0, n=24, power=2.5):
    """Squircle: power 2 = ellipse, 3-4 = boxy with soft corners (the PS2 'pillowed box')."""
    pts = []
    for i in range(n):
        t = 2 * math.pi * i / n
        c, s = math.cos(t), math.sin(t)
        x = (w / 2) * math.copysign(abs(c) ** (2 / power), c)
        y = (h / 2) * math.copysign(abs(s) ** (2 / power), s)
        pts.append((x, y))
    return pts


def rounded_rect(w=2.0, h=1.0, r=0.15, seg=2):
    """Rectangle with chamfered/rounded corners. seg=1 is a 45-degree chamfer."""
    r = max(0.0, min(r, w / 2 - 1e-4, h / 2 - 1e-4))
    pts = []
    corners = [(w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)]
    for cx, cy, a in corners:
        if r <= 1e-6:
            pts.append((cx, cy))
            continue
        for k in range(seg + 1):
            t = math.radians(a + 90 * k / seg)
            pts.append((cx + r * math.cos(t), cy + r * math.sin(t)))
    return pts


def polygon_from(points):
    """Pass-through for hand-made outlines; ensures counter-clockwise order."""
    pts = [tuple(p) for p in points]
    area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    return pts if area > 0 else pts[::-1]


def resample(points, n):
    """Resample a closed 2D outline to exactly n points (needed so loft sections match)."""
    pts = [Vector((p[0], p[1])) for p in points]
    seglen = [(pts[(i + 1) % len(pts)] - pts[i]).length for i in range(len(pts))]
    total = sum(seglen)
    out, i, acc = [], 0, 0.0
    for k in range(n):
        target = total * k / n
        while acc + seglen[i] < target:
            acc += seglen[i]
            i += 1
        t = (target - acc) / seglen[i] if seglen[i] else 0
        p = pts[i].lerp(pts[(i + 1) % len(pts)], t)
        out.append((p.x, p.y))
    return out


# ----------------------------------------------------------------------------- object plumbing
def new_object(name, bm, collection=None, materials=None):
    """bmesh -> linked object. Recalculates outward normals."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in materials or []:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    (collection or bpy.context.scene.collection).objects.link(ob)
    return ob


def apply_modifiers(obj):
    """Bake the modifier stack into the mesh without operators (safe headless and via MCP)."""
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    me = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
    old = obj.data
    obj.modifiers.clear()
    obj.data = me
    me.name = old.name
    if old.users == 0:
        bpy.data.meshes.remove(old)
    return obj


def _boolean_solver():
    ids = [i.identifier for i in bpy.types.BooleanModifier.bl_rna.properties["solver"].enum_items]
    for pref in ("MANIFOLD", "EXACT"):
        if pref in ids:
            return pref
    return ids[0]


def union(target, others, delete_others=True):
    """Boolean-union parts into one watertight shell. Use when parts must read as one cast piece
    (a hull and its cheeks, a torso and its collar). Inputs must be closed meshes."""
    for o in others:
        mod = target.modifiers.new("ps2_union", "BOOLEAN")
        mod.operation = "UNION"
        mod.solver = _boolean_solver()
        mod.object = o
        o.hide_render = True
        o.hide_viewport = True
    apply_modifiers(target)
    if delete_others:
        for o in others:
            bpy.data.objects.remove(o, do_unlink=True)
    return target


def mirror_x(obj, merge=0.0005, bisect=True):
    """Model the +X half, then mirror. bisect=True first cuts away everything past X=0 and snaps the
    cut to exactly X=0, so the seam welds into one closed shell with no slivers."""
    if bisect:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        for v in bm.verts:  # pre-snap near-plane verts so the cut does not make slivers
            if abs(v.co.x) < merge:
                v.co.x = 0.0
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, dist=merge, plane_co=(0, 0, 0), plane_no=(1, 0, 0), clear_inner=True)
        for v in bm.verts:
            if abs(v.co.x) < merge:
                v.co.x = 0.0
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=merge * 0.1)
        # faces lying in the X=0 plane would become internal walls after mirroring
        wall = [f for f in bm.faces if all(abs(v.co.x) < 1e-7 for v in f.verts)]
        if wall:
            bmesh.ops.delete(bm, geom=wall, context="FACES_ONLY")
        bm.to_mesh(obj.data)
        bm.free()
    mod = obj.modifiers.new("ps2_mirror", "MIRROR")
    mod.use_axis = (True, False, False)
    mod.use_clip = True
    mod.use_mirror_merge = True
    mod.merge_threshold = merge
    apply_modifiers(obj)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def join_into(target, parts, delete_parts=True):
    """Merge parts into target's mesh (keeps materials by name). Parts must already be embedded
    in the target (ps2_attach.attach) -- joining never fixes a gap, it only hides it from you."""
    bpy.context.view_layer.update()  # matrix_world is stale right after setting location/rotation
    bm = bmesh.new()
    bm.from_mesh(target.data)
    tmat_names = [m.name if m else None for m in target.data.materials]
    inv = target.matrix_world.inverted()
    for p in parts:
        remap = {}
        for i, m in enumerate(p.data.materials):
            name = m.name if m else None
            if name not in tmat_names:
                target.data.materials.append(m)
                tmat_names.append(name)
            remap[i] = tmat_names.index(name)
        tmp = p.data.copy()
        tmp.transform(inv @ p.matrix_world)
        n0 = len(bm.faces)
        bm.from_mesh(tmp)
        bm.faces.ensure_lookup_table()
        for f in bm.faces[n0:]:
            f.material_index = remap.get(f.material_index, 0)
        bpy.data.meshes.remove(tmp)
    bm.to_mesh(target.data)
    bm.free()
    if delete_parts:
        for p in parts:
            bpy.data.objects.remove(p, do_unlink=True)
    return target


# ----------------------------------------------------------------------------- loft
def station(points2d, pos=(0, 0, 0), sx=1.0, sy=1.0, rot_deg=(0, 0, 0), axis="Y"):
    """One cross-section placed in 3D.
    axis='Y': section lies in the XZ plane at pos (good for hulls/bodies running nose +Y).
    axis='Z': section lies in the XY plane (good for limbs/trunks/columns growing up)."""
    R = Matrix.Rotation(math.radians(rot_deg[0]), 3, "X") @ Matrix.Rotation(math.radians(rot_deg[1]), 3, "Y") @ Matrix.Rotation(math.radians(rot_deg[2]), 3, "Z")
    out = []
    for u, v in points2d:
        local = Vector((u * sx, 0, v * sy)) if axis == "Y" else Vector((u * sx, v * sy, 0))
        out.append(Vector(pos) + R @ local)
    return out


def loft(name, stations, cap_start="fan", cap_end="fan", closed_loop=True, collection=None, materials=None):
    """Skin a list of stations (each a list of 3D points, all the same length) into one mesh.
    cap: 'fan' (centre vertex, best shading on rounded ends), 'ngon', 'point' (collapse to a tip), None."""
    n = len(stations[0])
    assert all(len(s) == n for s in stations), "every station needs the same point count (use resample)"
    bm = bmesh.new()
    rings = [[bm.verts.new(p) for p in s] for s in stations]
    m = n if closed_loop else n - 1
    for a, b in zip(rings[:-1], rings[1:]):
        for i in range(m):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    for ring, cap in ((rings[0], cap_start), (rings[-1], cap_end)):
        if not cap or not closed_loop:
            continue
        if cap == "ngon":
            bm.faces.new(ring)
        else:
            c = sum((v.co for v in ring), Vector()) / n
            if cap == "point":  # pull the tip out a little so it is not flat
                other = rings[1] if ring is rings[0] else rings[-2]
                oc = sum((v.co for v in other), Vector()) / n
                c = c + (c - oc) * 0.35
            cv = bm.verts.new(c)
            for i in range(n):
                bm.faces.new((ring[i], ring[(i + 1) % n], cv))
    return new_object(name, bm, collection, materials)


def lathe(name, profile, segments=16, collection=None, materials=None):
    """Spin a list of (radius, z) points around Z. Radius 0 at either end closes it to a point."""
    prof = list(profile)
    apex_lo = prof[0][1] if prof[0][0] < 1e-6 else None
    apex_hi = prof[-1][1] if prof[-1][0] < 1e-6 else None
    rings_p = [p for p in prof if p[0] >= 1e-6]
    bm = bmesh.new()
    rings = []
    for r, z in rings_p:
        rings.append([bm.verts.new((r * math.cos(2 * math.pi * i / segments), r * math.sin(2 * math.pi * i / segments), z)) for i in range(segments)])
    for a, b in zip(rings[:-1], rings[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            bm.faces.new((a[i], a[j], b[j], b[i]))
    for ring, apex in ((rings[0], apex_lo), (rings[-1], apex_hi)):
        z = ring[0].co.z
        cv = bm.verts.new((0, 0, apex if apex is not None else z))
        for i in range(segments):
            bm.faces.new((ring[i], ring[(i + 1) % segments], cv))
    return new_object(name, bm, collection, materials)


def slab(name, outline2d, height=0.2, z=0.0, collection=None, materials=None):
    """Extrude a closed 2D outline (XY) straight up. Floors, walls, signs, blades, armour plates."""
    bm = bmesh.new()
    pts = polygon_from(outline2d)
    bot = [bm.verts.new((x, y, z)) for x, y in pts]
    top = [bm.verts.new((x, y, z + height)) for x, y in pts]
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    bm.faces.new(top)
    bm.faces.new(bot[::-1])
    return new_object(name, bm, collection, materials)


# ----------------------------------------------------------------------------- grow detail from the mesh itself
def _faces(bm, select):
    bm.faces.ensure_lookup_table()
    return [f for f in bm.faces if select(f)]


def extrude_faces(obj, select, distance=0.1, scale=1.0, inset=0.0, material_index=None, individual=False):
    """Pull faces out of the mesh (vents, humps, pads, toes, cornices). select(face)->bool gets a
    BMFace in local space, e.g. lambda f: f.normal.z > 0.9 and f.calc_center_median().y > 2.
    inset>0 first insets the region so the extrusion has a clean border ring."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    faces = _faces(bm, select)
    if not faces:
        bm.free()
        raise ValueError(f"extrude_faces on {obj.name}: selector matched no faces")
    if inset > 0:
        bmesh.ops.inset_region(bm, faces=faces, thickness=inset, depth=0.0, use_even_offset=True)
    groups = [[f] for f in faces] if individual else [faces]
    for g in groups:
        nrm = sum((f.normal for f in g), Vector()).normalized()
        res = bmesh.ops.extrude_face_region(bm, geom=g)
        verts = [e for e in res["geom"] if isinstance(e, bmesh.types.BMVert)]
        newf = [e for e in res["geom"] if isinstance(e, bmesh.types.BMFace)]
        bmesh.ops.delete(bm, geom=g, context="FACES")
        if scale != 1.0 and verts:
            c = sum((v.co for v in verts), Vector()) / len(verts)
            for v in verts:
                v.co = c + (v.co - c) * scale
        bmesh.ops.translate(bm, verts=verts, vec=nrm * distance)
        if material_index is not None:
            for f in newf:
                f.material_index = material_index
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def inset_faces(obj, select, thickness=0.03, depth=-0.01, material_index=None):
    """Individual inset per face: panel lines, recessed windows, grilles, tile seams. depth<0 recesses."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    faces = _faces(bm, select)
    if faces:
        bmesh.ops.inset_individual(bm, faces=faces, thickness=thickness, depth=depth, use_even_offset=True)
        if material_index is not None:
            for f in faces:
                f.material_index = material_index
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def bevel_edges(obj, min_angle_deg=40, width=0.02, segments=1):
    """Real bevel (geometry) on edges sharper than min_angle. 1 segment = the PS2 chamfer that catches light."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    lim = math.radians(min_angle_deg)
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > lim]
    if edges:
        bmesh.ops.bevel(bm, geom=edges, offset=width, segments=segments, affect="EDGES", profile=0.5, clamp_overlap=True)
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def subdivide_smooth(obj, levels=1):
    """Catmull-Clark once, then apply: rounds a blocky loft into an organic form while staying low-poly."""
    mod = obj.modifiers.new("ps2_subd", "SUBSURF")
    mod.levels = levels
    mod.render_levels = levels
    return apply_modifiers(obj)
