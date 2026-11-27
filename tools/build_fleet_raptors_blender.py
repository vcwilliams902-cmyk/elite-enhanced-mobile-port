"""
Build the 8 remaining Birds-of-Prey (Combat / Warbird) authored ship hulls at the Hero v3 bar:
  1. hull_merlin.glb      : Merlin-Class Fighter       (Razor-compact dart + clipped ring-merged wings)
  2. hull_sparrowhawk.glb : Sparrowhawk-Class Shuttle  (Armored assault drop-shuttle + chin turret)
  3. hull_harrier.glb     : Harrier-Class Gunship      (Heavy twin-boom nose cannons + armored brow)
  4. hull_falcon.glb      : Falcon-Class Corvette      (Wide swept predator + dual dorsal stabilizer spines)
  5. hull_osprey.glb      : Osprey-Class Frigate       (Forward-swept assault blades + torpedo prow)
  6. hull_gyrfalcon.glb   : Gyrfalcon-Class Destroyer  (Twin-pronged dread-wing warbird + 4 lances)
  7. hull_eagle.glb       : Eagle-Class Cruiser        (Capital warbird + twin-tier swept wings + dorsal bridge)
  8. hull_condor.glb      : Condor-Class Battleship    (Apex dreadnought warbird + triple wing-blades + spinal lance)

(Complements live Kestrel-Class Interceptor -> 9/9 Birds-of-Prey Combat classes!)
Every hull merges its outer wingtips cleanly into the Alcubierre Ring / Starfury Strike Ring hubs at (x=±11.6, y=-4.2)!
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

PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, BUSS, AMBER, NAV, WIN = range(11)
M = dict(PRI=PRI, SEC=SEC, ACC=ACC, GRAPH=GRAPH, GUN=GUN, GLASS=GLASS, CYAN=CYAN, BUSS=BUSS, AMBER=AMBER, NAV=NAV, WIN=WIN)


def _side_x(rx, zt, zc, z):
    """x on the smooth_aerofoil_ring top half where the hull reaches height z."""
    k = max(0.0, min(1.0, (z - zc) / max(1e-4, zt - zc)))
    sa = k ** (1.0 / 0.78)
    return rx * math.sqrt(max(0.0, 1.0 - sa * sa))


def _build_raptor(
    part_id: str,
    y_aft: float,
    y_neck0: float,
    y_neck1: float,
    y_head: float,
    y_tip: float,
    body_rx: float,
    neck_rx: float,
    head_rx: float,
    body_h: float,
    twin_prongs: bool = False,
    twin_wings: bool = False,
    quad_lances: bool = False,
    spinal_lance: bool = False,
    boxy_shuttle: bool = False,
) -> dict:
    mats = fl.reset_v3_scene()
    root = bpy.data.objects.new(f"Hull_{part_id}", None)
    bpy.context.collection.objects.link(root)

    bm_f = bmesh.new()
    fl.loft_station_mats(bm_f, [
        (y_aft, body_rx * 0.62, body_h * 0.65, -body_h * 0.50, 0.10, PRI),
        (y_aft + 3.0, body_rx, body_h, -body_h * 0.65, 0.14, PRI),
        (y_neck0, body_rx * 0.88, body_h * 0.92, -body_h * 0.60, 0.12, PRI),
        (y_neck0 + 2.4, neck_rx, body_h * 0.58, -body_h * 0.42, 0.08, PRI),
        (y_neck1, neck_rx * 0.92, body_h * 0.54, -body_h * 0.40, 0.08, PRI),
        (y_head, head_rx, body_h * 0.72, -body_h * 0.48, 0.10, PRI),
        (y_tip - 1.5, head_rx * 0.62, body_h * 0.44, -body_h * 0.30, 0.06, PRI),
        (y_tip - 1.45, head_rx * 0.60, body_h * 0.43, -body_h * 0.29, 0.06, GRAPH),
        (y_tip, head_rx * 0.28, body_h * 0.22, -body_h * 0.16, 0.03, GRAPH),
    ], 32)
    # Recessed predator command dome on head (embedded cleanly, 0 floating)
    v3.add_cyl(bm_f, Vector((0.0, y_head + 0.6, body_h * 0.64)), head_rx * 0.56, head_rx * 0.44, 0.36, 28, GRAPH)
    v3.add_cyl(bm_f, Vector((0.0, y_head + 0.6, body_h * 0.72)), head_rx * 0.42, head_rx * 0.26, 0.34, 28, GLASS)
    v3.add_cyl(bm_f, Vector((0.0, y_head + 0.6, body_h * 0.79)), head_rx * 0.24, head_rx * 0.16, 0.22, 20, WIN)
    # Dorsal neck spine accent
    st0 = y_neck0 + 2.0
    v3.add_box(bm_f, Vector((0.0, (st0 + y_head) * 0.5, body_h * 0.56)), Vector((0.28, max(1.5, y_head - st0), 0.30)), ACC)

    # --- Hero detail kit: body ---
    if not boxy_shuttle:
        # Wraparound cockpit on the forward slope of the body, ahead of the radiator hump
        cy0, cy1 = y_neck0 - 2.2, y_neck0 + 1.6
        z_c0 = body_h * 0.94 - 0.22
        z_c1 = body_h * 0.69 - 0.22
        can_w = body_rx * 0.31
        ship_polish.kit_canopy(bm_f, M, cy0, cy1, z_c0, z_c1, can_w, can_w * 0.6, 0.70, 0.34)
    # Warm cabin window rows along the body cheeks, hugging the hull curve
    for sx in (-1.0, 1.0):
        pts = []
        y_a, y_b = y_aft + 3.4, y_neck0 - 1.0
        for i in range(5):
            t = i / 4.0
            wy = y_a + (y_b - y_a) * t
            rx = body_rx + (body_rx * 0.88 - body_rx) * t
            zt = body_h + (body_h * 0.92 - body_h) * t
            wz = body_h * 0.62
            x0 = _side_x(rx, zt, 0.13, wz - 0.05)
            x1 = _side_x(rx, zt, 0.13, wz + 0.05)
            lean = math.atan2(x0 - x1, 0.10)   # how far the hull normal leans up from horizontal
            pts.append((_side_x(rx, zt, 0.13, wz), wy, wz, lean))
        ship_polish.kit_window_row(bm_f, M, sx, pts)

    if boxy_shuttle:
        # Armored drop-troop dorsal pod (Sparrowhawk!)
        v3.add_box(bm_f, Vector((0.0, -2.5, body_h * 0.92)), Vector((body_rx * 1.15, 6.2, 1.15)), SEC)
        v3.add_box(bm_f, Vector((0.0, -2.5, body_h * 0.92 + 0.62)), Vector((0.30, 5.4, 0.14)), ACC)
    if spinal_lance:
        # Apex Dreadnought forward spinal plasma cannon (Condor!)
        v3.add_cyl(bm_f, Vector((0.0, y_tip + 3.2, 0.0)), 0.72, 0.52, 7.2, 24, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm_f, Vector((0.0, y_tip + 6.9, 0.0)), 0.44, 0.28, 0.75, 20, CYAN, (math.pi * 0.5, 0.0, 0.0))
    v3.finish_obj(f"{part_id}_Fuselage", bm_f, mats, root, smooth_deg=44.0)

    bm_w = bmesh.new()
    for sx in (-1.0, 1.0):
        # Primary feathered predator wing merging directly into the Alcubierre Ring hub at (x = ±11.6, y = -4.2)!
        w_r = [
            [Vector((sx * (body_rx * 0.72), y_aft + 1.4, body_h * 0.48)), Vector((sx * (body_rx * 0.72), y_neck0 + 0.8, body_h * 0.40)), Vector((sx * (body_rx * 0.72), y_neck0 + 1.4, 0.10)), Vector((sx * (body_rx * 0.72), y_neck0 + 0.6, -body_h * 0.34)), Vector((sx * (body_rx * 0.72), y_aft + 1.4, -body_h * 0.44))],
            [Vector((sx * 7.8, -6.4, 0.68)), Vector((sx * 7.8, -1.2, 0.56)), Vector((sx * 7.8, -0.4, 0.06)), Vector((sx * 7.8, -1.4, -0.46)), Vector((sx * 7.8, -6.4, -0.58))],
            [Vector((sx * 11.6, -6.0, 0.48)), Vector((sx * 11.6, -2.4, 0.44)), Vector((sx * 11.6, -1.8, 0.00)), Vector((sx * 11.6, -2.6, -0.42)), Vector((sx * 11.6, -6.0, -0.48))],
        ]
        if sx < 0:
            w_r = [list(reversed(r)) for r in w_r]
        v3.add_loft(bm_w, w_r, PRI, True)
        v3.add_box(bm_w, Vector((sx * 7.6, -3.8, 0.66)), Vector((6.6, 0.30, 0.12)), ACC, (0.0, sx * 0.05, -sx * 0.14))

        # --- Hero detail kit: wings ---
        ship_polish.kit_tip_cap(bm_w, M, sx, 10.5, 11.75, -6.2, -1.95, -6.1, -1.6, 0.62, 0.56)
        ship_polish.kit_hardpoint_door(bm_w, M, Vector((sx * 6.2, -1.75, 0.70)), 1.4, 1.5, sx * 0.06)
        # Vents sit on the inner wing deck: follow its slope from the root (body_rx*0.72) to x = 7.8
        vx = max(5.4, body_rx * 0.72 + 1.6)
        t_v = (vx - body_rx * 0.72) / (7.8 - body_rx * 0.72)
        vz = body_h * 0.48 + (0.68 - body_h * 0.48) * t_v
        ship_polish.kit_vent_slits(bm_w, M, Vector((sx * vx, -5.6, vz)))
        ship_polish.kit_rcs_ring(bm_w, M, Vector((sx * 9.9, -4.1, 0.50)), 0.45)
        ship_polish.kit_warp_plate(bm_w, M, Vector((sx * 8.6, -5.4, 0.66)), 1.3, 1.0, sx * 0.05)
        ship_polish.kit_headlight(bm_w, M, Vector((sx * 5.0, -0.2, 0.10)), sx)

        if twin_wings:
            # Upper dihedral predator blade wing (Eagle / Condor capital warbirds!)
            w_up = [
                [Vector((sx * (body_rx * 0.65), -6.8, body_h * 0.65)), Vector((sx * (body_rx * 0.65), -1.4, body_h * 0.58)), Vector((sx * (body_rx * 0.65), -1.4, body_h * 0.32)), Vector((sx * (body_rx * 0.65), -6.8, body_h * 0.36))],
                [Vector((sx * 9.8, -5.8, 3.8)), Vector((sx * 9.8, -2.2, 3.6)), Vector((sx * 9.8, -2.2, 3.2)), Vector((sx * 9.8, -5.8, 3.35))],
            ]
            if sx < 0:
                w_up = [list(reversed(r)) for r in w_up]
            v3.add_loft(bm_w, w_up, SEC, True)
            v3.add_cyl(bm_w, Vector((sx * 9.8, 1.2, 3.5)), 0.44, 0.34, 6.8, 20, GRAPH, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_w, Vector((sx * 9.8, 4.75, 3.5)), 0.26, 0.16, 0.68, 18, BUSS, (math.pi * 0.5, 0.0, 0.0))

        if twin_prongs:
            # Forward armored assault prongs flanking the neck (Harrier / Osprey / Gyrfalcon!)
            v3.add_box(bm_w, Vector((sx * (body_rx * 0.85), (y_neck0 + y_head) * 0.5, 0.0)), Vector((1.55, max(5.5, y_head - y_neck0 + 2.0), 0.95)), SEC)
            v3.add_cyl(bm_w, Vector((sx * (body_rx * 0.85), y_head + 1.8, 0.0)), 0.36, 0.26, 4.6, 18, GRAPH, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_w, Vector((sx * (body_rx * 0.85), y_head + 4.25, 0.0)), 0.20, 0.26, 0.45, 16, CYAN, (math.pi * 0.5, 0.0, 0.0))

        # Wingtip heavy phaser cannon(s) jutting forward from the wing-to-ring junction
        l_offs = [11.4, 8.6] if quad_lances else [11.4]
        for lx in l_offs:
            # Armoured root housing faired into the wing, then a tapered barrel with muzzle rings
            v3.add_cyl(bm_w, Vector((sx * lx, -1.6, 0.0)), 0.70, 0.58, 3.2, 10, SEC, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_w, Vector((sx * lx, 0.15, 0.0)), 0.58, 0.40, 0.5, 10, GRAPH, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_w, Vector((sx * lx, 2.3, 0.0)), 0.38, 0.28, 4.4, 10, GRAPH, (math.pi * 0.5, 0.0, 0.0))
            for ry in (2.6, 3.4):
                v3.add_cyl(bm_w, Vector((sx * lx, ry, 0.0)), 0.40, 0.40, 0.18, 10, GUN, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_w, Vector((sx * lx, 4.65, 0.0)), 0.34, 0.24, 0.40, 10, ACC, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_w, Vector((sx * lx, 5.05, 0.0)), 0.22, 0.12, 0.42, 10, BUSS, (math.pi * 0.5, 0.0, 0.0))

    # Aft radiator hump + main & impulse drives + docking collar
    v3.add_box(bm_w, Vector((0.0, y_tip + 0.02, 0.03)), Vector((0.52, 0.14, 0.14)), NAV)
    if boxy_shuttle:
        v3.add_box(bm_w, Vector((0.0, -4.4, body_h * 0.94)), Vector((2.6, 4.4, 0.72)), GRAPH)
    else:
        ship_polish.kit_louvered_hump(bm_w, M, y_aft + 1.6, y_neck0 - 2.9, body_h * 0.74, body_rx * 0.36, 0.83)
    v3.add_nozzle(bm_w, Vector((0.0, y_aft + 0.2, 0.12)), min(2.0, body_rx * 0.38), 1.5, 24, GRAPH, GUN, CYAN, GLASS)
    v3.add_cyl(bm_w, Vector((0.0, -2.5, -body_h * 0.65)), 1.65, 1.45, 0.45, 24, GUN)
    v3.finish_obj(f"{part_id}_WingsAndChassis", bm_w, mats, root, smooth_deg=26.0)
    return fl.export_upright(f"hull_{part_id}", 4.2)


def main() -> None:
    report = [
        _build_raptor("merlin",      -7.2, -1.8,  2.8,  6.4, 10.2, 3.6, 1.15, 1.85, 1.65),
        _build_raptor("sparrowhawk", -8.0, -0.5,  4.2,  8.6, 12.6, 4.4, 1.85, 2.35, 2.05, False, False, False, False, True),
        _build_raptor("harrier",     -8.8, -0.8,  5.5, 10.5, 14.8, 4.8, 1.45, 2.45, 2.15, True,  False, False),
        _build_raptor("falcon",      -9.2, -0.6,  6.8, 12.2, 16.8, 5.2, 1.35, 2.65, 2.25, False, False, True),
        _build_raptor("osprey",      -9.6, -0.4,  7.4, 13.2, 18.2, 5.6, 1.55, 2.85, 2.40, True,  False, True),
        _build_raptor("gyrfalcon",  -10.2,  0.2,  8.2, 14.6, 19.8, 6.0, 1.75, 3.15, 2.55, True,  True,  True),
        _build_raptor("eagle",      -11.0,  0.8,  9.2, 16.2, 21.8, 6.6, 1.95, 3.45, 2.80, False, True,  True),
        _build_raptor("condor",     -11.8,  1.2, 10.0, 17.5, 23.4, 7.2, 2.25, 3.85, 3.05, True,  True,  True,  True),
    ]
    print("\n=== BIRDS-OF-PREY COMBAT FLEET SUMMARY ===")
    for r in report:
        print(f"  {r['id']:24s} | {r['meshes']} meshes | {r['tris']:5d} tris")


if __name__ == "__main__":
    main()
