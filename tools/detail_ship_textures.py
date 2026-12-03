#!/usr/bin/env python3
"""
Procedural studio-miniature texture detailing for 2kSpace GLB ships.

Preserves 100% of the ship's geometry (vertices, normals, UVs, nodes, hierarchy)
and upgrades the baked UV atlas textures from noisy 512px blocks to crisp
1024px/2048px 4-map PBR sets (BaseColor, Tangent Normal, MetallicRoughness, Emissive):

  - Quiet ceramic armor plates with coherent per-panel tonal & roughness variation
  - Symmetric 3D hull-aligned panel seams, bulkheads, & beveled normal-map grooves
  - Concentrated aft engine/thruster louvers, mechanical grilles, hatches, & rivets
  - Mesh-topology convex edge wear & concave crevice AO / grime
  - Dedicated Emissive map with scale-appropriate lit deck windows, sensor pips, & vent glows
  - Clean 8px UV island margin dilation to prevent mipmap seam bleeding

Usage:
    python3 tools/detail_ship_textures.py \
        "ships/Fleet Chamfer Review/GLB/wedge.glb" \
        "ships/Texture Detail Study/gemini_detailed.glb" \
        --profile coalition --size 1024
"""

from __future__ import annotations

import argparse
import io
import json
import math
import struct
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter


# ---------------------------------------------------------------------------
# GLB Binary Read / Write Helpers (Geometry-Preserving)
# ---------------------------------------------------------------------------

def load_glb(path: Path) -> tuple[dict, bytes]:
    data = path.read_bytes()
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        raise ValueError(f"Not a valid GLB file: {path}")
    json_len, json_type = struct.unpack_from("<II", data, 12)
    gltf = json.loads(data[20 : 20 + json_len].decode("utf-8"))
    bin_off = 20 + json_len
    bin_chunk = b""
    if bin_off + 8 <= len(data):
        bin_len, bin_type = struct.unpack_from("<II", data, bin_off)
        bin_chunk = data[bin_off + 8 : bin_off + 8 + bin_len]
    return gltf, bin_chunk


def save_glb(path: Path, gltf: dict, bin_chunk: bytes) -> None:
    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    json_pad = (4 - (len(json_bytes) % 4)) % 4
    json_bytes += b" " * json_pad

    bin_pad = (4 - (len(bin_chunk) % 4)) % 4
    bin_bytes = bin_chunk + (b"\x00" * bin_pad)

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
    header = struct.pack("<4sII", b"glTF", 2, total_len)
    json_hdr = struct.pack("<II", len(json_bytes), 0x4E4F534A)
    bin_hdr = struct.pack("<II", len(bin_bytes), 0x004E4942)

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + json_hdr + json_bytes + bin_hdr + bin_bytes)


COMP_DTYPE = {
    5120: np.int8,
    5121: np.uint8,
    5122: np.int16,
    5123: np.uint16,
    5125: np.uint32,
    5126: np.float32,
}
TYPE_COUNTS = {
    "SCALAR": 1,
    "VEC2": 2,
    "VEC3": 3,
    "VEC4": 4,
    "MAT4": 16,
}


def read_accessor(gltf: dict, bin_chunk: bytes, acc_idx: int) -> np.ndarray:
    acc = gltf["accessors"][acc_idx]
    bv = gltf["bufferViews"][acc["bufferView"]]
    dtype = np.dtype(COMP_DTYPE[acc["componentType"]])
    ncomp = TYPE_COUNTS[acc["type"]]
    count = acc["count"]
    offset = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    stride = bv.get("byteStride", dtype.itemsize * ncomp)
    elem_bytes = dtype.itemsize * ncomp
    if stride == elem_bytes:
        arr = np.frombuffer(bin_chunk, dtype=dtype, count=count * ncomp, offset=offset)
        return arr.reshape((count, ncomp)) if ncomp > 1 else arr.copy()
    out = np.empty((count, ncomp), dtype=dtype)
    for i in range(count):
        pos = offset + i * stride
        out[i] = np.frombuffer(bin_chunk, dtype=dtype, count=ncomp, offset=pos)
    return out if ncomp > 1 else out.reshape((count,))


def extract_image(gltf: dict, bin_chunk: bytes, img_idx: int) -> Image.Image:
    img = gltf["images"][img_idx]
    bv = gltf["bufferViews"][img["bufferView"]]
    off = bv.get("byteOffset", 0)
    raw = bin_chunk[off : off + bv["byteLength"]]
    return Image.open(io.BytesIO(raw)).convert("RGB")


def append_png_to_glb(gltf: dict, bin_buf: bytearray, pil_img: Image.Image, name: str) -> int:
    """Append a PNG image to the GLB binary buffer, creating bufferView + image + texture.
    Returns the new texture index."""
    bio = io.BytesIO()
    pil_img.save(bio, format="PNG", optimize=True)
    raw = bio.getvalue()

    pad = (4 - (len(bin_buf) % 4)) % 4
    if pad:
        bin_buf.extend(b"\x00" * pad)

    byte_offset = len(bin_buf)
    bin_buf.extend(raw)

    bv_idx = len(gltf["bufferViews"])
    gltf["bufferViews"].append({
        "buffer": 0,
        "byteOffset": byte_offset,
        "byteLength": len(raw),
    })

    img_idx = len(gltf["images"])
    gltf["images"].append({
        "bufferView": bv_idx,
        "mimeType": "image/png",
        "name": name,
    })

    tex_idx = len(gltf["textures"])
    tex_entry = {"source": img_idx}
    if gltf.get("samplers"):
        tex_entry["sampler"] = 0
    gltf["textures"].append(tex_entry)
    return tex_idx


# ---------------------------------------------------------------------------
# Mesh Geometry, Crease Curvature & UV Rasterization
# ---------------------------------------------------------------------------

def detect_ship_axes(positions: np.ndarray) -> tuple[int, int, int, float]:
    """Return (lat_axis, lon_axis, up_axis, lon_sign) where:
      - lat_axis is X (0, symmetric port/starboard)
      - lon_axis is the longest axis (1 or 2)
      - up_axis is the remaining axis
      - lon_sign is +1 if nose is at +lon, -1 if nose is at -lon
    """
    ext = positions.max(axis=0) - positions.min(axis=0)
    lat_axis = 0
    if ext[1] >= ext[2]:
        lon_axis, up_axis = 1, 2
    else:
        lon_axis, up_axis = 2, 1

    # Heuristic: nose is narrower than aft (compare lateral width at top 15% vs bottom 15%)
    lmin, lmax = positions[:, lon_axis].min(), positions[:, lon_axis].max()
    span = max(1e-4, lmax - lmin)
    hi_mask = positions[:, lon_axis] > lmin + 0.80 * span
    lo_mask = positions[:, lon_axis] < lmin + 0.20 * span
    w_hi = np.ptp(positions[hi_mask, lat_axis]) if hi_mask.any() else 1.0
    w_lo = np.ptp(positions[lo_mask, lat_axis]) if lo_mask.any() else 1.0
    lon_sign = 1.0 if w_hi <= w_lo else -1.0
    return lat_axis, lon_axis, up_axis, lon_sign


def compute_vertex_curvature(verts: np.ndarray, tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Compute per-vertex convex (ridge) and concave (cavity) scores in [0, 1]
    from dihedral angles between adjacent triangles sharing an edge."""
    n_verts = len(verts)
    v0 = verts[tris[:, 0]]
    v1 = verts[tris[:, 1]]
    v2 = verts[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    fn_len = np.linalg.norm(fn, axis=1, keepdims=True)
    fn = fn / np.maximum(fn_len, 1e-8)
    centers = (v0 + v1 + v2) / 3.0

    # Quantize vertex positions to weld split-normal vertices for edge adjacency
    q = np.round(verts * 200.0).astype(np.int64)
    # Build edge -> list of (tri_idx, original_va, original_vb)
    edge_map: dict[tuple[tuple[int, int, int], tuple[int, int, int]], list[tuple[int, int, int]]] = {}
    for ti in range(len(tris)):
        a, b, c = int(tris[ti, 0]), int(tris[ti, 1]), int(tris[ti, 2])
        for u, v in ((a, b), (b, c), (c, a)):
            qu = (int(q[u, 0]), int(q[u, 1]), int(q[u, 2]))
            qv = (int(q[v, 0]), int(q[v, 1]), int(q[v, 2]))
            if qu == qv:
                continue
            key = (qu, qv) if qu < qv else (qv, qu)
            edge_map.setdefault(key, []).append((ti, u, v))

    convex = np.zeros(n_verts, dtype=np.float32)
    concave = np.zeros(n_verts, dtype=np.float32)

    for entries in edge_map.values():
        if len(entries) < 2:
            continue
        t0, u0, v0i = entries[0]
        t1, u1, v1i = entries[1]
        n0, n1 = fn[t0], fn[t1]
        dot = float(np.clip(np.dot(n0, n1), -1.0, 1.0))
        angle = math.acos(dot)
        if angle < 0.22:  # < ~12.5 degrees -> flat
            continue
        strength = min(1.0, (angle - 0.22) / 1.15)
        # Convex if vector from center0 to center1 points OPPOSITE to n0
        c_dir = centers[t1] - centers[t0]
        sign = float(np.dot(n0, c_dir))
        for _, ua, ub in entries:
            if sign < 0.0:
                convex[ua] = max(convex[ua], strength)
                convex[ub] = max(convex[ub], strength)
            else:
                concave[ua] = max(concave[ua], strength)
                concave[ub] = max(concave[ub], strength)

    return convex, concave


def rasterize_uv_buffers(
    prims_data: list[dict],
    size: int,
) -> dict[str, np.ndarray]:
    """Rasterize 3D positions, normals, tangent frames, curvature, and material class
    into (size, size) UV space using vectorized barycentric triangle rasterization."""
    pos_buf = np.zeros((size, size, 3), dtype=np.float32)
    nrm_buf = np.zeros((size, size, 3), dtype=np.float32)
    tan_buf = np.zeros((size, size, 3), dtype=np.float32)
    bit_buf = np.zeros((size, size, 3), dtype=np.float32)
    curv_buf = np.zeros((size, size, 2), dtype=np.float32)  # [convex, concave]
    mat_buf = np.zeros((size, size), dtype=np.int16)
    cov_buf = np.zeros((size, size), dtype=bool)

    for pd in prims_data:
        verts = pd["verts"]
        norms = pd["norms"]
        uvs = pd["uvs"]
        tris = pd["tris"]
        convex = pd["convex"]
        concave = pd["concave"]
        mat_id = pd["mat_class"]

        # glTF UV: u in [0,1] left->right, v in [0,1] top->bottom (matches PIL!)
        uv_px = np.empty_like(uvs)
        uv_px[:, 0] = uvs[:, 0] * (size - 1)
        uv_px[:, 1] = uvs[:, 1] * (size - 1)

        for ti in range(len(tris)):
            i0, i1, i2 = int(tris[ti, 0]), int(tris[ti, 1]), int(tris[ti, 2])
            p0, p1, p2 = uv_px[i0], uv_px[i1], uv_px[i2]

            x_min = max(0, int(math.floor(min(p0[0], p1[0], p2[0]))))
            x_max = min(size - 1, int(math.ceil(max(p0[0], p1[0], p2[0]))))
            y_min = max(0, int(math.floor(min(p0[1], p1[1], p2[1]))))
            y_max = min(size - 1, int(math.ceil(max(p0[1], p1[1], p2[1]))))
            if x_min > x_max or y_min > y_max:
                continue

            denom = (p1[1] - p2[1]) * (p0[0] - p2[0]) + (p2[0] - p1[0]) * (p0[1] - p2[1])
            if abs(denom) < 1e-8:
                continue
            inv_denom = 1.0 / denom

            xs = np.arange(x_min, x_max + 1, dtype=np.float32) + 0.5
            ys = np.arange(y_min, y_max + 1, dtype=np.float32) + 0.5
            gx, gy = np.meshgrid(xs, ys)

            w0 = ((p1[1] - p2[1]) * (gx - p2[0]) + (p2[0] - p1[0]) * (gy - p2[1])) * inv_denom
            w1 = ((p2[1] - p0[1]) * (gx - p2[0]) + (p0[0] - p2[0]) * (gy - p2[1])) * inv_denom
            w2 = 1.0 - w0 - w1

            inside = (w0 >= -1e-3) & (w1 >= -1e-3) & (w2 >= -1e-3)
            if not inside.any():
                continue

            # Compute per-triangle tangent and bitangent in 3D space
            dp1 = verts[i1] - verts[i0]
            dp2 = verts[i2] - verts[i0]
            duv1 = uvs[i1] - uvs[i0]
            duv2 = uvs[i2] - uvs[i0]
            r_det = duv1[0] * duv2[1] - duv1[1] * duv2[0]
            if abs(r_det) > 1e-10:
                r = 1.0 / r_det
                t_vec = (dp1 * duv2[1] - dp2 * duv1[1]) * r
                b_vec = (dp2 * duv1[0] - dp1 * duv2[0]) * r
            else:
                t_vec = np.array([1.0, 0.0, 0.0], dtype=np.float32)
                b_vec = np.array([0.0, 1.0, 0.0], dtype=np.float32)

            tn = np.linalg.norm(t_vec)
            bn = np.linalg.norm(b_vec)
            t_vec = t_vec / tn if tn > 1e-8 else np.array([1.0, 0.0, 0.0], dtype=np.float32)
            b_vec = b_vec / bn if bn > 1e-8 else np.array([0.0, 1.0, 0.0], dtype=np.float32)

            iy, ix = np.where(inside)
            py = y_min + iy
            px = x_min + ix
            a0 = w0[iy, ix][:, None]
            a1 = w1[iy, ix][:, None]
            a2 = w2[iy, ix][:, None]

            pos_buf[py, px] = a0 * verts[i0] + a1 * verts[i1] + a2 * verts[i2]
            nn = a0 * norms[i0] + a1 * norms[i1] + a2 * norms[i2]
            nn /= np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-8)
            nrm_buf[py, px] = nn
            tan_buf[py, px] = t_vec
            bit_buf[py, px] = b_vec
            curv_buf[py, px, 0] = (
                w0[iy, ix] * convex[i0] + w1[iy, ix] * convex[i1] + w2[iy, ix] * convex[i2]
            )
            curv_buf[py, px, 1] = (
                w0[iy, ix] * concave[i0] + w1[iy, ix] * concave[i1] + w2[iy, ix] * concave[i2]
            )
            mat_buf[py, px] = mat_id
            cov_buf[py, px] = True

    return {
        "pos": pos_buf,
        "nrm": nrm_buf,
        "tan": tan_buf,
        "bit": bit_buf,
        "curv": curv_buf,
        "mat": mat_buf,
        "cov": cov_buf,
    }


def dilate_margins(img_arr: np.ndarray, cov: np.ndarray, iters: int = 8) -> np.ndarray:
    """Pad UV island margins outward so mipmapping never bleeds black seams."""
    out = img_arr.copy()
    filled = cov.copy()
    for _ in range(iters):
        # 4-neighbor dilation
        up = np.roll(filled, 1, axis=0)
        dn = np.roll(filled, -1, axis=0)
        lt = np.roll(filled, 1, axis=1)
        rt = np.roll(filled, -1, axis=1)
        up[0, :] = False
        dn[-1, :] = False
        lt[:, 0] = False
        rt[:, -1] = False

        frontier = (~filled) & (up | dn | lt | rt)
        if not frontier.any():
            break

        acc = np.zeros_like(out, dtype=np.float32)
        cnt = np.zeros(filled.shape, dtype=np.float32)
        for src_mask, shift, axis in (
            (up, 1, 0),
            (dn, -1, 0),
            (lt, 1, 1),
            (rt, -1, 1),
        ):
            m = frontier & src_mask
            if m.any():
                shifted = np.roll(out, shift, axis=axis)
                acc[m] += shifted[m]
                cnt[m] += 1.0
        out[frontier] = (acc[frontier] / cnt[frontier, None]).astype(out.dtype)
        filled[frontier] = True
    return out


# ---------------------------------------------------------------------------
# Procedural Studio-Miniature Surface Synthesizer
# ---------------------------------------------------------------------------

def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def hash2d(ix: np.ndarray, iy: np.ndarray, seed: int = 17) -> np.ndarray:
    n = (ix.astype(np.int64) * 374761393 + iy.astype(np.int64) * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    n = n ^ (n >> 16)
    return (n.astype(np.float32) / 4294967295.0)


def value_noise_3d(x: np.ndarray, y: np.ndarray, z: np.ndarray, freq: float, seed: int = 11) -> np.ndarray:
    px = x * freq
    py = y * freq
    pz = z * freq
    ix = np.floor(px).astype(np.int64)
    iy = np.floor(py).astype(np.int64)
    iz = np.floor(pz).astype(np.int64)
    fx = px - ix
    fy = py - iy
    fz = pz - iz
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    uz = fz * fz * (3.0 - 2.0 * fz)

    def h(dx: int, dy: int, dz: int) -> np.ndarray:
        return hash2d(ix + dx + (iz + dz) * 131, iy + dy + (iz + dz) * 257, seed)

    c000 = h(0, 0, 0)
    c100 = h(1, 0, 0)
    c010 = h(0, 1, 0)
    c110 = h(1, 1, 0)
    c001 = h(0, 0, 1)
    c101 = h(1, 0, 1)
    c011 = h(0, 1, 1)
    c111 = h(1, 1, 1)

    c00 = c000 * (1.0 - ux) + c100 * ux
    c10 = c010 * (1.0 - ux) + c110 * ux
    c01 = c001 * (1.0 - ux) + c101 * ux
    c11 = c011 * (1.0 - ux) + c111 * ux
    c0 = c00 * (1.0 - uy) + c10 * uy
    c1 = c01 * (1.0 - uy) + c11 * uy
    return c0 * (1.0 - uz) + c1 * uz


def evaluate_surface_height_and_masks(
    lat: np.ndarray,
    lon: np.ndarray,
    up: np.ndarray,
    n_lat: np.ndarray,
    n_lon: np.ndarray,
    n_up: np.ndarray,
    lat_span: float,
    lon_span: float,
    up_span: float,
    is_white: np.ndarray,
    is_red: np.ndarray,
    is_dark: np.ndarray,
    profile: str,
) -> dict[str, np.ndarray]:
    """Evaluate 3D hull-aligned architectural panel lines, mechanical vents,
    rivet rows, access hatches, stripes, and lit window masks."""
    # Symmetric lateral coordinate (meters from centerline)
    alat = np.abs(lat)
    # Normalized [0, 1] longitudinal position: 0 = stern/aft, 1 = bow/nose
    lon_norm = np.clip((lon + 0.5 * lon_span) / max(1e-4, lon_span), 0.0, 1.0)
    up_norm = np.clip((up + 0.5 * up_span) / max(1e-4, up_span), 0.0, 1.0)
    lat_norm = np.clip(alat / max(1e-4, 0.5 * lat_span), 0.0, 1.0)

    # --- Family-specific pattern branches ---
    if profile == "ufo":
        # Radial / concentric polar coordinates around vertical axis (up)
        r = np.sqrt(lat * lat + lon * lon)
        r_max = max(1e-3, 0.5 * max(lat_span, lon_span))
        r_norm = np.clip(r / r_max, 0.0, 1.0)
        theta = np.arctan2(lon, lat)  # [-pi, pi]
        theta_norm = (theta + math.pi) / (2.0 * math.pi)  # [0, 1]

        # Concentric machined rings + 16 radial wedge plate seams
        u_ring = r_norm * 7.5
        u_sec = theta_norm * 16.0
        f_ring = np.abs((u_ring % 1.0) - 0.5)
        f_sec = np.abs((u_sec % 1.0) - 0.5)
        seam_ring = smoothstep(0.475, 0.494, f_ring)
        seam_sec = smoothstep(0.482, 0.496, f_sec) * smoothstep(0.14, 0.24, r_norm)
        primary_seam = np.clip(np.maximum(seam_ring, seam_sec), 0.0, 1.0)

        # Fine concentric micro-ribbing along upper dome / skirt transition
        rib_band = smoothstep(0.32, 0.40, r_norm) * (1.0 - smoothstep(0.68, 0.78, r_norm))
        slat_groove = smoothstep(0.45, 0.80, np.sin(r_norm * 70.0) * 0.5 + 0.5) * rib_band * 0.55

        # Subtle ring-sector tonal variation
        bay_r = np.floor(u_ring).astype(np.int64)
        bay_s = np.floor(u_sec).astype(np.int64)
        panel_tone = (hash2d(bay_r * 11, bay_s * 17, seed=211) - 0.5) * 2.0

        # Fine rivet rings near concentric seams
        rivet_dots = smoothstep(0.88, 0.97, np.sin(theta * 48.0) * 0.5 + 0.5) * smoothstep(0.42, 0.45, f_ring) * (1.0 - smoothstep(0.47, 0.49, f_ring))

        # Luminous cyan energy seam around the bell's skirt/waist ring!
        waist_glow = smoothstep(0.76, 0.82, r_norm) * (1.0 - smoothstep(0.84, 0.90, r_norm))
        dome_glow = (1.0 - smoothstep(0.18, 0.28, r_norm)) * smoothstep(0.45, 0.75, np.abs(n_up))
        aft_glow = np.clip(waist_glow * 0.95 + dome_glow * 0.65, 0.0, 1.0)

        height = -0.85 * primary_seam - 0.40 * slat_groove - 0.18 * rivet_dots
        return {
            "height": height,
            "primary_seam": primary_seam,
            "hatch_border": np.zeros_like(primary_seam),
            "hatch_box": np.zeros_like(primary_seam),
            "panel_tone": panel_tone,
            "louver_mask": rib_band * 0.45,
            "slat_groove": slat_groove,
            "rivet_dots": rivet_dots,
            "stripe_band": np.zeros_like(primary_seam),
            "window_mask": np.zeros_like(primary_seam),
            "aft_glow": aft_glow,
            "aft_zone": np.zeros_like(primary_seam),
        }

    if profile == "precursor":
        # Sacred geometric stepped filigree & radial contour seams
        r = np.sqrt(lat * lat + lon * lon + up * up)
        r_max = max(1e-3, 0.5 * max(lat_span, lon_span, up_span))
        r_norm = np.clip(r / r_max, 0.0, 1.0)

        # Geometric stepped contour bands radiating from core + crisp axial channels
        u_rad = r_norm * 10.0
        f_rad = np.abs((u_rad % 1.0) - 0.5)
        seam_rad = smoothstep(0.468, 0.492, f_rad)

        # Fine geometric chevron/inlay channels
        u_geo = (np.abs(lat) + np.abs(lon) + np.abs(up)) / max(1.0, r_max * 0.28)
        f_geo = np.abs((u_geo % 1.0) - 0.5)
        seam_geo = smoothstep(0.472, 0.494, f_geo)
        primary_seam = np.clip(np.maximum(seam_rad, seam_geo * 0.85), 0.0, 1.0)

        # Stepped sacred relief bars
        bay_r = np.floor(u_rad).astype(np.int64)
        bay_g = np.floor(u_geo).astype(np.int64)
        panel_tone = (hash2d(bay_r * 19, bay_g * 23, seed=313) - 0.5) * 2.0
        hatch_box = (hash2d(bay_r * 7, bay_g * 13, seed=317) > 0.65).astype(np.float32) * (1.0 - primary_seam)

        # Luminous golden-cyan energy conduits running along geometric seams near mid-wing
        conduit = smoothstep(0.478, 0.496, f_rad) * smoothstep(0.25, 0.35, r_norm) * (1.0 - smoothstep(0.82, 0.92, r_norm))
        aft_glow = np.clip(conduit * 0.90, 0.0, 1.0)

        height = -0.90 * primary_seam + 0.16 * hatch_box
        return {
            "height": height,
            "primary_seam": primary_seam,
            "hatch_border": np.zeros_like(primary_seam),
            "hatch_box": hatch_box,
            "panel_tone": panel_tone,
            "louver_mask": np.zeros_like(primary_seam),
            "slat_groove": np.zeros_like(primary_seam),
            "rivet_dots": np.zeros_like(primary_seam),
            "stripe_band": np.zeros_like(primary_seam),
            "window_mask": np.zeros_like(primary_seam),
            "aft_glow": aft_glow,
            "aft_zone": np.zeros_like(primary_seam),
        }

    if profile == "cockpit":
        # Fine cockpit interior console/shell panel seams, brushed metal grain, & fastener dimples
        plate_lon = max(0.32, lon_span / 9.0)
        plate_lat = max(0.32, lat_span / 9.0)
        plate_up = max(0.28, up_span / 7.0)
        u_lon = (lon + 0.5 * lon_span) / plate_lon
        u_lat = alat / plate_lat
        u_up = (up + 0.5 * up_span) / plate_up

        abs_nup = np.abs(n_up)
        abs_nlat = np.abs(n_lat)
        abs_nlon = np.abs(n_lon)
        dom_dorsal = (abs_nup >= abs_nlat) & (abs_nup >= abs_nlon)
        dom_side = (~dom_dorsal) & (abs_nlat >= abs_nlon)
        p_a = np.where(dom_dorsal, u_lon, np.where(dom_side, u_lon, u_lat))
        p_b = np.where(dom_dorsal, u_lat, np.where(dom_side, u_up, u_up))

        f_a = np.abs((p_a % 1.0) - 0.5)
        f_b = np.abs((p_b % 1.0) - 0.5)
        seam_w = 0.014
        primary_seam = np.clip(
            np.maximum(smoothstep(0.5 - seam_w, 0.5 - seam_w * 0.25, f_a),
                       smoothstep(0.5 - seam_w, 0.5 - seam_w * 0.25, f_b)),
            0.0, 1.0,
        )
        rivet_band = smoothstep(0.42, 0.45, f_a) * (1.0 - smoothstep(0.47, 0.49, f_a))
        rivet_dots = smoothstep(0.90, 0.98, np.sin(p_b * 18.0) * 0.5 + 0.5) * rivet_band
        bay_a = np.floor(p_a).astype(np.int64)
        bay_b = np.floor(p_b).astype(np.int64)
        panel_tone = (hash2d(bay_a * 13, bay_b * 29, seed=409) - 0.5) * 2.0
        height = -0.55 * primary_seam - 0.18 * rivet_dots
        return {
            "height": height,
            "primary_seam": primary_seam,
            "hatch_border": np.zeros_like(primary_seam),
            "hatch_box": np.zeros_like(primary_seam),
            "panel_tone": panel_tone,
            "louver_mask": np.zeros_like(primary_seam),
            "slat_groove": np.zeros_like(primary_seam),
            "rivet_dots": rivet_dots,
            "stripe_band": np.zeros_like(primary_seam),
            "window_mask": np.zeros_like(primary_seam),
            "aft_glow": np.zeros_like(primary_seam),
            "aft_zone": np.zeros_like(primary_seam),
        }

    # --- Human ship families (Coalition, Raptor, Sea-Bird, Mission) ---
    # Panel spacing scales gently with ship length (~2.0-2.6m plates)
    if profile == "seabird":
        plate_lon = max(1.3, lon_span / 13.0)
        plate_lat = max(1.2, lat_span / 12.0)
        plate_up = max(0.9, up_span / 5.5)
    elif profile == "raptor":
        plate_lon = max(1.8, lon_span / 10.0)
        plate_lat = max(1.5, lat_span / 10.0)
        plate_up = max(1.0, up_span / 4.0)
    else:
        plate_lon = max(1.6, lon_span / 11.0)
        plate_lat = max(1.4, lat_span / 10.0)
        plate_up = max(1.0, up_span / 4.5)

    # Primary structural bulkhead & stringer grid
    u_lon = (lon + 0.5 * lon_span) / plate_lon
    u_lat = alat / plate_lat
    u_up = (up + 0.5 * up_span) / plate_up

    # Project cleanly by dominant face normal so flat wings/decks NEVER flicker across Z boundaries
    abs_nup = np.abs(n_up)
    abs_nlat = np.abs(n_lat)
    abs_nlon = np.abs(n_lon)
    dom_dorsal = (abs_nup >= abs_nlat) & (abs_nup >= abs_nlon)
    dom_side = (~dom_dorsal) & (abs_nlat >= abs_nlon)

    # Smooth planar coordinates (p_a, p_b) per dominant face direction
    p_a = np.where(dom_dorsal, u_lon, np.where(dom_side, u_lon, u_lat))
    p_b = np.where(dom_dorsal, u_lat, np.where(dom_side, u_up, u_up))

    bay_a = np.floor(p_a).astype(np.int64)
    bay_b = np.floor(p_b).astype(np.int64)

    # Subtle aerospace staggered skin seams
    stagger = ((bay_b % 2) * 0.42).astype(np.float32)
    f_a = np.abs(((p_a + stagger) % 1.0) - 0.5)
    f_b = np.abs((p_b % 1.0) - 0.5)

    # Crisp fine seam grooves (f_a, f_b == 0.5 right on the seam, 0.0 at panel center)
    seam_w = 0.016
    seam_a = smoothstep(0.5 - seam_w, 0.5 - seam_w * 0.25, f_a)
    seam_b = smoothstep(0.5 - seam_w, 0.5 - seam_w * 0.25, f_b)
    primary_seam = np.clip(np.maximum(seam_a, seam_b), 0.0, 1.0)

    # Secondary sub-panel hatches (only on ~28% of bays so broad armor stays quiet!)
    bay_a_stag = np.floor(p_a + stagger).astype(np.int64)
    panel_id = hash2d(bay_a_stag * 3, bay_b * 5, seed=42)
    has_subhatch = (panel_id > 0.72).astype(np.float32)
    hatch_box = (
        (1.0 - smoothstep(0.24, 0.28, f_a))
        * (1.0 - smoothstep(0.22, 0.26, f_b))
        * has_subhatch
    )
    hatch_border = (
        smoothstep(0.20, 0.235, np.maximum(f_a, f_b))
        * (1.0 - smoothstep(0.255, 0.285, np.maximum(f_a, f_b)))
        * has_subhatch
    )

    # Per-panel coherent tonal variation (clean Gunpla/Star Trek plate tint, zero Z-flicker!)
    panel_tone = (hash2d(bay_a_stag * 13, bay_b * 29, seed=101) - 0.5) * 2.0

    w_dorsal = np.clip(abs_nup, 0.0, 1.0)
    w_side = np.clip(abs_nlat, 0.0, 1.0)

    # Concentrated mechanical louvers / radiator grilles:
    # 1) Dark metal recessed mechanical bays (is_dark)
    # 2) Narrow dorsal intake/radiator vents near wing roots & aft spine
    aft_zone = 1.0 - smoothstep(0.14, 0.24, lon_norm)
    intake_zone = (
        smoothstep(0.24, 0.29, lon_norm)
        * (1.0 - smoothstep(0.48, 0.54, lon_norm))
        * smoothstep(0.19, 0.24, lat_norm)
        * (1.0 - smoothstep(0.32, 0.37, lat_norm))
        * smoothstep(0.65, 0.85, w_dorsal)
        * is_white.astype(np.float32)
    )
    louver_mask = np.clip(
        np.maximum(is_dark.astype(np.float32) * 0.85, intake_zone * 0.90),
        0.0,
        1.0,
    )
    # Crisp parallel louver slats along longitudinal axis (scaled cleanly to avoid aliasing)
    slat_wave = np.sin(lon * 9.5) * 0.5 + 0.5
    slat_groove = smoothstep(0.45, 0.78, slat_wave) * louver_mask

    # Subtle rivet/fastener dimples near primary panel seams
    rivet_band = smoothstep(0.41, 0.44, f_a) * (1.0 - smoothstep(0.46, 0.48, f_a))
    rivet_dots = smoothstep(0.88, 0.97, np.sin(alat * 14.0) * 0.5 + 0.5) * rivet_band * (1.0 - is_dark)

    # Coalition / Free-Trader technical accent stripe (crisp twin pinstripe along dorsal/ventral hull)
    stripe_band = (
        smoothstep(0.11, 0.122, lat_norm)
        * (1.0 - smoothstep(0.136, 0.148, lat_norm))
        * smoothstep(0.24, 0.30, lon_norm)
        * (1.0 - smoothstep(0.76, 0.82, lon_norm))
        * smoothstep(0.60, 0.80, abs_nup)
        * is_white.astype(np.float32)
    )

    # Illuminated deck windows / portholes (Emissive!)
    # Placed strictly on side-facing or slightly-angled upper-hull flanks, mid-to-forward hull
    side_facing = smoothstep(0.32, 0.62, w_side) * (1.0 - smoothstep(0.55, 0.85, np.abs(n_up)))
    win_lon_band = smoothstep(0.34, 0.42, lon_norm) * (1.0 - smoothstep(0.76, 0.84, lon_norm))
    win_up_band = smoothstep(0.42, 0.52, up_norm) * (1.0 - smoothstep(0.78, 0.88, up_norm))

    # Neat horizontal row of tiny rectangular portholes (spaced every ~1.25m)
    win_u = ((lon + 0.5 * lon_span) / 1.15) % 1.0
    win_v = (up_norm - 0.58) * 14.0
    win_cell = np.floor((lon + 0.5 * lon_span) / 1.15).astype(np.int64)
    win_lit = (hash2d(win_cell, np.zeros_like(win_cell), seed=77) > 0.28).astype(np.float32)
    win_rect = (
        smoothstep(0.24, 0.30, win_u)
        * (1.0 - smoothstep(0.68, 0.74, win_u))
        * (1.0 - smoothstep(0.30, 0.45, np.abs(win_v)))
        * win_lit
    )
    window_mask = win_rect * side_facing * win_lon_band * win_up_band * (1.0 - is_red.astype(np.float32))

    # Aft vent subtle cyan/amber inner glow
    aft_glow = (
        (1.0 - smoothstep(0.06, 0.14, lon_norm))
        * smoothstep(0.70, 0.92, slat_wave)
        * is_dark.astype(np.float32)
        * (1.0 - smoothstep(0.65, 0.85, np.abs(n_up)))
    )

    # Combine into scalar heightfield H in [-1, 1]
    height = (
        -0.85 * primary_seam
        - 0.45 * hatch_border
        + 0.12 * hatch_box
        - 0.65 * slat_groove
        - 0.22 * rivet_dots
    )

    return {
        "height": height,
        "primary_seam": primary_seam,
        "hatch_border": hatch_border,
        "hatch_box": hatch_box,
        "panel_tone": panel_tone,
        "louver_mask": louver_mask,
        "slat_groove": slat_groove,
        "rivet_dots": rivet_dots,
        "stripe_band": stripe_band,
        "window_mask": window_mask,
        "aft_glow": aft_glow,
        "aft_zone": aft_zone,
    }


def synthesize_pbr_maps(
    bufs: dict[str, np.ndarray],
    orig_color_img: Image.Image,
    lat_axis: int,
    lon_axis: int,
    up_axis: int,
    lon_sign: float,
    profile: str,
    size: int,
) -> tuple[Image.Image, Image.Image, Image.Image, Image.Image]:
    """Synthesize crisp (BaseColor, Normal, MetallicRoughness, Emissive) PNG maps."""
    cov = bufs["cov"]
    pos = bufs["pos"]
    nrm = bufs["nrm"]
    tan = bufs["tan"]
    bit = bufs["bit"]
    curv = bufs["curv"]
    convex = curv[:, :, 0]
    concave = curv[:, :, 1]

    # Upsample original baked color and lightly median-denoise to remove 512px pixel speckles
    # while keeping crisp paint-zone boundaries (white ceramic vs red accent vs dark metal)
    orig_up = orig_color_img.resize((size, size), Image.Resampling.BILINEAR)
    orig_clean = orig_up.filter(ImageFilter.MedianFilter(size=5))
    orig_rgb = np.asarray(orig_clean, dtype=np.float32) / 255.0

    # Classify surface paint zones from the cleaned original color
    lum = 0.299 * orig_rgb[:, :, 0] + 0.587 * orig_rgb[:, :, 1] + 0.114 * orig_rgb[:, :, 2]
    redness = orig_rgb[:, :, 0] - 0.5 * (orig_rgb[:, :, 1] + orig_rgb[:, :, 2])
    is_red = (redness > 0.14) & (orig_rgb[:, :, 0] > 0.35)
    is_dark = (~is_red) & (lum < 0.46)
    is_white = (~is_red) & (~is_dark)

    # Extract oriented 3D hull coordinates in meters
    valid_pos = pos[cov]
    pmin = valid_pos.min(axis=0)
    pmax = valid_pos.max(axis=0)
    center = 0.5 * (pmin + pmax)
    span = np.maximum(pmax - pmin, 1e-3)

    lat = pos[:, :, lat_axis] - center[lat_axis]
    lon = (pos[:, :, lon_axis] - center[lon_axis]) * lon_sign
    up = pos[:, :, up_axis] - center[up_axis]

    n_lat = nrm[:, :, lat_axis]
    n_lon = nrm[:, :, lon_axis] * lon_sign
    n_up = nrm[:, :, up_axis]

    # Evaluate heightfield & architectural masks
    surf = evaluate_surface_height_and_masks(
        lat, lon, up, n_lat, n_lon, n_up,
        float(span[lat_axis]), float(span[lon_axis]), float(span[up_axis]),
        is_white, is_red, is_dark, profile,
    )

    # Fine 3D weathering & micro-grain noise (coherent across UV islands!)
    grain = value_noise_3d(lat, lon, up, freq=1.8, seed=31)
    fine_wear = value_noise_3d(lat, lon, up, freq=5.5, seed=73)
    streak = value_noise_3d(lat * 2.5, lon * 0.35, up * 2.5, freq=1.6, seed=91)

    # --- 1. BASE COLOR ---
    if profile in ("coalition", "mission"):
        # Clean, bright studio palette per paint zone (eliminating muddy brick speckles)
        ceramic_col = np.array([0.92, 0.93, 0.95], dtype=np.float32)
        red_col = np.array([0.82, 0.18, 0.16], dtype=np.float32)
        dark_col = np.array([0.21, 0.24, 0.30], dtype=np.float32)
        titanium_col = np.array([0.58, 0.62, 0.68], dtype=np.float32)

        base = np.zeros((size, size, 3), dtype=np.float32)
        base[is_white] = ceramic_col
        base[is_red] = red_col
        base[is_dark] = dark_col
        base = 0.82 * base + 0.18 * orig_rgb
    else:
        # Preserve each family's own cleaned livery palette (Raptor sage, Sea-Bird khaki/ochre,
        # UFO cast ceramic/metal, Precursor ivory/gold/basalt) with crisp studio clarity!
        base = orig_rgb.copy()
        titanium_col = np.array([0.62, 0.65, 0.68], dtype=np.float32)
        if profile == "raptor":
            # Slightly deepen dark metal recesses and enrich predator celadon-slate contrast
            base = np.where(is_dark[:, :, None], base * np.array([0.78, 0.82, 0.86], dtype=np.float32), base * 1.04)
        elif profile == "seabird":
            # Industrial matte khaki/ochre with crisp dark steel frames
            base = np.where(is_dark[:, :, None], base * 0.82, base * 1.03)
        elif profile == "precursor":
            # Detect antique gold zones (warm yellow-gold hue) for burnished metallic sheen
            is_gold = (orig_rgb[:, :, 0] > 0.55) & (orig_rgb[:, :, 1] > 0.42) & ((orig_rgb[:, :, 0] - orig_rgb[:, :, 2]) > 0.18)
            base = np.where(is_gold[:, :, None], base * np.array([1.08, 1.02, 0.86], dtype=np.float32), base)
            titanium_col = np.array([0.92, 0.78, 0.44], dtype=np.float32)
        elif profile == "ufo":
            base = base * 1.04
            titanium_col = np.array([0.82, 0.86, 0.90], dtype=np.float32)
        elif profile == "cockpit":
            # Keep original cockpit albedo markings sharp (use un-median-blurred orig_up!)
            base = np.asarray(orig_up, dtype=np.float32) / 255.0
            titanium_col = np.array([0.62, 0.65, 0.70], dtype=np.float32)

    # Coherent per-panel tonal variation (subtle plate tint, never noisy speckles!)
    if profile == "raptor":
        tone_amp = np.where(is_white, 0.085, 0.045)
    elif profile == "seabird":
        tone_amp = np.where(is_white, 0.075, 0.050)
    elif profile == "precursor":
        tone_amp = np.full((size, size), 0.055, dtype=np.float32)
    elif profile == "cockpit":
        tone_amp = np.full((size, size), 0.025, dtype=np.float32)
    else:
        tone_amp = np.where(is_white, 0.045, np.where(is_dark, 0.035, 0.025))
    base *= (1.0 + surf["panel_tone"][:, :, None] * tone_amp[:, :, None])

    # Subtle hull-aligned technical accent stripe on dorsal ceramic
    if profile == "coalition":
        stripe_col = np.array([0.78, 0.16, 0.15], dtype=np.float32)
    elif profile == "mission":
        stripe_col = np.array([0.82, 0.54, 0.16], dtype=np.float32)
    elif profile == "raptor":
        stripe_col = np.array([0.20, 0.34, 0.30], dtype=np.float32)
    elif profile == "seabird":
        stripe_col = np.array([0.86, 0.48, 0.12], dtype=np.float32)
    else:
        stripe_col = np.array([0.78, 0.16, 0.15], dtype=np.float32)
    s_alpha = surf["stripe_band"][:, :, None] * 0.82
    base = base * (1.0 - s_alpha) + stripe_col * s_alpha

    # Darken recessed mechanical louver bays & intake grilles
    intake_dark = np.clip(surf["louver_mask"] * (0.30 + 0.50 * surf["slat_groove"]), 0.0, 0.80)
    base *= (1.0 - intake_dark[:, :, None] * 0.56)

    # Crisp dark panel seam lines, hatch borders, and rivet dimples
    seam_k = 0.46 if profile in ("seabird", "precursor") else 0.38
    seam_darken = np.clip(
        surf["primary_seam"] * seam_k + surf["hatch_border"] * 0.32 + surf["rivet_dots"] * 0.24,
        0.0,
        0.65,
    )
    base *= (1.0 - seam_darken[:, :, None])

    # Subtle dorsal hatch plate tint
    base = np.where(
        (surf["hatch_box"] > 0.5)[:, :, None] & is_white[:, :, None],
        base * np.array([0.93, 0.94, 0.96], dtype=np.float32),
        base,
    )

    # Concave crevice AO & grime (heavier industrial grime on Sea-Bird!)
    ao_k = 0.48 if profile == "seabird" else 0.36
    crevice_ao = np.clip(concave * (0.70 + 0.30 * grain), 0.0, 1.0)
    base *= (1.0 - crevice_ao[:, :, None] * ao_k)

    # Subtle aft thruster exhaust soot streaking
    soot_k = 0.28 if profile == "seabird" else 0.20
    soot = surf["aft_zone"] * smoothstep(0.45, 0.85, streak) * soot_k
    base *= (1.0 - soot[:, :, None])

    # Convex exposed edge wear (brushed titanium / gold glint along chamfers/ridges)
    wear_k = 0.62 if profile in ("seabird", "raptor") else 0.50
    edge_wear = np.clip(convex * smoothstep(0.25, 0.75, fine_wear) * wear_k, 0.0, 0.65)
    wear_target = np.where(is_white[:, :, None] & (profile in ("coalition", "mission")), np.array([0.98, 0.99, 1.00], dtype=np.float32), titanium_col)
    base = base * (1.0 - edge_wear[:, :, None]) + wear_target * edge_wear[:, :, None]

    # Gentle micro-weathering breakup
    base *= (0.975 + 0.05 * grain[:, :, None])

    # Darken unlit window frames slightly so lit windows pop cleanly
    base *= (1.0 - surf["window_mask"][:, :, None] * 0.55)

    base = np.clip(base, 0.0, 1.0)

    # --- 2. METALLIC / ROUGHNESS (glTF standard: G = Roughness, B = Metallic, R = AO) ---
    if profile == "seabird":
        rough = np.full((size, size), 0.58, dtype=np.float32)
        metal = np.full((size, size), 0.14, dtype=np.float32)
    elif profile == "raptor":
        rough = np.full((size, size), 0.38, dtype=np.float32)
        metal = np.full((size, size), 0.28, dtype=np.float32)
    elif profile == "ufo":
        rough = np.full((size, size), 0.30, dtype=np.float32)
        metal = np.full((size, size), 0.52, dtype=np.float32)
    elif profile == "precursor":
        is_gold = (orig_rgb[:, :, 0] > 0.55) & (orig_rgb[:, :, 1] > 0.42) & ((orig_rgb[:, :, 0] - orig_rgb[:, :, 2]) > 0.18)
        rough = np.where(is_gold, 0.22, 0.48).astype(np.float32)
        metal = np.where(is_gold, 0.88, 0.18).astype(np.float32)
    elif profile == "cockpit":
        rough = np.full((size, size), 0.44, dtype=np.float32)
        metal = np.full((size, size), 0.35, dtype=np.float32)
    else:
        rough = np.full((size, size), 0.46, dtype=np.float32)
        metal = np.full((size, size), 0.08, dtype=np.float32)

    rough[is_red] = 0.38
    rough[is_dark] = 0.34
    rough += surf["panel_tone"] * 0.06 + (grain - 0.5) * 0.08
    rough += crevice_ao * 0.24 + seam_darken * 0.18 + soot * 0.20 - edge_wear * 0.16
    rough = np.clip(rough, 0.14, 0.92)

    metal[is_red] = 0.12
    metal[is_dark] = np.maximum(metal[is_dark], 0.72)
    metal = np.maximum(metal, surf["louver_mask"] * 0.72)
    metal = np.clip(metal + edge_wear * 0.55 - crevice_ao * 0.25, 0.02, 0.95)

    ao_chan = np.clip(1.0 - crevice_ao * 0.55 - seam_darken * 0.30, 0.20, 1.0)
    mr_rgb = np.stack([ao_chan, rough, metal], axis=-1)

    # --- 3. TANGENT-SPACE NORMAL MAP (OpenGL +Y up) ---
    h_field = surf["height"].copy()
    h_dil = dilate_margins(h_field[:, :, None], cov, iters=3)[:, :, 0]
    dh_du = (np.roll(h_dil, -1, axis=1) - np.roll(h_dil, 1, axis=1)) * 0.5
    dh_dv = (np.roll(h_dil, -1, axis=0) - np.roll(h_dil, 1, axis=0)) * 0.5

    eroded = cov & np.roll(cov, 1, 0) & np.roll(cov, -1, 0) & np.roll(cov, 1, 1) & np.roll(cov, -1, 1)
    dh_du = np.where(eroded, dh_du, 0.0)
    dh_dv = np.where(eroded, dh_dv, 0.0)

    strength = 2.6
    nx_t = -dh_du * strength
    ny_t = dh_dv * strength
    nz_t = np.ones_like(nx_t)
    n_len = np.sqrt(nx_t * nx_t + ny_t * ny_t + nz_t * nz_t)
    nrm_rgb = np.stack([
        0.5 + 0.5 * (nx_t / n_len),
        0.5 + 0.5 * (ny_t / n_len),
        0.5 + 0.5 * (nz_t / n_len),
    ], axis=-1)
    nrm_rgb = np.clip(nrm_rgb, 0.0, 1.0)

    # --- 4. EMISSIVE MAP (Lit Deck Windows + Aft/Alien Energy Glow) ---
    emissive = np.zeros((size, size, 3), dtype=np.float32)
    win_warm = np.array([1.00, 0.88, 0.65], dtype=np.float32)
    if profile == "ufo":
        glow_col = np.array([0.16, 0.96, 0.88], dtype=np.float32)
        glow_str = 0.95
    elif profile == "precursor":
        glow_col = np.array([1.00, 0.82, 0.32], dtype=np.float32)
        glow_str = 0.90
    elif profile == "raptor":
        glow_col = np.array([0.22, 0.95, 0.72], dtype=np.float32)
        glow_str = 0.75
    else:
        glow_col = np.array([0.28, 0.82, 1.00], dtype=np.float32)
        glow_str = 0.65

    emissive += surf["window_mask"][:, :, None] * win_warm * 0.95
    emissive += surf["aft_glow"][:, :, None] * glow_col * glow_str
    emissive = np.clip(emissive, 0.0, 1.0)

    # Convert to uint8 and dilate UV island margins by 8px to eliminate mipmap seam bleeding
    base_u8 = dilate_margins((base * 255.0).astype(np.uint8), cov, iters=8)
    mr_u8 = dilate_margins((mr_rgb * 255.0).astype(np.uint8), cov, iters=8)
    nrm_u8 = dilate_margins((nrm_rgb * 255.0).astype(np.uint8), cov, iters=8)
    # Emissive stays black outside islands (only 2px bleed for lit windows)
    em_u8 = dilate_margins((emissive * 255.0).astype(np.uint8), cov, iters=2)

    return (
        Image.fromarray(base_u8, mode="RGB"),
        Image.fromarray(nrm_u8, mode="RGB"),
        Image.fromarray(mr_u8, mode="RGB"),
        Image.fromarray(em_u8, mode="RGB"),
    )


def find_target_baked_materials(gltf: dict, profile: str = "coalition") -> tuple[list[int], int | None]:
    """Find all materials that share the ship's unified baked UV atlas (texCoord == 1
    or named '* | <ship>'), or for cockpits any textured primary body material."""
    target_mats = []
    ref_color_img = None
    for mi, m in enumerate(gltf.get("materials", [])):
        pbr = m.get("pbrMetallicRoughness", {})
        bc = pbr.get("baseColorTexture")
        if bc and (bc.get("texCoord", 0) == 1 or " | " in m.get("name", "")):
            target_mats.append(mi)
            if ref_color_img is None:
                tex = gltf["textures"][bc["index"]]
                ref_color_img = tex["source"]
    if not target_mats and profile == "cockpit":
        for mi, m in enumerate(gltf.get("materials", [])):
            pbr = m.get("pbrMetallicRoughness", {})
            bc = pbr.get("baseColorTexture")
            if bc:
                target_mats.append(mi)
                if ref_color_img is None:
                    tex = gltf["textures"][bc["index"]]
                    ref_color_img = tex["source"]
    return target_mats, ref_color_img


def polish_auxiliary_materials(gltf: dict) -> None:
    """Tune untextured canopy glass, metallic trims, and glow materials for crisp studio contrast."""
    for m in gltf.get("materials", []):
        name = m.get("name", "").lower()
        pbr = m.setdefault("pbrMetallicRoughness", {})
        if "ufo_glass_teal" in name:
            pbr["baseColorFactor"] = [0.16, 0.86, 0.92, 0.72]
            pbr["metallicFactor"] = 0.12
            pbr["roughnessFactor"] = 0.08
            m["emissiveFactor"] = [0.18, 0.78, 0.86]
        elif "canopy" in name or "glass" in name or name == "material_0":
            pbr["baseColorFactor"] = [0.03, 0.08, 0.14, 1.0]
            pbr["metallicFactor"] = 0.22
            pbr["roughnessFactor"] = 0.06
        elif "alcubierre" in name or name == "material_4" or "glow_teal" in name or "glow_crystal" in name:
            pbr["baseColorFactor"] = [0.22, 0.90, 1.0, 1.0]
            pbr["roughnessFactor"] = 0.14
            m["emissiveFactor"] = [0.28, 0.90, 1.0]
        elif "glow_solar" in name or "glow_amber" in name or "accent_amber" in name:
            pbr["baseColorFactor"] = [1.0, 0.72, 0.20, 1.0]
            pbr["roughnessFactor"] = 0.18
            m["emissiveFactor"] = [1.0, 0.68, 0.18]
        elif "bussard" in name:
            pbr["baseColorFactor"] = [0.95, 0.14, 0.10, 1.0]
            pbr["roughnessFactor"] = 0.20
            m["emissiveFactor"] = [0.95, 0.18, 0.10]
        elif "window_warm" in name:
            pbr["baseColorFactor"] = [1.0, 0.90, 0.70, 1.0]
            m["emissiveFactor"] = [1.0, 0.88, 0.65]
        elif "ufo_chrome" in name:
            pbr["metallicFactor"] = 0.92
            pbr["roughnessFactor"] = 0.16
        elif "ufo_bronze" in name:
            pbr["metallicFactor"] = 0.78
            pbr["roughnessFactor"] = 0.28


def detail_cockpit_tile_glb(
    in_path: Path,
    out_path: Path,
    save_maps_dir: Path | None = None,
) -> None:
    """Enhance cockpits whose primary shell uses a seamless tiling albedo + ORM texture
    by synthesizing a matching seamless tangent-space normal map, brushed-metal grain,
    and micro-rivet panel relief directly in 2D tile space (preserving 100% of UVs & geometry)."""
    gltf, bin_chunk = load_glb(in_path)
    target_mats, ref_color_img_idx = find_target_baked_materials(gltf, profile="cockpit")
    if not target_mats or ref_color_img_idx is None:
        raise RuntimeError(f"No textured cockpit body material found in {in_path}")

    albedo_im = extract_image(gltf, bin_chunk, ref_color_img_idx)
    size = albedo_im.size[0]
    base = np.asarray(albedo_im, dtype=np.float32) / 255.0

    # Derive luminance heightfield from existing tiled panel albedo so seams & rivets align 100%!
    lum = 0.299 * base[:, :, 0] + 0.587 * base[:, :, 1] + 0.114 * base[:, :, 2]

    # Add crisp seamless brushed-metal micro-grain & subtle tile-aligned panel rivets
    gy, gx = np.meshgrid(np.linspace(0, 1, size, endpoint=False), np.linspace(0, 1, size, endpoint=False), indexing="ij")
    f_x = np.abs(((gx * 4.0) % 1.0) - 0.5)
    f_y = np.abs(((gy * 4.0) % 1.0) - 0.5)
    seam = np.clip(np.maximum(smoothstep(0.478, 0.495, f_x), smoothstep(0.478, 0.495, f_y)), 0.0, 1.0)
    rivet_band_x = smoothstep(0.42, 0.45, f_x) * (1.0 - smoothstep(0.465, 0.485, f_x))
    rivet_band_y = smoothstep(0.42, 0.45, f_y) * (1.0 - smoothstep(0.465, 0.485, f_y))
    rivets = np.clip(
        smoothstep(0.90, 0.98, np.sin(gy * 4.0 * 2.0 * math.pi * 6.0) * 0.5 + 0.5) * rivet_band_x
        + smoothstep(0.90, 0.98, np.sin(gx * 4.0 * 2.0 * math.pi * 6.0) * 0.5 + 0.5) * rivet_band_y,
        0.0, 1.0,
    )
    # Brushed horizontal micro-grain
    rng = np.random.default_rng(42)
    brush = rng.normal(0.0, 1.0, (size, size // 8)).astype(np.float32)
    brush = np.asarray(Image.fromarray(brush).resize((size, size), Image.Resampling.BILINEAR), dtype=np.float32)
    brush = np.clip(brush * 0.18, -0.35, 0.35)

    # Combine existing albedo luminance grooves + tile seams + rivets + brushed grain into heightfield
    height = lum * 1.15 - 0.55 * seam - 0.22 * rivets + 0.06 * brush
    dh_du = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    dh_dv = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    strength = 3.2
    nx_t = -dh_du * strength
    ny_t = dh_dv * strength
    nz_t = np.ones_like(nx_t)
    n_len = np.sqrt(nx_t * nx_t + ny_t * ny_t + nz_t * nz_t)
    nrm_rgb = np.stack([
        0.5 + 0.5 * (nx_t / n_len),
        0.5 + 0.5 * (ny_t / n_len),
        0.5 + 0.5 * (nz_t / n_len),
    ], axis=-1)

    # Gently sharpen & enrich albedo with subtle seam depth + rivet dimples + brushed highlight
    base_out = np.clip(base * (1.0 - 0.22 * seam[:, :, None] - 0.16 * rivets[:, :, None] + 0.03 * brush[:, :, None]), 0.0, 1.0)
    img_color = Image.fromarray((base_out * 255.0).astype(np.uint8), mode="RGB")
    img_normal = Image.fromarray((np.clip(nrm_rgb, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGB")

    # Preserve existing ORM if present, just adding subtle brushed-metal roughness variation
    pbr0 = gltf["materials"][target_mats[0]].get("pbrMetallicRoughness", {})
    if "metallicRoughnessTexture" in pbr0:
        orm_src = gltf["textures"][pbr0["metallicRoughnessTexture"]["index"]]["source"]
        orm_arr = np.asarray(extract_image(gltf, bin_chunk, orm_src).resize((size, size)), dtype=np.float32) / 255.0
    else:
        orm_arr = np.stack([np.ones((size, size)), np.full((size, size), 0.42), np.full((size, size), 0.35)], axis=-1).astype(np.float32)
    orm_arr[:, :, 0] = np.clip(orm_arr[:, :, 0] * (1.0 - 0.35 * seam - 0.20 * rivets), 0.25, 1.0)
    orm_arr[:, :, 1] = np.clip(orm_arr[:, :, 1] + 0.14 * seam - 0.05 * brush, 0.18, 0.90)
    orm_arr[:, :, 2] = np.clip(orm_arr[:, :, 2] + 0.10 - 0.15 * seam, 0.05, 0.92)
    img_mr = Image.fromarray((orm_arr * 255.0).astype(np.uint8), mode="RGB")

    if save_maps_dir is not None:
        save_maps_dir.mkdir(parents=True, exist_ok=True)
        stem = out_path.stem
        img_color.save(save_maps_dir / f"{stem}_color.png")
        img_normal.save(save_maps_dir / f"{stem}_normal.png")
        img_mr.save(save_maps_dir / f"{stem}_mr.png")

    bin_buf = bytearray(bin_chunk)
    stem = out_path.stem
    tex_color = append_png_to_glb(gltf, bin_buf, img_color, f"{stem}_color")
    tex_normal = append_png_to_glb(gltf, bin_buf, img_normal, f"{stem}_normal")
    tex_mr = append_png_to_glb(gltf, bin_buf, img_mr, f"{stem}_mr")
    gltf["buffers"][0]["byteLength"] = len(bin_buf)

    for mi in target_mats:
        m = gltf["materials"][mi]
        pbr = m.setdefault("pbrMetallicRoughness", {})
        pbr["baseColorTexture"] = {"index": tex_color, "texCoord": 0}
        pbr["metallicRoughnessTexture"] = {"index": tex_mr, "texCoord": 0}
        m["normalTexture"] = {"index": tex_normal, "texCoord": 0, "scale": 1.0}
        m["occlusionTexture"] = {"index": tex_mr, "texCoord": 0, "strength": 0.65}

    save_glb(out_path, gltf, bytes(bin_buf))
    print(f"[{in_path.name}] Saved detailed tiled cockpit GLB -> {out_path} ({out_path.stat().st_size // 1024} KB)")


def detail_ship_glb(
    in_path: Path,
    out_path: Path,
    profile: str = "coalition",
    size: int = 1024,
    save_maps_dir: Path | None = None,
) -> None:
    gltf, bin_chunk = load_glb(in_path)
    target_mats, ref_color_img_idx = find_target_baked_materials(gltf, profile=profile)
    if not target_mats or ref_color_img_idx is None:
        raise RuntimeError(f"No baked UV atlas materials found in {in_path}")

    target_set = set(target_mats)
    orig_color_img = extract_image(gltf, bin_chunk, ref_color_img_idx)

    # Gather all mesh primitives bound to the baked UV atlas
    prims_data = []
    all_verts = []
    for mesh in gltf.get("meshes", []):
        for pr in mesh.get("primitives", []):
            if pr.get("material") not in target_set:
                continue
            attrs = pr["attributes"]
            tc_idx = gltf["materials"][pr["material"]].get("pbrMetallicRoughness", {}).get("baseColorTexture", {}).get("texCoord", 0)
            uv_key = f"TEXCOORD_{tc_idx}" if f"TEXCOORD_{tc_idx}" in attrs else ("TEXCOORD_1" if "TEXCOORD_1" in attrs else "TEXCOORD_0")
            verts = read_accessor(gltf, bin_chunk, attrs["POSITION"]).astype(np.float32)
            norms = (
                read_accessor(gltf, bin_chunk, attrs["NORMAL"]).astype(np.float32)
                if "NORMAL" in attrs
                else np.tile(np.array([0.0, 0.0, 1.0], dtype=np.float32), (len(verts), 1))
            )
            uvs = read_accessor(gltf, bin_chunk, attrs[uv_key]).astype(np.float32)
            if "indices" in pr:
                idx = read_accessor(gltf, bin_chunk, pr["indices"]).astype(np.int32)
                tris = idx.reshape((-1, 3))
            else:
                tris = np.arange(len(verts), dtype=np.int32).reshape((-1, 3))

            convex, concave = compute_vertex_curvature(verts, tris)
            prims_data.append({
                "verts": verts,
                "norms": norms,
                "uvs": uvs,
                "tris": tris,
                "convex": convex,
                "concave": concave,
                "mat_class": pr["material"],
            })
            all_verts.append(verts)

    all_v = np.vstack(all_verts)
    lat_axis, lon_axis, up_axis, lon_sign = detect_ship_axes(all_v)
    print(
        f"[{in_path.name}] {len(prims_data)} primitives, {len(all_v)} verts | "
        f"axes lat={lat_axis} lon={lon_axis} (sign={lon_sign:+.0f}) up={up_axis}"
    )

    bufs = rasterize_uv_buffers(prims_data, size=size)
    cov_pct = 100.0 * bufs["cov"].mean()
    print(f"[{in_path.name}] UV coverage: {cov_pct:.1f}% at {size}x{size}")

    img_color, img_normal, img_mr, img_emissive = synthesize_pbr_maps(
        bufs, orig_color_img, lat_axis, lon_axis, up_axis, lon_sign, profile, size
    )

    if save_maps_dir is not None:
        save_maps_dir.mkdir(parents=True, exist_ok=True)
        stem = out_path.stem
        img_color.save(save_maps_dir / f"{stem}_color.png")
        img_normal.save(save_maps_dir / f"{stem}_normal.png")
        img_mr.save(save_maps_dir / f"{stem}_mr.png")
        img_emissive.save(save_maps_dir / f"{stem}_emissive.png")

    # Append the 4 upgraded maps to the GLB binary chunk without touching any geometry!
    bin_buf = bytearray(bin_chunk)
    stem = out_path.stem
    tex_color = append_png_to_glb(gltf, bin_buf, img_color, f"{stem}_color")
    tex_normal = append_png_to_glb(gltf, bin_buf, img_normal, f"{stem}_normal")
    tex_mr = append_png_to_glb(gltf, bin_buf, img_mr, f"{stem}_mr")
    tex_emissive = append_png_to_glb(gltf, bin_buf, img_emissive, f"{stem}_emissive")

    gltf["buffers"][0]["byteLength"] = len(bin_buf)

    for mi in target_mats:
        m = gltf["materials"][mi]
        pbr = m.setdefault("pbrMetallicRoughness", {})
        tc = pbr.get("baseColorTexture", {}).get("texCoord", 1)
        pbr["baseColorTexture"] = {"index": tex_color, "texCoord": tc}
        pbr["metallicRoughnessTexture"] = {"index": tex_mr, "texCoord": tc}
        pbr["metallicFactor"] = 1.0
        pbr["roughnessFactor"] = 1.0
        m["normalTexture"] = {"index": tex_normal, "texCoord": tc, "scale": 1.0}
        m["occlusionTexture"] = {"index": tex_mr, "texCoord": tc, "strength": 0.65}
        m["emissiveTexture"] = {"index": tex_emissive, "texCoord": tc}
        m["emissiveFactor"] = [1.0, 1.0, 1.0]

    polish_auxiliary_materials(gltf)
    save_glb(out_path, gltf, bytes(bin_buf))
    print(f"[{in_path.name}] Saved detailed GLB -> {out_path} ({out_path.stat().st_size // 1024} KB)")


FLEET_PROFILES: dict[str, tuple[str, int]] = {
    # Coalition (9)
    "mercury": ("coalition", 1024),
    "apollo": ("coalition", 1024),
    "columbia": ("coalition", 1024),
    "challenger": ("coalition", 1024),
    "wedge": ("coalition", 1024),
    "caspian_explorer": ("coalition", 1024),
    "freighter_prow": ("coalition", 1024),
    "voyager": ("coalition", 1024),
    "horizon": ("coalition", 1024),
    # Raptor (9)
    "merlin": ("raptor", 1024),
    "bird_of_prey": ("raptor", 1024),
    "sparrowhawk": ("raptor", 1024),
    "harrier": ("raptor", 1024),
    "falcon": ("raptor", 1024),
    "osprey": ("raptor", 1024),
    "gyrfalcon": ("raptor", 1024),
    "eagle": ("raptor", 1024),
    "condor": ("raptor", 1024),
    # Sea-Bird (9)
    "tern": ("seabird", 1024),
    "petrel": ("seabird", 1024),
    "puffin": ("seabird", 1024),
    "skua": ("seabird", 1024),
    "corellian_trader": ("seabird", 1024),
    "gannet": ("seabird", 1024),
    "cormorant": ("seabird", 1024),
    "albatross": ("seabird", 1024),
    "shearwater": ("seabird", 1024),
    # UFO (6)
    "ufo_bell": ("ufo", 1024),
    "ufo_saucer": ("ufo", 1024),
    "ufo_triangle": ("ufo", 1024),
    "ufo_manta": ("ufo", 1024),
    "ufo_tripod": ("ufo", 1024),
    "ufo_cigar": ("ufo", 1024),
    # Precursor (3)
    "auto_sentinel": ("precursor", 1024),
    "auto_seraph": ("precursor", 1024),
    "auto_obelisk": ("precursor", 1024),
    # Mission & Folding-Drive Studies (5)
    "wren": ("coalition", 1024),
    "linnet": ("mission", 2048),
    "beowulf": ("mission", 2048),
    "kestrel_study": ("raptor", 1024),
    "condor_study": ("raptor", 1024),
}


def main() -> None:
    ap = argparse.ArgumentParser(description="Upgrade unwrapped PBR textures on 2kSpace ship or cockpit GLBs without editing geometry.")
    ap.add_argument("input_path", type=Path, help="Input GLB file (or input directory when using --batch-fleet / --batch-cockpits)")
    ap.add_argument("output_path", type=Path, help="Output GLB file (or output directory in batch mode)")
    ap.add_argument("--profile", default="coalition", choices=["coalition", "raptor", "seabird", "mission", "ufo", "precursor", "cockpit"])
    ap.add_argument("--size", type=int, default=1024, help="Texture map resolution (default: 1024)")
    ap.add_argument("--save-maps", type=Path, default=None, help="Optional folder to also save PNG texture maps")
    ap.add_argument("--batch-fleet", action="store_true", help="Batch-convert all fleet GLBs in input_path -> output_path using per-family profiles")
    ap.add_argument("--batch-cockpits", action="store_true", help="Batch-convert all cockpit GLBs in input_path -> output_path using cockpit profile")
    args = ap.parse_args()

    if args.batch_fleet:
        args.output_path.mkdir(parents=True, exist_ok=True)
        glbs = sorted(args.input_path.glob("*.glb"))
        print(f"Batch-converting {len(glbs)} fleet GLBs -> {args.output_path}")
        ok, failed = 0, []
        for p in glbs:
            prof, rec_size = FLEET_PROFILES.get(p.stem, (args.profile, args.size))
            sz = rec_size if args.size == 1024 else args.size
            try:
                detail_ship_glb(p, args.output_path / p.name, profile=prof, size=sz, save_maps_dir=args.save_maps)
                ok += 1
            except Exception as exc:
                print(f"[ERROR] {p.name}: {exc}")
                failed.append((p.name, str(exc)))
        print(f"Batch complete: {ok}/{len(glbs)} succeeded, {len(failed)} failed.")
        if failed:
            for name, err in failed:
                print(f"  FAILED {name}: {err}")
    elif args.batch_cockpits:
        args.output_path.mkdir(parents=True, exist_ok=True)
        glbs = sorted(args.input_path.glob("*.glb"))
        print(f"Batch-converting {len(glbs)} cockpit GLBs -> {args.output_path}")
        for p in glbs:
            detail_cockpit_tile_glb(p, args.output_path / p.name, save_maps_dir=args.save_maps)
    else:
        if args.profile == "cockpit":
            detail_cockpit_tile_glb(args.input_path, args.output_path, save_maps_dir=args.save_maps)
        else:
            detail_ship_glb(
                args.input_path,
                args.output_path,
                profile=args.profile,
                size=args.size,
                save_maps_dir=args.save_maps,
            )


if __name__ == "__main__":
    main()
