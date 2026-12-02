"""Ship interior v4: the Main Bridge (Deck 1, room 3), Okura x Star Trek, fully bespoke - no kit pieces.

Trek layout, Okura finish:
  - command chair on a low dais facing the nose, two low armchairs beside it
  - helm and ops consoles either side of the holo projector (BridgeStation's scanner sits on it)
  - walnut horseshoe tactical rail behind the chair; tactical stands at the end of the aisle between the lifts
  - science / engineering stations and the dedication plaque on the aft wall
  - walnut slat walls, kumiko-lit transoms over the windows, burnt orange carpet, cream upholstery, brass, lacquer
  - over the chair, where Trek has its skylight: a glowing paper disc behind a kumiko lattice in a walnut valance
  - the two lift surrounds, their cars' top and their sliding doors are part of this room (style v4 doors)

Game anchors kept from the Trek meta (bridge_anchor): chair (0, 26.3) Blender, eye 1.36 m above the deck, scanner
at (0, 27.55) 1.05 m up, holo screen just inside the nose glass. Frame as tools/build_trek_interior_blender.py: plan
(x, z) -> Blender (x, -z); Deck 1 = level 5, floor at 4 * 3.5 = 14.0 m.

Passes (run one by one in a live Blender to review, or all at once headless):
  pass1()  silhouette (clay)   pass2()  insets, trims, screens, greebles   pass3()  UV + textures
  blender -b --factory-startup -P tools/build_v4_bridge_blender.py -- [--samples N] [--no-renders]
"""
from __future__ import annotations

import math
import os
import sys

import bpy

sys.path.insert(0, "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port/tools")
import v4_room_common as R  # noqa: E402

OUT_GLB = os.path.join(R.PROJECT, "assets/models/interiors/v4_bridge.glb")
OUT_META = os.path.join(R.PROJECT, "data/deckplans/v4_bridge_meta.json")
SHOT_DIR = os.path.join(R.PROJECT, "docs/screens/interior_v4")
BLEND = os.path.join(R.PROJECT, "backups/interior_v4_work/v4_bridge.blend")

LEVEL = 5
Z0 = (LEVEL - 1) * 3.5
CEIL = Z0 + 3.32
SILL, GLASS_TOP = 0.85, 2.75
CHAIR = (0.0, 26.3)
DAIS_H = 0.07
SCANNER = (0.0, 27.55)

# Room 3's outline smoothed inside the deckplan's 1 m steps (Blender x, y), counter-clockwise from aft-right.
OUTLINE = [(3.0, 18.0), (3.0, 19.0), (5.0, 21.0), (5.0, 25.0), (2.0, 27.0), (1.0, 28.0),
           (-1.0, 28.0), (-2.0, 27.0), (-5.0, 25.0), (-5.0, 21.0), (-3.0, 19.0), (-3.0, 18.0)]
WINDOW_EDGES = set(range(1, 10))     # deckplan window_walls_m: all of the dome except the aft wall and its returns
LIFTS = {"S": (1.0, 3.0), "P": (-3.0, -1.0)}   # x span; y 21..24; doors on the aft face (y 21)
LIFT_Y = (21.0, 24.0)
WT = 0.2                              # lift wall thickness, centred on the deckplan line


def _lift_walls(x0, x1, name):
    y0, y1 = LIFT_Y
    h = WT / 2
    door_w = 1.6
    cx = (x0 + x1) / 2
    # Pieces butt against each other (no overlapping coplanar faces to z-fight): the front wall runs the full width,
    # the side walls stop at it, the aft returns sit between the side walls and the doorway.
    walls = [R.rect(x0 - h, y0 - h, x0 + h, y1 - h), R.rect(x1 - h, y0 - h, x1 + h, y1 - h),
             R.rect(x0 - h, y1 - h, x1 + h, y1 + h),
             R.rect(x0 + h, y0 - h, cx - door_w / 2, y0 + h), R.rect(cx + door_w / 2, y0 - h, x1 - h, y0 + h)]
    for k, poly in enumerate(walls):
        R.prism(poly, Z0, CEIL, "walnut_slats", name=f"Lift{name}Wall{k}", grid=1.1)
        R.col(poly, Z0, CEIL)
    R.prism(R.rect(cx - door_w / 2, y0 - h, cx + door_w / 2, y0 + h), Z0 + 2.45, CEIL, "walnut_slats", name=f"Lift{name}Header")
    # Car interior: cream panels on the three closed sides and the aft returns.
    i0, i1 = x0 + h, x1 - h
    for poly in (R.rect(i0, y0 + h, i0 + 0.02, y1 - h), R.rect(i1 - 0.02, y0 + h, i1, y1 - h), R.rect(i0, y1 - h - 0.02, i1, y1 - h)):
        R.prism(poly, Z0, CEIL, "plaster", name=f"Lift{name}Car")


def pass1():
    """Silhouette: floor with the two lift shafts open, ceiling, hull walls and windows, lifts, the big furniture."""
    floor = R.prism(OUTLINE, Z0 - 0.06, Z0, "carpet", name="Floor", caps=(False, True))
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(floor.data)
    for _name, (x0, x1) in LIFTS.items():
        # cut the shaft opening out of the floor (the lift climb volume runs through it)
        cut = R.rect(x0 + WT / 2, LIFT_Y[0] + WT / 2, x1 - WT / 2, LIFT_Y[1] - WT / 2)
        for axis, val in ((0, cut[0][0]), (0, cut[1][0]), (1, cut[0][1]), (1, cut[2][1])):
            no = [0, 0, 0]
            no[axis] = 1
            co = [0, 0, 0]
            co[axis] = val
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=co, plane_no=no)
        dead = [f for f in bm.faces if cut[0][0] < f.calc_center_median().x < cut[1][0] and cut[0][1] < f.calc_center_median().y < cut[2][1]]
        bmesh.ops.delete(bm, geom=dead, context="FACES")
    R.grid_cut(bm, 0.6)
    bm.to_mesh(floor.data)
    bm.free()
    colf = R.link(bpy.data.objects.new("V4_BridgeFloor-colonly", floor.data.copy()), "col")
    colf.data.materials.clear()

    R.prism(OUTLINE, CEIL, CEIL + 0.06, "plaster", name="Ceiling", grid=1.0, caps=(True, False))

    n = len(OUTLINE)
    for i in range(n):
        p, q = OUTLINE[i], OUTLINE[(i + 1) % n]
        L = math.hypot(q[0] - p[0], q[1] - p[1])
        nx, ny = (q[1] - p[1]) / L, -(q[0] - p[0]) / L
        R.col([p, q, (q[0] + nx * 0.3, q[1] + ny * 0.3), (p[0] + nx * 0.3, p[1] + ny * 0.3)], Z0 - 0.3, CEIL)
        if i in WINDOW_EDGES:
            R.window_wall(p, q, i, Z0, CEIL, SILL, GLASS_TOP)
        else:
            R.strip(p, q, 0.0, 0.3, Z0, CEIL, "walnut_slats", name=f"Wall{i}", grid=1.1)

    for name, (x0, x1) in LIFTS.items():
        _lift_walls(x0, x1, name)

    # Dais and command chair
    cx, cy = CHAIR
    pr = lambda w, h, c: [(cx - w, cy - h + c), (cx - w + c, cy - h), (cx + w - c, cy - h), (cx + w, cy - h + c),
                          (cx + w, cy + h - c), (cx + w - c, cy + h), (cx - w + c, cy + h), (cx - w, cy + h - c)]
    R.prism(pr(1.12, 0.96, 0.36), Z0, Z0 + DAIS_H - 0.006, "brass", name="Dais")
    R.prism(pr(1.08, 0.92, 0.35), Z0 + DAIS_H - 0.006, Z0 + DAIS_H, "carpet_dk", name="DaisTop")
    R.col(pr(1.12, 0.96, 0.36), Z0, Z0 + DAIS_H)
    z = Z0 + DAIS_H
    R.prism(R.circle(cx, cy, 0.32, 10), z, z + 0.12, "walnut", name="ChairFoot")
    R.prism(R.circle(cx, cy, 0.08, 8), z + 0.12, z + 0.38, "brass", name="ChairStem")
    R.prism(R.rrect(cx, cy + 0.02, 0.70, 0.64, 0.10), z + 0.38, z + 0.53, "cream", name="ChairSeat")
    R.prism(R.rrect(cx, cy - 0.31, 0.66, 0.16, 0.06), z + 0.53, z + 1.24, "cream", name="ChairBack")
    R.prism(R.rrect(cx, cy - 0.40, 0.72, 0.06, 0.0), z + 0.42, z + 1.30, "walnut", name="ChairShell")
    for s in (-1, 1):
        R.prism(R.rrect(cx + s * 0.42, cy + 0.02, 0.13, 0.60, 0.04), z + 0.40, z + 0.68, "walnut", name="ChairArm")
    R.col(R.circle(cx, cy, 0.42, 8), Z0, z + 1.0)
    for s in (-1, 1):   # first officer / counsellor: low Okura armchairs
        ax, ay = cx + s * 1.25, cy - 0.25
        R.prism(R.rrect(ax, ay, 0.60, 0.58, 0.0), z + 0.02, z + 0.18, "walnut", name="SideChairBase")
        R.prism(R.rrect(ax, ay + 0.02, 0.58, 0.56, 0.10), z + 0.18, z + 0.38, "cream", name="SideChairSeat")
        R.prism(R.rrect(ax, ay - 0.24, 0.58, 0.13, 0.05), z + 0.38, z + 0.78, "cream", name="SideChairBack")
        for t in (-1, 1):
            R.prism(R.rrect(ax + t * 0.32, ay, 0.06, 0.60, 0.0), z + 0.18, z + 0.52, "walnut", name="SideChairArm")
        R.col(R.rrect(ax, ay, 0.68, 0.64, 0.0), Z0, z + 0.45)

    # Helm (starboard) and ops (port): low curved consoles around the chair, the scanner between them
    for a0, a1 in ((40, 78), (102, 140)):
        poly = R.annulus(cx, cy, 1.22, 1.52, math.radians(a0), math.radians(a1), 10)
        R.prism(poly, Z0, Z0 + 0.68, "trim", name="HelmBody")
        R.prism(R.annulus(cx, cy, 1.18, 1.56, math.radians(a0 - 1.5), math.radians(a1 + 1.5), 10), Z0 + 0.68, Z0 + 0.72, "lacquer", name="HelmTop")
        R.col(poly, Z0, Z0 + 0.72)
    sx_, sy_ = SCANNER
    R.prism(R.circle(sx_, sy_, 0.16, 8), Z0, Z0 + 0.88, "walnut", name="ScannerColumn")
    R.prism(R.circle(sx_, sy_, 0.21, 12), Z0 + 0.88, Z0 + 0.92, "lacquer", name="ScannerCap")
    R.col(R.circle(sx_, sy_, 0.21, 8), Z0, Z0 + 0.92)

    # Horseshoe tactical rail behind the chair (walnut, brass cap)
    a0, a1 = math.radians(200), math.radians(340)
    rail = R.annulus(cx, cy, 1.86, 2.04, a0, a1, 20)
    R.prism(rail, Z0, Z0 + 0.98, "walnut_slats", name="Rail")
    R.prism(R.annulus(cx, cy, 1.83, 2.07, a0 - 0.01, a1 + 0.01, 20), Z0 + 0.98, Z0 + 1.02, "walnut", name="RailCap")
    R.prism(R.annulus(cx, cy, 2.07, 2.085, a0 - 0.01, a1 + 0.01, 20), Z0 + 0.975, Z0 + 1.015, "brass", name="RailCapEdge")
    R.col(R.annulus(cx, cy, 1.83, 2.07, a0, a1, 10), Z0, Z0 + 1.02)
    R.prism(R.annulus(cx, cy, 1.84, 2.26, math.radians(254), math.radians(286), 6), Z0 + 1.02, Z0 + 1.07, "lacquer", name="TacticalTop")

    # Aft wall: science and engineering stations either side of the plaque
    for s in (-1, 1):
        x0, x1 = sorted((s * 0.55, s * 2.7))
        R.prism(R.rrect((x0 + x1) / 2, 18.47, x1 - x0, 0.54, 0.0), Z0, Z0 + 0.95, "trim", name="AftConsole")
        R.prism(R.rrect((x0 + x1) / 2, 18.49, x1 - x0 + 0.06, 0.6, 0.0), Z0 + 0.95, Z0 + 0.99, "lacquer", name="AftConsoleTop")
        R.col(R.rrect((x0 + x1) / 2, 18.49, x1 - x0 + 0.06, 0.6, 0.0), Z0, Z0 + 0.99)

    # Side benches under the beam windows
    for i in (2, 8):
        p, q = OUTLINE[i], OUTLINE[i + 1]
        R.strip(p, q, -0.5, 0.0, Z0, Z0 + 0.42, "walnut", name=f"Bench{i}")
        R.strip(p, q, -0.48, -0.03, Z0 + 0.42, Z0 + 0.50, "cream", name=f"BenchCushion{i}")
        L = math.hypot(q[0] - p[0], q[1] - p[1])
        nx, ny = (q[1] - p[1]) / L, -(q[0] - p[0]) / L
        R.col([(p[0] - nx * 0.5, p[1] - ny * 0.5), (q[0] - nx * 0.5, q[1] - ny * 0.5), q, p], Z0, Z0 + 0.5)

    # Skylight valance over the chair
    R.prism(R.annulus(cx, cy, 1.55, 1.72, 0, 2 * math.pi, 40), CEIL - 0.24, CEIL, "walnut", name="Valance")
    R.clay()


def pass2():
    """Detail: kumiko on the transoms, lit skylight lattice, screens inset in every console, trims, lift doors."""
    n = len(OUTLINE)
    for i in WINDOW_EDGES:
        R.window_kumiko(OUTLINE[i], OUTLINE[(i + 1) % n], i, Z0, CEIL, GLASS_TOP)
    cx, cy = CHAIR
    # Paper skylight and its kumiko grid
    R.prism(R.circle(cx, cy, 1.54, 40), CEIL - 0.03, CEIL - 0.015, "glow_paper", role="glow", name="VIS_Skylight")
    R.prism(R.annulus(cx, cy, 1.40, 1.54, 0, 2 * math.pi, 40), CEIL - 0.26, CEIL - 0.23, "glow_cove", role="glow", name="VIS_SkyCove")
    k = -1.5
    while k <= 1.5 + 1e-6:
        half = math.sqrt(max(0.0, 1.54 ** 2 - k ** 2)) - 0.02
        if half > 0.05:
            R.prism(R.rect(cx - half, cy + k - 0.012, cx + half, cy + k + 0.012), CEIL - 0.07, CEIL - 0.03, "walnut", name="SkyKumikoX")
            R.prism(R.rect(cx + k - 0.012, cy - half, cx + k + 0.012, cy + half), CEIL - 0.07, CEIL - 0.03, "walnut", name="SkyKumikoY")
        k += 0.25
    # Console screens: curved screens on the helm and ops tops, one on the tactical rail, wall screens aft
    for a0, a1, key in ((43, 75, "glow_screen"), (105, 137, "glow_screen2")):
        for j in range(4):
            b0 = math.radians(a0 + (a1 - a0) * j / 4 + 0.6)
            b1 = math.radians(a0 + (a1 - a0) * (j + 1) / 4 - 0.6)
            pts = [(cx + 1.27 * math.cos(b0), cy + 1.27 * math.sin(b0), Z0 + 0.722), (cx + 1.27 * math.cos(b1), cy + 1.27 * math.sin(b1), Z0 + 0.722),
                   (cx + 1.47 * math.cos(b1), cy + 1.47 * math.sin(b1), Z0 + 0.722), (cx + 1.47 * math.cos(b0), cy + 1.47 * math.sin(b0), Z0 + 0.722)]
            R.quad(pts, key, "glow", f"VIS_HelmScreen{a0}_{j}")
    b0, b1 = math.radians(258), math.radians(282)
    R.quad([(cx + 1.90 * math.cos(b0), cy + 1.90 * math.sin(b0), Z0 + 1.072), (cx + 1.90 * math.cos(b1), cy + 1.90 * math.sin(b1), Z0 + 1.072),
            (cx + 2.20 * math.cos(b1), cy + 2.20 * math.sin(b1), Z0 + 1.072), (cx + 2.20 * math.cos(b0), cy + 2.20 * math.sin(b0), Z0 + 1.072)],
           "glow_screen2", "glow", "VIS_TacticalScreen")
    for s, key in ((-1, "glow_screen"), (1, "glow_screen2")):
        x0, x1 = sorted((s * 0.65, s * 2.6))
        R.prism(R.rect(x0 - 0.06, 18.0, x1 + 0.06, 18.24), Z0 + 1.19, Z0 + 2.01, "walnut", name="AftScreenFrame")
        R.quad([(x0, 18.245, Z0 + 1.25), (x1, 18.245, Z0 + 1.25), (x1, 18.245, Z0 + 1.95), (x0, 18.245, Z0 + 1.95)], key, "glow", "VIS_AftScreen")
        R.quad([(x0 + 0.05, 18.745, Z0 + 0.991), (x1 - 0.05, 18.745, Z0 + 0.991), (x1 - 0.05, 18.35, Z0 + 0.991), (x0 + 0.05, 18.35, Z0 + 0.991)],
               "glow_amber", "glow", "VIS_AftKeys")
    # Chair arm pads, scanner emitter ring
    for s in (-1, 1):
        x = cx + s * 0.42
        R.quad([(x - 0.045, cy - 0.20, Z0 + DAIS_H + 0.682), (x + 0.045, cy - 0.20, Z0 + DAIS_H + 0.682),
                (x + 0.045, cy + 0.22, Z0 + DAIS_H + 0.682), (x - 0.045, cy + 0.22, Z0 + DAIS_H + 0.682)], "glow_screen", "glow", "VIS_ArmPad")
    R.prism(R.annulus(SCANNER[0], SCANNER[1], 0.10, 0.17, 0, 2 * math.pi, 12), Z0 + 0.92, Z0 + 0.925, "glow_teal", role="glow", name="VIS_ScannerRing")
    # Brass kick strips on the consoles, the rail and the lift fronts
    for a0, a1 in ((40, 78), (102, 140)):
        R.prism(R.annulus(cx, cy, 1.515, 1.535, math.radians(a0), math.radians(a1), 10), Z0 + 0.08, Z0 + 0.12, "brass", name="HelmKick")
    # Dedication plaque on the aft wall
    R.quad([(-0.42, 18.25, Z0 + 1.22), (0.42, 18.25, Z0 + 1.22), (0.42, 18.25, Z0 + 1.64), (-0.42, 18.25, Z0 + 1.64)], "plaque", "lit", "Plaque")
    R.prism(R.rect(-0.47, 18.0, 0.47, 18.245), Z0 + 1.17, Z0 + 1.69, "walnut", name="PlaqueBoard")
    # Lift doors: brass casings, a lit lantern-strip over each door, ceiling glow in each car, and the moving leaves
    for name, (x0, x1) in LIFTS.items():
        c = (x0 + x1) / 2
        y0 = LIFT_Y[0] - WT / 2
        for s in (-1, 1):
            R.prism(R.rect(c + s * 0.8 - 0.05, y0 - 0.05, c + s * 0.8 + 0.05, y0), Z0, Z0 + 2.5, "brass", name="LiftCasing")
        R.prism(R.rect(c - 0.85, y0 - 0.05, c + 0.85, y0), Z0 + 2.45, Z0 + 2.52, "brass", name="LiftCasingHead")
        # brass band round the surround at door-head height, and a lacquer plinth
        e = WT / 2 + 0.012
        for poly in (R.rect(x0 - e, y0, x0 - WT / 2, LIFT_Y[1] + e), R.rect(x1 + WT / 2, y0, x1 + e, LIFT_Y[1] + e),
                     R.rect(x0 - e, LIFT_Y[1] + WT / 2, x1 + e, LIFT_Y[1] + e)):
            R.prism(poly, Z0 + 2.45, Z0 + 2.50, "brass", name="LiftBand")
            R.prism(poly, Z0, Z0 + 0.12, "lacquer", name="LiftPlinth")
        for s in (-1, 1):
            xa, xb = sorted((c + s * 0.85, (x1 + e) if s > 0 else (x0 - e)))
            R.prism(R.rect(xa, y0 - 0.012, xb, y0), Z0 + 2.45, Z0 + 2.50, "brass", name="LiftBandAft")
            R.prism(R.rect(xa, y0 - 0.012, xb, y0), Z0, Z0 + 0.12, "lacquer", name="LiftPlinthAft")
        R.quad([(c - 0.6, y0 - 0.01, Z0 + 2.62), (c + 0.6, y0 - 0.01, Z0 + 2.62), (c + 0.6, y0 - 0.01, Z0 + 2.78), (c - 0.6, y0 - 0.01, Z0 + 2.78)],
               "glow_paper", "glow", "VIS_LiftLantern")
        R.prism(R.rect(x0 + 0.3, LIFT_Y[0] + 0.4, x1 - 0.3, LIFT_Y[1] - 0.4), CEIL - 0.03, CEIL - 0.01, "glow_lift", role="glow", name="VIS_LiftLight")
        LEAVES[name] = R.door_leaves(f"Lift{name}", c, LIFT_Y[0], Z0, 1.6, 2.45)
    R.clay()


LEAVES: dict[str, list[str]] = {}


def pass3():
    counts = R.assign_materials()
    print("[v4] uv:", counts)


def lights():
    warm = (1.0, 0.80, 0.58)
    cx, cy = CHAIR
    R.add_light("AREA", (cx, cy, CEIL - 0.06), 420, warm, 3.0, rot=(0, 0, 0), runtime={"range": 6.0, "energy": 1.0})
    for s in (-1, 1):   # fill toward the beam windows and the nose corners
        R.add_light("AREA", (s * 3.3, 25.6, CEIL - 0.05), 110, warm, 1.6, size_y=2.4)
        R.add_light("AREA", (s * 1.6, 27.3, CEIL - 0.05), 60, warm, 1.0, size_y=0.8)
    R.add_light("AREA", (0.0, 19.6, CEIL - 0.05), 150, warm, 5.0, size_y=2.0, runtime={"range": 5.0, "energy": 0.8})
    for s in (-1, 1):
        R.add_light("AREA", (s * 4.0, 22.8, CEIL - 0.05), 70, warm, 1.4, size_y=3.4)
        R.add_light("AREA", (s * 2.0, 22.5, CEIL - 0.08), 45, (0.95, 0.92, 0.86), 1.2, size_y=2.2)   # lift car
    R.add_light("AREA", (0.0, 22.6, CEIL - 0.05), 45, warm, 1.2, size_y=2.6)                           # tactical aisle


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    samples = int(argv[argv.index("--samples") + 1]) if "--samples" in argv else 128
    bpy.ops.wm.read_factory_settings(use_empty=True)
    R.reset()
    R.make_materials()
    pass1()
    pass2()
    pass3()
    R.join_role("col", "V4_Bridge-colonly")
    _col_mesh()
    lit = R.join_role("lit", "V4_Bridge_Lit")
    R.join_role("glow", "VIS_V4_Bridge_Glow")
    R.join_role("glass", "VIS_V4_Bridge_Glass")
    print(f"[v4] dropped {R.drop_hidden_faces(lit, OUTLINE, (Z0, Z0 + DAIS_H))} hidden faces")
    lights()
    scale = R.bake(lit, samples)
    doors = []
    for name, (x0, x1) in LIFTS.items():
        doors.append({"label": f"D01_TURBOLIFT_{name}_V4", "deck": LEVEL, "room": f"TURBOLIFT {name}", "style": "turbolift",
                      "visual": "v4", "pos": [(x0 + x1) / 2, Z0, -LIFT_Y[0]], "rot_y": 0.0, "width": 1.6, "height": 2.45,
                      "open_radius": 2.6, "leaves": LEAVES[name]})
    meta = R.export(OUT_GLB, OUT_META, {
        "room": "MAIN BRIDGE", "deck": 1, "level": LEVEL, "room_id": 3, "look": "okura_trek",
        "glb": "res://assets/models/interiors/v4_bridge.glb", "light_scale": round(scale, 4), "floor_y": Z0,
        "doors": doors, "built_by": "tools/build_v4_bridge_blender.py"})
    os.makedirs(os.path.dirname(BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND)
    if "--no-renders" not in argv:
        cx, cy = CHAIR
        R.renders({
            "a_tactical": ((0.0, 23.5, Z0 + 1.65), (0.0, 28.6, Z0 + 1.0)),
            "b_corner": ((4.2, 25.6, Z0 + 1.6), (-1.6, 23.6, Z0 + 0.9)),
            "c_captain": ((cx, cy, Z0 + 1.36), (cx, 31.0, Z0 + 1.2)),
            "d_aft": ((3.9, 20.3, Z0 + 1.6), (-1.0, 18.2, Z0 + 1.2)),
        }, SHOT_DIR, "bridge", scale)
    print("V4_BRIDGE_DONE", meta["tris"])


def _col_mesh():
    """All collision prisms gathered by R.col() as one -colonly mesh (the floor has its own, with the shafts open)."""
    import bmesh
    bm = bmesh.new()
    for poly, z0, z1 in R.COL:
        a = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(poly, poly[1:] + poly[:1]))
        if a < 0:
            poly = poly[::-1]
        bot = [bm.verts.new((x, y, z0)) for x, y in poly]
        top = [bm.verts.new((x, y, z1)) for x, y in poly]
        bm.faces.new(bot[::-1])
        bm.faces.new(top)
        for i in range(len(poly)):
            j = (i + 1) % len(poly)
            bm.faces.new((bot[i], bot[j], top[j], top[i]))
    me = bpy.data.meshes.new("V4_BridgeProps-colonly")
    bm.to_mesh(me)
    bm.free()
    R.link(bpy.data.objects.new("V4_BridgeProps-colonly", me), "col")


if __name__ == "__main__":
    main()
