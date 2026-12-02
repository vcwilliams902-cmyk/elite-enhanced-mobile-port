class_name ShipBlueprint
extends RefCounted

## A ship as a block blueprint: a BlockGrid dictionary (see BlockGrid.to_dict) whose core is a ship_core module,
## plus bricks around and inside it. The grid is placed so the core module's model origin is the ship's origin,
## which makes the blueprint's ship frame the same as HeroShip's (-Z nose, +Y canopy, metres).
##
## In flight the core module itself is not drawn (HeroShipBuilder draws the hero hull and decks), turret bricks are
## not drawn (each becomes a PhaserTurret), and the grid has no collision. Everything else a player adds is drawn.
##
## Flight: thrust_scale() = (blueprint thrust / mass) / (stock hero blueprint's thrust / mass), clamped. The stock
## blueprint scores exactly 1.0, so the stock ship flies as it always has; added bricks weigh it down, thrusters
## speed it up.

const HERO_CELL_M := 2.5
const CORE_ROLE := "ship_core"
## Turret bricks outside any socket aim between their facing and the nose (1.28 gives the stock 38 degree splay
## for a side-facing turret, matching the sockets).
const NOSE_BIAS := 1.28
const THRUST_SCALE_MIN := 0.5
const THRUST_SCALE_MAX := 2.0

static var _hero_cache: Dictionary = {}


## The stock hero ship: the hero hull module plus a phaser turret brick in each weapon socket.
static func default_hero() -> Dictionary:
	if not _hero_cache.is_empty():
		return _hero_cache.duplicate(true)
	var g := BlockGrid.new()
	g.grid_name = "HeroShip"
	g.cell_m = HERO_CELL_M
	g.render_modules = false
	g.collision_enabled = false
	var core := g.place_brick(Vector3i(-10, -10, -20), "mod_hero_ship", "", 2, 1)
	for m: Dictionary in g.get_module_mounts(core):
		if String(m.get("kind", "")) != "weapon":
			continue
		var p: Vector3 = (m["transform"] as Transform3D).origin
		var cell := Vector3i(floori(p.x / HERO_CELL_M), floori(p.y / HERO_CELL_M), floori(p.z / HERO_CELL_M))
		var aim: Vector3 = m["aim"]
		var rot_y := 1 if aim.x < 0.0 else 3  # face out of the hull side: port -X is yaw 1, starboard +X is yaw 3
		g.place_brick(cell, "turret_mount", "hull_slate", rot_y, 0)
	_hero_cache = g.to_dict()
	g.flush()
	g.free()
	return _hero_cache.duplicate(true)


## The blueprint the hero ship flies with: the one in GameState (from the save or the builder), or the stock ship
## when there is none or it is not a usable hero blueprint.
static func hero_blueprint() -> Dictionary:
	var gs := _game_state()
	if gs != null:
		var saved: Dictionary = gs.get("ship_blueprint")
		if not saved.is_empty() and is_valid_hero(saved):
			return saved.duplicate(true)
	return default_hero()


## Puts a blueprint on the hero ship: into GameState and the save file. Returns false if it is not a usable hero
## blueprint (then nothing changes).
static func store_hero(data: Dictionary, write_save: bool = true) -> bool:
	if not is_valid_hero(data):
		return false
	var gs := _game_state()
	if gs == null:
		return false
	gs.set("ship_blueprint", data.duplicate(true))
	if write_save:
		SaveGame.update_ship_blueprint(gs)
	return true


## Back to the stock ship.
static func reset_hero(write_save: bool = true) -> void:
	var gs := _game_state()
	if gs == null:
		return
	gs.set("ship_blueprint", {})
	if write_save:
		SaveGame.update_ship_blueprint(gs)


## A hero blueprint is on the 2.5 m grid and has exactly one ship_core module.
static func is_valid_hero(data: Dictionary) -> bool:
	if absf(float(data.get("cell_m", 0.0)) - HERO_CELL_M) > 0.001:
		return false
	var list: Variant = data.get("bricks", null)
	if not list is Array:
		return false
	var cores := 0
	for item: Variant in list:
		if item is Dictionary:
			var part := BlockKit.get_part(String((item as Dictionary).get("part", "")))
			if BlockKit.is_module(part) and String(part.get("role", "")) == CORE_ROLE:
				cores += 1
	return cores == 1


## The GameState autoload, looked up by path (scripts run with --script cannot name autoloads directly).
static func _game_state() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("GameState")


## Builds a grid from a blueprint and aligns it to the core. `for_flight` sets it up to ride on HeroShip.
static func build_grid(data: Dictionary, for_flight: bool) -> BlockGrid:
	var g := BlockGrid.new()
	g.name = "BlueprintGrid"
	g.cell_m = float(data.get("cell_m", HERO_CELL_M))
	if for_flight:
		g.render_modules = false
		g.collision_enabled = false
		g.skip_roles = {"turret": true}
	g.from_dict(data)
	align_to_core(g)
	return g


## The brick id of the grid's ship_core module, or -1.
static func core_id(g: BlockGrid) -> int:
	for id: int in g.bricks.keys():
		if not g.is_module_brick(id):
			continue
		if String(BlockKit.get_part(String(g.bricks[id]["part"])).get("role", "")) == CORE_ROLE:
			return id
	return -1


## Moves the grid so the core module's model origin sits at the parent's origin (the ship's origin).
static func align_to_core(g: BlockGrid) -> void:
	var id := core_id(g)
	if id < 0:
		g.position = Vector3.ZERO
		return
	var part := BlockKit.get_part(String(g.bricks[id]["part"]))
	var model_origin := (g.brick_local_transform(id) * BlockGrid.module_model_transform(part)).origin
	g.position = -model_origin


## Phaser mounts in the ship frame: [{"name", "pos": Vector3, "yaw_deg": float}], same shape as
## CombatManager.MOUNTS. A turret brick holding a weapon socket uses the socket's exact place and aim.
static func weapon_mounts(g: BlockGrid) -> Array:
	var out: Array = []
	var sockets: Array = []
	var cid := core_id(g)
	if cid >= 0:
		sockets = g.get_module_mounts(cid)
	var offset := g.position
	for id: int in g.bricks.keys():
		var rec: Dictionary = g.bricks[id]
		if String(BlockKit.get_part(String(rec["part"])).get("role", "")) != "turret":
			continue
		var lo := Vector3(rec["origin"] as Vector3i) * g.cell_m
		var hi := Vector3((rec["origin"] as Vector3i) + (rec["span"] as Vector3i)) * g.cell_m
		var pos := Vector3.ZERO
		var aim := Vector3.ZERO
		var mount_name := "Turret_%d" % id
		for sock: Dictionary in sockets:
			if String(sock.get("kind", "")) != "weapon":
				continue
			var sp: Vector3 = (sock["transform"] as Transform3D).origin
			if sp.x >= lo.x and sp.x < hi.x and sp.y >= lo.y and sp.y < hi.y and sp.z >= lo.z and sp.z < hi.z:
				pos = sp
				aim = sock["aim"]
				mount_name = String(sock["name"])
				break
		if aim == Vector3.ZERO:
			var xf := g.brick_local_transform(id)
			pos = xf.origin
			var facing := -xf.basis.z
			aim = (facing + Vector3.FORWARD * NOSE_BIAS).normalized()
			if facing.dot(Vector3.FORWARD) > 0.99:
				aim = Vector3.FORWARD
		out.append({
			"name": mount_name,
			"pos": pos + offset,
			"yaw_deg": rad_to_deg(atan2(-aim.x, -aim.z)),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["name"]) < String(b["name"]))
	return out


## Thrust-to-mass of a blueprint relative to the stock hero ship (so the stock ship is exactly 1.0).
static func thrust_scale(g: BlockGrid) -> float:
	var base := stock_thrust_ratio()
	if base <= 0.0:
		return 1.0
	return clampf(thrust_ratio(g) / base, THRUST_SCALE_MIN, THRUST_SCALE_MAX)


static func thrust_ratio(g: BlockGrid) -> float:
	var st := g.get_stats()
	return float(st["thrust"]) / maxf(float(st["mass"]), 0.001)


static var _stock_ratio: float = -1.0


static func stock_thrust_ratio() -> float:
	if _stock_ratio < 0.0:
		var g := build_grid(default_hero(), true)
		_stock_ratio = thrust_ratio(g)
		g.free()
	return _stock_ratio
