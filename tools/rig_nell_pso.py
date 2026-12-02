"""Rig + animate + export the Nell PSO/P3 test for Godot.
blender -b assets/models/nell_pso/nell_pso.blend --python tools/rig_nell_pso.py
Writes assets/models/nell_pso/nell_pso.glb (Idle, Walk) and nell_pso_rigged.blend
"""
import math, os
import bpy
import numpy as np
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets/models/nell_pso")
col = bpy.data.collections["SK_Nell"]
body, skirt = bpy.data.objects["Nell_Body"], bpy.data.objects["Nell_Skirt"]
head, hair = bpy.data.objects["Nell_Head"], bpy.data.objects["Nell_Hair"]
shoes = {1: bpy.data.objects["Nell_Shoe_R"], -1: bpy.data.objects["Nell_Shoe_L"]}  # name R = +X side
bpy.data.objects.remove(bpy.data.objects["ground"], do_unlink=True)


def arm_path(side):  # same numbers as build_nell_pso.arm()
    S = Vector((side * 0.138, 0.004, 1.282))
    E = S + Vector((side * 0.16, 0.02, -1)).normalized() * 0.27
    W = E + Vector((side * 0.07, -0.12, -1)).normalized() * 0.245
    T = W + Vector((side * 0.02, -0.07, -1)).normalized() * 0.20
    return S, E, W, T


legx = lambda side, z: side * (0.082 + (z - 0.5) * 0.012)
LR = {1: "L", -1: "R"}  # she faces -Y, so her left is +X

# ----------------------------------------------------------------------------- armature
ad = bpy.data.armatures.new("Nell_Rig")
rig = bpy.data.objects.new("Nell_Rig", ad)
col.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
eb = ad.edit_bones


def bone(name, h, t, parent=None, connect=False):
    b = eb.new(name); b.head = h; b.tail = t; b.roll = 0
    if parent:
        b.parent = eb[parent]; b.use_connect = connect
    return b


bone("Hips", (0, 0.004, 0.90), (0, 0.004, 1.00))
bone("Spine", (0, 0.004, 1.00), (0, 0.0, 1.15), "Hips", True)
bone("Chest", (0, 0.0, 1.15), (0, 0.006, 1.36), "Spine", True)
bone("Neck", (0, 0.010, 1.38), (0, 0.012, 1.45), "Chest")
bone("Head", (0, 0.012, 1.45), (0, 0.012, 1.70), "Neck", True)
for side in (1, -1):
    s = LR[side]
    S, E, W, T = arm_path(side)
    bone(f"Shoulder.{s}", (side * 0.03, 0.004, 1.33), S, "Chest")
    bone(f"UpperArm.{s}", S, E, f"Shoulder.{s}", True)
    bone(f"LowerArm.{s}", E, W, f"UpperArm.{s}", True)
    bone(f"Hand.{s}", W, W + (T - W) * 0.85, f"LowerArm.{s}", True)
    bone(f"Thigh.{s}", (legx(side, 0.90), 0.004, 0.90), (legx(side, 0.47), 0.0, 0.47), "Hips")
    bone(f"Shin.{s}", (legx(side, 0.47), 0.0, 0.47), (legx(side, 0.08), 0.004, 0.08), f"Thigh.{s}", True)
    bone(f"Foot.{s}", (legx(side, 0.08), 0.004, 0.08), (legx(side, 0.03), -0.13, 0.02), f"Shin.{s}", True)
bpy.ops.object.mode_set(mode="OBJECT")

# ----------------------------------------------------------------------------- skinning
for o in bpy.context.scene.objects:
    o.select_set(False)
body.select_set(True); rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
assert len(body.vertex_groups) > 5, "heat weighting failed"


def rigid(obj, bone_name):
    obj.parent = rig
    vg = obj.vertex_groups.new(name=bone_name)
    vg.add(range(len(obj.data.vertices)), 1.0, "REPLACE")
    m = obj.modifiers.new("Armature", "ARMATURE"); m.object = rig


rigid(head, "Head"); rigid(hair, "Head")
for side, sh in shoes.items():
    rigid(sh, f"Foot.{LR[side]}")

# skirt: hangs from the hips, its lower half follows the thigh on its own side
skirt.parent = rig
groups = {n: skirt.vertex_groups.new(name=n) for n in ("Hips", "Thigh.L", "Thigh.R")}
for v in skirt.data.vertices:
    x, z = v.co.x, v.co.z
    follow = min(max((0.92 - z) / 0.40, 0), 1) * min(abs(x) / 0.16, 1) * 0.55
    groups["Hips"].add([v.index], 1 - follow, "REPLACE")
    if follow > 0:
        groups["Thigh.L" if x > 0 else "Thigh.R"].add([v.index], follow, "REPLACE")
m = skirt.modifiers.new("Armature", "ARMATURE"); m.object = rig

# ----------------------------------------------------------------------------- animation
pb = rig.pose.bones
for b in pb:
    b.rotation_mode = "XYZ"
rig.animation_data_create()


def key(frame, poses, loc=None):
    for b in pb:
        b.rotation_euler = (0, 0, 0); b.location = (0, 0, 0)
    for name, rot in poses.items():
        pb[name].rotation_euler = [math.radians(a) for a in rot]
    if loc:
        pb["Hips"].location = loc
    for b in pb:
        b.keyframe_insert("rotation_euler", frame=frame)
        b.keyframe_insert("location", frame=frame)


def make_action(name, frames):
    act = bpy.data.actions.new(name); act.use_fake_user = True
    rig.animation_data.action = act
    for f, poses, loc in frames:
        key(f, poses, loc)
    return act


# Idle: 2 s breathing, slight weight shift and head drift
idle = []
for i, f in enumerate((1, 16, 31, 46, 61)):
    p = math.sin(i / 4 * 2 * math.pi)
    idle.append((f, {
        "Chest": (p * 1.5, 0, 0), "Head": (-p * 1.2, p * 1.5, 0), "Spine": (0, 0, p * 1.0),
        "UpperArm.L": (p * 1.5, 0, 0), "UpperArm.R": (-p * 1.5, 0, 0),
        "LowerArm.L": (-6, 0, 0), "LowerArm.R": (-6, 0, 0),
    }, (0, 0, -0.004 * (1 + p) * 0.5)))
make_action("Idle", idle)

# Walk: 1 s cycle (30 frames at 30 fps), contact -> passing -> contact
walk = []
for i in range(9):
    f = 1 + i * 30 / 8
    ph = i / 8 * 2 * math.pi
    sw = math.sin(ph)
    kneeL = max(0.0, -math.sin(ph - 0.6)) * 35 + 4
    kneeR = max(0.0, math.sin(ph - 0.6)) * 35 + 4
    walk.append((f, {
        "Thigh.L": (-sw * 24, 0, 0), "Thigh.R": (sw * 24, 0, 0),
        "Shin.L": (kneeL, 0, 0), "Shin.R": (kneeR, 0, 0),
        "Foot.L": (-sw * 8, 0, 0), "Foot.R": (sw * 8, 0, 0),
        "UpperArm.L": (sw * 14, 0, 0), "UpperArm.R": (-sw * 14, 0, 0),
        "LowerArm.L": (-10 + sw * 6, 0, 0), "LowerArm.R": (-10 - sw * 6, 0, 0),
        "Spine": (0, 0, sw * 4), "Chest": (3, 0, -sw * 6), "Head": (-2, 0, sw * 2),
    }, (0, 0, -0.018 * abs(math.cos(ph)))))
make_action("Walk", walk)
rig.animation_data.action = None
scn = bpy.context.scene
scn.render.fps = 30
scn.frame_start, scn.frame_end = 1, 61

# ----------------------------------------------------------------------------- export
for o in (body, skirt, head, hair, *shoes.values()):
    ca = o.data.color_attributes.get("ps2_light")
    if ca:
        o.data.color_attributes.active_color = ca
for o in bpy.context.scene.objects:
    o.select_set(o.name in col.all_objects)
glb = os.path.join(OUT, "nell_pso.glb")
kw = dict(filepath=glb, export_format="GLB", use_selection=True, export_animations=True,
          export_animation_mode="ACTIONS", export_skins=True, export_apply=False)
try:
    bpy.ops.export_scene.gltf(**kw, export_vertex_color="ACTIVE")
except TypeError:
    bpy.ops.export_scene.gltf(**kw, export_colors=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "nell_pso_rigged.blend"))
print("EXPORTED", glb, os.path.getsize(glb))
