class_name PromenadeNPCs
extends Node3D

## Spawns and animates 18 procedural ModularNPC characters across Promenade Bay
## (shop attendants, conversing Coalition/DCT pairs, skybridge lookout, and strolling loops).

const DECK_Y := 0.28

var _walkers: Array[Dictionary] = []


static func create(seed_val: int) -> PromenadeNPCs:
	var root := PromenadeNPCs.new()
	root.name = "PromenadeNPCs"
	root._populate(seed_val)
	return root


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
