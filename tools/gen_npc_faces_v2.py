#!/usr/bin/env python3
"""Simple PS2-era anime faces (256px, drawn 4x and downsampled). Planar 0.20 m face patch.

Usage: gen_npc_faces_v2.py OUT_DIR
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw

S = 256
K = 4
SKIN = (242, 207, 181)
INK = (34, 26, 34, 255)
LID = (120, 72, 66, 255)
MOUTH = (150, 78, 72, 255)
WHITE = (250, 250, 252, 255)
SHADE = (206, 214, 232, 255)
EYES = {  # dark top, mid, bright bottom
    "blue": ((24, 48, 112), (52, 112, 208), (128, 196, 250)),
    "brown": ((52, 28, 18), (116, 68, 40), (190, 130, 82)),
    "green": ((16, 66, 46), (40, 136, 92), (124, 214, 158)),
    "amber": ((98, 52, 12), (190, 120, 32), (246, 196, 92)),
}
# eye half width, half height, upper-lid slant, lash thickness, brow rise/slant, mouth kind
STYLES = {
    "m_sharp": dict(w=27, h=20, outer=2, lash=7, brow=(5, -5), brow_w=6, mouth="smirk", iris=15),
    "m_calm": dict(w=26, h=21, outer=-1, lash=6, brow=(-1, 1), brow_w=6, mouth="flat", iris=15),
    "f_bright": dict(w=27, h=26, outer=3, lash=8, brow=(-2, 1), brow_w=4, mouth="smile", iris=17),
    "f_cool": dict(w=28, h=21, outer=6, lash=8, brow=(2, -3), brow_w=4, mouth="flat", iris=16),
}
EX, EY = 46, 134  # eye centre: 128 +/- EX, EY


def bez(p0, p1, p2, n=24):
    return [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
             (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1])
            for t in (i / n for i in range(n + 1))]


def k(pts):
    return [(x * K, y * K) for x, y in pts]


def tapered(d, pts, w0, w1, w2, fill):
    n = len(pts)
    for i, (x, y) in enumerate(pts):
        t = i / (n - 1)
        w = (w0 + (w1 - w0) * t * 2) if t < 0.5 else (w1 + (w2 - w1) * (t - 0.5) * 2)
        r = w * K / 2
        d.ellipse((x * K - r, y * K - r, x * K + r, y * K + r), fill=fill)


def eye(img, side, st, cols):
    cx, cy = 128 + side * EX, EY
    w, h = st["w"], st["h"]
    inner = (cx - side * w, cy + h * 0.10)
    outer = (cx + side * w, cy - st["outer"])
    up = bez(inner, (cx - side * w * 0.10, cy - h * 2.0), outer, 60)
    lo = bez(outer, (cx + side * w * 0.10, cy + h * 1.75), inner, 60)
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).polygon(k(up + lo), fill=255)
    layer = Image.new("RGBA", img.size, WHITE)
    d = ImageDraw.Draw(layer)
    d.rectangle((0, 0, S * K, (cy - h * 0.45) * K), fill=SHADE)
    ir = st["iris"]
    ih = max(h * 0.98, ir * 1.12)
    ix, iy = cx - side * 1.5, cy + h * 0.02
    steps = 48  # vertical dark-to-bright iris gradient, the main anime cue
    im = Image.new("L", img.size, 0)
    ImageDraw.Draw(im).ellipse(((ix - ir) * K, (iy - ih) * K, (ix + ir) * K, (iy + ih) * K), fill=255)
    g = Image.new("RGBA", img.size)
    gd = ImageDraw.Draw(g)
    for i in range(steps):
        t = i / (steps - 1)
        a, b, u = (cols[0], cols[1], t * 2) if t < 0.5 else (cols[1], cols[2], t * 2 - 1)
        c = tuple(int(a[j] + (b[j] - a[j]) * u) for j in range(3)) + (255,)
        y0 = iy - ih + 2 * ih * i / steps
        gd.rectangle((0, y0 * K, S * K, (y0 + 2 * ih / steps) * K + 1), fill=c)
    layer.paste(g, (0, 0), im)
    d = ImageDraw.Draw(layer)
    d.ellipse(((ix - ir) * K, (iy - ih) * K, (ix + ir) * K, (iy + ih) * K), outline=cols[0] + (255,), width=2 * K)
    pr = ir * 0.40
    d.ellipse(((ix - pr) * K, (iy - pr * 1.4) * K, (ix + pr) * K, (iy + pr * 1.4) * K), fill=INK)
    hr = ir * 0.36  # both highlights on the same screen side
    hx, hy = ix - ir * 0.34, iy - ih * 0.40
    d.ellipse(((hx - hr) * K, (hy - hr * 1.2) * K, (hx + hr) * K, (hy + hr * 1.2) * K), fill=WHITE)
    img.paste(layer, (0, 0), mask)
    d = ImageDraw.Draw(img)
    tapered(d, up, st["lash"] * 0.45, st["lash"], st["lash"] * 0.75, INK)
    if st["lash"] >= 8:
        ox, oy = outer
        tapered(d, bez(outer, (ox + side * 3, oy - 1), (ox + side * 6, oy - 6), 12), 6, 4, 1, INK)
    tapered(d, lo[10:34], 1.2, 2.4, 1.0, LID)
    b0, b1 = st["brow"]
    by = cy - h - 19
    tapered(d, bez((cx - side * w * 0.85, by + b0 + 2), (cx, by - 6), (cx + side * w * 1.0, by + b1 + 3), 30),
            st["brow_w"], st["brow_w"], 2, INK)


def face(style, cols, bg):
    img = Image.new("RGBA", (S * K, S * K), bg)
    st = STYLES[style]
    for s in (-1, 1):
        eye(img, s, st, cols)
    d = ImageDraw.Draw(img)
    tapered(d, [(130, 180), (128.5, 183), (127, 184.5)], 1.5, 3, 1.5, LID)
    my = 209
    if st["mouth"] == "smile":
        tapered(d, bez((117, my - 2), (128, my + 8), (139, my - 2), 24), 1.5, 3.5, 1.5, MOUTH)
    elif st["mouth"] == "smirk":
        tapered(d, bez((118, my + 1), (130, my + 4), (140, my - 3), 24), 1.5, 3.2, 1.5, MOUTH)
    else:
        tapered(d, bez((119, my), (128, my + 2.5), (137, my), 24), 1.5, 3, 1.5, MOUTH)
    return img.resize((S, S), Image.LANCZOS)


if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for s in STYLES:
        for c, cols in EYES.items():
            face(s, cols, (0, 0, 0, 0)).save(out / f"face_{s}_{c}.png")
    sheet = Image.new("RGB", (S * 4, S))
    for i, (s, c) in enumerate(zip(STYLES, EYES)):
        im = face(s, EYES[c], SKIN + (255,)).convert("RGB")
        im.save(out / f"face_{s}_preview.png")
        sheet.paste(im, (i * S, 0))
    sheet.save(out / "_sheet.png")
