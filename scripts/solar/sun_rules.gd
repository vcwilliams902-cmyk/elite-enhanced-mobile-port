class_name SunRules
extends RefCounted

## Pure rules for the Sun: how close is too close, and where a jump drops you. No nodes, so the tests can check them.

enum Heat { SAFE, WARNING, BURNING }

const SCOOP_OUTER_R := 3.6
const SCOOPABLE_CLASSES := ["O", "B", "A", "F", "G", "K", "M"]


## True when this spectral class is main-sequence KGBFOAM and can be fuel-scooped.
static func is_scoopable(spect: String) -> bool:
	var cls := spect.strip_edges().substr(0, 1).to_upper()
	if cls == "":
		cls = "G"
	return SCOOPABLE_CLASSES.has(cls)


## Fuel scooping rate in tonnes/sec at `dist_m` from a star of radius `sun_r_m`.
## Ramps smoothly from 0 at SCOOP_OUTER_R to `max_tps` at WARN_R.
static func scoop_rate_tps(dist_m: float, sun_r_m: float, max_tps: float, spect: String = "G") -> float:
	if max_tps <= 0.0 or sun_r_m <= 0.0 or not is_scoopable(spect):
		return 0.0
	var r := dist_m / sun_r_m
	if r >= SCOOP_OUTER_R:
		return 0.0
	var t := clampf((SCOOP_OUTER_R - r) / maxf(0.01, SCOOP_OUTER_R - SolarBodies.WARN_R), 0.0, 1.0)
	return max_tps * t


## Hull damage per second from star proximity, scaled by power plant heat efficiency.
static func effective_burn_dps(dist_m: float, sun_r_m: float, heat_eff: float = 1.0) -> float:
	return burn_dps(dist_m, sun_r_m) * clampf(heat_eff, 0.35, 1.2)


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
