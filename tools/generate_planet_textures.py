#!/usr/bin/env python3
"""Offline 3D-spherical procedural planet, moon, cloud, and ring texture generator.

Samples every pixel on the 3D unit sphere (x, y, z) so equirectangular 2048x1024
maps have zero longitudinal seams and zero polar pinching. Outputs directly into
assets/textures/planets/proc/ and builds a contact sheet for visual QA.

Usage:
    python3 tools/generate_planet_textures.py                 # full 2048x1024 bake
    python3 tools/generate_planet_textures.py --preview       # fast 512x256 QA pass
    python3 tools/generate_planet_textures.py --only m_continental gas_banded
"""
from __future__ import annotations

import argparse
import os
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

PROJECT = Path(__file__).resolve().parent.parent
OUT_DIR = PROJECT / "assets" / "textures" / "planets" / "proc"
SHEET_PATH = PROJECT / "docs" / "screens" / "planets_contact_sheet.png"


# ---------------------------------------------------------------------------
# Fast vectorized 3D gradient value/simplex-like noise on arbitrary 3D coords
# ---------------------------------------------------------------------------

def _make_perm(seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    p = rng.permutation(256).astype(np.int32)
    return np.concatenate([p, p])


def _fade(t: np.ndarray) -> np.ndarray:
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


# 12 classic 3D Perlin gradients
_GRADS = np.array([
    [1, 1, 0], [-1, 1, 0], [1, -1, 0], [-1, -1, 0],
    [1, 0, 1], [-1, 0, 1], [1, 0, -1], [-1, 0, -1],
    [0, 1, 1], [0, -1, 1], [0, 1, -1], [0, -1, -1],
], dtype=np.float32)


def noise3d(x: np.ndarray, y: np.ndarray, z: np.ndarray, perm: np.ndarray) -> np.ndarray:
    """Vectorized 3D Perlin gradient noise returning values roughly in [-1, 1]."""
    xi = np.floor(x).astype(np.int32)
    yi = np.floor(y).astype(np.int32)
    zi = np.floor(z).astype(np.int32)

    xf = (x - xi).astype(np.float32)
    yf = (y - yi).astype(np.float32)
    zf = (z - zi).astype(np.float32)

    u = _fade(xf)
    v = _fade(yf)
    w = _fade(zf)

    X = xi & 255
    Y = yi & 255
    Z = zi & 255

    A = perm[X] + Y
    AA = perm[A] + Z
    AB = perm[A + 1] + Z
    B = perm[X + 1] + Y
    BA = perm[B] + Z
    BB = perm[B + 1] + Z

    def grad(h_idx: np.ndarray, dx: np.ndarray, dy: np.ndarray, dz: np.ndarray) -> np.ndarray:
        g = _GRADS[perm[h_idx] % 12]
        return g[..., 0] * dx + g[..., 1] * dy + g[..., 2] * dz

    n000 = grad(AA, xf, yf, zf)
    n100 = grad(BA, xf - 1.0, yf, zf)
    n010 = grad(AB, xf, yf - 1.0, zf)
    n110 = grad(BB, xf - 1.0, yf - 1.0, zf)
    n001 = grad(AA + 1, xf, yf, zf - 1.0)
    n101 = grad(BA + 1, xf - 1.0, yf, zf - 1.0)
    n011 = grad(AB + 1, xf, yf - 1.0, zf - 1.0)
    n111 = grad(BB + 1, xf - 1.0, yf - 1.0, zf - 1.0)

    x00 = n000 + u * (n100 - n000)
    x10 = n010 + u * (n110 - n010)
    x01 = n001 + u * (n101 - n001)
    x11 = n011 + u * (n111 - n011)

    y0 = x00 + v * (x10 - x00)
    y1 = x01 + v * (x11 - x01)
    return y0 + w * (y1 - y0)


def fbm3d(
    x: np.ndarray,
    y: np.ndarray,
    z: np.ndarray,
    perm: np.ndarray,
    octaves: int = 6,
    freq: float = 2.0,
    lacunarity: float = 2.05,
    gain: float = 0.5,
) -> np.ndarray:
    total = np.zeros_like(x, dtype=np.float32)
    amp = np.float32(1.0)
    norm = np.float32(0.0)
    f = np.float32(freq)
    for _ in range(octaves):
        total += amp * noise3d(x * f, y * f, z * f, perm)
        norm += amp
        f *= np.float32(lacunarity)
        amp *= np.float32(gain)
    return total / norm


def ridged3d(
    x: np.ndarray,
    y: np.ndarray,
    z: np.ndarray,
    perm: np.ndarray,
    octaves: int = 5,
    freq: float = 3.0,
    lacunarity: float = 2.1,
    gain: float = 0.52,
) -> np.ndarray:
    total = np.zeros_like(x, dtype=np.float32)
    amp = np.float32(1.0)
    norm = np.float32(0.0)
    f = np.float32(freq)
    for _ in range(octaves):
        n = 1.0 - np.abs(noise3d(x * f, y * f, z * f, perm))
        n = n * n
        total += amp * n
        norm += amp
        f *= np.float32(lacunarity)
        amp *= np.float32(gain)
    return total / norm


def sphere_coords(w: int, h: int) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Return (x, y, z, lat, lon) arrays of shape (h, w) in float32."""
    u = (np.arange(w, dtype=np.float32) + 0.5) / w
    v = (np.arange(h, dtype=np.float32) + 0.5) / h
    lon = (u * 2.0 * np.pi - np.pi)[None, :]  # [-pi, pi]
    lat = (0.5 * np.pi - v * np.pi)[:, None]  # [+pi/2 north pole -> -pi/2 south pole]
    clat = np.cos(lat)
    x = (clat * np.cos(lon)).astype(np.float32)
    y = np.broadcast_to(np.sin(lat), (h, w)).astype(np.float32).copy()
    z = (clat * np.sin(lon)).astype(np.float32)
    return x, y, z, np.broadcast_to(lat, (h, w)), np.broadcast_to(lon, (h, w))


def voronoi_sphere_edges(
    x: np.ndarray, y: np.ndarray, z: np.ndarray, n_cells: int, seed: int
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """3D spherical Voronoi cells using chunked dot-product (fast & seam-free).
    Returns (f1, f2 - f1 edge distance, cell_id) on unit sphere.
    """
    rng = np.random.default_rng(seed)
    pts = rng.normal(size=(n_cells, 3)).astype(np.float32)
    pts /= np.linalg.norm(pts, axis=1, keepdims=True)

    # Distance squared on unit sphere = 2 - 2*dot; maximize dot -> minimize distance
    best1 = np.full(x.shape, -2.0, dtype=np.float32)
    best2 = np.full(x.shape, -2.0, dtype=np.float32)
    best_id = np.zeros(x.shape, dtype=np.int32)

    for i in range(n_cells):
        d = x * pts[i, 0] + y * pts[i, 1] + z * pts[i, 2]
        m1 = d > best1
        m2 = (~m1) & (d > best2)
        best2 = np.where(m1, best1, np.where(m2, d, best2))
        best1 = np.where(m1, d, best1)
        best_id = np.where(m1, i, best_id)

    d1 = np.sqrt(np.maximum(0.0, 2.0 - 2.0 * best1))
    d2 = np.sqrt(np.maximum(0.0, 2.0 - 2.0 * best2))
    return d1, d2 - d1, best_id


def stamp_craters(
    x: np.ndarray,
    y: np.ndarray,
    z: np.ndarray,
    seed: int,
    tiers: list[tuple[int, float, float, float]],
    rays: bool = True,
) -> tuple[np.ndarray, np.ndarray]:
    """Stamp realistic 3D spherical craters (bowl + raised rim + optional bright ejecta rays).
    tiers: list of (count, r_min, r_max, depth_scale).
    Returns (height_delta, ejecta_brightness).
    """
    rng = np.random.default_rng(seed)
    h_delta = np.zeros_like(x, dtype=np.float32)
    ejecta = np.zeros_like(x, dtype=np.float32)

    for count, r_min, r_max, depth in tiers:
        centers = rng.normal(size=(count, 3)).astype(np.float32)
        centers /= np.linalg.norm(centers, axis=1, keepdims=True)
        # Power-law size distribution (many more small craters than huge basins)
        radii = r_min * (r_max / r_min) ** (rng.random(count).astype(np.float32) ** 2.2)

        for i in range(count):
            cx, cy, cz = centers[i]
            r = float(radii[i])
            cos_outer = np.float32(np.cos(min(r * 2.6, np.pi * 0.48)))
            dot = x * cx + y * cy + z * cz
            mask = dot > cos_outer
            if not np.any(mask):
                continue

            # Approximate angular distance for masked pixels
            d_ang = np.sqrt(np.maximum(0.0, 2.0 - 2.0 * dot[mask]))
            rn = d_ang / r

            # Bowl (parabolic inside rn < 0.88) + raised rim peak around rn = 1.0 + outer skirt
            bowl = np.where(rn < 0.92, (rn / 0.92) ** 2.4 - 1.0, 0.0)
            rim = np.exp(-((rn - 1.0) / 0.22) ** 2) * 0.36
            skirt = np.where((rn >= 1.0) & (rn < 2.2), np.exp(-(rn - 1.0) * 2.4) * 0.14, 0.0)
            # Central peak on larger craters
            peak = np.where(r > 0.09, np.exp(-(rn / 0.20) ** 2) * 0.28, 0.0)
            h_delta[mask] += (bowl * 0.72 + rim + skirt + peak) * depth

            if rays and r > 0.045 and (i % 4 == 0):
                # Radial ray pattern around crater center
                # Build tangent basis at center
                ref = np.array([0.0, 1.0, 0.0], dtype=np.float32) if abs(cy) < 0.9 else np.array([1.0, 0.0, 0.0], dtype=np.float32)
                t1 = np.cross(np.array([cx, cy, cz], dtype=np.float32), ref)
                t1 /= np.linalg.norm(t1)
                t2 = np.cross(np.array([cx, cy, cz], dtype=np.float32), t1)
                dx = x[mask] - cx
                dy = y[mask] - cy
                dz = z[mask] - cz
                ang = np.arctan2(dx * t2[0] + dy * t2[1] + dz * t2[2], dx * t1[0] + dy * t1[1] + dz * t1[2])
                ray_pat = (0.5 + 0.5 * np.sin(ang * 7.0 + i) * np.cos(ang * 13.0 - i * 1.7)) ** 2.5
                ray_env = np.where((rn > 0.85) & (rn < 2.5), np.exp(-(rn - 0.95) * 1.35), 0.0)
                ejecta[mask] = np.maximum(ejecta[mask], ray_env * (0.28 + 0.72 * ray_pat) * 0.55)

    return h_delta, ejecta


def apply_relief_shading(rgb: np.ndarray, height: np.ndarray, strength: float = 0.28) -> np.ndarray:
    """Add crisp subtle micro-relief hillshading so mountains & crater rims pop from orbit."""
    gx = np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)
    gy = np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)
    shade = np.clip(1.0 + (gx * 0.75 - gy * 0.65) * strength * 14.0, 0.70, 1.28)
    return np.clip(rgb * shade[..., None], 0.0, 1.0)


def lerp_ramp(val: np.ndarray, stops: list[tuple[float, tuple[float, float, float]]]) -> np.ndarray:
    """Piecewise-linear RGB color ramp over val in [0, 1]."""
    out = np.zeros(val.shape + (3,), dtype=np.float32)
    v = np.clip(val, 0.0, 1.0)
    for c in range(3):
        xp = np.array([s[0] for s in stops], dtype=np.float32)
        fp = np.array([s[1][c] for s in stops], dtype=np.float32)
        out[..., c] = np.interp(v, xp, fp)
    return out


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ---------------------------------------------------------------------------
# Archetype Generators (20 planet & moon classes matching StarSystemGen)
# ---------------------------------------------------------------------------

# Spectral foliage palettes matching astrobiology pigment table (G2, K1/K2, A1, M2, M4-M6, F5)
SPECTRAL_FOLIAGE = {
    "G2": ((0.11, 0.26, 0.11), (0.34, 0.36, 0.19)),  # Sol / Alpha Cen A: chlorophyll green
    "F5": ((0.11, 0.32, 0.24), (0.28, 0.38, 0.24)),  # Procyon: emerald-teal
    "K2": ((0.56, 0.34, 0.08), (0.64, 0.44, 0.18)),  # Alpha Cen B / Epsilon Eridani: golden-amber/ochre
    "A1": ((0.38, 0.16, 0.10), (0.48, 0.24, 0.15)),  # Sirius A: deep rust-brown / crimson
    "M2": ((0.13, 0.13, 0.23), (0.24, 0.22, 0.30)),  # Lalande 21185 / Proxima: dark indigo-violet
    "M5": ((0.12, 0.22, 0.30), (0.24, 0.31, 0.36)),  # Barnard's Star / Wolf 359: dark slate blue-teal
}


def gen_class_m(
    x: np.ndarray, y: np.ndarray, z: np.ndarray, lat: np.ndarray, variant: str, seed: int, spect: str = "G2"
) -> np.ndarray:
    perm1 = _make_perm(seed)
    perm2 = _make_perm(seed + 101)
    perm3 = _make_perm(seed + 203)

    # Domain warp for organic coastlines & tectonic arcs
    wx = fbm3d(x + 3.1, y - 1.4, z + 0.7, perm2, octaves=4, freq=1.8) * 0.34
    wy = fbm3d(x - 2.2, y + 4.3, z - 1.1, perm2, octaves=4, freq=1.8) * 0.34
    wz = fbm3d(x + 0.5, y + 1.9, z - 3.6, perm2, octaves=4, freq=1.8) * 0.34
    x2, y2, z2 = x + wx, y + wy, z + wz

    # Tectonic plates (F2-F1 creates real mountain belts along plate margins)
    _, edge_d, cell_id = voronoi_sphere_edges(x2, y2, z2, n_cells=14, seed=seed + 7)
    rng = np.random.default_rng(seed + 19)
    plate_elev = rng.uniform(-0.35, 0.35, size=14).astype(np.float32)[cell_id]
    plate_mtn = np.exp(-((edge_d - 0.04) / 0.09) ** 2) * 0.34

    base_cont = fbm3d(x2, y2, z2, perm1, octaves=7, freq=1.55, gain=0.52)
    ridges = ridged3d(x2 * 1.1, y2 * 1.1, z2 * 1.1, perm3, octaves=5, freq=3.6, gain=0.52)
    elev = base_cont * 0.65 + plate_elev * 0.35 + plate_mtn * ridges * 0.95 + ridges * 0.12

    moisture = fbm3d(x + 5.2, y - 3.1, z + 2.4, perm3, octaves=5, freq=2.2) * 0.5 + 0.5
    climate_warp = fbm3d(x - 3.7, y + 1.1, z - 2.9, perm2, octaves=3, freq=1.4) * 0.14
    alat = np.clip(np.abs(lat) / (0.5 * np.pi) + climate_warp, 0.0, 1.0)

    # Variant tuning (higher sea_level = more ocean, matching real Earth's ~70% ocean feel)
    if variant == "m_continental":
        sea_level, ice_lat, desert_boost, snow_alt = 0.15, 0.80, -0.02, 0.78
    elif variant == "m_archipelago":
        sea_level, ice_lat, desert_boost, snow_alt = 0.28, 0.84, -0.18, 0.82
        elev = elev * 0.78 + fbm3d(x2, y2, z2, perm2, octaves=5, freq=5.2) * 0.28
    elif variant == "m_ocean":
        sea_level, ice_lat, desert_boost, snow_alt = 0.44, 0.80, -0.25, 0.85
        elev = elev * 0.62 + ridged3d(x2, y2, z2, perm3, octaves=4, freq=6.4) * 0.26
    elif variant == "m_arid":
        sea_level, ice_lat, desert_boost, snow_alt = -0.04, 0.89, 0.36, 0.96
    else:  # m_tundra
        sea_level, ice_lat, desert_boost, snow_alt = 0.12, 0.56, -0.22, 0.66

    # --- Ocean bathymetry (abyss -> mid-blue -> turquoise continental shelf) ---
    depth = np.clip((sea_level - elev) / 0.55, 0.0, 1.0)
    ocean_rgb = lerp_ramp(depth, [
        (0.00, (0.14, 0.44, 0.52)),  # shallow coral/turquoise shelf
        (0.07, (0.06, 0.24, 0.42)),  # coastal slope
        (0.28, (0.03, 0.12, 0.29)),  # mid ocean
        (1.00, (0.01, 0.06, 0.18)),  # deep abyss
    ])

    # --- Land biomes (latitude desert belts + moisture + altitude) ---
    alt = np.clip((elev - sea_level) / 0.65, 0.0, 1.0)
    subtrop = np.exp(-((alat - 0.28) / 0.16) ** 2)
    aridity = np.clip(subtrop * 0.62 + (1.0 - moisture) * 0.68 + desert_boost - alat * 0.32, 0.0, 1.0)

    # Lush foliage -> savanna (driven by host star spectral class) -> warm desert ochre
    fl_lush, fl_sav = SPECTRAL_FOLIAGE.get(spect.upper(), SPECTRAL_FOLIAGE["G2"])
    lush = np.array(fl_lush, dtype=np.float32) if variant != "m_tundra" else np.array(fl_lush, dtype=np.float32) * np.array([1.15, 0.88, 1.25], dtype=np.float32)
    savanna = np.array(fl_sav, dtype=np.float32)
    desert = np.array([0.66, 0.54, 0.37], dtype=np.float32) if variant != "m_arid" else np.array([0.70, 0.45, 0.28], dtype=np.float32)
    rock = np.array([0.40, 0.35, 0.30], dtype=np.float32) if variant != "m_arid" else np.array([0.50, 0.31, 0.21], dtype=np.float32)
    snow = np.array([0.88, 0.91, 0.95], dtype=np.float32)

    t1 = smoothstep(0.25, 0.60, aridity)[..., None]
    t2 = smoothstep(0.55, 0.85, aridity)[..., None]
    land_rgb = lush * (1.0 - t1) + savanna * t1
    land_rgb = land_rgb * (1.0 - t2) + desert * t2

    # Alpine rock & snow peaks (gated by latitude so arid equatorial mountains stay rocky, not snowy)
    t_rock = smoothstep(0.46, 0.76, alt)[..., None]
    t_snow = smoothstep(snow_alt, snow_alt + 0.16, alt + alat * 0.22)[..., None]
    land_rgb = land_rgb * (1.0 - t_rock) + rock * t_rock
    land_rgb = land_rgb * (1.0 - t_snow) + snow * t_snow

    # Subtle relief shading on land only
    land_rgb = apply_relief_shading(land_rgb, np.maximum(elev, sea_level), strength=0.35)

    is_land = smoothstep(sea_level - 0.006, sea_level + 0.008, elev)[..., None]
    rgb = ocean_rgb * (1.0 - is_land) + land_rgb * is_land

    # Polar ice caps (land + sea ice fringe)
    ice_noise = fbm3d(x * 1.5, y * 1.5, z * 1.5, perm2, octaves=4, freq=3.5) * 0.08
    ice_mask = smoothstep(ice_lat - 0.04, ice_lat + 0.04, alat + ice_noise)[..., None]
    rgb = rgb * (1.0 - ice_mask) + snow * ice_mask

    # Soft wispy orbital cloud veil (subtle enough that continents stay razor-sharp like NASA Blue Marble)
    cwx = fbm3d(x - 1.7, y + 2.3, z - 0.9, perm1, octaves=4, freq=2.4) * 0.38
    cwz = fbm3d(x + 2.1, y - 0.8, z + 3.2, perm3, octaves=4, freq=2.4) * 0.38
    clouds = fbm3d(x + cwx, y * 1.35, z + cwz, perm2, octaves=6, freq=3.1, gain=0.55)
    cloud_thresh = 0.24 if variant == "m_arid" else 0.14
    cloud_alpha = smoothstep(cloud_thresh, cloud_thresh + 0.32, clouds) * (0.36 if variant == "m_arid" else 0.48)
    rgb = rgb * (1.0 - cloud_alpha[..., None]) + np.array([0.94, 0.96, 0.99], dtype=np.float32) * cloud_alpha[..., None]
    return np.clip(rgb, 0.0, 1.0)


def gen_from_heightmap(
    hm_path: Path,
    w: int,
    h: int,
    sea_level: float = 0.03,
    spect: str = "G2",
    cloud_opacity: float = 0.38,
    seed: int = 808,
) -> np.ndarray:
    """Turn any grayscale equirectangular heightmap (black=ocean, white=mountains) into a
    NASA-grade 2K Class M planet texture with synthetic coastal bathymetry, latitude/moisture
    biomes, river-valley greenery, alpine snow, micro-relief hillshading, and wispy clouds.
    """
    from PIL import ImageFilter

    x, y, z, lat, _ = sphere_coords(w, h)
    perm1 = _make_perm(seed)
    perm2 = _make_perm(seed + 131)
    perm3 = _make_perm(seed + 257)

    hm_img = Image.open(hm_path).convert("L").resize((w, h), Image.Resampling.LANCZOS)
    hm = np.asarray(hm_img, dtype=np.float32) / 255.0

    # Binary land mask & synthetic coastal shelf bathymetry via multi-radius Gaussian blur of land
    land_bin = (hm > sea_level).astype(np.float32)
    land_pil = Image.fromarray((land_bin * 255.0).astype(np.uint8), mode="L")
    shelf_near = np.asarray(land_pil.filter(ImageFilter.GaussianBlur(radius=max(2, w // 260))), dtype=np.float32) / 255.0
    shelf_mid = np.asarray(land_pil.filter(ImageFilter.GaussianBlur(radius=max(6, w // 90))), dtype=np.float32) / 255.0
    shelf_far = np.asarray(land_pil.filter(ImageFilter.GaussianBlur(radius=max(16, w // 32))), dtype=np.float32) / 255.0

    ocean_trench = fbm3d(x, y, z, perm1, octaves=5, freq=2.8) * 0.14
    depth = np.clip(1.0 - (shelf_near * 0.55 + shelf_mid * 0.35 + shelf_far * 0.25) + ocean_trench, 0.0, 1.0)
    ocean_rgb = lerp_ramp(depth, [
        (0.00, (0.13, 0.48, 0.56)),  # turquoise coastal shelf
        (0.16, (0.06, 0.27, 0.46)),  # continental slope
        (0.45, (0.03, 0.13, 0.31)),  # mid ocean
        (1.00, (0.01, 0.06, 0.18)),  # deep abyssal plains
    ])

    # Land altitude normalized above sea_level + subtle 3D micro-detail for crisp hillshading
    micro = fbm3d(x, y, z, perm2, octaves=5, freq=14.0) * 0.045
    alt = np.clip((hm - sea_level) / max(1e-4, 1.0 - sea_level), 0.0, 1.0)
    alt_detail = np.clip(alt + micro * smoothstep(0.02, 0.25, alt), 0.0, 1.0)

    # Detect carved river valleys (sharp local dips inside land) -> lush riparian green/water tint
    hm_blur = np.asarray(hm_img.filter(ImageFilter.GaussianBlur(radius=max(2, w // 400))), dtype=np.float32) / 255.0
    river_dip = np.clip((hm_blur - hm) * 7.5, 0.0, 1.0) * land_bin * smoothstep(0.08, 0.22, hm_blur)

    # Latitude + moisture biome distribution
    moisture = fbm3d(x + 4.2, y - 2.7, z + 1.9, perm3, octaves=5, freq=2.3) * 0.5 + 0.5
    climate_warp = fbm3d(x - 3.1, y + 1.4, z - 2.2, perm1, octaves=3, freq=1.6) * 0.11
    alat = np.clip(np.abs(lat) / (0.5 * np.pi) + climate_warp, 0.0, 1.0)

    subtrop = np.exp(-((alat - 0.26) / 0.14) ** 2)
    aridity = np.clip(subtrop * 0.62 + (1.0 - moisture) * 0.64 - river_dip * 0.6 - alat * 0.30, 0.0, 1.0)

    fl_lush, fl_sav = SPECTRAL_FOLIAGE.get(spect.upper(), SPECTRAL_FOLIAGE["G2"])
    lush = np.array(fl_lush, dtype=np.float32)
    savanna = np.array(fl_sav, dtype=np.float32)
    desert = np.array([0.67, 0.55, 0.37], dtype=np.float32)
    rock = np.array([0.40, 0.37, 0.34], dtype=np.float32)
    snow = np.array([0.90, 0.93, 0.96], dtype=np.float32)

    t1 = smoothstep(0.26, 0.58, aridity)[..., None]
    t2 = smoothstep(0.58, 0.86, aridity)[..., None]
    land_rgb = lush * (1.0 - t1) + savanna * t1
    land_rgb = land_rgb * (1.0 - t2) + desert * t2

    # Alpine rock slopes & bright snow-capped mountain spines
    t_rock = smoothstep(0.56, 0.78, alt_detail)[..., None]
    t_snow = smoothstep(0.76, 0.92, alt_detail + alat * 0.18)[..., None]
    land_rgb = land_rgb * (1.0 - t_rock) + rock * t_rock
    land_rgb = land_rgb * (1.0 - t_snow) + snow * t_snow

    # Subtle river sheen in carved valleys
    river_col = np.array([0.08, 0.26, 0.38], dtype=np.float32)
    land_rgb = land_rgb * (1.0 - river_dip[..., None] * 0.55) + river_col * (river_dip[..., None] * 0.55)

    # Polar tundra & glacial ice sheet (especially over Elyndra's northern polar continent)
    polar_ice = smoothstep(0.76, 0.86, np.abs(lat) / (0.5 * np.pi) + (moisture - 0.5) * 0.07)[..., None]
    land_rgb = land_rgb * (1.0 - polar_ice) + snow * polar_ice

    # Crisp micro-relief hillshading on land
    land_rgb = apply_relief_shading(land_rgb, alt_detail, strength=0.38)

    is_land = smoothstep(sea_level * 0.6, sea_level * 1.6 + 0.01, hm)[..., None]
    rgb = ocean_rgb * (1.0 - is_land) + land_rgb * is_land

    # Delicate wispy orbital cloud veil (keeps the fantasy continents unmistakable from orbit)
    if cloud_opacity > 0.001:
        cwx = fbm3d(x - 1.7, y + 2.3, z - 0.9, perm1, octaves=4, freq=2.4) * 0.36
        cwz = fbm3d(x + 2.1, y - 0.8, z + 3.2, perm3, octaves=4, freq=2.4) * 0.36
        clouds = fbm3d(x + cwx, y * 1.35, z + cwz, perm2, octaves=6, freq=3.2, gain=0.55)
        cloud_alpha = smoothstep(0.18, 0.50, clouds) * cloud_opacity
        rgb = rgb * (1.0 - cloud_alpha[..., None]) + np.array([0.94, 0.96, 0.99], dtype=np.float32) * cloud_alpha[..., None]

    return np.clip(rgb, 0.0, 1.0)


def gen_rocky(
    x: np.ndarray, y: np.ndarray, z: np.ndarray, lat: np.ndarray, variant: str, seed: int
) -> np.ndarray:
    perm1 = _make_perm(seed)
    perm2 = _make_perm(seed + 77)
    alat = np.abs(lat) / (0.5 * np.pi)

    if variant == "rock_scorched":
        base = fbm3d(x, y, z, perm1, octaves=6, freq=2.4) * 0.5 + 0.5
        craters, ejecta = stamp_craters(x, y, z, seed + 5, [(18, 0.09, 0.26, 0.45), (55, 0.03, 0.09, 0.28), (110, 0.012, 0.035, 0.16)], rays=True)
        h = base * 0.55 + craters * 0.45
        rgb = lerp_ramp(np.clip(h + ejecta * 0.4, 0.0, 1.0), [
            (0.0, (0.20, 0.19, 0.18)),
            (0.35, (0.38, 0.35, 0.33)),
            (0.68, (0.56, 0.52, 0.48)),
            (1.0, (0.78, 0.75, 0.71)),
        ])
        return apply_relief_shading(rgb, h, strength=0.45)

    if variant == "rock_lava":
        wx = fbm3d(x + 2.0, y, z - 1.5, perm2, octaves=4, freq=2.2) * 0.28
        wy = fbm3d(x - 1.2, y + 3.0, z + 0.8, perm2, octaves=4, freq=2.2) * 0.28
        wz = fbm3d(x + 0.7, y - 2.1, z + 2.3, perm2, octaves=4, freq=2.2) * 0.28
        _, edge_d, _ = voronoi_sphere_edges(x + wx, y + wy, z + wz, n_cells=18, seed=seed + 13)
        crust = fbm3d(x, y, z, perm1, octaves=6, freq=3.5) * 0.5 + 0.5
        rifts = np.exp(-((edge_d) / 0.042) ** 2)
        pools = smoothstep(0.66, 0.86, ridged3d(x + wx, y + wy, z + wz, perm1, octaves=4, freq=3.2))
        magma = np.clip(rifts * 1.15 + pools * 0.55, 0.0, 1.0)
        basalt = lerp_ramp(crust, [
            (0.0, (0.07, 0.06, 0.07)),
            (0.5, (0.16, 0.14, 0.14)),
            (1.0, (0.28, 0.23, 0.21)),
        ])
        basalt = apply_relief_shading(basalt, crust, strength=0.4)
        glow = lerp_ramp(magma, [
            (0.0, (0.18, 0.04, 0.02)),
            (0.35, (0.78, 0.18, 0.03)),
            (0.72, (1.00, 0.56, 0.08)),
            (1.0, (1.00, 0.92, 0.55)),
        ])
        m = smoothstep(0.16, 0.65, magma)[..., None]
        return np.clip(basalt * (1.0 - m) + glow * m, 0.0, 1.0)

    if variant == "rock_hothouse":
        # Venus-like super-rotating chevron sulfuric clouds
        shear = np.cos(lat) * 0.55
        wx = fbm3d(x * 1.4, y * 3.8, z * 1.4, perm1, octaves=5, freq=2.2) * 0.42
        band = np.sin(lat * 9.0 + wx * 2.8 + shear * 2.0) * 0.5 + 0.5
        swirl = fbm3d(x + wx, y * 2.8, z - wx, perm2, octaves=6, freq=2.8) * 0.5 + 0.5
        v = np.clip(band * 0.42 + swirl * 0.58, 0.0, 1.0)
        return lerp_ramp(v, [
            (0.0, (0.52, 0.36, 0.18)),
            (0.35, (0.74, 0.58, 0.34)),
            (0.72, (0.88, 0.77, 0.54)),
            (1.0, (0.96, 0.90, 0.74)),
        ])

    if variant == "rock_desert":
        # Mars-like iron-oxide plains, dark basaltic Syrtis-Major albedo regions, canyon rifts, polar CO2 caps
        macro = fbm3d(x, y, z, perm1, octaves=6, freq=1.6) * 0.5 + 0.5
        basalt_albedo = smoothstep(0.32, 0.54, fbm3d(x + 2.7, y - 1.4, z + 3.1, perm2, octaves=5, freq=1.5) * 0.5 + 0.5)
        canyon = ridged3d(x * 1.3, y * 1.3, z * 1.3, perm2, octaves=5, freq=3.2)
        craters, _ = stamp_craters(x, y, z, seed + 9, [(12, 0.07, 0.22, 0.32), (48, 0.022, 0.065, 0.20)], rays=False)
        h = macro * 0.55 + canyon * 0.25 + craters * 0.30
        col_val = np.clip(h * 0.65 + basalt_albedo * 0.35, 0.0, 1.0)
        rgb = lerp_ramp(col_val, [
            (0.00, (0.20, 0.12, 0.09)),
            (0.28, (0.42, 0.22, 0.14)),
            (0.58, (0.70, 0.38, 0.22)),
            (0.84, (0.85, 0.57, 0.36)),
            (1.00, (0.92, 0.72, 0.52)),
        ])
        rgb = apply_relief_shading(rgb, h, strength=0.40)
        cap = smoothstep(0.84, 0.91, alat + (macro - 0.5) * 0.08)[..., None]
        return rgb * (1.0 - cap) + np.array([0.92, 0.90, 0.88], dtype=np.float32) * cap

    # rock_ice (Pluto/Triton-like frozen nitrogen/water ice + reddish tholin patches)
    base = fbm3d(x, y, z, perm1, octaves=6, freq=2.2) * 0.5 + 0.5
    tholin = fbm3d(x + 4.1, y - 2.3, z + 1.5, perm2, octaves=5, freq=1.6) * 0.5 + 0.5
    craters, _ = stamp_craters(x, y, z, seed + 17, [(14, 0.06, 0.20, 0.26), (48, 0.02, 0.06, 0.16)], rays=False)
    h = base * 0.65 + craters * 0.35
    rgb = lerp_ramp(np.clip(h * 0.65 + tholin * 0.35, 0.0, 1.0), [
        (0.00, (0.36, 0.24, 0.22)),
        (0.30, (0.58, 0.48, 0.44)),
        (0.62, (0.76, 0.78, 0.84)),
        (1.00, (0.92, 0.95, 0.99)),
    ])
    return apply_relief_shading(rgb, h, strength=0.35)


def gen_gas_giant(
    x: np.ndarray, y: np.ndarray, z: np.ndarray, lat: np.ndarray, lon: np.ndarray, variant: str, seed: int
) -> np.ndarray:
    perm1 = _make_perm(seed)
    perm2 = _make_perm(seed + 53)
    rng = np.random.default_rng(seed + 11)

    # Anisotropic 3D turbulence stretched along longitude to mimic zonal Coriolis jets
    turb_scale = 0.14 if variant in ("ice_azure", "ice_cyan") else 0.28
    freq_y = 6.5 if variant not in ("ice_azure", "ice_cyan") else 3.8
    warp = fbm3d(x * 1.4, y * freq_y, z * 1.4, perm1, octaves=6, freq=2.2, gain=0.55)
    fine = fbm3d(x * 2.6 + warp * 0.7, y * (freq_y * 1.9), z * 2.6 - warp * 0.7, perm2, octaves=5, freq=3.2, gain=0.52)

    lat_w = lat + warp * turb_scale + fine * (turb_scale * 0.35)

    # Multi-harmonic zonal belt profile
    bands = (
        0.46 * np.sin(lat_w * 11.5)
        + 0.28 * np.cos(lat_w * 23.0 + 0.7)
        + 0.16 * np.sin(lat_w * 39.0 - 1.2)
        + 0.10 * fine
    )
    val = np.clip(bands * 0.5 + 0.5, 0.0, 1.0)

    palettes = {
        "gas_banded": [
            (0.00, (0.36, 0.22, 0.15)),
            (0.22, (0.64, 0.39, 0.24)),
            (0.48, (0.82, 0.69, 0.54)),
            (0.74, (0.92, 0.86, 0.74)),
            (1.00, (0.72, 0.52, 0.36)),
        ],
        "gas_golden": [
            (0.00, (0.54, 0.44, 0.30)),
            (0.28, (0.74, 0.64, 0.46)),
            (0.58, (0.88, 0.80, 0.62)),
            (0.84, (0.94, 0.89, 0.75)),
            (1.00, (0.80, 0.70, 0.52)),
        ],
        "gas_storm": [
            (0.00, (0.24, 0.12, 0.15)),
            (0.26, (0.58, 0.22, 0.18)),
            (0.52, (0.82, 0.52, 0.38)),
            (0.78, (0.92, 0.80, 0.68)),
            (1.00, (0.42, 0.26, 0.32)),
        ],
        "gas_hot": [
            (0.00, (0.10, 0.08, 0.15)),
            (0.32, (0.28, 0.16, 0.28)),
            (0.60, (0.62, 0.28, 0.24)),
            (0.84, (0.92, 0.54, 0.26)),
            (1.00, (0.98, 0.80, 0.48)),
        ],
        "ice_azure": [
            (0.00, (0.09, 0.18, 0.48)),
            (0.35, (0.15, 0.30, 0.68)),
            (0.72, (0.24, 0.45, 0.82)),
            (0.92, (0.52, 0.70, 0.94)),
            (1.00, (0.82, 0.90, 0.99)),
        ],
        "ice_cyan": [
            (0.00, (0.40, 0.68, 0.74)),
            (0.40, (0.54, 0.80, 0.84)),
            (0.78, (0.68, 0.88, 0.90)),
            (1.00, (0.82, 0.94, 0.95)),
        ],
    }
    rgb = lerp_ramp(val, palettes[variant])

    # Subtle polar darkening/hood
    polar = smoothstep(0.68, 0.96, np.abs(lat) / (0.5 * np.pi))[..., None]
    hood_col = np.array([0.36, 0.40, 0.48], dtype=np.float32) if variant.startswith("gas") else np.array([0.28, 0.52, 0.68], dtype=np.float32)
    rgb = rgb * (1.0 - polar * 0.45) + hood_col * (polar * 0.45)

    # Anticyclonic storm ovals (Great Red Spot / Neptune Dark Spot / white ovals)
    n_storms = 1 if variant == "ice_cyan" else (2 if variant == "ice_azure" else 4)
    for s_i in range(n_storms):
        slat = float(rng.uniform(-0.55, 0.55))
        slon = float(rng.uniform(-np.pi, np.pi))
        rx = float(rng.uniform(0.14, 0.26))
        ry = rx * float(rng.uniform(0.45, 0.62))
        dlon = np.arctan2(np.sin(lon - slon), np.cos(lon - slon))
        dlat = lat - slat
        r2 = (dlon / rx) ** 2 + (dlat / ry) ** 2
        m = r2 < 2.2
        if not np.any(m):
            continue
        r = np.sqrt(r2[m])
        ang = np.arctan2(dlat[m] / ry, dlon[m] / rx) + (1.0 - np.clip(r, 0.0, 1.0)) * 3.8
        swirl_s = 0.5 + 0.5 * np.sin(ang * 2.0 + r * 6.0)
        alpha = np.exp(-(r ** 2.6) * 2.2) * (0.85 if s_i == 0 else 0.58)
        if variant == "gas_banded":
            scol = np.array([0.74, 0.27, 0.16], dtype=np.float32) if s_i == 0 else np.array([0.92, 0.88, 0.80], dtype=np.float32)
        elif variant == "gas_storm":
            scol = np.array([0.88, 0.24, 0.18], dtype=np.float32)
        elif variant == "ice_azure":
            scol = np.array([0.06, 0.12, 0.34], dtype=np.float32) if s_i == 0 else np.array([0.84, 0.92, 1.0], dtype=np.float32)
        else:
            scol = np.array([0.94, 0.88, 0.74], dtype=np.float32)
        blend = (alpha * (0.72 + 0.28 * swirl_s))[:, None]
        rgb[m] = rgb[m] * (1.0 - blend) + scol * blend

    return np.clip(rgb, 0.0, 1.0)


def gen_moon(
    x: np.ndarray, y: np.ndarray, z: np.ndarray, lat: np.ndarray, variant: str, seed: int
) -> np.ndarray:
    perm1 = _make_perm(seed)
    perm2 = _make_perm(seed + 89)

    if variant == "moon_cratered":
        maria = fbm3d(x, y, z, perm1, octaves=5, freq=1.6) * 0.5 + 0.5
        detail = fbm3d(x, y, z, perm2, octaves=6, freq=6.0) * 0.5 + 0.5
        craters, ejecta = stamp_craters(
            x, y, z, seed + 3,
            [(16, 0.09, 0.28, 0.42), (60, 0.03, 0.09, 0.26), (130, 0.012, 0.035, 0.16)],
            rays=True,
        )
        h = maria * 0.52 + detail * 0.16 + craters * 0.42
        rgb = lerp_ramp(np.clip(h + ejecta * 0.45, 0.0, 1.0), [
            (0.00, (0.20, 0.20, 0.21)),
            (0.32, (0.36, 0.35, 0.34)),
            (0.65, (0.58, 0.57, 0.55)),
            (1.00, (0.84, 0.83, 0.80)),
        ])
        return apply_relief_shading(rgb, h, strength=0.48)

    if variant == "moon_ice_cracked":
        # Europa / Enceladus: bright water-ice shell + crisp crisscrossing reddish-rust tectonic lineae
        wx = fbm3d(x + 1.5, y - 2.1, z + 0.4, perm2, octaves=4, freq=2.5) * 0.14
        wy = fbm3d(x - 0.8, y + 1.9, z - 2.4, perm2, octaves=4, freq=2.5) * 0.14
        wz = fbm3d(x + 2.2, y + 0.7, z + 1.8, perm2, octaves=4, freq=2.5) * 0.14
        _, e1, _ = voronoi_sphere_edges(x + wx, y + wy, z + wz, n_cells=24, seed=seed + 11)
        _, e2, _ = voronoi_sphere_edges(x - wx * 0.7, y + wy * 0.7, z - wz * 0.7, n_cells=38, seed=seed + 29)
        cracks1 = np.exp(-((e1) / 0.015) ** 2)
        cracks2 = np.exp(-((e2) / 0.010) ** 2) * 0.70
        lineae = np.clip(cracks1 + cracks2, 0.0, 1.0)
        ice_var = fbm3d(x, y, z, perm1, octaves=5, freq=3.0) * 0.5 + 0.5
        base_ice = lerp_ramp(ice_var, [
            (0.0, (0.72, 0.78, 0.85)),
            (0.5, (0.86, 0.90, 0.94)),
            (1.0, (0.96, 0.98, 1.00)),
        ])
        crack_col = np.array([0.56, 0.34, 0.22], dtype=np.float32)
        rgb = base_ice * (1.0 - lineae[..., None] * 0.68) + crack_col * (lineae[..., None] * 0.68)
        return apply_relief_shading(rgb, ice_var * 0.25 - lineae * 0.40, strength=0.35)

    if variant == "moon_volcanic":
        # Io: mottled sulfur yellows, chartreuse, orange-ochre, dark caldera pits + pyroclastic halos
        s1 = fbm3d(x, y, z, perm1, octaves=6, freq=2.6) * 0.5 + 0.5
        s2 = fbm3d(x + 3.4, y - 1.2, z + 2.7, perm2, octaves=5, freq=4.6) * 0.5 + 0.5
        craters, ejecta = stamp_craters(x, y, z, seed + 23, [(28, 0.022, 0.095, 0.32)], rays=True)
        calderas = smoothstep(0.16, 0.0, craters + 0.14)
        halos = np.clip(ejecta * 1.4, 0.0, 1.0)
        rgb = lerp_ramp(np.clip(s1 * 0.58 + s2 * 0.42, 0.0, 1.0), [
            (0.00, (0.44, 0.20, 0.07)),
            (0.26, (0.78, 0.48, 0.12)),
            (0.56, (0.91, 0.82, 0.26)),
            (0.84, (0.84, 0.86, 0.46)),
            (1.00, (0.96, 0.93, 0.74)),
        ])
        rgb = rgb * (1.0 - halos[..., None] * 0.48) + np.array([0.52, 0.18, 0.06], dtype=np.float32) * (halos[..., None] * 0.48)
        rgb = rgb * (1.0 - calderas[..., None] * 0.82) + np.array([0.11, 0.08, 0.06], dtype=np.float32) * (calderas[..., None] * 0.82)
        return apply_relief_shading(rgb, s1 * 0.35 + craters * 0.45, strength=0.30)

    # moon_haze (Titan: smooth golden-amber photochemical haze + polar vortex hood)
    haze = fbm3d(x * 1.4, y * 4.0, z * 1.4, perm1, octaves=5, freq=2.0) * 0.5 + 0.5
    band = 0.5 + 0.5 * np.sin(lat * 6.0 + haze * 1.4)
    v = np.clip(haze * 0.55 + band * 0.45, 0.0, 1.0)
    rgb = lerp_ramp(v, [
        (0.00, (0.58, 0.36, 0.14)),
        (0.45, (0.78, 0.55, 0.24)),
        (0.82, (0.89, 0.71, 0.38)),
        (1.00, (0.94, 0.82, 0.54)),
    ])
    hood = smoothstep(0.72, 0.95, np.abs(lat) / (0.5 * np.pi))[..., None]
    return rgb * (1.0 - hood * 0.38) + np.array([0.42, 0.32, 0.20], dtype=np.float32) * (hood * 0.38)


# ---------------------------------------------------------------------------
# Radial Ring Strip Generators (1024 x 64 RGBA)
# ---------------------------------------------------------------------------

def gen_ring_strip(style: str, w: int = 1024, h: int = 64, seed: int = 700) -> Image.Image:
    rng = np.random.default_rng(seed)
    u = np.linspace(0.0, 1.0, w, dtype=np.float32)
    # Multi-frequency radial ringlets
    ringlets = (
        0.45
        + 0.22 * np.sin(u * 48.0 + rng.uniform(0, 6))
        + 0.16 * np.sin(u * 135.0 + rng.uniform(0, 6))
        + 0.10 * np.sin(u * 340.0 + rng.uniform(0, 6))
        + 0.07 * np.sin(u * 780.0 + rng.uniform(0, 6))
    )
    ringlets = np.clip(ringlets, 0.0, 1.0)
    env = smoothstep(0.0, 0.05, u) * (1.0 - smoothstep(0.94, 1.0, u))

    if style == "saturn_icy":
        alpha = env * (0.28 + 0.72 * ringlets)
        # Cassini division + Encke gap
        alpha *= 1.0 - 0.92 * np.exp(-((u - 0.62) / 0.028) ** 2)
        alpha *= 1.0 - 0.85 * np.exp(-((u - 0.84) / 0.009) ** 2)
        alpha *= 0.45 + 0.55 * smoothstep(0.18, 0.28, u)
        rgb = lerp_ramp(ringlets, [(0.0, (0.64, 0.58, 0.48)), (0.5, (0.86, 0.82, 0.72)), (1.0, (0.98, 0.95, 0.88))])
    elif style == "ice_narrow":
        bands = (
            np.exp(-((u - 0.22) / 0.045) ** 2)
            + np.exp(-((u - 0.46) / 0.065) ** 2)
            + np.exp(-((u - 0.74) / 0.055) ** 2)
            + 0.65 * np.exp(-((u - 0.90) / 0.022) ** 2)
        )
        alpha = np.clip(bands * (0.45 + 0.55 * ringlets), 0.0, 1.0) * env
        rgb = lerp_ramp(ringlets, [(0.0, (0.58, 0.74, 0.90)), (0.6, (0.82, 0.92, 0.99)), (1.0, (0.96, 0.99, 1.0))])
    elif style == "dust_gossamer":
        alpha = env * (0.18 + 0.36 * ringlets) * (0.6 + 0.4 * np.sin(u * 14.0) ** 2)
        rgb = lerp_ramp(ringlets, [(0.0, (0.52, 0.40, 0.30)), (0.5, (0.76, 0.62, 0.48)), (1.0, (0.90, 0.78, 0.64))])
    elif style == "dark_carbon":
        alpha = env * (0.20 + 0.62 * ringlets)
        alpha *= 1.0 - 0.94 * np.exp(-((u - 0.38) / 0.032) ** 2)
        alpha *= 1.0 - 0.88 * np.exp(-((u - 0.71) / 0.020) ** 2)
        rgb = lerp_ramp(ringlets, [(0.0, (0.24, 0.23, 0.26)), (0.5, (0.42, 0.40, 0.44)), (1.0, (0.62, 0.60, 0.64))])
    else:  # amber_broad
        alpha = env * (0.30 + 0.70 * ringlets)
        alpha *= 1.0 - 0.90 * np.exp(-((u - 0.54) / 0.025) ** 2)
        alpha *= 1.0 - 0.78 * np.exp(-((u - 0.79) / 0.014) ** 2)
        rgb = lerp_ramp(ringlets, [(0.0, (0.58, 0.34, 0.18)), (0.5, (0.84, 0.58, 0.34)), (1.0, (0.96, 0.80, 0.58))])

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[:, :, :3] = np.clip(rgb[None, :, :] * 255.0, 0, 255).astype(np.uint8)
    rgba[:, :, 3] = np.clip(alpha[None, :] * 255.0, 0, 255).astype(np.uint8)
    return Image.fromarray(rgba, mode="RGBA")


# ---------------------------------------------------------------------------
# Registry & Main Driver
# ---------------------------------------------------------------------------

ARCHETYPES: list[tuple[str, str, int]] = [
    # Class M
    ("m_continental", "class_m", 101),
    ("m_archipelago", "class_m", 102),
    ("m_ocean", "class_m", 103),
    ("m_arid", "class_m", 104),
    ("m_tundra", "class_m", 105),
    # Rocky
    ("rock_scorched", "rocky", 201),
    ("rock_lava", "rocky", 202),
    ("rock_hothouse", "rocky", 203),
    ("rock_desert", "rocky", 204),
    ("rock_ice", "rocky", 205),
    # Gas & Ice Giants
    ("gas_banded", "gas", 301),
    ("gas_golden", "gas", 302),
    ("gas_storm", "gas", 303),
    ("gas_hot", "gas", 304),
    ("ice_azure", "gas", 305),
    ("ice_cyan", "gas", 306),
    # Moons
    ("moon_cratered", "moon", 401),
    ("moon_ice_cracked", "moon", 402),
    ("moon_volcanic", "moon", 403),
    ("moon_haze", "moon", 404),
]

RING_STYLES = [
    ("saturn_icy", 701),
    ("ice_narrow", 702),
    ("dust_gossamer", 703),
    ("dark_carbon", 704),
    ("amber_broad", 705),
]


def build_contact_sheet(thumbs: list[tuple[str, Image.Image]], rings: list[tuple[str, Image.Image]]) -> None:
    SHEET_PATH.parent.mkdir(parents=True, exist_ok=True)
    cols = 4
    tw, th = 320, 160
    pad = 12
    lbl_h = 22
    rows = (len(thumbs) + cols - 1) // cols
    ring_h = 44 * len(rings) + 24
    sheet_w = cols * (tw + pad) + pad
    sheet_h = rows * (th + lbl_h + pad) + pad + ring_h

    sheet = Image.new("RGB", (sheet_w, sheet_h), (14, 16, 22))
    draw = ImageDraw.Draw(sheet)

    for idx, (name, img) in enumerate(thumbs):
        r, c = divmod(idx, cols)
        ox = pad + c * (tw + pad)
        oy = pad + r * (th + lbl_h + pad)
        sheet.paste(img.resize((tw, th), Image.Resampling.LANCZOS), (ox, oy))
        draw.text((ox + 4, oy + th + 3), name, fill=(220, 230, 245))

    ry = rows * (th + lbl_h + pad) + pad + 8
    for rname, rimg in rings:
        # Composite ring alpha over dark space background
        bg = Image.new("RGBA", (sheet_w - 2 * pad - 140, 28), (18, 22, 32, 255))
        strip = rimg.resize(bg.size, Image.Resampling.LANCZOS)
        comp = Image.alpha_composite(bg, strip).convert("RGB")
        draw.text((pad, ry + 6), f"ring_{rname}", fill=(220, 210, 175))
        sheet.paste(comp, (pad + 140, ry))
        ry += 40

    sheet.save(SHEET_PATH)
    print(f"Saved contact sheet -> {SHEET_PATH}")


def build_spectral_sheet(x: np.ndarray, y: np.ndarray, z: np.ndarray, lat: np.ndarray) -> None:
    """Render a 3x2 comparison sheet showing Class M foliage across Sol, K2, A1, F5, M2, and M5 stars."""
    specs = [
        ("G2 // Sol / Alpha Cen A", "G2", 101),
        ("K2 // Epsilon Eridani / Alpha Cen B", "K2", 1101),
        ("A1 // Sirius A / Altair", "A1", 2101),
        ("F5 // Procyon", "F5", 3101),
        ("M2 // Lalande 21185 / Proxima", "M2", 4101),
        ("M5 // Barnard's Star / Wolf 359", "M5", 5101),
    ]
    cols, tw, th, pad, lbl_h = 3, 400, 200, 12, 22
    rows = 2
    sheet = Image.new("RGB", (cols * (tw + pad) + pad, rows * (th + lbl_h + pad) + pad), (14, 16, 22))
    draw = ImageDraw.Draw(sheet)
    for idx, (label, sp, sd) in enumerate(specs):
        rgb = gen_class_m(x, y, z, lat, "m_continental", sd, spect=sp)
        img = Image.fromarray(np.clip(rgb * 255.0, 0, 255).astype(np.uint8), mode="RGB")
        r, c = divmod(idx, cols)
        ox, oy = pad + c * (tw + pad), pad + r * (th + lbl_h + pad)
        sheet.paste(img.resize((tw, th), Image.Resampling.LANCZOS), (ox, oy))
        draw.text((ox + 4, oy + th + 3), label, fill=(225, 232, 245))
    out = PROJECT / "docs" / "screens" / "spectral_foliage_preview.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out)
    print(f"Saved spectral foliage sheet -> {out}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", action="store_true", help="Fast 512x256 pass")
    ap.add_argument("--only", nargs="*", help="Only bake specific archetype names")
    ap.add_argument("--variants", action="store_true", help="Bake extra unique seed variants (_1, _2) for planet diversity")
    ap.add_argument("--spectral-sheet", action="store_true", help="Render fast 512x256 spectral foliage comparison sheet")
    ap.add_argument("--heightmap", type=str, help="Bake a custom lore planet from a grayscale equirectangular heightmap")
    ap.add_argument("--out", type=str, help="Output path for --heightmap mode")
    ap.add_argument("--spect", type=str, default="G2", help="Host star spectral class for foliage (G2, K2, A1, F5, M2, M5)")
    ap.add_argument("--sea-level", type=float, default=0.03, help="Sea level threshold [0..1] for --heightmap mode")
    ap.add_argument("--clouds", type=float, default=0.34, help="Wispy orbital cloud opacity [0..1] for --heightmap mode")
    args = ap.parse_args()

    if args.heightmap:
        w, h = (512, 256) if args.preview else (2048, 1024)
        hm_path = Path(args.heightmap)
        out_path = Path(args.out) if args.out else (OUT_DIR / f"2k_{hm_path.stem}.jpg")
        out_path.parent.mkdir(parents=True, exist_ok=True)
        t0 = time.time()
        rgb = gen_from_heightmap(hm_path, w, h, sea_level=args.sea_level, spect=args.spect, cloud_opacity=args.clouds)
        img = Image.fromarray(np.clip(rgb * 255.0, 0, 255).astype(np.uint8), mode="RGB")
        img.save(out_path, quality=93, optimize=True)
        print(f"Baked {w}x{h} lore planet -> {out_path} in {time.time() - t0:.1f}s")
        return

    if args.spectral_sheet:
        xs, ys, zs, lats, _ = sphere_coords(512, 256)
        build_spectral_sheet(xs, ys, zs, lats)
        return

    w, h = (512, 256) if args.preview else (2048, 1024)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    print(f"Baking {w}x{h} spherical textures into {OUT_DIR} ...")

    t0 = time.time()
    x, y, z, lat, lon = sphere_coords(w, h)
    thumbs: list[tuple[str, Image.Image]] = []

    for name, cat, base_seed in ARCHETYPES:
        if args.only and name not in args.only:
            continue
        var_indices = [1, 2] if (args.variants and cat == "class_m") else ([1] if args.variants else [0])
        for v_idx in var_indices:
            ts = time.time()
            seed = base_seed + v_idx * 997
            if cat == "class_m":
                rgb = gen_class_m(x, y, z, lat, name, seed)
            elif cat == "rocky":
                rgb = gen_rocky(x, y, z, lat, name, seed)
            elif cat == "gas":
                rgb = gen_gas_giant(x, y, z, lat, lon, name, seed)
            else:
                rgb = gen_moon(x, y, z, lat, name, seed)

            img = Image.fromarray(np.clip(rgb * 255.0, 0, 255).astype(np.uint8), mode="RGB")
            suffix = "" if v_idx == 0 else f"_{v_idx}"
            out_path = OUT_DIR / f"2k_{name}{suffix}.jpg"
            img.save(out_path, quality=92, optimize=True)
            if v_idx == 0:
                thumbs.append((name, img))
            print(f"  [{time.time() - ts:4.1f}s] {out_path.name}")

    ring_imgs: list[tuple[str, Image.Image]] = []
    if not args.variants:
        for rname, rseed in RING_STYLES:
            rimg = gen_ring_strip(rname, w=1024, h=64, seed=rseed)
            rpath = OUT_DIR / f"ring_{rname}.png"
            rimg.save(rpath)
            ring_imgs.append((rname, rimg))
            print(f"  [ring] {rpath.name}")

    if thumbs:
        build_contact_sheet(thumbs, ring_imgs)
    print(f"Done in {time.time() - t0:.1f}s.")


if __name__ == "__main__":
    main()
