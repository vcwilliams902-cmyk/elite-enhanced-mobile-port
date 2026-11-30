class_name PromenadeMahjong
extends Node3D
## The mahjong table in the Starport Lounge. While nobody sits there, bots play on their own so the
## table looks lived-in. Sitting down starts a fresh game against three bots; standing up hands the
## seat back to the bots. ONeillPromenade adds it with install() and treats "mahjong" like a terminal.

const TABLE_SCENE := preload("res://mahjong/MahjongTable.tscn")
## In the lounge: on the open teal ring between the bar (stools at 4.75 m) and the columns (9.75 m),
## at plan angle 180, clear of the booth bays (45, 135, 315), whose banquettes and game tables are
## part of the kit, and of the balcony stair (225). Plan angle from the hero pad (+Z)
## towards +X, as PromenadeKit._ring. Floor is the lounge dais top (kit deck 0.28 + 0.012 + 0.30).
const LOUNGE_R := 7.4
const LOUNGE_ANGLE_DEG := 180.0
const DAIS_Y := 0.592
const INTERACT_RADIUS := 2.4
## Bots only play while the player is this close (metres), to save the work elsewhere.
const IDLE_PLAY_RANGE := 40.0
const STATION_ID := "mahjong"
## Set to false to leave the table out of the lounge entirely (for comparing performance).
const ENABLED := true

var table: MahjongTable
var game: MahjongGame
var seated := false
var _player: Node3D
var _players: Array[ModularNPC] = []  # the people at seats 0..3 (null where the seat has none)
const STOOL_R := 0.8
const SEAT_H := 0.48
const SEAT_ARCHETYPES := ["civilian_street", "coalition_ops", "civilian_pro", "coalition_science"]
const SEAT_SPECIES := ["earthling", "zetan_belter", "dryas", "earthling"]


## Build the table in the station's lounge and add its interaction point. Returns null when the
## enclosed promenade (PromenadeHub) is missing.
static func install(station: ONeillStation) -> PromenadeMahjong:
	if not ENABLED:
		return null
	var hub := station.hull_pivot.find_child("PromenadeHub", false, false) as Node3D
	if hub == null:
		push_warning("Mahjong: no PromenadeHub in the station, table not placed")
		return null
	var a := deg_to_rad(LOUNGE_ANGLE_DEG)
	var node := PromenadeMahjong.new()
	node.name = "LoungeMahjong"
	if hub.get_node_or_null("StarportPlaza") != null:
		# Inside Quark's BBS/Bar alcove on the Oval Starport Plaza
		node.transform = Transform3D(Basis.IDENTITY, Vector3(7.2, 0.06, -14.4))
	else:
		# seat 0 faces out from the bar, so the player sits looking in towards it
		node.transform = Transform3D(Basis(Vector3.UP, a), Vector3(sin(a) * LOUNGE_R, DAIS_Y, cos(a) * LOUNGE_R))
	hub.add_child(node)
	station.promenade_stations.append({
		"id": STATION_ID,
		"label": "Mahjong Table\n[E] Sit Down and Play",
		"local_pos": hub.transform * (node.transform * Vector3(0.0, 1.0, 0.0)),
		"radius": INTERACT_RADIUS,
	})
	return node


func _ready() -> void:
	table = TABLE_SCENE.instantiate() as MahjongTable
	add_child(table)
	table.interactive = false
	table.camera.far = 600.0
	# The promenade's own lights barely reach a table, so it carries a lamp of its own over the felt.
	var lamp := SpotLight3D.new()
	lamp.name = "TableLamp"
	lamp.position = Vector3(0.0, 1.5, 0.15)
	lamp.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	lamp.light_color = Color(1.0, 0.93, 0.8)
	lamp.light_energy = 3.0
	lamp.spot_range = 2.4
	lamp.spot_angle = 48.0
	lamp.spot_attenuation = 0.6
	lamp.shadow_enabled = true
	lamp.shadow_bias = 0.02
	table.add_child(lamp)
	game = MahjongGame.new()
	game.table = table
	game.autoplay = true
	game.bot_delay = 0.9
	game.leave_button = true
	add_child(game)
	game.set_overlay(false)
	game.start()
	_seat_npcs()


## Four regulars, one per stool, facing the felt. The viewer's own seat is theirs while nobody sits.
func _seat_npcs() -> void:
	for i in 4:
		var a := i * PI / 2.0
		var npc := ModularNPC.new()
		npc.name = "Player%d" % i
		npc.archetype = SEAT_ARCHETYPES[i]
		npc.species_origin = SEAT_SPECIES[i]
		npc.seed_id = 7100 + i
		# a hair behind the stool's centre so the thighs reach over the edge
		npc.position = Vector3(sin(a), 0.0, cos(a)) * (STOOL_R + 0.03)
		npc.rotation.y = a + PI
		add_child(npc)
		npc.sit(SEAT_H)
		_players.append(npc)


## Whether the bots should keep playing: only while someone is near enough to see it.
func watch(player: Node3D) -> void:
	_player = player


func _process(_delta: float) -> void:
	if seated or _player == null:
		return
	game.set_process(global_position.distance_to(_player.global_position) < IDLE_PLAY_RANGE)


func sit() -> void:
	seated = true
	game.set_process(true)
	game.autoplay = false
	game.bot_delay = 0.45
	game.start()
	game.set_overlay(true)
	table.interactive = true
	_players[0].visible = false  # the viewer is in that seat now
	table.sit()


## Stand up: the bots take the seat again. The caller makes its own camera current.
func stand() -> void:
	seated = false
	table.interactive = false
	_players[0].visible = true
	table.selected = -1
	game.set_overlay(false)
	game.autoplay = true
	game.bot_delay = 0.9
	game.start()
