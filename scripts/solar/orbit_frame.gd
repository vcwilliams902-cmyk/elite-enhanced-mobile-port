class_name OrbitFrame
extends RefCounted

## The station's orbit around Earth, and the frames the flight scene lives in.
## - Sol frame: the Sun at the origin, axes fixed on the stars. 64-bit positions (Vec3D).
## - Sector frame: the station at the origin, turning once per orbit, so Earth stays below the station.
## - World: the ship at the origin. Near the station the world turns with the sector, so the station, Earth and the
##   ship hold still together and the Sun and stars go round. Away from it the world stops turning (frame_lock), so
##   other planets hold still and the station is seen going round Earth.
## The orbit axis is the station's axis, sector Z. Angles are about +Z.

## Station measured in sector space (tests/station_extent_probe.gd): it is centred on the origin, the drum reaches
## 5.7 km out from its axis, and the hull runs about 18.4 km each way along Z.
const STATION_RADIUS_M := 5697.0
const STATION_HALF_LENGTH_M := 18400.0
## Clearance the station must keep above the Earth's surface.
const MIN_CLEARANCE_M := 30000.0
## 160 km above a 1,274 km-diameter Earth puts the station in dramatic Low Earth Orbit (~106 degrees wide, filling the view).
const ALTITUDE_M := 160000.0
## One lap at this altitude, from real surface gravity on a 637.1 km radius Earth: about 37 minutes.
const ORBIT_PERIOD_S := 2241.0
const OMEGA := TAU / ORBIT_PERIOD_S
## Planets are frozen at this many days after J2000, so Earth stays put while the station goes round it.
const FROZEN_DAY := 0.0
## Where the Sun is in the sector at orbit time 0. It stays 62 degrees off the orbit plane, so the fore end of the
## station is always lit, Earth (53 degrees from middle to edge) never hides the Sun from it, and Earth shows a dramatic terminator.
const SUN_DIR_0 := Vector3(-0.25053, 0.39704, 0.88295)

## The ship rides with the station inside the first distance, and not at all outside the second.
const LOCK_FULL_M := 40000.0
const LOCK_NONE_M := 75000.0
## Past this distance from the station the ship's place is kept in the Sol frame. Beyond LOCK_NONE_M.
const FAR_M := 80000.0
const NEAR_M := 78000.0


static func earth_sector_pos() -> Vector3:
	return Vector3(0.0, -(SolarBodies.EARTH_R_M + ALTITUDE_M), 0.0)


static func earth_sol_pos() -> Vec3D:
	return SolarBodies.position(SolarBodies.find("Earth"), FROZEN_DAY)


## Sol axes to the axes the sector has at orbit time 0 (fixed on the stars).
static func sol_to_inertial() -> Basis:
	var e := earth_sol_pos()
	var to_sun := Vector3(-e.x, -e.y, -e.z).normalized()
	var from := _frame(to_sun, Vector3.UP)
	var to := _frame(SUN_DIR_0.normalized(), Vector3.UP)
	return to * from.transposed()


## Sol axes to sector axes at orbit time `t`.
static func sol_to_sector(t: float) -> Basis:
	return Basis(Vector3.BACK, -OMEGA * t) * sol_to_inertial()


## How far the world turns with the sector: 1 near the station, 0 away from it.
static func frame_lock(station_dist: float) -> float:
	return 1.0 - smoothstep(LOCK_FULL_M, LOCK_NONE_M, station_dist)


static func _frame(x: Vector3, up: Vector3) -> Basis:
	var z := x.cross(up).normalized()
	return Basis(x, z.cross(x).normalized(), z)
