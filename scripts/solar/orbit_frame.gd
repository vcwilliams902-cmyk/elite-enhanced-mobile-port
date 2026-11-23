class_name OrbitFrame
extends RefCounted

## The station's orbit around Earth, done in the station's own rotating frame (behind a flag, see SpacePlayground).
## The station and the sector stay still. Earth stays fixed in the sector, and the Sun swings around Earth once per
## orbit, because from a station that is turning with its orbit, the Sun is what appears to move.
## Coordinates: sector space, metres, Earth-centred at EARTH_SECTOR_POS. The station sits at the sector origin.

## Station measured in sector space (tests/station_extent_probe.gd): it is centred on the origin, the drum reaches
## 5.7 km out from its axis, and the hull runs about 18.4 km each way along Z.
const STATION_RADIUS_M := 5697.0
const STATION_HALF_LENGTH_M := 18400.0
## Clearance the station must keep above the Earth's surface.
const MIN_CLEARANCE_M := 2000.0
## 10 km keeps the drum bottom about 4 km clear. The old 2 km put it 3.7 km inside the surface.
const ALTITUDE_M := 10000.0
## One lap at this altitude, from real surface gravity on a 30 km radius Earth: about 535 s.
const ORBIT_PERIOD_S := 535.0
## Planets are frozen at this day count while the orbit runs, so Earth stays put. 0 = Earth at its +X reference point.
const FROZEN_DAY := 0.0


static func earth_sector_pos() -> Vector3:
	return Vector3(0.0, -(SolarBodies.EARTH_R_M + ALTITUDE_M), 0.0)


## Sun transform in sector space at orbit time `t` seconds. With the orbit off, the Sun sits where it always did.
## With the orbit on, the whole system turns rigidly about Earth, so Earth stays on the same point in the sector.
static func sun_sector_transform(enabled: bool, t: float, off_pos: Vector3) -> Transform3D:
	if not enabled:
		return Transform3D(Basis.IDENTITY, off_pos)
	var angle := -TAU * t / ORBIT_PERIOD_S
	var basis := Basis(Vector3.BACK, angle)  # rotation about the station's axis (sector Z)
	var earth_from_sun := basis * Vector3(SolarBodies.AU_M, 0.0, 0.0)
	return Transform3D(basis, earth_sector_pos() - earth_from_sun)
