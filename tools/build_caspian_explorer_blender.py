"""
Build Hero v3 Caspian Explorer Saucer-Class (assets/models/ships/modular/hull_caspian_explorer.glb):
  Inspired by Starfleet Voyager/Defiant x Elite Caspian Explorer:
    - Wide, sleek 4:1 low-profile 48-seg stepped concentric-ring circular saucer prow
    - Recessed dark-graphite central astrometrics sensor core + crisp white perimeter rim LEDs
    - Rear-set curved panoramic canopy spine sweeping smoothly down into the saucer terrace
    - Hard-edged stepped aft outboard engine flanks & recessed mechanical trenches
    - Standardized HS_* Hero v3 ceramic + matte-graphite normal-mapped materials (live Fleet Livery tinting)

Exports in Godot's upright frame (+Z nose, +Y dorsal, z_ring=0) so all 4 modular retractable Alcubierre
Drive Rings, Mission Cores, KSP snapped pods, and Fleet Liveries work seamlessly!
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
import ship_polish
ship_polish.install(v3)


def build_caspian_explorer(export_upright: bool = True) -> None:
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.materials):
        for item in list(block):
            if item.users == 0:
                block.remove(item)

    if not os.path.exists(v3.TEX_NORMAL):
        v3.generate_clean_aztec_textures(1024)

    m_pri = v3.make_ceramic_mat("HS_Aztec_Primary", (1.0, 1.0, 1.0), metal=0.18, norm_strength=0.45)
    m_sec = v3.make_ceramic_mat("HS_Aztec_Secondary", (0.76, 0.77, 0.78), metal=0.26, norm_strength=0.42)
    m_acc = v3.make_ceramic_mat("HS_Aztec_Accent", (0.76, 0.14, 0.16), metal=0.20, norm_strength=0.30)
    m_graph = v3.make_solid_mat("HS_Dark_Metal", (0.14, 0.16, 0.20), metal=0.50, rough=0.48)
    m_gun = v3.make_solid_mat("HS_Titanium_Frame", (0.24, 0.27, 0.32), metal=0.62, rough=0.36)
    m_glass = v3.make_solid_mat("HS_Canopy_Glass", (0.06, 0.14, 0.22), metal=0.25, rough=0.06, emit=(0.08, 0.28, 0.44), emit_energy=0.45)
    m_cyan = v3.make_solid_mat("HS_Alcubierre_Cyan", (0.28, 0.88, 1.0), metal=0.0, rough=0.18, emit=(0.28, 0.90, 1.0), emit_energy=3.8)
    m_amber = v3.make_solid_mat("HS_Accent_Amber", (0.96, 0.64, 0.18), metal=0.15, rough=0.28, emit=(1.0, 0.68, 0.20), emit_energy=2.4)
    m_nav = v3.make_solid_mat("HS_Headlight_White", (1.0, 0.98, 0.92), metal=0.0, rough=0.15, emit=(1.0, 0.98, 0.92), emit_energy=3.2)
    m_win = v3.make_solid_mat("HS_Window_Warm", (1.0, 0.92, 0.72), metal=0.0, rough=0.15, emit=(1.0, 0.92, 0.72), emit_energy=2.6)

    mats = [m_pri, m_sec, m_acc, m_graph, m_gun, m_glass, m_cyan, m_amber, m_nav, m_win]
    PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, AMBER, NAV, WIN = range(10)

    root = bpy.data.objects.new("Hull_CaspianExplorer", None)
    bpy.context.collection.objects.link(root)

    yc = 4.6  # Saucer center along +Y nose axis

    # =========================================================================
    # 1. STEPPED CONCENTRIC-RING 48-SEG SAUCER PROW (4:1 sleek low profile!)
    # =========================================================================
    bm_sauc = bmesh.new()
    # Recessed matte-graphite equator trench (r = 9.25m, z = -0.35 .. +0.35)
    v3.add_cyl(bm_sauc, Vector((0.0, yc, 0.0)), 9.25, 9.25, 0.72, 48, GRAPH)
    # Outer beveled saucer rim (dorsal & ventral)
    v3.add_cyl(bm_sauc, Vector((0.0, yc,  0.55)), 9.55, 8.10, 0.55, 48, PRI)
    v3.add_cyl(bm_sauc, Vector((0.0, yc, -0.55)), 8.10, 9.55, 0.55, 48, PRI)
    # Second concentric stepped terrace ring (classic Caspian / Starfleet saucer tiers!)
    v3.add_cyl(bm_sauc, Vector((0.0, yc,  0.96)), 7.85, 6.20, 0.42, 48, SEC)
    v3.add_cyl(bm_sauc, Vector((0.0, yc, -0.92)), 6.40, 7.85, 0.36, 48, SEC)
    # Third inner dorsal terrace + recessed dark-graphite central astrometrics ring core!
    v3.add_cyl(bm_sauc, Vector((0.0, yc,  1.28)), 5.85, 4.45, 0.32, 48, PRI)
    v3.add_cyl(bm_sauc, Vector((0.0, yc,  1.48)), 3.15, 2.85, 0.24, 40, GRAPH)
    v3.add_cyl(bm_sauc, Vector((0.0, yc,  1.56)), 2.25, 1.95, 0.20, 36, GUN)
    v3.add_cyl(bm_sauc, Vector((0.0, yc,  1.64)), 1.05, 0.90, 0.16, 28, CYAN)  # glowing central sensor ring!

    # Crisp radial armor sector ribs & forward perimeter white LED accent slits
    for deg in (-75, -50, -25, 0, 25, 50, 75):
        a = math.radians(deg)
        sx_r, sy_r = math.sin(a), math.cos(a)
        # Subtle thin perimeter white LED slit embedded flush into the forward bevel rim
        if abs(deg) <= 60:
            v3.add_box(bm_sauc, Vector((sx_r * 8.65, yc + sy_r * 8.65, 0.60)), Vector((0.85, 0.22, 0.16)), NAV, (0.0, 0.0, -a))
        # Subtle warm perimeter cabin window pips along the equator rim
        v3.add_box(bm_sauc, Vector((sx_r * 9.32, yc + sy_r * 9.32, 0.02)), Vector((0.68, 0.16, 0.16)), WIN, (0.0, 0.0, -a))
    # Subtle crimson livery chevron stripe framing the saucer shoulders
    for sx in (-1.0, 1.0):
        v3.add_box(bm_sauc, Vector((sx * 6.8, yc - 2.2, 0.92)), Vector((1.25, 4.8, 0.16)), ACC, (0.0, 0.0, sx * 0.25))

    v3.finish_obj("Caspian_Saucer", bm_sauc, mats, root, smooth_deg=44.0)

    # =========================================================================
    # 2. REAR-SET CURVED CANOPY SPINE (Sweeps gracefully into the saucer!)
    # =========================================================================
    bm_spine = bmesh.new()
    # Raised sleek central bridge spine running from aft (-8.6) forward into the saucer core (+2.2)
    spine_stations = [
        # (y,    rx,   z_top, z_bot, z_chine)
        (-8.6,  2.55,  2.10, -1.05,  0.25),
        (-5.8,  3.65,  2.85, -1.25,  0.30),
        (-2.2,  3.85,  2.92, -1.25,  0.30),
        ( 1.2,  3.45,  2.15, -1.05,  0.25),
        ( 3.2,  2.45,  1.52, -0.85,  0.20),
    ]
    spine_rings = [v3.smooth_aerofoil_ring(y, rx, zt, zb, zc, 28) for (y, rx, zt, zb, zc) in spine_stations]
    v3.add_loft(bm_spine, spine_rings, PRI, True)

    # Sleek rear-set curved dark panoramic cockpit canopy (y = -4.2 .. +0.6)
    canopy_rings = [
        [Vector((-1.55, -4.2, 2.35)), Vector((-0.95, -4.2, 3.05)), Vector((0.95, -4.2, 3.05)), Vector((1.55, -4.2, 2.35)), Vector((1.35, -4.2, 2.00)), Vector((-1.35, -4.2, 2.00))],
        [Vector((-1.35, -1.8, 2.20)), Vector((-0.82, -1.8, 2.86)), Vector((0.82, -1.8, 2.86)), Vector((1.35, -1.8, 2.20)), Vector((1.18, -1.8, 1.85)), Vector((-1.18, -1.8, 1.85))],
        [Vector((-0.95,  0.6, 1.65)), Vector((-0.55,  0.6, 2.08)), Vector((0.55,  0.6, 2.08)), Vector((0.95,  0.6, 1.65)), Vector((0.80,  0.6, 1.38)), Vector((-0.80,  0.6, 1.38))],
    ]
    v3.add_loft(bm_spine, canopy_rings, GLASS, True)
    # Titanium canopy arch frame + glowing amber heat-sink cell array flanking the spine (Caspian signature!)
    v3.add_box(bm_spine, Vector((0.0, -4.35, 2.65)), Vector((3.25, 0.45, 0.85)), GRAPH)
    for sx in (-1.0, 1.0):
        for hi in range(4):
            v3.add_box(bm_spine, Vector((sx * 2.55, -5.8 + hi * 0.65, 2.15)), Vector((0.42, 0.36, 0.18)), AMBER, (0.0, sx * 0.25, 0.0))

    v3.finish_obj("Caspian_BridgeSpine", bm_spine, mats, root, smooth_deg=44.0)

    # =========================================================================
    # 3. HARD-EDGED STEPPED AFT ENGINE FLANKS & RECESSED MECHANICAL TRENCHES
    # =========================================================================
    bm_aft = bmesh.new()
    for sx in (-1.0, 1.0):
        # Connecting dark-graphite structural mechanical bridge from saucer/spine to aft engine pods
        v3.add_box(bm_aft, Vector((sx * 5.8, -4.6, 0.0)), Vector((4.6, 5.2, 1.45)), GRAPH)
        # Hard-edged stepped outboard armored engine sponson (x = ±7.2 .. ±10.8, y = -8.4 .. -0.8)
        pod_rings = [
            [Vector((sx * 7.2, -8.4,  0.95)), Vector((sx * 10.2, -8.0,  0.72)), Vector((sx * 10.6, -7.8, 0.0)), Vector((sx * 10.2, -8.0, -0.72)), Vector((sx * 7.2, -8.4, -0.95))],
            [Vector((sx * 7.2, -1.6,  0.90)), Vector((sx * 10.2, -1.8,  0.68)), Vector((sx * 10.6, -2.0, 0.0)), Vector((sx * 10.2, -1.8, -0.68)), Vector((sx * 7.2, -1.6, -0.90))],
            [Vector((sx * 7.4, -0.4,  0.60)), Vector((sx *  9.4, -0.6,  0.48)), Vector((sx *  9.7, -0.8, 0.0)), Vector((sx *  9.4, -0.6, -0.48)), Vector((sx * 7.4, -0.4, -0.60))],
        ]
        if sx < 0:
            pod_rings = [list(reversed(r)) for r in pod_rings]
        v3.add_loft(bm_aft, pod_rings, SEC, True)
        # Forward recessed dark intake scoop on each outboard sponson (Caspian concept signature!)
        v3.add_box(bm_aft, Vector((sx * 8.5, -0.35, 0.0)), Vector((1.55, 0.65, 0.88)), GRAPH)
        v3.add_box(bm_aft, Vector((sx * 8.5, -0.02, 0.0)), Vector((1.15, 0.14, 0.55)), CYAN)
        # Aft heavy ribbed circular thruster nozzle on each sponson
        v3.add_cyl(bm_aft, Vector((sx * 8.6, -8.9, 0.0)), 1.05, 0.92, 1.4, 28, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm_aft, Vector((sx * 8.6, -9.65, 0.0)), 0.85, 0.90, 0.28, 28, CYAN, (math.pi * 0.5, 0.0, 0.0))
        # Subtle crimson racing stripe on outer sponson top
        v3.add_box(bm_aft, Vector((sx * 8.8, -4.8, 0.84)), Vector((0.55, 5.2, 0.14)), ACC)

    # Central large main Epstein drive bell + flanking impulse slits at y = -9.0
    v3.add_cyl(bm_aft, Vector((0.0, -9.2, 0.35)), 1.72, 1.45, 1.65, 32, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm_aft, Vector((0.0, -10.08, 0.35)), 1.38, 1.45, 0.32, 32, CYAN, (math.pi * 0.5, 0.0, 0.0))
    # Ventral Deck-2 docking collar
    v3.add_cyl(bm_aft, Vector((0.0, -1.0, -1.35)), 1.75, 1.55, 0.50, 24, GUN)
    v3.add_cyl(bm_aft, Vector((0.0, -1.0, -1.60)), 1.25, 1.25, 0.12, 24, GRAPH)

    v3.finish_obj("Caspian_AftFlanks", bm_aft, mats, root, smooth_deg=26.0)

    if export_upright:
        # Bake proper right-handed upright transform: rot_z(180) @ rot_x(+90) then shift +4.2 along +Z so aft sponsons align at z=0
        xf = Matrix.Translation((0.0, 0.0, 4.2)) @ Matrix.Rotation(math.pi, 4, 'Z') @ Matrix.Rotation(math.pi * 0.5, 4, 'X')
        for obj in bpy.data.objects:
            if obj.type == "MESH":
                obj.data.transform(xf)
                obj.data.update()

        mod_dir = os.path.join(v3.OUT_DIR, "modular")
        blend_dir = os.path.join(mod_dir, "blend")
        os.makedirs(blend_dir, exist_ok=True)
        blend_path = os.path.join(blend_dir, "hull_caspian_explorer.blend")
        glb_path = os.path.join(mod_dir, "hull_caspian_explorer.glb")
        bpy.ops.wm.save_as_mainfile(filepath=blend_path)
        bpy.ops.export_scene.gltf(
            filepath=glb_path,
            export_format="GLB",
            export_apply=True,
            export_texcoords=True,
            export_normals=True,
            export_materials="EXPORT",
        )
        meshes = [o for o in bpy.data.objects if o.type == "MESH"]
        tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in meshes)
        print(f"EXPORTED {glb_path}: {len(meshes)} meshes, {tris} tris")


if __name__ == "__main__":
    build_caspian_explorer(export_upright=bpy.app.background)
