class_name SolarBodies
extends RefCounted

## The Sol system at one true scale (decided 2026-11-22): Earth is 60 km across, so everything is 1:212.4.
## Sizes, distances and the Sun all use it, so the sky looks the way it really does. Space is as empty as it should
## be, and supercruise speed (SolarNav) is what makes it crossable.
## Real values (radii in Earth radii, orbits in AU, periods in days, longitudes at J2000) come from NASA fact sheets.
## Textures are the Solar System Scope 2K maps in assets/textures/planets (CC BY 4.0, see ATTRIBUTION.md).

const EARTH_R_M := 30000.0
const REAL_EARTH_R_KM := 6371.0
const M_PER_REAL_KM := EARTH_R_M / REAL_EARTH_R_KM
const AU_M := 149597870.7 * M_PER_REAL_KM   # about 704,400 km
const SUN_R_M := 695700.0 * M_PER_REAL_KM   # about 3,276 km

const TEX_DIR := "res://assets/textures/planets/"

## name, orbit AU, radius (Earth radii), orbital period days, longitude at day 0, axial tilt deg, texture, kind
## kind: "rock" | "gas". Gas giants have no solid surface. A body with a "parent" orbits it at orbit_km (real km).
## The Moon wears Mercury's map until there is a Moon texture, and starts near full rather than at its J2000 place.
const BODIES := [
	{"name": "Mercury", "orbit_au": 0.387, "radius_e": 0.383, "period_d": 88.0, "lon_deg": 252.3, "tilt_deg": 0.03, "tex": "2k_mercury.jpg", "kind": "rock", "glint": Color(0.86, 0.80, 0.72)},
	{"name": "Venus", "orbit_au": 0.723, "radius_e": 0.949, "period_d": 224.7, "lon_deg": 182.0, "tilt_deg": 177.4, "tex": "2k_venus_surface.jpg", "kind": "rock", "glint": Color(1.0, 0.96, 0.82)},
	{"name": "Earth", "orbit_au": 1.0, "radius_e": 1.0, "period_d": 365.25, "lon_deg": 100.5, "tilt_deg": 23.4, "tex": "2k_earth_daymap.jpg", "kind": "rock", "glint": Color(0.55, 0.75, 1.0)},
	{"name": "Moon", "parent": "Earth", "orbit_km": 384400.0, "radius_e": 0.2727, "period_d": 27.32, "lon_deg": 145.0, "tilt_deg": 6.7, "tex": "2k_mercury.jpg", "kind": "rock", "glint": Color(0.92, 0.92, 0.95)},
	{"name": "Mars", "orbit_au": 1.524, "radius_e": 0.532, "period_d": 687.0, "lon_deg": 355.4, "tilt_deg": 25.2, "tex": "2k_mars.jpg", "kind": "rock", "glint": Color(1.0, 0.55, 0.36)},
	{"name": "Jupiter", "orbit_au": 5.203, "radius_e": 11.21, "period_d": 4332.6, "lon_deg": 34.4, "tilt_deg": 3.1, "tex": "2k_jupiter.jpg", "kind": "gas", "glint": Color(1.0, 0.88, 0.70)},
	{"name": "Saturn", "orbit_au": 9.537, "radius_e": 9.45, "period_d": 10759.0, "lon_deg": 49.9, "tilt_deg": 26.7, "tex": "2k_saturn.jpg", "kind": "gas", "rings": true, "glint": Color(0.98, 0.86, 0.62)},
	{"name": "Uranus", "orbit_au": 19.19, "radius_e": 4.01, "period_d": 30687.0, "lon_deg": 313.2, "tilt_deg": 97.8, "tex": "2k_uranus.jpg", "kind": "gas", "glint": Color(0.62, 0.92, 0.95)},
	{"name": "Neptune", "orbit_au": 30.07, "radius_e": 3.88, "period_d": 60190.0, "lon_deg": 304.9, "tilt_deg": 28.3, "tex": "2k_neptune.jpg", "kind": "gas", "glint": Color(0.45, 0.60, 1.0)},
]

## Saturn's rings, in units of Saturn's radius (C ring inner edge to A ring outer edge).
const RING_INNER_R := 1.24
const RING_OUTER_R := 2.27

## Sun effects, in units of the Sun's radius (measured from its centre).
## Inside BURN_R the hull takes damage per second. Between BURN_R and WARN_R the heat warning ramps up.
const BURN_R := 1.2
const WARN_R := 3.0
const BURN_DPS := 18.0
## Jump arrival sits this far from the Sun's centre (in Sun radii). Outside WARN_R, so you arrive cool.
const ARRIVAL_SUN_RADII := 4.0


static func sun_radius_m() -> float:
	return SUN_R_M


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
static func position(body: Dictionary, days: float) -> Vec3D:
	var a := deg_to_rad(float(body["lon_deg"])) + TAU * days / float(body["period_d"])
	var r := orbit_m(body)
	var p := Vec3D.new(cos(a) * r, 0.0, -sin(a) * r)
	if body.has("parent"):
		var c := position(find(body["parent"]), days)
		p.x += c.x
		p.z += c.z
	return p


static func find(name: String) -> Dictionary:
	for b: Dictionary in BODIES:
		if b["name"] == name:
			return b
	return {}
