extends SceneTree

## Pirates by government: home space is quiet, democracies rarely have hostiles at the arrival gate, anarchies
## usually do and in bigger groups. Run: godot --headless --path <project> --script res://tests/pirate_risk_test.gd

var failures := 0


func _initialize() -> void:
	var dem := "Rigil Kentaurus"   # Coalition Democracy
	var clan := "Wolf 359"         # Crimson Clan Hold
	var anarchy := "Barnard's Star"  # Freeport Syndicate
	_check("home space has no pirates", SystemLore.pirate_risk(StarSystems.HOME) == 0.0 and SystemLore.arrival_hostiles(StarSystems.HOME, 0.0, 0.99) == 0)
	_check("risk climbs as the law loosens", SystemLore.pirate_risk(dem) < SystemLore.pirate_risk(clan) and SystemLore.pirate_risk(clan) < SystemLore.pirate_risk(anarchy),
		"%.2f %.2f %.2f" % [SystemLore.pirate_risk(dem), SystemLore.pirate_risk(clan), SystemLore.pirate_risk(anarchy)])
	_check("labels read sensibly", SystemLore.pirate_risk_label(dem) == "LOW" and SystemLore.pirate_risk_label(anarchy) == "EXTREME",
		"%s / %s" % [SystemLore.pirate_risk_label(dem), SystemLore.pirate_risk_label(anarchy)])

	var rng := RandomNumberGenerator.new()
	rng.seed = 359
	var totals := {dem: 0, anarchy: 0}
	var arrivals_with := {dem: 0, anarchy: 0}
	var biggest := {dem: 0, anarchy: 0}
	for i in 2000:
		for sys in [dem, anarchy]:
			var n := SystemLore.arrival_hostiles(sys, rng.randf(), rng.randf())
			totals[sys] += n
			if n > 0:
				arrivals_with[sys] += 1
			biggest[sys] = maxi(biggest[sys], n)
	_check("a democracy is usually quiet", arrivals_with[dem] < 500, "%d of 2000 arrivals" % arrivals_with[dem])
	_check("an anarchy usually is not", arrivals_with[anarchy] > 1500, "%d of 2000 arrivals" % arrivals_with[anarchy])
	_check("democracy patrols come alone", biggest[dem] == 1, str(biggest[dem]))
	_check("anarchy groups reach their cap and never pass it", biggest[anarchy] == 3, str(biggest[anarchy]))
	_check("anarchies are far more dangerous overall", totals[anarchy] > totals[dem] * 6, "%d vs %d hostiles" % [totals[anarchy], totals[dem]])
	print("SUMMARY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print("%s: %s%s" % ["PASS" if ok else "FAIL", name, ("  " + detail) if detail != "" else ""])
