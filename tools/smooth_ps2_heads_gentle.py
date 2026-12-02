#!/usr/bin/env python3
"""Gentle, non-destructive head smoothing + forehead clearance + bold PSO face UV pass
on ps2_core_{M,F}.glb.

Reads strictly from backups/ps2_heads_before_redux/ps2_core_{M,F}.glb so all 17
original hairstyles, hats, animations, and natural jaw/neck topology stay intact.

Usage:
    python3 tools/smooth_ps2_heads_gentle.py
"""
from pathlib import Path
import json
import struct
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
PS2_DIR = ROOT / "addons" / "studio_avatar" / "models" / "ps2"
BACKUP_DIR = ROOT / "backups" / "ps2_heads_before_redux"

SPECS = {
    "M": {
        "file": "ps2_core_M.glb",
        "cx": 0.7,
        "brow_z_cap": 0.104,
        "upper_fh_z_cap": 0.095,
        "y_eye_off": -0.140,
        "uv_w": 0.195,
        "uv_h": 0.190,
        "hair_check": "Hair_Curtains.002",
    },
    "F": {
        "file": "ps2_core_F.glb",
        "cx": -0.7,
        "brow_z_cap": 0.101,
        "upper_fh_z_cap": 0.092,
        "y_eye_off": -0.138,
        "uv_w": 0.186,
        "uv_h": 0.182,
        "hair_check": "Hair_Curtains.001",
    },
}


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
    bin_data[off : off + out.nbytes] = out.tobytes()
    acc["min"] = [float(x) for x in out.min(axis=0)]
    acc["max"] = [float(x) for x in out.max(axis=0)]


def taubin_smooth_welded(pos, adj, movable_mask, steps=5, lam=0.40, mu=-0.38):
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


def process_body(label: str, spec: dict):
    src = BACKUP_DIR / spec["file"]
    dst = PS2_DIR / spec["file"]
    assert src.exists(), f"Missing clean backup: {src}"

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

    pre_fh_sl = all_pos[(dy_all > -0.11) & (dy_all < -0.02) & (all_pos[:, 2] > 0.04)]
    pre_fh_zf = float(pre_fh_sl[:, 2].max())
    mid1 = (uv1[:, 0] > 0.2) & (uv1[:, 0] < 0.8) & (uv1[:, 1] > 0.2) & (uv1[:, 1] < 0.8)
    pre_nrm_std_y = float(nrm1[mid1, 1].std())

    # Weld prim 0 + prim 1 by quantized coordinates so seam vertices move identically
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

    is_ear = (~w_is_face) & (np.abs(w_dx) > 0.084) & (w_z > -0.036) & (w_z < 0.015) & (w_dy > -0.195) & (w_dy < -0.110)

    # 1. Light forehead clearance tuck (dy in [-0.11, -0.02], z > 0.04)
    new_w_pos = w_pos.copy()
    fh_mask = (~is_ear) & (w_dy >= -0.110) & (w_dy <= -0.020) & (w_z > 0.04)
    fh_cap = np.interp(
        w_dy,
        [-0.110, -0.055, -0.020],
        [spec["brow_z_cap"], spec["upper_fh_z_cap"], 0.068],
    )
    # Soft X falloff matching curved forehead
    x_fall = np.sqrt(np.maximum(0.0, 1.0 - 0.72 * np.clip(np.abs(w_dx) / 0.085, 0.0, 1.0) ** 2))
    fh_limit = fh_cap * x_fall
    tuck_w = smoothstep(-0.110, -0.095, w_dy) * smoothstep(-0.020, -0.032, w_dy)
    clamped_z = np.minimum(new_w_pos[:, 2], fh_limit)
    new_w_pos[fh_mask, 2] = new_w_pos[fh_mask, 2] * (1.0 - tuck_w[fh_mask]) + clamped_z[fh_mask] * tuck_w[fh_mask]

    # 2. Gentle 5-pass weld-preserving Taubin smoothing on non-ear head/face (dy > -0.250)
    movable = (~is_ear) & (w_dy > -0.250)
    smoothed = taubin_smooth_welded(new_w_pos, adj_list, movable, steps=5, lam=0.40, mu=-0.38)
    border_w = smoothstep(-0.250, -0.228, w_dy)
    new_w_pos[movable] = (
        new_w_pos[movable] * (1.0 - border_w[movable, None])
        + smoothed[movable] * border_w[movable, None]
    )

    # 3. Recompute welded vertex normals + 60% anime ellipsoid normal blend on front Mat_Face
    v0, v1, v2 = new_w_pos[w_tris[:, 0]], new_w_pos[w_tris[:, 1]], new_w_pos[w_tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    w_nrm = np.zeros_like(new_w_pos)
    np.add.at(w_nrm, w_tris[:, 0], fn)
    np.add.at(w_nrm, w_tris[:, 1], fn)
    np.add.at(w_nrm, w_tris[:, 2], fn)
    w_nrm /= np.maximum(np.linalg.norm(w_nrm, axis=1, keepdims=True), 1e-8)

    ell_c = np.array([cx, y_top - 0.135, 0.005])
    ell_r = np.array([0.088, 0.115, 0.106])
    rel = (new_w_pos - ell_c) / (ell_r ** 2)
    ell_nrm = rel / np.maximum(np.linalg.norm(rel, axis=1, keepdims=True), 1e-8)

    face_blend = 0.60 * smoothstep(-0.245, -0.215, w_dy) * smoothstep(0.010, 0.045, new_w_pos[:, 2]) * (~is_ear)
    blended = w_nrm * (1.0 - face_blend[:, None]) + ell_nrm * face_blend[:, None]
    w_nrm = blended / np.maximum(np.linalg.norm(blended, axis=1, keepdims=True), 1e-8)

    out_all_pos = all_pos.copy()
    out_all_nrm = np.vstack([nrm0, nrm1]).copy()
    pos_mask = dy_all > -0.255
    nrm_mask = dy_all > -0.248
    out_all_pos[pos_mask] = new_w_pos[v_to_w[pos_mask]].astype(np.float32)
    out_all_nrm[nrm_mask] = w_nrm[v_to_w[nrm_mask]].astype(np.float32)

    out_pos0, out_pos1 = out_all_pos[:n0], out_all_pos[n0:]
    out_nrm0, out_nrm1 = out_all_nrm[:n0], out_all_nrm[n0:]

    # 4. Bold PSO face UV projection around original eye height
    y_eye = y_top + spec["y_eye_off"]
    out_uv1 = uv1.copy()
    out_uv1[:, 0] = 0.5 + (out_pos1[:, 0] - cx) / spec["uv_w"]
    out_uv1[:, 1] = 0.518 + (y_eye - out_pos1[:, 1]) / spec["uv_h"]

    write_acc_data(gltf, bin_data, p0["attributes"]["POSITION"], out_pos0)
    write_acc_data(gltf, bin_data, p0["attributes"]["NORMAL"], out_nrm0)
    write_acc_data(gltf, bin_data, p1["attributes"]["POSITION"], out_pos1)
    write_acc_data(gltf, bin_data, p1["attributes"]["NORMAL"], out_nrm1)
    write_acc_data(gltf, bin_data, p1["attributes"]["TEXCOORD_0"], out_uv1)

    save_glb(dst, gltf, bin_data)

    # Quantitative QA
    post_all = np.vstack([out_pos0, out_pos1])
    post_dy = post_all[:, 1] - y_top
    post_fh_sl = post_all[(post_dy > -0.11) & (post_dy < -0.02) & (post_all[:, 2] > 0.04)]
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

    print(f"=== {label} ({spec['file']}) QA ===")
    print(f"  Forehead max z_front:      {pre_fh_zf:.4f} -> {post_fh_zf:.4f} (Hair_Curtains front z: {hair_fh_zf:.4f})")
    print(f"  Mat_Face center nrm_y std: {pre_nrm_std_y:.4f} -> {post_nrm_std_y:.4f}")
    print(f"  Mat_Face/Skin shared seam: {len(seam_diffs)} verts, max gap: {max_seam_gap:.6f}")
    assert max_seam_gap < 1e-5
    assert post_fh_zf < hair_fh_zf


def main():
    for label, spec in SPECS.items():
        process_body(label, spec)
    print("GENTLE HEAD SMOOTH PASS.")


if __name__ == "__main__":
    main()
