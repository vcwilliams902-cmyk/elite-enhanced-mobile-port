"""Visible-surface regression check between two interior GLBs.

Casts 48 sight rays from eye height (1.5 m) on a 1 m grid over every deck, skipping points inside solids, and counts
rays whose first FRONT-facing hit moved further away in NEW (= a visible face was lost: a hole) or closer (= added).
Usage: blender -b --factory-startup --python tools/check_interior_holes_blender.py -- OLD.glb NEW.glb
"""
import bpy, sys, math, random, collections
from mathutils import Vector
from mathutils.bvhtree import BVHTree
old_p, new_p = sys.argv[-2], sys.argv[-1]
def load(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    V=[];F=[]
    for o in bpy.data.objects:
        if o.type!="MESH" or not o.name.startswith("VIS_") or "Glass" in o.name: continue
        m=o.matrix_world; b=len(V)
        V+= [m@v.co for v in o.data.vertices]
        F+= [tuple(i+b for i in p.vertices) for p in o.data.polygons]
    return BVHTree.FromPolygons(V,F,epsilon=0.0), V
bo, Vo = load(old_p)
bn, Vn = load(new_p)
xs=[v.x for v in Vo]; ys=[v.y for v in Vo]
rnd=random.Random(1)
dirs=[]
for i in range(48):
    z=1-2*(i+0.5)/48; r=(1-z*z)**0.5; a=2*math.pi*i/1.618034
    dirs.append(Vector((r*math.cos(a), r*math.sin(a), z)))
lost=collections.Counter(); gained=collections.Counter(); n=0; examples=[]
for d in range(8):
    z=d*3.75+1.5
    x=min(xs)
    while x<max(xs):
        y=min(ys)
        while y<max(ys):
            o=Vector((x+rnd.uniform(-.3,.3), y+rnd.uniform(-.3,.3), z))
            down=bo.ray_cast(o, Vector((0,0,-1)), 1.7); up=bo.ray_cast(o, Vector((0,0,1)), 2.4)
            inside = any((h[0] is not None and h[1].dot(dv) > 0) for dv in dirs for h in [bo.ray_cast(o, dv, 30.0)])
            if down[0] is not None and up[0] is not None and not inside:
                for dv in dirs:
                    a=bo.ray_cast(o,dv,30.0); b=bn.ray_cast(o,dv,30.0)
                    da=a[3] if a[0] else 99.0; db=b[3] if b[0] else 99.0
                    n+=1
                    if a[0] is not None and a[1].dot(dv) >= 0: continue   # back face (origin inside a solid): never seen
                    if db>da+0.02:
                        lost[d+1]+=1
                        if len(examples)<25: examples.append((d+1, tuple(round(c,2) for c in a[0]), round(da,2), round(db,2)))
                    elif db<da-0.02: gained[d+1]+=1
            y+=1.0
        x+=1.0
print("HOLES rays",n,"lost",dict(lost),"gained",dict(gained))
for e in examples: print("HOLES ex",e)
