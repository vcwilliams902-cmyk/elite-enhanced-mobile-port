"""ps2_attach: put parts ON a surface instead of guessing coordinates.

The #1 cause of gaps and floating bits is typing a location and hoping it touches. Here a part is
placed by casting a ray at the target's real surface, then sunk a set depth into it and turned to
face the surface normal.

Part convention: build the part standing on the XY plane, growing +Z, then call set_origin_to_base
so its origin is the centre of its footprint. attach() points the part's +Z along the surface normal.
"""
import math
import bpy
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

_cache = {}


def world_bvh(obj):
    """World-space BVH of the evaluated mesh (modifiers included). Cached per object until invalidate()."""
    key = obj.name
    if key in _cache:
        return _cache[key]
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    mw = obj.matrix_world
    verts = [mw @ v.co for v in me.vertices]
    polys = [tuple(p.vertices) for p in me.polygons]
    ev.to_mesh_clear()
    tree = BVHTree.FromPolygons(verts, polys)
    _cache[key] = tree
    return tree


def invalidate(obj=None):
    if obj is None:
        _cache.clear()
    else:
        _cache.pop(obj.name, None)


def set_origin_to_base(obj):
    """Move the origin to the bottom-centre of the mesh (min Z, centre XY) without moving the shape."""
    me = obj.data
    xs = [v.co.x for v in me.vertices]
    ys = [v.co.y for v in me.vertices]
    zs = [v.co.z for v in me.vertices]
    off = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs)))
    me.transform(Matrix.Translation(-off))
    obj.location = obj.matrix_world @ off
    return obj


def surface_point(target, origin, direction):
    """Ray from origin along direction onto target. Returns (location, normal) in world space or raises."""
    d = Vector(direction).normalized()
    loc, nrm, _i, _dist = world_bvh(target).ray_cast(Vector(origin), d)
    if loc is None:
        raise RuntimeError(f"ray from {tuple(origin)} dir {tuple(d)} missed {target.name}: aim at the surface")
    if nrm.dot(d) > 0:  # hit a back face: normals point the wrong way
        nrm = -nrm
    return loc, nrm.normalized()


def attach(part, target, origin, direction, embed=0.02, spin_deg=0.0, align=True, up_hint=(0, 0, 1), parent=False):
    """Seat `part` on `target`'s surface where the ray (origin, direction) hits.
    embed: how far the part's base sinks below the surface (metres). Never 0: a part that only
    touches leaves a hairline seam and z-fights. Rule of thumb: 2-5% of the part's height, min 5 mm.
    align: rotate so part +Z follows the surface normal; up_hint keeps its +Y pointing sensibly."""
    loc, n = surface_point(target, origin, direction)
    if align:
        z = n
        hint = Vector(up_hint)
        if abs(hint.normalized().dot(z)) > 0.95:
            hint = Vector((0, 1, 0)) if abs(z.y) < 0.95 else Vector((1, 0, 0))
        x = hint.cross(z).normalized()
        y = z.cross(x).normalized()
        rot = Matrix((x, y, z)).transposed()
        rot = rot @ Matrix.Rotation(math.radians(spin_deg), 3, "Z")
        part.rotation_mode = "QUATERNION"
        part.rotation_quaternion = rot.to_quaternion()
    part.location = loc - n * embed
    if parent:
        part.parent = target
        part.matrix_parent_inverse = target.matrix_world.inverted()
    part["ps2_embed"] = embed
    bpy.context.view_layer.update()  # refresh matrix_world so joins/QA see the new placement
    return loc, n


def attach_along(part_factory, target, origins, direction, embed=0.02, **kw):
    """Scatter copies of a part along a list of ray origins (bolts, rivets, studs, lamps, windows).
    part_factory(i) must return a fresh object each call."""
    out = []
    for i, o in enumerate(origins):
        p = part_factory(i)
        attach(p, target, o, direction, embed=embed, **kw)
        out.append(p)
    return out


def drop_to_ground(obj, ground=None, embed=0.01):
    """Sit an object on the ground: on `ground` mesh by raycast under its lowest point, or on Z=0."""
    dg = bpy.context.evaluated_depsgraph_get()
    mw = obj.matrix_world
    pts = [mw @ v.co for v in obj.evaluated_get(dg).data.vertices]
    low = min(p.z for p in pts)
    if ground is None:
        obj.location.z -= low + embed
        bpy.context.view_layer.update()
        return obj
    c = sum(pts, Vector()) / len(pts)
    loc, _n = surface_point(ground, (c.x, c.y, c.z + 1000), (0, 0, -1))
    obj.location.z += loc.z - low - embed
    bpy.context.view_layer.update()
    return obj
