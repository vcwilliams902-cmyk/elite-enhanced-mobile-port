"""
Build the Ares-Class Shuttle: A pod-style utility craft for the Coalition fleet.
Designed with a TNG-inspired pod silhouette featuring the "Hero v3"
ceramic/graphite aesthetic and industrial stabilizer assembly.

Coordinate frame: +Y = nose, -Y = aft, +Z = dorsal (up), +X = starboard.
"""

import math
import os
import sys
import bmesh
import bpy
from mathutils import Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
sys.path.insert(0, os.path.join(PROJECT_DIR, "tools"))

import build_hero_ship_v3_blender as v3
import build_hero_v3_fleet_and_pods_blender as fl
import ship_polish

# Apply the house polish pass to the v3 library
ship_polish.install(v3)

# Material Slot Mapping
PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, BUSS, AMBER, NAV, WIN = range(11)
M = dict(
    PRI=PRI, SEC=SEC, ACC=ACC, GRAPH=GRAPH, GUN=GUN, GLASS=GLASS,
    CYAN=CYAN, BUSS=BUSS, AMBER=AMBER, NAV=NAV, WIN=WIN,
)


def build_shuttle_blender() -> dict:
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new("Hull_Shuttle", None)
    bpy.context.collection.objects.link(root)

    # 1. THE POD BODY (Fuselage)
    # Tapered parabolic loft: -Y = aft tail, +Y = forward nose
    # Stations: (y, rx, z_top, z_bot, z_chine, mat_index)
    bm_f = bmesh.new()
    fl.loft_station_mats(bm_f, [
        (-6.50, 1.80, 0.90, -0.65, 0.08, PRI),    # Aft tail
        (-3.50, 3.50, 1.40, -0.95, 0.12, PRI),    # Aft-mid body
        ( 2.50, 4.50, 1.50, -0.85, 0.10, PRI),    # Mid-forward (widest)
        ( 7.00, 2.50, 0.90, -0.45, 0.08, PRI),    # Forward nose shoulder
        ( 7.05, 2.30, 0.80, -0.40, 0.08, GRAPH),  # Nose-cap transition
        ( 8.00, 0.50, 0.30, -0.20, 0.03, GRAPH),  # Final nose tip
    ], 32)

    # Recessed forward wraparound cockpit canopy (buried ~0.22m into dorsal slope)
    ship_polish.kit_canopy(bm_f, M, 1.5, 5.5, 1.25, 0.88, 1.15, 0.72, 0.60, 0.30)

    # Dorsal crimson pinstripe along mid-spine
    v3.add_box(bm_f, Vector((0.0, -0.3, 1.44)), Vector((0.28, 3.4, 0.16)), ACC)

    # 2. REAR ENGINE SYSTEMS (Thermal Management)
    # Heavy louvered radiator hump on aft spine + recessed main thrust nozzle at -Y tail
    ship_polish.kit_louvered_hump(bm_f, M, -5.8, -2.2, 0.96, 1.15, 0.72)
    v3.add_nozzle(bm_f, Vector((0.0, -6.3, 0.12)), 0.78, 1.10, 24, GRAPH, GUN, CYAN, GLASS)

    v3.finish_obj("Shuttle_Fuselage", bm_f, mats, root, smooth_deg=44.0)

    # 3. INDUSTRIAL STABILIZERS (The "Workhorse" look)
    # Stepped, angular aft stabilizers with hardpoint housings and matte graphite tip caps
    bm_w = bmesh.new()
    for sx in (-1.0, 1.0):
        w_rings = [
            # Root embedded inside aft fuselage
            [
                Vector((sx * 1.4, -6.2,  0.55)),
                Vector((sx * 1.4, -2.0,  0.45)),
                Vector((sx * 1.4, -1.6,  0.05)),
                Vector((sx * 1.4, -2.2, -0.40)),
                Vector((sx * 1.4, -6.2, -0.50)),
            ],
            # Mid-span stepped shoulder
            [
                Vector((sx * 4.5, -6.0,  0.36)),
                Vector((sx * 4.5, -2.8,  0.30)),
                Vector((sx * 4.5, -2.4,  0.02)),
                Vector((sx * 4.5, -3.0, -0.26)),
                Vector((sx * 4.5, -6.0, -0.34)),
            ],
            # Outer stabilizer tip
            [
                Vector((sx * 6.4, -5.8,  0.22)),
                Vector((sx * 6.4, -3.8,  0.18)),
                Vector((sx * 6.4, -3.5,  0.00)),
                Vector((sx * 6.4, -3.9, -0.18)),
                Vector((sx * 6.4, -5.8, -0.22)),
            ],
        ]
        if sx < 0:
            w_rings = [list(reversed(r)) for r in w_rings]
        v3.add_loft(bm_w, w_rings, PRI, True)

        # Industrial hardpoint housing on mid-stabilizer
        v3.add_box(bm_w, Vector((sx * 4.2, -4.6, 0.30)), Vector((1.0, 1.8, 0.34)), GRAPH)
        ship_polish.kit_rcs_ring(bm_w, M, Vector((sx * 5.2, -4.7, 0.25)), 0.34)
        ship_polish.kit_headlight(bm_w, M, Vector((sx * 3.8, -2.4, 0.04)), sx, 0.48)

        # Matte graphite tip cap wrapping the outer stabilizer edge
        ship_polish.kit_tip_cap(bm_w, M, sx, 5.6, 6.6, -5.92, -3.30, -5.82, -3.65, 0.28, 0.24)

    v3.finish_obj("Shuttle_Stabilizers", bm_w, mats, root, smooth_deg=28.0)

    return fl.export_upright("hull_shuttle", 4.2)


def main() -> None:
    report = [
        build_shuttle_blender(),
    ]
    print("\n=== SHUTTLE (POD) FLEET SUMMARY ===")
    for r in report:
        print(f"  {r['id']:24s} | {r['meshes']} meshes | {r['tris']} tris")


if __name__ == "__main__":
    main()
