"""
Build the Ares-Class Shuttle: A pod-style utility craft for the Coalition fleet.
Designed with a TNG-inspired pod silhouette but featuring the "Hero v3"
ceramic/graphite aesthetic and industrial stabilizer assembly.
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
import ship_polish

# Apply the house polish pass to the v3 library
ship_polish.install(v3)

# Material Slot Mapping
PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, BUSS, AMBER, NAV, WIN = range(11)
M = dict(PRI=PRI, SEC=SEC, ACC=ACC, GRAPH=GRAPH, GUN=GUN, GLASS=GLASS, CYAN=CYAN, BUSS=BUSS, AMBER=AMBER, NAV=NAV, WIN=WIN)

def build_shuttle_blender() -> dict:
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new("Hull_Shuttle", None)
    bpy.context.collection.objects.link(root)

    # 1. THE POD BODY (Fuselage)
    # A tapered parabolic loft - wider midsection, slimmed nose and tail
    bm_f = bmesh.new()
    # Coordinates: (y, x, z, x_scale, z_scale, mat_index)
    # Note: We create a slightly "stubby" but elegant pod shape
    fl.loft_station_mats(bm_f, [
        (-6.5, 1.80, 0.90, -0.65, 0.08, PRI),   # Nose tip
        (-3.5, 3.50, 1.40, -0.95, 0.12, PRI),   # Upper nose
        ( 2.5, 4.50, 1.50, -0.85, 0.10, PRI),   # Mid-top (Widest)
        ( 7.0, 2.50, 0.90, -0.45, 0.08, PRI),   # Tail-top
        ( 7.0, 2.30, 0.80, -0.40, 0.08, GRAPH),  # Tail-cap
        ( 8.0, 0.50, 0.30, -0.20, 0.03, GRAPH),  # Final tail point
    ], 32)

    # Small recessed cockpit
    ship_polish.kit_canopy(bm_f, M, 1.5, 5.5, 1.20, 0.80, 0.95, 0.55, 0.55)
    v3.finish_obj("Shuttle_Fuselage", bm_f, mats, root, smooth_deg=44.0)

    # 2. INDUSTRIAL STABILIZERS (The "Workhorse" look)
    # Instead of large wings, we use stepped, angular stabilizers with hardpoints
    for sx in (-1.0, 1.0):
        # Stabilizer Root to Tip (Stepped)
        # We build these as a multi-part "Industrial" wing
        w_r = [
            [Vector((sx * 1.5, -6.5,  0.60)), Vector((sx * 3.0, -5.5,  0.50)), Vector((sx * 4.5, -4.5,  0.40)), Vector((sx * 5.0, -6.5, -0.40)), Vector((sx * 1.5, -6.5, -0.60))],[
            [Vector((sx * 0.8, -6.8,  0.20)), Vector((sx * 2.5, -6.2,  0.15)), Vector((sx * 4.0, -5.5,  0.10)), Vector((sx * 4.5, -6.8, -0.10)), Vector((sx * 0.8, -6.8, -0.20))],[
            [Vector((sx * 0.5, -7.2,  0.05)), Vector((sx * 1.8, -7.0,  0.02)), Vector((sx * 3.2, -6.5,  0.00)), Vector((sx * 3.5, -7.2, -0.02)), Vector((sx * 0.5, -7.2, -0.05))]
        ]
        # Use a custom loft for the stabilizer "bladeg"
        bm_w = bmesh.new()
        # Manual construction of the stepped wing
        # (Simplified for the script - using a loft for the main blade)
        # In a full build, we'd step these out from the fuselage
        # For now, we'll use a clean loft to define the profile
        fl.loft_station_mats(bm_w, [
            [Vector((sx * 1.2, -6.0, 0.4)), Vector((sx * 2.8, -5.2, 0.3)), Vector((sx * 4.0, -4.2, 0.2)), Vector((sx * 4.2, -6.0, -0.2)), Vector((sx * 1.2, -6.0, -0.4))]
        ], 24)
        # Add a "hardpoint" box on the stabilizer for the industrial feel
        v3.add_box(bm_w, Vector((sx * 3.0, -5.5, 0.3)), Vector((0.6, 1.2, 0.4)), GRAPH)
        v3.finish_obj("Shuttle_Stabilizer_L", bm_w, mats, root, smooth_deg=28.0)

    # 3. REAR ENGINE SYSTEMS (Thermal Management)
    # Since no Alcubierre rings, we use a heavy radiator hump and recessed nozzles
    # Place the hump at the very rear of the fuselage
    ship_polish.kit_louvered_hump(bm_f, M, 6.5, 8.0, 0.85, 1.8, 1.0)

    # Main rear thrust nozzle
    v3.add_nozzle(bm_f, Vector((0.0, 8.0, 0.15)), 1.8, 1.8 * 1.2, 24, GRAPH, GUN, CYAN, GLASS)

    # 4. TIP CAPS
    # Add matte graphite caps to the very tips of the stabilizers
    # (Logic assumes a rough coordinate check)
    ship_polish.kit_tip_cap(bm_f, M, 1.0, 4.0, -6.5, -6.5, -6.5, -6.5, 0.4, 0.4)
    ship_polish.kit_tip_cap(bm_f, M, -1.0, -4.0, -6.5, -6.5, -6.5, -6.5, 0.4, 0.4)

    v3.finish_obj("Shuttle_Final", bm_f, mats, root, smooth_deg=44.0)

    return fl.export_upright("hull_shuttle", 4.2)

def main() -> None:
    report = [
        build_shuttle_blender(),
    ]
    print("\n=== SHUTTLE (POD) FLEET SUMMARY ===")
    for r in report:
        print(f"  {r['id']:24s} | {r['meshes']}
