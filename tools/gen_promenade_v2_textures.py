"""Atlases for the enclosed promenade (v2), drawn in the ship interior's style.

Runs gen_ship_interior_textures.py first (same helpers, same readouts, printed plates and glow
swatches, so the two places share one look), then replaces the deck signs with the promenade's shop,
gate and transit signs and widens the paint palette with Hiroshi Nagai pastels.
  PromenadeSigns   2048x1024  (layout of ShipScreens; sign cells redrawn, a few cells added)
  PromenadeDetail   512x512   (ShipDetail, unchanged)
  PromenadePalette  256x256   (every ShipPalette colour plus the promenade's own)
Usage: python3 gen_promenade_v2_textures.py OUT_DIR
"""
import json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
ns = {"__name__": "ship_tex"}
sys.argv = [sys.argv[0], OUT]
exec(compile(open(os.path.join(HERE, "gen_ship_interior_textures.py")).read(), "gen_ship_interior_textures.py", "exec"), ns)
S, cells, sd = ns["S"], ns["cells"], ns["sd"]
pill, font, frame, bars, numbers = ns["pill"], ns["font"], ns["frame"], ns["bars"], ns["numbers"]
AMB, CYA, PNK, LAV, BLU, WHT, RED, GRN, DIM, BG = (ns[k] for k in ("AMB", "CYA", "PNK", "LAV", "BLU", "WHT", "RED", "GRN", "DIM", "BG"))
MINT = (120, 226, 190); PEACH = (255, 178, 130); SKY = (120, 196, 255)
from PIL import Image, ImageDraw
import random

for k in [k for k in cells["screen"] if k.startswith(("sign_", "num")) or k in ("keysC", "reactor", "nav", "systems", "cargo")]:
    del cells["screen"][k]


def cell(name, x, y, w, h):
    cells["screen"][name] = [x, y, w, h]
    im = Image.new("RGB", (w, h), BG)
    return im, ImageDraw.Draw(im), lambda: S.paste(im, (x, y))


def sign(name, x, y, text, c, w=512, h=64):
    """LCARS band: rounded cap, block, the name, end cap. Same shape as the ship's deck signs."""
    im, d, put = cell(name, x, y, w, h)
    d.rectangle((0, 0, w - 1, h - 1), fill=(12, 18, 32)); pill(d, 8, 12, 60, 51, c, True, False); d.rectangle((66, 12, 80, 51), fill=c)
    f = font(40, "Bold")
    while d.textlength(text, font=f) > w - 136:
        f = font(f.size - 2, "Bold")
    d.text((94, 32), text, font=f, fill=c, anchor="lm"); pill(d, w - 28, 12, w - 8, 51, c, False, True); put()


# Shop names keep the old hub's (PromenadeHubGen) where it had them.
SIGNS = [("sign_lounge", "STARPORT LOUNGE", PNK), ("sign_outfitter", "SHIP OUTFITTER", SKY),
         ("sign_mart", "COSMO MART", MINT), ("sign_repair", "DRYDOCK REPAIR", AMB),
         ("sign_clinic", "PORT CLINIC", CYA), ("sign_records", "CITY POP RECORDS", LAV),
         ("sign_noodles", "NOODLE BAR 88", RED), ("sign_arcade", "STARLIGHT ARCADE", PNK),
         ("sign_tailor", "CREW TAILOR", PEACH), ("sign_transit", "JET ORBITAL   TRANSIT", CYA),
         ("sign_berth0", "BERTH A-1   BOARDING", AMB), ("sign_authority", "COALITION PORT AUTHORITY", AMB)]
for i, (n, t, c) in enumerate(SIGNS):
    sign(n, 1024 + (i % 2) * 512, (i // 2) * 64, t, c)
sign("sign_customs", 1024, 704, "DCT CUSTOMS", BLU)
sign("sign_hostel", 1536, 704, "CREW HOSTEL", LAV)
sign("sign_garden", 1664, 384, "HYDRO GARDEN", GRN, 384)
sign("sign_cinema", 1664, 448, "HOLO CINEMA", PEACH, 384)

# Gate numbers 1..11 and pad 0, in the keysC row (8 x 2 cells of 64)
for i in range(12):
    im, d, put = cell("gate%d" % i, (i % 8) * 64, 896 + (i // 8) * 64, 64, 64)
    c = AMB if i == 0 else CYA
    d.rounded_rectangle((3, 3, 60, 60), 12, outline=c, width=5)
    d.text((32, 31), str(i), font=font(40 if i < 10 else 32, "Bold"), fill=WHT, anchor="mm"); put()
# Big "P" plate for the station map, and the promenade name
im, d, put = cell("promenade", 1024, 384, 640, 128)
d.rectangle((0, 0, 639, 127), fill=(12, 18, 32)); pill(d, 10, 14, 120, 113, AMB, True, False); d.rectangle((128, 14, 150, 113), fill=PNK)
f = font(72, "Bold")
while d.textlength("PROMENADE BAY", font=f) > 410:
    f = font(f.size - 2, "Bold")
d.text((176, 64), "PROMENADE BAY", font=f, fill=AMB, anchor="lm"); pill(d, 600, 14, 630, 113, AMB, False, True); put()

# Readouts the promenade needs, drawn over cells it does not use
rnd = random.Random(88)
im, d, put = cell("departures", 0, 0, 512, 256); frame(d, 512, 256, "DEPARTURES", AMB, AMB, "PORT 00")
for i, (dest, st) in enumerate((("WOLF 359", "BOARDING"), ("ALPHA CENTAURI", "ON TIME"), ("NAGAI HARBOR", "ON TIME"),
                               ("TORREY BAY", "DELAYED"), ("MIRAMAR HTS", "ON TIME"), ("PACIFICA TER", "GATE OPEN"))):
    yy = 44 + i * 33
    pill(d, 70, yy, 112, yy + 24, (AMB, CYA, CYA, RED, CYA, GRN)[i]); d.text((91, yy + 12), "%02d" % rnd.randint(1, 11), font=font(16, "Bold"), fill=BG, anchor="mm")
    d.text((124, yy + 12), dest, font=font(19, "Bold"), fill=WHT, anchor="lm")
    d.text((496, yy + 12), st, font=font(17, "Bold"), fill=(AMB, CYA, CYA, RED, CYA, GRN)[i], anchor="rm")
put()
im, d, put = cell("directory", 512, 0, 512, 256); frame(d, 512, 256, "DIRECTORY", CYA, PNK, "PRM 01")
cx, cy = 200, 146
for r, c in ((92, (40, 70, 110)), (70, CYA), (40, AMB), (16, PNK)):
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=c, width=5)
for k in range(12):
    import math
    a = k * math.tau / 12; x, y = cx + math.sin(a) * 104, cy - math.cos(a) * 104
    d.ellipse((x - 7, y - 7, x + 7, y + 7), fill=AMB if k == 0 else CYA)
for i, n in enumerate(("LOUNGE", "SHOPS", "GALLERY", "GATES", "TRANSIT", "BERTH 0")):
    yy = 46 + i * 32; pill(d, 320, yy, 496, yy + 24, (PNK, LAV, SKY, CYA, MINT, AMB)[i]); d.text((484, yy + 12), n, font=font(18, "Bold"), fill=BG, anchor="rm")
d.text((cx, cy), "YOU", font=font(14, "Bold"), fill=WHT, anchor="mm"); put()
im, d, put = cell("menu", 0, 256, 512, 256); frame(d, 512, 256, "CAFE MENU", PNK, AMB, "CAF 02")
for i, (n, p) in enumerate((("COFFEE, BLACK", "3"), ("COLD BREW", "4"), ("MATCHA LATTE", "5"), ("MELON SODA", "4"), ("FRUIT SANDO", "6"), ("TEA, EARL GREY", "3"))):
    yy = 44 + i * 33; c = (AMB, PNK, MINT, MINT, PEACH, LAV)[i]
    pill(d, 70, yy, 340, yy + 26, c); d.text((328, yy + 13), n, font=font(19, "Bold"), fill=BG, anchor="rm")
    d.text((496, yy + 13), p + " CR", font=font(19, "Bold"), fill=WHT, anchor="rm")
put()
im, d, put = cell("transit", 512, 256, 512, 256); frame(d, 512, 256, "JET ORBITAL", CYA, MINT, "JSR 01")
stops = ("PROMENADE BAY", "NAGAI HARBOR", "PACIFICA TERRACE", "MIRAMAR HEIGHTS", "TORREY BAY")
d.line((96, 60, 96, 228), fill=CYA, width=8)
for i, n in enumerate(stops):
    y = 60 + i * 42; d.ellipse((84, y - 12, 108, y + 12), fill=AMB if i == 0 else BG, outline=CYA, width=5)
    d.text((126, y), n, font=font(22, "Bold"), fill=AMB if i == 0 else WHT, anchor="lm")
    d.text((496, y), "%d MIN" % (i * 4), font=font(18), fill=MINT, anchor="rm")
put()
S.save(os.path.join(OUT, "PromenadeSigns.png"))
os.replace(os.path.join(OUT, "ShipDetail.png"), os.path.join(OUT, "PromenadeDetail.png"))

# ---- palette: the ship's colours, then the promenade's
PAL = dict(ns["PAL"])
PAL.update(
    terrazzo=(226, 219, 204), terrazzo_dk=(196, 186, 170), salmon=(236, 146, 124), peach=(246, 194, 156),
    mint=(146, 210, 186), lilac=(184, 168, 220), sky=(118, 186, 232), pool=(52, 168, 208), pool_dk=(28, 112, 160),
    sand=(232, 212, 172), palm=(62, 138, 88), palm_dk=(38, 96, 66), trunk=(148, 114, 80), sun=(244, 204, 92),
    coral=(230, 104, 92), plum=(70, 44, 84), plum_lt=(112, 74, 116), cream_lt=(236, 228, 210), solar=(30, 48, 86),
    lounge_floor=(34, 92, 124), pink=(236, 112, 164),
)
P = Image.new("RGB", (256, 256), (128, 128, 128)); pd = ImageDraw.Draw(P)
cells["palette"] = {}
assert len(PAL) <= 64, len(PAL)
for i, (n, c) in enumerate(PAL.items()):
    x, y = (i % 8) * 32, (i // 8) * 32; pd.rectangle((x, y, x + 31, y + 31), fill=c); cells["palette"][n] = [x, y, 32, 32]
P.save(os.path.join(OUT, "PromenadePalette.png"))
for f in ("ShipScreens.png", "ShipPalette.png"):
    os.remove(os.path.join(OUT, f))
json.dump(cells, open(os.path.join(OUT, "cells.json"), "w"), indent=1)
print("cells:", {k: len(v) for k, v in cells.items()})
