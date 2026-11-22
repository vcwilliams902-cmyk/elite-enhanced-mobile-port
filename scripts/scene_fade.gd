class_name SceneFade
extends RefCounted

## Fades to black, runs a swap, then fades back in. Used for the walk handoffs so they read as one motion.
## The fade layer lives under the scene tree root, so it survives a scene swap.
## change_scene swaps the whole scene. fade_then runs any in-scene action (for example teleporting the walk
## player into another zone of the same scene) between the two halves of the fade.

const FADE_OUT_S := 0.35
const FADE_IN_S := 0.35

static var _busy := false


static func change_scene(tree: SceneTree, path: String) -> void:
	fade_then(tree, func() -> void:
		tree.change_scene_to_file(path)
	)


## Runs action while the screen is black, then calls on_done once the fade back in has finished.
## Returns false (and runs nothing) when another fade is already in progress.
static func fade_then(tree: SceneTree, action: Callable, on_done: Callable = Callable()) -> bool:
	if _busy:
		return false
	_busy = true

	var layer := CanvasLayer.new()
	layer.name = "SceneFadeLayer"
	layer.layer = 128
	var rect := ColorRect.new()
	rect.color = Color(0.0, 0.0, 0.0, 0.0)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(rect)
	tree.root.add_child(layer)

	var out_tween := layer.create_tween()
	out_tween.tween_property(rect, "color:a", 1.0, FADE_OUT_S)
	out_tween.tween_callback(func() -> void:
		action.call()
		var in_tween := layer.create_tween()
		in_tween.tween_property(rect, "color:a", 0.0, FADE_IN_S)
		in_tween.tween_callback(func() -> void:
			_busy = false
			layer.queue_free()
			if on_done.is_valid():
				on_done.call()
		)
	)
	return true
