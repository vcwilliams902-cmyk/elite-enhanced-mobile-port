class_name TownGround
extends RefCounted
## The gentle surface a terraced town is laid out on: a plane with a little curve, fitted to the land under it.
## Street corners stand on it, and each block is level at the mean of its four corners.

const MAX_GRADE := 0.085
const MIN_OVER_SEA_M := 7.0

var half_s := 1.0
var half_z := 1.0
var mean := 0.0
var _c := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0])  # x, y, xy, x squared, y squared
var _mxx := 0.0
var _myy := 0.0


## Fit to the vertices within cells_s and cells_z of vertex (ci, cj).
static func fit(hm: StationHeightmap, ci: int, cj: int, cells_s: int, cells_z: int) -> TownGround:
	var g := TownGround.new()
	g.half_s = float(cells_s) * TAU / float(StationHeightmap.U_SEGS) * hm.radius_m
	g.half_z = float(cells_z) * (hm.z_at(1) - hm.z_at(0))
	var n := float((2 * cells_s + 1) * (2 * cells_z + 1))
	for a in range(-cells_s, cells_s + 1):
		g._mxx += pow(float(a) / float(cells_s), 2.0) * float(2 * cells_z + 1) / n
	for b in range(-cells_z, cells_z + 1):
		g._myy += pow(float(b) / float(cells_z), 2.0) * float(2 * cells_s + 1) / n
	# On a symmetric grid these terms do not affect each other, so each is fitted on its own.
	var top := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0])
	var under := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0])
	for a in range(-cells_s, cells_s + 1):
		for b in range(-cells_z, cells_z + 1):
			var h := hm.vertex_height(ci + a, cj + b)
			g.mean += h / n
			var terms := g._terms(float(a) / float(cells_s), float(b) / float(cells_z))
			for k in 5:
				top[k] += h * terms[k]
				under[k] += terms[k] * terms[k]
	for k in 5:
		g._c[k] = top[k] / under[k]
	var steepest := 0.0
	var lowest := INF
	for a in range(-4, 5):
		for b in range(-4, 5):
			steepest = maxf(steepest, g.grade(float(a) / 4.0 * g.half_s, float(b) / 4.0 * g.half_z))
	if steepest > MAX_GRADE:
		for k in 5:
			g._c[k] *= MAX_GRADE / steepest
	for a in range(-4, 5):
		for b in range(-4, 5):
			lowest = minf(lowest, g.height(float(a) / 4.0 * g.half_s, float(b) / 4.0 * g.half_z))
	g.mean += maxf(0.0, StationHeightmap.SEA_M + MIN_OVER_SEA_M - lowest)
	return g


func _terms(x: float, y: float) -> PackedFloat32Array:
	return PackedFloat32Array([x, y, x * y, x * x - _mxx, y * y - _myy])


## Metres spinward and along the axis from the town centre. Outside the town it holds the height of the edge.
func height(ds: float, dz: float) -> float:
	var terms := _terms(clampf(ds / half_s, -1.0, 1.0), clampf(dz / half_z, -1.0, 1.0))
	var h := mean
	for k in 5:
		h += _c[k] * terms[k]
	return h


func grade(ds: float, dz: float) -> float:
	var x := clampf(ds / half_s, -1.0, 1.0)
	var y := clampf(dz / half_z, -1.0, 1.0)
	var gx := (_c[0] + _c[2] * y + 2.0 * _c[3] * x) / half_s
	var gy := (_c[1] + _c[2] * x + 2.0 * _c[4] * y) / half_z
	return sqrt(gx * gx + gy * gy)
