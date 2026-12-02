#!/usr/bin/env python3
"""Generate crisp 256x256 PS2/Dreamcast anime face textures for modular NPCs."""

from pathlib import Path
from PIL import Image, ImageDraw

OUT_DIR = Path(__file__).resolve().parent.parent / "assets" / "textures" / "npc_faces"

SIZE = 256
SKIN_PREVIEW = (242, 207, 181, 255)
INK = (22, 20, 28, 255)
INK_SOFT = (65, 45, 42, 255)
SCLERA = (250, 250, 252, 255)
SCLERA_SHADE = (212, 218, 232, 255)
MOUTH_INK = (138, 72, 68, 255)
MOUTH_INNER = (182, 92, 90, 255)
BLUSH = (238, 148, 138, 110)

EYE_COLORS = {
    "blue":  ((36, 92, 188, 255),  (78, 152, 238, 255), (20, 44, 96, 255)),
    "brown": ((104, 60, 32, 255),  (156, 98, 54, 255),  (54, 28, 14, 255)),
    "green": ((32, 124, 82, 255),  (72, 182, 124, 255), (18, 66, 42, 255)),
    "amber": ((176, 108, 24, 255), (232, 162, 52, 255), (96, 52, 12, 255)),
}

STYLES = ("m_sharp", "m_calm", "f_bright", "f_cool")


def _draw_eye(draw: ImageDraw.ImageDraw, cx: int, cy: int, side: int, style: str, colors: tuple) -> None:
    """Draw one anime eye (side = -1 for viewer-left, +1 for viewer-right)."""
    iris_mid, iris_hi, iris_dark = colors

    if style == "m_sharp":
        ew, eh = 22, 12
        # Slightly slanted focused angular eye
        lash_pts = [
            (cx - side * 23, cy - 3),
            (cx - side * 8, cy - 11),
            (cx + side * 14, cy - 11),
            (cx + side * 24, cy - 6),
        ]
        sclera_poly = [
            (cx - side * 21, cy - 1),
            (cx - side * 8, cy - 9),
            (cx + side * 14, cy - 9),
            (cx + side * 22, cy - 4),
            (cx + side * 18, cy + 8),
            (cx - side * 15, cy + 8),
        ]
        ir_rx, ir_ry = 9, 10
        ir_cy = cy + 0
    elif style == "m_calm":
        ew, eh = 20, 11
        lash_pts = [
            (cx - side * 21, cy - 2),
            (cx - side * 7, cy - 9),
            (cx + side * 12, cy - 9),
            (cx + side * 21, cy - 4),
        ]
        sclera_poly = [
            (cx - side * 19, cy),
            (cx - side * 7, cy - 8),
            (cx + side * 12, cy - 8),
            (cx + side * 19, cy - 2),
            (cx + side * 15, cy + 8),
            (cx - side * 14, cy + 8),
        ]
        ir_rx, ir_ry = 9, 9
        ir_cy = cy + 0
    elif style == "f_bright":
        ew, eh = 24, 17
        lash_pts = [
            (cx - side * 25, cy + 1),
            (cx - side * 10, cy - 14),
            (cx + side * 13, cy - 14),
            (cx + side * 26, cy - 7),
        ]
        sclera_poly = [
            (cx - side * 22, cy + 2),
            (cx - side * 9, cy - 12),
            (cx + side * 13, cy - 12),
            (cx + side * 22, cy - 4),
            (cx + side * 17, cy + 12),
            (cx - side * 15, cy + 12),
        ]
        ir_rx, ir_ry = 11, 13
        ir_cy = cy + 1
    else:  # f_cool
        ew, eh = 24, 13
        lash_pts = [
            (cx - side * 24, cy - 1),
            (cx - side * 8, cy - 11),
            (cx + side * 14, cy - 10),
            (cx + side * 26, cy - 8),
        ]
        sclera_poly = [
            (cx - side * 21, cy),
            (cx - side * 8, cy - 9),
            (cx + side * 14, cy - 8),
            (cx + side * 22, cy - 4),
            (cx + side * 17, cy + 9),
            (cx - side * 15, cy + 9),
        ]
        ir_rx, ir_ry = 10, 11
        ir_cy = cy + 1

    # Sclera base + top shadow band
    draw.polygon(sclera_poly, fill=SCLERA)
    top_shade = [sclera_poly[0], sclera_poly[1], sclera_poly[2], sclera_poly[3],
                 (cx + side * 16, cy - 2), (cx - side * 15, cy - 2)]
    draw.polygon(top_shade, fill=SCLERA_SHADE)

    # Iris (clipped visually inside sclera bounds via careful sizing)
    ix = cx - side * 1
    draw.ellipse((ix - ir_rx, ir_cy - ir_ry + 2, ix + ir_rx, ir_cy + ir_ry), fill=iris_mid)
    # Lower bright iris crescent
    draw.chord((ix - ir_rx + 2, ir_cy - ir_ry + 5, ix + ir_rx - 2, ir_cy + ir_ry - 1),
               start=15, end=165, fill=iris_hi)
    # Upper dark iris ring + pupil
    draw.chord((ix - ir_rx, ir_cy - ir_ry + 2, ix + ir_rx, ir_cy + ir_ry),
               start=190, end=350, fill=iris_dark)
    pr = max(3, ir_rx // 2)
    draw.ellipse((ix - pr, ir_cy - pr + 1, ix + pr, ir_cy + pr + 1), fill=INK)

    # Crisp anime specular dot(s)
    draw.ellipse((ix - 5, ir_cy - 6, ix - 1, ir_cy - 2), fill=SCLERA)
    if style in ("f_bright", "f_cool"):
        draw.ellipse((ix + 3, ir_cy + 2, ix + 6, ir_cy + 5), fill=SCLERA)

    # Bold upper lash line + wing tip
    draw.line(lash_pts, fill=INK, width=5 if style.startswith("f_") else 4, joint="curve")
    if style.startswith("f_"):
        wing_tip = (lash_pts[-1][0] + side * 4, lash_pts[-1][1] - 3)
        draw.line([lash_pts[-1], wing_tip], fill=INK, width=3)

    # Thin lower lash hint
    draw.line([(cx - side * 13, cy + eh - 2), (cx + side * 15, cy + eh - 2)], fill=INK_SOFT, width=2)


def _draw_brows(draw: ImageDraw.ImageDraw, cx: int, cy: int, side: int, style: str) -> None:
    if style == "m_sharp":
        pts = [(cx - side * 22, cy - 2), (cx + side * 4, cy - 8), (cx + side * 24, cy - 6)]
        w = 4
    elif style == "m_calm":
        pts = [(cx - side * 22, cy - 5), (cx, cy - 9), (cx + side * 22, cy - 4)]
        w = 5
    elif style == "f_bright":
        pts = [(cx - side * 22, cy - 4), (cx, cy - 10), (cx + side * 22, cy - 5)]
        w = 3
    else:  # f_cool
        pts = [(cx - side * 22, cy - 1), (cx + side * 3, cy - 9), (cx + side * 24, cy - 8)]
        w = 3
    draw.line(pts, fill=INK, width=w, joint="curve")


def render_face(style: str, eye_color: str, background_rgba: tuple) -> Image.Image:
    img = Image.new("RGBA", (SIZE, SIZE), background_rgba)
    draw = ImageDraw.Draw(img)

    # Eyes centered around v ≈ 0.56 (y_px = 112), symmetric at x = 70 and 186
    eye_y = 112
    brow_y = 82
    colors = EYE_COLORS[eye_color]

    for side, cx in ((-1, 70), (1, 186)):
        _draw_eye(draw, cx, eye_y, side, style, colors)
        _draw_brows(draw, cx, brow_y, side, style)

    # Subtle cheek blush ticks for f_bright
    if style == "f_bright":
        for cx in (66, 190):
            draw.ellipse((cx - 14, 134, cx + 14, 144), fill=BLUSH)
            draw.line([(cx - 7, 141), (cx - 3, 136)], fill=(228, 118, 112, 160), width=2)
            draw.line([(cx + 1, 141), (cx + 5, 136)], fill=(228, 118, 112, 160), width=2)

    # Stylized anime nose tick (v ≈ 0.39 -> y_px = 156)
    draw.polygon([(126, 148), (132, 159), (124, 161)], fill=(196, 144, 122, 170))
    draw.line([(125, 160), (132, 159)], fill=INK_SOFT, width=2)

    # Clean anime mouth (v ≈ 0.23 -> y_px = 197)
    if style == "m_sharp":
        draw.line([(112, 195), (128, 197), (145, 193)], fill=MOUTH_INK, width=3, joint="curve")
    elif style == "m_calm":
        draw.line([(113, 196), (128, 197), (143, 196)], fill=MOUTH_INK, width=3, joint="curve")
    elif style == "f_bright":
        draw.polygon([(115, 194), (128, 203), (141, 194)], fill=MOUTH_INNER)
        draw.line([(113, 193), (128, 196), (143, 193)], fill=MOUTH_INK, width=3, joint="curve")
    else:  # f_cool
        draw.line([(116, 196), (130, 196), (142, 192)], fill=MOUTH_INK, width=3, joint="curve")

    return img


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    # Generate 16 transparent RGBA overlays (4 styles x 4 eye colors)
    for style in STYLES:
        for color in EYE_COLORS:
            overlay = render_face(style, color, (0, 0, 0, 0))
            overlay.save(OUT_DIR / f"face_{style}_{color}.png")

    # Generate default skin-backed previews for Blender / GLB default materials
    preview_defaults = {
        "m_sharp": "blue",
        "m_calm": "brown",
        "f_bright": "green",
        "f_cool": "amber",
    }
    for style, color in preview_defaults.items():
        preview = render_face(style, color, SKIN_PREVIEW)
        preview.save(OUT_DIR / f"face_{style}_preview.png")

    print(f"Generated {len(STYLES) * len(EYE_COLORS)} overlays and {len(STYLES)} previews in {OUT_DIR}")


if __name__ == "__main__":
    main()
