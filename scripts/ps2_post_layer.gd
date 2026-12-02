class_name PS2PostLayer
extends CanvasLayer

## Dreamcast 480p widescreen 3D scaler + emulator upscaling & optional Bayer dither pass.
## Renders 3D natively at 480p (or 2x 960p / Native) via Viewport.SCALING_3D_MODE_BILINEAR
## while keeping CanvasLayer HUD overlays (layer >= 1) sharp at full window resolution.

const POST_SHADER := preload("res://shaders/ps2_post.gdshader")

enum RenderPreset {
	DREAMCAST_480P,
	DREAMCAST_480P_DITHER,
	EMU_2X_960P,
	EMU_NATIVE,
}

@export var preset: RenderPreset = RenderPreset.DREAMCAST_480P
@export_range(0.0, 1.0) var dither_strength: float = 0.35
@export_range(8.0, 64.0) var color_levels: float = 32.0
@export_range(0.0, 0.3) var scanline_strength: float = 0.04

var _rect: ColorRect
var _mat: ShaderMaterial


func _ready() -> void:
	layer = 0
	var gs := get_node_or_null("/root/GameState")
	if gs != null:
		preset = clampi(int(gs.get("video_preset")), 0, 3) as RenderPreset
	_mat = ShaderMaterial.new()
	_mat.shader = POST_SHADER
	_mat.set_shader_parameter("enable_pixel_snap", false)
	_mat.set_shader_parameter("dither_strength", dither_strength)
	_mat.set_shader_parameter("color_levels", color_levels)
	_mat.set_shader_parameter("scanline_strength", scanline_strength)

	_rect = ColorRect.new()
	_rect.name = "PS2PostRect"
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	add_child(_rect)

	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_apply_preset)
	_apply_preset()


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_scale = 1.0


func cycle_preset() -> void:
	preset = ((int(preset) + 1) % 4) as RenderPreset
	var gs := get_node_or_null("/root/GameState")
	if gs != null:
		gs.set("video_preset", int(preset))
	_apply_preset()


func get_preset_label() -> String:
	match preset:
		RenderPreset.DREAMCAST_480P:
			return "480p Dreamcast"
		RenderPreset.DREAMCAST_480P_DITHER:
			return "480p + Dither"
		RenderPreset.EMU_2X_960P:
			return "2x 960p Emu"
		_:
			return "Native"


func _apply_preset() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport()
	if vp == null:
		return

	var win_sz := Vector2(get_tree().root.size)
	if win_sz.y < 1.0 or win_sz.x < 1.0:
		win_sz = vp.get_visible_rect().size
	var win_h := maxf(1.0, win_sz.y)
	var aspect := clampf(win_sz.x / win_h, 0.5, 3.5)

	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	match preset:
		RenderPreset.DREAMCAST_480P:
			vp.scaling_3d_scale = clampf(480.0 / win_h, 0.25, 1.0)
			if _rect != null:
				_rect.visible = false
		RenderPreset.DREAMCAST_480P_DITHER:
			vp.scaling_3d_scale = clampf(480.0 / win_h, 0.25, 1.0)
			if _mat != null:
				_mat.set_shader_parameter("target_resolution", Vector2(roundf(480.0 * aspect), 480.0))
				_mat.set_shader_parameter("dither_strength", dither_strength)
				_mat.set_shader_parameter("color_levels", color_levels)
				# Scanlines beat against non-integer desktop heights (1080p = 2.25x): only on exact multiples of 480.
				_mat.set_shader_parameter("scanline_strength", scanline_strength if int(win_h) % 480 == 0 else 0.0)
			if _rect != null:
				_rect.visible = true
		RenderPreset.EMU_2X_960P:
			vp.scaling_3d_scale = clampf(960.0 / win_h, 0.25, 1.5)
			if _rect != null:
				_rect.visible = false
		RenderPreset.EMU_NATIVE:
			vp.scaling_3d_scale = 1.0
			if _rect != null:
				_rect.visible = false
