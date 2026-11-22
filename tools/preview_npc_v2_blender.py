"""Preview helpers for build_npc_v2_blender.py: mixed crowd, clipping test. Run inside Blender."""
from math import radians
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

CROWD = [  # parts, colours (skin, hair, primary, secondary, pants, shoes, accent), face
    (["Head_M_Base", "Hair_Slicked", "Torso_M_PowerSuit", "Legs_M_PleatedSlacks", "Shoes_DressLoafers", "Acc_Briefcase", "Acc_Glasses_80s"], "m_calm_brown"),
    (["Head_F_Base", "Hair_Bun", "Torso_F_PowerBlazer", "Legs_F_PencilSkirt", "Shoes_Flats", "Acc_Handbag"], "f_cool_amber"),
    (["Head_M_Base", "Hair_Curtains", "Torso_M_TrenchCoat", "Legs_M_PleatedSlacks", "Shoes_DressLoafers"], "m_sharp_green"),
    (["Head_F_Base", "Hair_Long", "Torso_F_BoleroDress", "Legs_F_SlenderLegs", "Shoes_Flats", "Hat_Sunhat"], "f_bright_blue"),
    (["Head_M_Base", "Hair_Spiky", "Torso_M_Windbreaker", "Legs_M_BaggyStreet", "Shoes_ChunkySneakers", "Acc_Headphones"], "m_sharp_blue"),
    (["Head_F_Base", "Hair_TwinTails", "Torso_F_StreetCrop", "Legs_F_BellBottoms", "Shoes_ChunkySneakers"], "f_bright_green"),
    (["Head_M_Base", "Hair_Swept", "Torso_M_Hoodie", "Legs_M_Shorts", "Shoes_ChunkySneakers"], "m_calm_amber"),
    (["Head_F_Base", "Hair_Bob", "Torso_F_ModDress", "Legs_F_SlenderLegs", "Shoes_ChunkySneakers", "Acc_Visor_JSR"], "f_cool_blue"),
    (["Head_M_Base", "Hair_Slicked", "Torso_M_Coalition_Duty", "Legs_M_PleatedSlacks", "Shoes_CoalitionBoots", "Acc_PADD"], "m_sharp_brown"),
    (["Head_F_Base", "Hair_Ponytail", "Torso_F_Coalition_Duty", "Legs_F_FittedTrousers", "Shoes_CoalitionBoots"], "f_bright_brown"),
    (["Head_M_Base", "Hair_Bowl", "Torso_M_Coalition_Jumpsuit", "Legs_M_PleatedSlacks", "Shoes_CoalitionBoots"], "m_calm_green"),
    (["Head_F_Base", "Hair_SideBraid", "Torso_F_Coalition_Dress", "Legs_F_SlenderLegs", "Shoes_CoalitionBoots"], "f_cool_green"),
    (["Head_M_Base", "Hair_Curtains", "Torso_M_Windbreaker", "Legs_M_Shorts", "Shoes_ChunkySneakers", "Hat_BaseballCap"], "m_sharp_amber"),
    (["Head_F_Base", "Hair_Bob", "Torso_F_StreetCrop", "Legs_F_FittedTrousers", "Shoes_ChunkySneakers", "Hat_Beret"], "f_bright_amber"),
    (["Head_M_Base", "Hair_Bowl", "Torso_M_Hoodie", "Legs_M_BaggyStreet", "Shoes_ChunkySneakers", "Hat_Helmet_JSR"], "m_calm_blue"),
]
SKIN = [(.96, .84, .76), (.95, .81, .71), (.89, .72, .58), (.75, .56, .42), (.55, .39, .28), (.84, .86, .92)]
HAIRC = [(.26, .16, .10), (.64, .16, .14), (.82, .68, .34), (.11, .17, .36), (.48, .28, .16), (.76, .80, .88), (.12, .24, .54)]
PRI = [(.14, .20, .34), (.46, .12, .16), (.62, .48, .34), (.82, .40, .12), (.10, .56, .64), (.78, .18, .42), (.88, .72, .14), (.24, .68, .34)]
SEC = [(.94, .94, .92), (.88, .80, .60), (.78, .84, .92), (.96, .86, .22)]
PANTS = [(.12, .13, .18), (.16, .26, .44), (.28, .32, .22), (.56, .50, .38)]
SHOE = [(.12, .12, .15), (.82, .18, .16), (.14, .32, .74)]
ACC = [(.68, .14, .16), (.92, .62, .12), (.14, .58, .72), (.24, .16, .14)]


def play(ob, name):
    """Blender 5 actions have slots; a copied rig does not pick one up by itself."""
    ad = ob.animation_data or ob.animation_data_create()
    ad.action = bpy.data.actions[name]
    ad.action_slot = ad.action.slots[0]


def crowd(ns, anim="Idle", frame=1, per_row=8, hide_lib=True):
    old = bpy.data.collections.get("NPC_CROWD")
    if old:
        for o in list(old.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        bpy.data.collections.remove(old)
    col = bpy.data.collections.new("NPC_CROWD")
    bpy.context.scene.collection.children.link(col)
    rig = bpy.data.objects["NPC_Rig"]
    lib = {o.name: o for o in bpy.data.collections["NPC_Modular"].objects}
    for o in lib.values():
        o.hide_render = o.hide_viewport = hide_lib and o.type == "MESH"
    faces = ns["FACES"]
    for i, (parts, face) in enumerate(CROWD):
        r = rig.copy()
        col.objects.link(r)
        r.name = f"CR_{i}"
        r.location = ((i % per_row) * .80, 8 - (i // per_row) * 2.0, -(i // per_row) * 1.95)
        r.animation_data_clear()
        play(r, anim)
        pal = {"Mat_Skin": SKIN[(i * 5 + 1) % 6], "Mat_Hair": HAIRC[(i * 3 + 1) % 7], "Mat_Primary": PRI[i % 8], "Mat_Secondary": SEC[i % 4],
               "Mat_Pants": PANTS[(i + 1) % 4], "Mat_Shoes": SHOE[i % 3], "Mat_Accent": ACC[(i + 2) % 4]}
        for n in parts:
            s = lib[n]
            c = s.copy()
            c.name = f"CR_{i}_{n}"
            c.hide_render = c.hide_viewport = False
            c.parent = r
            c.modifiers[0].object = r
            col.objects.link(c)
            for sl in c.material_slots:
                b = sl.material.name
                if b in pal:
                    sl.link = "OBJECT"
                    sl.material = ns["mat"](f"PV_{b}_{i}", pal[b])
                elif b.startswith("Mat_Face"):
                    sl.link = "OBJECT"
                    sl.material = face_mat(ns, f"PV_Face_{i}", pal["Mat_Skin"], faces / f"face_{face}.png")
    bpy.context.scene.frame_set(frame)


def face_mat(ns, name, skin, img):
    """Same as the game's alpha_over_albedo: face overlay on skin colour."""
    m = ns["mat"](name, skin, img)
    nt = m.node_tree
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    mul = next(n for n in nt.nodes if n.type == "MIX")
    mx = nt.nodes.new("ShaderNodeMix")
    mx.data_type = "RGBA"
    mx.inputs[6].default_value = (*ns["lin"](skin), 1)
    nt.links.new(tex.outputs["Alpha"], mx.inputs[0])
    nt.links.new(tex.outputs["Color"], mx.inputs[7])
    nt.links.new(mx.outputs[2], mul.inputs[7])
    return m


def clip_test(frames=(1, 4, 7, 10, 13, 16, 19, 22)):
    """Legs should stay inside the garment above its hem through the walk."""
    combos = [(t, l) for t, ls in {
        "Torso_M_PowerSuit": ["Legs_M_PleatedSlacks"], "Torso_M_TrenchCoat": ["Legs_M_PleatedSlacks"],
        "Torso_M_Windbreaker": ["Legs_M_BaggyStreet", "Legs_M_Shorts"], "Torso_M_Hoodie": ["Legs_M_BaggyStreet", "Legs_M_Shorts"],
        "Torso_F_PowerBlazer": ["Legs_F_PencilSkirt", "Legs_F_FittedTrousers"], "Torso_F_BoleroDress": ["Legs_F_SlenderLegs"],
        "Torso_F_ModDress": ["Legs_F_SlenderLegs"], "Torso_F_StreetCrop": ["Legs_F_BellBottoms", "Legs_F_FittedTrousers"],
        "Torso_M_Coalition_Duty": ["Legs_M_PleatedSlacks"], "Torso_F_Coalition_Duty": ["Legs_F_FittedTrousers"],
        "Torso_M_Coalition_Jumpsuit": ["Legs_M_PleatedSlacks"], "Torso_F_Coalition_Dress": ["Legs_F_SlenderLegs"]}.items() for l in ls]
    rig = bpy.data.objects["NPC_Rig"]
    ad = rig.animation_data
    mutes = [(t, t.mute) for t in ad.nla_tracks]
    for t, _ in mutes:
        t.mute = True
    play(rig, "Walk")
    span = []
    hid = {}
    for n in {x for c in combos for x in c}:
        o = bpy.data.objects[n]
        hid[n] = o.hide_viewport
        o.hide_viewport = False
    res = {}
    for f in frames:
        bpy.context.scene.frame_set(f)
        dg = bpy.context.evaluated_depsgraph_get()
        pr = rig.evaluated_get(dg).pose.bones
        span.append(round(pr["Foot.L"].head.y - pr["Foot.R"].head.y, 3))
        ev = {}
        for n in hid:
            e = bpy.data.objects[n].evaluated_get(dg)
            me = e.to_mesh()
            ev[n] = ([v.co.copy() for v in me.vertices], [list(p.vertices) for p in me.polygons])
            e.to_mesh_clear()
        for t, l in combos:
            vt, ft = ev[t]
            rest = bpy.data.objects[t].data.vertices
            bv = BVHTree.FromPolygons(vt, ft)
            lrest = bpy.data.objects[l].data.vertices
            hem = min(v.co.z for v in rest if abs(v.co.x) < .25)
            worst, cnt, tot = 0.0, 0, 0
            for v, p in zip(lrest, ev[l][0]):
                if v.co.z < hem + .02 or v.co.z > 1.0:
                    continue
                tot += 1
                loc, nor, idx, d = bv.find_nearest(p)
                if (p - loc).dot(nor) > 0.002 and d > 0.002:
                    ax = Vector((p.x, p.y, 0)).normalized()
                    if bv.ray_cast(p, ax, .3)[0] is None:
                        cnt += 1
                        worst = max(worst, d)
            k = (t, l)
            a = res.setdefault(k, [0, 0, 0.0])
            a[0] += cnt
            a[1] += tot
            a[2] = max(a[2], worst)
    print("left foot ahead of right, per frame (m):", span)
    for k, (c, t, w) in res.items():
        print(f"{k[0]:28s} {k[1]:24s} exposed {c}/{t}  worst {w*1000:.1f} mm")
    ad.action = None
    for b in rig.pose.bones:  # Idle does not key the feet, so clear what Walk left behind
        b.rotation_euler, b.location = (0, 0, 0), (0, 0, 0)
    for t, m in mutes:
        t.mute = m
    for n, h in hid.items():
        bpy.data.objects[n].hide_viewport = h
    bpy.context.scene.frame_set(1)
