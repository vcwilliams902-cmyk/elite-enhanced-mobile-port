extends SceneTree

## Headless checks on where towns go, over many seeds: every town is placed, dry, clear of the others and of the
## expressways, and on land that suits its name.
## Run: godot --headless --path <project> --script res://tests/station_sites_test.gd

const S := 100.0
const R := 3560.0
const SEA := StationHeightmap.SEA_M
const SEEDS := [42, 1, 2, 3, 5, 7, 11, 43, 99, 101, 512, 777, 2026, 12345, 99999, -4]
const PU := InteriorGen.PROM_U_CENTER

var failures := 0
var fits := {}


func _initialize() -> void:
	var slowest := 0
	for seed_val: int in SEEDS:
		var t0 := Time.get_ticks_msec()
		var hm := StationHeightmap.create(R, -13200.0, 12200.0, seed_val)
		var towns := StationSites.settle(hm, PU, InteriorGen.PROM_Z_CENTER, S)
		slowest = maxi(slowest, Time.get_ticks_msec() - t0)
		_check_station(seed_val, hm, towns)
		if seed_val == 42:
			var again := StationHeightmap.create(R, -13200.0, 12200.0, seed_val)
			_check("same seed, same towns", _places(StationSites.settle(again, PU, InteriorGen.PROM_Z_CENTER, S)) == _places(towns) and again.heights == hm.heights)
	print("slowest land and towns: %d ms" % slowest)
	for town_name: String in fits:
		_check("%s suits its land on most stations" % town_name, fits[town_name] >= SEEDS.size() * 0.75, "%d of %d" % [fits[town_name], SEEDS.size()])
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _places(towns: Array[Dictionary]) -> Array:
	return towns.map(func(t: Dictionary) -> Array: return [t["name"], t["u"], t["z"], t["pad_h"]])


func _check_station(seed_val: int, hm: StationHeightmap, towns: Array[Dictionary]) -> void:
	var names := towns.map(func(t: Dictionary) -> String: return t["name"])
	_check("seed %d: all five towns placed, the promenade first" % seed_val,
		names == ["Promenade Bay", "Nagai Harbor", "Torrey Bay", "Pacifica Terrace", "Miramar Heights"], str(names))
	_check("seed %d: Promenade Bay is at Pad 0" % seed_val, towns[0]["u"] == PU and towns[0]["z"] == InteriorGen.PROM_Z_CENTER and towns[0]["pad_h"] == 1.60)
	var top := ""
	var top_h := -INF
	for t in towns:
		var town_name := String(t["name"])
		fits[town_name] = int(fits.get(town_name, 0)) + (1 if t["suits"] else 0)
		if float(t["pad_h"]) > top_h:
			top_h = float(t["pad_h"])
			top = town_name
		_check_town(seed_val, hm, t, towns)
	_check("seed %d: Miramar Heights is the highest town" % seed_val, top == "Miramar Heights", "%s, %.0f m" % [top, top_h * S])


func _check_town(seed_val: int, hm: StationHeightmap, t: Dictionary, towns: Array[Dictionary]) -> void:
	var label := "seed %d: %s" % [seed_val, t["name"]]
	var u0 := float(t["u"])
	var z0 := float(t["z"]) * S
	var half_s := float(t["u_half"]) * R
	var half_z := float(t["z_half"]) * S
	var problems: Array[String] = []
	var steepest := 0.0
	var sea_m := INF
	var wet := 0
	for sx in range(-26, 27):
		for sz in range(-26, 27):
			var s := float(sx) * 70.0
			var z := z0 + float(sz) * 70.0
			var h := hm.height_at(u0 + s / R, z)
			var out := maxf(absf(s) - half_s, absf(z - z0) - half_z)
			if h < SEA:
				sea_m = minf(sea_m, out)
				wet += 1 if out < 100.0 else 0
			if out > -90.0 and out < 380.0:
				var h2 := hm.height_at(u0 + (s + 70.0) / R, z)
				var h3 := hm.height_at(u0 + s / R, z + 70.0)
				steepest = maxf(steepest, rad_to_deg(atan(Vector2(h2 - h, h3 - h).length() / 70.0)))
	if wet > 0:
		problems.append("water in town")
	if steepest > 38.0:
		problems.append("cliff of %.0f deg" % steepest)
	if t != towns[0]:
		if absf(z0 - 1800.0) < half_z or absf(wrapf(u0 - PU - 0.19, -PI, PI)) * R < half_s:
			problems.append("on an expressway")
		if z0 - half_z < -13200.0 + 1800.0 or z0 + half_z > 12200.0 - 1800.0:
			problems.append("too near an end")
	for other in towns:
		if other["name"] != t["name"]:
			var gap := Vector2(wrapf(u0 - float(other["u"]), -PI, PI) * R, z0 - float(other["z"]) * S).length()
			if gap < StationSites.SPACING_M:
				problems.append("%.0f m from %s" % [gap, other["name"]])
	if t["suits"] and t["name"] in ["Promenade Bay", "Nagai Harbor", "Torrey Bay"] and sea_m > 700.0:
		problems.append("no sea within 700 m")
	if t["suits"] and t["name"] == "Pacifica Terrace" and sea_m > 2000.0 and wet == 0 and float(t["measures"]["sea"]) < 0.15:
		problems.append("no sea to look over")
	_check(label, problems.is_empty(), "%s%.0f m up, edge %.0f deg, sea %s%s" % [
		"" if problems.is_empty() else ", ".join(problems) + "; ", float(t["pad_h"]) * S - SEA, steepest,
		"over 1.2 km" if is_inf(sea_m) else "%.0f m" % sea_m, "" if t["suits"] else ", does not suit"])


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s: %s%s" % ["PASS" if ok else "FAIL", label, "" if detail == "" else " (" + detail + ")"])
	if not ok:
		failures += 1
