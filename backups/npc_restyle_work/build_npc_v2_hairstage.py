"""NPC v2: PS2-era anime proportions (about 6 heads), simple connected surfaces.

Run inside Blender. Builds into the "NPC_V2" collection only; saves/exports nothing.
Bone, part and material names match build_modular_npc_blender.py so modular_npc.gd keeps working.
"""
from math import cos, sin, pi, radians
from pathlib import Path
import bpy
import bmesh
from mathutils import Vector

ROOT = Path("/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port")
FACES = ROOT / "backups" / "npc_restyle_work" / "faces"
V = Vector
DROP = -.022  # whole head lowered so the neck reads short
SEG = 12  # torso / pelvis columns; column k sits at -90 + 30k degrees (0 = front centre)


# ------------------------------------------------------------------ materials
def lin(c):
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c)


def mat(name, rgb, image=None):
    """Principled + vertex-colour multiply (the game shader does the same with use_vertex_color)."""
    m = bpy.data.materials.get("V2_" + name) or bpy.data.materials.new("V2_" + name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    b = nt.nodes.new("ShaderNodeBsdfPrincipled")
    b.inputs["Roughness"].default_value = 1.0
    if "Specular IOR Level" in b.inputs:
        b.inputs["Specular IOR Level"].default_value = 0.0
    nt.links.new(b.outputs[0], out.inputs[0])
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type, mul.blend_type = "RGBA", "MULTIPLY"
    mul.inputs[0].default_value = 1.0
    nt.links.new(vc.outputs[0], mul.inputs[6])
    if image:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(str(image), check_existing=True)
        t.image.reload()
        t.extension = "EXTEND"
        nt.links.new(t.outputs[0], mul.inputs[7])
    else:
        mul.inputs[7].default_value = (*lin(rgb), 1)
    nt.links.new(mul.outputs[2], b.inputs["Base Color"])
    m.diffuse_color = (*lin(rgb), 1)
    return m


# ------------------------------------------------------------------ rig
def build_rig(col):
    arm = bpy.data.armatures.new("NPC_Rig_V2")
    ob = bpy.data.objects.new("NPC_Rig_V2", arm)
    col.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    spec = [
        ("Root", (0, 0, 0), (0, 0, .15), None), ("Hips", (0, 0, .85), (0, 0, .96), "Root"),
        ("Spine", (0, 0, .96), (0, 0, 1.10), "Hips"), ("Chest", (0, 0, 1.10), (0, 0, 1.30), "Spine"),
        ("Neck", (0, .004, 1.295), (0, 0, 1.353), "Chest"), ("Head", (0, 0, 1.353), (0, 0, 1.62), "Neck"),
    ]
    for s, n in ((1, "L"), (-1, "R")):
        spec += [
            (f"Shoulder.{n}", (s * .035, 0, 1.265), (s * .138, 0, 1.262), "Chest"),
            (f"UpperArm.{n}", (s * .138, 0, 1.262), (s * .300, .008, 1.108), f"Shoulder.{n}"),
            (f"Forearm.{n}", (s * .300, .008, 1.108), (s * .452, -.012, .958), f"UpperArm.{n}"),
            (f"Hand.{n}", (s * .452, -.012, .958), (s * .538, -.02, .872), f"Forearm.{n}"),
            (f"Thigh.{n}", (s * .085, 0, .84), (s * .088, -.004, .465), "Hips"),
            (f"Shin.{n}", (s * .088, -.004, .465), (s * .090, .016, .085), f"Thigh.{n}"),
            (f"Foot.{n}", (s * .090, .016, .085), (s * .090, -.10, .025), f"Shin.{n}"),
            (f"Toe.{n}", (s * .090, -.10, .025), (s * .090, -.18, .025), f"Foot.{n}"),
        ]
    eb = {}
    for n, h, t, p in spec:
        e = arm.edit_bones.new(n)
        e.head, e.tail = V(h), V(t)
        e.use_deform = n != "Root"
        if p:
            e.parent = eb[p]
        limb = any(x in n for x in ("Shoulder", "Arm", "arm", "Hand"))
        e.align_roll(V((0, -1 if limb else 1, 0)))
        eb[n] = e
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


# ------------------------------------------------------------------ weights
def seg_dist(p, a, b):
    d = b - a
    t = max(0.0, min(1.0, (p - a).dot(d) / d.length_squared))
    return (p - a - d * t).length


def auto_weights(rig, ob, allowed):
    bones = {b.name: (b.head_local.copy(), b.tail_local.copy()) for b in rig.data.bones if b.name in allowed}
    groups = {n: ob.vertex_groups.new(name=n) for n in bones}
    for v in ob.data.vertices:
        ds = []
        for n, (h, t) in bones.items():
            if (n.endswith(".L") and v.co.x < -.012) or (n.endswith(".R") and v.co.x > .012):
                continue
            ds.append((max(seg_dist(v.co, h, t), .004), n))
        ds.sort()
        near = ds[:3]
        w = [(1 / d ** 5, n) for d, n in near]
        s = sum(x for x, _ in w)
        for x, n in w:
            if x / s > .04:
                groups[n].add([v.index], x / s, "REPLACE")


def finish(rig, col, name, bm, mats, allowed, x_tint=None, sharp_mats=True, dz=0.0):
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        lf = e.link_faces
        if len(lf) == 2 and ((sharp_mats and lf[0].material_index != lf[1].material_index) or e.calc_face_angle(0) > radians(62)):
            e.smooth = False
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    col.objects.link(ob)
    for m in mats:
        me.materials.append(m)
    ob.parent = rig
    ob.modifiers.new("Armature", "ARMATURE").object = rig
    for v in me.vertices:  # weights use final positions
        v.co.z += dz
    auto_weights(rig, ob, allowed)
    for v in me.vertices:
        v.co.z -= dz
    # soft painted shading: undersides and roots darker, slightly cool
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    for v in me.vertices:
        k = x_tint(v.co, v.normal) if x_tint else 1.0 - .20 * max(0.0, -v.normal.z)
        k = max(.45, min(1.0, k))  # glTF clamps vertex colours at 1
        v.co.z += dz
        ca.data[v.index].color = (k * (k if k < 1 else 1) ** .25, k, min(1.0, k ** .85), 1)
    me.color_attributes.active_color = ca
    ob["tris"] = sum(len(p.vertices) - 2 for p in me.polygons)
    return ob


# ------------------------------------------------------------------ lofting
def ring_torso(bm, z, rx, rf, rb, yo=0.0):
    out = []
    for i in range(SEG):
        a = radians(-90 + 30 * i)
        out.append(bm.verts.new((cos(a) * rx, yo + sin(a) * (rf if sin(a) < 0 else rb), z)))
    return out


def bridge(bm, a, b, mi, skip=()):
    n = len(a)
    for i in range(n):
        if i in skip:
            continue
        f = bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
        f.material_index = mi(i) if callable(mi) else mi


def cap(bm, r, mi):
    bm.faces.new(r).material_index = mi


def limb_ring(bm, c, d, ra, rb, n=8):
    """8-gon around axis d. Index 0 = underside, then back, top, front."""
    back = V((0, 1, 0))
    up = back.cross(d)
    if up.z < 0:
        up = -up
    up.normalize()
    bk = (back - d * back.dot(d)).normalized()
    return [bm.verts.new(c - up * (cos(2 * pi * i / n) * ra) + bk * (sin(2 * pi * i / n) * rb)) for i in range(n)]


def build_torso(rig, col, name, rows, row_mat, arm_spec, mats, hand, cuff_mat, sleeve_mat, skin_mat, collar=None, skirted=False):
    """One closed-up surface: hem, trunk, shoulders, sleeves, hands and collar.

    rows: bottom to top; the last four must be armpit, mid-armhole, shoulder, neck base.
    row_mat(row, column) -> material index. Column 0 and 11 are the two front-centre columns.
    """
    bm = bmesh.new()
    R = [ring_torso(bm, *r) for r in rows]
    n = len(R)
    ap = n - 4  # armpit row index
    hole = {2, 3, 8, 9}  # columns either side of +x (k=3) and -x (k=9)
    for r in range(n - 1):
        bridge(bm, R[r], R[r + 1], lambda i, r=r: row_mat(r, i), skip=hole if r in (ap, ap + 1) else ())
    # hem lip so you never see inside
    z, rx, rf, rb = rows[0][:4]
    lip = ring_torso(bm, z + .012, rx - .02, rf - .02, rb - .02)
    bridge(bm, lip, R[0], lambda i: row_mat(0, i))
    # collar
    top = R[-1]
    if collar:
        for (cz, cr, cyo, cm) in collar:
            c = ring_torso(bm, cz, cr, cr, cr, cyo)
            bridge(bm, top, c, cm)
            top = c
    cap(bm, top, skin_mat)
    # arms
    for s, sd in ((1, "L"), (-1, "R")):
        k = 3 if s == 1 else 9
        fr, bk = (k - 1, k + 1) if s == 1 else (k + 1, k - 1)
        a, m, t = R[ap], R[ap + 1], R[ap + 2]
        loop = [a[k], a[bk], m[bk], t[bk], t[k], t[fr], m[fr], a[fr]]
        B = rig.data.bones
        sh, el, wr, ti = (B[f"UpperArm.{sd}"].head_local, B[f"Forearm.{sd}"].head_local,
                          B[f"Hand.{sd}"].head_local, B[f"Hand.{sd}"].tail_local)
        d1, d2, d3 = (el - sh).normalized(), (wr - el).normalized(), (ti - wr).normalized()
        prev = loop
        for (seg, u, ra, rb, mi) in arm_spec:
            c, d = {"u": (sh.lerp(el, u), d1), "f": (el.lerp(wr, u), d2), "j": (el, (d1 + d2).normalized()),
                    "r": (sh + V((s * .016, 0, -.022)), (d1 + V((s * .35, 0, 0))).normalized())}[seg]
            cur = limb_ring(bm, c, d, ra, rb)
            bridge(bm, prev, cur, mi)
            prev = cur
        # cuff turns inward, then the hand continues the same surface
        h = hand
        w_in = limb_ring(bm, wr.lerp(el, .05), d2, .024 * h, .027 * h)
        bridge(bm, prev, w_in, cuff_mat)
        base = limb_ring(bm, wr, d3, .023 * h, .027 * h)
        palm = limb_ring(bm, wr + d3 * .050 * h, d3, .021 * h, .043 * h)
        knk = limb_ring(bm, wr + d3 * .082 * h, d3, .020 * h, .042 * h)
        tip = limb_ring(bm, wr + d3 * .128 * h + V((-s * .012, 0, 0)), d3, .012 * h, .030 * h)
        bridge(bm, w_in, base, skin_mat)
        bridge(bm, base, palm, skin_mat)
        bridge(bm, palm, knk, skin_mat)
        bridge(bm, knk, tip, skin_mat)
        cap(bm, tip, skin_mat)
        # thumb: pulled out of the front of the palm, so it stays part of the hand
        bm.faces.ensure_lookup_table()
        tf = [f for f in palm[6].link_faces if set(f.verts) == {base[5], base[6], palm[5], palm[6]}
              or set(f.verts) == {base[6], base[7], palm[6], palm[7]}]
        ex = bmesh.ops.extrude_face_region(bm, geom=tf)
        vs = [g for g in ex["geom"] if isinstance(g, bmesh.types.BMVert)]
        bmesh.ops.delete(bm, geom=tf, context="FACES")
        cen = sum((v.co for v in vs), V()) / len(vs)
        for v in vs:
            v.co = cen + (v.co - cen) * .55 + V((0, -.015 * h, 0)) + d3 * .020 * h
    allowed = {"Hips", "Spine", "Chest", "Neck"} | {f"{b}.{s}" for b in ("Shoulder", "UpperArm", "Forearm", "Hand") for s in "LR"}
    if skirted:
        allowed |= {"Thigh.L", "Thigh.R"}

    def tint(co, nr):
        k = 1.0 - .22 * max(0, -nr.z)
        if abs(co.x) < .16 and 1.08 < co.z < 1.2 and abs(co.x) > .10:
            k -= .12  # under-arm
        return k
    ob = finish(rig, col, name, bm, mats, allowed, tint)
    if skirted:  # skirt swings smoothly: hips plus a left/right thigh blend, no hard split at the centre
        for v in ob.data.vertices:
            if v.co.z < .87 and abs(v.co.x) < .25 and v.co.z < rows[3][0]:
                th = min(1, (.87 - v.co.z) / .20) * .84
                left = max(0.0, min(1.0, .5 + v.co.x / .20))
                for g in ob.vertex_groups:
                    g.remove([v.index])
                for n, w in (("Hips", 1 - th), ("Thigh.L", th * left), ("Thigh.R", th * (1 - left))):
                    if w > .01:
                        ob.vertex_groups[n].add([v.index], w, "REPLACE")
    return ob


def build_legs(rig, col, name, pelvis, leg_spec, mats, pelvis_mat=0):
    """Pelvis splits into two legs through a shared crotch vertex: one surface."""
    bm = bmesh.new()
    P = [ring_torso(bm, *p) for p in pelvis]  # top to bottom
    for a, b in zip(P, P[1:]):
        bridge(bm, b, a, pelvis_mat)
    cap(bm, P[0], pelvis_mat)
    low = P[-1]
    crotch = bm.verts.new((0, 0, pelvis[-1][0] - .022))
    for s, sd, idx in ((1, "L", list(range(0, 7))), (-1, "R", [0, 11, 10, 9, 8, 7, 6])):
        prev = [low[i] for i in idx] + [crotch]
        B = rig.data.bones
        hp, kn, an = B[f"Thigh.{sd}"].head_local, B[f"Shin.{sd}"].head_local, B[f"Foot.{sd}"].head_local
        for seg, u, rx, ry, dy, mi in leg_spec:
            c = hp.lerp(kn, u) if seg == "t" else kn.lerp(an, u)
            cur = []
            for j in range(8):
                a = radians(-135 + 45 * j)
                cur.append(bm.verts.new((c.x + s * cos(a) * rx, c.y + dy + sin(a) * ry, c.z)))
            bridge(bm, prev, cur, mi)
            prev = cur
        cap(bm, prev, leg_spec[-1][5])
    allowed = {"Hips"} | {f"{b}.{s}" for b in ("Thigh", "Shin") for s in "LR"}

    def tint(co, nr):
        return 1 - .12 * max(0, -nr.z) - (.16 if .62 < co.z < .82 and abs(co.x) < .05 else 0)
    return finish(rig, col, name, bm, mats, allowed, tint)


def build_shoes(rig, col, name, prof, mats, ankle=None):
    """Lofted heel to toe: rounded upper on a flat sole. prof: (y, half width, sole h, top h, top half width)."""
    bm = bmesh.new()
    for s, sd in ((1, "L"), (-1, "R")):
        x = rig.data.bones[f"Foot.{sd}"].head_local.x
        rings = []
        for y, w, sh, th, tw in prof:
            rings.append([bm.verts.new((x + s * px, y, pz)) for px, pz in
                          ((-w, 0), (w, 0), (w, sh), (w * .94, (sh + th) * .5), (tw, th), (-tw, th), (-w * .94, (sh + th) * .5), (-w, sh))])
        for a, b in zip(rings, rings[1:]):
            bridge(bm, a, b, lambda i: 1 if i in (0, 1, 7) else 0)
        for r in (rings[0], rings[-1]):
            f1 = bm.faces.new((r[0], r[1], r[2], r[7]))
            f1.material_index = 1
            bm.faces.new((r[2], r[3], r[6], r[7]))
            bm.faces.new((r[3], r[4], r[5], r[6]))
    allowed = {f"{b}.{s}" for b in ("Shin", "Foot", "Toe") for s in "LR"}
    return finish(rig, col, name, bm, mats, allowed)


# ------------------------------------------------------------------ head
def build_head(rig, col, name, female, mats):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    N = 16
    if female:
        P = [  # z, rx, front y, back y, nose pull
            (1.387, .017, -.072, -.030, 0), (1.397, .036, -.083, .000, 0), (1.420, .060, -.092, .040, 0),
            (1.452, .084, -.097, .068, .009), (1.492, .098, -.098, .094, 0), (1.535, .102, -.098, .112, 0),
            (1.575, .099, -.092, .116, 0), (1.612, .082, -.072, .098, 0), (1.638, .050, -.038, .064, 0)]
    else:
        P = [
            (1.383, .022, -.074, -.028, 0), (1.394, .046, -.086, .004, 0), (1.420, .071, -.094, .044, 0),
            (1.452, .088, -.098, .070, .011), (1.492, .098, -.099, .096, 0), (1.535, .102, -.099, .113, 0),
            (1.575, .099, -.093, .117, 0), (1.612, .082, -.073, .099, 0), (1.638, .050, -.039, .065, 0)]
    R = []
    for z, rx, yf, yb, nose in P:
        r = []
        for i in range(N):
            a = -pi / 2 + 2 * pi * i / N
            c, s = cos(a), sin(a)
            mid = .012 if z > 1.44 else (yf + yb) * .5
            # slightly squared front keeps the drawn face flat and readable
            y = mid + (abs(s) ** .78 * (yf - mid) if s < 0 else s * (yb - mid))
            if i == 0:
                y -= nose
            r.append(bm.verts.new((c * rx, y, z)))
        R.append(r)
    for a, b in zip(R, R[1:]):
        bridge(bm, a, b, 0)
    top = bm.verts.new((0, .013, 1.647))
    for i in range(N):
        bm.faces.new((R[-1][i], R[-1][(i + 1) % N], top))
    cap(bm, R[0], 0)
    # neck runs up into the jaw; jaw and chin hide the join
    nr = .032 if female else .041
    nk = [(1.285, nr * 1.5, .004), (1.325, nr * 1.05, .006), (1.375, nr, .012), (1.425, nr, .020)]
    rings = [[bm.verts.new((cos(2 * pi * i / 8) * r, yo + sin(2 * pi * i / 8) * r, z)) for i in range(8)] for z, r, yo in nk]
    for a, b in zip(rings, rings[1:]):
        bridge(bm, a, b, 0)
    # ears: small flat wedges
    for s in (-1, 1):
        x = s * (.084 if female else .091)
        p = [(x, -.006, 1.52), (x, .022, 1.522), (x, .018, 1.468), (x, .000, 1.462)]
        o = [(x + s * .012, .006, 1.520), (x + s * .019, .026, 1.522), (x + s * .013, .022, 1.476), (x + s * .008, .008, 1.470)]
        pv, ov = [bm.verts.new(q) for q in p], [bm.verts.new(q) for q in o]
        bridge(bm, pv, ov, 0)
        bm.faces.new(ov)
    bm.faces.ensure_lookup_table()
    bm.normal_update()
    for f in bm.faces:
        c = f.calc_center_median()
        is_face = c.y < -.035 and 1.386 < c.z < 1.60 and all(v in {w for r in R for w in r} for v in f.verts)
        f.material_index = 1 if is_face else 0
        for l in f.loops:
            l[uv].uv = ((l.vert.co.x + .1) / .2, (l.vert.co.z - 1.392) / .2)

    def tint(co, nr):
        if co.z < 1.40 and abs(co.x) < .06 and co.y > -.06:
            return .74  # chin shadow on the neck
        return 1 - .10 * max(0, -nr.z)
    ob = finish(rig, col, name, bm, mats, {"Neck", "Head"}, tint, sharp_mats=False, dz=DROP)
    for v in ob.data.vertices:  # the skull is rigid
        if v.co.z - DROP > 1.383 and not (v.co.y > -.03 and v.co.z - DROP < 1.43 and abs(v.co.x) < nr * 1.05):
            ob.vertex_groups["Neck"].remove([v.index])
            ob.vertex_groups["Head"].add([v.index], 1, "REPLACE")
    return ob


# ------------------------------------------------------------------ hair
HC = V((0, .010, 1.535))  # hair is authored at this height, then dropped with the head


def hair_pt(az, z, off=0.0, bell=1.0):
    """Point on the hair shell. az: degrees, 0 = front, 90 = character left (+x), 180 = back."""
    a = radians(az - 90)
    rx, rz = .114, .137
    ry = .112 if sin(a) < 0 else .126
    if z > HC.z:
        t = max(0.0, 1 - ((z - HC.z) / rz) ** 2) ** .5
    else:
        d = (HC.z - z) / .15
        t = 1 - .30 * d * d * (1 - bell)
    return V((cos(a) * (rx * t + off), HC.y + sin(a) * (ry * t + off), z + (off if t < .6 else 0)))


def hair_cap(bm, edge, bell, rows=5, n=20):
    """Skull cap whose lower edge follows edge(az) and tucks under itself."""
    top = bm.verts.new((0, HC.y, HC.z + .138))
    R = []
    for r in range(1, rows + 1):
        ring = []
        for i in range(n):
            az = 360 * i / n
            ze = edge(az)
            # fixed rows around the highlight band, then an even run down to the edge
            z = (1.660, 1.632, 1.599)[r - 1] if r < 4 else 1.599 + (ze - 1.599) * (r - 3) / (rows - 3)
            z = max(z, ze + .003 * (rows - r))
            ring.append(bm.verts.new(hair_pt(az, z, 0, bell)))
        R.append(ring)
    for i in range(n):
        bm.faces.new((top, R[0][i], R[0][(i + 1) % n]))
    for a, b in zip(R, R[1:]):
        bridge(bm, a, b, 0)
    lip = []
    for i in range(n):
        p = hair_pt(360 * i / n, edge(360 * i / n) + .010, -.022, bell)
        lip.append(bm.verts.new(p))
    bridge(bm, R[-1], lip, 0)


def lock(bm, path, widths, bell=1.0, thick=.014):
    """A chunky clump along [(az, z, off)...]: ridge section, pointed tip. Few, wide and readable."""
    pts = [q if isinstance(q, V) else hair_pt(*q, bell) for q in path]
    secs = []
    for i, p in enumerate(pts[:-1]):
        t = (pts[i + 1] - pts[max(0, i - 1)]).normalized()
        out = V((p.x, p.y - HC.y, 0.25 * (p.z - HC.z)))
        out = (out - t * out.dot(t)).normalized()
        sd = t.cross(out)
        w = widths[i]
        th = thick * (.55 if i == 0 else 1)
        secs.append([bm.verts.new(p - sd * w - out * .008), bm.verts.new(p + out * th), bm.verts.new(p + sd * w - out * .008)])
    for a, b in zip(secs, secs[1:]):
        bridge(bm, a, b, 0)
    tip = bm.verts.new(pts[-1])
    for i in range(3):
        bm.faces.new((secs[-1][i], secs[-1][(i + 1) % 3], tip))
    bm.faces.new(secs[0])


def hair_tint(co, nr):
    """Bright band around the upper crown; darker roots, undersides and tips."""
    k = .74 - .20 * max(0, -nr.z)
    k += .30 * max(0, 1 - abs(co.z - 1.598) / .030)
    if co.z < 1.46:
        k -= .07
    return k


def smooth_edge(keys):
    """Piecewise-linear symmetric edge height from [(az, z)] with az in 0..180."""
    def f(az):
        az = az % 360
        az = 360 - az if az > 180 else az
        for (a0, z0), (a1, z1) in zip(keys, keys[1:]):
            if a0 <= az <= a1:
                return z0 + (z1 - z0) * (az - a0) / (a1 - a0)
        return keys[-1][1]
    return f


def top_pt(x, y, off=0.0):
    """Point on the crown directly above (x, y)."""
    ry = .112 if y < HC.y else .126
    q = max(0.0, 1 - (x / .114) ** 2 - ((y - HC.y) / ry) ** 2)
    return V((x, y, HC.z + .137 * q ** .5 + off))


def tube(bm, pts, rad, mi=0, n=6, flat=.8, tip=True):
    """Tapered free-hanging tail."""
    pts = [V(p) for p in pts]
    R = []
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        ref = V((1, 0, 0)) if abs(t.x) < .8 else V((0, 1, 0))
        a = (ref - t * ref.dot(t)).normalized()
        b = t.cross(a)
        R.append([bm.verts.new(p + a * (cos(2 * pi * k / n) * rad[i]) + b * (sin(2 * pi * k / n) * rad[i] * flat)) for k in range(n)])
    for a, b in zip(R, R[1:]):
        bridge(bm, a, b, mi)
    cap(bm, R[0], mi)
    if tip:
        e = bm.verts.new(pts[-1] + (pts[-1] - pts[-2]).normalized() * rad[-1] * 1.6)
        for k in range(n):
            bm.faces.new((R[-1][k], R[-1][(k + 1) % n], e)).material_index = mi
    else:
        cap(bm, R[-1], mi)


def ball(bm, c, r, mi=0, sq=(1, 1, 1)):
    g = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=r)
    for v in g["verts"]:
        v.co = V(c) + V((v.co.x * sq[0], v.co.y * sq[1], v.co.z * sq[2]))
        for f in v.link_faces:
            f.material_index = mi


NAPE = [(0, 1.592), (45, 1.575), (64, 1.535), (84, 1.532), (110, 1.49), (135, 1.43), (180, 1.415)]  # short hair, ears out
UP = [(0, 1.592), (45, 1.575), (62, 1.540), (84, 1.530), (110, 1.485), (135, 1.440), (180, 1.425)]  # pinned up


FRINGE = {  # (root az, tip az, tip z, half width)
    "full": ((-40, -44, 1.526, .032), (-16, -18, 1.520, .032), (8, 8, 1.526, .030), (32, 36, 1.522, .032)),
    "points": ((-58, -66, 1.505, .030), (-34, -42, 1.520, .034), (-4, -12, 1.500, .036), (26, 22, 1.524, .034), (52, 62, 1.508, .032)),
    "side": ((8, -14, 1.520, .034), (-12, -36, 1.508, .036), (-34, -58, 1.494, .032), (34, 50, 1.516, .028)),
    "parted": ((-18, -40, 1.530, .034), (-40, -60, 1.500, .032), (18, 40, 1.530, .034), (40, 60, 1.500, .032)),
    "blunt": ((-46, -46, 1.514, .027), (-24, -24, 1.512, .028), (0, 0, 1.514, .028), (24, 24, 1.512, .028), (46, 46, 1.514, .027)),
}


def fringe(bm, kind):
    for az, tip, dz, w in FRINGE[kind]:
        tw = .95 if kind == "blunt" else .68
        lock(bm, [(az * .6, 1.640, .000), (az, 1.598, .011), ((az + tip) / 2, 1.558, .012), (tip, dz, .002)], [w * .8, w, w * tw])


def tendrils(bm, z=1.395):
    for s in (-1, 1):
        lock(bm, [(s * 54, 1.610, -.002), (s * 62, 1.545, .003), (s * 64, 1.470, .000), (s * 58, z, -.004)], [.020, .020, .015], .8, .010)


def sideburns(bm):
    for s in (-1, 1):
        lock(bm, [(s * 74, 1.595, .0), (s * 76, 1.540, .004), (s * 71, 1.476, -.006)], [.024, .018])


def H(fn):
    """Build one hairstyle: fn fills the bmesh, ties use material 1."""
    def build(rig, col, name, mats):
        bm = bmesh.new()
        fn(bm)
        return finish(rig, col, name, bm, mats, {"Head"}, hair_tint, dz=DROP)
    return build


@H
def h_spiky(bm):
    hair_cap(bm, smooth_edge(NAPE), .25)
    fringe(bm, "points")
    sideburns(bm)
    for s in (-1, 1):
        lock(bm, [(s * 100, 1.625, .0), (s * 112, 1.575, .016), (s * 116, 1.528, .038)], [.042, .034])
        lock(bm, [(s * 118, 1.560, .0), (s * 128, 1.500, .012), (s * 132, 1.448, .030)], [.040, .032], .25)
        lock(bm, [(s * 148, 1.630, .0), (s * 148, 1.580, .018), (s * 146, 1.532, .042)], [.044, .036])
        lock(bm, [(s * 158, 1.520, .0), (s * 160, 1.460, .010), (s * 162, 1.398, .018)], [.038, .030], .25)
    lock(bm, [(180, 1.600, .0), (180, 1.530, .016), (180, 1.470, .040)], [.044, .036])
    lock(bm, [(180, 1.655, .0), (190, 1.672, .014), (200, 1.668, .046)], [.018, .014])


@H
def h_slicked(bm):
    hair_cap(bm, smooth_edge([(0, 1.600), (40, 1.592), (58, 1.548), (80, 1.535), (110, 1.49), (135, 1.43), (180, 1.415)]), .25)
    for x, w in ((0, .030), (-.036, .028), (.036, .028), (-.070, .022), (.070, .022)):
        yf = -.100 + abs(x) * .55
        lock(bm, [V((x, yf, 1.592 - abs(x) * .10)), top_pt(x, yf * .55, .011), top_pt(x, .020, .009),
                  top_pt(x * .92, .085, .012), V((x * .85, .138, 1.520 - abs(x) * .2))], [w * .7, w, w * 1.1, w])
    sideburns(bm)
    for s in (-1, 1):
        lock(bm, [(s * 96, 1.590, .0), (s * 116, 1.540, .006), (s * 138, 1.478, .012)], [.034, .028], .25)
        lock(bm, [(s * 140, 1.540, .0), (s * 154, 1.480, .006), (s * 166, 1.418, .010)], [.034, .028], .25)


@H
def h_curtains(bm):
    hair_cap(bm, smooth_edge(NAPE), .25)
    for s in (-1, 1):
        lock(bm, [V((s * .010, -.052, 1.652)), (s * 26, 1.614, .016), (s * 50, 1.560, .016), (s * 60, 1.490, .000)], [.030, .038, .030])
        lock(bm, [V((s * .020, -.020, 1.664)), (s * 58, 1.620, .010), (s * 76, 1.550, .014), (s * 78, 1.462, -.002)], [.034, .040, .030], .6)
        lock(bm, [(s * 118, 1.560, .0), (s * 126, 1.500, .006), (s * 130, 1.440, .010)], [.040, .032], .25)
        lock(bm, [(s * 158, 1.520, .0), (s * 160, 1.460, .006), (s * 160, 1.395, .010)], [.038, .030], .25)


@H
def h_bob(bm):
    hair_cap(bm, smooth_edge([(0, 1.592), (40, 1.578), (54, 1.520), (62, 1.425), (90, 1.395), (140, 1.375), (180, 1.370)]), 1.35, rows=6)
    fringe(bm, "full")
    for s in (-1, 1):
        lock(bm, [(s * 50, 1.625, -.004), (s * 60, 1.560, .002), (s * 64, 1.470, .002), (s * 54, 1.375, -.010)], [.026, .030, .026], 1.35, .012)
        lock(bm, [(s * 108, 1.460, .0), (s * 112, 1.405, .010), (s * 108, 1.352, .000)], [.044, .036], 1.35)
        lock(bm, [(s * 152, 1.450, .0), (s * 154, 1.395, .010), (s * 150, 1.342, .000)], [.044, .036], 1.35)


def back_sheet(bm, rows, zig=.030, n=9, span=94):
    """Long hair down the back, ending in points. rows: (z, rx, ry, y offset) top to bottom."""
    out, inn = [], []
    for ri, (z, rx, ry, yo) in enumerate(rows):
        o, q = [], []
        for i in range(n):
            a = radians(90 + span * (2 * i / (n - 1) - 1))
            zz = z - (zig if i % 2 else 0) * (ri == len(rows) - 1)
            o.append(bm.verts.new((cos(a) * rx, yo + sin(a) * ry, zz)))
            q.append(bm.verts.new((cos(a) * (rx - .020), yo + sin(a) * (ry - .020), zz)))
        out.append(o)
        inn.append(q)
    for r in range(len(rows) - 1):
        loop0, loop1 = out[r] + inn[r][::-1], out[r + 1] + inn[r + 1][::-1]
        bridge(bm, loop0, loop1, 0)
    for r, rev in ((0, 1), (-1, 0)):
        for i in range(n - 1):
            bm.faces.new((out[r][i], out[r][i + 1], inn[r][i + 1], inn[r][i]))


@H
def h_long(bm):
    hair_cap(bm, smooth_edge([(0, 1.592), (40, 1.578), (54, 1.520), (62, 1.440), (90, 1.410), (180, 1.400)]), 1.0, rows=6)
    back_sheet(bm, [(1.50, .113, .124, .010), (1.402, .115, .127, .010), (1.31, .118, .108, .030), (1.22, .112, .086, .052), (1.14, .094, .070, .062)])
    fringe(bm, "blunt")
    for s in (-1, 1):
        lock(bm, [(s * 50, 1.625, -.004), (s * 60, 1.560, .003), (s * 66, 1.450, .004), V((s * .098, -.060, 1.350)), V((s * .086, -.082, 1.262))],
             [.026, .030, .028, .022], 1.0, .012)


@H
def h_ponytail(bm):
    hair_cap(bm, smooth_edge(UP), .25)
    fringe(bm, "side")
    tendrils(bm)
    tube(bm, [(0, .108, 1.612), (0, .140, 1.622)], [.026, .026], 1, flat=1, tip=False)
    tube(bm, [(0, .132, 1.620), (0, .172, 1.612), (0, .196, 1.540), (0, .192, 1.440), (0, .168, 1.340), (0, .158, 1.290)],
         [.024, .042, .052, .048, .032, .016], flat=.75)


@H
def h_bun(bm):
    hair_cap(bm, smooth_edge(UP), .25)
    fringe(bm, "parted")
    tendrils(bm, 1.375)
    tube(bm, [(0, .096, 1.588), (0, .122, 1.612)], [.048, .046], 1, flat=1, tip=False)
    ball(bm, (0, .138, 1.628), .064, 0, (1.05, .95, .92))


@H
def h_twintails(bm):
    hair_cap(bm, smooth_edge(UP), .25)
    fringe(bm, "full")
    tendrils(bm)
    for s in (-1, 1):
        tube(bm, [(s * .094, .050, 1.600), (s * .124, .058, 1.612)], [.024, .024], 1, flat=1, tip=False)
        tube(bm, [(s * .118, .057, 1.610), (s * .150, .062, 1.590), (s * .172, .060, 1.520), (s * .172, .050, 1.430), (s * .160, .040, 1.355), (s * .168, .036, 1.310)],
             [.026, .048, .056, .048, .032, .014], flat=.85)


@H
def h_sidebraid(bm):
    hair_cap(bm, smooth_edge([(0, 1.592), (40, 1.578), (54, 1.520), (64, 1.455), (90, 1.440), (135, 1.415), (180, 1.405)]), .6, rows=6)
    fringe(bm, "side")
    lock(bm, [(-50, 1.625, -.004), (-60, 1.560, .002), (-66, 1.480, .002), (-58, 1.385, -.006)], [.026, .030, .024], 1.0, .012)
    path = [(.092, .030, 1.420), (.104, -.004, 1.376), (.108, -.052, 1.336), (.104, -.094, 1.292), (.098, -.112, 1.244), (.094, -.116, 1.200)]
    for i, p in enumerate(path):
        sx = .009 * (1 if i % 2 else -1)
        ball(bm, (p[0] + sx, p[1], p[2]), .042 - i * .0020, 0, (1.0, .80, 1.0))
    tube(bm, [(.093, -.117, 1.178), (.092, -.117, 1.160)], [.019, .019], 1, flat=1, tip=False)
    tube(bm, [(.092, -.117, 1.164), (.092, -.118, 1.136), (.092, -.117, 1.112)], [.014, .026, .014])


@H
def h_bowl(bm):
    hair_cap(bm, smooth_edge([(0, 1.536), (50, 1.532), (72, 1.515), (90, 1.500), (115, 1.470), (180, 1.430)]), .9, rows=6)
    for az in (-52, -26, 0, 26, 52):
        lock(bm, [(az * .85, 1.600, .000), (az, 1.560, .006), (az + (4 if az % 4 else -4), 1.512, .003)], [.028, .028], .9, .010)
    for s in (-1, 1):
        lock(bm, [(s * 84, 1.580, .0), (s * 84, 1.530, .006), (s * 80, 1.472, .000)], [.034, .028], .9, .010)
        lock(bm, [(s * 124, 1.530, .0), (s * 126, 1.480, .006), (s * 124, 1.430, .000)], [.042, .034], .7, .010)
        lock(bm, [(s * 160, 1.510, .0), (s * 160, 1.455, .006), (s * 160, 1.400, .000)], [.040, .032], .6, .010)


@H
def h_swept(bm):
    hair_cap(bm, smooth_edge(NAPE), .25)
    # side part at character left; everything sweeps the other way
    P = V((.034, -.046, 1.648))
    lock(bm, [P, (14, 1.612, .018), (-8, 1.566, .020), (-26, 1.502, .008)], [.026, .036, .032])
    lock(bm, [P + V((-.02, .015, .008)), (-22, 1.612, .016), (-40, 1.556, .018), (-58, 1.492, .006)], [.030, .040, .034])
    lock(bm, [P + V((-.04, .03, .010)), (-60, 1.608, .012), (-78, 1.548, .018), (-84, 1.480, .016)], [.032, .040, .032])
    lock(bm, [P, (36, 1.606, .012), (54, 1.552, .014), (66, 1.500, .006)], [.024, .032, .026])
    sideburns(bm)
    for s in (-1, 1):
        lock(bm, [(s * 100, 1.620, .0), (s * 112, 1.565, .016), (s * 118, 1.515, .044)], [.042, .034])
        lock(bm, [(s * 120, 1.550, .0), (s * 130, 1.492, .012), (s * 136, 1.444, .036)], [.040, .032], .25)
        lock(bm, [(s * 154, 1.540, .0), (s * 158, 1.470, .012), (s * 160, 1.405, .026)], [.040, .032], .25)
    lock(bm, [(180, 1.600, .0), (180, 1.530, .014), (180, 1.470, .030)], [.044, .036])
    lock(bm, [V((.02, .03, 1.660)), V((.004, .034, 1.700)), V((-.034, .040, 1.712))], [.016, .012])


HAIR = {  # name: (builder, default head for previews)
    "Hair_Slicked": (h_slicked, "M"), "Hair_Spiky": (h_spiky, "M"), "Hair_Curtains": (h_curtains, "M"),
    "Hair_Swept": (h_swept, "M"), "Hair_Bowl": (h_bowl, "M"), "Hair_Bob": (h_bob, "F"), "Hair_Long": (h_long, "F"),
    "Hair_Ponytail": (h_ponytail, "F"), "Hair_Bun": (h_bun, "F"), "Hair_TwinTails": (h_twintails, "F"),
    "Hair_SideBraid": (h_sidebraid, "F"),
}


def hair_sheet():
    """Preview only: every style on a bust, one row facing front and one turned."""
    old = bpy.data.collections.get("NPC_V2_HAIR")
    if old:
        for o in list(old.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        bpy.data.collections.remove(old)
    col = bpy.data.collections.new("NPC_V2_HAIR")
    bpy.context.scene.collection.children.link(col)
    rig0 = bpy.data.objects["NPC_Rig_V2"]
    cols = [(.30, .20, .15), (.22, .34, .66), (.78, .36, .22), (.92, .76, .42), (.42, .28, .20), (.66, .32, .20), (.36, .30, .62),
            (.90, .52, .28), (.24, .26, .36), (.94, .62, .70), (.50, .62, .60)]
    tie = mat("Mat_Accent", (.92, .40, .14))
    src = {"M": [o for o in bpy.data.collections["NPC_V2"].objects if o.parent == rig0 and o.name.startswith(("Head", "Torso"))]}
    rf = bpy.data.objects["NPC_Rig_V2_F"]
    src["F"] = [o for o in bpy.data.collections["NPC_V2"].objects if o.parent == rf and o.name.startswith(("Head", "Torso"))]
    for i, (name, (fn, sex)) in enumerate(HAIR.items()):
        h = None
        for row in range(3):
            r = rig0.copy()
            r.name = f"HS_{name}_{row}"
            col.objects.link(r)
            r.location = (i * .52, 6 - row * 1.2, -row * .66)
            r.rotation_euler.z = (0, radians(42), radians(180))[row]
            for o in src[sex]:
                c = o.copy()
                c.parent = r
                c.modifiers[0].object = r
                c.name = f"HS_{o.name}_{i}{row}"
                col.objects.link(c)
            if h is None:
                h = fn(r, col, name + "_sheet", [mat(f"Mat_Hair_{i}", cols[i]), tie])
            else:
                c = h.copy()
                c.parent = r
                c.modifiers[0].object = r
                col.objects.link(c)
        print(name, h["tris"])


# ------------------------------------------------------------------ demo pair
def main():
    old = bpy.data.collections.get("NPC_V2")
    if old:
        for o in list(old.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        bpy.data.collections.remove(old)
    bpy.data.orphans_purge(do_recursive=True) if False else None
    col = bpy.data.collections.new("NPC_V2")
    bpy.context.scene.collection.children.link(col)
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    rig = build_rig(col)

    skin = mat("Mat_Skin", (242 / 255, 207 / 255, 181 / 255))
    fm = mat("Mat_Face_M", (.95, .81, .71), FACES / "face_m_sharp_preview.png")
    ff = mat("Mat_Face_F", (.95, .81, .71), FACES / "face_f_bright_preview.png")
    hair = mat("Mat_Hair", (.24, .36, .68))
    hair_f = mat("Mat_Hair_F", (.72, .36, .22))
    pri = mat("Mat_Primary", (.10, .50, .60))
    sec = mat("Mat_Secondary", (.93, .92, .89))
    pants = mat("Mat_Pants", (.20, .25, .42))
    acc = mat("Mat_Accent", (.92, .40, .14))
    pri_f = mat("Mat_Primary_F", (.88, .46, .16))
    sec_f = mat("Mat_Secondary_F", (.90, .83, .66))
    shoe, sole = mat("Mat_Shoes", (.75, .20, .17)), mat("Mat_Sole", (.94, .94, .92))
    shoe_f = mat("Mat_Shoes_F", (.30, .17, .13))

    made = []
    # --- man: open street jacket over a tee
    rows = [(.800, .146, .108, .110), (.850, .146, .108, .108), (.990, .128, .098, .094), (1.085, .136, .104, .098),
            (1.165, .146, .106, .100), (1.225, .146, .100, .096), (1.292, .132, .070, .072), (1.318, .070, .052, .056)]
    n = len(rows)

    def rm(r, c):
        if c in (0, 11) and r >= 1:
            return 1
        return 2 if r == 0 else 0
    sleeve = [("r", 0, .050, .058, 0), ("u", .26, .054, .058, 0), ("u", .60, .055, .056, 0), ("j", 0, .054, .054, 0),
              ("f", .50, .054, .054, 0), ("f", .82, .050, .050, 0), ("f", .84, .046, .048, 2), ("f", .96, .046, .048, 2)]
    made.append(build_torso(rig, col, "Torso_M_Windbreaker", rows, rm, sleeve, [pri, sec, acc, skin], 1.22, 2, 0, 3,
                            collar=[(1.352, .076, .004, 2), (1.358, .066, .004, 2), (1.318, .050, .004, 2)]))
    made.append(build_legs(rig, col, "Legs_M_BaggyStreet",
                           [(.91, .112, .086, .086), (.85, .124, .092, .096), (.795, .130, .092, .100)],
                           [("t", .24, .061, .084, 0, 0), ("t", .60, .062, .074, 0, 0), ("s", 0, .062, .070, 0, 0),
                            ("s", .45, .068, .078, 0, 0), ("s", .95, .074, .086, -.010, 0)], [pants]))
    made.append(build_shoes(rig, col, "Shoes_ChunkySneakers",
                            [(.080, .036, .034, .075, .024), (.060, .050, .036, .115, .038), (.000, .054, .036, .118, .040),
                             (-.070, .062, .036, .092, .036), (-.140, .064, .038, .076, .040), (-.185, .046, .036, .056, .026)], [shoe, sole]))
    made.append(build_head(rig, col, "Head_M_Base", False, [skin, fm]))
    made.append(h_spiky(rig, col, "Hair_Spiky", [hair, acc]))
    male = list(made)

    # --- woman: cropped jacket over a flared dress
    rows = [(.585, .205, .182, .182), (.700, .182, .164, .160), (.800, .154, .130, .132), (.890, .122, .094, .098),
            (.985, .088, .074, .072), (1.075, .100, .084, .076),
            (1.150, .114, .104, .080), (1.215, .118, .092, .080), (1.282, .112, .058, .062), (1.308, .058, .044, .048)]

    def rf(r, c):
        if r >= 5 and c not in (0, 11):
            return 1
        return 0
    sleeve = [("r", 0, .037, .044, 1), ("u", .26, .040, .044, 1), ("u", .60, .040, .041, 1), ("j", 0, .038, .039, 1),
              ("f", .55, .040, .041, 1), ("f", .86, .043, .044, 1), ("f", .96, .043, .044, 0)]
    made.append(build_torso(rig, col, "Torso_F_BoleroDress", rows, rf, sleeve, [pri_f, sec_f, skin], 1.06, 0, 1, 2,
                            collar=[(1.326, .050, .004, 0), (1.322, .040, .004, 0)], skirted=True))
    made.append(build_legs(rig, col, "Legs_F_SlenderLegs",
                           [(.90, .092, .072, .074), (.85, .108, .080, .086), (.795, .116, .080, .088)],
                           [("t", .24, .060, .072, 0, 0), ("t", .60, .056, .064, 0, 0), ("s", 0, .047, .052, 0, 0),
                            ("s", .32, .049, .057, .010, 0), ("s", .85, .033, .037, 0, 0), ("s", 1.08, .030, .034, 0, 0)], [skin]))
    made.append(build_shoes(rig, col, "Shoes_Flats",
                            [(.062, .026, .016, .050, .018), (.045, .036, .016, .078, .030), (.000, .038, .016, .074, .030),
                             (-.070, .044, .016, .050, .026), (-.125, .045, .016, .040, .026), (-.165, .030, .016, .030, .016)], [shoe_f, shoe_f]))
    made.append(build_head(rig, col, "Head_F_Base", True, [skin, ff]))
    made.append(h_bob(rig, col, "Hair_Bob", [hair_f, acc]))
    fem = made[len(male):]

    from mathutils import Euler
    for s, sd in ((1, "L"), (-1, "R")):  # same angles as the existing Idle animation
        for bn, e in ((f"UpperArm.{sd}", (-.06, s * .58, 0)), (f"Forearm.{sd}", (-.18, s * .04, 0))):
            pb = rig.pose.bones[bn]
            m = pb.bone.matrix_local.to_3x3()
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = (m.inverted() @ Euler(e).to_matrix() @ m).to_euler("XYZ")
    # second rig instance so both stand side by side
    rig2 = rig.copy()
    rig2.name = "NPC_Rig_V2_F"
    rig2.location.x = .95
    col.objects.link(rig2)
    for o in fem:
        o.parent = rig2
        o.modifiers[0].object = rig2
    for tag, ps in (("man", male), ("woman", fem)):
        print(tag, sum(o["tris"] for o in ps), {o.name: o["tris"] for o in ps})
        print("  unweighted:", sum(1 for o in ps for v in o.data.vertices if not v.groups))
    return rig, rig2


if __name__ == "__main__":
    main()
