class_name SolarBodies
extends RefCounted

## The Sol system at one true scale: Earth is 1,274.2 km across (1:10 of real life, 100 m per real km).
## Sizes, distances and the Sun all use it, so the sky looks the way it really does and planets dwarf stations.
## Space is as empty as it should be, and supercruise speed (SolarNav) is what makes it crossable.
## Real values (radii in Earth radii, orbits in AU, periods in days, longitudes at J2000) come from NASA fact sheets.
## Textures are the Solar System Scope 2K maps in assets/textures/planets (CC BY 4.0, see ATTRIBUTION.md).

const EARTH_R_M := 637100.0
const REAL_EARTH_R_KM := 6371.0
const M_PER_REAL_KM := EARTH_R_M / REAL_EARTH_R_KM
const AU_M := 149597870.7 * M_PER_REAL_KM   # about 14,959,787 km
const SUN_R_M := 695700.0 * M_PER_REAL_KM   # about 69,570 km

const TEX_DIR := "res://assets/textures/planets/"

## name, orbit AU, radius (Earth radii), orbital period days, longitude at day 0, axial tilt deg, texture, kind
## kind: "rock" | "gas" | "moon" | "dwarf" | "comet". Gas giants have no solid surface.
## A body with a "parent" orbits it at orbit_km (real km). Optional tint colors reusable 2K maps.
## Optional Keplerian elements (ecc, inc_deg, lon_node_deg, arg_peri_deg, mean_anom_deg) support
## eccentric/inclined orbits for dwarf planets and comets.
const BODIES := [
	# --- Inner System ---
	{"name": "Mercury", "orbit_au": 0.387, "radius_e": 0.383, "period_d": 88.0, "lon_deg": 252.3, "tilt_deg": 0.03, "tex": "2k_mercury.jpg", "kind": "rock", "glint": Color(0.86, 0.80, 0.72)},
	{"name": "Venus", "orbit_au": 0.723, "radius_e": 0.949, "period_d": 224.7, "lon_deg": 182.0, "tilt_deg": 177.4, "tex": "2k_venus_surface.jpg", "kind": "rock", "glint": Color(1.0, 0.96, 0.82)},
	{"name": "Earth", "orbit_au": 1.0, "radius_e": 1.0, "period_d": 365.25, "lon_deg": 100.5, "tilt_deg": 23.4, "tex": "2k_earth_daymap.jpg", "kind": "rock", "glint": Color(0.55, 0.75, 1.0)},
	{"name": "Moon", "parent": "Earth", "orbit_km": 41400.0, "radius_e": 0.2727, "period_d": 27.32, "lon_deg": 145.0, "tilt_deg": 6.7, "tex": "2k_mercury.jpg", "kind": "moon", "glint": Color(0.92, 0.92, 0.95)},
	{"name": "Mars", "orbit_au": 1.524, "radius_e": 0.532, "period_d": 687.0, "lon_deg": 355.4, "tilt_deg": 25.2, "tex": "2k_mars.jpg", "kind": "rock", "glint": Color(1.0, 0.55, 0.36)},

	# --- Main Belt Dwarf Planet ---
	{"name": "Ceres", "orbit_au": 2.767, "radius_e": 0.0742, "period_d": 1681.6, "lon_deg": 73.0, "tilt_deg": 4.0, "inc_deg": 10.6, "ecc": 0.076, "lon_node_deg": 80.3, "arg_peri_deg": 73.6, "mean_anom_deg": 95.9, "tex": "2k_mercury.jpg", "tint": Color(0.70, 0.68, 0.65), "kind": "dwarf", "glint": Color(0.78, 0.76, 0.72)},

	# --- Jovian System (Jupiter + Gossamer Rings + Galilean Moons nestled in/around the ring plane) ---
	{"name": "Jupiter", "orbit_au": 5.203, "radius_e": 11.21, "period_d": 4332.6, "lon_deg": 34.4, "tilt_deg": 3.1, "tex": "2k_jupiter.jpg", "kind": "gas", "rings": true, "ring_inner_r": 1.29, "ring_outer_r": 2.15, "ring_tint": Color(0.78, 0.66, 0.52), "ring_alpha": 0.42, "glint": Color(1.0, 0.88, 0.70)},
	{"name": "Io", "parent": "Jupiter", "orbit_km": 110700.0, "radius_e": 0.286, "period_d": 1.769, "lon_deg": 42.0, "tilt_deg": 0.05, "tex": "2k_venus_surface.jpg", "tint": Color(1.05, 0.90, 0.36), "kind": "moon", "glint": Color(1.0, 0.90, 0.42)},
	{"name": "Europa", "parent": "Jupiter", "orbit_km": 139300.0, "radius_e": 0.245, "period_d": 3.551, "lon_deg": 148.0, "tilt_deg": 0.1, "tex": "2k_mercury.jpg", "tint": Color(0.92, 0.96, 1.06), "kind": "moon", "glint": Color(0.88, 0.94, 1.0)},
	{"name": "Ganymede", "parent": "Jupiter", "orbit_km": 182100.0, "radius_e": 0.413, "period_d": 7.155, "lon_deg": 255.0, "tilt_deg": 0.2, "tex": "2k_mercury.jpg", "tint": Color(0.78, 0.75, 0.70), "kind": "moon", "glint": Color(0.82, 0.80, 0.76)},
	{"name": "Callisto", "parent": "Jupiter", "orbit_km": 242800.0, "radius_e": 0.378, "period_d": 16.689, "lon_deg": 320.0, "tilt_deg": 0.2, "tex": "2k_mercury.jpg", "tint": Color(0.56, 0.52, 0.48), "kind": "moon", "glint": Color(0.66, 0.62, 0.58)},

	# --- Saturnian System (Saturn + Rings + Major Moons inside/skimming the rings) ---
	{"name": "Saturn", "orbit_au": 9.537, "radius_e": 9.45, "period_d": 10759.0, "lon_deg": 49.9, "tilt_deg": 26.7, "tex": "2k_saturn.jpg", "kind": "gas", "rings": true, "glint": Color(0.98, 0.86, 0.62)},
	{"name": "Enceladus", "parent": "Saturn", "orbit_km": 97500.0, "radius_e": 0.0395, "period_d": 1.370, "lon_deg": 85.0, "tilt_deg": 0.0, "tex": "2k_mercury.jpg", "tint": Color(0.96, 0.99, 1.08), "kind": "moon", "glint": Color(0.90, 0.96, 1.0)},
	{"name": "Rhea", "parent": "Saturn", "orbit_km": 141500.0, "radius_e": 0.120, "period_d": 4.518, "lon_deg": 215.0, "tilt_deg": 0.3, "tex": "2k_mercury.jpg", "tint": Color(0.84, 0.85, 0.88), "kind": "moon", "glint": Color(0.84, 0.86, 0.90)},
	{"name": "Titan", "parent": "Saturn", "orbit_km": 186600.0, "radius_e": 0.404, "period_d": 15.945, "lon_deg": 330.0, "tilt_deg": 0.3, "tex": "2k_venus_atmosphere.jpg", "tint": Color(1.05, 0.76, 0.36), "kind": "moon", "glint": Color(1.0, 0.78, 0.42)},

	# --- Ice Giants & Moons ---
	{"name": "Uranus", "orbit_au": 19.19, "radius_e": 4.01, "period_d": 30687.0, "lon_deg": 313.2, "tilt_deg": 97.8, "tex": "2k_uranus.jpg", "kind": "gas", "glint": Color(0.62, 0.92, 0.95)},
	{"name": "Titania", "parent": "Uranus", "orbit_km": 53600.0, "radius_e": 0.124, "period_d": 8.706, "lon_deg": 115.0, "tilt_deg": 0.3, "tex": "2k_mercury.jpg", "tint": Color(0.78, 0.82, 0.84), "kind": "moon", "glint": Color(0.78, 0.84, 0.88)},
	{"name": "Neptune", "orbit_au": 30.07, "radius_e": 3.88, "period_d": 60190.0, "lon_deg": 304.9, "tilt_deg": 28.3, "tex": "2k_neptune.jpg", "kind": "gas", "glint": Color(0.45, 0.60, 1.0)},
	{"name": "Triton", "parent": "Neptune", "orbit_km": 48200.0, "radius_e": 0.212, "period_d": -5.877, "lon_deg": 60.0, "tilt_deg": 156.8, "tex": "2k_mercury.jpg", "tint": Color(0.88, 0.82, 0.88), "kind": "moon", "glint": Color(0.86, 0.82, 0.92)},

	# --- Kuiper Belt & Scattered Disc Dwarf Planets ---
	{"name": "Pluto", "orbit_au": 39.48, "radius_e": 0.186, "period_d": 90560.0, "lon_deg": 238.9, "tilt_deg": 122.5, "inc_deg": 17.16, "ecc": 0.2488, "lon_node_deg": 110.3, "arg_peri_deg": 113.8, "mean_anom_deg": 14.5, "tex": "2k_mars.jpg", "tint": Color(0.86, 0.78, 0.74), "kind": "dwarf", "glint": Color(0.86, 0.80, 0.76)},
	{"name": "Charon", "parent": "Pluto", "orbit_km": 7500.0, "radius_e": 0.0951, "period_d": 6.387, "lon_deg": 110.0, "tilt_deg": 0.0, "tex": "2k_mercury.jpg", "tint": Color(0.68, 0.66, 0.68), "kind": "moon", "glint": Color(0.74, 0.74, 0.78)},
	{"name": "Eris", "orbit_au": 67.78, "radius_e": 0.182, "period_d": 203830.0, "lon_deg": 35.9, "tilt_deg": 78.0, "inc_deg": 44.0, "ecc": 0.44, "lon_node_deg": 35.9, "arg_peri_deg": 151.6, "mean_anom_deg": 204.2, "tex": "2k_mercury.jpg", "tint": Color(0.92, 0.95, 1.0), "kind": "dwarf", "glint": Color(0.90, 0.94, 1.0)},

	# --- Well-Known Active Comets (eccentric, inclined orbits with anti-solar tails) ---
	{"name": "Comet Encke", "orbit_au": 2.215, "radius_m": 1200.0, "period_d": 1204.0, "lon_deg": 12.0, "tilt_deg": 12.0, "inc_deg": 11.8, "ecc": 0.848, "lon_node_deg": 334.6, "arg_peri_deg": 186.5, "mean_anom_deg": 14.0, "tex": "2k_mercury.jpg", "tint": Color(0.76, 0.88, 0.98), "kind": "comet", "tail_len_m": 65000.0, "tail_width_m": 14000.0, "tail_dust": Color(0.86, 0.92, 1.0), "tail_ion": Color(0.32, 0.82, 1.0), "glint": Color(0.62, 0.92, 1.0)},
	{"name": "Halley's Comet", "orbit_au": 17.834, "radius_m": 1800.0, "period_d": 27510.0, "lon_deg": 58.4, "tilt_deg": 22.0, "inc_deg": 18.0, "ecc": 0.967, "lon_node_deg": 58.4, "arg_peri_deg": 111.3, "mean_anom_deg": 1.05, "tex": "2k_mercury.jpg", "tint": Color(0.72, 0.86, 1.0), "kind": "comet", "tail_len_m": 115000.0, "tail_width_m": 24000.0, "tail_dust": Color(0.96, 0.94, 0.84), "tail_ion": Color(0.30, 0.72, 1.0), "glint": Color(0.72, 0.90, 1.0)},
	{"name": "Comet Hale-Bopp", "orbit_au": 186.0, "radius_m": 2600.0, "period_d": 924000.0, "lon_deg": 282.5, "tilt_deg": 35.0, "inc_deg": 89.4, "ecc": 0.995, "lon_node_deg": 282.5, "arg_peri_deg": 130.6, "mean_anom_deg": 0.07, "tex": "2k_mercury.jpg", "tint": Color(0.84, 0.92, 1.0), "kind": "comet", "tail_len_m": 165000.0, "tail_width_m": 34000.0, "tail_dust": Color(1.0, 0.94, 0.78), "tail_ion": Color(0.28, 0.68, 1.0), "glint": Color(0.85, 0.92, 1.0)},
]

## Saturn's rings, in units of Saturn's radius (C ring inner edge to A ring outer edge).
const RING_INNER_R := 1.24
const RING_OUTER_R := 2.27
## Jupiter's faint main/gossamer ring, in units of Jupiter's radius.
const JUPITER_RING_INNER_R := 1.29
const JUPITER_RING_OUTER_R := 2.15

## Sun effects, in units of the Sun's radius (measured from its centre).
## Inside BURN_R the hull takes damage per second. Between BURN_R and WARN_R the heat warning ramps up.
const BURN_R := 1.06
const WARN_R := 1.14
const BURN_DPS := 18.0
## Jump arrival sits this far from the Sun's centre (in Sun radii). Outside WARN_R, so you arrive cool with the Sun filling the view (~116 deg).
const ARRIVAL_SUN_RADII := 1.18


static func sun_radius_m() -> float:
	return SUN_R_M


static func ring_inner_r(body: Dictionary) -> float:
	return float(body.get("ring_inner_r", RING_INNER_R))


static func ring_outer_r(body: Dictionary) -> float:
	return float(body.get("ring_outer_r", RING_OUTER_R))


## Distance from what the body orbits: the Sun, or its parent planet.
static func orbit_m(body: Dictionary) -> float:
	if body.has("parent"):
		return float(body["orbit_km"]) * M_PER_REAL_KM
	return float(body["orbit_au"]) * AU_M


static func radius_m(body: Dictionary) -> float:
	if body.has("radius_m"):
		return float(body["radius_m"])
	return float(body["radius_e"]) * EARTH_R_M


## Where a body is at `days` after J2000, from the Sun. +Y is ecliptic north.
## Pass `all_bodies` when evaluating moons in a non-Sol star system.
static func position(body: Dictionary, days: float, all_bodies: Array = BODIES) -> Vec3D:
	var r := orbit_m(body)
	var period := float(body["period_d"])
	var ecc := float(body.get("ecc", 0.0))
	var inc := deg_to_rad(float(body.get("inc_deg", 0.0)))
	var p: Vec3D
	if ecc > 0.0001 or absf(inc) > 0.0001:
		var m0 := deg_to_rad(float(body.get("mean_anom_deg", body.get("lon_deg", 0.0))))
		var m := fposmod(m0 + TAU * days / period, TAU)
		var e_anom := _solve_kepler(m, ecc)
		var x_orb := r * (cos(e_anom) - ecc)
		var z_orb := -r * sqrt(maxf(0.0, 1.0 - ecc * ecc)) * sin(e_anom)
		# Argument of periapsis (in orbital plane), inclination (about X), longitude of ascending node (about Y).
		var arg_p := deg_to_rad(float(body.get("arg_peri_deg", 0.0)))
		var node := deg_to_rad(float(body.get("lon_node_deg", 0.0)))
		var ca := cos(arg_p)
		var sa := sin(arg_p)
		var x1 := x_orb * ca - z_orb * sa
		var z1 := x_orb * sa + z_orb * ca
		var ci := cos(inc)
		var si := sin(inc)
		var y2 := -z1 * si
		var z2 := z1 * ci
		var cn := cos(node)
		var sn := sin(node)
		p = Vec3D.new(x1 * cn - z2 * sn, y2, x1 * sn + z2 * cn)
	else:
		var a := deg_to_rad(float(body["lon_deg"])) + TAU * days / period
		p = Vec3D.new(cos(a) * r, 0.0, -sin(a) * r)
	if body.has("parent"):
		var parent_def := find_in(String(body["parent"]), all_bodies)
		if not parent_def.is_empty():
			# Match SolarSystem._add_body: spin_node.rotation.z = deg_to_rad(tilt_deg)
			var tilt := deg_to_rad(float(parent_def.get("tilt_deg", 0.0)))
			var tilted := Basis(Vector3.BACK, tilt) * Vector3(p.x, p.y, p.z)
			var c := position(parent_def, days, all_bodies)
			p = c.plus(tilted)
	return p


static func _solve_kepler(m: float, ecc: float) -> float:
	var e := m if ecc < 0.8 else (PI if m > PI else 0.35)
	for _i in 8:
		var f := e - ecc * sin(e) - m
		var fp := 1.0 - ecc * cos(e)
		if absf(fp) < 1e-8:
			break
		var step := f / fp
		e -= step
		if absf(step) < 1e-9:
			break
	return e


static func find(name: String) -> Dictionary:
	return find_in(name, BODIES)


static func find_in(name: String, all_bodies: Array) -> Dictionary:
	for b: Dictionary in all_bodies:
		if String(b.get("name", "")) == name:
			return b
	return {}
