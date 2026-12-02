extends SceneTree

## Headless check of the standalone snap-kit pieces written by tools/export_snap_kit_glb.py: every catalog entry's
## glb loads, has one VIS_ mesh, a collider that imported as a StaticBody3D, and a SNAP_<name> node for every socket
## at the catalog's Godot position. Walls snap 2 m apart and doors keep the player-clearance metrics.
## Run: godot --headless --path <project> --fixed-fps 60 --script res://tests/snap_kit_catalog_test.gd

const CATALOG := "res://data/snap_kit_catalog.json"
const PLAYER_RADIUS := 0.28
const PLAYER_HEIGHT := 1.65

var failures := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: " + what)
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var f := FileAccess.open(CATALOG, FileAccess.READ)
	_check(f != null, "catalog exists")
	if f == null:
		quit(1)
		return
	var cat: Dictionary = JSON.parse_string(f.get_as_text())
	var pieces: Dictionary = cat.get("pieces", {})
	var scifi := 0
	for id: String in pieces:
		var e: Dictionary = pieces[id]
		if e.get("pack", "") != "scifi":
			continue
		scifi += 1
		var ps := load(e["glb"]) as PackedScene
		_check(ps != null, "%s glb loads" % id)
		if ps == null:
			continue
		var inst := ps.instantiate() as Node3D
		root.add_child(inst)
		var vis := inst.find_children("VIS_*", "MeshInstance3D", true, false)
		_check(vis.size() == 1, "%s has one VIS mesh (%d)" % [id, vis.size()])
		var bodies := inst.find_children("*", "StaticBody3D", true, false)
		_check(bodies.size() >= 1, "%s collider imported as StaticBody3D" % id)
		var gs: Dictionary = e.get("godot_sockets", {})
		for s: String in gs:
			var n := inst.find_child("SNAP_" + s, true, false) as Node3D
			_check(n != null, "%s has SNAP_%s" % [id, s])
			if n == null:
				continue
			var want := Vector3(gs[s][0], gs[s][1], gs[s][2])
			var got := inst.to_local(n.global_position)
			_check(got.distance_to(want) < 0.002, "%s SNAP_%s at %s (catalog %s)" % [id, s, got, want])
		if id.begins_with("wall_") and gs.has("left") and gs.has("right"):
			var span := Vector3(gs["right"][0], gs["right"][1], gs["right"][2]).distance_to(Vector3(gs["left"][0], gs["left"][1], gs["left"][2]))
			_check(is_equal_approx(span, (e["nominal_size"] as Array)[0]), "%s socket span %.2f matches width" % [id, span])
		if e.has("door"):
			var d: Dictionary = e["door"]
			_check(d["clear_w"] >= 1.6 and d["clear_h"] >= 2.48, "%s door clear %.2f x %.2f" % [id, d["clear_w"], d["clear_h"]])
			_check(d["clear_w"] > PLAYER_RADIUS * 2.0 + 0.4 and d["clear_h"] > PLAYER_HEIGHT + 0.5, "%s door fits the player" % id)
		inst.queue_free()
	_check(scifi == 20, "20 sci-fi pieces in catalog (%d)" % scifi)
	print("snap_kit_catalog_test: %d pieces, %d failures" % [scifi, failures])
	quit(1 if failures > 0 else 0)
