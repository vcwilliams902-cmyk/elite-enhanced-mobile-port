class_name StarSystemGen
extends RefCounted

## Fills in planets where the catalog has none. Everything here is seeded from the star's id,
## so a system looks the same every launch and in every save. Invented worlds are tagged
## generated = true so the UI can say so. Earthlike, not hard science: a plausible habitable
## world in the star's habitable zone, with a bit of luck built in.

## Chance that a star with no catalogued planets gets an invented earthlike world, by class.
const FILL_CHANCE := {"F": 0.55, "G": 0.6, "K": 0.6, "M": 0.3}
const FILL_CHANCE_OTHER := 0.1

## One knob for the whole galaxy: 0 = catalog only, 1 = as above, 2 = twice as lively.
static var fill_scale: float = 1.0


static func planets_for(star: Dictionary, catalog_planets: Array) -> Array[Dictionary]:
	if not catalog_planets.is_empty():
		var real: Array[Dictionary] = []
		for p: Dictionary in catalog_planets:
			real.append(p)
		return real
	var out: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(star["id"]))
	var chance := float(FILL_CHANCE.get(_class_letter(star), FILL_CHANCE_OTHER)) * fill_scale
	if rng.randf() >= chance:
		return out
	var count := 1 if rng.randf() < 0.8 else 2
	for i in count:
		out.append(_earthlike(star, rng, i))
	return out


static func _class_letter(star: Dictionary) -> String:
	var spect: String = str(star.get("spect", ""))
	return spect.substr(0, 1).to_upper() if spect != "" else "?"


static func _earthlike(star: Dictionary, rng: RandomNumberGenerator, index: int) -> Dictionary:
	# Luminosity from absolute magnitude (Sol = 4.83), mass from a rough main-sequence fit.
	var lum := pow(10.0, (4.83 - float(star.get("absmag", 4.83))) / 2.5)
	var mass := clampf(pow(lum, 1.0 / 3.5), 0.1, 3.0)
	var orbsmax := sqrt(lum) * rng.randf_range(0.9, 1.1) * (1.0 + 0.6 * index)
	var period := 365.25 * sqrt(pow(orbsmax, 3.0) / mass)
	return {
		"name": "%s %s" % [star["name"], ["b", "c"][index]],
		"orbsmax_au": orbsmax,
		"period_d": period,
		"rade": rng.randf_range(0.9, 1.4),
		"bmasse": rng.randf_range(0.6, 2.0),
		"eqt": 278.0 * pow(lum, 0.25) / sqrt(maxf(orbsmax, 0.01)),
		"disc_year": 0,
		"generated": true,
		"source": "generated",
	}
