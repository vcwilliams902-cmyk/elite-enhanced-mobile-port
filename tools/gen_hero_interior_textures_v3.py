#!/usr/bin/env python3
"""Generate crisp, PS2/Dreamcast-scale bespoke textures for the hero ship interior."""
from __future__ import annotations

import math
import os
import random
from PIL import Image, ImageDraw, ImageEnhance, ImageFont, ImageOps

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
SBS = os.path.join(PROJECT, "assets/textures/SBS Textures")
OUT = os.path.join(PROJECT, "assets/textures/interior_hero")
os.makedirs(OUT, exist_ok=True)


def grade_sbs(rel_path: str, out_name: str, tint: tuple[float, float, float], brightness: float = 1.0, contrast: float = 1.0, sat: float = 0.75, size: int = 256) -> None:
    """Load a Screaming Brain Studios texture, resize cleanly, and grade to our matte interior palette."""
    src = os.path.join(SBS, rel_path)
    img = Image.open(src).convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
    if sat != 1.0:
        img = ImageEnhance.Color(img).enhance(sat)
    if contrast != 1.0:
        img = ImageEnhance.Contrast(img).enhance(contrast)
    if brightness != 1.0:
        img = ImageEnhance.Brightness(img).enhance(brightness)
    px = img.load()
    tr, tg, tb = tint
    for y in range(size):
        for x in range(size):
            r, g, b = px[x, y]
            px[x, y] = (
                min(255, int(r * tr)),
                min(255, int(g * tg)),
                min(255, int(b * tb)),
            )
    img.save(os.path.join(OUT, out_name))


def gen_wood(filename: str, base: tuple[int, int, int], dark: tuple[int, int, int], light: tuple[int, int, int], planks: int = 4, wave: float = 0.7) -> None:
    w, h = 256, 256
    img = Image.new("RGB", (w, h), base)
    px = img.load()
    rng = random.Random(hash(filename) & 0xFFFF)
    plank_w = w // planks
    offsets = [rng.uniform(0.0, 20.0) for _ in range(planks)]
    for y in range(h):
        for x in range(w):
            pi = min(planks - 1, x // plank_w)
            lx = x - pi * plank_w
            v = math.sin((lx * 0.16) + math.sin(y * 0.02 + offsets[pi]) * wave) * 0.5 + 0.5
            fine = math.sin(lx * 0.65 + y * 0.04 + offsets[pi]) * 0.08
            t = max(0.0, min(1.0, v * 0.65 + fine + 0.20))
            r = int(dark[0] + (light[0] - dark[0]) * t)
            g = int(dark[1] + (light[1] - dark[1]) * t)
            b = int(dark[2] + (light[2] - dark[2]) * t)
            if lx <= 1 or lx >= plank_w - 1:
                r, g, b = int(r * 0.78), int(g * 0.78), int(b * 0.78)
            px[x, y] = (r, g, b)
    img.save(os.path.join(OUT, filename))


def gen_rubber_deck() -> None:
    w, h = 256, 256
    img = Image.new("RGB", (w, h), (26, 33, 44))
    dr = ImageDraw.Draw(img)
    step = 16
    for y in range(0, h, step):
        for x in range(0, w, step):
            ox = (step // 2) if ((y // step) % 2 == 1) else 0
            cx = (x + ox) % w
            cy = y + step // 2
            # Subtle raised circular stud with top highlight and bottom shadow
            dr.ellipse((cx - 5, cy - 4, cx + 5, cy + 6), fill=(16, 21, 29))
            dr.ellipse((cx - 5, cy - 5, cx + 5, cy + 5), fill=(36, 45, 58))
            dr.ellipse((cx - 3, cy - 4, cx + 2, cy + 1), fill=(48, 58, 74))
    img.save(os.path.join(OUT, "T_RubberDeck.png"))


def gen_runner_rug() -> None:
    w, h = 256, 256
    img = Image.new("RGB", (w, h), (138, 62, 42))
    dr = ImageDraw.Draw(img)
    # Indigo outer borders + gold trim stripes
    dr.rectangle((0, 0, 26, h), fill=(32, 44, 68))
    dr.rectangle((w - 26, 0, w, h), fill=(32, 44, 68))
    dr.rectangle((26, 0, 34, h), fill=(196, 146, 74))
    dr.rectangle((w - 34, 0, w - 26, h), fill=(196, 146, 74))
    # Woven diamond / chevron pattern in center
    for y in range(0, h, 16):
        for x in range(40, w - 40, 16):
            c = (168, 86, 54) if ((x + y) // 16) % 2 == 0 else (112, 48, 36)
            dr.polygon([(x + 8, y), (x + 16, y + 8), (x + 8, y + 16), (x, y + 8)], fill=c)
            dr.ellipse((x + 6, y + 6, x + 10, y + 10), fill=(208, 162, 98))
    # Subtle weave scanlines
    px = img.load()
    for y in range(0, h, 2):
        for x in range(w):
            r, g, b = px[x, y]
            px[x, y] = (int(r * 0.90), int(g * 0.90), int(b * 0.90))
    img.save(os.path.join(OUT, "T_RunnerRug.png"))


def gen_console_screen() -> None:
    w, h = 512, 256
    img = Image.new("RGB", (w, h), (8, 22, 34))
    dr = ImageDraw.Draw(img)
    # Outer bezel & grid
    dr.rectangle((4, 4, w - 5, h - 5), outline=(42, 185, 225), width=2)
    for x in range(24, w - 20, 32):
        dr.line((x, 42, x, h - 16), fill=(14, 42, 62), width=1)
    for y in range(42, h - 16, 24):
        dr.line((16, y, w - 16, y), fill=(14, 42, 62), width=1)
    # Top header bar (amber/coral accent + JET ORBITAL)
    dr.rectangle((10, 10, 180, 32), fill=(215, 118, 42))
    dr.rectangle((188, 10, w - 10, 32), fill=(18, 66, 92))
    dr.text((18, 15), "JET ORBITAL // NAV", fill=(12, 18, 24))
    dr.text((200, 15), "SOL SECTOR · CORE NOMINAL · 98.4%", fill=(145, 232, 255))
    # Left orbital radar ring diagram
    cx, cy = 115, 142
    for r in (24, 48, 72):
        dr.ellipse((cx - r, cy - r, cx + r, cy + r), outline=(48, 204, 240), width=2)
    dr.line((cx - 80, cy, cx + 80, cy), fill=(32, 118, 148), width=1)
    dr.line((cx, cy - 80, cx, cy + 80), fill=(32, 118, 148), width=1)
    dr.ellipse((cx - 8, cy - 8, cx + 8, cy + 8), fill=(248, 184, 62))
    dr.ellipse((cx + 36, cy - 28, cx + 46, cy - 18), fill=(92, 245, 186))
    dr.ellipse((cx - 56, cy + 20, cx - 48, cy + 28), fill=(255, 102, 82))
    # Middle waveform / power bars
    for i in range(9):
        bx = 220 + i * 16
        bh = int(40 + 70 * (0.5 + 0.5 * math.sin(i * 0.9)))
        col = (64, 224, 255) if i < 6 else (245, 166, 56)
        dr.rectangle((bx, 215 - bh, bx + 11, 215), fill=col)
    # Right status panel
    dr.rectangle((380, 48, 496, 228), outline=(56, 178, 212), width=1)
    rows = [
        ("SHLD", 0.92, (74, 222, 255)),
        ("HULL", 1.00, (82, 235, 162)),
        ("CORE", 0.84, (245, 178, 62)),
        ("FUEL", 0.76, (94, 210, 255)),
        ("LIFE", 0.98, (82, 235, 162)),
    ]
    for idx, (lbl, frac, col) in enumerate(rows):
        ry = 62 + idx * 32
        dr.text((388, ry), lbl, fill=(180, 236, 255))
        dr.rectangle((426, ry + 2, 488, ry + 12), outline=(36, 98, 128))
        dr.rectangle((428, ry + 4, 428 + int(58 * frac), ry + 10), fill=col)
    img.save(os.path.join(OUT, "T_ConsoleScreen.png"))


def gen_sign(filename: str, text_top: str, text_bot: str, bg: tuple[int, int, int], fg: tuple[int, int, int], border: tuple[int, int, int]) -> None:
    w, h = 256, 96
    img = Image.new("RGB", (w, h), bg)
    dr = ImageDraw.Draw(img)
    dr.rectangle((3, 3, w - 4, h - 4), outline=border, width=5)
    dr.rectangle((10, 10, w - 11, h - 11), outline=fg, width=2)
    try:
        font_big = ImageFont.truetype("/usr/share/fonts/TTF/DejaVuSans-Bold.ttf", 28)
        font_sm = ImageFont.truetype("/usr/share/fonts/TTF/DejaVuSans-Bold.ttf", 14)
    except OSError:
        font_big = ImageFont.load_default()
        font_sm = ImageFont.load_default()
    dr.text((22, 16), text_top, fill=fg, font=font_big)
    dr.text((22, 56), text_bot, fill=border, font=font_sm)
    img.save(os.path.join(OUT, filename))


def gen_mahjong_top() -> None:
    w, h = 256, 256
    img = Image.new("RGB", (w, h), (32, 108, 72))
    dr = ImageDraw.Draw(img)
    # Recessed wooden rim
    dr.rectangle((0, 0, w - 1, h - 1), outline=(74, 44, 26), width=14)
    dr.rectangle((14, 14, w - 15, h - 15), outline=(186, 144, 72), width=2)
    # Four tile walls + center discard scatter
    for i in range(12):
        # Top & bottom walls
        x = 56 + i * 12
        dr.rectangle((x, 42, x + 9, 54), fill=(238, 234, 218), outline=(42, 86, 62))
        dr.rectangle((x, h - 54, x + 9, h - 42), fill=(238, 234, 218), outline=(42, 86, 62))
        # Left & right walls
        y = 56 + i * 12
        dr.rectangle((42, y, 54, y + 9), fill=(238, 234, 218), outline=(42, 86, 62))
        dr.rectangle((w - 54, y, w - 42, y + 9), fill=(238, 234, 218), outline=(42, 86, 62))
    rng = random.Random(42)
    for _ in range(22):
        tx = rng.randint(76, 170)
        ty = rng.randint(76, 170)
        dr.rectangle((tx, ty, tx + 10, ty + 13), fill=(242, 238, 224), outline=(52, 82, 66))
        dot_c = (192, 46, 42) if rng.random() < 0.4 else (28, 128, 76)
        dr.ellipse((tx + 3, ty + 4, tx + 7, ty + 8), fill=dot_c)
    img.save(os.path.join(OUT, "T_MahjongTop.png"))


if __name__ == "__main__":
    # Source real matte photo textures from Screaming Brain Studios packs!
    grade_sbs("SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Wood/Photoreal_Wood_03-512x512.png", "T_WalnutWood.png", tint=(0.68, 0.48, 0.34), brightness=0.82, contrast=1.15, sat=0.85)
    grade_sbs("SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Wood/Photoreal_Wood_01-512x512.png", "T_VaultWood.png", tint=(0.94, 0.82, 0.66), brightness=0.92, contrast=0.92, sat=0.72)
    grade_sbs("SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Metal/Photoreal_Metal_02-512x512.png", "T_NavyMetal.png", tint=(0.24, 0.30, 0.40), brightness=0.72, contrast=0.78, sat=0.25)
    grade_sbs("SBS - Tiny Texture Pack 2 - 256x256/256x256/Plaster/Plaster_01-256x256.png", "T_PlasterWall.png", tint=(0.86, 0.80, 0.72), brightness=0.92, contrast=0.92, sat=0.35)
    grade_sbs("SBS - Tiny Texture Pack 3 - Medium/256x256/Cloth/Cloth_01-256x256.png", "T_FabricOat.png", tint=(0.84, 0.78, 0.68), brightness=0.90, contrast=0.90, sat=0.35)
    grade_sbs("SBS - Tiny Texture Pack 3 - Medium/256x256/Grating/Grating_06-256x256.png", "T_RubberDeck.png", tint=(0.24, 0.30, 0.40), brightness=0.68, contrast=1.15, sat=0.30)
    gen_runner_rug()
    gen_console_screen()
    gen_sign("T_SignageOrbital.png", "JET ORBITAL", "DECK 02 · LIVING & OPS", (218, 178, 114), (20, 18, 16), (146, 56, 24))
    gen_sign("T_SignageExit.png", "CORE / EXIT", "DECK ACCESS & BAY", (206, 168, 108), (20, 18, 16), (24, 98, 60))
    gen_mahjong_top()
    print("TEXTURES_OK:", sorted(os.listdir(OUT)))
