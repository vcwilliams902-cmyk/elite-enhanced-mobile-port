extends Node3D
## Stand-alone MahjongTable on a lit floor, playing the ported engine against three bots.
## Tap a tile to raise it, tap again to discard; calls appear bottom right.
##
## User args (after --):
##   --mj-rules=riichi        Riichi instead of Pacific
##   --mj-players=3           2-4 players
##   --mj-seed=42             fixed deal
##   --mj-shot=/tmp/mj.png    bots play every seat; screenshot after --mj-steps (default 70), quit
##                            (needs a window, not --headless)

@onready var table: MahjongTable = $MahjongTable

var game: MahjongGame
var _shot := ""
var _shot_steps := 70
var _frames := 0


func _ready() -> void:
	_stage()
	game = MahjongGame.new()
	game.table = table
	var deal_seed := -1
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		if kv.size() < 2:
			continue
		match kv[0]:
			"mj-rules":
				game.rules = kv[1]
			"mj-players":
				game.player_count = int(kv[1])
			"mj-seed":
				deal_seed = int(kv[1])
			"mj-shot":
				_shot = kv[1]
			"mj-steps":
				_shot_steps = int(kv[1])
	if _shot != "":
		game.autoplay = true
		game.bot_delay = 0.0
	add_child(game)
	table.sit()
	game.start(deal_seed)


func _stage() -> void:
	var env := WorldEnvironment.new()
	env.environment = load("res://resources/nagai_env.tres")
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.transform = Transform3D(Basis(Vector3(0.848048, 0, 0.529919), Vector3(0.34202, 0.766044, -0.545115), Vector3(-0.40558, 0.642788, 0.649642)), Vector3.ZERO)
	sun.light_color = Color(1, 0.94, 0.82)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 6.0
	sun.shadow_bias = 0.02
	add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8, 8)
	floor_mi.mesh = plane
	floor_mi.material_override = PS2MaterialLib.make_material(Color(0.86, 0.86, 0.84))
	add_child(floor_mi)


func _process(_delta: float) -> void:
	if _shot == "":
		return
	_frames += 1
	if _frames == _shot_steps or (game.round != null and game.round.phase == "ended" and _frames > 5):
		game.autoplay = false  # stop, and show the call bar as a player would see it
		game.set_process(false)
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_shot)
		print("saved ", _shot, " phase ", game.round.phase, " wall ", game.round.wall_remaining())
		get_tree().quit()
