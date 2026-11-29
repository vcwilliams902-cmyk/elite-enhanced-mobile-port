import bpy, sys, math, collections
from mathutils import Vector
from mathutils.bvhtree import BVHTree
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=sys.argv[-1])
V=[];F=[]
for o in bpy.data.objects:
    if o.type!="MESH" or not o.name.startswith("VIS_"): continue
    m=o.matrix_world; b=len(V); V+=[m@v.co for v in o.data.vertices]; F+=[tuple(i+b for i in p.vertices) for p in o.data.polygons]
bvh=BVHTree.FromPolygons(V,F,epsilon=0.0)
x0,x1,y0,y1=2.03,4.75,1.25,3.75   # stair opening (Blender)
for k in range(2,9):
    fl=(k-1)*3.75
    for zoff in (-0.15,-0.09,-0.03):
        z=fl+zoff; opens=collections.Counter()
        for cx,cy in ((3.4,2.5),(2.6,1.7),(4.2,3.3),(2.6,3.3),(4.2,1.7)):
            o=Vector((cx,cy,z))
            for i in range(72):
                a=2*math.pi*i/72; d=Vector((math.cos(a),math.sin(a),0))
                # distance to opening boundary along d
                ts=[]
                for (val,axis,sgn) in ((x0,0,-1),(x1,0,1),(y0,1,-1),(y1,1,1)):
                    if d[axis]*sgn>1e-6: ts.append((val-o[axis])/d[axis])
                tb=min(ts)
                h=bvh.ray_cast(o,d,40)
                dist=h[3] if h[0] else 99
                if dist>tb+0.25:
                    p=o+d*tb
                    side="W" if abs(p.x-x0)<1e-3 else "E" if abs(p.x-x1)<1e-3 else "S" if abs(p.y-y0)<1e-3 else "N"
                    opens[side]+=1
        if opens: print("EDGE deck",k,"z",round(zoff,2),dict(opens))
