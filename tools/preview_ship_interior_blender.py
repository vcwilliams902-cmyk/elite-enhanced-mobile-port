"""Game-accurate preview of the ship interior inside Blender.

Ports the pieces that decide how the interior looks in Godot: the procedural textures
(scripts/ps2_texture_gen.gd, ps2_material_lib.gd), the light() function of shaders/ps2_nagai.gdshader,
and the deck lights from scripts/tng_ship_interior_scene.gd. Materials become pure emission so Eevee
shows the same unshadowed result the game draws. Preview only: nothing here is exported.
"""
import math
import numpy as np
import bpy

# ---- textures (top row first, like Godot Image) ---------------------------------------------------
def _hash(x, y, s):
    n = (x * 374761393 + y * 668265263 + s * 1274126177) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0

def _grid(size):
    y, x = np.mgrid[0:size, 0:size].astype(np.int64)
    return x, y

def _fill(size, c):
    a = np.empty((size, size, 3)); a[:] = c
    return a

def tex_panel(base, seam, rivet, size=128):
    x, y = _grid(size); a = _fill(size, base)
    m = (x == 0) | (y == 0) | (x == size-1) | (y == size-1) | (x == 64) | (y == 64)
    r = ((x % 64 == 6) | (x % 64 == 58)) & ((y % 64 == 6) | (y % 64 == 58))
    a[r] = rivet; a[m] = seam
    return a

def tex_grid(base, line, size=128, step=16):
    x, y = _grid(size); a = _fill(size, base); a[(x % step == 0) | (y % step == 0)] = line
    return a

def tex_lockers(base, recess, accent, size=128):
    base = np.array(base); recess = np.array(recess)
    x, y = _grid(size); cx = x % 64; cy = y % 64; a = _fill(size, base)
    inner = (cx >= 6) & (cx < 58) & (cy >= 8) & (cy < 52)
    a[inner] = base * .78 + recess * .22
    a[inner & ((cx == 57) | (cy == 51))] = base + (1-base)*.1
    a[inner & ((cx == 6) | (cy == 8))] = recess * .82
    a[(cx == 0) | (cy == 0) | (cx == 63) | (cy == 63)] = recess * .78
    a[(cy >= 56) & (cy < 59) & (cx >= 10) & (cx < 24)] = accent
    ao = 1.04 + (0.86 - 1.04) * (y / size)
    return np.clip(a * ao[..., None] + ((_hash(x, y, 409) - .5) * .022)[..., None], 0, 1)

def tex_padded(base, seam, hi, pleat=16, size=128):
    x, y = _grid(size); base = np.array(base); hi = np.array(hi)
    px = x % pleat; cush = np.sin(px / pleat * math.pi)
    a = base + (hi - base) * (cush * .28)[..., None]
    a[px == 1] = a[px == 1] + (1 - a[px == 1]) * .08
    a[(px == 0) | (px == pleat-1) | (y < 4) | (y >= size-4)] = seam
    weave = (((x + y) & 1) * 2 - 1) * .015 + (_hash(x, y, 303) - .5) * .025
    return np.clip(a * (1.06 - .18 * y / size)[..., None] + weave[..., None], 0, 1)

def tex_carpet(base, trim, size=128):
    x, y = _grid(size); a = _fill(size, base)
    d = (((x & 1) ^ (y & 1)) * 2 - 1) * .022 + (_hash(x, y, 607) - .5) * .045 + np.sin((x + y) * .35) * .015
    a[(x < 3) | (x >= size-3) | (y < 3) | (y >= size-3)] = trim
    return np.clip(a + d[..., None], 0, 1)

def tex_wood(base, dark, light, size=128):
    x, y = _grid(size); u = x/size; v = y/size
    base, dark, light = map(np.array, (base, dark, light))
    wave = np.sin(v*28 + np.sin(u*6 + v*4)*1.8)*.5 + .5
    streak = (_hash(x//4, y, 503) - .5)*.18; fine = (_hash(x, y//2, 509) - .5)*.06
    t = np.clip(wave*.55 + streak, 0, 1)[..., None]; a = base + (dark-base)*t
    t = np.clip((1-wave)*.25 + fine, 0, 1)[..., None]; a = a + (light-a)*t
    a[y % 32 == 0] = dark*.75; a[y % 32 == 1] = light + (1-light)*.08
    return np.clip(a, 0, 1)

def tex_door(frame, panel, glow, size=128):
    x, y = _grid(size); h = size//2; dx = abs(x-h); dy = abs(y-h); a = _fill(size, panel)
    m = (x < 10) | (x >= size-10) | (y < 10) | (y >= size-10) | (dy < 5) | (abs(dx - dy*.75) < 5)
    a[m] = frame; a[(dx < 3) & (y >= 22) & (y < size-22)] = glow
    return a

def tex_lcars(aa, ab, size=128):
    x, y = _grid(size); a = _fill(size, (.05, .07, .14))
    row = (y-22)//14; blk = (x-24)//22; h = _hash(blk, row, 91)
    cell = (x >= 24) & (y >= 22) & (x < size-8) & (y < size-8) & ((y-22) % 14 < 10) & ((x-24) % 22 < 18)
    a[cell & (h > .25)] = (.92, .48, .68); a[cell & (h > .45)] = aa; a[cell & (h > .72)] = ab
    e = (x < 18) | (y < 14); a[e & (y < 64)] = aa; a[e & (y >= 64)] = ab
    return a

def to_image(name, a):
    h, w = a.shape[:2]
    img = bpy.data.images.get(name)
    if img and tuple(img.size) != (w, h):
        bpy.data.images.remove(img); img = None
    img = img or bpy.data.images.new(name, w, h)
    buf = np.ones((h, w, 4), np.float32); buf[..., :3] = a[::-1, :, :3]
    img.pixels.foreach_set(buf.ravel()); img.update(); img.pack()
    return img

def s2l(c):
    return tuple(((v/12.92) if v <= .04045 else ((v+.055)/1.055)**2.4) for v in c[:3])

# ---- lights, in Blender space (x, -z_godot, y_godot) across all 8-14 decks ------------------------
OMNIS = [
    ((0, -2.4, 1.85), (.32, .88, 1.0), 1.35, 11.5),
    ((0,  2.5, 2.95), (1.0, .93, .84), 1.05, 12.5),
    ((0,  1.5, 6.70), (1.0, .94, .85), 1.05, 13.5),
    ((-9, 1.0, 10.45), (1.0, .93, .84), 1.00, 13.5), ((9, 1.0, 10.45), (1.0, .93, .84), 1.00, 13.5),
    ((-9, 1.0, 14.20), (1.0, .93, .84), 1.02, 14.0), ((9, 1.0, 14.20), (1.0, .93, .84), 1.02, 14.0),
    ((-6, 2.0, 17.95), (1.0, .92, .82), 1.02, 14.0), ((6, 2.0, 17.95), (1.0, .92, .82), 1.02, 14.0),
    ((0,  5.2, 21.70), (1.0, .91, .80), 1.08, 13.5), ((-8, 0.5, 21.70), (1.0, .92, .82), 0.95, 13.0), ((8, 0.5, 21.70), (1.0, .92, .82), 0.95, 13.0),
    ((0,  2.0, 25.45), (1.0, .93, .84), 1.05, 14.0),
    ((-1, 2.2, 29.20), (1.0, .94, .86), 1.12, 14.5),
]
SUN = ((0.353553, -0.612372, 0.707107), (1.0, .95, .88), .44)   # direction to light
AMBIENT = tuple(c * .58 for c in s2l((.78, .74, .69)))

def light_group(tint, omnis=OMNIS, sun=SUN, ambient=AMBIENT):
    key = "PS2Light_%d" % (hash((tint, tuple(omnis), sun, ambient)) & 0xffffff)
    g = bpy.data.node_groups.get(key)
    if g: return g
    g = bpy.data.node_groups.new(key, "ShaderNodeTree")
    g.interface.new_socket("Light", in_out="OUTPUT", socket_type="NodeSocketColor")
    N, L = g.nodes, g.links
    out = N.new("NodeGroupOutput"); geo = N.new("ShaderNodeNewGeometry")
    def vm(op, a, b=None, s=None):
        n = N.new("ShaderNodeVectorMath"); n.operation = op
        for i, v in enumerate((a, b)):
            if v is None: continue
            if hasattr(v, "node"): L.new(v, n.inputs[i])
            else: n.inputs[i].default_value = v
        if s is not None:
            if hasattr(s, "node"): L.new(s, n.inputs["Scale"])
            else: n.inputs["Scale"].default_value = s
        return n.outputs["Value"] if op in ("DOT_PRODUCT", "LENGTH") else n.outputs["Vector"]
    def m(op, a, b=0.0, c=0.0, clamp=False):
        n = N.new("ShaderNodeMath"); n.operation = op; n.use_clamp = clamp
        for i, v in enumerate((a, b, c)):
            if hasattr(v, "node"): L.new(v, n.inputs[i])
            else: n.inputs[i].default_value = v
        return n.outputs[0]
    def sstep(v, a, b):
        n = N.new("ShaderNodeMapRange"); n.interpolation_type = "SMOOTHSTEP"
        L.new(v, n.inputs["Value"]); n.inputs["From Min"].default_value = a; n.inputs["From Max"].default_value = b
        return n.outputs["Result"]
    nrm = geo.outputs["Normal"]; pos = geo.outputs["Position"]
    up = vm("DOT_PRODUCT", nrm, (0, 0, 1))
    # Give both floors (+Z) and Space Hilton cove ceilings (-Z) warm indirect room bounce fill!
    fill_up = m("MULTIPLY", sstep(up, -.30, .65), .10)
    fill_ceil = m("MULTIPLY", sstep(m("MULTIPLY", up, -1.0), .20, .85), .24)
    fill = m("ADD", fill_up, fill_ceil, clamp=True)
    st = tuple(c*.56 for c in s2l(tint))
    total = None
    def contribute(ldir, att, col, rng_mask):
        nonlocal total
        band = sstep(vm("DOT_PRODUCT", nrm, ldir), .08-.16, .08+.16)
        direct = m("MULTIPLY", band, att)
        lit = m("ADD", direct, m("MULTIPLY", fill, m("SUBTRACT", 1.0, direct)), clamp=True)
        a = vm("SCALE", st, s=m("SUBTRACT", 1.0, lit)); b = vm("SCALE", (1, 1, 1), s=lit)
        c = vm("MULTIPLY", vm("ADD", a, b), tuple(v*.92 for v in col))
        if rng_mask is not None: c = vm("SCALE", c, s=rng_mask)
        total = c if total is None else vm("ADD", total, c)
    d = np.array(sun[0]); d = d/np.linalg.norm(d)
    contribute(tuple(d), 1.0, tuple(c*sun[2] for c in s2l(sun[1])), None)
    for p, col, en, r in omnis:
        delta = vm("SUBTRACT", p, pos); dist = vm("LENGTH", delta)
        nd = m("POWER", m("DIVIDE", dist, r), 4.0); w = m("SUBTRACT", 1.0, nd, clamp=True)
        att = m("DIVIDE", m("MULTIPLY", w, w), m("MAXIMUM", dist, .0001))
        contribute(vm("NORMALIZE", delta), att, tuple(c*en for c in s2l(col)), m("LESS_THAN", dist, r))
    res = vm("ADD", total, ambient)
    L.new(res, out.inputs[0])
    return g

def game_mat(name, color=(1, 1, 1), img=None, uv=(1, 1), em=(0, 0, 0), em_e=0.0, em_tex=0.0, refl=0.0,
             alpha=None, vcol=False, tint=(.28, .24, .26), nearest=False, **lk):
    mat = bpy.data.materials.get("PV_" + name) or bpy.data.materials.new("PV_" + name)
    mat.use_nodes = True; nt = mat.node_tree; nt.nodes.clear(); N, L = nt.nodes, nt.links
    out = N.new("ShaderNodeOutputMaterial"); e = N.new("ShaderNodeEmission")
    lg = N.new("ShaderNodeGroup"); lg.node_tree = light_group(tint, **lk)
    def vm(op, a, b=None, s=None):
        n = N.new("ShaderNodeVectorMath"); n.operation = op
        for i, v in enumerate((a, b)):
            if v is None: continue
            if hasattr(v, "node"): L.new(v, n.inputs[i])
            else: n.inputs[i].default_value = v
        if s is not None:
            if hasattr(s, "node"): L.new(s, n.inputs["Scale"])
            else: n.inputs["Scale"].default_value = s
        return n.outputs["Vector"]
    base = s2l(color); emis = tuple(c*em_e for c in s2l(em)); tx = None
    if img is not None:
        uvn = N.new("ShaderNodeUVMap"); t = N.new("ShaderNodeTexImage"); t.image = img
        sc = vm("MULTIPLY", uvn.outputs[0], (uv[0], uv[1], 1)); L.new(sc, t.inputs[0])
        tx = t.outputs["Color"]; base = vm("MULTIPLY", tx, base)
        if em_tex: emis = vm("MULTIPLY", tx, emis)
    if vcol:
        a = N.new("ShaderNodeVertexColor"); a.layer_name = "Color"; base = vm("MULTIPLY", a.outputs["Color"], base)
    col = vm("ADD", vm("MULTIPLY", base, lg.outputs[0]), emis)
    if refl > .01:
        f = N.new("ShaderNodeLayerWeight"); f.inputs["Blend"].default_value = .25
        mr = N.new("ShaderNodeMapRange"); mr.inputs["To Min"].default_value = .24*refl; mr.inputs["To Max"].default_value = .82*refl
        L.new(f.outputs["Facing"], mr.inputs["Value"])
        col = vm("ADD", col, vm("SCALE", s2l((.50, .60, .78)), s=mr.outputs[0]))
    L.new(col, e.inputs["Color"])
    if alpha is not None:
        tr = N.new("ShaderNodeBsdfTransparent"); mx = N.new("ShaderNodeMixShader"); mx.inputs[0].default_value = alpha
        L.new(tr.outputs[0], mx.inputs[1]); L.new(e.outputs[0], mx.inputs[2]); L.new(mx.outputs[0], out.inputs[0])
        if hasattr(mat, "surface_render_method"): mat.surface_render_method = "BLENDED"
    else:
        L.new(e.outputs[0], out.inputs[0])
    return mat

def v1_materials():
    I = to_image
    rib = I("pv_rib", tex_panel((.70, .80, .88), (.46, .58, .70), (.32, .44, .58)))
    lock = I("pv_lock", tex_lockers((.84, .90, .94), (.56, .68, .78), (.24, .88, 1.0)))
    pad = I("pv_pad", tex_padded((.15, .42, .60), (.08, .24, .36), (.28, .66, .86)))
    c1 = I("pv_c1", tex_carpet((.11, .42, .58), (.24, .72, .90))); c2 = I("pv_c2", tex_carpet((.20, .34, .48), (.18, .58, .76)))
    c3 = I("pv_c3", tex_carpet((.13, .30, .50), (.28, .82, .98)))
    wood = I("pv_wood", tex_wood((.52, .32, .18), (.32, .18, .09), (.68, .45, .27)))
    door = I("pv_door", tex_door((.22, .52, .72), (.12, .28, .42), (.32, .94, 1.0)))
    grate = I("pv_grate", tex_grid((.32, .42, .52), (.16, .24, .34)))
    la = I("pv_la", tex_lcars((1, .64, .18), (.32, .88, 1))); lc = I("pv_lc", tex_lcars((.24, .86, 1), (1, .64, .18)))
    lp = I("pv_lp", tex_lcars((.96, .38, .68), (.28, .88, 1)))
    W = (1, 1, 1); G = game_mat
    return {
        "TNG_Beige_Rib": G("Rib", W, rib), "TNG_Cream_Wall": G("Wall", W, lock), "TNG_Slate_Pad": G("Pad", W, pad, (2, 1)),
        "TNG_Carpet_Teal": G("CTeal", W, c1, (2, 2)), "TNG_Carpet_Tan": G("CTan", W, c2, (2, 2)), "TNG_Carpet_Crimson": G("CCrim", W, c3, (2, 2)),
        "TNG_Door_Amber": G("Door", W, door, em=(.16, .56, .72), em_e=.35, refl=.25), "TNG_Wood_Walnut": G("Wood", W, wood, (2, 2), refl=.32),
        "TNG_Console_Black": G("Black", (.05, .08, .13), refl=.48), "TNG_Metal_Dark": G("MDark", (.14, .22, .32), rib, (1.5, 1.5), refl=.38),
        "TNG_Chrome": G("Chrome", (.82, .90, .96), refl=.84), "TNG_Deck_Grate": G("Grate", (.42, .54, .66), grate, (1.5, 1.5)),
        "TNG_Bed_Cream": G("Bed", (.84, .93, .98), pad, (1.5, 1.5)), "TNG_Ceiling_Light": G("CeilL", (.92, .98, 1), em=(.82, .96, 1), em_e=1.48),
        "TNG_LCARS_Amber": G("LA", W, la, em=W, em_e=1.15, em_tex=1), "TNG_LCARS_Cyan": G("LC", W, lc, em=W, em_e=1.25, em_tex=1),
        "TNG_LCARS_Pink": G("LP", W, lp, em=W, em_e=1.15, em_tex=1), "TNG_Warp_Core_Glow": G("Core", (.28, .88, 1), em=(.28, .88, 1), em_e=2.1),
        "TNG_Glass": G("Glass", (.18, .64, .90), em=(.18, .64, .90), em_e=.3, alpha=.22)}

# ---- cameras: eye positions a player would really have (Blender space), yaw 0 = fore (+Y) ---------
VIEWS = {
    "d1_core": ((-2.2, 3.2, 1.52), (0, -2.4, 1.6)), "d1_fore": ((1.6, -0.9, 1.52), (-1.6, 5, 1.4)),
    "d2_airlock": ((-3.4, 1.2, 5.32), (5.2, -0.3, 5.2)), "d2_cargo": ((2.8, 1.0, 5.32), (-2.2, -1.8, 4.9)), "d2_trade": ((1.6, -1.0, 5.32), (-2.2, 3.2, 5.1)),
    "d3_bar": ((1.4, 2.6, 9.12), (-1.0, -3.4, 8.8)), "d3_lounge": ((-2.6, -0.9, 9.12), (2.6, 1.0, 8.7)),
    "d4_sick": ((-1.2, 2.0, 12.92), (-2.0, -3.0, 12.4)), "d4_cabin": ((0.6, 3.2, 12.92), (3.0, -2.0, 12.6)), "d4_desk": ((3.2, -0.2, 12.92), (1.2, 4, 12.5)),
    "d5_fore": ((0.0, -1.35, 16.72), (0, 4, 16.3)), "d5_aft": ((1.4, 2.6, 16.72), (-0.6, -3.5, 16.5)), "d5_side": ((-2.8, 1.9, 16.72), (2.6, -1.2, 16.3)),
    "d5_helm": ((1.9, 3.1, 16.72), (-.6, .6, 16.0)), "d4_bunk": ((.75, -1.2, 12.92), (3, -1.7, 12.6)), "d1_aft": ((4.2, -.4, 1.52), (-1, -5, 1.5)), "d3_galley": ((-.2, -3.45, 9.12), (-1, -5, 8.9)), "d2_suit": ((2.4, 1.4, 5.32), (5.4, 1.6, 5.2)),
    "lift": ((-1.6, 0.6, 9.12), (-5.6, 0, 9.0)), "shaft": ((-5.2, 0.1, 5.1), (-6.2, 0, 8.6)),
}

def setup_scene():
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = 854, 480, 100
    sc.view_settings.view_transform = "Standard"; sc.view_settings.look = "None"
    sc.render.image_settings.file_format = "PNG"
    try: sc.eevee.taa_render_samples = 8
    except Exception: pass
    sc.eevee.use_raytracing = False
    w = sc.world or bpy.data.worlds.new("W"); sc.world = w; w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND"); bg.inputs[0].default_value = (.002, .003, .008, 1)
    cam = bpy.data.objects.get("PV_Cam")
    if cam is None:
        cam = bpy.data.objects.new("PV_Cam", bpy.data.cameras.new("PV_Cam")); sc.collection.objects.link(cam)
    cam.data.sensor_fit = "VERTICAL"; cam.data.angle = math.radians(72); cam.data.clip_start = .1
    sc.camera = cam
    return cam

def add_space():
    """Stars and the planet the game puts outside, so windows read properly. (blender = x, -z, y)"""
    import random
    old = bpy.data.collections.get("PV_SPACE")
    if old: return
    c = bpy.data.collections.new("PV_SPACE"); bpy.context.scene.collection.children.link(c)
    def em(n, col):
        m = bpy.data.materials.new("PV_" + n); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
        o = nt.nodes.new("ShaderNodeOutputMaterial"); e = nt.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value = (*col, 1); nt.links.new(e.outputs[0], o.inputs[0]); return m
    ms = [em("star_a", (.8, .9, 1)), em("star_b", (1, .7, .35))]; r = random.Random(1701)
    for i in range(90):
        a = r.uniform(0, 2 * math.pi); d = r.uniform(150, 280); s = r.uniform(.35, .9)
        v = [(0, 0, s), (s, 0, 0), (0, s, 0), (-s, 0, 0), (0, -s, 0), (0, 0, -s)]; f = [(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 1), (5, 2, 1), (5, 3, 2), (5, 4, 3), (5, 1, 4)]
        me = bpy.data.meshes.new("star"); me.from_pydata(v, [], f); me.materials.append(ms[i % 4 == 0])
        o = bpy.data.objects.new("star", me); o.location = (math.cos(a) * d, math.sin(a) * d, r.uniform(-25, 95)); c.objects.link(o)
    import bmesh
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=12, radius=180); me = bpy.data.meshes.new("planet"); bm.to_mesh(me); bm.free()
    me.materials.append(game_mat("planet", (.16, .54, .82), em=(.10, .36, .64), em_e=.45)); o = bpy.data.objects.new("planet", me); o.location = (260, 420, 45); c.objects.link(o)


def render_views(outdir, names=None, prefix=""):
    import os
    from mathutils import Vector
    os.makedirs(outdir, exist_ok=True); cam = setup_scene(); out = []
    for n in (names or VIEWS):
        p, t = VIEWS[n]; cam.location = p
        cam.rotation_euler = (Vector(t) - Vector(p)).to_track_quat("-Z", "Y").to_euler()
        bpy.context.scene.render.filepath = os.path.join(outdir, prefix + n + ".png")
        bpy.ops.render.render(write_still=True); out.append(bpy.context.scene.render.filepath)
    return out


def v2_materials(texdir):
    """Materials the way the game would set them for the v2 interior (see install notes in the script change)."""
    import os
    G = game_mat; W = (1, 1, 1)
    def png(n):
        p = os.path.join(texdir, n + ".png")
        im = bpy.data.images.get(n)
        if im is not None:
            im.filepath = p
            im.reload()
        else:
            im = bpy.data.images.load(p); im.name = n
        return im
    I = to_image; pal, det, scr = png("ShipPalette"), png("ShipDetail"), png("ShipScreens")
    pad = I("pv2_pad", tex_padded((.24, .37, .46), (.14, .23, .30), (.34, .49, .59)))
    c1 = I("pv2_c1", tex_carpet((.17, .35, .43), (.20, .41, .50)))
    c3 = I("pv2_c3", tex_carpet((.42, .17, .22), (.48, .21, .27)))
    c2 = I("pv2_c2", tex_carpet((.45, .38, .33), (.51, .43, .38)))
    wood = I("pv_wood", tex_wood((.58, .33, .18), (.36, .18, .09), (.74, .48, .28)))
    grate = I("pv2_grate", tex_grid((.34, .36, .40), (.20, .22, .26)))
    return {
        "SI_Paint": G("2Paint", W, pal, vcol=True), "SI_Gloss": G("2Gloss", W, pal, vcol=True, refl=.30), "SI_Detail": G("2Det", W, det, vcol=True),
        "SI_Screen": G("2Scr", (.35, .35, .35), scr, em=W, em_e=1.05, em_tex=1), "TNG_Slate_Pad": G("2Pad", W, pad, (2, 1), vcol=True),
        "TNG_Carpet_Teal": G("2CT", W, c1, (2, 2), vcol=True), "TNG_Carpet_Tan": G("2CTan", W, c2, (2, 2), vcol=True), "TNG_Carpet_Crimson": G("2CC", W, c3, (2, 2), vcol=True),
        "TNG_Wood_Walnut": G("2Wood", W, wood, (2, 2), refl=.12, vcol=True), "TNG_Deck_Grate": G("2Grate", (.80, .86, .92), grate, (1.5, 1.5), vcol=True),
        "TNG_Warp_Core_Glow": G("2Core", (.28, .88, 1), em=(.28, .88, 1), em_e=1.6), "TNG_Glass": G("2Glass", (.18, .64, .90), em=(.18, .64, .90), em_e=.12, alpha=.10)}


def apply(mm, coll):
    miss = set()
    for o in bpy.data.collections[coll].objects:
        if o.type != "MESH": continue
        for s in o.material_slots:
            n = s.material.name.split(".")[0] if s.material else ""
            if n.startswith("PV_"): continue
            if n in mm: s.link = "OBJECT"; s.material = mm[n]
            else: miss.add(n)
    return miss


def walk_test(decks, coll="SHIP_V2", r=0.36):
    """Flood-fill each deck with the player's capsule against the collision meshes only, and report what can be reached."""
    import re
    from collections import deque
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree
    V, F = [], []
    for o in bpy.data.collections[coll].objects:
        if o.type == "MESH" and o.name.startswith("COL_"):
            k = len(V); V += [o.matrix_world @ v.co for v in o.data.vertices]; F += [tuple(i + k for i in p.vertices) for p in o.data.polygons]
    bvh = BVHTree.FromPolygons(V, F)
    def floor(x, y, z):
        h = bvh.ray_cast(Vector((x, y, z + .75)), Vector((0, 0, -1)), 1.2); return None if h[0] is None else h[0].z
    def free(x, y, z):
        return all((n := bvh.find_nearest(Vector((x, y, z + .02 + h)), r))[0] is None for h in (.46, .70, .92, 1.14, 1.30))
    spawn = {1: (-1.8, 1.2), 2: (2.8, 0), 3: (-1.2, -.2), 4: (-1.4, -.4), 5: (0, -1.35)}
    st = {1: [("eng_pool", 0, 1.35, 2.8)], 2: [("airlock", 4.8, 0, 2.8), ("trade", -1.8, 2.5, 2.8)], 3: [("bbs", 1.35, .4, 2.8)], 4: [("codex", 1.95, 1.85, 2.8)],
          5: [("helm", 0, 1.48, 3.0), ("aft", 0, -3.1, 2.6)]}
    res = {}
    for d, (z0, rx, ry, _) in decks.items():
        s = spawn[d]; fz = floor(*s, z0); ok = fz is not None and free(*s, fz)
        step = .1; seen = {}; q = deque([(round(s[0] / step), round(s[1] / step))]); seen[q[0]] = fz if fz is not None else z0
        while q:
            i, j = q.popleft(); z = seen[i, j]
            for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                k = (i + a, j + b)
                if k in seen or abs(k[0] * step) > 7 or abs(k[1] * step) > 7: continue
                f = floor(k[0] * step, k[1] * step, z)
                if f is None or abs(f - z) > .16 or not free(k[0] * step, k[1] * step, f): continue
                seen[k] = f; q.append(k)
        pts = [(i * step, j * step) for i, j in seen]
        near = {n: round(min(math.hypot(x - a, y - b) for x, y in pts), 2) for n, a, b, _ in st[d]}
        out = [p for p in pts if (abs(p[0]) > rx and not p[0] < 0) or abs(p[1]) > ry]
        res[d] = dict(spawn_free=ok, floor=fz, area=round(len(pts) * step * step, 1), prompts=near, reach_lift=any(x < -4.7 and abs(y) < .6 for x, y in pts), x=(round(min(p[0] for p in pts), 1), round(max(p[0] for p in pts), 1)), y=(round(min(p[1] for p in pts), 1), round(max(p[1] for p in pts), 1)), leaks=len(out))
    shaft = {}
    for x in (-6.0, -5.9, -5.8, -5.7, -5.6):
        z = .05; bad = []
        while z < 17.0:
            if not free(x, 0, z): bad.append(round(z, 1))
            z += .1
        shaft[x] = bad[:6]
    return res, shaft


def zfight(G, gap=0.0032, min_area=2e-4, ids=False):
    """Find pairs of visible faces from the builder's store that overlap in (nearly) the same plane.
    Returns rows sorted by overlap area: (area, gap, group, material A, material B, centre)."""
    from mathutils import Vector
    tris = []
    def nrm(vs, f):
        n = Vector((0, 0, 0)); a = vs[f[0]]
        for i in range(1, len(f) - 1): n += (vs[f[i]] - a).cross(vs[f[i + 1]] - a)
        return n
    for g in G:
        for pid, (mat, vs, faces, uvs, sm, sh) in enumerate(G[g]):
            for fi, f in enumerate(faces):
                n = nrm(vs, f); far = n.length / 2
                if n.length < 2e-4: continue
                n = n.normalized(); pts = [vs[i] for i in f]; c = sum(pts, Vector((0, 0, 0))) / len(pts)
                if max(abs((p - c).dot(n)) for p in pts) > .002: continue
                tris.append((g, mat, (g, pid), pts, n, n.dot(c), [min(p[k] for p in pts) for k in range(3)], [max(p[k] for p in pts) for k in range(3)], uvs[fi], (g, pid, fi), far))
    def key(n): return tuple(round(x, 2) for x in n)
    cells = {}
    for i, t in enumerate(tris):
        n = t[4]; s = 1
        for x in n:
            if abs(x) > .02: s = 1 if x > 0 else -1; break
        k = (tuple(round(x * s / .03) for x in n), round(t[5] * s / .02))
        for a in (-1, 0, 1): cells.setdefault((k[0], k[1] + a), []).append(i)
    def clip(poly, q, n):
        c = sum(q, Vector((0, 0, 0))) / len(q)
        for i in range(len(q)):
            a, b = q[i], q[(i + 1) % len(q)]; e = n.cross(b - a)
            if e.length < 1e-7: continue
            if e.dot(c - a) < 0: e = -e
            out = []
            for j in range(len(poly)):
                p, r = poly[j], poly[(j + 1) % len(poly)]; dp, dr = e.dot(p - a), e.dot(r - a)
                if dp >= 0: out.append(p)
                if dp * dr < 0: out.append(p + (r - p) * (dp / (dp - dr)))
            poly = out
            if len(poly) < 3: return []
        return poly
    seen, rows = set(), []
    for lst in cells.values():
        for ii, i in enumerate(lst):
            A = tris[i]
            for j in lst[ii + 1:]:
                B = tris[j]
                if A[2] == B[2] or (min(i, j), max(i, j)) in seen: continue
                if any(A[6][k] > B[7][k] + .004 or B[6][k] > A[7][k] + .004 for k in range(3)): continue
                seen.add((min(i, j), max(i, j)))
                if abs(A[4].dot(B[4])) < .9998: continue
                c = sum(B[3], Vector((0, 0, 0))) / len(B[3]); d = abs(A[4].dot(c) - A[5])
                if d > gap: continue
                if A[1] in ("SI_Paint", "SI_Gloss") and A[1] == B[1] and A[8][0] == B[8][0]: same = True
                else: same = False
                p = clip([q - A[4] * (A[4].dot(q) - A[5]) for q in B[3]], A[3], A[4])
                if not p: continue
                ar = nrm(p, list(range(len(p)))).length / 2
                if ar > min_area and ids:
                    sd = A[4].dot(c) - A[5]; rows.append((A[9], B[9], A[10], B[10], A[4].dot(B[4]) > 0, sd))
                elif ar > min_area: rows.append((round(ar, 4), round(d, 4), A[0] if A[0] == B[0] else A[0] + "/" + B[0], A[1], B[1], tuple(round(x, 2) for x in sum(p, Vector((0, 0, 0))) / len(p)), same, A[4].dot(B[4]) > 0, A[2], B[2], tuple(round(x, 2) for x in A[4]), tuple(sum(p, Vector((0, 0, 0))) / len(p))))
    return rows if ids else sorted(rows, reverse=True)


def exposed(G, rows):
    """Keep only overlaps a player could see: drop the ones buried inside a solid or squeezed between two surfaces."""
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree
    V, F = [], []
    for g in G:
        for mat, vs, faces, *_ in G[g]:
            k = len(V); V += vs; F += [tuple(i + k for i in f) for f in faces]
    bvh = BVHTree.FromPolygons(V, F); keep = []
    for r in rows:
        n = Vector(r[10]).normalized(); t = n.orthogonal().normalized(); b = n.cross(t); ok = False
        for sgn in ((1,) if r[7] else (1, -1)):
            open_ = 0
            for i in range(14):
                a = i * 2.4; u = (i + .5) / 14 * .8; d = (n * sgn) * math.sqrt(1 - u * u) + (t * math.cos(a) + b * math.sin(a)) * u
                h = bvh.ray_cast(Vector(r[11]) + n * sgn * .006, d, 12)
                if h[0] is not None and h[1].dot(d) < 0 and h[3] > .05: open_ += 1
            if open_ >= 4: ok = True
        if ok: keep.append(r)
    return keep
