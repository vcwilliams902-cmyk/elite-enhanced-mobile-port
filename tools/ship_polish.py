"""
Ship polish pass (PS2 / Dreamcast finish) shared by every ship generator.

What it changes, without touching silhouettes:
  - Hull texture: a few large, calm plates (BSP split, longitudinal bias) with soft baked
    edge shading, thin seams and sparse hatch / rivet / vent details, instead of the even
    graph-paper grid. Dark-metal parts get their own graphite plate + louvre texture.
  - Box UVs at a larger scale so plates read at ship size.
  - finish_obj: one-segment chamfer on hard edges + weighted normals, so edges catch light
    the way the reference models do, at a small triangle cost.
  - Emissives toned down so ring coils and drive glows stop blowing out to white.
  - add_nozzle(): recessed engine nozzle (dark lip, dimmer glow set back inside).

Use: import ship_polish; ship_polish.install(v3) before building. install() swaps the
helpers inside build_hero_ship_v3_blender, so every builder that imports it picks this up.
"""

import math
import os

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

PROJECT_DIR = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
TEX_DIR = os.environ.get("SHIP_POLISH_TEX_DIR", os.path.join(PROJECT_DIR, "assets/models/ships"))
TEX = {
    "hull_albedo": "hull_plate.png",
    "hull_rough": "hull_plate_rough.png",
    "hull_normal": "hull_plate_normal.png",
    "dark_albedo": "dark_plate.png",
    "dark_rough": "dark_plate_rough.png",
    "dark_normal": "dark_plate_normal.png",
}

UV_SCALE = 0.045          # one texture tile ~22 m: plates read at ship scale
CHAMFER_ANGLE = 50.0      # edges sharper than this get a one-segment chamfer
CHAMFER_WIDTH = 0.07      # metres
CHAMFER_MIN_FACE = 0.6    # m^2: only big panels get chamfers (keeps small parts cheap)
EMIT_CAP = {"HS_Alcubierre_Cyan": 2.2, "HS_Drive_Glow": 2.6, "HS_Headlight_White": 2.4}


def tex_path(key: str) -> str:
    return os.path.join(TEX_DIR, TEX[key])


# ---------------------------------------------------------------------------
# Textures
# ---------------------------------------------------------------------------

def _bsp_plates(rng, x0, y0, x1, y1, out, depth=0):
    w, h = x1 - x0, y1 - y0
    can_v = h > 300   # split across the long (nose) axis
    can_u = w > 220
    if depth > 6 or not (can_u or can_v) or (depth >= 2 and rng.random() < 0.22):
        out.append((x0, y0, x1, y1))
        return
    # Prefer splitting so plates stay long along v (longitudinal)
    split_v = can_v and (not can_u or h > w * 1.6 or rng.random() < 0.45)
    if split_v:
        cut = int(y0 + h * rng.uniform(0.35, 0.65))
        _bsp_plates(rng, x0, y0, x1, cut, out, depth + 1)
        _bsp_plates(rng, x0, cut, x1, y1, out, depth + 1)
    else:
        cut = int(x0 + w * rng.uniform(0.38, 0.62))
        _bsp_plates(rng, x0, y0, cut, y1, out, depth + 1)
        _bsp_plates(rng, cut, y0, x1, y1, out, depth + 1)


def _edge_falloff(h, w, px):
    """0 at plate edge -> 1 inside, over px pixels (soft baked-AO edge)."""
    yy = np.minimum(np.arange(h), np.arange(h)[::-1])[:, None]
    xx = np.minimum(np.arange(w), np.arange(w)[::-1])[None, :]
    d = np.minimum(yy, xx).astype(np.float32)
    return np.clip(d / float(px), 0.0, 1.0) ** 0.6


def _normal_from_height(height, strength):
    h_s = (height * 0.4 + (np.roll(height, 1, 0) + np.roll(height, -1, 0) + np.roll(height, 1, 1) + np.roll(height, -1, 1)) * 0.15)
    dx = (np.roll(h_s, -1, 1) - np.roll(h_s, 1, 1)) * strength
    dy = (np.roll(h_s, -1, 0) - np.roll(h_s, 1, 0)) * strength
    nz = np.ones_like(dx)
    inv = 1.0 / np.sqrt(dx * dx + dy * dy + nz)
    n = np.ones(height.shape + (4,), dtype=np.float32)
    n[:, :, 0] = -dx * inv * 0.5 + 0.5
    n[:, :, 1] = -dy * inv * 0.5 + 0.5
    n[:, :, 2] = nz * inv * 0.5 + 0.5
    return n


def _save(key, arr, colorspace):
    path = tex_path(key)
    name = os.path.basename(path)
    old = bpy.data.images.get(name)
    if old is not None:
        bpy.data.images.remove(old)
    size = arr.shape[0]
    img = bpy.data.images.new(name, width=size, height=size, alpha=True)
    img.colorspace_settings.name = colorspace
    img.pixels.foreach_set(np.ascontiguousarray(arr, dtype=np.float32).ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()


def _paint_plates(size, seed, base, tone_choices, seam, seam_px, detail_fn):
    rng = np.random.default_rng(seed)
    albedo = np.ones((size, size, 4), dtype=np.float32)
    albedo[:, :, :3] = base
    rough = np.ones((size, size, 4), dtype=np.float32)
    height = np.full((size, size), 0.5, dtype=np.float32)
    plates = []
    _bsp_plates(rng, 0, 0, size, size, plates)
    for (x0, y0, x1, y1) in plates:
        tone = float(rng.choice(tone_choices))
        fall = _edge_falloff(y1 - y0, x1 - x0, 22)
        shade = (0.93 + 0.07 * fall)[:, :, None]   # baked soft edge darkening
        albedo[y0:y1, x0:x1, :3] = (np.array(base, dtype=np.float32) + tone) * shade
        rough[y0:y1, x0:x1, :3] = (0.40 + rng.uniform(-0.05, 0.05))
        height[y0:y1, x0:x1] = 0.5 + 0.03 * fall
        detail_fn(rng, albedo, rough, height, x0, y0, x1, y1)
    # Seams: dark line with a 1px highlight below it (baked bevel read)
    for (x0, y0, x1, y1) in plates:
        for (sl, hl) in (((slice(y0, y0 + seam_px), slice(x0, x1)), (slice(y0 + seam_px, y0 + seam_px + 1), slice(x0, x1))),
                         ((slice(y0, y1), slice(x0, x0 + seam_px)), (slice(y0, y1), slice(x0 + seam_px, x0 + seam_px + 1)))):
            albedo[sl][:, :, :3] = seam
            rough[sl][:, :, :3] = 0.75
            height[sl] = 0.25
            albedo[hl][:, :, :3] = np.minimum(albedo[hl][:, :, :3] * 1.04, 1.0)
    return albedo, rough, height


def _hull_details(rng, albedo, rough, height, x0, y0, x1, y1):
    w, h = x1 - x0, y1 - y0
    r = rng.random()
    if r < 0.12 and w > 160 and h > 160:
        # Sparse warm taupe accent sub-panel (Delta Flyer)
        m = 26
        albedo[y0 + m:y1 - m, x0 + m:x1 - m, :3] = (0.74, 0.70, 0.64)
        rough[y0 + m:y1 - m, x0 + m:x1 - m, :3] = 0.48
        height[y0 + m:y1 - m, x0 + m:x1 - m] = 0.47
    elif r < 0.30 and w > 120 and h > 120:
        # Hatch outline
        hw, hh = int(min(w * 0.4, 110)), int(min(h * 0.35, 90))
        cx = x0 + int(rng.uniform(0.25, 0.75) * w) - hw // 2
        cy = y0 + int(rng.uniform(0.25, 0.75) * h) - hh // 2
        c = (0.60, 0.60, 0.60)
        for sl in ((slice(cy, cy + 2), slice(cx, cx + hw)), (slice(cy + hh, cy + hh + 2), slice(cx, cx + hw)),
                   (slice(cy, cy + hh + 2), slice(cx, cx + 2)), (slice(cy, cy + hh + 2), slice(cx + hw, cx + hw + 2))):
            albedo[sl][:, :, :3] = c
            height[sl] = 0.35
    elif r < 0.42 and w > 100:
        # Rivet / fastener row along a plate edge
        yy = y0 + 12 if rng.random() < 0.5 else y1 - 14
        for xx in range(x0 + 16, x1 - 16, 22):
            albedo[yy:yy + 4, xx:xx + 4, :3] = (0.66, 0.66, 0.65)
            height[yy:yy + 4, xx:xx + 4] = 0.56
    elif r < 0.48 and w > 90 and h > 120:
        # Small vent grille
        gx = x0 + int(w * 0.2)
        gy = y0 + int(h * 0.3)
        for i in range(5):
            yy = gy + i * 9
            albedo[yy:yy + 4, gx:gx + 60, :3] = (0.36, 0.37, 0.40)
            height[yy:yy + 4, gx:gx + 60] = 0.30


def _dark_details(rng, albedo, rough, height, x0, y0, x1, y1):
    w, h = x1 - x0, y1 - y0
    r = rng.random()
    if r < 0.35 and w > 100 and h > 100:
        # Louvre bands (radiators, drive shrouds)
        m = 18
        for yy in range(y0 + m, y1 - m, 12):
            albedo[yy:yy + 5, x0 + m:x1 - m, :3] *= 0.55
            height[yy:yy + 5, x0 + m:x1 - m] = 0.30
            albedo[yy + 5:yy + 6, x0 + m:x1 - m, :3] *= 1.35
    elif r < 0.55 and w > 120 and h > 120:
        m = 30
        albedo[y0 + m:y1 - m, x0 + m:x1 - m, :3] *= 1.18
        height[y0 + m:y1 - m, x0 + m:x1 - m] = 0.55


def generate_textures(size: int = 1024, hull: bool = False) -> None:
    if hull:
        a, r, h = _paint_plates(size, 2026, (0.87, 0.86, 0.82), [-0.02, -0.01, 0.0, 0.0, 0.01, 0.018],
                                (0.50, 0.50, 0.52), 2, _hull_details)
        _save("hull_albedo", a, "sRGB")
        _save("hull_rough", r, "Non-Color")
        _save("hull_normal", _normal_from_height(h, 3.0), "Non-Color")

    a, r, h = _paint_plates(size, 1999, (0.20, 0.22, 0.25), [-0.03, -0.015, 0.0, 0.015, 0.03],
                            (0.08, 0.09, 0.10), 2, _dark_details)
    r[:, :, :3] = np.clip(r[:, :, :3] + 0.08, 0, 1)
    _save("dark_albedo", a, "sRGB")
    _save("dark_rough", r, "Non-Color")
    _save("dark_normal", _normal_from_height(h, 3.0), "Non-Color")


# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------

def _load(key, colorspace):
    img = bpy.data.images.load(tex_path(key), check_existing=True)
    img.colorspace_settings.name = colorspace
    img.pack()
    return img


def _textured_mat(name, prefix, tint, metal, norm_strength, rough_mult=1.0):
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Metallic"].default_value = metal
    ta = nt.nodes.new("ShaderNodeTexImage"); ta.image = _load(prefix + "_albedo", "sRGB")
    tr = nt.nodes.new("ShaderNodeTexImage"); tr.image = _load(prefix + "_rough", "Non-Color")
    tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = _load(prefix + "_normal", "Non-Color")
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = norm_strength
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    mix.inputs["B"].default_value = (*tint, 1.0)
    nt.links.new(ta.outputs["Color"], mix.inputs["A"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(tn.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_ceramic_mat(name, tint, metal=0.18, norm_strength=0.48):
    return _textured_mat(name, "hull", tint, metal, norm_strength * 1.1)


def _make_solid_factory(orig):
    def make_solid_mat(name, color, metal=0.45, rough=0.44, emit=None, emit_energy=0.0):
        base = name.split(".")[0]
        if base in ("HS_Dark_Metal", "HS_Titanium_Frame"):
            # Graphite plates: tint the dark texture toward the requested colour
            tint = tuple(min(1.0, c / 0.21) for c in color)
            return _textured_mat(name, "dark", tint, metal, 0.6)
        if base in EMIT_CAP:
            emit_energy = min(emit_energy, EMIT_CAP[base])
        return orig(name, color, metal, rough, emit, emit_energy)
    return make_solid_mat


# ---------------------------------------------------------------------------
# Geometry finish
# ---------------------------------------------------------------------------

def chamfer_hard_edges(bm, angle_deg=CHAMFER_ANGLE, width=CHAMFER_WIDTH):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    thresh = math.radians(angle_deg)
    edges = [e for e in bm.edges
             if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > thresh
             and min(f.calc_area() for f in e.link_faces) > CHAMFER_MIN_FACE]
    if not edges:
        return
    bmesh.ops.bevel(bm, geom=edges, offset=width, offset_type="OFFSET", segments=1,
                    profile=0.5, affect="EDGES", clamp_overlap=True)
    # Clamped chamfers can collapse short edges: clean those up so QA stays at 0 degenerate faces
    bmesh.ops.dissolve_degenerate(bm, dist=1e-4, edges=bm.edges)


def _make_finish_obj(orig):
    def finish_obj(name, bm, mats, parent, smooth_deg=34.0):
        chamfer_hard_edges(bm)
        obj = orig(name, bm, mats, parent, smooth_deg)
        # Chamfers shade smoothly into their big neighbour faces
        # (chamfered 90-degree edges become two ~45-degree edges, so 48 keeps them soft)
        bm2 = bmesh.new()
        bm2.from_mesh(obj.data)
        lim = math.radians(max(smooth_deg, 48.0))
        for e in bm2.edges:
            e.smooth = not (len(e.link_faces) == 2 and e.calc_face_angle(0.0) > lim)
        bm2.to_mesh(obj.data)
        bm2.free()
        mod = obj.modifiers.new("WeightedNormals", "WEIGHTED_NORMAL")
        mod.mode = "FACE_AREA"
        mod.weight = 50
        mod.keep_sharp = True
        mod.thresh = 0.01
        return obj
    return finish_obj


def apply_box_uv(bm, scale=UV_SCALE):
    """Box projection, but always at the polish scale (plates read at ship size)."""
    uv = bm.loops.layers.uv.verify()
    s = UV_SCALE
    for f in bm.faces:
        n = f.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in f.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * s, co.y * s
            elif ax >= ay:
                u, v = co.y * s, co.z * s
            else:
                u, v = co.x * s, co.z * s
            loop[uv].uv = (u + 0.5, v + 0.5)


def add_nozzle(bm, center, radius, length, segs, shell_mat, inner_mat, glow_mat, rim_mat=None, axis_sign=-1.0):
    """Recessed engine nozzle along Y. center = front face (buried in hull); exhaust points axis_sign*Y."""
    def ring(y, r):
        return [bm.verts.new(Vector((center.x + math.cos(i / segs * math.tau) * r, y,
                                     center.z + math.sin(i / segs * math.tau) * r))) for i in range(segs)]
    ys = center.y
    ye = center.y + axis_sign * length
    yd = center.y + axis_sign * length * 0.45
    yc = center.y + axis_sign * length * 0.40
    rings = [ring(ys, radius), ring(ye, radius * 0.93), ring(ye, radius * 0.76), ring(yd, radius * 0.66), ring(yc, radius * 0.34)]
    # shell, lip, inner wall, dim outer glow (rim_mat), bright core cap (glow_mat)
    mats = [shell_mat, shell_mat, inner_mat, rim_mat if rim_mat is not None else glow_mat]
    for k in range(4):
        a, b = rings[k], rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((a[i], a[j], b[j], b[i]))
            f.material_index = mats[k]
    f0 = bm.faces.new(list(reversed(rings[0])))
    f0.material_index = shell_mat
    f1 = bm.faces.new(rings[4])
    f1.material_index = glow_mat


# ---------------------------------------------------------------------------

_installed = False
_v3 = None


def install(v3_module) -> None:
    """Swap the shared helpers inside build_hero_ship_v3_blender."""
    global _installed
    if _installed:
        return
    calm = os.environ.get("SHIP_POLISH_CALM_HULL") == "1"
    if not os.path.exists(tex_path("dark_normal")) or (calm and not os.path.exists(tex_path("hull_normal"))):
        generate_textures(1024, hull=calm)
    # Ceramic hull keeps the hero's own texture and UV scale (the look the hero is approved with).
    # The calm-plate hull texture above is kept only as an option: set SHIP_POLISH_CALM_HULL=1.
    if os.environ.get("SHIP_POLISH_CALM_HULL") == "1":
        v3_module.make_ceramic_mat = make_ceramic_mat
        v3_module.apply_box_uv = apply_box_uv
    v3_module.make_solid_mat = _make_solid_factory(v3_module.make_solid_mat)
    v3_module.finish_obj = _make_finish_obj(v3_module.finish_obj)
    v3_module.add_nozzle = add_nozzle
    global _v3
    _v3 = v3_module
    _installed = True


# ---------------------------------------------------------------------------
# Hero detail kit: the small parts that make the hero read rich, as reusable pieces.
# Frame: +Y nose, +Z up, +X starboard. M maps role -> material index for the builder.
# Every part is sized to sit slightly proud of the surface point you give it (no floaters).
# ---------------------------------------------------------------------------

def kit_hardpoint_door(bm, M, c, w, l, tilt=0.0):
    """Dark recessed bay door with a titanium inner panel (hero inner wing deck)."""
    _v3.add_box(bm, c, Vector((w, l, 0.22)), M["GRAPH"], (0.0, tilt, 0.0))
    _v3.add_box(bm, c + Vector((0.0, 0.0, 0.10)), Vector((w * 0.77, l * 0.82, 0.08)), M["GUN"], (0.0, tilt, 0.0))


def kit_rcs_ring(bm, M, c, r=0.55):
    """Recessed cyan RCS thruster ring."""
    _v3.add_cyl(bm, c, r, r * 0.93, 0.18, 16, M["GRAPH"])
    _v3.add_cyl(bm, c + Vector((0.0, 0.0, 0.08)), r * 0.66, r * 0.6, 0.10, 16, M["CYAN"])


def kit_vent_slits(bm, M, c, n=3, step=0.35, along_x=True, length=0.95):
    for i in range(n):
        o = (i - (n - 1) * 0.5) * step
        p = c + (Vector((o, 0.0, 0.0)) if along_x else Vector((0.0, o, 0.0)))
        size = Vector((0.14, length, 0.26)) if along_x else Vector((length, 0.14, 0.26))
        _v3.add_box(bm, p, size, M["GRAPH"])


def kit_headlight(bm, M, c, sx, w=0.68):
    _v3.add_box(bm, c, Vector((w, 0.32, 0.22)), M["NAV"], (0.0, 0.0, -sx * 0.35))


def kit_warp_plate(bm, M, c, w=1.5, l=1.3, tilt=0.0):
    _v3.add_box(bm, c, Vector((w, l, 0.14)), M["CYAN"], (0.0, tilt, 0.0))


def kit_window_row(bm, M, sx, pts, tilt=0.25):
    """Warm cabin windows in dark frames; pts = [(x_abs, y, z), ...] on the hull side."""
    for pt in pts:
        x, y, z = pt[:3]
        roll = -pt[3] if len(pt) > 3 else tilt   # pt[3] = upward lean of the hull normal (radians)
        nx, nz = math.cos(-roll if len(pt) > 3 else 0.0), math.sin(-roll if len(pt) > 3 else 0.0)
        base = Vector((sx * x, y, z))
        _v3.add_box(bm, base - Vector((sx * nx, 0.0, nz)) * 0.05, Vector((0.28, 0.68, 0.24)), M["GRAPH"], (0.0, sx * roll, -sx * 0.15))
        _v3.add_box(bm, base + Vector((sx * nx, 0.0, nz)) * 0.04, Vector((0.18, 0.44, 0.14)), M["WIN"], (0.0, sx * roll, -sx * 0.15))


def kit_terraced_dome(bm, M, c, r):
    """Hero bridge dome: ceramic terraces, titanium ring, warm skylight. c = base on the hull."""
    _v3.add_cyl(bm, c, r, r * 0.81, 0.36, 32, M["SEC"])
    _v3.add_cyl(bm, c + Vector((0.0, 0.0, 0.30)), r * 0.75, r * 0.59, 0.28, 32, M["PRI"])
    _v3.add_cyl(bm, c + Vector((0.0, 0.0, 0.52)), r * 0.46, r * 0.33, 0.22, 24, M["GUN"])
    _v3.add_cyl(bm, c + Vector((0.0, 0.0, 0.64)), r * 0.23, r * 0.20, 0.14, 20, M["WIN"])


def kit_louvered_hump(bm, M, y0, y1, z_base, half_w, height, fins=None):
    """Hero aft reactor/radiator hump: dark loft with titanium louver fins.
    Fins are spaced ~0.8 m like the hero (fewer on short humps so they never overlap)."""
    if fins is None:
        fins = int(abs(y1 - y0) / 0.8)
    ym = y0 + (y1 - y0) * 0.6
    rings = []
    for (y, wk, hk) in ((y0, 0.92, 0.85), (ym, 1.0, 1.0), (y1, 0.83, 0.78)):
        w, h = half_w * wk, height * hk
        rings.append([Vector((-w, y, z_base)), Vector((-w * 0.77, y, z_base + h)),
                      Vector((w * 0.77, y, z_base + h)), Vector((w, y, z_base))])
    _v3.add_loft(bm, rings, M["GRAPH"], True)
    for i in range(fins):
        t = (i + 0.5) / fins
        y = y0 + (y1 - y0) * t
        hk = 0.85 + (1.0 - 0.85) * min(1.0, t / 0.6) if t < 0.6 else 1.0 - (1.0 - 0.78) * (t - 0.6) / 0.4
        _v3.add_box(bm, Vector((0.0, y, z_base + height * hk + 0.02)), Vector((half_w * 1.35, 0.16, 0.24)), M["GUN"])


def kit_canopy(bm, M, y0, y1, z0, z1, w0, w1, h0=0.73, h1=0.36, mullions=0):
    """Hero wraparound cockpit: titanium brow, inset tinted glass, dark mullions.
    (y0, z0, w0) = aft end sitting on the hull top; (y1, z1, w1) = forward end; h = brow height."""
    def ring(y, zb, w, h, inset=0.0):
        w2 = w - inset
        return [Vector((-w2, y, zb + h * 0.62)), Vector((-w2 * 0.62, y, zb + h - inset * 0.3)),
                Vector((w2 * 0.62, y, zb + h - inset * 0.3)), Vector((w2, y, zb + h * 0.62)),
                Vector((w2 * 0.91, y, zb)), Vector((-w2 * 0.91, y, zb))]
    ym = (y0 + y1) * 0.5
    zm, wm, hm = (z0 + z1) * 0.5, (w0 + w1) * 0.5, (h0 + h1) * 0.5
    _v3.add_loft(bm, [ring(y0, z0, w0, h0), ring(ym, zm, wm, hm), ring(y1, z1, w1, h1)], M["GUN"], True)
    span = y1 - y0
    # Glass a touch narrower than the brow but riding just above its top (hero: +0.03 m, no z-fighting)
    def gring(y, zb, w, h):
        w2 = w * 0.82
        return [Vector((-w2, y, zb + h * 0.66)), Vector((-w2 * 0.62, y, zb + h + 0.04)),
                Vector((w2 * 0.62, y, zb + h + 0.04)), Vector((w2, y, zb + h * 0.66)),
                Vector((w2 * 0.91, y, zb + h * 0.30)), Vector((-w2 * 0.91, y, zb + h * 0.30))]
    zf = lambda t: z0 + (z1 - z0) * t
    wf = lambda t: w0 + (w1 - w0) * t
    hf = lambda t: h0 + (h1 - h0) * t
    g = [gring(y0 + span * t, zf(t), wf(t), hf(t)) for t in (0.12, 0.5, 0.92)]
    _v3.add_loft(bm, g, M["GLASS"], True)
    pitch = -math.atan2((z0 + h0) - (z1 + h1), span)
    for k in range(mullions):
        mx = (k - (mullions - 1) * 0.5) * (wm * 0.62)
        _v3.add_box(bm, Vector((mx, ym, zm + hm + 0.02)), Vector((0.12, span * 0.88, 0.14)), M["GRAPH"], (pitch, 0.0, 0.0))


def kit_tip_cap(bm, M, sx, x0, x1, y_aft0, y_fwd0, y_aft1, y_fwd1, z0, z1):
    """Clipped matte-graphite wingtip armour cap (Python signature dark corner)."""
    r = [[Vector((sx * x0, y_aft0, z0)), Vector((sx * x0, y_fwd0, z0 * 0.85)), Vector((sx * x0, y_fwd0, -z0)), Vector((sx * x0, y_aft0, -z0 * 1.15))],
         [Vector((sx * x1, y_aft1, z1)), Vector((sx * x1, y_fwd1, z1 * 0.85)), Vector((sx * x1, y_fwd1, -z1)), Vector((sx * x1, y_aft1, -z1 * 1.15))]]
    if sx < 0:
        r = [list(reversed(q)) for q in r]
    _v3.add_loft(bm, r, M["GRAPH"], True)
