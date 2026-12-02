"""Nell (field instructor) - PSO / Persona 3 field-model style test.

Headless:  blender -b --factory-startup --python tools/build_nell_pso.py
Writes:    assets/models/nell_pso/nell_pso.blend, nell_face.png
           docs/screens/nell_pso/turnaround.png, face.png, review.png

Style rules (see memory npc-style-target-pso-p3):
  ~6.6 heads, a few thousand tris, matte, baked vertex light, painted face on a head that
  has real structure (chin, nose, brow), clothes are mostly the body mesh with colour bands.
"""
import math, os, sys, importlib
import bpy, bmesh
import numpy as np
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SK = os.path.expanduser("~/.claude/skills/ps2-dreamcast-modeling/scripts")
sys.path.insert(0, SK)
import ps2_build as B, ps2_attach as A, ps2_finish as F, ps2_qa as Q, ps2_review as R
for m in (B, A, F, Q, R):
    importlib.reload(m)

OUT_MODEL = os.path.join(ROOT, "assets/models/nell_pso")
OUT_SHOTS = os.path.join(ROOT, "docs/screens/nell_pso")
os.makedirs(OUT_MODEL, exist_ok=True)
os.makedirs(OUT_SHOTS, exist_ok=True)

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
col = bpy.data.collections.new("SK_Nell")
bpy.context.scene.collection.children.link(col)


def lin(c):
    return tuple(x ** 2.2 for x in c)


SKIN = (0.96, 0.80, 0.68)
JACKET = (0.74, 0.80, 0.83)
NAVY = (0.16, 0.19, 0.26)
HAIR = (0.64, 0.25, 0.14)
SHOE = (0.12, 0.13, 0.16)
SOLE = (0.06, 0.06, 0.07)

# ----------------------------------------------------------------------------- face texture
FACE_PNG = os.path.join(OUT_MODEL, "nell_face.png")
FX0, FX1, FZ0, FZ1 = -0.08, 0.08, 1.40, 1.67   # metric window the face texture covers (front projection)
RES = 512


def paint_face():
    px = (np.arange(RES) + 0.5) / RES
    X, Z = np.meshgrid(FX0 + px * (FX1 - FX0), FZ0 + px * (FZ1 - FZ0))   # rows = z (bottom first)
    m_per_px = (FX1 - FX0) / RES
    img = np.zeros((RES, RES, 3)); img[:] = SKIN

    def aa(d):  # signed distance (m) -> coverage
        return np.clip(0.5 - d / m_per_px, 0, 1)

    def put(mask, colr, alpha=1.0):
        a = (mask * alpha)[..., None]
        img[:] = img * (1 - a) + np.array(colr) * a

    def ell(cx, cz, a, b, rot=0.0):
        c, s = math.cos(rot), math.sin(rot)
        dx, dz = X - cx, Z - cz
        u, v = dx * c + dz * s, -dx * s + dz * c
        return (np.sqrt((u / a) ** 2 + (v / b) ** 2) - 1) * min(a, b)

    # soft cheek blush and a warm shade under the brow/fringe
    for sx in (-1, 1):
        put(aa(ell(sx * 0.040, 1.488, 0.013, 0.007)), (0.95, 0.62, 0.55), 0.22)
    put(np.clip((Z - 1.535) / 0.03, 0, 1) * aa(ell(0, 1.56, 0.07, 0.04)), (0.86, 0.66, 0.56), 0.35)

    EZ = 1.521
    for sx in (-1, 1):
        cx = sx * 0.031
        tilt = sx * -0.06
        eye = ell(cx, EZ, 0.0145, 0.0082, tilt)
        put(aa(eye), (0.96, 0.95, 0.93))
        inside = aa(eye)
        iris = ell(cx - sx * 0.0012, EZ - 0.0004, 0.0074, 0.0092)
        grad = np.clip((Z - (EZ - 0.008)) / 0.016, 0, 1)[..., None]
        iris_col = np.array((0.52, 0.36, 0.20)) * (1 - grad) + np.array((0.24, 0.15, 0.09)) * grad
        a = (aa(iris) * inside)[..., None]
        img[:] = img * (1 - a) + iris_col * a
        put(aa(ell(cx - sx * 0.0012, EZ - 0.0006, 0.0032, 0.0046)) * inside, (0.10, 0.06, 0.05))
        put(aa(ell(cx + sx * 0.0018, EZ + 0.0035, 0.0017, 0.0017)) * inside, (1, 1, 1))
        # upper lid / lash line: band just outside the top of the eye, thicker toward the outer corner
        lid = ell(cx, EZ + 0.0006, 0.0152, 0.0090, tilt)
        outer = np.clip(((X - cx) * sx + 0.016) / 0.032, 0, 1)
        thick = 0.0011 + 0.0012 * outer
        band = aa(np.abs(lid + 0.0004) - thick) * (Z > EZ - 0.002)
        put(band, (0.18, 0.08, 0.07))
        # little flick at the outer corner
        put(aa(ell(cx + sx * 0.0155, EZ + 0.0015, 0.0035, 0.0012, sx * 0.5)), (0.18, 0.08, 0.07))
        # faint lower lid
        low = aa(np.abs(ell(cx, EZ - 0.0002, 0.0142, 0.0084, tilt)) - 0.0004) * (Z < EZ - 0.005) * (np.abs(X - cx) < 0.011)
        put(low, (0.55, 0.32, 0.28), 0.6)
        # brow: thin arc, mostly hidden by the fringe, like the reference
        br = ell(cx + sx * 0.002, 1.536, 0.018, 0.010, -tilt)
        put(aa(np.abs(br) - 0.0008) * (Z > 1.543) * (np.abs(X - cx - sx * 0.002) < 0.015), (0.42, 0.17, 0.10))

    # nose: tiny shade on the underside, mouth: small soft smile
    put(aa(ell(0.0015, 1.483, 0.0035, 0.0012)), (0.80, 0.55, 0.45), 0.7)
    mouth = ell(0, 1.4625, 0.010, 0.004)
    put(aa(np.abs(mouth) - 0.0006) * (Z < 1.4615), (0.60, 0.28, 0.24))
    put(aa(ell(0, 1.4585, 0.004, 0.0012)), (0.88, 0.58, 0.52), 0.5)

    rgba = np.concatenate([img, np.ones((RES, RES, 1))], axis=2).astype(np.float32)
    im = bpy.data.images.new("nell_face", RES, RES, alpha=False)
    im.colorspace_settings.name = "sRGB"
    im.pixels.foreach_set(rgba.ravel())
    im.filepath_raw = FACE_PNG
    im.file_format = "PNG"
    im.save()
    return FACE_PNG


paint_face()

M = {
    "skin": F.vc_material("M_Nell_Skin", lin(SKIN), roughness=0.7),
    "jacket": F.vc_material("M_Nell_Jacket", lin(JACKET), roughness=0.75),
    "navy": F.vc_material("M_Nell_Navy", lin(NAVY), roughness=0.8),
    "hair": F.vc_material("M_Nell_Hair", lin(HAIR), roughness=0.6),
    "shoe": F.vc_material("M_Nell_Shoe", lin(SHOE), roughness=0.45),
    "sole": F.vc_material("M_Nell_Sole", lin(SOLE), roughness=0.8),
    "face": F.vc_material("M_Nell_Face", lin(SKIN), roughness=0.7, texture=FACE_PNG),
}
BODY_MATS = [M["skin"], M["jacket"], M["navy"]]
SKIN_I, JACKET_I, NAVY_I = 0, 1, 2


def band_materials(obj, ring_n, band_mats):
    """loft faces are created band by band: face index // ring_n is the band."""
    for p in obj.data.polygons:
        b = p.index // ring_n
        if b < len(band_mats):
            p.material_index = band_mats[b]
        else:  # caps
            p.material_index = band_mats[0] if p.center.z < obj.data.vertices[0].co.z + 0.01 else band_mats[-1]


# ----------------------------------------------------------------------------- torso
N = 16
TORSO = [  # z, width, depth, y offset, power, material of the band ABOVE this station
    (0.78, 0.22, 0.16, 0.000, 2.5, NAVY_I),
    (0.86, 0.32, 0.20, 0.005, 2.6, NAVY_I),
    (0.94, 0.30, 0.19, 0.004, 2.6, NAVY_I),
    (1.02, 0.236, 0.160, 0.000, 2.5, NAVY_I),
    (1.095, 0.250, 0.170, -0.003, 2.4, JACKET_I),   # jacket hem underside (small ledge)
    (1.10, 0.272, 0.184, -0.006, 2.4, JACKET_I),
    (1.19, 0.290, 0.196, -0.012, 2.3, JACKET_I),    # bust
    (1.28, 0.300, 0.174, -0.004, 2.5, JACKET_I),
    (1.310, 0.318, 0.160, 0.004, 2.4, JACKET_I),    # shoulder point, covers the arm top
    (1.350, 0.230, 0.136, 0.008, 2.3, JACKET_I),    # sloping up to the collar
    (1.375, 0.170, 0.122, 0.010, 2.4, NAVY_I),      # collar
    (1.410, 0.108, 0.102, 0.008, 2.2, NAVY_I),      # collar lip
    (1.412, 0.084, 0.084, 0.010, 2.0, SKIN_I),      # neck
    (1.480, 0.080, 0.080, 0.014, 2.0, SKIN_I),
]
torso = B.loft("Nell_Body", [B.station(B.superellipse(w, d, N, p), (0, y, z), axis="Z") for z, w, d, y, p, _ in TORSO],
               collection=col, materials=BODY_MATS)
band_materials(torso, N, [t[5] for t in TORSO[:-1]])


# ----------------------------------------------------------------------------- limbs helper
def path_point(pts, s):
    """point + direction at arc length s along a polyline (s may be negative: extends the first segment)."""
    acc = 0.0
    for a, b in zip(pts[:-1], pts[1:]):
        seg = (b - a).length
        if s <= acc + seg or b is pts[-1]:
            d = (b - a).normalized()
            return a + d * (s - acc), d
        acc += seg


def limb(name, pts, rows, n=10, cap_end="point", mats=None):
    """rows: (s, width_x, depth_y, material). Sections lie across the path, u ~ X, v ~ Y."""
    stations, band = [], []
    for s, w, d, mi in rows:
        c, dirv = path_point(pts, s)
        q = Vector((0, 0, -1)).rotation_difference(dirv)
        stations.append([c + q @ Vector((u, v, 0)) for u, v in B.superellipse(w, d, n, 2.2)])
        band.append(mi)
    ob = B.loft(name, stations, cap_end=cap_end, collection=col, materials=mats or BODY_MATS)
    band_materials(ob, n, band[:-1])
    return ob


ARM_PATHS = {}  # side -> [shoulder, elbow, wrist, fingertip], used by the clothes paint


def arm(side):
    S = Vector((side * 0.138, 0.004, 1.282))
    E = S + Vector((side * 0.16, 0.02, -1)).normalized() * 0.27
    W = E + Vector((side * 0.07, -0.12, -1)).normalized() * 0.245
    T = W + Vector((side * 0.02, -0.07, -1)).normalized() * 0.20
    ARM_PATHS[side] = [S, E, W, T]
    rows = [
        (-0.02, 0.060, 0.064, JACKET_I), (0.00, 0.088, 0.090, JACKET_I), (0.07, 0.082, 0.084, JACKET_I),
        (0.17, 0.076, 0.078, JACKET_I), (0.27, 0.068, 0.070, JACKET_I), (0.36, 0.068, 0.067, JACKET_I),
        (0.445, 0.064, 0.061, NAVY_I),     # sleeve end -> cuff
        (0.450, 0.082, 0.077, NAVY_I), (0.508, 0.080, 0.075, NAVY_I),
        (0.512, 0.044, 0.040, SKIN_I),     # cuff inner lip
        (0.522, 0.036, 0.044, SKIN_I),     # wrist
        (0.565, 0.034, 0.074, SKIN_I),     # palm (flat, palm faces the leg)
        (0.625, 0.031, 0.086, SKIN_I),     # knuckles
        (0.672, 0.026, 0.078, SKIN_I),     # fingers
        (0.705, 0.018, 0.052, SKIN_I),
    ]
    a = limb(f"Nell_Arm_{'R' if side > 0 else 'L'}", [S, E, W, T], rows)
    # thumb: grows out of the front of the palm, sunk in
    hc, hd = path_point([S, E, W, T], 0.555)
    base = hc + Vector((side * -0.004, -0.026, 0))
    tip_dir = (hd + Vector((0, -0.55, 0))).normalized()
    thumb = limb("thumb", [base - tip_dir * 0.02, base + tip_dir * 0.06],
                 [(0.0, 0.026, 0.024, SKIN_I), (0.03, 0.024, 0.022, SKIN_I), (0.065, 0.016, 0.015, SKIN_I)], n=8)
    B.union(a, [thumb])
    return a


def leg(side):
    rows = [  # z, width, depth, y
        (0.90, 0.128, 0.140, 0.004), (0.80, 0.132, 0.140, 0.002), (0.66, 0.114, 0.120, 0.0),
        (0.53, 0.090, 0.094, 0.0), (0.465, 0.082, 0.088, -0.002), (0.38, 0.090, 0.100, 0.008),
        (0.26, 0.072, 0.080, 0.006), (0.14, 0.054, 0.058, 0.002), (0.09, 0.056, 0.060, 0.0), (0.05, 0.05, 0.05, 0.0),
    ]
    xs = lambda z: side * (0.082 + (z - 0.5) * 0.012)
    st = [B.station(B.superellipse(w, d, 12, 2.2), (xs(z), y, z), axis="Z") for z, w, d, y in rows]
    ob = B.loft(f"Nell_Leg_{'R' if side > 0 else 'L'}", st, collection=col, materials=BODY_MATS)
    for p in ob.data.polygons:
        p.material_index = SKIN_I
    return ob


arms = [arm(1), arm(-1)]
legs = [leg(1), leg(-1)]
B.union(torso, arms + legs)
F.finish(torso, "organic")

# ----------------------------------------------------------------------------- skirt (A-line, soft folds)
NS = 40
SKIRT = [  # z, width, depth, fold amount, y
    (1.010, 0.240, 0.160, 0.000, 0.000),
    (0.940, 0.330, 0.214, 0.000, 0.004),
    (0.860, 0.360, 0.236, 0.004, 0.006),
    (0.720, 0.410, 0.280, 0.020, 0.008),
    (0.580, 0.470, 0.330, 0.032, 0.010),
    (0.515, 0.488, 0.344, 0.036, 0.010),
    (0.522, 0.462, 0.320, 0.034, 0.010),   # hem turns inward (thickness)
    (0.780, 0.330, 0.220, 0.010, 0.006),
]


def skirt_section(w, d, amp, y, z):
    pts = []
    for x, yy in B.superellipse(w, d, NS, 2.7):
        t = math.atan2(yy, x)
        k = 1 + amp * 0.45 * math.cos(7 * t + 0.3) / max(w, d) * 2.2
        pts.append(Vector((x * k, yy * k + y, z)))
    return pts


skirt = B.loft("Nell_Skirt", [skirt_section(w, d, a, y, z) for z, w, d, a, y in SKIRT], collection=col, materials=[M["navy"]])
F.finish(skirt, "organic")


# ----------------------------------------------------------------------------- loafers
def shoe(side):
    rows = [(0.068, 0.058, 0.050), (0.052, 0.078, 0.074), (0.0, 0.084, 0.086), (-0.05, 0.090, 0.072),
            (-0.11, 0.090, 0.058), (-0.155, 0.078, 0.048), (-0.176, 0.050, 0.036)]
    x = side * 0.077
    st = []
    for y, w, h in rows:
        st.append(B.station(B.superellipse(w, h, 14, 3.2), (x, y, h / 2 - 0.0), axis="Y"))
    ob = B.loft(f"Nell_Shoe_{'R' if side > 0 else 'L'}", st, collection=col, materials=[M["shoe"], M["sole"]])
    for p in ob.data.polygons:
        p.material_index = 1 if p.center.z < 0.014 else 0
    F.finish(ob, "organic")
    return ob


shoes = [shoe(1), shoe(-1)]

# ----------------------------------------------------------------------------- head (structure under the painted face)
HEAD = [  # z, width, depth, y centre
    (1.416, 0.024, 0.024, -0.046),
    (1.428, 0.054, 0.068, -0.036),
    (1.444, 0.090, 0.116, -0.020),
    (1.465, 0.116, 0.148, -0.010),
    (1.490, 0.134, 0.165, -0.005),
    (1.520, 0.145, 0.178, 0.000),
    (1.555, 0.150, 0.188, 0.005),
    (1.590, 0.148, 0.190, 0.010),
    (1.625, 0.128, 0.166, 0.012),
    (1.650, 0.076, 0.096, 0.012),
]
HP = 2.3
FRONT = 12  # index of the -Y point in a 16-point section


def head_dims(z):
    zs = [h[0] for h in HEAD]
    z = min(max(z, zs[0]), zs[-1])
    for a, b in zip(HEAD[:-1], HEAD[1:]):
        if a[0] <= z <= b[0]:
            t = (z - a[0]) / (b[0] - a[0])
            return tuple(a[i] + (b[i] - a[i]) * t for i in (1, 2, 3))
    return HEAD[-1][1:]


hst = [B.station(B.superellipse(w, d, N, HP), (0, y, z), axis="Z") for z, w, d, y in HEAD]
# sculpt the face into the sections: chin point, nose, eye sockets, brow
push = {  # station index: {point index: (dx, dy, dz)}
    1: {12: (0, -0.006, 0)},
    3: {12: (0, -0.004, 0), 11: (0, -0.001, 0), 13: (0, -0.001, 0)},
    4: {12: (0, -0.014, -0.002), 11: (0, -0.003, 0), 13: (0, -0.003, 0)},
    5: {12: (0, -0.004, 0), 10: (0.002, 0.004, 0), 14: (-0.002, 0.004, 0)},
    6: {11: (0, -0.004, 0), 13: (0, -0.004, 0), 12: (0, -0.003, 0)},
}
for si, pts in push.items():
    for pi, dv in pts.items():
        hst[si][pi] = hst[si][pi] + Vector(dv)
head = B.loft("Nell_Head", hst, cap_start="fan", cap_end="point", collection=col, materials=[M["face"]])
F.finish(head, "organic")
# front projection UVs for the painted face
bm = bmesh.new(); bm.from_mesh(head.data)
uv = bm.loops.layers.uv.new("UVMap")
for f in bm.faces:
    for l in f.loops:
        l[uv].uv = ((l.vert.co.x - FX0) / (FX1 - FX0), (l.vert.co.z - FZ0) / (FZ1 - FZ0))
bm.to_mesh(head.data); bm.free()

# ----------------------------------------------------------------------------- bob hair: one thick C-shaped shell
NH = 29  # odd, so the fringe zigzag matches at the front seam


def hair_section(z, open_deg, gap, thick, flare=0.0, zig=0.0, zig_front_only=False, scale=1.0, dims_z=None, thick_front=None):
    w, d, y = head_dims(dims_z if dims_z is not None else z)
    ai, bi = (w / 2 + gap + flare) * scale, (d / 2 + gap + flare) * scale
    t0, t1 = math.radians(-90 + open_deg), math.radians(270 - open_deg)

    def se(a, b, t, zz):
        c, s = math.cos(t), math.sin(t)
        return Vector((a * math.copysign(abs(c) ** (2 / HP), c), y + b * math.copysign(abs(s) ** (2 / HP), s), zz))

    outer, inner = [], []
    for k in range(NH):
        t = t0 + (t1 - t0) * k / (NH - 1)
        zz = z
        if zig:
            front = max(0.0, -math.sin(t))  # 1 at the front
            wob = math.cos(k * math.pi)       # alternate up/down every point -> chunky strands
            zz = z + zig * wob * (front if zig_front_only else 1.0)
        fw = max(0.0, -math.sin(t)) ** 2
        th = thick if thick_front is None else thick + (thick_front - thick) * fw
        outer.append(se(ai + th, bi + th, t, zz))
        inner.append(se(ai, bi, t, zz + 0.0005))
    return outer + inner[::-1]


HS = [
    hair_section(1.668, 0.0, -0.03, 0.0, dims_z=1.650, scale=0.25),      # crown, collapses to a seam
    hair_section(1.660, 0.0, -0.004, 0.018, dims_z=1.650),
    hair_section(1.640, 0.0, -0.004, 0.021, dims_z=1.630),
    hair_section(1.600, 0.0, -0.004, 0.022, dims_z=1.595),
    hair_section(1.572, 0.0, -0.004, 0.022, thick_front=0.015),
    hair_section(1.560, 0.0, -0.004, 0.022, thick_front=0.011, zig=0.009, zig_front_only=True),  # fringe edge
    hair_section(1.554, 60, -0.002, 0.023, dims_z=1.555),
    hair_section(1.520, 54, 0.000, 0.024, dims_z=1.555),
    hair_section(1.480, 50, 0.000, 0.024, flare=0.004, dims_z=1.555),
    hair_section(1.440, 47, 0.000, 0.022, flare=0.007, dims_z=1.555, zig=0.006),
    hair_section(1.428, 47, 0.000, 0.000, flare=0.002, dims_z=1.555, zig=0.006),   # ends tuck in, zero thickness
]
hair = B.loft("Nell_Hair", HS, cap_start=None, cap_end=None, collection=col, materials=[M["hair"]])
F.finish(hair, "organic")


def fix_hair_seam(obj):
    """The closed fringe seam welds its two end walls onto each other: drop both copies, re-orient."""
    bm = bmesh.new(); bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0008)
    seen = {}
    for f in bm.faces:
        key = frozenset(tuple(round(c, 4) for c in v.co) for v in f.verts)
        seen.setdefault(key, []).append(f)
    dup = [f for fs in seen.values() if len(fs) > 1 for f in fs]
    # the weld already merged the two walls into one internal wall lying in the X=0 plane
    dup += [f for f in bm.faces if f not in dup and all(abs(v.co.x) < 1e-4 for v in f.verts)
            and any(len(e.link_faces) > 2 for e in f.edges)]
    bmesh.ops.delete(bm, geom=dup, context="FACES_ONLY")
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.0002)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bm.calc_volume(signed=True) < 0:  # a thin C-shell can fool recalc
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    bm.to_mesh(obj.data); bm.free()
    print("hair seam: removed", len(dup), "duplicate wall faces")


fix_hair_seam(hair)

from mathutils import Matrix
HEAD_SCALE = 1.08
piv = Vector((0, 0.0, 1.41))
Mx = Matrix.Translation(piv) @ Matrix.Scale(HEAD_SCALE, 4) @ Matrix.Translation(-piv)
for o in (head, hair):
    o.data.transform(Mx)
    o.data.update()

# ----------------------------------------------------------------------------- painted hair
HAIR_PNG = os.path.join(OUT_MODEL, "nell_hair.png")
HV0, HV1 = 1.39, 1.72          # metric height range the hair texture covers
HAIR_CY = 0.012                # head centre (y) the cylindrical unwrap turns around


def unwrap_hair(obj):
    """Cylindrical UVs around the head: u = angle (0 at the back, the seam sits in the front parting),
    v = height. Strand lines painted vertically then run down from the crown, like real hair."""
    bm = bmesh.new(); bm.from_mesh(obj.data)
    uv = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        us = []
        for l in f.loops:
            co = l.vert.co
            us.append((math.atan2(co.x, co.y - HAIR_CY) / (2 * math.pi)) % 1.0)
        if max(us) - min(us) > 0.5:  # face crosses the front seam: keep it continuous
            us = [u + 1.0 if u < 0.5 else u for u in us]
        for l, u in zip(f.loops, us):
            l[uv].uv = (u, (l.vert.co.z - HV0) / (HV1 - HV0))
    bm.to_mesh(obj.data); bm.free()


def paint_hair():
    W, H = 1024, 512
    U, V = np.meshgrid((np.arange(W) + 0.5) / W, (np.arange(H) + 0.5) / H)
    Z = HV0 + V * (HV1 - HV0)
    base = np.array(HAIR)
    dark = np.array((0.36, 0.12, 0.08))
    lite = np.array((0.95, 0.58, 0.40))
    img = np.zeros((H, W, 3)); img[:] = base
    # value: a little lighter on top, darker toward the tips
    t = np.clip((Z - 1.43) / (1.66 - 1.43), 0, 1)[..., None]
    img[:] = img * (0.80 + 0.28 * t)

    # strand clumps: wide soft bands + thin dark parting lines, all periodic in u so the wrap is seamless
    rng = np.random.default_rng(3)
    clumps = np.zeros_like(U)
    for f, amp in ((18, 0.5), (31, 0.3), (53, 0.2)):
        ph = rng.random()
        clumps += amp * np.sin(2 * np.pi * (f * U + ph + 0.15 * np.sin(2 * np.pi * (3 * U + Z * 4))))
    img[:] = img * (1 + 0.07 * clumps[..., None])
    # thin dark strand lines: few, uneven strength, each broken up along its length
    lines = np.zeros_like(U)
    for f, w in ((19, 0.94), (29, 0.96)):
        ph = rng.random()
        s_ = np.sin(2 * np.pi * (f * U + ph + 0.04 * np.sin(2 * np.pi * Z * 6)))
        idx = np.floor(f * U + ph + 0.25).astype(int)
        strength = 0.35 + 0.65 * ((idx * 0.618 + f * 0.13) % 1.0)
        breakup = np.clip(np.sin(2 * np.pi * (Z * 9 + idx * 0.37)) * 1.5 + 0.6, 0, 1)
        lines = np.maximum(lines, np.clip((s_ - w) / (1 - w), 0, 1) * strength * breakup)
    fade = np.clip((1.655 - Z) / 0.05, 0, 1)            # lines fade out toward the crown whorl
    a = (lines * 0.45 * fade)[..., None]
    img[:] = img * (1 - a) + dark * a

    # anime 'angel ring' highlight: soft top, uneven strand-shaped teeth hanging off the bottom
    TEETH = 27
    tu = U * TEETH
    tid = np.floor(tu).astype(int)
    h = lambda k, salt: ((k * 0.7548777 + salt) * 9.13) % 1.0      # cheap stable per-tooth random
    frac = tu - tid
    centre = 0.3 + 0.4 * h(tid, 0.1)
    tri = np.clip(1 - np.abs(frac - centre) / (0.35 + 0.2 * h(tid, 0.3)), 0, 1)
    length = 0.004 + 0.013 * h(tid, 0.7)
    bot = 1.630 - length * tri
    top = 1.643 + 0.004 * np.sin(2 * np.pi * (3 * U + 0.1))
    ring = np.clip((Z - bot) / 0.002, 0, 1) * np.clip((top - Z) / 0.007, 0, 1)
    ring *= 0.35 + 0.65 * np.clip(np.cos(2 * np.pi * (U - 0.5)) * 0.8 + 0.4, 0, 1)   # strongest at the front
    ring *= 1 - 0.6 * lines
    a = (ring * 0.42)[..., None]
    img[:] = img * (1 - a) + lite * a

    # darker under-layer just above the tips and at the fringe edge, for depth
    a = (np.clip((1.47 - Z) / 0.05, 0, 1) * 0.35)[..., None]
    img[:] = img * (1 - a) + dark * a

    img = np.clip(img, 0, 1)
    rgba = np.concatenate([img, np.ones((H, W, 1))], axis=2).astype(np.float32)
    im = bpy.data.images.new("nell_hair", W, H, alpha=False)
    im.colorspace_settings.name = "sRGB"
    im.pixels.foreach_set(rgba.ravel())
    im.filepath_raw = HAIR_PNG; im.file_format = "PNG"; im.save()
    return HAIR_PNG


unwrap_hair(hair)
M["hair"] = F.vc_material("M_Nell_Hair", (1, 1, 1), roughness=0.6, texture=paint_hair())
hair.data.materials[0] = M["hair"]


# ----------------------------------------------------------------------------- painted clothes
# Detail is painted in 3D: every texel knows its world position, material and normal, so seams,
# stitches and folds are placed on the body the way a tailor would, then stored in the UV texture.
def smart_unwrap(obj, margin=0.004):
    for o in bpy.context.scene.objects:
        if o is not None:
            o.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")


def raster(obj, res):
    """Per texel: world position, material index, face normal (-1 material = empty)."""
    me = obj.data
    me.calc_loop_triangles()
    uvd = me.uv_layers.active.data
    P = np.zeros((res, res, 3)); Nn = np.zeros((res, res, 3)); Mi = -np.ones((res, res), int)
    mw = obj.matrix_world
    for t in me.loop_triangles:
        uv = np.array([uvd[l].uv[:] for l in t.loops]) * res - 0.5
        co = np.array([(mw @ me.vertices[v].co)[:] for v in t.vertices])
        x0, y0 = np.floor(uv.min(0)).astype(int); x1, y1 = np.ceil(uv.max(0)).astype(int)
        x0, y0 = max(x0, 0), max(y0, 0); x1, y1 = min(x1, res - 1), min(y1, res - 1)
        if x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        (ax, ay), (bx, by), (cx, cy) = uv
        den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(den) < 1e-12:
            continue
        l0 = ((by - cy) * (gx - cx) + (cx - bx) * (gy - cy)) / den
        l1 = ((cy - ay) * (gx - cx) + (ax - cx) * (gy - cy)) / den
        l2 = 1 - l0 - l1
        m = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
        if not m.any():
            continue
        pos = l0[..., None] * co[0] + l1[..., None] * co[1] + l2[..., None] * co[2]
        P[gy[m], gx[m]] = pos[m]
        Nn[gy[m], gx[m]] = (mw.to_3x3() @ t.normal)[:]
        Mi[gy[m], gx[m]] = t.material_index
    return P, Mi, Nn


def dilate(img, filled, steps=6):
    img, filled = img.copy(), filled.copy()
    for _ in range(steps):
        acc = np.zeros_like(img); cnt = np.zeros(filled.shape)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            f = np.roll(np.roll(filled, dx, 1), dy, 0)
            acc += np.roll(np.roll(img, dx, 1), dy, 0) * f[..., None]; cnt += f
        new = (~filled) & (cnt > 0)
        img[new] = acc[new] / cnt[new][:, None]
        filled = filled | new
    return img


def line(d, half, soft=0.0007):
    """coverage of a line of half-width `half` (m) given distance d (m)"""
    return np.clip((half + soft - np.abs(d)) / soft, 0, 1)


def mix(col, c2, a):
    return col * (1 - a[..., None]) + np.array(c2) * a[..., None] if np.ndim(c2) == 1 else col * (1 - a[..., None]) + c2 * a[..., None]


def arm_coords(P, side):
    """distance from the arm's centre line, arc length s along it, and the local hand axes."""
    pts = [np.array(p[:]) for p in ARM_PATHS[side]]
    best_d = np.full(P.shape[:-1], 9.0); best_s = np.zeros(P.shape[:-1]); acc = 0.0
    best_q = np.zeros(P.shape)
    for a, b in zip(pts[:-1], pts[1:]):
        ab = b - a; L = np.linalg.norm(ab); d = ab / L
        t = np.clip(((P - a) @ d), 0, L)
        foot = a + t[..., None] * d
        dist = np.linalg.norm(P - foot, axis=-1)
        m = dist < best_d
        best_d[m] = dist[m]; best_s[m] = acc + t[m]; best_q[m] = (P - foot)[m]
        acc += L
    return best_d, best_s, best_q


def paint_body(P, Mi, Nn):
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    col = np.zeros(P.shape)
    for i, c in enumerate((SKIN, JACKET, NAVY)):
        col[Mi == i] = c
    jacket, navy, skin = Mi == JACKET_I, Mi == NAVY_I, Mi == SKIN_I
    front = Y < 0.0
    ang = np.arctan2(X, -(Y - 0.004))            # 0 at the front centre, +-pi/2 at the sides

    on_arm = np.zeros(X.shape, bool); arm_s = np.zeros(X.shape); arm_q = np.zeros(P.shape)
    for side in (1, -1):
        d, s_, q = arm_coords(P, side)
        m = (d < 0.065) & (X * side > 0.115)
        on_arm |= m; arm_s[m] = s_[m]; arm_q[m] = q[m]
    torso = ~on_arm

    # jacket: light from above, a touch darker toward the hem and under the arms
    shade = 1.0 + 0.06 * np.clip((Z - 1.2) / 0.15, -1, 1)
    col *= np.where(jacket, shade, 1.0)[..., None]
    # front opening, slightly off centre, with a shadow under the overlapping edge
    op = jacket & torso & front & (Z > 1.108) & (Z < 1.372)
    col = mix(col, np.array(JACKET) * 0.55, line(X - 0.006, 0.0007) * op)
    col = mix(col, np.array(JACKET) * 0.80, np.clip(1 - (X - 0.006) / 0.008, 0, 1) * (X > 0.0067) * op * 0.6)
    col = mix(col, np.array(JACKET) * 1.12, line(X - 0.0045, 0.0006) * op * 0.7)
    # two small press-studs on the overlap
    for zb in (1.33, 1.17):
        stud = np.clip((0.0045 - np.hypot(X - 0.013, Z - zb)) / 0.0008, 0, 1) * front * jacket
        col = mix(col, np.array(JACKET) * 0.72, stud)
        col = mix(col, np.array(JACKET) * 1.15, np.clip((0.0022 - np.hypot(X - 0.0125, Z - zb - 0.0012)) / 0.0008, 0, 1) * front * jacket)
    # hem topstitch (dashed) and a soft under-bust drape shadow
    dash = (np.sin(ang * 140) > -0.2)
    col = mix(col, np.array(JACKET) * 0.70, line(Z - 1.117, 0.0006) * jacket * torso * dash)
    col = mix(col, np.array(JACKET) * 0.86, np.clip(1 - np.abs(Z - 1.135) / 0.02, 0, 1) * jacket * torso * front * np.clip(1 - np.abs(X) / 0.09, 0, 1) * 0.5)
    # side seams and shoulder seams
    col = mix(col, np.array(JACKET) * 0.74, line(np.abs(ang) - math.pi / 2, 0.004) * jacket * torso * (Z < 1.30))
    col = mix(col, np.array(JACKET) * 0.74, line(Y - 0.008, 0.0007) * jacket * torso * (Nn[..., 2] > 0.25))
    # armhole seam: ring round the shoulder joint
    for side in (1, -1):
        Sj = np.array(ARM_PATHS[side][0][:])
        r = np.linalg.norm(P - Sj, axis=-1)
        col = mix(col, np.array(JACKET) * 0.72, line(r - 0.058, 0.0008) * jacket * (X * side > 0.11))
    # sleeves: soft elbow creases on the inside of the bend, shading toward the cuff
    elbow = on_arm & jacket & (np.abs(arm_s - 0.275) < 0.05)
    inner = np.clip((-arm_q[..., 1] - 0.012) / 0.015, 0, 1)
    crease = np.clip((np.sin((arm_s - 0.275) * 2 * math.pi / 0.028) - 0.55) / 0.45, 0, 1)
    col = mix(col, np.array(JACKET) * 0.80, crease * elbow * inner * np.clip(1 - np.abs(arm_s - 0.275) / 0.04, 0, 1) * 0.6)
    col *= np.where(on_arm & jacket, 1.0 - 0.07 * np.clip((arm_s - 0.25) / 0.2, 0, 1), 1.0)[..., None]
    # cuffs: stitch near both edges, lighter turned-back edge
    cuff = on_arm & navy
    col = mix(col, np.array(NAVY) * 1.7, line(arm_s - 0.457, 0.0006) * cuff)
    col = mix(col, np.array(NAVY) * 0.6, line(arm_s - 0.500, 0.0006) * cuff)

    # waistband: darts front and back, dashed topstitch under the jacket hem
    wb = navy & torso & (Z > 0.95) & (Z < 1.095)
    for xd in (0.055, -0.055):
        dart = line(X - xd * (1 - (1.09 - Z) * 0.4), 0.0007) * np.clip((Z - 0.975) / 0.04, 0, 1)
        col = mix(col, np.array(NAVY) * 0.55, dart * wb)
    col = mix(col, np.array(NAVY) * 1.6, line(Z - 1.086, 0.0005) * wb * dash)
    # collar: lit top edge, stitch line
    collar = navy & torso & (Z > 1.33)
    col = mix(col, np.array(NAVY) * 1.45, np.clip((Z - 1.398) / 0.008, 0, 1) * collar)
    col = mix(col, np.array(NAVY) * 1.7, line(Z - 1.388, 0.0005) * collar * dash)

    # skin: knees, finger gaps, a warm shade under the jaw on the neck
    knee = np.clip(1 - np.hypot(np.abs(X) - 0.082, Z - 0.47) / 0.03, 0, 1) * front * skin
    col = mix(col, (0.93, 0.68, 0.60), knee * 0.45)
    hand = on_arm & skin & (arm_s > 0.612)
    for side in (1, -1):
        Wp, Tp = (np.array(p[:]) for p in ARM_PATHS[side][2:])
        d = (Tp - Wp) / np.linalg.norm(Tp - Wp)
        side_axis = np.cross(d, (1, 0, 0)); side_axis /= np.linalg.norm(side_axis)
        v = arm_q @ side_axis
        hs = hand & (X * side > 0)
        fade = np.clip((arm_s - 0.612) / 0.015, 0, 1)
        for off in (-0.021, 0.0, 0.021):
            col = mix(col, np.array(SKIN) * 0.72, line(v - off, 0.0006) * hs * fade)
    neck = skin & torso & (Z > 1.40)
    col = mix(col, np.array(SKIN) * 0.84, np.clip((1.44 - Z) / 0.03, 0, 1) * neck * front * 0.0 + np.clip((Z - 1.43) / 0.03, 0, 1) * neck * 0.4)
    return np.clip(col, 0, 1)


def paint_skirt(P, Mi, Nn):
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    col = np.zeros(P.shape); col[:] = NAVY
    t = np.arctan2(Y - 0.008, X)
    hemness = np.clip((0.95 - Z) / 0.40, 0, 1)
    fold = np.cos(7 * t + 0.3)
    col *= (1 + 0.22 * fold * hemness)[..., None]                    # crests lit, valleys shaded
    valley = np.clip((-fold - 0.9) / 0.1, 0, 1) * hemness
    col = mix(col, np.array(NAVY) * 0.55, valley * 0.7)
    radial = np.stack([X, Y - 0.008, np.zeros_like(X)], -1)
    inside = (np.sum(radial * Nn, -1) < 0)
    col = np.where(inside[..., None], col * 0.55, col)
    ang = np.arctan2(X, -(Y - 0.008))
    dash = (np.sin(ang * 160) > -0.2)
    col = mix(col, np.array(NAVY) * 1.7, line(Z - 0.531, 0.0006) * dash * ~inside)
    col = mix(col, np.array(NAVY) * 1.5, line(Z - 0.952, 0.0006) * ~inside)            # waist seam
    return np.clip(col, 0, 1)


def paint_shoe(P, Mi, Nn):
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    col = np.where((Mi == 1)[..., None], np.array(SOLE), np.array(SHOE))
    upper = Mi == 0
    strap = upper & (np.abs(Y + 0.058) < 0.012) & (Nn[..., 2] > 0.2)
    col = mix(col, np.array(SHOE) * 0.55, strap.astype(float))
    for e in (-0.070, -0.046):
        col = mix(col, np.array(SHOE) * 2.2, line(Y - e, 0.0006) * upper * (Nn[..., 2] > 0.2))
    slot = upper & (np.abs(Y + 0.058) < 0.0035) & (np.abs(np.abs(X) - 0.077) < 0.010) & (Nn[..., 2] > 0.5)
    col = mix(col, np.array(SHOE) * 0.25, slot.astype(float))
    col = mix(col, np.array(SHOE) * 2.6, line(Z - 0.0165, 0.0006) * upper)               # welt line
    return np.clip(col, 0, 1)


def paint_object(obj, res, fn, png):
    smart_unwrap(obj)
    P, Mi, Nn = raster(obj, res)
    filled = Mi >= 0
    col = fn(P, np.where(filled, Mi, 0), Nn)
    col = dilate(np.where(filled[..., None], col, 0), filled)
    rgba = np.concatenate([col, np.ones((res, res, 1))], 2).astype(np.float32)
    im = bpy.data.images.new(os.path.basename(png), res, res, alpha=False)
    im.colorspace_settings.name = "sRGB"
    im.pixels.foreach_set(rgba.ravel()); im.filepath_raw = png; im.file_format = "PNG"; im.save()
    for i, slot in enumerate(obj.data.materials):
        obj.data.materials[i] = F.vc_material(f"{slot.name}_{obj.name}_Tex", (1, 1, 1), roughness=0.7 if "Shoe" not in slot.name else 0.45, texture=png)
    return png


paint_object(torso, 1024, paint_body, os.path.join(OUT_MODEL, "nell_body.png"))
paint_object(skirt, 512, paint_skirt, os.path.join(OUT_MODEL, "nell_skirt.png"))
for sh in shoes:
    paint_object(sh, 256, paint_shoe, os.path.join(OUT_MODEL, f"{sh.name.lower()}.png"))

# ----------------------------------------------------------------------------- light bake, report
ground = B.slab("ground", B.rounded_rect(4, 4, 0.1), height=0.02, z=-0.02, collection=col)
ground["qa_ignore"] = True
parts = [torso, skirt, head, hair] + shoes
F.bake_vertex_light(parts, occluders=[ground], samples=32, ao=0.55, edge=0.2, key_amount=0.22)
for o in parts:
    print(f"TRIS {o.name}: {F.tri_count(o)}")
print("TRIS total:", sum(F.tri_count(o) for o in parts))
rep = Q.run(objects=parts, budget_tris=6000)

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT_MODEL, "nell_pso.blend"))
if "--no-render" not in sys.argv:
    R.sheet(parts, os.path.join(OUT_SHOTS, "review.png"), front="-Y")
print("DONE")
