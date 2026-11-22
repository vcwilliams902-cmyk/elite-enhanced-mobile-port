class_name SceneFade
extends RefCounted

## Fades to black, swaps the scene, then fades back in. Used for the walk handoffs
## (ship <-> promenade <-> ship interior) so they read as one motion instead of a hard cut.
## The fade layer lives under the scene tree root, so it survives the scene swap.

const FADE_OUT_S := 0.35
const FADE_IN_S := 0.35

static var _busy := false


static func change_scene(tree: SceneTree, path: String) -> void:
	if _busy:
		return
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
		tree.change_scene_to_file(path)
		var in_tween := layer.create_tween()
		in_tween.tween_property(rect, "color:a", 0.0, FADE_IN_S)
		in_tween.tween_callback(func() -> void:
			_busy = false
			layer.queue_free()
		)
	)
