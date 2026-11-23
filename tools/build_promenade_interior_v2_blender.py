"""Enclosed promenade, polished version (v2). Run inside Blender with promenade_kit.blend's objects
loaded (the pads, bridges, plaza and rail stay the kit's); see run().

Layout agreed on 2026-11-23 from the blockout (backups/promenade_interior_work/build_blockout.py):
  Starport Lounge in the middle (bar below, balcony above), open atrium with a glass skylight,
  a two-level ring of shops, a glass-walled café concourse facing the 12 pads, a tall glass hall
  to Berth 0, and the Drydock control tower through the roof.

Same design language as the ship interior v2 (tools/build_ship_interior_v2_blender.py, whose
primitives, vertex-shade bake and merge are reused as they are): cream padded panels, navy ribs,
cove lights, LCARS bands and signs, walnut and red upholstery; plus Hiroshi Nagai pastels, palms,
pools and plenty of glass and green.

Coordinates as in the kit: Blender = Godot (x, -z, y). Plan angle a (degrees) runs from the hero
pad (Godot +Z, Blender -Y) towards Godot +X; P(r, a) = (r sin a, -r cos a).
"""
import math, os, random, sys
import bpy
from mathutils import Vector

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
sys.path.insert(0, os.path.join(PROJECT, "tools"))
exec(compile(open(os.path.join(PROJECT, "tools/build_ship_interior_v2_blender.py")).read(), "build_ship_interior_v2_blender.py", "exec"), globals())

WORK = os.path.join(PROJECT, "backups/promenade_interior_work")
TEX = os.path.join(WORK, "tex")
import json
CELLS = json.load(open(os.path.join(TEX, "cells.json")))
PAL = CELLS["palette"]
DECK_PAINT = {}
SPLIT = 2.0
GLASS = "TNG_Glass"

# ---------------------------------------------------------------- layout (metres)
Z0 = 0.28                 # kit deck top
FL = Z0 + .012            # promenade floor, a skin over the kit deck (flush with the bridges at the gates)
UP = Z0 + 4.2             # gallery, boarding platform and rail platform level (kit DECK_TOP2)
CEIL = 9.0                # underside of the shop ring roof and the concourse glass roof
ROOFT = 9.6               # top of the shop ring roof
LOUNGE_R, SHOP_IN, FRONT, SHOP_DEEP, GAL_FRONT, UP_DEEP, SHOP_OUT, GLASS_R = 10.2, 17.0, 17.9, 21.6, 19.6, 22.0, 27.0, 37.0
HERO = 10.0               # Berth 0 hall: -HERO .. HERO degrees
HERO_TOP = 16.6
WING = (57.0, 98.0)       # station wing (the kit platforms and the track pass through)
CONC_WING = WING
# kit rail (tools/build_promenade_kit_blender.py): centreline through RAIL_PIVOT towards RAIL_GAP, in Godot (x, z)
_RP, _RG = (24.0, 8.7), (65.31, 17.5)
_RT = Vector((_RG[0] - _RP[0], _RG[1] - _RP[1])).normalized()
def rail_z(x, off=0.0): return _RP[1] + (x - _RP[0]) * _RT.y / _RT.x + off / _RT.x
PLAT_EDGE, PLAT_OUT, RAIL_X0 = 1.65, 5.2, 17.6
RAIL_A, RAIL_GAP = 72.5, 8.5   # rail crosses the glass at a = 72.5, platform half width ~8 degrees there
CORRIDORS = ((172.0, 188.0), (262.0, 278.0))   # south (main entrance) and west, through the shop ring
GROUND = [  # key, a0, a1, sign, wall paint, accent
    ("repair", 10, 36, "sign_repair", "peach", "orange"), ("clinic", 36, 57, "sign_clinic", "cream_lt", "teal_lt"),
    ("outfitter", 98, 136, "sign_outfitter", "sky", "navy"), ("records", 136, 172, "sign_records", "lilac", "plum_lt"),
    ("mart", 188, 226, "sign_mart", "mint", "green"), ("noodles", 226, 262, "sign_noodles", "salmon", "red"),
    ("arcade", 278, 316, "sign_arcade", "plum", "coral"), ("tailor", 316, 350, "sign_tailor", "peach", "burgundy")]
UPPER = [
    ("authority", 10, 57, "sign_authority", "cream_lt", "navy"), ("customs", 98, 136, "sign_customs", "sky", "navy"),
    ("hostel", 136, 172, "sign_hostel", "lilac", "plum_lt"), ("garden", 172, 262, "sign_garden", "mint", "green"),
    ("cinema", 262, 316, "sign_cinema", "plum", "coral"), ("hostel", 316, 350, "sign_hostel", "peach", "burgundy")]
TOWER = (24.0, 24.6, 2.3)
k_solar = lambda a: (a // 4) % 3 == 2   # every third slot left open: roof reads as rows, not a carpet
STAIR_TOPS = (45.0 - math.degrees(math.atan(4.05 / 15.55)), 225.0 + math.degrees(math.atan(4.05 / 15.55)))  # angle, radius, shaft radius
D = math.radians


class detail:
    """with detail(): what is drawn goes to <group>Det, a mesh the game only shows up close."""
    def __enter__(self):
        self.g = cur["g"]
        if not self.g.endswith("Det"): cur["g"] = self.g + "Det"
    def __exit__(self, *a): cur["g"] = self.g


def Pv(r, a, z=0.0):
    a = D(a)
    return Vector((r * math.sin(a), -r * math.cos(a), z))


class atp(at):
    """Local frame at plan radius r, angle a: +x along increasing a, +y towards the centre (out=True flips)."""
    def __init__(self, r, a, z=0.0, out=False, rz=0.0):
        p = Pv(r, a, z)
        super().__init__(p.x, p.y, p.z, rz=D(a) + (pi if out else 0.0) + rz)


def gl_uv(col):
    x, y, w, h = CELLS["screen"]["glow_" + col]
    return ((x + w / 2) / 2048, 1 - (y + h / 2) / 1024)


def _quad(vs, want):
    """Wind a quad so its normal points along want."""
    n = (vs[1] - vs[0]).cross(vs[2] - vs[0])
    return vs if n.dot(want) >= 0 else vs[::-1]


def arcband(r0, r1, z0, z1, a0, a1, col="wall", mat=None, sides="t", step=5.0, glowc=None, zo0=None, zo1=None):
    """Ring segment between radii r0..r1, heights z0..z1 (zo0/zo1: heights at r1, for slopes), angles a0..a1.
    sides: t top, b bottom, i inner face, o outer face, s / e the a0 / a1 ends."""
    mat = mat or P
    zo0 = z0 if zo0 is None else zo0; zo1 = z1 if zo1 is None else zo1
    n = max(1, int(math.ceil(abs(a1 - a0) / step)))
    A = [a0 + (a1 - a0) * k / n for k in range(n + 1)]
    quads = []
    for k in range(n):
        p, q = A[k], A[k + 1]; mid = (p + q) / 2; rad = Pv(1, mid) - Pv(0, mid)
        if "t" in sides: quads.append(_quad([Pv(r0, p, z1), Pv(r1, p, zo1), Pv(r1, q, zo1), Pv(r0, q, z1)], Vector((0, 0, 1)) if zo1 == z1 else Vector((0, 0, 1)) + rad * ((z1 - zo1) / max(.01, r1 - r0))))
        if "b" in sides: quads.append(_quad([Pv(r0, p, z0), Pv(r1, p, zo0), Pv(r1, q, zo0), Pv(r0, q, z0)], Vector((0, 0, -1))))
        if "i" in sides: quads.append(_quad([Pv(r0, p, z0), Pv(r0, q, z0), Pv(r0, q, z1), Pv(r0, p, z1)], -rad))
        if "o" in sides: quads.append(_quad([Pv(r1, p, zo0), Pv(r1, q, zo0), Pv(r1, q, zo1), Pv(r1, p, zo1)], rad))
    tan0 = Pv(1, a0 + 90) - Pv(0, a0 + 90); tan1 = Pv(1, a1 + 90) - Pv(0, a1 + 90)
    if "s" in sides: quads.append(_quad([Pv(r0, a0, z0), Pv(r1, a0, zo0), Pv(r1, a0, zo1), Pv(r0, a0, z1)], -tan0 if a1 > a0 else tan0))
    if "e" in sides: quads.append(_quad([Pv(r0, a1, z0), Pv(r1, a1, zo0), Pv(r1, a1, zo1), Pv(r0, a1, z1)], tan1 if a1 > a0 else -tan1))
    if not quads:
        return
    V, F = [], []
    for qd in quads:
        k = len(V); V += [tuple(v) for v in qd]; F.append((k, k + 1, k + 2, k + 3))
    if glowc:
        emit(SCR, V, F, uvs=[[gl_uv(glowc)] * 4 for _ in F], shade=False)
    elif mat == GLASS:
        emit(GLASS, V, F, uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)] for _ in F], shade=False)
    elif mat in (P, GLOSS):
        emit(mat, V, F, col=col)
    else:
        emit(mat, V, F)


def col_arc(r0, r1, z0, z1, a0, a1, step=7.5):
    n = max(1, int(math.ceil(abs(a1 - a0) / step)))
    for k in range(n):
        p = a0 + (a1 - a0) * k / n; q = a0 + (a1 - a0) * (k + 1) / n
        v = [Pv(r0, p, z0), Pv(r1, p, z0), Pv(r1, q, z0), Pv(r0, q, z0), Pv(r0, p, z1), Pv(r1, p, z1), Pv(r1, q, z1), Pv(r0, q, z1)]
        f = outward([tuple(x) for x in v], [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
        COL.setdefault(cur["g"], []).append((v, f))


def glass_rect(p0, p1, z0, z1):
    """Vertical glazing between two plan points."""
    a, b = Vector((p0[0], p0[1], z0)), Vector((p1[0], p1[1], z0))
    emit(GLASS, [tuple(a), tuple(b), (b.x, b.y, z1), (a.x, a.y, z1)], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)


def two_sided(mat, v, f, col):
    emit(mat, v, f, col=col); emit(mat, v, [q[::-1] for q in f], col=col)


def railing(r, a0, a1, z, step=6.0, posts=True, rail_col="walnut"):
    """Glass balustrade on a ring with a walnut cap rail and slim navy posts."""
    arcband(r - .03, r + .03, z, z + 1.0, a0, a1, mat=GLASS, sides="io", step=step)
    arcband(r - .07, r + .07, z + 1.0, z + 1.07, a0, a1, "walnut", sides="tbio", step=step)
    arcband(r - .05, r + .05, z, z + .08, a0, a1, "navy", sides="tio", step=step)
    if posts:
        n = max(1, int(round(abs(a1 - a0) / step)))
        for k in range(n + 1):
            a = a0 + (a1 - a0) * k / n
            with atp(r, a, z): box((0, 0, .5), (.06, .06, 1.0), "navy", .01)
    col_arc(r - .08, r + .08, z, z + 1.1, a0, a1)


# ---------------------------------------------------------------- furniture
def stool(col="burgundy"):
    lathe([(0, 0), (.20, 0), (.20, 0), (.20, .02), (.05, .05), (.04, .07), (.04, .07), (.04, .66)], 6, "steel", GLOSS)
    cyl((0, 0, .70), .2, .09, col, 8, P, bev=.02)


def cafe_chair(col="teal", big=False):
    """Café chair facing +y: four slim legs, an upholstered seat and back (chamfered boxes, cheap)."""
    w = .52 if big else .44; sh = .46
    for sx in (-1, 1):
        for sy in (-1, 1):
            box((sx * (w / 2 - .04), sy * .17, sh / 2 - .03), (.035, .035, sh - .06), "steel_lt", 0, GLOSS)
    box((0, 0, sh), (w, w * .95, .09 if big else .07), col, .02)
    with at(0, -w * .45, sh + .02, rx=-.14):
        box((0, 0, .26 if big else .2), (w, .07, .5 if big else .38), col, .02)
    if big:
        for sx in (-1, 1): box((sx * (w / 2 + .03), -.02, sh + .2), (.06, w * .8, .06), "rib_dk", .01)


def cafe_table(r=.42, top="walnut"):
    box((0, 0, .02), (.5, .5, .04), "graphite", 0)
    box((0, 0, .38), (.07, .07, .7), "graphite", 0)
    cyl((0, 0, .745), r, .05, top, 10, WOOD if top == "walnut" else GLOSS)


def cafe_set(seed, n=4, top="walnut", lamp=True):
    rd = random.Random(seed)
    cafe_table(.42 if n > 2 else .34)
    cols = ("teal", "burgundy", "mustard", "teal_lt", "salmon")
    for i in range(n):
        th = 2 * pi * i / n + (pi / 4 if n == 4 else 0) + rd.uniform(-.12, .12)
        with at(math.cos(th) * .78, math.sin(th) * .78, 0, rz=th + pi / 2): cafe_chair(cols[(seed + i) % len(cols)])
    if rd.random() < .5:
        box((rd.uniform(-.1, .1), rd.uniform(-.1, .1), .82), (.07, .07, .1), rd.choice(("cream", "white", "teal_lt")), 0)
    if lamp:
        pendant(CEIL - .1, 3.15)


def pendant(top, bottom):
    tube([(0, 0, top), (0, 0, bottom + .30)], .012, "graphite", 4, cap=False)
    lathe([(.30, bottom), (.30, bottom + .02), (.30, bottom + .02), (.06, bottom + .30), (.06, bottom + .30), (.05, bottom + .32)], 12, "navy", GLOSS)
    glow_ring("warm", 0, .28, bottom + .005, 12)


def palm(h=6.0, lean=(.5, 0.0), seed=0, fronds=10):
    """Nagai palm: curved trunk with growth rings, drooping fronds (two-sided)."""
    rd = random.Random(seed)
    top = Vector((lean[0], lean[1], h)); pts = []
    for k in range(9):
        t = k / 8; pts.append(Vector((lean[0] * t * t, lean[1] * t * t, h * t)))
    tube([tuple(p) for p in pts[::2]], .17, "trunk", 6)
    for k in (2, 4, 6):
        p = pts[k]; cyl(tuple(p), .2 - k * .006, .07, "tan", 6, cap=False)
    for i in range(fronds):
        th = 2 * pi * i / fronds + rd.uniform(-.2, .2); L = rd.uniform(2.1, 2.8); droop = rd.uniform(1.0, 1.6)
        d = Vector((math.cos(th), math.sin(th), 0)); s = Vector((-d.y, d.x, 0)); v, f = [], []
        for j, t in enumerate((0, .2, .45, .7, .9, 1.0)):
            c = top + d * (L * t) + Vector((0, 0, .55 * t - droop * t * t))
            w = .45 * math.sin(pi * min(t, .97)) + .04
            v += [tuple(c - s * w), tuple(c + s * w + Vector((0, 0, .03)))]
        for j in range(5): f.append((2 * j, 2 * j + 1, 2 * j + 3, 2 * j + 2))
        two_sided(P, v, f, "palm" if i % 2 else "palm_dk")
    for k in range(3):
        th = 2 * pi * k / 3 + .4
        box(tuple(top + Vector((math.cos(th) * .18, math.sin(th) * .18, -.18))), (.18, .18, .18), "walnut_dk", 0)


def planter(r=1.2, h=.55, col="cream_lt", bench=True):
    lathe([(r, 0), (r, h), (r, h), (r - .12, h), (r - .12, h), (r - .12, h - .06)], 20, col, P)
    arcband(0, r - .12, 0, h - .06, 0, 360, "walnut_dk", sides="t", step=18)
    if bench:
        lathe([(r, .02), (r + .45, .02), (r + .45, .02), (r + .45, .42), (r + .45, .42), (r, .42)], 20, "navy", P)
        lathe([(r, .42), (r + .5, .42), (r + .5, .42), (r + .5, .46), (r + .5, .46), (r, .46)], 20, "walnut", WOOD)
    col_cyl((0, 0, .5), r + (.5 if bench else 0), 1.0, 12)


def vines(x0, x1, z, length=1.4, seed=0, y=0.0):
    """Trailing plants hanging from a ledge (two-sided strips)."""
    rd = random.Random(seed); x = x0
    while x < x1:
        L = length * rd.uniform(.5, 1.0); w = rd.uniform(.08, .14); v, f = [], []
        for j, t in enumerate((0, .3, .6, 1.0)):
            zz = z - L * t; ww = w * (1 - .6 * t)
            v += [(x - ww, y + .02 * j, zz), (x + ww, y + .02 * j, zz)]
        for j in range(3): f.append((2 * j, 2 * j + 1, 2 * j + 3, 2 * j + 2))
        two_sided(P, v, f, rd.choice(("leaf", "green", "palm")))
        x += rd.uniform(.12, .3)


def shelf_unit(w, h, d, seed, goods=("teal_lt", "salmon", "sun", "mint", "sky", "lilac", "coral", "white")):
    """Open shelving with boxed goods, back on y=0, facing +y."""
    rd = random.Random(seed)
    box((0, d / 2, h / 2), (w, .04, h), "walnut_dk", 0)
    for s in (-1, 1): box((s * (w / 2 - .02), d / 2, h / 2), (.04, d, h), "steel", .01)
    n = max(2, int(h / .5))
    for k in range(n):
        z = .15 + k * (h - .2) / (n - 1)
        box((0, d / 2, z), (w - .04, d, .03), "steel_lt", .005)
        if k == n - 1:
            continue
        x = -w / 2 + .08
        while x < w / 2 - .14:
            bw = rd.uniform(.08, .22); bh = rd.uniform(.14, .36)
            box((x + bw / 2, d / 2 + .02, z + .015 + bh / 2), (bw - .015, d * .7, bh), rd.choice(goods), .006)
            x += bw


def lcars_sign(name, w, h, depth=.10, caps=True):
    """Black sign band facing +y with its sign decal, like the ship's deck signs."""
    box((0, -depth / 2, 0), (w + .12, depth, h + .1), "black", .02, GLOSS)
    decal(name, (0, .006, 0), w, h)


def screen_post(name, w=1.1):
    """Free-standing pedestal with a screen, facing +y."""
    box((0, 0, .5), (.22, .16, 1.0), "navy", .02)
    box((0, 0, .03), (.6, .4, .06), "graphite", .02)
    with at(0, .04, 1.0 + w / 4 + .05, rx=-.12): screen_on(name, (0, 0, 0), w, w / 2)
    col_box((0, 0, .9), (.6, .4, 1.8))


# ---------------------------------------------------------------- lounge
def lounge():
    group("Lounge")
    dz = FL + .30
    # dais: teal tile floor ringed by a glowing step
    arcband(0, LOUNGE_R, FL, dz, 0, 360, "lounge_floor", sides="t", step=6)
    arcband(LOUNGE_R, LOUNGE_R, FL, dz - .06, 0, 360, "navy", sides="o", step=6)
    arcband(LOUNGE_R, LOUNGE_R, dz - .06, dz, 0, 360, glowc="cyan", sides="o", step=6)
    for r in (4.85, 6.35):
        arcband(r - .03, r + .03, dz, dz + .003, 0, 360, glowc="cyan", sides="t", step=6)
    for k in range(8):
        a = 22.5 + 45 * k
        with atp((4.9 + 9.9) / 2, a, dz + .002): glow("cyan", (0, 0, 0), (.05, 4.9, .004))
    col_arc(0, LOUNGE_R, Z0, dz, 0, 360, step=15)

    # the bar: navy kick, cream padded front with red pillows, walnut top, pink light under the lip
    gap = 90.0   # opening for the staff, facing the south entrance (plan a = 180 -> local +y)
    with at(0, 0, dz):
        sw = D(320); st = D(gap + 20)
        lathe([(3.30, 0), (3.95, 0), (3.95, 0), (3.95, .14), (3.95, .14), (3.30, .14)], 40, "navy", P, sweep=sw, start=st)
        lathe([(4.02, .14), (4.02, 1.0), (4.02, 1.0), (3.30, 1.0)], 40, "cream", P, sweep=sw, start=st)
        lathe([(3.30, 1.0), (3.30, 0)], 40, "walnut_dk", P, sweep=sw, start=st)
        lathe([(3.18, 1.0), (4.24, 1.0), (4.24, 1.0), (4.24, 1.10), (4.24, 1.10), (3.18, 1.10), (3.18, 1.10), (3.18, 1.0)], 40, "walnut", WOOD, sweep=sw, start=st)
        for k in range(16):
            th = st + sw * (k + .5) / 16
            with at(math.cos(th) * 4.04, math.sin(th) * 4.04, 0, rz=th - pi / 2):
                pillow((0, 0, .58), (.62, .62, .07), "burgundy", .02, 2, 2, rx=-pi / 2)
            with at(math.cos(th) * 4.75, math.sin(th) * 4.75, 0, rz=th + pi / 2): stool()
        for k in range(32):
            th = st + sw * (k + .5) / 32
            glow("pink", (math.cos(th) * 4.08, math.sin(th) * 4.08, .97), (.05, .82, .03), rz=th)
        col_cyl((0, 0, .55), 4.25, 1.1, 20)
        # back bar: shelves of bottles round the light column
        lathe([(0, 0), (1.5, 0), (1.5, 0), (1.5, 3.1)], 24, "walnut_dk", P)
        rd = random.Random(3)
        for k, z in enumerate((.9, 1.5, 2.1)):
            lathe([(1.5, z), (1.95, z), (1.95, z), (1.95, z + .05), (1.95, z + .05), (1.5, z + .05)], 24, "walnut", WOOD)
            glow_ring("amber", 1.5, 1.92, z - .004, 24)
            for i in range(16):
                th = 2 * pi * i / 16 + k * .3
                bottle(math.cos(th) * 1.72, math.sin(th) * 1.72, z + .05, rd.choice(("teal_lt", "green", "burgundy", "brass", "sky", "sun", "white")), rd.uniform(.22, .32), .045)
        lathe([(1.5, 3.1), (1.6, 3.1), (1.6, 3.1), (1.6, 3.5), (1.6, 3.5), (1.5, 3.5)], 24, "navy", P)
        for k in range(8):
            th = 2 * pi * k / 8
            with at(math.cos(th) * 1.62, math.sin(th) * 1.62, 3.3, rz=th - pi / 2): decal(("bandA", "bandC")[k % 2], (0, .002, 0), 1.1, .14)
        # upper column: the light drum the balcony looks on to
        lathe([(1.4, 3.5), (1.4, CEIL - .4 - dz - .5), (1.4, CEIL - .4 - dz - .5), (1.9, CEIL - .4 - dz)], 24, "cream", P)
        for k in range(4):
            th = pi / 4 + k * pi / 2
            with at(math.cos(th) * 1.42, math.sin(th) * 1.42, 5.6, rz=th - pi / 2): screen_on("menu", (0, .02, 0), 1.5, .75)
        for z in (4.3, 7.1):
            lathe([(1.41, z), (1.46, z), (1.46, z), (1.46, z + .08), (1.46, z + .08), (1.41, z + .08)], 24, "pink", P)
            glow_ring("pink", 1.4, 1.47, z + .081, 24)

    # columns: navy octagons with a cyan strip each side, cream capitals
    for k in range(8):
        a = 22.5 + 45 * k
        with atp(LOUNGE_R - .45, a, dz):
            cyl((0, 0, (CEIL - .4 - dz) / 2), .34, CEIL - .4 - dz, "navy", 8, P, bev=.04)
            box((0, 0, CEIL - .55 - dz), (.9, .9, .3), "cream", .04)
            for s in (-1, 1): glow("cyan", (0, s * .33, (UP - .4 - dz) / 2), (.06, .02, UP - .8 - dz))
            col_cyl((0, 0, 2), .4, 4)

    # balcony, with a gap for the stair (204..246)
    b0, b1 = 246.0, 204.0 + 360
    arcband(6.4, LOUNGE_R, UP - .35, UP, b0, b1, "lounge_floor", sides="tb", step=5)
    arcband(6.4, 6.4, UP - .35, UP, b0, b1, "cream", sides="i", step=5)
    arcband(6.38, 6.38, UP - .27, UP - .2, b0, b1, glowc="pink", sides="i", step=5)
    for a in range(int(b0) + 7, int(b1) - 4, 15):
        with atp(8.3, a, UP - .352): glow("warm", (0, 0, 0), (1.6, 1.4, .004))
    railing(6.45, b0, b1, UP)
    arcband(LOUNGE_R - .05, LOUNGE_R + .05, UP, UP + .06, b0, b1, "navy", sides="tio")
    col_arc(6.4, LOUNGE_R, UP - .35, UP, b0, b1)
    # balcony rail on the outer edge except where the bridges land (135, 315)
    for a0, a1 in ((b0, 129.0 + 360), (141.0 + 360, 309.0 + 360), (321.0 + 360, b1 + 0.0)):
        pass
    for a0, a1 in ((141.0, 204.0), (246.0, 309.0), (321.0, 360.0 + 129.0)):
        railing(LOUNGE_R - .1, a0, a1, UP)

    # stair from the bar floor up to the balcony
    with atp(7.9, 225.0, dz):
        n = 22; rise = (UP - dz) / n; run = 5.7 / n
        for i in range(n):
            x = -2.85 + run * (i + .5)
            box((x, 0, rise * (i + .5)), (run + .01, 1.5, rise), "navy", .01)
            box((x + .02, 0, rise * (i + 1) - .015), (run - .01, 1.5, .03), "walnut", .008, WOOD)
            glow("soft", (x - run / 2 + .01, 0, rise * i + .02), (.015, 1.3, .02))
        for s in (-1, 1):
            v = [(-2.85, s * .78, 0), (2.85, s * .78, UP - dz - .3), (2.85, s * .78, UP - dz + .9), (-2.85, s * .78, .9)]
            emit(GLASS, v, [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
            tube([(-2.95, s * .78, .95), (2.85, s * .78, UP - dz + .95)], .03, "walnut", 6, WOOD)
        COL.setdefault("Lounge", [])
        for i in range(0, n, 2):
            x = -2.85 + run * (i + 1)
            col_box((x, 0, rise * (i + 1) / 2), (run * 2, 1.5, rise * (i + 1)))

    # booths between the columns: red banquettes round game tables
    for bay in (45, 135, 315):
        for k in range(4):
            a = bay - 15 + 7.5 * k + 3.75
            with atp(9.05, a, dz):
                box((0, 0, .2), (1.18, .62, .4), "burgundy", .02)
                pillow((0, .02, .45), (1.16, .58, .12), "burgundy", .03, 2, 2)
                pillow((0, -.27, .85), (1.16, .58, .14), "burgundy", .03, 2, 2, rx=-pi / 2 + .15)
                box((0, -.37, .7), (1.2, .1, 1.3), "walnut_dk", .02)
        with atp(7.25, bay, dz):
            lathe([(0, 0), (.4, 0), (.4, 0), (.4, .04), (.08, .1), (.07, .12), (.07, .12), (.07, .7)], 10, "graphite", GLOSS)
            cyl((0, 0, .73), .95, .06, "walnut", 20, WOOD, bev=.015)
            flat("table", (0, 0, .762), 1.2, .3, "screen")
        col_arc(8.3, 9.6, dz, dz + 1.0, bay - 15, bay + 15)
    # balcony furniture: round tables and ship chairs, one pair of game tables
    rd = random.Random(7)
    for i, a in enumerate(range(255, 255 + 300, 30)):
        if 120 <= (a % 360) <= 150 or 300 <= (a % 360) <= 330:
            continue
        with atp(8.25, a, UP):
            cafe_table(.5, "walnut")
            if i % 3 == 0:
                flat("table", (0, 0, .772), .7, .18, "screen")
            for s in range(3):
                th = 2 * pi * s / 3 + rd.uniform(-.2, .2)
                with at(math.cos(th) * .9, math.sin(th) * .9, 0, rz=th + pi / 2): cafe_chair(("burgundy", "teal", "burgundy")[s], True)

    # ceiling: radial navy beams, glowing coffers
    arcband(0, LOUNGE_R + .4, CEIL - .4, CEIL - .4, 0, 360, "ceil", sides="b", step=6)
    for k in range(8):
        with atp((1.9 + LOUNGE_R) / 2, 45 * k, CEIL - .5): box((0, 0, 0), (.3, LOUNGE_R - 1.9, .2), "navy", .02)
        with atp(6.2, 22.5 + 45 * k, CEIL - .41): glow("warm", (0, 0, 0), (3.2, 5.6, .004))
    # roof drum with the lounge's name to all four sides, pink neon top and bottom
    arcband(0, LOUNGE_R + .6, CEIL - .4, CEIL + .2, 0, 360, "graphite", sides="t", step=6)
    arcband(LOUNGE_R + .3, LOUNGE_R + .6, CEIL - .4, CEIL + 1.6, 0, 360, "navy", sides="o", step=6)
    for z in (CEIL - .38, CEIL + 1.56):
        arcband(LOUNGE_R + .62, LOUNGE_R + .62, z, z + .05, 0, 360, glowc="pink", sides="o", step=6)
    for a in (0, 90, 180, 270, 45, 135, 225, 315):
        with atp(LOUNGE_R + .62, a, CEIL + .6, out=True): decal("sign_lounge", (0, .005, 0), 6.2, .78)
    # bridges from the gallery to the balcony
    for a in (135.0, 315.0):
        with atp((LOUNGE_R + SHOP_IN) / 2 - .05, a, UP):
            L = SHOP_IN - LOUNGE_R + .3
            box((0, 0, -.17), (2.4, L, .34), "terrazzo", .01)
            for s in (-1, 1):
                box((s * 1.2, 0, -.2), (.12, L, .42), "navy", .01)
                emit(GLASS, [(s * 1.18, -L / 2, 0), (s * 1.18, L / 2, 0), (s * 1.18, L / 2, 1.0), (s * 1.18, -L / 2, 1.0)], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
                tube([(s * 1.18, -L / 2, 1.03), (s * 1.18, L / 2, 1.03)], .03, "walnut", 6, WOOD)
                glow("cyan", (s * 1.27, 0, -.3), (.02, L - .2, .05))
            glow("warm", (0, 0, -.345), (1.6, L - .6, .004))
            col_box((0, 0, -.17), (2.4, L, .34)); col_box((1.2, 0, .55), (.1, L, 1.1)); col_box((-1.2, 0, .55), (.1, L, 1.1))


# ---------------------------------------------------------------- atrium
def atrium():
    group("Atrium")
    # terrazzo floor with pastel inlay rings and radial joints; spinward chevrons on the cross axis
    arcband(LOUNGE_R, SHOP_IN, Z0, FL, 0, 360, "terrazzo", sides="t", step=4)
    for r, c in ((11.4, "salmon"), (16.2, "mint")):
        arcband(r - .12, r + .12, FL, FL + .004, 0, 360, c, sides="t", step=4)
    for k in range(24):
        with atp((11.6 + 16.0) / 2, 7.5 + 15 * k, FL + .002): box((0, 0, 0), (.05, 4.3, .004), "terrazzo_dk", 0)
    for a in (90.0, 270.0):
        for i, rr in enumerate((12.6, 13.6, 14.6)):
            c = Pv(rr, a, FL + .003)
            for s in (-1, 1):
                with at(c.x, c.y, c.z, rz=s * D(35)): box((.35 * s if False else 0, 0, 0), (.16, .9, .006), "sun", 0)
    # pools with palms under the two lounge bridges
    for a in (135.0, 315.0):
        arcband(12.2, 15.2, FL, FL + .45, a - 12, a + 12, "cream_lt", sides="ioset", step=4)
        arcband(12.45, 14.95, FL, FL + .32, a - 11.2, a + 11.2, "pool", GLOSS, sides="t", step=4)
        arcband(12.2, 15.2, FL + .45, FL + .5, a - 12, a + 12, "walnut", WOOD, sides="t", step=4)
        for s in (-1, 1):
            with atp(13.7, a + s * 16.5, FL):
                planter(.85, .6, "salmon" if s < 0 else "peach", bench=False)
                palm(5.8 if s < 0 else 6.6, (.6 * s, .3), int(a) + s)
        col_arc(12.2, 15.2, FL, FL + .5, a - 12, a + 12)
    # stairs up to the gallery: walnut treads on navy stringers, glass balustrades
    for a, flip in ((45.0, -1), (225.0, 1)):
        with atp(15.55, a, FL, rz=0 if flip > 0 else pi):
            n = 24; rise = (UP - FL) / n; run = 6.7 / n
            for i in range(n):
                x = -3.35 + run * (i + .5)
                box((x, 0, rise * (i + .5)), (run + .01, 1.9, rise), "navy", .01)
                box((x + .02, 0, rise * (i + 1) - .015), (run - .01, 1.9, .03), "walnut", .008, WOOD)
            for s in (-1, 1):
                v = [(-3.35, s * .98, 0), (3.35, s * .98, UP - FL), (3.35, s * .98, UP - FL + .95), (-3.35, s * .98, .95)]
                emit(GLASS, v, [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
                extrude([(s * .95, 0), (s * 1.02, 0), (s * 1.02, .22), (s * .95, .22)], -3.35, 3.35, "navy", caps=True) if False else None
                tube([(-3.45, s * .98, 1.0), (3.35, s * .98, UP - FL + 1.0)], .03, "walnut", 6, WOOD)
            # landing joins the gallery edge
            box((3.35 + .7, -.3, UP - FL - .17), (1.4, 2.5, .34), "terrazzo", .01)
            for i in range(0, n, 2):
                x = -3.35 + run * (i + 1)
                col_box((x, 0, rise * (i + 1) / 2), (run * 2, 1.9, rise * (i + 1)))
            col_box((3.35 + .7, -.3, UP - FL - .17), (1.4, 2.5, .34))
    # skylight: faceted glass cone, navy ribs and rings, a crown with a glowing underside
    top_r, top_z = 4.6, CEIL + 6.0
    arcband(top_r, SHOP_IN, CEIL + .6, top_z, 0, 360, mat=GLASS, sides="t", step=15, zo1=CEIL + .6) if False else None
    for k in range(24):
        a0, a1 = 15 * k, 15 * (k + 1)
        v = [Pv(SHOP_IN, a0, CEIL + .6), Pv(SHOP_IN, a1, CEIL + .6), Pv(top_r, a1, top_z), Pv(top_r, a0, top_z)]
        emit(GLASS, [tuple(x) for x in v], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
    for k in range(12):
        a = 15 * 2 * k
        tube([tuple(Pv(SHOP_IN, a, CEIL + .6)), tuple(Pv(top_r, a, top_z))], .14, "navy", 6)
    for r, z in ((SHOP_IN, CEIL + .6), (10.8, CEIL + .6 + (SHOP_IN - 10.8) / (SHOP_IN - top_r) * (top_z - CEIL - .6)), (top_r, top_z)):
        arcband(r - .15, r + .15, z - .12, z + .12, 0, 360, "navy", sides="tbio", step=15)
    arcband(0, top_r + .2, top_z, top_z + .4, 0, 360, "cream", sides="tbo", step=15)
    glow_ring("warm", 0, top_r, top_z - .005, 24)
    glow_ring("pink", top_r - .02, top_r + .25, top_z - .01, 24)
    # hanging planters from the middle ring of the skylight
    zr = CEIL + .6 + (SHOP_IN - 10.8) / (SHOP_IN - top_r) * (top_z - CEIL - .6)
    for k in range(12):
        a = 15 + 30 * k
        with atp(10.8, a, 0):
            tube([(0, 0, zr), (0, 0, zr - 1.6)], .01, "graphite", 4, cap=False)
            lathe([(0, zr - 1.6), (.32, zr - 1.6), (.32, zr - 1.6), (.38, zr - 1.25)], 10, "terrazzo", P)
            vines(-.32, .32, zr - 1.3, 1.6, k, .0)
    # the old fountain's place: a low round bench round the bar? no - keep the floor open for crowds


# ---------------------------------------------------------------- shop ring
def unit_ground(key, a0, a1, sign, wall, accent, seed):
    group("Shops")
    span = a1 - a0
    # interior: tiled floor, pastel back wall, cream side walls, lit ceiling
    arcband(FRONT, SHOP_DEEP, FL, FL + .01, a0 + .5, a1 - .5, "terrazzo_dk" if key in ("repair", "mart") else "cream_lt", sides="t", step=4)
    arcband(SHOP_DEEP, SHOP_DEEP, FL, UP - .4, a0 + .5, a1 - .5, wall, sides="i", step=4)
    arcband(FRONT, SHOP_DEEP, UP - .8, UP - .8, a0 + .5, a1 - .5, "ceil", sides="b", step=4)
    for e, sgn in ((a0 + .5, 1), (a1 - .5, -1)):
        arcband(FRONT, SHOP_DEEP, FL, UP - .8, e, e, "cream", sides="s" if sgn > 0 else "e")
    nb = max(1, int(round(span / 9)))
    for k in range(nb):
        a = a0 + span * (k + .5) / nb
        with atp((FRONT + SHOP_DEEP) / 2, a, UP - .805): glow("white", (0, 0, 0), (2.0, 2.4, .004))
    props(key, a0, a1, seed)
    # facade: bays of glazing between navy mullions, a door in the middle bay
    nbays = max(2, int(round(D(span) * FRONT / 3.2)))
    door = nbays // 2
    for k in range(nbays):
        b0 = a0 + span * k / nbays; b1 = a0 + span * (k + 1) / nbays
        p0, p1 = Pv(FRONT, b0), Pv(FRONT, b1); w = (p1 - p0).length
        mid = (b0 + b1) / 2
        with atp(FRONT * math.cos(D(span / nbays / 2)), mid, FL):
            box((0, .05, .17), (w, .1, .34), "navy", .015)
            glow("soft", (0, .11, .3), (w - .2, .012, .02))
            if k == door:
                box((0, .02, 2.95), (w, .08, .1), "navy", .01)
                for s in (-1, 1):
                    box((s * (w / 2 - .06), .03, 1.5), (.12, .1, 2.9), "navy", .01)
                    glow("cyan", (s * (w / 2 - .14), .09, 1.5), (.03, .02, 2.6))
                    v = [(s * .05, -.02, .02), (s * (w / 2 - .12), -.02, .02), (s * (w / 2 - .12), -.02, 2.9), (s * .05, -.02, 2.9)]
                    emit(GLASS, v, [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
            else:
                emit(GLASS, [(-w / 2, 0, .34), (w / 2, 0, .34), (w / 2, 0, 2.95), (-w / 2, 0, 2.95)], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
                box((0, .03, 2.95), (w, .08, .08), "navy", .01)
                col_box((0, -.05, 1.5), (w, .2, 3.0))
            box((0, -.0, (2.99 + UP - .38) / 2), (w, .14, UP - .38 - 2.99), "cream", .01)
        if k < nbays - 1:
            with atp(FRONT, b1, FL): box((0, .06, (UP - .38) / 2), (.16, .22, UP - .38), "navy", .02)
    # awning in the accent colour, lit underneath; the sign band above it
    arcband(SHOP_IN + .35, FRONT, 2.98 + FL, 3.08 + FL, a0 + .6, a1 - .6, accent, sides="tbis", step=3)
    arcband(SHOP_IN + .5, FRONT - .05, 2.975 + FL, 2.975 + FL, a0 + 1.0, a1 - 1.0, glowc="warm", sides="b", step=3)
    mid = (a0 + a1) / 2; w = min(D(span) * FRONT - 1.4, 6.0)
    with atp(FRONT - .1, mid, FL + 3.55): lcars_sign(sign, w, w / 8)


def unit_upper(key, a0, a1, sign, wall, accent, seed):
    group("Gallery")
    span = a1 - a0
    z0, z1 = UP, CEIL
    arcband(GAL_FRONT, UP_DEEP, z0, z0 + .01, a0 + .5, a1 - .5, "cream_lt", sides="t", step=4)
    arcband(UP_DEEP, UP_DEEP, z0, z1, a0 + .5, a1 - .5, wall, sides="i", step=4)
    arcband(GAL_FRONT, UP_DEEP, z0 + 3.2, z0 + 3.2, a0 + .5, a1 - .5, "ceil", sides="b", step=4)
    for e, sgn in ((a0 + .5, 1), (a1 - .5, -1)):
        arcband(GAL_FRONT, UP_DEEP, z0, z0 + 3.2, e, e, "cream", sides="s" if sgn > 0 else "e")
    nb = max(1, int(round(span / 9)))
    for k in range(nb):
        a = a0 + span * (k + .5) / nb
        with atp((GAL_FRONT + UP_DEEP) / 2, a, z0 + 3.195): glow("warm", (0, 0, 0), (1.6, 1.6, .004))
    upper_props(key, a0, a1, seed)
    nbays = max(2, int(round(D(span) * GAL_FRONT / 3.2)))
    door = nbays // 2
    for k in range(nbays):
        b0 = a0 + span * k / nbays; b1 = a0 + span * (k + 1) / nbays
        w = (Pv(GAL_FRONT, b1) - Pv(GAL_FRONT, b0)).length; mid = (b0 + b1) / 2
        with atp(GAL_FRONT * math.cos(D(span / nbays / 2)), mid, z0):
            box((0, .05, .15), (w, .1, .3), "navy", .015)
            if k == door:
                for s in (-1, 1):
                    box((s * (w / 2 - .06), .03, 1.4), (.12, .1, 2.8), "navy", .01)
                    glow("cyan", (s * (w / 2 - .14), .09, 1.4), (.03, .02, 2.5))
                box((0, .02, 2.85), (w, .08, .1), "navy", .01)
            else:
                emit(GLASS, [(-w / 2, 0, .3), (w / 2, 0, .3), (w / 2, 0, 2.85), (-w / 2, 0, 2.85)], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
                box((0, .03, 2.85), (w, .08, .08), "navy", .01)
                col_box((0, -.05, 1.4), (w, .2, 2.8))
            box((0, 0, (2.89 + (z1 - z0)) / 2), (w, .14, (z1 - z0) - 2.89), "cream", .01)
        if k < nbays - 1:
            with atp(GAL_FRONT, b1, z0): box((0, .06, (z1 - z0) / 2), (.16, .22, z1 - z0), "navy", .02)
    mid = (a0 + a1) / 2; w = min(D(span) * GAL_FRONT - 1.4, 5.4)
    with atp(GAL_FRONT - .1, mid, z0 + 3.5): lcars_sign(sign, w, w / 8)
    arcband(GAL_FRONT - .2, GAL_FRONT, z0 + 2.9, z0 + 3.0, a0 + .6, a1 - .6, accent, sides="tbi", step=3)


def props(key, a0, a1, seed):
    """Dress the inside of a ground floor unit (what you see through the glass)."""
    rd = random.Random(seed)
    span = a1 - a0; mid = (a0 + a1) / 2; back = SHOP_DEEP - .02
    n = max(2, int(span / 7))
    xs = [a0 + span * (k + .5) / n for k in range(n)]
    if key == "repair":
        for a in xs:
            with atp(back, a, FL): decal("board", (0, .01, 1.5), 1.6, .8, "detail"); decal("hazard", (0, .01, .25), 2.2, .25, "detail")
        for a in xs[::2]:
            with atp(20.2, a + 2, FL): crate((1.1, .9, .8), "crate", "tan", .2)
        with atp(20.0, mid, FL): box((0, 0, .5), (2.6, .9, 1.0), "steel", .02); screen_on("comms", (0, -.1, 1.45), 1.0, .5)
    elif key == "clinic":
        for a in xs:
            with atp(20.4, a, FL):
                box((0, 0, .35), (1.9, .85, .3), "white", .03); pillow((0, 0, .58), (1.85, .8, .14), "sheet", .02, 3, 2)
                box((0, -.38, .25), (1.9, .08, .5), "steel_lt", .01)
            with atp(back, a, FL): decal("aid", (0, .01, 1.8), .6, .6, "detail"); screen_on("bio", (1.0, .05, 1.7), .8, .8)
    elif key == "outfitter":
        for a in xs:
            with atp(back, a, FL): decal("suit", (0, .01, 1.4), .9, 2.0, "detail")
            with atp(19.8, a + 3, FL): box((0, 0, .5), (1.0, 1.0, 1.0), "navy", .02); cyl((0, 0, 1.2), .3, .4, "white", 12, GLOSS)
    elif key == "records":
        for a in xs:
            with atp(20.0, a, FL):
                box((0, 0, .45), (2.2, .9, .9), "walnut", .02, WOOD)
                for i in range(14):
                    box((-1.0 + i * .15, 0, 1.02), (.02, .8, .32), rd.choice(("salmon", "sky", "sun", "lilac", "mint", "black", "coral")), .003)
            with atp(back, a, FL): decal("photo", (-.8, .01, 1.8), .9, .7, "detail"); decal("mural", (.8, .01, 1.8), .8, .8, "detail")
    elif key == "mart":
        for i, a in enumerate(xs):
            with atp(back, a, FL): shelf_unit(2.6, 2.1, .5, seed + i)
            with atp(20.0, a + 2.5, FL, rz=pi / 2): shelf_unit(1.6, 1.4, .45, seed + 10 + i)
        with atp(18.8, a0 + 3, FL): box((0, 0, .5), (1.6, .7, 1.0), "mint", .02); screen_on("keysB", (0, -.1, 1.2), .6, .15)
    elif key == "noodles":
        with atp(19.4, mid, FL):
            w = D(span) * 19.4 - 2
            box((0, -.4, .5), (w, .6, 1.0), "salmon", .02); box((0, -.4, 1.03), (w + .1, .7, .06), "walnut", .01, WOOD)
            for i in range(int(w / .8)):
                with at(-w / 2 + .5 + i * .8, .25, 0, rz=pi): stool("red")
        with atp(back, mid, FL):
            screen_on("galley", (0, .05, 2.2), 2.2, 1.1)
            for s in (-1, 1):
                cyl((s * 2.0, .3, 2.6), .22, .45, "red", 10, GLOSS); glow("red", (s * 2.0, .3, 2.36), (.3, .3, .02))
            box((0, .3, .55), (4.0, .6, 1.1), "steel", .02)
    elif key == "arcade":
        for i, a in enumerate(xs + [x + 3.5 for x in xs]):
            with atp(20.6, a, FL):
                box((0, 0, .9), (.8, .8, 1.8), ("plum_lt", "navy", "coral")[i % 3], .03)
                with at(0, .41, 1.3, rx=-.25): decal(("keysA", "table", "keysB")[i % 3], (0, .0, 0), .6, .45)
                glow("pink", (0, .41, 1.85), (.7, .02, .06))
        with atp(back, mid, FL): decal("mural", (0, .01, 2.0), 1.6, 1.6, "detail")
    elif key == "tailor":
        for i, a in enumerate(xs):
            with atp(20.0, a, FL):
                tube([(-1.0, 0, 0), (-1.0, 0, 1.7), (1.0, 0, 1.7), (1.0, 0, 0)], .02, "brass", 5, GLOSS, cap=False)
                for j in range(9):
                    box((-.85 + j * .21, 0, 1.15), (.06, .5, .9), rd.choice(("burgundy", "navy", "sun", "teal", "cream", "salmon")), .01)
            with atp(back, a + 3, FL): box((0, .2, .9), (.5, .3, 1.8), "cream", .1)


def upper_props(key, a0, a1, seed):
    rd = random.Random(seed + 99); span = a1 - a0; back = UP_DEEP - .02
    n = max(2, int(span / 8)); xs = [a0 + span * (k + .5) / n for k in range(n)]
    for i, a in enumerate(xs):
        with atp(back, a, UP):
            if key in ("authority", "customs"):
                box((0, .8, .38), (1.8, .8, .76), "white", .02); screen_on(("departures", "comms", "directory")[i % 3], (0, .7, 1.1), .9, .45)
                decal(("label_b", "board")[i % 2], (1.2, .01, 1.6), .6, .3, "detail")
            elif key == "hostel":
                box((0, .55, .25), (2.0, 1.0, .5), "walnut", .02, WOOD); pillow((0, .55, .58), (1.95, .95, .14), "blanket", .02, 3, 2)
                decal("photo", (0, .01, 1.6), .8, .6, "detail")
            elif key == "garden":
                for j in range(3):
                    with at(-1.2 + j * 1.2, .7, 0): plant(1.4, .32, seed + i * 3 + j)
                box((0, .15, 1.6), (3.2, .3, .08), "walnut", .01, WOOD)
                vines(-1.5, 1.5, 3.1, 1.2, seed + i, .2)
            elif key == "cinema":
                screen_on("chart", (0, .05, 1.8), 2.4, 1.2)
                for j in range(3):
                    with at(-1.0 + j * 1.0, 1.6, 0, rz=0): cafe_chair("coral", True)


def dressed_wall(e, s, r0, r1, z0, z1, upper=False):
    """Plain side of the shop ring at angle e, facing +a (s = 1) or -a (s = -1), dressed like the ship's
    corridors: navy kick with a floor light, teal padded band, LCARS strip, warm cove."""
    arcband(r0, r1, z0, z1, e, e, "cream", sides="s" if s > 0 else "e")
    L = r1 - r0 - .6; rm = (r0 + r1) / 2
    with atp(rm, e, z0, rz=-s * pi / 2):
        with at(0, .02, 0):
            box((0, .06, .17), (L, .12, .34), "navy", .015); glow("soft", (0, .125, .3), (L - .2, .012, .02))
            if not upper:
                pillow((0, .1, 1.25), (L - .3, 1.3, .12), "teal", .025, 1, 1, rx=-pi / 2, mat=P, r=.06)
            box((0, .08, 2.25), (L - .2, .05, .32), "wall2", .01); decal("bandC" if s > 0 else "bandA", (0, .108, 2.25), L - .5, .05)
            glow("warm", (0, .1, z1 - z0 - .15), (L - .2, .08, .02))
    col_arc(r0, r1, z0, z1, e - .2 * s, e)


def ring_ends():
    """Close the shop ring where it opens on to the Berth A-1 hall and the station wing."""
    group("Shops")
    for e, s in ((HERO, -1), (360 - HERO, 1), (WING[0], 1), (WING[1], -1)):
        dressed_wall(e, s, FRONT, SHOP_OUT, FL, UP - .35)
        dressed_wall(e, s, GAL_FRONT, SHOP_OUT, UP, CEIL, upper=True)
        arcband(SHOP_IN, FRONT, UP - .35, UP - .35, min(e, e + 3 * s * -1), max(e, e - 3 * s), "ceil", sides="b") if False else None
    # the wing sees the roof from below
    arcband(SHOP_IN, SHOP_OUT + .2, CEIL, CEIL, WING[0], WING[1], "ceil", sides="b", step=3)
    for a in range(int(WING[0]) + 4, int(WING[1]) - 2, 6):
        with atp(23.0, a, CEIL - .005): glow("white", (0, 0, 0), (1.4, 5.0, .004))


def shop_ring():
    """Units, pillars, gallery and its ceiling, the corridors and the roof."""
    for i, u in enumerate(GROUND): unit_ground(*u, seed=i)
    for i, u in enumerate(UPPER): unit_upper(*u, seed=i)
    group("Gallery")
    # gallery deck: terrazzo walk, the ground arcade's ceiling under it, a glowing fascia
    spans = [(HERO, WING[0]), (WING[1], 360 - HERO)]
    for a0, a1 in spans:
        arcband(SHOP_IN, GAL_FRONT, UP - .35, UP, a0, a1, "terrazzo", sides="tb", step=3)
        arcband(SHOP_IN, SHOP_IN, UP - .35, UP, a0, a1, "cream", sides="i", step=3)
        arcband(SHOP_IN - .01, SHOP_IN - .01, UP - .3, UP - .22, a0, a1, glowc="cyan", sides="i", step=3)
        cuts = sorted(c for c in ((STAIR_TOPS[0], 2.6), (STAIR_TOPS[1], 2.6), (135.0, 4.3), (315.0, 4.3)) if a0 < c[0] < a1)
        x = a0
        for c, h in cuts:
            railing(SHOP_IN + .08, x, c - h, UP); x = c + h
        railing(SHOP_IN + .08, x, a1, UP)
        col_arc(SHOP_IN, GAL_FRONT, UP - .35, UP, a0, a1)
        # ceiling of the upper gallery (under the roof) with a fascia and cove light
        arcband(SHOP_IN, GAL_FRONT, CEIL, CEIL, a0, a1, "ceil", sides="b", step=3)
        arcband(SHOP_IN - .3, SHOP_IN, CEIL - .5, CEIL + .6, a0, a1, "cream", sides="ib", step=3)
        arcband(SHOP_IN - .31, SHOP_IN - .31, CEIL - .45, CEIL - .38, a0, a1, glowc="pink", sides="i", step=3)
        for a in range(int(a0) + 3, int(a1) - 1, 6):
            with atp((SHOP_IN + GAL_FRONT) / 2, a, UP - .352): glow("warm", (0, 0, 0), (1.2, 1.6, .004))
            with atp((SHOP_IN + GAL_FRONT) / 2, a, CEIL - .005): glow("white", (0, 0, 0), (1.2, 1.6, .004))
        # planter troughs hung on the gallery rail, trailing green, every other bay
        for a in range(int(a0) + 4, int(a1) - 2, 12):
            with atp(SHOP_IN - .1, a, UP):
                box((0, 0, .92), (1.6, .34, .3), "navy", .03)
                box((0, 0, 1.07), (1.5, .28, .02), "walnut_dk", 0)
                plant(.5, .1, a)
                vines(-.7, .7, .8, 1.5, a, .15)
    # pillars at every unit boundary and corridor edge, floor to roof, just inside the rail
    edges = sorted({e for u in GROUND for e in u[1:3]} | {HERO, 360 - HERO, *WING, *[c for cc in CORRIDORS for c in cc]})
    for a in edges:
        with atp(SHOP_IN + .45, a, FL):
            box((0, 0, (CEIL - FL) / 2), (.5, .5, CEIL - FL), "navy", .05)
            box((0, .26, (CEIL - FL) / 2), (.16, .03, CEIL - FL - .6), "rib_dk", .01)
            for z in (UP - .3 - FL, CEIL - .55 - FL):
                box((0, 0, z), (.62, .62, .14), "cream", .03)
            glow("cyan", (0, .275, 1.4), (.04, .01, 2.2))
            col_box((0, 0, 2), (.5, .5, 4))
    # corridors through the ring: terrazzo, lit ceiling, a screen on each wall
    group("Shops")
    for a0, a1 in CORRIDORS:
        arcband(SHOP_IN, SHOP_OUT, Z0, FL, a0, a1, "terrazzo", sides="t", step=3)
        arcband(FRONT - .6, SHOP_OUT, UP - .35, UP - .35, a0, a1, "ceil", sides="b", step=3)
        for r in (20.0, 23.0, 26.0):
            with atp(r, (a0 + a1) / 2, UP - .36): glow("white", (0, 0, 0), (3.4, 1.0, .004))
        for e, s in ((a0, 1), (a1, -1)):
            arcband(FRONT, SHOP_OUT, FL, UP - .35, e, e, "cream", sides="s" if s > 0 else "e")
            # dressed like the ship's corridors: kick and floor light, padded band, LCARS strip, cove
            for r0, r1 in ((FRONT + .4, 22.0), (22.6, SHOP_OUT - .4)):
                rm = (r0 + r1) / 2; L = r1 - r0
                with atp(rm, e, FL, rz=-s * pi / 2):
                    with at(0, .02, 0):
                        box((0, .06, .17), (L, .12, .34), "navy", .015); glow("soft", (0, .125, .3), (L - .2, .012, .02))
                        pillow((0, .1, 1.25), (L - .3, 1.3, .12), "teal", .025, 1, 1, rx=-pi / 2, mat=P, r=.06)
                        box((0, .08, 2.25), (L - .2, .05, .32), "wall2", .01); decal("bandC" if s > 0 else "bandA", (0, .108, 2.25), L - .5, .05)
                        glow("warm", (0, .1, UP - .5 - FL), (L - .2, .08, .02))
            with atp(22.3, e, FL, rz=-s * pi / 2):
                box((0, .15, (UP - .35 - FL) / 2), (.5, .3, UP - .35 - FL), "navy", .03)
                with at(0, .32, 1.9): screen_on(("directory", "transit")[s > 0], (0, 0, 0), 1.4, .7) if False else None
            with atp(20.4, e, FL + 1.9, rz=-s * pi / 2): screen_on(("directory", "transit")[s > 0], (0, .1, 0), 1.2, .6)
            col_arc(FRONT, SHOP_OUT, FL, UP, e - .2, e + .2)
    ring_ends()
    # main entrance banner over the south corridor, facing the lounge
    with atp(SHOP_IN - .3, 180.0, UP + 1.9): lcars_sign("promenade", 5.0, 1.0)
    group("Roof")
    # shop ring roof, with solar arrays and a strip of roof garden
    for a0, a1 in ((HERO, 360 - HERO),):
        arcband(SHOP_IN - .3, SHOP_OUT + .2, CEIL + .6, CEIL + .6, a0, a1, "terrazzo_dk", sides="t", step=3)
        arcband(SHOP_OUT + .2, SHOP_OUT + .2, CEIL - .2, CEIL + .6, a0, a1, "cream", sides="o", step=3)
        arcband(SHOP_OUT + .21, SHOP_OUT + .21, CEIL + .1, CEIL + .18, a0, a1, glowc="cyan", sides="o", step=3)
        for a in range(int(a0) + 2, int(a1) - 1, 4):
            if abs(((a - TOWER[0]) + 180) % 360 - 180) < 8:
                continue
            if k_solar(a): continue
            with atp(23.6, a, CEIL + .6):
                with at(0, 0, .45, rx=.35): box((0, 0, 0), (2.4, 3.6, .08), "solar", .01, GLOSS)
                box((0, .6, .2), (.12, .12, .4), "steel", 0); box((0, -.6, .12), (.12, .12, .24), "steel", 0)
        arcband(SHOP_IN + .2, SHOP_IN + 1.6, CEIL + .6, CEIL + .9, a0, a1, "leaf", sides="tio", step=3)


def G2B(x, z, y=0.0):
    """Godot hub (x, z) to Blender."""
    return Vector((x, -z, y))


def prism_xz(pts, y0, y1, col, mat=None, sides="tbe"):
    """Flat deck from a simple polygon of Godot (x, z) points (any winding, may be concave)."""
    from mathutils.geometry import tessellate_polygon
    mat = mat or P
    V = [G2B(x, z) for x, z in pts]
    tri = tessellate_polygon([[Vector((v.x, v.y, 0)) for v in V]])
    vs, fs = [], []
    for t in tri:
        a, b, c = (V[i] for i in t)
        if ((b - a).cross(c - a)).z < 0: b, c = c, b
        k = len(vs)
        if "t" in sides: vs += [(a.x, a.y, y1), (b.x, b.y, y1), (c.x, c.y, y1)]; fs.append((k, k + 1, k + 2)); k += 3
        if "b" in sides: vs += [(a.x, a.y, y0), (c.x, c.y, y0), (b.x, b.y, y0)]; fs.append((k, k + 1, k + 2))
    emit(mat, vs, fs, col=col)
    if "e" in sides:
        n = len(V); area = sum(V[i].x * V[(i + 1) % n].y - V[(i + 1) % n].x * V[i].y for i in range(n))
        for i in range(n):
            a, b = V[i], V[(i + 1) % n]
            q = [(a.x, a.y, y0), (b.x, b.y, y0), (b.x, b.y, y1), (a.x, a.y, y1)]
            emit(P, q if area > 0 else q[::-1], [(0, 1, 2, 3)], col="navy")


def rail_line(p, q, z):
    """Straight glass balustrade between Godot (x, z) points."""
    a, b = G2B(*p, z), G2B(*q, z)
    emit(GLASS, [tuple(a), tuple(b), (b.x, b.y, z + 1.0), (a.x, a.y, z + 1.0)], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
    d = b - a; L = d.length; c = (a + b) / 2; rz = math.atan2(d.y, d.x)
    with at(c.x, c.y, z, rz=rz):
        box((0, 0, 1.035), (L, .14, .07), "walnut", .01, WOOD)
        box((0, 0, .04), (L, .1, .08), "navy", .01)
        col_box((0, 0, .55), (L, .16, 1.1))


def station_deck():
    """Upper deck of the station wing: joins both gallery ends to the kit's two platforms round the buffer
    stop, level with them, so the train is reached from the gallery."""
    group("Gallery")
    A, B = (Pv(SHOP_IN, WING[1]), Pv(GAL_FRONT, WING[1]))
    to_g = lambda v: (v.x, -v.y)
    A, B = to_g(A), to_g(B)
    C, D = (27.8, rail_z(27.8, -PLAT_OUT)), (27.8, rail_z(27.8, -PLAT_EDGE))
    E, Gp = (17.4, rail_z(17.4, -PLAT_EDGE)), (17.4, rail_z(17.4, PLAT_EDGE))
    H, I = (22.7, rail_z(22.7, PLAT_EDGE)), (22.7, rail_z(22.7, PLAT_OUT))
    J, F = to_g(Pv(GAL_FRONT, WING[0])), to_g(Pv(SHOP_IN, WING[0]))
    inner = [to_g(Pv(SHOP_IN, a)) for a in (70.0, 80.0, 89.0)]
    poly = [A, B, C, D, E, Gp, H, I, J, F] + inner
    prism_xz(poly, UP - .35, UP, "terrazzo", sides="te")
    prism_xz(poly, UP - .35, UP - .35, "ceil", sides="b")
    COL.setdefault("Gallery", [])
    for tri_pts in (poly,):
        V = [G2B(x, z) for x, z in tri_pts]
        from mathutils.geometry import tessellate_polygon
        for t in tessellate_polygon([[Vector((v.x, v.y, 0)) for v in V]]):
            vs = [Vector((V[i].x, V[i].y, z)) for z in (UP - .35, UP) for i in t]
            COL["Gallery"].append((vs, outward([tuple(v) for v in vs], [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)])))
    # railings: the drops to the ground floor and to the atrium; platform edges by the track stay open
    rail_line(B, C, UP); rail_line(I, J, UP)
    edge = [F] + inner + [A]
    for p, q in zip(edge, edge[1:]): rail_line(p, q, UP)
    # glowing edge under the atrium side, supports to the floor
    for p, q in zip(edge, edge[1:]):
        a, b = G2B(*p, UP - .3), G2B(*q, UP - .3)
        d = b - a; c = (a + b) / 2
        with at(c.x, c.y, c.z, rz=math.atan2(d.y, d.x)): glow("cyan", (0, .0, 0), (d.length, .03, .07))
    # transit sign over the platform head, facing the atrium
    with atp(SHOP_IN + .2, 77.0, UP + 3.0):
        for s_ in (-1, 1): box((s_ * 2.9, 0, -1.25), (.16, .16, 2.5), "navy", .02)
        box((0, -.08, .45), (6.2, .2, .1), "navy", .02)
        lcars_sign("sign_transit", 5.6, .7)
    with atp(SHOP_IN + .25, 77.0, UP + 1.6): screen_on("transit", (0, 0, 0), 1.6, .8)
    for x, z in ((20.6, 0.4), (24.6, 4.0), (19.6, 10.6)):
        c = G2B(x, z)
        with at(c.x, c.y, 0):
            cyl((0, 0, (UP - .35) / 2), .3, UP - .35, "navy", 8, bev=.04)
            col_cyl((0, 0, 2), .32, 4)


# ---------------------------------------------------------------- concourse
def clip(a0, a1, cut):
    """Pieces of a0..a1 outside the spans in cut (each lo, hi in degrees; -10..10 style spans wrap)."""
    out = [(a0, a1)]
    for lo, hi in cut:
        for sh in (-360, 0, 360):
            l, h = lo + sh, hi + sh; nxt = []
            for x, y in out:
                if h <= x or l >= y: nxt.append((x, y)); continue
                if x < l: nxt.append((x, l))
                if h < y: nxt.append((h, y))
            out = nxt
    return [x for x in out if x[1] - x[0] > .05]


def concourse():
    group("Concourse")
    # floor: terrazzo with a mint inlay by the glass and a cyan walkway line by the shops
    arcband(SHOP_OUT, GLASS_R, Z0, FL, 0, 360, "terrazzo", sides="t", step=3)
    arcband(35.6, 35.8, FL, FL + .004, 0, 360, "mint", sides="t", step=3)
    arcband(28.1, 28.2, FL, FL + .004, 0, 360, "salmon", sides="t", step=3)
    # back wall of the shop ring, facing the glass: padded bays between ribs, a cove, upper band
    bays = [b for k in range(48) for b in clip(7.5 * k, 7.5 * (k + 1), ((-HERO, HERO), CONC_WING) + CORRIDORS)]
    for k, (a0, a1) in enumerate(bays):
        mid = (a0 + a1) / 2
        w = (Pv(SHOP_OUT, a1) - Pv(SHOP_OUT, a0)).length
        with atp(SHOP_OUT, mid, FL, out=True):
            box((0, .05, (CEIL - FL) / 2), (w + .02, .1, CEIL - FL), "cream", 0)
            bay_base(w - .3)
            n = 1
            for i in range(n):
                x = -w / 2 + .2 + (w - .4) * (i + .5) / n
                pillow((x, .13, 1.05), ((w - .4) / n - .05, .9, .12), "teal", .025, 1, 1, rx=-pi / 2, mat=P, r=.06)
                pillow((x, .13, 2.0), ((w - .4) / n - .05, .8, .12), "teal", .025, 1, 1, rx=-pi / 2, mat=P, r=.06)
            box((0, .12, 2.6), (w - .3, .06, .3), "wall2", .01)
            decal(("bandA", "bandB", "bandC")[k % 3], (0, .152, 2.6), w - .6, .05)
            extrude([(0, 2.9), (.2, 2.9), (.36, 3.05), (.42, 3.3), (.42, 3.4), (0, 3.4)], -w / 2, w / 2, "wall2", caps=False)
            glow("warm", (0, .25, 2.89), (w - .2, .06, .02))
            # upper band: clerestory glass into the upper units every other bay, a cyan strip
            if k % 2 == 0 and w > 1.5:
                emit(GLASS, [(-w / 2 + .3, -.02, 4.6), (w / 2 - .3, -.02, 4.6), (w / 2 - .3, -.02, 7.2), (-w / 2 + .3, -.02, 7.2)], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
                box((0, .05, 4.55), (w - .5, .14, .1), "navy", .01); box((0, .05, 7.25), (w - .5, .14, .1), "navy", .01)
            glow("cyan", (0, .11, CEIL - FL - .6), (w, .02, .05))
            # bench against the wall
            if k % 4 == 1 and w > 2.6:
                box((0, .55, .22), (2.2, .5, .44), "navy", .02); box((0, .55, .47), (2.3, .56, .06), "walnut", .01, WOOD)
                col_box((0, .55, .25), (2.3, .6, .5))
        with atp(SHOP_OUT, a1, FL, out=True):
            box((0, .2, (CEIL - FL) / 2), (.28, .4, CEIL - FL), "navy", .03)
            box((0, .42, (CEIL - FL) / 2), (.1, .04, CEIL - FL - .4), "rib_dk", .01)
        col_arc(SHOP_OUT - .2, SHOP_OUT + .45, FL, CEIL, a0, a1)
    # glass wall: faceted every 7.5 degrees, navy mullions, kick and transom, doors at the 11 gates
    for k, (a0, a1) in enumerate(b for k in range(48) for b in clip(7.5 * k, 7.5 * (k + 1), ((-HERO, HERO),))):
        mid = (a0 + a1) / 2
        p0, p1 = Pv(GLASS_R, a0), Pv(GLASS_R, a1)
        rail = abs(mid - RAIL_A) < RAIL_GAP + 3.75
        if rail and k % 1 == 0:
            # the train's opening: a portal, glazed only above the canopies
            glass_rect(p0, p1, CEIL - .3, CEIL)
            continue
        gate0 = abs(a0 / 30 - round(a0 / 30)) < 1e-6 and 0 < round(a0 / 30) < 12
        gate1 = abs(a1 / 30 - round(a1 / 30)) < 1e-6 and 0 < round(a1 / 30) < 12
        L = (p1 - p0).length; t = 1.75 / L
        lo0, lo1 = p0, p1
        if gate0: lo0 = p0.lerp(p1, t)
        if gate1: lo1 = p1.lerp(p0, t)
        glass_rect(lo0, lo1, FL + .35, 3.3)
        glass_rect(p0, p1, 3.3, CEIL)
        d = p1 - p0; rz = math.atan2(d.y, d.x)
        c = (lo0 + lo1) / 2
        with at(c.x, c.y, FL, rz=rz):
            Lw = (lo1 - lo0).length
            box((0, 0, .17), (Lw, .3, .34), "navy", .02)
            glow("soft", (0, .16, .3), (Lw - .2, .012, .02))
        c = (p0 + p1) / 2
        with at(c.x, c.y, 3.3, rz=rz): box((0, 0, 0), (L, .22, .16), "navy", .02)
        with at(c.x, c.y, CEIL, rz=rz): box((0, 0, 0), (L + .1, .5, .3), "cream", .02)
        with at(p1.x, p1.y, FL, rz=rz): box((0, 0, (CEIL - FL) / 2), (.18, .32, CEIL - FL), "navy", .02)
        COL.setdefault("Concourse", [])
        with at(((lo0 + lo1) / 2).x, ((lo0 + lo1) / 2).y, 0, rz=rz): col_box((0, 0, 4.5), ((lo1 - lo0).length, .3, 9))
    # cove light along the top of the glass, inside
    arcband(GLASS_R - .3, GLASS_R - .3, CEIL - .28, CEIL - .2, HERO, 360 - HERO, glowc="cyan", sides="i", step=7.5)
    # gates: frame, number, departures post, a lit line on the floor out to the door
    for g in range(1, 12):
        a = 30.0 * g
        with atp(GLASS_R - .2, a, FL):
            for s in (-1, 1): box((s * 1.85, 0, 1.6), (.3, .5, 3.2), "navy", .04)
            box((0, 0, 3.25), (4.0, .5, .5), "navy", .04)
            glow("cyan", (0, .26, 3.08), (3.3, .02, .06))
            with at(0, .27, 3.27): decal("gate%d" % g, (0, 0, 0), .42, .42); decal("bandB", (1.2, 0, 0), 1.3, .08); decal("bandB", (-1.2, 0, 0), 1.3, .08)
            glow("cyan", (0, 2.5, .002), (.12, 4.4, .004))
        with atp(GLASS_R - 2.4, a + 4.2, FL, rz=-.5): screen_post("departures", 1.1)
    # glass roof: panes between navy ribs and rings
    for a0, a1 in (b for k in range(48) for b in clip(7.5 * k, 7.5 * (k + 1), ((-HERO, HERO),))):
        v = [Pv(SHOP_OUT + .2, a0, CEIL), Pv(GLASS_R, a0, CEIL), Pv(GLASS_R, a1, CEIL), Pv(SHOP_OUT + .2, a1, CEIL)]
        emit(GLASS, [tuple(x) for x in v], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
        with atp((SHOP_OUT + GLASS_R) / 2, a1, CEIL - .1): box((0, 0, 0), (.16, GLASS_R - SHOP_OUT, .24), "navy", .02)
    for r in (31.5,):
        arcband(r - .1, r + .1, CEIL - .24, CEIL, HERO, 360 - HERO, "navy", sides="bio", step=7.5)
    # the café terrace: tables by the glass and by the wall, a palm island in each bay
    n = 0
    for bay in range(12):
        mid = 30 * bay + 15
        near_hero = lambda a: abs(((a + 180) % 360) - 180) < HERO + 1.5
        in_wing = lambda a: WING[0] - 1 <= a % 360 <= WING[1] + 1
        if mid in (165, 315):
            kiosk(mid)
        elif not near_hero(mid) and not in_wing(mid):
            with atp(31.6, mid, FL):
                planter(1.25, .55, ("salmon", "peach", "mint", "lilac")[bay % 4])
                palm(6.4 + (bay % 3) * .6, (.5, -.3 if bay % 2 else .3), bay)
        for r, da, seats in ((34.4, -4.5, 2), (34.4, 4.5, 2), (34.4, -9.5, 4), (34.4, 9.5, 4), (29.4, -7.5, 4), (29.4, 7.5, 4)):
            a = mid + da
            if near_hero(a) or in_wing(a) or (mid in (165, 315) and r < 32 and abs(da) < 8):
                continue
            with atp(r, a, FL):
                cafe_set(n, seats, "walnut" if n % 3 else "cream")
            COL.setdefault("Concourse", []);
            with atp(r, a, FL): col_cyl((0, 0, .45), .5, .9, 8)
            n += 1


def kiosk(a):
    """Coffee kiosk: walnut counter, cream body, pastel canopy, a menu screen."""
    with atp(31.4, a, FL):
        lathe([(0, 0), (1.3, 0), (1.3, 0), (1.3, 1.05)], 20, "cream", P)
        lathe([(1.38, 1.05), (1.38, 1.13), (1.38, 1.13), (0, 1.13)], 20, "walnut", WOOD)
        glow_ring("pink", 1.3, 1.38, 1.04, 20)
        box((0, 0, 1.5), (.5, .5, .8), "steel", .02)
        for k in range(4):
            th = pi / 4 + k * pi / 2
            with at(math.cos(th) * .26, math.sin(th) * .26, 1.75, rz=th - pi / 2): decal("menu", (0, .01, 0), .5, .25)
        tube([(0, 0, 1.13), (0, 0, 3.1)], .06, "navy", 8)
        lathe([(0, 3.2), (1.9, 2.95), (1.9, 2.95), (1.9, 3.05), (1.9, 3.05), (0, 3.3)], 20, "salmon" if a < 200 else "mint", P)
        glow_ring("warm", 0, 1.85, 2.94, 20)
        for k in range(6):
            th = 2 * pi * k / 6
            with at(math.cos(th) * 1.75, math.sin(th) * 1.75, 0, rz=th + pi / 2): stool("mustard" if k % 2 else "teal")
        col_cyl((0, 0, .6), 1.4, 1.2, 12)


# ---------------------------------------------------------------- Berth 0 hall
def hero_hall():
    group("Hero")
    # floor through the ring, out to the glass façade
    arcband(SHOP_IN, GLASS_R, Z0, FL, -HERO, HERO, "terrazzo", sides="t", step=2)
    for x in (-2.2, 2.2):
        box((x, -(SHOP_IN + GLASS_R) / 2 + 0.0, FL + .002), (.12, GLASS_R - SHOP_IN, .004), "salmon", 0)
    # boarding platform at the gallery level, joining both gallery ends, open at the gangway
    arcband(SHOP_IN, 21.0, UP - .35, UP, -HERO, HERO, "terrazzo", sides="tbo", step=2)
    arcband(SHOP_IN, SHOP_IN, UP - .35, UP, -HERO, HERO, "cream", sides="i", step=2)
    arcband(SHOP_IN - .01, SHOP_IN - .01, UP - .3, UP - .22, -HERO, HERO, glowc="cyan", sides="i", step=2)
    railing(SHOP_IN + .08, -HERO, HERO, UP)
    ga = math.degrees(math.asin(1.9 / 21.0))
    railing(20.92, -HERO, -ga, UP); railing(20.92, ga, HERO, UP)
    col_arc(SHOP_IN, 21.0, UP - .35, UP, -HERO, HERO)
    for a in (-6.0, 6.0):
        with atp(20.5, a, Z0):
            cyl((0, 0, (UP - .35 - Z0) / 2), .32, UP - .35 - Z0, "navy", 8, bev=.04)
            col_cyl((0, 0, 2), .35, 4)
    # gantry over the gangway mouth with the berth sign, facing the atrium
    with atp(21.1, 0, UP):
        for s in (-1, 1): box((s * 2.4, 0, 1.6), (.3, .3, 3.2), "navy", .03)
        box((0, 0, 3.35), (5.2, .4, .3), "navy", .03)
        with at(0, .21, 3.95): lcars_sign("sign_berth0", 4.8, .6)
        glow("amber", (0, .21, 3.18), (4.4, .02, .06))
    # departures boards on the hall's side pillars
    for s in (-1, 1):
        with atp(28.0, s * (HERO - .9), FL + 2.6, rz=s * -pi / 2): screen_on("departures", (0, 0, 0), 2.4, 1.2)
    # tall glass sides above the low roofs, a glazed façade to the pad with a portal for the gangway
    for s in (-1, 1):
        a = s * HERO
        for r0, r1, z0 in ((SHOP_IN, SHOP_OUT + .2, CEIL + .6), (SHOP_OUT + .2, GLASS_R, CEIL)):
            glass_rect(Pv(r0, a), Pv(r1, a), z0, HERO_TOP)
        for r in (SHOP_IN, 22.0, SHOP_OUT + .2, 32.0, GLASS_R):
            with atp(r, a, 0): box((0, 0, (CEIL + HERO_TOP) / 2), (.22, .3, HERO_TOP - CEIL), "navy", .02)
    pL, pR = Pv(GLASS_R, -HERO), Pv(GLASS_R, HERO)
    y = pL.y
    gx, gz0, gz1 = 2.3, 11.3, 15.3
    for x0, x1, z0, z1 in ((pL.x, -gx, FL, HERO_TOP), (gx, pR.x, FL, HERO_TOP), (-gx, gx, FL, gz0), (-gx, gx, gz1, HERO_TOP)):
        glass_rect((x0, y), (x1, y), z0, z1)
    for x in (pL.x, -4.2, -gx, gx, 4.2, pR.x):
        box((x, y, (FL + HERO_TOP) / 2), (.22, .34, HERO_TOP - FL), "navy", .02)
    for z in (FL + .17, 3.3, 7.0, HERO_TOP):
        box((0, y, z), (pR.x - pL.x, .3, .3 if z > FL + .2 else .34), "navy", .02)
    box((0, y + .05, (gz0 + gz1) / 2), (2 * gx + .3, .5, gz1 - gz0 + .3), "navy", .03) if False else None
    for z in (gz0, gz1):
        box((0, y, z), (2 * gx, .5, .3), "navy", .03)
    with at(0, y + .26, gz1 + .6): decal("bandB", (0, 0, 0), 4.2, .12)
    with at(0, 0, 0): col_box((0, y, 1.6), (pR.x - pL.x, .3, 3.2))
    # roof of the hall: glass between navy ribs
    for k in range(10):
        a0, a1 = -HERO + 2 * k, -HERO + 2 * (k + 1)
        fr = lambda a: -y / math.cos(D(a))
        v = [Pv(SHOP_IN, a0, HERO_TOP), Pv(fr(a0), a0, HERO_TOP), Pv(fr(a1), a1, HERO_TOP), Pv(SHOP_IN, a1, HERO_TOP)]
        emit(GLASS, [tuple(x) for x in v], [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
    for r in (SHOP_IN, 22.0, SHOP_OUT + .2, 32.0, GLASS_R - .15):
        arcband(r - .12, r + .12, HERO_TOP - .3, HERO_TOP, -HERO, HERO, "navy", sides="bio", step=2)
    arcband(SHOP_IN - .3, SHOP_IN, HERO_TOP - .3, HERO_TOP + .3, -HERO, HERO, "cream", sides="ib", step=2)
    arcband(SHOP_IN - .31, SHOP_IN - .31, HERO_TOP - .25, HERO_TOP - .18, -HERO, HERO, glowc="amber", sides="i", step=2)
    # palms in the hall, framing the ship
    for a, r, h in ((-6.5, 30.5, 8.6), (6.5, 30.5, 9.4), (-7.2, 34.6, 7.2), (7.2, 34.6, 7.8)):
        with atp(r, a, FL):
            planter(1.1, .6, "salmon" if a < 0 else "peach")
            palm(h, (.4 if a < 0 else -.4, .5), int(r * 10 + a))


# ---------------------------------------------------------------- control tower
def tower():
    group("Tower")
    a, r, rs = TOWER
    with atp(r, a, 0):
        cyl((0, 0, (CEIL + .6 + 21.0) / 2), rs, 21.0 - CEIL - .6, "cream", 16, P)
        for k in range(8):
            th = 2 * pi * k / 8
            with at(math.cos(th) * rs, math.sin(th) * rs, (CEIL + .6 + 21.0) / 2, rz=th + pi / 2):
                box((0, .03, 0), (.32, .14, 21.0 - CEIL - .6), "navy", .03)
        for z, c in ((13.0, "pink"), (17.0, "cyan")):
            lathe([(rs + .02, z), (rs + .1, z), (rs + .1, z), (rs + .1, z + .3), (rs + .1, z + .3), (rs + .02, z + .3)], 20, "navy", P)
            glow_ring(c, rs + .1, rs + .14, z + .15, 20) if False else None
            for k in range(20):
                th = 2 * pi * k / 20
                glow(c, (math.cos(th) * (rs + .11), math.sin(th) * (rs + .11), z + .15), (.06, .76, .12), rz=th)
        cyl((0, 0, 21.15), 4.4, .3, "navy", 16, P, bev=.06)
        for k in range(16):
            th0, th1 = 2 * pi * k / 16, 2 * pi * (k + 1) / 16
            v = [(math.cos(th0) * 4.3, math.sin(th0) * 4.3, 21.35), (math.cos(th1) * 4.3, math.sin(th1) * 4.3, 21.35),
                 (math.cos(th1) * 4.95, math.sin(th1) * 4.95, 24.6), (math.cos(th0) * 4.95, math.sin(th0) * 4.95, 24.6)]
            emit(GLASS, v, [(0, 1, 2, 3)], uvs=[[(0, 0), (1, 0), (1, 1), (0, 1)]], shade=False)
            tube([(math.cos(th0) * 4.3, math.sin(th0) * 4.3, 21.35), (math.cos(th0) * 4.95, math.sin(th0) * 4.95, 24.6)], .06, "navy", 5)
        cyl((0, 0, 24.75), 5.1, .3, "cream", 16, P, bev=.06)
        for k in range(8):
            th = 2 * pi * k / 8
            with at(math.cos(th) * 5.1, math.sin(th) * 5.1, 24.75, rz=th - pi / 2): decal(("bandA", "bandC")[k % 2], (0, .01, 0), 3.4, .16)
        lathe([(5.0, 24.9), (2.0, 25.8), (2.0, 25.8), (0, 25.9)], 16, "navy", P)
        cyl((0, 0, 27.0), .08, 2.4, "steel_lt", 6, GLOSS)
        glow("amber", (0, 0, 28.3), (.35, .35, .35))
        cyl((0, 0, 21.6), 3.6, .1, "graphite", 16)
        for k in range(4):
            th = 2 * pi * k / 4
            with at(math.cos(th) * 3.2, math.sin(th) * 3.2, 21.7, rz=th + pi / 2): console(1.6, ("tactical", "departures", "chart", "directory")[k], "keysA", 1.6)


def _det(f):
    def w(*a, **k):
        with detail(): return f(*a, **k)
    w.__name__ = f.__name__
    return w


# furniture, props, plants and small screens go to the near-only detail meshes
for _n in ("cafe_set", "cafe_chair", "stool", "bottle", "props", "upper_props", "pendant", "vines", "plant", "shelf_unit", "crate", "screen_post"):
    globals()[_n] = _det(globals()[_n])


# ---------------------------------------------------------------- build
def build_all():
    G.clear(); COL.clear()
    lounge(); atrium(); shop_ring(); station_deck(); concourse(); hero_hall(); tower()


# export names: the ship's material names become the promenade's
EXPORT_NAMES = {"SI_Paint": "PR_Paint", "SI_Gloss": "PR_Gloss", "SI_Detail": "PR_Detail", "SI_Screen": "PR_Screen",
                "TNG_Glass": "PR_Glass", "TNG_Wood_Walnut": "PR_Wood"}
PR_MATDEF = {"PR_Paint": ("PromenadePalette", .6, 0), "PR_Gloss": ("PromenadePalette", .25, .4), "PR_Detail": ("PromenadeDetail", .6, 0), "PR_Screen": ("PromenadeSigns", .4, 0)}


def export_mat(name):
    name = EXPORT_NAMES.get(name, name)
    m = bpy.data.materials.get(name)
    if m:
        for t in m.node_tree.nodes:
            if t.type == "TEX_IMAGE" and t.image is None:
                bpy.data.materials.remove(m); m = None; break
    if m:
        return m
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    if name in PR_MATDEF:
        f, ro, me = PR_MATDEF[name]
        img = bpy.data.images.get(f) or bpy.data.images.load(os.path.join(TEX, f + ".png")); img.name = f
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = img; nt.links.new(t.outputs[0], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = ro; b.inputs["Metallic"].default_value = me
        if name == "PR_Screen":
            nt.links.new(t.outputs[0], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = 1.0
    elif name == "PR_Glass":
        b.inputs["Base Color"].default_value = (.2, .58, .82, 1); b.inputs["Alpha"].default_value = .22
    elif name == "PR_Wood":
        b.inputs["Base Color"].default_value = (.46, .28, .16, 1)
    return m


def finalize():
    """As the ship builder's finalize, into collection PROM_V2 under PromenadeInterior."""
    if not DIRS: _dirs()
    old = bpy.data.collections.get("PROM_V2")
    if old:
        for o in list(old.objects): bpy.data.objects.remove(o, do_unlink=True)
        bpy.data.collections.remove(old)
    for m in list(bpy.data.meshes):
        if m.users == 0: bpy.data.meshes.remove(m)
    col = bpy.data.collections.new("PROM_V2"); bpy.context.scene.collection.children.link(col)
    root = bpy.data.objects.new("PromenadeInterior", None); col.objects.link(root)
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
            name = f"VIS_{g}_{EXPORT_NAMES.get(mat, mat)}"
            me = bpy.data.meshes.new(name); me.from_pydata([tuple(v) for v in V], [], F)
            uvl = me.uv_layers.new(name="UVMap"); ca = me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
            me.polygons.foreach_set("use_smooth", SM)
            uvl.data.foreach_set("uv", [c for fu in UVS for p in fu for c in p]); me.update()
            vn = [v.normal.copy() for v in me.vertices]; cache = {}; buf = []
            for p in me.polygons:
                fn = p.normal.copy(); ctr = p.center.copy()
                for li in p.loop_indices:
                    if not CO[p.index] or mat in (GLASS, SCR): buf += (1, 1, 1, 1); continue
                    vi = me.loops[li].vertex_index; v = V[vi]; n = vn[vi] if SM[p.index] else fn
                    o = v + (ctr - v) * .06 + n * .012
                    key = (round(o.x, 2), round(o.y, 2), round(o.z, 2), round(n.x, 1), round(n.y, 1), round(n.z, 1))
                    c = cache.get(key)
                    if c is None: c = cache[key] = shade(bvh, AG, o, n)
                    buf += (c[0], c[1], c[2], 1)
            ca.data.foreach_set("color", buf); me.color_attributes.active_color = ca; me.color_attributes.render_color_index = 0
            ob = bpy.data.objects.new(name, me); col.objects.link(ob); ob.parent = root
            me.materials.append(export_mat(mat)); stats[name] = sum(len(p.vertices) - 2 for p in me.polygons)
    for g in sorted(COL):
        V, F = [], []
        for vs, fs in COL[g]: k = len(V); V += [tuple(v) for v in vs]; F += [tuple(i + k for i in f) for f in fs]
        me = bpy.data.meshes.new(f"COL_{g}"); me.from_pydata(V, [], F)
        ob = bpy.data.objects.new(f"COL_Prom{g}-colonly", me); col.objects.link(ob); ob.parent = root; ob.hide_render = True; ob.display_type = "WIRE"
        ob.hide_set(True)
        stats[ob.name] = sum(len(p.vertices) - 2 for p in me.polygons)
    return stats


def kit_context():
    """Preview only: show the kit's LOD0 next to the interior, hide its other tiers and collision."""
    for o in bpy.context.scene.objects:
        if o.users_collection and o.users_collection[0].name in ("PROM_V2", "Blockout"):
            continue
        h = o.name.endswith(("LOD1", "LOD2")) or o.name.startswith("COL_")
        o.hide_set(h); o.hide_render = h


def run(do_separate=True):
    import time
    t = time.time()
    build_all()
    for g in G: G[g] = [(m, list(v), [tuple(q) for q in f], list(u), a, b) for m, v, f, u, a, b in G[g]]
    sep = separate() if do_separate else None
    stats = finalize()
    kit_context()
    print("separate:", sep, "time %.1fs" % (time.time() - t))
    return stats


def export(path):
    import contextlib, io
    col = bpy.data.collections["PROM_V2"]; bpy.ops.object.select_all(action="DESELECT")
    for o in col.objects:
        o.hide_set(False); o.hide_render = False; o.select_set(True)
        for sl in o.material_slots: sl.link = "DATA"
    with contextlib.redirect_stdout(io.StringIO()):
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_yup=True, export_vertex_color="ACTIVE", export_animations=False)
    for o in col.objects:
        if o.name.startswith("COL_"): o.hide_render = True; o.hide_set(True)
