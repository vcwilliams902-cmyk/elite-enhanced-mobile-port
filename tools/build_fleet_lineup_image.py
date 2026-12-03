#!/usr/bin/env python3
"""
Compose a single high-resolution, labeled 2kSpace Complete Fleet Lineup poster
from the staged renders in `ships/Fleet Chamfer Review/`.

Output:
    ships/Complete Fleet Lineup.png
"""

from __future__ import annotations

import os
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = ROOT / "ships" / "Fleet Chamfer Review"
OUT_PATH = ROOT / "ships" / "Complete Fleet Lineup.png"
FONT_DISPLAY = ROOT / "assets" / "fonts" / "ChakraPetch-Bold.ttf"
FONT_BODY = ROOT / "assets" / "fonts" / "IBMPlexSans-Variable.ttf"

BG_RGB = (37, 41, 50)        # Exact background of Fleet Chamfer Review renders (#252932)
HEADER_BG = (27, 30, 38)     # Slightly darker slate for header & rail accents
CARD_LINE = (54, 61, 76)     # Subtle crisp grid hairline
DIVIDER = (68, 76, 94)       # Section divider
TEXT_PRIMARY = (238, 242, 248)
TEXT_MUTED = (156, 166, 184)
TEXT_DIM = (118, 128, 146)

# Exact crop Y-bands for the 3-row and 2-row source sheets (1140px wide = 3 cols x 380px)
ROW_Y_BANDS = [
    (56, 282),
    (322, 550),
    (586, 816),
]

WEIGHT_CLASSES = [
    ("FIGHTER", "34 m"),
    ("INTERCEPTOR", "39 m"),
    ("SHUTTLE", "38 m"),
    ("GUNSHIP", "54 m"),
    ("CORVETTE", "70 m"),
    ("FRIGATE", "120 m"),
    ("DESTROYER", "190 m"),
    ("CRUISER", "355 m"),
    ("BATTLESHIP", "642 m"),
]

COALITION_SHIPS = [
    ("MERCURY", "Light Fighter"),
    ("APOLLO", "Scout Interceptor"),
    ("COLUMBIA", "Orbital Runabout"),
    ("CHALLENGER", "Heavy Gunship"),
    ("GEMINI", "Hero Corvette"),
    ("MAGELLAN", "Deep Surveyor"),
    ("CASSINI", "Heavy Escort"),
    ("VOYAGER", "Capital Cruiser"),
    ("HORIZON", "Coalition Flagship"),
]

RAPTOR_SHIPS = [
    ("MERLIN", "Light Fighter"),
    ("KESTREL", "Strike Interceptor"),
    ("SPARROWHAWK", "Assault Dropship"),
    ("HARRIER", "Assault Gunship"),
    ("FALCON", "Raider Corvette"),
    ("OSPREY", "Strike Frigate"),
    ("GYRFALCON", "Dread-Wing"),
    ("EAGLE", "Capital Warbird"),
    ("CONDOR", "Apex Dreadnought"),
]

SEABIRD_SHIPS = [
    ("TERN", "Light Courier"),
    ("PETREL", "Blockade Runner"),
    ("PUFFIN", "Cargo Tender"),
    ("SKUA", "Armed Q-Ship"),
    ("PELICAN", "Bulk Hauler"),
    ("GANNET", "Twin-Hull Barge"),
    ("CORMORANT", "Ore Tanker"),
    ("ALBATROSS", "Container Carrier"),
    ("SHEARWATER", "Fleet Ark"),
]

UFO_PRECURSOR_SHIPS = [
    ("BELL", "UFO · Stepped Scout (~19 m)"),
    ("SAUCER", "UFO · Classic Disc Craft"),
    ("TRIANGLE", "UFO · Stealth Delta (~30 m)"),
    ("MANTA", "UFO · Bio-Metallic Ray (~29 m)"),
    ("TRIPOD", "UFO · Harvester Gunship (~31 m)"),
    ("CIGAR", "UFO · Torpedo Dreadnought (~44 m)"),
    ("ORRERY SENTINEL", "Precursor · Armillary (~22 m)"),
    ("OPHANIM SERAPH", "Precursor · 6-Wing (~28 m)"),
    ("MONOLITH LANCER", "Precursor · Railgun (~40 m)"),
]

MISSION_STUDY_SHIPS = [
    ("WREN", "Hero V3 Hull Study"),
    ("LINNET", "Mission Starter Runabout (21 m)"),
    ("BEOWULF", "Free Trader Upgrade (33 m)"),
    ("KESTREL (STUDY)", "Folding-Drive Prototype"),
    ("CONDOR (STUDY)", "Folding-Drive Prototype"),
]


def load_font(path: Path, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(path), size)


def extract_ship_sprite(sheet: Image.Image, index: int) -> Image.Image:
    """Extract the ship render at grid index (0..8) from a 3-column review sheet,
    tightly cropped around non-background pixels with uniform padding."""
    row = index // 3
    col = index % 3
    x0 = col * 380
    x1 = x0 + 380
    y0, y1 = ROW_Y_BANDS[row]
    cell = sheet.crop((x0, y0, x1, y1))

    arr = np.array(cell).astype(np.int16)
    bg = np.array(BG_RGB, dtype=np.int16)
    mask = np.abs(arr - bg).max(axis=2) > 9

    ys, xs = np.where(mask)
    if len(xs) == 0:
        return cell

    pad = 4
    bx0 = max(0, int(xs.min()) - pad)
    by0 = max(0, int(ys.min()) - pad)
    bx1 = min(cell.width, int(xs.max()) + pad + 1)
    by1 = min(cell.height, int(ys.max()) + pad + 1)
    return cell.crop((bx0, by0, bx1, by1))


def paste_centered(canvas: Image.Image, sprite: Image.Image, box: tuple[int, int, int, int]) -> None:
    """Fit sprite cleanly inside box (never upscaling above 1.08x) and center it."""
    x0, y0, x1, y1 = box
    bw = x1 - x0
    bh = y1 - y0
    sw, sh = sprite.size
    scale = min(bw / sw, bh / sh, 1.05)
    nw = max(1, int(round(sw * scale)))
    nh = max(1, int(round(sh * scale)))
    if (nw, nh) != (sw, sh):
        resized = sprite.resize((nw, nh), Image.Resampling.LANCZOS)
    else:
        resized = sprite
    px = x0 + (bw - nw) // 2
    py = y0 + (bh - nh) // 2
    canvas.paste(resized, (px, py))


def draw_centered_text(
    draw: ImageDraw.ImageDraw,
    cx: int,
    y: int,
    text: str,
    font: ImageFont.FreeTypeFont,
    fill: tuple[int, int, int],
) -> None:
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    draw.text((cx - tw // 2, y), text, font=font, fill=fill)


def draw_family_rail(
    draw: ImageDraw.ImageDraw,
    x0: int,
    y0: int,
    w: int,
    h: int,
    title: str,
    subtitle: str,
    count_str: str,
    accent: tuple[int, int, int],
    f_title: ImageFont.FreeTypeFont,
    f_sub: ImageFont.FreeTypeFont,
    f_count: ImageFont.FreeTypeFont,
) -> None:
    # Darker rail card
    draw.rectangle((x0, y0, x0 + w, y0 + h), fill=HEADER_BG, outline=CARD_LINE, width=1)
    # Left color accent bar
    draw.rectangle((x0, y0, x0 + 6, y0 + h), fill=accent)

    tx = x0 + 18
    cy = y0 + h // 2
    lines = title.split("\n")
    if len(lines) == 1:
        draw.text((tx, cy - 36), lines[0], font=f_title, fill=TEXT_PRIMARY)
        draw.text((tx, cy - 4), subtitle, font=f_sub, fill=TEXT_MUTED)
        draw.text((tx, cy + 20), count_str, font=f_count, fill=accent)
    else:
        draw.text((tx, cy - 50), lines[0], font=f_title, fill=TEXT_PRIMARY)
        draw.text((tx, cy - 22), lines[1], font=f_title, fill=TEXT_PRIMARY)
        draw.text((tx, cy + 12), subtitle, font=f_sub, fill=TEXT_MUTED)
        draw.text((tx, cy + 34), count_str, font=f_count, fill=accent)


def build_lineup() -> None:
    # Load source sheets
    sh_coalition = Image.open(SRC_DIR / "Coalition.jpg").convert("RGB")
    sh_raptor = Image.open(SRC_DIR / "Raptor.jpg").convert("RGB")
    sh_seabird = Image.open(SRC_DIR / "Sea-Bird.jpg").convert("RGB")
    sh_ufo = Image.open(SRC_DIR / "UFO and Precursor.jpg").convert("RGB")
    sh_mission = Image.open(SRC_DIR / "Mission and Folding-Drive Studies.jpg").convert("RGB")

    # Layout dimensions
    margin_x = 44
    rail_w = 200
    rail_gap = 12
    col_w = 340
    num_cols = 9
    grid_x0 = margin_x + rail_w + rail_gap
    width = grid_x0 + num_cols * col_w + margin_x

    banner_h = 112
    col_hdr_h = 56
    row_h = 282
    row_gap = 10
    section_hdr_h = 44
    footer_h = 46

    # Vertical positions
    y_col_hdr = banner_h
    y_row_coalition = y_col_hdr + col_hdr_h + 6
    y_row_raptor = y_row_coalition + row_h + row_gap
    y_row_seabird = y_row_raptor + row_h + row_gap

    y_sec_ufo = y_row_seabird + row_h + 22
    y_row_ufo = y_sec_ufo + section_hdr_h

    y_sec_mission = y_row_ufo + row_h + 22
    y_row_mission = y_sec_mission + section_hdr_h

    height = y_row_mission + row_h + footer_h + 18

    canvas = Image.new("RGB", (width, height), BG_RGB)
    draw = ImageDraw.Draw(canvas)

    # Fonts
    f_banner = load_font(FONT_DISPLAY, 44)
    f_banner_sub = load_font(FONT_BODY, 18)
    f_col_hdr = load_font(FONT_DISPLAY, 19)
    f_col_len = load_font(FONT_BODY, 14)
    f_rail_title = load_font(FONT_DISPLAY, 23)
    f_rail_sub = load_font(FONT_BODY, 14)
    f_rail_cnt = load_font(FONT_DISPLAY, 14)
    f_sec_hdr = load_font(FONT_DISPLAY, 18)
    f_ship_name = load_font(FONT_DISPLAY, 20)
    f_ship_role = load_font(FONT_BODY, 14)
    f_key_title = load_font(FONT_DISPLAY, 19)
    f_key_body = load_font(FONT_BODY, 15)
    f_footer = load_font(FONT_BODY, 14)

    # Top title banner
    draw.rectangle((0, 0, width, banner_h - 8), fill=HEADER_BG)
    draw.line((0, banner_h - 8, width, banner_h - 8), fill=DIVIDER, width=2)
    draw.rectangle((margin_x, 22, margin_x + 6, 84), fill=(217, 70, 70))
    draw.text((margin_x + 22, 18), "2kSPACE  —  COMPLETE FLEET LINEUP", font=f_banner, fill=TEXT_PRIMARY)
    draw.text(
        (margin_x + 24, 70),
        "41 VESSELS  ·  27 PLAYABLE HUMAN HULLS (COALITION · RAPTOR · SEA-BIRD)  ·  9 UFO & PRECURSOR CRAFT  ·  5 MISSION & FOLDING-DRIVE STUDIES",
        font=f_banner_sub,
        fill=TEXT_MUTED,
    )

    # Column headers for the 9 weight classes (Fighter -> Battleship)
    draw.rectangle(
        (margin_x, y_col_hdr, margin_x + rail_w, y_col_hdr + col_hdr_h),
        fill=HEADER_BG,
        outline=CARD_LINE,
        width=1,
    )
    draw_centered_text(draw, margin_x + rail_w // 2, y_col_hdr + 10, "FAMILY", f_col_hdr, TEXT_MUTED)
    draw_centered_text(draw, margin_x + rail_w // 2, y_col_hdr + 33, "9 Weight Classes", f_col_len, TEXT_DIM)

    for ci, (cls_name, length_str) in enumerate(WEIGHT_CLASSES):
        cx0 = grid_x0 + ci * col_w
        cx1 = cx0 + col_w
        is_capital = ci >= 7
        hdr_fill = (32, 36, 46) if not is_capital else (36, 39, 52)
        draw.rectangle((cx0, y_col_hdr, cx1, y_col_hdr + col_hdr_h), fill=hdr_fill, outline=CARD_LINE, width=1)
        if is_capital:
            # Subtle amber top bar indicating Orbit-Moored capital classes
            draw.rectangle((cx0 + 1, y_col_hdr + 1, cx1 - 1, y_col_hdr + 4), fill=(212, 165, 74))
        draw_centered_text(draw, (cx0 + cx1) // 2, y_col_hdr + 8, cls_name, f_col_hdr, TEXT_PRIMARY)
        dock_tag = "Orbit-Moored" if is_capital else "Mail-Slot"
        draw_centered_text(draw, (cx0 + cx1) // 2, y_col_hdr + 32, f"{length_str}  ·  {dock_tag}", f_col_len, TEXT_MUTED)

    def render_ship_row(
        y_top: int,
        rail_title: str,
        rail_sub: str,
        rail_cnt: str,
        accent: tuple[int, int, int],
        sheet: Image.Image,
        ships: list[tuple[str, str]],
        per_cell_accent: list[tuple[int, int, int]] | None = None,
    ) -> None:
        draw_family_rail(
            draw, margin_x, y_top, rail_w, row_h,
            rail_title, rail_sub, rail_cnt, accent,
            f_rail_title, f_rail_sub, f_rail_cnt,
        )
        for idx, (ship_name, ship_role) in enumerate(ships):
            cx0 = grid_x0 + idx * col_w
            cx1 = cx0 + col_w
            cell_accent = per_cell_accent[idx] if per_cell_accent else accent
            # Cell frame (interior exact BG_RGB so ship sprite blends seamlessly)
            draw.rectangle((cx0, y_top, cx1, y_top + row_h), fill=BG_RGB, outline=CARD_LINE, width=1)
            # Subtle bottom label strip
            label_y0 = y_top + row_h - 68
            draw.rectangle((cx0 + 1, label_y0, cx1 - 1, y_top + row_h - 1), fill=(31, 35, 43))
            draw.line((cx0 + 1, label_y0, cx1 - 1, label_y0), fill=CARD_LINE, width=1)
            draw.rectangle((cx0 + 1, y_top + row_h - 4, cx1 - 1, y_top + row_h - 1), fill=cell_accent)

            sprite = extract_ship_sprite(sheet, idx)
            paste_centered(canvas, sprite, (cx0 + 14, y_top + 10, cx1 - 14, label_y0 - 10))

            mid_x = (cx0 + cx1) // 2
            draw_centered_text(draw, mid_x, label_y0 + 10, ship_name, f_ship_name, TEXT_PRIMARY)
            draw_centered_text(draw, mid_x, label_y0 + 37, ship_role, f_ship_role, TEXT_MUTED)

    # Rows 1-3: Human Playable Families
    render_ship_row(
        y_row_coalition, "COALITION", "Multipurpose Fleet", "9 CLASSES",
        (217, 70, 70), sh_coalition, COALITION_SHIPS,
    )
    render_ship_row(
        y_row_raptor, "RAPTOR", "Combat Warbirds", "9 CLASSES",
        (79, 179, 137), sh_raptor, RAPTOR_SHIPS,
    )
    render_ship_row(
        y_row_seabird, "SEA-BIRD", "Cargo & Trade", "9 CLASSES",
        (226, 156, 69), sh_seabird, SEABIRD_SHIPS,
    )

    # Section Divider 4: UFO & Precursor
    draw.line((margin_x, y_sec_ufo + 4, width - margin_x, y_sec_ufo + 4), fill=DIVIDER, width=1)
    draw.text((margin_x, y_sec_ufo + 12), "NON-HUMAN", font=f_sec_hdr, fill=TEXT_PRIMARY)
    draw.text((grid_x0, y_sec_ufo + 14), "ALIEN UFO ARMADA  (6 VESSELS)", font=f_rail_cnt, fill=(79, 209, 197))
    draw.text((grid_x0 + 6 * col_w, y_sec_ufo + 14), "PRECURSOR AUTOMATONS  (3 VESSELS)", font=f_rail_cnt, fill=(212, 175, 55))

    ufo_accents = [(79, 209, 197)] * 6 + [(212, 175, 55)] * 3
    render_ship_row(
        y_row_ufo, "UFO &\nPRECURSOR", "Alien & Ancient Craft", "6 UFO · 3 PRECURSOR",
        (79, 209, 197), sh_ufo, UFO_PRECURSOR_SHIPS, per_cell_accent=ufo_accents,
    )
    # Subtle vertical divider separating the 6 UFOs from the 3 Precursors
    split_x = grid_x0 + 6 * col_w
    draw.line((split_x, y_row_ufo, split_x, y_row_ufo + row_h), fill=(212, 175, 55), width=2)

    # Section Divider 5: Mission Ships & Folding-Drive Studies
    draw.line((margin_x, y_sec_mission + 4, width - margin_x, y_sec_mission + 4), fill=DIVIDER, width=1)
    draw.text((margin_x, y_sec_mission + 12), "SPECIAL", font=f_sec_hdr, fill=TEXT_PRIMARY)
    draw.text((grid_x0, y_sec_mission + 14), "MISSION HEROES & FOLDING-DRIVE STUDIES  (5 VESSELS)", font=f_rail_cnt, fill=(245, 166, 35))

    mission_accents = [
        (143, 163, 184),  # Wren
        (245, 166, 35),   # Linnet
        (217, 70, 70),    # Beowulf
        (79, 179, 137),   # Kestrel study
        (79, 179, 137),   # Condor study
    ]
    render_ship_row(
        y_row_mission, "MISSION &\nSTUDIES", "Slice Ships & Drives", "5 VESSELS",
        (245, 166, 35), sh_mission, MISSION_STUDY_SHIPS, per_cell_accent=mission_accents,
    )

    # Balanced Legend / Fleet Summary Panel in Columns 6-9 of Row 5
    kx0 = grid_x0 + 5 * col_w + 16
    kx1 = grid_x0 + 9 * col_w
    ky0 = y_row_mission
    ky1 = y_row_mission + row_h
    draw.rectangle((kx0, ky0, kx1, ky1), fill=HEADER_BG, outline=CARD_LINE, width=1)
    draw.rectangle((kx0, ky0, kx0 + 6, ky1), fill=(120, 140, 175))

    tx = kx0 + 28
    draw.text((tx, ky0 + 22), "FLEET OVERVIEW & LINEUP KEY", font=f_key_title, fill=TEXT_PRIMARY)
    draw.line((tx, ky0 + 52, kx1 - 28, ky0 + 52), fill=CARD_LINE, width=1)

    notes = [
        ("PLAYABLE HUMAN LINEAGE (27):", "Three 9-class families (Coalition, Raptor, Sea-Bird) progressing from 34 m Fighters to 642 m Battleships."),
        ("DOCKING CLEARANCE:", "Fighter–Destroyer (≤190 m) dock via Station Mail-Slot. Cruiser (355 m) & Battleship (642 m) are Orbit-Moored."),
        ("NON-HUMAN ARMADA (9):", "Six retro-sci-fi Alien UFO hulls (Bell to Cigar) plus three ancient Precursor Ring-World Automatons."),
        ("MISSION & STUDIES (5):", "Beowulf slice vessels (Linnet starter, Beowulf free trader), Wren V3 study, and folding-drive prototypes."),
        ("FRAMING NOTE:", "All 41 hulls are normalized to uniform cell framing at a consistent 3/4 dorsal angle (not to relative scale)."),
    ]
    ny = ky0 + 68
    for heading, desc in notes:
        draw.text((tx, ny), heading, font=f_rail_cnt, fill=(196, 208, 228))
        draw.text((tx + 245, ny - 1), desc, font=f_key_body, fill=TEXT_MUTED)
        ny += 39

    # Footer
    fy = height - footer_h + 12
    draw.text(
        (margin_x, fy),
        "Source: ships/Fleet Chamfer Review  ·  Catalog: scripts/shipyard/ship_creator_catalog.gd",
        font=f_footer,
        fill=TEXT_DIM,
    )
    right_txt = "2kSpace Fleet Identification Sheet  ·  41 Vessels"
    rb = draw.textbbox((0, 0), right_txt, font=f_footer)
    draw.text((width - margin_x - (rb[2] - rb[0]), fy), right_txt, font=f_footer, fill=TEXT_DIM)

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(OUT_PATH, format="PNG", optimize=True)
    print(f"Saved {OUT_PATH} ({canvas.size[0]}x{canvas.size[1]})")


if __name__ == "__main__":
    build_lineup()
