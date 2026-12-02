"""Bespoke Oval Starport Plaza ("Mos Eisley Docking Bay 94" x "DS9 Quark's Promenade" x Hiroshi Nagai).

One self-contained Cycles-vertex-lit Dreamcast/PS2 station hub that drops directly into the O'Neill cylinder
with an open southern sightline across a curved water feature and trees to the curving habitat sky.

Layout (Blender XY plan, +Z up; exported Y-up so Godot receives (x, height, -y)):
  - Oval terrace: RX = 38 m, RY = 21 m (76 m x 42 m), natural stone curb + water canal boundary.
  - West (-X): Circular landing pad (center (-24.5, -1.5), R = 12.0 m) for a Falcon-sized starter ship.
  - Northwest outside oval: 22 m Flight Control Tower ((-37.5, +15.5)) framing the pad against the cylinder sky.
  - Back (+Y) curved colonnade (left -> right by visit frequency):
      1. Fuel / Repair      (-24.0, +11.2)  open-air service canopy right above the pad
      2. Ship Outfitter     (-15.0, +13.6)  open-air gear booth + console
      3. Market             ( -5.5, +15.0)  covered bazaar stall + Travel Poster Wall
      4. BBS / Bar          ( +5.0, +15.0)  tall 2-story "Quark's" centerpiece + recessed lounge + Mahjong spot
      5. Recruitment Office (+16.5, +12.8)  open-air pavilion + hiring desk
      6. Shipyard           (+24.2,  +5.8)  east flank showroom booth + holo plinth
  - Center (+2.5, +0.5): Circular fountain plaza (walkway ring R = 7.6 m, turquoise fountain basin R = 3.5 m).
  - South (-Y): Curved turquoise water canal + stylized sunlit trees + low stone coping.

Usage:
  blender -b --factory-startup -P tools/build_starport_plaza_blender.py -- [--samples 24] [--no-bake] [--no-renders]

Outputs:
  assets/models/starport_plaza.glb
  assets/textures/starport_plaza/T_SP_*.png
  data/deckplans/starport_plaza_meta.json
  docs/screens/starport_plaza/plaza_*.png
"""
from __future__ import annotations

import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

import v4_room_common as C

PROJECT = C.PROJECT
SBS_DIR = os.path.join(PROJECT, "assets/textures/SBS Textures")
TEX_DIR = os.path.join(PROJECT, "assets/textures/starport_plaza")
GLB_PATH = os.path.join(PROJECT, "assets/models/starport_plaza.glb")
BLEND_PATH = os.path.join(PROJECT, "assets/models/starport_plaza.blend")
META_PATH = os.path.join(PROJECT, "data/deckplans/starport_plaza_meta.json")
RENDERS_DIR = os.path.join(PROJECT, "docs/screens/starport_plaza")

RX = 38.0
RY = 21.0
PAD_CX, PAD_CY, PAD_R = -24.5, -1.5, 11.8
FOUNT_CX, FOUNT_CY, FOUNT_R = 2.5, 0.5, 3.5

# Collected bmesh geometry buckets (mat_key -> list of (bm_builder) or we add directly to tagged objects)
LIT_PARTS: list[bpy.types.Object] = []
GLOW_PARTS: list[bpy.types.Object] = []
GLASS_PARTS: list[bpy.types.Object] = []


# ------------------------------------------------------------------------------------------------ textures

def _save_sp_tex(name: str, arr: np.ndarray):
    h, w = arr.shape[:2]
    img = bpy.data.images.get(name) or bpy.data.images.new(name, w, h, alpha=False)
    if tuple(img.size) != (w, h):
        img.scale(w, h)
    px = np.ones((h, w, 4), dtype=np.float32)
    px[..., :3] = np.clip(arr, 0.0, 1.0)
    img.pixels = px[::-1].ravel()
    os.makedirs(TEX_DIR, exist_ok=True)
    img.filepath_raw = os.path.join(TEX_DIR, name + ".png")
    img.file_format = "PNG"
    img.save()
    return img


def tex_plaza_stone(n=256):
    base = np.array([0.84, 0.79, 0.69])
    g = C._noise(n, 101, 2, 2)[..., None]
    col = base * (0.90 + 0.16 * g)
    y, x = np.mgrid[0:n, 0:n]
    seam = ((x % 32) < 2) | ((y % 32) < 2)
    col[seam] *= 0.76
    tile_var = (((x // 32) * 7 + (y // 32) * 13) % 5) / 5.0
    col *= (0.95 + 0.08 * tile_var[..., None])
    return col


def tex_pad_concrete(n=256):
    base = np.array([0.36, 0.39, 0.43])
    g = C._noise(n, 102, 2, 2)[..., None] * 0.6 + C._noise(n, 103, 8, 3)[..., None] * 0.4
    col = base * (0.85 + 0.25 * g)
    y, x = np.mgrid[0:n, 0:n]
    seam = ((x % 64) < 2) | ((y % 64) < 2)
    col[seam] *= 0.65
    return col


def tex_hazard_amber(n=128):
    y, x = np.mgrid[0:n, 0:n]
    stripe = (((x + y) // 16) % 2) == 0
    col = np.zeros((n, n, 3), dtype=np.float32)
    col[stripe] = (0.92, 0.66, 0.14)
    col[~stripe] = (0.16, 0.17, 0.19)
    col *= (0.92 + 0.12 * C._noise(n, 104, 2, 1)[..., None])
    return col


def tex_turf(n=128):
    base = np.array([0.23, 0.52, 0.24])
    g = C._noise(n, 105, 1, 1)[..., None] * 0.5 + C._noise(n, 106, 4, 2)[..., None] * 0.5
    return base * (0.80 + 0.36 * g)


def tex_water(n=256):
    base = np.array([0.12, 0.66, 0.76])
    y, x = np.mgrid[0:n, 0:n]
    wave = 0.5 + 0.5 * np.sin(x * 0.15 + np.sin(y * 0.08) * 2.0) * np.cos(y * 0.12)
    caustic = np.clip((wave - 0.72) * 3.2, 0.0, 1.0)[..., None]
    g = C._noise(n, 107, 4, 2)[..., None]
    col = base * (0.86 + 0.22 * g) + caustic * np.array([0.45, 0.30, 0.22])
    return np.clip(col, 0.0, 1.0)


def tex_foliage(n=128):
    base = np.array([0.16, 0.44, 0.20])
    g = C._noise(n, 108, 2, 1)[..., None]
    speck = (C._noise(n, 109, 1, 0) > 0.72)[..., None]
    col = base * (0.78 + 0.42 * g)
    col = np.where(speck, col * 1.25 + np.array([0.05, 0.08, 0.02]), col)
    return np.clip(col, 0.0, 1.0)


def tex_terracotta(n=128):
    base = np.array([0.68, 0.31, 0.17])
    g = C._noise(n, 110, 2, 2)[..., None]
    y, x = np.mgrid[0:n, 0:n]
    rib = ((y % 16) < 2)[..., None]
    col = base * (0.88 + 0.22 * g)
    return np.where(rib, col * 0.78, col)


def tex_awning(n=128, c1=(0.14, 0.46, 0.52), c2=(0.90, 0.86, 0.76)):
    y, x = np.mgrid[0:n, 0:n]
    band = ((x // 16) % 2) == 0
    col = np.zeros((n, n, 3), dtype=np.float32)
    col[band] = c1
    col[~band] = c2
    col *= (0.93 + 0.10 * C._noise(n, 111, 2, 1)[..., None])
    return col


def tex_sign_banner(bg_rgb, accent_rgb, stripe_rgb, seed=120, w=256, h=64):
    col = np.zeros((h, w, 3), dtype=np.float32) + np.array(bg_rgb)
    y, x = np.mgrid[0:h, 0:w]
    border = (x < 4) | (x >= w - 4) | (y < 4) | (y >= h - 4)
    col[border] = accent_rgb
    col[(y >= 8) & (y < 12) & (x >= 10) & (x < w - 10)] = stripe_rgb
    col[(y >= h - 12) & (y < h - 8) & (x >= 10) & (x < w - 10)] = stripe_rgb
    # Stylized bold retro glyph blocks (Shibuya / Dreamcast signage)
    rng = C._rng(seed)
    cx = 22
    while cx < w - 26:
        gw = int(rng.integers(12, 22))
        col[(y >= 20) & (y < h - 20) & (x >= cx) & (x < cx + gw)] = accent_rgb
        if rng.random() < 0.6:
            col[(y >= 28) & (y < h - 28) & (x >= cx + 4) & (x < cx + gw - 4)] = bg_rgb
        cx += gw + 8
    return col


def tex_poster(sky_top, sky_bot, planet_rgb, ring=True, seed=140, w=128, h=192):
    y, x = np.mgrid[0:h, 0:w]
    t = (y / float(h))[..., None]
    col = np.array(sky_top) * (1.0 - t) + np.array(sky_bot) * t
    # Horizon bands (Hiroshi Nagai style)
    col[y > int(h * 0.72)] = np.array(sky_bot) * 0.45
    col[(y > int(h * 0.68)) & (y <= int(h * 0.72))] = (0.98, 0.88, 0.62)
    # Planet disc
    px, py, pr = w * 0.52, h * 0.38, w * 0.24
    r = np.hypot(x - px, y - py)
    col[r < pr] = planet_rgb
    if ring:
        rx = (x - px) * 0.92 + (y - py) * 0.38
        ry = -(x - px) * 0.38 + (y - py) * 0.92
        ring_mask = (np.abs(ry) < 5.5) & (np.abs(rx) > pr * 0.75) & (np.abs(rx) < pr * 1.85)
        col[ring_mask] = (0.96, 0.84, 0.55)
    # Border + bottom title bars
    border = (x < 5) | (x >= w - 5) | (y < 5) | (y >= h - 5)
    col[border] = (0.95, 0.92, 0.84)
    col[(y >= h - 30) & (y < h - 18) & (x >= 16) & (x < w - 16)] = (0.98, 0.94, 0.86)
    col[(y >= h - 14) & (y < h - 10) & (x >= 28) & (x < w - 28)] = (0.95, 0.65, 0.24)
    return np.clip(col, 0.0, 1.0)


def _load_sbs_graded(out_name: str, rel_path: str, tint=(1.0, 1.0, 1.0), sat=0.75, contrast=0.92, brightness=1.0, size=256, slat_grooves=False):
    """Load a real 2000s Screaming Brain Studios photo texture, downscale to PS2 256x256, and grade cleanly."""
    src_path = os.path.join(SBS_DIR, rel_path)
    src = bpy.data.images.load(src_path, check_existing=True)
    src.scale(size, size)
    px = np.empty(size * size * 4, dtype=np.float32)
    src.pixels.foreach_get(px)
    rgb = px.reshape((size, size, 4))[::-1, :, :3].copy()
    bpy.data.images.remove(src)
    # Desaturate gently (calm matte PS2/Dreamcast feel, no noisy harshness)
    luma = (rgb[..., 0] * 0.299 + rgb[..., 1] * 0.587 + rgb[..., 2] * 0.114)[..., None]
    rgb = luma + (rgb - luma) * sat
    # Soft contrast + brightness + palette tint
    rgb = ((rgb - 0.5) * contrast + 0.5) * brightness * np.array(tint, dtype=np.float32)
    if slat_grooves:
        u = np.arange(size)
        rgb = np.where(((u % 32) < 3)[None, :, None], rgb * 0.48, rgb)
        rgb = np.where(((u % 32) == 3)[None, :, None], rgb * 1.14, rgb)
    return _save_sp_tex(out_name, np.clip(rgb, 0.0, 1.0))


def setup_materials():
    C.make_materials()
    # Photorealistic Screaming Brain Studios (SBS) 256x256 PS2-graded textures!
    C.lit_mat("plaza_stone", _load_sbs_graded(
        "T_SP_PlazaStone",
        "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Tile/Photoreal_Tile_01-512x512.png",
        tint=(1.04, 0.98, 0.88), sat=0.55, contrast=0.82, brightness=1.12,
    ), 3.2, 0.86)
    C.lit_mat("pad_concrete", _load_sbs_graded(
        "T_SP_PadConcrete",
        "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_02-512x512.png",
        tint=(0.82, 0.86, 0.92), sat=0.35, contrast=0.95, brightness=0.85,
    ), 4.5, 0.88)
    C.lit_mat("tower_concrete", _load_sbs_graded(
        "T_SP_TowerConcrete",
        "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_05-512x512.png",
        tint=(1.02, 0.99, 0.93), sat=0.35, contrast=0.85, brightness=1.08,
    ), 3.5, 0.84)
    C.lit_mat("plaster", _load_sbs_graded(
        "T_SP_Plaster",
        "SBS - Tiny Texture Pack 2 - 256x256/256x256/Plaster/Plaster_02-256x256.png",
        tint=(1.06, 1.01, 0.92), sat=0.45, contrast=0.78, brightness=1.12,
    ), 2.8, 0.90)
    C.lit_mat("terracotta", _load_sbs_graded(
        "T_SP_Terracotta",
        "SBS - Photorealistic Texture Pack 2 - 256x256/256x256/Roof/Roof_03-256x256.png",
        tint=(1.18, 0.62, 0.38), sat=0.85, contrast=0.90, brightness=1.02,
    ), 2.2, 0.82)
    C.lit_mat("turf", _load_sbs_graded(
        "T_SP_Turf",
        "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Grass/Photoreal_Grass_02-512x512.png",
        tint=(0.76, 1.08, 0.72), sat=0.90, contrast=0.88, brightness=0.95,
    ), 2.5, 0.95)
    C.lit_mat("foliage", _load_sbs_graded(
        "T_SP_Foliage",
        "SBS - Photorealistic Texture Pack 3 - 256x256/256x256/Foliage/PTP-Foliage_02-256x256.png",
        tint=(0.78, 1.05, 0.74), sat=0.92, contrast=0.92, brightness=0.95,
    ), 1.8, 0.90)
    C.lit_mat("walnut", _load_sbs_graded(
        "T_SP_Walnut",
        "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Wood/Photoreal_Wood_03-512x512.png",
        tint=(0.95, 0.62, 0.38), sat=0.78, contrast=0.92, brightness=0.82,
    ), 1.6, 0.65)
    C.lit_mat("walnut_slats", _load_sbs_graded(
        "T_SP_WalnutSlats",
        "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Wood/Photoreal_Wood_03-512x512.png",
        tint=(1.02, 0.68, 0.42), sat=0.78, contrast=0.92, brightness=0.92, slat_grooves=True,
    ), 1.2, 0.75)
    C.lit_mat("hazard", _save_sp_tex("T_SP_Hazard", tex_hazard_amber()), 1.2, 0.75)
    C.lit_mat("awning_teal", _save_sp_tex("T_SP_AwningTeal", tex_awning()), 1.6, 0.85)
    C.lit_mat("awning_ochre", _save_sp_tex("T_SP_AwningOchre", tex_awning(c1=(0.76, 0.34, 0.14), c2=(0.94, 0.88, 0.74))), 1.6, 0.85)
    C.lit_mat("bark", _save_sp_tex("T_SP_Bark", C.tex_flat(64, (0.32, 0.21, 0.13), 116, 0.12)), 1.0, 0.92)
    # Emissive / semi-emissive water + signs + posters
    C.glow_mat("water", (1.0, 1.0, 1.0), 0.95, _save_sp_tex("T_SP_Water", tex_water()))
    C.glow_mat("sign_bar", (1.0, 1.0, 1.0), 1.8, _save_sp_tex("T_SP_SignBar", tex_sign_banner((0.10, 0.05, 0.04), (1.0, 0.68, 0.18), (0.95, 0.32, 0.16), 121)))
    C.glow_mat("sign_market", (1.0, 1.0, 1.0), 1.5, _save_sp_tex("T_SP_SignMarket", tex_sign_banner((0.05, 0.14, 0.16), (0.30, 0.92, 0.84), (1.0, 0.72, 0.20), 122)))
    C.glow_mat("sign_fuel", (1.0, 1.0, 1.0), 1.5, _save_sp_tex("T_SP_SignFuel", tex_sign_banner((0.14, 0.08, 0.03), (1.0, 0.62, 0.12), (0.95, 0.88, 0.70), 123)))
    C.glow_mat("sign_outfitter", (1.0, 1.0, 1.0), 1.5, _save_sp_tex("T_SP_SignOutfitter", tex_sign_banner((0.06, 0.10, 0.18), (0.42, 0.82, 1.0), (1.0, 0.58, 0.18), 124)))
    C.glow_mat("sign_recruit", (1.0, 1.0, 1.0), 1.5, _save_sp_tex("T_SP_SignRecruit", tex_sign_banner((0.06, 0.15, 0.10), (0.85, 0.72, 0.32), (0.32, 0.88, 0.62), 125)))
    C.glow_mat("sign_shipyard", (1.0, 1.0, 1.0), 1.5, _save_sp_tex("T_SP_SignShipyard", tex_sign_banner((0.12, 0.08, 0.14), (0.96, 0.76, 0.28), (0.35, 0.78, 0.96), 126)))
    C.glow_mat("sign_tram", (1.0, 1.0, 1.0), 1.6, _save_sp_tex("T_SP_SignTram", tex_sign_banner((0.04, 0.10, 0.18), (0.32, 0.92, 0.96), (1.0, 0.68, 0.18), 127)))
    C.glow_mat("beacon_red", (1.0, 0.22, 0.12), 3.2)
    C.glow_mat("poster_1", (1.0, 1.0, 1.0), 1.15, _save_sp_tex("T_SP_Poster1", tex_poster((0.10, 0.32, 0.68), (0.94, 0.52, 0.34), (0.92, 0.76, 0.42), True, 141)))
    C.glow_mat("poster_2", (1.0, 1.0, 1.0), 1.15, _save_sp_tex("T_SP_Poster2", tex_poster((0.08, 0.44, 0.54), (0.96, 0.74, 0.40), (0.34, 0.76, 0.62), False, 142)))
    C.glow_mat("poster_3", (1.0, 1.0, 1.0), 1.15, _save_sp_tex("T_SP_Poster3", tex_poster((0.18, 0.14, 0.44), (0.92, 0.38, 0.46), (0.86, 0.46, 0.24), True, 143)))
    # Warm up paper & cove glows slightly for sunlit outdoor readability
    C.glow_mat("paper", (1.0, 0.78, 0.46), 1.25)
    C.glow_mat("cove", (1.0, 0.74, 0.40), 1.8)
    # Tinted ATC glass (reuses "glass" key so v4_room_common.bake() skips it cleanly)
    g = C.MATS["glass"]
    bsdf = next(n for n in g.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.06, 0.22, 0.24, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.12
    bsdf.inputs["Alpha"].default_value = 0.45


# ------------------------------------------------------------------------------------------------ geometry helpers

def _oval_pts(rx, ry, n=64, a0=0.0, a1=2.0 * math.pi, cx=0.0, cy=0.0):
    return [(cx + rx * math.cos(a0 + (a1 - a0) * i / n), cy + ry * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n)]


def _circle_pts(cx, cy, r, n=32):
    return _oval_pts(r, r, n=n, cx=cx, cy=cy)


def _add_prism(name, poly2d, z0, z1, mat_key, role="lit", subdiv_z=1, bevel=0.0):
    bm = bmesh.new()
    n = len(poly2d)
    # Optional vertical subdivisions so Cycles vertex-color lighting gradients smoothly on walls
    layers = []
    for k in range(subdiv_z + 1):
        zz = z0 + (z1 - z0) * (k / float(subdiv_z))
        layers.append([bm.verts.new((x, y, zz)) for x, y in poly2d])
    bm.faces.new(layers[0][::-1])
    bm.faces.new(layers[-1])
    for k in range(subdiv_z):
        a, b = layers[k], layers[k + 1]
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _chamfer(bm, bevel)
    return _register(C.to_object(bm, name, mat_key, role=role), role)


def _register(ob, role):
    if role == "lit":
        LIT_PARTS.append(ob)
    elif role == "glow":
        GLOW_PARTS.append(ob)
    elif role == "glass":
        GLASS_PARTS.append(ob)
    return ob


def _chamfer(bm, width, min_angle_deg=30.0):
    """PS2 one-segment chamfer on real corners only (skips the flat lighting loops and facet seams of curves)."""
    if width <= 0.0:
        return
    lim = math.radians(min_angle_deg)
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > lim]
    if edges:
        bmesh.ops.bevel(bm, geom=edges, offset=width, segments=1, affect="EDGES", profile=0.5, clamp_overlap=True)


def _add_annulus(name, rx_in, ry_in, rx_out, ry_out, z0, z1, mat_key, segs=32, cx=0.0, cy=0.0, role="lit", bevel=0.0, subdiv_z=1):
    """Closed ring (curb, skirt, hazard band): a rectangular section swept all the way round, one manifold shell.
    A full-circle arc ribbon would put both ends of one polygon on the same spot (open + non-manifold edges)."""
    prof = [(0.0, z0), (1.0, z0)]
    prof += [(1.0, z0 + (z1 - z0) * k / subdiv_z) for k in range(1, subdiv_z)]
    prof += [(1.0, z1), (0.0, z1)]
    prof += [(0.0, z1 - (z1 - z0) * k / subdiv_z) for k in range(1, subdiv_z)]
    bm = bmesh.new()
    rings = []
    for i in range(segs):
        a = 2.0 * math.pi * i / segs
        ca, sa = math.cos(a), math.sin(a)
        ring = []
        for t, z in prof:
            rx = rx_in + (rx_out - rx_in) * t
            ry = ry_in + (ry_out - ry_in) * t
            ring.append(bm.verts.new((cx + rx * ca, cy + ry * sa, z)))
        rings.append(ring)
    m = len(prof)
    for i in range(segs):
        a, b = rings[i], rings[(i + 1) % segs]
        for k in range(m):
            q = (k + 1) % m
            bm.faces.new((a[k], a[q], b[q], b[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    _chamfer(bm, bevel)
    return _register(C.to_object(bm, name, mat_key, role=role), role)


def _recess(ob, cx, cy, yaw, front_y, openings, depth=0.14, glow=None, glow_name=None):
    """Sink rectangular openings into the local -Y face of a part, then seat a glow card in each.

    Replaces "emissive quad floating 2-8 cm in front of a box" (z-fights or leaves a crack) with a real bezel:
    the lip catches light, the card sits half way into the recess with its edges on the recess walls
    (clear of both the lip and the floor planes, so neither can flicker against it). Keep depth >= 0.14 m:
    the card then sits 7 cm from each plane, outside the QA coplanar tolerance for a 116 m asset (58 mm).
    openings: (x0, x1, z0, z1) in the part's local x (along yaw) and world z.
    front_y: local y of the front face (e.g. -depth_of_box / 2)."""
    c, s = math.cos(yaw), math.sin(yaw)
    ex = Vector((c, s, 0.0))
    ey = Vector((-s, c, 0.0))
    org = Vector((cx, cy, 0.0))
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    for x0, x1, z0, z1 in openings:
        for xx in (x0, x1):
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=org + ex * xx, plane_no=ex)
        for zz in (z0, z1):
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=Vector((0, 0, zz)), plane_no=Vector((0, 0, 1)))
    bm.faces.ensure_lookup_table()
    cards = []
    for x0, x1, z0, z1 in openings:
        sel = []
        for f in bm.faces:
            if f.normal.dot(-ey) < 0.99:
                continue
            p = f.calc_center_median()
            lx, ly = (p - org).dot(ex), (p - org).dot(ey)
            if abs(ly - front_y) < 0.01 and x0 < lx < x1 and z0 < p.z < z1:
                sel.append(f)
        if not sel:
            raise RuntimeError(f"_recess({ob.name}): no front faces inside opening {(x0, x1, z0, z1)}")
        bmesh.ops.inset_region(bm, faces=sel, thickness=0.0, depth=-depth, use_even_offset=True)
        if glow:
            y = front_y + depth * 0.5
            pts = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
            cards.append([org + ex * px + ey * y + Vector((0, 0, pz)) for px, pz in pts])
    bm.to_mesh(me)
    bm.free()
    for k, quad in enumerate(cards):
        bmq = bmesh.new()
        f = bmq.faces.new([bmq.verts.new(p) for p in quad])
        uv = bmq.loops.layers.uv.new("UVMap")
        for lp, u in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
            lp[uv].uv = u
        nm = glow_name if len(cards) == 1 else f"{glow_name}_{k}"
        q = C.to_object(bmq, nm, glow, role="glow")
        q["v4uvfixed"] = True
        GLOW_PARTS.append(q)
    return ob


def _add_loft(name, rings, mat_key, role="lit", cap_start=True, cap_end=True):
    """Build a continuous lofted mesh from rings: list of [(x, y, z), ...] with identical ring length."""
    bm = bmesh.new()
    vrings = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(vrings[0])
    for r in range(len(vrings) - 1):
        a, b = vrings[r], vrings[r + 1]
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if cap_start:
        bm.faces.new(vrings[0][::-1])
    if cap_end:
        bm.faces.new(vrings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _register(C.to_object(bm, name, mat_key, role=role), role)


def _add_arc_ribbon(name, rx_in, ry_in, rx_out, ry_out, a0, a1, z0, z1, mat_key, segs=24, cx=0.0, cy=0.0, role="lit", bevel=0.0, subdiv_z=1):
    """Curved wall/canal/walkway ribbon following an ellipse arc from a0 to a1."""
    if abs(abs(a1 - a0) - 2.0 * math.pi) < 1e-6:
        return _add_annulus(name, rx_in, ry_in, rx_out, ry_out, z0, z1, mat_key, segs=segs, cx=cx, cy=cy, role=role, bevel=bevel, subdiv_z=subdiv_z)
    outer = [(cx + rx_out * math.cos(a0 + (a1 - a0) * i / segs), cy + ry_out * math.sin(a0 + (a1 - a0) * i / segs)) for i in range(segs + 1)]
    inner = [(cx + rx_in * math.cos(a0 + (a1 - a0) * i / segs), cy + ry_in * math.sin(a0 + (a1 - a0) * i / segs)) for i in range(segs, -1, -1)]
    poly = outer + inner
    return _add_prism(name, poly, z0, z1, mat_key, role=role, subdiv_z=subdiv_z, bevel=bevel)


def _add_grid_disc(name, cx, cy, r, z0, z1, mat_key, rings=5, segs=40):
    """Subdivided circular pad so Cycles vertex lighting samples evenly across the whole surface."""
    bm = bmesh.new()
    center_top = bm.verts.new((cx, cy, z1))
    center_bot = bm.verts.new((cx, cy, z0))
    top_rings = []
    for k in range(1, rings + 1):
        frac = k / float(rings)
        ring = [bm.verts.new((cx + r * frac * math.cos(2.0 * math.pi * i / segs), cy + r * frac * math.sin(2.0 * math.pi * i / segs), z1)) for i in range(segs)]
        top_rings.append(ring)
    bot_outer = [bm.verts.new((cx + r * math.cos(2.0 * math.pi * i / segs), cy + r * math.sin(2.0 * math.pi * i / segs), z0)) for i in range(segs)]
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((center_top, top_rings[0][i], top_rings[0][j]))
    for r_idx in range(rings - 1):
        a, b = top_rings[r_idx], top_rings[r_idx + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((a[i], b[i], b[j], a[j]))
    outer = top_rings[-1]
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((bot_outer[i], bot_outer[j], outer[j], outer[i]))
        bm.faces.new((center_bot, bot_outer[j], bot_outer[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = C.to_object(bm, name, mat_key, role="lit")
    LIT_PARTS.append(ob)
    return ob


def _add_grid_oval(name, rx, ry, z0, z1, mat_key, rings=6, segs=48):
    """Subdivided oval terrace deck so vertex-color lighting has rich smooth shadows across the plaza."""
    bm = bmesh.new()
    center_top = bm.verts.new((0.0, 0.0, z1))
    center_bot = bm.verts.new((0.0, 0.0, z0))
    top_rings = []
    for k in range(1, rings + 1):
        frac = k / float(rings)
        ring = [bm.verts.new((rx * frac * math.cos(2.0 * math.pi * i / segs), ry * frac * math.sin(2.0 * math.pi * i / segs), z1)) for i in range(segs)]
        top_rings.append(ring)
    bot_outer = [bm.verts.new((rx * math.cos(2.0 * math.pi * i / segs), ry * math.sin(2.0 * math.pi * i / segs), z0)) for i in range(segs)]
    # Top disc
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((center_top, top_rings[0][i], top_rings[0][j]))
    for r in range(rings - 1):
        a, b = top_rings[r], top_rings[r + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((a[i], b[i], b[j], a[j]))
    # Rim & bottom
    outer = top_rings[-1]
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((bot_outer[i], bot_outer[j], outer[j], outer[i]))
        bm.faces.new((center_bot, bot_outer[j], bot_outer[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = C.to_object(bm, name, mat_key, role="lit")
    LIT_PARTS.append(ob)
    return ob


def _add_box_local(name, cx, cy, z0, sx, sy, sz, yaw, mat_key, role="lit", bevel=0.0, subdiv_z=1):
    c, s = math.cos(yaw), math.sin(yaw)
    hx, hy = sx * 0.5, sy * 0.5
    pts = [(-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy)]
    wpts = [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]
    if bevel <= 0.0 and role == "lit" and min(sx, sy, sz) >= 0.1:
        # No raw boxes: every lit block gets the light-catching chamfer unless it's a thin trim strip.
        bevel = min(0.025, 0.15 * min(sx, sy, sz))
    return _add_prism(name, wpts, z0, z0 + sz, mat_key, role=role, subdiv_z=subdiv_z, bevel=bevel)


def _add_quad_sign(name, cx, cy, z0, width, height, yaw, mat_key):
    """Single-sided emissive sign/poster quad with 0..1 UVs facing local -Y (rotated by yaw)."""
    c, s = math.cos(yaw), math.sin(yaw)
    hw = width * 0.5
    corners = [(-hw, 0.0, z0), (hw, 0.0, z0), (hw, 0.0, z0 + height), (-hw, 0.0, z0 + height)]
    wpts = [(cx + x * c - y * s, cy + x * s + y * c, z) for x, y, z in corners]
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in wpts]
    f = bm.faces.new(vs)
    uv = bm.loops.layers.uv.new("UVMap")
    uvs = [(0, 0), (1, 0), (1, 1), (0, 1)]
    for lp, u in zip(f.loops, uvs):
        lp[uv].uv = u
    ob = C.to_object(bm, name, mat_key, role="glow")
    ob["v4uvfixed"] = True
    GLOW_PARTS.append(ob)
    return ob


def _add_tree(name, x, y, scale=1.0, seed=0):
    """Stylized Dreamcast / Hiroshi Nagai layered canopy tree seated into the ground."""
    rng = C._rng(seed + 500)
    h_trunk = (2.1 + 0.5 * rng.random()) * scale
    r_base = 0.24 * scale
    r_top = 0.14 * scale
    segs = 8
    rings = [
        [(x + r_base * math.cos(2 * math.pi * i / segs), y + r_base * math.sin(2 * math.pi * i / segs), -0.15) for i in range(segs)],
        [(x + r_base * 0.78 * math.cos(2 * math.pi * i / segs), y + r_base * 0.78 * math.sin(2 * math.pi * i / segs), h_trunk * 0.5) for i in range(segs)],
        [(x + r_top * math.cos(2 * math.pi * i / segs), y + r_top * math.sin(2 * math.pi * i / segs), h_trunk + 0.4 * scale) for i in range(segs)],
    ]
    _add_loft(f"{name}_Trunk", rings, "bark")
    # 3-tier pillowed foliage crown (lathed profile, not a raw sphere)
    for tier, (z_off, rad, ht) in enumerate(((0.0, 1.75, 1.35), (0.85, 1.35, 1.15), (1.55, 0.80, 0.80))):
        r0 = rad * scale
        z0 = h_trunk + z_off * scale
        zh = ht * scale
        prof = [(r0 * 0.45, z0), (r0, z0 + zh * 0.35), (r0 * 0.92, z0 + zh * 0.70), (r0 * 0.28, z0 + zh)]
        crings = []
        cseg = 10
        for rr, zz in prof:
            crings.append([(x + rr * math.cos(2 * math.pi * i / cseg), y + rr * math.sin(2 * math.pi * i / cseg), zz) for i in range(cseg)])
        _add_loft(f"{name}_Crown_{tier}", crings, "foliage")


def _add_bollard_lamp(name, x, y, z0=0.0):
    """Warm Dreamcast pathway bollard lantern."""
    segs = 8
    rings = [
        [(x + 0.18 * math.cos(2 * math.pi * i / segs), y + 0.18 * math.sin(2 * math.pi * i / segs), z0 - 0.05) for i in range(segs)],
        [(x + 0.12 * math.cos(2 * math.pi * i / segs), y + 0.12 * math.sin(2 * math.pi * i / segs), z0 + 0.85) for i in range(segs)],
        [(x + 0.20 * math.cos(2 * math.pi * i / segs), y + 0.20 * math.sin(2 * math.pi * i / segs), z0 + 1.18) for i in range(segs)],
        [(x + 0.14 * math.cos(2 * math.pi * i / segs), y + 0.14 * math.sin(2 * math.pi * i / segs), z0 + 1.28) for i in range(segs)],
    ]
    _add_loft(f"{name}_Post", rings, "lacquer")
    _add_prism(f"{name}_Glow", _circle_pts(x, y, 0.14, 8), z0 + 0.86, z0 + 1.15, "glow_lantern", role="glow")


def _add_collider_box(name, cx, cy, z0, sx, sy, sz, yaw=0.0):
    c, s = math.cos(yaw), math.sin(yaw)
    hx, hy = sx * 0.5, sy * 0.5
    pts = [(-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy)]
    wpts = [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]
    bm = bmesh.new()
    bot = [bm.verts.new((x, y, z0)) for x, y in wpts]
    top = [bm.verts.new((x, y, z0 + sz)) for x, y in wpts]
    bm.faces.new(bot[::-1])
    bm.faces.new(top)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    C.to_object(bm, name + "-colonly", "plaster", role="col")


# ------------------------------------------------------------------------------------------------ sections

def build_terrace_and_water():
    """Oval stone terrace, circular landing pad, central fountain plaza, green planters, southern water canal."""
    # Main oval deck slab (thick structural base so underside is solid from flying ships!)
    _add_grid_oval("Plaza_Deck", RX, RY, -2.4, 0.0, "plaza_stone", rings=8, segs=64)
    # Stepped outer terracotta trim skirt around the oval
    _add_arc_ribbon("Plaza_OuterSkirt", RX - 0.5, RY - 0.5, RX + 0.65, RY + 0.65, 0.0, 2.0 * math.pi, -2.6, 0.35, "terracotta", segs=64)

    # Circular Landing Pad (West side, subdivided concentric rings for even daylight baking)
    _add_grid_disc("Pad_Surface", PAD_CX, PAD_CY, PAD_R, -0.02, 0.08, "pad_concrete", rings=6, segs=40)
    # Outer hazard warning ring around landing pad
    _add_arc_ribbon("Pad_HazardRing", PAD_R - 0.75, PAD_R - 0.75, PAD_R + 0.25, PAD_R + 0.25, 0.0, 2.0 * math.pi, -0.03, 0.12, "hazard", segs=40, cx=PAD_CX, cy=PAD_CY)
    # Recessed blast curb around western/southern edge of pad (leaves north Fuel/Repair & east walkway completely open!)
    _add_arc_ribbon("Pad_BlastWall", PAD_R + 0.2, PAD_R + 0.2, PAD_R + 1.05, PAD_R + 1.05, math.radians(102), math.radians(312), 0.0, 1.35, "tower_concrete", segs=28, cx=PAD_CX, cy=PAD_CY, bevel=0.08, subdiv_z=2)
    # Pad perimeter guide beacons (8 glowing amber markers)
    for k in range(8):
        ang = k * math.pi / 4.0
        bx = PAD_CX + (PAD_R - 0.35) * math.cos(ang)
        by = PAD_CY + (PAD_R - 0.35) * math.sin(ang)
        _add_prism(f"Pad_Marker_{k}", _circle_pts(bx, by, 0.28, 8), 0.06, 0.20, "glow_amber", role="glow")

    # Central Fountain Plaza (Center)
    _add_arc_ribbon("Fountain_CurbOuter", FOUNT_R - 0.45, FOUNT_R - 0.45, FOUNT_R + 0.15, FOUNT_R + 0.15, 0.0, 2.0 * math.pi, -0.05, 0.58, "plaster", segs=32, cx=FOUNT_CX, cy=FOUNT_CY, bevel=0.05)
    _add_prism("Fountain_Water", _circle_pts(FOUNT_CX, FOUNT_CY, FOUNT_R - 0.35, 32), 0.12, 0.42, "glow_water", role="glow")
    # Center brass + stone fountain spire
    sp_rings = [
        [(FOUNT_CX + 0.95 * math.cos(2 * math.pi * i / 12), FOUNT_CY + 0.95 * math.sin(2 * math.pi * i / 12), 0.10) for i in range(12)],
        [(FOUNT_CX + 0.65 * math.cos(2 * math.pi * i / 12), FOUNT_CY + 0.65 * math.sin(2 * math.pi * i / 12), 1.15) for i in range(12)],
        [(FOUNT_CX + 1.15 * math.cos(2 * math.pi * i / 12), FOUNT_CY + 1.15 * math.sin(2 * math.pi * i / 12), 1.45) for i in range(12)],
        [(FOUNT_CX + 0.35 * math.cos(2 * math.pi * i / 12), FOUNT_CY + 0.35 * math.sin(2 * math.pi * i / 12), 2.35) for i in range(12)],
    ]
    _add_loft("Fountain_Spire", sp_rings, "brass")
    _add_prism("Fountain_JetGlow", _circle_pts(FOUNT_CX, FOUNT_CY, 0.24, 10), 2.25, 2.75, "glow_teal", role="glow")
    _add_collider_box("Col_Fountain", FOUNT_CX, FOUNT_CY, 0.0, FOUNT_R * 1.85, FOUNT_R * 1.85, 2.5)

    # Southern Curved Water Feature with rounded semicircular end-caps + stepped green hedge wall
    a_start, a_end = math.radians(-120), math.radians(-24)
    # Inner & outer radii of the canal water and curbs
    rx_w_in, ry_w_in = RX - 7.5, RY - 6.1
    rx_w_out, ry_w_out = RX - 2.3, RY - 1.9
    # Stone canal coping (inner walkway edge & outer rim)
    _add_arc_ribbon("Canal_InnerCurb", RX - 8.2, RY - 6.8, rx_w_in, ry_w_in, a_start, a_end, -0.05, 0.48, "plaster", segs=36, bevel=0.05)
    _add_arc_ribbon("Canal_OuterCurb", rx_w_out, ry_w_out, RX - 0.3, RY - 0.2, a_start, a_end, -0.05, 0.92, "plaster", segs=36, bevel=0.05, subdiv_z=2)
    _add_arc_ribbon("Canal_Water", rx_w_in - 0.1, ry_w_in - 0.1, rx_w_out + 0.1, ry_w_out + 0.1, a_start, a_end, -0.04, 0.28, "glow_water", segs=36, role="glow")
    # Rounded semicircular caps at both ends of the water canal (cleanly terminates water & curb!)
    for tag, ang, sign in (("W", a_start, -1.0), ("E", a_end, 1.0)):
        mx = 0.5 * (rx_w_in + rx_w_out) * math.cos(ang)
        my = 0.5 * (ry_w_in + ry_w_out) * math.sin(ang)
        # Half-width of water channel at this angle
        p_in = Vector((rx_w_in * math.cos(ang), ry_w_in * math.sin(ang)))
        p_out = Vector((rx_w_out * math.cos(ang), ry_w_out * math.sin(ang)))
        r_cap = (p_out - p_in).length * 0.5
        _add_prism(f"Canal_WaterCap_{tag}", _circle_pts(mx, my, r_cap + 0.08, 18), -0.04, 0.28, "glow_water", role="glow")
        _add_arc_ribbon(f"Canal_CurbCap_{tag}", r_cap - 0.05, r_cap - 0.05, r_cap + 0.72, r_cap + 0.72, 0.0, 2.0 * math.pi, -0.05, 0.48, "plaster", segs=20, cx=mx, cy=my, bevel=0.04)

    # Lush Changi-style stepped green hedge wall along the outer rim of the water feature (contains plaza while keeping O'Neill sky open!)
    _add_arc_ribbon("Canal_GreenWallBase", RX - 2.1, RY - 1.7, RX - 0.65, RY - 0.55, a_start, a_end, 0.85, 1.55, "foliage", segs=36, bevel=0.14, subdiv_z=2)
    _add_arc_ribbon("Canal_GreenWallTop", RX - 1.8, RY - 1.45, RX - 0.95, RY - 0.80, a_start, a_end, 1.48, 1.88, "foliage", segs=36, bevel=0.12)
    # Warm brass accent rail along inner edge of the green wall
    _add_arc_ribbon("Canal_BrassRail", RX - 2.35, RY - 1.95, RX - 2.04, RY - 1.64, a_start, a_end, 1.05, 1.18, "brass", segs=36)

    # Seal the southwest wedge between Pad_BlastWall and the west end of the water canal (eliminates any player stuck-hazard!)
    _add_box_local("SW_WedgeSeal_Wall", -17.6, -13.4, -0.05, 6.2, 4.6, 1.38, math.radians(-30), "plaster", bevel=0.06, subdiv_z=2)
    _add_box_local("SW_WedgeSeal_Hedge", -17.6, -13.4, 1.32, 5.4, 3.8, 0.62, math.radians(-30), "foliage", bevel=0.12)
    _add_collider_box("Col_SW_WedgeSeal", -17.6, -13.4, 0.0, 6.6, 5.0, 2.4, yaw=math.radians(-30))

    # Green lawn / planter islands flanking the curved walkways (trees are spawned per-station in Godot via tree_slots!)
    turf_spots = [
        (-13.2, 6.2, 3.8, 2.2, 0.22),
        (-6.2, -5.2, 4.4, 2.2, -0.18),
        (12.2, -4.6, 4.4, 2.2, 0.16),
        (16.5, 4.8, 3.8, 2.2, -0.25),
        (-13.6, -11.0, 3.8, 2.0, -0.35),
        (-2.5, -13.0, 3.4, 2.0, -0.05),
        (10.5, -12.6, 3.4, 2.0, 0.08),
        (21.0, -9.4, 3.8, 2.0, 0.32),
        (26.8, -6.2, 3.2, 2.0, 0.45),
    ]
    for idx, (tx, ty, sx, sy, yaw) in enumerate(turf_spots):
        _add_box_local(f"Planter_Curb_{idx}", tx, ty, -0.05, sx + 0.5, sy + 0.5, 0.34, yaw, "plaster", bevel=0.05)
        _add_box_local(f"Planter_Turf_{idx}", tx, ty, 0.22, sx, sy, 0.16, yaw, "turf")

    # Warm pathway bollard lamps along the main promenade & fountain ring
    lamp_coords = [
        (-11.5, -2.8), (-6.8, -1.8), (-3.2, 4.8), (8.2, 4.8),
        (11.0, -1.5), (18.5, -1.8), (24.0, -2.5),
        (-18.0, 7.2), (-10.0, 9.5), (14.5, 8.8),
    ]
    for idx, (lx, ly) in enumerate(lamp_coords):
        _add_bollard_lamp(f"Lamp_{idx}", lx, ly, 0.0)

    # Walkable floor collider + curved south canal boundary colliders
    _add_collider_box("Col_MainFloor", 0.0, 0.0, -1.0, RX * 2.0, RY * 2.0, 1.0)
    for k in range(10):
        a = a_start + (a_end - a_start) * (k + 0.5) / 10.0
        cx = (RX - 7.4) * math.cos(a)
        cy = (RY - 6.0) * math.sin(a)
        _add_collider_box(f"Col_SouthCanal_{k}", cx, cy, 0.0, 6.2, 1.0, 2.2, yaw=a + math.pi * 0.5)


def _oval_arc_pose(deg: float, inset: float = 2.4):
    """Exact (x, y, yaw) on the northern oval arc so stalls sit 100% flush with the curved back wall facing inward."""
    a = math.radians(deg)
    rx = RX - inset
    ry = RY - inset * 0.85
    x = rx * math.cos(a)
    y = ry * math.sin(a)
    # Tangent pointing left->right (+X along north arc)
    tx = rx * math.sin(a)
    ty = -ry * math.cos(a)
    yaw = math.atan2(ty, tx)
    return x, y, yaw


def build_back_arcade_and_shops():
    """Continuous curved back colonnade with 5 flush open-air stalls + tall 2-story Quark's BBS/Bar + East Tram Station."""
    # Continuous curved structural back wall hugging the northern oval rim (subdiv_z=3 for smooth daylight bake)
    _add_arc_ribbon(
        "Arcade_BackWall",
        RX - 2.2, RY - 1.8, RX - 0.4, RY - 0.3,
        math.radians(10), math.radians(150),
        0.0, 5.4, "plaster", segs=44, bevel=0.05, subdiv_z=3,
    )
    # Curved terracotta roof cornice capping the colonnade
    _add_arc_ribbon(
        "Arcade_Cornice",
        RX - 3.6, RY - 3.0, RX + 0.2, RY + 0.2,
        math.radians(10), math.radians(150),
        5.15, 5.75, "terracotta", segs=44, bevel=0.08,
    )

    def _build_open_stall(name, deg, w, d, h, awning_mat, sign_mat, counter_accent="teal"):
        """One cohesive open-air arcade booth seated flush against the curved oval back wall."""
        cx, cy, yaw = _oval_arc_pose(deg, inset=2.3)
        # Side piers + back wall (subdiv_z=3 so warm under-canopy light gradients smoothly)
        _add_box_local(f"{name}_Back", cx, cy, 0.0, w, 0.55, h, yaw, "walnut_slats", subdiv_z=3)
        c, s = math.cos(yaw), math.sin(yaw)
        # Piers: outer face 8 cm proud of the back box ends (no coplanar sides) and 40 cm deep into the arcade wall
        for side, sx in (("L", -w * 0.5 + 0.23), ("R", w * 0.5 - 0.23)):
            px = cx + sx * c - (-d * 0.45 + 0.2) * s
            py = cy + sx * s + (-d * 0.45 + 0.2) * c
            _add_box_local(f"{name}_Pier_{side}", px, py, 0.0, 0.62, d * 0.9 + 0.4, h, yaw, "plaster", bevel=0.05, subdiv_z=3)
        # Canopy roof overhanging toward local -Y (facing plaza)
        rx = cx - (-d * 0.55) * s
        ry = cy + (-d * 0.55) * c
        _add_box_local(f"{name}_Roof", rx, ry, h - 0.15, w + 0.8, d * 1.25, 0.42, yaw, awning_mat, bevel=0.06)
        # Service counter facing plaza
        kx = cx - (-d * 0.72) * s
        ky = cy + (-d * 0.72) * c
        _add_box_local(f"{name}_Counter", kx, ky, 0.0, w * 0.68, 0.95, 1.08, yaw, "walnut", bevel=0.04, subdiv_z=2)
        _add_box_local(f"{name}_CounterTop", kx, ky, 1.02, w * 0.72, 1.05, 0.08, yaw, "brass")
        # Glowing console screen on counter
        scx = cx - (-d * 0.68) * s
        scy = cy + (-d * 0.68) * c
        tb = _add_box_local(f"{name}_TermBase", scx, scy, 1.08, 1.1, 0.35, 0.58, yaw, "trim")
        _recess(tb, scx, scy, yaw, -0.175, [(-0.46, 0.46, 1.14, 1.60)], depth=0.14,
                glow="glow_screen" if counter_accent == "teal" else "glow_screen2", glow_name=f"{name}_Screen")
        # Glowing fascia sign above awning
        fx = cx - (-d * 1.16) * s
        fy = cy + (-d * 1.16) * c
        sb = _add_box_local(f"{name}_SignBox", fx, fy, h + 0.15, w * 0.78, 0.24, 1.05, yaw, "lacquer", bevel=0.03)
        _recess(sb, fx, fy, yaw, -0.12, [(-w * 0.36, w * 0.36, h + 0.23, h + 1.11)], depth=0.14, glow=sign_mat, glow_name=f"{name}_SignFace")
        # Warm under-canopy lights (two spread lights so the walnut back wall glows warmly!)
        for sx in (-w * 0.22, w * 0.22):
            lx = cx + sx * c - (-d * 0.38) * s
            ly = cy + sx * s + (-d * 0.38) * c
            C.add_light("POINT", (lx, ly, h - 1.15), 240.0, (1.0, 0.84, 0.58), size=1.1)
        _add_collider_box(f"Col_{name}", cx - (-d * 0.35) * s, cy + (-d * 0.35) * c, 0.0, w, d * 0.85, h, yaw=yaw)
        return cx, cy, yaw

    # 1. Fuel / Repair (northwest arc, right above landing pad, flush with back wall!)
    _build_open_stall("FuelRepair", 132.0, 7.6, 3.6, 4.4, "awning_ochre", "glow_sign_fuel", "amber")
    # Cylindrical fuel tanks tucked beside Fuel/Repair
    for idx, (tx, ty) in enumerate(((-28.8, 10.6), (-27.6, 11.8))):
        t_rings = [
            [(tx + 0.62 * math.cos(2 * math.pi * i / 12), ty + 0.62 * math.sin(2 * math.pi * i / 12), 0.0) for i in range(12)],
            [(tx + 0.62 * math.cos(2 * math.pi * i / 12), ty + 0.62 * math.sin(2 * math.pi * i / 12), 2.75) for i in range(12)],
            [(tx + 0.36 * math.cos(2 * math.pi * i / 12), ty + 0.36 * math.sin(2 * math.pi * i / 12), 3.15) for i in range(12)],
        ]
        _add_loft(f"FuelTank_{idx}", t_rings, "terracotta")
        _add_prism(f"FuelTank_Band_{idx}", _circle_pts(tx, ty, 0.66, 12), 1.25, 1.55, "hazard")

    # 2. Ship Outfitter (flush along northwest curve)
    _build_open_stall("Outfitter", 115.0, 7.4, 3.8, 4.6, "awning_teal", "glow_sign_outfitter", "teal")

    # 3. Market + Travel Poster Wall (flush along north-northwest curve)
    _build_open_stall("Market", 99.0, 8.0, 3.9, 4.8, "awning_ochre", "glow_sign_market", "teal")
    # 3 Backlit Travel Posters flanking Market & Recruitment (aligned cleanly with oval arc!)
    for idx, (deg, pmat) in enumerate((
        (107.0, "glow_poster_1"),
        (90.5, "glow_poster_2"),
        (68.0, "glow_poster_3"),
    )):
        px, py, yaw = _oval_arc_pose(deg, inset=4.8)
        c, s = math.cos(yaw), math.sin(yaw)
        pf = _add_box_local(f"PosterFrame_{idx}", px, py, 0.0, 1.85, 0.32, 3.05, yaw, "lacquer", bevel=0.03)
        _recess(pf, px, py, yaw, -0.16, [(-0.79, 0.79, 0.42, 2.77)], depth=0.14, glow=pmat, glow_name=f"PosterArt_{idx}")

    # 4. BBS / BAR — TALL 2-STORY "QUARK'S" CENTERPIECE (dead center behind the fountain!)
    bx, by = 4.6, 15.6
    bw, bd = 11.4, 7.6
    # Cozy warm carpeted floor inside the recessed bar alcove
    _add_box_local("Quarks_Floor", bx, by - 0.6, 0.0, bw - 0.6, bd - 0.6, 0.06, 0.0, "carpet")
    # Back & side walnut-slat + plaster walls (subdiv_z=4 for warm glowing interior gradient!)
    bw_wall = _add_box_local("Quarks_BackWall", bx, by + bd * 0.45, 0.0, bw, 0.7, 9.2, 0.0, "walnut_slats", subdiv_z=4)
    # Lit bottle niche sunk into the back wall behind the bar (was a card floating 32 cm in front of it)
    _recess(bw_wall, bx, by + bd * 0.45, 0.0, -0.35, [(-3.8, 1.4, 1.35, 3.45)], depth=0.14, glow="glow_amber", glow_name="Quarks_BottleGlow")
    for side, sx in (("L", -bw * 0.5 + 0.45), ("R", bw * 0.5 - 0.45)):
        _add_box_local(f"Quarks_SideWall_{side}", bx + sx, by, 0.0, 0.9, bd, 9.2, 0.0, "plaster", bevel=0.06, subdiv_z=4)
        # Fluted walnut-and-brass front columns framing the wide Quark's entrance
        _add_box_local(f"Quarks_Col_{side}", bx + sx * 0.88, by - bd * 0.46, 0.0, 0.95, 0.95, 9.0, 0.0, "walnut", bevel=0.08, subdiv_z=4)
        # Brass capital under the mezzanine soffit (was buried inside the slab)
        _add_box_local(f"Quarks_ColRing_{side}", bx + sx * 0.88, by - bd * 0.46, 4.05, 1.15, 1.15, 0.35, 0.0, "brass")
    # Second-floor overhanging Quark's mezzanine balcony + curved fascia!
    _add_box_local("Quarks_MezzSlab", bx, by - 0.4, 4.35, bw + 1.4, bd + 1.2, 0.52, 0.0, "walnut", bevel=0.06)
    _add_box_local("Quarks_MezzBrassTrim", bx, by - bd * 0.5 - 0.92, 4.50, bw + 1.5, 0.18, 0.22, 0.0, "brass")
    # Mezzanine railing & warm shoji/amber clerestory windows on the 2nd story
    _add_box_local("Quarks_MezzRail", bx, by - bd * 0.5 - 0.82, 5.45, bw - 0.4, 0.14, 0.14, 0.0, "brass")
    # Balusters only where the marquee doesn't cover the rail
    for k, bxo in enumerate((-5.3, -4.6, -3.9, 3.9, 4.6, 5.3)):
        _add_box_local(f"Quarks_Baluster_{k}", bx + bxo, by - bd * 0.5 - 0.82, 4.82, 0.10, 0.10, 0.68, 0.0, "lacquer")
    # 2nd-story facade wall between the side walls, seated in the slab and the roof (the windows used to float in air)
    fy_up = by - bd * 0.34
    _add_box_local("Quarks_UpperFacade", bx, fy_up, 4.80, 10.8, 0.35, 4.15, 0.0, "plaster", bevel=0.04, subdiv_z=3)
    # Okura/Quark's gallery windows: walnut frames proud of the facade, four kumiko panes sunk into each
    for k in (-3.2, 0.0, 3.2):
        fr_y = fy_up - 0.175 - 0.12 + 0.20
        fr = _add_box_local(f"Quarks_UpFrame_{k:+.1f}", bx + k, fr_y, 5.2, 2.55, 0.40, 2.9, 0.0, "walnut", bevel=0.03)
        panes = [(x0, x1, z0, z1) for x0, x1 in ((-1.10, -0.05), (0.05, 1.10)) for z0, z1 in ((5.38, 6.58), (6.68, 7.88))]
        _recess(fr, bx + k, fr_y, 0.0, -0.20, panes, depth=0.14, glow="glow_paper", glow_name=f"Quarks_UpGlow_{k:+.1f}")
    # Stepped dramatic Dreamcast crown roof (tallest silhouette on the plaza: ~10.2 m!)
    _add_box_local("Quarks_RoofMain", bx, by - 0.3, 8.85, bw + 2.2, bd + 2.2, 0.75, 0.0, "terracotta", bevel=0.10)
    _add_box_local("Quarks_RoofCrown", bx, by - 0.2, 9.55, bw * 0.74, bd * 0.72, 0.85, 0.0, "walnut", bevel=0.08)
    _add_box_local("Quarks_CoveGlow", bx, by - bd * 0.5 - 0.65, 8.68, bw + 1.2, 0.24, 0.18, 0.0, "glow_cove", role="glow")
    # Giant glowing Quark's / BBS Bar neon marquee centered on the mezzanine fascia!
    # Parapet marquee standing on the slab edge (it used to hover 23 cm above the brass trim)
    sg_y = by - bd * 0.5 - 0.88
    sg = _add_box_local("Quarks_SignBacking", bx, sg_y, 4.80, 7.2, 0.44, 1.55, 0.0, "lacquer", bevel=0.05)
    _recess(sg, bx, sg_y, 0.0, -0.22, [(-3.4, 3.4, 4.93, 6.21)], depth=0.14, glow="glow_sign_bar", glow_name="Quarks_SignFace")
    # Inside the bar: sweeping lacquered bar counter, glowing bottle backdrop, warm hanging kiriko lanterns
    _add_box_local("Quarks_BarCounter", bx - 1.2, by + 0.9, 0.0, 5.8, 1.05, 1.12, 0.0, "walnut", bevel=0.04, subdiv_z=2)
    _add_box_local("Quarks_BarTop", bx - 1.2, by + 0.9, 1.10, 6.0, 1.20, 0.08, 0.0, "brass")
    # Hanging kiriko lanterns inside the bar alcove
    for lx in (bx - 3.0, bx, bx + 3.0):
        _add_prism(f"Quarks_Lantern_{lx:.1f}", _circle_pts(lx, by - 1.6, 0.28, 8), 3.25, 3.85, "glow_lantern", role="glow")
        # Cord up into the mezzanine soffit so the lantern hangs from something
        _add_prism(f"Quarks_LanternCord_{lx:.1f}", _circle_pts(lx, by - 1.6, 0.035, 6), 3.78, 4.42, "lacquer")
    # Warm inviting Cycles lights inside Quark's Bar (lights up walnut back wall & lounge cleanly!)
    C.add_light("POINT", (bx - 2.4, by + 0.2, 2.8), 520.0, (1.0, 0.76, 0.44), size=1.4)
    C.add_light("POINT", (bx + 2.6, by + 0.2, 2.8), 520.0, (1.0, 0.76, 0.44), size=1.4)
    C.add_light("POINT", (bx, by - 3.2, 3.6), 340.0, (1.0, 0.80, 0.52), size=1.5)
    # Colliders for Quark's back & side walls (leaving interior & bar front walkable!)
    _add_collider_box("Col_QuarksBack", bx, by + bd * 0.45, 0.0, bw, 1.0, 5.0)
    _add_collider_box("Col_QuarksLeft", bx - bw * 0.5 + 0.45, by, 0.0, 1.1, bd, 5.0)
    _add_collider_box("Col_QuarksRight", bx + bw * 0.5 - 0.45, by, 0.0, 1.1, bd, 5.0)
    _add_collider_box("Col_QuarksBar", bx - 1.2, by + 0.9, 0.0, 6.0, 1.2, 1.3)

    # 5. Recruitment Office (flush along northeast arc!)
    _build_open_stall("Recruitment", 58.0, 7.6, 3.8, 4.8, "awning_teal", "glow_sign_recruit", "teal")

    # 6. Shipyard (flush along east-northeast arc!)
    _build_open_stall("Shipyard", 34.0, 7.8, 3.9, 4.8, "awning_ochre", "glow_sign_shipyard", "amber")
    # Holographic ship display plinth right outside the Shipyard
    _add_prism("Shipyard_Plinth", _circle_pts(24.0, 5.8, 1.15, 12), 0.0, 0.88, "lacquer", bevel=0.05)
    _add_prism("Shipyard_HoloRing", _circle_pts(24.0, 5.8, 0.95, 16), 0.86, 0.96, "glow_teal", role="glow")

    # 7. East "JET ORBITAL" Tram Station Concourse Gate (seals the east rim naturally while feeling open to the cylinder!)
    tx, ty, tyaw = 33.8, -1.8, math.radians(-86)
    c, s = math.cos(tyaw), math.sin(tyaw)
    # Sleek curved-edge Shibuya transit pavilion frame & glass canopy
    _add_box_local("Tram_Canopy", tx, ty, 4.6, 11.2, 4.2, 0.45, tyaw, "tower_concrete", bevel=0.08)
    _add_box_local("Tram_CanopyTrim", tx, ty, 4.98, 11.4, 4.4, 0.16, tyaw, "terracotta")
    for side, sx in (("L", -4.8), ("M", 0.0), ("R", 4.8)):
        px = tx + sx * c
        py = ty + sx * s
        _add_box_local(f"Tram_Col_{side}", px, py, 0.0, 0.65, 0.65, 4.65, tyaw, "walnut", bevel=0.05, subdiv_z=2)
    # Glowing "JET ORBITAL" departure sign facing west into the plaza!
    tsx, tsy = tx - (-1.9) * s, ty + (-1.9) * c
    tsb = _add_box_local("Tram_SignBox", tsx, tsy, 4.8, 7.4, 0.28, 1.15, tyaw, "lacquer", bevel=0.04)
    _recess(tsb, tsx, tsy, tyaw, -0.14, [(-3.5, 3.5, 4.88, 5.86)], depth=0.14, glow="glow_sign_tram", glow_name="Tram_SignFace")
    # Shibuya-style waist-high ticket turnstiles / transit gates across the entrance (keeps player in while looking open!)
    for k in range(-3, 4):
        gx = tx + (k * 1.45) * c - (-1.4) * s
        gy = ty + (k * 1.45) * s + (-1.4) * c
        _add_box_local(f"Tram_Gate_{k}", gx, gy, 0.0, 0.28, 1.25, 1.05, tyaw, "lacquer", bevel=0.03)
        _add_box_local(f"Tram_GateStrip_{k}", gx, gy, 1.04, 0.30, 1.15, 0.06, tyaw, "glow_teal", role="glow")
    # Glass transit screen doors & elevated monorail beam stub visible just beyond the gates!
    _add_box_local("Tram_GlassBarrier", tx - (0.6) * s, ty + (0.6) * c, 0.0, 10.2, 0.12, 2.8, tyaw, "glass", role="glass")
    _add_box_local("Tram_TrackBeam", tx - (3.2) * s, ty + (3.2) * c, -0.4, 18.0, 1.4, 0.85, tyaw, "tower_concrete", bevel=0.06)
    _add_box_local("Tram_TrackRail", tx - (3.2) * s, ty + (3.2) * c, 0.40, 18.0, 0.35, 0.23, tyaw, "brass")
    C.add_light("POINT", (tx - (-0.8) * s, ty + (-0.8) * c, 3.8), 260.0, (0.78, 0.94, 1.0), size=1.4)
    _add_collider_box("Col_TramGate", tx - (-0.6) * s, ty + (-0.6) * c, 0.0, 11.4, 1.4, 3.0, yaw=tyaw)


def build_backdrop_skyscraper_and_skyway():
    """Terraced Dreamcast/Shibuya skyscraper rising behind Quark's BBS/Bar with an elevated glass skyway arching east."""
    sx, sy = 4.6, 26.8
    # Lower podium tower (0..22m)
    sk_base = _add_box_local("Skyscraper_Base", sx, sy, -3.0, 15.0, 10.5, 25.0, 0.0, "tower_concrete", bevel=0.12, subdiv_z=5)
    # Vertical terracotta architectural fins framing the tower facade
    for fx in (-6.8, -2.4, 2.4, 6.8):
        _add_box_local(f"Skyscraper_Fin_{fx:.1f}", sx + fx, sy - 5.2, -2.0, 0.65, 0.95, 29.0, 0.0, "terracotta", bevel=0.05, subdiv_z=4)
    # Recessed upper tower setback (22..35m) + walnut crown + twin beacons
    sk_mid = _add_box_local("Skyscraper_Mid", sx, sy + 0.6, 21.8, 11.4, 8.2, 13.5, 0.0, "plaster", bevel=0.10, subdiv_z=4)
    _add_box_local("Skyscraper_Crown", sx, sy + 0.6, 35.0, 12.2, 8.8, 1.4, 0.0, "terracotta", bevel=0.08)
    _add_box_local("Skyscraper_Penthouse", sx, sy + 0.8, 36.2, 6.8, 5.2, 2.6, 0.0, "walnut", bevel=0.06)
    _add_prism("Skyscraper_Spire", _circle_pts(sx, sy + 0.8, 0.25, 8), 38.6, 44.5, "lacquer")
    _add_prism("Skyscraper_Beacon", _circle_pts(sx, sy + 0.8, 0.36, 8), 44.3, 45.0, "glow_beacon_red", role="glow")
    # Warm glowing horizontal window ribbons across the front (-Y) facade
    # (sunk into the facades as recessed bands; they used to float 7-8 cm in front)
    _recess(sk_base, sx, sy, 0.0, -5.25, [(-6.4, 6.4, z, z + 1.45) for z in (12.0, 15.5, 19.0)], depth=0.18,
            glow="glow_paper", glow_name="Skyscraper_WinLow")
    _recess(sk_mid, sx, sy + 0.6, 0.0, -4.1, [(-4.7, 4.7, z, z + 1.45) for z in (24.0, 27.5, 31.0)], depth=0.18,
            glow="glow_paper", glow_name="Skyscraper_WinHigh")

    # Elevated Glass-and-Brass Skyway Bridge arching from the Skyscraper (+X) over to an East City Pier (z = 14.2m)!
    # Spans from x = +12.0 to x = +42.0 at y = +24.2 (high above the east colonnade, linking into the station city!)
    sw_x0, sw_x1, sw_y, sw_z = 11.5, 43.0, 24.0, 13.8
    sw_cx = 0.5 * (sw_x0 + sw_x1)
    sw_len = sw_x1 - sw_x0
    _add_box_local("Skyway_Deck", sw_cx, sw_y, sw_z, sw_len, 4.0, 0.65, 0.0, "tower_concrete", bevel=0.06)
    _add_box_local("Skyway_DeckTrim", sw_cx, sw_y - 2.02, sw_z + 0.15, sw_len, 0.14, 0.28, 0.0, "brass")
    _add_box_local("Skyway_Roof", sw_cx, sw_y, sw_z + 3.65, sw_len + 0.4, 4.4, 0.48, 0.0, "terracotta", bevel=0.06)
    # Tinted glass walls on both sides of the skyway + glowing interior ceiling strip
    _add_box_local("Skyway_GlassS", sw_cx, sw_y - 1.85, sw_z + 0.62, sw_len - 0.6, 0.12, 3.05, 0.0, "glass", role="glass")
    _add_box_local("Skyway_GlassN", sw_cx, sw_y + 1.85, sw_z + 0.62, sw_len - 0.6, 0.12, 3.05, 0.0, "glass", role="glass")
    _add_box_local("Skyway_LightStrip", sw_cx, sw_y, sw_z + 3.52, sw_len - 1.5, 0.45, 0.18, 0.0, "glow_cove", role="glow")
    # Structural walnut/brass truss ribs along the skyway
    for rx in range(14, 42, 4):
        _add_box_local(f"Skyway_RibS_{rx}", float(rx), sw_y - 1.92, sw_z + 0.55, 0.34, 0.24, 3.2, 0.0, "walnut")
        _add_box_local(f"Skyway_RibN_{rx}", float(rx), sw_y + 1.92, sw_z + 0.55, 0.34, 0.24, 3.2, 0.0, "walnut")
    # East receiving tower pier (implies the city continuing right across the road!)
    pier = _add_box_local("Skyway_EastPier", 45.5, 24.0, -3.0, 6.5, 7.2, 26.0, 0.0, "tower_concrete", bevel=0.10, subdiv_z=4)
    _add_box_local("Skyway_EastPierCap", 45.5, 24.0, 22.8, 7.1, 7.8, 0.9, 0.0, "terracotta", bevel=0.06)
    _recess(pier, 45.5, 24.0, 0.0, -3.6, [(-2.3, 2.3, 16.5, 18.7)], depth=0.16, glow="glow_teal", glow_name="Skyway_EastPierWin")


def build_flight_control_tower():
    """22m external Flight Control Tower outside the northwest rim of the oval (active flight infrastructure!)."""
    tx, ty = -37.5, 16.5
    # Tapered octagonal concrete shaft (from -3m below deck up to 15.5m)
    shaft_prof = [
        (3.4, -3.0), (2.7, 2.0), (2.2, 9.0), (2.0, 14.5), (3.8, 16.2), (4.2, 16.6),
    ]
    rings = [
        [(tx + r * math.cos(2 * math.pi * i / 8 + math.pi / 8), ty + r * math.sin(2 * math.pi * i / 8 + math.pi / 8), z) for i in range(8)]
        for r, z in shaft_prof
    ]
    _add_loft("ATC_TowerShaft", rings, "tower_concrete")
    # 4 external terracotta buttress fins climbing the shaft
    for k in range(4):
        ang = k * math.pi * 0.5 + math.pi * 0.25
        fx = tx + 2.4 * math.cos(ang)
        fy = ty + 2.4 * math.sin(ang)
        _add_box_local(f"ATC_Fin_{k}", fx, fy, -2.0, 0.55, 1.4, 16.8, ang + math.pi * 0.5, "terracotta", bevel=0.04)
    # Flared ATC observation glass cab (16.6m to 19.8m)
    cab_rings = [
        [(tx + 4.0 * math.cos(2 * math.pi * i / 8 + math.pi / 8), ty + 4.0 * math.sin(2 * math.pi * i / 8 + math.pi / 8), 16.55) for i in range(8)],
        [(tx + 4.65 * math.cos(2 * math.pi * i / 8 + math.pi / 8), ty + 4.65 * math.sin(2 * math.pi * i / 8 + math.pi / 8), 19.75) for i in range(8)],
    ]
    _add_loft("ATC_CabGlass", cab_rings, "glass", role="glass", cap_start=False, cap_end=False)
    # Warm glowing interior ATC console ring visible inside the glass cab
    # Console ring standing on the cab floor (shaft top at 16.6 m); it used to hover 60 cm up
    _add_prism("ATC_InnerGlow", _circle_pts(tx, ty, 2.6, 8), 16.55, 17.6, "glow_teal", role="glow")
    # Cantilevered cab roof + radar dish + antenna mast + twin red aviation beacons
    roof_prof = [(4.9, 19.7), (4.6, 20.4), (2.2, 21.0)]
    roof_rings = [
        [(tx + r * math.cos(2 * math.pi * i / 8 + math.pi / 8), ty + r * math.sin(2 * math.pi * i / 8 + math.pi / 8), z) for i in range(8)]
        for r, z in roof_prof
    ]
    _add_loft("ATC_Roof", roof_rings, "terracotta")
    _add_prism("ATC_Mast", _circle_pts(tx, ty, 0.22, 8), 20.8, 25.5, "lacquer")
    _add_prism("ATC_BeaconTop", _circle_pts(tx, ty, 0.34, 8), 25.4, 26.0, "glow_beacon_red", role="glow")
    _add_prism("ATC_BeaconSide", _circle_pts(tx + 4.5, ty - 1.8, 0.26, 8), 20.3, 20.8, "glow_beacon_red", role="glow")
    _add_collider_box("Col_ATCBase", tx, ty, -2.0, 6.8, 6.8, 22.0)
    # Service apron tying the tower foot into the terrace (the tower stood 3.8 m clear of the plaza)
    a_rim = math.radians(149.0)
    rim = Vector((RX * math.cos(a_rim), RY * math.sin(a_rim)))
    t = Vector((tx, ty))
    d = (rim - t).normalized()
    p = Vector((-d.y, d.x))
    e = rim + d * 1.5
    apron = [t + p * 3.0, e + p * 4.5, e - p * 4.5, t - p * 3.0]
    _add_prism("ATC_Apron", [tuple(v) for v in apron], -2.9, -0.25, "tower_concrete", bevel=0.08)


def setup_sunlit_lights():
    """Hiroshi Nagai / O'Neill cylinder daylight: crisp warm sun + cool sky bounce."""
    # Main warm O'Neill cylinder sun casting angled soft shadows across the oval
    sun = bpy.data.lights.new("ONeillSun", type="SUN")
    sun.energy = 2.6
    sun.color = (1.0, 0.94, 0.84)
    sun.angle = math.radians(5.0)
    sun_ob = bpy.data.objects.new("ONeillSun", sun)
    bpy.context.scene.collection.objects.link(sun_ob)
    sun_ob.rotation_euler = (math.radians(46), math.radians(-18), math.radians(-38))
    C.BAKE_LIGHTS.append(sun_ob)

    # Broad soft sky-fill area light overhead (simulates bright curving O'Neill habitat above)
    C.add_light("AREA", (0.0, -4.0, 32.0), 22000.0, (0.80, 0.90, 1.0), size=56.0, size_y=32.0)


def _join_bucket(parts, name, role):
    if not parts:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    ob.data.name = name
    ob[C.ROLE] = role
    return ob


def assign_uvs(ob):
    """World-space box UVs for tiling architectural materials, preserving existing 0..1 UVs on signs/posters."""
    me = ob.data
    if not me.uv_layers:
        uv = me.uv_layers.new(name="UVMap")
        me.uv_layers.active = uv
    uv_layer = (me.uv_layers.active or me.uv_layers[0]).data
    verts = me.vertices
    mats = ob.data.materials
    for poly in me.polygons:
        m = mats[poly.material_index] if poly.material_index < len(mats) else None
        mname = m.name if m else ""
        if "Glow_sign_" in mname or "Glow_poster_" in mname or "Glow_screen" in mname or "Glow_water" in mname:
            # Keep explicit 0..1 UVs on signs/posters; tile water smoothly
            if "Glow_water" in mname:
                for li in poly.loop_indices:
                    co = verts[me.loops[li].vertex_index].co
                    uv_layer[li].uv = (co.x / 6.0, co.y / 6.0)
            continue
        # Find tile scale
        key = mname.replace("V4_", "")
        scale = C.TILE.get(key, 2.0)
        n = poly.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for li in poly.loop_indices:
            co = verts[me.loops[li].vertex_index].co
            if az >= ax and az >= ay:
                uv_layer[li].uv = (co.x / scale, co.y / scale)
            elif ax >= ay:
                uv_layer[li].uv = (co.y / scale, co.z / scale)
            else:
                uv_layer[li].uv = (co.x / scale, co.z / scale)


def build_meta(light_scale: float) -> dict:
    """Export Godot Y-up coordinates (x, height, -y) for every interactive station, spawn, pad, and prop slot."""
    def gpos(x, y, z=0.0):
        return [round(x, 3), round(z, 3), round(-y, 3)]

    def stall_front(deg, d=3.8, dist=1.2):
        cx, cy, yaw = _oval_arc_pose(deg, inset=2.3)
        s, c = math.sin(yaw), math.cos(yaw)
        fx = cx - (-(d * 0.72 + dist)) * s
        fy = cy + (-(d * 0.72 + dist)) * c
        return fx, fy

    fr_x, fr_y = stall_front(132.0, 3.6)
    of_x, of_y = stall_front(115.0, 3.8)
    mk_x, mk_y = stall_front(99.0, 3.9)
    rc_x, rc_y = stall_front(58.0, 3.8)
    sy_x, sy_y = stall_front(34.0, 3.9)

    return {
        "name": "StarportPlaza",
        "oval_rx": RX,
        "oval_ry": RY,
        "light_scale": round(light_scale, 4),
        "ship_pad": {"pos": gpos(PAD_CX, PAD_CY, 0.08), "radius": PAD_R, "yaw_deg": -90.0},
        "player_spawn": {"pos": gpos(-11.8, -1.5, 0.05), "look_at": gpos(4.6, 12.0, 2.5)},
        "stations": [
            {"id": "fuel_repair", "label": "Fuel & Repair", "pos": gpos(fr_x, fr_y, 0.0), "radius": 4.2},
            {"id": "outfitter", "label": "Ship Outfitter", "pos": gpos(of_x, of_y, 0.0), "radius": 4.2},
            {"id": "market", "label": "Commodity Market", "pos": gpos(mk_x, mk_y, 0.0), "radius": 4.5},
            {"id": "bbs_bar", "label": "Starport Cantina & BBS", "pos": gpos(3.4, 14.2, 0.0), "radius": 5.5},
            {"id": "recruitment", "label": "Crew Recruitment", "pos": gpos(rc_x, rc_y, 0.0), "radius": 4.2},
            {"id": "shipyard", "label": "Shipyard Showroom", "pos": gpos(sy_x, sy_y, 0.0), "radius": 4.5},
        ],
        "mahjong_table": {"pos": gpos(7.2, 14.4, 0.06), "yaw_deg": 0.0},
        "tram_gate": {"pos": gpos(32.0, -1.8, 0.0), "yaw_deg": -86.0},
        "flight_tower": {"pos": gpos(-37.5, 16.5, 0.0), "height": 26.0},
        "backdrop_skyscraper": {"pos": gpos(4.6, 26.8, 0.0), "height": 45.0},
        "tree_slots": [
            {"pos": gpos(-13.2, 6.2, 0.36), "scale": 1.02},
            {"pos": gpos(-6.2, -5.2, 0.36), "scale": 0.95},
            {"pos": gpos(12.2, -4.6, 0.36), "scale": 1.00},
            {"pos": gpos(16.5, 4.8, 0.36), "scale": 0.92},
            {"pos": gpos(-13.6, -11.0, 0.36), "scale": 1.12},
            {"pos": gpos(-2.5, -13.0, 0.36), "scale": 1.08},
            {"pos": gpos(10.5, -12.6, 0.36), "scale": 1.06},
            {"pos": gpos(21.0, -9.4, 0.36), "scale": 1.10},
            {"pos": gpos(26.8, -6.2, 0.36), "scale": 0.96},
        ],
        "poster_slots": [
            {"pos": gpos(*_oval_arc_pose(107.0, inset=4.8)[:2], 1.65), "yaw_deg": round(math.degrees(_oval_arc_pose(107.0, inset=4.8)[2]), 1)},
            {"pos": gpos(*_oval_arc_pose(90.5, inset=4.8)[:2], 1.65), "yaw_deg": round(math.degrees(_oval_arc_pose(90.5, inset=4.8)[2]), 1)},
            {"pos": gpos(*_oval_arc_pose(68.0, inset=4.8)[:2], 1.65), "yaw_deg": round(math.degrees(_oval_arc_pose(68.0, inset=4.8)[2]), 1)},
        ],
        "npc_slots": [
            {"role": "mechanic", "pos": gpos(*stall_front(132.0, 3.6, -0.5), 0.0)},
            {"role": "outfitter", "pos": gpos(*stall_front(115.0, 3.8, -0.5), 0.0)},
            {"role": "merchant", "pos": gpos(*stall_front(99.0, 3.9, -0.5), 0.0)},
            {"role": "bartender", "pos": gpos(3.4, 17.6, 0.06)},
            {"role": "recruiter", "pos": gpos(*stall_front(58.0, 3.8, -0.5), 0.0)},
            {"role": "broker", "pos": gpos(*stall_front(34.0, 3.9, -0.5), 0.0)},
            {"role": "patron_1", "pos": gpos(0.8, 6.5, 0.0)},
            {"role": "patron_2", "pos": gpos(6.8, 6.2, 0.0)},
            {"role": "patron_3", "pos": gpos(-8.5, 2.2, 0.0)},
        ],
    }


def render_daylight_previews(scale: float):
    """Render 5 multi-angle Dreamcast game-look previews against a bright Hiroshi Nagai O'Neill sky."""
    sc = bpy.context.scene
    for o in C.BAKE_LIGHTS:
        o.hide_render = True
    for o in sc.objects:
        if o.get(C.ROLE) == "col":
            o.hide_render = True
    C.preview_materials(scale)
    # Bright O'Neill cylinder sky backdrop (warm Hiroshi Nagai azure -> pale horizon)
    w = bpy.data.worlds.new("ONeillSky")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.34, 0.62, 0.88, 1.0)
    bg.inputs["Strength"].default_value = 1.0

    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.eevee.taa_render_samples = 24
    sc.render.resolution_x, sc.render.resolution_y = 1280, 720
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    os.makedirs(RENDERS_DIR, exist_ok=True)

    shots = {
        "aerial": ((0.0, -56.0, 36.0), (2.0, 6.0, 6.0)),
        "arrival_from_ship": ((-13.5, -1.8, 2.2), (6.0, 14.0, 6.5)),
        "quarks_and_fountain": ((2.5, -11.5, 2.4), (5.0, 16.5, 7.5)),
        "pad_and_tower": ((6.0, -14.0, 5.0), (-26.5, 4.0, 7.5)),
        "east_back_view": ((36.0, -28.0, 18.0), (0.0, 8.0, 6.0)),
    }
    paths = []
    for tag, (loc, look) in shots.items():
        cam = bpy.data.cameras.new(tag)
        cam.lens = 24
        ob = bpy.data.objects.new("cam_" + tag, cam)
        sc.collection.objects.link(ob)
        ob.location = loc
        ob.rotation_euler = (Vector(look) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.camera = ob
        sc.render.filepath = os.path.join(RENDERS_DIR, f"plaza_{tag}.png")
        bpy.ops.render.render(write_still=True)
        paths.append(sc.render.filepath)
    return paths


QA_SKILL_DIRS = (
    os.path.expanduser("~/.claude/skills/ps2-dreamcast-modeling/scripts"),
    os.path.join(PROJECT, ".agents/skills/ps2-dreamcast-modeling/scripts"),
)


def run_part_qa():
    """Run ps2_qa on every named part (colliders ignored) and write a 12-view sheet + JSON next to the renders."""
    sk = next((d for d in QA_SKILL_DIRS if os.path.isdir(d)), None)
    if sk is None:
        raise RuntimeError("ps2-dreamcast-modeling skill scripts not found in %s" % (QA_SKILL_DIRS,))
    if sk not in sys.path:
        sys.path.insert(0, sk)
    import ps2_qa as Q
    import ps2_review as R
    parts = [o for o in bpy.context.scene.objects if o.type == "MESH" and o.get(C.ROLE) != "col"]
    for o in parts:
        # Single-sided cards (signs, posters, window glow quads) and the open glass cab are decals / glass.
        if o.get("v4uvfixed") or o.name == "ATC_CabGlass":
            o["qa_open_ok"] = True
    rep = Q.run(parts, budget_tris=40000)
    out = os.path.join(RENDERS_DIR, "qa")
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "plaza_qa.json"), "w") as fh:
        json.dump(rep, fh, indent=1, default=str)
    R.sheet(parts, os.path.join(out, "plaza_review.png"), front="-Y")
    print("[starport_plaza] QA:", "PASS" if rep.get("ok", rep.get("pass")) else "see report", out)


def main():
    argv =sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    samples = 24
    do_bake = "--no-bake" not in argv
    do_renders = "--no-renders" not in argv
    if "--samples" in argv:
        samples = int(argv[argv.index("--samples") + 1])

    bpy.ops.wm.read_factory_settings(use_empty=True)
    C.reset()
    LIT_PARTS.clear()
    GLOW_PARTS.clear()
    GLASS_PARTS.clear()

    setup_materials()
    build_terrace_and_water()
    build_back_arcade_and_shops()
    build_backdrop_skyscraper_and_skyway()
    build_flight_control_tower()
    setup_sunlit_lights()

    if "--qa" in argv:
        # PS2/Dreamcast skill gate on the named parts, before the join hides which part is which.
        run_part_qa()
        return

    C.assign_materials()
    lit_ob = C.join_role("lit", "StarportPlaza_Lit")
    glow_ob = C.join_role("glow", "VIS_StarportPlaza_Glow")
    glass_ob = C.join_role("glass", "StarportPlaza_Glass")

    for ob in (glow_ob,):
        if ob is not None:
            assign_uvs(ob)

    scale = 1.0
    if do_bake and lit_ob is not None:
        # Bright outdoor sky ambient for O'Neill cylinder daylight
        scale = C.bake(lit_ob, samples)
    elif lit_ob is not None:
        me = lit_ob.data
        ca = me.color_attributes.new("Light", "FLOAT_COLOR", "CORNER")
        me.color_attributes.active_color = ca
        ca.data.foreach_set("color", np.ones(len(me.loops) * 4, dtype=np.float32))

    meta = build_meta(scale)
    C.export(GLB_PATH, META_PATH, meta)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    print("[starport_plaza] saved blend:", BLEND_PATH)

    if do_renders:
        paths = render_daylight_previews(scale)
        print("[starport_plaza] previews:", paths)


if __name__ == "__main__":
    main()
