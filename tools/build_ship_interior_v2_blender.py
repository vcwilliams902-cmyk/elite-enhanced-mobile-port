"""Ship interior, polished version (v2). Run inside Blender; see run().

Same five-deck octagon tower, openings, heights and furniture places as
build_tng_ship_interior_blender.py, so every spawn point, prompt and light in
scripts/tng_ship_interior_scene.gd still lines up. What is new:
  - real wall sections (kick plate, padding, handrail, canted lockers, cove light) and shaped ribs
  - chamfered, proper furniture; screens, signs and plates from three small atlases
  - soft shading baked into vertex colours ("Color"), never brighter than 1
  - merged by deck and material (a few dozen meshes instead of 547), with separate simple
    collision meshes named *-colonly
Blender axes: +X starboard, +Y fore, +Z up.  glTF export: (x, y, z) -> Godot (x, z, -y).
"""
import json, math, os, random
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
WORK = os.path.join(PROJECT, "backups/ship_interior_work")
TEX = os.path.join(WORK, "tex")
pi = math.pi
DH = 3.8
WALL_H = 3.62
SPLIT = 0.75           # longest edge before a face is cut up, so vertex shading has somewhere to live
DECKS = {1: (0.0, 5.6, 5.4, "Engineering"), 2: (3.8, 5.4, 5.2, "CargoAirlock"), 3: (7.6, 5.2, 5.0, "OpsLounge"),
         4: (11.4, 4.8, 4.6, "HabMedBay"), 5: (15.2, 4.5, 4.4, "CommandBridge")}
CELLS = json.load(open(os.path.join(TEX, "cells.json")))
PAL = CELLS["palette"]

# ---------------------------------------------------------------- mesh store
G = {}            # group -> list of (material, verts, faces, uvs, smooth, shade)
COL = {}          # group -> list of (verts, faces)
cur = {"g": "Deck1"}
STACK = [Matrix.Identity(4)]

class at:
    """with at(x, y, z, rz): draw in a local frame."""
    def __init__(self, x=0, y=0, z=0, rz=0.0, rx=0.0, ry=0.0):
        self.m = Matrix.Translation((x, y, z)) @ Matrix.Rotation(rz, 4, "Z") @ Matrix.Rotation(ry, 4, "Y") @ Matrix.Rotation(rx, 4, "X")
    def __enter__(self): STACK.append(STACK[-1] @ self.m)
    def __exit__(self, *a): STACK.pop()

def group(n): cur["g"] = n

# Each deck gets its own paint: working decks cool and grey, living decks warm, bridge darker in the frame.
DECK_PAINT = {"Deck1": {"wall": "d1_wall", "wall2": "d1_wall2", "rib": "d1_rib"}, "Deck2": {"wall": "d1_wall", "wall2": "d1_wall2", "rib": "d1_rib"},
              "Deck3": {"wall": "d3_wall", "wall2": "d3_wall2", "rib": "d3_rib"}, "Deck4": {"wall": "d3_wall", "wall2": "d4_wall2", "rib": "d3_rib"},
              "Deck5": {"wall": "d5_wall", "wall2": "d5_wall2", "rib": "d5_rib"}}

def puv(col):
    col = DECK_PAINT.get(cur["g"], {}).get(col, col)
    x, y, w, h = PAL[col]
    return ((x + w / 2) / 256, 1 - (y + h / 2) / 256)

def emit(mat, verts, faces, uvs=None, col=None, smooth=False, shade=True):
    M = STACK[-1]
    vs = [M @ Vector(v) for v in verts]
    if uvs is None:
        if col is not None:
            c = puv(col); uvs = [[c] * len(f) for f in faces]
        else:                                   # metre-scale box mapping, 0.5 per metre like the first version
            uvs = []
            for f in faces:
                n = face_n(vs, f); ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
                if az >= ax and az >= ay: uvs.append([(vs[i].x * .5, vs[i].y * .5) for i in f])
                elif ax >= ay: uvs.append([(vs[i].y * .5, vs[i].z * .5) for i in f])
                else: uvs.append([(vs[i].x * .5, vs[i].z * .5) for i in f])
    G.setdefault(cur["g"], []).append((mat, vs, faces, uvs, smooth, shade))

def face_n(vs, f):
    n = Vector((0, 0, 0)); a = vs[f[0]]
    for i in range(1, len(f) - 1): n += (vs[f[i]] - a).cross(vs[f[i + 1]] - a)
    return n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))

def outward(verts, faces):
    c = sum((Vector(v) for v in verts), Vector((0, 0, 0))) / len(verts); out = []
    V = [Vector(v) for v in verts]
    for f in faces:
        fc = sum((V[i] for i in f), Vector((0, 0, 0))) / len(f)
        out.append(f if face_n(V, f).dot(fc - c) >= 0 else tuple(reversed(f)))
    return out

P, GLOSS, DET, SCR = "SI_Paint", "SI_Gloss", "SI_Detail", "SI_Screen"
PADM, WOOD, GRATE = "TNG_Slate_Pad", "TNG_Wood_Walnut", "TNG_Deck_Grate"

# ---------------------------------------------------------------- primitives
def box(c, s, col="wall", ch=0.015, mat=P, rz=0.0, rx=0.0, ry=0.0, skip=""):
    """Chamfered box centred at c. skip drops faces out of sight: any of 'b' bottom, 't' top, 'k' back (-y)."""
    hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
    ch = min(ch, hx * .8, hy * .8, hz * .8)
    if ch < .0135: ch = 0                              # too small to read at 480p
    with at(*c, rz=rz, rx=rx, ry=ry):
        if ch <= 0:
            v = [(x, y, z) for x in (-hx, hx) for y in (-hy, hy) for z in (-hz, hz)]
            f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        else:
            v, idx = [], {}
            for sx in (-1, 1):
                for sy in (-1, 1):
                    for sz in (-1, 1):
                        for ax in range(3):
                            k = [ch, ch, ch]; k[ax] = 0
                            idx[sx, sy, sz, ax] = len(v); v.append((sx * (hx - k[0]), sy * (hy - k[1]), sz * (hz - k[2])))
            f = []
            S = (-1, 1); Q = ((-1, -1), (1, -1), (1, 1), (-1, 1))
            for s_ in S:
                f.append(tuple(idx[s_, a, b, 0] for a, b in Q)); f.append(tuple(idx[a, s_, b, 1] for a, b in Q)); f.append(tuple(idx[a, b, s_, 2] for a, b in Q))
            for a in S:
                for b in S:
                    f.append((idx[-1, a, b, 1], idx[1, a, b, 1], idx[1, a, b, 2], idx[-1, a, b, 2]))
                    f.append((idx[a, -1, b, 0], idx[a, 1, b, 0], idx[a, 1, b, 2], idx[a, -1, b, 2]))
                    f.append((idx[a, b, -1, 0], idx[a, b, 1, 0], idx[a, b, 1, 1], idx[a, b, -1, 1]))
                    for c_ in S: f.append((idx[a, b, c_, 0], idx[a, b, c_, 1], idx[a, b, c_, 2]))
        f = outward(v, f)
        if skip:
            V = [Vector(q) for q in v]; keep = []
            for q in f:
                n = face_n(V, q)
                if ("b" in skip and n.z < -.6) or ("t" in skip and n.z > .6) or ("k" in skip and n.y < -.6): continue
                keep.append(q)
            f = keep
        emit(mat, v, f, col=col if mat in (P, GLOSS) else None)

def extrude(profile, x0, x1, col="wall", mat=P, caps=True, smooth=False):
    """Profile is a list of (y, z); extruded along x. Any winding, may be concave."""
    n = len(profile)
    area = sum(profile[i][0] * profile[(i + 1) % n][1] - profile[(i + 1) % n][0] * profile[i][1] for i in range(n))
    if area < 0: profile = profile[::-1]
    v = [(x0, y, z) for y, z in profile] + [(x1, y, z) for y, z in profile]
    f = [(i, i + n, (i + 1) % n + n, (i + 1) % n)[::-1] for i in range(n)]
    if caps:
        from mathutils.geometry import tessellate_polygon
        tri = tessellate_polygon([[Vector((y, z, 0)) for y, z in profile]])
        for t in tri:
            a, b, c = t
            ar = (profile[b][0] - profile[a][0]) * (profile[c][1] - profile[a][1]) - (profile[c][0] - profile[a][0]) * (profile[b][1] - profile[a][1])
            if ar < 0: a, b, c = a, c, b
            f.append((a + n, b + n, c + n)); f.append((c, b, a))
    emit(mat, v, f, col=col if mat in (P, GLOSS) else None, smooth=smooth)

def lathe(profile, segs, col="steel", mat=P, smooth=True, sweep=2 * pi, start=0.0, sx=1.0, sy=1.0):
    """Profile of (r, z) from bottom to top, spun around local z. Sharp profile points: repeat them."""
    runs, run = [], [profile[0]]
    for p in profile[1:]:
        if p == run[-1]: runs.append(run); run = [p]
        else: run.append(p)
    runs.append(run)
    full = abs(sweep - 2 * pi) < 1e-6
    for run in runs:
        if len(run) < 2: continue
        v, f = [], []
        cnt = segs if full else segs + 1
        for r, z in run:
            for k in range(cnt):
                a = start + sweep * k / segs; v.append((r * math.cos(a) * sx, r * math.sin(a) * sy, z))
        for i in range(len(run) - 1):
            for k in range(segs):
                k2 = (k + 1) % cnt; f.append((i * cnt + k, i * cnt + k2, (i + 1) * cnt + k2, (i + 1) * cnt + k))
        f = [q for q in f if len({tuple(round(c, 5) for c in v[i]) for i in q}) >= 3]
        emit(mat, v, f, col=col if mat in (P, GLOSS) else None, smooth=smooth)

def cyl(c, r, h, col="steel", segs=10, mat=P, axis="z", cap=True, bev=0.0, smooth=True, r2=None):
    r2 = r if r2 is None else r2
    p = []
    b = min(bev, r * .6, h * .4)
    if cap: p += [(0, -h / 2), (r - b, -h / 2)]
    if b: p += [(r - b, -h / 2), (r, -h / 2 + b), (r, -h / 2 + b), (r2, h / 2 - b), (r2, h / 2 - b), (r2 - b, h / 2)]
    else: p += ([(r, -h / 2)] if cap else []) + [(r, -h / 2), (r2, h / 2)]
    if cap: p += [(r2 - b, h / 2), (r2 - b, h / 2), (0, h / 2)]
    rx, ry = {"z": (0, 0), "y": (-pi / 2, 0), "x": (0, pi / 2)}[axis]
    with at(*c, rx=rx, ry=ry): lathe(p, segs, col, mat, smooth)

def tube(pts, r, col="steel", segs=6, mat=P, smooth=True, cap=True):
    pts = [Vector(p) for p in pts]; n = len(pts); v, f = [], []
    up = None
    for i, p in enumerate(pts):
        d0 = (p - pts[i - 1]).normalized() if i else (pts[1] - p).normalized()
        d1 = (pts[i + 1] - p).normalized() if i < n - 1 else d0
        t = (d0 + d1).normalized()
        if up is None:
            ref = Vector((0, 0, 1)) if abs(t.z) < .9 else Vector((1, 0, 0)); up = (ref - t * ref.dot(t)).normalized()
        else: up = (up - t * up.dot(t)).normalized()
        sd = t.cross(up); k = 1 / max(.35, t.dot(d0))
        # widen across the bend so the pipe keeps its thickness
        bend = d1 - d0
        for s in range(segs):
            a = 2 * pi * s / segs; o = up * math.cos(a) + sd * math.sin(a)
            if bend.length > 1e-4:
                bn = (bend - t * bend.dot(t)); bn = bn.normalized() if bn.length > 1e-6 else bn
                o = o + bn * (o.dot(bn) * (k - 1))
            v.append(tuple(p + o * r))
    for i in range(n - 1):
        for s in range(segs):
            s2 = (s + 1) % segs; f.append((i * segs + s, i * segs + s2, (i + 1) * segs + s2, (i + 1) * segs + s))
    if cap: f.append(tuple(range(segs))[::-1]); f.append(tuple((n - 1) * segs + s for s in range(segs)))
    emit(mat, v, f, col=col if mat in (P, GLOSS) else None, smooth=smooth)

def arc(p0, p1, p2, k=4):
    """Round a corner: points of a quadratic curve p0 -> p2 bending at p1."""
    a, b, c = Vector(p0), Vector(p1), Vector(p2)
    return [tuple(a * (1 - t) ** 2 + b * 2 * t * (1 - t) + c * t * t) for t in [i / k for i in range(k + 1)]]

def pillow(c, s, col="teal", bulge=0.03, nx=3, ny=3, mat=P, rx=0.0, rz=0.0, ry=0.0, r=0.06):
    """Soft cushion: a box with rounded rim and a swollen +z face. Smooth shaded."""
    hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
    r = min(r, hx * .45, hy * .45, hz * 1.6)
    xs = [-hx, -hx + r * .35, -hx + r] + [(-hx + r) + (2 * hx - 2 * r) * i / nx for i in range(1, nx)] + [hx - r, hx - r * .35, hx]
    ys = [-hy, -hy + r * .35, -hy + r] + [(-hy + r) + (2 * hy - 2 * r) * i / ny for i in range(1, ny)] + [hy - r, hy - r * .35, hy]
    def drop(t, h):
        e = h - abs(t)
        return 0.0 if e >= r else r * (1 - math.sqrt(max(0.0, 1 - (1 - e / r) ** 2)))
    v, f = [], []; nxv, nyv = len(xs), len(ys)
    for y in ys:
        for x in xs:
            z = hz - min(max(drop(x, hx), drop(y, hy)), 2 * hz * .9) + bulge * (1 - (x / hx) ** 2) * (1 - (y / hy) ** 2)
            v.append((x, y, z))
    for j in range(nyv - 1):
        for i in range(nxv - 1): f.append((j * nxv + i, j * nxv + i + 1, (j + 1) * nxv + i + 1, (j + 1) * nxv + i))
    base = len(v); rim = [i for i in range(nxv)] + [j * nxv + nxv - 1 for j in range(1, nyv)] + [(nyv - 1) * nxv + i for i in range(nxv - 2, -1, -1)] + [j * nxv for j in range(nyv - 2, 0, -1)]
    for i in rim: v.append((v[i][0], v[i][1], -hz))
    m = len(rim)
    for k in range(m): k2 = (k + 1) % m; f.append((rim[k], base + k, base + k2, rim[k2]))
    f.append(tuple(base + k for k in range(m))[::-1])
    uv = None
    if mat not in (P, GLOSS): uv = [[(v[i][0] * .5, .5 + v[i][1] / s[1] * .94) for i in q] for q in f]   # pleats run the short way, stitched hem at both ends
    with at(*c, rx=rx, rz=rz, ry=ry): emit(mat, v, f, uvs=uv, col=col if mat in (P, GLOSS) else None, smooth=True)

def decal(name, c, w, h, kind="screen", rx=0.0, rz=0.0, ry=0.0, reps=1.0):
    """Flat picture facing +y in the local frame (stands up: x right when looking at it from +y)."""
    x, y, cw, ch = CELLS[kind][name]; W, H = (2048, 1024) if kind == "screen" else (512, 512)
    e = .75
    u0, u1, v0, v1 = (x + e) / W, (x + cw - e) / W, 1 - (y + ch - e) / H, 1 - (y + e) / H
    n = max(1, int(round(reps)))
    with at(*c, rz=rz, rx=rx, ry=ry):
        v, f, uv = [], [], []
        for i in range(n):
            a, b = w / 2 - w * i / n, w / 2 - w * (i + 1) / n; k = len(v)
            v += [(a, 0, -h / 2), (b, 0, -h / 2), (b, 0, h / 2), (a, 0, h / 2)]
            f.append((k, k + 1, k + 2, k + 3)); uv.append([(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
        emit(SCR if kind == "screen" else DET, v, f, uvs=uv, shade=kind != "screen")

def flat(name, c, w, h, kind="detail", rz=0.0, reps=1):
    """Decal lying on a surface, facing up."""
    _flat(name, c, w, h, kind, rz, reps)

def _flat(name, c, w, h, kind, rz, reps):
    with at(*c, rz=rz):
        with at(0, 0, 0, rx=pi / 2): decal(name, (0, 0, 0), w, h, kind, rz=0.0, reps=reps)

def glow(col, c, s, rz=0.0, rx=0.0, ry=0.0, ch=0.0):
    x, y, w, h = CELLS["screen"]["glow_" + col]; uvp = ((x + w / 2) / 2048, 1 - (y + h / 2) / 1024)
    hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
    v = [(a, b, d) for a in (-hx, hx) for b in (-hy, hy) for d in (-hz, hz)]
    f = outward(v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
    with at(*c, rz=rz, rx=rx, ry=ry): emit(SCR, v, f, uvs=[[uvp] * 4 for _ in f], shade=False)

def glow_ring(col, r0, r1, z, segs=24, sweep=2 * pi, start=0.0):
    x, y, w, h = CELLS["screen"]["glow_" + col]; uvp = ((x + w / 2) / 2048, 1 - (y + h / 2) / 1024)
    v, f = [], []
    for k in range(segs + 1):
        a = start + sweep * k / segs; v += [(r0 * math.cos(a), r0 * math.sin(a), z), (r1 * math.cos(a), r1 * math.sin(a), z)]
    for k in range(segs): f.append((2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2))
    emit(SCR, v, f, uvs=[[uvp] * 4 for _ in f], shade=False)

def col_box(c, s, rz=0.0, rx=0.0):
    hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
    v = [(x, y, z) for x in (-hx, hx) for y in (-hy, hy) for z in (-hz, hz)]
    f = outward(v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
    with at(*c, rz=rz, rx=rx): COL.setdefault(cur["g"], []).append(([STACK[-1] @ Vector(q) for q in v], f))

def col_cyl(c, r, h, segs=10):
    v = [(r * math.cos(2 * pi * k / segs), r * math.sin(2 * pi * k / segs), z) for z in (-h / 2, h / 2) for k in range(segs)]
    f = [(k, (k + 1) % segs, (k + 1) % segs + segs, k + segs) for k in range(segs)] + [tuple(range(segs))[::-1], tuple(range(segs, 2 * segs))]
    with at(*c): COL.setdefault(cur["g"], []).append(([STACK[-1] @ Vector(q) for q in v], f))

def oct_pts(rx, ry, ch=.26):
    dx, dy = rx * ch, ry * ch
    return [(-rx + dx, -ry), (rx - dx, -ry), (rx, -ry + dy), (rx, ry - dy), (rx - dx, ry), (-rx + dx, ry), (-rx, ry - dy), (-rx, -ry + dy)]

def ring(outer, inner, z0, z1, col=None, mat=P, up=True):
    """Band between two octagons (z0 at outer edge, z1 at inner edge)."""
    v = [(x, y, z0) for x, y in outer] + [(x, y, z1) for x, y in inner]
    f = [(i, (i + 1) % 8, (i + 1) % 8 + 8, i + 8) for i in range(8)]
    if not up: f = [q[::-1] for q in f]
    emit(mat, v, f, col=col)

def plate(pts, z, col=None, mat=P, up=True):
    """Filled octagon as nested rings, so vertex shading works across it."""
    k = [1.0, .8, .6, .4, .2]
    rings = [[(x * s, y * s) for x, y in pts] for s in k]
    for a, b in zip(rings, rings[1:]): ring(a, b, z, z, col, mat, up)
    v = [(x, y, z) for x, y in rings[-1]] + [(0, 0, z)]
    f = [(i, (i + 1) % 8, 8) for i in range(8)]
    emit(mat, v, f if up else [q[::-1] for q in f], col=col)

# ---------------------------------------------------------------- shared furniture
def screen_on(name, c, w, h, tilt=0.0, bezel="black", depth=.06, rz=0.0):
    """Framed monitor facing +y."""
    with at(*c, rz=rz, rx=tilt):
        box((0, -depth / 2, 0), (w + .09, depth, h + .09), bezel, .02, GLOSS)
        decal(name, (0, .004, 0), w, h)

def console(w, screen, keys, h=2.0, side="rib", body="rib", skirt="rib_dk"):
    """Wall or bank workstation. Back on y=0, operator stands at +y."""
    prof = [(0, 0), (.36, 0), (.40, .05), (.40, .14), (.36, .18), (.40, .60), (.58, .80), (.60, .90), (.57, .94), (.30, 1.06), (.22, 1.10), (.14, h), (.10, h + .06), (0, h + .06)]
    x0, x1 = -w / 2 + .05, w / 2 - .05
    extrude(prof, x0, x1, body, caps=False)
    cheek = [(0, 0), (.40, 0), (.44, .06), (.43, .58), (.62, .78), (.645, .92), (.60, .98), (.33, 1.10), (.26, 1.16), (.18, h + .04), (.14, h + .10), (0, h + .10)]
    for s in (-1, 1):
        a, b = sorted((s * w / 2, s * (w / 2 - .06))); extrude(cheek, a, b, side)
    ang = math.atan2(1.06 - .94, .57 - .30)
    with at(0, .435, 1.004, rx=-ang):                                    # touch panel
        box((0, 0, -.012), (w - .2, .30, .03), "black", .008, GLOSS)
        _flat(keys, (0, 0, .006), w - .26, .25, "screen", pi, max(1, round((w - .26) / 1.1)))
    tl = math.atan2(.08, h - 1.10)
    with at(0, .18, (1.10 + h) / 2, rx=tl):                               # upright screen
        sh = h - 1.10
        box((0, .005, 0), (w - .16, .05, sh - .06), "black", .015, GLOSS)
        if w > 1.45 and h > 1.75:
            decal(screen, (0, .034, .06), min(w - .28, (sh - .22) * 2), min(sh - .22, (w - .28) / 2))
            decal("bandA", (0, .034, -sh / 2 + .10), w - .30, .05)
        else:
            decal(screen, (0, .034, 0), w - .26, sh - .16)
    box((0, .30, .10), (w - .2, .12, .10), skirt, .01)
    glow("soft", (0, .372, .185), (w - .24, .012, .02))
    col_box((0, .30, .5), (w, .60, 1.0)); col_box((0, .12, 1.5), (w, .25, 1.2))

def chair(col="teal", trim="rib_dk", head=True, arms=True, base="steel"):
    """Swivel chair at the origin facing +y."""
    lathe([(.0, .0), (.27, .0), (.27, .0), (.27, .025), (.10, .06), (.05, .09), (.05, .09), (.05, .36), (.05, .36), (.14, .40)], 10, base, GLOSS)
    box((0, 0, .42), (.50, .48, .05), trim, .02)
    pillow((0, .01, .485), (.50, .50, .10), col, .025)
    with at(0, -.235, .50, rx=-.10):
        box((0, -.035, .36), (.44, .05, .72), trim, .02)
        pillow((0, .02, .20), (.43, .30, .08), col, .03, rx=-pi / 2)
        pillow((0, .02, .53), (.43, .34, .08), col, .03, rx=-pi / 2)
        if head: pillow((0, .03, .80), (.30, .17, .09), trim, .02, rx=-pi / 2, r=.05)
    if arms:
        for s in (-1, 1):
            tube(arc((s * .24, -.16, .42), (s * .33, -.16, .42), (s * .33, -.16, .56), 3) + [(s * .33, -.14, .66)], .018, base, 6, GLOSS)
            box((s * .33, .03, .68), (.075, .36, .045), trim, .018)

def crate(s, kind="crate", col="tan", rz=0.0):
    """Container standing on the origin."""
    x, y, z = s
    with at(0, 0, 0, rz=rz):
        box((0, 0, z / 2), (x - .04, y - .04, z - .04), col, .02)
        for sx in (-1, 1):
            for sy in (-1, 1): box((sx * (x / 2 - .05), sy * (y / 2 - .05), z / 2), (.11, .11, z), "graphite", .025)
        for zz in (.04, z - .04):
            for sy in (-1, 1): box((0, sy * (y / 2 - .04), zz), (x - .18, .08, .08), "graphite", .015)
            for sx in (-1, 1): box((sx * (x / 2 - .04), 0, zz), (.08, y - .18, .08), "graphite", .015)
        for a, w in ((0, x), (pi, x), (pi / 2, y), (-pi / 2, y)):
            with at(0, 0, z / 2, rz=a): decal(kind, (0, (y if a in (0, pi) else x) / 2 - .012, 0), min(w, z) * .62, min(w, z) * .62, "detail")
        col_box((0, 0, z / 2), (x, y, z))

def bottle(x, y, z, col, h=.26, r=.04):
    with at(x, y, z): lathe([(0, 0), (r, 0), (r, 0), (r, h * .55), (r * .4, h * .72), (r * .4, h)], 7, col, GLOSS)

def plant(h=.9, r=.22, seed=1):
    rd = random.Random(seed)
    lathe([(0, 0), (r * .8, 0), (r * .8, 0), (r, .38), (r, .38), (r * .84, .38), (r * .84, .34), (r * .84, .34), (0, .34)], 10, "wall", P)
    v, f = [], []
    for i in range(11):
        a = i * 2.4 + rd.uniform(-.3, .3); L = h * rd.uniform(.55, 1.0); sp = rd.uniform(.16, .42); w = rd.uniform(.05, .085)
        ca, sa = math.cos(a), math.sin(a); k = len(v)
        for t, ww in ((0, .2), (.35, 1), (.7, .85), (1, 0.05)):
            rr = .04 + sp * t ** 1.4; zz = .34 + L * (t - .32 * t * t)
            v += [(ca * rr - sa * w * ww, sa * rr + ca * w * ww, zz), (ca * rr + sa * w * ww, sa * rr - ca * w * ww, zz + .004)]
        for q in range(3): f.append((k + 2 * q, k + 2 * q + 1, k + 2 * q + 3, k + 2 * q + 2))
    emit(P, v, f, uvs=[[puv("leaf" if (i // 3) % 3 else "green")] * 4 for i in range(len(f))])

def pipes_v(x0, x1, z0, z1, y=.10, seed=0):
    """Service riser: pipes, valve, gauge, cable tray, in a dark recess."""
    rd = random.Random(seed); x = x0 + .10
    cols = ["steel", "orange", "steel_lt", "rib_dk", "brass", "steel", "bluecase"]
    while x < x1 - .06:
        r = rd.choice((.035, .05, .065)); c = rd.choice(cols)
        if x + r > x1 - .04: break
        if rd.random() < .3:
            zz = rd.uniform(z0 + .6, z1 - .8); o = rd.choice((.1, .14))
            tube([(x, y, z0), (x, y, zz)] + arc((x, y, zz), (x, y + .02, zz + .10), (x, y + o, zz + .16), 3)[1:] + arc((x, y + o, zz + .34), (x, y + o, zz + .46), (x, y, zz + .50), 3) + [(x, y, z1)], r, c, 7)
        else: tube([(x, y, z0), (x, y, z1)], r, c, 7)
        for zz in (z0 + rd.uniform(.25, .5), z1 - rd.uniform(.3, .7)): cyl((x, y, zz), r + .022, .06, "steel_lt", 8, GLOSS, bev=.01)
        if rd.random() < .35:
            zz = rd.uniform(z0 + .9, z0 + 1.5); cyl((x, y + r + .05, zz), .015, .10, "steel_lt", 6, axis="y")
            with at(x, y + r + .10, zz, rx=pi / 2): tube([(.06 * math.cos(a), .06 * math.sin(a), 0) for a in [k * 2 * pi / 8 for k in range(9)]], .013, "red", 5)
        x += 2 * r + rd.choice((.05, .07, .10))

# ---------------------------------------------------------------- walls
RIB = [(0, 0), (.30, 0), (.30, .10), (.25, .22), (.20, .42), (.17, 1.05), (.175, 2.10), (.24, 2.48), (.40, 2.88), (.66, 3.22), (.92, 3.42), (.96, 3.50), (.96, WALL_H), (0, WALL_H)]
RIB_IN = [(y + .022, z) for y, z in RIB[2:11]]

def rib(w=.22, hold=None, accent="rib_dk"):
    """Structural rib at the local origin, against the wall, sweeping into the ceiling."""
    extrude(RIB, -w / 2, w / 2, "rib")
    n = len(RIB_IN); a = w * .24                                          # raised centre strip
    v = [(-a, y, z) for y, z in RIB_IN] + [(a, y, z) for y, z in RIB_IN]
    f = [(i, i + 1, i + 1 + n, i + n) for i in range(n - 1)]
    emit(P, v, [q[::-1] for q in f], col=accent)
    for s in (-1, 1):
        vv = [(s * a, y, z) for y, z in RIB_IN] + [(s * a, y - .024, z) for y, z in RIB_IN]
        ff = [(i, i + 1, i + 1 + n, i + n) for i in range(n - 1)]
        emit(P, vv, ff if s > 0 else [q[::-1] for q in ff], col=accent)
    if hold: grab((0, .20, 1.30), hold)

def grab(c, col="orange", L=.40, vertical=True, out=.07):
    """Padded zero-g grab bar."""
    with at(*c):
        a = L / 2
        p = [(0, 0, -a)] + arc((0, out * .5, -a), (0, out, -a), (0, out, -a + .05), 2) + arc((0, out, a - .05), (0, out, a), (0, out * .5, a), 2) + [(0, 0, a)]
        if not vertical: p = [(z, y, 0) for _, y, z in p]
        tube(p, .019, col, 6)

def bay_base(w, kick="rib_dk"):
    """Kick plate with floor light, shared by all solid bays. Local frame: wall at y=0, room at +y."""
    h = w / 2
    extrude([(0, 0), (.16, 0), (.16, .16), (.19, .20), (.19, .30), (.14, .36), (0, .36)], -h, h, kick, caps=False)
    glow("soft", (0, .168, .18), (w - .16, .012, .018))

def bay_top(w, lockers=2, cove="warm"):
    """Canted overhead lockers, cove light beneath, vent above."""
    h = w / 2
    extrude([(0, 2.46), (.16, 2.46), (.30, 2.54), (.36, 2.60), (.50, 3.12), (.50, 3.18), (.44, 3.24), (0, 3.24)], -h, h, "wall2", caps=False)
    a = math.atan2(.14, .52); n = lockers; dw = (w - .10) / n
    for i in range(n):
        x = -h + .05 + dw * (i + .5)
        with at(x, .437, 2.86, rx=-a):
            box((0, 0, 0), (dw - .05, .035, .44), "wall", .012)
            box((0, .022, -.15), (.16, .02, .035), "graphite", .006)
            box((dw * .30, .020, .13), (.10, .006, .05), "teal_lt", 0)
    glow(cove, (0, .20, 2.452), (w - .12, .07, .02))
    extrude([(0, 3.24), (.30, 3.24), (.46, 3.40), (.46, WALL_H), (0, WALL_H)], -h, h, "rib_dk", caps=False)

def bay(kind, w, seed=0, d=1):
    h = w / 2; rd = random.Random(seed * 7 + d)
    warm = d in (3, 4)
    pad = {1: "teal", 2: "rib_dk", 3: "teal", 4: "burgundy", 5: "navy"}[d]
    top = True
    if kind == "window": return bay_window(w, seed, d)
    if kind == "open": return
    bay_base(w)
    if kind in ("pad", "screen"):
        box((0, .06, 1.42), (w, .12, 2.12), "wall", 0)
        box((0, .125, .46), (w - .06, .03, .18), "wall2", .01)
        n = 2 if w > 1.1 else 1; pw = (w - .12) / n
        if kind == "pad":
            for i in range(n): pillow((-h + .06 + pw * (i + .5), .13, 1.00), (pw - .03, .72, .11), pad, .022, 2, 2, rx=-pi / 2, mat=PADM if pad == "teal" else P, r=.05)
            for i in range(n): pillow((-h + .06 + pw * (i + .5), .13, 1.72), (pw - .03, .64, .11), pad, .022, 2, 2, rx=-pi / 2, mat=PADM if pad == "teal" else P, r=.05)
            tube([(-h + .10, .16, 1.385), (-h + .10, .235, 1.385), (h - .10, .235, 1.385), (h - .10, .16, 1.385)], .018, "orange" if d in (1, 2) else "steel_lt", 6, P if d in (1, 2) else GLOSS)
            box((0, .13, 2.22), (w - .06, .03, .30), "wall2", .01)
            decal(rd.choice(("bandA", "bandB", "bandC")), (0, .148, 2.22), w - .30, .045)
        else:
            sw = min(w - .34, 1.25)
            for i in range(n): pillow((-h + .06 + pw * (i + .5), .12, .92), (pw - .03, .56, .10), pad, .02, 2, 2, rx=-pi / 2, mat=PADM if pad == "teal" else P, r=.05)
            box((0, .13, 1.72), (w - .10, .05, .86), "rib_dk", .02)
            scr = rd.choice({1: ("reactor", "systems"), 2: ("cargo", "systems"), 3: ("nav", "systems"), 4: ("systems", "chart"), 5: ("nav", "systems")}[d])
            screen_on(scr, (0, .20, 1.76), sw, sw / 2)
            decal(rd.choice(("keysA", "keysB", "keysC")), (0, .162, 1.36), sw * .8, .09)
            box((0, .13, 2.26), (w - .06, .03, .22), "wall2", .01)
    elif kind == "panel":
        box((0, .05, 1.42), (w, .10, 2.12), "wall", 0)
        n = 2 if w > 1.1 else 1; pw = (w - .10) / n
        for i in range(n):
            x = -h + .05 + pw * (i + .5)
            box((x, .10, .86), (pw - .04, .05, .92), "wall2", .015); box((x, .10, 1.86), (pw - .04, .05, 1.02), "wall", .015)
            t = rd.choice(("hatch", "darkhatch", "vent", "hatch", "label_b", None))
            if t: s = .46 if t != "label_b" else .34; decal(t, (x, .128, rd.choice((.80, .92))), s, s if t in ("hatch", "darkhatch") else s / (2 if t == "vent" else 4), "detail")
            if rd.random() < .5: decal(rd.choice(("label_a", "label_b", "gauge", "keypad")), (x + pw * .2, .128, 1.62), .20 if rd.random() < .6 else .16, .16 if rd.random() < .3 else .10, "detail")
        box((0, .125, 1.36), (w - .04, .03, .05), "rib_dk", .008)
    elif kind == "locker":
        box((0, .05, 1.42), (w, .10, 2.12), "rib_dk", 0)
        n = max(1, int(round(w / .62))); pw = (w - .08) / n
        for i in range(n):
            x = -h + .04 + pw * (i + .5); box((x, .13, 1.40), (pw - .03, .12, 2.02), "wall2", .02)
            decal("locker", (x, .194, 1.62), pw - .14, 1.1, "detail"); decal("label_b", (x, .194, .74), pw * .5, pw * .125, "detail")
            box((x + pw * .28, .21, 1.18), (.035, .03, .22), "graphite", .01)
    elif kind == "pipes":
        box((0, .02, 1.42), (w, .04, 2.12), "black2", 0)
        for s in (-1, 1): box((s * (h - .04), .12, 1.42), (.08, .24, 2.12), "rib_dk", .015)
        box((0, .12, 2.42), (w - .16, .24, .10), "rib_dk", .015)
        pipes_v(-h + .10, h - .10 - min(.42, w * .28), .36, 2.40, .11, seed)
        x = h - .10 - min(.40, w * .26) / 2
        decal("cable", (x, .06, 1.4), min(.34, w * .24), 2.0, "detail"); box((x, .10, 1.62), (min(.34, w * .24), .12, .44), "graphite", .02)
        decal("board", (x, .164, 1.62), min(.28, w * .2), .30, "detail"); glow("amber", (x, .165, 1.30), (.05, .02, .03)); glow("green", (x - .08, .165, 1.30), (.03, .02, .03))
        decal("label_a", (x, .164, 1.90), min(.28, w * .2), .07, "detail")
    elif kind == "console":
        box((0, .05, 1.42), (w, .10, 2.12), "wall", 0)
        with at(0, .10, 0):
            scr = {1: ("systems", "reactor"), 2: ("cargo", "systems"), 3: ("nav", "chart"), 4: ("systems", "chart"), 5: ("nav", "systems")}[d][seed % 2]
            console(min(w - .10, 1.7), scr, ("keysA", "keysB", "keysC")[seed % 3])
    elif kind == "suit":
        box((0, .03, 1.42), (w, .06, 2.12), "black2", 0)
        n = max(1, int(w / .72)); pw = (w - .10) / n
        for i in range(n):
            x = -h + .05 + pw * (i + .5)
            decal("suit", (x, .066, 1.32), min(.80, pw - .16), 1.75, "detail")
            for s in (-1, 1): box((x + s * (pw / 2 - .04), .14, 1.42), (.08, .28, 2.12), "rib_dk", .02)
            box((x, .14, 2.42), (pw, .28, .10), "rib_dk", .02); glow("cyan", (x, .22, 2.362), (pw - .2, .08, .015))
            box((x, .20, .42), (pw - .12, .20, .08), "graphite", .015); tube([(x - pw / 2 + .06, .27, 1.15), (x + pw / 2 - .06, .27, 1.15)], .016, "orange", 6)
    elif kind == "net":
        box((0, .03, 1.42), (w, .06, 2.12), "rib_dk", 0)
        y = .07
        for zz, cc in ((.38, "bluecase"), (.98, "tan"), (1.58, "olive")):
            box((0, .12, zz + .28), (w - .16, .20, .50), cc, .03)
            for s in (-.3, .3): box((s * w, .225, zz + .28), (.06, .02, .52), "graphite", .005)
            decal("label_b", (0, .224, zz + .34), .30, .08, "detail")
        for s in (-1, 1): box((s * (h - .04), .13, 1.42), (.07, .26, 2.12), "steel", .015)
        for zz in (.70, 1.32, 1.94): tube([(-h + .06, .27, zz), (h - .06, .27, zz)], .013, "orange", 5)
        for s in (-.25, .25): tube([(s * w, .27, .42), (s * w, .27, 2.40)], .013, "orange", 5)
        box((0, .12, 2.42), (w - .10, .24, .10), "rib_dk", .015)
    bay_top(w, 2 if w > 1.1 else 1, "warm" if warm else "white")

def bay_window(w, seed, d):
    """One stretch of glazing. The frame is drawn once per bay; glass goes to its own material."""
    h = w / 2
    bay_base(w)
    extrude([(0, .36), (.14, .36), (.14, .88), (.30, .96), (.32, 1.00), (.30, 1.04), (-.06, 1.06), (-.06, .36)], -h, h, "wall2", caps=False)
    box((0, .155, .62), (w - .16, .03, .40), "wall", .012)
    decal("vent", (0, .172, .62), .34, .17, "detail")
    extrude([(-.06, 2.86), (.10, 2.88), (.22, 2.94), (.40, 3.16), (.40, 3.24), (-.06, 3.24)], -h, h, "wall2", caps=False)
    glow("warm" if d in (3, 4) else "white", (0, .06, 2.862), (w - .12, .05, .02))
    extrude([(-.06, 3.24), (.30, 3.24), (.46, 3.40), (.46, WALL_H), (-.06, WALL_H)], -h, h, "rib_dk", caps=False)
    emit("TNG_Glass", [(-h, 0, 1.05), (h, 0, 1.05), (h, 0, 2.87), (-h, 0, 2.87)], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)

def mullion():
    box((0, .02, 1.96), (.14, .20, 1.84), "graphite", .03); box((0, .13, 1.96), (.06, .03, 1.80), "rib_dk", .01)

def wall_run(d, si, p0, p1, kinds, skip=None, ends=(True, True), holds=True):
    """Place ribs and bays along a wall from p0 to p1 (inside faces toward the room centre)."""
    z0 = DECKS[d][0]
    a, b = Vector(p0), Vector(p1); u = (b - a); L = u.length; u.normalize()
    n_in = Vector((-u.y, u.x))
    if n_in.dot(-(a + b) / 2) < 0: n_in = -n_in
    # local x must run so that y (inward) = z cross x
    xdir = Vector((n_in.y, -n_in.x)); start = a if xdir.dot(u) > 0 else b
    rz = math.atan2(xdir.y, xdir.x); n = len(kinds); inset = .11
    ks = kinds if xdir.dot(u) > 0 else kinds[::-1]
    org = start + n_in * inset
    w = L / n
    for i, k in enumerate(ks):
        c = org + xdir * (w * (i + .5))
        with at(c.x, c.y, z0, rz):
            bay(k, w - .20 if k != "window" else w, si * 10 + i, d)
            if k not in ("window", "open"): emit(P, [(-w / 2, .012, 0), (w / 2, .012, 0), (w / 2, .012, WALL_H), (-w / 2, .012, WALL_H)], [(3, 2, 1, 0)], col="rib_dk")
    for i in range(n + 1):
        if (i == 0 and not ends[0]) or (i == n and not ends[1]): continue
        if i in (0, n): continue
        c = org + xdir * (w * i)
        with at(c.x, c.y, z0, rz):
            if ks[i - 1] == "window" and ks[i] == "window": mullion()
            else: rib(hold=("orange" if d in (1, 2) else "steel_lt") if holds and i % 2 else None, accent="rib_dk" if d != 5 else "graphite")
    # collision: wall slab plus the shallow furniture line
    m = (a + b) / 2
    if not all(k == "open" for k in kinds):
        c = m - n_in * .11 + n_in * .17
        with at(c.x, c.y, z0): col_box((0, 0, WALL_H / 2), (L, .34, WALL_H), rz=rz)

def corner_rib(x, y, z0, cx, cy):
    """Mitred rib where two walls meet, aimed at the middle of the room."""
    d = Vector((cx - x, cy - y)).normalized()
    with at(x + d.x * .06, y + d.y * .06, z0, math.atan2(d.y, d.x) - pi / 2): rib(.34)

def portal(z0, d):
    """Lift doorway at x=-4.5 on every deck."""
    xf = -4.5 if d < 5 else -4.40
    with at(xf, 0, z0, -pi / 2):                    # local y -> +x (into the room), local x -> -y
        for s in (-1, 1):
            extrude([(-.14, 0), (.20, 0), (.20, .20), (.14, .30), (.14, 2.40), (.20, 2.52), (.20, WALL_H), (-.14, WALL_H)], *sorted((s * 1.09, s * 1.42)), "rib")
            # chamfered upper corner
            v = [(s * 1.09, -.14, 2.10), (s * 1.09, .14, 2.10), (s * .72, .14, 2.50), (s * .72, -.14, 2.50), (s * 1.09, .14, 2.50), (s * 1.09, -.14, 2.50)]
            emit(P, v, outward(v, [(0, 1, 2, 3), (1, 4, 2), (0, 3, 5), (3, 2, 4, 5)]), col="rib")
            box((s * 1.255, .205, 1.20), (.16, .03, 1.7), "rib_dk", .012)
            decal("hazard", (s * 1.255, .223, .60), .44, .13, "detail", ry=pi / 2)
            glow("amber", (s * 1.098, .02, 1.15), (.012, .05, 1.8))
        extrude([(-.14, 2.48), (.14, 2.48), (.22, 2.56), (.30, 2.64), (.30, 3.10), (.20, 3.26), (.20, WALL_H), (-.14, WALL_H)], -1.42, 1.42, "rib")
        box((0, .305, 2.87), (2.1, .03, .34), "black", .012, GLOSS); decal("sign_lift", (.16, .325, 2.87), 1.72, .215)
        decal("num%d" % d, (1.255, .224, 1.72), .15, .15)
        with at(1.255, .22, 1.34): box((0, 0, 0), (.13, .02, .28), "black", .01, GLOSS); decal("keysB", (0, .014, 0), .10, .24)
        decal("num%d" % d, (-1.255, .224, 1.72), .15, .15)
    # threshold
    with at(0, 0, z0): _flat("hazard", (-5.02 if d > 1 else -4.95, 0, .032), 2.14, .16, "detail", pi / 2, 4); box((-4.72, 0, .012), (.10, 2.16, .03), "steel_lt", .008, GLOSS)
    for s in (-1, 1): col_box((xf + .02, s * 1.27, z0 + WALL_H / 2), (.40, .34, WALL_H))
    col_box((xf + .05, 0, z0 + 3.05), (.40, 2.6, 1.10))

# ---------------------------------------------------------------- decks
def deck_shell(d):
    z0, rx, ry, _ = DECKS[d]
    pts = oct_pts(rx, ry); border = oct_pts(rx - .90, ry - .90); border2 = oct_pts(rx - .98, ry - .98)
    floor_col = {1: ("SI", "graphite"), 2: ("SI", "graphite"), 3: ("SI", "rib_dk"), 4: ("SI", "rib_dk"), 5: ("SI", "rib_dk")}[d][1]
    carpet = {1: GRATE, 2: GRATE, 3: "TNG_Carpet_Teal", 4: "TNG_Carpet_Crimson", 5: "TNG_Carpet_Crimson"}[d]
    with at(0, 0, z0):
        ring(pts, border, 0, 0, floor_col)
        ring(border, border2, 0, .028, "steel_lt", GLOSS)
        plate(border2, .028, None, carpet)
        if d in (1, 2):                                                        # carpet island on the working decks
            isl = oct_pts(rx - 2.05, ry - 2.05); isl2 = oct_pts(rx - 2.13, ry - 2.13)
            ring(isl, isl2, .034, .040, "hazard" if d == 2 else "steel_lt", P)
            if d == 1: plate(isl2, .040, None, "TNG_Carpet_Teal")
            else: plate(isl2, .036, None, GRATE)
        if d in (3, 4, 5):                                                     # inlaid band
            a, b = oct_pts(rx - 1.35, ry - 1.35), oct_pts(rx - 1.43, ry - 1.43); ring(a, b, .031, .031, "teal_lt" if d != 4 else "brass", P)
        # doorway strip down to the shaft lip, the same on every deck
        lip = -5.15 if d > 1 else -6.4
        v = [(lip, -1.09, .004), (-4.2, -1.09, .004), (-4.2, 1.09, .004), (lip, 1.09, .004)]
        emit(GRATE, v, [(0, 1, 2, 3)])
        if d > 1:
            emit(P, [(lip, -1.09, -.18), (lip, 1.09, -.18), (lip, 1.09, .004), (lip, -1.09, .004)], [(3, 2, 1, 0)], col="hazard")
            emit(P, [(lip, -1.09, -.18), (-4.2, -1.09, -.18), (-4.2, 1.09, -.18), (lip, 1.09, -.18)], [(3, 2, 1, 0)], col="ceil")
    # floor collision: octagon with the shaft cut out
    cols = []
    xs = max(-rx, -5.15)
    if d == 1:
        col_prism(pts, z0 - .18, z0 + .02); col_box((-5.8, 0, z0 - .08), (1.9, 2.5, .2))
    else:
        col_prism(clip_x(pts, -4.6), z0 - .18, z0 + .02)
        for s in (-1, 1):
            q = [(x, y) for x, y in clip_band(pts, -rx, -4.6, 1.09 * s)]
            if len(q) >= 3 and rx > 4.62: col_prism(q, z0 - .18, z0 + .02)
        col_box(((-5.15 - 4.5) / 2, 0, z0 - .08), (.65 + .02, 2.2, .2))
    ceiling(d)

def clip_x(pts, x0):
    """Keep the part of a polygon with x >= x0."""
    out = []
    for i, p in enumerate(pts):
        q = pts[(i + 1) % len(pts)]
        if p[0] >= x0: out.append(p)
        if (p[0] - x0) * (q[0] - x0) < 0:
            t = (x0 - p[0]) / (q[0] - p[0]); out.append((x0, p[1] + (q[1] - p[1]) * t))
    return out

def clip_band(pts, xa, xb, y0):
    poly = [(-x, y) for x, y in clip_x([(-x, y) for x, y in pts], -xb)]          # x <= xb
    s = 1 if y0 > 0 else -1
    return [(y * s, x) and (x, y) for x, y in [(b, a * s) for a, b in clip_x([(y * s, x) for x, y in poly], abs(y0))]]

def col_prism(pts, z0, z1):
    n = len(pts)
    ar = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
    if ar < 0: pts = pts[::-1]
    v = [Vector((x, y, z0)) for x, y in pts] + [Vector((x, y, z1)) for x, y in pts]
    f = [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)] + [tuple(range(n, 2 * n)), tuple(range(n))[::-1]]
    COL.setdefault(cur["g"], []).append((v, f))

def ceiling(d):
    z0, rx, ry, _ = DECKS[d]
    H = WALL_H
    with at(0, 0, z0):
        a, b, c = oct_pts(rx - .11, ry - .11), oct_pts(rx - .98, ry - .98), oct_pts(rx - 1.22, ry - 1.22)
        ring(a, b, H - .02, H - .05, "wall_lo", P, up=False)
        ring(b, b, H - .05, H - .17, "rib", P, up=False); ring(b, c, H - .17, H - .17, "rib", P, up=False)
        glow_band(c, oct_pts(rx - 1.27, ry - 1.27), H - .165, "warm" if d in (3, 4) else "white")
        plate(oct_pts(rx - 1.27, ry - 1.27), H - .01, "ceil", P, up=False)
        if d == 5:
            ring(c, c, H - .17, H - .01, "rib", P, up=False)
        zc = H - .02
        # light coffers
        wc = {1: .95, 2: .95, 3: 1.15, 4: 1.0, 5: .9}[d]
        span = rx - 1.75
        if d == 5:                                                             # round command light over the centre
            with at(0, -.2, zc):
                lathe([(1.62, 0), (1.62, -.16), (1.62, -.16), (1.44, -.20), (1.44, -.20), (1.36, -.02)], 24, "rib", P)
                glow_ring_down("white", 1.02, 1.34, -.03, 24); lathe([(1.00, 0), (1.00, -.10), (1.00, -.10), (.84, -.10), (.84, -.10), (.84, 0)], 24, "rib_dk", P)
                glow_ring_down("warm", .0, .36, -.05, 16); lathe([(.36, 0), (.36, -.08), (.36, -.08), (.44, -.08), (.44, -.08), (.44, 0)], 16, "rib_dk", P)
                for k in range(8):
                    with at(0, 0, 0, rz=k * pi / 4): box((1.20, 0, -.06), (.42, .07, .10), "rib", .01); box((2.1, 0, -.05), (.94, .10, .08), "rib_dk", .012)
            rows = [(-2.35, 2.2), (2.1, 2.6)]
        else: rows = [(-1.95, 2 * span * .86), (0, 2 * span), (1.95, 2 * span * .86)]
        for y, L in rows:
            if d == 5: wc = .5
            n = max(2, int(round(L / 1.35))); pw = L / n
            for s in (-1, 1): box((0, y + s * (wc / 2 + .05), zc - .06), (L + .2, .10, .14), "rib", .02)
            for i in range(n + 1): box((-L / 2 + pw * i, y, zc - .05), (.09, wc + .04, .10), "rib", .015)
            for i in range(n):
                x = -L / 2 + pw * (i + .5); glow("white" if d != 3 else "warm", (x, y, zc - .012), (pw - .10, wc - .02, .02))
                for k in (-1, 1): box((x + k * pw / 6, y, zc - .035), (.022, wc, .03), "wall2", 0)
        # exposed runs between coffers: the hard-working half of the ship
        if d < 5:
            for s in (-1, 1):
                y = s * .975; L = span
                if d in (1, 2):
                    tube([(-L, y - .16, zc - .09), (L, y - .16, zc - .09)], .055, "steel", 7); tube([(-L, y, zc - .07), (L, y, zc - .07)], .04, "orange" if d == 1 else "steel_lt", 7); tube([(-L, y + .14, zc - .085), (L, y + .14, zc - .085)], .05, "rib_dk", 7)
                    for x in (-L * .66, 0, L * .66): box((x, y, zc - .09), (.07, .52, .15), "graphite", .015)
                else:
                    box((0, y, zc - .05), (2 * L, .30, .09), "wall_lo", .02)
                    for x in (-L * .6, 0, L * .6): decal_down("vent", (x, y, zc - .098), .44, .20)
        else: pass
    if d == 5:                                                                  # this deck never had a roof
        with at(0, 0, z0): plate(oct_pts(rx + .11, ry + .11), H + .01, "graphite", P, up=False)
        col_prism(pts := oct_pts(rx, ry), z0 + H, z0 + H + .2)

def glow_band(outer, inner, z, col):
    x, y, w, h = CELLS["screen"]["glow_" + col]; uvp = ((x + w / 2) / 2048, 1 - (y + h / 2) / 1024)
    v = [(a, b, z) for a, b in outer] + [(a, b, z) for a, b in inner]
    f = [(i + 8, (i + 1) % 8 + 8, (i + 1) % 8, i) for i in range(8)]
    emit(SCR, v, f, uvs=[[uvp] * 4 for _ in f], shade=False)

def glow_ring_down(col, r0, r1, z, segs):
    with at(0, 0, z, rx=pi): glow_ring(col, max(r0, .001), r1, 0, segs)

def decal_down(name, c, w, h):
    with at(*c, rx=-pi / 2): decal(name, (0, 0, 0), w, h, "detail")

WALLS = {   # segment -> bays, left to right seen from the room (0 aft, 2 starboard, 4 fore, 6 port, odd = corners)
    1: {0: ["pipes", "console", "pipes", "console", "pipes"], 1: ["locker"], 2: ["panel", "pad", "pipes", "pad", "panel"], 3: ["pipes"],
        4: ["pad", "screen", "panel", "screen", "pad"], 5: ["locker"], 7: ["pipes"]},
    2: {0: ["net", "panel", "locker", "panel", "net"], 1: ["net"], 3: ["net"], 4: ["locker", "pad", "screen", "panel", "locker"], 5: ["panel"], 7: ["locker"]},
    3: {0: ["pad", "panel", "panel", "panel", "pad"], 1: ["pad"], 2: ["window"] * 5, 3: ["pad"], 4: ["window"] * 5, 5: ["screen"], 7: ["pad"]},
    4: {0: ["panel", "locker", "panel", "panel", "panel"], 1: ["panel"], 2: ["window"] * 4, 3: ["pad"], 4: ["locker", "pad", "pad", "panel", "pad"], 5: ["locker"], 7: ["screen"]},
    5: {0: ["panel", "panel", "panel", "panel", "panel"], 1: ["panel"], 2: ["console", "pad", "console", "pad"], 3: ["window"], 4: ["window"] * 3, 5: ["window"], 7: ["panel"]},
}

def deck_walls(d):
    z0, rx, ry, _ = DECKS[d]; pts = oct_pts(rx, ry)
    for si in range(8):
        p0, p1 = pts[si], pts[(si + 1) % 8]
        if si == 6:                                     # port wall: two wings around the lift
            wing = {1: ["panel", "pipes"], 2: ["panel", "locker"], 3: ["pad", "pad"], 4: ["pad", "panel"], 5: ["pad", "screen"]}[d]
            y1 = 1.31 if d < 5 else 1.42
            wall_run(d, 6, p0, (p0[0], y1), wing); wall_run(d, 8, (p0[0], -y1), p1, wing[::-1])
            continue
        if d == 2 and si == 2: airlock_wall(p0, p1); continue
        wall_run(d, si, p0, p1, WALLS[d][si])
    for i, (x, y) in enumerate(pts): corner_rib(x, y, z0, 0, 0)
    # room side of the lift alcove on the wider decks
    if d < 5:
        with at(0, 0, z0):
            for s in (-1, 1):
                L = rx - 4.5; xm = -4.5 - L / 2
                box((xm, s * 1.205, WALL_H / 2), (L + .1, .23, WALL_H), "wall", 0)
                if L > .5:
                    with at(xm - .02, s * 1.33, 0, rz=0 if s > 0 else pi): box((0, .0, 1.4), (L - .5, .06, 1.9), "wall2", .02); decal("hatch" if s > 0 else "darkhatch", (0, .034, 1.35), min(.5, L - .6), min(.5, L - .6), "detail") if L > .8 else None; bay_like_kick(L - .2)
                col_box((xm, s * 1.22, WALL_H / 2), (L + .1, .26, WALL_H))
    portal(z0, d)

def bay_like_kick(w):
    extrude([(0, 0), (.08, 0), (.08, .22), (.05, .28), (0, .28)], -w / 2, w / 2, "rib_dk", caps=True)

def airlock_wall(p0, p1):
    z0, rx, ry, _ = DECKS[2]
    y = p1[1]
    wall_run(2, 2, p0, (rx, -1.65), ["panel", "suit"]); wall_run(2, 9, (rx, 1.65), p1, ["suit", "panel"])
    with at(rx - .11, 0, z0, pi / 2):                     # local y -> -x (into room), x -> +y
        # heavy frame
        outer = [(-1.65, 0), (-1.65, WALL_H), (1.65, WALL_H), (1.65, 0)]
        for s in (-1, 1):
            extrude([(-.14, 0), (.44, 0), (.44, .24), (.36, .34), (.36, 2.30), (.44, 2.42), (.44, WALL_H), (-.14, WALL_H)], *sorted((s * 1.20, s * 1.65)), "rib")
            v = [(s * 1.20, -.1, 2.24), (s * 1.20, .36, 2.24), (s * .74, .36, 2.70), (s * .74, -.1, 2.70), (s * 1.20, .36, 2.70), (s * 1.20, -.1, 2.70)]
            emit(P, v, outward(v, [(0, 1, 2, 3), (1, 4, 2), (0, 3, 5), (3, 2, 4, 5)]), col="rib")
            glow("amber", (s * 1.205, .20, 1.20), (.02, .05, 1.9)); grab((s * 1.42, .39, 1.95), "orange", .44)
        extrude([(-.14, 2.68), (.36, 2.68), (.44, 2.76), (.54, 2.86), (.54, 3.26), (.44, 3.40), (.44, WALL_H), (-.14, WALL_H)], -1.65, 1.65, "rib")
        box((0, .545, 3.06), (2.5, .03, .32), "black", .012, GLOSS); decal("sign_airlock", (0, .565, 3.06), 2.2, .275)
        # doors: two leaves with bracing and portholes
        for s in (-1, 1):
            with at(s * .60, .06, 1.34):
                box((0, 0, 0), (1.19, .14, 2.70), "orange", .03)
                box((0, .075, .70), (.98, .05, 1.06), "steel_lt", .03); box((0, .075, -.62), (.98, .05, 1.16), "steel_lt", .03)
                box((0, .10, -.02), (1.10, .05, .12), "rib_dk", .015)
                with at(0, .10, .72, rx=-pi / 2):
                    lathe([(.30, -.02), (.30, .04), (.30, .04), (.25, .06), (.25, .06), (.20, .04), (.20, .04), (.20, .0)], 14, "graphite", P)
                    emit("TNG_Glass", [(.2 * math.cos(k * pi / 7), .2 * math.sin(k * pi / 7), .02) for k in range(14)], [tuple(range(14))], uvs=[[(0, 0)] * 14], shade=False)
                for k in range(6):
                    a = k * pi / 3
                    with at(.34 * math.cos(a), .11, .72 + .34 * math.sin(a), rx=-pi / 2): lathe([(.022, 0), (.022, .02), (.022, .02), (0, .02)], 6, "graphite")
                decal("hazard", (0, .104, -1.12), .96, .12, "detail", reps=2); decal("darkhatch", (0, .104, -.62), .56, .56, "detail")
                grab((-s * .40, .10, -.62), "graphite", .5)
        glow("cyan", (0, .145, 1.34), (.035, .012, 2.4))
        decal("warn", (-1.42, .398, 1.62), .20, .10); screen_on("warn", (1.42, .42, 1.42), .20, .16); 
        _flat("hazard", (0, .62, .036), 2.4, .20, "detail", 0, 4)
        glow("red", (-.95, .50, 2.76), (.14, .04, .05)); glow("green", (.95, .50, 2.76), (.14, .04, .05))
    with at(rx, 0, z0): col_box((0, 0, WALL_H / 2), (.34, 3.4, WALL_H)); [col_box((-.22, s * 1.43, WALL_H / 2), (.6, .46, WALL_H)) for s in (-1, 1)]; col_box((-.25, 0, 3.2), (.7, 3.3, .9))

def spine():
    group("Spine")
    X0, X1, top = -6.39, -4.5, DH * 5 + .2
    zb = 0.0
    # shell
    emit(P, [(X0, -1.09, zb), (X0, 1.09, zb), (X0, 1.09, top), (X0, -1.09, top)], [(0, 1, 2, 3)], col="rib_dk")
    for d in range(1, 6):
        z0, rx, *_ = DECKS[d]; z1 = z0 + DH
        for s in (-1, 1):
            v = [(X0, s * 1.09, z0), (X1, s * 1.09, z0), (X1, s * 1.09, z1), (X0, s * 1.09, z1)]
            emit(P, v, [(3, 2, 1, 0) if s < 0 else (0, 1, 2, 3)], col="wall_lo")
            with at(0, s * 1.09, z0, rz=pi if s > 0 else 0):                    # local y -> into the shaft
                k = -1 if s > 0 else 1                                          # local x flips with the turn
                xs = lambda x: x * k
                for zz in (.02, 1.27, 2.53): box((xs(-5.45), .035, zz + .02), (1.86, .07, .12), "rib_dk", .02)
                box((xs(-5.98), .02, 1.9), (.62, .04, 1.05), "wall2", .015) ; box((xs(-5.98), .02, .66), (.62, .04, .95), "wall2", .015)
                decal("vent" if d % 2 else "hatch", (xs(-5.98), .046, 1.9), .42, .21 if d % 2 else .42, "detail")
                decal("num%d" % d, (xs(-5.30), .075, 2.0), .56, .56)
                decal("label_a", (xs(-5.30), .006, 1.55), .42, .105, "detail")
                grab((xs(-4.86), .0, 1.25), "orange", .70, out=.08)
        # ring frame at each deck line, clear of the climb
        for s in (-1, 1): box((-5.45, s * 1.03, z1 - .10), (1.86, .12, .20), "rib", .02)
        box((X0 + .05, 0, z1 - .10), (.10, 2.1, .20), "rib", .02)
        glow("amber" if d % 2 else "cyan", (X0 + .105, 0, z1 - .10), (.012, .50, .05))
        for s in (-1, 1): glow("cyan", (X0 + .03, s * .86, z0 + 1.8), (.04, .07, 3.0)); box((X0 + .02, s * .86, z0 + 1.8), (.04, .15, 3.2), "graphite", .01)
        pipes = ((-.70, .04, "steel"), (.70, .04, "orange"), (.60, .028, "steel_lt"))
        for y, r, c in pipes: tube([(X0 + .07, y, z0), (X0 + .07, y, z1)], r, c, 7, cap=False)
        for y in (-.70, .65): box((X0 + .07, y, z0 + 1.2), (.10, .22, .06), "graphite", .01); box((X0 + .07, y, z0 + 2.6), (.10, .22, .06), "graphite", .01)
    # ladder close to the port wall
    lx = X0 + .20
    for y in (-.36, .36):
        box((lx, y, top / 2), (.05, .06, top - .1), "steel_lt", .015, GLOSS)
        for k in range(1, 15): box((lx - .10, y, k * 1.27), (.20, .04, .05), "graphite", .008)
    z = .32
    while z < top - .3:
        tube([(lx, -.35, z), (lx, .35, z)], .022, "hazard" if int(z / .32) % 12 == 0 else "steel_lt", 6, GLOSS, cap=False); z += .32
    emit(P, [(X0, -1.09, top), (X1, -1.09, top), (X1, 1.09, top), (X0, 1.09, top)], [(3, 2, 1, 0)], col="ceil")
    glow("white", (-5.4, 0, top - .03), (.9, 1.2, .03))
    emit(GRATE, [(X0, -1.09, .006), (X1, -1.09, .006), (X1, 1.09, .006), (X0, 1.09, .006)], [(0, 1, 2, 3)])
    # bottom-of-shaft collision floor and walls
    col_box((-5.5, 0, top / 2), (.01, .01, .01))
    COL["Spine"] = []
    col_box((X0 - .11, 0, top / 2 - .1), (.22, 2.6, top + .4))
    for s in (-1, 1): col_box((-5.5, s * 1.20, top / 2 - .1), (1.95, .22, top + .4))
    col_box((-5.45, 0, top + .1), (2.2, 2.6, .2))

# ---------------------------------------------------------------- rooms
def room1():
    """Engineering: reactor at (0,-2.5), situation table at (0,1.35)."""
    group("Deck1")
    with at(0, -2.5, 0):
        z = .04
        glow_ring("cyan", 1.72, 1.80, .050, 28); 
        lathe([(1.66, z), (1.66, .10), (1.66, .10), (1.56, .16), (1.56, .16), (1.40, .16), (1.40, .16), (1.34, .48), (1.34, .48), (1.18, .62), (1.18, .62), (.92, .62), (.92, .62), (.86, .78)], 24, "graphite", P)
        lathe([(1.385, .24), (1.375, .30)], 24, "steel_lt", GLOSS)
        lathe([(.86, 2.92), (.92, 3.06), (.92, 3.06), (1.18, 3.06), (1.18, 3.06), (1.30, 3.18), (1.30, 3.18), (1.36, 3.60)], 24, "graphite", P)
        # plasma column (its material is recoloured and pulsed by the game)
        for a, b in ((.74, 1.42), (2.28, 2.96)): lathe([(.60, a), (.60, b)], 20, None, "TNG_Warp_Core_Glow")
        for zz in (.84, 1.02, 1.20, 1.38, 2.34, 2.52, 2.70, 2.88): lathe([(.60, zz - .035), (.70, zz - .03), (.72, zz), (.70, zz + .03), (.60, zz + .035)], 20, "steel_lt", GLOSS)
        for k in range(6):
            a = k * pi / 3 + pi / 6
            with at(.80 * math.cos(a), .80 * math.sin(a), 0, rz=a): box((0, 0, 1.06), (.09, .12, .78), "rib_dk", .02); box((0, 0, 2.62), (.09, .12, .78), "rib_dk", .02)
        # reaction chamber: faceted drum with lit slots
        lathe([(.72, 1.40), (.98, 1.44), (.98, 1.44), (1.16, 1.58), (1.16, 1.58), (1.16, 2.12), (1.16, 2.12), (.98, 2.26), (.98, 2.26), (.72, 2.30)], 8, "rib_dk", P, smooth=False, start=pi / 8)
        for k in range(8):
            a = k * pi / 4
            with at(1.16 * math.cos(pi / 8) * math.cos(a), 1.16 * math.cos(pi / 8) * math.sin(a), 1.85, rz=a - pi / 2):
                if k in (0, 4): continue
                box((0, .01, 0), (.66, .05, .40), "rib", .02); 
                for xx in (-.17, 0, .17): glow("cyan", (xx, .038, 0), (.09, .012, .22))
                for sx in (-1, 1):
                    for sz in (-1, 1): box((sx * .29, .04, sz * .155), (.04, .02, .04), "steel_lt", .006)
        # injector lines: out of the drum, up, then over head height to the hull
        for s in (-1, 1):
            p = [(s * 1.0, 0, 1.85), (s * 1.55, 0, 1.85)] + arc((s * 1.55, 0, 1.85), (s * 2.0, 0, 1.85), (s * 2.0, 0, 2.30), 4)[1:] + arc((s * 2.0, 0, 2.40), (s * 2.0, 0, 2.86), (s * 2.46, 0, 2.86), 4) + [(s * 5.45, 0, 2.86)]
            tube(p, .26, "graphite", 10)
            for x, zz, ax in ((1.36, 1.85, "x"), (2.62, 2.86, "x"), (3.6, 2.86, "x"), (4.6, 2.86, "x")): cyl((s * x, 0, zz), .32, .14, "steel", 12, GLOSS, axis="x", bev=.03)
            cyl((s * 2.0, 0, 2.35), .32, .12, "steel", 12, GLOSS, bev=.03)
            for x in (3.11, 4.1): glow("pink", (s * x, 0, 2.86), (.60, .546, .06)); glow("pink", (s * x, 0, 2.86), (.60, .06, .546))
            tube([(s * 5.45, .40, 2.95), (s * 3.2, .40, 2.95)] + arc((s * 3.1, .40, 2.95), (s * 2.9, .40, 2.95), (s * 2.9, .40, 3.15), 4) + [(s * 2.9, .40, 3.6)], .05, "orange", 8); [box((s * x, .36, 2.93), (.10, .22, .16), "graphite", 0) for x in (3.6, 4.6)]
        box((0, 1.30, 3.30), (1.9, .05, .30), "black", .012, GLOSS); decal("sign_core", (0, 1.332, 3.30), 1.7, .2125)
        col_cyl((0, 0, 1.8), 1.36, 3.6, 12); col_cyl((0, 0, .08), 1.64, .16, 12)
    # situation table
    with at(0, 1.35, 0):
        prof = lambda w, h: [(-w, -h + .25), (-w + .25, -h), (w - .25, -h), (w, -h + .25), (w, h - .25), (w - .25, h), (-w + .25, h), (-w, h - .25)]
        def tier(a, b, z0_, z1_, col, mat=P):
            v = [(x, y, z0_) for x, y in a] + [(x, y, z1_) for x, y in b]; emit(mat, v, [(i, (i + 1) % 8, (i + 1) % 8 + 8, i + 8) for i in range(8)], col=col)
        o = [prof(.62, 1.0), prof(.62, 1.0), prof(.56, .94), prof(.56, .94), prof(.80, 1.20), prof(.94, 1.34), prof(.94, 1.34), prof(.90, 1.30), prof(.80, 1.20)]
        zs = [0, .12, .16, .62, .78, .86, .92, .96, 1.005]
        cs = ["graphite", "graphite", "rib", "rib", "rib", "steel_lt", "steel_lt", "rib"]
        for i in range(8): tier(o[i], o[i + 1], zs[i], zs[i + 1], cs[i], GLOSS if cs[i] == "steel_lt" else P)
        v = [(x, y, 1.005) for x, y in prof(.80, 1.20)]; emit(GLOSS, v, [tuple(range(8))], col="black")
        _flat("systems", (0, .62, 1.012), 1.14, .57, "screen", pi, 1); _flat("reactor", (0, -.62, 1.012), 1.14, .57, "screen", 0, 1)
        _flat("keysB", (.66, 0, 1.012), 1.5, .20, "screen", -pi / 2, 1); _flat("keysA", (-.66, 0, 1.012), 1.5, .20, "screen", pi / 2, 1)
        lathe([(.34, 1.0), (.34, 1.06), (.34, 1.06), (.28, 1.10), (.28, 1.10), (.20, 1.10)], 16, "rib", P); glow_ring("cyan", .06, .20, 1.095, 16)
        glow("cyan", (0, 0, .64), (1.16, 1.9, .015))
        for s in (-1, 1): box((s * .60, 0, .40), (.05, 1.1, .34), "rib_dk", .02); decal("vent", (s * .63, 0, .40), .5, .22, "detail", rz=-s * pi / 2)
        col_box((0, 0, .5), (1.80, 2.60, 1.0))
    # working clutter, kept against the walls
    with at(-3.9, 3.3, 0, rz=.8): crate((.8, .6, .55), "crate", "bluecase")
    with at(4.05, 3.15, 0, rz=-.75):
        box((0, 0, .46), (1.2, .55, .10), "steel", .02); [box((sx * .5, sy * .2, .21), (.07, .07, .42), "graphite", .01) for sx in (-1, 1) for sy in (-1, 1)]
        box((0, 0, .16), (1.06, .46, .04), "rib_dk", .01); box((-.3, .02, .62), (.44, .26, .22), "red", .03); box((-.3, .02, .75), (.20, .05, .04), "graphite", .01)
        cyl((.24, .02, .60), .07, .18, "orange", 10, bev=.02); cyl((.42, -.05, .57), .05, .12, "steel_lt", 10, GLOSS); box((.05, .10, .53), (.26, .05, .03), "steel_lt", .008, rz=.4)
        col_box((0, 0, .4), (1.2, .55, .8))
    for i, (x, y) in enumerate(((4.55, -3.3), (4.30, -3.62))):
        with at(x, y, 0): lathe([(.15, .03), (.17, .06), (.17, 1.10), (.13, 1.24), (.05, 1.30), (.05, 1.30), (.05, 1.38)], 10, ("olive", "orange")[i]); lathe([(.175, .84), (.175, .92)], 10, "white"); col_cyl((0, 0, .6), .2, 1.2, 8)

def room2():
    """Cargo: pallet track under the six game crates (y=-2.2..-2.4), trade console, airlock to starboard."""
    group("Deck2"); z = 3.8
    with at(0, 0, z):
        box((.2, -2.3, .032), (6.9, 1.9, .03), "graphite", .01, skip="b")
        for y in (-3.02, -2.3, -1.58): box((.2, y, .042), (6.8, .10, .03), "steel", .008, GLOSS, skip="b"); [box((.2 - 3.2 + i * .8, y, .054), (.16, .05, .012), "black", 0) for i in range(9)]
        for y in (-3.30, -1.30): _flat("hazard", (.2, y, .052), 6.8, .14, "detail", 0, 9)
        for i, x in enumerate((-2.4, -1.4, -.2, .8, 1.9, 2.8)): _flat("tread", (x, -2.4 if i in (2, 3) else -2.2, .0495), .95, .95, "detail", 0, 1)
        # trade console with a gantry that carries the sign
        with at(-1.8, 2.94, 0, pi): console(2.2, "cargo", "keysA", 1.5)
        with at(-1.8, 2.5, 0):
            for s in (-1, 1): tube([(s * 1.2, .42, 0), (s * 1.2, .42, 2.2)] + arc((s * 1.2, .42, 2.3), (s * 1.2, .42, 2.62), (s * 1.2, .12, 2.62), 3), .05, "rib_dk", 8); box((s * 1.2, .42, .04), (.24, .24, .08), "graphite", .02)
            box((0, .06, 2.62), (2.7, .16, .40), "rib_dk", .04); box((0, -.03, 2.62), (2.4, .03, .32), "black", .01, GLOSS)
            with at(0, -.05, 2.62, rz=pi): decal("sign_trade", (0, 0, 0), 2.2, .275)
            glow("warm", (0, .06, 2.41), (2.2, .08, .015))
        # secured freight
        with at(3.55, 3.05, 0, rz=-.78): crate((1.1, .9, .9), "crate", "tan")
        with at(3.55, 3.05, .9, rz=-.70): crate((.8, .7, .6), "darkhatch", "bluecase")
        with at(2.35, 3.85, 0): crate((.9, .8, .75), "darkhatch", "olive")
        with at(-3.45, -3.2, 0, rz=.75): crate((1.0, .9, 1.0), "crate", "mustard")
        with at(3.85, -3.15, 0, rz=-.78):
            for k, (x, y) in enumerate(((-.36, 0), (.36, 0), (0, .46))):
                with at(x, y, 0):
                    lathe([(.28, .0), (.30, .03), (.30, .28), (.315, .30), (.30, .32), (.30, .60), (.315, .62), (.30, .64), (.30, .92), (.28, .95), (.28, .95), (.0, .95)], 12, ("red", "bluecase", "mustard")[k]); cyl((.14, 0, .965), .05, .03, "graphite", 8); col_cyl((0, 0, .47), .31, .95, 8)
        # hand truck
        with at(.9, 4.35, 0, rz=.1):
            box((0, -.14, .05), (.5, .34, .03), "steel", .01, GLOSS); [tube([(s * .2, .06, .10), (s * .2, .16, 1.15)], .02, "orange", 6) for s in (-1, 1)]; tube([(-.2, .16, 1.15), (.2, .16, 1.15)], .02, "orange", 6); [box((0, .08 + k * .025, .30 + k * .28), (.4, .02, .03), "orange", .005) for k in range(3)]
            [cyl((s * .25, .10, .11), .11, .06, "rubber", 10, axis="x", bev=.02) for s in (-1, 1)]

def room3():
    """Lounge: bar at (-0.8,-2.4), galley wall aft, table at (1.35,0.4), sofa under the starboard windows."""
    group("Deck3"); z = 7.6
    with at(0, 0, z):
        with at(-.8, -2.4, 0):                                                 # bar
            extrude([(-.34, 0), (.26, 0), (.26, .14), (.36, .20), (.36, .92), (.42, 1.06), (-.40, 1.06), (-.40, .12), (-.34, .10)], -1.80, 1.80, "cream")
            for i in range(6): pillow((-1.5 + i * .6, .375, .56), (.54, .56, .06), "burgundy", .025, 2, 2, rx=-pi / 2, r=.05)
            box((0, 0, 1.10), (3.85, 1.04, .07), None, .03, WOOD); box((0, 0, 1.055), (3.75, .94, .03), "brass", .008, GLOSS)
            tube([(-1.7, .52, .20), (1.7, .52, .20)], .025, "brass", 8, GLOSS); [tube([(x, .30, .20), (x, .52, .20)], .018, "brass", 6, GLOSS) for x in (-1.5, 0, 1.5)]
            glow("warm", (0, .415, .985), (3.5, .02, .03))
            for x, c in ((-1.3, "green"), (-1.15, "brass"), (1.1, "bluecase")): bottle(x, -.2, 1.135, c)
            for x in (-.5, -.3, .35): lathe_at((x, .12, 1.135), [(.0, 0), (.035, 0), (.035, 0), (.045, .10), (.045, .10), (.04, .10)], 8, "white", GLOSS)
            col_box((0, 0, .57), (3.75, .98, 1.14))
            for x in (-1.2, -.4, .4, 1.2):                                     # stools
                with at(x, .98, 0): lathe([(0, 0), (.20, 0), (.20, 0), (.20, .02), (.05, .06), (.04, .62), (.10, .66)], 10, "steel_lt", GLOSS); lathe([(.10, .64), (.20, .66), (.21, .70), (.20, .74), (.12, .765), (0, .77)], 12, "burgundy"); tube([(.16 * math.cos(k * pi / 5), .16 * math.sin(k * pi / 5), .26) for k in range(11)], .012, "steel_lt", 5, GLOSS); col_cyl((0, 0, .36), .2, .72, 8)
        with at(-.8, -4.76, 0):                                                # galley wall: two replicator alcoves and shelves
            box((0, .28, 1.35), (3.7, .50, 2.30), "wall2", .04)
            for x, scr in ((-.72, "galley"), (.72, "galley")):
                box((x, .535, 1.52), (1.10, .06, .92), "rib_dk", .03); box((x, .56, 1.46), (.86, .04, .66), "black", .02, GLOSS)
                glow("cyan", (x, .585, 1.78), (.70, .01, .03)); glow("cyan", (x, .585, 1.16), (.70, .01, .02)); box((x, .68, 1.12), (.84, .26, .03), "steel_lt", .014, GLOSS); decal("keysC", (x, .584, 1.235), .62, .07)
                lathe_at((x - .12, .69, 1.135), [(0, 0), (.04, 0), (.04, 0), (.05, .09)], 8, "white", GLOSS); lathe_at((x + .16, .70, 1.135), [(0, .0), (.08, .0), (.11, .035)], 10, "steel_lt", GLOSS)
            decal("galley", (0, .535, 1.50), .30, .62); box((0, .52, 1.50), (.36, .02, .70), "black", .008, GLOSS)
            for x in (-1.56, 1.56):
                box((x, .54, 1.50), (.46, .03, 1.10), "walnut_dk", .01)
                for k, zz in enumerate((1.02, 1.36, 1.70)): box((x, .62, zz), (.44, .18, .025), None, .006, WOOD); [bottle(x - .14 + i * .095, .62, zz + .014, ("green", "brass", "red", "bluecase")[(i + k) % 4], .20 + .05 * ((i * k) % 2), .033) for i in range(4)]
            box((0, .56, .56), (3.6, .14, .60), "cream", .03); [box((-1.35 + i * .9, .635, .56), (.80, .02, .46), "wall", .012) for i in range(4)]; [box((-1.35 + i * .9, .655, .70), (.20, .03, .03), "brass", .006, GLOSS) for i in range(4)]
            box((0, .50, .90), (3.75, .34, .05), None, .015, WOOD)
            box((0, .56, 2.70), (3.3, .10, .40), "rib_dk", .03); box((0, .612, 2.70), (2.9, .02, .32), "black", .006, GLOSS); decal("sign_galley", (0, .628, 2.70), 2.3, .2875)
            glow("warm", (0, .50, 2.492), (3.3, .12, .015)); col_box((0, .35, 1.4), (3.75, .80, 2.8))
        # sofa below the windows
        with at(3.05, .4, 0, rz=pi / 2):                                       # faces -x
            box((0, 0, .14), (3.3, 1.0, .20), "rib_dk", .03); glow("soft", (0, .505, .06), (3.1, .01, .02))
            for i in range(3):
                x = -1.06 + i * 1.06; pillow((x, .06, .33), (1.03, .86, .20), "teal", .035, 3, 3, mat=PADM, r=.08); pillow((x, -.36, .68), (1.03, .52, .18), "teal", .035, 3, 3, rx=-pi / 2 + .16, mat=PADM, r=.08)
            for s in (-1, 1): box((s * 1.68, -.02, .36), (.16, 1.02, .62), "rib", .05); box((s * 1.68, -.02, .69), (.18, .90, .04), None, .012, WOOD)
            pillow((-1.30, -.14, .62), (.40, .40, .14), "mustard", .05, 2, 2, rx=-1.1, rz=.2, r=.1); pillow((1.28, -.14, .62), (.40, .40, .14), "burgundy", .05, 2, 2, rx=-1.1, rz=-.25, r=.1)
            col_box((0, 0, .22), (3.4, 1.0, .44)); col_box((0, -.40, .6), (3.4, .24, .75))
        with at(1.35, .4, 0):                                                   # ops table
            lathe([(.52, 0), (.52, .05), (.52, .05), (.30, .14), (.22, .40), (.26, .66), (.48, .78)], 14, "graphite", P, sx=1.0, sy=1.5)
            w, h = .70, 1.16; pr = [(-w, -h + .3), (-w + .3, -h), (w - .3, -h), (w, -h + .3), (w, h - .3), (w - .3, h), (-w + .3, h), (-w, h - .3)]
            def slab(k, z0_, z1_, col, mat):
                q = [(x * k, y * k) for x, y in pr]; v = [(x, y, z0_) for x, y in q] + [(x, y, z1_) for x, y in q]
                emit(mat, v, [(i, (i + 1) % 8, (i + 1) % 8 + 8, i + 8) for i in range(8)] + [tuple(range(8, 16)), tuple(range(8))[::-1]], col=col)
            slab(1.0, .78, .85, None, WOOD); slab(.94, .85, .87, "brass", GLOSS); slab(.90, .86, .88, "black", GLOSS)
            _flat("nav", (.0, .48, .884), .98, .49, "screen", pi / 2 * 0, 1); _flat("chart", (0, -.48, .884), .98, .49, "screen", pi, 1); _flat("table", (0, 0, .884), 1.0, .22, "screen", 0, 1)
            col_box((0, 0, .44), (1.38, 2.28, .88))
        for x, y, r in ((.28, -.15, -pi / 2), (.28, .95, -pi / 2), (1.35, -1.18, 0), (1.35, 1.98, pi)):
            with at(x, y, 0, rz=r): chair("burgundy", "walnut_dk"); col_cyl((0, -.05, .5), .30, 1.0, 8)
        for x, y, s in ((3.5, 3.25, 3), (-3.55, 3.2, 5), (3.6, -3.1, 8)):
            with at(x, y, 0): plant(1.1, .26, s); col_cyl((0, 0, .4), .26, .8, 8)
        with at(-2.2, 2.6, 0):                                                  # low games table with two chairs
            lathe([(0, 0), (.30, 0), (.30, 0), (.28, .04), (.07, .10), (.06, .56), (.16, .62)], 12, "steel_lt", GLOSS); lathe([(0, .62), (.48, .62), (.48, .62), (.50, .645), (.48, .67), (.48, .67), (0, .67)], 18, None, WOOD); _flat("table", (0, 0, .674), .56, .28, "screen", .4, 1); col_cyl((0, 0, .33), .48, .66, 10)
            for a in (.5, 3.5):
                with at(.82 * math.cos(a), .82 * math.sin(a), 0, rz=a + pi / 2): chair("teal", "rib_dk", False, False); col_cyl((0, 0, .45), .27, .9, 8)

def lathe_at(c, prof, segs, col, mat=P):
    with at(*c): lathe(prof, segs, col, mat)

def room4():
    """Sickbay to port, crew bunks and captain's desk to starboard."""
    group("Deck4"); z = 11.4
    with at(0, 0, z):
        # divider with window
        box((0, -.8, .50), (.22, 3.4, 1.0), "wall", .02); [box((s * .115, -.8 + k * 1.1, .52), (.02, 1.0, .72), "wall2", .008) for s in (-1, 1) for k in (-1, 0, 1)]
        for y in (-2.42, -.8, .82): box((0, y, 1.81), (.22, .16, WALL_H), "rib", .03)
        box((0, -.8, 1.03), (.28, 3.4, .06), "steel_lt", .015, GLOSS); box((0, -.8, 2.36), (.24, 3.3, .12), "rib", .02); box((0, -.8, 2.95), (.16, 3.3, 1.1), "wall2", .02); box((0, -.8, 2.46), (.26, 3.3, .05), "rib_dk", .01)
        for y0 in (-1.61, .01): emit("TNG_Glass", [(0, y0 - .74, 1.06), (0, y0 + .74, 1.06), (0, y0 + .74, 2.30), (0, y0 - .74, 2.30)], [(0, 1, 2, 3)], uvs=[[(0, 0)] * 4], shade=False)
        with at(0, .90, 0): box((0, .03, 1.81), (.30, .08, WALL_H), "rib", .03); grab((.0, .08, 1.3), "steel_lt")
        col_box((0, -.8, 1.8), (.28, 3.5, 3.6))
        # biobed
        with at(-1.85, -2.05, 0):
            extrude([(-1.05, 0), (1.05, 0), (1.05, .10), (.80, .16), (.74, .46), (1.12, .58), (1.12, .68), (-1.12, .68), (-1.12, .58), (-.74, .46), (-.80, .16), (-1.05, .10)], -.46, .46, "rib")
            box((0, 0, .68), (1.10, 2.28, .06), "wall", .025); pillow((0, -.02, .76), (.98, 2.12, .13), "sheet", .02, 3, 4, r=.07); pillow((0, -.82, .87), (.62, .36, .12), "sheet", .03, 2, 2, r=.08)
            pillow((0, .46, .80), (1.02, 1.10, .10), "blanket", .02, 3, 3, r=.06)
            for s in (-1, 1): tube([(s * .56, -.4, .70), (s * .60, -.4, .92), (s * .60, .30, .92), (s * .56, .30, .70)], .018, "steel_lt", 6, GLOSS)
            glow("cyan", (0, 1.135, .62), (.8, .02, .04)); col_box((0, 0, .42), (1.1, 2.3, .84))
        # scanner headboard and overhead arm
        with at(-1.85, -3.52, 0):
            box((0, .14, 1.30), (1.9, .26, 2.0), "rib", .05); box((0, .28, 1.66), (1.62, .04, .84), "black", .02, GLOSS); decal("bio", (-.40, .304, 1.66), .70, .70); decal("systems", (.40, .304, 1.80), .72, .36); decal("keysB", (.40, .304, 1.46), .72, .16)
            box((0, .29, .98), (1.7, .06, .14), "steel_lt", .02, GLOSS); decal("bandB", (0, .30, 2.18), 1.6, .06); box((0, .26, 2.72), (2.0, .08, .34), "black", .015, GLOSS); decal("sign_med", (0, .305, 2.72), 1.9, .2375); box((0, .12, 2.72), (2.1, .20, .44), "rib_dk", .03)
            tube([(0, .26, 2.36)] + arc((0, .7, 2.42), (0, 1.2, 2.48), (0, 1.3, 2.20), 4), .06, "steel_lt", 8, GLOSS); lathe_at((0, 1.3, 2.02), [(0, .22), (.10, .2), (.30, .10), (.34, 0), (.34, 0), (.28, -.02)], 14, "wall"); 
            with at(0, 1.3, 2.01, rx=pi): glow_ring("white", .001, .28, 0, 14)
            col_box((0, .14, 1.2), (1.9, .3, 2.4))
        # med cabinet
        with at(-1.85, 3.12, 0, pi):
            box((0, .12, 1.25), (2.3, .52, 2.42), "wall2", .04); box((0, .39, .48), (2.16, .04, .74), "wall", .015)
            for i in range(4): box((-.80 + i * .53, .415, .48), (.49, .02, .66), "wall", .012); box((-.80 + i * .53, .435, .74), (.18, .025, .025), "steel_lt", .005, GLOSS)
            box((0, .42, .92), (2.3, .22, .05), "steel_lt", .012, GLOSS); box((-.52, .385, 1.60), (1.06, .03, .96), "black", .015, GLOSS); decal("bio", (-.52, .404, 1.62), .84, .84)
            box((.56, .30, 1.60), (1.0, .20, .98), "black2", .015); [box((.56, .40, zz), (.94, .16, .02), "steel_lt", .004, GLOSS) for zz in (1.16, 1.48, 1.80)]
            for k, zz in enumerate((1.17, 1.49, 1.81)): [bottle(.20 + i * .13, .42, zz, ("white", "green", "red", "bluecase", "brass", "white")[(i + k * 2) % 6], .15, .036) for i in range(6)]
            decal("aid", (.0, .39, 2.28), .22, .22, "detail"); col_box((0, .15, 1.25), (2.3, .62, 2.5))
        with at(-3.35, .95 + .9, 0, rz=-pi / 2 + .0): lathe([(0, 0), (.18, 0), (.18, 0), (.17, .03), (.04, .06), (.035, .46)], 10, "steel_lt", GLOSS); lathe([(.08, .46), (.19, .47), (.20, .50), (.18, .54), (0, .55)], 12, "teal")
        # crew bunks: two real berths in a housing open toward port (-x)
        with at(2.55, -1.6, 0):
            X, Y, H = 1.55, 2.60, 2.90
            box((.70, 0, H / 2), (.14, Y, H), "wall", .02)
            for s in (-1, 1): box((0, s * (Y / 2 - .06), H / 2), (X, .12, H), "wall", .03); box((-.76, s * (Y / 2 - .06), H / 2), (.08, .18, H), "rib", .03)
            for zz, t in ((.14, .28), (1.46, .14), (H - .08, .16)): box((0, 0, zz), (X, Y - .2, t), "wall2", .02); box((-.77, 0, zz), (.06, Y - .2, t + .02), "rib", .02)
            for zz in (.28, 1.53):
                pillow((-.02, 0, zz + .09), (1.36, 2.32, .16), "sheet", .02, 3, 4, r=.07); pillow((.02, -.88, zz + .22), (.86, .40, .14), "sheet", .04, 2, 2, r=.08); pillow((-.02, .34, zz + .15), (1.38, 1.60, .12), "blanket", .02, 3, 3, r=.06); pillow((-.02, -.42, zz + .17), (1.40, .22, .11), "teal_lt", .02, 2, 2, r=.05)
                box((.60, -.2, zz + .92), (.06, 1.5, .10), "rib_dk", .015); glow("warm", (.57, -.2, zz + .865), (.02, 1.4, .04))
                decal("photo", (.622, .55, zz + .66), .34, .255, "detail", rz=pi / 2); decal("books", (.618, -.55, zz + .56), .5, .20, "detail", rz=pi / 2); box((.58, -.55, zz + .45), (.10, .56, .03), None, .006, WOOD)
                for k in range(4): box((-.70 + .016 * (k % 2), -1.14 + k * .075, zz + .56), (.05, .07, 1.04), "burgundy", .02)        # drawn curtain
                tube([(-.70, -1.18, zz + 1.10), (-.70, 1.18, zz + 1.10)], .012, "steel_lt", 6, GLOSS)
                glow("amber", (-.805, 1.16, zz + .30), (.012, .05, .05))
            for k in range(5): tube([(-.84, .86, .42 + k * .28), (-.84, 1.12, .42 + k * .28)], .016, "steel_lt", 6, GLOSS)
            for y in (.86, 1.12): tube([(-.79, y, .34), (-.84, y, .38), (-.84, y, 1.62), (-.79, y, 1.66)], .018, "steel_lt", 6, GLOSS)
            for k in (-.6, .6): box((-.805, k, .14), (.02, 1.05, .20), "wall", .008); box((-.82, k, .18), (.02, .22, .03), "graphite", .005)
            with at(-.81, 0, H + .22, rz=pi / 2): box((0, -.12, 0), (2.2, .20, .40), "rib_dk", .03); box((0, -.015, 0), (2.0, .02, .30), "black", .006, GLOSS); decal("sign_bunk", (0, .002, 0), 1.9, .2375)
            box((0, 0, H + .2), (X, Y, .42), "wall2", .03); col_box((.04, 0, 1.8), (X, Y, 3.6))
        # captain's desk
        with at(1.95, 1.85, 0):
            for s in (-1, 1): box((s * .58, 0, .39), (.46, .78, .76), None, .025, WOOD); [box((s * .58, -.395, .20 + k * .24), (.38, .02, .20), None, .01, WOOD) for k in range(3)]; [box((s * .58, -.415, .22 + k * .24), (.14, .02, .02), "brass", .004, GLOSS) for k in range(3)]
            box((0, .30, .42), (.72, .05, .62), None, .01, WOOD); box((0, 0, .81), (1.80, .96, .07), None, .03, WOOD); box((0, 0, .85), (1.30, .56, .012), "green", 0)
            with at(.08, .22, .85, rz=pi): 
                box((0, 0, .02), (.34, .20, .03), "graphite", .01); box((0, 0, .10), (.06, .05, .16), "steel_lt", .01, GLOSS)
                screen_on("chart", (0, .04, .36), .66, .33, -.14); 
            with at(.08, -.16, .862, rx=0): box((0, 0, .006), (.52, .20, .02), "black", .006, GLOSS); _flat("keysA", (0, 0, .018), .48, .16, "screen", 0, 1)
            lathe_at((-.66, .18, .845), [(0, 0), (.10, 0), (.10, 0), (.09, .02), (.02, .04), (.02, .34)], 10, "brass", GLOSS); lathe_at((-.66, .18, 1.14), [(.16, 0), (.09, .14), (.0, .15)], 12, "green"); 
            with at(-.66, .18, 1.145, rx=pi): glow_ring("warm", .001, .14, 0, 12)
            lathe_at((.70, -.16, .845), [(0, 0), (.045, 0), (.045, 0), (.05, .10), (.05, .10), (.042, .10), (.042, .07), (0, .07)], 10, "white", GLOSS); box((.66, .20, .86), (.22, .30, .03), "burgundy", .006); box((.67, .20, .888), (.20, .28, .025), "navy", .006, rz=.15)
            lathe_at((-.50, -.24, .845), [(0, 0), (.06, 0), (.06, 0), (.02, .03), (.02, .03)], 8, "brass", GLOSS)
            col_box((0, 0, .42), (1.80, .96, .86))
        with at(1.95, .98, 0): chair("burgundy", "walnut_dk"); col_cyl((0, 0, .5), .28, 1.0, 8)
        with at(3.55, 2.95, 0): plant(1.0, .24, 12); col_cyl((0, 0, .4), .25, .8, 8)
        # display shelf on the fore wall
        with at(1.4, 4.30, 0, pi):
            box((0, .02, 1.52), (1.5, .04, 1.0), "walnut_dk", .01); [box((0, .12, zz), (1.5, .20, .03), None, .008, WOOD) for zz in (1.06, 1.52, 1.98)]; decal("books", (-.36, .13, 1.17), .70, .20, "detail"); decal("books", (.30, .13, 1.63), .70, .20, "detail"); box((-.36, .08, 1.17), (.70, .09, .20), "walnut_dk", 0); box((.30, .08, 1.63), (.70, .09, .20), "walnut_dk", 0)
            decal("mural", (-.38, .05, 1.74), .40, .40, "detail"); lathe_at((.42, .12, 1.075), [(0, 0), (.07, 0), (.07, 0), (.03, .05), (.08, .14), (.05, .22)], 10, "brass", GLOSS); lathe_at((.12, .12, 1.075), [(0, 0), (.04, .0), (.10, .09), (.10, .12), (.04, .21), (0, .21)], 12, "bluecase", GLOSS)

def room5():
    """Bridge: aft banks, horseshoe rail, command chair at (0,-.55), helm and ops at y=1.48."""
    group("Deck5"); z = 15.2
    with at(0, 0, z):
        for bx, by, rot, scr, ky in ((-1.85, -3.25, -18, "systems", "keysA"), (0, -3.55, 0, "nav", "keysB"), (1.85, -3.25, 18, "reactor", "keysC")):
            with at(bx, by, 0, rz=math.radians(rot)):
                with at(0, -.30, 0):
                    console(1.74, scr, ky, 2.16)
                    extrude([(0, 2.24), (.18, 2.24), (.62, 2.62), (.68, 2.72), (.68, 3.0), (.60, 3.10), (0, 3.10)], -.87, .87, "wall2"); glow("warm", (0, .30, 2.365), (1.5, .10, .015), rx=.70)
                    box((0, .69, 2.86), (1.4, .02, .20), "black", .006, GLOSS); decal(("bandA", "bandB", "bandC")[int(bx > -1) + int(bx > 1)], (0, .704, 2.86), 1.3, .06)
                    box((0, -.22, 1.5), (1.74, .5, 3.1), "wall_lo", .02); col_box((0, -.1, 1.7), (1.74, .5, 3.4))
        with at(0, -3.62, 0): box((0, .42, 3.32), (3.0, .08, .34), "black", .015, GLOSS); decal("sign_d5", (0, .464, 3.32), 2.6, .325); box((0, .30, 3.32), (3.2, .18, .44), "rib_dk", .03)
        # raised command floor: long octagon with lit edge
        pr = lambda w, h, c: [(-w, -h + c), (-w + c, -h), (w - c, -h), (w, -h + c), (w, h - c), (w - c, h), (-w + c, h), (-w, h - c)]
        with at(0, -.62, 0):
            a, b, c = pr(1.62, 1.50, .55), pr(1.56, 1.44, .52), pr(1.50, 1.38, .50)
            ring(a, b, .03, .07, "graphite"); ring(b, c, .07, .085, "steel_lt", GLOSS); plate(c, .085, None, "TNG_Carpet_Teal"); col_prism([(x, y - .62) for x, y in pr(1.60, 1.48, .55)], z - .1, z + .07)
            for s in (-1, 1): glow("cyan", (s * 1.60, 0, .048), (.02, 1.7, .02)); 
            glow("cyan", (0, 1.48, .048), (1.9, .02, .02))
        # command chair
        with at(0, -.43, .085):
            lathe([(0, 0), (.44, 0), (.44, 0), (.44, .03), (.40, .06), (.40, .06), (.20, .10), (.15, .28), (.24, .32)], 16, "graphite", P); glow_ring("cyan", .405, .435, .046, 16)
            box((0, .02, .36), (.80, .74, .10), "rib_dk", .04); pillow((0, .04, .45), (.62, .68, .13), "burgundy", .03, 3, 3, r=.07)
            with at(0, -.33, .42, rx=-.14):
                extrude([(-.10, -.06), (0, -.06), (0, .74), (-.03, .80), (-.07, .80), (-.11, .70), (-.13, .30)], -.38, .38, "rib_dk"); pillow((0, .03, .22), (.60, .38, .12), "burgundy", .035, 3, 2, rx=-pi / 2, r=.07); pillow((0, .03, .58), (.60, .34, .12), "burgundy", .035, 3, 2, rx=-pi / 2, r=.07)
                for s in (-1, 1): pillow((s * .345, .05, .38), (.10, .72, .14), "burgundy", .0, 1, 2, rx=-pi / 2, r=.045)
                box((0, -.135, .34), (.50, .03, .46), "graphite", .02); glow("amber", (0, -.153, .34), (.20, .012, .03)); box((0, -.10, .78), (.56, .06, .06), "walnut_dk", .02)
            for s in (-1, 1):
                extrude([(-.30, .34), (.36, .34), (.40, .52), (.42, .64), (.36, .68), (-.28, .66), (-.34, .58)], *sorted((s * .36, s * .52)), "rib"); box((s * .44, -.06, .685), (.15, .46, .04), "walnut_dk", .015)
                with at(s * .44, .28, .69, rx=-.18): box((0, 0, 0), (.17, .24, .04), "black", .012, GLOSS); _flat("keysA" if s < 0 else "keysB", (0, 0, .023), .20, .13, "screen", -pi / 2 * s, 1)
            col_cyl((0, 0, .5), .48, 1.0, 10); col_box((0, -.40, .7), (.78, .25, 1.2))
        # horseshoe rail, set far enough back to leave the deck-5 arrival spot (0,-1.35) clear
        with at(0, -.62, 0):
            R = 1.86; n = 16; a0, a1 = math.radians(192), math.radians(348)
            pts = [(R * 1.02 * math.cos(a0 + (a1 - a0) * i / n), .10 + R * .98 * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]
            def sweep(prof, col, mat=P, smooth=False):
                v, f = [], []; m = len(prof)
                for i, (x, y) in enumerate(pts):
                    nrm = Vector((x / 1.02, (y - .10) / .98)).normalized()
                    v += [(x + nrm.x * o, y + nrm.y * o, zz) for o, zz in prof]
                for i in range(n):
                    for k in range(m): k2 = (k + 1) % m; f.append((i * m + k, i * m + k2, (i + 1) * m + k2, (i + 1) * m + k))
                f += [tuple(range(m)), tuple(n * m + k for k in range(m))[::-1]]
                f = [q[::-1] for q in f]
                emit(mat, v, f, col=col, smooth=smooth)
            sweep([(-.10, .03), (.10, .03), (.10, .12), (.07, .16), (.07, .86), (-.07, .86), (-.07, .16), (-.10, .12)], "cream")
            sweep([(-.14, .86), (.16, .86), (.20, .93), (.17, 1.0), (-.15, 1.0), (-.18, .93)], None, WOOD)
            sweep([(.072, .50), (.085, .50), (.085, .56), (.072, .56)], "brass", GLOSS)
            for i in range(1, n, 2):
                x, y = pts[i]; nn = math.atan2(y - .10, x)
                with at(x, y, .52, rz=nn): box((.085, 0, 0), (.04, .07, .78), "rib", .015); box((-.085, 0, 0), (.04, .07, .78), "rib", .015)
            for i in (5, 8, 11):                                               # tactical panels on the rail, read from behind
                x, y = pts[i]; nn = math.atan2(y - .10, x)
                with at(x, y, 1.0, rz=nn - pi / 2): 
                    with at(0, .02, .05, rx=-.35): box((0, 0, 0), (.62, .28, .05), "black", .012, GLOSS); _flat(("keysA", "keysB", "keysC")[i % 3], (0, 0, .029), .54, .20, "screen", pi, 1)
            for i in range(n):
                x, y = (pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2; dx, dy = pts[i + 1][0] - pts[i][0], pts[i + 1][1] - pts[i][1]
                col_box((x, y, .52), (math.hypot(dx, dy) + .05, .22, 1.0), rz=math.atan2(dy, dx))
        # helm and ops: curved desks; operators sit aft of them, facing fore
        for s, scr, ky in ((-1, "chart", "keysB"), (1, "tactical", "keysA")):
            with at(s * .92, 1.50, 0, rz=s * .10):
                extrude([(.42, 0), (.46, .06), (.46, .62), (.42, .78), (.36, .96), (.22, 1.0), (-.38, .80), (-.42, .74), (-.36, .68), (.12, .62), (.16, .10), (.12, 0)], -.62, .62, "rib")
                for k in (-1, 1): extrude([(.46, 0), (.50, .06), (.50, .64), (.46, .80), (.39, 1.0), (.22, 1.05), (-.42, .83), (-.46, .74), (-.38, .64), (.06, .58), (.06, 0)], *sorted((k * .62, k * .68)), "rib_dk")
                for k in (-1, 1):
                    box((k * .685, .06, .36), (.02, .50, .40), "graphite", .0); glow("cyan", (k * .690, .06, .60), (.012, .46, .02))
                box((0, .40, .985), (1.30, .12, .03), None, .012, WOOD)
                an = math.atan2(.20, .60)
                with at(0, -.08, .905, rx=an): box((0, 0, 0), (1.16, .58, .03), "black", .01, GLOSS); _flat(scr if scr != "tactical" else "systems", (0, .10, .018), .64 if scr != "x" else 1, .32, "screen", 0, 1); _flat(ky, (0, -.18, .018), 1.06, .18, "screen", 0, 1); _flat("comms", (.45, .10, .018), .24, .30, "screen", 0, 1); _flat("tactical", (-.45, .10, .018), .24, .30, "screen", 0, 1)
                box((0, .475, .34), (1.0, .03, .40), "rib_dk", .015); decal("vent", (0, .494, .36), .5, .25, "detail", rz=0); glow("soft", (0, .466, .075), (1.1, .012, .02))
                col_box((0, .12, .5), (1.36, .80, 1.0))
            with at(s * .92, .70, .03, rz=s * .06): chair("burgundy", "graphite"); col_cyl((0, -.05, .5), .30, 1.0, 8)
        # projector between them for the game's hologram at (0,1.48,1.32)
        with at(0, 1.48, 0): lathe([(.20, 0), (.20, .06), (.20, .06), (.13, .12), (.11, .70), (.18, .84), (.18, .84), (.18, .90), (.18, .90), (.15, .92)], 14, "graphite"); glow_ring("cyan", .001, .14, .915, 14); lathe([(.19, .84), (.195, .87), (.19, .90)], 14, "steel_lt", GLOSS); col_cyl((0, 0, .45), .2, .9, 8)

# ---------------------------------------------------------------- assembly
def build_all():
    G.clear(); COL.clear()
    for d in DECKS:
        group("Deck%d" % d); deck_shell(d); deck_walls(d)
        z0, rx, ry, _ = DECKS[d]
        if d in (1, 2, 3, 4):                                                  # deck sign, seen from the lift
            sx = {1: 0, 2: 1.6, 3: 0, 4: 1.6}[d]
            with at(sx, ry - 1.40, z0 + 3.21, pi):
                box((0, -.04, 0), (2.7, .08, .36), "black", .02, GLOSS); decal("sign_d%d" % d, (0, .006, 0), 2.4, .30)
                for k in (-1, 1): box((k * 1.0, -.04, .26), (.06, .05, .22), "graphite", 0)
    spine()
    for f in (room1, room2, room3, room4, room5): f()

def split(vs, f, uv):
    """Cut a quad into a grid when its edges are long."""
    if len(f) != 4: return None
    p = [vs[i] for i in f]
    nu = max(1, math.ceil(max((p[1] - p[0]).length, (p[2] - p[3]).length) / SPLIT - .01))
    nv = max(1, math.ceil(max((p[3] - p[0]).length, (p[2] - p[1]).length) / SPLIT - .01))
    if nu == nv == 1: return None
    V, UV, F = [], [], []
    for j in range(nv + 1):
        for i in range(nu + 1):
            s, t = i / nu, j / nv
            w = ((1 - s) * (1 - t), s * (1 - t), s * t, (1 - s) * t)
            V.append(sum((p[k] * w[k] for k in range(4)), Vector((0, 0, 0)))); UV.append((sum(uv[k][0] * w[k] for k in range(4)), sum(uv[k][1] * w[k] for k in range(4))))
    for j in range(nv):
        for i in range(nu): F.append((j * (nu + 1) + i, j * (nu + 1) + i + 1, (j + 1) * (nu + 1) + i + 1, (j + 1) * (nu + 1) + i))
    return V, F, UV

# ---------------------------------------------------------------- cleanup
def _bvh(skip_glass=True):
    V, F, gl = [], [], []
    for g in G:
        for mat, vs, faces, uvs, sm, sh in G[g]:
            if skip_glass and mat == "TNG_Glass": continue
            k = len(V); V += vs; F += [tuple(i + k for i in f) for f in faces]; gl += [mat in (SCR, "TNG_Warp_Core_Glow")] * len(faces)
    return BVHTree.FromPolygons(V, F, epsilon=0.0), gl

def separate(step=.0035, gap=.0034):
    """Lift faces that share a plane apart, the smaller on top, so nothing flickers."""
    import preview_ship_interior_blender as pv
    moved = 0
    for _ in range(4):
        rows = pv.zfight(G, gap=gap, min_area=5e-5, ids=True)
        # faces pointing at each other are solids in contact and stay hidden, unless one is a loose sheet seen from both sides
        loose = lambda k: len(G[k[0]][k[1]][2]) == 1 and G[k[0]][k[1]][0] == P
        rows = [r for r in rows if r[4] or (abs(r[5]) < .001 and (loose(r[0]) or loose(r[1])))]
        if not rows: break
        area, over = {}, {}
        for a, b, da, db, same, dist in rows:                   # dist: how far b sits above a, along a's normal
            area[a], area[b] = da, db
            if abs(dist) > .0008 and same: lo, hi = (a, b) if dist > 0 else (b, a)
            elif not same: lo, hi = (b, a) if loose(a) else (a, b)
            else: lo, hi = (a, b) if da >= db else (b, a)
            over.setdefault(hi, []).append((lo, same))
        layer = {}
        for f in sorted(area, key=lambda k: -area[k]):
            if f in over: layer[f] = min(3, 1 + max(layer.get(lo, 0) for lo, _ in over[f]))
        for (g, pid, fi), l in layer.items():
            mat, vs, faces, uvs, sm, sh = G[g][pid]
            if sm: continue
            n = face_n(vs, faces[fi]) * (step * l)
            k = len(vs); vs += [vs[i] + n for i in faces[fi]]; faces[fi] = tuple(range(k, k + len(faces[fi]))); moved += 1
    return moved, len(rows)

DIRS = []
def _dirs(n=22):
    g = (1 + 5 ** .5) / 2
    for i in range(n):
        u = (i + .5) / n; r = math.sqrt(u); a = 2 * pi * i / g
        DIRS.append((r * math.cos(a), r * math.sin(a), math.sqrt(1 - u)))

GLOWTINT = {"amber": (1, .75, .45), "cyan": (.6, .9, 1), "warm": (1, .9, .72), "white": (1, 1, 1)}

def finalize():
    """Build merged meshes with baked vertex shading."""
    if not DIRS: _dirs()
    for c in list(bpy.data.collections):
        if c.name == "SHIP_V2": [bpy.data.objects.remove(o, do_unlink=True) for o in list(c.objects)]; bpy.data.collections.remove(c)
    for m in list(bpy.data.meshes):
        if m.users == 0: bpy.data.meshes.remove(m)
    col = bpy.data.collections.new("SHIP_V2"); bpy.context.scene.collection.children.link(col)
    root = bpy.data.objects.new("TNG_ShipInterior", None); col.objects.link(root)
    # one ray target for everything that can occlude
    bvh, AG = _bvh()
    stats = {}
    for g in sorted(G):
        bymat = {}
        for mat, vs, faces, uvs, sm, sh in G[g]: bymat.setdefault(mat, []).append((vs, faces, uvs, sm, sh))
        for mat, items in bymat.items():
            V, F, UVS, SM, CO = [], [], [], [], []
            for vs, faces, uvs, sm, sh in items:
                if sm:
                    k = len(V); V += vs; F += [tuple(i + k for i in f) for f in faces]; UVS += uvs; SM += [True] * len(faces); CO += [sh] * len(faces)
                else:
                    for f, uv in zip(faces, uvs):
                        sp = split(vs, f, uv) if sh else None
                        k = len(V)
                        if sp:
                            V += sp[0]
                            for q in sp[1]: F.append(tuple(i + k for i in q)); UVS.append([sp[2][i] for i in q]); SM.append(False); CO.append(sh)
                        else:
                            V += [vs[i] for i in f]; F.append(tuple(range(k, k + len(f)))); UVS.append(uv); SM.append(False); CO.append(sh)
            me = bpy.data.meshes.new(f"VIS_{g}_{mat}"); me.from_pydata([tuple(v) for v in V], [], F)
            uvl = me.uv_layers.new(name="UVMap"); ca = me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
            me.polygons.foreach_set("use_smooth", SM)
            flat_uv = [c for fu in UVS for p in fu for c in p]; uvl.data.foreach_set("uv", flat_uv)
            me.update()
            vn = [v.normal.copy() for v in me.vertices]; cache = {}; buf = []
            for p in me.polygons:
                fn = p.normal.copy(); ctr = p.center.copy()
                for li in p.loop_indices:
                    if not CO[p.index] or mat in ("TNG_Glass", SCR, "TNG_Warp_Core_Glow"): buf += (1, 1, 1, 1); continue
                    vi = me.loops[li].vertex_index; v = V[vi]; n = vn[vi] if SM[p.index] else fn
                    o = v + (ctr - v) * .06 + n * .012
                    key = (round(o.x, 2), round(o.y, 2), round(o.z, 2), round(n.x, 1), round(n.y, 1), round(n.z, 1))
                    c = cache.get(key)
                    if c is None: c = cache[key] = shade(bvh, AG, o, n)
                    buf += (c[0], c[1], c[2], 1)
            ca.data.foreach_set("color", buf); me.color_attributes.active_color = ca; me.color_attributes.render_color_index = 0
            ob = bpy.data.objects.new(me.name, me); col.objects.link(ob); ob.parent = root
            me.materials.append(export_mat(mat)); stats[me.name] = sum(len(p.vertices) - 2 for p in me.polygons)
    for g in sorted(COL):
        V, F = [], []
        for vs, fs in COL[g]: k = len(V); V += vs; F += [tuple(i + k for i in f) for f in fs]
        me = bpy.data.meshes.new(f"COL_{g}"); me.from_pydata([tuple(v) for v in V], [], F)
        ob = bpy.data.objects.new(f"COL_{g}-colonly", me); col.objects.link(ob); ob.parent = root; ob.hide_render = True; ob.display_type = "WIRE"
        stats[ob.name] = sum(len(p.vertices) - 2 for p in me.polygons)
    return stats

def shade(bvh, isglow, o, n):
    t = n.orthogonal().normalized(); b = n.cross(t); occ = 0.0; tint = Vector((0, 0, 0)); R = 1.1
    for x, y, z in DIRS:
        h = bvh.ray_cast(o, t * x + b * y + n * z, R)
        if h[0] is None: continue
        if isglow[h[2]]: occ += .15 * (1 - h[3] / R)
        else: occ += (1 - h[3] / R) ** .8
    a = 1 - occ / len(DIRS)
    a = .30 + .70 * max(0.0, min(1.0, a)) ** 1.15
    # shadows lean blue, like the game's cobalt shadow tint
    return (a ** 1.06, a, a ** .93)

MATDEF = {"SI_Paint": ("ShipPalette", .6, 0), "SI_Gloss": ("ShipPalette", .25, .4), "SI_Detail": ("ShipDetail", .6, 0), "SI_Screen": ("ShipScreens", .4, 0)}
FLATDEF = {"TNG_Slate_Pad": (.15, .42, .60), "TNG_Wood_Walnut": (.46, .28, .16), "TNG_Deck_Grate": (.32, .36, .44), "TNG_Carpet_Teal": (.2, .37, .45), "TNG_Carpet_Crimson": (.13, .30, .50),
           "TNG_Carpet_Tan": (.3, .4, .5), "TNG_Warp_Core_Glow": (.28, .88, 1), "TNG_Glass": (.2, .58, .82)}

def export_mat(name):
    m = bpy.data.materials.get(name)
    if m:                                               # atlases may have been redrawn since it was made
        for t in m.node_tree.nodes:
            if t.type == "TEX_IMAGE" and t.image is None: bpy.data.materials.remove(m); m = None; break
    if m: return m
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    if name in MATDEF:
        f, ro, me = MATDEF[name]; img = bpy.data.images.get(f) or bpy.data.images.load(os.path.join(TEX, f + ".png")); img.name = f
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = img; nt.links.new(t.outputs[0], b.inputs["Base Color"]); b.inputs["Roughness"].default_value = ro; b.inputs["Metallic"].default_value = me
        if name == "SI_Screen": nt.links.new(t.outputs[0], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = 1.0
    else:
        b.inputs["Base Color"].default_value = (*FLATDEF[name], 1)
        if name == "TNG_Glass": b.inputs["Alpha"].default_value = .28
        if name == "TNG_Warp_Core_Glow": b.inputs["Emission Color"].default_value = (*FLATDEF[name], 1); b.inputs["Emission Strength"].default_value = 2.0
    return m

def export(path):
    """Write the glb with the real materials, whatever the preview has put on the objects."""
    import contextlib, io
    col = bpy.data.collections["SHIP_V2"]; bpy.ops.object.select_all(action="DESELECT")
    for o in col.objects:
        o.hide_set(False); o.hide_render = False; o.select_set(True)
        for sl in o.material_slots: sl.link = "DATA"
    with contextlib.redirect_stdout(io.StringIO()):
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_yup=True, export_vertex_color="ACTIVE", export_animations=False)
    for o in col.objects:
        if o.name.startswith("COL_"): o.hide_render = True

def run():
    build_all()
    for g in G: G[g] = [(m, list(v), [tuple(q) for q in f], list(u), a, b) for m, v, f, u, a, b in G[g]]
    print("faces lifted, pairs left:", separate())
    return finalize()
