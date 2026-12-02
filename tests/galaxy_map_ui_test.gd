extends SceneTree

## Galaxy map + system map overlay, hosted the way SpacePlayground hosts it (a Control on a CanvasLayer).
## Guards the 2026-11-30 bug where set_anchors_preset kept the maps at zero size, so they opened blank.
## Run: godot --headless --path <project> --script res://tests/galaxy_map_ui_test.gd

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # autoloads first: the map scripts use GameState
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var gm: Control = load("res://scripts/starmap/galaxy_map.gd").new()
	gm.overlay_mode = true
	layer.add_child(gm)
	for i in 3:
		await process_frame
	var vp_size: Vector2 = root.get_visible_rect().size
	_check("galaxy map fills the screen", gm.size.distance_to(vp_size) < 2.0, "%s vs %s" % [gm.size, vp_size])
	_check("3D star view has room beside the sidebar", gm._viewport.size.x > 200 and gm._viewport.size.y > 200, "%s" % gm._viewport.size)
	_check("stars are loaded", gm._order.size() > 10, "%d" % gm._order.size())
	var fr: Array = Frontier.frontier_names()
	_check("frontier stars are on the map", fr.size() == 255 and gm._order.has(fr[0]) and gm._order.has(fr[-1]))
	gm._select_system(String(fr[0]))
	_check("uncharted star has no gate route", (gm._preview_route as Dictionary).is_empty())
	gm.open_system_map(String(fr[0]))
	_check("uncharted star has no system map yet", not gm._system_map_view.visible)
	gm.active_tab = 0  # INFO
	gm._select_system(String(fr[0]))
	await process_frame
	var info_text := ""
	for c in gm._sidebar_content.get_children():
		if c.is_queued_for_deletion():
			continue
		for l in c.find_children("*", "Label", true, false) + ([c] if c is Label else []):
			info_text += (l as Label).text + "\n"
	_check("uncharted info says no survey data", info_text.contains(Frontier.STATUS_TEXT) and not info_text.contains("POPULATION"))
	gm.active_tab = 1
	gm._select_system("Sol")

	gm.open_system_map("Sol")
	for i in 3:
		await process_frame
	var sv: Control = gm._system_map_view
	_check("system map fills the screen", sv.visible and sv.size.distance_to(vp_size) < 2.0, "%s" % sv.size)
	_check("system map has bodies", sv._nodes.size() > 5, "%d" % sv._nodes.size())
	sv._set_view_mode(1)
	await process_frame
	var max_r := 0.0
	for item: Dictionary in sv._orrery_items:
		if int(item.get("parent_idx", -1)) < 0:
			max_r = maxf(max_r, float(item["orbit_r"]))
	_check("orrery opens far enough back to see the outer orbit", sv._orrery_dist > max_r * 1.2, "dist %.1f, outer orbit %.1f" % [sv._orrery_dist, max_r])

	var stars = load("res://scripts/starmap/star_systems.gd")
	# Body labels drop the system's name, using the display name or the catalogue key
	var other := ""
	for n in gm._order:
		if String(n) != "Sol" and stars.system_label(String(n)) != String(n):
			other = String(n)
			break
	if other != "":
		gm.open_system_map(other)
		await process_frame
		var label: String = stars.system_label(other)
		_check("short body label", sv._short_label(label + " c") == "C", "%s -> %s" % [label + " c", sv._short_label(label + " c")])
	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
