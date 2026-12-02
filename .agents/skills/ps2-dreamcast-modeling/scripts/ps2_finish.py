"""ps2_finish: the sixth-generation console finish.

PS2 / Dreamcast assets look "finished" because of shading tricks on a simple mesh, not because of
polygons: clean smoothing with hard silhouette edges, a one-segment chamfer that catches light,
lighting baked into vertex colours (soft AO in creases, lit convex edges, a warm key / cool fill
tint) and a painted texture on top. This module does the mesh half of that.

    finish(obj)                       clean + chamfer + smoothing + weighted normals
    bake_vertex_light(objs)           AO + edge wear + two-tone light into a colour attribute
    vc_material(name, color, ...)     Principled material that multiplies the vertex colour in
"""
import math
import random
import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def clean(obj, merge_dist=0.0005):
    """Weld doubles, drop degenerate faces and loose verts, make normals consistent and outward."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge_dist)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=merge_dist * 0.1)
    loose = [v for v in bm.verts if not v.link_faces]
    if loose:
        bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def apply_scale(obj):
    """Bake rotation/scale into the mesh so bevels, normals and exports behave."""
    mw = obj.matrix_basis.copy()
    loc = mw.to_translation()
    obj.data.transform(mw.to_3x3().to_4x4())
    obj.rotation_mode = "XYZ"
    obj.rotation_euler = (0, 0, 0)
    obj.rotation_quaternion = (1, 0, 0, 0)
    obj.scale = (1, 1, 1)
    obj.location = loc
    return obj


def shade(obj, angle_deg=40.0, weighted=True):
    """Smooth shading with hard edges above angle_deg, then weighted normals so big flat faces stay flat.
    Hard-surface 30-40, organic 60-80, architecture 30."""
    me = obj.data
    for p in me.polygons:
        p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(angle_deg))
    if weighted and not any(m.type == "WEIGHTED_NORMAL" for m in obj.modifiers):
        wn = obj.modifiers.new("ps2_weighted_normals", "WEIGHTED_NORMAL")
        wn.keep_sharp = True
        wn.weight = 50
    return obj


def chamfer(obj, width=0.015, angle_deg=35.0, segments=1):
    """Modifier bevel on edges sharper than angle_deg. One segment is the period-correct look.
    Width ~0.5-1.5% of the object's size. Skip on organic shapes."""
    if any(m.name == "ps2_chamfer" for m in obj.modifiers):
        return obj
    b = obj.modifiers.new("ps2_chamfer", "BEVEL")
    b.width = width
    b.segments = segments
    b.limit_method = "ANGLE"
    b.angle_limit = math.radians(angle_deg)
    b.use_clamp_overlap = True
    b.harden_normals = False
    # weighted normals must come after the bevel
    for m in list(obj.modifiers):
        if m.type == "WEIGHTED_NORMAL":
            idx = list(obj.modifiers).index(m)
            obj.modifiers.move(idx, len(obj.modifiers) - 1)
    return obj


def finish(obj, kind="hard", chamfer_width=None, apply=False):
    """One call finish. kind: 'hard' (props, vehicles, machines), 'arch' (buildings, interiors),
    'organic' (characters, creatures, rocks, plants)."""
    apply_scale(obj)
    clean(obj)
    dims = obj.dimensions
    size = max(dims.x, dims.y, dims.z) or 1.0
    if kind in ("hard", "arch"):
        chamfer(obj, width=chamfer_width or size * (0.008 if kind == "hard" else 0.004), angle_deg=35 if kind == "hard" else 30)
        shade(obj, angle_deg=35 if kind == "hard" else 30)
    else:
        shade(obj, angle_deg=75, weighted=False)
    if apply:
        from ps2_build import apply_modifiers
        apply_modifiers(obj)
    return obj


def tri_count(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    me = obj.evaluated_get(dg).to_mesh()
    n = sum(len(p.vertices) - 2 for p in me.polygons)
    obj.evaluated_get(dg).to_mesh_clear()
    return n


# ----------------------------------------------------------------------------- vertex lighting bake
def _hemi_dirs(count, seed=7):
    rnd = random.Random(seed)
    dirs = []
    for _ in range(count):  # cosine-weighted
        u, v = rnd.random(), rnd.random()
        r, t = math.sqrt(u), 2 * math.pi * v
        dirs.append(Vector((r * math.cos(t), r * math.sin(t), math.sqrt(max(0.0, 1 - u)))))
    return dirs


def bake_vertex_light(objects, occluders=(), samples=32, distance=None, ao=0.7, edge=0.35,
                      key_dir=(-0.4, -0.6, 0.7), key_color=(1.0, 0.96, 0.88), fill_color=(0.78, 0.84, 1.0),
                      key_amount=0.25, layer="ps2_light"):
    """Write baked light into a POINT colour attribute on each object:
       ao        soft occlusion in creases and under overhangs (contact shadow is what glues parts together)
       edge      lightens convex edges, darkens concave ones (fake wear / cavity)
       key/fill  warm-from-above, cool-from-below tint, the classic late-90s two-tone
    Occluders (e.g. the ground, neighbouring props) cast AO but are not written to.
    Pure Python raycasts: deterministic, headless, no Cycles needed. ~1 s per 10k verts at 32 samples."""
    objects = list(objects)
    dg = bpy.context.evaluated_depsgraph_get()
    allv, allp, off = [], [], 0
    for o in objects + list(occluders):
        me = o.evaluated_get(dg).to_mesh()
        mw = o.matrix_world
        allv += [mw @ v.co for v in me.vertices]
        allp += [tuple(i + off for i in p.vertices) for p in me.polygons]
        off += len(me.vertices)
        o.evaluated_get(dg).to_mesh_clear()
    tree = BVHTree.FromPolygons(allv, allp)
    if distance is None:
        xs = [v.x for v in allv]; ys = [v.y for v in allv]; zs = [v.z for v in allv]
        distance = 0.25 * max(max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs))
    hemi = _hemi_dirs(samples)
    kd = Vector(key_dir).normalized()
    kc, fc = Vector(key_color), Vector(fill_color)
    for o in objects:
        me = o.data
        mw = o.matrix_world
        n3 = mw.to_3x3().inverted().transposed()
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.verts.ensure_lookup_table()
        bm.normal_update()
        cols = []
        for v in bm.verts:
            p = mw @ v.co
            nrm = (n3 @ v.normal).normalized()
            if nrm.length < 0.5:
                cols.append((1, 1, 1, 1)); continue
            t = Vector((0, 0, 1)) if abs(nrm.z) < 0.9 else Vector((1, 0, 0))
            bx = t.cross(nrm).normalized(); by = nrm.cross(bx)
            start = p + nrm * (distance * 0.002 + 1e-4)
            hit = 0.0
            for d in hemi:
                w = bx * d.x + by * d.y + nrm * d.z
                loc, _n, _i, dist = tree.ray_cast(start, w, distance)
                if loc is not None:
                    hit += 1.0 - (dist / distance) ** 0.5 * 0.5
            occ = 1.0 - ao * (hit / samples)
            # convexity from neighbours: >0 convex edge, <0 crease
            conv = 0.0
            if v.link_edges:
                for e in v.link_edges:
                    ov = e.other_vert(v)
                    dv = ov.co - v.co
                    if dv.length > 1e-9:
                        conv += -dv.normalized().dot(v.normal)
                conv /= len(v.link_edges)
            ed = 1.0 + edge * max(-1.0, min(1.0, conv * 2.0))
            lam = nrm.dot(kd) * 0.5 + 0.5
            tint = fc.lerp(kc, lam)
            lit = (1 - key_amount) + key_amount * lam
            c = tint * (occ * ed * lit)
            cols.append((min(c.x, 1.0), min(c.y, 1.0), min(c.z, 1.0), 1.0))
        bm.free()
        if layer in me.color_attributes:
            me.color_attributes.remove(me.color_attributes[layer])
        attr = me.color_attributes.new(layer, "BYTE_COLOR", "POINT")
        flat = [ch for c in cols for ch in c]
        attr.data.foreach_set("color", flat)
        me.color_attributes.active_color = attr
        try:
            me.color_attributes.render_color_index = list(me.color_attributes).index(attr)
        except Exception:
            pass
    return layer


def vc_material(name, color=(0.8, 0.8, 0.8), roughness=0.55, metallic=0.0, texture=None,
                emission=None, emission_strength=2.0, layer="ps2_light", uv_scale=1.0):
    """Principled material: base colour (or texture) x baked vertex light. Nodes found by type,
    never by name. For Godot, also enable vertex_color_use_as_albedo on import."""
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial"); out.location = (500, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled"); bsdf.location = (200, 0)
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    vc = nt.nodes.new("ShaderNodeVertexColor"); vc.location = (-400, -150)
    vc.layer_name = layer
    mul = nt.nodes.new("ShaderNodeVectorMath"); mul.location = (-50, 50)
    mul.operation = "MULTIPLY"
    if texture:
        tex = nt.nodes.new("ShaderNodeTexImage"); tex.location = (-400, 150)
        tex.image = bpy.data.images.load(texture, check_existing=True)
        tex.interpolation = "Linear"
        if uv_scale != 1.0:
            mp = nt.nodes.new("ShaderNodeMapping"); mp.location = (-600, 150)
            mp.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
            tc = nt.nodes.new("ShaderNodeTexCoord"); tc.location = (-800, 150)
            nt.links.new(tc.outputs["UV"], mp.inputs[0]); nt.links.new(mp.outputs[0], tex.inputs[0])
        nt.links.new(tex.outputs[0], mul.inputs[0])
    else:
        mul.inputs[0].default_value = color[:3]
    nt.links.new(vc.outputs[0], mul.inputs[1])
    nt.links.new(mul.outputs[0], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*emission[:3], 1)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    mat.diffuse_color = (*color[:3], 1)
    return mat
