class_name ResourceZones
extends RefCounted

## Data-driven resource gathering zones (planetary ring pockets & asteroid belts).
## Hand-crafted for Sol (Saturn's Rings + Main Asteroid Belt) and deterministically generated
## for every other star system in the galaxy network.

const SOL_ZONES := [
	{
		"id": "sol_main_belt",
		"name": "MAIN ASTEROID BELT // ALLOY FIELD",
		"short": "ASTEROID BELT",
		"kind": "belt_rock",
		"primary": "Alloys",
		"secondary": "Silicates",
		"host_body": "",
		"orbit_au": 2.72,
		"orbit_r_mult": 0.0,
		"angle_deg": 28.0,
		"radius_m": 7200.0,
		"stop_m": 1800.0,
		"risk": "LOW",
		"hostile_chance": 0.15,
		"seed": 1001,
	},
	{
		"id": "saturn_rings_ice",
		"name": "SATURN RINGS // OUTER ICE FIELD",
		"short": "SATURN ICE",
		"kind": "ring_ice",
		"primary": "Silicates",
		"secondary": "Alloys",
		"host_body": "Saturn",
		"orbit_au": 0.0,
		"orbit_r_mult": 1.92,
		"angle_deg": 35.0,
		"radius_m": 6500.0,
		"stop_m": 1600.0,
		"risk": "MEDIUM",
		"hostile_chance": 0.50,
		"seed": 1002,
	},
	{
		"id": "saturn_rings_core",
		"name": "SATURN RINGS // CORE CRYSTAL POCKET",
		"short": "SATURN CORE",
		"kind": "ring_core",
		"primary": "Core Crystals",
		"secondary": "Silicates",
		"host_body": "Saturn",
		"orbit_au": 0.0,
		"orbit_r_mult": 1.48,
		"angle_deg": 210.0,
		"radius_m": 6000.0,
		"stop_m": 1500.0,
		"risk": "HIGH",
		"hostile_chance": 0.90,
		"seed": 1003,
	},
	{
		"id": "jupiter_rings_gossamer",
		"name": "JUPITER RINGS // GOSSAMER ALLOY FIELD",
		"short": "JUPITER RING",
		"kind": "ring_dust",
		"primary": "Alloys",
		"secondary": "Core Crystals",
		"host_body": "Jupiter",
		"orbit_au": 0.0,
		"orbit_r_mult": 1.56,
		"angle_deg": 125.0,
		"radius_m": 6800.0,
		"stop_m": 1700.0,
		"risk": "MEDIUM",
		"hostile_chance": 0.40,
		"seed": 1004,
	},
	{
		"id": "jupiter_rings_core",
		"name": "JUPITER RINGS // IO TORUS CRYSTAL VEIN",
		"short": "JUPITER CORE",
		"kind": "ring_core",
		"primary": "Core Crystals",
		"secondary": "Alloys",
		"host_body": "Jupiter",
		"orbit_au": 0.0,
		"orbit_r_mult": 1.38,
		"angle_deg": 295.0,
		"radius_m": 6000.0,
		"stop_m": 1500.0,
		"risk": "HIGH",
		"hostile_chance": 0.80,
		"seed": 1005,
	},
	{
		"id": "halley_comet_wake",
		"name": "HALLEY'S COMET // VOLATILE SILICATE WAKE",
		"short": "HALLEY WAKE",
		"kind": "comet_ice",
		"primary": "Silicates",
		"secondary": "Core Crystals",
		"host_body": "Halley's Comet",
		"orbit_au": 0.0,
		"orbit_r_mult": 0.0,
		"tail_offset_m": 18000.0,
		"angle_deg": 0.0,
		"radius_m": 5800.0,
		"stop_m": 1500.0,
		"risk": "MEDIUM",
		"hostile_chance": 0.35,
		"seed": 1006,
	},
]


## Visual tint for each mineable raw material (mineral veins, chunks, HUD brackets).
static func material_color(item: String) -> Color:
	match item:
		"Alloys":
			return Color(1.0, 0.64, 0.22)
		"Silicates":
			return Color(0.32, 0.90, 1.0)
		"Core Crystals":
			return Color(1.0, 0.34, 0.88)
	return Color(0.85, 0.85, 0.90)


## Base rock tint for the zone backdrop MultiMesh.
static func zone_rock_color(kind: String) -> Color:
	match kind:
		"ring_ice":
			return Color(0.68, 0.84, 0.94)
		"comet_ice":
			return Color(0.58, 0.86, 0.98)
		"ring_dust":
			return Color(0.66, 0.56, 0.44)
		"ring_core":
			return Color(0.46, 0.42, 0.58)
		_:
			return Color(0.56, 0.50, 0.44)


## Return all resource gathering zones for a StarSystems.describe() dictionary.
static func zones_for_system(system_def: Dictionary) -> Array[Dictionary]:
	var sys_name := String(system_def.get("name", StarSystems.HOME))
	if sys_name == StarSystems.HOME:
		var out_sol: Array[Dictionary] = []
		for z: Dictionary in SOL_ZONES:
			out_sol.append(z.duplicate(true))
		return out_sol

	var out: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("rzones|" + sys_name)
	var meta: Dictionary = system_def.get("meta", GalaxyNetwork.system_info(sys_name))
	var econ := String(meta.get("economy", Economy.kind_of(sys_name)))
	var sec := String(meta.get("security", "MEDIUM"))
	var label := String(system_def.get("label", StarSystems.system_label(sys_name))).to_upper()
	var bodies: Array = system_def.get("bodies", [])

	# 1. Ringed gas giants get an Ice Ring Field (and Core Pocket if Mining or Low/Anarchy security)
	var has_ring_zone := false
	for b in bodies:
		if bool(b.get("rings", false)):
			var bname := String(b["name"])
			out.append({
				"id": "%s_%s_ice" % [sys_name.to_lower().replace(" ", "_"), bname.to_lower().replace(" ", "_")],
				"name": "%s RINGS // ICE FIELD" % bname.to_upper(),
				"short": "%s ICE" % bname.to_upper().substr(0, 10),
				"kind": "ring_ice",
				"primary": "Silicates",
				"secondary": "Alloys",
				"host_body": bname,
				"orbit_au": 0.0,
				"orbit_r_mult": 1.88,
				"angle_deg": rng.randf_range(0.0, 360.0),
				"radius_m": 6500.0,
				"stop_m": 1600.0,
				"risk": "HIGH" if sec == "LOW" or sec == "ANARCHY" else "MEDIUM",
				"hostile_chance": 0.75 if sec == "LOW" or sec == "ANARCHY" else 0.45,
				"seed": rng.randi(),
			})
			out.append({
				"id": "%s_%s_core" % [sys_name.to_lower().replace(" ", "_"), bname.to_lower().replace(" ", "_")],
				"name": "%s RINGS // CORE POCKET" % bname.to_upper(),
				"short": "%s CORE" % bname.to_upper().substr(0, 10),
				"kind": "ring_core",
				"primary": "Core Crystals",
				"secondary": "Silicates",
				"host_body": bname,
				"orbit_au": 0.0,
				"orbit_r_mult": 1.46,
				"angle_deg": rng.randf_range(0.0, 360.0),
				"radius_m": 6000.0,
				"stop_m": 1500.0,
				"risk": "HIGH",
				"hostile_chance": 0.90,
				"seed": rng.randi(),
			})
			has_ring_zone = true
			break

	# 2. Every system gets a rocky Alloy asteroid belt
	var belt_au := rng.randf_range(1.9, 3.4)
	if bodies.size() >= 2:
		var max_au := 0.0
		for b in bodies:
			if not bool(b.get("star", false)) and not b.has("parent"):
				max_au = maxf(max_au, float(b.get("orbit_au", 0.0)))
		if max_au > 0.6:
			belt_au = clampf(max_au * 0.58, 0.85, 6.5)
	var belt_risk := "MEDIUM" if (sec == "LOW" or sec == "ANARCHY") else "LOW"
	out.append({
		"id": "%s_belt" % sys_name.to_lower().replace(" ", "_"),
		"name": "%s BELT // ALLOY FIELD" % label,
		"short": "ALLOY BELT",
		"kind": "belt_rock",
		"primary": "Alloys",
		"secondary": "Silicates",
		"host_body": "",
		"orbit_au": belt_au,
		"orbit_r_mult": 0.0,
		"angle_deg": rng.randf_range(0.0, 360.0),
		"radius_m": 7000.0,
		"stop_m": 1800.0,
		"risk": belt_risk,
		"hostile_chance": 0.45 if belt_risk == "MEDIUM" else 0.15,
		"seed": rng.randi(),
	})

	# 3. Mining / Frontier systems without ringed giants still get a deep Core Crystal pocket
	if not has_ring_zone and (econ == "Mining" or sec == "LOW" or sec == "ANARCHY"):
		out.append({
			"id": "%s_core_belt" % sys_name.to_lower().replace(" ", "_"),
			"name": "%s DEEP VEIN // CORE CRYSTALS" % label,
			"short": "CORE VEIN",
			"kind": "ring_core",
			"primary": "Core Crystals",
			"secondary": "Alloys",
			"host_body": "",
			"orbit_au": belt_au * 1.45,
			"orbit_r_mult": 0.0,
			"angle_deg": rng.randf_range(0.0, 360.0),
			"radius_m": 6200.0,
			"stop_m": 1600.0,
			"risk": "HIGH",
			"hostile_chance": 0.85,
			"seed": rng.randi(),
		})

	return out


## Compute the 64-bit system-frame Vec3D position of a resource zone.
static func zone_sol_pos(zone: Dictionary, solar_bodies: Array[Dictionary]) -> Vec3D:
	var ang := deg_to_rad(float(zone.get("angle_deg", 0.0)))
	var host := String(zone.get("host_body", ""))
	if host != "":
		for b: Dictionary in solar_bodies:
			if String(b.get("name", "")) == host:
				var tail_off := float(zone.get("tail_offset_m", 0.0))
				if tail_off > 0.0:
					var bp := b["pos"] as Vec3D
					var away := Vector3(bp.x, bp.y, bp.z).normalized()
					if away.length_squared() < 0.001:
						away = Vector3.FORWARD
					return bp.plus(away * tail_off)
				var r := float(b.get("r", SolarBodies.EARTH_R_M)) * float(zone.get("orbit_r_mult", 1.8))
				var local_off := Vector3(cos(ang) * r, 0.0, sin(ang) * r)
				var def: Dictionary = b.get("def", {})
				var tilt := deg_to_rad(float(def.get("tilt_deg", 0.0)))
				# Match SolarSystem._add_body: spin_node.rotation.z = deg_to_rad(tilt_deg)
				var tilted := Basis(Vector3.BACK, tilt) * local_off
				return (b["pos"] as Vec3D).plus(tilted)
	var orbit_m := float(zone.get("orbit_au", 2.5)) * SolarBodies.AU_M
	return Vec3D.new(cos(ang) * orbit_m, 0.0, -sin(ang) * orbit_m)


## Lightweight summary strings for the Galaxy Map info panel (no 3D nodes needed).
static func map_zone_summaries(system_name: String, stars: Array[Dictionary] = []) -> PackedStringArray:
	var def := StarSystems.describe(system_name, stars)
	var lines := PackedStringArray()
	if def.is_empty():
		return lines
	for z: Dictionary in zones_for_system(def):
		lines.append("• %s (%s · %s RISK)" % [
			String(z["short"]),
			String(z["primary"]).to_upper(),
			String(z["risk"]),
		])
	return lines
