extends SceneTree

## Headless check of the Starter Corvette's living-room portholes on the real starter_ship.glb: two panes, one per
## living wall; the hull is on the layer the window camera skips; panes show only while the walker is inside.
## Run: godot --headless --path <project> --script res://tests/starter_living_window_test.gd

var failures := 0
var _frame := 0
var _model: Node3D
var _win: StarterLivingWindow


func _initialize() -> void:
	var packed := load("res://assets/models/starter_ship.glb") as PackedScene
	if packed == null:
		_check("starter_ship.glb loads", false)
		_finish()
		return
	_model = packed.instantiate() as Node3D
	_model.name = "StarterShipModel"
	root.add_child(_model)
	_win = StarterLivingWindow.new()
	_win.name = "StarterLivingWindow"
	root.add_child(_win)


## setup() needs the node in the tree (it reads the viewport), so it runs on the second frame, not in _initialize.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 2:
		return false
	_win.setup(_model, Environment.new(), 4000.0)
	_run_checks()
	_finish()
	return false


func _run_checks() -> void:
	var model := _model
	var win := _win
	_check("two living-room panes", win.pane_count() == 2, "got %d" % win.pane_count())
	var port := model.get_node_or_null("LivingWindow_Port") as MeshInstance3D
	var stbd := model.get_node_or_null("LivingWindow_Stbd") as MeshInstance3D
	_check("panes sit on both living walls", port != null and stbd != null
		and absf(port.position.x + StarterLivingWindow.PANE_X) < 0.001
		and absf(stbd.position.x - StarterLivingWindow.PANE_X) < 0.001)
	_check("panes are on the pane layer only", port != null and port.layers == StarterLivingWindow.PANE_LAYER)

	var hull_visuals := 0
	var wrong_layer := 0
	for n in model.find_children("*", "VisualInstance3D", true, false):
		if n == port or n == stbd:
			continue
		hull_visuals += 1
		if (n as VisualInstance3D).layers != StarterLivingWindow.HULL_LAYER:
			wrong_layer += 1
	_check("every hull visual is on the hull layer", hull_visuals > 0 and wrong_layer == 0,
		"%d visuals, %d off-layer" % [hull_visuals, wrong_layer])

	var cam_found: Camera3D = null
	for c in win.find_children("*", "Camera3D", true, false):
		cam_found = c as Camera3D
	_check("window camera skips the hull and the panes",
		cam_found != null and (cam_found.cull_mask & StarterLivingWindow.HULL_LAYER) == 0
		and (cam_found.cull_mask & StarterLivingWindow.PANE_LAYER) == 0,
		"cull_mask %d" % (cam_found.cull_mask if cam_found != null else -1))

	_check("panes hidden when not walking", port != null and not port.visible and not stbd.visible)
	var main_cam := Camera3D.new()
	root.add_child(main_cam)
	win.set_active(true, main_cam)
	_check("panes shown while walking the interior", port.visible and stbd.visible)
	win.set_active(false, main_cam)
	_check("panes hidden again after walking", not port.visible and not stbd.visible)


func _check(label: String, ok: bool, detail: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + label + ("" if detail.is_empty() else " (" + detail + ")"))
	if not ok:
		failures += 1


func _finish() -> void:
	print("RESULT: %s (%d failures)" % ["ok" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)
