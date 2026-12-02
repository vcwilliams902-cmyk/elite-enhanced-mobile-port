#!/usr/bin/env python3
"""Rebuild BaseBody_M and BaseBody_F heads in ps2_core_{M,F}.glb to match the rounded
anime turnaround proportions (rounder cranium, soft cheeks with gentle jaw corner,
raised softly-rounded chin over a slender neck, and midline-scaled face UVs).

Always reads from backups/ps2_heads_before_redux/ps2_core_{M,F}.glb so repeated
runs remain idempotent.

Usage:
    python3 tools/rebuild_ps2_heads.py
"""
from pathlib import Path
import json
import shutil
import struct
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
PS2_DIR = ROOT / "addons" / "studio_avatar" / "models" / "ps2"
BACKUP_DIR = ROOT / "backups" / "ps2_heads_before_redux"

SPECS = {
    "M": {
        "file": "ps2_core_M.glb",
        "cx": 0.7,
        "ear_scale_x": 0.94,
        "ear_lift_y": 0.006,
        "chin_lift": 0.019,
        "chin_y": -0.226,
        "temple_hw": 0.088,
        "hw_pts": [
            (-0.272, 0.044),
            (-0.246, 0.043),
            (-0.226, 0.032),
            (-0.210, 0.050),
            (-0.188, 0.068),
            (-0.160, 0.079),
            (-0.128, 0.085),
            (-0.075, 0.088),
            (-0.030, 0.070),
            (0.000, 0.030),
        ],
        "zf_pts": [
            (-0.272, 0.044),
            (-0.250, 0.045),
            (-0.236, 0.064),
            (-0.224, 0.095),
            (-0.186, 0.103),
            (-0.132, 0.102),
            (-0.105, 0.100),
            (-0.060, 0.092),
            (-0.020, 0.068),
            (0.000, 0.020),
        ],
        "nose_dy": -0.158,
        "nose_amp": 0.0075,
        "y_eye_dy": -0.132,
        "uv_w": 0.188,
        "uv_h": 0.184,
        "hair_check": "Hair_Curtains.002",
    },
    "F": {
        "file": "ps2_core_F.glb",
        "cx": -0.7,
        "ear_scale_x": 0.92,
        "ear_lift_y": 0.006,
        "chin_lift": 0.020,
        "chin_y": -0.216,
        "temple_hw": 0.084,
        "hw_pts": [
            (-0.268, 0.038),
            (-0.238, 0.037),
            (-0.216, 0.027),
            (-0.200, 0.045),
            (-0.180, 0.062),
            (-0.152, 0.074),
            (-0.122, 0.080),
            (-0.072, 0.084),
            (-0.028, 0.066),
            (0.000, 0.028),
        ],
        "zf_pts": [
            (-0.268, 0.040),
            (-0.242, 0.041),
            (-0.226, 0.060),
            (-0.214, 0.090),
            (-0.178, 0.098),
            (-0.128, 0.098),
            (-0.100, 0.096),
            (-0.058, 0.088),
            (-0.018, 0.064),
            (0.000, 0.018),
        ],
        "nose_dy": -0.152,
        "nose_amp": 0.0065,
        "y_eye_dy": -0.128,
        "uv_w": 0.178,
        "uv_h": 0.174,
        "hair_check": "Hair_Curtains.001",
    },
}


def smoothstep(edge0, edge1, x):
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def load_glb(path: Path):
    with open(path, "rb") as f:
        magic, version, total_len = struct.unpack("<4sII", f.read(12))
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
    jpad = (4 - (len(jbytes) % 4)) % 4
    jbytes += b" " * jpad

    bbytes = bytes(bin_data)
    bpad = (4 - (len(bbytes) % 4)) % 4
    bbytes += b"\x00" * bpad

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
    dtype = {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[acc["componentType"]]
    arr = np.frombuffer(bin_data, dtype=dtype, count=cnt * comp, offset=off).reshape(cnt, comp)
    return arr, off, cnt, comp, dtype


def write_acc_data(gltf, bin_data, acc_idx, new_arr):
    acc = gltf["accessors"][acc_idx]
    _, off, cnt, comp, dtype = get_acc_view(gltf, bin_data, acc_idx)
    assert new_arr.shape == (cnt, comp)
    out = np.ascontiguousarray(new_arr, dtype=dtype)
    nbytes = out.nbytes
    bin_data[off : off + nbytes] = out.tobytes()
    acc["min"] = [float(x) for x in out.min(axis=0)]
    acc["max"] = [float(x) for x in out.max(axis=0)]


def taubin_smooth_welded(pos, adj, movable_mask, steps=8, lam=0.45, mu=-0.42):
    p = pos.copy()
    n = len(p)
    for _ in range(steps):
        for factor in (lam, mu):
            nxt = p.copy()
            for i in range(n):
                if not movable_mask[i]:
                    continue
                nbrs = adj[i]
                if not nbrs:
                    continue
                avg = p[nbrs].mean(axis=0)
                nxt[i] = p[i] + factor * (avg - p[i])
            p = nxt
    return p


def rebuild_body_head(label: str, spec: dict):
    src = BACKUP_DIR / spec["file"]
    dst = PS2_DIR / spec["file"]
    if not src.exists():
        BACKUP_DIR.mkdir(parents=True, exist_ok=True)
        shutil.copy2(dst, src)

    gltf, bin_data = load_glb(src)
    bm = [m for m in gltf["meshes"] if "BaseBody" in m["name"]][0]
    p0, p1 = bm["primitives"][0], bm["primitives"][1]

    pos0 = get_acc_view(gltf, bin_data, p0["attributes"]["POSITION"])[0].copy()
    nrm0 = get_acc_view(gltf, bin_data, p0["attributes"]["NORMAL"])[0].copy()
    idx0 = get_acc_view(gltf, bin_data, p0["indices"])[0].reshape(-1, 3).astype(np.int64)

    pos1 = get_acc_view(gltf, bin_data, p1["attributes"]["POSITION"])[0].copy()
    nrm1 = get_acc_view(gltf, bin_data, p1["attributes"]["NORMAL"])[0].copy()
    uv1 = get_acc_view(gltf, bin_data, p1["attributes"]["TEXCOORD_0"])[0].copy()
    idx1 = get_acc_view(gltf, bin_data, p1["indices"])[0].reshape(-1, 3).astype(np.int64)

    n0 = len(pos0)
    all_pos = np.vstack([pos0, pos1])
    all_tris = np.vstack([idx0, idx1 + n0])
    is_face = np.zeros(len(all_pos), dtype=bool)
    is_face[n0:] = True

    cx = spec["cx"]
    y_top = float(all_pos[:, 1].max())
    dy_all = all_pos[:, 1] - y_top

    chin_sl_pre = all_pos[np.abs(dy_all + 0.240) < 0.012]
    pre_chin_hw = float(np.abs(chin_sl_pre[:, 0] - cx).max())
    pre_chin_zf = float(chin_sl_pre[:, 2].max())
    pre_fh_sl = all_pos[(dy_all > -0.11) & (dy_all < -0.02) & (all_pos[:, 2] > 0.0)]
    pre_fh_zf = float(pre_fh_sl[:, 2].max())
    mid1 = (uv1[:, 0] > 0.2) & (uv1[:, 0] < 0.8) & (uv1[:, 1] > 0.2) & (uv1[:, 1] < 0.8)
    pre_nrm_std_y = float(nrm1[mid1, 1].std())

    # 1. Weld prim 0 + prim 1 into unified vertex graph by quantized position
    quant = np.round(all_pos * 10000.0).astype(np.int64)
    key_to_wid = {}
    v_to_w = np.empty(len(all_pos), dtype=np.int64)
    w_pos_list = []
    w_is_face = []
    for vi in range(len(all_pos)):
        k = (int(quant[vi, 0]), int(quant[vi, 1]), int(quant[vi, 2]))
        wid = key_to_wid.get(k)
        if wid is None:
            wid = len(w_pos_list)
            key_to_wid[k] = wid
            w_pos_list.append(all_pos[vi].copy())
            w_is_face.append(bool(is_face[vi]))
        else:
            w_is_face[wid] = w_is_face[wid] or bool(is_face[vi])
        v_to_w[vi] = wid

    w_pos = np.array(w_pos_list, dtype=np.float64)
    w_is_face = np.array(w_is_face, dtype=bool)
    w_tris = v_to_w[all_tris]

    adj = [set() for _ in range(len(w_pos))]
    for a, b, c in w_tris:
        adj[a].add(b); adj[a].add(c)
        adj[b].add(a); adj[b].add(c)
        adj[c].add(a); adj[c].add(b)
    adj_list = [sorted(s) for s in adj]

    w_dy = w_pos[:, 1] - y_top
    w_dx = w_pos[:, 0] - cx
    w_z = w_pos[:, 2]

    blend = smoothstep(-0.275, -0.248, w_dy)
    is_ear = (~w_is_face) & (np.abs(w_dx) > 0.084) & (w_z > -0.036) & (w_z < 0.015) & (w_dy > -0.195) & (w_dy < -0.110)

    new_w_pos = w_pos.copy()

    # 2. Raise chin/jaw vertically (~2 cm) to achieve ~1.28:1 rounded anime head aspect ratio
    non_ear_head = (blend > 0.001) & (~is_ear)
    lift_mask = non_ear_head & (w_dy < -0.115) & (w_dy > -0.275)
    lift = spec["chin_lift"] * smoothstep(-0.115, -0.220, w_dy) * smoothstep(-0.275, -0.245, w_dy)
    new_w_pos[lift_mask, 1] += lift[lift_mask]
    new_w_pos[is_ear, 1] += spec["ear_lift_y"]

    w_dy_new = new_w_pos[:, 1] - y_top

    # 3. Evaluate target width and front contour at raised w_dy_new
    hw_y, hw_v = zip(*spec["hw_pts"])
    zf_y, zf_v = zip(*spec["zf_pts"])
    target_hw = np.interp(w_dy_new, hw_y, hw_v)
    target_zf_center = np.interp(w_dy_new, zf_y, zf_v)

    front_mid_mask = smoothstep(-0.06, 0.015, w_z)
    cur_hw = np.interp(
        w_dy,
        [-0.275, -0.240, -0.210, -0.180, -0.150, -0.120, -0.080, -0.040, 0.000],
        [0.048,  0.068,  0.081,  0.092,  0.092,  0.087,  0.087,  0.078,  0.035],
    )
    scale_x = np.clip(target_hw / np.maximum(cur_hw, 0.015), 0.36, 1.04)
    eff_scale_x = 1.0 + (scale_x - 1.0) * blend * (0.45 + 0.55 * front_mid_mask)

    new_w_pos[non_ear_head, 0] = cx + w_dx[non_ear_head] * eff_scale_x[non_ear_head]

    # Tuck ears cleanly between eye line and jaw corner
    new_w_pos[is_ear, 0] = cx + w_dx[is_ear] * spec["ear_scale_x"]
    new_w_pos[is_ear, 2] = w_z[is_ear] - 0.006

    # Softer anime front cheek contour across X (2.35 exponent preserves gentle cheek fullness)
    dx_after = new_w_pos[:, 0] - cx
    norm_x = np.clip(np.abs(dx_after) / np.maximum(target_hw, 0.018), 0.0, 1.0)
    curve_x = np.sqrt(np.maximum(0.0, 1.0 - 0.80 * (norm_x ** 2.35)))
    target_z_surface = target_zf_center * curve_x

    # Crisp small anime nose ridge at dx=0, nose_dy
    nose_dy = spec["nose_dy"]
    nose_bump = spec["nose_amp"] * np.exp(-((dx_after / 0.011) ** 2 + ((w_dy_new - nose_dy) / 0.015) ** 2))
    target_z_surface = target_z_surface + nose_bump

    z_front_w = smoothstep(-0.010, 0.035, w_z) * blend
    head_mask_z = non_ear_head & (z_front_w > 0.001)
    z_strength = 0.88 * z_front_w[head_mask_z]
    new_w_pos[head_mask_z, 2] = w_z[head_mask_z] * (1.0 - z_strength) + target_z_surface[head_mask_z] * z_strength

    # Pull back any forehead vertices to keep clean clearance behind Hair_Curtains / Slicked
    fh_cap = np.interp(
        w_dy_new,
        [-0.120, -0.080, -0.050, -0.020, 0.000],
        [0.102 if label == "M" else 0.098, 0.096 if label == "M" else 0.092,
         0.090 if label == "M" else 0.086, 0.068 if label == "M" else 0.064, 0.020],
    ) * curve_x
    fh_mask = non_ear_head & (w_dy_new > -0.120) & (new_w_pos[:, 2] > 0.02)
    new_w_pos[fh_mask, 2] = np.minimum(new_w_pos[fh_mask, 2], fh_cap[fh_mask])

    # 4. Weld-preserving Taubin smoothing across non-ear head
    nose_protect = np.exp(-((dx_after / 0.014) ** 2 + ((w_dy_new - nose_dy) / 0.018) ** 2))
    smooth_movable = non_ear_head & (w_dy > -0.256) & (nose_protect < 0.45)
    smoothed = taubin_smooth_welded(new_w_pos, adj_list, smooth_movable, steps=8, lam=0.45, mu=-0.42)
    border_w = smoothstep(-0.262, -0.238, w_dy)
    new_w_pos[smooth_movable] = (
        new_w_pos[smooth_movable] * (1.0 - border_w[smooth_movable, None])
        + smoothed[smooth_movable] * border_w[smooth_movable, None]
    )

    # 5. Recompute welded smooth area-weighted vertex normals + 55% anime ellipsoid blend
    v0 = new_w_pos[w_tris[:, 0]]
    v1 = new_w_pos[w_tris[:, 1]]
    v2 = new_w_pos[w_tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    w_nrm = np.zeros_like(new_w_pos)
    np.add.at(w_nrm, w_tris[:, 0], fn)
    np.add.at(w_nrm, w_tris[:, 1], fn)
    np.add.at(w_nrm, w_tris[:, 2], fn)
    nlen = np.linalg.norm(w_nrm, axis=1, keepdims=True)
    w_nrm = np.where(nlen > 1e-8, w_nrm / np.maximum(nlen, 1e-8), np.array([0.0, 0.0, 1.0]))

    ell_center = np.array([cx, y_top - 0.122, 0.005])
    ell_radii = np.array([0.088, 0.105, 0.100])
    rel = (new_w_pos - ell_center) / (ell_radii ** 2)
    rel_len = np.linalg.norm(rel, axis=1, keepdims=True)
    ell_nrm = rel / np.maximum(rel_len, 1e-8)

    face_nrm_w = 0.55 * smoothstep(-0.235, -0.205, w_dy_new) * smoothstep(0.005, 0.040, new_w_pos[:, 2]) * (~is_ear)
    blended_nrm = w_nrm * (1.0 - face_nrm_w[:, None]) + ell_nrm * face_nrm_w[:, None]
    blen = np.linalg.norm(blended_nrm, axis=1, keepdims=True)
    w_nrm = blended_nrm / np.maximum(blen, 1e-8)

    out_all_pos = all_pos.copy()
    out_all_nrm = np.vstack([nrm0, nrm1]).copy()
    head_vert_mask = dy_all > -0.285
    out_all_pos[head_vert_mask] = new_w_pos[v_to_w[head_vert_mask]].astype(np.float32)
    nrm_update_mask = dy_all > -0.265
    out_all_nrm[nrm_update_mask] = w_nrm[v_to_w[nrm_update_mask]].astype(np.float32)

    out_pos0 = out_all_pos[:n0]
    out_pos1 = out_all_pos[n0:]
    out_nrm0 = out_all_nrm[:n0]
    out_nrm1 = out_all_nrm[n0:]

    # 6. Refit Mat_Face planar UVs cleanly (midline eyes, larger anime feature scale)
    y_eye = y_top + spec["y_eye_dy"]
    out_uv1 = uv1.copy()
    out_uv1[:, 0] = 0.5 + (out_pos1[:, 0] - cx) / spec["uv_w"]
    out_uv1[:, 1] = 0.516 + (y_eye - out_pos1[:, 1]) / spec["uv_h"]

    write_acc_data(gltf, bin_data, p0["attributes"]["POSITION"], out_pos0)
    write_acc_data(gltf, bin_data, p0["attributes"]["NORMAL"], out_nrm0)
    write_acc_data(gltf, bin_data, p1["attributes"]["POSITION"], out_pos1)
    write_acc_data(gltf, bin_data, p1["attributes"]["NORMAL"], out_nrm1)
    write_acc_data(gltf, bin_data, p1["attributes"]["TEXCOORD_0"], out_uv1)

    save_glb(dst, gltf, bin_data)

    # 7. Quantitative QA verification
    post_all = np.vstack([out_pos0, out_pos1])
    post_dy = post_all[:, 1] - y_top
    chin_sl_post = post_all[np.abs(post_dy - spec["chin_y"]) < 0.012]
    post_chin_hw = float(np.abs(chin_sl_post[:, 0] - cx).max())
    post_chin_zf = float(chin_sl_post[:, 2].max())
    post_fh_sl = post_all[(post_dy > -0.11) & (post_dy < -0.02) & (post_all[:, 2] > 0.0)]
    post_fh_zf = float(post_fh_sl[:, 2].max())

    hm = [m for m in gltf["meshes"] if m["name"] == spec["hair_check"]][0]
    hpos = np.vstack([get_acc_view(gltf, bin_data, hp["attributes"]["POSITION"])[0] for hp in hm["primitives"]])
    hair_fh_zf = float(hpos[(hpos[:, 1] > y_top - 0.10) & (hpos[:, 1] < y_top - 0.02) & (hpos[:, 2] > 0.04), 2].max())

    p0_by_wid = {v_to_w[vi]: out_pos0[vi] for vi in range(n0)}
    seam_diffs = [
        np.linalg.norm(out_pos1[vi] - p0_by_wid[v_to_w[n0 + vi]])
        for vi in range(len(out_pos1))
        if v_to_w[n0 + vi] in p0_by_wid
    ]
    max_seam_gap = float(max(seam_diffs)) if seam_diffs else 0.0
    post_nrm_std_y = float(out_nrm1[mid1, 1].std())
    aspect = abs(spec["chin_y"]) / (2.0 * spec["temple_hw"])

    print(f"=== {label} ({spec['file']}) QA ===")
    print(f"  Head aspect H/W:        {aspect:.2f}:1 (chin_dy={spec['chin_y']:.3f}, temple_w={2*spec['temple_hw']:.3f})")
    print(f"  Chin half_w:            {pre_chin_hw:.4f} -> {post_chin_hw:.4f}, z_front: {pre_chin_zf:.4f} -> {post_chin_zf:.4f}")
    print(f"  Forehead max z_front:   {pre_fh_zf:.4f} -> {post_fh_zf:.4f} (Hair_Curtains front z: {hair_fh_zf:.4f})")
    print(f"  Mat_Face center nrm_y std: {pre_nrm_std_y:.4f} -> {post_nrm_std_y:.4f}")
    print(f"  Mat_Face/Skin shared seam verts: {len(seam_diffs)}, max gap: {max_seam_gap:.6f}")
    assert max_seam_gap < 1e-5, f"Seam gap detected: {max_seam_gap}"
    assert post_fh_zf < hair_fh_zf, f"Forehead {post_fh_zf} exceeds Hair_Curtains {hair_fh_zf}"


def main():
    for label, spec in SPECS.items():
        rebuild_body_head(label, spec)
    print("HEAD REBUILD PASS.")


if __name__ == "__main__":
    main()
