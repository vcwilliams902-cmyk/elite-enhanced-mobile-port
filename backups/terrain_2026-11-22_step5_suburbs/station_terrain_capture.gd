extends SceneTree

## Brief screenshot window for the station land (farms, woods, town edges, end caps). Not a pass or fail test.
## Run in a window, not headless: godot --path <project> --script res://tests/station_terrain_capture.gd -- <folder>
## Saves one PNG per view into the folder given after "--".

const PU := -PI * 0.5
## name, eye and target as [u radians, z metres, height above the floor in metres], or "tree" to stand in a wood.
## Ground sits about 110 to 200 m in from the floor, so eyes are kept well above that.
const VIEWS := [
	["air_across_drum", [PU, 4000.0, 900.0], [PU + 0.9, 4000.0, 150.0]],
	["town_edge", [PU + 0.26, 6800.0, 330.0], [PU + 0.12, 6800.0, 160.0]],
	["suburb_close", [PU + 0.30, 6400.0, 260.0], [PU + 0.22, 6550.0, 150.0]],
	["inside_wood", "tree"],
	["over_field", [PU + 0.9, 4200.0, 420.0], [PU + 0.9, 4201.0, 150.0]],
	["seam_at_pi", [PI, 4000.0, 900.0], [PI + 0.9, 4000.0, 150.0]],
]
const SETTLE_FRAMES := 4

var pg: Node
var cam: Camera3D
var frame := 0
var view := 0
var view_frame := -1
var out_dir := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	# Start on foot in the drum, so the station interior is built and live
	root.get_node("GameState").set("spawn_in_promenade", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	cam = Camera3D.new()
	cam.far = 9000.0
	cam.fov = 70.0
	pg.add_child(cam)


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 240:
		return false
	if view >= VIEWS.size():
		quit(0)
		return true
	var v: Array = VIEWS[view]
	var ground := pg.find_child("NagaiTerrain", true, false) as Node3D
	if ground == null:
		push_error("no terrain in the scene")
		quit(1)
		return true
	if view_frame < 0:
		view_frame = frame
	for other in pg.find_children("*", "Camera3D", true, false):
		(other as Camera3D).current = false
	cam.make_current()
	if v[1] is String:
		if view_frame == frame:
			_place_in_wood()
	else:
		# Station metres through the terrain mesh's own frame, which follows the spinning drum
		var frame_xf := ground.global_transform
		var eye := _station_point(frame_xf, v[1])
		var target := _station_point(frame_xf, v[2])
		cam.global_position = eye
		var up := frame_xf.basis * Vector3.UP
		if absf((target - eye).normalized().dot(up.normalized())) > 0.95:
			up = frame_xf.basis * Vector3.BACK
		cam.look_at(target, up)
	cam.force_update_transform()
	# The first frames after a camera change still show the old view, so wait before saving
	if frame - view_frame >= SETTLE_FRAMES:
		var img := root.get_texture().get_image()
		var path := "%s/%s.png" % [out_dir, v[0]]
		img.save_png(path)
		print("saved ", path)
		view += 1
		view_frame = -1
	return false


## A point on the drum: u (radians), z and height above the floor in metres, as InteriorGen.map_point places it.
func _station_point(frame_xf: Transform3D, p: Array) -> Vector3:
	return frame_xf * InteriorGen.map_point(InteriorGen.SurfaceKind.CYLINDER, 35.6, float(p[0]), float(p[1]) / 100.0, float(p[2]) / 100.0, 100.0)


## Stand among the palms where the most of them are close together, looking along the wood.
func _place_in_wood() -> void:
	var mmi := pg.find_child("NagaiPalms", true, false) as MultiMeshInstance3D
	if mmi == null or mmi.multimesh == null:
		return
	var mm := mmi.multimesh
	var count := mm.instance_count
	var best := 0
	var best_n := -1
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for _sample in 400:
		var k := rng.randi_range(0, count - 1)
		var p := (mmi.global_transform * mm.get_instance_transform(k)).origin
		var near := 0
		for m in count:
			if m != k and (mmi.global_transform * mm.get_instance_transform(m)).origin.distance_squared_to(p) < 40.0 * 40.0:
				near += 1
		if near > best_n:
			best_n = near
			best = k
	var xf := mmi.global_transform * mm.get_instance_transform(best)
	var base := xf.origin
	cam.global_position = base + xf.basis.z * 6.0 + xf.basis.y * 2.5
	cam.look_at(base + xf.basis.y * 6.0, xf.basis.y)
	print("wood: palm %d of %d, %d palms within 40 m" % [best, count, best_n])
