"""
Build the 8 remaining Sea-Bird (Industrial Cargo / Trade) authored ship hulls at the Hero v3 bar:
  1. hull_tern.glb       : Tern-Class Fighter        (Nimble courier cab + 2 compact saddle-crates)
  2. hull_petrel.glb     : Petrel-Class Interceptor  (Fast blockade-runner + 2 streamlined belly pods)
  3. hull_puffin.glb     : Puffin-Class Shuttle      (Stout twin-pod orbital cargo tender)
  4. hull_skua.glb       : Skua-Class Gunship        (Armed Q-ship merchant + dorsal turret + 4 armored pods)
  5. hull_gannet.glb     : Gannet-Class Frigate      (Twin-hull catamaran bulk barge + 8 container bays)
  6. hull_cormorant.glb  : Cormorant-Class Destroyer (Long-spine industrial ore-tanker + 10 cylindrical silos)
  7. hull_albatross.glb  : Albatross-Class Cruiser   (Massive multi-deck container carrier + 14 bays)
  8. hull_shearwater.glb : Shearwater-Class Battleship (Super-heavy fleet ark / refinery carrier + 18 bays)

(Complements live Pelican-Class Corvette -> 9/9 Sea-Bird Cargo classes!)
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
ship_polish.install(v3)
# Cargo ships repeat many crates: only big hull panels get chamfers (keeps the haulers in budget)
ship_polish.CHAMFER_MIN_FACE = 8.0

PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, BUSS, AMBER, NAV, WIN = range(11)
M = dict(PRI=PRI, SEC=SEC, ACC=ACC, GRAPH=GRAPH, GUN=GUN, GLASS=GLASS, CYAN=CYAN, BUSS=BUSS, AMBER=AMBER, NAV=NAV, WIN=WIN)


def _add_chin_cab(bm: bmesh.types.BMesh, y_front: float, w: float, h: float) -> None:
    """Signature Sea-Bird armored forward chin-cockpit + amber bumper."""
    hw = w * 0.52
    c_r = [
        [Vector((-hw, y_front - 3.0, h * 0.45)), Vector((-hw * 0.68, y_front - 3.0, h * 0.80)), Vector((hw * 0.68, y_front - 3.0, h * 0.80)), Vector((hw, y_front - 3.0, h * 0.45)), Vector((hw * 0.88, y_front - 3.0, -h * 0.25)), Vector((-hw * 0.88, y_front - 3.0, -h * 0.25))],
        [Vector((-hw * 0.78, y_front - 0.6, h * 0.28)), Vector((-hw * 0.50, y_front - 0.6, h * 0.55)), Vector((hw * 0.50, y_front - 0.6, h * 0.55)), Vector((hw * 0.78, y_front - 0.6, h * 0.28)), Vector((hw * 0.68, y_front - 0.6, -h * 0.22)), Vector((-hw * 0.68, y_front - 0.6, -h * 0.22))],
        [Vector((-hw * 0.55, y_front + 0.35, h * 0.12)), Vector((-hw * 0.35, y_front + 0.35, h * 0.32)), Vector((hw * 0.35, y_front + 0.35, h * 0.32)), Vector((hw * 0.55, y_front + 0.35, h * 0.12)), Vector((hw * 0.46, y_front + 0.35, -h * 0.18)), Vector((-hw * 0.46, y_front + 0.35, -h * 0.18))],
    ]
    v3.add_loft(bm, c_r, GLASS, True)
    v3.add_box(bm, Vector((0.0, y_front - 0.2, -h * 0.52)), Vector((w * 0.72, 1.25, h * 0.42)), GRAPH)
    v3.add_box(bm, Vector((0.0, y_front + 0.44, -h * 0.52)), Vector((w * 0.55, 0.14, h * 0.18)), AMBER)
    for sx in (-1.0, 1.0):
        ship_polish.kit_headlight(bm, M, Vector((sx * w * 0.31, y_front + 0.45, -h * 0.30)), sx, 0.5)


def _add_cargo_box(bm: bmesh.types.BMesh, cx: float, cy: float, cz: float, sx_dir: float, w: float = 2.4, l: float = 2.8, h: float = 2.7, is_cyl: bool = False, arm_in: float = None) -> None:
    """Clamped industrial container bay or cylindrical ore silo with dark roll-cage frame & amber lock."""
    if is_cyl:
        v3.add_cyl(bm, Vector((cx, cy, cz)), w * 0.52, w * 0.52, l, 20, SEC, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm, Vector((cx, cy, cz)), w * 0.56, w * 0.56, l * 0.22, 20, ACC, (math.pi * 0.5, 0.0, 0.0))
        for dy in (-l * 0.42, l * 0.42):
            v3.add_cyl(bm, Vector((cx, cy + dy, cz)), w * 0.58, w * 0.58, 0.26, 20, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    else:
        v3.add_box(bm, Vector((cx, cy, cz)), Vector((w, l, h)), SEC)
        for dy in (-l * 0.42, l * 0.42):
            v3.add_box(bm, Vector((cx, cy + dy, cz)), Vector((w + 0.14, 0.26, h + 0.14)), GRAPH)
        v3.add_box(bm, Vector((cx + sx_dir * (w * 0.5 + 0.06), cy, cz + h * 0.28)), Vector((0.14, l * 0.72, 0.24)), AMBER)
        v3.add_box(bm, Vector((cx + sx_dir * (w * 0.5 + 0.06), cy, cz)), Vector((0.14, l * 0.78, 0.44)), ACC)
    # Clamp arm back into spine. arm_in: |x| the arm must reach to sit inside the spine at its height
    # (upper stacked bays sit where the spine is narrow, so the fixed-length arm stopped ~45 cm short).
    if arm_in is None:
        v3.add_box(bm, Vector((cx - sx_dir * (w * 0.45), cy, cz + h * 0.46)), Vector((w * 0.9, 0.48, 0.34)), GRAPH)
    else:
        span = abs(cx) - arm_in
        v3.add_box(bm, Vector((sx_dir * (arm_in + span * 0.5), cy, cz + h * 0.46)), Vector((span, 0.48, 0.34)), GRAPH)


def _build_seabird(part_id: str, y_aft: float, y_fwd: float, spine_rx: float, spine_h: float, pod_ys: list, pod_x: float, pod_w: float, pod_l: float, pod_h: float, is_cyl: bool = False, twin_hull: bool = False, armed: bool = False, stacked_bays: bool = False) -> dict:
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new(f"Hull_{part_id}", None)
    bpy.context.collection.objects.link(root)

    bm_cab = bmesh.new()
    if twin_hull:
        # Catamaran twin armored spines (Gannet-Class!)
        for sx in (-1.0, 1.0):
            v3.add_box(bm_cab, Vector((sx * 3.8, (y_aft + y_fwd) * 0.5, 0.0)), Vector((3.4, (y_fwd - y_aft) * 0.88, spine_h * 1.65)), PRI)
            v3.add_box(bm_cab, Vector((sx * 3.8, (y_aft + y_fwd) * 0.5, spine_h * 0.825 + 0.04)), Vector((0.30, (y_fwd - y_aft) * 0.82, 0.20)), ACC)
        # Wide forward bridge linking the two catamaran hulls
        v3.add_box(bm_cab, Vector((0.0, y_fwd - 3.0, 0.2)), Vector((10.6, 5.2, spine_h * 1.5)), PRI)
        v3.add_box(bm_cab, Vector((0.0, y_aft + 2.6, 0.1)), Vector((10.2, 4.4, spine_h * 1.4)), GRAPH)
        _add_chin_cab(bm_cab, y_fwd - 0.3, 6.2, spine_h * 1.25)
    else:
        fl.loft_station_mats(bm_cab, [
            (y_aft, spine_rx * 0.92, spine_h * 0.95, -spine_h * 0.78, 0.15, PRI),
            (y_aft + 3.5, spine_rx, spine_h, -spine_h * 0.82, 0.18, PRI),
            (y_fwd - 4.2, spine_rx * 0.98, spine_h * 0.98, -spine_h * 0.80, 0.18, PRI),
            (y_fwd - 1.0, spine_rx * 0.62, spine_h * 0.62, -spine_h * 0.54, 0.10, PRI),
            (y_fwd, spine_rx * 0.36, spine_h * 0.36, -spine_h * 0.36, 0.05, GRAPH),
        ], 24)
        _add_chin_cab(bm_cab, y_fwd - 0.15, spine_rx * 1.15, spine_h * 0.95)
        v3.add_box(bm_cab, Vector((0.0, (y_aft + y_fwd) * 0.45, spine_h + 0.12)), Vector((spine_rx * 0.62, (y_fwd - y_aft) * 0.68, 0.34)), SEC)
        v3.add_box(bm_cab, Vector((0.0, (y_aft + y_fwd) * 0.45, spine_h + 0.34)), Vector((0.28, (y_fwd - y_aft) * 0.62, 0.14)), ACC)
        # --- Hero detail kit: spine ---
        sp_len = (y_fwd - y_aft) * 0.68
        sp_y0 = (y_aft + y_fwd) * 0.45 - sp_len * 0.5
        for sx in (-1.0, 1.0):
            for k in (0.22, 0.62):
                ship_polish.kit_hardpoint_door(bm_cab, M, Vector((sx * spine_rx * 0.17, sp_y0 + sp_len * k, spine_h + 0.30)), spine_rx * 0.2, min(2.0, sp_len * 0.18))
        ship_polish.kit_louvered_hump(bm_cab, M, y_aft + 0.6, min(y_aft + 0.6 + 4.4, sp_y0 - 0.2), spine_h * 0.78, spine_rx * 0.42, 0.7)
        # Cab cheek window rows just behind the chin cockpit
        for sx in (-1.0, 1.0):
            pts = []
            for i in range(4):
                wy = y_fwd - 4.6 - i * 0.95
                wz = spine_h * 0.45
                pts.append((spine_rx * 0.93, wy, wz, 0.35))
            ship_polish.kit_window_row(bm_cab, M, sx, pts)

    if armed:
        # Armed Q-Ship dorsal twin phaser turret (Skua-Class!)
        v3.add_cyl(bm_cab, Vector((0.0, 2.5, spine_h + 0.65)), 1.65, 1.35, 0.65, 24, GRAPH)
        for sx in (-0.52, 0.52):
            v3.add_cyl(bm_cab, Vector((sx, 5.4, spine_h + 0.65)), 0.24, 0.18, 4.4, 16, GUN, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_cab, Vector((sx, 7.75, spine_h + 0.65)), 0.14, 0.20, 0.38, 14, CYAN, (math.pi * 0.5, 0.0, 0.0))
    v3.finish_obj(f"{part_id}_Cab", bm_cab, mats, root, smooth_deg=34.0)

    bm_bays = bmesh.new()
    for sx in (-1.0, 1.0):
        # Cargo container bays along each flank
        for cy in pod_ys:
            if stacked_bays:
                # Upper bay: arm reaches into the spine (2026-11-29 fix; QA found these 18 bays floating)
                _add_cargo_box(bm_bays, sx * pod_x, cy,  pod_h * 0.54, sx, pod_w, pod_l, pod_h * 0.86, is_cyl, arm_in=spine_rx * 0.5)
                _add_cargo_box(bm_bays, sx * pod_x, cy, -pod_h * 0.54, sx, pod_w, pod_l, pod_h * 0.86, is_cyl)
            else:
                _add_cargo_box(bm_bays, sx * pod_x, cy, -0.1, sx, pod_w, pod_l, pod_h, is_cyl)
        # Aft heavy industrial thruster bank + ring-pylon shoulder mount at y = -4.2 -> z = 0
        v3.add_box(bm_bays, Vector((sx * (spine_rx + 1.8), y_aft + 2.8, 0.0)), Vector((3.8, 4.4, 1.65)), GRAPH)
        v3.add_cyl(bm_bays, Vector((sx * (spine_rx + 1.6), y_aft + 2.4, 0.1)), 1.02, 1.02, 3.8, 20, GUN, (math.pi * 0.5, 0.0, 0.0))
        v3.add_nozzle(bm_bays, Vector((sx * (spine_rx + 1.6), y_aft + 0.6, 0.1)), 1.0, 1.1, 20, GRAPH, GUN, CYAN, GLASS)
        ship_polish.kit_vent_slits(bm_bays, M, Vector((sx * (spine_rx + 3.05), y_aft + 2.0, 0.85)), 3, 0.30, True, 1.4)
        ship_polish.kit_rcs_ring(bm_bays, M, Vector((sx * (spine_rx + 3.05), y_aft + 4.1, 0.78)), 0.36)
        # Ring-pylon shoulder strut spanning solidly from spine_rx out to x = ±11.2 at y = -4.2 -> z = 0
        p_span = max(3.2, 11.4 - spine_rx * 0.8)
        p_cx = spine_rx * 0.8 + p_span * 0.5
        v3.add_box(bm_bays, Vector((sx * p_cx, -4.2, 0.0)), Vector((p_span, 2.2, 1.1)), GRAPH)
        ship_polish.kit_warp_plate(bm_bays, M, Vector((sx * (p_cx + p_span * 0.28), -4.2, 0.56)), min(1.4, p_span * 0.3), 1.2)

    # Central Epstein drive bell + docking collar (tucked onto aft cross-beam on catamaran)
    v3.add_nozzle(bm_bays, Vector((0.0, y_aft + 0.5, 0.1)), min(2.2, spine_rx * 0.5), 1.6, 24, GRAPH, GUN, CYAN, GLASS)
    collar_y = (y_aft + 2.6) if twin_hull else -1.0
    collar_z = -spine_h * 0.68 if twin_hull else -spine_h * 0.80
    v3.add_cyl(bm_bays, Vector((0.0, collar_y, collar_z)), 1.65, 1.45, 0.48, 24, GUN)
    v3.finish_obj(f"{part_id}_Bays", bm_bays, mats, root, smooth_deg=28.0)
    return fl.export_upright(f"hull_{part_id}", 4.2)


def main() -> None:
    report = [
        _build_seabird("tern",       -7.0,  9.5, 2.7, 1.75, [1.5],                              4.2, 1.8, 2.8, 1.9, False),
        _build_seabird("petrel",     -8.0, 12.5, 3.0, 1.85, [2.5, 6.2],                         4.5, 1.9, 2.9, 2.0, True),
        _build_seabird("puffin",     -7.6, 11.2, 3.6, 2.25, [0.5, 4.2],                         5.1, 2.3, 3.0, 2.5, False),
        _build_seabird("skua",       -8.6, 13.8, 3.9, 2.35, [0.2, 4.0],                         5.5, 2.4, 3.1, 2.6, False, False, True),
        _build_seabird("gannet",     -9.6, 16.2, 4.5, 2.45, [-1.2, 2.4, 6.0, 9.6],              7.0, 2.4, 2.9, 2.8, False, True,  False),
        _build_seabird("cormorant", -10.5, 19.2, 4.4, 2.55, [-1.5, 2.2, 5.9, 9.6, 13.3],        6.0, 2.6, 3.1, 2.7, True,  False, False),
        _build_seabird("albatross", -11.2, 20.5, 5.0, 2.85, [-1.8, 2.0, 5.8, 9.6, 13.4],        6.8, 2.8, 3.2, 2.6, False, False, False, True),
        _build_seabird("shearwater",-12.0, 22.8, 5.4, 3.10, [-2.2, 1.6, 5.4, 9.2, 13.0, 16.8],  7.4, 3.0, 3.2, 2.8, False, False, True,  True),
    ]
    print("\n=== SEA-BIRD CARGO FLEET SUMMARY ===")
    for r in report:
        print(f"  {r['id']:24s} | {r['meshes']} meshes | {r['tris']:5d} tris")


if __name__ == "__main__":
    main()
