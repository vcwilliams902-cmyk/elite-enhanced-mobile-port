"""Build the Male + Female Modular PS2/Dreamcast NPC Library on NPC_Rig in Blender.

Run directly inside Blender (or via MCP execute_blender_code).
Generates:
  - Shared 22-bone PS2 skeleton: NPC_Rig
  - Textured Male & Female anime heads (UV-mapped front face patch + matching sRGB->Linear skin)
  - 10 unisex hairs & hats, 12 Male/Female torsos (80s/90s Pro, Streetwear, Coalition),
    7 Male/Female legs, 4 unisex shoes, 6 unisex accessories
  - 3 looping PS2 animations (Idle, Walk, Talk) baked to Actions + NLA tracks
  - Saves assets/models/npc_modular.blend and exports assets/models/npc_modular.glb
"""

from pathlib import Path
import math
import bpy
import bmesh
from mathutils import Vector, Matrix, Euler

PROJECT_ROOT = Path("/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port")
FACE_DIR = PROJECT_ROOT / "assets" / "textures" / "npc_faces"
MODEL_DIR = PROJECT_ROOT / "assets" / "models"
BLEND_PATH = MODEL_DIR / "npc_modular.blend"
GLB_PATH = MODEL_DIR / "npc_modular.glb"


def srgb_to_linear(c: tuple[float, float, float]) -> tuple[float, float, float]:
    out = []
    for v in c:
        out.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return (out[0], out[1], out[2])


def srgb_u8(r: int, g: int, b: int) -> tuple[float, float, float]:
    return srgb_to_linear((r / 255.0, g / 255.0, b / 255.0))


def clamp(val: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, val))


def get_or_create_mat(
    name: str,
    srgb_color: tuple[float, float, float],
    roughness: float = 0.85,
    image_path: Path | None = None,
) -> bpy.types.Material:
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    lin = srgb_to_linear(srgb_color)
    bsdf.inputs["Base Color"].default_value = (*lin, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.08
    mat.diffuse_color = (*lin, 1.0)

    # Clear old image nodes if re-running
    for n in list(nt.nodes):
        if n.type == "TEX_IMAGE":
            nt.nodes.remove(n)

    if image_path is not None and image_path.exists():
        img = bpy.data.images.load(str(image_path), check_existing=True)
        img.colorspace_settings.name = "sRGB"
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = img
        tex.interpolation = "Closest"
        tex.extension = "EXTEND"
        tex.location = (-320, 260)
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])

    return mat


def clean_scene() -> None:
    for col_name in [
        "NPC_Modular", "01_Head", "02_Hair", "03_Torso",
        "04_Legs", "05_Shoes", "06_Accessories",
    ]:
        for c in list(bpy.data.collections):
            if c.name == col_name or c.name.startswith(col_name + "."):
                for obj in list(c.objects):
                    bpy.data.objects.remove(obj, do_unlink=True)
                bpy.data.collections.remove(c)

    for obj_name in ["Cube", "NPC_Rig"]:
        obj = bpy.data.objects.get(obj_name)
        if obj is not None:
            bpy.data.objects.remove(obj, do_unlink=True)

    for act in list(bpy.data.actions):
        bpy.data.actions.remove(act)
    for m in list(bpy.data.meshes):
        if m.users == 0:
            bpy.data.meshes.remove(m)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)


def build_rig() -> bpy.types.Object:
    arm_data = bpy.data.armatures.new("NPC_Rig")
    arm = bpy.data.objects.new("NPC_Rig", arm_data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")

    bones_spec = [
        ("Root",       (0.0, 0.0, 0.0),    (0.0, 0.0, 0.15),   None,         False),
        ("Hips",       (0.0, 0.0, 0.88),   (0.0, 0.0, 1.00),   "Root",       True),
        ("Spine",      (0.0, 0.0, 1.00),   (0.0, 0.0, 1.18),   "Hips",       True),
        ("Chest",      (0.0, 0.0, 1.18),   (0.0, 0.0, 1.38),   "Spine",      True),
        ("Neck",       (0.0, 0.0, 1.38),   (0.0, 0.0, 1.408),  "Chest",      True),
        ("Head",       (0.0, 0.0, 1.408),  (0.0, 0.0, 1.650),  "Neck",       True),
        ("Shoulder.L", (0.04, 0.0, 1.34),  (0.15, 0.0, 1.35),  "Chest",      True),
        ("UpperArm.L", (0.15, 0.0, 1.35),  (0.34, 0.01, 1.18), "Shoulder.L", True),
        ("Forearm.L",  (0.34, 0.01, 1.18), (0.52, -0.02, 1.0), "UpperArm.L", True),
        ("Hand.L",     (0.52, -0.02, 1.0), (0.63, -0.03, 0.9), "Forearm.L",  True),
        ("Shoulder.R", (-0.04, 0.0, 1.34), (-0.15, 0.0, 1.35), "Chest",      True),
        ("UpperArm.R", (-0.15, 0.0, 1.35), (-0.34, 0.01, 1.18),"Shoulder.R", True),
        ("Forearm.R",  (-0.34, 0.01, 1.18),(-0.52, -0.02, 1.0),"UpperArm.R", True),
        ("Hand.R",     (-0.52, -0.02, 1.0),(-0.63, -0.03, 0.9),"Forearm.R",  True),
        ("Thigh.L",    (0.10, 0.0, 0.88),  (0.10, 0.01, 0.48), "Hips",       True),
        ("Shin.L",     (0.10, 0.01, 0.48), (0.10, 0.02, 0.09), "Thigh.L",    True),
        ("Foot.L",     (0.10, 0.02, 0.09), (0.10, -0.10, 0.02),"Shin.L",     True),
        ("Toe.L",      (0.10, -0.10, 0.02),(0.10, -0.18, 0.02),"Foot.L",     True),
        ("Thigh.R",    (-0.10, 0.0, 0.88), (-0.10, 0.01, 0.48),"Hips",       True),
        ("Shin.R",     (-0.10, 0.01, 0.48),(-0.10, 0.02, 0.09),"Thigh.R",    True),
        ("Foot.R",     (-0.10, 0.02, 0.09),(-0.10, -0.10, 0.02),"Shin.R",    True),
        ("Toe.R",      (-0.10, -0.10, 0.02),(-0.10, -0.18, 0.02),"Foot.R",   True),
    ]
    eb_map = {}
    for bname, head, tail, parent, deform in bones_spec:
        eb = arm_data.edit_bones.new(bname)
        eb.head = Vector(head)
        eb.tail = Vector(tail)
        eb.use_deform = deform
        if parent:
            eb.parent = eb_map[parent]
        if any(k in bname for k in ("Shoulder", "UpperArm", "Forearm", "Hand")):
            eb.align_roll(Vector((0.0, -1.0, 0.0)))
        else:
            eb.align_roll(Vector((0.0, 1.0, 0.0)))
        eb_map[bname] = eb

    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


# ---------------------------------------------------------------------------
# Geometry Helpers
# ---------------------------------------------------------------------------
def add_profile_loft(bm, profiles, segs=8, mat_idx=0, cap_start=True, cap_end=True):
    rings = []
    for c, rx, ry in profiles:
        ring = []
        for i in range(segs):
            a = (2.0 * math.pi * i) / segs + (math.pi / segs)
            ring.append(bm.verts.new(Vector((c.x + math.cos(a) * rx, c.y + math.sin(a) * ry, c.z))))
        rings.append(ring)
    for r_i in range(len(rings) - 1):
        r0, r1 = rings[r_i], rings[r_i + 1]
        for i in range(segs):
            f = bm.faces.new((r0[i], r0[(i + 1) % segs], r1[(i + 1) % segs], r1[i]))
            f.material_index = mat_idx
    if cap_start and rings:
        bm.faces.new(list(reversed(rings[0]))).material_index = mat_idx
    if cap_end and rings:
        bm.faces.new(rings[-1]).material_index = mat_idx
    return rings


def add_bone_loft(bm, pts_radii, segs=6, mat_idx=0, cap_start=True, cap_end=True, seg_mats=None):
    rings = []
    n = len(pts_radii)
    for idx, (pos, rx, ry) in enumerate(pts_radii):
        if idx == 0:
            d = (pts_radii[1][0] - pos).normalized()
        elif idx == n - 1:
            d = (pos - pts_radii[idx - 1][0]).normalized()
        else:
            d = (pts_radii[idx + 1][0] - pts_radii[idx - 1][0]).normalized()
        up_ref = Vector((0, 1, 0)) if abs(d.dot(Vector((0, 1, 0)))) < 0.9 else Vector((1, 0, 0))
        ax = d.cross(up_ref).normalized()
        ay = ax.cross(d).normalized()
        ring = []
        for i in range(segs):
            a = (2.0 * math.pi * i) / segs + (math.pi / segs)
            ring.append(bm.verts.new(pos + ax * (math.cos(a) * rx) + ay * (math.sin(a) * ry)))
        rings.append(ring)
    for r_i in range(len(rings) - 1):
        r0, r1 = rings[r_i], rings[r_i + 1]
        m_i = seg_mats[r_i] if seg_mats is not None else mat_idx
        for i in range(segs):
            f = bm.faces.new((r0[i], r0[(i + 1) % segs], r1[(i + 1) % segs], r1[i]))
            f.material_index = m_i
    if cap_start and rings:
        bm.faces.new(list(reversed(rings[0]))).material_index = seg_mats[0] if seg_mats is not None else mat_idx
    if cap_end and rings:
        bm.faces.new(rings[-1]).material_index = seg_mats[-1] if seg_mats is not None else mat_idx
    return rings


def add_box(bm, center, size, mat_idx=0, rot_euler=(0.0, 0.0, 0.0)):
    ret = bmesh.ops.create_cube(bm, size=1.0)
    verts = ret["verts"]
    mat_rot = Euler(rot_euler, "XYZ").to_matrix().to_4x4()
    mat_scl = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    mat_tr = Matrix.Translation(center)
    bmesh.ops.transform(bm, matrix=mat_tr @ mat_rot @ mat_scl, verts=verts)
    for v in verts:
        for f in v.link_faces:
            f.material_index = mat_idx
    return verts


def add_spike(bm, base: Vector, tip: Vector, r_base: float, mat_idx: int = 0) -> None:
    d = (tip - base).normalized()
    up_ref = Vector((0, 0, 1)) if abs(d.dot(Vector((0, 0, 1)))) < 0.9 else Vector((1, 0, 0))
    ax = d.cross(up_ref).normalized()
    ay = ax.cross(d).normalized()
    r0 = []
    for i in range(4):
        a = (2.0 * math.pi * i) / 4.0 + math.pi / 4.0
        r0.append(bm.verts.new(base + ax * (math.cos(a) * r_base) + ay * (math.sin(a) * r_base * 0.65)))
    v_tip = bm.verts.new(tip)
    for i in range(4):
        f = bm.faces.new((r0[i], r0[(i + 1) % 4], v_tip))
        f.material_index = mat_idx
    bm.faces.new(list(reversed(r0))).material_index = mat_idx


# ---------------------------------------------------------------------------
# Weight Functions (normalized to sum == 1.0, zero unweighted verts)
# ---------------------------------------------------------------------------
def _normalize(weights: dict[str, float]) -> dict[str, float]:
    total = sum(weights.values())
    if total <= 1e-6:
        return {"Hips": 1.0}
    return {k: v / total for k, v in weights.items() if v > 1e-4}


HEAD_DZ = -0.055


def w_head(co: Vector) -> dict[str, float]:
    if co.z < 1.385:
        t = clamp((co.z - 1.345) / 0.04, 0.0, 1.0)
        return _normalize({"Chest": 1.0 - 0.85 * t, "Neck": 0.85 * t})
    if co.z < 1.430:
        t = (co.z - 1.385) / 0.045
        return {"Neck": 1.0 - t, "Head": t}
    return {"Head": 1.0}


def make_torso_weight_fn(is_skirted: bool = False):
    def weight_fn(co: Vector) -> dict[str, float]:
        ax = abs(co.x)
        side = "L" if co.x >= 0 else "R"
        # Smooth Chest -> Shoulder -> UpperArm blend zone (ax = 0.11..0.21) and arms out to Hand
        if ((ax > 0.11 and co.z >= 1.20) or ax > 0.165) and 0.85 < co.z < 1.42:
            if ax < 0.16:
                t = clamp((ax - 0.11) / 0.05, 0.0, 1.0)
                return _normalize({"Chest": 1.0 - 0.80 * t, f"Shoulder.{side}": 0.60 * t, f"UpperArm.{side}": 0.20 * t})
            if ax < 0.21:
                t = clamp((ax - 0.16) / 0.05, 0.0, 1.0)
                return _normalize({"Chest": 0.20 * (1.0 - t), f"Shoulder.{side}": 0.55 * (1.0 - t), f"UpperArm.{side}": 0.25 + 0.75 * t})
            if ax < 0.31:
                return {f"UpperArm.{side}": 1.0}
            if ax < 0.37:
                t = (ax - 0.31) / 0.06
                return {f"UpperArm.{side}": 1.0 - t, f"Forearm.{side}": t}
            if ax < 0.49:
                return {f"Forearm.{side}": 1.0}
            if ax < 0.54:
                t = (ax - 0.49) / 0.05
                return {f"Forearm.{side}": 1.0 - t, f"Hand.{side}": t}
            return {f"Hand.{side}": 1.0}

        # Below waist (blends smoothly with Thighs so legs/pelvis never clip jacket or dress hems!)
        if co.z < 0.86:
            if not is_skirted:
                thigh_blend = clamp((0.86 - co.z) / 0.10, 0.0, 0.45)
                hip_w = 1.0 - thigh_blend
                if ax < 0.04:
                    return _normalize({"Hips": hip_w, "Thigh.L": thigh_blend * 0.5, "Thigh.R": thigh_blend * 0.5})
                return _normalize({"Hips": hip_w, f"Thigh.{side}": thigh_blend})
            thigh_blend = clamp((0.86 - co.z) / 0.28, 0.0, 0.72)
            hip_w = 1.0 - thigh_blend
            if ax < 0.04:
                return _normalize({
                    "Hips": hip_w,
                    "Thigh.L": thigh_blend * 0.5,
                    "Thigh.R": thigh_blend * 0.5,
                })
            return _normalize({"Hips": hip_w, f"Thigh.{side}": thigh_blend})

        if co.z < 0.98:
            return {"Hips": 0.75, "Spine": 0.25}
        if co.z < 1.16:
            t = (co.z - 0.98) / 0.18
            return _normalize({"Hips": 0.25 * (1.0 - t), "Spine": 0.75 * (1.0 - t) + 0.5 * t, "Chest": 0.5 * t})
        if co.z < 1.37:
            return {"Chest": 1.0}
        return {"Chest": 0.75, "Neck": 0.25}
    return weight_fn


def make_legs_weight_fn(is_skirt: bool = False):
    def weight_fn(co: Vector) -> dict[str, float]:
        ax = abs(co.x)
        side = "L" if co.x >= 0 else "R"
        # Skirt tube zone (0.50..0.86, larger radius than legs) blends smoothly across hips/thighs
        if is_skirt and 0.48 < co.z < 0.86 and (ax > 0.115 or abs(co.y) > 0.075 or ax < 0.04):
            thigh_blend = clamp((0.86 - co.z) / 0.30, 0.0, 0.72)
            hip_w = 1.0 - thigh_blend
            if ax < 0.04:
                return _normalize({"Hips": hip_w, "Thigh.L": thigh_blend * 0.5, "Thigh.R": thigh_blend * 0.5})
            return _normalize({"Hips": hip_w, f"Thigh.{side}": thigh_blend})
        if co.z > 0.85:
            return {"Hips": 0.90, f"Thigh.{side}": 0.10}
        if co.z > 0.78:
            t = (co.z - 0.78) / 0.07
            if ax < 0.04:
                return _normalize({"Hips": 0.45 + 0.45 * t, "Thigh.L": 0.275 * (1.0 - t), "Thigh.R": 0.275 * (1.0 - t)})
            return _normalize({"Hips": 0.40 + 0.50 * t, f"Thigh.{side}": 0.60 - 0.50 * t})
        if co.z > 0.53:
            return {f"Thigh.{side}": 1.0}
        if co.z > 0.43:
            t = (co.z - 0.43) / 0.10
            return {f"Thigh.{side}": t, f"Shin.{side}": 1.0 - t}
        return {f"Shin.{side}": 1.0}
    return weight_fn


def w_shoes(co: Vector) -> dict[str, float]:
    side = "L" if co.x >= 0 else "R"
    if co.z > 0.11:
        return {f"Shin.{side}": 0.7, f"Foot.{side}": 0.3}
    if co.y < -0.09:
        return {f"Foot.{side}": 0.35, f"Toe.{side}": 0.65}
    return {f"Foot.{side}": 1.0}


# ---------------------------------------------------------------------------
# Finalizer
# ---------------------------------------------------------------------------
def finalize_mesh(
    arm: bpy.types.Object,
    slot_cols: dict,
    name: str,
    bm: bmesh.types.BMesh,
    slot: str,
    mats: list[bpy.types.Material],
    weight_fn,
    visible: bool = False,
    flat_shaded: bool = True,
) -> bpy.types.Object:
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = not flat_shaded

    obj = bpy.data.objects.new(name, mesh)
    slot_cols[slot].objects.link(obj)
    for m in mats:
        obj.data.materials.append(m)

    obj.parent = arm
    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm
    for b in arm.data.bones:
        if b.use_deform:
            obj.vertex_groups.new(name=b.name)

    for v in obj.data.vertices:
        wdict = _normalize(weight_fn(v.co))
        for bname, w in wdict.items():
            if bname in obj.vertex_groups:
                obj.vertex_groups[bname].add([v.index], w, "REPLACE")

    obj.hide_viewport = not visible
    obj.hide_render = not visible
    return obj


# ---------------------------------------------------------------------------
# Head Builder (12-sided symmetric anime head with clean planar front face UVs)
# ---------------------------------------------------------------------------
def build_anime_head(arm, slot_cols, name: str, is_female: bool, mat_skin, mat_face, visible: bool):
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")

    neck_r = 0.033 if is_female else 0.039
    add_profile_loft(bm, [
        (Vector((0, 0.006, 1.345)), neck_r * 1.42, neck_r * 1.35),
        (Vector((0, 0.004, 1.380)), neck_r * 1.14, neck_r * 1.14),
        (Vector((0, 0.002, 1.410)), neck_r * 1.02, neck_r * 1.02),
        (Vector((0, 0.000, 1.495 + HEAD_DZ)), neck_r * 1.06, neck_r * 1.06),
    ], segs=8, mat_idx=0)

    # Ring profile: (z, y_off, rx, ry_front, ry_back, chin_pull, nose_pull)
    if is_female:
        profiles = [
            (1.484 + HEAD_DZ, 0.000, 0.030, 0.064, 0.042, 0.013, 0.000),  # pointed chin
            (1.500 + HEAD_DZ, 0.000, 0.053, 0.076, 0.055, 0.008, 0.000),  # lower jaw (UV start)
            (1.544 + HEAD_DZ, 0.000, 0.071, 0.083, 0.070, 0.003, 0.010),  # mouth / nose tip
            (1.580 + HEAD_DZ, 0.000, 0.079, 0.085, 0.081, 0.000, 0.005),  # eyes / cheeks
            (1.612 + HEAD_DZ, 0.004, 0.078, 0.081, 0.085, 0.000, 0.002),  # brow
            (1.642 + HEAD_DZ, 0.008, 0.071, 0.073, 0.081, 0.000, 0.000),  # forehead (UV end)
            (1.682 + HEAD_DZ, 0.008, 0.043, 0.045, 0.054, 0.000, 0.000),  # crown
        ]
    else:
        profiles = [
            (1.482 + HEAD_DZ, 0.000, 0.040, 0.068, 0.048, 0.011, 0.000),  # broader angular chin
            (1.500 + HEAD_DZ, 0.000, 0.064, 0.079, 0.061, 0.006, 0.000),  # strong jaw (UV start)
            (1.544 + HEAD_DZ, 0.000, 0.076, 0.085, 0.074, 0.003, 0.012),  # mouth / nose tip
            (1.580 + HEAD_DZ, 0.000, 0.081, 0.087, 0.083, 0.000, 0.006),  # eyes / cheeks
            (1.612 + HEAD_DZ, 0.004, 0.080, 0.083, 0.087, 0.000, 0.002),  # brow
            (1.642 + HEAD_DZ, 0.008, 0.073, 0.075, 0.083, 0.000, 0.000),  # forehead (UV end)
            (1.685 + HEAD_DZ, 0.008, 0.045, 0.047, 0.056, 0.000, 0.000),  # crown
        ]

    segs = 12
    # Start angle at -pi/2 (-Y center front) so i=0 is center front, i=1,11 are +/-30 deg, i=2,10 are +/-60 deg
    rings = []
    for z, y_off, rx, ry_f, ry_b, chin_p, nose_p in profiles:
        ring = []
        for i in range(segs):
            a = -0.5 * math.pi + (2.0 * math.pi * i) / segs
            cx = math.cos(a) * rx
            s = math.sin(a)
            ry = ry_f if s < 0 else ry_b
            cy = y_off + s * ry
            if i == 0:
                cy -= (chin_p + nose_p)
            elif i in (1, 11):
                cy -= chin_p * 0.45
            ring.append(bm.verts.new(Vector((cx, cy, z))))
        rings.append(ring)

    front_cols = {(10, 11), (11, 0), (0, 1), (1, 2)}
    for r_i in range(len(rings) - 1):
        r0, r1 = rings[r_i], rings[r_i + 1]
        is_face_row = r_i in (1, 2, 3, 4)
        for i in range(segs):
            ni = (i + 1) % segs
            f = bm.faces.new((r0[i], r0[ni], r1[ni], r1[i]))
            if is_face_row and (i, ni) in front_cols:
                f.material_index = 1
                for loop in f.loops:
                    co = loop.vert.co
                    u = clamp((co.x + 0.073) / 0.146, 0.02, 0.98)
                    v = clamp((co.z - (1.500 + HEAD_DZ)) / 0.148 + 0.08, 0.04, 0.96)
                    loop[uv_layer].uv = (u, v)
            else:
                f.material_index = 0
                for loop in f.loops:
                    loop[uv_layer].uv = (0.04, 0.96)

    f_bot = bm.faces.new(list(reversed(rings[0])))
    f_bot.material_index = 0
    for loop in f_bot.loops:
        loop[uv_layer].uv = (0.04, 0.96)

    f_top = bm.faces.new(rings[-1])
    f_top.material_index = 0
    for loop in f_top.loops:
        loop[uv_layer].uv = (0.04, 0.96)

    # Stylized ears (tucked cleanly so Hair_Bob/Hair_Long cover them without poke-through)
    for side in (-1, 1):
        ex = (0.075 if is_female else 0.078) * side
        ear_verts = add_box(bm, Vector((ex, 0.008, 1.572 + HEAD_DZ)), (0.013, 0.020, 0.032), mat_idx=0)
        for v in ear_verts:
            for f in v.link_faces:
                for loop in f.loops:
                    loop[uv_layer].uv = (0.04, 0.96)

    finalize_mesh(arm, slot_cols, name, bm, "01_Head", [mat_skin, mat_face], w_head, visible=visible, flat_shaded=False)


# ---------------------------------------------------------------------------
# Arm + Torso Helpers
# ---------------------------------------------------------------------------
def add_stylized_arms(
    arm, bm, r_sh: float, r_el: float, r_cuff: float,
    hand_scale: float, mat_sleeve: int, mat_skin: int,
    mat_cuff: int | None = None, mat_shoulder: int | None = None,
):
    cuff_mat = mat_cuff if mat_cuff is not None else mat_sleeve
    sh_mat = mat_shoulder if mat_shoulder is not None else mat_sleeve
    for side in ("L", "R"):
        sign = 1.0 if side == "L" else -1.0
        sh_h = arm.data.bones[f"Shoulder.{side}"].head_local.copy()
        ua_h = arm.data.bones[f"UpperArm.{side}"].head_local.copy()
        ua_t = arm.data.bones[f"UpperArm.{side}"].tail_local.copy()
        fa_h = arm.data.bones[f"Forearm.{side}"].head_local.copy()
        fa_t = arm.data.bones[f"Forearm.{side}"].tail_local.copy()
        hd_h = arm.data.bones[f"Hand.{side}"].head_local.copy()
        hd_t = arm.data.bones[f"Hand.{side}"].tail_local.copy()

        # Single continuous loft tucked deeply into chest/yoke so arm animation never opens a shoulder gap
        sh_root = sh_h + Vector((-sign * 0.015, 0.0, -0.005))
        p_yoke = ua_h.lerp(ua_t, 0.24)
        p_cuff_start = fa_h.lerp(fa_t, 0.80)
        add_bone_loft(
            bm,
            [
                (sh_root, r_sh * 1.18, r_sh * 1.08),
                (ua_h, r_sh * 1.22, r_sh * 1.14),
                (p_yoke, r_sh * 1.05, r_sh * 1.00),
                (ua_t, r_el, r_el * 0.95),
                (p_cuff_start, r_cuff * 0.94, r_cuff * 0.92),
                (fa_t, r_cuff, r_cuff * 0.95),
            ],
            segs=6,
            mat_idx=mat_sleeve,
            cap_start=True,
            cap_end=True,
            seg_mats=[sh_mat, sh_mat, mat_sleeve, mat_sleeve, cuff_mat],
        )
        # JSR / SA1 angular mitten hand
        add_bone_loft(bm, [
            (hd_h, 0.022 * hand_scale, 0.018 * hand_scale),
            (hd_h.lerp(hd_t, 0.55), 0.042 * hand_scale, 0.026 * hand_scale),
            (hd_h.lerp(hd_t, 1.05), 0.020 * hand_scale, 0.013 * hand_scale),
        ], segs=6, mat_idx=mat_skin)


# ---------------------------------------------------------------------------
# Build All Modular Parts
# ---------------------------------------------------------------------------
def build_all_parts(arm: bpy.types.Object) -> dict:
    root_col = bpy.data.collections.new("NPC_Modular")
    bpy.context.scene.collection.children.link(root_col)
    slot_cols = {}
    for slot in ["01_Head", "02_Hair", "03_Torso", "04_Legs", "05_Shoes", "06_Accessories"]:
        c = bpy.data.collections.new(slot)
        root_col.children.link(c)
        slot_cols[slot] = c

    # Standardized semantic materials
    M_SKIN    = get_or_create_mat("Mat_Skin", (242/255, 207/255, 181/255))
    M_FACE_M  = get_or_create_mat("Mat_Face_M", (242/255, 207/255, 181/255), image_path=FACE_DIR / "face_m_sharp_preview.png")
    M_FACE_F  = get_or_create_mat("Mat_Face_F", (242/255, 207/255, 181/255), image_path=FACE_DIR / "face_f_bright_preview.png")
    M_HAIR    = get_or_create_mat("Mat_Hair", (0.14, 0.16, 0.24))
    M_PRIMARY = get_or_create_mat("Mat_Primary", (0.12, 0.42, 0.54))
    M_SECOND  = get_or_create_mat("Mat_Secondary", (0.93, 0.92, 0.89))
    M_PANTS   = get_or_create_mat("Mat_Pants", (0.13, 0.16, 0.26))
    M_SHOES   = get_or_create_mat("Mat_Shoes", (0.14, 0.14, 0.18))
    M_SOLE    = get_or_create_mat("Mat_Sole", (0.94, 0.94, 0.92))
    M_ACCENT  = get_or_create_mat("Mat_Accent", (0.85, 0.22, 0.18))

    # Coalition preview defaults (semantic names so Godot overrides them cleanly)
    M_COL_PRI = get_or_create_mat("Mat_Coalition_Primary", (0.86, 0.14, 0.16))  # Bright primary red preview
    M_COL_NVY = get_or_create_mat("Mat_Coalition_Navy", (0.09, 0.15, 0.34))     # Crisp Coalition navy blue
    M_COL_BLK = get_or_create_mat("Mat_Coalition_Black", (0.07, 0.08, 0.11))    # Shoulder yoke / collar
    M_COL_GLD = get_or_create_mat("Mat_Coalition_Gold", (0.95, 0.78, 0.18), roughness=0.35)
    M_VISOR   = get_or_create_mat("Mat_Visor", (0.12, 0.85, 0.95), roughness=0.25)

    # =========================================================
    # 01_Head (2)
    # =========================================================
    build_anime_head(arm, slot_cols, "Head_M_Base", is_female=False, mat_skin=M_SKIN, mat_face=M_FACE_M, visible=True)
    build_anime_head(arm, slot_cols, "Head_F_Base", is_female=True,  mat_skin=M_SKIN, mat_face=M_FACE_F, visible=False)

    # =========================================================
    # 02_Hair (10 unisex parts, rounded crown + curved 3D anime locks)
    # =========================================================
    def Vh(x, y, z):
        return Vector((x, y, z + HEAD_DZ))

    def add_cap(bm, z_bot=1.616, z_top=1.696, rx_max=0.086, ry_max=0.092, y_off=0.008, mat_idx=0):
        """Smooth 12-sided hemispherical cranium cap clearing the brows in front."""
        zb = z_bot + HEAD_DZ
        zt = z_top + HEAD_DZ
        h = zt - zb
        add_profile_loft(bm, [
            (Vector((0, y_off,         zb)),            rx_max * 0.96, ry_max * 0.96),
            (Vector((0, y_off,         zb + h * 0.28)), rx_max,        ry_max),
            (Vector((0, y_off + 0.001, zb + h * 0.56)), rx_max * 0.93, ry_max * 0.94),
            (Vector((0, y_off + 0.002, zb + h * 0.80)), rx_max * 0.74, ry_max * 0.76),
            (Vector((0, y_off + 0.002, zb + h * 0.92)), rx_max * 0.48, ry_max * 0.50),
            (Vector((0, y_off + 0.002, zt)),            rx_max * 0.18, ry_max * 0.18),
        ], segs=12, mat_idx=mat_idx)

    def add_horseshoe_drape(bm, levels, segs: int = 10, thickness: float = 0.022, mat_idx: int = 0) -> None:
        """Loft a manifold U-shaped back & temple hair curtain spanning [a0 .. pi-a0]."""
        loops = []
        outers = []
        inners = []
        for z, y_off, rx, ry, a_deg in levels:
            a0 = math.radians(a_deg)
            a1 = math.pi - a0
            ro, ri = [], []
            for i in range(segs + 1):
                a = a0 + (a1 - a0) * (i / segs)
                ca, sa = math.cos(a), math.sin(a)
                ro.append(bm.verts.new(Vh(ca * rx, y_off + sa * ry, z)))
                ri.append(bm.verts.new(Vh(
                    ca * max(0.015, rx - thickness),
                    y_off + sa * max(0.015, ry - thickness),
                    z,
                )))
            outers.append(ro)
            inners.append(ri)
            loops.append(ro + list(reversed(ri)))
        m = 2 * (segs + 1)
        for l_i in range(len(loops) - 1):
            l0, l1 = loops[l_i], loops[l_i + 1]
            for k in range(m):
                nk = (k + 1) % m
                bm.faces.new((l0[k], l0[nk], l1[nk], l1[k])).material_index = mat_idx
        for i in range(segs):
            bm.faces.new((inners[0][i], inners[0][i + 1], outers[0][i + 1], outers[0][i])).material_index = mat_idx
            bm.faces.new((outers[-1][i], outers[-1][i + 1], inners[-1][i + 1], inners[-1][i])).material_index = mat_idx

    def add_short_hair_base(bm, z_nape: float = 1.498, mat_idx: int = 0) -> None:
        """Seamless crown dome + temple wrap + back nape leaving the ears framed."""
        add_cap(bm, 1.616, 1.696, 0.086, 0.092, y_off=0.008, mat_idx=mat_idx)
        add_horseshoe_drape(bm, [
            (z_nape, 0.014, 0.068, 0.066,  14),
            (1.555,  0.012, 0.082, 0.080,  14),
            (1.589,  0.010, 0.086, 0.088,  12),
            (1.602,  0.008, 0.087, 0.091, -30),
            (1.634,  0.008, 0.087, 0.092, -32),
            (1.668,  0.009, 0.072, 0.076, -28),
        ], segs=10, thickness=0.022, mat_idx=mat_idx)

    def add_curved_lock(
        bm,
        pts: list[Vector],
        widths: list[float],
        thicknesses: list[float],
        head_center: Vector | None = None,
        mat_idx: int = 0,
    ) -> None:
        """Loft a tapered 4-sided diamond/lenticular hair lock ending at a sharp point."""
        hc = head_center if head_center is not None else Vh(0.0, 0.010, 1.590)
        rings = []
        n_pts = len(pts)
        for k in range(n_pts - 1):
            p = pts[k]
            if k == 0:
                T = (pts[1] - p).normalized()
            else:
                T = (pts[k + 1] - pts[k - 1]).normalized()
            radial = p - hc
            N = radial - T * radial.dot(T)
            if N.length < 1e-5:
                N = Vector((0.0, -1.0, 0.0)) - T * (-T.y)
            N.normalize()
            B = T.cross(N).normalized()
            w = widths[k]
            t = thicknesses[k]
            rings.append([
                bm.verts.new(p - B * w),
                bm.verts.new(p + N * t),
                bm.verts.new(p + B * w),
                bm.verts.new(p - N * (t * 0.45)),
            ])
        bm.faces.new(list(reversed(rings[0]))).material_index = mat_idx
        for r_i in range(len(rings) - 1):
            r0, r1 = rings[r_i], rings[r_i + 1]
            for i in range(4):
                ni = (i + 1) % 4
                bm.faces.new((r0[i], r0[ni], r1[ni], r1[i])).material_index = mat_idx
        v_tip = bm.verts.new(pts[-1])
        last = rings[-1]
        for i in range(4):
            ni = (i + 1) % 4
            bm.faces.new((last[i], last[ni], v_tip)).material_index = mat_idx

    def add_anime_bangs(bm, style: str = "full", mat_idx: int = 0) -> None:
        if style == "full":
            # 4-point locks: wide overlapping upper fringe separating into delicate brow-line tips
            strands = [
                # Center-left & center-right main fringe (subtle natural part at x = +0.018)
                ([Vh(-0.010, -0.056, 1.668), Vh(-0.012, -0.079, 1.636), Vh(-0.013, -0.086, 1.606), Vh(-0.014, -0.083, 1.586)], [0.022, 0.021, 0.013], [0.010, 0.009, 0.006]),
                ([Vh(0.022, -0.054, 1.668), Vh(0.025, -0.076, 1.636), Vh(0.027, -0.082, 1.606), Vh(0.028, -0.079, 1.588)], [0.020, 0.019, 0.012], [0.010, 0.009, 0.006]),
                # Soft inner-part strand bridging center gap lightly
                ([Vh(0.007, -0.056, 1.668), Vh(0.007, -0.079, 1.635), Vh(0.006, -0.086, 1.608), Vh(0.005, -0.084, 1.592)], [0.013, 0.012, 0.007], [0.008, 0.008, 0.005]),
                # Mid-left & mid-right brow-framing locks
                ([Vh(-0.036, -0.048, 1.664), Vh(-0.043, -0.070, 1.632), Vh(-0.047, -0.076, 1.604), Vh(-0.049, -0.072, 1.584)], [0.021, 0.019, 0.012], [0.010, 0.009, 0.006]),
                ([Vh(0.044, -0.044, 1.664), Vh(0.050, -0.066, 1.632), Vh(0.053, -0.072, 1.604), Vh(0.055, -0.068, 1.585)], [0.020, 0.018, 0.012], [0.010, 0.009, 0.006]),
                # Wide outer temple sweeps connecting front fringe smoothly into side hair
                ([Vh(-0.056, -0.032, 1.658), Vh(-0.070, -0.052, 1.624), Vh(-0.078, -0.052, 1.596), Vh(-0.077, -0.044, 1.568)], [0.020, 0.018, 0.012], [0.010, 0.008, 0.006]),
                ([Vh(0.058, -0.030, 1.658), Vh(0.072, -0.048, 1.624), Vh(0.078, -0.048, 1.596), Vh(0.077, -0.042, 1.568)], [0.020, 0.018, 0.012], [0.010, 0.008, 0.006]),
            ]
        elif style == "curtains":
            strands = [
                # Sweeping left & right curtain arcs from center part
                ([Vh(-0.008, -0.056, 1.672), Vh(-0.038, -0.080, 1.632), Vh(-0.065, -0.068, 1.586), Vh(-0.071, -0.052, 1.542)], [0.024, 0.026, 0.018], [0.012, 0.011, 0.007]),
                ([Vh(0.008, -0.056, 1.672), Vh(0.038, -0.080, 1.632), Vh(0.065, -0.068, 1.586), Vh(0.071, -0.052, 1.542)], [0.024, 0.026, 0.018], [0.012, 0.011, 0.007]),
                # Delicate inner part strands
                ([Vh(-0.012, -0.056, 1.668), Vh(-0.025, -0.082, 1.622), Vh(-0.022, -0.085, 1.596), Vh(-0.018, -0.083, 1.576)], [0.012, 0.011, 0.007], [0.008, 0.007, 0.005]),
                ([Vh(0.012, -0.056, 1.668), Vh(0.025, -0.082, 1.622), Vh(0.022, -0.085, 1.596), Vh(0.018, -0.083, 1.576)], [0.012, 0.011, 0.007], [0.008, 0.007, 0.005]),
                # Temple sideburns bridging cap temple edge down along cheekbones
                ([Vh(-0.066, -0.022, 1.638), Vh(-0.080, -0.028, 1.596), Vh(-0.079, -0.030, 1.556), Vh(-0.072, -0.034, 1.522)], [0.016, 0.014, 0.010], [0.009, 0.008, 0.005]),
                ([Vh(0.066, -0.022, 1.638), Vh(0.080, -0.028, 1.596), Vh(0.079, -0.030, 1.556), Vh(0.072, -0.034, 1.522)], [0.016, 0.014, 0.010], [0.009, 0.008, 0.005]),
            ]
        else:  # "spiky_boy"
            strands = [
                # Center V-bang dipping cleanly between the eyes
                ([Vh(0.002, -0.056, 1.672), Vh(-0.002, -0.082, 1.635), Vh(-0.005, -0.090, 1.602), Vh(-0.007, -0.088, 1.564)], [0.022, 0.020, 0.012], [0.011, 0.010, 0.007]),
                # Layered mid V-strands
                ([Vh(-0.026, -0.052, 1.668), Vh(-0.034, -0.076, 1.632), Vh(-0.034, -0.083, 1.600), Vh(-0.032, -0.080, 1.574)], [0.020, 0.018, 0.011], [0.010, 0.009, 0.006]),
                ([Vh(0.028, -0.052, 1.668), Vh(0.036, -0.075, 1.632), Vh(0.036, -0.082, 1.600), Vh(0.034, -0.079, 1.575)], [0.020, 0.018, 0.011], [0.010, 0.009, 0.006]),
                # Angled outer forehead locks covering brow corners & temples
                ([Vh(-0.048, -0.038, 1.660), Vh(-0.062, -0.058, 1.624), Vh(-0.068, -0.060, 1.596), Vh(-0.067, -0.052, 1.574)], [0.020, 0.017, 0.011], [0.010, 0.008, 0.006]),
                ([Vh(0.050, -0.038, 1.660), Vh(0.064, -0.056, 1.624), Vh(0.069, -0.058, 1.596), Vh(0.068, -0.050, 1.576)], [0.020, 0.017, 0.011], [0.010, 0.008, 0.006]),
                # Cheek sideburns seamlessly joining temple wrap
                ([Vh(-0.066, -0.020, 1.640), Vh(-0.080, -0.024, 1.596), Vh(-0.079, -0.026, 1.562), Vh(-0.072, -0.032, 1.534)], [0.016, 0.014, 0.009], [0.009, 0.008, 0.005]),
                ([Vh(0.066, -0.020, 1.640), Vh(0.080, -0.024, 1.596), Vh(0.079, -0.026, 1.562), Vh(0.072, -0.032, 1.534)], [0.016, 0.014, 0.009], [0.009, 0.008, 0.005]),
            ]
        for pts, widths, thicks in strands:
            add_curved_lock(bm, pts, widths, thicks, mat_idx=mat_idx)

    # 1. Hair_Slicked (80s/90s professional & Coalition officer)
    bm = bmesh.new()
    add_short_hair_base(bm, z_nape=1.498)
    for rx, w in [(0.0, 0.020), (-0.028, 0.017), (0.028, 0.017), (-0.054, 0.014), (0.054, 0.014)]:
        z_drop = abs(rx) * 0.16
        add_curved_lock(bm, [
            Vh(rx, -0.066 + abs(rx) * 0.25, 1.622 - z_drop),
            Vh(rx * 0.92, -0.032, 1.688 - z_drop * 0.8),
            Vh(rx * 0.88, 0.028, 1.698 - z_drop * 0.8),
            Vh(rx * 0.92, 0.078, 1.674 - z_drop * 0.6),
            Vh(rx * 0.96, 0.098, 1.612 - z_drop),
        ], [w * 0.85, w, w, w * 0.85], [0.009, 0.011, 0.011, 0.009], mat_idx=0)
    for side in (-1, 1):
        add_curved_lock(bm, [
            Vh(side * 0.075, -0.018, 1.625),
            Vh(side * 0.078, -0.020, 1.588),
            Vh(side * 0.071, -0.024, 1.550),
        ], [0.012, 0.010], [0.007, 0.005], mat_idx=0)
    add_curved_lock(bm, [
        Vh(0.014, -0.064, 1.632),
        Vh(0.004, -0.082, 1.612),
        Vh(-0.008, -0.081, 1.594),
    ], [0.009, 0.007], [0.006, 0.005], mat_idx=0)
    finalize_mesh(arm, slot_cols, "Hair_Slicked", bm, "02_Hair", [M_HAIR], lambda co: {"Head": 1.0}, visible=True)

    # 2. Hair_Spiky (feathered anime boy cut + ahoge)
    bm = bmesh.new()
    add_short_hair_base(bm, z_nape=1.498)
    add_anime_bangs(bm, "spiky_boy")
    for side in (-1, 1):
        # Upper & lower head-hugging feathered side locks
        add_curved_lock(bm, [
            Vh(side * 0.066, 0.010, 1.654),
            Vh(side * 0.092, 0.014, 1.620),
            Vh(side * 0.104, 0.018, 1.584),
            Vh(side * 0.100, 0.022, 1.552),
        ], [0.024, 0.022, 0.013], [0.011, 0.010, 0.006], mat_idx=0)
        add_curved_lock(bm, [
            Vh(side * 0.064, 0.024, 1.600),
            Vh(side * 0.088, 0.032, 1.564),
            Vh(side * 0.094, 0.036, 1.530),
            Vh(side * 0.084, 0.038, 1.498),
        ], [0.022, 0.018, 0.011], [0.010, 0.009, 0.006], mat_idx=0)
    # Layered radial feathered crown & nape locks
    for pts, ws, ts in [
        ([Vh(0.0, 0.035, 1.688), Vh(0.0, 0.088, 1.688), Vh(0.0, 0.114, 1.656), Vh(0.0, 0.116, 1.616)], [0.026, 0.024, 0.014], [0.012, 0.010, 0.007]),
        ([Vh(-0.042, 0.032, 1.672), Vh(-0.076, 0.078, 1.652), Vh(-0.092, 0.096, 1.614), Vh(-0.088, 0.096, 1.576)], [0.024, 0.020, 0.012], [0.011, 0.009, 0.006]),
        ([Vh(0.042, 0.032, 1.672), Vh(0.076, 0.078, 1.652), Vh(0.092, 0.096, 1.614), Vh(0.088, 0.096, 1.576)], [0.024, 0.020, 0.012], [0.011, 0.009, 0.006]),
        ([Vh(-0.028, 0.068, 1.592), Vh(-0.048, 0.096, 1.552), Vh(-0.048, 0.100, 1.514), Vh(-0.040, 0.092, 1.480)], [0.022, 0.018, 0.011], [0.010, 0.008, 0.006]),
        ([Vh(0.028, 0.068, 1.592), Vh(0.048, 0.096, 1.552), Vh(0.048, 0.100, 1.514), Vh(0.040, 0.092, 1.480)], [0.022, 0.018, 0.011], [0.010, 0.008, 0.006]),
        # Top curved ahoge strand
        ([Vh(0.0, 0.008, 1.688), Vh(-0.012, 0.026, 1.724), Vh(-0.036, 0.048, 1.736)], [0.008, 0.006], [0.006, 0.004]),
    ]:
        add_curved_lock(bm, pts, ws, ts, mat_idx=0)
    finalize_mesh(arm, slot_cols, "Hair_Spiky", bm, "02_Hair", [M_HAIR], lambda co: {"Head": 1.0})

    # 3. Hair_Curtains (90s center-parted sweeping anime bangs)
    bm = bmesh.new()
    add_short_hair_base(bm, z_nape=1.495)
    add_anime_bangs(bm, "curtains")
    for side in (-1, 1):
        add_curved_lock(bm, [
            Vh(side * 0.018, -0.052, 1.668),
            Vh(side * 0.034, -0.020, 1.696),
            Vh(side * 0.038, 0.040, 1.688),
        ], [0.018, 0.020], [0.010, 0.010], mat_idx=0)
        add_curved_lock(bm, [
            Vh(side * 0.036, 0.076, 1.565),
            Vh(side * 0.042, 0.092, 1.520),
            Vh(side * 0.034, 0.088, 1.482),
        ], [0.018, 0.014], [0.009, 0.007], mat_idx=0)
    finalize_mesh(arm, slot_cols, "Hair_Curtains", bm, "02_Hair", [M_HAIR], lambda co: {"Head": 1.0})

    # 4. Hair_Bob (smooth rounded ear-covering bell bob + contiguous bangs + cheek locks)
    bm = bmesh.new()
    add_cap(bm, 1.614, 1.696, 0.087, 0.093, y_off=0.008)
    add_horseshoe_drape(bm, [
        (1.472, 0.018, 0.098, 0.084, -24),
        (1.545, 0.014, 0.096, 0.086, -28),
        (1.605, 0.010, 0.092, 0.089, -32),
        (1.645, 0.009, 0.086, 0.090, -32),
        (1.678, 0.009, 0.066, 0.072, -26),
    ], segs=12, thickness=0.024, mat_idx=0)
    add_anime_bangs(bm, "full")
    for side in (-1, 1):
        add_curved_lock(bm, [
            Vh(side * 0.072, -0.032, 1.645),
            Vh(side * 0.088, -0.040, 1.565),
            Vh(side * 0.080, -0.048, 1.510),
            Vh(side * 0.064, -0.052, 1.470),
        ], [0.020, 0.022, 0.015], [0.010, 0.011, 0.007], mat_idx=0)
    finalize_mesh(arm, slot_cols, "Hair_Bob", bm, "02_Hair", [M_HAIR], lambda co: {"Head": 1.0})

    # 5. Hair_Long (smooth ear-covering drape + shoulder sweep + bangs + collarbone locks)
    bm = bmesh.new()
    add_cap(bm, 1.614, 1.696, 0.087, 0.093, y_off=0.008)
    add_horseshoe_drape(bm, [
        (1.355, 0.058, 0.114, 0.054,  12),
        (1.465, 0.030, 0.098, 0.072, -12),
        (1.555, 0.014, 0.095, 0.086, -28),
        (1.605, 0.010, 0.092, 0.089, -32),
        (1.645, 0.009, 0.086, 0.090, -32),
        (1.678, 0.009, 0.066, 0.072, -26),
    ], segs=12, thickness=0.024, mat_idx=0)
    add_anime_bangs(bm, "full")
    for side in (-1, 1):
        add_curved_lock(bm, [
            Vh(side * 0.072, -0.032, 1.645),
            Vh(side * 0.088, -0.040, 1.565),
            Vh(side * 0.086, -0.046, 1.480),
            Vh(side * 0.082, -0.056, 1.402),
        ], [0.022, 0.022, 0.016], [0.010, 0.011, 0.008], mat_idx=0)
    finalize_mesh(arm, slot_cols, "Hair_Long", bm, "02_Hair", [M_HAIR], lambda co: {"Head": 1.0})

    # 6. Hair_Ponytail (temple wrap + pulled-up nape + bangs + tendrils + cascading ponytail)
    bm = bmesh.new()
    add_short_hair_base(bm, z_nape=1.498)
    add_anime_bangs(bm, "full")
    for side in (-1, 1):
        add_curved_lock(bm, [
            Vh(side * 0.072, -0.028, 1.632),
            Vh(side * 0.078, -0.042, 1.556),
            Vh(side * 0.064, -0.048, 1.482),
        ], [0.010, 0.009], [0.007, 0.005], mat_idx=0)
    # Tie band + arching cascading ponytail + side tail wisps
    add_box(bm, Vh(0, 0.092, 1.642), (0.034, 0.030, 0.030), mat_idx=1)
    add_curved_lock(bm, [
        Vh(0, 0.096, 1.644),
        Vh(0, 0.145, 1.658),
        Vh(0, 0.175, 1.562),
        Vh(0, 0.170, 1.472),
        Vh(0, 0.155, 1.400),
    ], [0.022, 0.038, 0.042, 0.028], [0.016, 0.026, 0.028, 0.018], mat_idx=0)
    for side in (-1, 1):
        add_curved_lock(bm, [
            Vh(side * 0.012, 0.100, 1.638),
            Vh(side * 0.036, 0.146, 1.624),
            Vh(side * 0.044, 0.162, 1.525),
            Vh(side * 0.032, 0.152, 1.435),
        ], [0.014, 0.020, 0.014], [0.009, 0.012, 0.008], mat_idx=0)
    finalize_mesh(arm, slot_cols, "Hair_Ponytail", bm, "02_Hair", [M_HAIR, M_ACCENT], lambda co: {"Head": 1.0})

    # 7. Hat_Sunhat
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vh(0, 0.01, 1.630), 0.096, 0.096),
        (Vh(0, 0.01, 1.720), 0.082, 0.082),
    ], segs=10, mat_idx=0)
    add_profile_loft(bm, [
        (Vh(0, 0.01, 1.636), 0.235, 0.235),
        (Vh(0, 0.01, 1.650), 0.228, 0.228),
    ], segs=10, mat_idx=0)
    add_profile_loft(bm, [
        (Vh(0, 0.01, 1.648), 0.099, 0.099),
        (Vh(0, 0.01, 1.670), 0.097, 0.097),
    ], segs=10, mat_idx=1)
    finalize_mesh(arm, slot_cols, "Hat_Sunhat", bm, "02_Hair", [M_SECOND, M_ACCENT], lambda co: {"Head": 1.0})

    # 8. Hat_Beret
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vh(0.012, 0.015, 1.632), 0.088, 0.090),
        (Vh(0.024, 0.015, 1.678), 0.118, 0.116),
        (Vh(0.024, 0.015, 1.714), 0.090, 0.088),
    ], segs=10, mat_idx=0)
    add_box(bm, Vh(0.024, 0.015, 1.722), (0.014, 0.014, 0.020), mat_idx=0)
    finalize_mesh(arm, slot_cols, "Hat_Beret", bm, "02_Hair", [M_ACCENT], lambda co: {"Head": 1.0})

    # 9. Hat_BaseballCap (90s streetwear cap)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vh(0, 0.012, 1.620), 0.096, 0.100),
        (Vh(0, 0.012, 1.692), 0.083, 0.087),
        (Vh(0, 0.012, 1.718), 0.045, 0.047),
    ], segs=10, mat_idx=0)
    add_box(bm, Vh(0, -0.098, 1.626), (0.138, 0.108, 0.015), mat_idx=1, rot_euler=(0.08, 0, 0))
    finalize_mesh(arm, slot_cols, "Hat_BaseballCap", bm, "02_Hair", [M_PRIMARY, M_ACCENT], lambda co: {"Head": 1.0})

    # 10. Hat_Helmet_JSR
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vh(0, 0.005, 1.500), 0.108, 0.112),
        (Vh(0, 0.005, 1.595), 0.116, 0.120),
        (Vh(0, 0.005, 1.675), 0.102, 0.106),
        (Vh(0, 0.005, 1.725), 0.060, 0.062),
    ], segs=10, mat_idx=0)
    add_box(bm, Vh(0, -0.106, 1.580), (0.142, 0.040, 0.062), mat_idx=1)
    finalize_mesh(arm, slot_cols, "Hat_Helmet_JSR", bm, "02_Hair", [M_COL_BLK, M_VISOR], lambda co: {"Head": 1.0})

    # =========================================================
    # 03_Torso (12 parts: 4 Male Civ, 4 Female Civ, 4 Coalition)
    # =========================================================
    # --- MALE 80s/90s PRO & STREET ---
    # 1. Torso_M_PowerSuit (broad-shouldered 80s blazer + white shirt + tie)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.78)), 0.150, 0.106),
        (Vector((0, 0, 1.00)), 0.118, 0.088),
        (Vector((0, 0, 1.24)), 0.150, 0.102),
        (Vector((0, 0, 1.38)), 0.172, 0.090),
    ], segs=8, mat_idx=0)
    add_box(bm, Vector((0, -0.096, 1.29)), (0.068, 0.025, 0.16), mat_idx=1)
    add_box(bm, Vector((0, -0.106, 1.25)), (0.020, 0.015, 0.18), mat_idx=2)
    add_stylized_arms(arm, bm, 0.064, 0.054, 0.048, 1.0, mat_sleeve=0, mat_skin=3)
    finalize_mesh(arm, slot_cols, "Torso_M_PowerSuit", bm, "03_Torso",
                  [M_PRIMARY, M_SECOND, M_ACCENT, M_SKIN], make_torso_weight_fn(False))

    # 2. Torso_M_TrenchCoat (80s/90s belted knee-length trench coat)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.56)), 0.195, 0.152),
        (Vector((0, 0, 0.84)), 0.154, 0.112),
        (Vector((0, 0, 1.01)), 0.122, 0.092),
        (Vector((0, 0, 1.25)), 0.156, 0.105),
        (Vector((0, 0, 1.38)), 0.174, 0.094),
    ], segs=8, mat_idx=0)
    # Belt + collar lapels
    add_profile_loft(bm, [
        (Vector((0, 0, 0.98)), 0.128, 0.098),
        (Vector((0, 0, 1.03)), 0.128, 0.098),
    ], segs=8, mat_idx=2)
    add_box(bm, Vector((0, -0.096, 1.29)), (0.064, 0.025, 0.16), mat_idx=1)
    add_stylized_arms(arm, bm, 0.068, 0.058, 0.054, 1.0, mat_sleeve=0, mat_skin=3)
    finalize_mesh(arm, slot_cols, "Torso_M_TrenchCoat", bm, "03_Torso",
                  [M_PRIMARY, M_SECOND, M_ACCENT, M_SKIN], make_torso_weight_fn(True))

    # 3. Torso_M_Windbreaker (80s/90s color-blocked bomber/track jacket + popped collar)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.86)), 0.144, 0.098),
        (Vector((0, 0, 1.02)), 0.132, 0.096),
        (Vector((0, 0, 1.22)), 0.152, 0.104),
        (Vector((0, 0, 1.38)), 0.165, 0.090),
    ], segs=8, mat_idx=0)
    # Bold horizontal 90s chest stripe + popped collar
    add_profile_loft(bm, [
        (Vector((0, 0, 1.14)), 0.148, 0.103),
        (Vector((0, 0, 1.22)), 0.154, 0.106),
    ], segs=8, mat_idx=1)
    add_profile_loft(bm, [
        (Vector((0, 0.01, 1.36)), 0.072, 0.068),
        (Vector((0, 0.015, 1.45)), 0.080, 0.074),
    ], segs=8, mat_idx=2, cap_start=False, cap_end=False)
    add_stylized_arms(arm, bm, 0.066, 0.060, 0.072, 1.0, mat_sleeve=0, mat_skin=3, mat_cuff=2, mat_shoulder=1)
    finalize_mesh(arm, slot_cols, "Torso_M_Windbreaker", bm, "03_Torso",
                  [M_PRIMARY, M_SECOND, M_ACCENT, M_SKIN], make_torso_weight_fn(False))

    # 4. Torso_M_Hoodie (90s oversized streetwear hoodie)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.82)), 0.148, 0.100),
        (Vector((0, 0, 1.02)), 0.136, 0.096),
        (Vector((0, 0, 1.26)), 0.152, 0.104),
        (Vector((0, 0, 1.38)), 0.162, 0.092),
    ], segs=8, mat_idx=0)
    # Hood cowl around neck
    add_profile_loft(bm, [
        (Vector((0, 0.025, 1.35)), 0.084, 0.078),
        (Vector((0, 0.052, 1.42)), 0.090, 0.086),
    ], segs=8, mat_idx=1)
    add_box(bm, Vector((0, -0.095, 0.96)), (0.145, 0.032, 0.115), mat_idx=1)
    add_stylized_arms(arm, bm, 0.068, 0.064, 0.074, 1.0, mat_sleeve=0, mat_skin=2)
    finalize_mesh(arm, slot_cols, "Torso_M_Hoodie", bm, "03_Torso",
                  [M_PRIMARY, M_SECOND, M_SKIN], make_torso_weight_fn(False))

    # --- FEMALE 80s/90s PRO & STREET ---
    # 5. Torso_F_PowerBlazer (80s shoulder-padded blazer over turtleneck)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.80)), 0.150, 0.102),
        (Vector((0, 0, 0.90)), 0.138, 0.092),
        (Vector((0, 0, 1.02)), 0.096, 0.078),
        (Vector((0, 0, 1.24)), 0.128, 0.092),
        (Vector((0, 0, 1.38)), 0.148, 0.080),
    ], segs=8, mat_idx=0)
    add_box(bm, Vector((0, -0.084, 1.24)), (0.060, 0.022, 0.24), mat_idx=1)
    add_profile_loft(bm, [
        (Vector((0, 0, 1.36)), 0.044, 0.044),
        (Vector((0, 0, 1.415)), 0.042, 0.042),
    ], segs=8, mat_idx=1)
    add_stylized_arms(arm, bm, 0.056, 0.044, 0.040, 0.85, mat_sleeve=0, mat_skin=2)
    finalize_mesh(arm, slot_cols, "Torso_F_PowerBlazer", bm, "03_Torso",
                  [M_PRIMARY, M_SECOND, M_SKIN], make_torso_weight_fn(False))

    # 6. Torso_F_BoleroDress (SA1 reference orange dress + tan bolero!)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.56)), 0.220, 0.168),
        (Vector((0, 0, 0.82)), 0.168, 0.128),
        (Vector((0, 0, 0.90)), 0.138, 0.105),
        (Vector((0, 0, 1.02)), 0.090, 0.072),
        (Vector((0, 0, 1.24)), 0.122, 0.088),
        (Vector((0, 0, 1.38)), 0.130, 0.076),
    ], segs=8, mat_idx=0)
    add_profile_loft(bm, [
        (Vector((0, 0, 1.36)), 0.050, 0.048),
        (Vector((0, 0, 1.40)), 0.046, 0.044),
    ], segs=8, mat_idx=0)
    # Bolero jacket layer (1.14..1.385, slightly proud of dress torso so dress never clips through)
    add_profile_loft(bm, [
        (Vector((0, 0, 1.14)), 0.122, 0.092),
        (Vector((0, 0, 1.26)), 0.134, 0.098),
        (Vector((0, 0, 1.385)), 0.140, 0.086),
    ], segs=8, mat_idx=1)
    add_stylized_arms(arm, bm, 0.048, 0.040, 0.044, 0.85, mat_sleeve=1, mat_skin=2, mat_cuff=0)
    finalize_mesh(arm, slot_cols, "Torso_F_BoleroDress", bm, "03_Torso",
                  [M_PRIMARY, M_SECOND, M_SKIN], make_torso_weight_fn(True))

    # 7. Torso_F_ModDress (JSR dramatic bell-sleeve A-line dress)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.58)), 0.220, 0.168),
        (Vector((0, 0, 0.82)), 0.168, 0.128),
        (Vector((0, 0, 0.90)), 0.138, 0.105),
        (Vector((0, 0, 1.02)), 0.090, 0.072),
        (Vector((0, 0, 1.24)), 0.122, 0.088),
        (Vector((0, 0, 1.38)), 0.132, 0.076),
    ], segs=8, mat_idx=0)
    add_profile_loft(bm, [
        (Vector((0, 0, 1.35)), 0.068, 0.060),
        (Vector((0, 0, 1.40)), 0.054, 0.048),
    ], segs=8, mat_idx=1)
    add_stylized_arms(arm, bm, 0.048, 0.038, 0.102, 0.85, mat_sleeve=0, mat_skin=2)
    finalize_mesh(arm, slot_cols, "Torso_F_ModDress", bm, "03_Torso",
                  [M_PRIMARY, M_SECOND, M_SKIN], make_torso_weight_fn(True))

    # 8. Torso_F_StreetCrop (90s popped-collar cropped jacket + inner tee)
    bm = bmesh.new()
    # Inner waist/tee down to 0.86
    add_profile_loft(bm, [
        (Vector((0, 0, 0.86)), 0.138, 0.094),
        (Vector((0, 0, 1.03)), 0.090, 0.072),
        (Vector((0, 0, 1.38)), 0.118, 0.082),
    ], segs=8, mat_idx=1)
    # Cropped outer jacket (1.08..1.38)
    add_profile_loft(bm, [
        (Vector((0, 0, 1.08)), 0.112, 0.084),
        (Vector((0, 0, 1.25)), 0.132, 0.092),
        (Vector((0, 0, 1.38)), 0.142, 0.082),
    ], segs=8, mat_idx=0)
    add_profile_loft(bm, [
        (Vector((0, 0.01, 1.36)), 0.068, 0.064),
        (Vector((0, 0.014, 1.45)), 0.076, 0.070),
    ], segs=8, mat_idx=2, cap_start=False, cap_end=False)
    add_stylized_arms(arm, bm, 0.050, 0.044, 0.066, 0.85, mat_sleeve=0, mat_skin=3, mat_cuff=2)
    finalize_mesh(arm, slot_cols, "Torso_F_StreetCrop", bm, "03_Torso",
                  [M_PRIMARY, M_SECOND, M_ACCENT, M_SKIN], make_torso_weight_fn(False))

    # --- COALITION UNIFORMS (Bright Primary + Black Yoke + Gold Commbadge) ---
    def build_coalition_duty(name: str, is_female: bool, visible: bool = False):
        bm = bmesh.new()
        w_hem = 0.138 if is_female else 0.148
        w_hip = 0.130 if is_female else 0.140
        w_wst = 0.092 if is_female else 0.114
        w_chs = 0.132 if is_female else 0.150
        w_shd = 0.142 if is_female else 0.166
        # Black lower hem overlapping pants cleanly
        add_profile_loft(bm, [
            (Vector((0, 0, 0.79)), w_hem, 0.106),
            (Vector((0, 0, 0.91)), w_hip, 0.094),
        ], segs=8, mat_idx=0, cap_start=True, cap_end=False)
        # Bright primary division torso
        add_profile_loft(bm, [
            (Vector((0, 0, 0.91)), w_hip, 0.090),
            (Vector((0, 0, 1.04)), w_wst, 0.078),
            (Vector((0, 0, 1.28)), w_chs, 0.094),
        ], segs=8, mat_idx=1, cap_start=False, cap_end=False)
        # Black shoulder yoke + standing mandarin collar
        add_profile_loft(bm, [
            (Vector((0, 0, 1.28)), w_chs, 0.094),
            (Vector((0, 0, 1.38)), w_shd, 0.084),
            (Vector((0, 0, 1.39)), 0.052, 0.050),
            (Vector((0, 0, 1.44)), 0.048, 0.046),
        ], segs=8, mat_idx=0, cap_start=False, cap_end=True)
        # Gold commbadge + collar rank pips
        add_box(bm, Vector((0.056, -0.094, 1.245)), (0.024, 0.012, 0.032), mat_idx=2, rot_euler=(0, 0, -0.15))
        add_box(bm, Vector((-0.036, -0.048, 1.415)), (0.024, 0.010, 0.008), mat_idx=2)
        r_arm = (0.050, 0.040, 0.038, 0.85) if is_female else (0.062, 0.050, 0.045, 1.0)
        add_stylized_arms(arm, bm, r_arm[0], r_arm[1], r_arm[2], r_arm[3],
                          mat_sleeve=1, mat_skin=3, mat_cuff=0, mat_shoulder=0)
        finalize_mesh(arm, slot_cols, name, bm, "03_Torso",
                      [M_COL_BLK, M_COL_PRI, M_COL_GLD, M_SKIN], make_torso_weight_fn(False), visible=visible)

    build_coalition_duty("Torso_M_Coalition_Duty", is_female=False, visible=True)
    build_coalition_duty("Torso_F_Coalition_Duty", is_female=True,  visible=False)

    # 11. Torso_M_Coalition_Jumpsuit (DS9/VOY bright primary shoulder yoke + dark navy/black body)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.79)), 0.142, 0.098),
        (Vector((0, 0, 0.91)), 0.136, 0.090),
        (Vector((0, 0, 1.04)), 0.114, 0.080),
        (Vector((0, 0, 1.26)), 0.148, 0.096),
    ], segs=8, mat_idx=0, cap_start=True, cap_end=False)
    add_profile_loft(bm, [
        (Vector((0, 0, 1.26)), 0.148, 0.096),
        (Vector((0, 0, 1.38)), 0.166, 0.086),
    ], segs=8, mat_idx=1, cap_start=False, cap_end=False)
    add_profile_loft(bm, [
        (Vector((0, 0, 1.38)), 0.054, 0.052),
        (Vector((0, 0, 1.44)), 0.050, 0.048),
    ], segs=8, mat_idx=0, cap_start=False, cap_end=True)
    add_box(bm, Vector((0.058, -0.096, 1.245)), (0.024, 0.012, 0.032), mat_idx=2, rot_euler=(0, 0, -0.15))
    add_stylized_arms(arm, bm, 0.062, 0.050, 0.045, 1.0, mat_sleeve=0, mat_skin=3, mat_shoulder=1)
    finalize_mesh(arm, slot_cols, "Torso_M_Coalition_Jumpsuit", bm, "03_Torso",
                  [M_COL_BLK, M_COL_PRI, M_COL_GLD, M_SKIN], make_torso_weight_fn(False))

    # 12. Torso_F_Coalition_Dress (Bright primary knee-length officer tunic + black shoulder yoke)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.62)), 0.205, 0.156),
        (Vector((0, 0, 0.82)), 0.168, 0.126),
        (Vector((0, 0, 0.90)), 0.138, 0.104),
        (Vector((0, 0, 1.04)), 0.094, 0.076),
        (Vector((0, 0, 1.28)), 0.132, 0.094),
    ], segs=8, mat_idx=1, cap_start=True, cap_end=False)
    add_profile_loft(bm, [
        (Vector((0, 0, 1.28)), 0.132, 0.094),
        (Vector((0, 0, 1.38)), 0.142, 0.084),
        (Vector((0, 0, 1.39)), 0.052, 0.050),
        (Vector((0, 0, 1.44)), 0.048, 0.046),
    ], segs=8, mat_idx=0, cap_start=False, cap_end=True)
    add_box(bm, Vector((0.056, -0.094, 1.245)), (0.024, 0.012, 0.032), mat_idx=2, rot_euler=(0, 0, -0.15))
    add_box(bm, Vector((-0.036, -0.048, 1.415)), (0.024, 0.010, 0.008), mat_idx=2)
    add_stylized_arms(arm, bm, 0.050, 0.040, 0.038, 0.85, mat_sleeve=1, mat_skin=3, mat_cuff=0, mat_shoulder=0)
    finalize_mesh(arm, slot_cols, "Torso_F_Coalition_Dress", bm, "03_Torso",
                  [M_COL_BLK, M_COL_PRI, M_COL_GLD, M_SKIN], make_torso_weight_fn(True))

    # =========================================================
    # 04_Legs (7 parts — smooth hip/thigh join, zero hip notch)
    # =========================================================
    def add_pelvis_envelope(bm, rx_bot=0.148, rx_mid=0.156, rx_top=0.132, ry=0.094, z_bot=0.79, z_top=0.94, mat_idx=0):
        add_profile_loft(bm, [
            (Vector((0, 0, z_bot)), rx_bot, ry * 0.96),
            (Vector((0, 0, (z_bot + z_top) * 0.45)), rx_mid, ry),
            (Vector((0, 0, z_top)), rx_top, ry * 0.90),
        ], segs=10, mat_idx=mat_idx)

    def leg_pts(side: str, x_inward_shift: float = 0.015):
        sign = 1.0 if side == "L" else -1.0
        th_h = arm.data.bones[f"Thigh.{side}"].head_local.copy()
        th_h_in = th_h + Vector((-sign * x_inward_shift, 0, -0.01))
        th_t = arm.data.bones[f"Thigh.{side}"].tail_local.copy()
        sh_h = arm.data.bones[f"Shin.{side}"].head_local.copy()
        sh_t = arm.data.bones[f"Shin.{side}"].tail_local.copy()
        return th_h_in, th_t, sh_h, sh_t

    # 1. Legs_M_PleatedSlacks (doubles as Coalition navy pants)
    bm = bmesh.new()
    add_pelvis_envelope(bm, 0.122, 0.126, 0.112, 0.078, 0.79, 0.92, mat_idx=0)
    for side in ("L", "R"):
        th_h, th_t, sh_h, sh_t = leg_pts(side, 0.024)
        add_bone_loft(bm, [
            (th_h, 0.060, 0.064),
            (th_t, 0.056, 0.056),
            (sh_h.lerp(sh_t, 0.92), 0.054, 0.054),
        ], segs=6, mat_idx=0)
    finalize_mesh(arm, slot_cols, "Legs_M_PleatedSlacks", bm, "04_Legs",
                  [M_COL_NVY], make_legs_weight_fn(False), visible=True)

    # 2. Legs_M_BaggyStreet (90s / JSR bell-flared cargo pants)
    bm = bmesh.new()
    add_pelvis_envelope(bm, 0.122, 0.126, 0.112, 0.078, 0.79, 0.92, mat_idx=0)
    for side in ("L", "R"):
        th_h, th_t, sh_h, sh_t = leg_pts(side, 0.024)
        add_bone_loft(bm, [
            (th_h, 0.064, 0.066),
            (th_t, 0.064, 0.064),
            (sh_h.lerp(sh_t, 0.88), 0.114, 0.114),
        ], segs=6, mat_idx=0)
    finalize_mesh(arm, slot_cols, "Legs_M_BaggyStreet", bm, "04_Legs",
                  [M_PANTS], make_legs_weight_fn(False))

    # 3. Legs_M_Shorts (90s casual shorts + skin legs)
    bm = bmesh.new()
    add_pelvis_envelope(bm, 0.122, 0.126, 0.112, 0.078, 0.79, 0.92, mat_idx=0)
    for side in ("L", "R"):
        th_h, th_t, sh_h, sh_t = leg_pts(side, 0.024)
        add_bone_loft(bm, [
            (th_h, 0.062, 0.064),
            (th_h.lerp(th_t, 0.85), 0.072, 0.072),
        ], segs=6, mat_idx=0)
        add_bone_loft(bm, [
            (th_h.lerp(th_t, 0.80), 0.052, 0.052),
            (sh_h.lerp(sh_t, 0.45), 0.050, 0.050),
            (sh_t, 0.036, 0.036),
        ], segs=6, mat_idx=1)
    finalize_mesh(arm, slot_cols, "Legs_M_Shorts", bm, "04_Legs",
                  [M_PANTS, M_SKIN], make_legs_weight_fn(False))

    # 4. Legs_F_PencilSkirt (80s/90s knee-length skirt + slender legs)
    bm = bmesh.new()
    add_profile_loft(bm, [
        (Vector((0, 0, 0.50)), 0.158, 0.118),
        (Vector((0, 0, 0.72)), 0.146, 0.108),
        (Vector((0, 0, 0.93)), 0.120, 0.086),
    ], segs=8, mat_idx=0)
    for side in ("L", "R"):
        th_h, th_t, sh_h, sh_t = leg_pts(side, 0.032)
        add_bone_loft(bm, [
            (th_h, 0.048, 0.048),
            (th_t, 0.040, 0.040),
            (sh_h.lerp(sh_t, 0.45), 0.044, 0.044),
            (sh_t, 0.030, 0.030),
        ], segs=6, mat_idx=1)
    finalize_mesh(arm, slot_cols, "Legs_F_PencilSkirt", bm, "04_Legs",
                  [M_PANTS, M_SKIN], make_legs_weight_fn(True))

    # 5. Legs_F_SlenderLegs (slender legs/tights for ModDress, BoleroDress, Coalition_Dress)
    bm = bmesh.new()
    add_pelvis_envelope(bm, 0.098, 0.104, 0.094, 0.065, 0.81, 0.91, mat_idx=0)
    for side in ("L", "R"):
        th_h, th_t, sh_h, sh_t = leg_pts(side, 0.032)
        add_bone_loft(bm, [
            (th_h, 0.048, 0.048),
            (th_t, 0.040, 0.040),
            (sh_h.lerp(sh_t, 0.45), 0.044, 0.044),
            (sh_t, 0.030, 0.030),
        ], segs=6, mat_idx=0)
    finalize_mesh(arm, slot_cols, "Legs_F_SlenderLegs", bm, "04_Legs",
                  [M_SKIN], make_legs_weight_fn(False))

    # 6. Legs_F_FittedTrousers (sleek tailored pants — doubles as female Coalition navy pants)
    bm = bmesh.new()
    add_pelvis_envelope(bm, 0.118, 0.122, 0.102, 0.076, 0.79, 0.92, mat_idx=0)
    for side in ("L", "R"):
        th_h, th_t, sh_h, sh_t = leg_pts(side, 0.025)
        add_bone_loft(bm, [
            (th_h, 0.056, 0.058),
            (th_t, 0.048, 0.048),
            (sh_h.lerp(sh_t, 0.92), 0.048, 0.048),
        ], segs=6, mat_idx=0)
    finalize_mesh(arm, slot_cols, "Legs_F_FittedTrousers", bm, "04_Legs",
                  [M_COL_NVY], make_legs_weight_fn(False))

    # 7. Legs_F_BellBottoms (JSR/90s dramatic bell-bottoms)
    bm = bmesh.new()
    add_pelvis_envelope(bm, 0.118, 0.122, 0.102, 0.076, 0.79, 0.92, mat_idx=0)
    for side in ("L", "R"):
        th_h, th_t, sh_h, sh_t = leg_pts(side, 0.025)
        add_bone_loft(bm, [
            (th_h, 0.056, 0.058),
            (th_t, 0.046, 0.046),
            (sh_h.lerp(sh_t, 0.88), 0.118, 0.118),
        ], segs=6, mat_idx=0)
    finalize_mesh(arm, slot_cols, "Legs_F_BellBottoms", bm, "04_Legs",
                  [M_PANTS], make_legs_weight_fn(False))

    # =========================================================
    # 05_Shoes (4 unisex parts)
    # =========================================================
    # 1. Shoes_ChunkySneakers
    bm = bmesh.new()
    for sign in (1, -1):
        cx = sign * 0.10
        add_box(bm, Vector((cx, -0.058, 0.024)), (0.112, 0.255, 0.048), mat_idx=1)
        add_box(bm, Vector((cx, -0.048, 0.074)), (0.102, 0.220, 0.064), mat_idx=0)
        add_box(bm, Vector((cx, -0.155, 0.056)), (0.098, 0.068, 0.048), mat_idx=1, rot_euler=(0.25, 0, 0))
    finalize_mesh(arm, slot_cols, "Shoes_ChunkySneakers", bm, "05_Shoes", [M_SHOES, M_SOLE], w_shoes)

    # 2. Shoes_DressLoafers
    bm = bmesh.new()
    for sign in (1, -1):
        cx = sign * 0.10
        add_box(bm, Vector((cx, -0.055, 0.015)), (0.088, 0.235, 0.030), mat_idx=0)
        add_box(bm, Vector((cx, -0.050, 0.048)), (0.084, 0.215, 0.046), mat_idx=0)
        add_box(bm, Vector((cx, -0.145, 0.036)), (0.072, 0.055, 0.030), mat_idx=0, rot_euler=(0.2, 0, 0))
    finalize_mesh(arm, slot_cols, "Shoes_DressLoafers", bm, "05_Shoes", [M_SHOES], w_shoes)

    # 3. Shoes_CoalitionBoots
    bm = bmesh.new()
    for sign in (1, -1):
        cx = sign * 0.10
        add_box(bm, Vector((cx, -0.055, 0.020)), (0.102, 0.242, 0.040), mat_idx=0)
        add_box(bm, Vector((cx, -0.045, 0.068)), (0.096, 0.214, 0.062), mat_idx=0)
        add_profile_loft(bm, [
            (Vector((cx, 0.015, 0.085)), 0.068, 0.070),
            (Vector((cx, 0.015, 0.240)), 0.072, 0.074),
        ], segs=8, mat_idx=0)
    finalize_mesh(arm, slot_cols, "Shoes_CoalitionBoots", bm, "05_Shoes", [M_COL_BLK], w_shoes, visible=True)

    # 4. Shoes_Flats
    bm = bmesh.new()
    for sign in (1, -1):
        cx = sign * 0.10
        add_box(bm, Vector((cx, -0.052, 0.014)), (0.080, 0.215, 0.028), mat_idx=0)
        add_box(bm, Vector((cx, -0.052, 0.038)), (0.076, 0.200, 0.032), mat_idx=0)
    finalize_mesh(arm, slot_cols, "Shoes_Flats", bm, "05_Shoes", [M_SHOES], w_shoes)

    # =========================================================
    # 06_Accessories (6 unisex parts)
    # =========================================================
    # 1. Acc_Glasses_80s
    bm = bmesh.new()
    for side in (-1, 1):
        add_box(bm, Vh(side * 0.035, -0.091, 1.576), (0.034, 0.008, 0.024), mat_idx=0)
    add_box(bm, Vh(0, -0.091, 1.582), (0.022, 0.008, 0.006), mat_idx=0)
    finalize_mesh(arm, slot_cols, "Acc_Glasses_80s", bm, "06_Accessories", [M_COL_BLK], lambda co: {"Head": 1.0})

    # 2. Acc_Visor_JSR
    bm = bmesh.new()
    add_box(bm, Vh(0, -0.093, 1.576), (0.146, 0.022, 0.030), mat_idx=0)
    finalize_mesh(arm, slot_cols, "Acc_Visor_JSR", bm, "06_Accessories", [M_VISOR], lambda co: {"Head": 1.0})

    # 3. Acc_Headphones (90s / JSR chunky cans)
    bm = bmesh.new()
    for side in (-1, 1):
        add_box(bm, Vh(side * 0.098, 0.008, 1.574), (0.034, 0.066, 0.074), mat_idx=0)
        add_box(bm, Vh(side * 0.112, 0.008, 1.574), (0.014, 0.042, 0.050), mat_idx=1)
    add_profile_loft(bm, [
        (Vh(0, 0.008, 1.688), 0.090, 0.022),
        (Vh(0, 0.008, 1.706), 0.083, 0.022),
    ], segs=8, mat_idx=0)
    finalize_mesh(arm, slot_cols, "Acc_Headphones", bm, "06_Accessories", [M_COL_BLK, M_ACCENT], lambda co: {"Head": 1.0})

    # 4. Acc_Briefcase (Hand.R)
    hr_t = arm.data.bones["Hand.R"].tail_local.copy()
    bm = bmesh.new()
    add_box(bm, hr_t + Vector((-0.04, 0.0, -0.14)), (0.058, 0.255, 0.195), mat_idx=0)
    add_box(bm, hr_t + Vector((-0.02, 0.0, -0.02)), (0.020, 0.095, 0.038), mat_idx=1)
    finalize_mesh(arm, slot_cols, "Acc_Briefcase", bm, "06_Accessories", [M_ACCENT, M_COL_BLK], lambda co: {"Hand.R": 1.0})

    # 5. Acc_Handbag (Hand.L)
    hl_t = arm.data.bones["Hand.L"].tail_local.copy()
    bm = bmesh.new()
    add_box(bm, hl_t + Vector((0.03, 0.0, -0.11)), (0.055, 0.175, 0.135), mat_idx=0)
    add_box(bm, hl_t + Vector((0.015, 0.0, -0.01)), (0.018, 0.085, 0.055), mat_idx=1)
    finalize_mesh(arm, slot_cols, "Acc_Handbag", bm, "06_Accessories", [M_ACCENT, M_COL_BLK], lambda co: {"Hand.L": 1.0})

    # 6. Acc_PADD (Coalition datapad on Hand.R)
    bm = bmesh.new()
    add_box(bm, hr_t + Vector((-0.01, -0.04, -0.02)), (0.016, 0.11, 0.15), mat_idx=0, rot_euler=(0.3, 0.4, 0.0))
    add_box(bm, hr_t + Vector((-0.02, -0.045, -0.02)), (0.008, 0.085, 0.115), mat_idx=1, rot_euler=(0.3, 0.4, 0.0))
    finalize_mesh(arm, slot_cols, "Acc_PADD", bm, "06_Accessories", [M_COL_BLK, M_VISOR], lambda co: {"Hand.R": 1.0}, visible=True)

    return slot_cols


# ---------------------------------------------------------------------------
# Basic PS2 Animations (Idle, Walk, Talk)
# ---------------------------------------------------------------------------
def build_animations(arm: bpy.types.Object) -> None:
    bpy.context.scene.render.fps = 24
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    def reset_pose():
        for pb in arm.pose.bones:
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = (0.0, 0.0, 0.0)
            pb.location = (0.0, 0.0, 0.0)

    def set_world_rot(bname: str, rx: float, ry: float, rz: float):
        """Apply world-space XYZ Euler rotation cleanly regardless of bone roll."""
        pb = arm.pose.bones[bname]
        m_rest = pb.bone.matrix_local.to_3x3()
        r_world = Euler((rx, ry, rz), "XYZ").to_matrix()
        r_local = m_rest.inverted() @ r_world @ m_rest
        pb.rotation_euler = r_local.to_euler("XYZ")

    def key_bones(bones: list[str], frame: int, include_loc: bool = False):
        for bname in bones:
            pb = arm.pose.bones[bname]
            pb.keyframe_insert(data_path="rotation_euler", frame=frame)
            if include_loc:
                pb.keyframe_insert(data_path="location", frame=frame)

    def finalize_action(act_name: str, end_frame: int):
        act = arm.animation_data.action
        act.name = act_name
        track = arm.animation_data.nla_tracks.new()
        track.name = act_name
        strip = track.strips.new(act_name, start=1, action=act)
        strip.action_frame_start = 1
        strip.action_frame_end = end_frame
        track.mute = (act_name != "Idle")
        arm.animation_data.action = None

    arm.animation_data_create()

    # ---------------------------------------------------------
    # 1. IDLE (frames 1..49 — relaxed symmetric arms + subtle breathing)
    # ---------------------------------------------------------
    reset_pose()
    act_idle = bpy.data.actions.new("Idle")
    arm.animation_data.action = act_idle
    idle_bones = [
        "Hips", "Spine", "Chest", "Neck", "Head",
        "UpperArm.L", "Forearm.L", "UpperArm.R", "Forearm.R",
        "Thigh.L", "Shin.L", "Thigh.R", "Shin.R",
    ]
    for f, breath, sway in [(1, 0.0, 0.0), (25, 1.0, 1.0), (49, 0.0, 0.0)]:
        reset_pose()
        arm.pose.bones["Hips"].location = (0.0, 0.0, -0.008 * breath)
        set_world_rot("Spine", 0.03 * breath, 0.0, 0.03 * sway)
        set_world_rot("Chest", 0.04 * breath, 0.0, -0.02 * sway)
        set_world_rot("Head", -0.03 * breath, 0.0, 0.08 * sway)
        # World +Y lowers .L arm, -Y lowers .R arm symmetrically (~34 deg down)
        set_world_rot("UpperArm.L", -0.06,  0.58 + 0.03 * breath, 0.0)
        set_world_rot("Forearm.L",  -0.18,  0.04, 0.0)
        set_world_rot("UpperArm.R", -0.06, -0.58 - 0.03 * breath, 0.0)
        set_world_rot("Forearm.R",  -0.18, -0.04, 0.0)
        key_bones(idle_bones, f, include_loc=True)
    finalize_action("Idle", 49)

    # ---------------------------------------------------------
    # 2. WALK (frames 1..25 — crisp Dreamcast/PS2 stride)
    # ---------------------------------------------------------
    reset_pose()
    act_walk = bpy.data.actions.new("Walk")
    arm.animation_data.action = act_walk
    walk_bones = [
        "Hips", "Spine", "Chest", "Head",
        "UpperArm.L", "Forearm.L", "UpperArm.R", "Forearm.R",
        "Thigh.L", "Shin.L", "Foot.L", "Thigh.R", "Shin.R", "Foot.R",
    ]
    walk_frames = [
        # f, hip_z, hip_rotZ, thL_x, shL_x, ftL_x, thR_x, shR_x, ftR_x, armL_x, faL_x, armR_x, faR_x
        (1,  -0.020,  0.10, -0.46,  0.12,  0.16,  0.40,  0.28, -0.22,  0.38, -0.20, -0.44, -0.40),
        (7,   0.018,  0.00,  0.05,  0.10,  0.00, -0.28,  0.70,  0.08,  0.00, -0.22,  0.00, -0.22),
        (13, -0.020, -0.10,  0.40,  0.28, -0.22, -0.46,  0.12,  0.16, -0.44, -0.40,  0.38, -0.20),
        (19,  0.018,  0.00, -0.28,  0.70,  0.08,  0.05,  0.10,  0.00,  0.00, -0.22,  0.00, -0.22),
        (25, -0.020,  0.10, -0.46,  0.12,  0.16,  0.40,  0.28, -0.22,  0.38, -0.20, -0.44, -0.40),
    ]
    for f, hz, hrz, thL, shL, ftL, thR, shR, ftR, aL, faL, aR, faR in walk_frames:
        reset_pose()
        arm.pose.bones["Hips"].location = (0.0, 0.0, hz)
        set_world_rot("Hips",  0.04, 0.0,  hrz)
        set_world_rot("Spine", 0.03, 0.0, -hrz * 0.6)
        set_world_rot("Chest", 0.03, 0.0, -hrz * 0.9)
        set_world_rot("Head", -0.04, 0.0,  hrz * 0.3)
        set_world_rot("Thigh.L", thL, 0.0, 0.0)
        set_world_rot("Shin.L",  shL, 0.0, 0.0)
        set_world_rot("Foot.L",  ftL, 0.0, 0.0)
        set_world_rot("Thigh.R", thR, 0.0, 0.0)
        set_world_rot("Shin.R",  shR, 0.0, 0.0)
        set_world_rot("Foot.R",  ftR, 0.0, 0.0)
        set_world_rot("UpperArm.L", aL,  0.55, 0.0)
        set_world_rot("Forearm.L",  faL, 0.0,  0.0)
        set_world_rot("UpperArm.R", aR, -0.55, 0.0)
        set_world_rot("Forearm.R",  faR, 0.0,  0.0)
        key_bones(walk_bones, f, include_loc=True)
    finalize_action("Walk", 25)

    # ---------------------------------------------------------
    # 3. TALK (frames 1..49 — animated hand gestures + nods)
    # ---------------------------------------------------------
    reset_pose()
    act_talk = bpy.data.actions.new("Talk")
    arm.animation_data.action = act_talk
    talk_bones = [
        "Hips", "Spine", "Chest", "Neck", "Head",
        "UpperArm.L", "Forearm.L", "Hand.L", "UpperArm.R", "Forearm.R", "Hand.R",
    ]
    talk_frames = [
        (1,  0.00,  0.00,  0.00, -0.15, -0.45, -0.25, -0.50),
        (13, 0.06, -0.05,  0.08, -0.35, -0.85, -0.15, -0.35),
        (25, -0.04, 0.06, -0.06, -0.15, -0.40, -0.35, -0.85),
        (37, 0.05,  0.02,  0.10, -0.30, -0.75, -0.25, -0.60),
        (49, 0.00,  0.00,  0.00, -0.15, -0.45, -0.25, -0.50),
    ]
    for f, hd_x, hd_z, ch_z, aL_x, faL_x, aR_x, faR_x in talk_frames:
        reset_pose()
        set_world_rot("Chest", 0.04, 0.0, ch_z)
        set_world_rot("Head",  hd_x, 0.0, hd_z)
        set_world_rot("UpperArm.L", aL_x,  0.52, -0.12)
        set_world_rot("Forearm.L",  faL_x, 0.0,   0.25)
        set_world_rot("Hand.L",     0.0,   0.0,   0.18)
        set_world_rot("UpperArm.R", aR_x, -0.52,  0.12)
        set_world_rot("Forearm.R",  faR_x, 0.0,  -0.25)
        set_world_rot("Hand.R",     0.0,   0.0,  -0.18)
        key_bones(talk_bones, f, include_loc=False)
    finalize_action("Talk", 49)

    reset_pose()
    bpy.ops.object.mode_set(mode="OBJECT")


def verify_weights(slot_cols: dict) -> list[str]:
    issues = []
    for col in slot_cols.values():
        for obj in col.objects:
            if obj.type != "MESH":
                continue
            unweighted = sum(1 for v in obj.data.vertices if len(v.groups) == 0)
            if unweighted > 0:
                issues.append(f"{obj.name}: {unweighted} unweighted verts")
    return issues


def set_preset_visibility(slot_cols: dict, visible_names: set[str]) -> None:
    for col in slot_cols.values():
        for obj in col.objects:
            vis = obj.name in visible_names
            obj.hide_viewport = not vis
            obj.hide_render = not vis


def export_glb(arm: bpy.types.Object) -> None:
    # Ensure pose is clean at frame 1 before export
    bpy.context.scene.frame_set(1)
    arm.data.pose_position = "POSE"
    bpy.ops.export_scene.gltf(
        filepath=str(GLB_PATH),
        export_format="GLB",
        use_visible=False,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_materials="EXPORT",
        export_yup=True,
        export_def_bones=False,
    )
    print(f"Exported {GLB_PATH}")


def main() -> None:
    MODEL_DIR.mkdir(parents=True, exist_ok=True)
    clean_scene()
    arm = build_rig()
    slot_cols = build_all_parts(arm)
    build_animations(arm)

    issues = verify_weights(slot_cols)
    if issues:
        print("WEIGHT ISSUES:", issues)
    else:
        total_parts = sum(len(c.objects) for c in slot_cols.values())
        print(f"Verified {total_parts} modular meshes on NPC_Rig: zero unweighted verts!")

    # Save .blend with clean Male Coalition Officer preset visible in Idle
    set_preset_visibility(slot_cols, {
        "Head_M_Base", "Hair_Slicked", "Torso_M_Coalition_Duty",
        "Legs_M_PleatedSlacks", "Shoes_CoalitionBoots", "Acc_PADD",
    })
    bpy.context.scene.frame_set(1)
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH))
    print(f"Saved {BLEND_PATH}")
    export_glb(arm)


if __name__ == "__main__":
    main()
