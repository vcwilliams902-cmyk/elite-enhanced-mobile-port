"""
Hero v3 Art-Bar Upgrade Pass for the remaining 3 Modular Hulls + 3 Mission Cores + 5 KSP Pods:
  Hulls (4:1 sleek low-profile proportions, 65/30/5 pearl ceramic / matte graphite / recessed glow,
         1024x1024 clean directional Hero v3 Aztec normal map, smooth-by-angle shading):
    - hull_bird_of_prey.glb     : Kestrel-Class Interceptor
    - hull_corellian_trader.glb : Pelican-Class Merchman
    - hull_freighter_prow.glb   : Solstice-Class Hauler
  Upgraded Mission Cores & KSP Surface-Attachable Pods (matching Hero v3 ceramic + graphite finish):
    - core_cargo_pods.glb, core_drone_bay.glb, core_refinery.glb
    - part_cargo_pod.glb, part_drone_bay.glb, part_phaser_lance.glb, part_sensor_dish.glb, part_bussard_pod.glb

Built horizontal (+Y nose, +Z dorsal, +X starboard) and exported in Godot's upright frame
(+Z nose, +Y dorsal, z_ring=0) so every part snaps seamlessly with all 4 drives & 4 liveries!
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

MOD_DIR = os.path.join(v3.OUT_DIR, "modular")
BLEND_DIR = os.path.join(MOD_DIR, "blend")
os.makedirs(MOD_DIR, exist_ok=True)
os.makedirs(BLEND_DIR, exist_ok=True)

PRI, SEC, ACC, GRAPH, GUN, GLASS, CYAN, BUSS, AMBER, NAV, WIN = range(11)


def reset_v3_scene() -> list:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if not os.path.exists(v3.TEX_NORMAL):
        v3.generate_clean_aztec_textures(1024)
    return [
        v3.make_ceramic_mat("HS_Aztec_Primary", (1.0, 1.0, 1.0), metal=0.18, norm_strength=0.45),
        v3.make_ceramic_mat("HS_Aztec_Secondary", (0.78, 0.78, 0.76), metal=0.24, norm_strength=0.42),
        v3.make_ceramic_mat("HS_Aztec_Accent", (0.76, 0.14, 0.16), metal=0.20, norm_strength=0.30),
        v3.make_solid_mat("HS_Dark_Metal", (0.14, 0.16, 0.20), metal=0.50, rough=0.48),
        v3.make_solid_mat("HS_Titanium_Frame", (0.24, 0.27, 0.32), metal=0.62, rough=0.36),
        v3.make_solid_mat("HS_Canopy_Glass", (0.06, 0.14, 0.22), metal=0.25, rough=0.06, emit=(0.08, 0.28, 0.44), emit_energy=0.45),
        v3.make_solid_mat("HS_Alcubierre_Cyan", (0.28, 0.88, 1.0), metal=0.0, rough=0.18, emit=(0.28, 0.90, 1.0), emit_energy=3.8),
        v3.make_solid_mat("HS_Bussard_Red", (0.92, 0.10, 0.08), metal=0.10, rough=0.16, emit=(0.95, 0.10, 0.06), emit_energy=1.45),
        v3.make_solid_mat("HS_Accent_Amber", (0.96, 0.64, 0.18), metal=0.15, rough=0.28, emit=(1.0, 0.68, 0.20), emit_energy=2.4),
        v3.make_solid_mat("HS_Headlight_White", (1.0, 0.98, 0.92), metal=0.0, rough=0.15, emit=(1.0, 0.98, 0.92), emit_energy=3.2),
        v3.make_solid_mat("HS_Window_Warm", (1.0, 0.92, 0.72), metal=0.0, rough=0.15, emit=(1.0, 0.92, 0.72), emit_energy=2.6),
    ]


def export_upright(part_id: str, shift_z: float = 4.2) -> dict:
    xf = Matrix.Translation((0.0, 0.0, shift_z)) @ Matrix.Rotation(math.pi, 4, 'Z') @ Matrix.Rotation(math.pi * 0.5, 4, 'X')
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            obj.data.transform(xf)
            obj.data.update()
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
    return {"id": part_id, "meshes": len(meshes), "tris": tris}


def loft_station_mats(bm: bmesh.types.BMesh, stations: list, segs: int = 32) -> None:
    """Lofts smooth_aerofoil_ring stations where each station is (y, rx, z_top, z_bot, z_chine, mat_idx)."""
    v_rings = [[bm.verts.new(p) for p in v3.smooth_aerofoil_ring(y, rx, zt, zb, zc, segs)] for (y, rx, zt, zb, zc, _m) in stations]
    n = len(v_rings[0])
    for r in range(len(v_rings) - 1):
        r0, r1 = v_rings[r], v_rings[r + 1]
        m_seg = stations[r + 1][5]
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            f.material_index = m_seg
    f0 = bm.faces.new(list(reversed(v_rings[0])))
    f0.material_index = stations[0][5]
    f1 = bm.faces.new(v_rings[-1])
    f1.material_index = stations[-1][5]


# =========================================================================
# 1. KESTREL-CLASS INTERCEPTOR (hull_bird_of_prey.glb — Wings merge seamlessly into Alcubierre Ring!)
# =========================================================================

def build_kestrel_interceptor() -> dict:
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Hull_KestrelInterceptor", None)
    bpy.context.collection.objects.link(root)

    # Wide compact armored rear body + slender curved neck + sculpted predator head prow (reference silhouette!)
    bm_fuse = bmesh.new()
    loft_station_mats(bm_fuse, [
        (-8.6, 2.85, 1.25, -0.85, 0.10, PRI),
        (-5.6, 4.65, 2.10, -1.25, 0.15, PRI),
        (-1.2, 4.10, 1.95, -1.15, 0.12, PRI),
        ( 2.2, 1.55, 1.05, -0.72, 0.10, PRI),
        ( 7.6, 1.25, 0.92, -0.65, 0.08, PRI),
        (10.8, 2.35, 1.38, -0.82, 0.10, PRI),
        (13.8, 2.10, 1.22, -0.72, 0.08, PRI),
        (15.2, 1.35, 0.80, -0.50, 0.06, PRI),
        (15.25, 1.32, 0.78, -0.48, 0.06, GRAPH),
        (16.8, 0.65, 0.42, -0.28, 0.04, GRAPH),
    ], 32)
    # Recessed dark panoramic predator cockpit visor + glowing cyan sensor crest on the command head
    v3.add_cyl(bm_fuse, Vector((0.0, 12.2, 1.26)), 1.35, 1.12, 0.34, 32, GRAPH)
    v3.add_cyl(bm_fuse, Vector((0.0, 12.2, 1.46)), 1.08, 0.72, 0.32, 32, GLASS)
    v3.add_cyl(bm_fuse, Vector((0.0, 12.2, 1.64)), 0.58, 0.40, 0.14, 24, CYAN)
    # Armored dorsal neck collar & spine rib
    v3.add_box(bm_fuse, Vector((0.0, 4.8, 1.02)), Vector((0.28, 7.6, 0.44)), ACC)
    v3.finish_obj("Kestrel_Fuselage", bm_fuse, mats, root, smooth_deg=44.0)

    # Swept sculpted predator wings that MERGE DIRECTLY into the Alcubierre Ring hubs at (x = ±11.6, y = -4.2 -> z = 0)!
    bm_wings = bmesh.new()
    for sx in (-1.0, 1.0):
        # Wide feathered wing sweeping outward from rear fuselage (-6.8..-1.0) straight into the Alcubierre Ring hub (-5.8..-2.2)!
        w_rings = [
            # Inner armored root embedded in fuselage
            [Vector((sx * 3.4, -7.2,  0.95)), Vector((sx * 3.4, -0.6,  0.80)), Vector((sx * 3.4,  0.2,  0.12)), Vector((sx * 3.4, -0.8, -0.65)), Vector((sx * 3.4, -7.2, -0.85))],
            # Mid-wing feathered panel sweeping cleanly back toward the ring plane
            [Vector((sx * 7.8, -6.4,  0.65)), Vector((sx * 7.8, -1.6,  0.55)), Vector((sx * 7.8, -0.8,  0.06)), Vector((sx * 7.8, -1.8, -0.45)), Vector((sx * 7.8, -6.4, -0.58))],
            # Outer wingtip hub merging flush into the Alcubierre ring collar at x = ±11.6, y = -4.2!
            [Vector((sx * 11.6, -6.0, 0.48)), Vector((sx * 11.6, -2.4, 0.44)), Vector((sx * 11.6, -1.8, 0.00)), Vector((sx * 11.6, -2.6, -0.42)), Vector((sx * 11.6, -6.0, -0.48))],
        ]
        if sx < 0:
            w_rings = [list(reversed(r)) for r in w_rings]
        v3.add_loft(bm_wings, w_rings, PRI, True)
        # Feathered armor accent ribs & recessed dark wing-bay vents
        v3.add_box(bm_wings, Vector((sx * 7.6, -3.8, 0.64)), Vector((6.8, 0.95, 0.16)), ACC, (0.0, sx * 0.06, -sx * 0.14))
        v3.add_box(bm_wings, Vector((sx * 6.2, -4.8, 0.74)), Vector((1.65, 2.1, 0.16)), GRAPH, (0.0, sx * 0.06, 0.0))
        # Recessed circular cyan RCS port on mid-wing
        v3.add_cyl(bm_wings, Vector((sx * 9.4, -3.2, 0.54)), 0.46, 0.42, 0.16, 24, GRAPH)
        v3.add_cyl(bm_wings, Vector((sx * 9.4, -3.2, 0.62)), 0.28, 0.24, 0.08, 20, CYAN)
        # Heavy ribbed wingtip phaser cannon jutting forward right out of the wing-to-ring junction (x = ±11.4)!
        v3.add_cyl(bm_wings, Vector((sx * 11.4, 1.2, 0.0)), 0.46, 0.38, 7.6, 24, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        for cy in (-1.2, 1.2, 3.6):
            v3.add_cyl(bm_wings, Vector((sx * 11.4, cy, 0.0)), 0.54, 0.52, 0.30, 24, GUN, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm_wings, Vector((sx * 11.4, 5.2, 0.0)), 0.38, 0.28, 0.85, 24, ACC, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm_wings, Vector((sx * 11.4, 5.95, 0.0)), 0.24, 0.14, 0.78, 20, BUSS, (math.pi * 0.5, 0.0, 0.0))
    v3.finish_obj("Kestrel_Wings", bm_wings, mats, root, smooth_deg=26.0)

    # Dark graphite aft radiator hump + recessed main & impulse thrusters + docking collar
    bm_chas = bmesh.new()
    v3.add_box(bm_chas, Vector((0.0, 16.82, 0.04)), Vector((0.55, 0.14, 0.14)), CYAN)
    v3.add_box(bm_chas, Vector((0.0, -4.4, 1.92)), Vector((2.6, 4.4, 0.78)), GRAPH)
    for li in range(5):
        v3.add_box(bm_chas, Vector((0.0, -6.0 + li * 0.78, 2.32)), Vector((2.2, 0.16, 0.16)), GUN)
    v3.add_cyl(bm_chas, Vector((0.0, -9.0, 0.12)), 1.65, 1.38, 1.50, 32, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm_chas, Vector((0.0, -9.80, 0.12)), 1.32, 1.40, 0.32, 32, CYAN, (math.pi * 0.5, 0.0, 0.0))
    for sx in (-2.8, 2.8):
        v3.add_box(bm_chas, Vector((sx, -8.2, 0.12)), Vector((1.85, 1.4, 0.95)), GRAPH)
        v3.add_box(bm_chas, Vector((sx, -8.95, 0.12)), Vector((1.35, 0.22, 0.52)), CYAN)
    v3.add_cyl(bm_chas, Vector((0.0, -2.5, -1.18)), 1.65, 1.45, 0.48, 24, GUN)
    v3.finish_obj("Kestrel_Chassis", bm_chas, mats, root, smooth_deg=30.0)
    return export_upright("hull_bird_of_prey", 4.2)


# =========================================================================
# 2. PELICAN-CLASS BULK FREIGHTER (hull_corellian_trader.glb — 100% Original Industrial Space-Truck!)
#    Inspired by heavy armored industrial bulk freighter: forward chin cockpit, long armored spine,
#    6 external clamped cargo container bays in roll-cages, and quad rear thruster nacelles!
# =========================================================================

def build_pelican_merchman() -> dict:
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Hull_PelicanFreighter", None)
    bpy.context.collection.objects.link(root)

    # 2a. Central Heavy Armored Spine + Sleek Forward Armored Cab & Chin Cockpit (y = -9.5 .. +16.4)
    bm_cab = bmesh.new()
    loft_station_mats(bm_cab, [
        (-9.4, 4.20, 2.45, -1.85, 0.25, PRI),
        (-4.5, 4.65, 2.65, -2.00, 0.25, PRI),
        ( 6.8, 4.55, 2.60, -1.95, 0.25, PRI),
        (11.8, 4.25, 2.35, -1.75, 0.20, PRI),
        (15.2, 2.65, 1.45, -1.25, 0.10, PRI),
        (16.2, 1.55, 0.85, -0.85, 0.05, GRAPH),
    ], 24)
    # Forward low-slung wraparound glass chin cockpit (industrial freighter signature!)
    cockpit_r = [
        [Vector((-2.45, 12.6, 0.85)), Vector((-1.65, 12.6, 1.55)), Vector((1.65, 12.6, 1.55)), Vector((2.45, 12.6, 0.85)), Vector((2.15, 12.6, -0.45)), Vector((-2.15, 12.6, -0.45))],
        [Vector((-1.95, 15.2, 0.55)), Vector((-1.25, 15.2, 1.08)), Vector((1.25, 15.2, 1.08)), Vector((1.95, 15.2, 0.55)), Vector((1.65, 15.2, -0.42)), Vector((-1.65, 15.2, -0.42))],
        [Vector((-1.35, 16.3, 0.22)), Vector((-0.85, 16.3, 0.62)), Vector((0.85, 16.3, 0.62)), Vector((1.35, 16.3, 0.22)), Vector((1.15, 16.3, -0.35)), Vector((-1.15, 16.3, -0.35))],
    ]
    v3.add_loft(bm_cab, cockpit_r, GLASS, True)
    # Heavy cockpit brow mullions + lower armored hazard bumper & forward floodlights
    for mx in (-0.85, 0.0, 0.85):
        v3.add_box(bm_cab, Vector((mx, 14.6, 0.92)), Vector((0.16, 3.6, 0.22)), GRAPH, (-0.28, 0.0, 0.0))
    v3.add_box(bm_cab, Vector((0.0, 15.6, -1.05)), Vector((3.4, 1.45, 0.85)), GRAPH)
    v3.add_box(bm_cab, Vector((0.0, 16.35, -1.05)), Vector((2.6, 0.16, 0.32)), AMBER)
    # Dorsal armored spine ridge + crimson cargo-line stripe + forward airlock hatch
    v3.add_box(bm_cab, Vector((0.0, 1.5, 2.68)), Vector((2.8, 16.2, 0.38)), SEC)
    v3.add_box(bm_cab, Vector((0.0, 1.5, 2.90)), Vector((0.30, 14.8, 0.14)), ACC)
    v3.add_box(bm_cab, Vector((0.0, 11.2, 2.38)), Vector((1.95, 2.1, 0.32)), GRAPH)
    v3.finish_obj("Pelican_SpineCab", bm_cab, mats, root, smooth_deg=34.0)

    # 2b. Six External Clamped Modular Cargo Container Bays + Industrial Roll-Cages + Quad Rear Thruster Nacelles!
    bm_bays = bmesh.new()
    for sx in (-1.0, 1.0):
        # Forward armored shoulder cheek & recessed side intake scoop
        v3.add_box(bm_bays, Vector((sx * 4.85, 9.6, -0.1)), Vector((1.85, 4.8, 2.25)), PRI)
        v3.add_box(bm_bays, Vector((sx * 5.25, 12.05, -0.1)), Vector((1.15, 0.45, 1.45)), GRAPH)
        v3.add_box(bm_bays, Vector((sx * 5.25, 12.28, -0.1)), Vector((0.75, 0.14, 0.85)), NAV)

        # 3 heavy external modular cargo containers per flank (6 total!), clamped with dark-graphite gantry arms!
        for ci, cy in enumerate((-0.8, 2.8, 6.4)):
            # Chamfered industrial container block
            v3.add_box(bm_bays, Vector((sx * 6.05, cy, -0.15)), Vector((2.65, 3.05, 3.05)), SEC)
            # Dark-graphite roll-cage end-frames & top clamping latch arm connecting to the spine!
            for dy in (-1.35, 1.35):
                v3.add_box(bm_bays, Vector((sx * 6.05, cy + dy, -0.15)), Vector((2.78, 0.28, 3.18)), GRAPH)
            v3.add_box(bm_bays, Vector((sx * 4.9, cy, 1.58)), Vector((2.4, 0.55, 0.38)), GRAPH)
            # High-vis amber container lock strip & crimson cargo band
            v3.add_box(bm_bays, Vector((sx * 7.40, cy, 0.85)), Vector((0.14, 2.2, 0.28)), AMBER)
            v3.add_box(bm_bays, Vector((sx * 7.40, cy, -0.15)), Vector((0.14, 2.4, 0.52)), ACC)

        # Quad heavy cylindrical rear thruster nacelles (2 per side!) tucked cleanly on aft flanks (y = -7.2 .. -3.2)
        v3.add_box(bm_bays, Vector((sx * 6.8, -5.6, -0.1)), Vector((4.8, 5.4, 1.85)), GRAPH)
        for nx_off in (5.6, 8.2):
            v3.add_cyl(bm_bays, Vector((sx * nx_off, -6.0, 0.15)), 1.05, 1.05, 4.8, 28, GUN, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_bays, Vector((sx * nx_off, -3.55, 0.15)), 1.12, 0.96, 0.55, 28, GRAPH, (math.pi * 0.5, 0.0, 0.0))
            v3.add_cyl(bm_bays, Vector((sx * nx_off, -8.55, 0.15)), 0.88, 0.98, 0.42, 28, CYAN, (math.pi * 0.5, 0.0, 0.0))
        # Ring-pylon shoulder socket at y = -4.2 -> z = 0
        v3.add_box(bm_bays, Vector((sx * 9.8, -4.2, 0.0)), Vector((2.8, 2.2, 1.15)), GRAPH)

    # Massive central Epstein main drive bell at y = -10.0 + ventral Deck-2 docking collar
    v3.add_cyl(bm_bays, Vector((0.0, -9.8, 0.15)), 2.25, 1.85, 1.85, 32, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm_bays, Vector((0.0, -10.80, 0.15)), 1.82, 1.92, 0.36, 32, CYAN, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm_bays, Vector((0.0, -1.0, -2.05)), 1.75, 1.55, 0.50, 24, GUN)
    v3.finish_obj("Pelican_CargoBays", bm_bays, mats, root, smooth_deg=28.0)
    return export_upright("hull_corellian_trader", 4.2)


# =========================================================================
# 3. SOLSTICE-CLASS HAULER (hull_freighter_prow.glb — Hero v3 4:1 bar!)
# =========================================================================

def build_solstice_hauler() -> dict:
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Hull_SolsticeHauler", None)
    bpy.context.collection.objects.link(root)

    # Sleek stretched 4:1 heavy freighter fuselage + smooth elevated bridge deck
    bm_fuse = bmesh.new()
    loft_station_mats(bm_fuse, [
        (-9.6, 4.40, 1.95, -1.45, 0.15, PRI),
        (-4.5, 7.60, 2.75, -1.85, 0.18, PRI),
        ( 6.5, 6.40, 2.45, -1.65, 0.16, PRI),
        (10.8, 5.65, 2.10, -1.45, 0.14, PRI),
    ], 32)
    # Smooth elevated multi-tier aft command bridge + recessed dark wraparound visor
    v3.add_box(bm_fuse, Vector((0.0, 4.2, 2.85)), Vector((4.6, 5.4, 1.15)), SEC, (-0.08, 0.0, 0.0))
    v3.add_box(bm_fuse, Vector((0.0, 6.2, 3.15)), Vector((4.0, 1.85, 0.68)), GLASS, (-0.24, 0.0, 0.0))
    for mx in (-1.15, 0.0, 1.15):
        v3.add_box(bm_fuse, Vector((mx, 6.28, 3.25)), Vector((0.14, 1.90, 0.35)), GRAPH, (-0.24, 0.0, 0.0))
    # Dorsal crimson spine stripe + warm flank cabin window rows
    v3.add_box(bm_fuse, Vector((0.0, -1.8, 2.72)), Vector((0.30, 6.4, 0.20)), ACC)
    for sx in (-1.0, 1.0):
        for i in range(6):
            t = i / 5.0
            wy = -2.2 + t * 10.2
            wrx = 7.45 - t * 1.45
            v3.add_box(bm_fuse, Vector((sx * (wrx - 0.08), wy, 0.72)), Vector((0.26, 0.92, 0.28)), GRAPH, (0.0, sx * 0.15, -sx * 0.12))
            v3.add_box(bm_fuse, Vector((sx * (wrx + 0.02), wy, 0.72)), Vector((0.16, 0.62, 0.16)), WIN, (0.0, sx * 0.15, -sx * 0.12))
    v3.finish_obj("Solstice_Fuselage", bm_fuse, mats, root, smooth_deg=44.0)

    # Hard-edged notched twin cargo-barge prows + recessed forward deflector bay + dark mechanical drives
    bm_prow = bmesh.new()
    for sx in (-1.0, 1.0):
        p_rings = [
            [Vector((sx * 2.0, 10.6,  1.65)), Vector((sx * 5.6, 10.6,  1.35)), Vector((sx * 6.0, 10.6, 0.0)), Vector((sx * 5.6, 10.6, -1.35)), Vector((sx * 2.0, 10.6, -1.65))],
            [Vector((sx * 2.0, 16.5,  1.05)), Vector((sx * 4.3, 16.5,  0.88)), Vector((sx * 4.6, 16.5, 0.0)), Vector((sx * 4.3, 16.5, -0.88)), Vector((sx * 2.0, 16.5, -1.05))],
            [Vector((sx * 2.0, 18.2,  0.65)), Vector((sx * 3.3, 18.2,  0.55)), Vector((sx * 3.5, 18.2, 0.0)), Vector((sx * 3.3, 18.2, -0.55)), Vector((sx * 2.0, 18.2, -0.65))],
        ]
        if sx < 0:
            p_rings = [list(reversed(r)) for r in p_rings]
        v3.add_loft(bm_prow, p_rings, PRI, True)
        # Matte-graphite prow bumper tips + crimson stripes + white docking floodlights + recessed wing hatches
        v3.add_box(bm_prow, Vector((sx * 2.8, 18.35, 0.0)), Vector((1.55, 0.45, 0.95)), GRAPH)
        v3.add_box(bm_prow, Vector((sx * 2.8, 18.60, 0.0)), Vector((1.05, 0.14, 0.42)), NAV)
        v3.add_box(bm_prow, Vector((sx * 3.4, 13.8, 1.18)), Vector((0.95, 5.4, 0.24)), ACC, (-0.10, 0.0, 0.0))
        v3.add_box(bm_prow, Vector((sx * 5.6, 3.8, 1.85)), Vector((1.85, 4.2, 0.22)), GRAPH, (0.0, sx * 0.22, 0.0))
    # Recessed matte-graphite & glowing cyan forward deflector dish between the notched prows
    v3.add_box(bm_prow, Vector((0.0, 11.4, 0.0)), Vector((4.1, 2.2, 2.4)), GRAPH)
    v3.add_box(bm_prow, Vector((0.0, 12.55, 0.0)), Vector((3.3, 0.42, 1.55)), CYAN)
    v3.add_box(bm_prow, Vector((0.0, 12.80, 0.0)), Vector((0.95, 0.22, 0.65)), AMBER)
    # Dark aft reactor louver deck + heavy Epstein main & flanking drive bells
    v3.add_box(bm_prow, Vector((0.0, -5.2, 2.55)), Vector((3.6, 4.8, 0.85)), GRAPH)
    for li in range(6):
        v3.add_box(bm_prow, Vector((0.0, -7.2 + li * 0.78, 3.00)), Vector((3.1, 0.18, 0.18)), GUN)
    v3.add_cyl(bm_prow, Vector((0.0, -10.0, 0.15)), 2.25, 1.85, 1.8, 32, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm_prow, Vector((0.0, -10.95, 0.15)), 1.85, 1.92, 0.36, 32, CYAN, (math.pi * 0.5, 0.0, 0.0))
    for sx in (-4.2, 4.2):
        v3.add_cyl(bm_prow, Vector((sx, -9.2, 0.15)), 1.35, 1.50, 2.2, 24, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm_prow, Vector((sx, -10.35, 0.15)), 1.08, 1.15, 0.35, 24, CYAN, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm_prow, Vector((0.0, -1.0, -1.75)), 1.75, 1.55, 0.50, 24, GUN)
    v3.finish_obj("Solstice_ProwAndChassis", bm_prow, mats, root, smooth_deg=26.0)
    return export_upright("hull_freighter_prow", 4.2)


# =========================================================================
# 4. HERO V3 POLISHED MODULAR CORES & KSP SURFACE-ATTACHABLE PODS
# =========================================================================

def build_polished_cargo_pod(bm: bmesh.types.BMesh, cx: float, cy: float, cz: float) -> None:
    """Hero v3 chamfered ceramic cargo container with matte-graphite frame & amber beacon strips."""
    v3.add_box(bm, Vector((cx, cy, cz)), Vector((2.1, 4.2, 1.5)), GRAPH)
    rings = [
        [Vector((cx + p.x, cy - 3.6, cz + p.z)) for p in v3.smooth_aerofoil_ring(0, 1.15, 1.05, -1.05, 0.0, 16)],
        [Vector((cx + p.x, cy - 2.6, cz + p.z)) for p in v3.smooth_aerofoil_ring(0, 1.65, 1.55, -1.55, 0.0, 16)],
        [Vector((cx + p.x, cy + 2.6, cz + p.z)) for p in v3.smooth_aerofoil_ring(0, 1.65, 1.55, -1.55, 0.0, 16)],
        [Vector((cx + p.x, cy + 3.6, cz + p.z)) for p in v3.smooth_aerofoil_ring(0, 1.15, 1.05, -1.05, 0.0, 16)],
    ]
    v3.add_loft(bm, rings, SEC, True)
    v3.add_box(bm, Vector((cx, cy, cz)), Vector((3.45, 0.95, 3.25)), ACC)
    for dy in (-1.75, 1.75):
        v3.add_box(bm, Vector((cx, cy + dy, cz)), Vector((3.42, 0.28, 3.20)), GRAPH)
        v3.add_box(bm, Vector((cx, cy + dy, cz + 1.58)), Vector((1.65, 0.18, 0.16)), AMBER)


def build_polished_drone_bay(bm: bmesh.types.BMesh, cx: float, cy: float, cz: float) -> None:
    """Hero v3 sleek beveled drone launch hangar with recessed cyan magnetic launch rails."""
    rings = [
        [Vector((cx + p.x, cy - 3.0, cz + p.z)) for p in v3.smooth_aerofoil_ring(0, 1.15, 0.82, -0.82, 0.0, 16)],
        [Vector((cx + p.x, cy - 1.8, cz + p.z)) for p in v3.smooth_aerofoil_ring(0, 1.58, 1.12, -1.12, 0.0, 16)],
        [Vector((cx + p.x, cy + 2.4, cz + p.z)) for p in v3.smooth_aerofoil_ring(0, 1.48, 1.04, -1.04, 0.0, 16)],
        [Vector((cx + p.x, cy + 3.1, cz + p.z)) for p in v3.smooth_aerofoil_ring(0, 1.25, 0.88, -0.88, 0.0, 16)],
    ]
    v3.add_loft(bm, rings, PRI, True)
    v3.add_box(bm, Vector((cx, cy + 0.2, cz + 1.10)), Vector((1.85, 3.6, 0.16)), ACC)
    v3.add_box(bm, Vector((cx, cy + 3.15, cz)), Vector((1.88, 0.34, 1.18)), GRAPH)
    v3.add_box(bm, Vector((cx, cy + 3.34, cz)), Vector((1.45, 0.18, 0.72)), CYAN)


def build_pods_and_cores() -> list:
    out = []

    # 1. core_cargo_pods
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Core_CargoPods", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    for sx in (-1.0, 1.0):
        v3.add_box(bm, Vector((sx * 6.4, 2.6, -0.6)), Vector((2.6, 4.6, 0.95)), GRAPH)
        build_polished_cargo_pod(bm, sx * 8.4, 2.6, -0.6)
    v3.finish_obj("Core_CargoPods_Mesh", bm, mats, root, smooth_deg=32.0)
    out.append(export_upright("core_cargo_pods", 4.2))

    # 2. core_drone_bay
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Core_DroneBay", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    for sx in (-1.0, 1.0):
        v3.add_box(bm, Vector((sx * 4.8, 1.8, 1.35)), Vector((2.4, 3.8, 0.85)), GRAPH)
        build_polished_drone_bay(bm, sx * 6.6, 1.8, 1.55)
    v3.finish_obj("Core_DroneBay_Mesh", bm, mats, root, smooth_deg=32.0)
    out.append(export_upright("core_drone_bay", 4.2))

    # 3. core_refinery
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Core_Refinery", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    v3.add_box(bm, Vector((0.0, 1.4, 3.2)), Vector((3.4, 5.8, 1.5)), GRAPH)
    v3.add_box(bm, Vector((0.0, 1.4, 4.05)), Vector((2.6, 4.8, 0.42)), SEC)
    v3.add_box(bm, Vector((0.0, 1.4, 4.30)), Vector((1.4, 3.8, 0.16)), AMBER)
    for sx in (-1.0, 1.0):
        v3.add_cyl(bm, Vector((sx * 2.35, 1.4, 3.2)), 0.78, 0.78, 5.2, 24, PRI, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm, Vector((sx * 2.35, 1.4, 3.2)), 0.84, 0.84, 0.65, 24, ACC, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, 4.8, 3.2)), 1.05, 1.35, 1.4, 24, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, 5.55, 3.2)), 0.72, 0.98, 0.42, 24, CYAN, (math.pi * 0.5, 0.0, 0.0))
    v3.finish_obj("Core_Refinery_Mesh", bm, mats, root, smooth_deg=32.0)
    out.append(export_upright("core_refinery", 4.2))

    # 4. part_cargo_pod (centered at 0,0,0)
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Part_CargoPod", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    build_polished_cargo_pod(bm, 0.0, 0.0, 0.0)
    v3.finish_obj("Part_CargoPod_Mesh", bm, mats, root, smooth_deg=32.0)
    out.append(export_upright("part_cargo_pod", 0.0))

    # 5. part_drone_bay (centered at 0,0,0)
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Part_DroneBay", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    build_polished_drone_bay(bm, 0.0, 0.0, 0.0)
    v3.finish_obj("Part_DroneBay_Mesh", bm, mats, root, smooth_deg=32.0)
    out.append(export_upright("part_drone_bay", 0.0))

    # 6. part_phaser_lance (centered at 0,0,0 — Hero v3 armored turret + ribbed 24-seg twin barrels)
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Part_PhaserLance", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    loft_station_mats(bm, [
        (-1.8, 1.05, 0.72, -0.58, 0.05, PRI),
        ( 1.0, 0.88, 0.62, -0.48, 0.05, PRI),
        ( 1.8, 0.58, 0.42, -0.34, 0.04, GRAPH),
    ], 16)
    v3.add_box(bm, Vector((0.0, -0.2, 0.68)), Vector((1.15, 2.0, 0.16)), ACC)
    for sx in (-0.38, 0.38):
        v3.add_cyl(bm, Vector((sx, 3.4, 0.04)), 0.24, 0.19, 4.2, 20, GRAPH, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm, Vector((sx, 2.8, 0.04)), 0.28, 0.28, 0.32, 20, GUN, (math.pi * 0.5, 0.0, 0.0))
        v3.add_cyl(bm, Vector((sx, 5.65, 0.04)), 0.14, 0.20, 0.50, 20, CYAN, (math.pi * 0.5, 0.0, 0.0))
    v3.finish_obj("Part_PhaserLance_Mesh", bm, mats, root, smooth_deg=30.0)
    out.append(export_upright("part_phaser_lance", 0.0))

    # 7. part_sensor_dish (centered at 0,0,0 — smooth 32-seg astrometrics dish)
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Part_SensorDish", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    v3.add_cyl(bm, Vector((0.0, 0.0, 0.42)), 0.62, 0.52, 1.15, 24, GRAPH)
    v3.add_cyl(bm, Vector((0.0, 0.12, 1.18)), 2.20, 1.62, 0.46, 36, PRI, (0.22, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, 0.20, 1.46)), 1.42, 1.12, 0.24, 32, ACC, (0.22, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, 0.28, 1.68)), 0.58, 0.26, 0.48, 24, CYAN, (0.22, 0.0, 0.0))
    v3.finish_obj("Part_SensorDish_Mesh", bm, mats, root, smooth_deg=40.0)
    out.append(export_upright("part_sensor_dish", 0.0))

    # 8. part_bussard_pod (centered at 0,0,0 — smooth 32-seg auxiliary Hero v3 warp booster)
    mats = reset_v3_scene()
    root = bpy.data.objects.new("Part_BussardPod", None)
    bpy.context.collection.objects.link(root)
    bm = bmesh.new()
    v3.add_box(bm, Vector((0.0, 0.0, -0.55)), Vector((0.78, 3.4, 1.05)), GRAPH)
    v3.add_cyl(bm, Vector((0.0, 0.0, 0.28)), 0.80, 0.80, 5.2, 32, PRI, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, -0.25, 0.28)), 0.85, 0.85, 0.52, 32, ACC, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, 2.65, 0.28)), 0.84, 0.80, 0.26, 32, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_box(bm, Vector((0.0, 0.0, 0.28)), Vector((1.66, 3.4, 0.34)), CYAN)
    for li in range(5):
        v3.add_box(bm, Vector((0.0, -1.2 + li * 0.6, 0.28)), Vector((1.70, 0.12, 0.38)), GRAPH)
    for di in range(8):
        t0, t1 = di / 8.0, (di + 1) / 8.0
        ra = 0.78 * math.sqrt(max(0.03, 1.0 - t0 * t0 * 0.97))
        rb = 0.78 * math.sqrt(max(0.01, 1.0 - t1 * t1 * 0.97))
        v3.add_cyl(bm, Vector((0.0, 2.78 + (t0 + t1) * 0.5 * 1.02, 0.28)), rb, ra, 1.02 / 8.0, 32, BUSS, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, -3.22, 0.28)), 0.80, 0.36, 1.25, 28, GRAPH, (math.pi * 0.5, 0.0, 0.0))
    v3.add_cyl(bm, Vector((0.0, -3.92, 0.28)), 0.30, 0.24, 0.26, 20, CYAN, (math.pi * 0.5, 0.0, 0.0))
    v3.finish_obj("Part_BussardPod_Mesh", bm, mats, root, smooth_deg=36.0)
    out.append(export_upright("part_bussard_pod", 0.0))

    return out


def main() -> None:
    report = [
        build_kestrel_interceptor(),
        build_pelican_merchman(),
        build_solstice_hauler(),
    ]
    report.extend(build_pods_and_cores())
    print("\n=== HERO V3 FLEET & PODS SUMMARY ===")
    for r in report:
        print(f"  {r['id']:24s} | {r['meshes']} meshes | {r['tris']:5d} tris")


if __name__ == "__main__":
    main()
