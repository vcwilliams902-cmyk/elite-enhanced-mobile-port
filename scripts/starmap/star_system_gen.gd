class_name StarSystemGen
extends RefCounted

## Procedural star-system generator for a "more habitable universe" outside Sol.
## Everything is deterministically seeded from the star's id, so every system looks the
## same on every launch and in every save.
##
## Two entry points:
##   - planets_for(star, catalog_planets): lightweight planet list used by Starmap / GalaxyNetwork.
##   - expand_system(star, catalog_planets, star_shown): full SolarBodies-compatible system
##     (catalog anchors + filled orbital zones + gas/ice giant moon systems + habitable exomoons
##     + rings + explicit visual `archetype` & `ring_style` tags for texture/ring authoring).

## Chance that a star with no catalogued planets gets an invented earthlike world, by class.
const FILL_CHANCE := {"F": 0.55, "G": 0.6, "K": 0.6, "M": 0.3}
const FILL_CHANCE_OTHER := 0.1

## One knob for the whole galaxy: 0 = catalog only, 1 = as above, 2 = twice as lively.
static var fill_scale: float = 1.0

## Visual archetypes: every generated planet and moon carries one of these tags,
## mapped to its bespoke 2048x1024 spherical texture in assets/textures/planets/proc/.
const ARCHETYPE_VISUALS := {
	# --- Class M (Habitable) ---
	"m_continental": {"kind": "rock", "habitable": true, "tex": "proc/2k_m_continental.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.55, 0.78, 1.0), "atmo": Color(0.32, 0.64, 1.0), "atmo_strength": 0.62},
	"m_archipelago": {"kind": "rock", "habitable": true, "tex": "proc/2k_m_archipelago.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.45, 0.88, 1.0), "atmo": Color(0.28, 0.74, 1.0), "atmo_strength": 0.64},
	"m_ocean": {"kind": "rock", "habitable": true, "tex": "proc/2k_m_ocean.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.42, 0.76, 1.0), "atmo": Color(0.26, 0.62, 1.0), "atmo_strength": 0.68},
	"m_arid": {"kind": "rock", "habitable": true, "tex": "proc/2k_m_arid.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.86, 0.78, 0.62), "atmo": Color(0.56, 0.68, 0.92), "atmo_strength": 0.44},
	"m_tundra": {"kind": "rock", "habitable": true, "tex": "proc/2k_m_tundra.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.76, 0.88, 1.0), "atmo": Color(0.48, 0.76, 1.0), "atmo_strength": 0.56},

	# --- Rocky / Terrestrial ---
	"rock_scorched": {"kind": "rock", "habitable": false, "tex": "proc/2k_rock_scorched.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.86, 0.80, 0.72), "atmo": Color(0.0, 0.0, 0.0), "atmo_strength": 0.0},
	"rock_lava": {"kind": "rock", "habitable": false, "tex": "proc/2k_rock_lava.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(1.0, 0.48, 0.24), "atmo": Color(0.95, 0.36, 0.14), "atmo_strength": 0.34},
	"rock_hothouse": {"kind": "rock", "habitable": false, "tex": "proc/2k_rock_hothouse.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(1.0, 0.96, 0.82), "atmo": Color(0.98, 0.82, 0.48), "atmo_strength": 0.65},
	"rock_desert": {"kind": "rock", "habitable": false, "tex": "proc/2k_rock_desert.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(1.0, 0.58, 0.38), "atmo": Color(0.86, 0.50, 0.30), "atmo_strength": 0.26},
	"rock_ice": {"kind": "rock", "habitable": false, "tex": "proc/2k_rock_ice.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.84, 0.92, 1.0), "atmo": Color(0.55, 0.72, 0.95), "atmo_strength": 0.16},

	# --- Gas & Ice Giants ---
	"gas_banded": {"kind": "gas", "habitable": false, "tex": "proc/2k_gas_banded.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(1.0, 0.88, 0.70), "atmo": Color(0.88, 0.74, 0.56), "atmo_strength": 0.42},
	"gas_golden": {"kind": "gas", "habitable": false, "tex": "proc/2k_gas_golden.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.98, 0.86, 0.62), "atmo": Color(0.94, 0.84, 0.62), "atmo_strength": 0.44},
	"gas_storm": {"kind": "gas", "habitable": false, "tex": "proc/2k_gas_storm.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(1.0, 0.70, 0.58), "atmo": Color(0.92, 0.48, 0.36), "atmo_strength": 0.45},
	"gas_hot": {"kind": "gas", "habitable": false, "tex": "proc/2k_gas_hot.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.96, 0.62, 0.52), "atmo": Color(0.96, 0.44, 0.28), "atmo_strength": 0.52},
	"ice_azure": {"kind": "gas", "habitable": false, "tex": "proc/2k_ice_azure.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.45, 0.62, 1.0), "atmo": Color(0.32, 0.58, 1.0), "atmo_strength": 0.55},
	"ice_cyan": {"kind": "gas", "habitable": false, "tex": "proc/2k_ice_cyan.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.62, 0.92, 0.95), "atmo": Color(0.52, 0.88, 0.94), "atmo_strength": 0.52},

	# --- Moons ---
	"moon_cratered": {"kind": "moon", "habitable": false, "tex": "proc/2k_moon_cratered.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.86, 0.86, 0.88), "atmo": Color(0.0, 0.0, 0.0), "atmo_strength": 0.0},
	"moon_ice_cracked": {"kind": "moon", "habitable": false, "tex": "proc/2k_moon_ice_cracked.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(0.88, 0.95, 1.0), "atmo": Color(0.64, 0.84, 1.0), "atmo_strength": 0.14},
	"moon_volcanic": {"kind": "moon", "habitable": false, "tex": "proc/2k_moon_volcanic.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(1.0, 0.88, 0.42), "atmo": Color(0.96, 0.78, 0.26), "atmo_strength": 0.20},
	"moon_haze": {"kind": "moon", "habitable": false, "tex": "proc/2k_moon_haze.jpg", "tint": Color(1.0, 1.0, 1.0), "glint": Color(1.0, 0.78, 0.44), "atmo": Color(0.94, 0.68, 0.28), "atmo_strength": 0.66},
}

## Ring visual styles mapped to their bespoke 1024x64 RGBA radial ring strips.
const RING_STYLES := {
	"saturn_icy": {"tex": "proc/ring_saturn_icy.png", "inner": [1.24, 1.34], "outer": [2.15, 2.45], "tint": Color(1.0, 1.0, 1.0), "alpha": [0.88, 1.0]},
	"ice_narrow": {"tex": "proc/ring_ice_narrow.png", "inner": [1.36, 1.48], "outer": [1.84, 2.04], "tint": Color(1.0, 1.0, 1.0), "alpha": [0.72, 0.92]},
	"dust_gossamer": {"tex": "proc/ring_dust_gossamer.png", "inner": [1.28, 1.38], "outer": [1.98, 2.24], "tint": Color(1.0, 1.0, 1.0), "alpha": [0.44, 0.62]},
	"dark_carbon": {"tex": "proc/ring_dark_carbon.png", "inner": [1.32, 1.44], "outer": [1.92, 2.18], "tint": Color(1.0, 1.0, 1.0), "alpha": [0.64, 0.84]},
	"amber_broad": {"tex": "proc/ring_amber_broad.png", "inner": [1.22, 1.32], "outer": [2.25, 2.58], "tint": Color(1.0, 1.0, 1.0), "alpha": [0.82, 0.98]},
}

## Curated memorable signatures for anchor hub systems near Sol.
const ANCHOR_SIGNATURES := {
	"Rigil Kentaurus": "GARDEN_PAIR",        # Lush Class M + ringed outer giant with rich moons
	"52Tau Cet": "RINGED_HABITABLE",         # Iconic ringed Class M world + outer giant court
	"Ran": "HABITABLE_EXOMOON",              # Ringed HZ gas giant orbited by a Class M exomoon
	"Sirius": "OCEAN_WORLD",                 # Bright pelagic Class M + twin moons + icy giant
	"Procyon": "HABITABLE_EXOMOON",          # Massive golden giant in the HZ with a lush moon
	"Barnard's Star": "DESERT_FRONTIER",     # Red-dwarf arid world + cratered moons
	"Wolf 359": "VOLCANIC_FORGE",            # Close-in scorched/lava worlds + dusty giant
	"Altair": "SUPER_GIANT_COURT",           # Ringed storm giant with 5 varied moons
}

const PROCEDURAL_SIGNATURES := [
	"GARDEN_PAIR",
	"HABITABLE_EXOMOON",
	"RINGED_HABITABLE",
	"OCEAN_WORLD",
	"SUPER_GIANT_COURT",
	"DESERT_FRONTIER",
	"ICE_KINGDOM",
	"VOLCANIC_FORGE",
]

const PLANET_LETTERS := ["b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m"]
const ROMAN := ["I", "II", "III", "IV", "V", "VI"]
const CLASS_M_TYPES := ["m_continental", "m_archipelago", "m_ocean", "m_arid", "m_tundra"]

## Number of unique baked 2K seed variants per archetype category (generated by tools/generate_planet_textures.py).
const CLASS_M_VARIANTS := 3
const OTHER_VARIANTS := 2

## Astrobiology plant pigment colors by host star spectral class (Sol/G = Earth green;
## K = golden-amber/ochre; A = deep rust-crimson; M0-M3 = dark indigo-violet; M4-M9 = steel blue-teal).
static func spectral_foliage(spect: String) -> Dictionary:
	var s := spect.strip_edges().to_upper()
	var letter := s.substr(0, 1) if s != "" else "G"
	var sub := int(s.substr(1, 1)) if s.length() > 1 and s.substr(1, 1).is_valid_int() else 2
	match letter:
		"A", "B", "O":
			# Sirius A (A1) / Altair: deep rust-brown / crimson foliage absorbing excess blue/UV
			return {"color": Color(0.38, 0.16, 0.10), "strength": 0.94}
		"F":
			# Procyon (F5): bright emerald-teal photosynthesis
			return {"color": Color(0.12, 0.34, 0.26), "strength": 0.70}
		"K":
			# Alpha Centauri B (K1) / Epsilon Eridani (K2): golden-ochre -> warm burnt orange
			var col := Color(0.56, 0.40, 0.10).lerp(Color(0.64, 0.32, 0.08), clampf(float(sub) / 6.0, 0.0, 1.0))
			return {"color": col, "strength": 0.92}
		"M":
			# Red dwarfs: Lalande 21185/Proxima (dark indigo-violet) -> Barnard/Wolf 359 (dark slate-blue/teal)
			var col := Color(0.14, 0.14, 0.24) if sub <= 3 else Color(0.14, 0.24, 0.32)
			return {"color": col, "strength": 0.95}
		_:
			# G-type (Sol, Alpha Centauri A, Tau Ceti): native chlorophyll green
			return {"color": Color(0.11, 0.26, 0.11), "strength": 0.0}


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


## Build the complete playable body list (planets + moons + rings + optional dwarf/comet)
## for any non-Sol star system, keeping all real catalog planets as fixed anchors.
static func expand_system(star: Dictionary, catalog_planets: Array, star_shown: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("sys_expand|" + str(star.get("id", star.get("name", ""))))
	var star_name := String(star.get("name", star_shown))
	var lum := _star_luminosity(star)
	var m_star := _star_mass(star, lum)
	var hz_au := clampf(sqrt(lum), 0.06, 8.0)
	var frost_au := hz_au * 2.7
	var signature := _pick_signature(star_name, _class_letter(star), rng)

	# 1. Start with real catalog planets as fixed anchors.
	var planets: Array[Dictionary] = []
	var used_letters: Dictionary = {}
	var occupied_au: Array[float] = []
	for cp: Dictionary in catalog_planets:
		var pb := _body_from_catalog(cp, star, star_shown, lum, m_star, hz_au, rng)
		planets.append(pb)
		occupied_au.append(float(pb["orbit_au"]))
		var parts := String(pb["name"]).split(" ")
		if parts.size() > 1:
			used_letters[parts[-1]] = true

	# 2. Build Titius-Bode-style candidate orbital slots scaled to the star's habitable zone.
	# Slots span inner rocky -> habitable zone -> frost-line gas giants -> outer ice giants.
	var slot_mults := [0.32, 0.58, 0.96, 1.48, 2.55, 4.40, 7.60, 12.8]
	var target_planets := rng.randi_range(5, 7)
	var has_habitable := false
	var has_hz_giant := false
	for pb: Dictionary in planets:
		if bool(pb.get("habitable", false)):
			has_habitable = true
		var a := float(pb["orbit_au"])
		if String(pb["kind"]) == "gas" and a >= hz_au * 0.65 and a <= hz_au * 1.65:
			has_hz_giant = true

	for idx in slot_mults.size():
		if planets.size() >= target_planets:
			break
		var mult: float = float(slot_mults[idx]) * rng.randf_range(0.88, 1.14)
		var slot_au := hz_au * mult
		if _slot_conflicts(slot_au, occupied_au):
			continue
		# Skip some slots so every system has its own orbital rhythm, while protecting the HZ & frost giant.
		var is_hz_slot := idx == 2
		var is_frost_slot := idx == 4
		if not is_hz_slot and not is_frost_slot and rng.randf() < 0.28:
			continue

		var letter := _next_letter(used_letters)
		var pname := "%s %s" % [star_shown, letter]
		var eqt := _eq_temp(lum, slot_au)
		var pb: Dictionary

		if is_hz_slot and signature == "HABITABLE_EXOMOON" and not has_hz_giant:
			# Showcase ringed gas giant right inside the habitable zone — its moons include a Class M world!
			pb = _make_giant(pname, slot_au, m_star, eqt, true, rng, true)
			pb["hz_exomoon_host"] = true
			has_hz_giant = true
			has_habitable = true
		elif is_hz_slot and not has_habitable:
			pb = _make_habitable_planet(pname, slot_au, m_star, eqt, signature, rng)
			has_habitable = true
		elif slot_au < hz_au * 0.72:
			pb = _make_inner_planet(pname, slot_au, m_star, eqt, signature, rng)
		elif slot_au < frost_au * 0.82:
			if signature == "GARDEN_PAIR" and idx == 3:
				pb = _make_habitable_planet(pname, slot_au, m_star, eqt, "DESERT_FRONTIER", rng)
				has_habitable = true
			elif rng.randf() < 0.22:
				pb = _make_habitable_planet(pname, slot_au, m_star, eqt, signature, rng)
				has_habitable = true
			else:
				pb = _make_rocky_planet(pname, slot_au, m_star, eqt, rng)
		elif idx <= 5:
			var force_ring := (idx == 4 and (signature == "SUPER_GIANT_COURT" or rng.randf() < 0.55))
			pb = _make_giant(pname, slot_au, m_star, eqt, false, rng, force_ring)
		else:
			pb = _make_ice_giant(pname, slot_au, m_star, eqt, signature, rng)

		planets.append(pb)
		occupied_au.append(slot_au)

	# Sort planets outward from the star so nav lists read cleanly inner -> outer.
	planets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["orbit_au"]) < float(b["orbit_au"])
	)

	# 3. Expand each planet with its moon system (gas/ice giants get 2-5 moons; habitable/large rock get 0-2).
	var bodies: Array[Dictionary] = []
	for pb: Dictionary in planets:
		bodies.append(pb)
		var moons := _generate_moons(pb, hz_au, lum, signature, rng)
		for m: Dictionary in moons:
			bodies.append(m)

	# 4. Add an outer Kuiper-like dwarf planet or active comet in ~55% of systems for Sol-like depth.
	if rng.randf() < 0.55:
		var outer_au := maxf(frost_au * rng.randf_range(3.2, 5.5), 4.5)
		if not _slot_conflicts(outer_au, occupied_au):
			if rng.randf() < 0.65:
				bodies.append(_make_outer_dwarf(star_shown, outer_au, m_star, rng))
			else:
				bodies.append(_make_comet(star_shown, hz_au, m_star, rng))

	# 5. Apply host-star spectral foliage palette to all habitable worlds & exomoons,
	#    and assign each body a unique deterministic seed, texture variant, and UV orientation.
	var foliage := spectral_foliage(String(star.get("spect", "G2V")))
	for b: Dictionary in bodies:
		_apply_unique_seed_and_foliage(b, star_name, foliage)

	return {
		"signature": signature,
		"bodies": bodies,
	}


static func _apply_unique_seed_and_foliage(b: Dictionary, star_name: String, foliage: Dictionary) -> void:
	var arch := String(b.get("archetype", ""))
	if arch == "" or arch == "comet_ice":
		return
	var pseed := absi(hash("planet|%s|%s" % [star_name, String(b.get("name", ""))]))
	b["planet_seed"] = pseed
	var prng := RandomNumberGenerator.new()
	prng.seed = pseed
	var n_vars := CLASS_M_VARIANTS if arch.begins_with("m_") else OTHER_VARIANTS
	var v_idx := prng.randi() % n_vars
	b["tex_variant"] = v_idx
	if v_idx > 0:
		var cand := "proc/2k_%s_%d.jpg" % [arch, v_idx]
		if ResourceLoader.exists(SolarBodies.TEX_DIR + cand):
			b["tex"] = cand
	b["uv_offset"] = prng.randf()
	b["uv_flip_y"] = 1.0 if prng.randf() < 0.5 else 0.0
	if bool(b.get("habitable", false)):
		b["foliage_color"] = foliage["color"]
		b["foliage_strength"] = float(foliage["strength"])


static func _pick_signature(star_name: String, spect_letter: String, rng: RandomNumberGenerator) -> String:
	if ANCHOR_SIGNATURES.has(star_name):
		return String(ANCHOR_SIGNATURES[star_name])
	if spect_letter == "M" and rng.randf() < 0.35:
		return "DESERT_FRONTIER" if rng.randf() < 0.5 else "HABITABLE_EXOMOON"
	return String(PROCEDURAL_SIGNATURES[rng.randi() % PROCEDURAL_SIGNATURES.size()])


static func _body_from_catalog(p: Dictionary, star: Dictionary, star_shown: String, lum: float, m_star: float, hz_au: float, rng: RandomNumberGenerator) -> Dictionary:
	var rade := float(p.get("rade", -1.0))
	var mass := float(p.get("bmasse", -1.0))
	if rade <= 0.0:
		rade = clampf(pow(mass, 0.55), 0.5, 12.0) if mass > 0.0 else 1.0
	var a := float(p.get("orbsmax_au", -1.0))
	var period := float(p.get("period_d", -1.0))
	if a <= 0.0:
		a = pow(maxf(period, 1.0) / 365.25, 2.0 / 3.0) * pow(m_star, 1.0 / 3.0) if period > 0.0 else 0.05
	if period <= 0.0:
		period = 365.25 * sqrt(pow(a, 3.0) / m_star)
	var eqt := float(p.get("eqt", -1.0))
	if eqt <= 0.0:
		eqt = _eq_temp(lum, a)

	var arch := _classify_archetype(rade, eqt, rng)
	var planet_name := String(p["name"]).replace(String(star["name"]), star_shown)
	var body := _build_body(planet_name, a, rade, period, arch, rng, false)
	body["eqt"] = eqt
	# Real gas/ice giants can also carry rings (especially beyond the frost line or in the HZ).
	if String(body["kind"]) == "gas" and a > hz_au * 0.5 and rng.randf() < 0.48:
		_attach_rings(body, _pick_ring_style(arch, rng), rng)
	if String(body["kind"]) == "gas" and a >= hz_au * 0.65 and a <= hz_au * 1.65:
		body["hz_exomoon_host"] = true
	return body


static func _classify_archetype(rade: float, eqt: float, rng: RandomNumberGenerator) -> String:
	if rade >= 6.0:
		if eqt > 650.0:
			return "gas_hot"
		var g := ["gas_banded", "gas_golden", "gas_storm"]
		return String(g[rng.randi() % g.size()])
	if rade >= 2.8:
		return "ice_azure" if rng.randf() < 0.55 else "ice_cyan"
	if eqt > 750.0:
		return "rock_lava"
	if eqt > 500.0:
		return "rock_scorched"
	if eqt > 335.0:
		return "rock_hothouse"
	if eqt >= 195.0:
		return String(CLASS_M_TYPES[rng.randi() % CLASS_M_TYPES.size()])
	if eqt >= 135.0:
		return "rock_desert" if rng.randf() < 0.6 else "rock_ice"
	return "rock_ice"


static func _make_habitable_planet(pname: String, orbit_au: float, m_star: float, eqt: float, signature: String, rng: RandomNumberGenerator) -> Dictionary:
	var arch: String
	match signature:
		"OCEAN_WORLD":
			arch = "m_ocean" if rng.randf() < 0.7 else "m_archipelago"
		"DESERT_FRONTIER":
			arch = "m_arid"
		"ICE_KINGDOM":
			arch = "m_tundra"
		"GARDEN_PAIR":
			arch = "m_continental" if rng.randf() < 0.6 else "m_archipelago"
		_:
			arch = String(CLASS_M_TYPES[rng.randi() % CLASS_M_TYPES.size()])
	var rade := rng.randf_range(0.85, 1.55)
	var period := 365.25 * sqrt(pow(orbit_au, 3.0) / m_star)
	var body := _build_body(pname, orbit_au, rade, period, arch, rng, true)
	body["eqt"] = eqt
	if signature == "RINGED_HABITABLE" or rng.randf() < 0.08:
		_attach_rings(body, "ice_narrow" if rng.randf() < 0.7 else "saturn_icy", rng)
		body["tilt_deg"] = rng.randf_range(16.0, 29.0)
	return body


static func _make_inner_planet(pname: String, orbit_au: float, m_star: float, eqt: float, signature: String, rng: RandomNumberGenerator) -> Dictionary:
	var arch: String
	if signature == "VOLCANIC_FORGE" or eqt > 700.0:
		arch = "rock_lava" if rng.randf() < 0.65 else "rock_scorched"
	elif eqt > 380.0:
		arch = "rock_hothouse" if rng.randf() < 0.5 else "rock_scorched"
	else:
		arch = "rock_desert" if rng.randf() < 0.55 else "rock_hothouse"
	var rade := rng.randf_range(0.38, 1.15)
	var period := 365.25 * sqrt(pow(orbit_au, 3.0) / m_star)
	var body := _build_body(pname, orbit_au, rade, period, arch, rng, true)
	body["eqt"] = eqt
	return body


static func _make_rocky_planet(pname: String, orbit_au: float, m_star: float, eqt: float, rng: RandomNumberGenerator) -> Dictionary:
	var arch := "rock_desert" if eqt > 160.0 else "rock_ice"
	var rade := rng.randf_range(0.45, 1.25)
	var period := 365.25 * sqrt(pow(orbit_au, 3.0) / m_star)
	var body := _build_body(pname, orbit_au, rade, period, arch, rng, true)
	body["eqt"] = eqt
	return body


static func _make_giant(pname: String, orbit_au: float, m_star: float, eqt: float, in_hz: bool, rng: RandomNumberGenerator, force_rings: bool = false) -> Dictionary:
	var choices := ["gas_banded", "gas_golden", "gas_storm"]
	var arch := String(choices[rng.randi() % choices.size()])
	if eqt > 650.0 and not in_hz:
		arch = "gas_hot"
	var rade := rng.randf_range(7.8, 12.4)
	var period := 365.25 * sqrt(pow(orbit_au, 3.0) / m_star)
	var body := _build_body(pname, orbit_au, rade, period, arch, rng, true)
	body["eqt"] = eqt
	if force_rings or rng.randf() < 0.52:
		_attach_rings(body, _pick_ring_style(arch, rng), rng)
		body["tilt_deg"] = rng.randf_range(12.0, 32.0)
	return body


static func _make_ice_giant(pname: String, orbit_au: float, m_star: float, eqt: float, signature: String, rng: RandomNumberGenerator) -> Dictionary:
	var arch := "ice_azure" if rng.randf() < 0.55 else "ice_cyan"
	var rade := rng.randf_range(3.4, 5.4)
	var period := 365.25 * sqrt(pow(orbit_au, 3.0) / m_star)
	var body := _build_body(pname, orbit_au, rade, period, arch, rng, true)
	body["eqt"] = eqt
	if signature == "ICE_KINGDOM" or rng.randf() < 0.35:
		_attach_rings(body, "ice_narrow" if rng.randf() < 0.6 else "dark_carbon", rng)
		body["tilt_deg"] = rng.randf_range(18.0, 78.0)
	return body


static func _make_outer_dwarf(star_shown: String, orbit_au: float, m_star: float, rng: RandomNumberGenerator) -> Dictionary:
	var period := 365.25 * sqrt(pow(orbit_au, 3.0) / m_star)
	var body := _build_body("%s Outer I" % star_shown, orbit_au, rng.randf_range(0.14, 0.24), period, "rock_ice", rng, true)
	body["kind"] = "dwarf"
	body["ecc"] = rng.randf_range(0.12, 0.32)
	body["inc_deg"] = rng.randf_range(8.0, 26.0)
	body["lon_node_deg"] = rng.randf_range(0.0, 360.0)
	body["arg_peri_deg"] = rng.randf_range(0.0, 360.0)
	body["mean_anom_deg"] = rng.randf_range(0.0, 360.0)
	return body


static func _make_comet(star_shown: String, hz_au: float, m_star: float, rng: RandomNumberGenerator) -> Dictionary:
	var orbit_au := maxf(hz_au * rng.randf_range(4.0, 12.0), 3.0)
	var period := 365.25 * sqrt(pow(orbit_au, 3.0) / m_star)
	return {
		"name": "Comet %s-1" % star_shown.split(" ")[0],
		"orbit_au": orbit_au,
		"radius_m": rng.randf_range(1200.0, 2400.0),
		"period_d": period,
		"lon_deg": rng.randf_range(0.0, 360.0),
		"tilt_deg": rng.randf_range(10.0, 35.0),
		"inc_deg": rng.randf_range(12.0, 65.0),
		"ecc": rng.randf_range(0.78, 0.96),
		"lon_node_deg": rng.randf_range(0.0, 360.0),
		"arg_peri_deg": rng.randf_range(0.0, 360.0),
		"mean_anom_deg": rng.randf_range(0.0, 25.0),
		"tex": "2k_mercury.jpg",
		"tint": Color(0.76, 0.88, 1.0),
		"kind": "comet",
		"archetype": "comet_ice",
		"tail_len_m": rng.randf_range(70000.0, 140000.0),
		"tail_width_m": rng.randf_range(16000.0, 28000.0),
		"tail_dust": Color(0.92, 0.94, 0.90),
		"tail_ion": Color(0.30, 0.78, 1.0),
		"glint": Color(0.68, 0.90, 1.0),
		"generated": true,
	}


## Generate a dramatic, Sol-scaled moon system around gas giants, ice giants, and large rocky worlds.
static func _generate_moons(parent: Dictionary, hz_au: float, lum: float, signature: String, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var moons: Array[Dictionary] = []
	var kind := String(parent.get("kind", "rock"))
	var parent_r_e := float(parent.get("radius_e", 1.0))
	var parent_r_km := parent_r_e * SolarBodies.REAL_EARTH_R_KM
	var parent_name := String(parent["name"])
	var parent_au := float(parent.get("orbit_au", 1.0))
	var has_rings := bool(parent.get("rings", false))
	var ring_outer := float(parent.get("ring_outer_r", SolarBodies.RING_OUTER_R)) if has_rings else 1.0

	if kind == "gas":
		var is_ice_giant := parent_r_e < 6.0
		var count: int
		if signature == "SUPER_GIANT_COURT" and not is_ice_giant:
			count = rng.randi_range(4, 5)
		elif bool(parent.get("hz_exomoon_host", false)):
			count = rng.randi_range(3, 4)
		elif is_ice_giant:
			count = rng.randi_range(1, 3)
		else:
			count = rng.randi_range(2, 4)

		# Keep inner moons skimming near/just outside the rings for Jupiter/Saturn-like sightlines.
		var start_r_mult := maxf(1.58, ring_outer * 0.88) if has_rings else 1.75
		var step_r_mult := rng.randf_range(0.55, 0.78)
		var in_hz := bool(parent.get("hz_exomoon_host", false)) or (parent_au >= hz_au * 0.65 and parent_au <= hz_au * 1.65)
		var placed_habitable_moon := false

		for i in count:
			var r_mult := start_r_mult + float(i) * step_r_mult + rng.randf_range(-0.08, 0.14)
			# Avoid placing a moon right on top of a dense ring edge; nudge just outside.
			if has_rings and absf(r_mult - ring_outer) < 0.16:
				r_mult = ring_outer + 0.18
			var orbit_km := parent_r_km * r_mult
			var m_arch := _pick_giant_moon_archetype(i, count, in_hz, is_ice_giant, placed_habitable_moon, rng)
			var is_hab_moon := m_arch.begins_with("m_")
			if is_hab_moon:
				placed_habitable_moon = true
			var m_rade := rng.randf_range(0.52, 0.88) if is_hab_moon else rng.randf_range(0.14, 0.42)
			var m_period := 1.45 * pow(r_mult, 1.5) * rng.randf_range(0.92, 1.08)
			# Occasional retrograde outer captured moon on ice giants (like Triton).
			if is_ice_giant and i == count - 1 and rng.randf() < 0.35:
				m_period = -m_period

			var mname := "%s %s" % [parent_name, ROMAN[mini(i, ROMAN.size() - 1)]]
			var m := _build_moon(mname, parent_name, orbit_km, m_rade, m_period, m_arch, rng)
			m["eqt"] = _eq_temp(lum, parent_au)
			moons.append(m)
	elif kind == "rock" and parent_r_e >= 0.75:
		# Terrestrial & Class M planets get 1-2 moons ~48% of the time (great orbital sightline near stations).
		if rng.randf() < 0.48:
			var count := 1 if rng.randf() < 0.78 else 2
			for i in count:
				var r_mult := rng.randf_range(5.2, 7.6) + float(i) * rng.randf_range(3.2, 4.8)
				var orbit_km := parent_r_km * r_mult
				var m_rade := rng.randf_range(0.14, 0.28) if i == 0 else rng.randf_range(0.08, 0.16)
				var m_period := 18.0 * pow(r_mult / 6.0, 1.5)
				var m_arch := "moon_ice_cracked" if String(parent.get("archetype", "")) == "m_tundra" and rng.randf() < 0.4 else "moon_cratered"
				var mname := "%s %s" % [parent_name, ROMAN[i]]
				var m := _build_moon(mname, parent_name, orbit_km, m_rade, m_period, m_arch, rng)
				moons.append(m)

	return moons


static func _pick_giant_moon_archetype(idx: int, total: int, in_hz: bool, is_ice_giant: bool, has_hab: bool, rng: RandomNumberGenerator) -> String:
	# Habitable exomoon: place in middle/outer moon slot of an HZ giant so it has a clear view of the giant + rings!
	if in_hz and not has_hab and (idx == 1 or idx == total - 1):
		var choices := ["m_continental", "m_archipelago", "m_ocean", "m_arid", "m_tundra"]
		return String(choices[rng.randi() % choices.size()])
	# Innermost moon of a large gas giant is often tidally heated (Io-like volcanic).
	if idx == 0 and not is_ice_giant and rng.randf() < 0.65:
		return "moon_volcanic"
	# Mid-orbit icy moons (Europa / Enceladus style).
	if idx <= 1 and rng.randf() < 0.60:
		return "moon_ice_cracked"
	# Large outer moon often holds a thick Titan-like haze.
	if idx >= total - 2 and rng.randf() < 0.42:
		return "moon_haze"
	return "moon_cratered" if rng.randf() < 0.6 else "moon_ice_cracked"


static func _build_body(bname: String, orbit_au: float, rade: float, period_d: float, archetype: String, rng: RandomNumberGenerator, generated: bool) -> Dictionary:
	var vis: Dictionary = ARCHETYPE_VISUALS.get(archetype, ARCHETYPE_VISUALS["rock_desert"])
	return {
		"name": bname,
		"orbit_au": orbit_au,
		"radius_e": rade,
		"period_d": period_d,
		"lon_deg": rng.randf_range(0.0, 360.0),
		"tilt_deg": rng.randf_range(1.0, 28.0),
		"tex": String(vis["tex"]),
		"tint": vis["tint"],
		"kind": String(vis["kind"]),
		"archetype": archetype,
		"habitable": bool(vis["habitable"]),
		"glint": vis["glint"],
		"atmo": vis.get("atmo", Color(0.0, 0.0, 0.0)),
		"atmo_strength": float(vis.get("atmo_strength", 0.0)),
		"generated": generated,
	}


static func _build_moon(mname: String, parent_name: String, orbit_km: float, rade: float, period_d: float, archetype: String, rng: RandomNumberGenerator) -> Dictionary:
	var vis: Dictionary = ARCHETYPE_VISUALS.get(archetype, ARCHETYPE_VISUALS["moon_cratered"])
	var is_hab := bool(vis["habitable"])
	return {
		"name": mname,
		"parent": parent_name,
		"orbit_km": orbit_km,
		"radius_e": rade,
		"period_d": period_d,
		"lon_deg": rng.randf_range(0.0, 360.0),
		"tilt_deg": rng.randf_range(0.0, 6.0),
		"tex": String(vis["tex"]),
		"tint": vis["tint"],
		"kind": "moon",
		"archetype": archetype,
		"habitable": is_hab,
		"glint": vis["glint"],
		"atmo": vis.get("atmo", Color(0.0, 0.0, 0.0)),
		"atmo_strength": float(vis.get("atmo_strength", 0.0)),
		"generated": true,
	}


static func _pick_ring_style(archetype: String, rng: RandomNumberGenerator) -> String:
	match archetype:
		"gas_golden":
			return "saturn_icy" if rng.randf() < 0.7 else "amber_broad"
		"gas_banded":
			return "dust_gossamer" if rng.randf() < 0.5 else "amber_broad"
		"gas_storm", "gas_hot":
			return "amber_broad" if rng.randf() < 0.55 else "dark_carbon"
		"ice_azure", "ice_cyan":
			return "ice_narrow" if rng.randf() < 0.65 else "dark_carbon"
		_:
			return "ice_narrow"


static func _attach_rings(body: Dictionary, style_name: String, rng: RandomNumberGenerator) -> void:
	var st: Dictionary = RING_STYLES.get(style_name, RING_STYLES["saturn_icy"])
	var inner_rng: Array = st["inner"]
	var outer_rng: Array = st["outer"]
	var alpha_rng: Array = st["alpha"]
	body["rings"] = true
	body["ring_style"] = style_name
	body["ring_tex"] = String(st.get("tex", "2k_saturn_ring_alpha.png"))
	body["ring_inner_r"] = rng.randf_range(float(inner_rng[0]), float(inner_rng[1]))
	body["ring_outer_r"] = rng.randf_range(float(outer_rng[0]), float(outer_rng[1]))
	body["ring_tint"] = st["tint"]
	body["ring_alpha"] = rng.randf_range(float(alpha_rng[0]), float(alpha_rng[1]))


static func _slot_conflicts(au: float, occupied: Array[float]) -> bool:
	for o: float in occupied:
		var ratio := maxf(au, o) / maxf(minf(au, o), 0.0001)
		if ratio < 1.32:
			return true
	return false


static func _next_letter(used: Dictionary) -> String:
	for l: String in PLANET_LETTERS:
		if not used.has(l):
			used[l] = true
			return l
	var fallback := "p%d" % (used.size() + 1)
	used[fallback] = true
	return fallback


static func _class_letter(star: Dictionary) -> String:
	var spect: String = str(star.get("spect", ""))
	return spect.substr(0, 1).to_upper() if spect != "" else "?"


static func _star_luminosity(star: Dictionary) -> float:
	return pow(10.0, (4.83 - float(star.get("absmag", 4.83))) / 2.5)


static func _star_mass(star: Dictionary, lum: float) -> float:
	return clampf(pow(lum, 1.0 / 3.5), 0.1, 3.0)


static func _eq_temp(lum: float, orbit_au: float) -> float:
	return 278.0 * pow(lum, 0.25) / sqrt(maxf(orbit_au, 0.01))


static func _earthlike(star: Dictionary, rng: RandomNumberGenerator, index: int) -> Dictionary:
	# Luminosity from absolute magnitude (Sol = 4.83), mass from a rough main-sequence fit.
	var lum := _star_luminosity(star)
	var mass := _star_mass(star, lum)
	var orbsmax := sqrt(lum) * rng.randf_range(0.9, 1.1) * (1.0 + 0.6 * index)
	var period := 365.25 * sqrt(pow(orbsmax, 3.0) / mass)
	return {
		"name": "%s %s" % [star["name"], ["b", "c"][index]],
		"orbsmax_au": orbsmax,
		"period_d": period,
		"rade": rng.randf_range(0.9, 1.4),
		"bmasse": rng.randf_range(0.6, 2.0),
		"eqt": _eq_temp(lum, orbsmax),
		"disc_year": 0,
		"generated": true,
		"source": "generated",
	}
