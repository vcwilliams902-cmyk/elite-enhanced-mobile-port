extends SceneTree

## Captures all three StationTheme interior styles (FRUTIGER_TOKYO, COMMERCIAL_NEON, INDUSTRIAL_FOUNDRY)
## inside the O'Neill Cylinder so we can visually verify coastlines, suspension bridge, NYC rotated grid,
## and brutalist concrete architecture.
## Run: godot --path . --resolution 1280x720 --script res://tests/three_styles_capture.gd -- docs/screens/three_styles

var pg: Node
var out_dir := "docs/screens/three_styles"
var frame := 0
var step := 0
var wait := 0
var cam: Camera3D

const STYLES := [
	{"id": StationTheme.Style.FRUTIGER_TOKYO, "tag": "frutiger_tokyo", "name": "Pacifica Station"},
	{"id": StationTheme.Style.COMMERCIAL_NEON, "tag": "commercial_neon", "name": "New Manhattan Hub"},
	{"id": StationTheme.Style.INDUSTRIAL_FOUNDRY, "tag": "industrial_foundry", "name": "Hephaestus Foundry"},
]
var style_idx := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.get_node("GameState").set("spawn_in_promenade", true)
	pg = (load("res://scenes/SpacePlayground.tscn") as PackedScene).instantiate()
	root.add_child(pg)


func _shot(name: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("captured ", name)


func _set_cylinder_cam(u_rad: float, z_m: float, alt_m: float, look_u: float, look_z: float, look_alt: float) -> void:
	var r_wall := 35.6 * 100.0
	var r_eye := r_wall - alt_m
	var eye := Vector3(cos(u_rad) * r_eye, sin(u_rad) * r_eye, z_m)
	var up := Vector3(-cos(u_rad), -sin(u_rad), 0.0)
	var r_tgt := r_wall - look_alt
	var tgt := Vector3(cos(look_u) * r_tgt, sin(look_u) * r_tgt, look_z)
	cam.transform = Transform3D(Basis.looking_at(tgt - eye, up), eye)


func _process(_delta: float) -> bool:
	frame += 1
	if wait > 0:
		wait -= 1
		return false
	var drum: Node3D = pg.station_ext.spinning_drum
	var hab: ONeillStation = pg.habitat
	match step:
		0:
			if frame < 90:
				return false
			cam = Camera3D.new()
			cam.far = 35000.0
			cam.fov = 66.0
			drum.add_child(cam)
			cam.make_current()
			# Ensure habitat lighting is full daylight/style-lit (as if inside cylinder)
			if pg.has_method("_set_habitat_light"):
				pg.call("_set_habitat_light", 1.0)
			step = 1
		1:
			var s: Dictionary = STYLES[style_idx]
			if style_idx > 0:
				hab.rebuild_interior(int(s["id"]), String(s["name"]))
				if pg.station_ext.flight_volume != null:
					pg.station_ext.flight_volume.heightmap = hab.heightmap
					pg.station_ext.flight_volume.set_city_boxes(hab.city_boxes)
			var theme := StationTheme.for_system("sol", String(s["name"]), "ONEILL", int(s["id"]))
			StationInteriorStyler.apply(drum, hab, theme)
			# Shot A: Sweeping cylinder vista from near the fore end looking over bay, suspension bridge & coastlines
			_set_cylinder_cam(InteriorGen.PROM_U_CENTER + 0.12, 5200.0, 950.0, InteriorGen.PROM_U_CENTER - 0.10, -2500.0, 120.0)
			wait = 25
			step = 2
		2:
			var tag: String = STYLES[style_idx]["tag"]
			_shot(tag + "_vista")
			# Shot B: Street-level curated GTA-3 / Persona 3 / Frutiger Aero district view with O'Neill sky overhead!
			var street := hab.hull_pivot.get_node_or_null("CuratedStopDistrict") as Node3D
			if street != null:
				var eye_s := street.transform * Vector3(14.0, 12.0, 44.0)
				var tgt_s := street.transform * Vector3(-28.0, 10.0, -24.0)
				var up_s := street.transform.basis.y.normalized()
				cam.transform = Transform3D(Basis.looking_at(tgt_s - eye_s, up_s), eye_s)
			else:
				_set_cylinder_cam(InteriorGen.PROM_U_CENTER + 0.42, -500.0, 320.0, InteriorGen.PROM_U_CENTER - 0.12, -3200.0, 40.0)
			wait = 25
			step = 3
		3:
			var tag: String = STYLES[style_idx]["tag"]
			_shot(tag + "_skyline")
			# Shot C: View down the center axis from the aft gate of the docking hall
			cam.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 14600.0))
			wait = 25
			step = 4
		4:
			var tag: String = STYLES[style_idx]["tag"]
			_shot(tag + "_axis")
			style_idx += 1
			if style_idx < STYLES.size():
				step = 1
			else:
				print("DONE: captured all 3 station styles to ", out_dir)
				quit(0)
				return true
	return false
