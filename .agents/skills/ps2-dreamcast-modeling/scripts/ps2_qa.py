"""ps2_qa: catch stacked cubes, gaps, floating parts and missing faces before anyone sees them.

    report = ps2_qa.run(objects)        # or run(collection=bpy.data.collections["SM_Thing"])
    print(report["text"]); report["pass"]

Checks
  per mesh   open edges (holes / missing faces), non-manifold edges, flipped or inward normals,
             degenerate faces, loose verts, unapplied scale, n-gons, triangle count
  per island every connected piece of every object is tested against every other piece:
               INTERSECT  pieces overlap: fine, that is how parts should join
               TOUCH      surfaces meet with zero overlap: hairline seam + z-fight risk (warn)
               GAP        nearest neighbour is a small distance away: visible crack (fail)
               FLOAT      piece is far from everything: floating part (fail)
             then the contact graph must be ONE group (fail if the asset falls apart into groups)
  coplanar   overlapping faces lying in the same plane: z-fighting (fail)
  primitives raw 8-vertex boxes and untouched cylinders: the "stacked cubes" smell (warn above 25%)

Mark intentional exceptions on the object: obj["qa_floating_ok"] = True (hovering rings, holograms,
particles), obj["qa_open_ok"] = True (single-sided cards: foliage, hair cards, decals, glass panes).
"""
import math
import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def _eval_bm(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    bm = bmesh.new()
    bm.from_mesh(me)
    ev.to_mesh_clear()
    bm.transform(obj.matrix_world)
    bm.normal_update()
    return bm


def _islands(bm):
    seen, out = set(), []
    bm.faces.ensure_lookup_table()
    for f in bm.faces:
        if f.index in seen:
            continue
        stack, isl = [f], []
        seen.add(f.index)
        while stack:
            g = stack.pop()
            isl.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen:
                        seen.add(h.index)
                        stack.append(h)
        out.append(isl)
    return out


def _signed_volume(faces):
    vol = 0.0
    for f in faces:
        vs = [v.co for v in f.verts]
        for i in range(1, len(vs) - 1):
            vol += vs[0].dot(vs[i].cross(vs[i + 1])) / 6.0
    return vol


def _is_raw_box(isl):
    verts = {v for f in isl for v in f.verts}
    if len(isl) != 6 or len(verts) != 8:
        return False
    return all(len(f.verts) == 4 for f in isl)


def _is_raw_cyl(isl):
    verts = {v for f in isl for v in f.verts}
    quads = sum(1 for f in isl if len(f.verts) == 4)
    ngons = sum(1 for f in isl if len(f.verts) > 4)
    return ngons == 2 and quads * 2 == len(verts) and quads >= 6


def mesh_report(obj):
    bm = _eval_bm(obj)
    r = {"name": obj.name}
    r["tris"] = sum(len(f.verts) - 2 for f in bm.faces)
    r["ngons"] = sum(1 for f in bm.faces if len(f.verts) > 4)
    r["open_edges"] = sum(1 for e in bm.edges if len(e.link_faces) == 1)
    r["nonmanifold_edges"] = sum(1 for e in bm.edges if len(e.link_faces) > 2)
    r["wire_edges"] = sum(1 for e in bm.edges if not e.link_faces)
    r["loose_verts"] = sum(1 for v in bm.verts if not v.link_edges)
    r["degenerate_faces"] = sum(1 for f in bm.faces if f.calc_area() < 1e-9)
    # normal consistency: an edge whose two faces traverse it in the same direction is flipped
    flipped = 0
    for e in bm.edges:
        if len(e.link_faces) == 2:
            a, b = e.link_loops[0], e.link_loops[1]
            if a.vert == b.vert:
                flipped += 1
    r["inconsistent_normal_edges"] = flipped
    isl = _islands(bm)
    r["islands"] = len(isl)
    r["inward_islands"] = sum(1 for i in isl if all(len(e.link_faces) == 2 for f in i for e in f.edges) and _signed_volume(i) < 0)
    r["raw_boxes"] = sum(1 for i in isl if _is_raw_box(i))
    r["raw_cylinders"] = sum(1 for i in isl if _is_raw_cyl(i))
    s = obj.matrix_world.to_scale()
    r["unapplied_scale"] = any(abs(c - 1.0) > 1e-4 for c in s)
    r["negative_scale"] = s.x * s.y * s.z < 0
    bm.free()
    return r


class _Piece:
    __slots__ = ("obj", "idx", "tree", "verts", "faces", "lo", "hi", "diag")

    def __init__(self, obj, idx, faces):
        self.obj, self.idx = obj, idx
        vmap, verts, polys = {}, [], []
        for f in faces:
            ids = []
            for v in f.verts:
                if v.index not in vmap:
                    vmap[v.index] = len(verts)
                    verts.append(v.co.copy())
                ids.append(vmap[v.index])
            polys.append(ids)
        self.verts, self.faces = verts, polys
        self.tree = BVHTree.FromPolygons(verts, polys)
        self.lo = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
        self.hi = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
        self.diag = (self.hi - self.lo).length

    @property
    def label(self):
        return f"{self.obj.name}#{self.idx}"


def _bbox_dist(a, b):
    d = Vector((max(0, b.lo.x - a.hi.x, a.lo.x - b.hi.x), max(0, b.lo.y - a.hi.y, a.lo.y - b.hi.y), max(0, b.lo.z - a.hi.z, a.lo.z - b.hi.z)))
    return d.length


def _min_dist(a, b, limit):
    best = limit
    for src, dst in ((a, b), (b, a)):
        step = max(1, len(src.verts) // 400)
        for v in src.verts[::step]:
            hit = dst.tree.find_nearest(v, best)
            if hit[0] is not None and hit[3] < best:
                best = hit[3]
    return best


def _coplanar_overlaps(a, b, pairs, tol):
    n = 0
    for ia, ib in pairs:
        fa, fb = a.faces[ia], b.faces[ib]
        pa = [a.verts[i] for i in fa]
        pb = [b.verts[i] for i in fb]
        na = (pa[1] - pa[0]).cross(pa[2] - pa[0])
        nb = (pb[1] - pb[0]).cross(pb[2] - pb[0])
        if na.length < 1e-12 or nb.length < 1e-12:
            continue
        na.normalize(); nb.normalize()
        if abs(na.dot(nb)) > 0.9995 and abs((pb[0] - pa[0]).dot(na)) < tol:
            n += 1
    return n


def _coplanar_near(a, b, tol):
    """Faces of a lying flat on faces of b (within tol, parallel normals, facing either way)."""
    n = 0
    for ids in a.faces:
        pts = [a.verts[i] for i in ids]
        na = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        if na.length < 1e-12:
            continue
        na.normalize()
        c = sum(pts, Vector()) / len(pts)
        loc, nb, _i, d = b.tree.find_nearest(c, tol)
        if loc is not None and abs(na.dot(nb)) > 0.9995 and abs((loc - c).dot(na)) < tol:
            n += 1
    return n


def contact_report(objects, touch_tol=None, float_ratio=0.5):
    """Island-level contact graph. touch_tol defaults to 0.05% of the asset size (min 0.1 mm).
    A gap below float_ratio x the piece's own size is a GAP, above it a FLOAT."""
    pieces = []
    for o in objects:
        bm = _eval_bm(o)
        for i, isl in enumerate(_islands(bm)):
            pieces.append(_Piece(o, i, isl))
        bm.free()
    if not pieces:
        return {"pieces": 0, "groups": 0, "problems": [], "touch": [], "zfight": 0}
    lo = Vector((min(p.lo.x for p in pieces), min(p.lo.y for p in pieces), min(p.lo.z for p in pieces)))
    hi = Vector((max(p.hi.x for p in pieces), max(p.hi.y for p in pieces), max(p.hi.z for p in pieces)))
    size = (hi - lo).length
    tol = touch_tol if touch_tol is not None else max(1e-4, size * 5e-4)
    n = len(pieces)
    parent = list(range(n))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    nearest = [math.inf] * n
    nearest_to = [None] * n
    touch, zfight = [], 0
    for i in range(n):
        for j in range(i + 1, n):
            a, b = pieces[i], pieces[j]
            reach = max(a.diag, b.diag) * float_ratio * 2 + tol
            if _bbox_dist(a, b) > reach:
                continue
            pairs = a.tree.overlap(b.tree)
            if pairs:
                d = 0.0
                zfight += _coplanar_overlaps(a, b, pairs, tol)
            else:
                d = _min_dist(a, b, reach)
            if d <= tol:
                parent[find(i)] = find(j)
                zf = _coplanar_near(a, b, tol) if not pairs else 0
                zfight += zf
                if not pairs and not zf:
                    touch.append((a.label, b.label))
            for k, other in ((i, j), (j, i)):
                if d < nearest[k]:
                    nearest[k], nearest_to[k] = d, pieces[other].label
    problems = []
    for k, p in enumerate(pieces):
        if p.obj.get("qa_floating_ok"):
            continue
        d = nearest[k]
        if n > 1 and d > tol:
            kind = "GAP" if d < p.diag * float_ratio else "FLOAT"
            near = f"{d * 1000:.1f} mm from {nearest_to[k]}" if nearest_to[k] else "nothing nearby"
            problems.append((kind, p.label, near))
    groups = {}
    for k, p in enumerate(pieces):
        if not p.obj.get("qa_floating_ok"):
            groups.setdefault(find(k), []).append(p.label)
    return {"pieces": n, "groups": len(groups), "group_members": list(groups.values()), "problems": problems,
            "touch": touch, "zfight": zfight, "tol": tol, "size": size}


def run(objects=None, collection=None, budget_tris=None, raw_ratio_warn=0.25, verbose=True):
    if objects is None:
        if collection is not None:
            objects = [o for o in collection.all_objects if o.type == "MESH"]
        else:
            objects = [o for o in bpy.context.scene.objects if o.type == "MESH" and o.visible_get()]
    objects = [o for o in objects if o.type == "MESH" and not o.get("qa_ignore")]
    fails, warns, lines = [], [], []
    meshes = [mesh_report(o) for o in objects]
    tris = sum(m["tris"] for m in meshes)
    islands = sum(m["islands"] for m in meshes)
    raw = sum(m["raw_boxes"] + m["raw_cylinders"] for m in meshes)
    for m, o in zip(meshes, objects):
        nm = m["name"]
        if m["open_edges"] and not o.get("qa_open_ok"):
            fails.append(f"{nm}: {m['open_edges']} open edges (holes / missing faces)")
        if m["nonmanifold_edges"]:
            fails.append(f"{nm}: {m['nonmanifold_edges']} non-manifold edges (3+ faces on one edge)")
        if m["inconsistent_normal_edges"]:
            fails.append(f"{nm}: {m['inconsistent_normal_edges']} edges with flipped neighbours (normals inconsistent)")
        if m["inward_islands"]:
            fails.append(f"{nm}: {m['inward_islands']} closed pieces with normals pointing inward")
        if m["degenerate_faces"]:
            fails.append(f"{nm}: {m['degenerate_faces']} zero-area faces")
        if m["loose_verts"] or m["wire_edges"]:
            warns.append(f"{nm}: {m['loose_verts']} loose verts, {m['wire_edges']} wire edges")
        if m["unapplied_scale"]:
            warns.append(f"{nm}: unapplied scale/rotation (apply before bevel/export)")
        if m["negative_scale"]:
            fails.append(f"{nm}: negative scale (flips normals on export)")
    c = contact_report(objects)
    for kind, label, near in c["problems"]:
        fails.append(f"{kind}: {label} is {near}")
    if c["groups"] > 1:
        fails.append(f"asset falls apart into {c['groups']} unconnected groups: " + " | ".join(", ".join(g[:4]) + (" ..." if len(g) > 4 else "") for g in c["group_members"]))
    if c["zfight"]:
        fails.append(f"{c['zfight']} coplanar face pairs (z-fighting or flush contact: sink one part in)")
    if c["touch"]:
        warns.append(f"{len(c['touch'])} piece pairs only touch, no overlap (seam risk): " + ", ".join(f"{a}~{b}" for a, b in c["touch"][:6]))
    if islands and raw / islands > raw_ratio_warn:
        warns.append(f"stacked-primitive smell: {raw} of {islands} pieces are untouched boxes/cylinders")
    if budget_tris and tris > budget_tris:
        warns.append(f"{tris} tris over the {budget_tris} budget")
    lines.append(f"PS2 QA: {len(objects)} objects, {islands} pieces, {tris} tris, contact tolerance {c.get('tol', 0) * 1000:.2f} mm")
    lines += [f"FAIL  {x}" for x in fails] + [f"WARN  {x}" for x in warns]
    lines.append("RESULT: " + ("PASS" if not fails else f"FAIL ({len(fails)})"))
    text = "\n".join(lines)
    if verbose:
        print(text)
    return {"pass": not fails, "fails": fails, "warns": warns, "tris": tris, "meshes": meshes, "contact": c, "text": text}
