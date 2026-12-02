"""
Build the promenade as a StationSpec-driven kit of parts (see docs/station_spec.md) and export:
  - assets/models/promenade_kit.blend
  - assets/models/promenade_kit.glb

Every layout number comes from SPEC, using the spec's field names and defaults. Nothing here reads
or changes promenade_hub_gen.gd.

Coordinates: geometry is authored in Godot hub space (X spinward, Y up towards the axis, Z along the
spin axis with the hero pad at +Z, metres) and converted on the way in: Blender (x, y, z) = (gx, -gz, gy).
The glTF exporter turns that back into the same Godot numbers.

Material slots are named after PromenadeHubGen's material keys ("concrete", "trim", "sign_prov", ...),
so palette, faction_tint and signs are applied at runtime. Vertex colour: RGB = baked AO (as today),
A = grime mask (0 clean .. 1 worn), to be multiplied by StationSpec.grime.

Node naming:  <Module>__LOD0|LOD1|LOD2   visual tiers (lod_near_m / lod_far_m)
              COL_<name>-convcolonly     footprint collision, boxes and cylinders only
Pads and bridges share mesh data, so a generator can place any number of them from the spec.
"""

import logging
import math
import os
import random

import bpy
from mathutils import Matrix, Vector, noise

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
OUT_BLEND = os.path.join(PROJECT_DIR, "assets/models/promenade_kit.blend")
OUT_GLB = os.path.join(PROJECT_DIR, "assets/models/promenade_kit.glb")
SCENE_NAME = "Promenade_Kit"

# StationSpec fields that shape this mesh (docs/station_spec.md sections 1, 3 and 7).
SPEC = {
    "seed": 42,
    "surface_kind": "CYLINDER",
    "radius_m": 3560.0,
    "pad_count": 12,  # BRIDGE_COUNT in promenade_hub_gen.gd: pad 0 is the hero pad
    "pad_dist_m": 70.0,
    "pad_radius_m": 15.0,
    "hero_pad_dist_m": 80.0,
    "hero_pad_radius_m": 26.0,
    "plaza_radius_m": 38.0,
    "bridge_count": 12,
    "deck_y_m": 0.28,
    "train_loop": True,
    "lod_near_m": 60.0,
    "lod_far_m": 400.0,
    # The hub is an indoor promenade (tools/build_promenade_interior_v2_blender.py, 2026-11-23): the kit then
    # keeps only the plaza deck, pads, bridges, the gangway and the rail platforms. False brings back the open
    # plaza with its freestanding buildings, road and parapet.
    "enclosed": True,
}
ENCLOSED_SKIP = ("Parapet", "Fountain", "Planters", "Provisions", "Outfitter", "Lounge", "RepairTower", "Gate", "Arcade", "Bazaar")

# Not in the spec yet: kept here so they are easy to promote to fields.
SKIRT_Y = -1.35        # skirt bottom, as in promenade_hub_gen.gd
BRIDGE_W = 5.6
DECK_TOP2 = 4.2        # terrace, skybridge and platform level above the deck
PIER_FOOT = -3.6       # terrain is dropped 1.8 m around the hub (station_heightmap.gd _hub_depression)
PAD_RIM = 0.45
SHIP_JET_Y = 21.60     # airlock height above deck, from promenade_hub_gen.gd

Y0 = SPEC["deck_y_m"]
PLAZA_R = SPEC["plaza_radius_m"]
TAU = math.tau

# Rail interface, taken from Netronaut's scripts/region/region_rail.gd so a ported RegionRail can join on.
RAIL = {
    "deck_w": 6.8, "deck_h": 1.5, "rail_half_gauge": 1.1, "max_grade": 0.045, "clear_m": 11.5,
    "train_w": 2.9, "train_lift": 0.45,   # car floor above the deck top
}
RAIL_PIVOT = (24.0, 8.7)      # a point on the centreline, between the Outfitter and Repair
RAIL_GAP = (65.31, 17.5)      # middle of the gap between pads 2 and 3 (75 deg, 67.6 m)
RAIL_X0, PLAT_X1, HOOK_X = 17.6, 52.0, 78.0   # buffer stop, platform end, hand-off
PLAT_EDGE = 1.65              # platform edge from the centreline
PLAT_OUT = 5.2
FLOOR_R = 3400.0              # SPEC radius minus the 160 m promenade terrain height

PREVIEW = {  # preview colours only; Godot supplies the real materials by slot name
    "plaza": (.80, .75, .66), "concrete": (.93, .90, .83), "pad": (.34, .38, .46), "pad_hero": (.30, .34, .42),
    "asphalt": (.22, .25, .32), "trim": (.14, .32, .68), "accent": (.88, .46, .16), "slate": (.18, .22, .34),
    "chrome": (.82, .86, .91), "gold": (.84, .66, .24), "soffit": (.36, .38, .44), "amber": (.92, .56, .16),
    "pink": (.96, .44, .66), "crimson": (.76, .20, .22), "water": (.08, .58, .76), "lawn": (.20, .54, .24),
    "fern": (.14, .46, .24), "upper_win": (.40, .50, .58), "shop_glass": (.25, .48, .56),
    "wall_tile_white": (.90, .87, .78), "wall_tile_pastel": (.86, .80, .70), "wall_tile_cream": (.85, .68, .54),
    "wall_civic_port": (.88, .86, .78), "wall_civic_bay": (.86, .82, .74), "wall_civic_sec": (.88, .80, .68),
    "shutter": (.66, .70, .76), "awning_prov": (.95, .70, .30), "awning_lounge": (.95, .55, .70),
    "floor_checker": (.85, .88, .84), "floor_terrazzo": (.86, .86, .84), "shelves": (.62, .64, .70),
    "poster_wall": (.80, .62, .60), "sky_glass": (.30, .62, .82),
    "lcars": (.95, .66, .30), "vending": (.88, .46, .30),
    "sign_prov": (.95, .95, .95), "sign_outfitter": (.20, .42, .85), "sign_lounge": (.75, .25, .50),
    "sign_repair": (.95, .65, .20), "sign_gate": (.25, .45, .75), "bill_mart": (.30, .70, .60),
    "bill_jsr": (.90, .40, .60), "bill_dct": (.25, .55, .85), "bill_atlantis": (.85, .60, .25),
    "bill_berth": (.25, .75, .90),
    "glow_cyan": (.28, .88, 1.), "glow_amber": (1., .62, .18), "glow_warm": (1., .94, .78),
    "glow_pink": (.96, .44, .66), "glow_red": (1., .18, .14),
}


def lerp(a, b, t):
    return a + (b - a) * t


def polar(ang, r, y=0.0, c=(0.0, 0.0)):
    """Angle 0 = +Z (hero pad), increasing towards +X, as in promenade_hub_gen.gd."""
    return Vector((c[0] + math.sin(ang) * r, y, c[1] + math.cos(ang) * r))


class Geo:
    """Collects flat-shaded faces in Godot space."""

    def __init__(self):
        self.faces = []  # (points, material, uvs, ao list)

    def face(self, pts, mat, out, ao=1.0, uvs=None):
        pts = [Vector(p) for p in pts]
        aos = list(ao) if isinstance(ao, (list, tuple)) else [ao] * len(pts)
        n = Vector((0, 0, 0))
        for i in range(len(pts)):
            n += pts[i].cross(pts[(i + 1) % len(pts)])
        if n.length < 1e-7:
            return
        if n.dot(Vector(out)) < 0:
            pts.reverse()
            aos.reverse()
            if uvs:
                uvs = list(reversed(uvs))
            n = -n
        if uvs is None:  # box projection in metres, matching the existing uv_scale values
            ax = max(range(3), key=lambda i: abs(n[i]))
            uvs = [((p.z, -p.y) if ax == 0 else (p.x, p.z) if ax == 1 else (p.x, -p.y)) for p in pts]
        self.faces.append((pts, mat, uvs, aos))

    def convex(self, bot, top, mat, ao=(.6, 1.0), skip=""):
        """Hull between two matching loops. skip: b(ottom), t(op)."""
        c = sum(bot, Vector()) + sum(top, Vector())
        c = c / (len(bot) + len(top))
        n = len(bot)
        for i in range(n):
            j = (i + 1) % n
            q = [bot[i], bot[j], top[j], top[i]]
            mid = sum(q, Vector()) / 4
            self.face(q, mat, mid - c, [ao[0], ao[0], ao[1], ao[1]])
        if "t" not in skip:
            self.face(top, mat, sum(top, Vector()) / n - c, ao[1])
        if "b" not in skip:
            self.face(bot, mat, sum(bot, Vector()) / n - c, ao[0] * .8)

    def box(self, mat, c, s, rot=0.0, ao=(.6, 1.0), skip="b", m=None):
        m = m or Matrix.Translation(Vector(c)) @ Matrix.Rotation(rot, 4, "Y")
        hx, hy, hz = s[0] / 2, s[1] / 2, s[2] / 2
        loop = [(-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)]
        self.convex([m @ Vector((x, -hy, z)) for x, z in loop],
                    [m @ Vector((x, hy, z)) for x, z in loop], mat, ao, skip)

    def prism(self, mat, pts, y0, y1, ao=(.6, 1.0), skip="b", taper=1.0):
        cx = sum(p[0] for p in pts) / len(pts)
        cz = sum(p[1] for p in pts) / len(pts)
        self.convex([Vector((x, y0, z)) for x, z in pts],
                    [Vector((lerp(cx, x, taper), y1, lerp(cz, z, taper))) for x, z in pts], mat, ao, skip)

    def cyl(self, mat, c, r, y0, y1, segs, ao=(.6, 1.0), skip="b", taper=1.0):
        pts = [(c[0] + math.sin(TAU * i / segs) * r, c[1] + math.cos(TAU * i / segs) * r) for i in range(segs)]
        self.prism(mat, pts, y0, y1, ao, skip, taper)

    def ring(self, mat, r0, r1, y0, y1, segs, c=(0., 0.), a0=0.0, a1=TAU, ao=(.64, 1.0), sides="oit", sx=1.0):
        """Arc of a flat ring. sides: o(uter) i(nner) t(op) b(ottom) e(nds)."""
        def p(a, r, y):
            return Vector((c[0] + math.sin(a) * r * sx, y, c[1] + math.cos(a) * r))
        for k in range(segs):
            a, b = lerp(a0, a1, k / segs), lerp(a0, a1, (k + 1) / segs)
            o = p((a + b) / 2, 1, 0) - Vector((c[0], 0, c[1]))
            if "o" in sides:
                self.face([p(a, r1, y0), p(b, r1, y0), p(b, r1, y1), p(a, r1, y1)], mat, o, [ao[0], ao[0], ao[1], ao[1]])
            if "i" in sides:
                self.face([p(a, r0, y0), p(b, r0, y0), p(b, r0, y1), p(a, r0, y1)], mat, -o, [ao[0], ao[0], ao[1], ao[1]])
            if "t" in sides:
                self.face([p(a, r0, y1), p(a, r1, y1), p(b, r1, y1), p(b, r0, y1)], mat, (0, 1, 0), ao[1])
            if "b" in sides:
                self.face([p(a, r0, y0), p(a, r1, y0), p(b, r1, y0), p(b, r0, y0)], mat, (0, -1, 0), ao[0] * .8)
        if "e" in sides:
            for a, s in ((a0, -1), (a1, 1)):
                t = Vector((math.cos(a) * sx, 0, -math.sin(a))) * s
                self.face([p(a, r0, y0), p(a, r1, y0), p(a, r1, y1), p(a, r0, y1)], mat, t, [ao[0], ao[0], ao[1], ao[1]])

    def beam(self, mat, p0, p1, w, h, ao=(.7, 1.0), skip=""):
        """Box from p0 to p1; w is horizontal, h stands perpendicular to the run."""
        p0, p1 = Vector(p0), Vector(p1)
        d = (p1 - p0).normalized()
        up = Vector((0, 1, 0)) if abs(d.y) < .98 else Vector((1, 0, 0))
        s = d.cross(up).normalized() * (w / 2)
        u = s.cross(d).normalized() * (h / 2)
        if u.y < 0:
            u = -u
        if abs(d.y) > .7:  # posts and columns: b/t mean the bottom and top ends, not two of the sides
            ring = [-s - u, s - u, s + u, -s + u]
            lo, hi = (p0, p1) if p0.y < p1.y else (p1, p0)
            self.convex([lo + q for q in ring], [hi + q for q in ring], mat, ao, skip)
            return
        self.convex([p0 - s - u, p0 + s - u, p1 + s - u, p1 - s - u],
                    [p0 - s + u, p0 + s + u, p1 + s + u, p1 - s + u], mat, ao, skip)

    def sign(self, mat, c, normal, w, h):
        c, n = Vector(c), Vector(normal).normalized()
        r = Vector((0, 1, 0)).cross(n).normalized() * (w / 2)  # viewer's right when facing the sign
        u = Vector((0, h / 2, 0))
        self.face([c - r - u, c + r - u, c + r + u, c - r + u], mat, n, 1.0,
                  uvs=[(0, 1), (1, 1), (1, 0), (0, 0)])

    def railing(self, p0, p1, y, h=1.05, bays=4, detail=True):
        p0, p1 = Vector((p0[0], y, p0[1])), Vector((p1[0], y, p1[1]))
        up = Vector((0, 1, 0))
        self.beam("chrome", p0 + up * h, p1 + up * h, .1, .07, skip="b")
        if detail:
            self.beam("slate", p0 + up * h * .5, p1 + up * h * .5, .05, .05, skip="b")
            for i in range(bays + 1):
                q = p0.lerp(p1, i / bays)
                self.beam("slate", q, q + up * h, .08, .08, skip="tb")

    def stairs(self, start, d, w, rise, run, steps, detail=True):
        """Straight flight. start: centre of the bottom edge (x, y, z). d: unit (x, z)."""
        s, dv = Vector(start), Vector((d[0], 0, d[1]))
        side = Vector((dv.z, 0, -dv.x)) * (w / 2)
        up = Vector((0, 1, 0))
        if not detail:
            e = s + dv * run + up * rise
            self.face([s - side, s + side, e + side, e - side], "concrete", (0, 1, 0), .85)
            for k in (-1, 1):
                self.face([s + side * k, e + side * k, s + dv * run + side * k], "concrete", side * k, .7)
            return
        for i in range(steps):
            y1 = rise * (i + 1) / steps
            a, b = s + dv * (run * i / steps), s + dv * (run * (i + 1) / steps)
            y0 = rise * i / steps
            self.face([a - side + up * y0, a + side + up * y0, a + side + up * y1, a - side + up * y1], "concrete", -dv, .72)
            self.face([a - side + up * y1, a + side + up * y1, b + side + up * y1, b - side + up * y1], "concrete", up, 1.0)
            # triangular-profile stringer faces, one strip per step
            for k in (-1, 1):
                self.face([a + side * k, b + side * k, b + side * k + up * y1, a + side * k + up * y1], "concrete", side * k, [.56, .56, .9, .9])
        e = s + dv * run + up * rise
        for k in (-1, 1):
            o = side * (k * .96)
            # handrail in the palette's trim: chrome disappeared against the white stone in game
            self.beam("trim", s + o + up * 1.0, e + o + up * 1.0, .12, .1)
            self.beam("slate", s + o + up * .5, e + o + up * .5, .06, .06)
            for t in (0.02, .26, .5, .74, .98):
                q = s.lerp(e, t) + o
                self.beam("slate", q, q + up, .09, .09, skip="tb")

    def to_mesh(self, name, seed):
        off = Vector((seed * .37, 0, seed * .11))
        mats, verts, faces, fm, uv, col, index = [], [], [], [], [], [], {}
        for pts, mat, uvs, aos in self.faces:
            if mat not in mats:
                mats.append(mat)
            ids = []
            for p in pts:
                key = (round(p.x, 4), round(p.y, 4), round(p.z, 4))
                if key not in index:
                    index[key] = len(verts)
                    verts.append((p.x, -p.z, p.y))
                ids.append(index[key])
            if len(set(ids)) < 3:
                continue
            faces.append(ids)
            fm.append(mats.index(mat))
            for p, (u, v), ao in zip(pts, uvs, aos):
                uv += [u, 1.0 - v]  # glTF flips V back
                low = max(0.0, 1.0 - max(0.0, p.y - Y0) / 2.4)
                edge = min(1.0, max(0.0, (math.hypot(p.x, p.z) - 24.0) / 40.0))
                g = min(1.0, (.55 * low + .35 * edge * low + .25 * (1.0 - ao)) * (1.0 + .25 * noise.noise(p * .35 + off)))
                lin = ao ** 2.2
                col += [lin, lin, lin, g]
        me = bpy.data.meshes.new(name)
        me.from_pydata(verts, [], faces)
        for m in mats:
            me.materials.append(get_mat(m))
        me.polygons.foreach_set("material_index", fm)
        me.uv_layers.new(name="UVMap").data.foreach_set("uv", uv)
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        ca.data.foreach_set("color", col)
        me.color_attributes.active_color = ca
        me.validate()
        me.update()
        return me


def get_mat(key):
    mat = bpy.data.materials.get(key)
    if mat is None:
        mat = bpy.data.materials.new(key)
        mat.use_nodes = True
        b = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        c = PREVIEW[key]
        b.inputs["Base Color"].default_value = (*[x ** 2.2 for x in c], 1)
        b.inputs["Roughness"].default_value = .25 if key in ("chrome", "shop_glass", "upper_win", "water") else .8
        if key.startswith("glow"):
            b.inputs["Emission Color"].default_value = (*[x ** 2.2 for x in c], 1)
            b.inputs["Emission Strength"].default_value = 2.5
        if key == "sky_glass":
            b.inputs["Alpha"].default_value = .35
        mat.diffuse_color = (*c, 1)
        mat["spec_slot"] = key
    return mat


# ---------------------------------------------------------------- modules (d: 0 full, 1 mid, 2 far)

def plaza(g, d):
    segs = (48, 24, 12)[d]
    pts = [(math.sin(TAU * i / segs) * PLAZA_R, math.cos(TAU * i / segs) * PLAZA_R) for i in range(segs)]
    g.prism("plaza", pts, SKIRT_Y, Y0, (.6, 1.0))
    if d == 2:
        return
    g.ring("concrete", PLAZA_R - .8, PLAZA_R + .5, SKIRT_Y + .1, Y0 + .06, segs)
    if SPEC["enclosed"]:
        return  # the interior lays its own floor
    # Spin bands: paving inlays that run spinward (X), tighter towards the fountain, so the floor
    # tells you which way the station turns.
    for z in (-31.5, -26.0, -21.5, -17.8, -14.8, -12.4, 12.4, 25.6, 29.4, 33.6):
        half = math.sqrt(max(0.0, (PLAZA_R - 1.2) ** 2 - z * z))
        w = .42 if abs(z) > 20 else .28
        for x0, x1 in ((-half, -4.5), (4.5, half)):
            g.box("trim" if z < 0 else "concrete", ((x0 + x1) / 2, Y0 + .012, z), (x1 - x0, .024, w), skip="b", ao=(.95, 1))
    # Axial boulevard (Z), kept where it was: it lines up with the hero pad.
    for zc, ln in ((22.5, 16.4), (-16.5, 12.0)):
        g.box("asphalt", (0, Y0 + .03, zc), (8.2, .05, ln), ao=(.9, 1))
        for sx in (-4.25, 4.25):
            g.box("concrete", (sx, Y0 + .055, zc), (.32, .11, ln), ao=(.75, 1))
    if d == 0:
        for k in range(-2, 3):
            for z, ln in ((29.0, 3.2), (-14.5, 2.8)):
                g.box("concrete", (k * 1.35, Y0 + .07, z), (.65, .03, ln), ao=(.96, 1))
        # Spinward arrows on the two cross-axis aprons, all pointing +X
        for x in (-33.0, -30.6, 30.6, 33.0):
            for s in (-1, 1):
                g.prism("gold", [(x - .9, s * 1.5), (x - .3, s * 1.5), (x + .9, 0), (x + .3, 0)], Y0, Y0 + .03, (1, 1))


def parapet(g, d):
    if d == 2:
        return
    n = SPEC["bridge_count"]
    gap = (BRIDGE_W + .5) / PLAZA_R
    for i in range(n):
        a0 = TAU * i / n + gap / 2
        a1 = TAU * (i + 1) / n - gap / 2
        mid = (a0 + a1) / 2
        # The parapet rises towards spinward and antispinward, where the floor curves up beyond it.
        h = lerp(.72, 1.25, abs(math.sin(mid)) ** 1.5)
        key = ("wall_civic_port", "wall_civic_bay", "concrete")[i % 3]
        g.ring(key, PLAZA_R - .65, PLAZA_R - .1, Y0, Y0 + h, (5, 2)[d], a0=a0, a1=a1, sides="oie", ao=(.58, 1))
        g.ring("trim" if math.sin(mid) >= 0 else "accent", PLAZA_R - .78, PLAZA_R + .02, Y0 + h, Y0 + h + .14, (5, 2)[d],
               a0=a0, a1=a1, sides="oitbe", ao=(.85, 1))
        if d:
            continue
        for a in (a0, a1):
            p = polar(a, PLAZA_R - .38)
            g.cyl("concrete", (p.x, p.z), .42, Y0, Y0 + h + .32, 8)
            g.cyl("glow_warm", (p.x, p.z), .30, Y0 + h + .32, Y0 + h + .46, 8, (1, 1))
        if i == 2 and SPEC["train_loop"]:
            continue  # the station spur passes here
        # Lamp: a mast leaning inwards with a flat disc, lit underneath
        p, q = polar(mid, PLAZA_R - 1.6, Y0), polar(mid, PLAZA_R - 3.0, Y0 + 5.4)
        g.beam("slate", p, q, .16, .16, skip="b")
        g.cyl("slate", (p.x, p.z), .34, Y0, Y0 + .35, 6)
        g.cyl("chrome", (q.x, q.z), .75, Y0 + 5.36, Y0 + 5.5, 8, skip="")
        g.cyl("glow_warm", (q.x, q.z), .55, Y0 + 5.28, Y0 + 5.36, 8, (1, 1), skip="t")


def bridge(g, d, hero=False):
    """Local to the hub origin, pointing +Z; instances rotate about Y."""
    z0, z1 = PLAZA_R - .3, (54.35 if hero else 55.3)
    zm, ln = (z0 + z1) / 2, z1 - z0
    g.box("plaza", (0, (Y0 + SKIRT_Y) / 2, zm), (BRIDGE_W, Y0 - SKIRT_Y, ln), ao=(.64, 1))
    if d == 2:
        return
    for s in (-1, 1):
        g.box("concrete", (s * 2.65, Y0 + .18, zm), (.35, .36, ln - .2), ao=(.68, 1))
        g.box("glow_cyan" if hero else "accent", (s * 2.25, Y0 + .02, zm), (.18, .04, ln - .8), ao=(1, 1))
        g.railing((s * 2.65, z0 + .6), (s * 2.65, z1 - .4), Y0 + .36, .95, 5, d == 0)
    if d == 0:  # thin keel ribs under the span
        for k in range(4):
            z = lerp(z0 + 3, z1 - 2, k / 3)
            g.prism("slate", [(-2.95, z - .2), (2.95, z - .2), (2.95, z + .2), (-2.95, z + .2)], SKIRT_Y + .3, Y0 - .02)


def pad(g, d, r, hero=False, cut=None):
    """Local to the pad centre. cut: (hero centre in local xz, radius) trims the hero pad's neighbours."""
    segs = ((48, 24, 16) if hero else (32, 16, 10))[d]

    def outline(rr):
        out = []
        for i in range(segs):
            a = TAU * i / segs
            p = Vector((math.sin(a) * rr, math.cos(a) * rr))
            if cut:
                c, cr = cut
                lim = cr + (r + PAD_RIM - rr)  # inner outlines stay a constant width inside the cut
                v = p - c
                if v.length < lim:
                    # slide towards the pad centre until clear of the hero pad
                    lo, hi = 0.0, 1.0
                    for _ in range(24):
                        t = (lo + hi) / 2
                        if ((p * t) - c).length < lim:
                            hi = t
                        else:
                            lo = t
                    p = p * lo
            out.append((p.x, p.y))
        return out

    top, rim_i, rim_o = outline(r - .4), outline(r - .85), outline(r + PAD_RIM)
    key = "pad_hero" if hero else "pad"
    if hero:  # planar 0..1 UV for the painted pad texture, same orientation as _add_landing_pad_disc
        inv = 1.0 / (2 * (r - .4))
        g.face([Vector((x, Y0, z)) for x, z in top], key, (0, 1, 0), 1.0,
               uvs=[(.5 - x * inv, .5 - z * inv) for x, z in top])
    else:
        g.face([Vector((x, Y0, z)) for x, z in top], key, (0, 1, 0), 1.0)

    def band(mat, a, b, y0, y1, sides):
        for i in range(segs):
            j = (i + 1) % segs
            P = lambda q, y: Vector((q[0], y, q[1]))
            o = P(b[i], 0) + P(b[j], 0)
            if "o" in sides:
                g.face([P(b[i], y0), P(b[j], y0), P(b[j], y1), P(b[i], y1)], mat, o, [.6, .6, 1, 1])
            if "i" in sides:
                g.face([P(a[i], y0), P(a[j], y0), P(a[j], y1), P(a[i], y1)], mat, -o, [.8, .8, 1, 1])
            g.face([P(a[i], y1), P(b[i], y1), P(b[j], y1), P(a[j], y1)], mat, (0, 1, 0), 1.0)

    band("concrete", rim_i, rim_o, SKIRT_Y, Y0 + .08, "o")
    if d == 2:
        return
    band("chrome" if hero else "accent", outline(r - 2.2), outline(r - 1.6), Y0 + .01, Y0 + .045, "")
    cr = 4.5 if hero else 2.8
    # Centre beacon: an open ring cut by an axial (Z) bar, so a pilot can read the spin axis from above
    g.ring("glow_amber" if hero else "glow_cyan", cr - .7, cr, Y0 + .01, Y0 + .055, (20, 10)[d], sides="t", ao=(1, 1))
    g.box("glow_amber" if hero else "glow_cyan", (0, Y0 + .035, 0), (.5, .07, cr * 2.6), ao=(1, 1))
    if d == 0:
        for k in range(16 if hero else 8):
            p = polar(TAU * (k + .5) / (16 if hero else 8), r - .2)
            if cut and (Vector((p.x, p.z)) - cut[0]).length < cut[1] + 1.0:
                continue
            g.cyl("slate", (p.x, p.z), .22, Y0 + .08, Y0 + .38, 4)
            g.cyl("glow_amber", (p.x, p.z), .15, Y0 + .38, Y0 + .5, 4, (1, 1))


def fountain(g, d):
    """Coriolis fountain: jets bend spinward, as a thrown object would drift, so the basin is stretched to +X."""
    cx = .5
    if d == 2:
        g.cyl("concrete", (cx, 0), 6.4, Y0, Y0 + .45, 8)
        return
    segs = (28, 14)[d]
    g.ring("concrete", 5.2, 6.1, Y0, Y0 + .48, segs, c=(cx, 0), ao=(.56, 1), sx=1.08)
    g.ring("chrome", 5.15, 5.3, Y0 + .48, Y0 + .53, segs, c=(cx, 0), sides="oit", sx=1.08)
    pts = [(cx + math.sin(TAU * i / segs) * 5.25 * 1.08, math.cos(TAU * i / segs) * 5.25) for i in range(segs)]
    g.face([Vector((x, Y0 + .34, z)) for x, z in pts], "water", (0, 1, 0), .95)
    # Seven metal arcs in a row along the axis: rise, then fall spinward. Middle one is the tallest.
    for k in range(-3, 4):
        z, hgt = k * 1.15, 3.7 - abs(k) * .6  # peak stays under the spawn-to-gate-sign sightline
        reach, steps = 4.6 - abs(k) * .35, (9, 4)[d]
        prev = None
        for i in range(steps + 1):
            t = i / steps
            y = Y0 + .3 + hgt * 4 * t * (1 - t) * (1 - .10 * t)
            x = -3.0 + reach * 1.55 * t * t * (1.35 - .35 * t)
            q = Vector((x, y, z))
            if prev is not None:
                g.beam("glow_cyan" if k % 2 == 0 else "chrome", prev, q, .30 - .05 * abs(k) * .4, .16, ao=(.9, 1))
            prev = q
    g.cyl("concrete", (-3.0, 0), 1.0, Y0 + .3, Y0 + .9, 8)
    if d == 0:
        for k in range(-3, 4):
            g.cyl("trim", (-3.0, k * 1.15), .34, Y0 + .3, Y0 + .72, 6)


def planters(g, d):
    if d == 2:
        return
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * 10.5, sz * 10.5
            # Long side along the spin bands; palms stay at (10, 10) from interior_gen.gd
            c = .6
            hx, hz = 2.1, 2.1
            oct_ = [(x - hx + c, z - hz), (x + hx - c, z - hz), (x + hx, z - hz + c), (x + hx, z + hz - c),
                    (x + hx - c, z + hz), (x - hx + c, z + hz), (x - hx, z + hz - c), (x - hx, z - hz + c)]
            g.prism("concrete", oct_, Y0, Y0 + .44, (.56, 1))
            g.box("lawn", (x, Y0 + .46, z), (3.2, .06, 3.2), ao=(.85, 1))
            if d:
                continue
            bx = x - sx * 2.55
            g.box("accent", (bx, Y0 + .44, z), (.55, .08, 2.4), ao=(.8, 1), skip="")
            for s in (-.9, .9):
                g.box("slate", (bx, Y0 + .2, z + s), (.4, .4, .16))
            for k in range(6):
                a = TAU * k / 6 + .4 * sx
                q = Vector((x + math.sin(a) * .9, Y0 + .5, z + math.cos(a) * .9))
                g.beam("fern", q, q + Vector((math.sin(a) * .8, .75, math.cos(a) * .8)), .42, .05, skip="b")
            # Wayfinding post, replaces the kiosk: same spot, faces the plaza
            kx, kz = sx * 14.2, sz * 6.4
            g.box("slate", (kx, Y0 + .5, kz), (.5, 1.0, 1.0))
            g.box("chrome", (kx, Y0 + 1.7, kz), (.2, 1.4, 1.3), skip="")
            g.sign("bill_dct" if sx * sz > 0 else "bill_berth", (kx - sx * .11, Y0 + 1.7, kz), (-sx, 0, 0), 1.15, 1.2)


def shell(g, x0, x1, z0, z1, y0, h, walls, floor, open_side, door, t=.5):
    """Room with three solid walls and a shopfront on open_side ('+x', '-x' or '-z') with a central door gap."""
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    g.box(floor, (cx, y0 + .035, cz), (x1 - x0 - .5, .05, z1 - z0 - .5), ao=(.92, 1))
    back, left, right = walls
    # Walls stop under the terrace slab, and side walls butt against the back wall: no shared planes.
    hw = h - .24
    y = y0 + hw / 2
    if open_side in ("+x", "-x"):
        s = 1 if open_side == "+x" else -1
        bx = x0 + t / 2 if s > 0 else x1 - t / 2
        g.box(back, (bx, y, cz), (t, hw, z1 - z0), ao=(.56, 1), skip="bt")
        for key, z in ((left, z0 + t / 2), (right, z1 - t / 2)):
            g.box(key, (cx + s * t / 2, y, z), (x1 - x0 - t, hw, t), ao=(.58, 1), skip="bt")
    else:
        g.box(back, (cx, y, z1 - t / 2), (x1 - x0, hw, t), ao=(.56, 1), skip="bt")
        for key, x in ((left, x0 + t / 2), (right, x1 - t / 2)):
            g.box(key, (x, y, cz - t / 2), (t, hw, z1 - z0 - t), ao=(.58, 1), skip="bt")


def vault(g, mat, x0, x1, z0, z1, y, rise, segs, thick=.35, d=0):
    """Roof arched in X, concave side towards the axis' light like the floor of the station itself is:
    the sweep follows the spin direction, so every Coalition roof reads as part of the same drum."""
    prev = None
    for i in range(segs + 1):
        t = i / segs
        x = lerp(x0, x1, t)
        yy = y + rise * (1 - (2 * t - 1) ** 2)
        if prev:
            px, py = prev
            g.face([Vector((px, py + thick, z0)), Vector((x, yy + thick, z0)), Vector((x, yy + thick, z1)), Vector((px, py + thick, z1))], mat, (0, 1, 0), 1.0)
            if d == 0:
                g.face([Vector((px, py, z0)), Vector((x, yy, z0)), Vector((x, yy, z1)), Vector((px, py, z1))], "soffit", (0, -1, 0), .55)
            for z, s in ((z0, -1), (z1, 1)):
                g.face([Vector((px, py, z)), Vector((x, yy, z)), Vector((x, yy + thick, z)), Vector((px, py + thick, z))], mat, (0, 0, s), .85)
        prev = (x, yy)
    for x, s in ((x0, -1), (x1, 1)):
        g.face([Vector((x, y, z0)), Vector((x, y, z1)), Vector((x, y + thick, z1)), Vector((x, y + thick, z0))], mat, (s, 0, 0), .85)


def provisions(g, d):
    """Bazaar district: boxes, awnings and signage only, per spec section 4."""
    x0, x1, z0, z1 = -27.5, -18.0, -10.5, 4.5
    y1 = Y0 + 4.2
    if d == 2:
        g.box("wall_tile_white", (-22.75, Y0 + 3.9, -3), (9.5, 7.8, 15))
        return
    shell(g, x0, x1, z0, z1, Y0, 4.2, ("wall_tile_white", "poster_wall", "wall_civic_sec"), "floor_checker", "+x", 4)
    for z, w in ((-7.72, 5.44), (1.72, 5.44)):  # shopfronts either side of the 4 m door (z -5 .. -1)
        g.box("wall_tile_white", (-18.2, Y0 + .45, z), (.45, .9, w), ao=(.54, .95))
        g.box("shop_glass", (-18.2, Y0 + 2.1, z), (.2, 2.4, w), ao=(.9, 1))
    g.box("concrete", (-18.2, Y0 + 3.62, -3), (.6, .64, 14.92), ao=(.72, 1), skip="")
    # Awnings: three separate sloped sheets at slightly different heights, as stalls would hang them
    for k, (z, w, y) in enumerate(((-8.2, 4.6, 3.35), (-3.0, 5.0, 3.6), (2.2, 4.6, 3.25))):
        a, b = Vector((-17.95, Y0 + y + .5, 0)), Vector((-15.9, Y0 + y - .1, 0))
        for zz, s in ((z, 1),):
            q = [a + Vector((0, 0, zz - w / 2)), a + Vector((0, 0, zz + w / 2)), b + Vector((0, 0, zz + w / 2)), b + Vector((0, 0, zz - w / 2))]
            uv = [(0, 0), (w, 0), (w, 1), (0, 1)]
            g.face(q, "awning_prov", (0, 1, 0), 1.0, uvs=uv)
            g.face([p - Vector((0, .06, 0)) for p in q], "soffit", (0, -1, 0), .55)
            f = [q[3], q[2], q[2] - Vector((0, .35, 0)), q[3] - Vector((0, .35, 0))]
            g.face(f, "awning_prov", (1, 0, 0), .95, uvs=[(0, .6), (w, .6), (w, 1), (0, 1)])
        if d == 0:
            for s in (-1, 1):
                g.beam("slate", (-16.0, Y0, z + s * (w / 2 - .1)), (-16.0, Y0 + y, z + s * (w / 2 - .1)), .09, .09, skip="tb")
    g.box("slate", (-17.7, Y0 + 4.75, -3), (.4, 1.2, 11.2), skip="")
    g.sign("sign_prov", (-17.48, Y0 + 4.75, -3), (1, 0, 0), 10.6, 1.0)
    # Upper storey: two offset boxes, not one block
    g.box("upper_win", (-23.4, y1 + 1.6, -5.6), (7.6, 3.2, 7.2), ao=(.7, 1))
    g.box("wall_tile_white", (-23.9, y1 + 1.25, 1.4), (6.4, 2.5, 5.4), ao=(.7, 1))
    g.box("concrete", (-22.6, y1 - .12, -3), (10.4, .24, 15.2), ao=(.68, 1), skip="")
    g.box("concrete", (-23.4, y1 + 3.35, -5.6), (8.2, .3, 7.8), ao=(.72, 1), skip="")
    if d == 0:
        g.box("shelves", (-26.4, Y0 + 1.25, -3), (.85, 2.5, 11))
        for z in (-5.8, -3.0):
            g.box("shelves", (-23.6, Y0 + .9, z), (3.0, 1.8, .85))
        g.box("accent", (-20.4, Y0 + .55, 2.2), (1.1, 1.1, 3.0))
        g.box("glow_warm", (-20.4, Y0 + 1.12, 2.2), (.9, .08, 2.8), ao=(1, 1))
        g.box("glow_warm", (-23, Y0 + 3.82, -3), (.45, .08, 11.5), ao=(1, 1), skip="")
        for z in (-25.6, -24.2):
            g.box("slate", (z, Y0 + .95, -11.0), (1.1, 1.9, .8))
            g.sign("vending", (z, Y0 + .98, -11.42), (0, 0, -1), 1.0, 1.75)
        g.railing((-17.5, -10.4), (-17.5, 4.4), y1, bays=5)
        g.railing((-17.5, 4.5), (-18.5, 4.5), y1, bays=1)
        g.railing((-20.5, 4.5), (-27.3, 4.5), y1, bays=2)
        for p, s in (((-24.8, -6.5), 1.1), ((-24.5, 1.0), .9)):
            g.box("shutter", (p[0], y1 + (3.5 if p[1] < -2 else 2.5) + s / 2, p[1]), (2.0, s, 1.7))
        g.stairs((-15.4, Y0, -11.5), (-1, 0), 2.0, 4.2, 6.1, 14)
    else:
        g.stairs((-15.4, Y0, -11.5), (-1, 0), 2.0, 4.2, 6.1, 14, detail=False)
    g.sign("bill_mart", (-19.5, y1 + 2.0, -5.6), (1, 0, 0), 5.8, 2.4)


def outfitter(g, d):
    """Coalition core: this is where the architectural detail goes."""
    x0, x1, z0, z1 = 18.0, 27.5, -10.5, 4.5
    y1, y2 = Y0 + 4.2, Y0 + 8.0
    if d == 2:
        g.box("wall_tile_pastel", (22.75, Y0 + 6, -3), (9.5, 12, 15))
        return
    shell(g, x0, x1, z0, z1, Y0, 4.2, ("wall_tile_pastel", "wall_civic_port", "wall_civic_bay"), "floor_terrazzo", "-x", 4)
    for z in (-7.72, 1.72):
        g.box("wall_tile_pastel", (18.2, Y0 + .45, z), (.45, .9, 5.44), ao=(.54, .95))
        g.box("shop_glass", (18.2, Y0 + 2.2, z), (.2, 2.6, 5.44), ao=(.9, 1))
    g.box("concrete", (18.2, Y0 + 3.64, -3), (.6, .6, 14.92), ao=(.72, 1), skip="")
    # Colonnade: fins that lean spinward as they rise and carry the vaulted loggia
    for z in (-10.0, -5.3, -.7, 4.0):
        bot = [Vector((14.9, Y0, z - .2)), Vector((15.7, Y0, z - .2)), Vector((15.7, Y0, z + .2)), Vector((14.9, Y0, z + .2))]
        top = [Vector((15.5, Y0 + 4.3, z - .34)), Vector((17.0, Y0 + 4.3, z - .34)), Vector((17.0, Y0 + 4.3, z + .34)), Vector((15.5, Y0 + 4.3, z + .34))]
        g.convex(bot, top, "concrete", (.54, 1), skip="b")
    vault(g, "concrete", 14.9, 17.4, -10.8, 4.8, Y0 + 4.0, .6, (6, 3)[d], .25, d)
    g.box("trim", (14.96, Y0 + 4.2, -3), (.2, .6, 15.6), ao=(.8, 1), skip="")
    g.box("glow_cyan", (14.82, Y0 + 3.95, -3), (.06, .12, 15.4), ao=(1, 1), skip="")
    g.sign("sign_outfitter", (15.3, Y0 + 5.65, -3), (-1, 0, 0), 10.6, 1.0)
    g.box("slate", (15.5, Y0 + 5.65, -3), (.36, 1.2, 11.0), skip="")
    # Two stepped halls, each under its own drum vault
    g.box("upper_win", (23.2, y1 + 1.9, -3), (8.2, 3.8, 13), ao=(.7, 1))
    vault(g, "concrete", 18.6, 27.8, -10.0, 4.0, y2, .9, (8, 4)[d], .35, d)
    g.prism("wall_tile_pastel", [(20.6, -7.5), (26.0, -7.5), (26.6, -6.9), (26.6, .9), (26.0, 1.5), (20.6, 1.5), (20.0, .9), (20.0, -6.9)],
            y2 + .6, y2 + 3.9, (.68, 1), taper=.9)
    vault(g, "trim", 20.0, 26.6, -7.3, 1.3, y2 + 3.9, .8, (8, 4)[d], .25, d)
    g.beam("slate", (23.3, y2 + 4.6, -3), (24.4, y2 + 8.2, -3), .5, .5)
    g.box("glow_cyan", (24.45, y2 + 8.3, -3), (.34, .8, .34), ao=(1, 1), skip="")
    if d == 0:
        for k in range(5):  # window mullions on the plaza side of the upper hall
            g.box("concrete", (19.05, y1 + 1.9, lerp(-9.2, 3.2, k / 4)), (.3, 3.8, .26), ao=(.7, 1))
        for z in (-9.5, 3.5):
            g.box("gold", (23.2, y2 - .12, z), (8.4, .22, .12), ao=(.9, 1), skip="")
        g.box("slate", (26.6, Y0 + 1.8, -3), (.3, 2.4, 6))
        g.sign("lcars", (26.43, Y0 + 2.0, -3), (-1, 0, 0), 5.2, 1.8)
        g.box("trim", (21.2, Y0 + .55, -3), (1.1, 1.1, 5.2))
        g.box("glow_cyan", (21.2, Y0 + 1.14, -3), (.95, .08, 4.8), ao=(1, 1))
        for z in (2.0, -8.0):
            g.box("shelves", (24.6, Y0 + 1.1, z), (2.8, 2.2, .85))
    g.box("concrete", (22.6, y1 - .12, -3.05), (10.4, .24, 15.3), ao=(.68, 1), skip="")
    g.stairs((15.4, Y0, -11.7), (1, 0), 2.0, 4.2, 6.3, 14, detail=d == 0)


def lounge(g, d):
    """Bazaar district again: plain boxes, one awning, signage."""
    y1 = Y0 + 4.2
    if d == 2:
        g.box("wall_tile_cream", (-14.5, Y0 + 3.2, 18.5), (12, 6.4, 10))
        return
    shell(g, -20.5, -8.5, 13.5, 23.5, Y0, 4.2, ("wall_tile_cream", "wall_tile_cream", "wall_civic_sec"), "floor_terrazzo", "-z", 4)
    for x in (-18.47, -10.53):
        g.box("wall_tile_cream", (x, Y0 + .45, 13.7), (3.94, .9, .45), ao=(.54, .95))
        g.box("shop_glass", (x, Y0 + 2.1, 13.7), (3.94, 2.4, .2), ao=(.9, 1))
    g.box("concrete", (-14.5, Y0 + 3.62, 13.7), (11.92, .64, .6), ao=(.72, 1), skip="")
    a, b, w = Vector((0, Y0 + 3.9, 13.45)), Vector((0, Y0 + 3.25, 11.3)), 12.2
    q = [a + Vector((-14.5 - w / 2, 0, 0)), a + Vector((-14.5 + w / 2, 0, 0)), b + Vector((-14.5 + w / 2, 0, 0)), b + Vector((-14.5 - w / 2, 0, 0))]
    g.face(q, "awning_lounge", (0, 1, 0), 1.0, uvs=[(0, 0), (w, 0), (w, 1), (0, 1)])
    g.face([p - Vector((0, .06, 0)) for p in q], "soffit", (0, -1, 0), .55)
    g.box("glow_pink", (-14.5, Y0 + 3.22, 11.28), (12.2, .12, .1), ao=(1, 1), skip="")
    g.box("slate", (-13.5, Y0 + 4.75, 13.27), (9.6, 1.2, .26), skip="")
    g.sign("sign_lounge", (-13.5, Y0 + 4.75, 13.13), (0, 0, -1), 9.0, 1.0)
    g.box("concrete", (-14.5, y1 - .12, 18.5), (12.4, .24, 10.4), ao=(.68, 1), skip="")
    g.box("upper_win", (-16.0, y1 + 1.5, 20.8), (7.0, 3.0, 4.6), ao=(.7, 1))
    g.box("concrete", (-16.0, y1 + 3.1, 20.8), (7.6, .24, 5.2), ao=(.76, 1), skip="")
    if d == 0:
        g.box("slate", (-14.5, Y0 + .55, 20.6), (5.8, 1.1, 1.1))
        g.box("pink", (-14.5, Y0 + 1.14, 20.6), (6.0, .08, 1.25))
        g.box("shelves", (-14.5, Y0 + 1.15, 22.65), (8.4, 2.3, .55))
        g.sign("lcars", (-14.5, Y0 + 2.95, 22.88), (0, 0, -1), 5.6, 1.35)
        for x in (-18.6, -15.6):  # bistro tables, where the NPC patrons sit
            g.cyl("chrome", (x, 11.2), .08, Y0, Y0 + .72, 6)
            g.cyl("pink" if x < -17 else "accent", (x, 11.2), .5, Y0 + .72, Y0 + .78, 10)
            for s in (-1, 1):
                g.cyl("slate", (x + s * .9, 11.2), .24, Y0, Y0 + .46, 6)
        g.railing((-18.5, 13.4), (-8.5, 13.4), y1, bays=4)
        g.railing((-8.5, 13.4), (-8.5, 17.0), y1, bays=2)
        g.railing((-8.5, 21.0), (-8.5, 23.4), y1, bays=1)
    g.stairs((-21.7, Y0, 11.4), (0, 1), 2.0, 4.2, 6.1, 14, detail=d == 0)
    g.box("concrete", (-21.7, y1 - .12, 18.6), (2.0, .24, 2.2), ao=(.7, 1), skip="")


def repair_tower(g, d):
    y1, y2 = Y0 + 4.2, Y0 + 8.0
    if d == 2:
        g.box("shutter", (14.5, Y0 + 2.1, 18.5), (12, 4.2, 10))
        g.box("upper_win", (16, Y0 + 8, 19.2), (6, 8, 6))
        return
    shell(g, 8.5, 20.5, 13.5, 23.5, Y0, 4.2, ("shutter", "wall_civic_bay", "shutter"), "pad", "-z", 4)
    g.box("shutter", (18.0, Y0 + 1.85, 13.7), (4.2, 3.7, .45), ao=(.64, 1))
    g.box("concrete", (14.5, Y0 + 3.6, 13.7), (11.92, .7, .6), ao=(.72, 1), skip="")
    vault(g, "concrete", 8.4, 20.6, 11.4, 13.6, Y0 + 3.9, .8, (8, 4)[d], .3, d)
    g.box("amber", (14.5, Y0 + 3.85, 11.36), (12.2, .3, .1), ao=(.9, 1), skip="")
    g.box("slate", (14.5, Y0 + 5.5, 13.27), (10.2, 1.2, .26), skip="")
    g.sign("sign_repair", (14.5, Y0 + 5.5, 13.13), (0, 0, -1), 9.6, 1.0)
    g.box("concrete", (14.5, y1 - .12, 18.5), (12.4, .24, 10.4), ao=(.68, 1), skip="")
    # Tower: shaft, then a control cab pushed spinward so the controllers look along the pad ring
    g.prism("upper_win", [(13.4, 16.6), (17.6, 16.6), (18.4, 17.4), (18.4, 21.0), (17.6, 21.8), (13.4, 21.8), (12.6, 21.0), (12.6, 17.4)],
            y1, y2 + 1.4, (.7, 1), taper=.88)
    cab = [(16.8 + math.sin(TAU * (i + .5) / 10) * 3.4 * 1.25, 19.2 + math.cos(TAU * (i + .5) / 10) * 3.4) for i in range(10)]
    g.prism("concrete", cab, y2 + 1.2, y2 + 1.6, (.6, .8), skip="")
    g.prism("shop_glass", cab, y2 + 1.6, y2 + 3.9, (.86, 1), taper=1.08, skip="bt")
    roof = [(16.8 + (x - 16.8) * 1.18, 19.2 + (z - 19.2) * 1.18) for x, z in cab]
    g.prism("trim", roof, y2 + 3.9, y2 + 4.35, (.7, 1), taper=.86, skip="")
    g.prism("glow_amber", roof, y2 + 3.82, y2 + 3.9, (1, 1), skip="t")
    g.beam("slate", (16.8, y2 + 4.3, 19.2), (17.6, y2 + 8.4, 19.2), .4, .4)
    g.box("glow_red", (17.65, y2 + 8.5, 19.2), (.42, .42, .42), ao=(1, 1), skip="")
    for tz in (20.4, 22.6):
        g.cyl("amber", (21.9, tz), .9, Y0, Y0 + 3.2, (12, 8)[d], (.58, 1), taper=1.0)
        g.cyl("chrome", (21.9, tz), .95, Y0 + 2.6, Y0 + 2.85, (12, 8)[d], (.9, 1))
    if d == 0:
        g.box("trim", (12.2, Y0 + .55, 20.6), (4.6, 1.1, 1.0))
        g.box("glow_amber", (12.2, Y0 + 1.12, 20.6), (4.2, .08, .8), ao=(1, 1))
        g.box("shelves", (17.2, Y0 + 1.2, 21.8), (4.4, 2.4, .85))
        g.sign("lcars", (12.2, Y0 + 2.3, 22.88), (0, 0, -1), 4.8, 1.8)
        g.railing((8.5, 13.4), (20.4, 13.4), y1, bays=5)
        g.railing((8.5, 13.4), (8.5, 17.0), y1, bays=2)
        g.railing((8.5, 21.0), (8.5, 23.4), y1, bays=1)
    g.stairs((21.7, Y0, 11.4), (0, 1), 2.0, 4.2, 6.1, 14, detail=d == 0)
    g.box("concrete", (21.7, y1 - .12, 18.6), (2.0, .24, 2.2), ao=(.7, 1), skip="")


def gate(g, d):
    """North skybridge and gate over the boulevard. Walk surface at deck + 4.2, as the ship route needs."""
    yd = Y0 + 4.2
    if d == 2:
        g.box("concrete", (0, yd + 1.5, 19), (17.2, 3.2, 3.6))
        return
    for s in (-1, 1):
        g.prism("concrete", [(s * 8.0 - .55, 17.2), (s * 8.0 + .55, 17.2), (s * 8.0 + .55, 20.8), (s * 8.0 - .55, 20.8)], Y0, yd - .28, (.56, 1))
    g.box("concrete", (0, yd - .14, 19), (16.6, .28, 3.8), ao=(.68, 1), skip="")
    g.box("glow_cyan", (0, yd - .3, 19), (13.8, .05, .28), ao=(1, 1), skip="")
    # Gate beam is an arc with the drum's curve; the sign hangs below it
    for zs in (18.75, 19.25):
        prev = None
        for i in range((11, 5)[d]):
            t = i / ((10, 4)[d])
            q = Vector((lerp(-7.6, 7.6, t), yd + 3.2 + 2.6 * (1 - (2 * t - 1) ** 2), zs))
            if prev is not None:
                g.beam("trim", prev, q, .3, .5)
            prev = q
    for s in (-1, 1):
        g.beam("slate", (s * 7.6, yd, 19), (s * 7.6, yd + 3.4, 19), .5, .5, skip="b")
    g.box("slate", (0, yd + 3.75, 19), (13.2, 2.0, .3), skip="")
    g.sign("sign_gate", (0, yd + 3.75, 18.83), (0, 0, -1), 12.6, 1.85)
    g.sign("sign_gate", (0, yd + 3.75, 19.17), (0, 0, 1), 12.6, 1.85)
    det = d == 0
    for a, b in ((-8.5, -7.1), (-4.9, 4.9), (7.1, 8.5)):
        g.railing((a, 17.2), (b, 17.2), yd, bays=3 if b - a > 3 else 1, detail=det)
    for a, b in ((-8.5, -1.7), (1.7, 8.5)):
        g.railing((a, 20.8), (b, 20.8), yd, bays=3, detail=det)
    for s in (-1, 1):
        g.stairs((s * 6.0, Y0, 10.7), (0, 1), 2.0, 4.2, 6.4, 14, detail=det)
        if det:
            g.box("glow_cyan", (s * 3.0, yd + .02, 19), (6.0, .03, .22), ao=(1, 1))
            for z in (14.5, 19.5, 24.5, 29.5):
                g.box("slate", (s * 4.55, Y0 + .45, z), (.28, .9, .28))
                g.box("glow_amber", (s * 4.55, Y0 + .8, z), (.32, .14, .32), ao=(1, 1), skip="")


def gangway(g, d):
    """Boarding ramp and jetway. Same endpoints as promenade_hub_gen.gd so it still meets the ship's collar."""
    a = Vector((0, Y0 + 4.2, 20.8))
    b = Vector((0, Y0 + SHIP_JET_Y, 56.5))
    c = Vector((0, Y0 + SHIP_JET_Y, 67.3))
    e = Vector((0, Y0 + SHIP_JET_Y, 70.0))
    dn = Vector((0, -.14, 0))
    for p, q, w in ((a, b, 3.4), (b, c, 3.4), (c, e, 5.6)):
        g.beam("pad", p + dn, q + dn, w, .28)
        if d == 2:
            continue
        n = Vector((0, 1, 0))
        for s in (-1, 1):
            o = Vector((s * (w / 2 - .11), 0, 0))
            g.beam("slate", p + o + n * .475, q + o + n * .475, .14, .95, skip="b")
            g.beam("sky_glass", p + o + n * 1.7, q + o + n * 1.7, .06, 1.4, skip="tb")
        g.beam("sky_glass", p + n * 2.44, q + n * 2.44, w, .06, skip="")
        g.beam("glow_cyan", p - n * .30, q - n * .30, .24, .05)
    if d == 2:
        return
    ribs = [(a.lerp(b, i / 8), 3.4) for i in range(9)] + [(b.lerp(c, t), 3.4) for t in (.33, .75)] + [(e, 5.6)]
    for p, w in ribs if d == 0 else ribs[::3]:
        for s in (-1, 1):
            g.beam("chrome", p + Vector((s * (w / 2 + .06), -.1, 0)), p + Vector((s * (w / 2 + .06), 2.5, 0)), .16, .24, skip="b")
        g.beam("chrome", p + Vector((-w / 2 - .1, 2.5, 0)), p + Vector((w / 2 + .1, 2.5, 0)), .24, .16)
    for z in (39.0, 54.0):
        t = (z - a.z) / (b.z - a.z)
        for s in (-1, 1):
            g.beam("concrete", (s * 2.25, Y0, z), (s * 1.5, lerp(a.y, b.y, t) - .3, z), .5, .7, skip="b")


def arcade(g, d):
    """South transit arcade: lets the player spawn area read as a station entrance."""
    if d == 2:
        g.box("concrete", (0, Y0 + 2.3, -24.6), (23.8, 4.6, 5.2))
        return
    g.box("poster_wall", (0, Y0 + 2, -26.5), (22, 4, .6), ao=(.56, 1))
    for x in (-10.5, -3.5, 3.5, 10.5):
        g.prism("concrete", [(x - .4, -23.2), (x + .4, -23.2), (x + .4, -22.4), (x - .4, -22.4)], Y0, Y0 + 4.1, (.56, 1), taper=.8)
    for x in (-7.0, 0.0, 7.0):  # three drum vaults, sweeping spinward
        vault(g, "concrete", x - 3.6, x + 3.6, -27.0, -22.0, Y0 + 4.05, 1.0, (6, 3)[d], .3, d)
    g.box("glow_cyan", (0, Y0 + 4.0, -22.05), (21.4, .1, .1), ao=(1, 1), skip="")
    g.box("slate", (0, Y0 + 6.9, -24.8), (11.2, 3.4, .3), skip="")
    g.sign("bill_jsr", (0, Y0 + 6.9, -24.62), (0, 0, 1), 10.8, 3.1)
    if d == 0:
        for x in (0.0, 7.0):
            g.box("accent", (x, Y0 + .44, -25.6), (2.4, .08, .6), skip="")
            for s in (-.9, .9):
                g.box("slate", (x + s, Y0 + .2, -25.6), (.16, .4, .45))
        for x in (-8.2, -6.8):
            g.box("slate", (x, Y0 + .95, -25.7), (1.1, 1.9, .8))
            g.sign("vending", (x, Y0 + .98, -25.28), (0, 0, 1), 1.0, 1.75)


def rail_dir():
    v = Vector((RAIL_GAP[0] - RAIL_PIVOT[0], 0, RAIL_GAP[1] - RAIL_PIVOT[1]))
    return v.normalized()


def rail_z(x, off=0.0):
    """Centreline z at x, or a line parallel to it (off > 0 is north, towards the hero pad)."""
    t = rail_dir()
    return RAIL_PIVOT[1] + (x - RAIL_PIVOT[0]) * t.z / t.x + off / t.x


def rail_y(x):
    """Deck top in hub space. Level through the station, then a vertical curve up to max_grade measured
    against the curved floor, so a ported rail line continues without a kink."""
    y, n = Y0 + DECK_TOP2 - RAIL["train_lift"], 0
    if x <= PLAT_X1:
        return y
    steps = 64
    h = (x - PLAT_X1) / steps
    for k in range(steps):
        q = PLAT_X1 + (k + .5) * h
        g0 = -PLAT_X1 / FLOOR_R
        local = lerp(g0, RAIL["max_grade"], min(1.0, (q - PLAT_X1) / 16.0))
        y += (local + q / FLOOR_R) * h
    return y


def rail_pt(x, off=0.0, dy=0.0):
    return Vector((x, rail_y(x) + dy, rail_z(x, off)))


def hook():
    p, q = rail_pt(HOOK_X), rail_pt(HOOK_X - .5)
    f = (p - q).normalized()
    return p, f


def floor_y(x, z=0.0):
    return -.95 + x * x / (2 * FLOOR_R)


def station(g, d):
    """Platform between the Outfitter and Repair, level with the terraces, with a spur leaving spinward."""
    if not SPEC["train_loop"]:
        return
    top = Y0 + DECK_TOP2
    S = lambda x: rail_z(x, -PLAT_EDGE)
    N = lambda x: rail_z(x, PLAT_EDGE)
    sl = lambda mat, pts, y0=top - .3, y1=top: g.prism(mat, pts, y0, y1, (.6, 1), skip="")
    for q in platform_slabs():
        sl("concrete", q)
    # track: thin slab through the station (3.1 m headroom under it), box girder beyond
    ty = rail_y(RAIL_X0)
    bed = [(RAIL_X0, S(RAIL_X0)), (PLAT_X1, S(PLAT_X1)), (PLAT_X1, N(PLAT_X1)), (RAIL_X0, N(RAIL_X0))]
    sl("slate", bed, ty - .6, ty)
    xs = [PLAT_X1, 58.0, 64.0, 70.0, HOOK_X] if d < 2 else [PLAT_X1, HOOK_X]
    for xa, xb in zip(xs, xs[1:]):
        wa, wb = [5.0 if x < 74 else RAIL["deck_w"] for x in (xa, xb)]  # narrow between the pads
        loop = lambda dy: [rail_pt(xa, -wa / 2, dy), rail_pt(xb, -wb / 2, dy), rail_pt(xb, wb / 2, dy), rail_pt(xa, wa / 2, dy)]
        g.convex(loop(-RAIL["deck_h"]), loop(0), "concrete", (.6, 1), "")
        if d < 2:
            ia, ib = wa / 2 - .7, wb / 2 - .7
            g.convex([rail_pt(xa, -ia, 0), rail_pt(xb, -ib, 0), rail_pt(xb, ib, 0), rail_pt(xa, ia, 0)],
                     [rail_pt(xa, -ia, .12), rail_pt(xb, -ib, .12), rail_pt(xb, ib, .12), rail_pt(xa, ia, .12)], "slate", (.8, .9), "b")
            for k in (-1, 1):
                g.beam("glow_cyan", rail_pt(xa, k * (wa / 2), -.2), rail_pt(xb, k * (wb / 2), -.2), .12, .2, (1, 1))
    for x in (60.0, 76.0):  # piers: between the pads and just before the hand-off
        c = rail_pt(x)
        g.box("concrete", (c.x, (PIER_FOOT + c.y - 1.5) / 2, c.z), (1.6, c.y - 1.5 - PIER_FOOT, 1.6), -math.atan2(rail_dir().z, rail_dir().x), (.56, 1))
        if d < 2:
            g.box("concrete", (c.x, c.y - 1.9, c.z), (1.8, .9, 4.4), -math.atan2(rail_dir().z, rail_dir().x), (.7, .9), skip="")
    for x, off in STATION_POSTS:
        z = rail_z(x, off)
        foot = Y0 if math.hypot(x, z) < PLAZA_R - 1 else PIER_FOOT
        g.box("concrete", (x, (foot + top - .3) / 2, z), (.6, top - .3 - foot, .6), ao=(.56, 1), skip="bt")
    if d == 2:
        return
    for k in (-1, 1):
        for xa, xb in zip([RAIL_X0] + xs, xs):
            g.beam("chrome", rail_pt(xa, k * RAIL["rail_half_gauge"], .18), rail_pt(xb, k * RAIL["rail_half_gauge"], .18), .16, .12, (.9, 1))
    # platform edges: a lit warning line each side, broken nowhere so it reads from the plaza
    for e, x0 in ((-1, 17.6), (1, RAIL_X0)):
        o = PLAT_EDGE + .22
        g.beam("gold", (x0, top + .01, rail_z(x0, e * o)), (PLAT_X1, top + .01, rail_z(PLAT_X1, e * o)), .28, .03, (1, 1))
        g.beam("glow_warm", (x0, top - .16, rail_z(x0, e * PLAT_EDGE)), (PLAT_X1, top - .16, rail_z(PLAT_X1, e * PLAT_EDGE)), .06, .1, (1, 1))
    # buffer stop
    for k in (-1, 1):
        g.beam("amber", rail_pt(RAIL_X0 + .5, k * .9, 0), rail_pt(RAIL_X0 + .5, k * .9, 1.1), .25, .25, skip="b")
    g.beam("crimson", rail_pt(RAIL_X0 + .5, -1.3, 1.0), rail_pt(RAIL_X0 + .5, 1.3, 1.0), .3, .35)
    # canopies: one wing per side, sloping up away from the track, so trains and the sky stay in view
    for e, x0, x1 in ((-1, 28.5, 51.0), (1, 25.5, 51.0)):
        ia, oa, yi, yo = e * 1.9, e * 5.6, top + 3.3, top + 4.1
        A = [Vector((x0, yi, rail_z(x0, ia))), Vector((x1, yi, rail_z(x1, ia))), Vector((x1, yo, rail_z(x1, oa))), Vector((x0, yo, rail_z(x0, oa)))]
        up = Vector((0, .22, 0))
        g.convex(A, [q + up for q in A], "trim" if e < 0 else "concrete", (.6, 1), "")
        g.beam("glow_warm", A[0] + Vector((0, -.06, 0)), A[1] + Vector((0, -.06, 0)), .16, .1, (1, 1))
        n = 4 if d == 0 else 2
        for i in range(n):
            x = lerp(x0 + 1, x1 - 1, i / (n - 1))
            g.beam("slate", (x, top, rail_z(x, e * 4.3)), (x, top + 3.75, rail_z(x, e * 4.0)), .22, .22, skip="b")
    # station name over the buffer, facing the plaza (the enclosed promenade hangs its own sign)
    if not SPEC["enclosed"]:
        mid = Vector((16.3, top + 2.9, rail_z(16.3)))
        g.box("slate", mid, (.3, 1.7, 5.2), skip="")
        g.sign("bill_jsr", mid + Vector((-.17, 0, 0)), (-1, 0, 0), 4.9, 1.5)
        for k in (-1, 1):
            g.beam("slate", (16.3, top, mid.z + k * 2.3), (16.3, top + 2.1, mid.z + k * 2.3), .2, .2, skip="b")
    for a, b, bays in PLATFORM_RAILS():
        g.railing(a, b, top, bays=bays, detail=d == 0)
    if SPEC["enclosed"]:
        return
    # landings at the head of the two south stairs
    g.box("concrete", (22.7, top - .12, -11.7), (2.0, .24, 2.0), ao=(.68, 1), skip="")
    g.box("concrete", (-22.5, top - .12, -11.55), (2.0, .24, 1.9), ao=(.68, 1), skip="")
    for (a, b) in (((23.6, -12.6), (23.6, -10.7)), ((21.8, -12.6), (23.6, -12.6)), ((-23.4, -12.4), (-23.4, -10.6)), ((-21.6, -12.4), (-23.4, -12.4))):
        g.railing(a, b, top, bays=1, detail=d == 0)
    for a, b, bays in TERRACE_RAILS:
        g.railing(a, b, top, bays=bays, detail=d == 0)
    # footbridge: Provisions terrace to Lounge terrace, so the west stairs reach the platform too
    g.box("concrete", (-19.5, top - .14, 8.95), (2.0, .28, 8.7), ao=(.68, 1), skip="")
    for x in (-20.45, -18.55):
        g.railing((x, 4.6), (x, 13.3), top, bays=4, detail=d == 0)


STATION_POSTS = [(28.5, -4.6), (36.0, -4.6), (44.0, -4.6), (51.0, -4.6), (28.5, 4.6), (36.0, 4.6), (44.0, 4.6), (51.0, 4.6)]


def platform_slabs():
    """Convex footprints in (x, z), all with their top at DECK_TOP2. Also used for collision.
    Enclosed: only the two long platforms; the interior's station deck joins them to its galleries."""
    S = lambda x: rail_z(x, -PLAT_EDGE)
    N = lambda x: rail_z(x, PLAT_EDGE)
    if SPEC["enclosed"]:
        return [[(27.8, rail_z(27.8, -PLAT_OUT)), (PLAT_X1, rail_z(PLAT_X1, -PLAT_OUT)), (PLAT_X1, S(PLAT_X1)), (27.8, S(27.8))],
                [(22.7, N(22.7)), (PLAT_X1, N(PLAT_X1)), (PLAT_X1, rail_z(PLAT_X1, PLAT_OUT)), (22.7, rail_z(22.7, PLAT_OUT))]]
    return [
        [(17.4, 4.6), (27.8, 4.6), (27.8, S(27.8)), (17.4, S(17.4))],                        # against the Outfitter terrace
        [(27.8, rail_z(27.8, -PLAT_OUT)), (PLAT_X1, rail_z(PLAT_X1, -PLAT_OUT)), (PLAT_X1, S(PLAT_X1)), (27.8, S(27.8))],
        [(15.2, 4.9), (17.4, 4.6), (17.4, 10.4), (15.2, 10.4)],                              # concourse behind the buffer
        [(17.4, N(17.4)), (22.7, N(22.7)), (22.7, 11.35), (17.4, 11.35)],                    # clear of Repair's canopy
        [(22.7, N(22.7)), (PLAT_X1, N(PLAT_X1)), (PLAT_X1, rail_z(PLAT_X1, PLAT_OUT)), (22.7, rail_z(22.7, PLAT_OUT))],
        [(22.7, rail_z(22.7, PLAT_OUT)), (25.0, rail_z(25.0, PLAT_OUT)), (25.0, 19.3), (22.7, 19.3)],                            # walkway to Repair's stair head
    ]


TERRACE_RAILS = [
    # Lounge: beside the stair, round the landing, back edges
    ((-20.6, 13.4), (-20.6, 17.4), 2), ((-22.6, 17.6), (-22.6, 19.6), 1), ((-22.6, 19.6), (-20.7, 19.6), 1),
    ((-20.6, 19.8), (-20.6, 23.6), 2), ((-20.6, 23.6), (-8.4, 23.6), 4),
    # Repair: the mirror of it (its landing opens east on to the platform walkway)
    ((20.6, 13.4), (20.6, 17.4), 2), ((20.7, 19.6), (22.7, 19.6), 1), ((20.6, 19.8), (20.6, 23.6), 2), ((20.6, 23.6), (8.4, 23.6), 4),
    # Provisions: beside the stair and the back edges
    ((-17.5, -10.5), (-21.4, -10.5), 2), ((-23.6, -10.5), (-27.7, -10.5), 2), ((-27.7, -10.5), (-27.7, 4.5), 4),
    # Outfitter: plaza front, beside the stair, back edges
    ((17.5, -10.6), (17.5, 4.4), 4), ((17.5, -10.6), (21.6, -10.6), 2), ((23.8, -10.6), (27.7, -10.6), 2), ((27.7, -10.6), (27.7, 4.4), 4),
]


def PLATFORM_RAILS():
    o = PLAT_OUT - .12
    if SPEC["enclosed"]:
        return [((27.9, rail_z(27.9, -o)), (PLAT_X1, rail_z(PLAT_X1, -o)), 6), ((22.8, rail_z(22.8, o)), (PLAT_X1, rail_z(PLAT_X1, o)), 7),
                ((PLAT_X1, rail_z(PLAT_X1, -o)), (PLAT_X1, rail_z(PLAT_X1, -PLAT_EDGE - .1)), 1),
                ((PLAT_X1, rail_z(PLAT_X1, o)), (PLAT_X1, rail_z(PLAT_X1, PLAT_EDGE + .1)), 1)]
    return [((27.9, rail_z(27.9, -o)), (PLAT_X1, rail_z(PLAT_X1, -o)), 6), ((25.1, rail_z(25.1, o)), (PLAT_X1, rail_z(PLAT_X1, o)), 6),
            ((25.0, rail_z(25.0, o)), (25.0, 19.3), 2), ((25.0, 19.3), (22.7, 19.3), 1), ((22.8, 17.4), (22.8, 11.5), 2),
            ((22.7, 11.3), (17.5, 11.3), 2), ((17.5, 10.4), (15.2, 10.4), 1), ((15.2, 10.4), (15.2, 4.9), 2), ((15.2, 4.9), (17.4, 4.6), 1), ((17.5, 10.4), (17.5, 11.3), 1),
            ((PLAT_X1, rail_z(PLAT_X1, -o)), (PLAT_X1, rail_z(PLAT_X1, -PLAT_EDGE - .1)), 1),
            ((PLAT_X1, rail_z(PLAT_X1, o)), (PLAT_X1, rail_z(PLAT_X1, PLAT_EDGE + .1)), 1)]


def bazaar(g, d):
    """Loose stalls and totems: boxes and signage."""
    if d == 2:
        return
    for x, z, r, m in ((11.0, -6.5, -TAU * .36, "bill_dct"), (-11.0, -6.5, TAU * .36, "bill_atlantis"), (-5.8, 8.2, TAU * .5, "bill_berth")):
        f = Vector((math.sin(r), 0, math.cos(r)))
        g.box("slate", (x, Y0 + .45, z), (2.9, .9, .65), r)
        g.box("chrome", (x, Y0 + 1.75, z), (2.8, 1.7, .26), r, skip="")
        for s in (-1, 1):
            g.sign(m, Vector((x, Y0 + 1.75, z)) + f * (.15 * s), f * s, 2.55, 1.35)
    if d:
        return
    rnd = random.Random(SPEC["seed"])
    # Same seed, same clutter. Only in the strips the NPC loops do not cross.
    for x, z in ((-16.4, -8.9), (-16.6, 3.4), (16.2, -8.4), (16.4, 2.8)):
        if x > 0:
            x += .9 if z > 0 else 0
        rot = rnd.uniform(-.25, .25)
        g.box("slate", (x, Y0 + .12, z), (1.7, .2, 1.3), rot)
        for k in range(rnd.randint(2, 3)):
            s = rnd.uniform(.5, .75)
            g.box(rnd.choice(("amber", "trim", "crimson")), (x - .5 + k * .55, Y0 + .22 + s / 2, z + rnd.uniform(-.25, .25)), (s * .8, s, s * .8), rot)


STATIC = {
    "Plaza": plaza, "Parapet": parapet, "Fountain": fountain, "Planters": planters, "Provisions": provisions,
    "Outfitter": outfitter, "Lounge": lounge, "RepairTower": repair_tower, "Gate": gate, "Gangway": gangway,
    "Arcade": arcade, "Station": station, "Bazaar": bazaar,
}


# ---------------------------------------------------------------- collision footprints

def collision():
    """(name, Geo) boxes and cylinders only (collision_mode = footprint)."""
    out = []

    def add(name, fn):
        g = Geo()
        fn(g)
        out.append((name, g))

    B = lambda c, s, rot=0.0: (lambda g: g.box("slate", c, s, rot, skip=""))
    C = lambda c, r, y0, y1, n=16: (lambda g: g.cyl("slate", c, r, y0, y1, n, skip=""))
    R = lambda p, q, w, h: (lambda g: g.beam("slate", p, q, w, h))
    add("Plaza", C((0, 0), PLAZA_R, SKIRT_Y, Y0, 24))
    n = SPEC["bridge_count"]
    for i in range(n):
        a = TAU * i / n
        p = polar(a, 46.25, (Y0 + SKIRT_Y) / 2)
        add(f"Bridge{i:02d}", B(p, (BRIDGE_W, Y0 - SKIRT_Y, 19), a))
        for s in (-1, 1):
            q = polar(a, 46.25, Y0 + .7) + Vector((math.cos(a), 0, -math.sin(a))) * (s * 2.65)
            add(f"BridgeRail{i:02d}{'LR'[s > 0]}", B(q, (.3, 1.4, 18), a))
        am = TAU * (i + .5) / n
        if SPEC["enclosed"]:
            continue
        # parapet as three chords per bay
        gap = (BRIDGE_W + .5) / PLAZA_R
        for k in range(3):
            span = TAU / n - gap
            ak = TAU * i / n + gap / 2 + span * (k + .5) / 3
            add(f"Parapet{i:02d}{k}", B(polar(ak, PLAZA_R - .4, Y0 + .7), (span / 3 * PLAZA_R, 1.4, .6), ak))
        lp = polar(am, PLAZA_R - 1.6)
        if not (i == 2 and SPEC["train_loop"]):
            add(f"Lamp{i:02d}", C((lp.x, lp.z), .3, Y0, Y0 + 3, 6))
    for i in range(SPEC["pad_count"]):
        a = TAU * i / SPEC["pad_count"]
        dd, rr = (SPEC["hero_pad_dist_m"], SPEC["hero_pad_radius_m"]) if i == 0 else (SPEC["pad_dist_m"], SPEC["pad_radius_m"])
        c = polar(a, dd)
        add(f"Pad{i:02d}", C((c.x, c.z), rr, SKIRT_Y, Y0, 16 if i else 24))
    lv = Y0 + DECK_TOP2

    def ramp(p0, p1, w):
        p0, p1 = Vector(p0), Vector(p1)
        d = Vector((p1.x - p0.x, 0, p1.z - p0.z)).normalized()
        sd = Vector((d.z, 0, -d.x)) * (w / 2)
        topl = [p0 - sd, p0 + sd, p1 + sd, p1 - sd]
        dn3 = Vector((0, -.3, 0))
        return lambda g: g.convex([q + dn3 for q in topl], topl, "slate", skip="")
    if SPEC["enclosed"]:
        _gangway_and_rail_collision(add, B, R, ramp, lv)
        return out
    add("Fountain", C((.5, 0), 6.5, Y0, Y0 + 1.1, 12))
    for sx in (-1, 1):
        for sz in (-1, 1):
            t = f"{'PM'[sx < 0]}{'PM'[sz < 0]}"
            add(f"Planter{t}", B((sx * 10.5, Y0 + .25, sz * 10.5), (4.2, .5, 4.2)))
            add(f"Post{t}", B((sx * 14.2, Y0 + 1.2, sz * 6.4), (.6, 2.4, 1.3)))

    def room(nm, x0, x1, z0, z1, h, side, door):
        cx, cz, y = (x0 + x1) / 2, (z0 + z1) / 2, Y0 + h / 2
        if side in ("+x", "-x"):
            bx, fx = (x0 + .25, x1 - .2) if side == "+x" else (x1 - .25, x0 + .2)
            add(nm + "Back", B((bx, y, cz), (.5, h, z1 - z0)))
            add(nm + "L", B((cx, y, z0 + .25), (x1 - x0, h, .5)))
            add(nm + "R", B((cx, y, z1 - .25), (x1 - x0, h, .5)))
            for k, (za, zb) in enumerate(((z0, door[0]), (door[1], z1))):
                add(f"{nm}Front{k}", B((fx, y, (za + zb) / 2), (.4, h, zb - za)))
        else:
            add(nm + "Back", B((cx, y, z1 - .25), (x1 - x0, h, .5)))
            add(nm + "L", B((x0 + .25, y, cz), (.5, h, z1 - z0)))
            add(nm + "R", B((x1 - .25, y, cz), (.5, h, z1 - z0)))
            for k, (xa, xb) in enumerate(((x0, door[0]), (door[1], x1))):
                add(f"{nm}Front{k}", B(((xa + xb) / 2, y, z0 + .2), (xb - xa, h, .4)))

    room("Prov", -27.5, -18, -10.5, 4.5, 4.0, "+x", (-5, -1))
    room("Outf", 18, 27.5, -10.5, 4.5, 4.0, "-x", (-5, -1))
    room("Loun", -20.5, -8.5, 13.5, 23.5, 4.0, "-z", (-16.5, -12.5))
    room("Rep", 8.5, 20.5, 13.5, 23.5, 4.0, "-z", (9.0, 15.9))
    for nm, c, s in (("ProvRoof", (-22.6, Y0 + 4.08, -3), (10.4, .24, 15.2)), ("OutfRoof", (22.6, Y0 + 4.08, -3.05), (10.4, .24, 15.3)),
                     ("LounRoof", (-14.5, Y0 + 4.08, 18.5), (12.4, .24, 10.4)), ("RepRoof", (14.5, Y0 + 4.08, 18.5), (12.4, .24, 10.4)),
                     ("LounLand", (-21.7, Y0 + 4.08, 18.6), (2.0, .24, 2.2)), ("RepLand", (21.7, Y0 + 4.08, 18.6), (2.0, .24, 2.2)),
                     ("ProvUp", (-23.4, Y0 + 5.8, -5.6), (7.6, 3.2, 7.2)), ("ProvUp2", (-23.9, Y0 + 5.45, 1.4), (6.4, 2.5, 5.4)), ("OutfUp", (23.2, Y0 + 6.1, -3), (8.2, 3.8, 13)),
                     ("LounUp", (-16, Y0 + 5.7, 20.8), (7, 3, 4.6)), ("RepUp", (15.5, Y0 + 5.7, 19.2), (5.8, 3, 5.2)),
                     ("Counter0", (-20.4, Y0 + .55, 2.2), (1.1, 1.1, 3)), ("Counter1", (21.2, Y0 + .55, -3), (1.1, 1.1, 5.2)),
                     ("Counter2", (-14.5, Y0 + .55, 20.6), (5.8, 1.1, 1.1)), ("Counter3", (12.2, Y0 + .55, 20.6), (4.6, 1.1, 1)),
                     ("Shelf0", (-26.4, Y0 + 1.25, -3), (.85, 2.5, 11)), ("Shelf1", (-23.6, Y0 + .9, -4.4), (3, 1.8, 3.6)),
                     ("Arcade", (0, Y0 + 2, -26.5), (22, 4, .6)), ("Skybridge", (0, Y0 + 4.06, 19), (17.2, .28, 3.8)),
                     ("GateL", (-8, Y0 + 2, 19), (1.1, 4, 3.6)), ("GateR", (8, Y0 + 2, 19), (1.1, 4, 3.6))):
        add(nm, B(c, s))
    for z in (20.4, 22.6):
        add(f"Tank{int(z)}", C((21.9, z), .95, Y0, Y0 + 3.2, 8))
    for k, z in enumerate((-10.0, -5.3, -.7, 4.0)):
        add(f"Fin{k}", B((15.9, Y0 + 2.2, z), (1.4, 4.4, .6)))
    for k, x in enumerate((-10.5, -3.5, 3.5, 10.5)):
        add(f"ArcCol{k}", B((x, Y0 + 2, -22.8), (.8, 4, .8)))
    for k, (x, z, r) in enumerate(((11.0, -6.5, -TAU * .36), (-11.0, -6.5, TAU * .36), (-5.8, 8.2, TAU * .5))):
        add(f"Totem{k}", B((x, Y0 + 1.3, z), (2.9, 2.6, .65), r))
    # Stair ramps, gangway. The top face runs exactly from edge to edge: any lip where a ramp meets its
    # slab stops the player's capsule (seen in game 2026-11-22), so these are not offset beams.
    # (foot, slab edge the ramp must reach)
    for nm, foot, edge in (("StairProv", (-15.4, -11.5), (-21.5, -11.5)), ("StairOutf", (15.4, -11.7), (21.7, -11.7)),
                           ("StairLoun", (-21.7, 11.4), (-21.7, 17.5)), ("StairRep", (21.7, 11.4), (21.7, 17.5)),
                           ("StairGateL", (-6, 10.7), (-6, 17.1)), ("StairGateR", (6, 10.7), (6, 17.1))):
        add(nm, ramp((foot[0], Y0, foot[1]), (edge[0], lv, edge[1]), 2.0))
    a, b, e = Vector((0, lv, 20.9)), Vector((0, Y0 + SHIP_JET_Y, 56.5)), Vector((0, Y0 + SHIP_JET_Y, 70))
    add("Ramp", ramp(a, b, 3.4))
    add("Jetway", ramp(b, e, 3.4))
    for s in (-1, 1):
        o = Vector((s * 1.65, 1.2, 0))
        add(f"RampRail{'LR'[s > 0]}", R(a + o, b + o, .22, 2.4))
        add(f"JetRail{'LR'[s > 0]}", R(b + o, e + o, .22, 2.4))
        add(f"SkyN{'LR'[s > 0]}", B((s * 5.1, Y0 + 4.75, 20.8), (6.8, 1.1, .15)))
        add(f"SkyS{'LR'[s > 0]}", B((s * 7.8, Y0 + 4.75, 17.2), (1.4, 1.1, .15)))
    add("SkySC", B((0, Y0 + 4.75, 17.2), (9.8, 1.1, .15)))
    if SPEC["train_loop"]:
        top = Y0 + DECK_TOP2
        for k, q in enumerate(platform_slabs()):
            add(f"Platform{k}", lambda g, q=q: g.prism("slate", q, top - .3, top, skip=""))
        ty = rail_y(RAIL_X0)
        bed = [(RAIL_X0, rail_z(RAIL_X0, -PLAT_EDGE)), (PLAT_X1, rail_z(PLAT_X1, -PLAT_EDGE)),
               (PLAT_X1, rail_z(PLAT_X1, PLAT_EDGE)), (RAIL_X0, rail_z(RAIL_X0, PLAT_EDGE))]
        add("TrackBed", lambda g: g.prism("slate", bed, ty - .6, ty, skip=""))
        for k, (a, b, _n) in enumerate(PLATFORM_RAILS()):
            add(f"PlatRail{k:02d}", R((a[0], top + .55, a[1]), (b[0], top + .55, b[1]), .12, 1.1))
        old = [((-17.5, -10.4), (-17.5, 4.4), 0), ((-17.5, 4.5), (-18.5, 4.5), 0), ((-20.5, 4.5), (-27.7, 4.5), 0),
               ((-18.5, 13.4), (-8.5, 13.4), 0), ((-8.5, 13.4), (-8.5, 17.0), 0), ((-8.5, 21.0), (-8.5, 23.4), 0),
               ((8.5, 13.4), (20.4, 13.4), 0), ((8.5, 13.4), (8.5, 17.0), 0), ((8.5, 21.0), (8.5, 23.4), 0)]
        for k, (a, b, _n) in enumerate(TERRACE_RAILS + old):  # terrace edges had no collision before
            add(f"TerrRail{k:02d}", R((a[0], top + .55, a[1]), (b[0], top + .55, b[1]), .1, 1.1))
        add("TrackEnd", R(rail_pt(PLAT_X1 + .2, -2.5, 1.2), rail_pt(PLAT_X1 + .2, 2.5, 1.2), .2, 2.6))
        add("OutfLand", B((22.7, top - .12, -11.7), (2.0, .24, 2.0)))
        add("ProvLand", B((-22.5, top - .12, -11.55), (2.0, .24, 1.9)))
        add("Footbridge", B((-19.5, top - .14, 8.95), (2.0, .28, 8.9)))
        for k, x in enumerate((-20.45, -18.55)):
            add(f"FootRail{k}", B((x, top + .55, 8.95), (.12, 1.1, 8.7)))
        for k, (x, off) in enumerate(STATION_POSTS[:2] + STATION_POSTS[4:6]):
            add(f"StPost{k}", B((x, Y0 + 2, rail_z(x, off)), (.6, 4, .6)))
    return out


def _gangway_and_rail_collision(add, B, R, ramp, lv):
    """What the enclosed kit still collides with: the boarding ramp and jetway, the rail platforms."""
    a, b, e = Vector((0, lv, 20.9)), Vector((0, Y0 + SHIP_JET_Y, 56.5)), Vector((0, Y0 + SHIP_JET_Y, 70))
    add("Ramp", ramp(a, b, 3.4))
    add("Jetway", ramp(b, e, 3.4))
    for s in (-1, 1):
        o = Vector((s * 1.65, 1.2, 0))
        add(f"RampRail{'LR'[s > 0]}", R(a + o, b + o, .22, 2.4))
        add(f"JetRail{'LR'[s > 0]}", R(b + o, e + o, .22, 2.4))
    if not SPEC["train_loop"]:
        return
    top = Y0 + DECK_TOP2
    for k, q in enumerate(platform_slabs()):
        add(f"Platform{k}", lambda g, q=q: g.prism("slate", q, top - .3, top, skip=""))
    ty = rail_y(RAIL_X0)
    bed = [(RAIL_X0, rail_z(RAIL_X0, -PLAT_EDGE)), (PLAT_X1, rail_z(PLAT_X1, -PLAT_EDGE)),
           (PLAT_X1, rail_z(PLAT_X1, PLAT_EDGE)), (RAIL_X0, rail_z(RAIL_X0, PLAT_EDGE))]
    add("TrackBed", lambda g: g.prism("slate", bed, ty - .6, ty, skip=""))
    for k, (p, q, _n) in enumerate(PLATFORM_RAILS()):
        add(f"PlatRail{k:02d}", R((p[0], top + .55, p[1]), (q[0], top + .55, q[1]), .12, 1.1))
    add("TrackEnd", R(rail_pt(PLAT_X1 + .2, -2.5, 1.2), rail_pt(PLAT_X1 + .2, 2.5, 1.2), .2, 2.6))
    for k, (x, off) in enumerate(STATION_POSTS[:2] + STATION_POSTS[4:6]):
        add(f"StPost{k}", B((x, Y0 + 2, rail_z(x, off)), (.6, 4, .6)))


# ---------------------------------------------------------------- build

def build(export=True):
    old = bpy.data.scenes.get(SCENE_NAME)
    if old:
        for o in list(old.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        sc = old
    else:
        sc = bpy.data.scenes.new(SCENE_NAME)
    if bpy.context.window:
        bpy.context.window.scene = sc
    for m in [m for m in bpy.data.meshes if m.users == 0]:
        bpy.data.meshes.remove(m)
    sc.unit_settings.system = "METRIC"

    def link(name, me, parent=None, loc=(0, 0, 0), rot=0.0):
        o = bpy.data.objects.new(name, me)
        sc.collection.objects.link(o)
        o.parent = parent
        o.location = (loc[0], -loc[2], loc[1])
        o.rotation_euler = (0, 0, rot)  # a turn about Godot +Y is a turn about Blender +Z
        return o

    root = link("PromenadeKit", None)
    for k, v in SPEC.items():
        root["spec_" + k] = v
    roots = {t: link(f"LOD{t}", None, root) for t in range(3)}
    roots["col"] = link("Collision", None, root)

    def mk(name, fn, *a, **kw):
        g = Geo()
        fn(g, *a, **kw)
        return g.to_mesh(name, SPEC["seed"]) if g.faces else None

    nb, np_ = SPEC["bridge_count"], SPEC["pad_count"]
    hd, hr = SPEC["hero_pad_dist_m"], SPEC["hero_pad_radius_m"]
    for d in range(3):
        for nm, fn in STATIC.items():
            if SPEC["enclosed"] and nm in ENCLOSED_SKIP:
                continue
            me = mk(f"{nm}__LOD{d}", fn, d)
            if me:
                link(me.name, me, roots[d])
        br, bh = mk(f"Bridge__LOD{d}", bridge, d), mk(f"BridgeHero__LOD{d}", bridge, d, hero=True)
        for i in range(nb):
            link(f"Bridge{i:02d}__LOD{d}", bh if i == 0 else br, roots[d], rot=TAU * i / nb)
        plain = mk(f"Pad__LOD{d}", pad, d, SPEC["pad_radius_m"])
        for i in range(np_):
            a = TAU * i / np_
            if i == 0:
                me, c = mk(f"PadHero__LOD{d}", pad, d, hr, hero=True), polar(0, hd)
            else:
                c = polar(a, SPEC["pad_dist_m"])
                hc = Vector((-c.x, hd - c.z))
                need = hr + PAD_RIM + .6
                if hc.length < need + SPEC["pad_radius_m"] + PAD_RIM:
                    # world-aligned local frame for trimmed pads, so no rotation below
                    me = mk(f"PadTrim{i:02d}__LOD{d}", pad, d, SPEC["pad_radius_m"], cut=(hc, need))
                    link(f"Pad{i:02d}__LOD{d}", me, roots[d], c)
                    continue
                me = plain
            link(f"Pad{i:02d}__LOD{d}", me, roots[d], c)
    for nm, g in collision():
        o = link(f"COL_{nm}-convcolonly", g.to_mesh(f"COL_{nm}", 0), roots["col"])
        o.display_type = "WIRE"
        o.hide_render = True

    if SPEC["train_loop"]:
        p, f = hook()
        m = bpy.data.objects.new("RAIL_HOOK", None)
        sc.collection.objects.link(m)
        m.parent = root
        m.empty_display_type, m.empty_display_size = "SINGLE_ARROW", 6.0
        z = Vector((f.x, -f.z, f.y))                     # Godot +Z of the marker = travel direction (spinward)
        x = Vector((0, 0, 1)).cross(z).normalized()      # Blender frame; exporter maps (x, y, z) -> (x, z, -y)
        up = z.cross(x)
        m.matrix_world = Matrix.Translation((p.x, -p.z, p.y)) @ Matrix((x, -z, up)).transposed().to_4x4()
        for k, v in RAIL.items():
            m["rail_" + k] = v
        m["rail_forward"] = list(f)
        m["rail_height_over_floor_m"] = p.y - floor_y(p.x)
        m["rail_centerline"] = [c for q in (rail_pt(RAIL_X0), rail_pt(PLAT_X1), p) for c in q]
        # Centreline from the buffer stop to the hook, for the generated line's train to follow
        n_pts = 16
        for k in range(n_pts):
            q = rail_pt(lerp(RAIL_X0, HOOK_X, k / (n_pts - 1)))
            mk_pt = bpy.data.objects.new(f"RAIL_P{k:02d}", None)
            sc.collection.objects.link(mk_pt)
            mk_pt.parent = root
            mk_pt.location = (q.x, -q.z, q.y)
        print("RAIL_HOOK", [round(c, 2) for c in p], "fwd", [round(c, 3) for c in f], "over floor", round(p.y - floor_y(p.x), 2))

    tris = lambda o: sum(len(p.vertices) - 2 for p in o.data.polygons)
    for d in range(3):
        obs = [o for o in sc.objects if o.type == "MESH" and o.name.endswith(f"__LOD{d}")]
        uniq = {o.data.name: tris(o) for o in obs}
        print(f"LOD{d}: placed tris {sum(tris(o) for o in obs)}, unique {sum(uniq.values())}, objects {len(obs)}")
    print("collision shapes", sum(o.name.startswith("COL_") for o in sc.objects))

    if export:
        for o in sc.objects:
            o.hide_set(False)
        logging.disable(logging.WARNING)  # one line per primitive otherwise
        bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_active_scene=True, export_yup=True,
                                  export_apply=False, export_extras=True, export_vertex_color="ACTIVE",
                                  export_active_vertex_color_when_no_material=True, export_lights=False, export_cameras=False)
        logging.disable(logging.NOTSET)
        bpy.data.libraries.write(OUT_BLEND, {sc}, fake_user=True, compress=True)
        print("wrote", OUT_GLB, os.path.getsize(OUT_GLB), OUT_BLEND, os.path.getsize(OUT_BLEND))
    return sc


if __name__ == "__main__":
    build(export=globals().get("KIT_EXPORT", True))
