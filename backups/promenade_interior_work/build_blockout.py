"""
Blockout of the enclosed promenade: a two-storey lounge in the middle (bar below, balcony above),
an open atrium ring round it, a two-level ring of shops, then a glass-walled outer concourse that
looks out over the 12 pads. Run inside Blender with promenade_kit.blend open; it adds a "Blockout"
collection, hides the kit's freestanding buildings and saves as promenade_interior_blockout.blend
(the kit file itself is never written).

Authored in polar Godot hub terms: angle a from +Z (hero pad, a = 0) turning towards +X, radius r,
height y above the deck. Blender position = (r sin a, -r cos a, y).
"""

import math
import os

import bpy
import bmesh
from mathutils import Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)) if "__file__" in dir() else
                   "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port/backups/promenade_interior_work",
                   "promenade_interior_blockout.blend")
D = math.radians
Y0 = 0.28            # deck
UP = 4.2             # gallery / terrace / platform level (DECK_TOP2)
ROOF = 9.0           # shop ring roof
GLASS_R = 37.0       # outer glass wall

# Rings (m)
LOUNGE_R = 10.0
SHOP_IN, SHOP_OUT = 17.0, 27.0
GALLERY_W = 2.6      # upper walkway in front of the upper shops

# Corridors through the shop ring (centre angle, half width in degrees)
CORRIDORS = {"hero": (0, 10), "east": (80, 18), "south": (180, 8), "west": (270, 8)}
SHOPS = [  # (name, a0, a1, colour) ground floor units; upper floor follows the same split
    ("Repair", 10, 38, (.95, .62, .18)), ("Clinic", 38, 62, (.55, .85, .80)),
    ("Outfitter", 98, 136, (.22, .45, .88)), ("Records", 136, 172, (.70, .40, .85)),
    ("Provisions", 188, 226, (.35, .72, .40)), ("Noodles", 226, 262, (.92, .36, .30)),
    ("Arcade", 278, 316, (.95, .40, .70)), ("Tailor", 316, 350, (.85, .78, .40)),
]

col = bpy.data.collections.get("Blockout")
if col:
    for o in list(col.objects):
        bpy.data.objects.remove(o, do_unlink=True)
else:
    col = bpy.data.collections.new("Blockout")
    bpy.context.scene.collection.children.link(col)

_mats = {}


def mat(name, rgb, alpha=1.0, glow=0.0):
    key = "BO_" + name
    m = bpy.data.materials.get(key) or bpy.data.materials.new(key)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = .55
    if glow:
        b.inputs["Emission Color"].default_value = (*rgb, 1)
        b.inputs["Emission Strength"].default_value = glow
    if alpha < 1:
        b.inputs["Alpha"].default_value = alpha
        try:
            m.surface_render_method = "BLENDED"
        except Exception:
            m.blend_method = "BLEND"
    m.diffuse_color = (*rgb, alpha)
    return m


M = {
    "floor": mat("floor", (.86, .84, .80)), "wall": mat("wall", (.90, .88, .83)),
    "slate": mat("slate", (.18, .22, .30)), "trim": mat("trim", (.14, .32, .68)),
    "glass": mat("glass", (.55, .80, .95), .22), "mullion": mat("mullion", (.30, .33, .40)),
    "lounge": mat("lounge", (.42, .16, .34)), "bar": mat("bar", (.80, .52, .22)),
    "barglow": mat("barglow", (1., .62, .20), glow=3), "pink": mat("pink", (.96, .40, .66), glow=2.5),
    "cyan": mat("cyan", (.28, .88, 1.), glow=2.5), "lawn": mat("lawn", (.22, .52, .26)),
    "water": mat("water", (.08, .55, .75)), "tower": mat("tower", (.92, .90, .84)),
}


def P(r, a, y):
    return Vector((r * math.sin(a), -r * math.cos(a), y))


def obj(name, bm, m):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    o.data.materials.append(m)
    col.objects.link(o)
    return o


def sector(name, m, r0, r1, y0, y1, a0, a1, step=4.0):
    """Annular slab between angles a0..a1 (degrees)."""
    a0, a1 = D(a0), D(a1)
    full = abs(a1 - a0) >= math.tau - 1e-6
    n = max(2, int(math.degrees(abs(a1 - a0)) / step))
    bm = bmesh.new()
    rows = []
    for i in range(n + (0 if full else 1)):
        a = a0 + (a1 - a0) * i / n
        rows.append([bm.verts.new(P(r, a, y)) for r, y in ((r0, y0), (r1, y0), (r1, y1), (r0, y1))])
    m_ = len(rows)
    for i in range(m_ if full else m_ - 1):
        A, B = rows[i], rows[(i + 1) % m_]
        for k in range(4):
            if r0 <= 0 and k in (3,):   # no inner face for a disc
                continue
            bm.faces.new((A[k], B[k], B[(k + 1) % 4], A[(k + 1) % 4]))
    if not full:
        bm.faces.new(rows[0][::-1])
        bm.faces.new(rows[-1])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return obj(name, bm, m)


def cone(name, m, r0, y0, r1, y1, step=6.0):
    bm = bmesh.new()
    n = int(360 / step)
    lo = [bm.verts.new(P(r0, D(i * step), y0)) for i in range(n)]
    hi = [bm.verts.new(P(r1, D(i * step), y1)) for i in range(n)]
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
    return obj(name, bm, m)


def box(name, m, r, a, y, size, rot=None):
    """size = (tangential, radial, height); centred at P(r, a, y + h/2)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    o = obj(name, bm, m)
    o.location = P(r, D(a), y + size[2] / 2)
    o.rotation_euler.z = D(a) if rot is None else rot
    return o


def cyl(name, m, r, a, y0, y1, rad, n=16):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=n, radius1=rad, radius2=rad, depth=y1 - y0)
    o = obj(name, bm, m)
    o.location = P(r, D(a), (y0 + y1) / 2)
    return o


def stair(name, r, a, length=8.6, width=2.2, flip=1):
    """Tangential flight from the deck up to UP, rising towards +tangent (or -tangent with flip=-1)."""
    bm = bmesh.new()
    L, W, H = length / 2, width / 2, UP - Y0
    pts = [(-L, -W, 0), (L, -W, 0), (L, W, 0), (-L, W, 0), (L, -W, H), (L, W, H)]
    v = [bm.verts.new(Vector((x * flip, y, z))) for x, y, z in pts]
    for f in ((0, 3, 2, 1), (0, 1, 4), (3, 5, 2), (1, 2, 5, 4), (0, 4, 5, 3)):
        bm.faces.new([v[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = obj(name, bm, M["slate"])
    o.location = P(r, D(a), Y0)
    o.rotation_euler.z = D(a)
    return o


def in_corridor(a, level):
    for key, (c, w) in CORRIDORS.items():
        if level == "up" and key not in ("hero", "east"):
            continue   # upper gallery bridges over the south and west corridors
        if abs((a - c + 180) % 360 - 180) < w:
            return True
    return False


# ---------------------------------------------------------------- lounge (centre, Quark's-like 2 storeys)
sector("Lounge_Floor", M["lounge"], 0, LOUNGE_R, Y0, Y0 + .35, 0, 360)
sector("Lounge_BarCounter", M["bar"], 3.2, 4.0, Y0 + .35, Y0 + 1.45, 20, 340)
sector("Lounge_BarTop", M["barglow"], 3.1, 4.1, Y0 + 1.45, Y0 + 1.55, 20, 340)
cyl("Lounge_BackBar", M["barglow"], 0, 0, Y0, ROOF - .4, 1.5, 12)
sector("Lounge_Balcony", M["lounge"], 6.4, LOUNGE_R, UP - .3, UP, 0, 360)
sector("Lounge_BalconyRail", M["glass"], 6.4, 6.5, UP, UP + 1.0, 0, 360)
sector("Lounge_Roof", M["slate"], 0, LOUNGE_R + .6, ROOF - .4, ROOF, 0, 360)
sector("Lounge_SignDrum", M["pink"], LOUNGE_R + .3, LOUNGE_R + .6, ROOF, ROOF + 1.6, 0, 360)
for i in range(8):
    cyl(f"Lounge_Col{i}", M["trim"], LOUNGE_R - .3, 22.5 + 45 * i, Y0, ROOF - .4, .35, 8)
for i in range(7):   # tables under the balcony and up on it
    a = 15 + 360 / 7 * i
    cyl(f"Lounge_Table{i}", M["slate"], 7.6, a, Y0 + .35, Y0 + 1.1, .6, 10)
    cyl(f"Lounge_TableUp{i}", M["slate"], 8.4, a + 25, UP, UP + .8, .55, 10)
o = stair("Lounge_Stair", LOUNGE_R - 1.9, 180, length=7.4, width=1.8)   # bar floor up to the balcony
o.location.z = Y0 + .35
sector("Lounge_StairWell", M["glass"], 7.6, 7.7, UP, UP + 1.0, 157, 203)
for a in (135, 315):  # bridges from the shop gallery to the lounge balcony
    box(f"Lounge_Bridge{a}", M["floor"], (LOUNGE_R + SHOP_IN) / 2 - .5, a, UP - .3, (2.4, SHOP_IN - LOUNGE_R + 1, .3))

# ---------------------------------------------------------------- atrium (open, double height)
for i, a in enumerate((25, 155, 205, 335)):
    box(f"Atrium_Planter{i}", M["slate"], 13.5, a, Y0, (3.2, 1.6, .6))
    box(f"Atrium_Lawn{i}", M["lawn"], 13.5, a, Y0 + .6, (3.0, 1.4, .05))
for i, a in enumerate((45, 225)):
    stair(f"Atrium_Stair{i}", 15.6, a, flip=1 if i == 0 else -1)
cone("Atrium_Skylight", M["glass"], SHOP_IN, ROOF, 4.0, ROOF + 6.0)
sector("Atrium_Crown", M["slate"], 0, 4.0, ROOF + 6.0, ROOF + 6.4, 0, 360)
for i in range(12):
    a = D(15 + 30 * i)
    p0, p1 = P(SHOP_IN, a, ROOF), P(4.0, a, ROOF + 6.0)
    bm = bmesh.new()
    d = (p1 - p0)
    t = Vector((math.cos(a), math.sin(a), 0)) * .12
    vs = [bm.verts.new(p) for p in (p0 - t, p0 + t, p1 + t, p1 - t)]
    bm.faces.new(vs)
    o = obj(f"Atrium_Rib{i}", bm, M["mullion"])
    o.modifiers.new("t", "SOLIDIFY").thickness = .25

# ---------------------------------------------------------------- shop ring, two levels
for name, a0, a1, c in SHOPS:
    sm = mat("shop_" + name, c)
    sg = mat("sign_" + name, c, glow=2.0)
    sector(f"Shop_{name}_Block", M["wall"], SHOP_IN + 1.2, SHOP_OUT, Y0, UP - .3, a0 + .4, a1 - .4)
    sector(f"Shop_{name}_Front", sm, SHOP_IN + .9, SHOP_IN + 1.2, Y0, UP - .3, a0 + .4, a1 - .4)
    sector(f"Shop_{name}_Window", M["glass"], SHOP_IN + .8, SHOP_IN + .9, Y0 + .3, UP - 1.0, a0 + 2.5, a1 - 2.5)
    sector(f"Shop_{name}_Sign", sg, SHOP_IN + .6, SHOP_IN + .8, UP - 1.0, UP - .45, a0 + 4, a1 - 4)
    sector(f"Shop_{name}_Awning", sm, SHOP_IN - .4, SHOP_IN + .9, UP - 1.15, UP - 1.0, a0 + 1, a1 - 1)
    # upper floor: the gallery walkway runs in front
    sector(f"Shop_{name}_Upper", M["wall"], SHOP_IN + GALLERY_W + .3, SHOP_OUT, UP, ROOF - .4, a0 + .4, a1 - .4)
    sector(f"Shop_{name}_UpperFront", sm, SHOP_IN + GALLERY_W, SHOP_IN + GALLERY_W + .3, UP, ROOF - .4, a0 + .4, a1 - .4)
    sector(f"Shop_{name}_UpperSign", sg, SHOP_IN + GALLERY_W - .2, SHOP_IN + GALLERY_W, ROOF - 1.6, ROOF - 1.0, a0 + 5, a1 - 5)
for k, (a0, a1) in enumerate(((-10, 10), (62, 98))):
    pass
# gallery floor and its glass railing: everywhere except the hero hall and the station wing
segs, a = [], 0
for a in range(0, 360, 2):
    if not in_corridor(a + 1, "up"):
        segs.append(a)
runs, start = [], None
for a in range(0, 362, 2):
    on = a in segs
    if on and start is None:
        start = a
    if not on and start is not None:
        runs.append((start, a))
        start = None
for i, (a0, a1) in enumerate(runs):
    sector(f"Gallery_Floor{i}", M["floor"], SHOP_IN, SHOP_OUT, UP - .3, UP, a0, a1)
    sector(f"Gallery_Rail{i}", M["glass"], SHOP_IN, SHOP_IN + .1, UP, UP + 1.05, a0, a1)
    sector(f"Gallery_RailTop{i}", M["trim"], SHOP_IN - .05, SHOP_IN + .15, UP + 1.05, UP + 1.15, a0, a1)
sector("Shop_Roof", M["slate"], SHOP_IN, SHOP_OUT + .2, ROOF - .4, ROOF, 12, 348)
# the outer concourse is roofed in glass, so it reads as a galleria from inside and from a landing ship
sector("Outer_RoofGlass", M["glass"], SHOP_OUT + .2, GLASS_R + .5, ROOF - .4, ROOF - .3, 12, 348)
for i in range(24):
    a = 15 * i + 7.5
    if abs((a + 180) % 360 - 180) < 13:
        continue
    box(f"Outer_RoofRib{i}", M["mullion"], (SHOP_OUT + GLASS_R) / 2 + .2, a, ROOF - .7, (.25, GLASS_R - SHOP_OUT + .6, .4))

# ---------------------------------------------------------------- hero hall: tall glass boarding hall to Pad 0
sector("Hero_Floor", M["floor"], SHOP_IN, 21.0, UP - .3, UP, -10, 10)   # meets the gangway at r 20.8
sector("Hero_Roof", M["slate"], SHOP_IN, GLASS_R + .5, ROOF + 6.6, ROOF + 7.0, -12, 12)
for s in (-1, 1):
    sector(f"Hero_Wall{s}", M["glass"], SHOP_IN, GLASS_R, ROOF - .4, ROOF + 6.6, 12 * s - .2 * s, 12 * s)
sector("Hero_Glass", M["glass"], GLASS_R - .1, GLASS_R, ROOF - .4, ROOF + 6.6, -12, 12)
sector("Hero_Sign", M["cyan"], SHOP_IN - .2, SHOP_IN, ROOF + 4.6, ROOF + 5.6, -8, 8)

# ---------------------------------------------------------------- repair control tower (landmark)
cyl("Tower_Shaft", M["tower"], 23.5, 24, Y0, 21.0, 3.0, 16)
cyl("Tower_Cab", M["glass"], 23.5, 24, 21.0, 24.5, 5.0, 16)
cyl("Tower_CabFloor", M["slate"], 23.5, 24, 20.6, 21.0, 5.2, 16)
cyl("Tower_Cap", M["trim"], 23.5, 24, 24.5, 25.2, 5.4, 16)
cyl("Tower_Beacon", M["barglow"], 23.5, 24, 25.2, 27.0, .3, 8)

# ---------------------------------------------------------------- outer concourse and glass wall
sector("Outer_Glass", M["glass"], GLASS_R - .1, GLASS_R, Y0, ROOF - .4, 12, 348)
for i in range(48):
    a = 7.5 * i + 3.75
    if abs((a + 180) % 360 - 180) < 12:
        continue
    box(f"Outer_Mullion{i}", M["mullion"], GLASS_R - .05, a, Y0, (.25, .3, ROOF - .4 - Y0))
for i in range(12):   # jetway doors at each bridge, lit portal
    a = 30 * i
    if i == 0:
        continue
    for s in (-1, 1):   # door frame: two posts and a lit header, the doorway itself stays open
        box(f"Gate_Post{i}_{s}", M["slate"], GLASS_R - .3, a + s * 3.4, Y0, (.6, .6, 3.6))
    box(f"Gate_Header{i}", M["slate"], GLASS_R - .3, a, Y0 + 3.1, (4.4, .6, .6))
    box(f"Gate_Light{i}", M["cyan"], GLASS_R - .65, a, Y0 + 3.2, (3.6, .1, .3))
    box(f"Gate_Number{i}", M["barglow"], GLASS_R - .65, a + 4.6, Y0 + 2.2, (.9, .1, .9))
for i in range(12):
    cyl(f"Outer_Col{i}", M["wall"], SHOP_OUT + .6, 15 + 30 * i, Y0, ROOF - .4, .45, 10)

# ---------------------------------------------------------------- indoor floor (replaces the road look)
# One terrazzo floor over the old boulevard, kerbs, crossings and spin bands. A thin inlay ring per
# level keeps the floor from reading as one flat sheet; spin direction can come back as inlay later.
sector("Floor_Terrazzo", mat("terrazzo", (.88, .86, .82)), 0, GLASS_R, Y0, Y0 + .14, 0, 360, step=3)
for r in (LOUNGE_R + 1.2, SHOP_IN - .9, SHOP_OUT + 1.0):
    sector(f"Floor_Inlay{r:.0f}", M["trim"], r - .12, r + .12, Y0 + .14, Y0 + .15, 0, 360, step=3)
FLOOR = Y0 + .14

# ---------------------------------------------------------------- café terrace along the glass
# Public seating in every outer bay, round the concourse column, leaving the gate axis and a walking
# lane clear. Skips the hero hall and the station wing.
TABLE_TOPS = [mat("table_" + k, c) for k, c in (("teal", (.25, .62, .62)), ("coral", (.92, .50, .40)), ("cream", (.92, .88, .76)))]
CHAIR = mat("chair", (.30, .34, .44))
PENDANT = mat("pendant", (1., .82, .55), glow=4)


def table_set(name, r, a, k, seats=4):
    c = P(r, D(a), FLOOR)
    t = cyl(name + "_Stem", M["slate"], r, a, FLOOR, FLOOR + .72, .07, 6)
    top = cyl(name + "_Top", TABLE_TOPS[k % 3], r, a, FLOOR + .72, FLOOR + .76, .5, 14)
    for s in range(seats):
        ang = D(a) + math.tau * s / seats + math.pi / 4
        p = c + Vector((math.cos(ang), math.sin(ang), 0)) * .85
        bm = bmesh.new()
        for (cx, cy, cz, sx, sy, sz) in ((0, 0, .22, .44, .44, .44), (.2, 0, .7, .06, .44, .55)):
            g = bmesh.ops.create_cube(bm, size=1)["verts"]
            for v in g:
                v.co = Vector((v.co.x * sx + cx, v.co.y * sy + cy, v.co.z * sz + cz))
        o = obj(f"{name}_Chair{s}", bm, CHAIR)
        o.location = p
        o.rotation_euler.z = ang   # back faces away from the table
    # pendant lamp hung from the glass roof over each table
    cyl(name + "_Cord", M["mullion"], r, a, FLOOR + 3.4, ROOF - .7, .02, 4)
    cyl(name + "_Lamp", PENDANT, r, a, FLOOR + 3.0, FLOOR + 3.4, .38, 10)


n = 0
for bay in range(12):
    mid = 30 * bay + 15
    if abs((mid + 180) % 360 - 180) < 20 or 62 <= mid <= 98:
        continue
    for r, da in ((31.0, -5.5), (31.0, 5.5), (34.4, -8.0), (34.4, 0.0), (34.4, 8.0)):
        table_set(f"Cafe{bay}_{n}", r, mid + da, n, seats=2 if r > 34 and da else 4)
        n += 1
    # low planter ring round the column, doubles as bench seating
    sector(f"Cafe{bay}_Bench", M["slate"], SHOP_OUT + .1, SHOP_OUT + 1.3, FLOOR, FLOOR + .45, mid - 4, mid + 4)
    sector(f"Cafe{bay}_Green", M["lawn"], SHOP_OUT + .2, SHOP_OUT + .7, FLOOR + .45, FLOOR + .9, mid - 3.5, mid + 3.5)
for i, a in enumerate((165, 315)):   # coffee kiosks, so the terrace has somewhere to buy from
    box(f"Kiosk{i}_Counter", mat("kiosk", (.55, .32, .22)), 29.4, a, FLOOR, (3.4, 1.6, 1.1))
    box(f"Kiosk{i}_Top", M["barglow"], 29.4, a, FLOOR + 1.1, (3.6, 1.8, .08))
    box(f"Kiosk{i}_Canopy", M["trim"], 29.4, a, FLOOR + 2.6, (3.8, 2.0, .12))
    for s in (-1, 1):
        box(f"Kiosk{i}_Post{s}", M["slate"], 29.4, a + s * 3.3, FLOOR, (.12, .12, 2.6))

# hide the kit's freestanding buildings; pads, bridges, plaza, station, gate and gangway stay as context
HIDE = ("Provisions", "Outfitter", "Lounge", "RepairTower", "Arcade", "Fountain", "Planters", "Bazaar", "Parapet")
# the gate module's bollard rows along the old boulevard (x +-4.55, z 14.5..29.5 in hub space) go too:
# they are cut out of a copy of the gate mesh, the kit's own mesh is left alone
gate = bpy.data.objects.get("Gate__LOD0")
if gate:
    g2 = gate.copy()
    g2.data = gate.data.copy()
    g2.name = "Gate_NoBollards"
    col.objects.link(g2)
    bm = bmesh.new()
    bm.from_mesh(g2.data)
    mw = gate.matrix_world
    kill = [v for v in bm.verts if abs(abs((mw @ v.co).x) - 4.55) < .3 and 13.5 < -(mw @ v.co).y < 30.5
            and (mw @ v.co).z < Y0 + 1.1]
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    bm.to_mesh(g2.data)
    bm.free()
    print("bollard verts removed:", len(kill))
    HIDE = HIDE + ("Gate",)
for o in bpy.context.scene.objects:
    if o.users_collection and o.users_collection[0] is col:
        continue
    base = o.name.split("__")[0]
    hide = o.name.endswith(("LOD1", "LOD2")) or o.name.startswith("COL_") or base in HIDE
    o.hide_set(hide)
    o.hide_render = hide

bpy.ops.wm.save_as_mainfile(filepath=OUT)
print("saved", OUT, len(col.objects), "blockout objects")
