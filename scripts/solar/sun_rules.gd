class_name SunRules
extends RefCounted

## Pure rules for the Sun: how close is too close, and where a jump drops you. No nodes, so the tests can check them.

enum Heat { SAFE, WARNING, BURNING }


## Distance from the Sun's centre (metres) in, the Sun's radius in, and the heat state out.
static func heat_state(dist_m: float, sun_r_m: float) -> int:
	var r := dist_m / sun_r_m
	if r < SolarBodies.BURN_R:
		return Heat.BURNING
	if r < SolarBodies.WARN_R:
		return Heat.WARNING
	return Heat.SAFE


## Damage per second to the hull. Zero outside the burn radius.
static func burn_dps(dist_m: float, sun_r_m: float) -> float:
	return SolarBodies.BURN_DPS if heat_state(dist_m, sun_r_m) == Heat.BURNING else 0.0


## 0 at WARN_R and beyond, 1 at BURN_R and inside. Drives the heat bar and warning light.
static func heat_fraction(dist_m: float, sun_r_m: float) -> float:
	var r := dist_m / sun_r_m
	return clampf((SolarBodies.WARN_R - r) / (SolarBodies.WARN_R - SolarBodies.BURN_R), 0.0, 1.0)


## Where a ship drops out of a jump: on the +X axis, ARRIVAL_SUN_RADII Sun radii from the Sun's centre,
## outside the heat warning band so the arrival is always safe.
static func jump_in_position(sun_r_m: float) -> Vector3:
	return Vector3(SolarBodies.ARRIVAL_SUN_RADII * sun_r_m, 0.0, 0.0)


static func state_name(state: int) -> String:
	match state:
		Heat.BURNING: return "BURNING"
		Heat.WARNING: return "HOT"
		_: return "SAFE"
