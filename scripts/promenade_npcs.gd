class_name PromenadeNPCs
extends Node3D

## Spawns and animates 18 procedural ModularNPC (NPC Kit ps2) characters across Promenade Bay
## (shop attendants, conversing Coalition/DCT pairs, skybridge lookout, and strolling loops).

const DECK_Y := 0.28

var _walkers: Array[Dictionary] = []


static func create(seed_val: int, enclosed := false, block_promenade := false) -> PromenadeNPCs:
	var root := PromenadeNPCs.new()
	root.name = "PromenadeNPCs"
	if enclosed:
		root._populate_enclosed(seed_val, block_promenade)
	else:
		root._populate(seed_val)
	return root


## Hub-local point at plan radius r, angle a (degrees from +Z, the hero pad, towards +X), height y.
static func _at(r: float, a_deg: float, y: float) -> Vector3:
	var a := deg_to_rad(a_deg)
	return Vector3(sin(a) * r, y, cos(a) * r)


## Facing the hub centre from angle a (or away from it with out = true).
static func _face(a_deg: float, out := false) -> float:
	return deg_to_rad(a_deg) + (0.0 if out else PI)


## People for the enclosed promenade (assets/models/promenade_interior.glb): clerks behind the counters,
## a bartender, patrons, window watchers, and walkers on the atrium ring, the upper gallery, the café
## concourse and through the south corridor. Paths keep clear of its furniture and pillars.
func _populate_enclosed(seed_val: int, block_promenade := false) -> void:
	var y := DECK_Y + (0.012 if block_promenade else 0.0)
	var dais := y + (0.30 if block_promenade else 0.32)
	var up := y + (4.5 if block_promenade else 4.2)
	var bartender_r := 3.8 if block_promenade else 2.6
	var patron_r := 6.6 if block_promenade else 5.1

	_spawn_static("Clerk_CosmoMart", _at(19.0, 214.0, y), _face(214.0), "civilian_street", "Idle", seed_val + 101, "earthling")
	_spawn_static("Clerk_Outfitter", _at(19.0, 124.0, y), _face(124.0), "coalition_ops", "Talk", seed_val + 102, "dryas")
	_spawn_static("Bartender", _at(bartender_r, 160.0, dais), _face(160.0, true), "civilian_pro", "Talk", seed_val + 103, "earthling")
	_spawn_static("Clerk_Drydock", _at(19.0, 28.0, y), _face(28.0), "coalition_ops", "Idle", seed_val + 104, "zetan_belter")
	_spawn_static("Cook_Noodles", _at(20.9, 244.0, y), _face(244.0), "civilian_street", "Talk", seed_val + 105, "earthling")

	_spawn_static("Bar_Patron_A", _at(patron_r, 150.0, dais), _face(150.0), "civilian_street", "Talk", seed_val + 203, "earthling")
	_spawn_static("Bar_Patron_B", _at(patron_r, 250.0, dais), _face(250.0), "civilian_pro", "Idle", seed_val + 204, "zetan_belter")
	_spawn_static("Booth_Talker_A", _at(7.9, 38.0, dais), _face(38.0, true), "coalition_science", "Talk", seed_val + 201, "dryas")
	_spawn_static("Booth_Talker_B", _at(7.9, 52.0, dais), _face(52.0, true), "civilian_pro", "Talk", seed_val + 202, "earthling")
	_spawn_static("Balcony_Pair_A", _at(8.2, -3.0, up), PI * 0.5, "coalition_command", "Talk", seed_val + 206, "dryas")
	_spawn_static("Balcony_Pair_B", _at(8.2, 3.0, up), -PI * 0.5, "civilian_street", "Talk", seed_val + 207, "zetan_belter")
	_spawn_static("Gallery_Lookout", _at(18.3, 300.0, up), _face(300.0), "coalition_ops", "Idle", seed_val + 205, "zetan_belter")
	_spawn_static("Customs_Officer", _at(20.6, 117.0, up), _face(117.0), "coalition_science", "Idle", seed_val + 208, "dryas")
	_spawn_static("Window_Watcher_A", _at(35.9, 200.0, y), _face(200.0, true), "civilian_pro", "Idle", seed_val + 209, "earthling")
	_spawn_static("Window_Watcher_B", _at(35.9, 203.0, y), _face(203.0, true), "civilian_street", "Talk", seed_val + 210, "dryas")
	_spawn_static("Kiosk_Customer", _at(33.6, 165.0, y), _face(165.0), "civilian_pro", "Talk", seed_val + 211, "zetan_belter")
	_spawn_static("Kiosk_Customer_N", _at(33.6, 315.0, y), _face(315.0), "civilian_street", "Idle", seed_val + 213, "earthling")
	_spawn_static("Pool_Watcher_A", _at(11.6, 132.0, y), _face(132.0, true), "civilian_pro", "Talk", seed_val + 214, "dryas")
	_spawn_static("Pool_Watcher_B", _at(11.6, 138.0, y), _face(138.0, true), "coalition_science", "Idle", seed_val + 215, "earthling")
	_spawn_static("Pool_Watcher_C", _at(11.6, 315.0, y), _face(315.0, true), "civilian_street", "Idle", seed_val + 216, "zetan_belter")
	_spawn_static("Shopper_Records", _at(16.2, 154.0, y), _face(154.0, true), "civilian_street", "Idle", seed_val + 217, "earthling")
	_spawn_static("Shopper_Arcade", _at(16.2, 297.0, y), _face(297.0, true), "civilian_pro", "Talk", seed_val + 218, "dryas")
	_spawn_static("Gallery_Cinema_A", _at(18.5, 285.0, up), _face(285.0, true), "civilian_pro", "Talk", seed_val + 219, "earthling")
	_spawn_static("Gallery_Garden_A", _at(18.5, 210.0, up), _face(210.0, true), "coalition_science", "Idle", seed_val + 220, "dryas")
	_spawn_static("Cafe_Guest_A", _at(29.0, 128.0, y), _face(128.0, true), "civilian_street", "Talk", seed_val + 221, "zetan_belter")
	_spawn_static("Cafe_Guest_B", _at(29.0, 240.0, y), _face(240.0, true), "coalition_ops", "Idle", seed_val + 222, "earthling")
	_spawn_static("Train_Commuter", Vector3(19.0, up, 2.0), PI * 0.5, "coalition_ops", "Idle", seed_val + 212, "earthling")

	var atrium: Array[Vector3] = []
	for i in range(12):
		atrium.append(_at(11.3, 30.0 * i, y))
	var gallery := _ping_pong(18.3, 103.0, 412.0, 15.0, up)      # through the Berth A-1 platform, round to the wing
	var concourse := _ping_pong(35.9, 100.0, 412.0, 10.0, y)    # along the glass, past every gate
	var corridor: Array[Vector3] = [_at(12.0, 176.0, y), _at(33.0, 176.0, y), _at(33.0, 184.0, y), _at(12.0, 184.0, y)]

	_spawn_walker("Walker_Atrium_1", atrium, 0, 1.45, false, "civilian_pro", seed_val + 301, "dryas")
	_spawn_walker("Walker_Atrium_2", atrium, 3, 1.50, true, "coalition_ops", seed_val + 309, "earthling")
	_spawn_walker("Walker_Atrium_3", atrium, 6, 1.55, false, "civilian_street", seed_val + 302, "earthling")
	_spawn_walker("Walker_Atrium_4", atrium, 9, 1.40, true, "coalition_science", seed_val + 303, "zetan_belter")
	_spawn_walker("Walker_Gallery_1", gallery, 0, 1.50, false, "coalition_command", seed_val + 304, "dryas")
	_spawn_walker("Walker_Gallery_2", gallery, 11, 1.45, true, "civilian_street", seed_val + 310, "zetan_belter")
	_spawn_walker("Walker_Gallery_3", gallery, 22, 1.60, false, "civilian_pro", seed_val + 305, "earthling")
	_spawn_walker("Walker_Concourse_1", concourse, 0, 1.62, false, "civilian_street", seed_val + 306, "zetan_belter")
	_spawn_walker("Walker_Concourse_2", concourse, 40, 1.50, false, "coalition_ops", seed_val + 307, "earthling")
	_spawn_walker("Walker_Corridor", corridor, 0, 1.55, false, "civilian_street", seed_val + 308, "dryas")


## Points along an arc from a0 to a1 and back again, for a walker that turns at both ends.
static func _ping_pong(r: float, a0: float, a1: float, step: float, y: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var a := a0
	while a <= a1 + 0.01:
		out.append(_at(r, a, y))
		a += step
	for i in range(out.size() - 2, 0, -1):
		out.append(out[i])
	return out


func _populate(seed_val: int) -> void:
	var y := DECK_Y

	# 4 Shop Attendants inside the 4 hero storefronts (y + 0.06 matches shop interior floor top)
	_spawn_static("Clerk_Provisions", Vector3(-21.7, y + 0.06, 2.2), PI * 0.5, "civilian_street", "Idle", seed_val + 101, "earthling")
	_spawn_static("Clerk_Outfitter", Vector3(22.6, y + 0.06, -3.0), -PI * 0.5, "coalition_ops", "Talk", seed_val + 102, "dryas")
	_spawn_static("Clerk_Lounge", Vector3(-14.5, y + 0.06, 22.0), PI, "civilian_pro", "Talk", seed_val + 103, "earthling")
	_spawn_static("Clerk_Repair", Vector3(12.2, y + 0.06, 21.9), PI, "coalition_ops", "Idle", seed_val + 104, "zetan_belter")

	# 6 Conversing / Stationed NPCs around kiosks, patio, colonnade, and skybridge
	_spawn_static("DCT_Official", Vector3(7.8, y, -5.8), -PI * 0.45, "coalition_science", "Talk", seed_val + 201, "dryas")
	_spawn_static("DCT_Contractor", Vector3(6.6, y, -6.3), PI * 0.55, "civilian_pro", "Idle", seed_val + 202, "earthling")
	_spawn_static("Lounge_Patron_A", Vector3(-17.4, y, 11.2), -PI * 0.5, "civilian_street", "Talk", seed_val + 203, "earthling")
	_spawn_static("Lounge_Patron_B", Vector3(-14.4, y, 11.2), -PI * 0.5, "civilian_pro", "Idle", seed_val + 204, "zetan_belter")
	_spawn_static("Skybridge_Lookout", Vector3(3.2, y + 4.2, 19.8), 0.0, "coalition_ops", "Idle", seed_val + 205, "zetan_belter")
	_spawn_static("Outfitter_Officer", Vector3(14.6, y, -2.5), -PI * 0.5, "coalition_command", "Talk", seed_val + 206, "dryas")

	# 8 Strolling Pedestrians on 3 obstruction-free loops
	var loop_fountain: Array[Vector3] = []
	for i in range(8):
		var a := TAU * float(i) / 8.0
		loop_fountain.append(Vector3(cos(a) * 8.6, y, sin(a) * 8.6))

	var loop_plaza: Array[Vector3] = [
		Vector3(-6.2, y, -18.0),
		Vector3(6.2, y, -18.0),
		Vector3(13.2, y, -13.5),
		Vector3(13.2, y, 8.2),
		Vector3(6.2, y, 11.5),
		Vector3(-6.2, y, 11.5),
		Vector3(-13.2, y, 8.2),
		Vector3(-13.2, y, -13.5),
	]

	var loop_boulevard: Array[Vector3] = [
		Vector3(-5.5, y, 12.0),
		Vector3(-5.5, y, 33.5),
		Vector3(5.5, y, 33.5),
		Vector3(5.5, y, 12.0),
	]

	_spawn_walker("Walker_Fountain_1", loop_fountain, 0, 1.45, false, "civilian_pro", seed_val + 301, "dryas")
	_spawn_walker("Walker_Fountain_2", loop_fountain, 3, 1.55, false, "civilian_street", seed_val + 302, "earthling")
	_spawn_walker("Walker_Fountain_3", loop_fountain, 6, 1.40, true, "coalition_science", seed_val + 303, "zetan_belter")

	_spawn_walker("Walker_Plaza_1", loop_plaza, 0, 1.60, false, "coalition_command", seed_val + 304, "dryas")
	_spawn_walker("Walker_Plaza_2", loop_plaza, 3, 1.50, false, "civilian_pro", seed_val + 305, "earthling")
	_spawn_walker("Walker_Plaza_3", loop_plaza, 6, 1.72, true, "civilian_street", seed_val + 306, "zetan_belter")

	_spawn_walker("Walker_Blvd_1", loop_boulevard, 0, 1.62, false, "coalition_ops", seed_val + 307, "earthling")
	_spawn_walker("Walker_Blvd_2", loop_boulevard, 2, 1.55, true, "civilian_street", seed_val + 308, "dryas")


func _spawn_static(
	npc_name: String,
	pos: Vector3,
	rot_y: float,
	arch: String,
	anim: String,
	npc_seed: int,
	species: String = "auto"
) -> void:
	var npc := ModularNPC.new()
	npc.name = npc_name
	npc.archetype = arch
	npc.species_origin = species
	npc.initial_anim = anim
	npc.seed_id = npc_seed
	npc.position = pos
	npc.rotation.y = rot_y
	add_child(npc)


func _spawn_walker(
	npc_name: String,
	waypoints: Array[Vector3],
	start_idx: int,
	speed: float,
	reverse: bool,
	arch: String,
	npc_seed: int,
	species: String = "auto"
) -> void:
	var pts: Array[Vector3] = []
	pts.assign(waypoints)
	if reverse:
		pts.reverse()
	var idx := posmod(start_idx, pts.size())
	var next_idx := (idx + 1) % pts.size()
	var dir := (pts[next_idx] - pts[idx])
	var rot_y := atan2(dir.x, dir.z)

	var npc := ModularNPC.new()
	npc.name = npc_name
	npc.archetype = arch
	npc.species_origin = species
	npc.initial_anim = "Walk"
	npc.walk_speed = speed  # step rate matches the pace
	npc.seed_id = npc_seed
	npc.position = pts[idx]
	npc.rotation.y = rot_y
	add_child(npc)

	_walkers.append({
		"node": npc,
		"pts": pts,
		"target_idx": next_idx,
		"speed": speed,
	})


func _process(delta: float) -> void:
	for w in _walkers:
		var npc: ModularNPC = w["node"]
		var pts: Array[Vector3] = w["pts"]
		var target_idx: int = w["target_idx"]
		var target: Vector3 = pts[target_idx]
		var to_target := target - npc.position
		to_target.y = 0.0
		var dist := to_target.length()
		var step := float(w["speed"]) * delta

		if dist <= step + 0.05:
			npc.position = target
			target_idx = (target_idx + 1) % pts.size()
			w["target_idx"] = target_idx
			target = pts[target_idx]
			to_target = target - npc.position
			to_target.y = 0.0
			dist = to_target.length()

		if dist > 0.001:
			var dir := to_target / dist
			npc.position += dir * minf(step, dist)
			var target_yaw := atan2(dir.x, dir.z)
			npc.rotation.y = lerp_angle(npc.rotation.y, target_yaw, clampf(delta * 7.5, 0.0, 1.0))
