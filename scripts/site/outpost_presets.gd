class_name OutpostPresets
extends RefCounted

## Modular .site outpost layouts built 100% from OutpostKit pieces (ported from Block-Kit-Idea).
## Swap any OutpostKit.STYLES key ("coastal", "frontier", "crimson", "erani", "freeport", "cryo", "mixed")
## to immediately re-skin the entire compound for any Traveller World Card.

const OutpostKitRef := preload("res://scripts/site/outpost_kit.gd")

const S := 0   # South (+Z)
const E := 4   # East (+X)
const N := 8   # North (-Z)
const W := 12  # West (-X)

const Y0 := OutpostKitRef.BASE_DECK_Y
const Y1 := OutpostKitRef.BASE_DECK_Y + OutpostKitRef.STORY_HEIGHT
const Y2 := OutpostKitRef.BASE_DECK_Y + OutpostKitRef.STORY_HEIGHT * 2.0


static func _p(piece_id: String, x: float, y: float, z: float, rot_step: int, mixed_pack: String = "frontier") -> Dictionary:
	return {
		"pieceId": piece_id,
		"x": x,
		"y": y,
		"z": z,
		"rotStep": posmod(rot_step, 16),
		"mixedPack": mixed_pack,
	}


## Preset 1: 2-Story Frontier Outpost + 4x4 Landing Pad + Cantina Porch (exact Block-Kit-Idea layout).
static func outpost_compound() -> Array[Dictionary]:
	var list: Array[Dictionary] = []

	# 1. Main 2-story Outpost Core (3x3 tiles: x in [-4, 0], z in [-4, 0])
	for gx in [-4.0, -2.0, 0.0]:
		for gz in [-4.0, -2.0, 0.0]:
			list.append(_p("floor_2x2", gx, Y0, gz, S, "frontier"))

	# Ground floor walls
	list.append(_p("wall_window", -4, Y0, 1, S, "frontier"))
	list.append(_p("wall_door", -2, Y0, 1, S, "frontier"))
	list.append(_p("wall_window", 0, Y0, 1, S, "frontier"))

	list.append(_p("wall_canted", -4, Y0, -5, N, "frontier"))
	list.append(_p("wall_flat", -2, Y0, -5, N, "frontier"))
	list.append(_p("wall_canted", 0, Y0, -5, N, "frontier"))

	list.append(_p("wall_canted", -5, Y0, -4, W, "frontier"))
	list.append(_p("wall_door", -5, Y0, -2, W, "frontier"))
	list.append(_p("wall_canted", -5, Y0, 0, W, "frontier"))

	list.append(_p("wall_flat", 1, Y0, -4, E, "frontier"))
	list.append(_p("wall_door", 1, Y0, -2, E, "coastal"))
	list.append(_p("wall_window", 1, Y0, 0, E, "coastal"))

	# Ground floor corner ribs + buttresses + fascia beams + entrance awning
	for cx in [-5.0, -3.0, -1.0, 1.0]:
		list.append(_p("corner_rib", cx, Y0, 1, S, "frontier"))
		list.append(_p("corner_rib", cx, Y0, -5, N, "frontier"))
	for cz in [-3.0, -1.0]:
		list.append(_p("corner_rib", -5, Y0, cz, W, "frontier"))
		list.append(_p("corner_rib", 1, Y0, cz, E, "frontier"))

	list.append(_p("strut_buttress", -5, Y0, -5, W, "frontier"))
	list.append(_p("strut_buttress", -5, Y0, 1, W, "frontier"))
	list.append(_p("strut_buttress", -4, Y0, -5, N, "frontier"))
	list.append(_p("strut_buttress", 0, Y0, -5, N, "frontier"))

	for gx in [-4.0, -2.0, 0.0]:
		list.append(_p("beam_trim", gx, Y1 - 0.1, 1, S, "frontier"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, -5, N, "frontier"))
	for gz in [-4.0, -2.0, 0.0]:
		list.append(_p("beam_trim", -5, Y1 - 0.1, gz, W, "frontier"))
		list.append(_p("beam_trim", 1, Y1 - 0.1, gz, E, "frontier"))
	list.append(_p("awning_louver", -2, Y0 + 2.85, 1, S, "frontier"))

	# 2. Story 2 Command Loft + Observation Balcony
	for gx in [-4.0, -2.0, 0.0]:
		for gz in [-4.0, -2.0, 0.0]:
			list.append(_p("floor_2x2", gx, Y1, gz, S, "frontier"))
		list.append(_p("half_floor", gx, Y1, 1.5, S, "coastal"))

	list.append(_p("wall_window", -4, Y1, -1, S, "coastal"))
	list.append(_p("wall_door", -2, Y1, -1, S, "coastal"))
	list.append(_p("wall_window", 0, Y1, -1, S, "coastal"))
	list.append(_p("wall_canted", -4, Y1, -5, N, "frontier"))
	list.append(_p("wall_window", -2, Y1, -5, N, "frontier"))
	list.append(_p("wall_canted", 0, Y1, -5, N, "frontier"))
	list.append(_p("wall_window", -5, Y1, -4, W, "frontier"))
	list.append(_p("wall_window", -5, Y1, -2, W, "frontier"))
	list.append(_p("wall_flat", 1, Y1, -4, E, "coastal"))
	list.append(_p("wall_window", 1, Y1, -2, E, "coastal"))

	list.append(_p("wall_half", -4, Y1, 2.0, S, "coastal"))
	list.append(_p("wall_half", -2, Y1, 2.0, S, "coastal"))
	list.append(_p("wall_half", 0, Y1, 2.0, S, "coastal"))
	list.append(_p("wall_half", -5, Y1, 0, W, "coastal"))

	for cx in [-5.0, -3.0, -1.0, 1.0]:
		list.append(_p("corner_rib", cx, Y1, -1, S, "frontier"))
		list.append(_p("corner_rib", cx, Y1, -5, N, "frontier"))
	list.append(_p("corner_rib", -5, Y1, -3, W, "frontier"))
	list.append(_p("corner_rib", 1, Y1, -3, E, "frontier"))

	for gx in [-4.0, -2.0, 0.0]:
		list.append(_p("beam_trim", gx, Y2 - 0.08, -1, S, "frontier"))
		list.append(_p("beam_trim", gx, Y2 - 0.08, -5, N, "frontier"))
		list.append(_p("roof_angled", gx, Y2, -2, S, "frontier"))
		list.append(_p("roof_angled", gx, Y2, -4, N, "frontier"))
	for gz in [-4.0, -2.0]:
		list.append(_p("beam_trim", -5, Y2 - 0.08, gz, W, "frontier"))
		list.append(_p("beam_trim", 1, Y2 - 0.08, gz, E, "frontier"))

	# 45-degree gable walls sealing both roof ends
	list.append(_p("wall_45", -5, Y2, -2, E, "frontier"))
	list.append(_p("wall_45", -5, Y2, -4, W, "frontier"))
	list.append(_p("wall_45", 1, Y2, -2, E, "frontier"))
	list.append(_p("wall_45", 1, Y2, -4, W, "frontier"))

	list.append(_p("awning_louver", -2, Y1 + 2.85, -1, S, "coastal"))
	list.append(_p("prop_terminal", -4.0, Y1, 0.4, 2, "frontier"))
	list.append(_p("prop_crate", -0.2, Y1, 0.8, 1, "coastal"))

	# 3. Cantina Porch Wing (East side)
	for gx in [2.0, 4.0, 6.0]:
		for gz in [-4.0, -2.0, 0.0]:
			list.append(_p("floor_2x2", gx, Y0, gz, S, "coastal"))
		list.append(_p("half_floor", gx, Y0, 1.5, S, "coastal"))

	list.append(_p("wall_window", 2, Y0, -1, S, "coastal"))
	list.append(_p("wall_door", 4, Y0, -1, S, "coastal"))
	list.append(_p("wall_window", 6, Y0, -1, S, "coastal"))
	list.append(_p("wall_flat", 2, Y0, -5, N, "coastal"))
	list.append(_p("wall_window", 4, Y0, -5, N, "coastal"))
	list.append(_p("wall_canted", 6, Y0, -5, N, "coastal"))
	list.append(_p("wall_canted", 7, Y0, -4, E, "coastal"))
	list.append(_p("wall_window", 7, Y0, -2, E, "coastal"))
	list.append(_p("wall_half", 7, Y0, 0, E, "coastal"))
	list.append(_p("wall_half", 6, Y0, 2.0, S, "coastal"))

	for cx in [3.0, 5.0, 7.0]:
		list.append(_p("corner_rib", cx, Y0, -1, S, "coastal"))
		list.append(_p("corner_rib", cx, Y0, -5, N, "coastal"))
		list.append(_p("corner_rib", cx, Y0, 1, S, "coastal"))
	list.append(_p("corner_rib", 7, Y0, -3, E, "coastal"))

	for gx in [2.0, 4.0, 6.0]:
		list.append(_p("floor_2x2", gx, Y1, -4, S, "coastal"))
		list.append(_p("floor_2x2", gx, Y1, -2, S, "coastal"))
		list.append(_p("roof_angled", gx, Y1, -2, S, "coastal"))
		list.append(_p("roof_angled", gx, Y1, -4, N, "coastal"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, -1, S, "coastal"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, -5, N, "coastal"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, 1, S, "coastal"))
		list.append(_p("awning_louver", gx, Y0 + 2.85, -1, S, "coastal"))
	list.append(_p("wall_45", 7, Y1, -2, E, "coastal"))
	list.append(_p("wall_45", 7, Y1, -4, W, "coastal"))
	for gz in [-4.0, -2.0, 0.0]:
		list.append(_p("beam_trim", 7, Y1 - 0.1, gz, E, "coastal"))

	# Exterior staircase climbing from courtyard (z=+5) flush to Story 2 Balcony front edge (z=+1, Y1)
	list.append(_p("floor_2x2", 2, Y1, 0, S, "coastal"))
	list.append(_p("beam_trim", 2, Y1 - 0.1, 1, S, "coastal"))
	list.append(_p("stairs", 2, Y0, 4, S, "frontier"))
	list.append(_p("half_floor", 2, Y0, 5.5, S, "frontier"))

	list.append(_p("prop_terminal", 5.8, Y0, 0.2, 14, "coastal"))
	list.append(_p("prop_crate", 6.1, Y0, -0.4, 0, "coastal"))
	list.append(_p("prop_crate", 0.2, Y0, 2.3, 1, "frontier"))
	list.append(_p("prop_crate", -0.9, Y0, 2.4, 3, "frontier"))

	# 4. Courtyard Walkway + Elevated 4x4 Landing Pad
	for gx in [-4.0, -2.0, 0.0, 2.0]:
		list.append(_p("floor_2x2", gx, Y0, 2, S, "frontier"))
	list.append(_p("floor_2x2", 2, Y0, 4, S, "frontier"))
	list.append(_p("half_floor", -2, Y0, 3.5, S, "frontier"))
	for gz in [-2.0, 0.0, 2.0]:
		list.append(_p("floor_2x2", -6, Y0, gz, S, "frontier"))

	for gx in [-14.0, -12.0, -10.0, -8.0]:
		for gz in [-4.0, -2.0, 0.0, 2.0]:
			list.append(_p("floor_2x2", gx, Y0, gz, S, "frontier"))
	for gx in [-12.0, -10.0]:
		list.append(_p("half_floor", gx, Y0, 3.5, S, "frontier"))
		list.append(_p("half_floor", gx, Y0, -5.5, N, "frontier"))
	for gz in [-2.0, 0.0]:
		list.append(_p("half_floor", -15.5, Y0, gz, W, "frontier"))

	list.append(_p("wall_half", -14, Y0, -5, N, "frontier"))
	list.append(_p("wall_half", -8, Y0, -5, N, "frontier"))
	list.append(_p("wall_half", -14, Y0, 3, S, "frontier"))
	list.append(_p("wall_half", -8, Y0, 3, S, "frontier"))

	list.append(_p("prop_beacon", -14.4, Y0, -4.4, 2, "frontier"))
	list.append(_p("prop_beacon", -7.6, Y0, -4.4, 14, "frontier"))
	list.append(_p("prop_beacon", -14.4, Y0, 2.4, 6, "frontier"))
	list.append(_p("prop_beacon", -7.6, Y0, 2.4, 10, "frontier"))
	list.append(_p("prop_terminal", -6.2, Y0, -3.2, 12, "frontier"))
	list.append(_p("prop_crate", -6.3, Y0, 2.2, 0, "frontier"))
	list.append(_p("prop_crate", -6.3, Y0, 1.3, 1, "frontier"))
	list.append(_p("prop_crate", -6.3, Y0 + 0.78, 2.15, 2, "frontier"))
	return list


## Preset 2: Compact 2x2 Listening Relay Pavilion using 45-degree hip-roof corners.
static func relay_pavilion() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for gx in [-1.0, 1.0]:
		for gz in [-1.0, 1.0]:
			list.append(_p("floor_2x2", gx, Y0, gz, S, "frontier"))
	list.append(_p("wall_door", -1, Y0, 2, S, "frontier"))
	list.append(_p("wall_window", 1, Y0, 2, S, "frontier"))
	list.append(_p("wall_canted", -1, Y0, -2, N, "frontier"))
	list.append(_p("wall_canted", 1, Y0, -2, N, "frontier"))
	list.append(_p("wall_window", -2, Y0, -1, W, "frontier"))
	list.append(_p("wall_window", -2, Y0, 1, W, "frontier"))
	list.append(_p("wall_window", 2, Y0, -1, E, "frontier"))
	list.append(_p("wall_window", 2, Y0, 1, E, "frontier"))
	for cx in [-2.0, 0.0, 2.0]:
		list.append(_p("corner_rib", cx, Y0, 2, S, "frontier"))
		list.append(_p("corner_rib", cx, Y0, -2, N, "frontier"))
	list.append(_p("corner_rib", -2, Y0, 0, W, "frontier"))
	list.append(_p("corner_rib", 2, Y0, 0, E, "frontier"))
	# 4-way 45-degree hip roof pyramid
	list.append(_p("roof_45_hip", 1, Y1, 1, S, "frontier"))
	list.append(_p("roof_45_hip", 1, Y1, -1, E, "frontier"))
	list.append(_p("roof_45_hip", -1, Y1, -1, N, "frontier"))
	list.append(_p("roof_45_hip", -1, Y1, 1, W, "frontier"))
	list.append(_p("prop_terminal", 0.0, Y0, -0.8, S, "frontier"))
	list.append(_p("prop_beacon", -2.2, Y0, 2.4, S, "frontier"))
	list.append(_p("prop_beacon", 2.2, Y0, 2.4, S, "frontier"))
	return list


## Preset 3: Multi-Genre Street District (Brick/Medieval Shop + Modern Office + Suburban Cottage).
## Best built with style_id = "mixed" so each building displays its own architectural pack.
static func street_district() -> Array[Dictionary]:
	var list: Array[Dictionary] = []

	for gx in [-8.0, -6.0, -4.0, -2.0, 0.0, 2.0, 4.0, 6.0, 8.0]:
		list.append(_p("floor_2x2", gx, Y0, 2, S, "brick"))
		list.append(_p("half_floor", gx, Y0, 3.5, S, "brick"))

	# 1. West Building: 2-story Brick / Medieval gable shop
	for gx in [-8.0, -6.0, -4.0]:
		for gz in [-4.0, -2.0, 0.0]:
			list.append(_p("floor_2x2", gx, Y0, gz, S, "brick"))
			list.append(_p("floor_2x2", gx, Y1, gz, S, "medieval"))
	list.append(_p("wall_window", -8, Y0, 1, S, "brick"))
	list.append(_p("wall_door", -6, Y0, 1, S, "brick"))
	list.append(_p("wall_window", -4, Y0, 1, S, "brick"))
	for gx in [-8.0, -6.0, -4.0]:
		list.append(_p("wall_flat", gx, Y0, -5, N, "brick"))
		list.append(_p("awning_louver", gx, Y0 + 2.85, 1, S, "brick"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, 1, S, "brick"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, -5, N, "brick"))
	for gz in [-4.0, -2.0, 0.0]:
		list.append(_p("wall_window" if gz == -2.0 else "wall_flat", -9, Y0, gz, W, "brick"))
		list.append(_p("wall_flat", -3, Y0, gz, E, "brick"))
		list.append(_p("beam_trim", -9, Y1 - 0.1, gz, W, "brick"))
	for cx in [-9.0, -7.0, -5.0, -3.0]:
		list.append(_p("corner_rib", cx, Y0, 1, S, "brick"))
		list.append(_p("corner_rib", cx, Y0, -5, N, "brick"))
		list.append(_p("corner_rib", cx, Y1, -1, S, "medieval"))
		list.append(_p("corner_rib", cx, Y1, -5, N, "medieval"))
	list.append(_p("corner_rib", -9, Y0, -3, W, "brick"))
	list.append(_p("corner_rib", -9, Y0, -1, W, "brick"))

	list.append(_p("wall_window", -8, Y1, -1, S, "medieval"))
	list.append(_p("wall_door", -6, Y1, -1, S, "medieval"))
	list.append(_p("wall_window", -4, Y1, -1, S, "medieval"))
	for gx in [-8.0, -6.0, -4.0]:
		list.append(_p("wall_flat", gx, Y1, -5, N, "medieval"))
		list.append(_p("wall_half", gx, Y1, 1, S, "medieval"))
		list.append(_p("beam_trim", gx, Y2 - 0.08, -1, S, "medieval"))
		list.append(_p("beam_trim", gx, Y2 - 0.08, -5, N, "medieval"))
		list.append(_p("roof_angled", gx, Y2, -2, S, "medieval"))
		list.append(_p("roof_angled", gx, Y2, -4, N, "medieval"))
	list.append(_p("wall_window", -9, Y1, -4, W, "medieval"))
	list.append(_p("wall_window", -9, Y1, -2, W, "medieval"))
	list.append(_p("wall_flat", -3, Y1, -4, E, "medieval"))
	list.append(_p("wall_flat", -3, Y1, -2, E, "medieval"))
	list.append(_p("wall_45", -9, Y2, -2, E, "medieval"))
	list.append(_p("wall_45", -9, Y2, -4, W, "medieval"))
	list.append(_p("wall_45", -3, Y2, -2, E, "medieval"))
	list.append(_p("wall_45", -3, Y2, -4, W, "medieval"))
	list.append(_p("strut_buttress", -9, Y0, -5, W, "medieval"))
	list.append(_p("strut_buttress", -9, Y0, 1, W, "medieval"))

	# 2. Center Building: 2-story Modern Office pavilion
	for gx in [-2.0, 0.0, 2.0]:
		for gz in [-4.0, -2.0, 0.0]:
			list.append(_p("floor_2x2", gx, Y0, gz, S, "office"))
			list.append(_p("floor_2x2", gx, Y1, gz, S, "office"))
			list.append(_p("floor_2x2", gx, Y2, gz, S, "office"))
		list.append(_p("wall_door" if gx == 0.0 else "wall_window", gx, Y0, 1, S, "office"))
		list.append(_p("wall_window", gx, Y1, 1, S, "office"))
		list.append(_p("wall_window", gx, Y0, -5, N, "office"))
		list.append(_p("wall_window", gx, Y1, -5, N, "office"))
		list.append(_p("wall_half", gx, Y2, 1, S, "office"))
		list.append(_p("wall_half", gx, Y2, -5, N, "office"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, 1, S, "office"))
		list.append(_p("beam_trim", gx, Y2 - 0.08, 1, S, "office"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, -5, N, "office"))
		list.append(_p("beam_trim", gx, Y2 - 0.08, -5, N, "office"))
	list.append(_p("awning_louver", 0, Y0 + 2.85, 1, S, "office"))
	for gz in [-4.0, -2.0, 0.0]:
		list.append(_p("wall_window", 3, Y0, gz, E, "office"))
		list.append(_p("wall_window", 3, Y1, gz, E, "office"))
		list.append(_p("wall_half", 3, Y2, gz, E, "office"))
		list.append(_p("beam_trim", 3, Y1 - 0.1, gz, E, "office"))
		list.append(_p("beam_trim", 3, Y2 - 0.08, gz, E, "office"))
	for cx in [-1.0, 1.0, 3.0]:
		list.append(_p("corner_rib", cx, Y0, 1, S, "office"))
		list.append(_p("corner_rib", cx, Y1, 1, S, "office"))
		list.append(_p("corner_rib", cx, Y0, -5, N, "office"))
		list.append(_p("corner_rib", cx, Y1, -5, N, "office"))
	for cz in [-3.0, -1.0]:
		list.append(_p("corner_rib", 3, Y0, cz, E, "office"))
		list.append(_p("corner_rib", 3, Y1, cz, E, "office"))

	# 3. East Building: Suburban gable cottage with porch
	for gx in [4.0, 6.0, 8.0]:
		for gz in [-4.0, -2.0, 0.0]:
			list.append(_p("floor_2x2", gx, Y0, gz, S, "suburban"))
		list.append(_p("floor_2x2", gx, Y1, -4, S, "suburban"))
		list.append(_p("floor_2x2", gx, Y1, -2, S, "suburban"))
		list.append(_p("roof_angled", gx, Y1, -2, S, "suburban"))
		list.append(_p("roof_angled", gx, Y1, -4, N, "suburban"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, -1, S, "suburban"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, -5, N, "suburban"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, 1, S, "suburban"))
	list.append(_p("wall_window", 4, Y0, -1, S, "suburban"))
	list.append(_p("wall_door", 6, Y0, -1, S, "suburban"))
	list.append(_p("wall_window", 8, Y0, -1, S, "suburban"))
	for gx in [4.0, 6.0, 8.0]:
		list.append(_p("wall_flat", gx, Y0, -5, N, "suburban"))
	list.append(_p("wall_window", 9, Y0, -4, E, "suburban"))
	list.append(_p("wall_window", 9, Y0, -2, E, "suburban"))
	list.append(_p("wall_45", 9, Y1, -2, E, "suburban"))
	list.append(_p("wall_45", 9, Y1, -4, W, "suburban"))
	list.append(_p("wall_half", 4, Y0, 1, S, "suburban"))
	list.append(_p("wall_half", 8, Y0, 1, S, "suburban"))
	list.append(_p("wall_half", 9, Y0, 0, E, "suburban"))
	for cx in [5.0, 7.0, 9.0]:
		list.append(_p("corner_rib", cx, Y0, -1, S, "suburban"))
		list.append(_p("corner_rib", cx, Y0, -5, N, "suburban"))
		list.append(_p("corner_rib", cx, Y0, 1, S, "suburban"))
	list.append(_p("corner_rib", 9, Y0, -3, E, "suburban"))
	list.append(_p("awning_louver", 6, Y0 + 2.85, -1, S, "suburban"))

	list.append(_p("prop_terminal", -2.2, Y0, 2.2, 1, "office"))
	list.append(_p("prop_beacon", -8.4, Y0, 2.8, 0, "brick"))
	list.append(_p("prop_beacon", 8.4, Y0, 2.8, 0, "suburban"))
	list.append(_p("prop_crate", -8.2, Y0, 1.8, 2, "industrial"))
	list.append(_p("prop_crate", 4.6, Y0, 0.2, 0, "suburban"))
	return list


## Preset 4: Space Ship Corridor & Airlock Hub (18m ribbed spine + raised command catwalk).
static func ship_corridor() -> Array[Dictionary]:
	var list: Array[Dictionary] = []

	for gx in [-8.0, -6.0, -4.0, -2.0, 0.0, 2.0, 4.0, 6.0, 8.0]:
		list.append(_p("floor_2x2", gx, Y0, -2, S, "corridor"))
		list.append(_p("floor_2x2", gx, Y0, 0, S, "corridor"))
	for gx in [-2.0, 0.0, 2.0]:
		for gz in [-6.0, -4.0, 2.0, 4.0]:
			list.append(_p("floor_2x2", gx, Y0, gz, S, "corridor"))

	for gx in [-8.0, -6.0, -4.0, 4.0, 6.0, 8.0]:
		list.append(_p("wall_window" if (gx == -6.0 or gx == 6.0) else "wall_canted", gx, Y0, -3, S, "corridor"))
		list.append(_p("beam_trim", gx, Y1 - 0.1, -3, S, "corridor"))
		list.append(_p("wall_half", gx, Y0, 1, N, "corridor"))

	list.append(_p("wall_canted", -2, Y0, -7, S, "corridor"))
	list.append(_p("wall_door", 0, Y0, -7, S, "corridor"))
	list.append(_p("wall_canted", 2, Y0, -7, S, "corridor"))
	for gx in [-2.0, 0.0, 2.0]:
		list.append(_p("beam_trim", gx, Y1 - 0.1, -7, S, "corridor"))
	list.append(_p("wall_canted", -3, Y0, -6, E, "corridor"))
	list.append(_p("wall_flat", -3, Y0, -4, E, "corridor"))
	list.append(_p("wall_canted", 3, Y0, -6, W, "corridor"))
	list.append(_p("wall_flat", 3, Y0, -4, W, "corridor"))

	list.append(_p("wall_door", -9, Y0, -2, E, "corridor"))
	list.append(_p("wall_canted", -9, Y0, 0, E, "corridor"))
	list.append(_p("wall_door", 9, Y0, -2, W, "corridor"))
	list.append(_p("wall_canted", 9, Y0, 0, W, "corridor"))

	for cx in [-9.0, -7.0, -5.0, -3.0, 3.0, 5.0, 7.0, 9.0]:
		list.append(_p("corner_rib", cx, Y0, -3, S, "corridor"))
		list.append(_p("corner_rib", cx, Y0, 1, N, "corridor"))
	for gx in [-8.0, -4.0, 4.0, 8.0]:
		list.append(_p("beam_trim", gx, Y1 - 0.1, 1, N, "corridor"))
	for cx in [-7.0, -3.0, 3.0, 7.0]:
		list.append(_p("beam_trim", cx, Y1 - 0.1, -2, E, "corridor"))
		list.append(_p("beam_trim", cx, Y1 - 0.1, 0, E, "corridor"))
		list.append(_p("strut_buttress", cx, Y0, -3, S, "corridor"))

	for gx in [-8.0, -6.0, -4.0]:
		list.append(_p("floor_2x2", gx, Y1, -2, S, "corridor"))
		list.append(_p("roof_angled", gx, Y1, -2, N, "corridor"))
	list.append(_p("wall_45", -9, Y1, -2, W, "corridor"))
	list.append(_p("wall_45", -3, Y1, -2, W, "corridor"))

	for gx in [-2.0, 0.0, 2.0]:
		list.append(_p("floor_2x2", gx, Y1, -6, S, "corridor"))
		list.append(_p("floor_2x2", gx, Y1, -4, S, "corridor"))
		list.append(_p("wall_window", gx, Y1, -7, S, "corridor"))
		list.append(_p("roof_angled", gx, Y2, -6, N, "corridor"))
		list.append(_p("beam_trim", gx, Y2 - 0.08, -7, S, "corridor"))
	list.append(_p("wall_half", -2, Y1, -3, S, "corridor"))
	list.append(_p("wall_half", 0, Y1, -3, S, "corridor"))
	list.append(_p("wall_45", -3, Y2, -6, W, "corridor"))
	list.append(_p("wall_45", 3, Y2, -6, W, "corridor"))
	list.append(_p("corner_rib", -3, Y1, -7, S, "corridor"))
	list.append(_p("corner_rib", 3, Y1, -7, S, "corridor"))
	list.append(_p("corner_rib", -3, Y1, -5, E, "corridor"))
	list.append(_p("corner_rib", 3, Y1, -5, W, "corridor"))
	list.append(_p("stairs", 2, Y0, 0, S, "corridor"))

	list.append(_p("prop_terminal", -2.0, Y0, -5.4, 2, "corridor"))
	list.append(_p("prop_terminal", 0.0, Y1, -5.8, 0, "corridor"))
	list.append(_p("prop_terminal", 6.0, Y0, -2.0, 0, "corridor"))
	list.append(_p("prop_crate", -7.2, Y0, -1.8, 0, "corridor"))
	list.append(_p("prop_crate", -6.0, Y0, -1.9, 1, "corridor"))
	list.append(_p("prop_crate", -7.1, Y0 + 0.78, -1.8, 2, "corridor"))
	list.append(_p("prop_crate", 7.2, Y0, -1.7, 3, "industrial"))
	list.append(_p("prop_beacon", -2.4, Y0, 4.2, 0, "corridor"))
	list.append(_p("prop_beacon", 2.4, Y0, 4.2, 0, "corridor"))
	return list
