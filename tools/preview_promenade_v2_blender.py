"""Game-style preview of the promenade v2 inside Blender (preview only, nothing is exported).

Uses preview_ship_interior_blender.game_mat (the port of ps2_nagai.gdshader's light()) with the
promenade atlases and a set of warm lights through the hub, and a habitat-sky background so the
glass reads. Call setup(texdir), then shoot(outdir, names).
"""
import math, os
import bpy
from mathutils import Vector
import preview_ship_interior_blender as pv

UPZ = 4.48


def P(r, a, z):
    a = math.radians(a)
    return (r * math.sin(a), -r * math.cos(a), z)


# omni lights (Blender space): lounge, atrium ring, gallery, concourse, hero hall
OMNIS = [(P(0, 0, 7.6), (1.0, .86, .72), 1.3, 12.0), (P(0, 0, 3.0), (1.0, .72, .52), 1.1, 9.0)]
for k in range(6):
    OMNIS.append((P(14.0, 30 + 60 * k, 3.4), (1.0, .93, .84), 1.0, 11.0))
    OMNIS.append((P(32.0, 60 * k, 3.2), (1.0, .92, .80), 1.0, 13.0))
OMNIS.append((P(27.0, 0, 8.0), (1.0, .95, .86), 1.2, 16.0))
SUN = ((0.25, -0.35, 0.90), (1.0, .97, .90), .85)          # habitat light, mostly overhead
AMBIENT = tuple(c * .80 for c in pv.s2l((.76, .78, .82)))

VIEWS = {
    "lounge_bar": (P(8.6, 200, 1.75), P(0, 0, 1.6)),
    "lounge_balcony": (P(8.8, 290, UPZ + 1.6), P(6, 170, UPZ + .6)),
    "atrium": (P(15.8, 200, 1.75), P(4, 20, 4.5)),
    "gallery": (P(18.2, 300, UPZ + 1.6), P(18.4, 240, UPZ + 1.2)),
    "shops": (P(15.6, 98, 1.75), P(18.0, 128, 2.0)),
    "concourse": (P(29.0, 232, 1.75), P(35.5, 205, 1.4)),
    "gate": (P(33.0, 136, 1.75), P(37.0, 118, 2.2)),
    "hero_hall": (P(13.0, 4, 1.75), P(37, -1, 8.0)),
    "boarding": (P(17.6, -7, UPZ + 1.6), P(21, 2, UPZ + 2.5)),
    "south_entry": (P(30.0, 180, 1.75), P(8.0, 180, 3.0)),
    "air": (P(70, 35, 34), P(0, 0, 4)),
    "wing": (P(18.4, 106, UPZ + 1.6), P(21, 72, UPZ + .8)),
    "wing_ground": (P(14.0, 84, 1.75), P(32, 74, 3.0)),
}


def setup(texdir):
    def png(n):
        im = bpy.data.images.get(n)
        if im is None:
            im = bpy.data.images.load(os.path.join(texdir, n + ".png")); im.name = n
        return im
    G = lambda *a, **k: pv.game_mat(*a, omnis=OMNIS, sun=SUN, ambient=AMBIENT, **k)
    W = (1, 1, 1)
    pal, det, sig = png("PromenadePalette"), png("PromenadeDetail"), png("PromenadeSigns")
    wood = pv.to_image("pv_wood", pv.tex_wood((.52, .32, .18), (.32, .18, .09), (.68, .45, .27)))
    mm = {"PR_Paint": G("pPaint", W, pal, vcol=True), "PR_Gloss": G("pGloss", W, pal, vcol=True, refl=.30),
          "PR_Detail": G("pDet", W, det, vcol=True), "PR_Screen": G("pScr", (.35, .35, .35), sig, em=W, em_e=1.05, em_tex=1),
          "PR_Wood": G("pWood", W, wood, (2, 2), refl=.12, vcol=True),
          "PR_Glass": G("pGlass", (.30, .66, .88), em=(.30, .66, .88), em_e=.10, alpha=.12)}
    for k, m in mm.items():
        m.use_backface_culling = k != "PR_Glass"   # as Godot draws them: a wrong-facing wall shows up as a hole
    miss = pv.apply(mm, "PROM_V2")
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.view_settings.view_transform = "Standard"; sc.view_settings.look = "None"
    try: sc.eevee.taa_render_samples = 8
    except Exception: pass
    w = sc.world or bpy.data.worlds.new("W"); sc.world = w; w.use_nodes = True
    bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND"); bg.inputs[0].default_value = (.42, .62, .86, 1); bg.inputs[1].default_value = 1.0
    return miss


def shoot(outdir, names=None, size=(960, 540)):
    os.makedirs(outdir, exist_ok=True)
    sc = bpy.context.scene
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = size[0], size[1], 100
    cam = bpy.data.objects.get("PV_Cam")
    if cam is None:
        cam = bpy.data.objects.new("PV_Cam", bpy.data.cameras.new("PV_Cam")); sc.collection.objects.link(cam)
    cam.data.sensor_fit = "VERTICAL"; cam.data.angle = math.radians(64); cam.data.clip_start = .1; cam.data.clip_end = 2000
    sc.camera = cam
    out = []
    for n in names or VIEWS:
        p, t = VIEWS[n]; cam.location = p
        cam.rotation_euler = (Vector(t) - Vector(p)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(outdir, n + ".png")
        bpy.ops.render.render(write_still=True); out.append(sc.render.filepath)
    return out
