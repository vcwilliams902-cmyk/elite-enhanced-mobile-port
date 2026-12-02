extends SceneTree

## Headless verification for OutpostKit (19 Valheim-style modular pieces, 6 faction/biome styles,
## 45-degree roofs/gables/hips/valleys, SurfaceTool batching, colliders, and presets).

const OutpostKit := preload("res://scripts/site/outpost_kit.gd")
const OutpostPresets := preload("res://scripts/site/outpost_presets.gd")

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS: ", msg)
	else:
		print("  FAIL: ", msg)
		_fails += 1


func _initialize() -> void:
	print("=== OutpostKit Modular System Test ===")

	# 1. Every one of the 19 pieces builds cleanly
	var all_pieces: Array[Dictionary] = []
	var idx := 0
	for pid: String in OutpostKit.PIECE_IDS:
		all_pieces.append({"pieceId": pid, "x": float(idx) * 3.0, "y": 0.22, "z": 0.0, "rotStep": idx % 16})
		idx += 1
	var catalog_node := OutpostKit.build_from_pieces(all_pieces, "coastal")
	_check(int(catalog_node.get_meta("piece_count", 0)) == 19, "all 19 pieces built (%d)" % int(catalog_node.get_meta("piece_count", 0)))
	var dc_all := int(catalog_node.get_meta("draw_calls", 0))
	_check(dc_all >= 6 and dc_all <= 13, "all 19 pieces batched into %d draw calls (<= 13)" % dc_all)
	catalog_node.free()

	# 2. Full 2-story Outpost Compound (~220 pieces) batches cleanly with colliders & terminals
	var compound_pieces := OutpostPresets.outpost_compound()
	_check(compound_pieces.size() >= 180, "outpost_compound has %d modular pieces" % compound_pieces.size())
	var stair_z := -999.0
	for cp: Dictionary in compound_pieces:
		if String(cp.get("pieceId", "")) == "stairs":
			stair_z = float(cp.get("z", 0.0))
	_check(is_equal_approx(stair_z, 4.0), "outpost stairs placed at z=4.0 (top flush at z=+1.0 landing edge)")
	var compound := OutpostKit.build_from_pieces(compound_pieces, "coastal")
	var dc := int(compound.get_meta("draw_calls", 0))
	_check(dc >= 6 and dc <= 13, "2-story outpost compound batched into only %d draw calls" % dc)
	var sb := compound.get_node_or_null("OutpostColliders") as StaticBody3D
	_check(sb != null and sb.get_child_count() > 50, "outpost generated %d collision shapes" % (sb.get_child_count() if sb != null else 0))
	var markers: Array = compound.get_meta("interact_markers", [])
	_check(markers.size() == 3, "outpost exposes 3 comm terminal interact markers")
	compound.free()

	# 3. Hide-trim option works
	var no_trim := OutpostKit.build_from_pieces(compound_pieces, "frontier", {"hide_trim": true})
	_check(int(no_trim.get_meta("piece_count", 0)) < compound_pieces.size(), "hide_trim skips structural ribs/trim")
	no_trim.free()

	# 4. All 12 genre/faction styles + mixed mode build cleanly
	var styles_ok := true
	for sid: String in ["coastal", "frontier", "office", "brick", "suburban", "industrial", "medieval", "corridor", "crimson", "erani", "freeport", "cryo", "mixed"]:
		var n := OutpostKit.build_from_pieces(OutpostPresets.relay_pavilion(), sid)
		if int(n.get_meta("draw_calls", 0)) <= 0:
			styles_ok = false
			print("    failed style: ", sid)
		n.free()
	_check(styles_ok, "all 12 architectural packs + mixed mode build relay_pavilion cleanly")

	# 4b. Multi-genre street_district & ship_corridor presets
	var street := OutpostKit.build_from_pieces(OutpostPresets.street_district(), "mixed")
	_check(int(street.get_meta("piece_count", 0)) > 150 and int(street.get_meta("draw_calls", 0)) > 10,
		"street_district builds %d multi-genre pieces cleanly" % int(street.get_meta("piece_count", 0)))
	street.free()
	var corr := OutpostKit.build_from_pieces(OutpostPresets.ship_corridor(), "corridor")
	_check(int(corr.get_meta("piece_count", 0)) > 100 and int(corr.get_meta("draw_calls", 0)) <= 13,
		"ship_corridor builds %d pieces in %d draw calls" % [int(corr.get_meta("piece_count", 0)), int(corr.get_meta("draw_calls", 0))])
	corr.free()

	# 5. System -> Style mapping matches Traveller World Cards across genres
	_check(OutpostKit.style_for_system("Sol") == "coastal", "Sol -> coastal style")
	_check(OutpostKit.style_for_system("Sirius") == "office", "Sirius -> office style")
	_check(OutpostKit.style_for_system("Rigil Kentaurus") == "suburban", "Alpha Centauri -> suburban style")
	_check(OutpostKit.style_for_system("52Tau Cet") == "medieval", "Tau Ceti (Pilgrimage Ring) -> medieval style")
	_check(OutpostKit.style_for_system("Wolf 359") == "crimson", "Wolf 359 -> crimson style")
	_check(OutpostKit.style_for_system("Ran") == "erani", "Ran -> erani style")
	_check(OutpostKit.style_for_system("Barnard's Star") == "freeport", "Barnard's Star -> freeport style")
	_check(OutpostKit.style_for_system("Ross 154") == "cryo", "Ross 154 -> cryo style")

	print("=== RESULT: %d failures ===" % _fails)
	quit(0 if _fails == 0 else 1)
