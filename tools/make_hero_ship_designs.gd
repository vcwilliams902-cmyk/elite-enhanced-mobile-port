extends SceneTree

## Rebuilds the hero ship's exterior from kit blocks, in hero_ship.glb's own frame (metres, +Y spire tip, -Z dorsal
## canopy side, +Z docking collar), so the game can draw it where the glb was (HeroShipBuilder, USE_BLOCK_HULL):
##   data/blueprints/hero_hull.2kbp   hull, dorsal spine, bridge canopy, sensor dish
##   data/blueprints/hero_drive.2kbp  Alcubierre rings and emitters, pylons, coil pods, main drive, thrusters
## Two designs because the ship windows look out past the drive (rings and engines stay visible from inside) but
## not the hull; see ShipWindows._hide_blocking_hull.
##
## The hull, spine and canopy are sampled from the authored meshes into 0.2 m blocks (two 0.1 m cells), so the
## silhouette is the glb's; the canopy is a one-block glass skin over dark metal. Round parts are kit cylinders and
## curved walls. Glows use the reserved paints neon_drive / neon_coil, which the game swaps for its pulsing materials.
## Run: godot --headless --path . --script res://tools/make_hero_ship_designs.gd

const C := 0.1
const V := 0.2             # sample size (2 cells)
const VC := 2              # cells per sample
const GLB := "res://assets/models/hero_ship.glb"

## Sampled meshes, last wins where they overlap
const SAMPLED := [
	["HeroShip_Hull", "pr_hs_silver"],
	["HeroShip_Dorsal_Spine", "pr_hs_cobalt"],
	["HeroShip_Bridge_Canopy", "pr_glass"],
	["Alcubierre_Pylon_1_R1", "pr_hs_silver"], ["Alcubierre_Pylon_1_R2", "pr_hs_silver"],
	["Alcubierre_Pylon_2_R1", "pr_hs_silver"], ["Alcubierre_Pylon_2_R2", "pr_hs_silver"],
	["Alcubierre_Pylon_3_R1", "pr_hs_silver"], ["Alcubierre_Pylon_3_R2", "pr_hs_silver"],
]
const DRIVE_PARTS := ["Alcubierre_Pylon_1_R1", "Alcubierre_Pylon_1_R2", "Alcubierre_Pylon_2_R1",
	"Alcubierre_Pylon_2_R2", "Alcubierre_Pylon_3_R1", "Alcubierre_Pylon_3_R2"]

var g: BlockGrid
var failed := 0
var meshes := {}   # node name -> [tris PackedVector3Array (glb frame), AABB]


func _initialize() -> void:
	DesignLibrary.stock_dir = DesignLibrary.STOCK_DIR
	var scene := (load(GLB) as PackedScene).instantiate() as Node3D
	_collect(scene, Transform3D.IDENTITY)
	scene.free()

	var t0 := Time.get_ticks_msec()
	g = _new_grid("Hero Hull")
	_sample(["HeroShip_Hull", "HeroShip_Dorsal_Spine", "HeroShip_Bridge_Canopy"])
	_dish()
	_save("Hero Hull", t0)

	t0 = Time.get_ticks_msec()
	g = _new_grid("Hero Drive")
	_sample(DRIVE_PARTS, 10.9)   # pylons stop at the emitter band; the rings are curved walls
	_rings()
	_pods()
	_engines()
	_save("Hero Drive", t0)
	quit(0)


func _new_grid(n: String) -> BlockGrid:
	var grid := BlockGrid.new()
	grid.cell_m = C
	grid.grid_name = n
	grid.collision_enabled = false
	failed = 0
	return grid


func _save(n: String, t0: int) -> void:
	var st := g.get_stats()
	print("%s: %d pieces, %d failed, %d ms, mass %.0f" % [n, g.bricks.size(), failed, Time.get_ticks_msec() - t0, float(st["mass"])])
	print("  saved ", DesignLibrary.save(DesignLibrary.make(g, n, "ship"), "stock"))
	g.free()


func _collect(node: Node, parent: Transform3D) -> void:
	var xf := parent
	if node is Node3D:
		xf = parent * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh := (node as MeshInstance3D).mesh
		var tris := PackedVector3Array()
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			if idx.is_empty():
				for v in verts:
					tris.append(xf * v)
			else:
				for i in idx:
					tris.append(xf * verts[i])
		meshes[String(node.name)] = tris
	for c in node.get_children():
		_collect(c, xf)


# ------------------------------------------------------------------ sampling

## Fills each mesh along Z rays: for every 0.2 m (x, y) column, the samples between the nearest and farthest hit.
## Every sampled part is convex along Z, so this is its solid. Returns {Vector3i sample: paint}.
func _solid(names: Array, max_r: float = INF) -> Dictionary:
	var vox := {}
	for spec: Array in SAMPLED:
		if not names.has(spec[0]) or not meshes.has(spec[0]):
			continue
		var tris: PackedVector3Array = meshes[spec[0]]
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for v in tris:
			lo = lo.min(v)
			hi = hi.max(v)
		# bucket triangles by sample column x
		var buckets := {}
		for t in range(0, tris.size(), 3):
			var a := tris[t]
			var b := tris[t + 1]
			var c := tris[t + 2]
			var i0 := floori(minf(a.x, minf(b.x, c.x)) / V)
			var i1 := floori(maxf(a.x, maxf(b.x, c.x)) / V)
			for i in range(i0, i1 + 1):
				if not buckets.has(i):
					buckets[i] = []
				(buckets[i] as Array).append(t)
		for i in range(floori(lo.x / V), floori(hi.x / V) + 1):
			if not buckets.has(i):
				continue
			var x := (float(i) + 0.5) * V
			for j in range(floori(lo.y / V), floori(hi.y / V) + 1):
				var y := (float(j) + 0.5) * V
				var zmin := INF
				var zmax := -INF
				for t: int in buckets[i]:
					var a := tris[t]
					var b := tris[t + 1]
					var c := tris[t + 2]
					var den := (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
					if absf(den) < 1e-9:
						continue
					var u := ((x - a.x) * (c.y - a.y) - (c.x - a.x) * (y - a.y)) / den
					var w := ((b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y)) / den
					if u < -1e-6 or w < -1e-6 or u + w > 1.0 + 1e-6:
						continue
					var z := a.z + u * (b.z - a.z) + w * (c.z - a.z)
					zmin = minf(zmin, z)
					zmax = maxf(zmax, z)
				if zmin > zmax:
					continue
				for k in range(ceili(zmin / V - 0.5), floori(zmax / V - 0.5) + 1):
					if Vector2(x, (float(k) + 0.5) * V).length() <= max_r:
						vox[Vector3i(i, j, k)] = spec[1]
	return vox


## Samples the named meshes and places them as stretched bricks: glass only as a one-sample skin (dark metal under
## it), then each layer of samples merged into rectangles, and identical rectangles merged up through the layers.
func _sample(names: Array, max_r: float = INF) -> void:
	var vox := _solid(names, max_r)
	var dirs := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	for p: Vector3i in vox.keys():
		if vox[p] != "pr_glass":
			continue
		var outside := false
		for d: Vector3i in dirs:
			if not vox.has(p + d):
				outside = true
				break
		if not outside:
			vox[p] = "pr_hs_dark"
	# layers: y -> paint -> z -> sorted x list
	var layers := {}
	var ys := {}
	for p: Vector3i in vox.keys():
		ys[p.y] = true
	var open := {}   # "paint|x0|x1|z0|z1" -> [y0, y1]
	var keys := ys.keys()
	keys.sort()
	var rects_by_y := {}
	for y: int in keys:
		rects_by_y[y] = []
	var rows := {}   # y -> paint -> z -> PackedInt32Array of x
	for p: Vector3i in vox.keys():
		var by_paint: Dictionary = rows.get(p.y, {})
		var by_z: Dictionary = by_paint.get(vox[p], {})
		var xs: Array = by_z.get(p.z, [])
		xs.append(p.x)
		by_z[p.z] = xs
		by_paint[vox[p]] = by_z
		rows[p.y] = by_paint
	for y: int in keys:
		var by_paint: Dictionary = rows[y]
		for paint: String in by_paint.keys():
			var by_z: Dictionary = by_paint[paint]
			var runs := {}   # "x0|x1" -> sorted z list
			for z: int in by_z.keys():
				var xs: Array = by_z[z]
				xs.sort()
				var s: int = xs[0]
				var prev: int = xs[0]
				for n in range(1, xs.size() + 1):
					if n < xs.size() and int(xs[n]) == prev + 1:
						prev = xs[n]
						continue
					var key := "%d|%d" % [s, prev]
					if not runs.has(key):
						runs[key] = []
					(runs[key] as Array).append(z)
					if n < xs.size():
						s = xs[n]
						prev = xs[n]
			for key: String in runs.keys():
				var zs: Array = runs[key]
				zs.sort()
				var z0: int = zs[0]
				var zp: int = zs[0]
				for n in range(1, zs.size() + 1):
					if n < zs.size() and int(zs[n]) == zp + 1:
						zp = zs[n]
						continue
					(rects_by_y[y] as Array).append("%s|%s|%d|%d" % [paint, key, z0, zp])
					if n < zs.size():
						z0 = zs[n]
						zp = zs[n]
	# merge identical rectangles upward
	var done: Array = []
	for y: int in keys:
		var here := {}
		for r: String in rects_by_y[y]:
			here[r] = true
			if open.has(r) and int((open[r] as Array)[1]) == y - 1:
				(open[r] as Array)[1] = y
			else:
				if open.has(r):
					done.append([r, open[r]])
				open[r] = [y, y]
		for r: String in open.keys():
			if not here.has(r) and int((open[r] as Array)[1]) < y:
				done.append([r, open[r]])
				open.erase(r)
	for r: String in open.keys():
		done.append([r, open[r]])
	for item: Array in done:
		var f := String(item[0]).split("|")
		var yr: Array = item[1]
		var x0 := int(f[1])
		var x1 := int(f[2])
		var z0 := int(f[3])
		var z1 := int(f[4])
		_put(Vector3i(x0 * VC, int(yr[0]) * VC, z0 * VC), "brick_1x1", f[0],
			Vector3i((x1 - x0 + 1) * VC, (int(yr[1]) - int(yr[0]) + 1) * VC, (z1 - z0 + 1) * VC))


# ------------------------------------------------------------------ helpers

func _c(m: float) -> int:
	return roundi(m / C)


func _put(o: Vector3i, part: String, mat: String, size: Vector3i, props: Dictionary = {}, rot: int = 0) -> int:
	var id := g.place_brick(o, part, mat, rot, 0, true, size, props)
	if id <= 0:
		failed += 1
		if OS.get_environment("HERO_VERBOSE") != "":
			push_warning("blocked: %s %s at %s size %s" % [part, mat, o, size])
	return id


## Upright cylinder centred on (x, z), bottom y0, diameter d.
func cyl(x: float, z: float, y0: float, y1: float, d: float, mat: String) -> int:
	var n := maxi(1, _c(d))
	return _put(Vector3i(roundi(x / C - n * 0.5), _c(y0), roundi(z / C - n * 0.5)), "pillar_1x2", mat,
		Vector3i(n, maxi(1, _c(y1 - y0)), n))


## A stack of cylinders tapering from diameter d0 at y0 to d1 at y1.
func cone(x: float, z: float, y0: float, y1: float, d0: float, d1: float, mat: String, step: float = 0.2) -> void:
	var n := maxi(1, roundi(absf(y1 - y0) / step))
	var h := (y1 - y0) / float(n)
	for i in n:
		var t := (float(i) + 0.5) / float(n)
		cyl(x, z, y0 + h * i, y0 + h * (i + 1), lerpf(d0, d1, t), mat)


func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, mat: String, part: String = "brick_1x1") -> int:
	return _put(Vector3i(_c(minf(x0, x1)), _c(minf(y0, y1)), _c(minf(z0, z1))), part, mat,
		Vector3i(maxi(1, _c(absf(x1 - x0))), maxi(1, _c(absf(y1 - y0))), maxi(1, _c(absf(z1 - z0)))))


## A brick w x h x d centred on (x, z), bottom y0, turned by yaw degrees.
func at_xz(x: float, z: float, y0: float, yaw: float, w: float, h: float, d: float, mat: String, part: String = "brick_1x1") -> int:
	var size := Vector3i(maxi(1, _c(w)), maxi(1, _c(h)), maxi(1, _c(d)))
	var span := BlockKit.span_of(size, 0, 0, yaw)
	return _put(Vector3i(roundi(x / C - span.x * 0.5), _c(y0), roundi(z / C - span.z * 0.5)), part, mat, size, {"yaw": fposmod(yaw, 360.0)})


## Full ring r0..r1 (plan radius about the ship axis), y0..y1, from four curved-wall quarters.
func ring(r0: float, r1: float, y0: float, y1: float, mat: String) -> void:
	var R := _c(r1)
	var thick := maxi(1, _c(r1 - r0))
	for q in 4:
		var ox := 0 if q == 0 or q == 1 else -R
		var oz := 0 if q == 0 or q == 3 else -R
		_put(Vector3i(ox, _c(y0), oz), "arc_wall", mat, Vector3i(R, maxi(1, _c(y1 - y0)), R),
			{"thick": thick, "from": 0.0, "to": 90.0}, q)


# ------------------------------------------------------------------ parts

## Sensor dish on its mast, off the canopy (HeroShip_Sensor_Dish / _Mast).
func _dish() -> void:
	box(2.62, 2.98, 16.6, 18.0, -3.78, -3.42, "pr_hs_dark")
	cyl(3.2, -4.3, 18.03, 18.2, 1.9, "pr_hs_silver")
	cyl(3.2, -4.3, 18.2, 18.37, 1.3, "pr_hs_silver")
	cyl(3.2, -4.3, 18.37, 18.6, 0.2, "pr_hs_amber")


## Two Alcubierre rings round the hull: a dark torus band (bevelled by narrower top and bottom courses) with the
## glowing emitter band on its inner face.
func _rings() -> void:
	for spec: Array in [[-3.2, "Ring_1"], [1.2, "Ring_2"]]:
		var yc: float = spec[0]
		ring(11.25, 13.15, yc - 0.6, yc + 0.6, "pr_hs_dark")
		ring(11.55, 12.85, yc - 0.95, yc - 0.6, "pr_hs_dark")
		ring(11.55, 12.85, yc + 0.6, yc + 0.95, "pr_hs_dark")
		ring(13.25, 13.35, yc - 0.15, yc + 0.15, "pr_hs_silver")      # silver seam round the outside
		ring(10.95, 11.25, yc - 0.28, yc + 0.28, "neon_coil")         # emitter


## Three coil pods where the pylons meet the rings (Alcubierre_CoilPod_*: 1.1 x 3.4 x 1.1 m, cobalt).
func _pods() -> void:
	for p: Vector2 in [Vector2(0.0, -12.55), Vector2(-10.87, 6.28), Vector2(10.87, 6.28)]:
		var yaw := rad_to_deg(atan2(-p.x, -p.y))
		# between the rings (ring 1 top at -2.25, ring 2 bottom at 0.25), capped where they meet
		at_xz(p.x, p.y, -2.2, yaw, 0.8, 0.2, 0.8, "pr_hs_dark")
		at_xz(p.x, p.y, -2.0, yaw, 1.1, 2.0, 1.1, "pr_hs_cobalt")
		at_xz(p.x, p.y, 0.0, yaw, 0.8, 0.2, 0.8, "pr_hs_dark")


## Main drive bell and glow under the hull, two thruster housings with their glows.
func _engines() -> void:
	cone(0.0, 0.0, -7.9, -5.3, 5.6, 3.8, "pr_hs_dark")              # bell, wide end down
	cyl(0.0, 0.0, -8.5, -7.9, 4.6, "neon_drive")                     # main drive glow
	for x: float in [-4.4, 4.4]:
		cone(x, 0.0, -6.8, -3.6, 2.9, 3.3, "pr_hs_dark")
		cyl(x, 0.0, -3.6, -3.4, 2.4, "pr_hs_cobalt")
		cyl(x, 0.0, -7.7, -6.8, 2.3, "neon_drive")
