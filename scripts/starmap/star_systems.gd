class_name StarSystems
extends RefCounted

## What is in each star system the ship can reach, and which gates join them. Sol is SolarBodies. Other systems are
## built from the starmap: their star (size and colour from its spectral class, or known values), any companion
## star, and their planets, from the catalog or invented by StarSystemGen. Everything uses Sol's 1:10 scale.

const HOME := "Sol"

## Gates out of each system come from GalaxyNetwork (the connected jump-gate bubble around Sol).
const SYSTEM_LABELS := GalaxyNetwork.SYSTEM_LABELS
## What a star is called on the nav list.
const STAR_LABELS := GalaxyNetwork.STAR_LABELS

## Known radii (Sun = 1). Others come from the spectral class.
const KNOWN_RADIUS := {"Sol": 1.0, "Wolf 359": 0.144, "Rigil Kentaurus": 1.2175, "Toliman": 0.8591, "Sirius": 1.71, "Procyon": 2.05}

## Stars that orbit a system's main star with known orbital parameters.
const COMPANIONS := {
	"Rigil Kentaurus": [{"star": "Toliman", "sep_au": 23.4, "lon_deg": 210.0, "period_d": 29187.0}],
}

const SUN_GLOW := 2.2  # how much brighter than its texture a star is drawn


static func system_label(star_name: String) -> String:
	return GalaxyNetwork.clean_label(star_name)


static func star_label(star_name: String) -> String:
	if STAR_LABELS.has(star_name):
		return String(STAR_LABELS[star_name])
	return GalaxyNetwork.clean_label(star_name)


static func links(star_name: String) -> Array:
	return GalaxyNetwork.links_for(star_name)


static func find_star(stars: Array[Dictionary], star_name: String) -> Dictionary:
	for s: Dictionary in stars:
		if String(s["name"]) == star_name:
			return s
	return {}


## A star's colour from its spectral class.
static func star_color(spect: String) -> Color:
	match spect.substr(0, 1).to_upper():
		"O":
			return Color(0.55, 0.68, 1.0)
		"B":
			return Color(0.62, 0.75, 1.0)
		"A":
			return Color(0.85, 0.9, 1.0)
		"F":
			return Color(1.0, 0.95, 0.8)
		"G":
			return Color(1.0, 0.78, 0.35)
		"K":
			return Color(1.0, 0.52, 0.18)
		"M":
			return Color(1.0, 0.22, 0.06)
	return Color(0.4, 0.7, 1.0)


## Radius in Suns: known, else from the class (main sequence; M dwarfs shrink down the subclasses).
static func star_radius_sun(star: Dictionary) -> float:
	var n := String(star.get("name", ""))
	if KNOWN_RADIUS.has(n):
		return float(KNOWN_RADIUS[n])
	var spect := String(star.get("spect", "G"))
	var sub := float(spect.substr(1, 1)) if spect.length() > 1 and spect.substr(1, 1).is_valid_int() else 5.0
	match spect.substr(0, 1).to_upper():
		"O":
			return 8.0
		"B":
			return 4.0
		"A":
			return 1.8
		"F":
			return 1.3
		"G":
			return 1.0
		"K":
			return 0.8
		"M":
			return maxf(0.1, 0.62 - 0.078 * sub)
	return 1.0


## Mass in Suns, near enough for orbital periods: on the main sequence it follows the radius.
static func star_mass_sun(star: Dictionary) -> float:
	return clampf(star_radius_sun(star), 0.08, 20.0)


## Everything SolarSystem needs to draw a system. "star" is the main star's entry, "bodies" the rest in the
## SolarBodies format (radius_m and orbit_au, period_d, lon_deg, tilt_deg, tex, kind, glint), plus "star": true for
## companion stars.
static func describe(star_name: String, stars: Array[Dictionary] = [], catalog: Dictionary = {}) -> Dictionary:
	var meta := GalaxyNetwork.system_info(star_name)
	if meta.is_empty() and Frontier.is_frontier(star_name):
		meta = Frontier.system_info(star_name)
	if star_name == HOME:
		return {
			"name": HOME, "label": "Sol",
			"star": {"name": "Sun", "radius_m": SolarBodies.SUN_R_M, "tilt_deg": 7.25,
				"color": Color(2.2, 2.0, 1.7), "glint": Color(1.0, 0.95, 0.8), "spect": "G2V"},
			"bodies": SolarBodies.BODIES,
			"meta": meta,
			"station_host": "Earth",
		}
	if stars.is_empty():
		stars = StarmapData.load_stars()
	if catalog.is_empty():
		catalog = StarmapData.load_planets()
	var star := find_star(stars, star_name)
	if star.is_empty():
		push_error("star systems: no star called %s" % star_name)
		return {}
	var tint := star_color(String(star["spect"]))
	var main := {"name": star_label(star_name), "radius_m": star_radius_sun(star) * SolarBodies.SUN_R_M,
		"tilt_deg": 5.0, "color": tint * SUN_GLOW, "glint": tint.lightened(0.4), "spect": String(star["spect"])}
	var bodies: Array = []
	var added_companions: Dictionary = {}
	for c: Dictionary in COMPANIONS.get(star_name, []):
		var cname := String(c["star"])
		var cs := find_star(stars, cname)
		if cs.is_empty():
			continue
		added_companions[cname] = true
		var ct := star_color(String(cs["spect"]))
		bodies.append({"name": star_label(cname), "star": true, "orbit_au": float(c["sep_au"]),
			"radius_m": star_radius_sun(cs) * SolarBodies.SUN_R_M, "period_d": float(c["period_d"]),
			"lon_deg": float(c["lon_deg"]), "tilt_deg": 5.0, "tex": "2k_sun.jpg", "kind": "star",
			"color": ct * SUN_GLOW, "glint": ct.lightened(0.4)})
	# Auto-include close binary companions discovered by GalaxyNetwork deduplication.
	var comp_idx := 0
	for cs: Dictionary in meta.get("companions", []):
		var cname := String(cs["name"])
		if added_companions.has(cname):
			continue
		var ct := star_color(String(cs.get("spect", "M")))
		var h := absi(hash("comp:" + cname))
		var sep_au := 18.0 + float(comp_idx) * 10.0 + float(h % 14)
		bodies.append({"name": star_label(cname), "star": true, "orbit_au": sep_au,
			"radius_m": star_radius_sun(cs) * SolarBodies.SUN_R_M, "period_d": 365.25 * pow(sep_au, 1.5),
			"lon_deg": float(h % 360), "tilt_deg": 5.0, "tex": "2k_sun.jpg", "kind": "star",
			"color": ct * SUN_GLOW, "glint": ct.lightened(0.4)})
		comp_idx += 1
	var expanded := StarSystemGen.expand_system(star, catalog.get(String(star["id"]), []), star_label(star_name))
	var exp_bodies: Array = expanded.get("bodies", [])
	var station_host := ""
	var fallback_rock := ""
	for pb: Dictionary in exp_bodies:
		bodies.append(pb)
		if station_host == "" and bool(pb.get("habitable", false)):
			station_host = String(pb["name"])
		elif fallback_rock == "" and String(pb.get("kind", "")) != "gas" and String(pb.get("kind", "")) != "comet":
			fallback_rock = String(pb["name"])
	if station_host == "":
		station_host = fallback_rock
	if station_host == "":
		for b: Dictionary in bodies:
			if not bool(b.get("star", false)):
				station_host = String(b["name"])
				break
	return {
		"name": star_name, "label": system_label(star_name),
		"star": main, "bodies": bodies,
		"meta": meta, "station_host": station_host,
		"signature": String(expanded.get("signature", "")),
	}


## A catalog or invented planet as a body to draw. Missing sizes and orbits are filled in from what is known.
static func planet_body(p: Dictionary, star: Dictionary, star_shown: String) -> Dictionary:
	var rade := float(p.get("rade", -1.0))
	var mass := float(p.get("bmasse", -1.0))
	if rade <= 0.0:
		rade = clampf(pow(mass, 0.55), 0.5, 12.0) if mass > 0.0 else 1.0
	var a := float(p.get("orbsmax_au", -1.0))
	var period := float(p.get("period_d", -1.0))
	var m_star := star_mass_sun(star)
	if a <= 0.0:
		a = pow(maxf(period, 1.0) / 365.25, 2.0 / 3.0) * pow(m_star, 1.0 / 3.0) if period > 0.0 else 0.05
	if period <= 0.0:
		period = 365.25 * sqrt(pow(a, 3.0) / m_star)
	var eqt := float(p.get("eqt", -1.0))
	var tex := "2k_mars.jpg"
	var glint := Color(1.0, 0.6, 0.4)
	var kind := "rock"
	if rade >= 6.0:
		tex = "2k_jupiter.jpg"
		glint = Color(1.0, 0.88, 0.7)
		kind = "gas"
	elif rade >= 3.0:
		tex = "2k_neptune.jpg"
		glint = Color(0.45, 0.6, 1.0)
		kind = "gas"
	elif eqt > 500.0:
		tex = "2k_mercury.jpg"
		glint = Color(0.86, 0.8, 0.72)
	elif eqt > 330.0:
		tex = "2k_venus_surface.jpg"
		glint = Color(1.0, 0.96, 0.82)
	elif eqt > 180.0 or bool(p.get("generated", false)):
		tex = "2k_earth_daymap.jpg"
		glint = Color(0.55, 0.75, 1.0)
	var planet_name := String(p["name"]).replace(String(star["name"]), star_shown)
	var h := absi(hash(planet_name))
	return {"name": planet_name, "orbit_au": a, "radius_e": rade, "period_d": period,
		"lon_deg": float(h % 360), "tilt_deg": float((h / 360) % 30), "tex": tex, "kind": kind, "glint": glint,
		"generated": bool(p.get("generated", false))}


## Light-years between two stars.
static func distance_ly(stars: Array[Dictionary], a: String, b: String) -> float:
	var sa := find_star(stars, a)
	var sb := find_star(stars, b)
	if sa.is_empty() or sb.is_empty():
		return 0.0
	return (sa["pos"] as Vector3).distance_to(sb["pos"])
