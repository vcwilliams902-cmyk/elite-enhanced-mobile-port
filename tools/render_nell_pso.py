"""Beauty renders of the Nell PSO/P3 style test.
blender -b assets/models/nell_pso/nell_pso.blend --python tools/render_nell_pso.py
Writes docs/screens/nell_pso/turnaround.png and face.png
"""
import math, os
import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs/screens/nell_pso")
src = bpy.data.collections["SK_Nell"]
bpy.data.objects["ground"].hide_render = True

scn = bpy.data.scenes.new("beauty")
for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
    try:
        scn.render.engine = eng
        break
    except TypeError:
        pass
scn.view_settings.view_transform = "Standard"
scn.world = bpy.data.worlds.new("w")
scn.world.use_nodes = True
bg = next(n for n in scn.world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs[0].default_value = (0.80, 0.80, 0.78, 1)
bg.inputs[1].default_value = 0.55

floor = bpy.data.objects["ground"].copy()
floor.hide_render = False
floor.scale = (3, 1.5, 1)
mat = bpy.data.materials.new("floor"); mat.use_nodes = True
next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (0.75, 0.75, 0.73, 1)
floor.data = floor.data.copy(); floor.data.materials.clear(); floor.data.materials.append(mat)
scn.collection.objects.link(floor)


def light(name, kind, energy, rot, color):
    ld = bpy.data.lights.new(name, kind); ld.energy = energy; ld.color = color
    if kind == "SUN":
        ld.angle = math.radians(8)
    ob = bpy.data.objects.new(name, ld); ob.rotation_euler = [math.radians(a) for a in rot]
    scn.collection.objects.link(ob)


light("key", "SUN", 3.2, (50, 0, -35), (1.0, 0.95, 0.88))
light("fill", "SUN", 0.9, (65, 0, 140), (0.8, 0.86, 1.0))
light("rim", "SUN", 1.6, (110, 0, 180), (1.0, 1.0, 1.0))


def inst(x, rot_z, y=0.0):
    e = bpy.data.objects.new(f"inst_{x}", None)
    e.instance_type = "COLLECTION"; e.instance_collection = src
    e.location = (x, y, 0); e.rotation_euler = (0, 0, math.radians(rot_z))
    scn.collection.objects.link(e)
    return e


def cam(loc, target, ortho_scale=None, lens=50):
    cd = bpy.data.cameras.new("c")
    if ortho_scale:
        cd.type = "ORTHO"; cd.ortho_scale = ortho_scale
    else:
        cd.lens = lens
    c = bpy.data.objects.new("c", cd); c.location = loc
    c.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scn.collection.objects.link(c); scn.camera = c
    return c


def render(path, w, h):
    scn.render.resolution_x, scn.render.resolution_y = w, h
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True, scene=scn.name)


# turnaround: front, 3/4, side (facing left like the ref sheet), back
insts = [inst(-1.2, 0), inst(-0.4, -35), inst(0.4, -90), inst(1.2, 180)]
c = cam((0, -12, 0.95), (0, 0, 0.88), ortho_scale=3.3)
render(os.path.join(OUT, "turnaround.png"), 1600, 1000)

# face: front and 3/4
for e in insts:
    bpy.data.objects.remove(e)
inst(-0.13, 0); inst(0.13, -30)
scn.collection.objects.unlink(c)
cam((0, -6, 1.54), (0, 0, 1.53), ortho_scale=0.42)
render(os.path.join(OUT, "face.png"), 1000, 600)
print("RENDERED")
