class_name StationSites
extends RefCounted
## Chooses where the towns of a station go. Promenade Bay is always at Pad 0, because the hub, the rail line and the
## flight home are there. Every other town looks for land that suits its name.
##
## The first town in the list is always Promenade Bay.

const DRY_M := 190.0            # no water this close to a town, so its skirt never pushes the shore back
const SPACING_M := 3400.0       # between town centres
const END_M := 1900.0           # kept clear at both ends of the drum
const SHELF_M := 420.0          # land this far round a chosen town eases toward its height
const SEA_KM2 := 5.0            # smaller pieces of sea do not make a harbour
const MAX_RELIEF_M := 45.0
const ROAD_M := 70.0            # kept clear of the two expressways
const RING_ROAD_Z := 1800.0     # NagaiCity._build_viaducts
const AXIAL_ROAD_DU := 0.19
const PAD_OVER_SEA_M := 12.0

## What a town measures about a place:
##   elev    metres of its ground above the sea
##   relief  how uneven the ground is, metres (standard deviation)
##   slope   mean slope, degrees
##   shore   share of open sea in the band just outside it, up to 650 m away
##   sea     share of sea in the country up to 2 km around it
##   rise    metres it stands above the country up to 2.8 km around it
## cells_s and cells_z are half sizes in terrain cells (87 m spinward, 132 m along the axis), so a town ends on grid
## lines. "need" are limits [lowest, highest]. "like" are [best value, how far off counts as one point against].
const TOWNS := [
	{  # a port on open water
		"name": "Nagai Harbor", "cells_s": 6, "cells_z": 4, "is_downtown": true, "palette_idx": 2,
		"need": {"elev": [12.0, 60.0], "relief": [0.0, 18.0], "shore": [0.06, 0.6]},
		"like": {"elev": [25.0, 20.0], "relief": [0.0, 8.0], "shore": [0.30, 0.15], "sea": [0.50, 0.20]},
	},
	{  # a small bay with land around it
		"name": "Torrey Bay", "cells_s": 5, "cells_z": 3, "is_downtown": true, "palette_idx": 0,
		"need": {"elev": [12.0, 70.0], "relief": [0.0, 20.0], "shore": [0.08, 0.6]},
		"like": {"elev": [38.0, 25.0], "relief": [0.0, 12.0], "shore": [0.25, 0.12], "sea": [0.16, 0.10]},
	},
	{  # a hillside above the sea
		"name": "Pacifica Terrace", "cells_s": 5, "cells_z": 4, "is_downtown": false, "palette_idx": 1,
		"need": {"elev": [30.0, 130.0], "relief": [5.0, 34.0], "slope": [1.5, 7.5], "sea": [0.15, 0.6]},
		"like": {"elev": [60.0, 25.0], "slope": [4.2, 1.2], "sea": [0.35, 0.15], "rise": [25.0, 20.0]},
	},
	{  # high, level ground
		"name": "Miramar Heights", "cells_s": 6, "cells_z": 4, "is_downtown": false, "palette_idx": 3,
		"need": {"elev": [85.0, 320.0], "relief": [0.0, 26.0], "rise": [10.0, 400.0]},
		"like": {"elev": [170.0, 60.0], "relief": [0.0, 12.0], "rise": [60.0, 30.0]},
	},
]


## Put every town on the land. Returns the towns in the form NagaiCity builds from, and leaves hm shaped for them.
static func settle(hm: StationHeightmap, prom_u: float, prom_z: float, scale_factor: float) -> Array[Dictionary]:
	var towns: Array[Dictionary] = [_promenade_bay(prom_u, prom_z)]
	hm.apply_sites(towns, scale_factor)  # the others must see its bay
	var finder := Finder.new(hm)
	for town: Dictionary in TOWNS:
		var place := finder.best_place(town, towns, prom_u, scale_factor)
		if place.is_empty():
			push_warning("StationSites: no room for %s on seed %d" % [town["name"], hm.seed_value])
			continue
		var ground := TownGround.fit(hm, place["i"], place["j"], town["cells_s"], town["cells_z"])
		towns.append({
			"name": town["name"],
			"u": place["u"],
			"z": float(place["z"]) / scale_factor,
			"u_half": ground.half_s / hm.radius_m,
			"z_half": ground.half_z / scale_factor,
			"pad_h": ground.mean / scale_factor,
			"ground": ground,
			"shelf_m": SHELF_M,
			"is_downtown": town["is_downtown"],
			"palette_idx": town["palette_idx"],
			"suits": place["suits"],
			"measures": place["measures"],
		})
	hm.apply_sites(towns, scale_factor)
	hm.carve_water(finder.maps)
	return towns


static func _promenade_bay(prom_u: float, prom_z: float) -> Dictionary:
	return {
		"name": "Promenade Bay",
		"u": prom_u,
		"z": prom_z,
		"u_half": 0.145,   # ~516 m half-width (~1032 m wide)
		"z_half": 5.2,     # ~520 m half-length (~1040 m long)
		"pad_h": 1.60,
		"shelf_m": 1500.0,
		"raise_seabed": true,   # Pad 0 cannot move, so the land comes to it
		"bay": Rect2(-2500.0, -2400.0, 2000.0, 5200.0),  # open water: metres from the centre, x spinward, y along the axis
		"is_downtown": true,
		"palette_idx": 0,
		"suits": true,
	}


## Adds up any box of heightmap vertices in one step, across the seam too.
class BoxSums:
	const U := StationHeightmap.U_SEGS
	const ROWS := StationHeightmap.Z_SEGS + 1
	var _sums := PackedFloat64Array()

	func _init(values: PackedFloat32Array) -> void:
		_sums.resize((U + 1) * (ROWS + 1))
		for j in ROWS:
			var run := 0.0
			for i in U:
				run += values[j * U + i]
				_sums[(j + 1) * (U + 1) + i + 1] = _sums[j * (U + 1) + i + 1] + run

	## Total of rows j0..j1 and columns i0..i0 + width - 1, width at most one turn.
	func total(i0: int, width: int, j0: int, j1: int) -> float:
		var a := posmod(i0, U)
		var b := a + width
		if b <= U:
			return _part(a, b, j0, j1)
		return _part(a, U, j0, j1) + _part(0, b - U, j0, j1)

	func _part(a: int, b: int, j0: int, j1: int) -> float:
		var lo := j0 * (U + 1)
		var hi := (j1 + 1) * (U + 1)
		return _sums[hi + b] - _sums[hi + a] - _sums[lo + b] + _sums[lo + a]


class Finder:
	const U := StationHeightmap.U_SEGS
	const ROWS := StationHeightmap.Z_SEGS + 1
	const SEA := StationHeightmap.SEA_M
	var maps: StationLandMaps
	var _hm: StationHeightmap
	var _height: BoxSums
	var _height_sq: BoxSums
	var _surface: BoxSums   # ground, or sea level over the sea
	var _slope: BoxSums
	var _wet: BoxSums
	var _sea: BoxSums
	var _cell_s := 0.0
	var _cell_z := 0.0

	func _init(hm: StationHeightmap) -> void:
		_hm = hm
		_cell_s = TAU * (hm.radius_m - SEA) / float(U)
		_cell_z = hm.z_at(1) - hm.z_at(0)
		maps = StationLandMaps.build(hm, hm.heights)
		var n := maps.heights.size()
		var squares := PackedFloat32Array()
		var surface := PackedFloat32Array()
		var wet := PackedFloat32Array()
		var sea := PackedFloat32Array()
		for arr: PackedFloat32Array in [squares, surface, wet, sea]:
			arr.resize(n)
		for idx in n:
			var over := maps.elevation(idx)
			squares[idx] = over * over
			surface[idx] = maxf(0.0, over)
			wet[idx] = 1.0 if maps.is_sea(idx) or maps.is_lake(idx) or maps.is_river(idx) else 0.0
			sea[idx] = 1.0 if maps.is_sea(idx) and maps.body_km2[idx] >= SEA_KM2 else 0.0
		_height = BoxSums.new(maps.heights)
		_height_sq = BoxSums.new(squares)
		_surface = BoxSums.new(surface)
		_slope = BoxSums.new(maps.slope_deg)
		_wet = BoxSums.new(wet)
		_sea = BoxSums.new(sea)

	## The spot this town likes best. If nowhere meets its needs, the best of the land that is at least dry and level
	## enough, marked as not suiting it.
	func best_place(town: Dictionary, taken: Array[Dictionary], prom_u: float, scale_factor: float) -> Dictionary:
		var half_s := float(town["cells_s"]) * TAU / float(U) * _hm.radius_m
		var half_z := float(town["cells_z"]) * _cell_z
		var best := {}
		var best_score := -INF
		for j in range(ROWS):
			var z := _hm.z_at(j)
			if z - half_z < _hm.z0_m + END_M or z + half_z > _hm.z1_m - END_M:
				continue
			if absf(z - RING_ROAD_Z) < half_z + ROAD_M:
				continue
			for i in range(0, U, 2):
				if _sum(_wet, i, j, half_s + DRY_M, half_z + DRY_M) > 0.0:
					continue
				var u := _hm.u_at(i)
				if absf(wrapf(u - prom_u - AXIAL_ROAD_DU, -PI, PI)) * _hm.radius_m < half_s + ROAD_M:
					continue
				if _crowded(u, z, taken, scale_factor):
					continue
				var m := _measure(i, j, half_s, half_z)
				if m["relief"] > MAX_RELIEF_M or m["elev"] < PAD_OVER_SEA_M:
					continue
				var suits := true
				var need: Dictionary = town["need"]
				for key: String in need:
					suits = suits and m[key] >= need[key][0] and m[key] <= need[key][1]
				var score := 0.0 if suits else -1000.0
				var like: Dictionary = town["like"]
				for key: String in like:
					var off: float = (m[key] - like[key][0]) / like[key][1]
					score -= off * off
				if score > best_score:
					best_score = score
					best = {"i": i, "j": j, "u": u, "z": z, "suits": suits, "measures": m}
		return best

	func _crowded(u: float, z: float, taken: Array[Dictionary], scale_factor: float) -> bool:
		for t in taken:
			var ds := wrapf(u - float(t["u"]), -PI, PI) * _hm.radius_m
			if Vector2(ds, z - float(t["z"]) * scale_factor).length() < SPACING_M:
				return true
		return false

	func _measure(i: int, j: int, half_s: float, half_z: float) -> Dictionary:
		var count := _count(j, half_s, half_z)
		var elev := _sum(_height, i, j, half_s, half_z) / count - SEA
		var variance := _sum(_height_sq, i, j, half_s, half_z) / count - elev * elev
		var inner := _count(j, half_s + DRY_M, half_z + DRY_M)
		var band := _count(j, half_s + 650.0, half_z + 650.0) - inner
		var around := _count(j, half_s + 2000.0, half_z + 2000.0)
		var country := _count(j, half_s + 2800.0, half_z + 2800.0)
		return {
			"elev": elev,
			"relief": sqrt(maxf(0.0, variance)),
			"slope": _sum(_slope, i, j, half_s, half_z) / count,
			"shore": _sum(_sea, i, j, half_s + 650.0, half_z + 650.0) / band,  # none of it is inside the dry part
			"sea": _sum(_sea, i, j, half_s + 2000.0, half_z + 2000.0) / around,
			"rise": elev - _sum(_surface, i, j, half_s + 2800.0, half_z + 2800.0) / country,
		}

	func _half_cells(half_s: float, half_z: float) -> Vector2i:
		return Vector2i(ceili(half_s / _cell_s), ceili(half_z / _cell_z))

	func _sum(table: BoxSums, i: int, j: int, half_s: float, half_z: float) -> float:
		var c := _half_cells(half_s, half_z)
		return table.total(i - c.x, 2 * c.x + 1, maxi(0, j - c.y), mini(ROWS - 1, j + c.y))

	func _count(j: int, half_s: float, half_z: float) -> float:
		var c := _half_cells(half_s, half_z)
		return float((2 * c.x + 1) * (mini(ROWS - 1, j + c.y) - maxi(0, j - c.y) + 1))
