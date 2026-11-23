class_name SolarBodies
extends RefCounted

## The base Sol system, compressed for gameplay (decided 2026-11-22, revised for spacing).
## - Orbits: 1 AU = AU_M metres in-engine. Planet spacing has to stay far bigger than planet size,
##   or the spheres overlap (at 60 km/AU, Venus and a 60 km Earth would collide).
## - Sizes: Earth is 60 km across. Every other body keeps its real size ratio to Earth.
## - The Sun is about a third of Earth's diameter, so it reads as a star, not a lamp.
## Real values (radii in Earth radii, orbits in AU, periods in days) come from NASA planetary fact sheets.
## Textures are the Solar System Scope 2K maps in assets/textures/planets (CC BY 4.0, see ATTRIBUTION.md).

const AU_M := 600000.0
const EARTH_R_M := 30000.0
const SUN_R_M := 10000.0

const TEX_DIR := "res://assets/textures/planets/"

## name, orbit AU, radius (Earth radii), orbital period days, axial tilt deg, texture, kind
## kind: "rock" | "gas" | "star". Gas giants have no solid surface and spin fast.
const BODIES := [
	{"name": "Mercury", "orbit_au": 0.387, "radius_e": 0.383, "period_d": 88.0, "tilt_deg": 0.03, "tex": "2k_mercury.jpg", "kind": "rock"},
	{"name": "Venus", "orbit_au": 0.723, "radius_e": 0.949, "period_d": 224.7, "tilt_deg": 177.4, "tex": "2k_venus_surface.jpg", "kind": "rock"},
	{"name": "Earth", "orbit_au": 1.0, "radius_e": 1.0, "period_d": 365.25, "tilt_deg": 23.4, "tex": "2k_earth_daymap.jpg", "kind": "rock"},
	{"name": "Mars", "orbit_au": 1.524, "radius_e": 0.532, "period_d": 687.0, "tilt_deg": 25.2, "tex": "2k_mars.jpg", "kind": "rock"},
	{"name": "Jupiter", "orbit_au": 5.203, "radius_e": 11.21, "period_d": 4332.6, "tilt_deg": 3.1, "tex": "2k_jupiter.jpg", "kind": "gas"},
	{"name": "Saturn", "orbit_au": 9.537, "radius_e": 9.45, "period_d": 10759.0, "tilt_deg": 26.7, "tex": "2k_saturn.jpg", "kind": "gas", "rings": true},
	{"name": "Uranus", "orbit_au": 19.19, "radius_e": 4.01, "period_d": 30687.0, "tilt_deg": 97.8, "tex": "2k_uranus.jpg", "kind": "gas"},
	{"name": "Neptune", "orbit_au": 30.07, "radius_e": 3.88, "period_d": 60190.0, "tilt_deg": 28.3, "tex": "2k_neptune.jpg", "kind": "gas"},
]

## Saturn's rings, in units of Saturn's radius (C ring inner edge to A ring outer edge).
const RING_INNER_R := 1.24
const RING_OUTER_R := 2.27

## Sun effects, in units of the Sun's radius (measured from the photosphere).
## Inside BURN_R the hull takes damage per second. Between BURN_R and WARN_R the heat warning ramps up.
const BURN_R := 1.2
const WARN_R := 3.0
const BURN_DPS := 18.0
## Jump arrival sits this far from the Sun's centre (in Sun radii). Outside WARN_R, so you arrive cool.
const ARRIVAL_SUN_RADII := 4.0


static func sun_radius_m() -> float:
	return SUN_R_M


static func orbit_m(body: Dictionary) -> float:
	return float(body["orbit_au"]) * AU_M


static func radius_m(body: Dictionary) -> float:
	return float(body["radius_e"]) * EARTH_R_M


static func find(name: String) -> Dictionary:
	for b: Dictionary in BODIES:
		if b["name"] == name:
			return b
	return {}
