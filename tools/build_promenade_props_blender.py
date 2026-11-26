"""Authored promenade props, one .glb each, for the block kit's prop modules (BlockKit.MODULES "prop_*").

Run inside Blender (any scene; it only adds the PROM_V2 collection the promenade builder uses):
    exec(open(".../tools/build_promenade_props_blender.py").read()); run_props()

Each prop is drawn by the same functions, palette, bake and export as the enclosed promenade
(tools/build_promenade_interior_v2_blender.py, which in turn reuses the ship interior v2 primitives), so a prop
module looks exactly like the furniture in the authored promenade. Props are built at the origin, standing on z = 0,
facing Blender +Y (Godot -Z). Output: assets/models/props/<name>.glb (VIS_* meshes + COL_*-colonly collision).
"""
import os

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
exec(compile(open(os.path.join(PROJECT, "tools/build_promenade_interior_v2_blender.py")).read(),
             "build_promenade_interior_v2_blender.py", "exec"), globals())
OUT = os.path.join(PROJECT, "assets/models/props")


def _palm_planter():
    planter(1.2, bench=True)
    palm(5.5, (0.4, 0.2), seed=5)


PROPS = {
    "prop_stool": lambda: stool("burgundy"),
    "prop_cafe_chair": lambda: cafe_chair("teal"),
    "prop_cafe_chair_mustard": lambda: cafe_chair("mustard"),
    "prop_cafe_table": lambda: cafe_table(),
    "prop_cafe_set": lambda: cafe_set(3, 4, lamp=False),
    "prop_pendant": lambda: pendant(1.4, 0.0),
    "prop_palm": lambda: palm(6.0, (0.5, 0.0), seed=2),
    "prop_palm_planter": _palm_planter,
    "prop_vines": lambda: vines(-1.0, 1.0, 0.0, 1.4, seed=1),
    "prop_shop_shelf": lambda: shelf_unit(1.6, 2.0, 0.45, 4),
    "prop_departures": lambda: screen_post("departures", 1.1),
    "prop_lounge_chair": lambda: chair("teal"),
    "prop_potted_plant": lambda: plant(0.9, 0.22, 1),
}


def build_prop(name):
    G.clear(); COL.clear(); group("Prop")
    PROPS[name]()
    for g in G:
        G[g] = [(m, list(v), [tuple(q) for q in f], list(u), a, b) for m, v, f, u, a, b in G[g]]
    stats = finalize()
    os.makedirs(OUT, exist_ok=True)
    export(os.path.join(OUT, name + ".glb"))
    return sum(v for k, v in stats.items() if k.startswith("VIS_"))


def run_props(names=None):
    done = {}
    for n in (names or PROPS.keys()):
        done[n] = build_prop(n)
    print("props exported:", done)
    return done
