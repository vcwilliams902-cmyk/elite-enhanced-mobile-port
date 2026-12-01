extends SceneTree

## .ship deck-plan files: the Linnet example loads clean with the expected modules and becomes a flyable hull,
## the rule checks catch the broken cases in docs/ship_designer_prompt.md, and bad files are refused.
## Run: godot --headless --path <project> --script res://tests/ship_file_test.gd

var failures := 0


func _initialize() -> void:
	_linnet()
	_broken_cases()
	_bad_files()
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(failures)


func _linnet_data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://ships/linnet.ship"))


func _linnet() -> void:
	var res := ShipFile.load_path("res://ships/linnet.ship")
	_check("linnet has no errors", (res["errors"] as Array).is_empty(), str(res["errors"]))
	_check("linnet has no warnings", (res["warnings"] as Array).is_empty(), str(res["warnings"]))
	var got := {}
	for m: Dictionary in res["plan"]["modules"]:
		var k := String(m["kind"])
		got[k] = got.get(k, []) + [int(m["size"])]
	var want := {"thrusters": [3], "sensors": [1], "power_plant": [2], "power_dist": [1], "life_support": [2],
		"jump_drive": [2], "fuel_tank": [1], "cargo": [3], "hardpoint": [1, 1]}
	_check("linnet modules match the spec", got == want, str(got))
	_check("linnet has 3 berths", int(res["plan"]["berths"]) == 3)
	_check("linnet is 21 m long", is_equal_approx(float(res["plan"]["length_m"]), 21.0), str(res["plan"]["length_m"]))

	_check("linnet is a known hull", ShipHulls.has("linnet"))
	_check("linnet is listed after the built-ins", ShipHulls.ids().find("linnet") >= ShipHulls.HULLS.size())
	var h := ShipHulls.get_hull("linnet")
	_check("hull came from the file", String(h.get("source", "")) == "file" and String(h["path"]).ends_with("linnet.ship"))
	var lo := ShipLoadout.stock("linnet")
	var bad: Array[String] = []
	for key: String in (lo["slots"] as Dictionary).keys():
		var slot := ShipLoadout.slot_info("linnet", key)
		if slot.is_empty() or ShipLoadout.fit_problem_in_slot(slot, String(lo["slots"][key])) != "":
			bad.append(key)
	_check("linnet stock fits its slots", bad.is_empty(), str(bad))
	var st := ShipLoadout.stats(lo)
	_check("linnet stock core is powered", bool(st["core_powered"]))
	_check("linnet carries 8 t", int(st["cargo_cap"]) == 8, str(st["cargo_cap"]))
	_check("linnet has two phasers", (st["weapons"] as Array).size() == 2)
	_check("linnet can jump", float(st["jump_range_ly"]) > 4.0, str(st["jump_range_ly"]))
	_check("linnet survives normalize", String(ShipLoadout.normalize(lo)["hull"]) == "linnet")


func _broken_cases() -> void:
	var a := _linnet_data()
	var doors: Array = a["decks"][0]["doors"]
	for i in doors.size():
		if int(doors[i]["x"]) == 11 and int(doors[i]["y"]) == 3:
			doors.remove_at(i)
			break
	_expect_error("no bridge door", a, "bridge at (12,2): can't be reached from an airlock")

	var b := _linnet_data()
	var rows: Array = b["decks"][0]["rows"]
	for y in rows.size():
		rows[y] = "#" + String(rows[y]).substr(1)
	_expect_error("stern blocked", b, "engine_room at (1,1): must touch the hull at the stern")

	var c := _linnet_data()
	var r3 := String(c["decks"][0]["rows"][3])
	c["decks"][0]["rows"][3] = r3.substr(0, 4) + "T" + r3.substr(5)
	var top := ["..............", "..............", "...QQQQQ......", "...QTQQQ......", "..............", "..............", ".............."]
	c["decks"].append({"level": 1, "name": "Mid", "rows": top.duplicate(), "doors": [{"x": 4, "y": 2, "dir": "s"}]})
	c["decks"].append({"level": 2, "name": "Top", "rows": top.duplicate(), "doors": [{"x": 4, "y": 2, "dir": "s"}]})
	var ok := ShipFile.check(c)
	_check("three-deck lift is fine", (ok["errors"] as Array).is_empty(), str(ok["errors"]))
	c["decks"][2]["rows"][3] = "...QQTQQ......"
	_expect_error("moved lift", c, "deck 2 lift at (5,3): needs the same cell on the deck above or below")

	var d := _linnet_data()
	for y in (d["decks"][0]["rows"] as Array).size():
		d["decks"][0]["rows"][y] = String(d["decks"][0]["rows"][y]).replace("B", "U")
	_expect_error("no bridge", d, "ship has no bridge")

	var e := _linnet_data()
	e["decks"][0]["doors"].append({"x": 0, "y": 0, "dir": "e"})
	_expect_error("door into space", e, "door at (0,0,e): must sit between two walkable cells")


func _bad_files() -> void:
	_check("bad JSON refused", not (ShipFile.parse_text("{ nope")["errors"] as Array).is_empty())
	var f := _linnet_data()
	f["decks"][0]["rows"][0] = "...RRFFCCCC.."
	_expect_error("short row", f, "deck 0: needs 7 rows of 14 characters")
	var g := _linnet_data()
	g["decks"][0]["rows"][0] = "...RRFFCCCC..Z"
	_expect_error("unknown character", g, "unknown character 'Z'")
	var h := _linnet_data()
	h["meta"]["id"] = "Linnet Mk2"
	_expect_error("bad id", h, "meta.id must be")
	var i := _linnet_data()
	i["meta"]["id"] = "wren"
	var res := ShipFile.from_data(i)
	_check("a file can be named after a built-in", (res["errors"] as Array).is_empty())
	_check("built-in wren still wins", String(ShipHulls.get_hull("wren")["name"]) == "Wren-class Runabout")


func _expect_error(what: String, data: Dictionary, needle: String) -> void:
	var errs: Array = ShipFile.check(data)["errors"]
	var hit := false
	for e in errs:
		hit = hit or String(e).contains(needle)
	_check(what, hit, str(errs))


func _check(what: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  ok   ", what)
	else:
		failures += 1
		print("  FAIL ", what, "  ", detail)
