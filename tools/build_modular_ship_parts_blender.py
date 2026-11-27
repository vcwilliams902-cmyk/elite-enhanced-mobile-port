"""
Build the complete Pacifica Dry Dock Modular Aztec Ship Kit (Blender 5.3.0):
  Outputs to assets/models/ships/modular/:
    Hulls (Skeleton + UV-mapped Aztec Panel layers + Docking Collar + Wing-Hinge Sockets):
      - hull_wedge.glb            : Coalition Aztec Wedge (Hero Corvette)
      - hull_corellian_trader.glb : Corellian Saucer-Trader (YT-1300/2400 inspired saucer + mandibles + offset cockpit)
      - hull_bird_of_prey.glb     : Raptor Swept-Wing (Bird-of-Prey predator beak + swept wings + wingtip lances)
      - hull_freighter_prow.glb   : Pacifica Limo-Wedge (stretched notched deflector freighter)
    Mission Cores (snap cleanly inside R < 10.8m ring clearance):
      - core_cargo_pods.glb       : Twin chamfered flank cargo containers
      - core_drone_bay.glb        : Armored dorsal-flank AI wingman / drone launch bays
      - core_refinery.glb         : Ring mining ore-hopper spine & plasma collector scoop
    Retractable Alcubierre Drive Rings (all support HeroShipBuilder.set_ring_fold):
      - drive_twin_swept.glb      : Twin retractable Alcubierre rings <-> TIE-Fighter wings
      - drive_triple_heavy.glb    : Triple stacked heavy freighter retractable rings
      - drive_combat_ring.glb     : Single thick high-output combat ring + oversized strike nacelles
      - drive_crescent_arc.glb    : Open 180-deg dorsal merchant half-ring arc

Coordinate convention (matches hero_ship.glb & hero_ship_v2.glb in Godot):
  - Blender +Z -> Godot +Y (Nose forward in flight / Tower UP when landed on Berth A-1)
  - Blender +Y -> Godot -Z (Dorsal / Canopy side)
  - Blender +X -> Godot +X (Starboard)

Run:
  blender -b --factory-startup --python-exit-code 1 -P tools/build_modular_ship_parts_blender.py
"""

import math
import os
import sys
import bmesh
import bpy
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
SHIPS_DIR = os.path.join(PROJECT_DIR, "assets/models/ships")
MOD_DIR = os.path.join(SHIPS_DIR, "modular")
BLEND_DIR = os.path.join(MOD_DIR, "blend")
os.makedirs(MOD_DIR, exist_ok=True)
os.makedirs(BLEND_DIR, exist_ok=True)

# Reuse the Aztec generator & geometry helpers from build_hero_ship_v2_blender.py
sys.path.insert(0, os.path.join(PROJECT_DIR, "tools"))
import build_hero_ship_v2_blender as base


def make_kit_materials() -> tuple:
    """Standardized material names so Godot can tint Fleet Liveries live without losing Aztec textures."""
    m_pri = base.make_aztec_material("HS_Aztec_Primary", (1.0, 1.0, 1.0), metal=0.28)
    m_acc = base.make_aztec_material("HS_Aztec_Accent", (0.78, 0.16, 0.15), metal=0.22)
    m_sec = base.make_aztec_material("HS_Aztec_Secondary", (0.78, 0.82, 0.88), metal=0.30)
    m_skel = base.make_solid_material("HS_Dark_Metal", (0.16, 0.19, 0.25), metal=0.55, rough=0.48)
    m_canopy = base.make_solid_material("HS_Canopy_Glass", (0.12, 0.44, 0.68), metal=0.1, rough=0.08, emit=(0.14, 0.48, 0.72), emit_energy=0.65)
    m_coil = base.make_solid_material("HS_Alcubierre_Cyan", (0.28, 0.90, 1.0), metal=0.0, rough=0.2, emit=(0.28, 0.90, 1.0), emit_energy=4.5)
    m_drive = base.make_solid_material("HS_Drive_Glow", (0.32, 0.88, 1.0), metal=0.0, rough=0.2, emit=(0.32, 0.88, 1.0), emit_energy=6.0)
    m_bussard = base.make_solid_material("HS_Bussard_Red", (0.95, 0.12, 0.08), metal=0.1, rough=0.18, emit=(0.95, 0.10, 0.06), emit_energy=1.35)
    m_amber = base.make_solid_material("HS_Accent_Amber", (0.96, 0.64, 0.18), metal=0.15, rough=0.32, emit=(1.0, 0.68, 0.20), emit_energy=2.2)
    m_win = base.make_solid_material("HS_Window_Warm", (0.95, 0.92, 0.82), metal=0.0, rough=0.2, emit=(1.0, 0.95, 0.80), emit_energy=2.8)
    mats = [m_pri, m_acc, m_sec, m_skel, m_canopy, m_coil, m_drive, m_bussard, m_amber, m_win]
    return mats


PRI, ACC, SEC, SKEL, CANOPY, COIL, DRIVE, BUSSARD, AMBER, WIN = range(10)


def reset_scene(force_tex: bool = False) -> list:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if force_tex or not os.path.exists(base.TEX_NORMAL):
        base.generate_aztec_textures(1024)
    return make_kit_materials()


def export_part(part_id: str) -> dict:
    blend_path = os.path.join(BLEND_DIR, f"{part_id}.blend")
    glb_path = os.path.join(MOD_DIR, f"{part_id}.glb")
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
    print(f"BUILT {part_id}.glb: {len(meshes)} meshes, {tris} tris")
    return {"id": part_id, "meshes": len(meshes), "tris": tris, "glb": glb_path, "blend": blend_path}


def add_standard_docking_and_hinges(bm_skel: bmesh.types.BMesh, hinge_x: float = 6.5, collar_y: float = -3.55) -> None:
    """Adds ventral Deck 2 docking collar & port/starboard wing-hinge sockets."""
    base.add_box(bm_skel, Vector((0.0, collar_y, 2.7)), Vector((3.4, 1.1, 2.8)), SKEL)
    base.add_box(bm_skel, Vector((0.0, collar_y - 0.50, 4.05)), Vector((3.5, 0.35, 0.35)), AMBER)
    base.add_box(bm_skel, Vector((0.0, collar_y - 0.50, 1.35)), Vector((3.5, 0.35, 0.35)), AMBER)
    for sx in (-1.0, 1.0):
        base.add_box(bm_skel, Vector((sx * hinge_x, 0.0, 0.0)), Vector((1.6, 2.4, 5.2)), SKEL)
        base.add_cyl(bm_skel, Vector((sx * (hinge_x + 0.7), 0.0, 0.0)), 0.9, 0.9, 5.8, 14, SKEL)


def add_standard_engines(bm_skel: bmesh.types.BMesh, main_z: float = -6.7, flank_x: float = 4.1) -> None:
    """Freelancer-era multi-ring shrouded Epstein main drive + twin flanking nozzles with cooling vanes."""
    # Main drive outer shroud, stepped nozzle lip, glowing throat & 6 radial cooling fins
    base.add_cyl(bm_skel, Vector((0.0, 0.0, main_z + 0.6)), 2.55, 2.10, 1.8, 32, SKEL)
    base.add_cyl(bm_skel, Vector((0.0, 0.0, main_z - 0.5)), 2.95, 2.55, 1.3, 32, SKEL)
    base.add_cyl(bm_skel, Vector((0.0, 0.0, main_z - 1.25)), 2.75, 2.92, 0.45, 32, SEC)
    base.add_cyl(bm_skel, Vector((0.0, 0.0, main_z - 1.52)), 2.30, 2.42, 0.45, 32, DRIVE)
    for fi in range(6):
        ang = fi * math.pi / 3.0
        base.add_box(bm_skel, Vector((math.cos(ang) * 2.65, math.sin(ang) * 2.65, main_z - 0.35)), Vector((0.75, 0.16, 1.9)), SKEL, (0.0, 0.0, ang))
    # Twin flanking thruster bells with glowing collars
    for sx in (-flank_x, flank_x):
        base.add_cyl(bm_skel, Vector((sx, 0.0, main_z + 1.5)), 1.50, 1.72, 3.0, 24, SKEL)
        base.add_cyl(bm_skel, Vector((sx, 0.0, main_z + 0.1)), 1.62, 1.50, 0.55, 24, SEC)
        base.add_cyl(bm_skel, Vector((sx, 0.0, main_z - 0.25)), 1.15, 1.24, 0.65, 24, DRIVE)


def add_nacelle(bm: bmesh.types.BMesh, nx: float, ny: float, z_center: float, length: float, radius: float, segs: int = 32) -> None:
    """High-craft 32-seg Star Trek-style warp nacelle with 8-ring smooth crimson Bussard dome & louvered cyan warp grill."""
    base.add_cyl(bm, Vector((nx, ny, z_center)), radius, radius, length, segs, PRI)
    base.add_cyl(bm, Vector((nx, ny, z_center - 0.3)), radius * 1.07, radius * 1.07, length * 0.10, segs, ACC)
    fwd_z = z_center + length * 0.5
    aft_z = z_center - length * 0.5
    # Forward armored collector collar + bevel ring
    base.add_cyl(bm, Vector((nx, ny, fwd_z + 0.12)), radius * 1.06, radius * 1.02, 0.36, segs, SKEL)
    base.add_cyl(bm, Vector((nx, ny, fwd_z + 0.32)), radius * 1.02, radius * 0.96, 0.18, segs, SEC)
    # Recessed glowing cyan warp field grill + metallic louver ribs
    base.add_box(bm, Vector((nx, ny, z_center)), Vector((radius * 2.08, radius * 0.44, length * 0.68)), COIL)
    for li in range(5):
        lz = z_center - length * 0.26 + li * (length * 0.13)
        base.add_box(bm, Vector((nx, ny, lz)), Vector((radius * 2.14, radius * 0.50, 0.14)), SKEL)
    # Smooth 8-ring hemispherical crimson Bussard collector dome
    dome_len = radius * 1.28
    dome_z0 = fwd_z + 0.38
    rings_n = 8
    for di in range(rings_n):
        t0 = di / float(rings_n)
        t1 = (di + 1) / float(rings_n)
        r_a = radius * 0.96 * math.sqrt(max(0.03, 1.0 - t0 * t0 * 0.97))
        r_b = radius * 0.96 * math.sqrt(max(0.01, 1.0 - t1 * t1 * 0.97))
        base.add_cyl(bm, Vector((nx, ny, dome_z0 + (t0 + t1) * 0.5 * dome_len)), r_a, r_b, dome_len / float(rings_n), segs, BUSSARD)
    # Tapered aft field intercooler tail cone + cyan vent
    tail_len = radius * 1.38
    base.add_cyl(bm, Vector((nx, ny, aft_z - tail_len * 0.5)), radius * 0.44, radius, tail_len, segs, SKEL)
    base.add_cyl(bm, Vector((nx, ny, aft_z - tail_len - 0.16)), radius * 0.34, radius * 0.40, 0.36, 20, COIL)


def build_arc_strip(bm_target, sx_dir: float, ang_start: float, ang_end: float, r_in_v: float, r_out_v: float, z_list: tuple, segs_n: int, z_scale: float = 1.0, ring_thick: float = 0.68) -> None:
    """High-resolution beveled 8-point airfoil Alcubierre warp ring arc with recessed inner cyan coil."""
    segs_hi = max(segs_n, 20)
    for z_ring in z_list:
        outer_rings = []
        coil_rings = []
        for i in range(segs_hi + 1):
            t = i / segs_hi
            ang = ang_start + t * (ang_end - ang_start)
            ca, sa = math.cos(ang), math.sin(ang)
            r_span = r_out_v - r_in_v
            r1 = r_in_v + r_span * 0.28
            r2 = r_in_v + r_span * 0.72
            zt_in = 0.40 * (ring_thick / 0.68) * z_scale
            zt_m = ring_thick * z_scale
            zt_out = 0.30 * (ring_thick / 0.68) * z_scale
            outer_rings.append([
                Vector((sx_dir * ca * r_in_v, sa * r_in_v, z_ring - zt_in)),
                Vector((sx_dir * ca * r1,     sa * r1,     z_ring - zt_m)),
                Vector((sx_dir * ca * r2,     sa * r2,     z_ring - zt_m * 0.92)),
                Vector((sx_dir * ca * r_out_v, sa * r_out_v, z_ring - zt_out)),
                Vector((sx_dir * ca * r_out_v, sa * r_out_v, z_ring + zt_out)),
                Vector((sx_dir * ca * r2,     sa * r2,     z_ring + zt_m * 0.92)),
                Vector((sx_dir * ca * r1,     sa * r1,     z_ring + zt_m)),
                Vector((sx_dir * ca * r_in_v, sa * r_in_v, z_ring + zt_in)),
            ])
            px_c0, py_c0 = sx_dir * ca * (r_in_v - 0.30), sa * (r_in_v - 0.30)
            px_in, py_in = sx_dir * ca * r_in_v, sa * r_in_v
            zc = 0.22 * (ring_thick / 0.68) * z_scale
            coil_rings.append([
                Vector((px_c0, py_c0, z_ring - zc)),
                Vector((px_in, py_in, z_ring - zc)),
                Vector((px_in, py_in, z_ring + zc)),
                Vector((px_c0, py_c0, z_ring + zc)),
            ])
        base.add_loft(bm_target, outer_rings, PRI, True)
        base.add_loft(bm_target, coil_rings, COIL, True)


# ==================================================================
# 1. HULLS (4 Aztec + Skeleton Classes)
# ==================================================================

def build_hull_wedge() -> dict:
    mats = reset_scene(force_tex=True)
    root = bpy.data.objects.new("Hull_Wedge", None)
    bpy.context.collection.objects.link(root)

    bm_skel = bmesh.new()
    base.add_loft(bm_skel, [
        base.sculpted_hull_ring(-5.4, 3.8, 2.2, 2.2, 0.30, 0.12),
        base.sculpted_hull_ring(-1.0, 6.4, 3.3, 3.1, 0.28, 0.12),
        base.sculpted_hull_ring( 5.5, 5.6, 3.0, 2.8, 0.28, 0.12),
        base.sculpted_hull_ring(14.5, 2.9, 1.9, 1.8, 0.26, 0.12),
        base.sculpted_hull_ring(20.5, 1.1, 0.8, 0.8, 0.25, 0.10),
    ], SKEL, True)
    add_standard_engines(bm_skel)
    base.add_cyl(bm_skel, Vector((0.0, 0.15, 23.0)), 0.14, 0.06, 5.0, 16, SKEL)
    base.add_cyl(bm_skel, Vector((0.0, 0.15, 25.6)), 0.08, 0.04, 0.5, 16, AMBER)
    base.add_cyl(bm_skel, Vector((0.0, -1.0, 19.6)), 0.42, 0.35, 2.2, 16, SKEL)
    add_standard_docking_and_hinges(bm_skel, 6.5, -3.55)
    base.finish_object("HullWedge_Skeleton", bm_skel, mats, root)

    bm_pan = bmesh.new()
    # Sculpted 20-point Freelancer-era crowned aerodynamic wedge hull
    base.add_loft(bm_pan, [
        base.sculpted_hull_ring(-4.8, 4.5, 2.5, 2.4, 0.28, 0.14),
        base.sculpted_hull_ring(-0.8, 7.2, 3.7, 3.4, 0.26, 0.14),
        base.sculpted_hull_ring( 5.8, 6.2, 3.3, 3.0, 0.25, 0.14),
        base.sculpted_hull_ring(14.8, 3.3, 2.2, 1.9, 0.24, 0.13),
        base.sculpted_hull_ring(19.8, 1.4, 1.05, 0.95, 0.24, 0.12),
        base.sculpted_hull_ring(20.9, 0.85, 0.65, 0.60, 0.22, 0.10),
    ], PRI, True)
    # Recessed dorsal impulse radiator bay + glowing amber impulse strip (z = -3.8 .. -1.2)
    base.add_box(bm_pan, Vector((0.0, 3.72, -2.4)), Vector((3.2, 0.65, 2.4)), SKEL, (-0.18, 0.0, 0.0))
    for rx in (-1.0, 0.0, 1.0):
        base.add_box(bm_pan, Vector((rx, 3.92, -2.5)), Vector((0.68, 0.30, 1.7)), AMBER, (-0.18, 0.0, 0.0))
    # Dorsal crimson pennant stripe following the crowned spine
    dorsal_stripe = [
        [Vector((-0.58, 4.26, -0.4)), Vector((0.58, 4.26, -0.4)), Vector((0.58, 3.82, -0.4)), Vector((-0.58, 3.82, -0.4))],
        [Vector((-0.55, 3.82,  5.8)), Vector((0.55, 3.82,  5.8)), Vector((0.55, 3.42,  5.8)), Vector((-0.55, 3.42,  5.8))],
        [Vector((-0.45, 2.94, 12.2)), Vector((0.45, 2.94, 12.2)), Vector((0.45, 2.55, 12.2)), Vector((-0.45, 2.55, 12.2))],
    ]
    base.add_loft(bm_pan, dorsal_stripe, ACC, True)
    # Sculpted flank intake cowls, shoulder armor flares & illuminated cabin window clusters
    for sx in (-1.0, 1.0):
        base.add_box(bm_pan, Vector((sx * 7.10, 0.1, 1.8)), Vector((0.65, 2.4, 4.6)), ACC, (0.0, sx * 0.14, 0.0))
        # Forward cheek thruster intake cowls (Freelancer fighter detail!)
        base.add_box(bm_pan, Vector((sx * 4.55, -0.4, 11.4)), Vector((0.75, 1.15, 3.4)), SEC, (0.0, sx * 0.28, 0.0))
        base.add_box(bm_pan, Vector((sx * 4.25, -0.4, 13.05)), Vector((0.52, 0.72, 0.35)), SKEL, (0.0, sx * 0.28, 0.0))
        for i in range(6):
            t = i / 5.0
            z = 5.6 + t * 8.4
            rx = 6.2 - t * 2.75
            base.add_box(bm_pan, Vector((sx * (rx + 0.08), 0.5, z)), Vector((0.20, 1.35, 0.30)), SKEL, (0.0, sx * 0.30, 0.0))
            base.add_box(bm_pan, Vector((sx * (rx + 0.15), 0.5, z)), Vector((0.12, 0.88, 0.16)), WIN, (0.0, sx * 0.30, 0.0))
    # Layered forward bridge canopy with center & side mullions + glowing main deflector
    base.add_box(bm_pan, Vector((0.0, 2.30, 16.4)), Vector((3.3, 0.95, 3.8)), SKEL, (0.24, 0.0, 0.0))
    base.add_box(bm_pan, Vector((0.0, 2.48, 16.45)), Vector((2.8, 0.72, 3.1)), CANOPY, (0.24, 0.0, 0.0))
    for mx in (-0.85, 0.0, 0.85):
        base.add_box(bm_pan, Vector((mx, 2.74, 16.45)), Vector((0.14, 0.34, 3.15)), SKEL, (0.24, 0.0, 0.0))
    base.add_box(bm_pan, Vector((0.0, 2.82, 13.0)), Vector((2.9, 0.58, 1.75)), SKEL, (0.14, 0.0, 0.0))
    base.add_box(bm_pan, Vector((0.0, 3.00, 13.0)), Vector((2.3, 0.42, 1.20)), COIL, (0.14, 0.0, 0.0))
    base.add_box(bm_pan, Vector((0.0, 3.16, 13.0)), Vector((0.58, 0.24, 0.50)), AMBER, (0.14, 0.0, 0.0))
    base.finish_object("HullWedge_Panels", bm_pan, mats, root)
    return export_part("hull_wedge")


def build_hull_corellian_trader() -> dict:
    """High-craft 48-seg YT-1300/2400 saucer freighter with radial armor ribs, recessed vents & offset cockpit."""
    mats = reset_scene()
    root = bpy.data.objects.new("Hull_CorellianTrader", None)
    bpy.context.collection.objects.link(root)

    yc = 5.2
    bm_skel = bmesh.new()
    # 48-seg recessed dark structural equator trench
    base.add_cyl(bm_skel, Vector((0.0, 0.0, yc)), 9.35, 9.35, 2.2, 48, SKEL, (math.pi * 0.5, 0.0, 0.0))
    # Port & Starboard cylindrical YT-style airlock docking rings with beveled collars
    for sx in (-1.0, 1.0):
        base.add_cyl(bm_skel, Vector((sx * 9.8, 0.0, yc)), 2.0, 1.8, 2.4, 28, SKEL, (0.0, math.pi * 0.5, 0.0))
        base.add_cyl(bm_skel, Vector((sx * 10.6, 0.0, yc)), 1.85, 1.75, 0.45, 28, SEC, (0.0, math.pi * 0.5, 0.0))
        base.add_cyl(bm_skel, Vector((sx * 11.0, 0.0, yc)), 1.35, 1.35, 0.5, 24, AMBER, (0.0, math.pi * 0.5, 0.0))
    # Wide aft Corellian sublight engine housing + louvered glowing cyan thruster bar
    base.add_box(bm_skel, Vector((0.0, 0.0, -4.2)), Vector((11.8, 2.4, 2.8)), SKEL)
    base.add_box(bm_skel, Vector((0.0, 0.0, -5.65)), Vector((10.4, 1.25, 0.55)), DRIVE)
    for lx in (-4.0, -2.0, 0.0, 2.0, 4.0):
        base.add_box(bm_skel, Vector((lx, 0.0, -5.78)), Vector((0.28, 1.55, 0.45)), SKEL)
    # Recessed inner freight-clamp bay between the two forward mandibles
    base.add_box(bm_skel, Vector((0.0, 0.0, 14.2)), Vector((3.2, 1.8, 3.2)), SKEL)
    base.add_box(bm_skel, Vector((0.0, 0.0, 15.85)), Vector((2.4, 0.9, 0.35)), COIL)
    base.add_box(bm_skel, Vector((7.8, 0.0, 8.6)), Vector((4.8, 2.0, 2.8)), SKEL, (0.0, 0.0, 0.26))
    add_standard_docking_and_hinges(bm_skel, 6.5, -2.55)
    base.finish_object("Corellian_Skeleton", bm_skel, mats, root)

    bm_pan = bmesh.new()
    # Smooth 48-seg beveled double-dome Aztec saucer disc
    base.add_cyl(bm_pan, Vector((0.0,  1.25, yc)), 9.6, 7.6, 1.4, 48, PRI, (math.pi * 0.5, 0.0, 0.0))
    base.add_cyl(bm_pan, Vector((0.0, -1.25, yc)), 7.6, 9.6, 1.4, 48, PRI, (math.pi * 0.5, 0.0, 0.0))
    # Radial armor sector ribs across the dorsal saucer (breaks up flat disc like a studio miniature!)
    for ri in range(8):
        ang = ri * math.pi * 0.25 + math.pi * 0.125
        rx = math.sin(ang) * 6.4
        rz = yc + math.cos(ang) * 6.4
        base.add_box(bm_pan, Vector((rx, 1.72, rz)), Vector((0.45, 0.38, 5.2)), SEC, (0.0, ang, 0.0))
    # Raised central dorsal/ventral turret core + beveled accent ring
    base.add_cyl(bm_pan, Vector((0.0,  2.15, yc)), 4.6, 3.4, 0.85, 36, SEC, (math.pi * 0.5, 0.0, 0.0))
    base.add_cyl(bm_pan, Vector((0.0, -2.15, yc)), 3.4, 4.6, 0.85, 36, SEC, (math.pi * 0.5, 0.0, 0.0))
    base.add_cyl(bm_pan, Vector((0.0,  2.65, yc)), 2.15, 1.85, 0.38, 28, ACC, (math.pi * 0.5, 0.0, 0.0))
    # Classic circular aft dorsal radiator vents with subtle glowing inner cores
    for vx in (-3.8, -1.9, 0.0, 1.9, 3.8):
        base.add_cyl(bm_pan, Vector((vx, 2.02, 0.6)), 0.78, 0.72, 0.36, 20, SKEL, (math.pi * 0.5, 0.0, 0.0))
        base.add_cyl(bm_pan, Vector((vx, 2.18, 0.6)), 0.42, 0.42, 0.14, 16, COIL, (math.pi * 0.5, 0.0, 0.0))

    # Twin iconic Corellian forward tapered cargo mandibles
    for sx in (-1.0, 1.0):
        mand_rings = [
            [Vector((sx * 1.5,  1.5, 11.8)), Vector((sx * 6.8,  1.2, 11.8)), Vector((sx * 7.2, 0.0, 11.8)), Vector((sx * 6.8, -1.2, 11.8)), Vector((sx * 1.5, -1.5, 11.8))],
            [Vector((sx * 1.5,  1.3, 17.5)), Vector((sx * 5.2,  1.0, 17.5)), Vector((sx * 5.6, 0.0, 17.5)), Vector((sx * 5.2, -1.0, 17.5)), Vector((sx * 1.5, -1.3, 17.5))],
            [Vector((sx * 1.5,  0.9, 21.8)), Vector((sx * 3.4,  0.75, 21.8)), Vector((sx * 3.7, 0.0, 21.8)), Vector((sx * 3.4, -0.75, 21.8)), Vector((sx * 1.5, -0.9, 21.8))],
        ]
        if sx < 0:
            mand_rings = [list(reversed(r)) for r in mand_rings]
        base.add_loft(bm_pan, mand_rings, PRI, True)
        base.add_box(bm_pan, Vector((sx * 3.2, 1.48, 16.5)), Vector((1.5, 0.24, 7.6)), ACC, (0.05, 0.0, -sx * 0.14))
        base.add_box(bm_pan, Vector((sx * 2.5, 0.0, 21.95)), Vector((1.35, 0.75, 0.35)), COIL)

    # Smooth 32-seg OFFSET STARBOARD COCKPIT TUBE + multi-pane framed conical canopy
    base.add_cyl(bm_pan, Vector((10.2, 0.0, 12.8)), 1.65, 1.65, 6.2, 32, PRI)
    base.add_cyl(bm_pan, Vector((10.2, 0.0, 11.8)), 1.75, 1.75, 0.85, 32, ACC)
    base.add_cyl(bm_pan, Vector((10.2, 0.0, 15.85)), 1.72, 1.68, 0.30, 32, SKEL)
    base.add_cyl(bm_pan, Vector((10.2, 0.0, 16.75)), 1.60, 1.12, 1.85, 32, CANOPY)
    base.add_cyl(bm_pan, Vector((10.2, 0.0, 17.78)), 1.12, 0.85, 0.42, 32, SKEL)
    # Port-forward circular dorsal sensor dish (32-seg smooth)
    base.add_cyl(bm_pan, Vector((-5.2, 2.55, 10.6)), 0.45, 0.45, 1.0, 16, SKEL, (math.pi * 0.5, 0.0, 0.0))
    base.add_cyl(bm_pan, Vector((-5.2, 3.25, 10.8)), 1.85, 1.35, 0.42, 32, SEC, (math.pi * 0.5 - 0.25, 0.0, 0.0))
    base.add_cyl(bm_pan, Vector((-5.2, 3.55, 10.9)), 0.55, 0.25, 0.40, 20, COIL, (math.pi * 0.5 - 0.25, 0.0, 0.0))
    for ang_deg in (-135, -110, -70, -45, 45, 70, 110, 135):
        a = math.radians(ang_deg)
        wx = math.sin(a) * 9.52
        wz = yc + math.cos(a) * 9.52
        base.add_box(bm_pan, Vector((wx, 0.35, wz)), Vector((0.35, 0.32, 0.95)), WIN, (0.0, a, 0.0))

    base.finish_object("Corellian_Panels", bm_pan, mats, root)
    return export_part("hull_corellian_trader")


def build_hull_bird_of_prey() -> dict:
    """High-craft Raptor Swept-Wing Interceptor with sculpted predator beak, ribbed wings & heavy phaser lances."""
    mats = reset_scene()
    root = bpy.data.objects.new("Hull_BirdOfPrey", None)
    bpy.context.collection.objects.link(root)

    bm_skel = bmesh.new()
    base.add_loft(bm_skel, [
        base.sculpted_hull_ring(-5.4, 3.5, 2.0, 2.0, 0.30, 0.12),
        base.sculpted_hull_ring(-0.5, 5.6, 2.8, 2.5, 0.28, 0.12),
        base.sculpted_hull_ring( 5.8, 3.2, 2.0, 1.8, 0.28, 0.12),
        base.sculpted_hull_ring(13.8, 1.8, 1.3, 1.2, 0.26, 0.12),
        base.sculpted_hull_ring(19.5, 2.3, 1.4, 1.2, 0.26, 0.12),
        base.sculpted_hull_ring(22.2, 0.9, 0.65, 0.60, 0.25, 0.10),
    ], SKEL, True)
    add_standard_engines(bm_skel, main_z=-6.5, flank_x=3.5)
    add_standard_docking_and_hinges(bm_skel, 6.2, -3.1)
    base.add_box(bm_skel, Vector((0.0, 0.0, 22.35)), Vector((1.2, 0.55, 0.45)), COIL)
    base.finish_object("Raptor_Skeleton", bm_skel, mats, root)

    bm_pan = bmesh.new()
    base.add_loft(bm_pan, [
        base.sculpted_hull_ring(-4.8, 4.0, 2.3, 2.2, 0.28, 0.14),
        base.sculpted_hull_ring(-0.4, 6.2, 3.2, 2.8, 0.26, 0.14),
        base.sculpted_hull_ring( 6.0, 3.5, 2.3, 2.0, 0.26, 0.14),
        base.sculpted_hull_ring(13.8, 2.1, 1.6, 1.4, 0.25, 0.13),
        base.sculpted_hull_ring(19.2, 2.8, 1.8, 1.45, 0.24, 0.13),
        base.sculpted_hull_ring(22.0, 1.1, 0.80, 0.72, 0.22, 0.10),
    ], PRI, True)
    # Recessed dorsal neck armor spine & cobra hood chevrons
    base.add_box(bm_pan, Vector((0.0, 2.10, 10.0)), Vector((1.1, 0.65, 8.2)), ACC, (0.08, 0.0, 0.0))
    base.add_box(bm_pan, Vector((0.0, 1.92, 18.8)), Vector((2.6, 0.48, 3.2)), ACC, (0.14, 0.0, 0.0))
    # Smooth 32-seg glowing cyan/blue command dome + metallic collar
    base.add_cyl(bm_pan, Vector((0.0, 2.12, 17.6)), 1.45, 1.32, 0.35, 32, SKEL, (math.pi * 0.5 - 0.16, 0.0, 0.0))
    base.add_cyl(bm_pan, Vector((0.0, 2.32, 17.6)), 1.30, 0.92, 0.85, 32, CANOPY, (math.pi * 0.5 - 0.16, 0.0, 0.0))
    base.add_cyl(bm_pan, Vector((0.0, 2.62, 17.6)), 0.82, 0.50, 0.42, 28, COIL, (math.pi * 0.5 - 0.16, 0.0, 0.0))

    # Wide swept-forward aggressive Raptor wings with beveled armor ribs & detailed wingtip lances
    for sx in (-1.0, 1.0):
        wing_rings = [
            [Vector((sx * 4.6,  1.25, 2.2)), Vector((sx * 4.6,  0.0, 6.8)), Vector((sx * 4.6, -1.05, 2.2)), Vector((sx * 4.6, 0.0, 1.4))],
            [Vector((sx * 10.5, 0.90, 5.2)), Vector((sx * 10.5, 0.0, 10.2)), Vector((sx * 10.5, -0.75, 5.2)), Vector((sx * 10.5, 0.0, 4.2))],
            [Vector((sx * 16.2, 0.55, 8.8)), Vector((sx * 16.2, 0.0, 13.4)), Vector((sx * 16.2, -0.45, 8.8)), Vector((sx * 16.2, 0.0, 7.8))],
        ]
        if sx < 0:
            wing_rings = [list(reversed(r)) for r in wing_rings]
        base.add_loft(bm_pan, wing_rings, PRI, True)
        base.add_box(bm_pan, Vector((sx * 10.5, 0.72, 7.6)), Vector((9.6, 0.28, 1.5)), ACC, (0.0, sx * 0.05, sx * 0.54))
        # Detailed 24-seg wingtip heavy phaser cannon lances with cooling collar rings
        base.add_cyl(bm_pan, Vector((sx * 16.4, 0.0, 12.6)), 0.52, 0.44, 7.6, 24, SKEL)
        for cz in (10.5, 12.8, 15.0):
            base.add_cyl(bm_pan, Vector((sx * 16.4, 0.0, cz)), 0.60, 0.58, 0.32, 24, SEC)
        base.add_cyl(bm_pan, Vector((sx * 16.4, 0.0, 16.6)), 0.46, 0.36, 0.9, 24, ACC)
        base.add_cyl(bm_pan, Vector((sx * 16.4, 0.0, 17.4)), 0.32, 0.18, 0.9, 20, BUSSARD)

    base.finish_object("Raptor_Panels", bm_pan, mats, root)
    return export_part("hull_bird_of_prey")


def build_hull_freighter_prow() -> dict:
    """High-craft Pacifica Limo-Wedge Heavy Freighter with sculpted armor, multi-tier bridge & deflector bay."""
    mats = reset_scene()
    root = bpy.data.objects.new("Hull_FreighterProw", None)
    bpy.context.collection.objects.link(root)

    bm_skel = bmesh.new()
    base.add_loft(bm_skel, [
        base.sculpted_hull_ring(-6.0, 4.8, 2.6, 2.5, 0.28, 0.10),
        base.sculpted_hull_ring(-0.8, 7.6, 3.8, 3.5, 0.26, 0.10),
        base.sculpted_hull_ring(13.8, 5.6, 2.9, 2.7, 0.26, 0.10),
    ], SKEL, True)
    add_standard_engines(bm_skel, main_z=-7.2, flank_x=4.6)
    add_standard_docking_and_hinges(bm_skel, 7.2, -3.9)
    base.add_box(bm_skel, Vector((0.0, 0.0, 15.0)), Vector((4.2, 3.2, 2.4)), SKEL)
    base.add_box(bm_skel, Vector((0.0, 0.0, 16.3)), Vector((3.4, 2.1, 0.55)), COIL)
    base.add_box(bm_skel, Vector((0.0, 0.0, 16.6)), Vector((1.1, 0.85, 0.35)), AMBER)
    base.finish_object("Freighter_Skeleton", bm_skel, mats, root)

    bm_pan = bmesh.new()
    base.add_loft(bm_pan, [
        base.sculpted_hull_ring(-5.4, 5.4, 2.9, 2.8, 0.26, 0.12),
        base.sculpted_hull_ring(-0.6, 8.2, 4.2, 3.8, 0.25, 0.12),
        base.sculpted_hull_ring(14.2, 6.1, 3.2, 2.9, 0.24, 0.12),
    ], PRI, True)
    for sx in (-1.0, 1.0):
        prow_rings = [
            [Vector((sx * 2.1,  2.4, 14.0)), Vector((sx * 5.9,  2.1, 14.0)), Vector((sx * 6.2, 0.0, 14.0)), Vector((sx * 5.9, -2.1, 14.0)), Vector((sx * 2.1, -2.4, 14.0))],
            [Vector((sx * 2.1,  1.6, 20.5)), Vector((sx * 4.4,  1.4, 20.5)), Vector((sx * 4.7, 0.0, 20.5)), Vector((sx * 4.4, -1.4, 20.5)), Vector((sx * 2.1, -1.6, 20.5))],
            [Vector((sx * 2.1,  1.0, 22.4)), Vector((sx * 3.4,  0.9, 22.4)), Vector((sx * 3.6, 0.0, 22.4)), Vector((sx * 3.4, -0.9, 22.4)), Vector((sx * 2.1, -1.0, 22.4))],
        ]
        if sx < 0:
            prow_rings = [list(reversed(r)) for r in prow_rings]
        base.add_loft(bm_pan, prow_rings, PRI, True)
        base.add_box(bm_pan, Vector((sx * 3.4, 2.02, 17.5)), Vector((1.4, 0.25, 5.8)), ACC, (0.12, 0.0, 0.0))
        for i in range(7):
            t = i / 6.0
            z = 1.6 + t * 11.2
            rx = 8.05 - t * 1.85
            base.add_box(bm_pan, Vector((sx * (rx + 0.08), 0.7, z)), Vector((0.20, 1.4, 0.34)), SKEL, (0.0, sx * 0.14, 0.0))
            base.add_box(bm_pan, Vector((sx * (rx + 0.15), 0.7, z)), Vector((0.14, 0.95, 0.18)), WIN, (0.0, sx * 0.14, 0.0))
    # Multi-tiered elevated command bridge + wraparound mullions
    base.add_box(bm_pan, Vector((0.0, 4.65, 9.6)), Vector((5.0, 1.65, 6.0)), SEC, (0.10, 0.0, 0.0))
    base.add_box(bm_pan, Vector((0.0, 5.20, 11.8)), Vector((4.2, 1.05, 2.3)), CANOPY, (0.28, 0.0, 0.0))
    for mx in (-1.2, 0.0, 1.2):
        base.add_box(bm_pan, Vector((mx, 5.45, 11.8)), Vector((0.16, 0.45, 2.35)), SKEL, (0.28, 0.0, 0.0))
    base.add_box(bm_pan, Vector((0.0, 4.55, 3.2)), Vector((1.35, 0.40, 7.2)), ACC, (0.06, 0.0, 0.0))

    base.finish_object("Freighter_Panels", bm_pan, mats, root)
    return export_part("hull_freighter_prow")


# ==================================================================
# 2. SNAP-IN MISSION CORES (3 Modular Add-Ons, R < 10.8m)
# ==================================================================

def build_core_cargo_pods() -> dict:
    """Twin chamfered Aztec industrial flank cargo containers with amber hazard bands."""
    mats = reset_scene()
    root = bpy.data.objects.new("Core_CargoPods", None)
    bpy.context.collection.objects.link(root)

    bm = bmesh.new()
    for sx in (-1.0, 1.0):
        # Structural mounting struts into hull skeleton
        for zs in (4.5, 9.2):
            base.add_box(bm, Vector((sx * 6.4, -0.6, zs)), Vector((2.6, 1.2, 1.1)), SKEL)
        # Chamfered hexagonal cargo pod body (tucked at x = ±8.5, inside R = 11.2m ring)
        cx = sx * 8.4
        pod_rings = [
            [Vector((cx + p.x, p.y - 0.6, p.z)) for p in base.chamfer_rect_ring(2.6, 1.2, 1.6, 1.6, 0.32)],
            [Vector((cx + p.x, p.y - 0.6, p.z)) for p in base.chamfer_rect_ring(3.6, 1.75, 2.15, 2.15, 0.28)],
            [Vector((cx + p.x, p.y - 0.6, p.z)) for p in base.chamfer_rect_ring(10.2, 1.75, 2.15, 2.15, 0.28)],
            [Vector((cx + p.x, p.y - 0.6, p.z)) for p in base.chamfer_rect_ring(11.4, 1.15, 1.5, 1.5, 0.32)],
        ]
        base.add_loft(bm, pod_rings, SEC, True)
        # Painted faction cargo straps & glowing amber container beacon strips
        base.add_box(bm, Vector((cx, -0.6, 6.9)), Vector((3.65, 4.45, 1.2)), ACC)
        base.add_box(bm, Vector((cx + sx * 1.80, -0.6, 4.8)), Vector((0.18, 2.6, 0.38)), AMBER)
        base.add_box(bm, Vector((cx + sx * 1.80, -0.6, 9.0)), Vector((0.18, 2.6, 0.38)), AMBER)
    base.finish_object("Core_CargoPods_Mesh", bm, mats, root)
    return export_part("core_cargo_pods")


def build_core_drone_bay() -> dict:
    """Armored dorsal-flank AI Wingman / Collector Drone launch bays."""
    mats = reset_scene()
    root = bpy.data.objects.new("Core_DroneBay", None)
    bpy.context.collection.objects.link(root)

    bm = bmesh.new()
    for sx in (-1.0, 1.0):
        cx = sx * 6.8
        # Armored hangar pod mounted slightly dorsal-outboard (z = 2.5 .. 9.5)
        bay_rings = [
            [Vector((cx + p.x, p.y + 1.85, p.z)) for p in base.chamfer_rect_ring(2.4, 1.35, 1.05, 1.05, 0.28)],
            [Vector((cx + p.x, p.y + 1.85, p.z)) for p in base.chamfer_rect_ring(3.6, 1.75, 1.35, 1.35, 0.25)],
            [Vector((cx + p.x, p.y + 1.85, p.z)) for p in base.chamfer_rect_ring(8.8, 1.65, 1.25, 1.25, 0.25)],
            [Vector((cx + p.x, p.y + 1.85, p.z)) for p in base.chamfer_rect_ring(9.6, 1.40, 1.05, 1.05, 0.25)],
        ]
        base.add_loft(bm, bay_rings, PRI, True)
        # Mounting strut + faction chevron + glowing cyan magnetic launch bay opening
        base.add_box(bm, Vector((sx * 5.0, 1.5, 6.0)), Vector((2.6, 1.1, 4.2)), SKEL)
        base.add_box(bm, Vector((cx, 3.24, 6.0)), Vector((2.2, 0.22, 4.2)), ACC)
        base.add_box(bm, Vector((cx, 1.85, 9.72)), Vector((2.1, 1.35, 0.32)), SKEL)
        base.add_box(bm, Vector((cx, 1.85, 9.90)), Vector((1.65, 0.85, 0.24)), COIL)
    base.finish_object("Core_DroneBay_Mesh", bm, mats, root)
    return export_part("core_drone_bay")


def build_core_refinery() -> dict:
    """Ring Mining Refinery: ventral ore-hopper spine, twin mineral silos & glowing plasma scoop."""
    mats = reset_scene()
    root = bpy.data.objects.new("Core_Refinery", None)
    bpy.context.collection.objects.link(root)

    bm = bmesh.new()
    # Dorsal industrial ore-processing hopper spine (y = +3.5..+5.5, z = 2.0..9.2)
    base.add_box(bm, Vector((0.0, 4.1, 5.6)), Vector((3.8, 1.9, 6.4)), SKEL)
    base.add_box(bm, Vector((0.0, 5.1, 5.6)), Vector((2.8, 0.55, 5.2)), SEC)
    base.add_box(bm, Vector((0.0, 5.42, 5.6)), Vector((1.6, 0.22, 4.4)), AMBER)
    # Twin cylindrical mineral separator silos flanking the hopper
    for sx in (-1.0, 1.0):
        base.add_cyl(bm, Vector((sx * 2.55, 4.1, 5.6)), 0.88, 0.88, 5.8, 14, PRI)
        base.add_cyl(bm, Vector((sx * 2.55, 4.1, 5.6)), 0.94, 0.94, 0.75, 14, ACC)
    # Forward glowing plasma ore-collector scoop
    base.add_cyl(bm, Vector((0.0, 4.2, 9.3)), 1.45, 1.05, 1.5, 16, SKEL)
    base.add_cyl(bm, Vector((0.0, 4.2, 10.15)), 1.05, 0.75, 0.55, 16, COIL)
    base.finish_object("Core_Refinery_Mesh", bm, mats, root)
    return export_part("core_refinery")


# ==================================================================
# 3. RETRACTABLE ALCUBIERRE DRIVE RINGS (4 Modular Drives)
# ==================================================================

def build_drive_assembly(part_id: str, z_rings: tuple, r_in: float, r_out: float, ring_thick: float, nac_len: float, nac_rad: float, ventral_arcs: bool = True, wing_fin: bool = False) -> dict:
    mats = reset_scene()
    root = bpy.data.objects.new(f"Drive_{part_id}", None)
    bpy.context.collection.objects.link(root)

    wing_half = math.radians(32.0)
    z_mid = sum(z_rings) / len(z_rings)
    z_span = (max(z_rings) - min(z_rings)) + 1.8

    for side_tag, sx in [("Starboard", 1.0), ("Port", -1.0)]:
        bm_hub = bmesh.new()
        build_arc_strip(bm_hub, sx, -wing_half, wing_half, r_in, r_out, z_rings, 10, 1.0, ring_thick)
        # End-cap slots framing the telescoping rails
        for end_a in (-wing_half, wing_half):
            if not ventral_arcs and end_a < 0:
                continue
            ca, sa = math.cos(end_a), math.sin(end_a)
            r_mid = (r_in + r_out) * 0.5
            base.add_box(bm_hub, Vector((sx * ca * r_mid, sa * r_mid, z_mid)), Vector((r_out - r_in + 0.25, 0.38, z_span)), SKEL, (0.0, 0.0, sx * end_a))
        # Radial pylons from hull hinge (6.6) to TIE-wing hub (r_in + 0.2)
        pylon_len = (r_in + 0.2) - 6.6
        pylon_cx = 6.6 + pylon_len * 0.5
        for zr in z_rings:
            base.add_box(bm_hub, Vector((sx * pylon_cx, 0.0, zr)), Vector((pylon_len, 1.10, 0.65)), PRI)
            base.add_box(bm_hub, Vector((sx * pylon_cx, 0.0, zr + 0.35)), Vector((pylon_len - 0.5, 0.54, 0.16)), ACC)
        # Optional combat stabilizer blade fin on outer TIE-wing
        if wing_fin:
            base.add_box(bm_hub, Vector((sx * (r_out + 1.1), 0.0, z_mid + 1.4)), Vector((2.2, 0.36, 4.6)), ACC)
        # Integrated cylindrical Star Trek red-dome warp nacelle at outer apex
        add_nacelle(bm_hub, sx * (r_out - 0.5), 0.0, z_mid, nac_len, nac_rad)
        base.finish_object(f"Alcubierre_Wing{side_tag}", bm_hub, mats, root)

        # Retractable Top Dorsal Arc (+30..+90 deg) — z_scale=0.78 prevents z-fighting!
        bm_top = bmesh.new()
        build_arc_strip(bm_top, sx, math.radians(30.0), math.pi * 0.5, r_in + 0.25, r_out - 0.35, z_rings, 10, 0.78, ring_thick)
        base.finish_object(f"Alcubierre_Arc{side_tag}Top", bm_top, mats, root)

        # Retractable Bottom Ventral Arc (-90..-30 deg)
        if ventral_arcs:
            bm_bot = bmesh.new()
            build_arc_strip(bm_bot, sx, -math.pi * 0.5, math.radians(-30.0), r_in + 0.25, r_out - 0.35, z_rings, 10, 0.78, ring_thick)
            base.finish_object(f"Alcubierre_Arc{side_tag}Bot", bm_bot, mats, root)

    return export_part(part_id)


# ==================================================================
# 4. KSP-STYLE SURFACE-ATTACHABLE AZTEC PODS (Centered at 0,0,0)
# ==================================================================

def build_part_cargo_pod() -> dict:
    """Single chamfered Aztec cargo container pod (attach anywhere on hull with mirror symmetry)."""
    mats = reset_scene()
    root = bpy.data.objects.new("Part_CargoPod", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    # Base mounting clamp + chamfered hexagonal pod along +Z (nose axis)
    base.add_box(bm, Vector((0.0, 0.0, 0.0)), Vector((2.0, 1.4, 3.8)), SKEL)
    pod_rings = [
        base.chamfer_rect_ring(-3.8, 1.05, 1.35, 1.35, 0.30),
        base.chamfer_rect_ring(-2.8, 1.65, 1.95, 1.95, 0.28),
        base.chamfer_rect_ring( 2.8, 1.65, 1.95, 1.95, 0.28),
        base.chamfer_rect_ring( 3.8, 1.05, 1.35, 1.35, 0.30),
    ]
    base.add_loft(bm, pod_rings, SEC, True)
    base.add_box(bm, Vector((0.0, 0.0, 0.0)), Vector((3.45, 4.05, 1.15)), ACC)
    base.add_box(bm, Vector((0.0, 1.98, 1.8)), Vector((2.2, 0.18, 0.36)), AMBER)
    base.add_box(bm, Vector((0.0, 1.98, -1.8)), Vector((2.2, 0.18, 0.36)), AMBER)
    base.finish_object("Part_CargoPod_Mesh", bm, mats, root)
    return export_part("part_cargo_pod")


def build_part_drone_bay() -> dict:
    """Single armored AI Wingman / Collector Drone launch pod with glowing cyan magnetic rails."""
    mats = reset_scene()
    root = bpy.data.objects.new("Part_DroneBay", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    bay_rings = [
        base.chamfer_rect_ring(-3.2, 1.25, 0.95, 0.95, 0.28),
        base.chamfer_rect_ring(-2.2, 1.65, 1.25, 1.25, 0.25),
        base.chamfer_rect_ring( 2.6, 1.55, 1.18, 1.18, 0.25),
        base.chamfer_rect_ring( 3.3, 1.30, 0.98, 0.98, 0.25),
    ]
    base.add_loft(bm, bay_rings, PRI, True)
    base.add_box(bm, Vector((0.0, 1.28, 0.2)), Vector((2.0, 0.22, 3.8)), ACC)
    base.add_box(bm, Vector((0.0, 0.0, 3.42)), Vector((1.95, 1.25, 0.30)), SKEL)
    base.add_box(bm, Vector((0.0, 0.0, 3.58)), Vector((1.55, 0.78, 0.24)), COIL)
    base.finish_object("Part_DroneBay_Mesh", bm, mats, root)
    return export_part("part_drone_bay")


def build_part_phaser_lance() -> dict:
    """Twin-barrel Coalition heavy phaser cannon turret / lance (+1 Hardpoint)."""
    mats = reset_scene()
    root = bpy.data.objects.new("Part_PhaserLance", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    # Armored turret housing
    base.add_loft(bm, [
        base.chamfer_rect_ring(-1.8, 1.05, 0.85, 0.85, 0.28),
        base.chamfer_rect_ring( 1.2, 0.90, 0.75, 0.75, 0.28),
        base.chamfer_rect_ring( 1.9, 0.65, 0.55, 0.55, 0.25),
    ], PRI, True)
    base.add_box(bm, Vector((0.0, 0.82, -0.2)), Vector((1.3, 0.22, 2.2)), ACC)
    # Twin long heavy phaser barrels pointing +Z (nose forward)
    for sx in (-0.42, 0.42):
        base.add_cyl(bm, Vector((sx, 0.0, 3.4)), 0.26, 0.20, 4.4, 12, SKEL)
        base.add_cyl(bm, Vector((sx, 0.0, 5.75)), 0.22, 0.14, 0.55, 12, COIL)
    base.finish_object("Part_PhaserLance_Mesh", bm, mats, root)
    return export_part("part_phaser_lance")


def build_part_sensor_dish() -> dict:
    """Circular Corellian / Coalition astrometrics & mining scanner dish."""
    mats = reset_scene()
    root = bpy.data.objects.new("Part_SensorDish", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    base.add_cyl(bm, Vector((0.0, 0.4, 0.0)), 0.65, 0.55, 1.2, 14, SKEL, (math.pi * 0.5, 0.0, 0.0))
    base.add_cyl(bm, Vector((0.0, 1.25, 0.15)), 2.25, 1.65, 0.50, 20, PRI, (math.pi * 0.5 - 0.22, 0.0, 0.0))
    base.add_cyl(bm, Vector((0.0, 1.55, 0.22)), 1.45, 1.15, 0.28, 18, ACC, (math.pi * 0.5 - 0.22, 0.0, 0.0))
    base.add_cyl(bm, Vector((0.0, 1.72, 0.30)), 0.62, 0.28, 0.55, 14, COIL, (math.pi * 0.5 - 0.22, 0.0, 0.0))
    base.finish_object("Part_SensorDish_Mesh", bm, mats, root)
    return export_part("part_sensor_dish")


def build_part_bussard_pod() -> dict:
    """Compact auxiliary crimson-dome Bussard warp booster nacelle (+Agility & Shield)."""
    mats = reset_scene()
    root = bpy.data.objects.new("Part_BussardPod", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    base.add_box(bm, Vector((0.0, -0.6, 0.0)), Vector((0.85, 1.2, 3.6)), SKEL)
    add_nacelle(bm, 0.0, 0.35, 0.0, 5.4, 0.88, 18)
    base.finish_object("Part_BussardPod_Mesh", bm, mats, root)
    return export_part("part_bussard_pod")


def build_drive_starfury_combat() -> dict:
    """Babylon 5 Starfury-inspired Quad-Nacelle + Quad-Laser-Pod Retractable Combat Ring!
    When deployed (fold=0), 4 crimson-dome nacelles & 4 heavy laser pods form a menacing X-wing
    combat profile around the glowing Alcubierre ring; when retracted (fold=1), they fold cleanly
    into compact curved TIE-wing stacks for mail-slot docking!"""
    mats = reset_scene()
    root = bpy.data.objects.new("Drive_drive_combat_ring", None)
    bpy.context.collection.objects.link(root)

    wing_half = math.radians(30.0)
    z_rings = (-0.2,)
    r_in, r_out = 11.2, 13.1
    ring_thick = 1.02

    for side_tag, sx in [("Starboard", 1.0), ("Port", -1.0)]:
        # Fixed TIE-wing hub + armored pylon + forward outer stabilizer blade
        bm_hub = bmesh.new()
        build_arc_strip(bm_hub, sx, -wing_half, wing_half, r_in, r_out, z_rings, 12, 1.0, ring_thick)
        for end_a in (-wing_half, wing_half):
            ca, sa = math.cos(end_a), math.sin(end_a)
            r_mid = (r_in + r_out) * 0.5
            base.add_box(bm_hub, Vector((sx * ca * r_mid, sa * r_mid, -0.2)), Vector((r_out - r_in + 0.25, 0.36, 2.4)), SKEL, (0.0, 0.0, sx * end_a))
        pylon_len = (r_in + 0.2) - 6.6
        pylon_cx = 6.6 + pylon_len * 0.5
        base.add_box(bm_hub, Vector((sx * pylon_cx, 0.0, -0.2)), Vector((pylon_len, 1.05, 0.65)), PRI)
        base.add_box(bm_hub, Vector((sx * pylon_cx, 0.0,  0.15)), Vector((pylon_len - 0.5, 0.50, 0.16)), ACC)
        # Sleek horizontal wingtip stabilizer fin
        base.add_box(bm_hub, Vector((sx * (r_out + 0.9), 0.0, 0.6)), Vector((1.9, 0.32, 3.8)), ACC)
        base.finish_object(f"Alcubierre_Wing{side_tag}", bm_hub, mats, root)

        # Retractable Top Dorsal Arc (+28..+90 deg) WITH Starfury Upper Nacelle + Forward Heavy Laser Pod at +44 deg!
        bm_top = bmesh.new()
        build_arc_strip(bm_top, sx, math.radians(28.0), math.pi * 0.5, r_in + 0.25, r_out - 0.35, z_rings, 12, 0.78, ring_thick)
        ang_u = math.radians(44.0)
        ux, uy = sx * math.cos(ang_u) * 12.6, math.sin(ang_u) * 12.6
        # Starfury upper-quadrant nacelle + glowing crimson Bussard dome
        add_nacelle(bm_top, ux, uy, -0.2, 6.2, 0.88, 28)
        # Armored pylon brace into arc + forward heavy laser pod jutting toward nose (+Z)!
        base.add_box(bm_top, Vector((sx * math.cos(ang_u) * 12.0, math.sin(ang_u) * 12.0, -0.2)), Vector((1.2, 0.55, 2.2)), SKEL, (0.0, 0.0, sx * ang_u))
        lx, ly = sx * math.cos(ang_u) * 13.75, math.sin(ang_u) * 13.75
        base.add_cyl(bm_top, Vector((lx, ly, 2.6)), 0.30, 0.24, 5.2, 16, SKEL)
        base.add_cyl(bm_top, Vector((lx, ly, 5.35)), 0.24, 0.14, 0.55, 16, COIL)
        base.add_box(bm_top, Vector((sx * math.cos(ang_u) * 13.2, math.sin(ang_u) * 13.2, 0.8)), Vector((1.1, 0.36, 1.8)), ACC, (0.0, 0.0, sx * ang_u))
        base.finish_object(f"Alcubierre_Arc{side_tag}Top", bm_top, mats, root)

        # Retractable Bottom Ventral Arc (-90..-28 deg) WITH Starfury Lower Nacelle + Forward Heavy Laser Pod at -44 deg!
        bm_bot = bmesh.new()
        build_arc_strip(bm_bot, sx, -math.pi * 0.5, math.radians(-28.0), r_in + 0.25, r_out - 0.35, z_rings, 12, 0.78, ring_thick)
        ang_d = math.radians(-44.0)
        dx, dy = sx * math.cos(ang_d) * 12.6, math.sin(ang_d) * 12.6
        add_nacelle(bm_bot, dx, dy, -0.2, 6.2, 0.88, 28)
        base.add_box(bm_bot, Vector((sx * math.cos(ang_d) * 12.0, math.sin(ang_d) * 12.0, -0.2)), Vector((1.2, 0.55, 2.2)), SKEL, (0.0, 0.0, sx * ang_d))
        lx2, ly2 = sx * math.cos(ang_d) * 13.75, math.sin(ang_d) * 13.75
        base.add_cyl(bm_bot, Vector((lx2, ly2, 2.6)), 0.30, 0.24, 5.2, 16, SKEL)
        base.add_cyl(bm_bot, Vector((lx2, ly2, 5.35)), 0.24, 0.14, 0.55, 16, COIL)
        base.add_box(bm_bot, Vector((sx * math.cos(ang_d) * 13.2, math.sin(ang_d) * 13.2, 0.8)), Vector((1.1, 0.36, 1.8)), ACC, (0.0, 0.0, sx * ang_d))
        base.finish_object(f"Alcubierre_Arc{side_tag}Bot", bm_bot, mats, root)

    return export_part("drive_combat_ring")


def main() -> None:
    report = []
    # 4 Modular Retractable Alcubierre Drives (keep Hero v3 hulls & pods untouched!)
    report.append(build_drive_assembly("drive_twin_swept",   (-2.0, 1.8),       11.2, 12.9, 0.68, 6.4, 0.94, True,  False))
    report.append(build_drive_assembly("drive_triple_heavy", (-3.6, -0.4, 2.8), 11.8, 13.6, 0.66, 8.8, 1.18, True,  False))
    report.append(build_drive_starfury_combat())
    report.append(build_drive_assembly("drive_crescent_arc", (-0.6,),           11.2, 13.1, 0.95, 6.8, 1.04, False, False))

    print("\n=== MODULAR ALCUBIERRE DRIVES SUMMARY ===")
    for r in report:
        print(f"  {r['id']:24s} | {r['meshes']} meshes | {r['tris']:5d} tris")


if __name__ == "__main__":
    main()
