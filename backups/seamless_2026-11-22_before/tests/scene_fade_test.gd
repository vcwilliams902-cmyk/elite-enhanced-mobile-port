extends SceneTree

## Headless check for SceneFade: the swap happens, the fade layer is removed afterwards,
## and a second request during a fade is ignored.
## Run: godot --headless --path <project> --script res://tests/scene_fade_test.gd

const TARGET := "res://scenes/Milestone1Demo.tscn"

var elapsed := 0.0
var failures := 0
var second_call_done := false


func _initialize() -> void:
	SceneFade.change_scene(self, TARGET)
	# A second request during the fade must be ignored.
	SceneFade.change_scene(self, "res://scenes/SpacePlayground.tscn")


func _process(delta: float) -> bool:
	elapsed += delta
	if not second_call_done and elapsed > 0.05:
		second_call_done = true
		var layers := 0
		for child in root.get_children():
			if child.name == "SceneFadeLayer":
				layers += 1
		_check("one fade layer while fading", layers == 1, "found %d" % layers)
	if elapsed < 2.5:
		return false

	var scene_path := current_scene.scene_file_path if current_scene != null else ""
	_check("scene swapped to target", scene_path == TARGET, "now %s" % scene_path)
	var leftover := 0
	for child in root.get_children():
		if child.name == "SceneFadeLayer":
			leftover += 1
	_check("fade layer removed afterwards", leftover == 0, "found %d" % leftover)
	print("SUMMARY: %s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures > 0 else 0)
	return true


func _check(label: String, ok: bool, detail: String) -> void:
	print("%s: %s (%s)" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures += 1
