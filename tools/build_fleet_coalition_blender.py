"""
Build the 6 remaining Coalition (NASA / Space Exploration) authored ship hulls at the Hero v3 bar:
  1. hull_mercury.glb    : Mercury-Class Fighter      (Ultra-sleek compact parabolic dart)
  2. hull_apollo.glb     : Apollo-Class Interceptor   (Needle-nose twin-chine delta scout)
  3. hull_columbia.glb   : Columbia-Class Shuttle     (Stout orbital runabout / delta utility craft)
  4. hull_challenger.glb : Challenger-Class Gunship   (Broad heavy-weapon delta gunship + cheek cannons)
  5. hull_voyager.glb    : Voyager-Class Cruiser      (Capital concentric saucer + long aft battle-hull)
  6. hull_horizon.glb    : Horizon-Class Battleship   (Monumental Coalition Flagship: giant terraced saucer + twin battle-spines)

(Complements live Gemini-Class Corvette, Magellan-Class Frigate, and Cassini-Class Destroyer -> 9/9 Coalition classes!)
Exports in Godot's upright frame (+Z nose, +Y dorsal, z_ring=0) with standardized HS_* Hero v3 ceramic/graphite materials.
"""

import math
import os
import sys
import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
sys.path.insert(0, os.path.join(PROJECT_DIR, "tools"))
import build_hero_ship_v3_blender as v3
import build_hero_v3_fleet_and_pods_blender as fl

PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, BUSS, AMBER, NAV, WIN = range(11)


def _add_aft_drives(bm: bmesh.types.BMesh, y_aft: float, main_r: float, flank_x: float, flank_w: float, z_c: float = 0.12) -> None:
    v3.add_cyl(bm, Vector((0.0, y_aft, z_c)), main_r, main_r * 0.84, main_r * 0.95, 32, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, y_aft - main_r * 0.52, z_c)), main_r * 0.80, main_r * 0.86, 0.30, 32, CYAN, (math.pi * 0.5, 0.0, 0.0))
    if flank_x > 0.1:
        for sx in (-flank_x, flank_x):
            v3.add_box(bm, Vector((sx, y_aft + 0.5, z_c)), Vector((flank_w, 1.4, flank_w * 0.52)), GRAPH)
            v3.add_box(bm, Vector((sx, y_aft - 0.25, z_c)), Vector((flank_w * 0.72, 0.22, flank_w * 0.30)), CYAN)


def build_mercury_fighter() -> dict:
    """Mercury-Class Fighter: ultra-compact sleek parabolic dart with clipped delta winglets."""
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new("Hull_Mercury", None)
    bpy.context.collection.objects.link(root)

    bm_f = bmesh.new()
    fl.loft_station_mats(bm_f, [
        (-6.8, 1.75, 0.95, -0.65, 0.08, PRI),
        (-3.6, 3.15, 1.55, -0.92, 0.10, PRI),
        ( 2.2, 2.55, 1.38, -0.78, 0.08, PRI),
        ( 7.6, 1.25, 0.72, -0.45, 0.05, PRI),
        ( 7.65, 1.22, 0.70, -0.44, 0.05, GRAPH),
        ( 9.8, 0.42, 0.28, -0.20, 0.02, GRAPH),
    ], 28)
    # Bubble fighter canopy tucked into dorsal spine
    v3.add_cyl(bm_f, Vector((0.0, 3.6, 1.18)), 1.05, 0.78, 2.8, 24, GLASS, (math.pi * 0.5 - 0.18, 0.0, 0.0))
    v3.add_box(bm_f, Vector((0.0, -0.5, 1.48)), Vector((0.55, 4.4, 0.24)), ACC)
    v3.finish_obj("Mercury_Fuselage", bm_f, mats, root, smooth_deg=44.0)

    bm_w = bmesh.new()
    for sx in (-1.0, 1.0):
        w_r = [
            [Vector((sx * 2.2, -5.8,  0.55)), Vector((sx * 2.2,  3.2,  0.42)), Vector((sx * 2.2,  3.8, 0.04)), Vector((sx * 2.2,  3.0, -0.38)), Vector((sx * 2.2, -5.8, -0.52))],
            [Vector((sx * 6.8, -5.2,  0.28)), Vector((sx * 6.8, -1.2,  0.22)), Vector((sx * 6.8, -0.6, 0.00)), Vector((sx * 6.8, -1.4, -0.22)), Vector((sx * 6.8, -5.2, -0.28))],
            [Vector((sx * 10.6, -4.8, 0.18)), Vector((sx * 10.6, -3.2, 0.16)), Vector((sx * 10.6, -2.8, 0.00)), Vector((sx * 10.6, -3.2, -0.16)), Vector((sx * 10.6, -4.8, -0.18))],
        ]
        if sx < 0:
            w_r = [list(reversed(r)) for r in w_r]
        v3.add_loft(bm_w, w_r, PRI, True)
        v3.add_box(bm_w, Vector((sx * 5.2, -2.8, 0.38)), Vector((3.2, 0.65, 0.14)), ACC, (0.0, 0.0, -sx * 0.25))
        v3.add_cyl(bm_w, Vector((sx * 5.8, 0.8, 0.0)), 0.22, 0.16, 3.2, 16, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm_w, Vector((sx * 5.8, 2.55, 0.0)), 0.14, 0.18, 0.35, 14, CYAN, (math.pi * 0.5, 0.0, 0.0))
    _add_aft_drives(bm_w, -7.0, 1.15, 2.2, 1.1)
    v3.finish_obj("Mercury_Wings", bm_w, mats, root, smooth_deg=26.0)
    return fl.export_upright("hull_mercury", 4.2)


def build_apollo_interceptor() -> dict:
    """Apollo-Class Interceptor: long razor-sleek needle-nose delta scout with twin dorsal intakes."""
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new("Hull_Apollo", None)
    bpy.context.collection.objects.link(root)

    bm_f = bmesh.new()
    fl.loft_station_mats(bm_f, [
        (-8.2, 2.15, 1.10, -0.72, 0.10, PRI),
        (-4.0, 3.65, 1.72, -0.95, 0.12, PRI),
        ( 3.5, 2.65, 1.38, -0.78, 0.10, PRI),
        (11.8, 1.25, 0.68, -0.45, 0.05, PRI),
        (11.85, 1.22, 0.66, -0.44, 0.05, GRAPH),
        (15.6, 0.38, 0.22, -0.16, 0.02, GRAPH),
    ], 32)
    v3.add_cyl(bm_f, Vector((0.0, 6.2, 1.18)), 1.08, 0.68, 3.4, 24, GLASS, (math.pi * 0.5 - 0.16, 0.0, 0.0))
    v3.add_box(bm_f, Vector((0.0, -0.8, 1.68)), Vector((0.68, 6.8, 0.24)), ACC)
    v3.add_box(bm_f, Vector((0.0, -4.6, 1.75)), Vector((2.1, 3.4, 0.52)), GRAPH)
    v3.finish_obj("Apollo_Fuselage", bm_f, mats, root, smooth_deg=46.0)

    bm_w = bmesh.new()
    for sx in (-1.0, 1.0):
        w_r = [
            [Vector((sx * 2.4, -6.8,  0.65)), Vector((sx * 2.4,  6.2,  0.48)), Vector((sx * 2.4,  7.0, 0.05)), Vector((sx * 2.4,  6.0, -0.40)), Vector((sx * 2.4, -6.8, -0.58))],
            [Vector((sx * 7.4, -6.0,  0.38)), Vector((sx * 7.4, -0.4,  0.28)), Vector((sx * 7.4,  0.2, 0.02)), Vector((sx * 7.4, -0.6, -0.26)), Vector((sx * 7.4, -6.0, -0.36))],
            [Vector((sx * 11.2, -5.4, 0.22)), Vector((sx * 11.2, -3.0, 0.18)), Vector((sx * 11.2, -2.6, 0.00)), Vector((sx * 11.2, -3.2, -0.18)), Vector((sx * 11.2, -5.4, -0.22))],
        ]
        if sx < 0:
            w_r = [list(reversed(r)) for r in w_r]
        v3.add_loft(bm_w, w_r, PRI, True)
        # Sleek twin dorsal air-scoop strakes + RCS ring
        v3.add_box(bm_w, Vector((sx * 4.4, 1.4, 0.68)), Vector((0.85, 4.4, 0.52)), SEC)
        v3.add_box(bm_w, Vector((sx * 4.4, 3.65, 0.68)), Vector((0.62, 0.22, 0.34)), CYAN)
        v3.add_cyl(bm_w, Vector((sx * 8.2, -1.8, 0.32)), 0.44, 0.40, 0.14, 20, GRAPH)
        v3.add_cyl(bm_w, Vector((sx * 8.2, -1.8, 0.38)), 0.26, 0.22, 0.08, 16, CYAN)
    _add_aft_drives(bm_w, -8.4, 1.35, 2.7, 1.35)
    v3.finish_obj("Apollo_Wings", bm_w, mats, root, smooth_deg=26.0)
    return fl.export_upright("hull_apollo", 4.2)


def build_columbia_shuttle() -> dict:
    """Columbia-Class Shuttle: stout, utopian Starfleet runabout / orbital delta shuttle with wide viewport."""
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new("Hull_Columbia", None)
    bpy.context.collection.objects.link(root)

    bm_f = bmesh.new()
    fl.loft_station_mats(bm_f, [
        (-7.6, 3.65, 2.05, -1.35, 0.18, PRI),
        (-2.2, 4.35, 2.35, -1.45, 0.20, PRI),
        ( 5.4, 4.10, 2.15, -1.35, 0.18, PRI),
        ( 9.6, 3.15, 1.55, -1.05, 0.12, PRI),
        (11.2, 2.15, 0.95, -0.75, 0.08, GRAPH),
    ], 24)
    # Wide flat runabout bridge viewport across the nose brow (offset cleanly, 0 z-fighting)
    v3.add_box(bm_f, Vector((0.0, 8.75, 1.60)), Vector((4.8, 2.2, 0.78)), GRAPH, (-0.28, 0.0, 0.0))
    v3.add_box(bm_f, Vector((0.0, 9.02, 1.72)), Vector((4.2, 1.8, 0.56)), GLASS, (-0.28, 0.0, 0.0))
    # Dorsal sensor pod arch (classic Danube runabout vibe!)
    v3.add_box(bm_f, Vector((0.0, 0.8, 2.55)), Vector((3.4, 5.2, 0.65)), SEC)
    v3.add_box(bm_f, Vector((0.0, 0.8, 2.94)), Vector((1.2, 4.6, 0.16)), ACC)
    for sx in (-1.0, 1.0):
        for wi in range(4):
            v3.add_box(bm_f, Vector((sx * 4.02, -0.8 + wi * 1.8, 0.72)), Vector((0.36, 0.95, 0.36)), WIN)
    v3.finish_obj("Columbia_Fuselage", bm_f, mats, root, smooth_deg=38.0)

    bm_w = bmesh.new()
    for sx in (-1.0, 1.0):
        # Compact side utility sponsons connecting cleanly to ring hubs at y = -4.2
        v3.add_box(bm_w, Vector((sx * 6.8, -3.6, 0.0)), Vector((5.8, 4.8, 1.15)), PRI)
        v3.add_box(bm_w, Vector((sx * 7.2, -3.6, 0.62)), Vector((4.4, 2.4, 0.16)), ACC)
        v3.add_box(bm_w, Vector((sx * 10.2, -4.2, 0.0)), Vector((2.6, 2.6, 0.95)), GRAPH)
    _add_aft_drives(bm_w, -7.8, 1.65, 3.2, 1.8)
    v3.add_cyl(bm_w, Vector((0.0, -1.0, -1.52)), 1.65, 1.45, 0.45, 24, GUN)
    v3.finish_obj("Columbia_Sponsons", bm_w, mats, root, smooth_deg=28.0)
    return fl.export_upright("hull_columbia", 4.2)


def build_challenger_gunship() -> dict:
    """Challenger-Class Gunship: broad heavy-armored delta gunship with recessed quad cheek cannons & brow."""
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new("Hull_Challenger", None)
    bpy.context.collection.objects.link(root)

    bm_f = bmesh.new()
    fl.loft_station_mats(bm_f, [
        (-9.4, 3.45, 1.85, -1.25, 0.18, PRI),
        (-4.2, 5.45, 2.55, -1.55, 0.20, PRI),
        ( 4.2, 4.85, 2.25, -1.40, 0.18, PRI),
        (11.2, 2.85, 1.45, -0.95, 0.12, PRI),
        (11.25, 2.80, 1.42, -0.92, 0.12, GRAPH),
        (14.2, 1.35, 0.72, -0.52, 0.06, GRAPH),
    ], 32)
    # Armored gunship cockpit hood + recessed dark glass + dorsal turret dome
    v3.add_box(bm_f, Vector((0.0, 8.2, 1.85)), Vector((3.2, 4.2, 0.85)), GRAPH, (-0.20, 0.0, 0.0))
    v3.add_box(bm_f, Vector((0.0, 8.4, 1.92)), Vector((2.6, 3.6, 0.65)), GLASS, (-0.20, 0.0, 0.0))
    v3.add_cyl(bm_f, Vector((0.0, 0.6, 2.58)), 2.25, 1.75, 0.45, 36, SEC)
    v3.add_cyl(bm_f, Vector((0.0, 0.6, 2.92)), 1.25, 0.95, 0.32, 32, GRAPH)
    v3.add_box(bm_f, Vector((0.0, -4.6, 2.45)), Vector((3.2, 4.4, 0.75)), GRAPH)
    v3.finish_obj("Challenger_Fuselage", bm_f, mats, root, smooth_deg=42.0)

    bm_w = bmesh.new()
    for sx in (-1.0, 1.0):
        w_r = [
            [Vector((sx * 3.6, -7.8,  1.05)), Vector((sx * 3.6,  7.4,  0.82)), Vector((sx * 3.6,  8.2, 0.12)), Vector((sx * 3.6,  7.2, -0.68)), Vector((sx * 3.6, -7.8, -0.95))],
            [Vector((sx * 8.6, -7.0,  0.65)), Vector((sx * 8.6,  2.8,  0.52)), Vector((sx * 8.6,  3.6, 0.06)), Vector((sx * 8.6,  2.6, -0.48)), Vector((sx * 8.6, -7.0, -0.62))],
            [Vector((sx * 11.4, -6.0, 0.38)), Vector((sx * 11.4, -2.0, 0.32)), Vector((sx * 11.4, -1.4, 0.00)), Vector((sx * 11.4, -2.2, -0.30)), Vector((sx * 11.4, -6.0, -0.38))],
        ]
        if sx < 0:
            w_r = [list(reversed(r)) for r in w_r]
        v3.add_loft(bm_w, w_r, PRI, True)
        # Heavy twin gunship cheek cannon barrels jutting forward from the armored wing roots!
        for cx_off in (5.2, 6.2):
            v3.add_cyl(bm_w, Vector((sx * cx_off, 7.6, 0.12)), 0.32, 0.24, 5.4, 18, GRAPH, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_w, Vector((sx * cx_off, 10.45, 0.12)), 0.18, 0.24, 0.42, 16, CYAN, (math.pi * 0.5, 0.0, 0.0))
        v3.add_box(bm_w, Vector((sx * 6.8, -1.5, 0.85)), Vector((2.2, 5.8, 0.18)), ACC)
    _add_aft_drives(bm_w, -9.6, 1.95, 3.8, 2.2)
    v3.add_cyl(bm_w, Vector((0.0, -1.0, -1.62)), 1.75, 1.55, 0.48, 24, GUN)
    v3.finish_obj("Challenger_Wings", bm_w, mats, root, smooth_deg=26.0)
    return fl.export_upright("hull_challenger", 4.2)


def build_voyager_cruiser() -> dict:
    """Voyager-Class Cruiser: Capital elongated elliptical Starfleet saucer + long armored battle-hull!"""
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new("Hull_Voyager", None)
    bpy.context.collection.objects.link(root)

    # Elongated oval saucer prow (scaled 1.38x along Y for unmistakable Intrepid/Voyager grace!)
    bm_s = bmesh.new()
    yc = 7.8
    rx_s, ry_s = 8.4, 11.2
    segs = 48
    # Build 3 stepped elliptical saucer tiers
    for (scale_r, z0, z1, m_i) in [(1.00, -0.55, 0.55, GRAPH), (0.98, 0.45, 1.15, PRI), (0.98, -1.10, -0.45, PRI), (0.76, 1.05, 1.62, SEC), (0.50, 1.52, 2.02, PRI)]:
        r0 = [Vector((math.cos(i * math.tau / segs) * rx_s * scale_r, yc + math.sin(i * math.tau / segs) * ry_s * scale_r, z0)) for i in range(segs)]
        r1 = [Vector((math.cos(i * math.tau / segs) * rx_s * scale_r * 0.88, yc + math.sin(i * math.tau / segs) * ry_s * scale_r * 0.88, z1)) for i in range(segs)]
        v3.add_loft(bm_s, [r0, r1], m_i, True)
    # Terraced circular capital bridge module at saucer crest
    v3.add_cyl(bm_s, Vector((0.0, yc + 0.8, 2.15)), 2.45, 1.85, 0.42, 36, GUN)
    v3.add_cyl(bm_s, Vector((0.0, yc + 0.8, 2.42)), 1.15, 0.92, 0.22, 28, WIN)
    # Forward glowing deflector array tucked under the saucer chin
    v3.add_cyl(bm_s, Vector((0.0, yc + 7.2, -0.85)), 1.65, 1.25, 0.72, 28, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm_s, Vector((0.0, yc + 7.65, -0.85)), 1.15, 1.15, 0.24, 24, CYAN, (math.pi * 0.5, 0.0, 0.0))
    # Warm perimeter saucer cabin windows (embedded flush into saucer rim)
    for deg in range(-75, 80, 15):
        a = math.radians(deg)
        v3.add_box(bm_s, Vector((math.sin(a) * rx_s * 0.93, yc + math.cos(a) * ry_s * 0.93, 0.08)), Vector((0.75, 0.42, 0.22)), WIN, (0.0, 0.0, -a))
    v3.finish_obj("Voyager_Saucer", bm_s, mats, root, smooth_deg=44.0)

    # Long sleek secondary engineering hull connecting saucer cleanly back to the Alcubierre Ring (y = -10.5 .. +4.0)
    bm_e = bmesh.new()
    fl.loft_station_mats(bm_e, [
        (-10.5, 2.85, 1.45, -1.25, 0.10, PRI),
        ( -5.2, 4.95, 2.15, -1.85, 0.15, PRI),
        (  1.5, 5.65, 2.05, -1.75, 0.15, PRI),
        (  5.8, 4.85, 1.45, -1.35, 0.10, PRI),
    ], 32)
    v3.add_box(bm_e, Vector((0.0, -3.5, 2.25)), Vector((1.65, 8.8, 0.26)), ACC)
    v3.add_box(bm_e, Vector((0.0, -6.2, 2.10)), Vector((3.2, 4.2, 0.65)), GRAPH)
    for sx in (-1.0, 1.0):
        # Swept cruiser wing-pylons connecting engineering hull to ring hubs at x = ±11.2, y = -4.2
        v3.add_box(bm_e, Vector((sx * 7.8, -4.2, 0.0)), Vector((6.8, 3.8, 1.15)), PRI)
        v3.add_box(bm_e, Vector((sx * 8.2, -4.2, 0.62)), Vector((5.4, 1.4, 0.16)), ACC)
        v3.add_box(bm_e, Vector((sx * 10.6, -4.2, 0.0)), Vector((2.2, 2.8, 0.95)), GRAPH)
    _add_aft_drives(bm_e, -10.8, 2.05, 3.6, 1.8)
    v3.add_cyl(bm_e, Vector((0.0, -2.0, -1.92)), 1.85, 1.65, 0.50, 24, GUN)
    v3.finish_obj("Voyager_Engineering", bm_e, mats, root, smooth_deg=34.0)
    return fl.export_upright("hull_voyager", 4.2)


def build_horizon_battleship() -> dict:
    """Horizon-Class Battleship: Monumental Coalition Flagship — massive terraced saucer prow, twin battle-spines & command citadel!"""
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new("Hull_Horizon", None)
    bpy.context.collection.objects.link(root)

    # Massive 48-seg wide armored Coalition Flagship Saucer (r = 10.6m)
    bm_s = bmesh.new()
    yc = 8.4
    v3.add_cyl(bm_s, Vector((0.0, yc, 0.0)), 10.4, 10.4, 1.05, 48, GRAPH)
    v3.add_cyl(bm_s, Vector((0.0, yc,  0.80)), 10.7, 9.0, 0.72, 48, PRI)
    v3.add_cyl(bm_s, Vector((0.0, yc, -0.80)), 9.0, 10.7, 0.72, 48, PRI)
    v3.add_cyl(bm_s, Vector((0.0, yc,  1.42)), 8.6, 6.8, 0.55, 48, SEC)
    v3.add_cyl(bm_s, Vector((0.0, yc,  1.95)), 6.2, 4.6, 0.48, 48, PRI)
    # Multi-tier Flagship Command Citadel + glowing bridge panoramic deck
    v3.add_cyl(bm_s, Vector((0.0, yc - 0.8, 2.48)), 3.85, 3.05, 0.65, 40, GUN)
    v3.add_cyl(bm_s, Vector((0.0, yc - 0.8, 2.92)), 2.45, 1.95, 0.36, 36, PRI)
    v3.add_cyl(bm_s, Vector((0.0, yc - 0.8, 3.16)), 1.35, 1.05, 0.20, 28, WIN)
    for deg in range(-80, 85, 16):
        a = math.radians(deg)
        v3.add_box(bm_s, Vector((math.sin(a) * 10.22, yc + math.cos(a) * 10.22, 0.12)), Vector((0.92, 0.45, 0.22)), WIN, (0.0, 0.0, -a))
        if abs(deg) <= 64:
            v3.add_box(bm_s, Vector((math.sin(a) * 9.35, yc + math.cos(a) * 9.35, 0.90)), Vector((0.88, 0.35, 0.20)), NAV, (0.0, 0.0, -a))
    v3.finish_obj("Horizon_Saucer", bm_s, mats, root, smooth_deg=44.0)

    # Heavy Armored Twin Battle-Spines + Aft Fleet Dreadnought Hull (y = -11.8 .. +6.5)
    bm_b = bmesh.new()
    fl.loft_station_mats(bm_b, [
        (-11.6, 4.65, 2.25, -1.85, 0.20, PRI),
        ( -5.0, 7.85, 2.95, -2.25, 0.25, PRI),
        (  3.5, 7.65, 2.55, -2.05, 0.20, PRI),
        (  8.0, 6.25, 1.65, -1.55, 0.15, PRI),
    ], 32)
    # Armored dorsal battle-ribs & quad broadside phaser batteries
    for sx in (-1.0, 1.0):
        v3.add_box(bm_b, Vector((sx * 4.4, -2.5, 2.65)), Vector((2.4, 12.2, 0.95)), SEC)
        v3.add_box(bm_b, Vector((sx * 4.4, -2.5, 3.18)), Vector((0.95, 11.4, 0.18)), ACC)
        # Forward flagship spinal phaser lances flanking the saucer neck
        v3.add_cyl(bm_b, Vector((sx * 5.2, 5.2, 2.25)), 0.42, 0.32, 6.2, 20, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm_b, Vector((sx * 5.2, 8.5, 2.25)), 0.24, 0.30, 0.48, 18, CYAN, (math.pi * 0.5, 0.0, 0.0))
        # Heavy dreadnought wing-sponsons locking into the Alcubierre Ring hubs
        v3.add_box(bm_b, Vector((sx * 9.2, -4.2, 0.0)), Vector((4.8, 5.8, 1.85)), PRI)
        v3.add_box(bm_b, Vector((sx * 10.8, -4.2, 0.0)), Vector((2.2, 4.2, 1.45)), GRAPH)
    v3.add_box(bm_b, Vector((0.0, -6.4, 2.95)), Vector((4.2, 5.4, 0.85)), GRAPH)
    for li in range(6):
        v3.add_box(bm_b, Vector((0.0, -8.5 + li * 0.85, 3.42)), Vector((3.6, 0.20, 0.18)), GUN)
    _add_aft_drives(bm_b, -11.8, 2.55, 5.2, 2.6)
    v3.add_cyl(bm_b, Vector((0.0, -2.0, -2.35)), 1.95, 1.75, 0.55, 24, GUN)
    v3.finish_obj("Horizon_BattleHull", bm_b, mats, root, smooth_deg=30.0)
    return fl.export_upright("hull_horizon", 4.2)


def main() -> None:
    report = [
        build_mercury_fighter(),
        build_apollo_interceptor(),
        build_columbia_shuttle(),
        build_challenger_gunship(),
        build_voyager_cruiser(),
        build_horizon_battleship(),
    ]
    print("\n=== COALITION (NASA/SPACE) FLEET SUMMARY ===")
    for r in report:
        print(f"  {r['id']:24s} | {r['meshes']} meshes | {r['tris']:5d} tris")


if __name__ == "__main__":
    main()
