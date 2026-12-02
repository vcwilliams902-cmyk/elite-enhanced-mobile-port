"""Draw the three small atlases used by the ship interior and write a JSON list of their cells.
  ShipScreens 2048x1024  glowing readouts, touch panels, signs, light swatches
  ShipDetail   512x512   printed plates: vents, hazard tape, access hatches, labels
  ShipPalette  256x256   flat paint colours (vertex colour adds the soft shading)
Usage: python3 gen_ship_interior_textures.py OUT_DIR
"""
import json, math, os, random, sys
from PIL import Image, ImageDraw, ImageFont

OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
FD = "/usr/share/fonts/TTF/FiraSansCondensed-"
def font(s, w="SemiBold"): return ImageFont.truetype(FD + w + ".ttf", s)

BG = (9, 13, 24); AMB = (255, 168, 62); CYA = (92, 208, 250); PNK = (240, 120, 170); LAV = (164, 152, 236)
BLU = (70, 128, 226); WHT = (226, 240, 250); RED = (240, 82, 66); GRN = (110, 226, 150); DIM = (34, 56, 92)
cells = {"screen": {}, "detail": {}, "palette": {}}

S = Image.new("RGB", (2048, 1024), BG); sd = ImageDraw.Draw(S)
rnd = random.Random(5)

def cell(name, x, y, w, h):
    cells["screen"][name] = [x, y, w, h]
    im = Image.new("RGB", (w, h), BG)
    return im, ImageDraw.Draw(im), lambda: S.paste(im, (x, y))

def pill(d, x0, y0, x1, y1, c, l=True, r=True):
    x1 = max(x1, x0 + 4)
    rad = max(1, min(int((y1 - y0) / 2) - 1, int((x1 - x0) / 2) - 1))
    d.rounded_rectangle((x0, y0, x1, y1), rad, fill=c, corners=(l, r, r, l))

def frame(d, w, h, title, c1, c2, code):
    """Elbow frame with a side column and a header."""
    t = 22; col = 46
    d.rounded_rectangle((6, 6, w - 7, 6 + t), 11, fill=c1)
    d.rectangle((6, 18, 6 + col, 44), fill=c1); d.rounded_rectangle((6, 6, 60, 60), 18, fill=c1)
    d.rounded_rectangle((6 + col, 6 + t, 90, 80), 12, fill=BG); d.rectangle((6, 48, 6 + col, 60), fill=c1)
    ys = 66; seg = [(h - 12 - ys) * f for f in (.34, .22, .28, .16)]; cs = [c2, LAV, c1, PNK]
    for s, c in zip(seg, cs):
        d.rectangle((6, ys, 6 + col, ys + s - 5), fill=c)
        d.text((10 + col - 8, ys + s - 8), str(rnd.randint(10, 99)), font=font(13), fill=BG, anchor="rb"); ys += s
    tw = d.textlength(title, font=font(22, "Bold"))
    d.rectangle((w - 34 - tw, 4, w - 22, 30), fill=BG); d.text((w - 28, 17), title, font=font(22, "Bold"), fill=c2, anchor="rm")
    d.text((w - 12, h - 8), code, font=font(13), fill=DIM, anchor="rb")
    return 64, 38

def bars(d, x, y, w, n, cs, h=12, gap=7, labels=None):
    for i in range(n):
        v = rnd.uniform(.35, .98); yy = y + i * (h + gap)
        if labels: d.text((x, yy + h / 2), labels[i % len(labels)], font=font(14), fill=WHT, anchor="lm")
        x0 = x + (64 if labels else 0)
        d.rectangle((x0, yy, x + w, yy + h), fill=(18, 28, 48)); d.rectangle((x0, yy, x0 + (x + w - x0) * v, yy + h), fill=cs[i % len(cs)])
        for k in range(1, 10):
            xx = x0 + (x + w - x0) * k / 10; d.line((xx, yy, xx, yy + h), fill=BG, width=2)

def numbers(d, x, y, cols, rows, c, size=14, dx=44, dy=18):
    for r in range(rows):
        for k in range(cols):
            d.text((x + k * dx, y + r * dy), "%04d" % rnd.randint(0, 9999), font=font(size), fill=c if (r + k) % 4 else WHT)

def graph(d, x, y, w, h, c, f=3, a=.35, ph=0.0):
    d.rectangle((x, y, x + w, y + h), outline=DIM)
    for k in range(1, 6): d.line((x + w * k / 6, y, x + w * k / 6, y + h), fill=(20, 34, 58))
    for k in range(1, 4): d.line((x, y + h * k / 4, x + w, y + h * k / 4), fill=(20, 34, 58))
    pts = [(x + i, y + h / 2 - h * a * math.sin(i / w * math.tau * f + ph) * (.6 + .4 * math.sin(i / w * 9))) for i in range(0, int(w), 3)]
    d.line(pts, fill=c, width=3)

# --- readouts ---
im, d, put = cell("reactor", 0, 0, 512, 256); x, y = frame(d, 512, 256, "REACTOR", CYA, AMB, "ENG 01")
for i, r in enumerate((62, 48, 34)): d.ellipse((150 - r, 140 - r, 150 + r, 140 + r), outline=(CYA, BLU, AMB)[i], width=6)
d.ellipse((132, 122, 168, 158), fill=(200, 246, 255)); d.rectangle((146, 44, 154, 78), fill=CYA); d.rectangle((146, 202, 154, 240), fill=CYA)
bars(d, 236, 48, 260, 6, [CYA, AMB, CYA, PNK], labels=["CORE", "INJ A", "INJ B", "COOL", "FIELD", "BUS"]); graph(d, 236, 168, 260, 66, AMB, 4); put()

im, d, put = cell("nav", 512, 0, 512, 256); x, y = frame(d, 512, 256, "NAVIGATION", BLU, CYA, "BRG 04")
for k in range(9): d.line((72 + k * 36, 40, 72 + k * 36, 244), fill=(18, 32, 60)); d.line((72, 40 + k * 25, 372, 40 + k * 25), fill=(18, 32, 60))
pts = [(rnd.randint(84, 360), rnd.randint(52, 232)) for _ in range(26)]
for i, (a, b) in enumerate(pts): r = rnd.choice((2, 2, 3, 4)); d.ellipse((a - r, b - r, a + r, b + r), fill=rnd.choice((WHT, CYA, AMB, WHT)))
d.line([(100, 220), (160, 168), (236, 150), (330, 78)], fill=AMB, width=3); d.ellipse((318, 66, 342, 90), outline=AMB, width=3)
d.ellipse((190, 106, 282, 194), outline=BLU, width=2); numbers(d, 392, 46, 2, 10, CYA, dx=54, dy=19); put()

im, d, put = cell("systems", 0, 256, 512, 256); x, y = frame(d, 512, 256, "SHIP SYSTEMS", LAV, CYA, "OPS 02")
deck_w = (150, 144, 138, 126, 118)
for i, w in enumerate(deck_w):     # the five-deck tower, seen from the side
    yy = 222 - i * 38; d.rounded_rectangle((150 - w / 2, yy - 32, 150 + w / 2, yy), 10, outline=CYA if i != 1 else AMB, width=3)
    d.text((150, yy - 16), "DECK %d" % (i + 1), font=font(15), fill=WHT, anchor="mm")
d.rectangle((62, 40, 72, 222), outline=AMB, width=3)
bars(d, 260, 48, 238, 5, [GRN, GRN, AMB, GRN, CYA], labels=["HULL", "SHLD", "FUEL", "LIFE", "GRAV"]); numbers(d, 262, 152, 5, 4, CYA, dx=48, dy=20); put()

im, d, put = cell("cargo", 512, 256, 512, 256); x, y = frame(d, 512, 256, "CARGO MANIFEST", AMB, AMB, "CGO 07")
for i, n in enumerate(("FOOD", "TEXTILES", "ALLOYS", "COMPUTERS", "LUXURIES", "ARTIFACTS")):
    yy = 46 + i * 32; pill(d, 70, yy, 196, yy + 24, (AMB, CYA, PNK, BLU, LAV, GRN)[i]); d.text((184, yy + 12), n, font=font(17, "Bold"), fill=BG, anchor="rm")
    for k in range(10): d.rectangle((210 + k * 21, yy + 4, 226 + k * 21, yy + 20), fill=(AMB if k < rnd.randint(2, 9) else (24, 34, 54)))
    d.text((496, yy + 12), "%d T" % rnd.randint(1, 40), font=font(17), fill=WHT, anchor="rm")
put()

im, d, put = cell("bio", 0, 512, 256, 256); x, y = frame(d, 256, 256, "BIO", CYA, GRN, "MED")
for i, c in enumerate((GRN, CYA, AMB)):
    yy = 44 + i * 44; base = yy + 24; p = []
    for k in range(0, 180, 4):
        t = (k + i * 13) % 60; v = -18 if t == 20 else (12 if t == 24 else (-5 if 34 < t < 44 else 0)); p.append((66 + k, base + v))
    d.line(p, fill=c, width=3)
d.ellipse((112, 178, 134, 200), outline=CYA, width=3); d.line((123, 200, 123, 226), fill=CYA, width=3); d.line((102, 210, 144, 210), fill=CYA, width=3)
d.line((123, 226, 110, 244), fill=CYA, width=3); d.line((123, 226, 136, 244), fill=CYA, width=3); numbers(d, 168, 184, 2, 3, GRN, dx=40); put()

im, d, put = cell("comms", 256, 512, 256, 256); x, y = frame(d, 256, 256, "COMMS", PNK, AMB, "COM")
graph(d, 64, 42, 182, 80, PNK, 7, .4); graph(d, 64, 130, 182, 50, CYA, 3, .3, 1); numbers(d, 66, 188, 4, 3, AMB, dx=44); put()

im, d, put = cell("galley", 512, 512, 256, 256); x, y = frame(d, 256, 256, "GALLEY", AMB, CYA, "GLY")
for i, n in enumerate(("TEA, HOT", "COFFEE", "NOODLES", "CURRY", "FRUIT", "WATER")):
    c = (AMB, PNK, LAV, CYA, GRN, BLU)[i]; yy = 44 + i * 33; pill(d, 68, yy, 244, yy + 26, c); d.text((232, yy + 13), n, font=font(19, "Bold"), fill=BG, anchor="rm")
put()

im, d, put = cell("tactical", 768, 512, 256, 256); x, y = frame(d, 256, 256, "SENSORS", RED, AMB, "TAC")
for r in (84, 58, 30): d.ellipse((154 - r, 140 - r, 154 + r, 140 + r), outline=(40, 92, 120), width=2)
d.line((70, 140, 238, 140), fill=(40, 92, 120)); d.line((154, 56, 154, 224), fill=(40, 92, 120))
d.pieslice((70, 56, 238, 224), -70, -35, fill=(20, 84, 96))
for a, b, c in ((190, 96, RED), (120, 170, AMB), (172, 190, CYA), (104, 104, AMB)): d.polygon((a, b - 7, a + 6, b + 5, a - 6, b + 5), fill=c)
put()

# --- touch panels ---
def keys(name, x, y, w, h, cs, seed):
    r = random.Random(seed); im, d, put = cell(name, x, y, w, h)
    d.rounded_rectangle((4, 4, w - 5, h - 5), 14, outline=cs[0], width=4)
    xx = 16
    while xx < w - 40:
        bw = r.choice((36, 48, 64, 84)); bw = min(bw, w - 18 - xx); yy = 14; kind = r.random()
        n = 4 if kind < .7 else 2
        bh = (h - 28) / n
        for k in range(n):
            c = r.choice(cs); pill(d, xx, int(yy + 2), xx + bw - 6, int(yy + bh - 3), c, k % 2 == 0 and kind < .4, kind < .5)
            if bw > 44 and bh < 40: d.text((xx + bw - 14, yy + bh / 2), "%02d" % r.randint(1, 99), font=font(14), fill=BG, anchor="rm")
            yy += bh
        xx += bw
    put()
keys("keysA", 0, 768, 512, 128, (AMB, CYA, LAV, PNK), 11); keys("keysB", 512, 768, 512, 128, (CYA, BLU, AMB, WHT), 12)
keys("keysC", 0, 896, 512, 128, (PNK, LAV, AMB, CYA), 13)
im, d, put = cell("table", 512, 896, 512, 128)
d.rounded_rectangle((4, 4, 507, 123), 20, outline=CYA, width=4)
for i in range(18): d.line((40 + i * 24, 14, 40 + i * 24, 112), fill=(18, 40, 66))
d.line([(30, 96), (110, 60), (200, 76), (300, 36), (410, 52), (486, 26)], fill=AMB, width=4)
for a, b in ((110, 60), (200, 76), (300, 36), (410, 52)): d.ellipse((a - 7, b - 7, a + 7, b + 7), fill=CYA)
pill(d, 20, 16, 120, 40, AMB); pill(d, 400, 88, 490, 112, PNK); put()

# --- signs (right half) ---
SIGNS = [("sign_d1", "DECK 1   ENGINEERING", CYA), ("sign_d2", "DECK 2   CARGO", AMB), ("sign_d3", "DECK 3   LOUNGE", PNK),
         ("sign_d4", "DECK 4   MEDICAL & QUARTERS", CYA), ("sign_d5", "DECK 5   BRIDGE", AMB), ("sign_airlock", "AIRLOCK   BERTH A-1", AMB),
         ("sign_lift", "LIFT & LADDER", AMB), ("sign_trade", "TRADE MANIFEST", AMB), ("sign_galley", "TEN FORWARD", PNK),
         ("sign_med", "SICKBAY", CYA), ("sign_bunk", "CREW BERTHS", LAV), ("sign_core", "REACTOR   KEEP CLEAR", RED)]
for i, (n, t, c) in enumerate(SIGNS):
    im, d, put = cell(n, 1024 + (i % 2) * 512, (i // 2) * 64, 512, 64)
    d.rectangle((0, 0, 511, 63), fill=(12, 18, 32)); pill(d, 8, 12, 60, 51, c, True, False); d.rectangle((66, 12, 80, 51), fill=c)
    f = font(40, "Bold")
    while d.textlength(t, font=f) > 376: f = font(f.size - 2, "Bold")
    d.text((94, 32), t, font=f, fill=c, anchor="lm"); pill(d, 484, 12, 504, 51, c, False, True); put()
for i in range(5):
    im, d, put = cell("num%d" % (i + 1), 1024 + i * 128, 384, 128, 128)
    d.rounded_rectangle((6, 6, 121, 121), 22, outline=AMB, width=8); d.text((64, 62), str(i + 1), font=font(100, "Bold"), fill=WHT, anchor="mm"); put()
for i, (n, c1, c2, c3) in enumerate((("bandA", AMB, PNK, LAV), ("bandB", CYA, BLU, WHT), ("bandC", PNK, AMB, CYA))):
    im, d, put = cell(n, 1024, 512 + i * 32, 1024, 32); r = random.Random(i + 3); xx = 0
    while xx < 1024:
        w = r.choice((60, 120, 180, 30)); d.rectangle((xx, 4, min(xx + w - 8, 1023), 27), fill=r.choice((c1, c1, c2, c3))); xx += w
    put()
for i, (n, c) in enumerate((("white", (236, 246, 252)), ("warm", (255, 238, 206)), ("amber", (255, 160, 50)), ("cyan", (80, 214, 255)), ("pink", (240, 96, 160)),
                            ("red", (236, 60, 44)), ("blue", (52, 120, 236)), ("green", (90, 224, 130)), ("soft", (150, 176, 196)), ("dimwarm", (196, 164, 120)))):
    im, d, put = cell("glow_" + n, 1024 + i * 64, 640, 64, 64); d.rectangle((0, 0, 63, 63), fill=c); put()
im, d, put = cell("warn", 1024, 768, 512, 256); frame(d, 512, 256, "AIRLOCK", AMB, AMB, "EVA")
for i in range(3): d.polygon([(90 + i * 60, 60), (120 + i * 60, 60), (150 + i * 60, 130), (120 + i * 60, 200), (90 + i * 60, 200), (120 + i * 60, 130)], fill=(AMB, CYA, AMB)[i])
bars(d, 300, 60, 196, 5, [GRN, CYA], labels=["PRESS", "O2", "SEAL", "TEMP", "EVA"]); d.text((300, 200), "CYCLE READY", font=font(30, "Bold"), fill=GRN); put()
im, d, put = cell("chart", 1536, 768, 512, 256); frame(d, 512, 256, "COURSE", CYA, AMB, "CON")
for r, c in ((100, BLU), (74, CYA), (46, AMB)): d.ellipse((220 - r * 1.6, 140 - r, 220 + r * 1.6, 140 + r), outline=c, width=3)
d.ellipse((204, 124, 236, 156), fill=AMB); d.ellipse((330, 120, 350, 140), fill=CYA); d.ellipse((130, 176, 146, 192), fill=PNK)
d.arc((130, 60, 350, 220), 200, 330, fill=WHT, width=3); numbers(d, 420, 46, 2, 9, AMB, dx=44, dy=20); put()

# --- extended 14-deck numbers, room signs, and 14-deck systems readout (packed in free 2048x1024 regions) ---
for idx in range(9):
    dn = idx + 6
    nx = 1664 + (idx % 8) * 48
    ny = 384 + (idx // 8) * 48
    im, d, put = cell("num%d" % dn, nx, ny, 48, 48)
    d.rounded_rectangle((3, 3, 44, 44), 9, outline=AMB, width=4)
    d.text((24, 23), str(dn), font=font(30 if dn >= 10 else 34, "Bold"), fill=WHT, anchor="mm")
    put()

def _draw_compact_sign(name, x, y, w, h, title, c):
    im, d, put = cell(name, x, y, w, h)
    d.rectangle((0, 0, w - 1, h - 1), fill=(12, 18, 32))
    pill(d, 4, 6, 24, h - 7, c, True, False)
    d.rectangle((27, 6, 33, h - 7), fill=c)
    f = font(20, "Bold")
    while d.textlength(title, font=f) > w - 54 and f.size > 10:
        f = font(f.size - 1, "Bold")
    d.text((40, h // 2), title, font=f, fill=c, anchor="lm")
    pill(d, w - 12, 6, w - 4, h - 7, c, False, True)
    put()

EXT_SIGNS_ROW = [
    ("sign_d6", "DECK 06  AIRLOCK / HANGAR", AMB),
    ("sign_d7", "DECK 07  DRONES / AVIONICS", CYA),
    ("sign_d8", "DECK 08  CREW BERTHING", LAV),
    ("sign_d9", "DECK 09  CREW / GYM", LAV),
    ("sign_d10", "DECK 10  LOUNGE & GALLEY", PNK),
]
for i, (n, t, c) in enumerate(EXT_SIGNS_ROW):
    _draw_compact_sign(n, 1024 + i * 204, 608, 204, 32, t, c)

EXT_SIGNS_BLOCK = [
    ("sign_d11", "DECK 11  SICKBAY / QUARTERS", CYA),
    ("sign_d12", "DECK 12  SCIENCE LABS", CYA),
    ("sign_d13", "DECK 13  COMMAND QUARTERS", AMB),
    ("sign_d14", "DECK 14  MAIN BRIDGE", AMB),
    ("sign_shuttle", "SHUTTLE BAY", AMB),
    ("sign_lab", "SCIENCE LAB", CYA),
    ("sign_head", "CREW HEAD", CYA),
    ("sign_quarters", "QUARTERS", LAV),
]
for i, (n, t, c) in enumerate(EXT_SIGNS_BLOCK):
    _draw_compact_sign(n, 1024 + (i % 4) * 192, 704 + (i // 4) * 32, 192, 32, t, c)

EXT_SIGNS_TOP = [
    ("sign_lounge", "LOUNGE DECK", PNK),
    ("sign_cargo", "CARGO HOLD", AMB),
    ("sign_bridge", "MAIN BRIDGE", AMB),
    ("sign_ops", "OPS / BRIEFING", CYA),
]
for i, (n, t, c) in enumerate(EXT_SIGNS_TOP):
    _draw_compact_sign(n, 1712 + (i % 2) * 168, 448 + (i // 2) * 32, 168, 32, t, c)

im, d, put = cell("systems_14", 1792, 640, 256, 128)
d.rounded_rectangle((2, 2, 253, 125), 8, outline=CYA, width=2)
d.text((12, 12), "CS-04 DECKS 01-14", font=font(13, "Bold"), fill=AMB, anchor="lm")
for di in range(14):
    yy = 116 - di * 7
    w_bar = max(24, int(112 - di * 5.2))
    col_d = AMB if di in (0, 5, 13) else CYA
    d.rectangle((72 - w_bar // 2, yy - 5, 72 + w_bar // 2, yy), fill=col_d)
d.rectangle((22, 24, 28, 118), fill=AMB)
bars(d, 140, 24, 108, 4, [GRN, CYA, AMB, GRN], h=10, gap=6, labels=["HULL", "SHLD", "CORE", "LIFE"])
put()

S.save(os.path.join(OUT, "ShipScreens.png"))

# --- printed detail ---
D = Image.new("RGB", (512, 512), (120, 132, 146)); dd = ImageDraw.Draw(D)
def dcell(n, x, y, w, h): cells["detail"][n] = [x, y, w, h]; return x, y, x + w - 1, y + h - 1
def plate(b, base, r=0):
    x0, y0, x1, y1 = b; dd.rectangle(b, fill=base); hi = tuple(min(255, c + 26) for c in base); lo = tuple(int(c * .62) for c in base)
    dd.line((x0, y0, x1, y0), fill=hi, width=2); dd.line((x0, y0, x0, y1), fill=hi, width=2); dd.line((x0, y1, x1, y1), fill=lo, width=3); dd.line((x1, y0, x1, y1), fill=lo, width=3)
def screws(b, m=7, c=(64, 74, 88)):
    x0, y0, x1, y1 = b
    for a in (x0 + m, x1 - m):
        for e in (y0 + m, y1 - m): dd.ellipse((a - 2, e - 2, a + 2, e + 2), fill=c)
W1 = (214, 206, 194); W2 = (188, 178, 164); DK = (68, 62, 60); GR = (38, 36, 40)
b = dcell("vent", 0, 0, 128, 64); plate(b, W2)
for i in range(6): yy = b[1] + 9 + i * 8; dd.rectangle((b[0] + 12, yy, b[2] - 12, yy + 4), fill=(22, 28, 38)); dd.line((b[0] + 12, yy + 5, b[2] - 12, yy + 5), fill=(196, 206, 216))
screws(b, 6)
b = dcell("hatch", 128, 0, 128, 128); plate(b, W1); dd.rounded_rectangle((138, 10, 245, 117), 10, outline=(106, 120, 138), width=3); screws((138, 10, 245, 117), 9)
dd.rectangle((170, 84, 214, 96), fill=GR); dd.rectangle((174, 87, 210, 92), fill=(220, 120, 48)); dd.text((192, 40), "04-B", font=font(24, "Bold"), fill=(106, 120, 138), anchor="mm")
b = dcell("darkhatch", 256, 0, 128, 128); plate(b, DK); dd.rounded_rectangle((266, 10, 373, 117), 8, outline=(26, 32, 44), width=3); screws((266, 10, 373, 117), 9, (120, 132, 148))
for i in range(4): dd.rectangle((286, 40 + i * 14, 354, 46 + i * 14), fill=(20, 25, 34))
b = dcell("crate", 384, 0, 128, 128); plate(b, (164, 150, 120)); dd.rectangle((396, 12, 499, 115), outline=(110, 98, 74), width=4); dd.rectangle((412, 44, 484, 84), fill=(216, 208, 188))
dd.text((448, 56), "FRAGILE", font=font(20, "Bold"), fill=(150, 50, 40), anchor="mm"); dd.text((448, 74), "40 KG  MAX 1.0G", font=font(11), fill=GR, anchor="mm")
b = dcell("label_a", 0, 64, 128, 32); dd.rectangle(b, fill=(224, 146, 48)); dd.text((64, 80), "EMERGENCY", font=font(22, "Bold"), fill=GR, anchor="mm")
b = dcell("label_b", 0, 96, 128, 32); dd.rectangle(b, fill=(212, 220, 226)); dd.text((64, 112), "PWR RELAY 12", font=font(19, "Bold"), fill=(40, 70, 110), anchor="mm")
b = dcell("hazard", 0, 128, 256, 32); dd.rectangle(b, fill=(226, 168, 44))
for i in range(-1, 9): dd.polygon([(i * 32, 159), (i * 32 + 16, 159), (i * 32 + 48, 128), (i * 32 + 32, 128)], fill=GR)
dd.rectangle((256, 128, 300, 159), fill=(120, 132, 146))
b = dcell("locker", 256, 128, 128, 128); plate(b, W1); dd.rectangle((264, 136, 375, 247), outline=(128, 142, 158), width=2)
for i in range(4): dd.rectangle((288, 148 + i * 7, 352, 150 + i * 7), fill=(96, 108, 124))
dd.rounded_rectangle((354, 186, 366, 214), 4, fill=GR); dd.rectangle((357, 190, 363, 198), fill=(90, 210, 120))
b = dcell("board", 384, 128, 128, 64); plate(b, GR)
for i in range(8):
    for k in range(3): dd.rectangle((392 + i * 14, 136 + k * 17, 401 + i * 14, 147 + k * 17), fill=rnd.choice(((60, 72, 92), (60, 72, 92), (214, 146, 50), (86, 190, 220), (70, 190, 110))))
b = dcell("books", 384, 192, 128, 64); dd.rectangle(b, fill=(54, 38, 26)); xx = 386
while xx < 506:
    w = rnd.randint(8, 16); h = rnd.randint(38, 56); c = rnd.choice(((150, 52, 46), (44, 84, 130), (196, 168, 110), (60, 104, 84), (92, 70, 120), (206, 206, 198)))
    dd.rectangle((xx, 254 - h, xx + w - 2, 254), fill=c); dd.rectangle((xx, 254 - h + 8, xx + w - 2, 254 - h + 11), fill=(230, 206, 140)); xx += w
b = dcell("aid", 0, 160, 64, 64); dd.rectangle(b, fill=(230, 234, 236)); dd.rectangle((24, 170, 39, 213), fill=(196, 54, 48)); dd.rectangle((10, 184, 53, 199), fill=(196, 54, 48))
b = dcell("keypad", 64, 160, 32, 64); dd.rectangle(b, fill=GR); dd.rectangle((68, 164, 91, 178), fill=(70, 190, 220))
for i in range(3):
    for k in range(4): dd.rectangle((69 + i * 8, 183 + k * 10, 74 + i * 8, 189 + k * 10), fill=(170, 182, 196))
b = dcell("gauge", 96, 160, 64, 64); dd.rectangle(b, fill=DK); dd.ellipse((102, 166, 153, 217), fill=(232, 236, 236), outline=GR, width=4); dd.arc((110, 174, 145, 209), 150, 300, fill=(70, 170, 100), width=5); dd.arc((110, 174, 145, 209), 300, 390, fill=(206, 60, 50), width=5)
dd.line((128, 192, 141, 180), fill=GR, width=3)
b = dcell("ext", 160, 160, 64, 64); dd.rectangle(b, fill=(190, 46, 40)); dd.text((192, 192), "EXT", font=font(28, "Bold"), fill=(244, 238, 230), anchor="mm")
b = dcell("cable", 0, 224, 128, 32)
dd.rectangle(b, fill=(22, 26, 34))
for i, c in enumerate(((44, 50, 62), (190, 94, 36), (56, 64, 78), (40, 92, 130), (56, 64, 78))): dd.rectangle((0, 226 + i * 6, 127, 229 + i * 6), fill=c)
b = dcell("tread", 0, 256, 128, 128); plate(b, (92, 104, 120))
for i in range(8):
    for k in range(8):
        cx, cy = 8 + i * 16, 264 + k * 16
        dd.line((cx - 4, cy - 3, cx + 4, cy + 3) if (i + k) % 2 else (cx - 4, cy + 3, cx + 4, cy - 3), fill=(132, 146, 162), width=3)
b = dcell("net", 256, 256, 128, 128); dd.rectangle(b, fill=(40, 46, 58))
for i in range(-8, 9): dd.line((256 + i * 16, 384, 384 + i * 16, 256), fill=(214, 122, 44), width=3); dd.line((256 + i * 16, 256, 384 + i * 16, 384), fill=(214, 122, 44), width=3)
dd.rectangle((384, 256, 511, 511), fill=(120, 132, 146)); dd.rectangle((0, 384, 511, 511), fill=(120, 132, 146))
b = dcell("suit", 128, 256, 128, 256); dd.rectangle(b, fill=(36, 44, 58)); dd.rounded_rectangle((168, 270, 215, 318), 20, fill=(226, 228, 226)); dd.rounded_rectangle((174, 284, 209, 306), 10, fill=(206, 140, 44))
dd.rounded_rectangle((152, 320, 231, 408), 16, fill=(224, 226, 224)); dd.rectangle((176, 340, 207, 372), fill=(74, 88, 106)); dd.rectangle((152, 384, 231, 392), fill=(206, 106, 40))
dd.rounded_rectangle((138, 326, 156, 420), 8, fill=(208, 212, 212)); dd.rounded_rectangle((227, 326, 245, 420), 8, fill=(208, 212, 212))
dd.rounded_rectangle((156, 408, 188, 500), 10, fill=(216, 220, 218)); dd.rounded_rectangle((195, 408, 227, 500), 10, fill=(216, 220, 218)); dd.rectangle((156, 478, 188, 500), fill=GR); dd.rectangle((195, 478, 227, 500), fill=GR)
b = dcell("photo", 384, 256, 128, 96)
for i in range(96): t = i / 95; dd.line((384, 256 + i, 511, 256 + i), fill=(int(40 + 200 * t), int(60 + 90 * t), int(120 + 20 * t)))
dd.ellipse((440, 296, 474, 330), fill=(255, 214, 130)); dd.polygon([(384, 351), (420, 316), (450, 338), (486, 310), (511, 334), (511, 351)], fill=(30, 40, 70))
b = dcell("mural", 384, 352, 128, 128); dd.rectangle(b, fill=(26, 44, 78)); dd.ellipse((400, 400, 520, 520), fill=(210, 120, 60)); dd.rectangle((384, 480, 511, 511), fill=(120, 132, 146))
dd.polygon([(392, 470), (470, 366), (480, 372), (420, 472)], fill=(226, 232, 236)); dd.polygon([(440, 420), (500, 440), (440, 436)], fill=(90, 170, 210))
b = dcell("tile", 0, 384, 128, 128); plate(b, (206, 218, 224))
for i in range(4):
    for k in range(4):
        tx, ty = i * 32, 384 + k * 32
        dd.rectangle((tx + 2, ty + 2, tx + 29, ty + 29), fill=(222, 232, 236) if (i + k) % 2 == 0 else (196, 212, 220))
D.save(os.path.join(OUT, "ShipDetail.png"))

# --- paint (TNG Enterprise-D "Space Hilton" warm sand, camel, taupe, cherry & rose-mauve palette) ---
PAL = dict(wall=(224, 213, 196), wall2=(204, 189, 168), wall_lo=(176, 162, 144), rib=(186, 172, 154), rib_dk=(114, 102, 94), graphite=(64, 62, 68), black=(22, 24, 32), black2=(38, 40, 48),
           steel=(148, 148, 152), steel_lt=(192, 192, 196), orange=(222, 124, 48), hazard=(226, 168, 44), red=(178, 52, 48), teal=(52, 114, 138), teal_lt=(82, 152, 178), navy=(58, 74, 108),
           cream=(232, 220, 198), tan=(192, 168, 138), walnut=(152, 84, 46), walnut_dk=(88, 46, 28), burgundy=(142, 52, 68), white=(236, 232, 224), green=(68, 128, 78), leaf=(78, 148, 82),
           rubber=(44, 42, 46), brass=(204, 164, 92), sheet=(234, 228, 218), blanket=(138, 68, 84), mustard=(204, 154, 64), olive=(116, 118, 90), bluecase=(74, 112, 152), ceil=(194, 182, 166),
           d1_wall=(206, 200, 190), d1_wall2=(180, 174, 164), d1_rib=(148, 142, 136), d3_wall=(230, 218, 200), d3_wall2=(210, 194, 170), d3_rib=(182, 166, 146), d4_wall2=(216, 212, 202),
           d5_wall=(228, 216, 198), d5_wall2=(206, 188, 164), d5_rib=(174, 156, 138),
           tile_lt=(230, 226, 218), tile_dk=(168, 164, 158), chrome=(218, 220, 224),
           mauve=(164, 116, 128), champagne=(218, 202, 176))
P = Image.new("RGB", (256, 256), (128, 128, 128)); pd = ImageDraw.Draw(P)
for i, (n, c) in enumerate(PAL.items()):
    x, y = (i % 8) * 32, (i // 8) * 32; pd.rectangle((x, y, x + 31, y + 31), fill=c); cells["palette"][n] = [x, y, 32, 32]
# Assert non-overlapping screen cells
_scr_rects = list(cells["screen"].items())
for i in range(len(_scr_rects)):
    n1, (x1, y1, w1, h1) = _scr_rects[i]
    assert 0 <= x1 and 0 <= y1 and x1 + w1 <= 2048 and y1 + h1 <= 1024, (n1, x1, y1, w1, h1)
    for j in range(i + 1, len(_scr_rects)):
        n2, (x2, y2, w2, h2) = _scr_rects[j]
        overlap = not (x1 + w1 <= x2 or x2 + w2 <= x1 or y1 + h1 <= y2 or y2 + h2 <= y1)
        assert not overlap, f"Overlap between {n1} and {n2}"
P.save(os.path.join(OUT, "ShipPalette.png"))
json.dump(cells, open(os.path.join(OUT, "cells.json"), "w"), indent=1)
