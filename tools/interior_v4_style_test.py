"""Ship interior v4 style test: the Deck 3 Ten-Forward lounge (Trek 5-deck footprint) in four
70s Tokyo looks, rendered from the same cameras so the user can pick one.

Footprint from data/deckplans/gemini_corvette_deckplan_trek.json (room 41, 524 m2): 28 m wide at
the aft wall, tapering to the bow over 27.5 m, 3.5 m deck. Coordinates here: x = beam, y = toward
the nose (= -plan z), z = up.

  blender -b -P tools/interior_v4_style_test.py -- okura|nakagin|kissaten|expo70 [outdir]

Writes <outdir>/<style>_a.png (from the door), <style>_b.png (back toward the bar) and
<style>.blend. Default outdir docs/screens/interior_v4_style. EEVEE stills, no bake: the chosen
look gets baked properly in the v4 builder.
"""
import math
import os
import sys

import bmesh
import bpy

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
STYLE = ARGS[0] if ARGS else "okura"
OUT = ARGS[1] if len(ARGS) > 1 else os.path.join(os.path.dirname(__file__), "..", "docs", "screens", "interior_v4_style")
OUT = os.path.abspath(OUT)

CEIL = 3.3
# Half-width outline from the deck plan grid, simplified (y, half width).
OUTLINE_HW = [(33.5, 14.0), (40.0, 13.5), (48.0, 9.5), (58.0, 4.0), (61.0, 1.2)]
PIT_C = (0.0, 47.0)
PIT_R = 3.6
PIT_D = 0.45


def rgb(h):
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (1, 3, 5))


STYLES = {
    # Hotel Okura lobby: dark walnut, kumiko lattice, paper lanterns, burnt orange carpet.
    "okura": dict(
        wall="#3a2210", wall_slats=True, wall_rough=0.8, ceiling="#e8dcc4", ceil_slats=False,
        floor="#7a2a0c", pit="#5a1e08", sofa="#d9c7a3", sofa2="#b5651d", table="#2e1a0c",
        trim="#5c4326", accent="#c8a25a", lattice=True, lantern="hex", lamp_col="#ffd9a0",
        lamp_w=55, fill_k=0.9, exposure=0.1, stripe=None, ceiling_ring=False, bar="#2e1a0c"),
    # Nakagin capsule: cream moulded plastic, rounded aluminium frames, orange seating, globes.
    "nakagin": dict(
        wall="#e6dfcf", wall_slats=False, wall_rough=0.35, ceiling="#f0ece2", ceil_slats=False,
        floor="#4a2c18", pit="#c4561a", sofa="#d8641c", sofa2="#e8e0cc", table="#f2efe8",
        trim="#b8bcc0", accent="#d8641c", lattice=False, lantern="globe", lamp_col="#fff1d8",
        lamp_w=45, fill_k=1.1, exposure=0.0, stripe="#d8641c", ceiling_ring=False, bar="#e6dfcf",
        round_mullions=True),
    # Showa jazz kissaten: chocolate wood, mustard velvet, low amber glass, dim and close.
    "kissaten": dict(
        wall="#24140a", wall_slats=True, wall_rough=0.7, ceiling="#2a180c", ceil_slats=True,
        floor="#2b1a10", pit="#8a3a10", sofa="#a87a1a", sofa2="#6b3a14", table="#1a0f08",
        trim="#7a5a2a", accent="#d49a2a", lattice=False, lantern="dome", lamp_col="#ffb060",
        lamp_w=40, fill_k=0.45, exposure=-0.2, stripe=None, ceiling_ring=False, bar="#1a0f08"),
    # Expo '70: white floor, super-graphic stripes, bright pod seating, a big light ring.
    "expo70": dict(
        wall="#f2efe6", wall_slats=False, wall_rough=0.4, ceiling="#f7f5ef", ceil_slats=False,
        floor="#e8e2d4", pit="#e8a21a", sofa="#e0441c", sofa2="#1a9a9a", table="#f7f5ef",
        trim="#c0c4c8", accent="#f0b81a", lattice=False, lantern="none", lamp_col="#fffaf0",
        lamp_w=0, fill_k=1.4, exposure=0.15, stripe="#e0441c", stripe2="#f0b81a",
        ceiling_ring=True, bar="#e0441c", round_mullions=True),
}
S = STYLES[STYLE]


# ---------------------------------------------------------------- helpers

def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


_mats = {}


def mat(name, color, rough=0.85, emit=None, emit_s=0.0, metal=0.0, slats=None, spec=0.15):
    key = (name, STYLE)
    if key in _mats:
        return _mats[key]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    col = rgb(color) + (1.0,) if isinstance(color, str) else color
    bsdf.inputs["Base Color"].default_value = col
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    for nm in ("Specular IOR Level", "Specular"):
        if nm in bsdf.inputs:
            bsdf.inputs[nm].default_value = spec
            break
    if slats:
        # Vertical wood slats / grain: wave bands darken the base colour.
        tc = nt.nodes.new("ShaderNodeTexCoord")
        wave = nt.nodes.new("ShaderNodeTexWave")
        wave.wave_type = "BANDS"
        wave.bands_direction = slats
        wave.inputs["Scale"].default_value = 3.0
        wave.inputs["Distortion"].default_value = 1.5
        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = 0.35
        ramp.color_ramp.elements[0].color = tuple(c * 0.55 for c in col[:3]) + (1.0,)
        ramp.color_ramp.elements[1].position = 0.6
        ramp.color_ramp.elements[1].color = col
        nt.links.new(tc.outputs["Object"], wave.inputs["Vector"])
        nt.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    if emit:
        ec = rgb(emit) + (1.0,)
        for nm in ("Emission Color", "Emission"):
            if nm in bsdf.inputs:
                bsdf.inputs[nm].default_value = ec
                break
        bsdf.inputs["Emission Strength"].default_value = emit_s
    _mats[key] = m
    return m


def obj_from_bm(bm, name, material):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    if material:
        me.materials.append(material)
    return ob


def prism(poly, z0, z1, name, material, smooth=False):
    """Extrude a 2D polygon (x, y list, any winding) from z0 to z1."""
    bm = bmesh.new()
    a = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(poly, poly[1:] + poly[:1]))
    if a < 0:
        poly = poly[::-1]
    bot = [bm.verts.new((x, y, z0)) for x, y in poly]
    top = [bm.verts.new((x, y, z1)) for x, y in poly]
    bm.faces.new(bot[::-1])
    bm.faces.new(top)
    n = len(poly)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    ob = obj_from_bm(bm, name, material)
    if smooth:
        for f in ob.data.polygons:
            f.use_smooth = True
    return ob


def arc_poly(cx, cy, r_in, r_out, a0, a1, segs=24):
    outer = [(cx + r_out * math.cos(a0 + (a1 - a0) * i / segs), cy + r_out * math.sin(a0 + (a1 - a0) * i / segs))
             for i in range(segs + 1)]
    inner = [(cx + r_in * math.cos(a0 + (a1 - a0) * i / segs), cy + r_in * math.sin(a0 + (a1 - a0) * i / segs))
             for i in range(segs, -1, -1)]
    return outer + inner


def circle(cx, cy, r, segs=24):
    return [(cx + r * math.cos(2 * math.pi * i / segs), cy + r * math.sin(2 * math.pi * i / segs)) for i in range(segs)]


def rrect(cx, cy, w, d, r, segs=4, ang=0.0):
    pts = []
    for qx, qy, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        ox, oy = cx + qx * (w / 2 - r), cy + qy * (d / 2 - r)
        for i in range(segs + 1):
            a = math.radians(a0 + 90 * i / segs)
            pts.append((ox + r * math.cos(a), oy + r * math.sin(a)))
    if ang:
        c, s = math.cos(ang), math.sin(ang)
        pts = [(cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c) for x, y in pts]
    return pts


def seg_box(p, q, t, z0, z1, name, material, inset=0.0):
    """A thin wall slab along segment p->q, thickness t, pushed outward by inset."""
    dx, dy = q[0] - p[0], q[1] - p[1]
    L = math.hypot(dx, dy)
    nx, ny = dy / L, -dx / L
    o = inset
    poly = [(p[0] + nx * o, p[1] + ny * o), (q[0] + nx * o, q[1] + ny * o),
            (q[0] + nx * (o + t), q[1] + ny * (o + t)), (p[0] + nx * (o + t), p[1] + ny * (o + t))]
    return prism(poly, z0, z1, name, material)


def outline():
    right = [(hw, y) for y, hw in OUTLINE_HW]
    left = [(-hw, y) for y, hw in OUTLINE_HW][::-1]
    return right + left  # starts aft-right, runs to the bow, back down the port side


# ---------------------------------------------------------------- room

def build_room():
    poly = outline()
    m_floor = mat("floor", S["floor"], 0.95 if STYLE != "expo70" else 0.3, spec=0.1 if STYLE != "expo70" else 0.4)
    floor = prism(poly, -PIT_D - 0.1, 0.0, "floor", m_floor)
    cutter = prism(circle(*PIT_C, PIT_R, 40), -PIT_D, 0.5, "pit_cut", mat("pit", S["pit"], 0.95))
    mod = floor.modifiers.new("pit", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.object = cutter
    try:
        mod.solver = "EXACT"
        mod.material_mode = "TRANSFER"
    except (AttributeError, TypeError):
        pass
    cutter.hide_render = True
    cutter.hide_viewport = True
    floor.data.materials.append(mat("pit", S["pit"], 0.95))

    # Ceiling, with a raised round coffer over the pit.
    ceil_m = mat("ceiling", S["ceiling"], 0.9, slats="X" if S["ceil_slats"] else None)
    prism(poly, CEIL, CEIL + 0.1, "ceiling", ceil_m)
    coffer_glow = mat("cove", S["lamp_col"], 0.5, emit=S["lamp_col"], emit_s=6.0)
    prism(arc_poly(*PIT_C, 4.6, 4.75, 0, 2 * math.pi, 48), CEIL - 0.25, CEIL, "coffer_rim", mat("trim", S["trim"], 0.5, metal=0.3))
    prism(arc_poly(*PIT_C, 4.4, 4.6, 0, 2 * math.pi, 48), CEIL - 0.08, CEIL - 0.04, "coffer_cove", coffer_glow)

    wall_m = mat("wall", S["wall"], S["wall_rough"], slats="X" if S["wall_slats"] else None)
    trim_m = mat("trim", S["trim"], 0.5, metal=0.3)
    sill_h, head_h = 0.75, 2.55
    pts = outline()
    n = len(pts)
    for i in range(n):
        p, q = pts[i], pts[(i + 1) % n]
        aft = abs(p[1] - 33.5) < 0.01 and abs(q[1] - 33.5) < 0.01
        # walls sit outside the floor outline
        dx, dy = q[0] - p[0], q[1] - p[1]
        L = math.hypot(dx, dy)
        if aft:
            seg_box(p, q, 0.25, -PIT_D, CEIL + 0.1, f"wall_aft", wall_m)
            continue
        seg_box(p, q, 0.25, -0.1, sill_h, f"sill_{i}", wall_m)
        seg_box(p, q, 0.25, head_h, CEIL + 0.1, f"head_{i}", wall_m)
        # sill ledge and header trim
        seg_box(p, q, 0.45, sill_h, sill_h + 0.06, f"ledge_{i}", trim_m, inset=-0.2)
        # mullions
        k = max(1, round(L / 2.4))
        for j in range(k + 1):
            t = j / k
            x, y = p[0] + dx * t, p[1] + dy * t
            ux, uy = dx / L, dy / L
            w = 0.16 if not S.get("round_mullions") else 0.32
            a = (x - ux * w / 2, y - uy * w / 2)
            b = (x + ux * w / 2, y + uy * w / 2)
            seg_box(a, b, 0.3, sill_h, head_h, f"mull_{i}_{j}", trim_m)
    if S.get("round_mullions"):
        # Rounded window corners read as moulded plastic frames: a soft fillet strip under the header.
        for i in range(n):
            p, q = pts[i], pts[(i + 1) % n]
            if abs(p[1] - 33.5) < 0.01 and abs(q[1] - 33.5) < 0.01:
                continue
            seg_box(p, q, 0.35, head_h - 0.14, head_h, f"fillet_t_{i}", wall_m, inset=-0.1)
            seg_box(p, q, 0.35, sill_h, sill_h + 0.14, f"fillet_b_{i}", wall_m, inset=-0.1)

    # Super-graphic stripes along the sills (Nakagin / Expo).
    if S["stripe"]:
        sm = mat("stripe", S["stripe"], 0.5)
        for i in range(n):
            p, q = pts[i], pts[(i + 1) % n]
            if abs(p[1] - 33.5) < 0.01 and abs(q[1] - 33.5) < 0.01:
                continue
            seg_box(p, q, 0.02, 0.25, 0.45, f"stripe_{i}", sm, inset=-0.02)
            if S.get("stripe2"):
                seg_box(p, q, 0.02, 0.5, 0.6, f"stripe2_{i}", mat("stripe2", S["stripe2"], 0.5), inset=-0.02)
        # aft wall graphic: big quarter circles either side of the door
        for sx in (-1, 1):
            prism(arc_poly(sx * 7.5, 33.75, 1.6, 2.2, 0, math.pi, 24), 0.0, 0.02, "aft_arc", sm)

    # Cove light along the ceiling edge.
    for i in range(n):
        p, q = pts[i], pts[(i + 1) % n]
        seg_box(p, q, 0.06, CEIL - 0.12, CEIL - 0.06, f"cove_{i}", coffer_glow, inset=-0.3)


def rot_aft_wall_items():
    """Bar counters either side of the aft door, back shelves, stools."""
    bar_m = mat("bar", S["bar"], 0.6, slats="Z" if S["wall_slats"] else None)
    top_m = mat("bartop", S["accent"] if STYLE != "expo70" else "#f7f5ef", 0.35, spec=0.4)
    glow = mat("shelfglow", S["lamp_col"], 0.5, emit=S["lamp_col"], emit_s=3.0)
    for sx in (-1, 1):
        cx = sx * 7.5
        prism(rrect(cx, 35.6, 8.0, 0.7, 0.3), 0.0, 1.0, "bar", bar_m)
        prism(rrect(cx, 35.55, 8.3, 0.9, 0.4), 1.0, 1.06, "bartop", top_m)
        # back shelf with glow
        prism(rrect(cx, 33.85, 7.0, 0.35, 0.05), 1.3, 1.34, "shelf", top_m)
        prism(rrect(cx, 33.85, 7.0, 0.35, 0.05), 1.9, 1.94, "shelf2", top_m)
        prism(rrect(cx, 33.7, 7.0, 0.05, 0.02), 1.34, 1.38, "shelfglow", glow)
        for k in range(6):
            x = cx - 3.2 + k * 1.28
            prism(circle(x, 36.55, 0.05, 8), 0.0, 0.72, "stool_post", mat("chrome", "#c8ccd0", 0.25, metal=1.0))
            prism(circle(x, 36.55, 0.22, 16), 0.72, 0.8, "stool", mat("sofa", S["sofa"], 0.9), smooth=True)
    # Door frame
    dm = mat("trim", S["trim"], 0.5, metal=0.3)
    for sx in (-1, 1):
        prism(rrect(sx * 1.25, 33.75, 0.3, 0.3, 0.05), 0.0, 2.6, "doorpost", dm)
    prism(rrect(0, 33.75, 2.8, 0.3, 0.05), 2.6, 2.9, "doorhead", dm)
    prism(rrect(0, 33.62, 2.2, 0.05, 0.02), 0.0, 2.6, "door", mat("door", "#2a2a2e" if STYLE == "kissaten" else S["trim"], 0.4))


def seating():
    sofa = mat("sofa", S["sofa"], 0.95)
    sofa2 = mat("sofa2", S["sofa2"], 0.95)
    table = mat("table", S["table"], 0.5 if STYLE in ("nakagin", "expo70") else 0.7, spec=0.3)
    cx, cy = PIT_C
    gap = math.radians(40)
    a0, a1 = -math.pi / 2 + gap / 2, 1.5 * math.pi - gap / 2  # entry faces the door
    z0 = -PIT_D
    # Conversation pit: seat ring + back ring rising to the main floor.
    prism(arc_poly(cx, cy, PIT_R - 0.75, PIT_R - 0.05, a0, a1, 40), z0, z0 + 0.42, "pit_seat", sofa, smooth=True)
    prism(arc_poly(cx, cy, PIT_R - 0.05, PIT_R + 0.15, a0, a1, 40), z0, 0.35, "pit_back", sofa, smooth=True)
    for k in range(9):
        a = a0 + (a1 - a0) * (k + 0.5) / 9
        prism(rrect(cx + (PIT_R - 0.45) * math.cos(a), cy + (PIT_R - 0.45) * math.sin(a), 0.5, 0.5, 0.2, ang=a),
              z0 + 0.42, z0 + 0.55, "cushion", sofa2, smooth=True)
    # Step into the pit.
    prism(rrect(cx, cy - PIT_R + 0.3, 1.6, 0.6, 0.1), z0, z0 + 0.22, "pit_step", mat("pit", S["pit"], 0.95))
    # Low round table.
    prism(circle(cx, cy, 1.15, 32), z0, z0 + 0.35, "pit_table", table, smooth=True)

    # Rugs: a big round one framing the pit, smaller ones under the window clusters.
    rug = mat("rug", S["accent"], 0.95)
    prism(arc_poly(cx, cy, PIT_R + 0.15, PIT_R + 1.4, 0, 2 * math.pi, 48), 0.0, 0.015, "pit_rug", rug)
    for x, y in [(9.0, 41.0), (-9.0, 41.0), (6.0, 52.5), (-6.0, 52.5)]:
        prism(circle(x, y, 2.3, 32), 0.0, 0.015, "c_rug", rug)
    prism(rrect(0.0, 38.6, 1.8, 4.6, 0.3), 0.0, 0.015, "runner", rug)

    # Window clusters: curved sofas facing out, small tables.
    clusters = [(9.0, 41.0, -0.35), (-9.0, 41.0, 0.35), (6.0, 52.5, -0.8), (-6.0, 52.5, 0.8)]
    for x, y, ang in clusters:
        out = math.atan2(0, 1) + (0 if x > 0 else math.pi) + ang  # face the window
        prism(arc_poly(x, y, 1.1, 1.7, out + math.pi - 1.0, out + math.pi + 1.0, 16), 0.0, 0.42, "c_seat", sofa, smooth=True)
        prism(arc_poly(x, y, 1.7, 1.9, out + math.pi - 1.0, out + math.pi + 1.0, 16), 0.0, 0.85, "c_back", sofa, smooth=True)
        prism(circle(x, y, 0.55, 24), 0.0, 0.42, "c_table", table, smooth=True)
        if STYLE == "expo70":
            # pod chairs
            for s in (-1, 1):
                a = out + s * 1.3
                px, py = x + 1.4 * math.cos(a), y + 1.4 * math.sin(a)
                bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=0.5, location=(px, py, 0.5))
                ob = bpy.context.active_object
                ob.scale = (1, 1, 0.8)
                ob.data.materials.append(sofa2)
                bpy.ops.object.shade_smooth()

    # Lattice screens between the pit and the window clusters (Okura).
    if S["lattice"]:
        lm = mat("lattice", S["trim"], 0.7)
        for sx in (-1, 1):
            x0, y0 = sx * 5.6, 44.0
            for k in range(9):
                prism(rrect(x0, y0 - 1.6 + k * 0.4, 0.06, 0.06, 0.01), 0.0, 2.4, "lat_v", lm)
            for h in range(13):
                prism(rrect(x0, y0, 0.07, 3.3, 0.01), 0.15 + h * 0.18, 0.19 + h * 0.18, "lat_h", lm)
            prism(rrect(x0, y0, 0.16, 3.5, 0.03), 2.4, 2.5, "lat_top", lm)


def lamps():
    col = S["lamp_col"]
    shade = mat("lampshade", col, 0.6, emit=col, emit_s=4.0)
    cord = mat("cord", "#202020", 0.6)
    cx, cy = PIT_C
    spots = [(cx + 1.6 * math.cos(a), cy + 1.6 * math.sin(a)) for a in (0.4, 2.5, 4.6)]
    spots += [(9.0, 41.0), (-9.0, 41.0), (6.0, 52.5), (-6.0, 52.5)]
    for i, (x, y) in enumerate(spots):
        drop = 1.4 if STYLE != "kissaten" else 1.9
        if i < 3:
            drop += 0.3
        z = CEIL - drop
        if S["lantern"] != "none":
            prism(circle(x, y, 0.012, 6), z, CEIL, "cord", cord)
        if S["lantern"] == "hex":
            prism(circle(x, y, 0.32, 6), z - 0.55, z, "lantern", shade)
        elif S["lantern"] == "globe":
            bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=10, radius=0.28, location=(x, y, z - 0.28))
            bpy.context.active_object.data.materials.append(shade)
            bpy.ops.object.shade_smooth()
        elif S["lantern"] == "dome":
            bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=10, radius=0.3, location=(x, y, z))
            ob = bpy.context.active_object
            ob.scale = (1, 1, 0.55)
            ob.data.materials.append(mat("amberglass", "#ffa040", 0.3, emit="#ff9a3a", emit_s=3.0))
            bpy.ops.object.shade_smooth()
        if S["lamp_w"]:
            bpy.ops.object.light_add(type="POINT", location=(x, y, z - 0.4))
            L = bpy.context.active_object.data
            L.energy = S["lamp_w"] * (1.4 if i < 3 else 1.0)
            L.color = rgb(col)
            L.shadow_soft_size = 0.3
    if S["ceiling_ring"]:
        ring = mat("ring", "#fffaf0", 0.5, emit="#fffaf0", emit_s=8.0)
        prism(arc_poly(cx, cy, 2.6, 3.2, 0, 2 * math.pi, 48), CEIL - 0.06, CEIL, "light_ring", ring)
        for x, y in [(9.0, 41.0), (-9.0, 41.0), (6.0, 52.5), (-6.0, 52.5)]:
            prism(circle(x, y, 0.9, 32), CEIL - 0.04, CEIL, "disc", ring)
    if STYLE == "nakagin":
        disc = mat("disc", "#fff6e4", 0.5, emit="#fff6e4", emit_s=5.0)
        for y in (37.0, 40.5, 52.0, 56.0):
            for x in (-6.0, 0.0, 6.0):
                if abs(x) < (12 if y < 45 else 5):
                    prism(circle(x, y, 0.45, 24), CEIL - 0.03, CEIL, "disc", disc)

    # Fill: area light over the pit, soft room fill, cool spill from the windows.
    k = S["fill_k"]
    bpy.ops.object.light_add(type="AREA", location=(cx, cy, CEIL - 0.3))
    a = bpy.context.active_object.data
    a.size = 5.0
    a.energy = 260 * k
    a.color = rgb(S["lamp_col"])
    for y in (38.0, 52.0):
        bpy.ops.object.light_add(type="AREA", location=(0, y, CEIL - 0.2))
        a = bpy.context.active_object.data
        a.shape = "RECTANGLE"
        a.size, a.size_y = 18.0, 8.0
        a.energy = 380 * k
        a.color = rgb(S["lamp_col"])
    # Bounce off the ceiling (stands in for the baked bounce light the real build gets).
    for y in (39.0, 50.0):
        bpy.ops.object.light_add(type="AREA", location=(0, y, 2.2))
        ob = bpy.context.active_object
        ob.rotation_euler = (math.pi, 0, 0)
        ob.data.shape = "RECTANGLE"
        ob.data.size, ob.data.size_y = 20.0, 9.0
        ob.data.energy = 220 * k
        ob.data.color = rgb(S["lamp_col"])
    for sx in (-1, 1):
        for y, hw in ((42.0, 13.0), (53.0, 7.5)):
            bpy.ops.object.light_add(type="AREA", location=(sx * (hw + 0.8), y, 1.6))
            ob = bpy.context.active_object
            ob.rotation_euler = (0, sx * math.radians(90), 0)
            ob.data.size = 6.0
            ob.data.energy = 90 * k
            ob.data.color = (0.55, 0.7, 1.0)


def space():
    w = bpy.data.worlds.new("space")
    bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 260.0
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (1, 1, 1, 1)
    ramp.color_ramp.elements[1].position = 0.035
    ramp.color_ramp.elements[1].color = (0.012, 0.02, 0.06, 1)
    nt.links.new(tc.outputs["Generated"], vor.inputs["Vector"])
    nt.links.new(vor.outputs["Distance"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 1.0
    # A planet off the bow so the windows have something in them.
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=260, location=(-140, 620, -120))
    ob = bpy.context.active_object
    bpy.ops.object.shade_smooth()
    pm = bpy.data.materials.new("planet")
    pm.use_nodes = True
    pn = pm.node_tree
    bsdf = next(n for n in pn.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.0, 0.0, 0.0, 1)
    for nm in ("Emission Color", "Emission"):
        if nm in bsdf.inputs:
            lw = pn.nodes.new("ShaderNodeLayerWeight")
            lw.inputs["Blend"].default_value = 0.35
            mix = pn.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.inputs[6].default_value = (0.08, 0.32, 0.62, 1)
            mix.inputs[7].default_value = (0.55, 0.85, 1.0, 1)
            pn.links.new(lw.outputs["Facing"], mix.inputs[0])
            pn.links.new(mix.outputs[2], bsdf.inputs[nm])
            break
    bsdf.inputs["Emission Strength"].default_value = 1.2
    ob.data.materials.append(pm)


def camera(name, loc, look, lens=18):
    cam = bpy.data.cameras.new(name)
    cam.lens = lens
    ob = bpy.data.objects.new(name, cam)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc
    d = [look[i] - loc[i] for i in range(3)]
    yaw = math.atan2(d[1], d[0]) - math.pi / 2
    pitch = math.atan2(d[2], math.hypot(d[0], d[1]))
    ob.rotation_euler = (math.pi / 2 + pitch, 0, yaw)
    return ob


def setup_render():
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.render.resolution_x = 1280
    sc.render.resolution_y = 720
    sc.render.image_settings.file_format = "PNG"
    ee = sc.eevee
    for attr, val in (("taa_render_samples", 64), ("use_raytracing", True), ("use_gtao", True),
                      ("use_shadows", True), ("fast_gi_method", "GLOBAL_ILLUMINATION")):
        try:
            setattr(ee, attr, val)
        except (AttributeError, TypeError):
            pass
    vs = sc.view_settings
    try:
        vs.view_transform = "AgX"
        vs.look = "AgX - Punchy"
    except TypeError:
        pass
    vs.exposure = S["exposure"]


def main():
    clear()
    build_room()
    rot_aft_wall_items()
    seating()
    lamps()
    space()
    setup_render()
    os.makedirs(OUT, exist_ok=True)
    sc = bpy.context.scene
    shots = {
        "a": camera("cam_door", (0.0, 38.2, 1.65), (0.0, 58.0, 0.6)),
        "b": camera("cam_bow", (2.2, 56.5, 1.65), (-3.0, 37.0, 0.9)),
    }
    for tag, cam in shots.items():
        sc.camera = cam
        sc.render.filepath = os.path.join(OUT, f"{STYLE}_{tag}.png")
        bpy.ops.render.render(write_still=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, f"{STYLE}.blend"))
    print("STYLE_TEST_DONE", STYLE, OUT)


main()
