#!/usr/bin/env python3
"""Generate PSU / Persona 4 anime face layers for StudioAvatar (256x256, 4x supersampled).

Preserves all manifest.json keys and UV anchor coordinates while replacing the Mii-like
features with sleek Soejima/Sonic-Team-inspired eyes, brows, noses, and mouths, plus
hidden PS2-era texture-swap layers (_blink_*, _talk_half).

Usage:
    python3 tools/gen_psu_p4_face_layers.py
"""
from pathlib import Path
import json
import math
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
FACE_DIR = ROOT / "addons" / "studio_avatar" / "face_layers"
PS2_DIR = ROOT / "addons" / "studio_avatar" / "models" / "ps2"

S = 256
K = 4
SK = S * K

EX = 50.0
EY = 134.0

INK = (28, 22, 34, 255)
LID_CREASE = (108, 66, 62, 160)
LOWER_LASH = (78, 52, 58, 170)
SCLERA = (250, 250, 254, 255)
SCLERA_SHADE = (194, 200, 222, 255)
NOSE_INK = (114, 66, 60, 235)
NOSE_SOFT = (114, 66, 60, 125)
MOUTH_INK = (128, 56, 56, 255)
MOUTH_SHADE = (154, 88, 82, 145)
MOUTH_FILL = (152, 58, 64, 255)
TEETH = (252, 248, 246, 255)
TONGUE = (204, 96, 102, 255)
WHITE = (255, 255, 255, 255)


def bez(p0, p1, p2, n=48):
    return [
        (
            (1.0 - t) ** 2 * p0[0] + 2.0 * (1.0 - t) * t * p1[0] + t * t * p2[0],
            (1.0 - t) ** 2 * p0[1] + 2.0 * (1.0 - t) * t * p1[1] + t * t * p2[1],
        )
        for t in (i / n for i in range(n + 1))
    ]


def kpts(pts):
    return [(x * K, y * K) for x, y in pts]


def tapered(draw, pts, w0, w1, w2, fill):
    n = len(pts)
    if n < 2:
        return
    for i, (x, y) in enumerate(pts):
        t = i / (n - 1)
        w = (w0 + (w1 - w0) * t * 2.0) if t < 0.5 else (w1 + (w2 - w1) * (t - 0.5) * 2.0)
        r = max(0.5, w * K * 0.5)
        draw.ellipse((x * K - r, y * K - r, x * K + r, y * K + r), fill=fill)


# ---------------------------------------------------------------------------
# Eye presets (bold Dreamcast / PSO / P4 proportions: x=[28..116] & [140..228], y=[88..174])
# ---------------------------------------------------------------------------
EYE_STYLES = {
    "bright": dict(
        w=32.0, h=29.0, outer_y=-4.0, inner_y=4.0,
        up_arch=1.78, lo_arch=1.18, lash=(3.4, 8.8, 7.2),
        wing=(8.0, -5.0), crease_dy=-5.8, iris_rx=18.5, iris_ry=24.5,
        iris_y=1.0, pupil_scale=1.0, slit=False, droop=False,
    ),
    "sharp": dict(
        w=32.0, h=23.0, outer_y=-6.0, inner_y=3.5,
        up_arch=1.55, lo_arch=0.95, lash=(3.2, 8.0, 7.0),
        wing=(8.5, -5.5), crease_dy=-5.0, iris_rx=17.0, iris_ry=20.0,
        iris_y=0.5, pupil_scale=0.92, slit=False, droop=False,
    ),
    "cool": dict(
        w=33.0, h=22.5, outer_y=-7.0, inner_y=3.0,
        up_arch=1.40, lo_arch=0.92, lash=(3.4, 8.4, 7.4),
        wing=(9.5, -6.0), crease_dy=-5.0, iris_rx=17.5, iris_ry=20.0,
        iris_y=0.5, pupil_scale=0.92, slit=False, droop=False,
    ),
    "cheerful": dict(
        w=31.0, h=21.0, outer_y=-3.0, inner_y=2.0,
        up_arch=1.85, lo_arch=0.28, lash=(3.4, 8.2, 6.2),
        wing=(6.5, -3.0), crease_dy=-5.4, iris_rx=17.5, iris_ry=19.5,
        iris_y=2.5, pupil_scale=0.98, slit=False, droop=False,
    ),
    "round": dict(
        w=30.5, h=31.0, outer_y=-1.5, inner_y=3.0,
        up_arch=1.82, lo_arch=1.35, lash=(3.2, 8.4, 6.2),
        wing=(5.5, -3.0), crease_dy=-6.0, iris_rx=19.2, iris_ry=25.5,
        iris_y=0.5, pupil_scale=1.06, slit=False, droop=False,
    ),
    "tired": dict(
        w=31.5, h=20.0, outer_y=3.0, inner_y=1.5,
        up_arch=1.24, lo_arch=1.05, lash=(3.0, 7.0, 5.6),
        wing=(5.0, 1.5), crease_dy=-4.8, iris_rx=16.8, iris_ry=18.8,
        iris_y=1.5, pupil_scale=0.90, slit=False, droop=True,
    ),
    "narrow": dict(
        w=32.0, h=17.0, outer_y=-3.0, inner_y=2.0,
        up_arch=1.35, lo_arch=0.80, lash=(3.2, 7.4, 6.4),
        wing=(7.0, -3.5), crease_dy=-4.5, iris_rx=15.8, iris_ry=16.5,
        iris_y=0.5, pupil_scale=0.88, slit=False, droop=False,
    ),
    "stern": dict(
        w=32.0, h=21.0, outer_y=-5.5, inner_y=3.5,
        up_arch=1.35, lo_arch=0.92, lash=(3.6, 8.4, 7.0),
        wing=(7.5, -5.0), crease_dy=-5.0, iris_rx=16.8, iris_ry=19.0,
        iris_y=0.5, pupil_scale=0.88, slit=False, droop=False,
    ),
    "calm": dict(
        w=31.0, h=24.5, outer_y=-2.0, inner_y=2.5,
        up_arch=1.60, lo_arch=1.10, lash=(3.0, 7.6, 6.0),
        wing=(6.0, -2.5), crease_dy=-5.4, iris_rx=17.6, iris_ry=21.8,
        iris_y=1.0, pupil_scale=0.96, slit=False, droop=False,
    ),
    "soft": dict(
        w=31.0, h=28.0, outer_y=3.0, inner_y=2.0,
        up_arch=1.72, lo_arch=1.24, lash=(3.2, 8.2, 6.4),
        wing=(6.0, 1.5), crease_dy=-5.6, iris_rx=18.5, iris_ry=24.0,
        iris_y=1.0, pupil_scale=1.02, slit=False, droop=False,
    ),
    "slit": dict(
        w=32.0, h=24.0, outer_y=-6.0, inner_y=3.0,
        up_arch=1.65, lo_arch=1.02, lash=(3.4, 8.4, 7.2),
        wing=(9.0, -6.0), crease_dy=-5.4, iris_rx=18.0, iris_ry=21.5,
        iris_y=0.5, pupil_scale=0.95, slit=True, droop=False,
    ),
}


def build_iris_patch(rx, ry, slit=False):
    """Build grayscale iris RGBA patch (1024x1024 coords centered at (0,0)) for shader iris_ramp."""
    pad = int(max(rx, ry) * K + 16)
    w = h = pad * 2
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = (xx - pad) / (rx * K)
    dy = (yy - pad) / (ry * K)
    r2 = dx * dx + dy * dy
    dist = np.sqrt(np.maximum(r2, 1e-6))

    # Vertical gradient t in [0..1] (0=top dark shadow, 1=bottom bright highlight)
    t_vert = np.clip((dy + 1.0) * 0.5, 0.0, 1.0)

    # Radial iris fiber subtle streaks
    ang = np.arctan2(dy, dx)
    fibers = 0.5 + 0.5 * np.sin(ang * 22.0 + np.sin(ang * 7.0) * 1.4)
    fiber_mod = (fibers - 0.5) * 0.10 * np.clip(1.0 - np.abs(dist - 0.58) * 2.2, 0.0, 1.0)

    # Lower crescent glow arc (PSU / Persona 4 signature jewel catch)
    crescent = np.exp(-((dy - 0.46) / 0.25) ** 2) * np.clip(1.0 - (dx / 0.72) ** 2, 0.0, 1.0)

    # Limbal dark ring on outer 16%
    limbal = np.clip((dist - 0.80) / 0.18, 0.0, 1.0)

    # Upper lid shadow drop on top 32%
    top_shadow = np.clip((-dy - 0.28) / 0.52, 0.0, 1.0)

    val = 0.28 + 0.44 * t_vert + fiber_mod + 0.38 * crescent
    val = val * (1.0 - 0.65 * limbal) * (1.0 - 0.52 * top_shadow)
    val_u8 = np.clip(val * 255.0, 18, 248).astype(np.uint8)

    # Smooth anti-aliased edge alpha
    alpha = np.clip((1.0 - dist) * (min(rx, ry) * K * 0.45), 0.0, 1.0)
    alpha_u8 = (alpha * 255.0).astype(np.uint8)

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[..., 0] = val_u8
    rgba[..., 1] = val_u8
    rgba[..., 2] = val_u8
    rgba[..., 3] = alpha_u8
    return Image.fromarray(rgba, mode="RGBA"), pad


def gen_eye_style(name, st):
    base_img = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
    iris_img = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
    top_img = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))

    iris_patch, pad = build_iris_patch(st["iris_rx"], st["iris_ry"], st["slit"])

    for side in (-1.0, 1.0):
        cx = 128.0 + side * EX
        cy = EY
        w = st["w"]
        h = st["h"]
        inner = (cx - side * w, cy + st["inner_y"])
        outer = (cx + side * w, cy + st["outer_y"])

        up_ctrl = (cx - side * w * 0.08, cy - h * st["up_arch"])
        lo_ctrl = (cx + side * w * 0.08, cy + h * st["lo_arch"])

        up = bez(inner, up_ctrl, outer, 60)
        lo = bez(outer, lo_ctrl, inner, 60)

        # Aperture mask
        mask = Image.new("L", (SK, SK), 0)
        ImageDraw.Draw(mask).polygon(kpts(up + lo), fill=255)

        # 1) Sclera base + soft upper lid shadow band following upper curve
        sclera_layer = Image.new("RGBA", (SK, SK), SCLERA)
        sd = ImageDraw.Draw(sclera_layer)
        shadow_poly = up + [(x, y + h * 0.34) for (x, y) in reversed(up)]
        sd.polygon(kpts(shadow_poly), fill=SCLERA_SHADE)
        # Soften boundary by drawing a slightly translucent mid-band
        mid_poly = [(x, y + h * 0.22) for (x, y) in up] + [(x, y + h * 0.44) for (x, y) in reversed(up)]
        sd.polygon(kpts(mid_poly), fill=(224, 228, 240, 210))
        base_img.paste(sclera_layer, (0, 0), mask)

        # 2) Iris clipped cleanly to eye aperture
        ix = cx - side * 1.4
        iy = cy + st["iris_y"]
        iris_layer = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
        iris_layer.paste(iris_patch, (int(ix * K - pad), int(iy * K - pad)), iris_patch)
        iris_clipped = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
        iris_clipped.paste(iris_layer, (0, 0), mask)
        iris_img = Image.alpha_composite(iris_img, iris_clipped)

        # 3) Top layer: pupil + catchlights (clipped to aperture) + lashes + eyelid crease
        top_inner = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
        td_in = ImageDraw.Draw(top_inner)

        # Pupil (oval or vertical cat slit)
        if st["slit"]:
            prx = st["iris_rx"] * 0.18
            pry = st["iris_ry"] * 0.68
        else:
            prx = st["iris_rx"] * 0.34 * st["pupil_scale"]
            pry = st["iris_ry"] * 0.40 * st["pupil_scale"]
        td_in.ellipse(
            ((ix - prx) * K, (iy - pry) * K, (ix + prx) * K, (iy + pry) * K),
            fill=INK,
        )

        # Primary upper-left catchlight (consistent light direction across both eyes)
        c1_x = ix - st["iris_rx"] * 0.34
        c1_y = iy - st["iris_ry"] * 0.34
        c1_r = st["iris_rx"] * 0.30
        td_in.ellipse(
            ((c1_x - c1_r) * K, (c1_y - c1_r * 1.15) * K, (c1_x + c1_r) * K, (c1_y + c1_r * 1.15) * K),
            fill=WHITE,
        )
        # Secondary lower-right jewel sparkle
        c2_x = ix + st["iris_rx"] * 0.30
        c2_y = iy + st["iris_ry"] * 0.32
        c2_r = st["iris_rx"] * 0.15
        td_in.ellipse(
            ((c2_x - c2_r) * K, (c2_y - c2_r) * K, (c2_x + c2_r) * K, (c2_y + c2_r) * K),
            fill=(255, 255, 255, 235),
        )

        top_clipped = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
        top_clipped.paste(top_inner, (0, 0), mask)
        top_img = Image.alpha_composite(top_img, top_clipped)

        # Lashes & eyelid crease (unclipped, cleanly framing aperture)
        td = ImageDraw.Draw(top_img)
        l0, l1, l2 = st["lash"]
        tapered(td, up, l0, l1, l2, INK)

        # Sharp outer eyelash wing
        wx, wy = st["wing"]
        wing_pts = bez(
            outer,
            (outer[0] + side * wx * 0.55, outer[1] + wy * 0.35),
            (outer[0] + side * wx, outer[1] + wy),
            18,
        )
        tapered(td, wing_pts, l2 * 0.85, l2 * 0.52, 0.8, INK)

        # Delicate outer lower lash accent (not full heavy outline—classic P4/PSU)
        tapered(td, lo[4:28], 1.8, 2.0, 0.8, LOWER_LASH)

        # Subtle upper eyelid crease arc
        crease_pts = bez(
            (inner[0] + side * 4.0, inner[1] + st["crease_dy"] * 0.55),
            (up_ctrl[0], up_ctrl[1] * 0.48 + (cy - h * 0.65) * 0.52 + st["crease_dy"]),
            (outer[0] - side * 2.0, outer[1] + st["crease_dy"] * 0.70),
            36,
        )
        tapered(td, crease_pts, 0.7, 1.35, 0.7, LID_CREASE)

        if st["droop"]:
            bag_pts = bez(
                (inner[0] + side * 6.0, cy + h * 0.78),
                (cx, cy + h * 1.15),
                (outer[0] - side * 7.0, cy + h * 0.85),
                24,
            )
            tapered(td, bag_pts, 0.6, 1.1, 0.6, (124, 76, 72, 115))

    return (
        base_img.resize((S, S), Image.LANCZOS),
        iris_img.resize((S, S), Image.LANCZOS),
        top_img.resize((S, S), Image.LANCZOS),
    )


def gen_blink_layers():
    empty = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    top_img = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
    td = ImageDraw.Draw(top_img)
    for side in (-1.0, 1.0):
        cx = 128.0 + side * EX
        cy = EY + 3.0
        w = 30.0
        inner = (cx - side * w, cy - 1.0)
        mid = (cx, cy + 8.5)
        outer = (cx + side * w, cy - 2.5)
        pts = bez(inner, mid, outer, 48)
        tapered(td, pts, 2.4, 6.2, 4.8, INK)
        wing = bez(outer, (outer[0] + side * 4.5, outer[1] - 0.8), (outer[0] + side * 7.5, outer[1] - 3.0), 14)
        tapered(td, wing, 4.2, 2.2, 0.9, INK)
        crease = bez(
            (inner[0] + side * 4.5, inner[1] - 6.0),
            (cx, cy - 2.2),
            (outer[0] - side * 3.5, outer[1] - 5.5),
            28,
        )
        tapered(td, crease, 0.8, 1.4, 0.8, LID_CREASE)
    return empty, empty.copy(), top_img.resize((S, S), Image.LANCZOS)


# ---------------------------------------------------------------------------
# Brows (MUST be pure white RGB (255,255,255) with alpha for brow_color tint!)
# ---------------------------------------------------------------------------
BROW_SPECS = {
    "neutral":   dict(y0=0.0,  y1=-4.5, y2=0.5,  w=(4.8, 4.0, 1.5)),
    "arched":    dict(y0=1.5,  y1=-9.0, y2=0.5,  w=(4.2, 3.8, 1.3)),
    "thick":     dict(y0=0.5,  y1=-4.0, y2=0.5,  w=(7.0, 6.2, 2.8)),
    "thin":      dict(y0=0.5,  y1=-5.0, y2=0.5,  w=(2.8, 2.5, 1.0)),
    "furrowed":  dict(y0=5.0,  y1=-2.5, y2=-5.0, w=(6.0, 5.0, 2.0)),
    "worried":   dict(y0=-5.5, y1=-2.5, y2=4.5,  w=(4.5, 3.8, 1.4)),
    "straight":  dict(y0=-0.5, y1=-1.2, y2=-1.0, w=(4.8, 4.2, 1.8)),
}


def gen_brow(spec):
    img = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    by = 82.0
    for side in (-1.0, 1.0):
        cx = 128.0 + side * EX
        pts = bez(
            (cx - side * 26.0, by + spec["y0"]),
            (cx + side * 2.0, by + spec["y1"]),
            (cx + side * 29.0, by + spec["y2"]),
            36,
        )
        tapered(d, pts, spec["w"][0], spec["w"][1], spec["w"][2], WHITE)
    # Keep RGB strictly white (255,255,255) and only downsample alpha cleanly
    out = img.resize((S, S), Image.LANCZOS)
    arr = np.array(out)
    arr[..., 0] = 255
    arr[..., 1] = 255
    arr[..., 2] = 255
    return Image.fromarray(arr, mode="RGBA")


# ---------------------------------------------------------------------------
# Noses (crisp stylized shadow strokes centered near x=128, y=176..188)
# ---------------------------------------------------------------------------
def gen_nose(style):
    img = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if style == "tick":
        tapered(d, bez((130.0, 178.0), (126.5, 182.8), (128.8, 186.5), 18), 1.4, 2.9, 1.4, NOSE_INK)
    elif style == "bridge":
        tapered(d, bez((129.5, 162.0), (127.5, 173.0), (126.2, 184.0), 24), 1.2, 2.2, 1.5, NOSE_SOFT)
        tapered(d, bez((126.2, 184.0), (128.5, 186.8), (132.2, 185.0), 14), 1.6, 2.9, 1.3, NOSE_INK)
    elif style == "button":
        tapered(d, bez((124.2, 184.0), (128.0, 187.0), (131.8, 184.0), 16), 1.3, 2.8, 1.3, NOSE_INK)
        tapered(d, [(128.8, 180.0), (127.5, 182.5)], 1.0, 1.4, 0.9, NOSE_SOFT)
    elif style == "angular":
        tapered(d, bez((130.0, 172.0), (125.5, 181.5), (126.0, 185.5), 20), 1.3, 2.7, 1.8, NOSE_INK)
        tapered(d, [(126.0, 185.5), (132.2, 186.8)], 2.0, 2.8, 1.2, NOSE_INK)
    elif style == "dot":
        tapered(d, [(127.0, 184.0), (129.5, 184.8)], 2.0, 3.0, 1.8, NOSE_INK)
    return img.resize((S, S), Image.LANCZOS)


# ---------------------------------------------------------------------------
# Mouths (wider expressive anime lines + lower lip shadow tick, y=203..220)
# ---------------------------------------------------------------------------
def gen_mouth(style):
    img = Image.new("RGBA", (SK, SK), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    my = 209.0
    if style == "neutral":
        tapered(d, bez((114.5, my + 0.5), (128.0, my + 2.0), (141.5, my + 0.5), 24), 1.4, 2.9, 1.4, MOUTH_INK)
        tapered(d, bez((123.5, my + 5.6), (128.0, my + 6.2), (132.5, my + 5.6), 12), 0.8, 1.5, 0.8, MOUTH_SHADE)
    elif style == "smile":
        tapered(d, bez((112.0, my - 2.0), (128.0, my + 7.2), (144.0, my - 2.0), 28), 1.5, 3.2, 1.5, MOUTH_INK)
        tapered(d, bez((123.0, my + 8.6), (128.0, my + 9.4), (133.0, my + 8.6), 12), 0.8, 1.5, 0.8, MOUTH_SHADE)
    elif style == "smirk":
        tapered(d, bez((113.5, my + 1.5), (129.5, my + 3.8), (143.5, my - 3.5), 28), 1.4, 3.1, 1.5, MOUTH_INK)
        tapered(d, bez((123.5, my + 6.4), (128.5, my + 6.8), (133.0, my + 5.8), 12), 0.8, 1.4, 0.8, MOUTH_SHADE)
    elif style == "grin":
        top = bez((111.5, my - 2.5), (128.0, my + 0.2), (144.5, my - 2.5), 28)
        bot = bez((144.5, my - 2.5), (128.0, my + 13.5), (111.5, my - 2.5), 28)
        d.polygon(kpts(top + bot), fill=TEETH)
        tapered(d, top, 1.7, 3.2, 1.7, MOUTH_INK)
        tapered(d, bot, 1.4, 2.7, 1.4, MOUTH_INK)
    elif style == "stoic":
        tapered(d, bez((117.5, my + 0.5), (128.0, my + 0.9), (138.5, my + 0.5), 18), 1.7, 3.1, 1.7, MOUTH_INK)
        tapered(d, bez((124.0, my + 5.2), (128.0, my + 5.6), (132.0, my + 5.2), 10), 0.8, 1.4, 0.8, MOUTH_SHADE)
    elif style == "frown":
        tapered(d, bez((114.5, my + 3.6), (128.0, my - 2.2), (141.5, my + 3.6), 24), 1.5, 3.1, 1.5, MOUTH_INK)
        tapered(d, bez((123.5, my + 5.0), (128.0, my + 4.8), (132.5, my + 5.0), 10), 0.8, 1.4, 0.8, MOUTH_SHADE)
    elif style == "open":
        top = bez((115.5, my - 2.0), (128.0, my - 0.5), (140.5, my - 2.0), 24)
        bot = bez((140.5, my - 2.0), (128.0, my + 13.5), (115.5, my - 2.0), 24)
        mask = Image.new("L", (SK, SK), 0)
        ImageDraw.Draw(mask).polygon(kpts(top + bot), fill=255)
        inner = Image.new("RGBA", (SK, SK), MOUTH_FILL)
        idraw = ImageDraw.Draw(inner)
        idraw.rectangle((114 * K, (my - 3.5) * K, 142 * K, (my + 1.8) * K), fill=TEETH)
        idraw.ellipse((119 * K, (my + 3.5) * K, 137 * K, (my + 13.5) * K), fill=TONGUE)
        img.paste(inner, (0, 0), mask)
        tapered(d, top, 1.7, 3.2, 1.7, MOUTH_INK)
        tapered(d, bot, 1.3, 2.5, 1.3, MOUTH_INK)
    elif style == "_talk_half":
        top = bez((116.5, my - 1.0), (128.0, my), (139.5, my - 1.0), 22)
        bot = bez((139.5, my - 1.0), (128.0, my + 7.8), (116.5, my - 1.0), 22)
        mask = Image.new("L", (SK, SK), 0)
        ImageDraw.Draw(mask).polygon(kpts(top + bot), fill=255)
        inner = Image.new("RGBA", (SK, SK), MOUTH_FILL)
        idraw = ImageDraw.Draw(inner)
        idraw.rectangle((115 * K, (my - 2.5) * K, 141 * K, (my + 1.2) * K), fill=TEETH)
        img.paste(inner, (0, 0), mask)
        tapered(d, top, 1.5, 3.0, 1.5, MOUTH_INK)
        tapered(d, bot, 1.2, 2.2, 1.2, MOUTH_INK)
    elif style == "cat":
        tapered(d, bez((113.5, my + 0.5), (120.5, my + 6.0), (128.0, my + 0.5), 18), 1.4, 2.8, 2.0, MOUTH_INK)
        tapered(d, bez((128.0, my + 0.5), (135.5, my + 6.0), (142.5, my + 0.5), 18), 2.0, 2.8, 1.4, MOUTH_INK)
    return img.resize((S, S), Image.LANCZOS)


def compose_default_face(eye_name="bright", brow_name="neutral", nose_name="tick", mouth_name="smile",
                         eye_rgb=(52, 112, 208), skin_rgb=(242, 207, 181), brow_rgb=(46, 30, 20)):
    """Composite a 256x256 default face texture matching face_compositor.gdshader."""
    base = Image.new("RGBA", (S, S), skin_rgb + (255,))
    eb = Image.open(FACE_DIR / "eyes" / f"{eye_name}_base.png").convert("RGBA")
    ei = Image.open(FACE_DIR / "eyes" / f"{eye_name}_iris.png").convert("RGBA")
    et = Image.open(FACE_DIR / "eyes" / f"{eye_name}_top.png").convert("RGBA")
    br = Image.open(FACE_DIR / "brows" / f"{brow_name}.png").convert("RGBA")
    ns = Image.open(FACE_DIR / "noses" / f"{nose_name}.png").convert("RGBA")
    mt = Image.open(FACE_DIR / "mouths" / f"{mouth_name}.png").convert("RGBA")

    base = Image.alpha_composite(base, eb)

    # Apply 3-zone iris_ramp to grayscale iris
    ir = np.array(ei, dtype=np.float32) / 255.0
    t = ir[..., 0]
    c = np.array(eye_rgb, dtype=np.float32) / 255.0
    upper = c * np.array([0.28, 0.30, 0.40])
    mid = np.minimum(c * 1.15, 1.0)
    lower = c * 0.30 + np.array([1.0, 0.98, 0.94]) * 0.70
    out_rgb = np.zeros((S, S, 3), dtype=np.float32)
    m1 = t < 0.42
    m2 = (t >= 0.42) & (t < 0.76)
    m3 = t >= 0.76
    u1 = (t[m1] / 0.42)[..., None]
    u2 = ((t[m2] - 0.42) / 0.34)[..., None]
    u3 = ((t[m3] - 0.76) / 0.24)[..., None]
    out_rgb[m1] = upper * (1.0 - u1) + c * u1
    out_rgb[m2] = c * (1.0 - u2) + mid * u2
    out_rgb[m3] = mid * (1.0 - u3) + lower * u3
    ir_tinted = np.zeros((S, S, 4), dtype=np.uint8)
    ir_tinted[..., :3] = np.clip(out_rgb * 255.0, 0, 255).astype(np.uint8)
    ir_tinted[..., 3] = np.clip(ir[..., 3] * 255.0, 0, 255).astype(np.uint8)
    base = Image.alpha_composite(base, Image.fromarray(ir_tinted, mode="RGBA"))

    base = Image.alpha_composite(base, et)

    br_arr = np.array(br, dtype=np.float32)
    br_arr[..., 0] = br_arr[..., 0] * (brow_rgb[0] / 255.0)
    br_arr[..., 1] = br_arr[..., 1] * (brow_rgb[1] / 255.0)
    br_arr[..., 2] = br_arr[..., 2] * (brow_rgb[2] / 255.0)
    base = Image.alpha_composite(base, Image.fromarray(np.clip(br_arr, 0, 255).astype(np.uint8), mode="RGBA"))

    base = Image.alpha_composite(base, ns)
    base = Image.alpha_composite(base, mt)
    return base


def main():
    manifest = json.loads((FACE_DIR / "manifest.json").read_text())

    for eye_name in manifest["eyes"]:
        b, i, t = gen_eye_style(eye_name, EYE_STYLES[eye_name])
        b.save(FACE_DIR / "eyes" / f"{eye_name}_base.png")
        i.save(FACE_DIR / "eyes" / f"{eye_name}_iris.png")
        t.save(FACE_DIR / "eyes" / f"{eye_name}_top.png")

    bb, bi, bt = gen_blink_layers()
    bb.save(FACE_DIR / "eyes" / "_blink_base.png")
    bi.save(FACE_DIR / "eyes" / "_blink_iris.png")
    bt.save(FACE_DIR / "eyes" / "_blink_top.png")

    for brow_name in manifest["brows"]:
        gen_brow(BROW_SPECS[brow_name]).save(FACE_DIR / "brows" / f"{brow_name}.png")

    for nose_name in manifest["noses"]:
        gen_nose(nose_name).save(FACE_DIR / "noses" / f"{nose_name}.png")

    for mouth_name in manifest["mouths"]:
        gen_mouth(mouth_name).save(FACE_DIR / "mouths" / f"{mouth_name}.png")
    gen_mouth("_talk_half").save(FACE_DIR / "mouths" / "_talk_half.png")

    # Update default preview faces
    compose_default_face("bright", "neutral", "tick", "smile").save(FACE_DIR / "default_face.png")
    compose_default_face("sharp", "neutral", "tick", "neutral").save(PS2_DIR / "ps2_core_M_default_face.png")
    compose_default_face("bright", "neutral", "tick", "smile").save(PS2_DIR / "ps2_core_F_default_face.png")
    print("Generated PSU/P4 face layers successfully.")


if __name__ == "__main__":
    main()
