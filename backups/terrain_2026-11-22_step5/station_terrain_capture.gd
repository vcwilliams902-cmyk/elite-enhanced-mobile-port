extends SceneTree

## Brief screenshot window for the station land (farms, woods, end caps). Not a pass or fail test.
## Run in a window, not headless: godot --path <project> --script res://tests/station_terrain_capture.gd -- <folder>
## Saves one PNG per view into the folder given after "--".

const PU := -PI * 0.5
## name, eye and look-at as [u radians, z metres, height above the floor in metres]
const VIEWS := [
	["ground_promenade", [PU, 6300.0, 166.0], [PU + 0.35, 6350.0, 120.0]],
	["air_fields_across", [PU, 4000.0, 900.0], [PU + 0.9, 4000.0, 0.0]],
	["air_mountains_fore", [PU + 0.4, 9500.0, 600.0], [PU + 0.4, 11800.0, 0.0]],
	["air_mountains_aft", [PU + 0.4, -9000.0, 600.0], [PU + 0.4, -12600.0, 0.0]],
]

var pg: Node
var cam: Camera3D
var frame := 0
var view := 0
var settled_at := -10
var out_dir := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	root.get_node("GameState").set("spawn_in_promenade", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)
	cam = Camera3D.new()
	cam.far = 9000.0
	cam.fov = 70.0
	pg.add_child(cam)
	cam.current = false


## A point on the drum: u (radians), z and height above the floor in metres, as InteriorGen.map_point places it.
func _station_point(frame_xf: Transform3D, p: Array) -> Vector3:
	return frame_xf * InteriorGen.map_point(InteriorGen.SurfaceKind.CYLINDER, 35.6, float(p[0]), float(p[1]) / 100.0, float(p[2]) / 100.0, 100.0)


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 240:
		return false
	if view >= VIEWS.size():
		quit(0)
		return true
	var v: Array = VIEWS[view]
	if view == 0:
		# the first view is the game's own on-foot camera, as the player sees it
		pass
	else:
		for other in pg.find_children("*", "Camera3D", true, false):
			(other as Camera3D).current = false
		cam.make_current()
	# Station metres through the terrain mesh's own frame, which follows the spinning drum
	var ground := pg.find_child("NagaiTerrain", true, false) as Node3D
	if ground == null:
		push_error("no terrain in the scene")
		quit(1)
		return true
	var frame_xf := ground.global_transform
	var eye := _station_point(frame_xf, v[1])
	var target := _station_point(frame_xf, v[2])
	cam.global_position = eye
	var up := frame_xf.basis * Vector3.UP
	if absf((target - eye).normalized().dot(up.normalized())) > 0.95:
		up = frame_xf.basis * Vector3.BACK
	cam.look_at(target, up)
	cam.force_update_transform()
	if frame % 4 == 0 and frame - settled_at >= 4:
		settled_at = frame
		var img := root.get_texture().get_image()
		var path := "%s/%s.png" % [out_dir, v[0]]
		img.save_png(path)
		print("saved ", path)
		view += 1
	return false
