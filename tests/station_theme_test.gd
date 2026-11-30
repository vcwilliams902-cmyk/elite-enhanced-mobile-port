extends SceneTree

## Headless verification for StationTheme & Economy themed contracts across all 3 station interior styles.
## Run: godot --headless --path . --script res://tests/station_theme_test.gd

var failures := 0


func _initialize() -> void:
	var sol := StationTheme.for_system("Sol", "Pacifica Station", "ONEILL")
	_check("Sol uses FRUTIGER_TOKYO", sol["style"] == StationTheme.Style.FRUTIGER_TOKYO)
	_check("Sol keeps garden terrain visible", not bool(sol["hide_garden_terrain"]))
	_check("Sol has welcome text", String(sol["welcome"]).contains("Pacifica Station"))

	var wolf := StationTheme.for_system("Wolf 359", "Wolf Foundry", "CORIOLIS")
	_check("Wolf 359 (Mining) uses INDUSTRIAL_FOUNDRY", wolf["style"] == StationTheme.Style.INDUSTRIAL_FOUNDRY)
	_check("Industrial hides garden terrain for bare metal interior", bool(wolf["hide_garden_terrain"]))
	_check("Industrial has foundry welcome text", String(wolf["welcome"]).contains("Wolf Foundry"))

	var outpost := StationTheme.for_system("Rigil Kentaurus", "Frontier Outpost 4", "OUTPOST")
	_check("OUTPOST archetype forces INDUSTRIAL_FOUNDRY", outpost["style"] == StationTheme.Style.INDUSTRIAL_FOUNDRY)

	var comm := StationTheme.for_system("Sirius", "Sirius Exchange", "RING", StationTheme.Style.COMMERCIAL_NEON)
	_check("Commercial uses COMMERCIAL_NEON", comm["style"] == StationTheme.Style.COMMERCIAL_NEON)
	_check("Commercial has holo-ads", (comm["holo_ads"] as Array).size() >= 4)
	_check("Commercial uses dusk/neon blend", float(comm["night_blend"]) > 0.4)

	var sol_jobs := Economy.generate_contracts("Sol", 1, ["Rigil Kentaurus", "Wolf 359"])
	var wolf_jobs := Economy.generate_contracts("Wolf 359", 1, ["Sol", "Rigil Kentaurus"])
	_check("Sol contracts tagged FRUTIGER_TOKYO", sol_jobs.size() == 3 and String(sol_jobs[0]["station_style"]) == "FRUTIGER_TOKYO")
	_check("Wolf 359 contracts tagged INDUSTRIAL_FOUNDRY", wolf_jobs.size() == 3 and String(wolf_jobs[0]["station_style"]) == "INDUSTRIAL_FOUNDRY")
	_check("Contracts carry themed client names", String(sol_jobs[0].get("client", "")) != "" and String(wolf_jobs[0].get("client", "")) != "")

	if failures == 0:
		print("station_theme tests: all passed")
	else:
		print("station_theme tests: %d failed" % failures)
	quit(failures)


func _check(label: String, ok: bool) -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		print("  FAIL", label)
