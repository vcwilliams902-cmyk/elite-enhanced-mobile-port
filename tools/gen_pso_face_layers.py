#!/usr/bin/env python3
"""PSO / Persona 3 face layers for StudioAvatar style "pso" (face_layers_pso/).

Same drawing code as gen_psu_p4_face_layers.py (blink and half-talk frames included, so face animation
keeps working) with period proportions, as on the Nell test: shorter almond eyes and smaller irises,
so white shows either side. Brows, noses, mouths and details are drawn the same way; details are copied.

    python3 tools/gen_pso_face_layers.py
"""
import json
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_psu_p4_face_layers as G  # noqa: E402

SRC = G.ROOT / "addons" / "studio_avatar" / "face_layers"
OUT = G.ROOT / "addons" / "studio_avatar" / "face_layers_pso"

EYE_H = 0.74      # eye opening height
IRIS_RX = 0.84    # iris width
IRIS_RY = 0.74    # iris height: a rounder, smaller iris in a shorter eye

for st in G.EYE_STYLES.values():
    st["h"] *= EYE_H
    st["iris_rx"] *= IRIS_RX
    st["iris_ry"] *= IRIS_RY
    st["crease_dy"] *= 0.85


def main():
    for sub in ("eyes", "brows", "noses", "mouths"):
        (OUT / sub).mkdir(parents=True, exist_ok=True)
    shutil.copytree(SRC / "details", OUT / "details", dirs_exist_ok=True, ignore=shutil.ignore_patterns("*.import"))
    shutil.copy(SRC / "manifest.json", OUT / "manifest.json")
    G.FACE_DIR = OUT
    manifest = json.loads((OUT / "manifest.json").read_text())
    for eye_name in manifest["eyes"]:
        b, i, t = G.gen_eye_style(eye_name, G.EYE_STYLES[eye_name])
        b.save(OUT / "eyes" / f"{eye_name}_base.png")
        i.save(OUT / "eyes" / f"{eye_name}_iris.png")
        t.save(OUT / "eyes" / f"{eye_name}_top.png")
    bb, bi, bt = G.gen_blink_layers()
    bb.save(OUT / "eyes" / "_blink_base.png")
    bi.save(OUT / "eyes" / "_blink_iris.png")
    bt.save(OUT / "eyes" / "_blink_top.png")
    for n in manifest["brows"]:
        G.gen_brow(G.BROW_SPECS[n]).save(OUT / "brows" / f"{n}.png")
    for n in manifest["noses"]:
        G.gen_nose(n).save(OUT / "noses" / f"{n}.png")
    for n in manifest["mouths"]:
        G.gen_mouth(n).save(OUT / "mouths" / f"{n}.png")
    G.gen_mouth("_talk_half").save(OUT / "mouths" / "_talk_half.png")
    G.compose_default_face("bright", "neutral", "tick", "smile").save(OUT / "default_face.png")
    print("PSO face layers ->", OUT)


if __name__ == "__main__":
    main()
