#!/usr/bin/env python3
"""Stage 1 Prototype: Build a brand-new turnaround-matched anime base head (M & F)
grafted seamlessly onto BaseBody at the neck collar, rebuild 4 core hairstyles
(Hair_Bob, Hair_Curtains, Hair_Spiky, Hair_Ponytail) as cohesive layered ribbon
sheets, generate hair strand detail maps, and re-seat glasses/visors.

Always reads from backups/ps2_heads_before_redux/ so runs remain idempotent.

Usage:
    python3 tools/build_anime_head_and_hair.py
"""
from collections import Counter, defaultdict
from pathlib import Path
import json
import math
import shutil
import struct
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
PS2_DIR = ROOT / "addons" / "studio_avatar" / "models" / "ps2"
DETAIL_DIR = ROOT / "addons" / "studio_avatar" / "detail"
BACKUP_DIR = ROOT / "backups" / "ps2_heads_before_redux"

HEAD_SPECS = {
    "M": {
        "core_file": "ps2_core_M.glb",
        "pack_file": "pack_scifi_retro_M.glb",
        "cx": 0.7,
        "y_cut": 1.505,
        "neck_rx": 0.044,
        "neck_rz": 0.045,
        "neck_cz": -0.004,
        "y_chin": 1.542,
        "H": 0.250,
        "R_x": 0.096,
        "Z_back": 0.112,
        "Z_front": 0.104,
        "nose_amp": 0.0085,
        "ear_scale": 1.0,
    },
    "F": {
        "core_file": "ps2_core_F.glb",
        "pack_file": "pack_scifi_retro_F.glb",
        "cx": -0.7,
        "y_cut": 1.405,
        "neck_rx": 0.037,
        "neck_rz": 0.039,
        "neck_cz": -0.004,
        "y_chin": 1.454,
        "H": 0.238,
        "R_x": 0.092,
        "Z_back": 0.106,
        "Z_front": 0.099,
        "nose_amp": 0.0070,
        "ear_scale": 0.94,
    },
}

PROTO_HAIRS = ["Hair_Bob", "Hair_Curtains", "Hair_Spiky", "Hair_Ponytail"]


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def load_glb(path: Path):
    with open(path, "rb") as f:
        magic, version, _ = struct.unpack("<4sII", f.read(12))
        assert magic == b"glTF" and version == 2
        jlen, jtype = struct.unpack("<II", f.read(8))
        assert jtype == 0x4E4F534A
        gltf = json.loads(f.read(jlen).decode("utf-8"))
        blen, btype = struct.unpack("<II", f.read(8))
        assert btype == 0x004E4942
        bin_data = bytearray(f.read(blen))
    return gltf, bin_data


def save_glb(path: Path, gltf: dict, bin_data: bytearray):
    jbytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    jbytes += b" " * ((4 - (len(jbytes) % 4)) % 4)
    bbytes = bytes(bin_data)
    bbytes += b"\x00" * ((4 - (len(bbytes) % 4)) % 4)
    gltf["buffers"][0]["byteLength"] = len(bbytes)
    jbytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    jbytes += b" " * ((4 - (len(jbytes) % 4)) % 4)
    total_len = 12 + 8 + len(jbytes) + 8 + len(bbytes)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total_len))
        f.write(struct.pack("<II", len(jbytes), 0x4E4F534A))
        f.write(jbytes)
        f.write(struct.pack("<II", len(bbytes), 0x004E4942))
        f.write(bbytes)


def get_acc_view(gltf, bin_data, acc_idx):
    acc = gltf["accessors"][acc_idx]
    bv = gltf["bufferViews"][acc["bufferView"]]
    off = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    cnt = acc["count"]
    comp = {"VEC3": 3, "VEC2": 2, "VEC4": 4, "SCALAR": 1}[acc["type"]]
    dtype = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}[acc["componentType"]]
    arr = np.frombuffer(bin_data, dtype=dtype, count=cnt * comp, offset=off).reshape(cnt, comp).copy()
    return arr


def append_accessor(gltf, bin_data, arr: np.ndarray, acc_type: str, comp_type: int, target: int):
    pad = (4 - (len(bin_data) % 4)) % 4
    if pad:
        bin_data.extend(b"\x00" * pad)
    raw = np.ascontiguousarray(arr).tobytes()
    bv_off = len(bin_data)
    bin_data.extend(raw)
    bv_idx = len(gltf["bufferViews"])
    gltf["bufferViews"].append({
        "buffer": 0,
        "byteOffset": bv_off,
        "byteLength": len(raw),
        "target": target,
    })
    acc_obj = {
        "bufferView": bv_idx,
        "componentType": comp_type,
        "count": int(arr.shape[0]),
        "type": acc_type,
    }
    if acc_type in ("VEC3", "VEC2") and comp_type == 5126:
        acc_obj["min"] = [float(x) for x in arr.min(axis=0)]
        acc_obj["max"] = [float(x) for x in arr.max(axis=0)]
    elif acc_type == "SCALAR":
        acc_obj["min"] = [int(arr.min())]
        acc_obj["max"] = [int(arr.max())]
    acc_idx = len(gltf["accessors"])
    gltf["accessors"].append(acc_obj)
    return acc_idx


# ---------------------------------------------------------------------------
# Head surface evaluator (used by both head mesh builder and hair fitting!)
# ---------------------------------------------------------------------------
def eval_head_surface(u_h: np.ndarray, theta: np.ndarray, spec: dict):
    """Evaluate parametric anime head position (x, y, z) for u_h in [0..1], theta in [-pi..pi].
    theta = 0 is +Z (front face), theta = +-pi is -Z (back skull).
    """
    cx = spec["cx"]
    y_chin = spec["y_chin"]
    H = spec["H"]
    R_x = spec["R_x"]
    Z_back = spec["Z_back"]
    Z_front = spec["Z_front"]

    # Front half-width profile along u_h (0=throat/chin base, 0.05=chin, 0.25=jaw corner, 0.50=eyes, 0.70=temples, 1=crown)
    hw_u = [0.00, 0.05, 0.14, 0.25, 0.40, 0.52, 0.68, 0.84, 0.94, 0.985, 1.00]
    hw_v = [0.04, 0.30, 0.60, 0.82, 0.94, 0.98, 1.00, 0.87, 0.56, 0.26,  0.00]
    w_lat = np.interp(u_h, hw_u, hw_v) * R_x

    # Back skull half-width (slightly narrower toward nape, full rounded upper cranium)
    hb_v = [0.42, 0.56, 0.74, 0.88, 0.95, 0.98, 1.00, 0.87, 0.56, 0.26, 0.00]
    w_back = np.interp(u_h, hw_u, hb_v) * R_x

    front_blend = smoothstep(-0.25, 0.35, np.cos(theta))
    rx = w_back * (1.0 - front_blend) + w_lat * front_blend

    # Front Z profile
    zf_u = [0.00, 0.04, 0.12, 0.24, 0.36, 0.48, 0.62, 0.76, 0.88, 0.96, 1.00]
    zf_v = [0.42, 0.90, 0.94, 0.98, 0.96, 0.96, 0.95, 0.88, 0.70, 0.38, -0.06]
    z_f = np.interp(u_h, zf_u, zf_v) * Z_front

    # Back Z profile (negative Z)
    zb_u = [0.00, 0.08, 0.22, 0.42, 0.65, 0.84, 0.95, 1.00]
    zb_v = [0.46, 0.62, 0.80, 0.94, 1.00, 0.90, 0.54, 0.06]
    z_b = -np.interp(u_h, zb_u, zb_v) * Z_back

    # Superellipse angular blending across X and Z
    sin_t = np.sin(theta)
    cos_t = np.cos(theta)
    # Softly squared front cheek curvature (p=2.25) vs rounded back (p=2.0)
    x = cx + rx * np.sign(sin_t) * (np.abs(sin_t) ** 0.90)

    is_front = cos_t >= 0.0
    z_amp = np.where(is_front, z_f, -z_b)
    z_sgn = np.where(is_front, 1.0, -1.0)
    z_center = -0.004 * smoothstep(0.65, 1.0, u_h)
    z = z_center + z_sgn * z_amp * (np.abs(cos_t) ** 0.88)

    # Vertical coordinate: at u_h=0, throat is lower than chin tip and back nape slopes up slightly
    y_flat = y_chin + u_h * H
    # Jawline rise from chin (theta=0) toward jaw angle (|theta|=0.5*pi)
    jaw_rise = 0.022 * smoothstep(0.0, 0.55 * math.pi, np.abs(theta)) * smoothstep(0.45 * math.pi, 0.85 * math.pi, np.pi - np.abs(theta) + 0.45 * math.pi)
    # Simply: raise sides & back slightly at low u_h so the jawline sweeps cleanly upward toward the ears
    jaw_shape = 0.024 * (1.0 - np.clip(cos_t, 0.0, 1.0)) * (1.0 - smoothstep(0.05, 0.42, u_h))
    throat_drop = -0.012 * (1.0 - smoothstep(0.00, 0.05, u_h))
    y = y_flat + jaw_shape + throat_drop

    # Crisp small anime nose bump on front face (u_h ~ 0.34, theta ~ 0)
    nose_amp = spec["nose_amp"] * np.exp(-(((theta / 0.13) ** 2) + (((u_h - 0.34) / 0.065) ** 2)))
    z = z + nose_amp

    return np.stack([x, y, z], axis=-1)


def build_ear_mesh(side: float, spec: dict, head_joint: int):
    """Build a compact C-shaped low-poly anime ear on left (+1) or right (-1) side."""
    cx = spec["cx"]
    y_chin = spec["y_chin"]
    H = spec["H"]
    R_x = spec["R_x"]
    es = spec["ear_scale"]

    # Ear sits neatly between u_h = 0.30 and 0.50, centered near z = -0.014
    ey = y_chin + 0.40 * H
    ez = -0.014
    ex = cx + side * (R_x * 0.93)

    # Ellipsoid-like flattened C-ear: 12 radial x 4 depth rings
    n_ang = 12
    # outer profile (dy, dz) in local ear plane (height 0.044m, width 0.024m)
    ang = np.linspace(0, 2 * np.pi, n_ang, endpoint=False)
    # Tilt ear slightly back at top
    ly = 0.023 * es * np.sin(ang)
    lz = 0.0125 * es * np.cos(ang) - 0.003 * np.sin(ang)
    # Flatten front edge slightly so it hugs the cheek cleanly
    lz = np.where(lz > 0, lz * 0.72, lz)

    # Rings from root (embedded -3mm inside skull) -> outer rim -> inner concha cup
    rings = []
    # 0: root inside skull
    r0 = np.stack([np.full(n_ang, ex - side * 0.005), ey + ly * 0.78, ez + lz * 0.78], axis=-1)
    # 1: mid flare outward
    r1 = np.stack([ex + side * (0.006 * es - 0.004 * np.cos(ang)), ey + ly * 1.00, ez + lz * 1.00], axis=-1)
    # 2: outer rim (flares slightly back)
    r2 = np.stack([ex + side * (0.013 * es - 0.006 * np.cos(ang)), ey + ly * 0.94, ez + lz * 0.92], axis=-1)
    # 3: inner rim
    r3 = np.stack([ex + side * (0.011 * es - 0.005 * np.cos(ang)), ey + ly * 0.58, ez + lz * 0.58], axis=-1)
    # center concha vertex
    c_pt = np.array([[ex + side * (0.005 * es), ey, ez - 0.001]])

    rings = [r0, r1, r2, r3]
    verts = np.vstack(rings + [c_pt])
    center_idx = 4 * n_ang
    tris = []
    for ri in range(3):
        b0 = ri * n_ang
        b1 = (ri + 1) * n_ang
        for j in range(n_ang):
            jn = (j + 1) % n_ang
            if side > 0:
                tris.append([b0 + j, b1 + j, b1 + jn])
                tris.append([b0 + j, b1 + jn, b0 + jn])
            else:
                tris.append([b0 + j, b1 + jn, b1 + j])
                tris.append([b0 + j, b0 + jn, b1 + jn])
    b3 = 3 * n_ang
    for j in range(n_ang):
        jn = (j + 1) % n_ang
        if side > 0:
            tris.append([b3 + j, center_idx, b3 + jn])
        else:
            tris.append([b3 + j, b3 + jn, center_idx])

    tris = np.array(tris, dtype=np.int64)
    # Outward normals
    v0, v1, v2 = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    nrm = np.zeros_like(verts)
    np.add.at(nrm, tris[:, 0], fn)
    np.add.at(nrm, tris[:, 1], fn)
    np.add.at(nrm, tris[:, 2], fn)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-8)

    # Ensure normals point outward relative to ear center (ex, ey, ez)
    ear_c = np.array([ex - side * 0.004, ey, ez])
    avg_dot = np.mean(np.sum((verts - ear_c) * nrm, axis=1))
    if avg_dot < 0:
        tris = tris[:, [0, 2, 1]]
        nrm = -nrm

    uv = np.full((len(verts), 2), 0.5, dtype=np.float32)
    jnt = np.zeros((len(verts), 4), dtype=np.uint8)
    jnt[:, 0] = head_joint
    wgt = np.zeros((len(verts), 4), dtype=np.float32)
    wgt[:, 0] = 1.0
    return verts.astype(np.float32), nrm.astype(np.float32), uv, jnt, wgt, tris


def rebuild_base_body(gltf, bin_data, label: str, spec: dict):
    bm = [m for m in gltf["meshes"] if "BaseBody" in m["name"]][0]
    p0 = bm["primitives"][0]
    joints = [gltf["nodes"][ji].get("name") for ji in gltf["skins"][0]["joints"]]
    head_j = joints.index("Head")
    neck_j = joints.index("Neck")

    pos0 = get_acc_view(gltf, bin_data, p0["attributes"]["POSITION"])
    nrm0 = get_acc_view(gltf, bin_data, p0["attributes"]["NORMAL"])
    uv0 = get_acc_view(gltf, bin_data, p0["attributes"]["TEXCOORD_0"])
    j0 = get_acc_view(gltf, bin_data, p0["attributes"]["JOINTS_0"])
    w0 = get_acc_view(gltf, bin_data, p0["attributes"]["WEIGHTS_0"])
    idx0 = get_acc_view(gltf, bin_data, p0["indices"]).reshape(-1, 3).astype(np.int64)

    cx = spec["cx"]
    y_cut = spec["y_cut"]

    # Keep body triangles strictly <= y_cut
    keep_mask = pos0[idx0, 1].max(axis=1) <= y_cut
    kept_tris = idx0[keep_mask]

    # Compact kept vertices
    used_verts = np.unique(kept_tris.ravel())
    old_to_new = np.full(len(pos0), -1, dtype=np.int64)
    old_to_new[used_verts] = np.arange(len(used_verts))

    body_pos = pos0[used_verts].astype(np.float64)
    body_nrm = nrm0[used_verts].astype(np.float64)
    body_uv = uv0[used_verts].astype(np.float64)
    body_j = j0[used_verts].copy()
    body_w = w0[used_verts].astype(np.float64)
    body_tris = old_to_new[kept_tris]

    # Weld body_pos only to extract the single 34/32-vert collar boundary loop
    q = np.round(body_pos * 10000.0).astype(np.int64)
    wmap = {}
    v2w = np.empty(len(body_pos), dtype=np.int64)
    wpos = []
    for i, qp in enumerate(q):
        k = (int(qp[0]), int(qp[1]), int(qp[2]))
        if k not in wmap:
            wmap[k] = len(wpos)
            wpos.append(body_pos[i])
        v2w[i] = wmap[k]
    wpos = np.array(wpos)
    wtris = v2w[body_tris]

    ec = Counter()
    for t in wtris:
        for u, v in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
            ec[(min(u, v), max(u, v))] += 1

    adj = defaultdict(list)
    for (u, v), c in ec.items():
        if c == 1 and wpos[u, 1] > y_cut - 0.04 and wpos[v, 1] > y_cut - 0.04:
            adj[u].append(v)
            adj[v].append(u)

    start = next(iter(adj.keys()))
    loop = [start]
    prev = None
    cur = start
    while True:
        nxts = [x for x in adj[cur] if x != prev]
        nxt = nxts[0]
        if nxt == start:
            break
        loop.append(nxt)
        prev, cur = cur, nxt
    n_seg = len(loop)

    # Order loop by angle atan2(x - cx, z) so theta goes smoothly around [-pi..pi]
    loop_pos = wpos[loop]
    thetas_loop = np.arctan2(loop_pos[:, 0] - cx, loop_pos[:, 2])
    # Ensure monotonic ascending theta order (starting from smallest theta near -pi)
    min_i = int(np.argmin(thetas_loop))
    loop = loop[min_i:] + loop[:min_i]
    loop_pos = wpos[loop]
    thetas_loop = np.arctan2(loop_pos[:, 0] - cx, loop_pos[:, 2])
    if thetas_loop[1] < thetas_loop[0]:
        loop = [loop[0]] + list(reversed(loop[1:]))
        loop_pos = wpos[loop]
        thetas_loop = np.arctan2(loop_pos[:, 0] - cx, loop_pos[:, 2])

    # Representative body vertex index for each welded loop vertex (for skin weights)
    wid_to_bvi = {}
    for bvi, wid in enumerate(v2w):
        if wid not in wid_to_bvi:
            wid_to_bvi[wid] = bvi

    # Check if any loop vertices are UV-duplicated; we stitch directly onto one copy per welded pos
    collar_bvi = np.array([wid_to_bvi[wid] for wid in loop], dtype=np.int64)
    collar_pos = body_pos[collar_bvi]

    # Uniform target angles matching collar order from -pi to +pi
    thetas_unif = np.linspace(-math.pi, math.pi, n_seg, endpoint=False)
    # Match phase offset of collar[0]
    # Note: collar[0] is near -pi; unwrap thetas_loop smoothly
    thetas_unwrap = np.unwrap(thetas_loop)
    # Construct uniform angles shifted to start at thetas_unwrap[0]
    thetas_target = np.linspace(thetas_unwrap[0], thetas_unwrap[0] + 2.0 * math.pi, n_seg, endpoint=False)
    # Wrap back into [-pi, pi]
    thetas_head = (thetas_target + math.pi) % (2.0 * math.pi) - math.pi

    # Build 4 upright neck rings transitioning smoothly from collar_pos -> head base ring (u_h=0)
    head_ring0 = eval_head_surface(np.zeros(n_seg), thetas_head, spec)
    neck_rings = []
    neck_j_list = []
    neck_w_list = []
    n_neck = 4
    y_collar_mean = float(collar_pos[:, 1].mean())
    for k in range(1, n_neck):
        t = k / float(n_neck)  # 0.25, 0.50, 0.75
        th = thetas_unwrap * (1.0 - t) + thetas_target * t
        ring_cyl = np.stack([
            cx + spec["neck_rx"] * np.sin(th),
            collar_pos[:, 1] * (1.0 - t) + head_ring0[:, 1] * t,
            spec["neck_cz"] + spec["neck_rz"] * np.cos(th),
        ], axis=-1)
        # Blend gently from exact collar_pos at t=0 -> upright cylinder -> head_ring0 at t=1
        p_ring = collar_pos * ((1.0 - t) ** 1.6) + ring_cyl * (1.0 - (1.0 - t) ** 1.6 - t ** 2.2) + head_ring0 * (t ** 2.2)
        neck_rings.append(p_ring)
        # Weight blend: Neck -> Head
        wj = np.zeros((n_seg, 4), dtype=np.uint8)
        ww = np.zeros((n_seg, 4), dtype=np.float64)
        wj[:, 0] = neck_j
        wj[:, 1] = head_j
        hw = float(smoothstep(0.35, 1.0, t))
        ww[:, 0] = 1.0 - hw
        ww[:, 1] = hw
        neck_j_list.append(wj)
        neck_w_list.append(ww)

    # Build parametric head rings u_h from 0.00 to 0.985 + single crown apex pole
    u_rings = np.array([
        0.00, 0.04, 0.08, 0.14, 0.20, 0.27, 0.34, 0.41, 0.48, 0.55,
        0.62, 0.69, 0.76, 0.83, 0.89, 0.94, 0.975, 0.992,
    ])
    head_rings = []
    for uh in u_rings:
        head_rings.append(eval_head_surface(np.full(n_seg, uh), thetas_head, spec))
    crown_apex = eval_head_surface(np.array([1.0]), np.array([0.0]), spec)  # (1, 3)

    # Assemble new neck + head vertices starting after body_pos
    n_body = len(body_pos)
    new_verts_list = []
    new_j_list = []
    new_w_list = []
    ring_start_idx = []

    # Ring 0 = collar_bvi (existing vertices on body_pos)
    for k in range(len(neck_rings)):
        ring_start_idx.append(n_body + sum(len(x) for x in new_verts_list))
        new_verts_list.append(neck_rings[k])
        new_j_list.append(neck_j_list[k])
        new_w_list.append(neck_w_list[k])

    head_ring_starts = []
    for k, hr in enumerate(head_rings):
        idx_s = n_body + sum(len(x) for x in new_verts_list)
        ring_start_idx.append(idx_s)
        head_ring_starts.append(idx_s)
        new_verts_list.append(hr)
        wj = np.zeros((n_seg, 4), dtype=np.uint8)
        wj[:, 0] = head_j
        ww = np.zeros((n_seg, 4), dtype=np.float64)
        ww[:, 0] = 1.0
        # Very base ring (u_h=0) blends 25% Neck for smooth chin-tilt bending
        if k == 0:
            wj[:, 1] = neck_j
            ww[:, 0] = 0.75
            ww[:, 1] = 0.25
        new_j_list.append(wj)
        new_w_list.append(ww)

    apex_idx = n_body + sum(len(x) for x in new_verts_list)
    new_verts_list.append(crown_apex)
    aj = np.zeros((1, 4), dtype=np.uint8); aj[0, 0] = head_j
    aw = np.zeros((1, 4), dtype=np.float64); aw[0, 0] = 1.0
    new_j_list.append(aj)
    new_w_list.append(aw)

    # Build triangles for neck + head and split into Mat_BaseBody_Skin (prim 0) and Mat_Face (prim 1)
    skin_tris_new = []
    face_tris = []

    # Helper for ring indices: row 0 is collar_bvi, rows 1..len(ring_start_idx) are contiguous
    all_ring_indices = [collar_bvi] + [np.arange(s, s + n_seg, dtype=np.int64) for s in ring_start_idx]
    all_pos = np.vstack([body_pos] + new_verts_list)
    head_center_ref = np.array([cx, spec["y_chin"] + 0.50 * spec["H"], 0.0])

    n_neck_rings = len(neck_rings)
    for r in range(len(all_ring_indices) - 1):
        r0 = all_ring_indices[r]
        r1 = all_ring_indices[r + 1]
        is_head_band = r >= n_neck_rings + 1
        uh_idx = r - (n_neck_rings + 1)
        uh_mid = 0.5 * (u_rings[uh_idx] + u_rings[uh_idx + 1]) if is_head_band else -1.0
        for j in range(n_seg):
            jn = (j + 1) % n_seg
            a, b, c, d = int(r0[j]), int(r0[jn]), int(r1[jn]), int(r1[j])
            # Check outward winding against radial vector from (cx, y, 0)
            p_mid = 0.25 * (all_pos[a] + all_pos[b] + all_pos[c] + all_pos[d])
            radial = np.array([p_mid[0] - cx, 0.0, p_mid[2]])
            fn = np.cross(all_pos[b] - all_pos[a], all_pos[c] - all_pos[a])
            if np.dot(fn, radial) < 0:
                q1, q2 = [a, c, b], [a, d, c]
            else:
                q1, q2 = [a, b, c], [a, c, d]

            th_mid = 0.5 * (thetas_head[j] + thetas_head[jn])
            # Wrap-safe theta distance from front 0
            dth = abs((th_mid + math.pi) % (2.0 * math.pi) - math.pi)
            if is_head_band and 0.04 <= uh_mid <= 0.80 and dth <= 0.42 * math.pi:
                face_tris.append(q1)
                face_tris.append(q2)
            else:
                skin_tris_new.append(q1)
                skin_tris_new.append(q2)

    # Crown cap fan to apex_idx
    top_r = all_ring_indices[-1]
    for j in range(n_seg):
        jn = (j + 1) % n_seg
        a, b = int(top_r[j]), int(top_r[jn])
        fn = np.cross(all_pos[b] - all_pos[a], all_pos[apex_idx] - all_pos[a])
        if fn[1] < 0:
            skin_tris_new.append([a, apex_idx, b])
        else:
            skin_tris_new.append([a, b, apex_idx])

    skin_tris_new = np.array(skin_tris_new, dtype=np.int64)
    face_tris = np.array(face_tris, dtype=np.int64)

    # Compute smooth welded normals over combined body + neck + head triangles
    comb_tris = np.vstack([body_tris, skin_tris_new, face_tris])
    v0, v1, v2 = all_pos[comb_tris[:, 0]], all_pos[comb_tris[:, 1]], all_pos[comb_tris[:, 2]]
    fn_all = np.cross(v1 - v0, v2 - v0)
    comb_nrm = np.zeros_like(all_pos)
    np.add.at(comb_nrm, comb_tris[:, 0], fn_all)
    np.add.at(comb_nrm, comb_tris[:, 1], fn_all)
    np.add.at(comb_nrm, comb_tris[:, 2], fn_all)
    comb_nrm /= np.maximum(np.linalg.norm(comb_nrm, axis=1, keepdims=True), 1e-8)

    # Blend front face normals 55% toward clean anime ellipsoid normal
    ell_c = np.array([cx, spec["y_chin"] + 0.50 * spec["H"], 0.005])
    ell_r = np.array([spec["R_x"], spec["H"] * 0.48, spec["Z_front"]])
    rel = (all_pos - ell_c) / (ell_r ** 2)
    ell_nrm = rel / np.maximum(np.linalg.norm(rel, axis=1, keepdims=True), 1e-8)

    nrm_blend = (
        0.55
        * smoothstep(spec["y_chin"] + 0.010, spec["y_chin"] + 0.045, all_pos[:, 1])
        * smoothstep(0.005, 0.040, all_pos[:, 2])
    )
    nrm_blend[:n_body] = 0.0
    final_nrm = comb_nrm * (1.0 - nrm_blend[:, None]) + ell_nrm * nrm_blend[:, None]
    final_nrm /= np.maximum(np.linalg.norm(final_nrm, axis=1, keepdims=True), 1e-8)

    # Preserve untouched body normals below the collar seam
    preserve_body = body_pos[:, 1] < y_cut - 0.035
    final_nrm[:n_body][preserve_body] = body_nrm[preserve_body]

    all_j = np.vstack([body_j] + new_j_list)
    all_w = np.vstack([body_w] + new_w_list)
    all_uv = np.vstack([body_uv, np.full((len(all_pos) - n_body, 2), 0.5)])

    # Add compact sculpted ears (L and R) into prim 0
    ear_l = build_ear_mesh(+1.0, spec, head_j)
    ear_r = build_ear_mesh(-1.0, spec, head_j)

    # Build prim 0 (Mat_BaseBody_Skin) + prim 1 (Mat_Face) with clean separate vertex buffers
    # Note: prim 0 shares body + neck + back-head vertices + ears; prim 1 uses only face_tris vertices
    p0_tris = np.vstack([body_tris, skin_tris_new])
    # Append ears onto prim 0
    off_el = len(all_pos)
    off_er = off_el + len(ear_l[0])
    p0_pos = np.vstack([all_pos, ear_l[0], ear_r[0]]).astype(np.float32)
    p0_nrm = np.vstack([final_nrm, ear_l[1], ear_r[1]]).astype(np.float32)
    p0_uv = np.vstack([all_uv, ear_l[2], ear_r[2]]).astype(np.float32)
    p0_j = np.vstack([all_j, ear_l[3], ear_r[3]]).astype(np.uint8)
    p0_w = np.vstack([all_w, ear_l[4], ear_r[4]]).astype(np.float32)
    p0_tris = np.vstack([p0_tris, ear_l[5] + off_el, ear_r[5] + off_er]).astype(np.uint16)

    # Compact prim 1 (Mat_Face)
    f_used = np.unique(face_tris.ravel())
    f_map = np.full(len(all_pos), -1, dtype=np.int64)
    f_map[f_used] = np.arange(len(f_used))
    p1_pos = all_pos[f_used].astype(np.float32)
    p1_nrm = final_nrm[f_used].astype(np.float32)
    p1_j = all_j[f_used].astype(np.uint8)
    p1_w = all_w[f_used].astype(np.float32)
    p1_tris = f_map[face_tris].astype(np.uint16)

    # Planar UVs on Mat_Face matched to turnaround sheet feature placement
    y_eye = spec["y_chin"] + 0.48 * spec["H"]
    uv_w = 2.0 * spec["R_x"] * 1.04
    uv_h = spec["H"] * 0.84
    p1_uv = np.stack([
        0.5 + (p1_pos[:, 0] - cx) / uv_w,
        0.516 + (y_eye - p1_pos[:, 1]) / uv_h,
    ], axis=-1).astype(np.float32)

    # Append prim 0 and prim 1 accessors
    p0["attributes"]["POSITION"] = append_accessor(gltf, bin_data, p0_pos, "VEC3", 5126, 34962)
    p0["attributes"]["NORMAL"] = append_accessor(gltf, bin_data, p0_nrm, "VEC3", 5126, 34962)
    p0["attributes"]["TEXCOORD_0"] = append_accessor(gltf, bin_data, p0_uv, "VEC2", 5126, 34962)
    p0["attributes"]["JOINTS_0"] = append_accessor(gltf, bin_data, p0_j, "VEC4", 5121, 34962)
    p0["attributes"]["WEIGHTS_0"] = append_accessor(gltf, bin_data, p0_w, "VEC4", 5126, 34962)
    p0["indices"] = append_accessor(gltf, bin_data, p0_tris.ravel(), "SCALAR", 5123, 34963)

    p1 = bm["primitives"][1]
    p1["attributes"]["POSITION"] = append_accessor(gltf, bin_data, p1_pos, "VEC3", 5126, 34962)
    p1["attributes"]["NORMAL"] = append_accessor(gltf, bin_data, p1_nrm, "VEC3", 5126, 34962)
    p1["attributes"]["TEXCOORD_0"] = append_accessor(gltf, bin_data, p1_uv, "VEC2", 5126, 34962)
    p1["attributes"]["JOINTS_0"] = append_accessor(gltf, bin_data, p1_j, "VEC4", 5121, 34962)
    p1["attributes"]["WEIGHTS_0"] = append_accessor(gltf, bin_data, p1_w, "VEC4", 5126, 34962)
    p1["indices"] = append_accessor(gltf, bin_data, p1_tris.ravel(), "SCALAR", 5123, 34963)

    # Verify neck graft & face seam
    max_neck_gap = float(np.max(np.linalg.norm(all_pos[collar_bvi] - collar_pos, axis=1)))
    assert max_neck_gap < 1e-6, f"Neck graft gap: {max_neck_gap}"
    print(f"  [{label}] Head built: y_chin={spec['y_chin']:.3f} y_eye={y_eye:.3f} y_top={spec['y_chin']+spec['H']:.3f} width={2*spec['R_x']:.3f} tris=({len(p0_tris)},{len(p1_tris)}) neck_gap={max_neck_gap:.6f}")


# ---------------------------------------------------------------------------
# Part B: Cohesive Layered Ribbon-Sheet Hair Generator
# ---------------------------------------------------------------------------
def make_hair_cap(spec: dict, u_min: float, u_max: float, side_theta_max: float = 0.72 * math.pi,
                  offset: float = 0.0055, hairline_dip_front: float = 0.0):
    """Fitted inner hair skullcap following the exact head cranium so no scalp gaps appear."""
    n_u = 10
    n_t = 28
    u_vals = np.linspace(u_min, u_max, n_u)
    # Theta wraps from back (-pi) through sides to front, leaving face open when |theta| < side_theta_max?
    # Wait: theta = 0 is FRONT, +-pi is BACK. So cap covers BACK and TOP, and dips down in front at high u_h!
    thetas = np.linspace(-math.pi, math.pi, n_t, endpoint=False)
    cx = spec["cx"]
    center = np.array([cx, spec["y_chin"] + 0.55 * spec["H"], -0.005])

    verts = []
    uvs = []
    vcols = []
    for iu, u0 in enumerate(u_vals):
        t_row = iu / float(n_u - 1)
        for it, th in enumerate(thetas):
            # In front (|th| < 0.45*pi), cap starts higher up at the forehead hairline unless dipping
            front_w = smoothstep(0.55 * math.pi, 0.25 * math.pi, abs(th))
            u_eff = u0 + front_w * (0.68 - u_min - hairline_dip_front) * (1.0 - t_row)
            u_eff = np.clip(u_eff, 0.08, 0.995)
            p = eval_head_surface(np.array([u_eff]), np.array([th]), spec)[0]
            out = p - center
            out /= max(np.linalg.norm(out), 1e-6)
            verts.append(p + out * offset)
            uvs.append([it / float(n_t), 0.15 + 0.70 * (1.0 - t_row)])
            shade = 0.78 + 0.16 * t_row
            vcols.append([shade, shade, shade])

    apex = eval_head_surface(np.array([1.0]), np.array([0.0]), spec)[0] + np.array([0.0, offset, 0.0])
    apex_idx = len(verts)
    verts.append(apex)
    uvs.append([0.5, 0.0])
    vcols.append([0.92, 0.92, 0.92])
    verts = np.array(verts, dtype=np.float64)

    tris = []
    for iu in range(n_u - 1):
        for it in range(n_t):
            itn = (it + 1) % n_t
            a = iu * n_t + it
            b = iu * n_t + itn
            c = (iu + 1) * n_t + itn
            d = (iu + 1) * n_t + it
            p_mid = 0.25 * (verts[a] + verts[b] + verts[c] + verts[d])
            fn = np.cross(verts[b] - verts[a], verts[c] - verts[a])
            if np.dot(fn, p_mid - center) < 0:
                tris.append([a, c, b]); tris.append([a, d, c])
            else:
                tris.append([a, b, c]); tris.append([a, c, d])
    top_r = (n_u - 1) * n_t
    for it in range(n_t):
        itn = (it + 1) % n_t
        a, b = top_r + it, top_r + itn
        fn = np.cross(verts[b] - verts[a], verts[apex_idx] - verts[a])
        if fn[1] < 0:
            tris.append([a, apex_idx, b])
        else:
            tris.append([a, b, apex_idx])

    tris = np.array(tris, dtype=np.int64)
    v0, v1, v2 = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    nrm = np.zeros_like(verts)
    np.add.at(nrm, tris[:, 0], fn)
    np.add.at(nrm, tris[:, 1], fn)
    np.add.at(nrm, tris[:, 2], fn)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-8)
    return verts, nrm, np.array(uvs), np.array(vcols), tris


def make_hair_ribbon(spine_pts: np.ndarray, widths: np.ndarray, thicknesses: np.ndarray,
                     head_center: np.ndarray, root_shade=0.76, tip_shade=0.94, mid_shade=1.00):
    """Generate a closed crescent-section curved anime hair ribbon tapering to a crisp tip.
    Cross-section per ring has 6 vertices forming a sleek convex-outer / flat-inner blade.
    """
    n_len = len(spine_pts)
    n_prof = 6  # 0=left edge, 1=outer-left, 2=outer-ridge, 3=outer-right, 4=right edge, 5=inner-mid
    verts = []
    uvs = []
    vcols = []

    for i in range(n_len):
        v_t = i / float(n_len - 1)
        p = spine_pts[i]
        if i == 0:
            tang = spine_pts[1] - spine_pts[0]
        elif i == n_len - 1:
            tang = spine_pts[-1] - spine_pts[-2]
        else:
            tang = spine_pts[i + 1] - spine_pts[i - 1]
        tang /= max(np.linalg.norm(tang), 1e-7)

        out = p - head_center
        out = out - tang * np.dot(out, tang)
        if np.linalg.norm(out) < 1e-5:
            out = np.array([0.0, 0.0, 1.0])
        out /= np.linalg.norm(out)
        side = np.cross(out, tang)
        side /= max(np.linalg.norm(side), 1e-7)

        hw = 0.5 * widths[i]
        th = thicknesses[i]
        # Crescent profile offsets (side_coef, out_coef, u_tex)
        prof = [
            (-1.00, 0.00, 0.00),
            (-0.48, 0.72, 0.25),
            ( 0.00, 1.00, 0.50),
            ( 0.48, 0.72, 0.75),
            ( 1.00, 0.00, 1.00),
            ( 0.00, -0.18, 0.50),
        ]
        # Shade: darker at root & underside, bright specular-friendly mid, crisp tip
        if v_t < 0.45:
            sh_base = root_shade + (mid_shade - root_shade) * (v_t / 0.45)
        else:
            sh_base = mid_shade + (tip_shade - mid_shade) * ((v_t - 0.45) / 0.55)

        for sx, oz, u_tex in prof:
            pt = p + side * (sx * hw) + out * (oz * th)
            verts.append(pt)
            uvs.append([u_tex, v_t])
            sh = sh_base * (0.86 if oz < 0 else (0.94 if abs(sx) > 0.9 else 1.0))
            vcols.append([sh, sh, sh])

    verts = np.array(verts, dtype=np.float64)
    tris = []
    for i in range(n_len - 1):
        b0 = i * n_prof
        b1 = (i + 1) * n_prof
        for j in range(n_prof):
            jn = (j + 1) % n_prof
            a, b, c, d = b0 + j, b0 + jn, b1 + jn, b1 + j
            tris.append([a, b, c])
            tris.append([a, c, d])
    # Root cap
    for j in range(1, n_prof - 1):
        tris.append([0, j + 1, j])
    # Tip cap (last ring tapers to tiny width; cap cleanly)
    bt = (n_len - 1) * n_prof
    for j in range(1, n_prof - 1):
        tris.append([bt, bt + j, bt + j + 1])

    tris = np.array(tris, dtype=np.int64)
    v0, v1, v2 = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    # Check outward winding relative to spine center
    p_centers = np.repeat(spine_pts, n_prof, axis=0)
    nrm = np.zeros_like(verts)
    np.add.at(nrm, tris[:, 0], fn)
    np.add.at(nrm, tris[:, 1], fn)
    np.add.at(nrm, tris[:, 2], fn)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-8)

    # Test outer ridge vertices (index 2) against outward vector
    ridge_pts = verts[2::n_prof] - spine_pts
    ridge_nrm = nrm[2::n_prof]
    if np.mean(np.sum(ridge_pts * ridge_nrm, axis=1)) < 0:
        tris = tris[:, [0, 2, 1]]
        nrm = -nrm

    return verts, nrm, np.array(uvs), np.array(vcols), tris


def sample_head_ribbon(spec: dict, theta_vals: np.ndarray, u_vals: np.ndarray,
                       offsets: np.ndarray, widths: np.ndarray, thicknesses: np.ndarray,
                       tail_drop_vec: np.ndarray = None, **kwargs):
    """Sample a hair ribbon spine along head coordinates (theta, u_h) + normal offset."""
    cx = spec["cx"]
    hc = np.array([cx, spec["y_chin"] + 0.56 * spec["H"], -0.006])
    pts = eval_head_surface(u_vals, theta_vals, spec)
    dirs = pts - hc
    dirs /= np.maximum(np.linalg.norm(dirs, axis=1, keepdims=True), 1e-7)
    spine = pts + dirs * offsets[:, None]
    if tail_drop_vec is not None:
        spine = spine + tail_drop_vec
    return make_hair_ribbon(spine, widths, thicknesses, hc, **kwargs)


def merge_hair_parts(parts, head_joint: int):
    verts, nrms, uvs, vcols, tris = [], [], [], [], []
    off = 0
    for v, n, u, c, t in parts:
        verts.append(v); nrms.append(n); uvs.append(u); vcols.append(c)
        tris.append(t + off)
        off += len(v)
    V = np.vstack(verts).astype(np.float32)
    N = np.vstack(nrms).astype(np.float32)
    U = np.vstack(uvs).astype(np.float32)
    C = np.vstack(vcols).astype(np.float32)
    T = np.vstack(tris).astype(np.uint16)
    J = np.zeros((len(V), 4), dtype=np.uint8); J[:, 0] = head_joint
    W = np.zeros((len(V), 4), dtype=np.float32); W[:, 0] = 1.0
    return V, N, U, C, J, W, T


def gen_hair_bob(spec: dict, head_j: int):
    parts = [make_hair_cap(spec, u_min=0.36, u_max=0.98, offset=0.006, hairline_dip_front=0.06)]
    cx, y_chin, H, R_x = spec["cx"], spec["y_chin"], spec["H"], spec["R_x"]
    hc = np.array([cx, y_chin + 0.56 * H, -0.006])

    # 9 overlapping curved fringe ribbons sweeping across brow (ivy3.png top-left)
    bang_thetas = np.linspace(-0.34 * math.pi, 0.34 * math.pi, 9)
    for idx, bt in enumerate(bang_thetas):
        n = 8
        t = np.linspace(0.0, 1.0, n)
        # Sweep gently sideward near center part
        sw = 0.04 * (1.0 if bt >= 0 else -1.0) * (t ** 1.3)
        th = np.full(n, bt) + sw
        u_end = 0.56 - 0.04 * math.cos(bt * 2.5) + (0.03 if idx % 2 else 0.0)
        uh = np.linspace(0.92, u_end, n)
        off = 0.008 + 0.005 * np.sin(t * math.pi) + (0.002 if idx % 2 == 0 else 0.0)
        w = np.interp(t, [0.0, 0.45, 0.85, 1.0], [0.022, 0.027, 0.015, 0.0025])
        tk = np.interp(t, [0.0, 0.5, 1.0], [0.004, 0.0055, 0.0012])
        parts.append(sample_head_ribbon(spec, th, uh, off, w, tk, root_shade=0.80, tip_shade=0.95))

    # 14 layered chin-length curved bob ribbons wrapping sides & back
    side_thetas = np.concatenate([
        np.linspace(-0.96 * math.pi, -0.35 * math.pi, 7),
        np.linspace(0.35 * math.pi, 0.96 * math.pi, 7),
    ])
    for idx, st in enumerate(side_thetas):
        n = 10
        t = np.linspace(0.0, 1.0, n)
        # Curve outward slightly at cheekbone then curl gently inward at chin/nape
        pts_top = eval_head_surface(np.linspace(0.92, 0.36, 5), np.full(5, st), spec)
        dirs_top = pts_top - hc
        dirs_top /= np.linalg.norm(dirs_top, axis=1, keepdims=True)
        # Extend downward past ear/jaw to chin level (y_chin + 0.01) with slight inward tuck
        p_mid = pts_top[-1] + dirs_top[-1] * 0.014
        flare = 1.12 if abs(st) > 0.45 * math.pi else 1.06
        p_cheek = np.array([cx + (p_mid[0] - cx) * flare, y_chin + 0.22 * H, p_mid[2] * 1.06])
        p_tip = np.array([cx + (p_mid[0] - cx) * 0.96, y_chin - 0.012 - (0.010 if abs(st) > 0.6 * math.pi else 0.0), p_mid[2] * 0.94])
        spine = np.vstack([
            pts_top[0] + dirs_top[0] * 0.008,
            pts_top[2] + dirs_top[2] * 0.013,
            p_mid,
            0.55 * p_mid + 0.45 * p_cheek,
            p_cheek,
            0.5 * p_cheek + 0.5 * p_tip,
            p_tip,
        ])
        t_s = np.linspace(0, 1, len(spine))
        w = np.interp(t_s, [0.0, 0.4, 0.8, 1.0], [0.032, 0.044, 0.036, 0.004])
        tk = np.interp(t_s, [0.0, 0.5, 1.0], [0.005, 0.008, 0.0018])
        parts.append(make_hair_ribbon(spine, w, tk, hc, root_shade=0.76, tip_shade=0.90))

    return merge_hair_parts(parts, head_j)


def gen_hair_curtains(spec: dict, head_j: int):
    """Center/soft-parted layered anime curtain bangs + temple-hugging side locks (image5.png top-center/right)."""
    parts = [make_hair_cap(spec, u_min=0.38, u_max=0.98, offset=0.0055, hairline_dip_front=0.02)]
    cx, y_chin, H = spec["cx"], spec["y_chin"], spec["H"]
    hc = np.array([cx, y_chin + 0.56 * H, -0.006])

    # Curtain bangs: 5 overlapping ribbons per side sweeping outward from center part across brows & temples
    for sgn in (-1.0, 1.0):
        for k in range(5):
            n = 9
            t = np.linspace(0.0, 1.0, n)
            th_start = sgn * (0.03 + k * 0.07) * math.pi
            th_end = sgn * (0.14 + k * 0.095) * math.pi
            th = th_start + (th_end - th_start) * (t ** 0.85)
            uh = np.linspace(0.94, 0.42 - 0.03 * k, n)
            off = 0.007 + 0.007 * np.sin(t * math.pi * 0.85) + 0.0015 * (k % 2)
            w = np.interp(t, [0.0, 0.45, 0.85, 1.0], [0.022, 0.028, 0.017, 0.0025])
            tk = np.interp(t, [0.0, 0.5, 1.0], [0.004, 0.006, 0.0014])
            parts.append(sample_head_ribbon(spec, th, uh, off, w, tk, root_shade=0.78, tip_shade=0.95))

        # Temple-hugging cheek side-locks (no floating gap!)
        for k in range(2):
            n = 9
            t = np.linspace(0.0, 1.0, n)
            th = np.linspace(sgn * (0.34 + k * 0.08) * math.pi, sgn * (0.28 + k * 0.12) * math.pi, n)
            uh = np.linspace(0.84, 0.14 + k * 0.06, n)
            off = 0.008 + 0.005 * np.sin(t * math.pi)
            w = np.interp(t, [0.0, 0.4, 0.85, 1.0], [0.024, 0.028, 0.015, 0.002])
            tk = np.interp(t, [0.0, 0.5, 1.0], [0.004, 0.0055, 0.0014])
            parts.append(sample_head_ribbon(spec, th, uh, off, w, tk, root_shade=0.76, tip_shade=0.92))

    # Back/nape layered locks
    for bt in np.linspace(-0.92 * math.pi, 0.92 * math.pi, 9):
        if abs(bt) < 0.42 * math.pi:
            continue
        n = 8
        t = np.linspace(0.0, 1.0, n)
        th = np.full(n, bt)
        uh = np.linspace(0.90, 0.10, n)
        off = 0.007 + 0.006 * t
        w = np.interp(t, [0.0, 0.45, 0.85, 1.0], [0.030, 0.036, 0.020, 0.003])
        tk = np.interp(t, [0.0, 0.5, 1.0], [0.0045, 0.0065, 0.0015])
        parts.append(sample_head_ribbon(spec, th, uh, off, w, tk, root_shade=0.74, tip_shade=0.90))

    return merge_hair_parts(parts, head_j)


def gen_hair_spiky(spec: dict, head_j: int):
    """Layered anime swept bangs + dynamic outward-flicking tapered spikes (image5.png bottom-center/right)."""
    parts = [make_hair_cap(spec, u_min=0.34, u_max=0.98, offset=0.006, hairline_dip_front=0.05)]
    cx, y_chin, H = spec["cx"], spec["y_chin"], spec["H"]
    hc = np.array([cx, y_chin + 0.56 * H, -0.006])

    # Swept diagonal bangs across forehead + brow
    bang_specs = [
        (-0.28 * math.pi, -0.10 * math.pi, 0.56, 0.011),
        (-0.14 * math.pi,  0.04 * math.pi, 0.50, 0.013),
        ( 0.02 * math.pi,  0.16 * math.pi, 0.53, 0.012),
        ( 0.14 * math.pi,  0.28 * math.pi, 0.58, 0.010),
        (-0.36 * math.pi, -0.26 * math.pi, 0.34, 0.010),
        ( 0.26 * math.pi,  0.38 * math.pi, 0.34, 0.010),
    ]
    for th0, th1, u_end, pk_off in bang_specs:
        n = 8
        t = np.linspace(0.0, 1.0, n)
        th = th0 + (th1 - th0) * t
        uh = np.linspace(0.92, u_end, n)
        off = 0.007 + pk_off * np.sin(t * math.pi * 0.85)
        w = np.interp(t, [0.0, 0.4, 0.82, 1.0], [0.024, 0.028, 0.014, 0.002])
        tk = np.interp(t, [0.0, 0.45, 1.0], [0.004, 0.006, 0.0012])
        parts.append(sample_head_ribbon(spec, th, uh, off, w, tk, root_shade=0.78, tip_shade=0.96))

    # Dynamic outward-flicking spikes around crown, sides, and nape
    spike_rings = [
        # (u_base, theta_list, flare_len, dy_flick)
        (0.80, np.linspace(-0.90 * math.pi, 0.90 * math.pi, 9), 0.036, 0.020),
        (0.56, np.linspace(-0.95 * math.pi, 0.95 * math.pi, 10), 0.034, -0.005),
        (0.32, np.array([-0.85, -0.65, -0.45, 0.45, 0.65, 0.85]) * math.pi, 0.028, -0.020),
    ]
    for u_b, th_list, fl, dy_f in spike_rings:
        for idx, bt in enumerate(th_list):
            if u_b > 0.45 and abs(bt) < 0.24 * math.pi:
                continue  # keep face front clear for bangs
            p0 = eval_head_surface(np.array([u_b]), np.array([bt]), spec)[0]
            out = p0 - hc
            out /= max(np.linalg.norm(out), 1e-6)
            p_base = p0 + out * 0.005
            p_mid = p_base + out * (fl * 0.55) + np.array([0.0, dy_f * 0.4, 0.0])
            yaw = 0.012 * (1.0 if idx % 2 else -1.0)
            side_t = np.cross(out, np.array([0.0, 1.0, 0.0]))
            p_tip = p_base + out * fl + np.array([0.0, dy_f, 0.0]) + side_t * yaw
            spine = np.vstack([
                p_base,
                0.65 * p_base + 0.35 * p_mid,
                p_mid,
                0.5 * p_mid + 0.5 * p_tip,
                p_tip,
            ])
            t_s = np.linspace(0, 1, len(spine))
            w = np.interp(t_s, [0.0, 0.35, 0.78, 1.0], [0.030, 0.032, 0.016, 0.002])
            tk = np.interp(t_s, [0.0, 0.4, 1.0], [0.005, 0.007, 0.0014])
            parts.append(make_hair_ribbon(spine, w, tk, hc, root_shade=0.76, tip_shade=1.00))

    # Signature small crown ahoge
    p_top = eval_head_surface(np.array([0.96]), np.array([0.0]), spec)[0]
    ahoge_spine = np.array([
        p_top + np.array([0.0, 0.003, 0.0]),
        p_top + np.array([0.010, 0.022, -0.004]),
        p_top + np.array([0.026, 0.030, -0.008]),
        p_top + np.array([0.040, 0.020, -0.010]),
    ])
    parts.append(make_hair_ribbon(ahoge_spine, np.array([0.014, 0.013, 0.008, 0.0015]),
                                  np.array([0.003, 0.0035, 0.002, 0.0008]), hc))
    return merge_hair_parts(parts, head_j)


def gen_hair_ponytail(spec: dict, head_j: int):
    """Smooth swept-back cap + soft bangs + temple-hugging cheek wisps + back ponytail (ivy3.png)."""
    parts = [make_hair_cap(spec, u_min=0.22, u_max=0.98, offset=0.0055, hairline_dip_front=0.02)]
    cx, y_chin, H = spec["cx"], spec["y_chin"], spec["H"]
    hc = np.array([cx, y_chin + 0.56 * H, -0.006])

    # Wispy layered front bangs (7 thin curved ribbons)
    for idx, bt in enumerate(np.linspace(-0.28 * math.pi, 0.28 * math.pi, 7)):
        n = 8
        t = np.linspace(0.0, 1.0, n)
        th = np.full(n, bt) + 0.03 * (1.0 if bt >= 0 else -1.0) * (t ** 1.2)
        uh = np.linspace(0.92, 0.58 + (0.04 if idx % 2 else 0.0), n)
        off = 0.007 + 0.005 * np.sin(t * math.pi)
        w = np.interp(t, [0.0, 0.45, 0.85, 1.0], [0.016, 0.020, 0.011, 0.002])
        tk = np.interp(t, [0.0, 0.5, 1.0], [0.0032, 0.0045, 0.001])
        parts.append(sample_head_ribbon(spec, th, uh, off, w, tk, root_shade=0.80, tip_shade=0.95))

    # Temple/cheek-hugging side wisps (tucked close to cheek/jawline, zero floating gap!)
    for sgn in (-1.0, 1.0):
        n = 9
        t = np.linspace(0.0, 1.0, n)
        th = np.linspace(sgn * 0.34 * math.pi, sgn * 0.28 * math.pi, n)
        uh = np.linspace(0.80, 0.14, n)
        off = 0.007 + 0.0035 * np.sin(t * math.pi)
        w = np.interp(t, [0.0, 0.4, 0.85, 1.0], [0.016, 0.018, 0.010, 0.0018])
        tk = np.interp(t, [0.0, 0.5, 1.0], [0.003, 0.004, 0.001])
        parts.append(sample_head_ribbon(spec, th, uh, off, w, tk, root_shade=0.78, tip_shade=0.94))

    # Back ponytail tie anchor at upper-mid back skull
    p_tie = eval_head_surface(np.array([0.62]), np.array([math.pi]), spec)[0] + np.array([0.0, 0.0, -0.008])
    tail_center = p_tie + np.array([0.0, -0.08, -0.04])

    # 10 cascading layered ponytail ribbons fanning out naturally and tapering down past nape
    for k in range(10):
        ang = (k / 10.0) * 2.0 * math.pi
        rad_x = 0.018 * math.cos(ang)
        rad_z = 0.014 * math.sin(ang)
        length = 0.20 + 0.04 * (k % 2)
        n = 9
        t = np.linspace(0.0, 1.0, n)
        spine = np.zeros((n, 3), dtype=np.float64)
        for i, ti in enumerate(t):
            arch = math.sin(ti * math.pi * 0.65)
            flare = 0.6 + 1.15 * math.sin(ti * math.pi * 0.78)
            spine[i] = p_tie + np.array([
                rad_x * flare,
                0.015 * math.sin(ti * math.pi * 0.4) - ti * length,
                -0.025 * arch + rad_z * flare - 0.025 * ti,
            ])
        w = np.interp(t, [0.0, 0.35, 0.80, 1.0], [0.018, 0.028, 0.020, 0.0025])
        tk = np.interp(t, [0.0, 0.45, 1.0], [0.004, 0.0065, 0.0014])
        parts.append(make_hair_ribbon(spine, w, tk, tail_center, root_shade=0.74, tip_shade=0.94))

    return merge_hair_parts(parts, head_j)


def gen_hair_detail_texture(path: Path):
    """512x512 crisp vertical hair strand detail map around neutral 0.8 (204)."""
    S = 512
    u = np.linspace(0, 1, S, dtype=np.float32)[None, :]
    v = np.linspace(0, 1, S, dtype=np.float32)[:, None]

    # Fine multi-frequency vertical hair strands along U
    strands = (
        0.55 * np.sin(u * 2.0 * np.pi * 24.0)
        + 0.30 * np.sin(u * 2.0 * np.pi * 58.0 + 1.1)
        + 0.15 * np.sin(u * 2.0 * np.pi * 110.0 + 2.4)
    )
    # Subtle darker roots (v near 0) and tips (v near 1), bright sheen band around v=0.35..0.55
    vert_grad = 0.86 + 0.16 * np.exp(-((v - 0.42) / 0.22) ** 2) - 0.16 * np.exp(-(v / 0.14) ** 2)
    # Soft edge darkening across ribbon edges (u near 0 and 1)
    edge_ao = 0.88 + 0.12 * np.sin(u * np.pi)

    val = (0.80 * vert_grad * edge_ao) + 0.07 * strands
    u8 = np.clip(val * 255.0, 40, 245).astype(np.uint8)
    rgb = np.repeat(u8[:, :, None], 3, axis=2)
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgb, mode="RGB").save(path)


# ---------------------------------------------------------------------------
# Part C: Re-seat Acc_Glasses_80s & Acc_Visor_JSR in pack_scifi_retro_{M,F}.glb
# ---------------------------------------------------------------------------
def reseat_accessories(label: str, spec: dict):
    src = BACKUP_DIR / spec["pack_file"]
    dst = PS2_DIR / spec["pack_file"]
    if not src.exists():
        BACKUP_DIR.mkdir(parents=True, exist_ok=True)
        shutil.copy2(dst, src)

    gltf, bin_data = load_glb(src)
    cx = spec["cx"]
    y_eye_new = spec["y_chin"] + 0.48 * spec["H"]
    y_eye_old = 1.625 if label == "M" else 1.529
    dy = y_eye_new - y_eye_old
    z_front_target = spec["Z_front"] * 0.96 + spec["nose_amp"] + 0.008
    sx = 0.96 if label == "M" else 0.95

    for m in gltf["meshes"]:
        if "Acc_Glasses_80s" in m["name"] or "Acc_Visor_JSR" in m["name"]:
            for p in m["primitives"]:
                pos = get_acc_view(gltf, bin_data, p["attributes"]["POSITION"]).copy()
                z_max_old = float(pos[:, 2].max())
                dz = z_front_target - z_max_old
                pos[:, 0] = cx + (pos[:, 0] - cx) * sx
                pos[:, 1] = pos[:, 1] + dy
                pos[:, 2] = pos[:, 2] + dz
                p["attributes"]["POSITION"] = append_accessor(gltf, bin_data, pos.astype(np.float32), "VEC3", 5126, 34962)
            print(f"  [{label}] Re-seated {m['name']}: dy={dy:+.4f}, dz={dz:+.4f}, sx={sx:.2f}")

    save_glb(dst, gltf, bin_data)


def process_body(label: str, spec: dict):
    src = BACKUP_DIR / spec["core_file"]
    dst = PS2_DIR / spec["core_file"]
    if not src.exists():
        BACKUP_DIR.mkdir(parents=True, exist_ok=True)
        shutil.copy2(dst, src)

    gltf, bin_data = load_glb(src)
    rebuild_base_body(gltf, bin_data, label, spec)

    joints = [gltf["nodes"][ji].get("name") for ji in gltf["skins"][0]["joints"]]
    head_j = joints.index("Head")

    hair_gens = {
        "Hair_Bob": gen_hair_bob,
        "Hair_Curtains": gen_hair_curtains,
        "Hair_Spiky": gen_hair_spiky,
        "Hair_Ponytail": gen_hair_ponytail,
    }
    for h_base, gen_fn in hair_gens.items():
        mesh_obj = [m for m in gltf["meshes"] if m["name"].startswith(h_base)][0]
        p = mesh_obj["primitives"][0]
        V, N, U, C, J, W, T = gen_fn(spec, head_j)
        p["attributes"]["POSITION"] = append_accessor(gltf, bin_data, V, "VEC3", 5126, 34962)
        p["attributes"]["NORMAL"] = append_accessor(gltf, bin_data, N, "VEC3", 5126, 34962)
        p["attributes"]["TEXCOORD_0"] = append_accessor(gltf, bin_data, U, "VEC2", 5126, 34962)
        p["attributes"]["COLOR_0"] = append_accessor(gltf, bin_data, C, "VEC3", 5126, 34962)
        p["attributes"]["JOINTS_0"] = append_accessor(gltf, bin_data, J, "VEC4", 5121, 34962)
        p["attributes"]["WEIGHTS_0"] = append_accessor(gltf, bin_data, W, "VEC4", 5126, 34962)
        p["indices"] = append_accessor(gltf, bin_data, T.ravel(), "SCALAR", 5123, 34963)
        gen_hair_detail_texture(DETAIL_DIR / label / f"{h_base}.png")
        print(f"  [{label}] Rebuilt {mesh_obj['name']}: {len(V)} verts, {len(T)} tris")

    save_glb(dst, gltf, bin_data)
    reseat_accessories(label, spec)


def main():
    for label, spec in HEAD_SPECS.items():
        print(f"=== Building {label} prototype head + 4 hairstyles ===")
        process_body(label, spec)
    print("STAGE 1 PROTOTYPE BUILD PASS.")


if __name__ == "__main__":
    main()
