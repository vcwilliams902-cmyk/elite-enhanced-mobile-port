"""Hero cockpit shells for 2kSpace: shuttle / freighter / corvette (PS2 / Dreamcast / Freelancer-era finish).

Headless:
  blender -b --factory-startup --python tools/build_cockpits_blender.py -- [--no-render] [--only shuttle]

Outputs
  assets/models/cockpits/cockpit_shuttle.glb     tight courier bubble canopy, matte slate + teal trim
  assets/models/cockpits/cockpit_freighter.glb   wide Lakon-style greenhouse, dark steel + amber trim
  assets/models/cockpits/cockpit_corvette.glb    command bridge brow, twin overhead ribs, gold trim
  tools/_review/cockpits/<preset>_pilot_eye.png      76 deg FOV from the pilot eye
  tools/_review/cockpits/<preset>_three_quarter.png  3/4 interior review

Coordinate rule
  Geometry is authored in *Godot space* (the space CockpitRig reads): -Z forward, +Y up, +X right, origin = pilot eye.
  The helper G() converts Godot space to Blender space (Blender forward is +Y), so the glTF exporter (Y-up)
  writes exactly the Godot coordinates back out. Sockets and pivots are authored the same way.

Node names bound by scripts/ship/cockpit_rig.gd: RadarSocket, NavSocket, ShipSocket, ThrottlePivot, StickPivot,
Annunciator_dock / _fa / _gear / _boost / _sc.

The glass pane is deliberately NOT modelled: CockpitRig mounts its own CanopyGlass shader.
"""
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT_DIR = os.path.join(ROOT, "assets", "models", "cockpits")
REVIEW_DIR = os.path.join(ROOT, "tools", "_review", "cockpits")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
DO_RENDER = "--no-render" not in ARGS
ONLY = ARGS[ARGS.index("--only") + 1] if "--only" in ARGS else None

# Godot space -> Blender space. Godot (x, y, z) becomes Blender (x, -z, y).
MAP = Matrix(((1.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)))
MAP4 = MAP.to_4x4()


def G(x, y, z):
    return Vector((x, -z, y))


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


# --------------------------------------------------------------------------- presets
PRESETS = {
    "shuttle": dict(
        body="#1A1E26", accent="#2EC4B6", strut="#1A1E26", seat="#262A33",
        w_bot=1.04, w_top=0.88, y_top=0.68, r=0.036,
        wing_top=-0.152, wing_bot=-0.62, sock_y=-0.14,
        braces=False, ribs=False, handles=False, strut_metal=0.58, strut_rough=0.44,
    ),
    "freighter": dict(
        body="#23272E", accent="#F5A623", strut="#2A2E35", seat="#2A2D33",
        w_bot=1.24, w_top=1.12, y_top=0.72, r=0.044,
        wing_top=-0.152, wing_bot=-0.64, sock_y=-0.14,
        braces=True, ribs=False, handles=True, strut_metal=0.78, strut_rough=0.5,
    ),
    "corvette": dict(
        body="#1C2028", accent="#FFB338", strut="#20242C", seat="#2B2E36",
        w_bot=1.16, w_top=1.02, y_top=0.76, r=0.040,
        wing_top=-0.152, wing_bot=-0.74, sock_y=-0.14,
        braces=False, ribs=True, handles=False, strut_metal=0.7, strut_rough=0.46,
    ),
}

ANNUNCIATORS = ["dock", "fa", "gear", "boost", "sc"]


# --------------------------------------------------------------------------- scene reset
def reset_scene():
    for coll in (bpy.data.objects, bpy.data.meshes, bpy.data.materials, bpy.data.images,
                 bpy.data.cameras, bpy.data.lights, bpy.data.collections):
        for block in list(coll):
            if block.name in ("Scene",):
                continue
            try:
                coll.remove(block)
            except Exception:
                pass
    scene = bpy.context.scene
    for c in list(scene.collection.children):
        scene.collection.children.unlink(c)


# --------------------------------------------------------------------------- bmesh primitives
def _new_edges(bm, before):
    return [e for e in bm.edges if e not in before]


def _new_faces(bm, before):
    return [f for f in bm.faces if f not in before]


def bevel_new(bm, before_e, w):
    edges = _new_edges(bm, before_e)
    if edges and w > 0:
        bmesh.ops.bevel(bm, geom=edges, offset=w, segments=2, affect="EDGES")


def box(bm, c, size, bevel=0.008):
    """Beveled box. c and size are in Godot space."""
    sx, sy, sz = size
    before_e, before_f = set(bm.edges), set(bm.faces)
    bmesh.ops.create_cube(bm, size=1.0,
                          matrix=Matrix.Translation(G(*c)) @ Matrix.Diagonal(Vector((sx, sz, sy, 1.0))))
    bevel_new(bm, before_e, bevel)
    bmesh.ops.recalc_face_normals(bm, faces=_new_faces(bm, before_f))


def prism(bm, profile, x0, x1, bevel=0.010):
    """Closed prism: a 2D (y, z) Godot-space profile extruded along X from x0 to x1."""
    before_e, before_f = set(bm.edges), set(bm.faces)
    v0 = [bm.verts.new(G(x0, y, z)) for y, z in profile]
    v1 = [bm.verts.new(G(x1, y, z)) for y, z in profile]
    n = len(profile)
    bm.faces.new(v0)
    bm.faces.new(list(reversed(v1)))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((v0[i], v0[j], v1[j], v1[i]))
    bevel_new(bm, before_e, bevel)
    bmesh.ops.recalc_face_normals(bm, faces=_new_faces(bm, before_f))


def cyl(bm, a, b, r, sides=8, caps=True):
    pa, pb = G(*a), G(*b)
    d = pb - pa
    length = d.length
    if length < 1e-6:
        return
    rot = Vector((0.0, 0.0, 1.0)).rotation_difference(d.normalized()).to_matrix().to_4x4()
    mat = Matrix.Translation((pa + pb) * 0.5) @ rot
    before_f = set(bm.faces)
    bmesh.ops.create_cone(bm, cap_ends=caps, cap_tris=False, segments=sides,
                          radius1=r, radius2=r, depth=length, matrix=mat)
    bmesh.ops.recalc_face_normals(bm, faces=_new_faces(bm, before_f))


_SPHERES_SEEN = set()


def sphere(bm, c, r, seg=8, rings=5):
    # identical spheres at a shared joint produce coincident faces (z-fighting): emit each one once per part
    key = (id(bm), round(c[0], 4), round(c[1], 4), round(c[2], 4), round(r, 4), seg, rings)
    if key in _SPHERES_SEEN:
        return
    _SPHERES_SEEN.add(key)
    before_f = set(bm.faces)
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=rings, radius=r,
                              matrix=Matrix.Translation(G(*c)))
    bmesh.ops.recalc_face_normals(bm, faces=_new_faces(bm, before_f))


def tube(bm, pts, r, sides=8, closed=False):
    seq = list(pts) + ([pts[0]] if closed else [])
    inset = 0.6 * r  # pull segment ends inside their joint sphere so neighbouring tubes never share side facets
    for a, b in zip(seq, seq[1:]):
        va, vb = Vector(a), Vector(b)
        d = vb - va
        if d.length > 3 * inset:
            dn = d.normalized()
            va, vb = va + dn * inset, vb - dn * inset
        cyl(bm, tuple(va), tuple(vb), r, sides, caps=False)
    for p in pts:
        sphere(bm, p, r * 1.05, seg=sides, rings=4)


# --------------------------------------------------------------------------- materials
def make_principled(name, hex_col, rough, metal=0.0, albedo=None, orm=None, emit_hex=None, emit_strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    rgb = [srgb_to_linear(c) for c in hex_rgb(hex_col)]
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if emit_hex:
        e = [srgb_to_linear(c) for c in hex_rgb(emit_hex)]
        bsdf.inputs["Emission Color"].default_value = (*e, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_strength
    if albedo is not None:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = albedo
        nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    if orm is not None:
        t2 = nt.nodes.new("ShaderNodeTexImage")
        t2.image = orm
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(t2.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    return m


def pnoise(rng, n, cells):
    """Periodic value noise, n x n, in [0, 1]. Tiles seamlessly."""
    g = rng.random((cells, cells))
    x = np.arange(n) * cells / n
    i0 = np.floor(x).astype(int)
    f = x - i0
    f = f * f * (3 - 2 * f)
    i1 = (i0 + 1) % cells
    i0 %= cells
    a = g[:, i0] * (1 - f) + g[:, i1] * f
    return a[i0, :] * (1 - f)[:, None] + a[i1, :] * f[:, None]


def panel_textures(tag, body_hex, seed, n=1024, period=256):
    """Procedural PBR trim/panel-wear set: albedo (sRGB) and ORM (R=AO, G=roughness, B=metal, Non-Color)."""
    rng = np.random.default_rng(seed)
    base = np.array(hex_rgb(body_hex), dtype=np.float32)
    n_blot = pnoise(rng, n, 6)
    n_grain = pnoise(rng, n, 64)
    n_wear = pnoise(rng, n, 16)
    yy, xx = np.mgrid[0:n, 0:n]
    seam = ((xx % period) < 2) | ((yy % period) < 2)
    edge = ((xx % period) < 9) | ((yy % period) < 9)
    wear = np.clip((n_wear - 0.64) * 5.0, 0.0, 1.0)
    wear = np.clip(wear + 0.7 * edge * n_wear * 0.5, 0.0, 1.0).astype(np.float32)

    rgb = base[None, None, :] * (0.84 + 0.18 * n_blot[..., None]) * (0.93 + 0.12 * n_grain[..., None])
    metal_grey = np.array([0.46, 0.48, 0.52], dtype=np.float32)
    rgb = rgb * (1 - wear[..., None]) + metal_grey * wear[..., None] * 0.85
    rgb[seam] *= 0.42

    rough = 0.70 + 0.16 * (n_grain - 0.5)
    rough = rough * (1 - wear) + 0.46 * wear
    rough[seam] = 0.92
    metal = 0.05 + 0.45 * wear
    ao = np.ones_like(rough)
    ao[seam] = 0.55

    alb = np.ones((n, n, 4), dtype=np.float32)
    alb[..., :3] = np.clip(rgb, 0, 1)
    orm = np.ones((n, n, 4), dtype=np.float32)
    orm[..., 0] = ao
    orm[..., 1] = np.clip(rough, 0, 1)
    orm[..., 2] = np.clip(metal, 0, 1)

    img_a = bpy.data.images.new(f"{tag}_albedo", n, n, alpha=True)
    img_a.pixels.foreach_set(alb.ravel())
    img_a.colorspace_settings.name = "sRGB"
    img_a.pack()
    img_o = bpy.data.images.new(f"{tag}_orm", n, n, alpha=True)
    img_o.pixels.foreach_set(orm.ravel())
    img_o.colorspace_settings.name = "Non-Color"
    img_o.pack()
    return img_a, img_o


# --------------------------------------------------------------------------- build one cockpit
class Shell:
    """Accumulates static geometry into one bmesh per material."""

    def __init__(self):
        self.bms = {}

    def bm(self, key):
        if key not in self.bms:
            self.bms[key] = bmesh.new()
        return self.bms[key]


def project_uvs(bm, scale=1.4):
    layer = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for loop in f.loops:
            co = loop.vert.co
            if ax == 0:
                uv = (co.y, co.z)
            elif ax == 1:
                uv = (co.x, co.z)
            else:
                uv = (co.x, co.y)
            loop[layer].uv = (uv[0] * scale, uv[1] * scale)


def finish_mesh_obj(bm, name, mat, coll):
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-5)
    project_uvs(bm)
    tri_count = len(bm.calc_loop_triangles())
    open_edges = sum(1 for e in bm.edges if len(e.link_faces) == 1)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    coll.objects.link(obj)
    return obj, tri_count, open_edges


def build_cockpit(preset_name, cfg):
    scene = bpy.context.scene
    coll = bpy.data.collections.new(f"Cockpit_{preset_name}")
    scene.collection.children.link(coll)

    albedo, orm = panel_textures(f"tex_{preset_name}_body", cfg["body"], seed=len(preset_name) * 17 + 3)
    mats = {
        "body": make_principled(f"M_{preset_name}_Body", cfg["body"], 0.74, 0.12, albedo=albedo, orm=orm),
        "strut": make_principled(f"M_{preset_name}_Strut", cfg["strut"], cfg["strut_rough"], cfg["strut_metal"]),
        "trim": make_principled(f"M_{preset_name}_Trim", cfg["accent"], 0.38, 0.35),
        "dark": make_principled(f"M_{preset_name}_Dark", "#0C0E12", 0.86, 0.05),
        "seat": make_principled(f"M_{preset_name}_Seat", cfg["seat"], 0.95, 0.0),
        "grip": make_principled(f"M_{preset_name}_Grip", "#16181E", 0.80, 0.10),
        "led": make_principled(f"M_{preset_name}_LED", "#2A2F39", 0.30, 0.0,
                               emit_hex=cfg["accent"], emit_strength=0.4),
    }
    shell = Shell()
    wt, wb = cfg["wing_top"], cfg["wing_bot"]
    r = cfg["r"]
    zf, zb = -1.24, -1.16  # front frame z, brow z (Godot)

    # ---- 1. canopy frame: brow arc, A-pillars, rear rails, preset extras
    brow = [(-cfg["w_top"], cfg["y_top"] - 0.04, zb), (-cfg["w_top"] * 0.44, cfg["y_top"] + 0.05, zb - 0.05),
            (cfg["w_top"] * 0.44, cfg["y_top"] + 0.05, zb - 0.05), (cfg["w_top"], cfg["y_top"] - 0.04, zb)]
    tube(shell.bm("strut"), brow, r)
    # brow accent: thin trim line tucked under the arch
    under = [(x, y - 0.045, z + 0.01) for x, y, z in brow]
    tube(shell.bm("trim"), under[1:3], 0.007, sides=6)

    for side in (-1.0, 1.0):
        p_dash = (side * cfg["w_bot"], -0.36, zf + 0.04)
        p_mid = (side * (cfg["w_bot"] + 0.04), 0.22, zf)
        p_top = (side * cfg["w_top"], cfg["y_top"] - 0.04, zb)
        p_rear = (side * (cfg["w_top"] + 0.06), cfg["y_top"] + 0.02, -0.18)
        p_low = (side * (cfg["w_bot"] + 0.14), -0.36, -0.25)
        tube(shell.bm("strut"), [p_dash, p_mid, p_top, p_rear], r)
        tube(shell.bm("strut"), [p_dash, p_low], r * 0.9)
        if cfg["braces"]:
            # freighter: angled corner braces bracing the A-pillar into the brow
            brace = (side * (cfg["w_top"] * 0.62), cfg["y_top"] + 0.03, zb - 0.03)
            tube(shell.bm("strut"), [p_mid, brace], r * 0.65)
            gusset = (side * 0.92, wt + 0.02, -1.02)
            tube(shell.bm("strut"), [p_mid, gusset], r * 0.7)
        if cfg["ribs"]:
            # corvette: twin overhead ribs running back over the crew
            rib_f = (side * (cfg["w_top"] * 0.44), cfg["y_top"] + 0.05, zb - 0.05)
            rib_b = (side * (cfg["w_top"] * 0.46), cfg["y_top"] + 0.09, -0.20)
            tube(shell.bm("strut"), [rib_f, rib_b], r * 0.7)
            # dark bolt heads on the rib root
            sphere(shell.bm("dark"), rib_f, 0.014, seg=6, rings=3)
        # bolt heads at the pillar root
        sphere(shell.bm("dark"), p_dash, 0.013, seg=6, rings=3)

    # overhead brow rivets (dark), sparse so they read as hardware not noise
    for x in (-0.6, -0.2, 0.2, 0.6):
        sphere(shell.bm("dark"), (x * cfg["w_top"] / 0.9, cfg["y_top"] + 0.03, zb - 0.02), 0.011, seg=6, rings=3)

    # ---- 2. glare shield (body material), with sloped top and a recessed radar bowl
    shield = [(-0.40, zf + 0.04), (-0.36, zb + 0.10), (-0.34, -0.84), (-0.36, -0.80),
              (-0.62, -0.80), (-0.66, -1.00), (-0.66, zf + 0.04)]
    prism(shell.bm("body"), shield, -0.66, 0.66, bevel=0.012)
    # radar bowl: accent bezel ring at the socket plus a dark dish inside
    ring_pts = [(0.20 * math.cos(t) + 0.0, -0.345, -0.92 + 0.20 * math.sin(t))
                for t in np.linspace(0, 2 * math.pi, 24, endpoint=False)]
    tube(shell.bm("trim"), ring_pts, 0.011, sides=6, closed=True)
    cyl(shell.bm("dark"), (0.0, -0.385, -0.92), (0.0, -0.338, -0.92), 0.178, sides=20)
    # annunciator brow lip: a thin raised strip the LEDs tuck into
    # (the LED caps stand proud of the shield lip; no separate trim strip, so their faces never coincide)

    # ---- 3. side consoles (wings) with switch banks, projector bases and a conduit
    for side in (-1.0, 1.0):
        wing = [(wb, -1.02), (wt - 0.02, -1.02), (wt, -0.96), (wt, -0.70), (wt - 0.04, -0.64), (wb, -0.64)]
        prism(shell.bm("body"), wing, side * 0.54, side * 1.18, bevel=0.006)
        # switch toggles: each rises from inside the console top (embedded), so no flush faces to z-fight
        for z in (-0.92, -0.84, -0.76):
            for k in range(4):
                tx = side * (0.70 + k * 0.08)
                cyl(shell.bm("trim"), (tx, wt - 0.012, z), (tx, wt + 0.030, z), 0.009, sides=6)
        # nav / ship projector base: top surface lands exactly on its socket height
        sock_y = cfg["sock_y"]
        cyl(shell.bm("dark"), (side * 0.74, sock_y - 0.03, -0.82), (side * 0.74, sock_y, -0.82), 0.072, sides=14)
        cyl(shell.bm("trim"), (side * 0.74, sock_y - 0.02, -0.82), (side * 0.74, sock_y - 0.005, -0.82), 0.080, sides=14)
        # cable conduit under the console lip
        tube(shell.bm("strut"), [(side * 0.56, wb + 0.04, -0.72), (side * 1.12, wb + 0.04, -0.72),
                                 (side * 1.12, wb + 0.04, -0.90)], 0.011, sides=6)

    # ---- 4. armrests (body material) with dark quadrant plates for the HOTAS pivots
    for side in (-1.0, 1.0):
        box(shell.bm("body"), (side * 0.62, -0.62, -0.62), (0.42, 0.22, 0.42), bevel=0.012)
        box(shell.bm("dark"), (side * 0.56, -0.50, -0.60), (0.14, 0.04, 0.18), bevel=0.004)
        # seat bolsters and head-rest framing behind the eye
        box(shell.bm("seat"), (side * 0.46, -0.24, 0.20), (0.14, 0.44, 0.28), bevel=0.02)

    # ---- 5. rear bulkhead framing behind the pilot (freelook) + seat back
    box(shell.bm("body"), (0.0, 0.16, 0.42), (2.24, 1.30, 0.08), bevel=0.012)
    box(shell.bm("trim"), (0.0, 0.84, 0.40), (1.56, 0.04, 0.05), bevel=0.006)
    box(shell.bm("seat"), (0.0, -0.22, 0.18), (0.56, 0.52, 0.10), bevel=0.02)

    # ---- 6. freighter grab handles and rear hand-rails
    if cfg["handles"]:
        for side in (-1.0, 1.0):
            tube(shell.bm("trim"),
                 [(side * 1.00, -0.02, -0.42), (side * 1.04, 0.08, -0.60), (side * 1.00, -0.02, -0.78)],
                 0.014, sides=6)
            sphere(shell.bm("dark"), (side * 1.00, -0.02, -0.42), 0.02, seg=6, rings=3)
            sphere(shell.bm("dark"), (side * 1.00, -0.02, -0.78), 0.02, seg=6, rings=3)

    # ---- 7. annunciator LED caps (5) tucked into the glare-shield lip. Built as separate objects below.
    static_objs = []
    for mat_key in ("body", "strut", "trim", "dark", "seat"):
        static_objs.append(finish_mesh_obj(shell.bm(mat_key), f"Cockpit_{preset_name}_{mat_key}", mats[mat_key], coll))

    total_tris = sum(o[1] for o in static_objs)
    open_total = sum(o[2] for o in static_objs)

    # ---- 8. annunciator LEDs: one object each, names bound by CockpitRig
    led_x = {"dock": -0.46, "fa": -0.23, "gear": 0.0, "boost": 0.23, "sc": 0.46}
    for key in ANNUNCIATORS:
        led_bm = bmesh.new()
        cx = led_x[key]
        cyl(led_bm, (cx, -0.380, -1.200), (cx, -0.380, -1.224), 0.017, sides=10)
        sphere(led_bm, (cx, -0.380, -1.224), 0.009, seg=6, rings=3)
        obj, tris, opn = finish_mesh_obj(led_bm, f"Annunciator_{key}", mats["led"], coll)
        total_tris += tris
        obj.location = (0, 0, 0)

    # ---- 9. throttle and stick: pivot empties at the mechanical hinge, grips parented underneath
    pivots = {}
    for name, pos, build_grip in (
        ("ThrottlePivot", (-0.56, -0.51, -0.60), "throttle"),
        ("StickPivot", (0.56, -0.51, -0.60), "stick"),
    ):
        pv = bpy.data.objects.new(name, None)
        pv.empty_display_type = "PLAIN_AXES"
        pv.empty_display_size = 0.05
        pv.location = G(*pos)
        coll.objects.link(pv)
        gbm = bmesh.new()
        if build_grip == "throttle":
            cyl(gbm, (0, 0, 0), (0, 0.08, 0), 0.020, sides=10)
            sphere(gbm, (0, 0.10, -0.01), 0.019, seg=8, rings=4)
            sphere(gbm, (0, 0.13, -0.02), 0.030, seg=10, rings=5)
            box(gbm, (0, 0.05, 0.0), (0.05, 0.02, 0.05), bevel=0.004)
            gobj, t, _ = finish_mesh_obj(gbm, "ThrottleGrip", mats["grip"], coll)
        else:
            cyl(gbm, (0, 0, 0), (0, 0.13, 0), 0.018, sides=10)
            sphere(gbm, (0, 0.15, 0.0), 0.040, seg=10, rings=5)
            box(gbm, (0, 0.11, -0.03), (0.03, 0.03, 0.02), bevel=0.003)  # trigger block
            cyl(gbm, (0, 0.14, 0.0), (0, 0.15, 0.0), 0.042, sides=10)
            gobj, t, _ = finish_mesh_obj(gbm, "StickGrip", mats["grip"], coll)
        gobj.parent = pv
        gobj.matrix_parent_inverse = Matrix.Identity(4)
        gobj.location = (0, 0, 0)
        total_tris += t
        pivots[name] = pv

    # ---- 10. sockets: exact transforms the rig mounts holo panels on
    sockets = {
        "RadarSocket": ((0.0, -0.32, -0.90), (0.30, 0.0)),
        "NavSocket": ((-0.74, -0.14, -0.82), (0.12, 0.52)),
        "ShipSocket": ((0.74, -0.14, -0.82), (0.12, -0.52)),
    }
    for name, (pos, (rx, ry)) in sockets.items():
        e = bpy.data.objects.new(name, None)
        e.empty_display_type = "PLAIN_AXES"
        e.empty_display_size = 0.06
        # Godot Basis.from_euler uses YXZ order (Ry * Rx for pitch/yaw), converted into Blender space
        rg = Matrix.Rotation(ry, 4, "Y") @ Matrix.Rotation(rx, 4, "X")
        rb = (MAP4 @ rg @ MAP4.inverted()).to_quaternion()
        e.location = G(*pos)
        e.rotation_mode = "QUATERNION"
        e.rotation_quaternion = rb
        coll.objects.link(e)

    # Pivots and sockets were named via bpy.data; make sure no suffix was added
    for o in coll.objects:
        if o.name.endswith(tuple(f".{i:03d}" for i in range(1, 10))):
            raise RuntimeError(f"duplicate object name {o.name}")

    return coll, total_tris, open_total, mats


# --------------------------------------------------------------------------- export and render
def export_glb(preset_name, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in bpy.context.scene.objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_cameras=False,
        export_lights=False,
    )
    # the exporter also writes loose copies of the packed textures next to the GLB; the GLB is self-contained
    folder, base = os.path.split(path)
    stem = os.path.splitext(base)[0]
    for f in os.listdir(folder):
        if f.startswith(stem + "_tex_") and f.endswith((".png", ".png.import")):
            os.remove(os.path.join(folder, f))


def setup_lights():
    """Review lighting, added once per preset build (after export, so it never ends up in the GLB)."""
    scene = bpy.context.scene
    world = bpy.data.worlds.new("RenderWorld")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.025, 0.035, 0.05, 1.0)
    bg.inputs["Strength"].default_value = 1.0
    scene.world = world

    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy = 3.0
    so = bpy.data.objects.new("Sun", sun)
    so.rotation_euler = (math.radians(50), 0.0, math.radians(25))
    scene.collection.objects.link(so)

    # interior fill: small point light above and in front of the pilot, like the console bounce
    pl = bpy.data.lights.new("FillCabin", "POINT")
    pl.energy = 220.0
    pl.shadow_soft_size = 0.4
    po = bpy.data.objects.new("FillCabin", pl)
    po.location = G(0.0, 0.55, -0.5)
    scene.collection.objects.link(po)


def make_camera(name, lens_mm, loc_g, target_g=None, euler=None):
    cam_data = bpy.data.cameras.new(name)
    cam_data.lens = lens_mm
    cam_data.sensor_width = 36.0
    cam_data.sensor_fit = "HORIZONTAL"
    cam = bpy.data.objects.new(name, cam_data)
    cam.location = G(*loc_g)
    if euler is not None:
        cam.rotation_mode = "XYZ"
        cam.rotation_euler = euler
    else:
        direction = (G(*target_g) - cam.location).normalized()
        cam.rotation_mode = "QUATERNION"
        cam.rotation_quaternion = direction.to_track_quat("-Z", "Y")
    bpy.context.scene.collection.objects.link(cam)
    return cam


def render_view(cam, path):
    scene = bpy.context.scene
    scene.camera = cam
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def setup_render_engine():
    scene = bpy.context.scene
    try:
        scene.render.engine = "CYCLES"
        scene.cycles.device = "CPU"
        scene.cycles.samples = 48
        scene.cycles.use_denoising = True
    except (TypeError, AttributeError):
        scene.render.engine = "BLENDER_EEVEE"


# --------------------------------------------------------------------------- main
def main():
    reset_scene()
    presets = [ONLY] if ONLY else list(PRESETS.keys())
    report = {}
    for preset_name in presets:
        cfg = PRESETS[preset_name]
        reset_scene()
        coll, tris, open_edges, _ = build_cockpit(preset_name, cfg)
        print(f"[{preset_name}] static+LED+grip triangles: {tris}  open (boundary) edges: {open_edges}")
        report[preset_name] = (tris, open_edges)

        glb_path = os.path.join(OUT_DIR, f"cockpit_{preset_name}.glb")
        export_glb(preset_name, glb_path)
        print(f"[{preset_name}] exported {glb_path}")

        if DO_RENDER:
            setup_render_engine()
            setup_lights()
            os.makedirs(REVIEW_DIR, exist_ok=True)
            # pilot eye: camera at origin, 76 deg horizontal FOV -> focal = 18 / tan(38 deg)
            lens = 18.0 / math.tan(math.radians(38.0))
            # Blender camera looks down -Z; Rx(+90) turns that into +Y, which is Godot -Z (forward), with up = +Z
            cam_eye = make_camera("PilotEyeCam", lens, (0, 0, 0), euler=(math.radians(90.0), 0.0, 0.0))
            render_view(cam_eye, os.path.join(REVIEW_DIR, f"{preset_name}_pilot_eye.png"))
            cam_34 = make_camera("ThreeQuarterCam", 28.0, (-0.92, 0.46, 0.22), target_g=(0.20, -0.30, -1.00))
            render_view(cam_34, os.path.join(REVIEW_DIR, f"{preset_name}_three_quarter.png"))
            print(f"[{preset_name}] rendered review sheets to {REVIEW_DIR}")
    for k, (t, o) in report.items():
        print(f"SUMMARY {k}: tris={t} open_edges={o}")


if __name__ == "__main__":
    main()
