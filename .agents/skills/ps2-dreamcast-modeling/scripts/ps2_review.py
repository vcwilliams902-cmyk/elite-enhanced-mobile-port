"""ps2_review: one image that shows every side of an asset, so nothing is judged from the front only.

    path = ps2_review.sheet(objects, "/tmp/thing_review.png")

Grid (4 x 3, orthographic, Workbench so it is fast and needs no lights):
  row 1  front, front-right 3/4, right, back-right 3/4          (studio light, cavity, outlines)
  row 2  back, back-left 3/4, left, front-left 3/4
  row 3  top, bottom, low 3/4 looking up, SILHOUETTE (flat black on white, 3/4 view)
The bottom and low views are where missing faces hide. The silhouette is where "stacked boxes" show:
a good silhouette reads as one designed shape with a clear big/medium/small rhythm.
Renders in a temporary scene: the user's scene, camera and render settings are not touched.
"""
import math
import os
import shutil
import tempfile
import bpy
import numpy as np
from mathutils import Vector, Matrix

VIEWS = [  # (name, azimuth deg from front (-Y looking +Y), elevation deg)
    ("front", 0, 12), ("front_right", 45, 22), ("right", 90, 12), ("back_right", 135, 22),
    ("back", 180, 12), ("back_left", 225, 22), ("left", 270, 12), ("front_left", 315, 22),
    ("top", 0, 89.9), ("bottom", 0, -89.9), ("low_3q", 35, -28), ("silhouette", 35, 20),
]


def _bounds(objects):
    dg = bpy.context.evaluated_depsgraph_get()
    pts = []
    for o in objects:
        ev = o.evaluated_get(dg)
        pts += [o.matrix_world @ Vector(c) for c in ev.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return (lo + hi) / 2, (hi - lo).length / 2


def _look(cam, target, az, el, dist, front="-Y"):
    a, e = math.radians(az), math.radians(el)
    # front view camera sits on -Y looking toward +Y (assets face -Y, Blender's front view convention)
    if front == "-Y":
        off = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    else:
        off = Vector((-math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e)))
    pos = target + off * dist
    f = (target - pos).normalized()
    up = Vector((0, 0, 1)) if abs(f.z) < 0.99 else Vector((0, 1, 0)) * (1 if el > 0 else -1)
    r = f.cross(up).normalized()
    u = r.cross(f)
    m = Matrix((r, u, -f)).transposed().to_4x4()
    m.translation = pos
    cam.matrix_world = m


def sheet(objects, out_path=None, cell=360, front="-Y", bg=(0.18, 0.19, 0.21), views=VIEWS, color="MATERIAL"):
    """Render the review grid and return its path. front='-Y' if the asset faces -Y (Blender default),
    '+Y' if its nose/face points +Y. color: 'MATERIAL' (viewport colours), 'VERTEX' (shows the baked
    ps2_light attribute), 'TEXTURE' (image textures), 'RANDOM' (one colour per object: shows what is
    a separate part). Leave the ground out of `objects` or it dominates the frame and hides the bottom."""
    objects = [o for o in objects if o.type in {"MESH", "CURVE"}]
    out_path = out_path or os.path.join(tempfile.gettempdir(), "ps2_review.png")
    src = bpy.context.window.scene if bpy.context.window else bpy.context.scene
    scn = bpy.data.scenes.new("_ps2_review")
    for o in objects:
        scn.collection.objects.link(o)
    cam_data = bpy.data.cameras.new("_ps2_cam")
    cam_data.type = "ORTHO"
    cam = bpy.data.objects.new("_ps2_cam", cam_data)
    scn.collection.objects.link(cam)
    scn.camera = cam
    world = bpy.data.worlds.new("_ps2_world")
    scn.world = world
    try:
        scn.render.engine = "BLENDER_WORKBENCH"
    except TypeError as e:
        raise RuntimeError(f"Workbench not available: {e}")
    scn.render.resolution_x = scn.render.resolution_y = cell
    scn.render.resolution_percentage = 100
    scn.render.film_transparent = False
    scn.render.image_settings.file_format = "PNG"
    try:
        scn.view_settings.view_transform = "Standard"
    except TypeError:
        pass
    sh = scn.display.shading
    centre, radius = _bounds(objects)
    cam_data.ortho_scale = radius * 2.15
    cam_data.clip_start = radius * 0.01
    cam_data.clip_end = radius * 10
    tmpdir = tempfile.mkdtemp(prefix="ps2rev_")
    tiles = []
    for name, az, el in views:
        sil = name == "silhouette"
        sh.light = "FLAT" if sil else "STUDIO"
        sh.color_type = "SINGLE" if sil else color
        sh.single_color = (0, 0, 0)
        sh.show_cavity = not sil
        if not sil:
            sh.cavity_type = "BOTH"
            sh.cavity_ridge_factor = 1.0
            sh.cavity_valley_factor = 1.0
        sh.show_object_outline = not sil
        sh.show_backface_culling = False
        world.color = (1, 1, 1) if sil else bg
        _look(cam, centre, az, el, radius * 4, front)
        p = os.path.join(tmpdir, f"{name}.png")
        scn.render.filepath = p
        bpy.ops.render.render(write_still=True, scene=scn.name)
        tiles.append(p)
    cols, rows = 4, math.ceil(len(tiles) / 4)
    big = np.ones((rows * cell, cols * cell, 4), dtype=np.float32)
    for k, p in enumerate(tiles):
        img = bpy.data.images.load(p)
        w, h = img.size
        px = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(h, w, 4)
        r, c = k // cols, k % cols
        y0 = (rows - 1 - r) * cell  # image rows start at the bottom
        big[y0:y0 + h, c * cell:c * cell + w] = px
        # 2 px divider lines
        big[y0:y0 + h, c * cell:c * cell + 2] = (0.5, 0.5, 0.5, 1)
        big[y0:y0 + 2, c * cell:c * cell + w] = (0.5, 0.5, 0.5, 1)
        bpy.data.images.remove(img)
    out = bpy.data.images.new("_ps2_sheet", cols * cell, rows * cell, alpha=True)
    out.pixels.foreach_set(big.ravel())
    out.filepath_raw = out_path
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(out)
    bpy.data.objects.remove(cam, do_unlink=True)
    bpy.data.cameras.remove(cam_data)
    bpy.data.scenes.remove(scn)
    bpy.data.worlds.remove(world)
    shutil.rmtree(tmpdir, ignore_errors=True)
    if bpy.context.window and src:
        bpy.context.window.scene = src
    return out_path
