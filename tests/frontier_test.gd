extends SceneTree

## The uncharted frontier: exactly 255 real catalog stars outside the gate-linked bubble, none curated, no Sol,
## deterministic, close binaries merged, and their lore/intel is a stub with no planet or market data.
## Run: godot --headless --path <project> --script res://tests/frontier_test.gd

var failures := 0


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var first := Frontier.frontier_stars().duplicate(true)
	var build_ms := Time.get_ticks_msec() - t0
	Frontier.clear_cache()
	var second := Frontier.frontier_stars()

	_check("exactly 255 frontier stars", first.size() == 255, str(first.size()))
	_check("deterministic across two builds", str(first) == str(second))

	var curated: Dictionary = GalaxyNetwork.get_galaxy()["systems"]
	var catalog := {}
	for s: Dictionary in StarmapData.load_stars():
		catalog[String(s["name"])] = s

	var curated_hits := 0
	var sol_hit := false
	var unknown := 0
	var inside_bubble := 0
	var dupes := 0
	var seen := {}
	var min_d := INF
	var max_d := 0.0
	for s: Dictionary in first:
		var n := String(s["name"])
		if curated.has(n):
			curated_hits += 1
		if n == "Sol" or String(s["id"]) == "0":
			sol_hit = true
		if not catalog.has(n):
			unknown += 1
		if float(s["dist_sol"]) <= GalaxyNetwork.BUBBLE_RADIUS_LY:
			inside_bubble += 1
		if seen.has(n):
			dupes += 1
		seen[n] = true
		min_d = minf(min_d, float(s["dist_sol"]))
		max_d = maxf(max_d, float(s["dist_sol"]))
	_check("none are curated systems", curated_hits == 0, str(curated_hits))
	_check("Sol is not frontier", not sol_hit and not Frontier.is_frontier("Sol"))
	_check("all are real catalog names", unknown == 0, str(unknown))
	_check("all lie outside the bubble", inside_bubble == 0, str(inside_bubble))
	_check("names are unique", dupes == 0, str(dupes))

	var close_pairs := 0
	for i in first.size():
		var pa := first[i]["pos"] as Vector3
		for j in range(i + 1, first.size()):
			if pa.distance_to(first[j]["pos"] as Vector3) < GalaxyNetwork.BINARY_MERGE_LY:
				close_pairs += 1
	_check("no two within BINARY_MERGE_LY", close_pairs == 0, str(close_pairs))

	var sorted_ok := true
	for i in range(1, first.size()):
		if float(first[i]["dist_sol"]) < float(first[i - 1]["dist_sol"]):
			sorted_ok = false
	_check("nearest to Sol first", sorted_ok)

	# API
	var probe := String(first[0]["name"])
	_check("is_frontier on a frontier star", Frontier.is_frontier(probe))
	_check("frontier star is not charted", not Frontier.is_charted(probe))
	_check("surveyed frontier star counts as charted", Frontier.is_charted(probe, {probe: true}))
	_check("curated system is charted, not frontier", Frontier.is_charted("Wolf 359") and not Frontier.is_frontier("Wolf 359"))
	_check("frontier info has no planets or station", int(Frontier.system_info(probe)["planet_count"]) == 0
		and String(Frontier.system_info(probe)["station_name"]) == "" and bool(Frontier.system_info(probe)["frontier"]))

	# Lore and intel stubs
	var blurb := SystemLore.blurb(probe)
	_check("frontier blurb is the uncharted stub", blurb.begins_with(Frontier.STATUS_TEXT), blurb)
	var dos := SystemLore.dossier(probe)
	_check("frontier dossier is a stub", bool(dos.get("uncharted", false)) and String(dos["station_name"]) == ""
		and String(dos["economy"]) == "" and String(dos["population"]) == "Unknown")
	_check("frontier population unknown", String(SystemLore.population_info(probe)["pop_text"]) == "Unknown")
	_check("curated lore untouched", not SystemLore.blurb("Sol").begins_with(Frontier.STATUS_TEXT)
		and not bool(SystemLore.dossier("Sirius").get("uncharted", false)))

	print("frontier: %d stars, %.2f-%.2f LY from Sol, built in %d ms" % [first.size(), min_d, max_d, build_ms])
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s %s %s" % ["ok  " if ok else "FAIL", label, detail])
