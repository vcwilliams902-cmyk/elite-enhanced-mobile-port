class_name SolarNav
extends RefCounted

## Pure rules for getting about the system: how fast supercruise may go, how long a trip takes, and how to fly round
## what is in the way. No nodes, so the tests can check them.
## Supercruise speed is a share of the distance to the nearest surface, so the ship is slow near things and races
## between them, and any trip takes a minute or two.

const CRUISE_RATE := 0.25       # per second, share of the distance
const SURFACE_SPEED := 500.0    # m/s allowed at a planet's surface
const ARRIVE_M := 3000.0        # the cruise autopilot counts as there when this close to its stopping distance
const MIN_ALTITUDE_M := 1000.0  # ships are held this far off a planet
const SPOOL_S := 2.0


## Speed allowed this far from the nearest planet's surface.
static func body_cap(gap_m: float) -> float:
	return SURFACE_SPEED + CRUISE_RATE * maxf(0.0, gap_m)


## Speed allowed this far from the station's hull. Below 4.2 km it is the old docking-traffic limit.
static func station_cap(clearance_m: float) -> float:
	var near := lerpf(420.0, 8000.0, clampf((clearance_m - 600.0) / 3600.0, 0.0, 1.0))
	return near + CRUISE_RATE * maxf(0.0, clearance_m - 4200.0)


## Where the cruise autopilot stops, from a body's centre.
## Uses a sub-linear log-radius curve so bigger worlds genuinely fill more of the sky on arrival:
## comets ~24 deg, small moons ~30-35 deg, major moons ~43-47 deg, rocky worlds ~55-65 deg,
## ice giants ~95 deg, and Jupiter / Saturn / the Sun ~115-116 deg (filling the whole viewport).
static func stop_distance(radius_m: float, is_sun: bool, _has_rings: bool = false) -> float:
	if is_sun:
		return radius_m * SolarBodies.ARRIVAL_SUN_RADII
	if radius_m < 12000.0:
		return maxf(radius_m * 4.5, 6000.0)
	var t := clampf((log(radius_m) - log(25000.0)) / (log(7000000.0) - log(25000.0)), 0.0, 1.0)
	var mult := 1.18 + 2.62 * pow(1.0 - t, 1.6)
	return maxf(radius_m * mult, radius_m + 20000.0)


## Rough supercruise time to go `remaining_m`, starting `gap_m` from the nearest surface.
static func eta_s(remaining_m: float, gap_m: float) -> float:
	if remaining_m <= ARRIVE_M:
		return 0.0
	var half := remaining_m * 0.5
	var start := SURFACE_SPEED / CRUISE_RATE + maxf(0.0, gap_m)
	var out := log((start + half) / start) / CRUISE_RATE
	var back := log(maxf(1.0, half / ARRIVE_M)) / CRUISE_RATE
	return SPOOL_S + out + back


## Direction to fly from the origin to reach `target`, going round obstacles ({"pos": Vector3, "r": metres}): the
## smallest turn off the straight path that is clear of all of them. Obstacles that hold the target are not avoided.
static func steer(target: Vector3, obstacles: Array[Dictionary]) -> Vector3:
	var dist := target.length()
	if dist < 1.0:
		return Vector3.FORWARD
	var dir := target / dist
	var solid: Array[Dictionary] = []
	for o: Dictionary in obstacles:
		if target.distance_to(o["pos"]) > float(o["r"]):
			solid.append(o)
	if _is_clear(dir, dist, solid):
		return dir
	var side := _any_perp(dir)
	for i in range(1, 37):
		var tilted := dir.rotated(side, deg_to_rad(4.0 * i))
		for k in 16:
			var out := tilted.rotated(dir, TAU * k / 16.0)
			if _is_clear(out, dist, solid):
				return out
	# Boxed in: straight up from the nearest thing
	var up := dir
	var nearest := INF
	for o: Dictionary in solid:
		var gap := (o["pos"] as Vector3).length() - float(o["r"])
		if gap < nearest:
			nearest = gap
			up = -(o["pos"] as Vector3).normalized()
	return up


## No obstacle is in this direction before `dist`. Inside an obstacle's margin, only directions out of it are clear.
static func _is_clear(dir: Vector3, dist: float, obstacles: Array[Dictionary]) -> bool:
	for o: Dictionary in obstacles:
		var c: Vector3 = o["pos"]
		var r: float = o["r"]
		var d := c.length()
		var along := c.dot(dir)
		if d <= r:
			if along > -0.1 * d:
				return false
		elif along > 0.0 and d - r < dist and (dir * along - c).length() < r:
			return false
	return true


## 0 in full sunlight, 1 with the Sun hidden. Both as seen from the origin, with a soft edge.
static func eclipse(sun_dir: Vector3, body_pos: Vector3, body_r: float) -> float:
	var d := body_pos.length()
	if d <= body_r:
		return 1.0
	var half := asin(body_r / d)
	var sep := acos(clampf(sun_dir.dot(body_pos / d), -1.0, 1.0))
	var soft := minf(half, deg_to_rad(2.0))
	return 1.0 - smoothstep(half - soft, half + soft * 0.5, sep)


static func _any_perp(v: Vector3) -> Vector3:
	return v.cross(Vector3.UP if absf(v.y) < 0.9 else Vector3.RIGHT).normalized()
