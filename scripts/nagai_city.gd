extends RefCounted
## Procedural Hiroshi Nagai city, road, viaduct, pool, and palm generator
## mapped onto the inner surface of an O'Neill cylinder.

const NagaiTerrain := preload("res://scripts/nagai_terrain.gd")

const ASPHALT := Color(0.26, 0.29, 0.36)
const SIDEWALK := Color(0.84, 0.77, 0.68)
const KERB := Color(0.90, 0.87, 0.80)
const VIADUCT_DECK := Color(0.76, 0.73, 0.67)
const VIADUCT_PIER := Color(0.66, 0.63, 0.58)
const POOL_WATER := Color(0.10, 0.66, 0.82)
const POOL_COPING := Color(0.94, 0.90, 0.82)

const NAGAI_WHITE := Color(0.94, 0.90, 0.82)
const NAGAI_PASTELS := [
	Color(0.88, 0.81, 0.70), # warm sandstone
	Color(0.84, 0.56, 0.40), # terracotta / ochre
	Color(0.80, 0.77, 0.71), # brushed beige-grey
	Color(0.91, 0.78, 0.52), # muted gold-cream
]
const CIVIC_ACCENTS := [
	Color(0.84, 0.66, 0.24), # Starfleet muted gold
	Color(0.86, 0.40, 0.16), # burnt orange
	Color(0.16, 0.36, 0.74), # cobalt blue
	Color(0.76, 0.20, 0.22), # civic crimson
]
const HVAC_SLATE := Color(0.24, 0.28, 0.36)
const HVAC_DARK := Color(0.16, 0.20, 0.28)
const LINE_NEON := {
	"arterial": Color(1.0, 0.40, 0.70),
	"collector": Color(0.80, 0.55, 1.0),
	"local": Color(0.40, 0.90, 1.0),
}

const BLOCK_M := 128.0
const STOREY_M := 3.5
const RAIL_LOT_CLEAR_M := 4.4   # half the 6.8 m rail deck plus a metre
const RAIL_PALM_CLEAR_M := 8.9  # half deck plus a large palm's fronds


## What a block of a terraced town is for. Promenade Bay is all MIXED.
enum Zone { MIXED, HILL, SHORE, PARK }

const HILL_GRADE := 0.045
const PARK_SHARE := 0.07

## Building boxes (u0, u1, z0, z1, top height) recorded during build, for ships flying over the city.
static var flight_boxes: Array[PackedFloat32Array] = []
const FLIGHT_BOX_MIN_M := 6.0


static func _record_flight_box(u0: float, u1: float, z0_m: float, z1_m: float, h0_m: float, h1_m: float) -> void:
	if h1_m - h0_m >= FLIGHT_BOX_MIN_M:
		flight_boxes.append(PackedFloat32Array([u0, u1, minf(z0_m, z1_m), maxf(z0_m, z1_m), h1_m]))


static func _map_cyl_m(radius_m: float, u: float, z_m: float, h_m: float) -> Vector3:
	var r := radius_m - h_m
	return Vector3(r * cos(u), r * sin(u), z_m)


static func _push_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(c)


static func _push_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_push_tri(st, a, b, c, col)
	_push_tri(st, a, c, d, col)


static func _push_bldg_tri(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2,
	uv2: Vector2, col: Color
) -> void:
	var n := (c - a).cross(b - a).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.set_uv(uva)
	st.set_uv2(uv2)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(col)
	st.set_uv(uvb)
	st.set_uv2(uv2)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(col)
	st.set_uv(uvc)
	st.set_uv2(uv2)
	st.add_vertex(c)


static func _push_bldg_quad(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2, uvd: Vector2,
	uv2: Vector2, col: Color
) -> void:
	_push_bldg_tri(st, a, b, c, uva, uvb, uvc, uv2, col)
	_push_bldg_tri(st, a, c, d, uva, uvc, uvd, uv2, col)


static func _add_bldg_box(
	st: SurfaceTool,
	radius_m: float,
	u0: float, u1: float,
	z0_m: float, z1_m: float,
	h0_m: float, h1_m: float,
	kind: float,
	bldg_id: float,
	wall_col_srgb: Color,
	roof_col_srgb: Color
) -> void:
	_record_flight_box(u0, u1, z0_m, z1_m, h0_m, h1_m)
	var b0 := _map_cyl_m(radius_m, u0, z0_m, h0_m)
	var b1 := _map_cyl_m(radius_m, u1, z0_m, h0_m)
	var b2 := _map_cyl_m(radius_m, u1, z1_m, h0_m)
	var b3 := _map_cyl_m(radius_m, u0, z1_m, h0_m)

	var t0 := _map_cyl_m(radius_m, u0, z0_m, h1_m)
	var t1 := _map_cyl_m(radius_m, u1, z0_m, h1_m)
	var t2 := _map_cyl_m(radius_m, u1, z1_m, h1_m)
	var t3 := _map_cyl_m(radius_m, u0, z1_m, h1_m)

	var h_m := maxf(0.1, h1_m - h0_m)
	var w_u := absf(u1 - u0) * (radius_m - h0_m)
	var w_z := absf(z1_m - z0_m)

	var col_w := Color(wall_col_srgb.r, wall_col_srgb.g, wall_col_srgb.b, bldg_id)
	var col_r := Color(roof_col_srgb.r, roof_col_srgb.g, roof_col_srgb.b, bldg_id)
	var uv2 := Vector2(kind, h_m)
	var roof_uv := Vector2(0.0, -1.0)

	# 4 walls with metre-scale UV (x along wall, y up from pad)
	_push_bldg_quad(st, b0, b1, t1, t0, Vector2(0, 0), Vector2(w_u, 0), Vector2(w_u, h_m), Vector2(0, h_m), uv2, col_w)
	_push_bldg_quad(st, b1, b2, t2, t1, Vector2(0, 0), Vector2(w_z, 0), Vector2(w_z, h_m), Vector2(0, h_m), uv2, col_w)
	_push_bldg_quad(st, b2, b3, t3, t2, Vector2(0, 0), Vector2(w_u, 0), Vector2(w_u, h_m), Vector2(0, h_m), uv2, col_w)
	_push_bldg_quad(st, b3, b0, t0, t3, Vector2(0, 0), Vector2(w_z, 0), Vector2(w_z, h_m), Vector2(0, h_m), uv2, col_w)
	# Roof
	_push_bldg_quad(st, t0, t1, t2, t3, roof_uv, roof_uv, roof_uv, roof_uv, uv2, col_r)


## Real PS2-era 3D pitched-roof house: deep terrain-hugging stone plinth, brick/stucco walls, overhanging gable roof,
## and occasional chimney — replaces bare flat-topped boxes on hillsides and suburbs.
static func _add_pitched_house(
	st: SurfaceTool,
	radius_m: float,
	u0: float, u1: float,
	z0_m: float, z1_m: float,
	h0_m: float, h1_m: float,
	bldg_id: float,
	wall_col_srgb: Color,
	roof_col_srgb: Color
) -> void:
	# Deep foundation plinth sunk 3.8 m below nominal ground height so hillside corners never float
	var found_h0 := h0_m - 3.8
	var found_h1 := h0_m + 0.55
	var f_du := 0.25 / maxf(100.0, radius_m - h0_m)
	_add_bldg_box(st, radius_m, u0 - f_du, u1 + f_du, z0_m - 0.25, z1_m + 0.25, found_h0, found_h1, 6.0, bldg_id, HVAC_SLATE, HVAC_SLATE)
	# Main house walls (kind = 0.0 -> brick/stucco texture + residential windows)
	_add_bldg_box(st, radius_m, u0, u1, z0_m, z1_m, found_h1 - 0.1, h1_m, 0.0, bldg_id, wall_col_srgb, roof_col_srgb)

	# Overhanging pitched gable roof (ridge runs along Z or U depending on building hash)
	var eave_m := 0.65
	var eave_du := eave_m / maxf(100.0, radius_m - h1_m)
	var ru0 := u0 - eave_du
	var ru1 := u1 + eave_du
	var rz0 := z0_m - eave_m
	var rz1 := z1_m + eave_m
	var ridge_h := h1_m + lerpf(2.2, 3.6, fposmod(bldg_id * 17.3, 1.0))
	var col_w := Color(wall_col_srgb.r, wall_col_srgb.g, wall_col_srgb.b, bldg_id)
	var col_r := Color(roof_col_srgb.r, roof_col_srgb.g, roof_col_srgb.b, bldg_id)
	var uv2_r := Vector2(0.0, maxf(1.0, ridge_h - h0_m))
	var uv2_g := Vector2(6.0, maxf(1.0, ridge_h - h0_m))  # solid gable end triangles
	var roof_uv := Vector2(0.0, -1.0)

	var c0 := _map_cyl_m(radius_m, ru0, rz0, h1_m - 0.15)
	var c1 := _map_cyl_m(radius_m, ru1, rz0, h1_m - 0.15)
	var c2 := _map_cyl_m(radius_m, ru1, rz1, h1_m - 0.15)
	var c3 := _map_cyl_m(radius_m, ru0, rz1, h1_m - 0.15)

	if fposmod(bldg_id * 7.1, 1.0) < 0.5:
		# Ridge along Z (centered in U)
		var um := 0.5 * (u0 + u1)
		var r0 := _map_cyl_m(radius_m, um, rz0, ridge_h)
		var r1 := _map_cyl_m(radius_m, um, rz1, ridge_h)
		_push_bldg_quad(st, c0, r0, r1, c3, roof_uv, roof_uv, roof_uv, roof_uv, uv2_r, col_r)
		_push_bldg_quad(st, r0, c1, c2, r1, roof_uv, roof_uv, roof_uv, roof_uv, uv2_r, col_r)
		# Gable end triangles
		var w0 := _map_cyl_m(radius_m, u0, z0_m, h1_m)
		var w1 := _map_cyl_m(radius_m, u1, z0_m, h1_m)
		var w2 := _map_cyl_m(radius_m, u1, z1_m, h1_m)
		var w3 := _map_cyl_m(radius_m, u0, z1_m, h1_m)
		var gr0 := _map_cyl_m(radius_m, um, z0_m, ridge_h)
		var gr1 := _map_cyl_m(radius_m, um, z1_m, ridge_h)
		_push_bldg_tri(st, w0, w1, gr0, Vector2.ZERO, Vector2.RIGHT, Vector2.UP, uv2_g, col_w)
		_push_bldg_tri(st, w2, w3, gr1, Vector2.ZERO, Vector2.RIGHT, Vector2.UP, uv2_g, col_w)
	else:
		# Ridge along U (centered in Z)
		var zm := 0.5 * (z0_m + z1_m)
		var r0 := _map_cyl_m(radius_m, ru0, zm, ridge_h)
		var r1 := _map_cyl_m(radius_m, ru1, zm, ridge_h)
		_push_bldg_quad(st, c0, c1, r1, r0, roof_uv, roof_uv, roof_uv, roof_uv, uv2_r, col_r)
		_push_bldg_quad(st, r0, r1, c2, c3, roof_uv, roof_uv, roof_uv, roof_uv, uv2_r, col_r)
		var w0 := _map_cyl_m(radius_m, u0, z0_m, h1_m)
		var w1 := _map_cyl_m(radius_m, u1, z0_m, h1_m)
		var w2 := _map_cyl_m(radius_m, u1, z1_m, h1_m)
		var w3 := _map_cyl_m(radius_m, u0, z1_m, h1_m)
		var gr0 := _map_cyl_m(radius_m, u0, zm, ridge_h)
		var gr1 := _map_cyl_m(radius_m, u1, zm, ridge_h)
		_push_bldg_tri(st, w3, w0, gr0, Vector2.ZERO, Vector2.RIGHT, Vector2.UP, uv2_g, col_w)
		_push_bldg_tri(st, w1, w2, gr1, Vector2.ZERO, Vector2.RIGHT, Vector2.UP, uv2_g, col_w)

	# Chimney / rooftop vent stack on half the houses
	if fposmod(bldg_id * 13.7, 1.0) < 0.5:
		var cu := lerpf(u0, u1, 0.28)
		var cz := lerpf(z0_m, z1_m, 0.32)
		var cdu := 0.45 / maxf(100.0, radius_m - ridge_h)
		_add_bldg_box(st, radius_m, cu - cdu, cu + cdu, cz - 0.45, cz + 0.45, h1_m, ridge_h + 0.85, 6.0, bldg_id, HVAC_SLATE, HVAC_DARK)
	# 2000s summer tropical resort awning / covered veranda on sunny villas
	if fposmod(bldg_id * 23.1, 1.0) < 0.65:
		var aw_cols := [
			Color(0.95, 0.44, 0.32),  # tropical coral
			Color(0.14, 0.78, 0.80),  # lagoon turquoise
			Color(0.98, 0.76, 0.22),  # summer amber
			Color(0.18, 0.48, 0.88),  # resort cobalt
		]
		var aw_c: Color = aw_cols[int(bldg_id * 40.0) % aw_cols.size()]
		var aw_h := minf(h1_m - 0.6, found_h1 + 2.8)
		_add_bldg_box(st, radius_m, u0 + f_du, u1 - f_du, z0_m - 1.45, z0_m + 0.1, aw_h, aw_h + 0.38, 6.0, bldg_id, aw_c, aw_c)


static func _add_chamfered_bldg(
	st: SurfaceTool,
	radius_m: float,
	u0: float, u1: float,
	z0_m: float, z1_m: float,
	h0_m: float, h1_m: float,
	chamfer_frac: float,
	kind: float,
	bldg_id: float,
	wall_col_srgb: Color,
	roof_col_srgb: Color
) -> void:
	_record_flight_box(u0, u1, z0_m, z1_m, h0_m, h1_m)
	var du := (u1 - u0) * chamfer_frac
	var dz := (z1_m - z0_m) * chamfer_frac
	var pts := [
		Vector2(u0 + du, z0_m),
		Vector2(u1 - du, z0_m),
		Vector2(u1, z0_m + dz),
		Vector2(u1, z1_m - dz),
		Vector2(u1 - du, z1_m),
		Vector2(u0 + du, z1_m),
		Vector2(u0, z1_m - dz),
		Vector2(u0, z0_m + dz),
	]
	var h_m := maxf(0.1, h1_m - h0_m)
	var col_w := Color(wall_col_srgb.r, wall_col_srgb.g, wall_col_srgb.b, bldg_id)
	var col_r := Color(roof_col_srgb.r, roof_col_srgb.g, roof_col_srgb.b, bldg_id)
	var uv2 := Vector2(kind, h_m)
	var roof_uv := Vector2(0.0, -1.0)
	var r_base := radius_m - h0_m
	var t_center := _map_cyl_m(radius_m, 0.5 * (u0 + u1), 0.5 * (z0_m + z1_m), h1_m)

	for idx in range(8):
		var p0: Vector2 = pts[idx]
		var p1: Vector2 = pts[(idx + 1) % 8]
		var b0 := _map_cyl_m(radius_m, p0.x, p0.y, h0_m)
		var b1 := _map_cyl_m(radius_m, p1.x, p1.y, h0_m)
		var t0 := _map_cyl_m(radius_m, p0.x, p0.y, h1_m)
		var t1 := _map_cyl_m(radius_m, p1.x, p1.y, h1_m)
		var seg_w := sqrt(pow((p1.x - p0.x) * r_base, 2.0) + pow(p1.y - p0.y, 2.0))
		_push_bldg_quad(st, b0, b1, t1, t0, Vector2(0, 0), Vector2(seg_w, 0), Vector2(seg_w, h_m), Vector2(0, h_m), uv2, col_w)
		_push_bldg_tri(st, t_center, t0, t1, roof_uv, roof_uv, roof_uv, uv2, col_r)


static func _add_water_tower_and_comms(
	st_bldg: SurfaceTool,
	radius_m: float,
	u_c: float,
	z_c_m: float,
	h_roof_m: float,
	bid: float,
	rng: RandomNumberGenerator
) -> void:
	# Cylindrical-octagonal water tank on dark stilts + comms antenna mast
	var du_leg := 1.1 / (radius_m - h_roof_m)
	_add_bldg_box(st_bldg, radius_m, u_c - du_leg, u_c + du_leg, z_c_m - 1.1, z_c_m + 1.1, h_roof_m, h_roof_m + 1.4, 6.0, bid, HVAC_DARK, HVAC_DARK)
	var du_tank := 1.45 / (radius_m - h_roof_m - 1.4)
	_add_chamfered_bldg(st_bldg, radius_m, u_c - du_tank, u_c + du_tank, z_c_m - 1.45, z_c_m + 1.45, h_roof_m + 1.4, h_roof_m + 3.6, 0.28, 6.0, bid, HVAC_SLATE, Color(0.32, 0.38, 0.48))
	if rng.randf() < 0.7:
		var m_u := u_c + (2.6 / (radius_m - h_roof_m))
		var du_m := 0.24 / (radius_m - h_roof_m)
		_add_bldg_box(st_bldg, radius_m, m_u - du_m, m_u + du_m, z_c_m - 0.24, z_c_m + 0.24, h_roof_m, h_roof_m + 5.2, 6.0, bid, HVAC_DARK, NAGAI_WHITE)


static func _shadow_xforms_from_instances(xforms: Array[Transform3D], base_diam: float, lift_m: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.resize(xforms.size())
	for i in range(xforms.size()):
		var xf := xforms[i]
		var up := xf.basis.y.normalized()
		var right := xf.basis.x.normalized()
		var fwd := xf.basis.z.normalized()
		var diam := base_diam * xf.basis.y.length()
		out[i] = Transform3D(Basis(right * diam, up, fwd * diam), xf.origin + up * lift_m)
	return out


static func _add_ribbon_u(
	st_road: SurfaceTool,
	st_line: SurfaceTool,
	radius_m: float,
	u0: float, u1: float,
	z_center_m: float,
	h_m: float,
	half_w_m: float,
	walk_w_m: float,
	road_type: String,
	segs: int
) -> void:
	var asphalt_col := ASPHALT.srgb_to_linear()
	var walk_col := SIDEWALK.srgb_to_linear()
	var kerb_col := KERB.srgb_to_linear()
	var neon: Color = LINE_NEON.get(road_type, LINE_NEON["local"])
	var edge_col := Color(neon.r, neon.g, neon.b, 1.0)
	var ctr_col := Color(neon.r, neon.g, neon.b, 0.5)

	var lift := 0.40 if road_type == "local" else (0.44 if road_type == "collector" else 0.48)
	var hr := h_m + lift
	var hk := hr + 0.14
	var hw := hr + 0.12

	for s in range(segs):
		var ua := lerpf(u0, u1, float(s) / float(segs))
		var ub := lerpf(u0, u1, float(s + 1) / float(segs))

		# Asphalt
		var a0 := _map_cyl_m(radius_m, ua, z_center_m - half_w_m, hr)
		var a1 := _map_cyl_m(radius_m, ua, z_center_m + half_w_m, hr)
		var a2 := _map_cyl_m(radius_m, ub, z_center_m + half_w_m, hr)
		var a3 := _map_cyl_m(radius_m, ub, z_center_m - half_w_m, hr)
		_push_quad(st_road, a0, a1, a2, a3, asphalt_col)

		# Sidewalks & Kerbs on both sides
		for side: float in [-1.0, 1.0]:
			var z_in := z_center_m + side * half_w_m
			var z_kerb := z_center_m + side * (half_w_m + 0.3)
			var z_out := z_center_m + side * (half_w_m + 0.3 + walk_w_m)
			var k0 := _map_cyl_m(radius_m, ua, z_in, hk)
			var k1 := _map_cyl_m(radius_m, ua, z_kerb, hk)
			var k2 := _map_cyl_m(radius_m, ub, z_kerb, hk)
			var k3 := _map_cyl_m(radius_m, ub, z_in, hk)
			_push_quad(st_road, k0, k1, k2, k3, kerb_col)

			var w0 := _map_cyl_m(radius_m, ua, z_kerb, hw)
			var w1 := _map_cyl_m(radius_m, ua, z_out, hw)
			var w2 := _map_cyl_m(radius_m, ub, z_out, hw)
			var w3 := _map_cyl_m(radius_m, ub, z_kerb, hw)
			_push_quad(st_road, w0, w1, w2, w3, walk_col)

			# Edge line
			var e0 := _map_cyl_m(radius_m, ua, z_in - side * 0.45, hr + 0.08)
			var e1 := _map_cyl_m(radius_m, ua, z_in - side * 0.15, hr + 0.08)
			var e2 := _map_cyl_m(radius_m, ub, z_in - side * 0.15, hr + 0.08)
			var e3 := _map_cyl_m(radius_m, ub, z_in - side * 0.45, hr + 0.08)
			_push_quad(st_line, e0, e1, e2, e3, edge_col)

		# Centre lines
		if road_type == "arterial":
			for off: float in [-0.22, 0.22]:
				var c0 := _map_cyl_m(radius_m, ua, z_center_m + off - 0.1, hr + 0.08)
				var c1 := _map_cyl_m(radius_m, ua, z_center_m + off + 0.1, hr + 0.08)
				var c2 := _map_cyl_m(radius_m, ub, z_center_m + off + 0.1, hr + 0.08)
				var c3 := _map_cyl_m(radius_m, ub, z_center_m + off - 0.1, hr + 0.08)
				_push_quad(st_line, c0, c1, c2, c3, ctr_col)
		elif road_type == "collector":
			var c0 := _map_cyl_m(radius_m, ua, z_center_m - 0.1, hr + 0.08)
			var c1 := _map_cyl_m(radius_m, ua, z_center_m + 0.1, hr + 0.08)
			var c2 := _map_cyl_m(radius_m, ub, z_center_m + 0.1, hr + 0.08)
			var c3 := _map_cyl_m(radius_m, ub, z_center_m - 0.1, hr + 0.08)
			_push_quad(st_line, c0, c1, c2, c3, ctr_col)


static func _add_ribbon_z(
	st_road: SurfaceTool,
	st_line: SurfaceTool,
	radius_m: float,
	u_center: float,
	z0_m: float, z1_m: float,
	h_m: float,
	half_w_m: float,
	walk_w_m: float,
	road_type: String
) -> void:
	var asphalt_col := ASPHALT.srgb_to_linear()
	var walk_col := SIDEWALK.srgb_to_linear()
	var kerb_col := KERB.srgb_to_linear()
	var neon: Color = LINE_NEON.get(road_type, LINE_NEON["local"])
	var edge_col := Color(neon.r, neon.g, neon.b, 1.0)
	var ctr_col := Color(neon.r, neon.g, neon.b, 0.5)

	var lift := 0.40 if road_type == "local" else (0.44 if road_type == "collector" else 0.48)
	var hr := h_m + lift
	var hk := hr + 0.14
	var hw := hr + 0.12
	var du_half := half_w_m / (radius_m - hr)
	var du_kerb := 0.3 / (radius_m - hk)
	var du_walk := walk_w_m / (radius_m - hw)

	# Asphalt
	var a0 := _map_cyl_m(radius_m, u_center - du_half, z0_m, hr)
	var a1 := _map_cyl_m(radius_m, u_center + du_half, z0_m, hr)
	var a2 := _map_cyl_m(radius_m, u_center + du_half, z1_m, hr)
	var a3 := _map_cyl_m(radius_m, u_center - du_half, z1_m, hr)
	_push_quad(st_road, a0, a1, a2, a3, asphalt_col)

	for side: float in [-1.0, 1.0]:
		var u_in := u_center + side * du_half
		var u_kb := u_center + side * (du_half + du_kerb)
		var u_out := u_center + side * (du_half + du_kerb + du_walk)
		var k0 := _map_cyl_m(radius_m, u_in, z0_m, hk)
		var k1 := _map_cyl_m(radius_m, u_kb, z0_m, hk)
		var k2 := _map_cyl_m(radius_m, u_kb, z1_m, hk)
		var k3 := _map_cyl_m(radius_m, u_in, z1_m, hk)
		_push_quad(st_road, k0, k1, k2, k3, kerb_col)

		var w0 := _map_cyl_m(radius_m, u_kb, z0_m, hw)
		var w1 := _map_cyl_m(radius_m, u_out, z0_m, hw)
		var w2 := _map_cyl_m(radius_m, u_out, z1_m, hw)
		var w3 := _map_cyl_m(radius_m, u_kb, z1_m, hw)
		_push_quad(st_road, w0, w1, w2, w3, walk_col)

		var du_e0 := 0.45 / (radius_m - hr)
		var du_e1 := 0.15 / (radius_m - hr)
		var e0 := _map_cyl_m(radius_m, u_in - side * du_e0, z0_m, hr + 0.08)
		var e1 := _map_cyl_m(radius_m, u_in - side * du_e1, z0_m, hr + 0.08)
		var e2 := _map_cyl_m(radius_m, u_in - side * du_e1, z1_m, hr + 0.08)
		var e3 := _map_cyl_m(radius_m, u_in - side * du_e0, z1_m, hr + 0.08)
		_push_quad(st_line, e0, e1, e2, e3, edge_col)

	var du_c := 0.1 / (radius_m - hr)
	if road_type == "arterial":
		for off: float in [-0.22, 0.22]:
			var uo := u_center + off / (radius_m - hr)
			var c0 := _map_cyl_m(radius_m, uo - du_c, z0_m, hr + 0.08)
			var c1 := _map_cyl_m(radius_m, uo + du_c, z0_m, hr + 0.08)
			var c2 := _map_cyl_m(radius_m, uo + du_c, z1_m, hr + 0.08)
			var c3 := _map_cyl_m(radius_m, uo - du_c, z1_m, hr + 0.08)
			_push_quad(st_line, c0, c1, c2, c3, ctr_col)
	elif road_type == "collector":
		var c0 := _map_cyl_m(radius_m, u_center - du_c, z0_m, hr + 0.08)
		var c1 := _map_cyl_m(radius_m, u_center + du_c, z0_m, hr + 0.08)
		var c2 := _map_cyl_m(radius_m, u_center + du_c, z1_m, hr + 0.08)
		var c3 := _map_cyl_m(radius_m, u_center - du_c, z1_m, hr + 0.08)
		_push_quad(st_line, c0, c1, c2, c3, ctr_col)


## Rail corridor: centreline points as (metres spinward of the promenade, metres along the axis from it).
## Both tests are used only AFTER a block has drawn its random numbers, so the city outside the
## corridor is identical with or without a rail line.
static func _corridor_hits_point(corridor: PackedVector2Array, s: float, a: float, clear_m: float) -> bool:
	var q := Vector2(s, a)
	for p in corridor:
		if p.distance_squared_to(q) < clear_m * clear_m:
			return true
	return false


static func _corridor_hits_rect(corridor: PackedVector2Array, s0: float, s1: float, a0: float, a1: float, clear_m: float) -> bool:
	for p in corridor:
		var q := Vector2(clampf(p.x, s0, s1), clampf(p.y, a0, a1))
		if p.distance_squared_to(q) < clear_m * clear_m:
			return true
	return false


static func _lot_palette(rng: RandomNumberGenerator, primary_idx: int) -> Array[Color]:
	var primary: Color = NAGAI_PASTELS[primary_idx % 4]
	var secondary: Color = NAGAI_PASTELS[(primary_idx + 1) % 4]
	var roll := rng.randf()
	if roll < 0.60:
		return [NAGAI_WHITE, primary]
	if roll < 0.86:
		return [primary, NAGAI_WHITE]
	return [secondary, NAGAI_WHITE]


static func _build_starport_ring_road(
	st_road: SurfaceTool,
	st_line: SurfaceTool,
	palm_xforms: Array[Transform3D],
	palm_customs: Array[Color],
	radius_m: float,
	prom_u: float,
	prom_z_m: float,
	h_m: float,
	rng: RandomNumberGenerator,
	rail_corridor: PackedVector2Array = PackedVector2Array()
) -> void:
	var asphalt_col := ASPHALT.srgb_to_linear()
	var walk_col := SIDEWALK.srgb_to_linear()
	var kerb_col := KERB.srgb_to_linear()
	var edge_col := Color(0.40, 0.90, 1.0, 1.0)
	var ctr_col := Color(1.0, 0.40, 0.70, 0.5)

	var hr := h_m + 0.45
	var hw := h_m + 0.58
	var r_mid := 112.0
	var half_w := 6.0
	var walk_w := 2.4
	const SEGS := 36
	for i in range(SEGS):
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(i + 1) / float(SEGS)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)

		var u_in0 := prom_u + s0 * (r_mid - half_w) / (radius_m - hr)
		var z_in0 := prom_z_m + c0 * (r_mid - half_w)
		var u_out0 := prom_u + s0 * (r_mid + half_w) / (radius_m - hr)
		var z_out0 := prom_z_m + c0 * (r_mid + half_w)
		var u_in1 := prom_u + s1 * (r_mid - half_w) / (radius_m - hr)
		var z_in1 := prom_z_m + c1 * (r_mid - half_w)
		var u_out1 := prom_u + s1 * (r_mid + half_w) / (radius_m - hr)
		var z_out1 := prom_z_m + c1 * (r_mid + half_w)
		_push_quad(
			st_road,
			_map_cyl_m(radius_m, u_in0, z_in0, hr),
			_map_cyl_m(radius_m, u_out0, z_out0, hr),
			_map_cyl_m(radius_m, u_out1, z_out1, hr),
			_map_cyl_m(radius_m, u_in1, z_in1, hr),
			asphalt_col
		)

		# Outer & inner coral sidewalks + kerbs
		for side: float in [-1.0, 1.0]:
			var rw0 := r_mid + side * half_w
			var rw1 := r_mid + side * (half_w + walk_w)
			_push_quad(
				st_road,
				_map_cyl_m(radius_m, prom_u + s0 * rw0 / (radius_m - hw), prom_z_m + c0 * rw0, hw),
				_map_cyl_m(radius_m, prom_u + s0 * rw1 / (radius_m - hw), prom_z_m + c0 * rw1, hw),
				_map_cyl_m(radius_m, prom_u + s1 * rw1 / (radius_m - hw), prom_z_m + c1 * rw1, hw),
				_map_cyl_m(radius_m, prom_u + s1 * rw0 / (radius_m - hw), prom_z_m + c1 * rw0, hw),
				walk_col if side > 0.0 else kerb_col
			)

		# Neon center stripe
		var rc0 := r_mid - 0.15
		var rc1 := r_mid + 0.15
		_push_quad(
			st_line,
			_map_cyl_m(radius_m, prom_u + s0 * rc0 / (radius_m - hr), prom_z_m + c0 * rc0, hr + 0.08),
			_map_cyl_m(radius_m, prom_u + s0 * rc1 / (radius_m - hr), prom_z_m + c0 * rc1, hr + 0.08),
			_map_cyl_m(radius_m, prom_u + s1 * rc1 / (radius_m - hr), prom_z_m + c1 * rc1, hr + 0.08),
			_map_cyl_m(radius_m, prom_u + s1 * rc0 / (radius_m - hr), prom_z_m + c1 * rc0, hr + 0.08),
			ctr_col
		)
		# Outer edge stripe
		var re0 := r_mid + half_w - 0.35
		var re1 := r_mid + half_w - 0.10
		_push_quad(
			st_line,
			_map_cyl_m(radius_m, prom_u + s0 * re0 / (radius_m - hr), prom_z_m + c0 * re0, hr + 0.08),
			_map_cyl_m(radius_m, prom_u + s0 * re1 / (radius_m - hr), prom_z_m + c0 * re1, hr + 0.08),
			_map_cyl_m(radius_m, prom_u + s1 * re1 / (radius_m - hr), prom_z_m + c1 * re1, hr + 0.08),
			_map_cyl_m(radius_m, prom_u + s1 * re0 / (radius_m - hr), prom_z_m + c1 * re0, hr + 0.08),
			edge_col
		)

		# Palm trees along outer ring road sidewalk
		if i % 2 == 0:
			var rp := r_mid + half_w + walk_w + 1.2
			var pu := prom_u + s0 * rp / (radius_m - h_m)
			var pz := prom_z_m + c0 * rp
			var palm_xf := _instance_xform(radius_m, pu, pz, h_m, rng.randf_range(0.95, 1.3), rng.randf() * TAU)
			var palm_col := Color(3.0 if i % 4 == 0 else 1.0, rng.randf(), 0.0, 0.0)
			if not _corridor_hits_point(rail_corridor, s0 * rp, c0 * rp, RAIL_PALM_CLEAR_M):
				palm_xforms.append(palm_xf)
				palm_customs.append(palm_col)

	# 4 Cardinal Avenues connecting the Ring Road out into the Promenade Bay grid
	var ave_reach := 260.0
	_add_ribbon_z(st_road, st_line, radius_m, prom_u, prom_z_m + r_mid + half_w, prom_z_m + ave_reach, h_m, 6.0, 1.8, "arterial")
	_add_ribbon_z(st_road, st_line, radius_m, prom_u, prom_z_m - ave_reach, prom_z_m - (r_mid + half_w), h_m, 6.0, 1.8, "arterial")
	var du_in := (r_mid + half_w) / (radius_m - h_m)
	var du_out := ave_reach / (radius_m - h_m)
	_add_ribbon_u(st_road, st_line, radius_m, prom_u + du_in, prom_u + du_out, prom_z_m, h_m, 6.0, 1.8, "arterial", 8)
	_add_ribbon_u(st_road, st_line, radius_m, prom_u - du_out, prom_u - du_in, prom_z_m, h_m, 6.0, 1.8, "arterial", 8)


static func _make_palm_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEGS := 6
	const H := 10.5
	const R0 := 0.24
	const R1 := 0.13
	var trunk_col := Color(0.0, 0.5, 0.0, 1.0)
	for i in range(SEGS):
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(i + 1) / float(SEGS)
		var p0 := Vector3(R0 * cos(a0), 0.0, R0 * sin(a0))
		var p1 := Vector3(R0 * cos(a1), 0.0, R0 * sin(a1))
		var q0 := Vector3(R1 * cos(a0) + 0.35, H, R1 * sin(a0))
		var q1 := Vector3(R1 * cos(a1) + 0.35, H, R1 * sin(a1))
		_push_quad(st, p0, p1, q1, q0, trunk_col)

	# 6 crisp Nagai palm fronds radiating from crown
	var top := Vector3(0.35, H + 0.2, 0.0)
	var frond_col := Color(1.0, 0.9, 0.0, 1.0)
	var frond_dark := Color(1.0, 0.4, 0.0, 1.0)
	for f in range(6):
		var ang := TAU * float(f) / 6.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * 0.55
		var mid := top + dir * 2.1 + Vector3(0.0, 0.9, 0.0)
		var tip := top + dir * 4.2 + Vector3(0.0, -1.1, 0.0)
		_push_tri(st, top, mid - side, mid + side, frond_col)
		_push_tri(st, mid - side, tip, mid + side, frond_dark)
	return st.commit()


static func _make_mound_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const RINGS := 4
	const SEGS := 8
	for r in range(RINGS):
		var t0 := float(r) / float(RINGS)
		var t1 := float(r + 1) / float(RINGS)
		var phi0 := t0 * PI * 0.5
		var phi1 := t1 * PI * 0.5
		var y0 := sin(phi0) * 3.2
		var y1 := sin(phi1) * 3.2
		var rad0 := cos(phi0) * 2.6
		var rad1 := cos(phi1) * 2.6
		var col := Color(1.0, 0.3 + 0.7 * t0, 0.0, 1.0)
		for i in range(SEGS):
			var a0 := TAU * float(i) / float(SEGS)
			var a1 := TAU * float(i + 1) / float(SEGS)
			var p0 := Vector3(rad0 * cos(a0), y0, rad0 * sin(a0))
			var p1 := Vector3(rad0 * cos(a1), y0, rad0 * sin(a1))
			var p2 := Vector3(rad1 * cos(a1), y1, rad1 * sin(a1))
			var p3 := Vector3(rad1 * cos(a0), y1, rad1 * sin(a0))
			_push_quad(st, p0, p1, p2, p3, col)
	return st.commit()


static func _instance_xform(radius_m: float, u: float, z_m: float, h_m: float, s: float, yaw: float) -> Transform3D:
	var pos := _map_cyl_m(radius_m, u, z_m, h_m)
	var up := Vector3(-cos(u), -sin(u), 0.0).normalized()
	var tang := Vector3(-sin(u), cos(u), 0.0).normalized()
	var fwd := Vector3.BACK
	var basis := Basis(tang, up, fwd).rotated(up, yaw).scaled(Vector3.ONE * s)
	return Transform3D(basis, pos)


## Height of a terraced block: the mean of its four street corners.
static func _block_height(corners: PackedFloat32Array, nu: int, i: int, j: int) -> float:
	var k := j * (nu + 1) + i
	return 0.25 * (corners[k] + corners[k + 1] + corners[k + nu + 1] + corners[k + nu + 2])


## Height along the street on row j, at "at" of "per_block" steps per block.
static func _street_height(corners: PackedFloat32Array, nu: int, j: int, at: float, per_block: float) -> float:
	var f := clampf(at / per_block, 0.0, float(nu) - 0.001)
	var k := j * (nu + 1) + floori(f)
	return lerpf(corners[k], corners[k + 1], f - floorf(f))


static func _zone_of(hm: StationHeightmap, ground: TownGround, rng: RandomNumberGenerator, u: float, z_m: float, ds: float, dz: float, from_centre: float) -> Zone:
	if rng.randf() < PARK_SHARE and from_centre > 90.0:
		return Zone.PARK
	for k in 16:
		var a := TAU * float(k) / 8.0
		var reach := 220.0 if k < 8 else 400.0
		if hm.height_at(u + cos(a) * reach / hm.radius_m, z_m + sin(a) * reach) < StationHeightmap.SEA_M:
			return Zone.SHORE
	return Zone.HILL if ground.grade(ds, dz) > HILL_GRADE else Zone.MIXED


## Turn an even roll into this zone's mix. Below 0.30 is a shop, below 0.68 apartments, the rest houses with gardens.
static func _zone_roll(zone: Zone, roll: float) -> float:
	if zone == Zone.MIXED:
		return roll
	var shops := 0.30
	var flats := 0.68
	match zone:
		Zone.HILL:
			shops = 0.07
			flats = 0.25
		Zone.SHORE:
			shops = 0.38
			flats = 0.86
	if roll < shops:
		return roll / shops * 0.30
	if roll < flats:
		return lerpf(0.30, 0.68, (roll - shops) / (flats - shops))
	return lerpf(0.68, 1.0, (roll - flats) / (1.0 - flats))


## Half width of a town street with its kerb and pavement.
static func _street_reach(line: int, last: int) -> float:
	return (6.5 if line == 0 or line == last or line % 2 == 0 else 4.5) + 2.1


## The streets of a sloping town, and a level slab for every block between them, with walls to hold it up.
static func _build_terraces(
	st_road: SurfaceTool,
	st_line: SurfaceTool,
	st_lawn: SurfaceTool,
	radius_m: float,
	corners: PackedFloat32Array,
	nu: int,
	nz: int,
	u_start: float,
	du_block: float,
	z_start_m: float,
	dz_block_m: float
) -> void:
	var s0 := u_start * radius_m
	var ds := du_block * radius_m
	for j in range(nz + 1):
		for i in range(nu):
			var k := j * (nu + 1) + i
			var a := Vector2(s0 + float(i) * ds, z_start_m + float(j) * dz_block_m)
			_add_street(st_road, st_line, radius_m, a, a + Vector2(ds, 0.0), corners[k], corners[k + 1], _street_reach(j, nz) - 2.1, 4)
	for i in range(nu + 1):
		for j in range(nz):
			var k := j * (nu + 1) + i
			var a := Vector2(s0 + float(i) * ds, z_start_m + float(j) * dz_block_m)
			_add_street(st_road, st_line, radius_m, a, a + Vector2(0.0, dz_block_m), corners[k], corners[k + nu + 1], _street_reach(i, nu) - 2.1, 1)

	var wall_col := VIADUCT_PIER.srgb_to_linear()
	for j in range(nz):
		for i in range(nu):
			var k := j * (nu + 1) + i
			var h := _block_height(corners, nu, i, j)
			var low := minf(minf(corners[k], corners[k + 1]), minf(corners[k + nu + 1], corners[k + nu + 2])) - 3.0
			# A hand's width under the pavement, so there is no gap along its edge
			var sa := s0 + float(i) * ds + _street_reach(i, nu) - 0.15
			var sb := s0 + float(i + 1) * ds - _street_reach(i + 1, nu) + 0.15
			var za := z_start_m + float(j) * dz_block_m + _street_reach(j, nz) - 0.15
			var zb := z_start_m + float(j + 1) * dz_block_m - _street_reach(j + 1, nz) + 0.15
			var p := [Vector2(sa, za), Vector2(sb, za), Vector2(sb, zb), Vector2(sa, zb)]
			var lawn := (NagaiTerrain.NAGAI_LAWN if (i + j) % 2 == 0 else NagaiTerrain.NAGAI_LAWN_DARK).srgb_to_linear()
			lawn.a = 0.0
			_push_quad(st_lawn, StationRoads.at(radius_m, p[0], h), StationRoads.at(radius_m, p[1], h), StationRoads.at(radius_m, p[2], h), StationRoads.at(radius_m, p[3], h), lawn)
			for c in 4:
				var q0: Vector2 = p[c]
				var q1: Vector2 = p[(c + 1) % 4]
				_push_quad(st_road, StationRoads.at(radius_m, q0, low), StationRoads.at(radius_m, q1, low), StationRoads.at(radius_m, q1, h), StationRoads.at(radius_m, q0, h), wall_col)
			_record_flight_box(sa / radius_m, sb / radius_m, za, zb, minf(low, h - FLIGHT_BOX_MIN_M), h)


## One block's length of sloping street, with walls down both sides.
static func _add_street(st_road: SurfaceTool, st_line: SurfaceTool, radius_m: float, a: Vector2, b: Vector2, ha: float, hb: float, half_w: float, segs: int) -> void:
	var asphalt := ASPHALT.srgb_to_linear()
	var walk := SIDEWALK.srgb_to_linear()
	var kerb := KERB.srgb_to_linear()
	var wall_col := VIADUCT_PIER.srgb_to_linear()
	var arterial := half_w > 5.0
	var neon: Color = LINE_NEON["arterial" if arterial else "collector"]
	var lift := 0.48 if arterial else 0.44
	var t := (b - a).normalized()
	var r := Vector2(-t.y, t.x)
	for k in segs:
		var p := a.lerp(b, float(k) / float(segs))
		var q := a.lerp(b, float(k + 1) / float(segs))
		var hp := lerpf(ha, hb, float(k) / float(segs)) + lift
		var hq := lerpf(ha, hb, float(k + 1) / float(segs)) + lift
		StationRoads.strip(st_road, radius_m, p, q, r, r, -half_w, half_w, hp, hq, hp, hq, asphalt)
		for side: float in [-1.0, 1.0]:
			for band: Array in [[half_w, half_w + 0.3, 0.14, kerb], [half_w + 0.3, half_w + 2.1, 0.12, walk]]:
				var lo := minf(side * band[0], side * band[1])
				var hi := maxf(side * band[0], side * band[1])
				StationRoads.strip(st_road, radius_m, p, q, r, r, lo, hi, hp + band[2], hq + band[2], hp + band[2], hq + band[2], band[3])
			StationRoads.wall(st_road, radius_m, p, q, r, r, side * (half_w + 2.1), hp - 9.0, hp + 0.12, hq - 9.0, hq + 0.12, wall_col)
			var e := minf(side * (half_w - 0.45), side * (half_w - 0.15))
			StationRoads.strip(st_line, radius_m, p, q, r, r, e, e + 0.3, hp + 0.08, hq + 0.08, hp + 0.08, hq + 0.08, Color(neon.r, neon.g, neon.b, 1.0))
		for off: float in ([-0.22, 0.22] if arterial else [0.0]):
			StationRoads.strip(st_line, radius_m, p, q, r, r, off - 0.1, off + 0.1, hp + 0.08, hq + 0.08, hp + 0.08, hq + 0.08, Color(neon.r, neon.g, neon.b, 0.5))


## A block of green: garden mounds and palms.
static func _add_park(
	rng: RandomNumberGenerator,
	radius_m: float,
	u0: float, u1: float,
	z0_m: float, z1_m: float,
	h_m: float,
	palm_xforms: Array[Transform3D],
	palm_customs: Array[Color],
	mound_xforms: Array[Transform3D],
	mound_customs: Array[Color]
) -> void:
	for k in 22:
		var u := lerpf(u0, u1, rng.randf_range(0.06, 0.94))
		var z := lerpf(z0_m, z1_m, rng.randf_range(0.06, 0.94))
		if k % 2 == 0:
			palm_xforms.append(_instance_xform(radius_m, u, z, h_m, rng.randf_range(0.85, 1.35), rng.randf() * TAU))
			palm_customs.append(Color(3.0 if rng.randf() < 0.6 else 1.0, rng.randf(), 0.0, 0.0))
		else:
			mound_xforms.append(_instance_xform(radius_m, u, z, h_m, rng.randf_range(0.8, 1.6), rng.randf() * TAU))
			mound_customs.append(Color(float(rng.randi_range(0, 2)), rng.randf(), 0.0, 0.0))


static func build(
	parent: Node3D,
	radius: float,
	scale_factor: float,
	seed_val: int,
	districts: Array[Dictionary],
	prom_u: float,
	prom_z: float,
	prom_u_half: float,
	prom_z_half: float,
	heightmap: StationHeightmap,
	rail_corridor: PackedVector2Array = PackedVector2Array(),
	style: int = StationTheme.Style.FRUTIGER_TOKYO
) -> void:
	var radius_m := radius * scale_factor
	var st_road := SurfaceTool.new()
	st_road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_line := SurfaceTool.new()
	st_line.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_bldg := SurfaceTool.new()
	st_bldg.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_lawn := SurfaceTool.new()
	st_lawn.begin(Mesh.PRIMITIVE_TRIANGLES)

	var palm_xforms: Array[Transform3D] = []
	var palm_customs: Array[Color] = []
	var mound_xforms: Array[Transform3D] = []
	var mound_customs: Array[Color] = []
	var city_halos: Array[Dictionary] = []

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 404

	# Roads between the towns, and the elevated Shuto-style ring & axial expressways
	var roads := StationRoads.plan(heightmap, districts, prom_u, scale_factor)
	roads.draw(st_road, st_line, {
		"asphalt": ASPHALT.srgb_to_linear(),
		"deck": VIADUCT_DECK.srgb_to_linear(),
		"pier": VIADUCT_PIER.srgb_to_linear(),
		"link_edge": Color(0.95, 0.95, 0.92, 1.0),
		"link_mid": Color(0.98, 0.80, 0.22, 0.5),
		"way_edge": Color(0.95, 0.95, 0.92, 1.0),
		"way_mid": Color(0.98, 0.80, 0.22, 0.5),
	})

	# Farms and woods on the wild land: fields are painted by the ground shader, trees join the palm and mound lists
	var cover := StationCover.plan(heightmap, roads, districts, prom_u, prom_z * scale_factor, rail_corridor, scale_factor)
	var tree_data := cover.trees
	for k in cover.tree_count():
		var t := k * StationCover.STRIDE
		var tree_xf := _instance_xform(radius_m, tree_data[t], tree_data[t + 1], tree_data[t + 2], tree_data[t + 3], tree_data[t + 4])
		if tree_data[t + 5] < 0.5:
			palm_xforms.append(tree_xf)
			palm_customs.append(Color(tree_data[t + 6], tree_data[t + 7], 0.0, 0.0))
		else:
			mound_xforms.append(tree_xf)
			mound_customs.append(Color(tree_data[t + 6], tree_data[t + 7], 0.0, 0.0))

	# Suburbs: real pitched-roof PS2 houses seated solidly into rolling hills, with yard tree clusters
	var house_data: PackedFloat32Array = cover.houses
	for k: int in cover.house_count():
		var hh: int = k * StationCover.HOUSE_STRIDE
		var hp: int = int(house_data[hh + 7])
		var hu0: float = house_data[hh]
		var hu1: float = house_data[hh + 1]
		var hz0: float = house_data[hh + 2]
		var hz1: float = house_data[hh + 3]
		var h_base: float = house_data[hh + 4]
		var h_wall: float = house_data[hh + 5]
		var hid: float = house_data[hh + 6]
		_add_pitched_house(
			st_bldg, radius_m,
			hu0, hu1, hz0, hz1,
			h_base, h_base + h_wall,
			hid,
			StationCover.HOUSE_PALETTE_WALL[hp], StationCover.HOUSE_PALETTE_ROOF[hp]
		)
		# Add tropical palm trees & garden mounds beside suburban villas so villages feel lush and coastal
		if fposmod(hid * 11.3, 1.0) < 0.82:
			var tu := hu1 + (hu1 - hu0) * 0.45
			var tz := lerpf(hz0, hz1, fposmod(hid * 5.7, 1.0))
			var th := heightmap.height_at(tu, tz)
			if th >= heightmap.water_at(tu, tz) + 2.0:
				var s_rel := NagaiTerrain.wrap_u_diff(tu, prom_u) * (radius_m - th)
				if not _corridor_hits_point(rail_corridor, s_rel, tz - prom_z * scale_factor, RAIL_PALM_CLEAR_M):
					if fposmod(hid * 29.3, 1.0) < 0.58:
						palm_xforms.append(_instance_xform(radius_m, tu, tz, th, lerpf(1.0, 1.65, fposmod(hid * 19.1, 1.0)), hid * TAU))
						palm_customs.append(Color(float(int(hid * 9.0) % 3), hid, 0.0, 0.0))
					else:
						mound_xforms.append(_instance_xform(radius_m, tu, tz, th, lerpf(1.2, 2.2, fposmod(hid * 19.1, 1.0)), hid * TAU))
						mound_customs.append(Color(float(int(hid * 9.0) % 3), hid, 0.0, 0.0))

	# 2000s Summer Tropical coastal palm groves along golden beaches & boardwalk piers into the turquoise bay
	_scatter_tropical_coast_palms(heightmap, radius_m, prom_u, prom_z * scale_factor, rail_corridor, palm_xforms, palm_customs, rng)
	_build_tropical_marina_piers(st_bldg, city_halos, heightmap, radius_m, prom_u, prom_z * scale_factor, rail_corridor, rng)

	# Tokyo-Tower-style orange & white beacon spire landmark overlooking Promenade Bay
	_build_tokyo_spire(st_bldg, city_halos, radius_m, prom_u + 0.085, (prom_z - 3.6) * scale_factor, 1.60 * scale_factor)

	# Style-specific iconic landmarks & urban generation:
	#   FRUTIGER_TOKYO  : Organic coastal skyline (sleek octagonal/rounded glass towers along the water,
	#                     Don Davis suspension bridge across the bay, inland left as forest & farmland)
	#   COMMERCIAL_NEON : NYC-style rotated street grids, dense Manhattan stepped towers & glowing holo-ad billboards
	var is_frutiger := (style == StationTheme.Style.FRUTIGER_TOKYO)
	var is_commercial := (style == StationTheme.Style.COMMERCIAL_NEON)
	if is_frutiger:
		_build_suspension_bridge(st_bldg, city_halos, heightmap, radius_m, prom_u, prom_z * scale_factor)
		_build_frutiger_coastal_skyline(st_bldg, city_halos, heightmap, radius_m, prom_u, prom_z * scale_factor, rail_corridor, palm_xforms, palm_customs, rng)
	elif is_commercial:
		_build_commercial_nyc_grid(st_bldg, st_road, st_line, city_halos, parent, heightmap, radius_m, districts, prom_u, prom_z * scale_factor, rail_corridor, rng)

	# Build each urban district (skipped for FRUTIGER_TOKYO inland squares & COMMERCIAL_NEON which uses rotated NYC grids)
	for d in ([] if (is_frutiger or is_commercial) else districts):
		var cu := float(d["u"])
		var cz_m := float(d["z"]) * scale_factor
		var u_half := float(d["u_half"])
		var z_half_m := float(d["z_half"]) * scale_factor
		var h_m := float(d["pad_h"]) * scale_factor
		var is_dt := bool(d["is_downtown"])
		var pal_idx := int(d["palette_idx"])

		var w_arc_m := u_half * 2.0 * (radius_m - h_m)
		var l_z_m := z_half_m * 2.0
		var nu := maxi(2, int(floor(w_arc_m / BLOCK_M)))
		var nz := maxi(2, int(floor(l_z_m / BLOCK_M)))
		var du_block := (w_arc_m / float(nu)) / (radius_m - h_m)
		var dz_block_m := l_z_m / float(nz)

		var u_start := cu - 0.5 * float(nu) * du_block
		var z_start_m := cz_m - 0.5 * float(nz) * dz_block_m

		var prom_z_m := prom_z * scale_factor
		const HUB_CLEAR_R := 120.0

		var ground: TownGround = d.get("ground", null)
		var corners := PackedFloat32Array()   # street corner heights, row by row along the axis
		var zone_rng := RandomNumberGenerator.new()
		zone_rng.seed = hash([seed_val, d["name"]])
		if ground != null:
			for j in range(nz + 1):
				for i in range(nu + 1):
					corners.append(ground.height((u_start + float(i) * du_block - cu) * radius_m, z_start_m + float(j) * dz_block_m - cz_m))
			_build_terraces(st_road, st_line, st_lawn, radius_m, corners, nu, nz, u_start, du_block, z_start_m, dz_block_m)

		# Streets along U (running circumferentially), clipped outside the Starport Hub + Ring Road
		for j in range(nz + 1):
			var z_st_m := z_start_m + float(j) * dz_block_m
			var rtype := "arterial" if (j == 0 or j == nz or j % 2 == 0) else "collector"
			var half_w := 6.5 if rtype == "arterial" else 4.5
			var u_end := u_start + float(nu) * du_block
			var dz_p := absf(z_st_m - prom_z_m)
			if ground != null:
				pass  # drawn with the terraces
			elif dz_p < HUB_CLEAR_R and absf(NagaiTerrain.wrap_u_diff(cu, prom_u)) * (radius_m - h_m) < w_arc_m * 0.6 + HUB_CLEAR_R:
				var du_excl := sqrt(maxf(0.0, HUB_CLEAR_R * HUB_CLEAR_R - dz_p * dz_p)) / (radius_m - h_m)
				var u_gap0 := prom_u - du_excl
				var u_gap1 := prom_u + du_excl
				if u_start < u_gap0:
					_add_ribbon_u(st_road, st_line, radius_m, u_start, minf(u_end, u_gap0), z_st_m, h_m, half_w, 1.8, rtype, maxi(2, int(ceil((minf(u_end, u_gap0) - u_start) / du_block)) * 2))
				if u_end > u_gap1:
					_add_ribbon_u(st_road, st_line, radius_m, maxf(u_start, u_gap1), u_end, z_st_m, h_m, half_w, 1.8, rtype, maxi(2, int(ceil((u_end - maxf(u_start, u_gap1)) / du_block)) * 2))
			else:
				_add_ribbon_u(st_road, st_line, radius_m, u_start, u_end, z_st_m, h_m, half_w, 1.8, rtype, nu * 2)

			# Boulevard palm trees along arterials
			if rtype == "arterial":
				for p_idx in range(nu * 3):
					var pu := lerpf(u_start, u_end, (float(p_idx) + 0.5) / float(nu * 3))
					if absf(NagaiTerrain.wrap_u_diff(pu, prom_u)) * (radius_m - h_m) < 108.0 and dz_p < 108.0:
						continue
					for side: float in [-1.0, 1.0]:
						if rng.randf() < 0.72:
							var palm_z := z_st_m + side * (half_w + 1.2)
							var palm_h := h_m if ground == null else _street_height(corners, nu, j, float(p_idx) + 0.5, 3.0)
							var palm_xf := _instance_xform(radius_m, pu, palm_z, palm_h, rng.randf_range(0.85, 1.25), rng.randf() * TAU)
							var palm_col := Color(3.0 if rng.randf() < 0.7 else 1.0, rng.randf(), 0.0, 0.0)
							if _corridor_hits_point(rail_corridor, NagaiTerrain.wrap_u_diff(pu, prom_u) * (radius_m - h_m), palm_z - prom_z_m, RAIL_PALM_CLEAR_M):
								continue
							palm_xforms.append(palm_xf)
							palm_customs.append(palm_col)

		# Streets along Z (running axially), clipped outside the Starport Hub + Ring Road
		for i in range(nu + 1):
			var u_st := u_start + float(i) * du_block
			var rtype := "arterial" if (i == 0 or i == nu or i % 2 == 0) else "collector"
			var half_w := 6.5 if rtype == "arterial" else 4.5
			var z_end_m := z_start_m + float(nz) * dz_block_m
			var dx_p := absf(NagaiTerrain.wrap_u_diff(u_st, prom_u)) * (radius_m - h_m)
			if ground != null:
				continue  # drawn with the terraces
			if dx_p < HUB_CLEAR_R:
				var dz_excl := sqrt(maxf(0.0, HUB_CLEAR_R * HUB_CLEAR_R - dx_p * dx_p))
				var z_gap0 := prom_z_m - dz_excl
				var z_gap1 := prom_z_m + dz_excl
				if z_start_m < z_gap0:
					_add_ribbon_z(st_road, st_line, radius_m, u_st, z_start_m, minf(z_end_m, z_gap0), h_m, half_w, 1.8, rtype)
				if z_end_m > z_gap1:
					_add_ribbon_z(st_road, st_line, radius_m, u_st, maxf(z_start_m, z_gap1), z_end_m, h_m, half_w, 1.8, rtype)
			else:
				_add_ribbon_z(st_road, st_line, radius_m, u_st, z_start_m, z_end_m, h_m, half_w, 1.8, rtype)

		# City blocks: buildings, konbini, towers, pools & garden mounds
		for j in range(nz):
			for i in range(nu):
				var bu0 := u_start + float(i) * du_block
				var bu1 := bu0 + du_block
				var bz0 := z_start_m + float(j) * dz_block_m
				var bz1 := bz0 + dz_block_m
				var buc := 0.5 * (bu0 + bu1)
				var bzc := 0.5 * (bz0 + bz1)

				# Keep circular Starport Hub + 112m Ring Road clear of city blocks
				var dist_prom := Vector2(
					NagaiTerrain.wrap_u_diff(buc, prom_u) * (radius_m - h_m),
					bzc - prom_z * scale_factor
				).length()
				if dist_prom < 146.0:
					continue

				var du_pad := 10.5 / (radius_m - h_m)
				var dz_pad := 10.5
				var iu0 := bu0 + du_pad
				var iu1 := bu1 - du_pad
				var iz0 := bz0 + dz_pad
				var iz1 := bz1 - dz_pad
				if iu1 <= iu0 or iz1 <= iz0:
					continue

				# Subdivide block into 2x2 lots
				var umid := 0.5 * (iu0 + iu1)
				var zmid := 0.5 * (iz0 + iz1)
				var gap_u := 2.5 / (radius_m - h_m)
				var gap_z := 2.5
				var lots := [
					[iu0, umid - gap_u, iz0, zmid - gap_z],
					[umid + gap_u, iu1, iz0, zmid - gap_z],
					[iu0, umid - gap_u, zmid + gap_z, iz1],
					[umid + gap_u, iu1, zmid + gap_z, iz1],
				]

				var dist_center := Vector2(
					NagaiTerrain.wrap_u_diff(buc, cu) * (radius_m - h_m),
					bzc - cz_m
				).length()
				var zone := Zone.MIXED
				var b_h := h_m   # height of this block
				if ground != null:
					b_h = _block_height(corners, nu, i, j)
					zone = _zone_of(heightmap, ground, zone_rng, buc, bzc, (buc - cu) * radius_m, bzc - cz_m, dist_center)
				var core := is_dt and dist_center < 260.0 and zone != Zone.HILL
				if zone == Zone.PARK:
					_add_park(zone_rng, radius_m, iu0, iu1, iz0, iz1, b_h, palm_xforms, palm_customs, mound_xforms, mound_customs)
					continue

				for lot in lots:
					var lu0: float = lot[0]
					var lu1: float = lot[1]
					var lz0: float = lot[2]
					var lz1: float = lot[3]
					var st_lot := st_bldg
					var lot_halos := city_halos
					var lot_mounds := mound_xforms
					var lot_mound_cols := mound_customs
					if _corridor_hits_rect(
						rail_corridor,
						NagaiTerrain.wrap_u_diff(lu0, prom_u) * (radius_m - b_h),
						NagaiTerrain.wrap_u_diff(lu1, prom_u) * (radius_m - b_h),
						lz0 - prom_z_m, lz1 - prom_z_m, RAIL_LOT_CLEAR_M
					):
						# Cleared for the rail line: same random draws, result thrown away
						st_lot = SurfaceTool.new()
						st_lot.begin(Mesh.PRIMITIVE_TRIANGLES)
						lot_halos = [] as Array[Dictionary]
						lot_mounds = [] as Array[Transform3D]
						lot_mound_cols = [] as Array[Color]
					var bid := rng.randf()
					var cols := _lot_palette(rng, pal_idx)
					var wall_c: Color = cols[0]
					var trim_c: Color = cols[1]
					var civic_c: Color = CIVIC_ACCENTS[rng.randi() % CIVIC_ACCENTS.size()]

					var roll := _zone_roll(zone, rng.randf())
					if core and roll < 0.62:
						# Downtown Syd Mead / Federation arcology tower: colonnade podium + chamfered/stepped shaft + HVAC/water tower + neon alley signage
						var storeys := rng.randi_range(9, 20)
						var bh := float(storeys) * STOREY_M
						var inset_u := (lu1 - lu0) * 0.11
						var inset_z := (lz1 - lz0) * 0.11
						# Ground-floor commercial podium + corner colonnade piers
						_add_bldg_box(st_lot, radius_m, lu0, lu1, lz0, lz1, b_h - 2.0, b_h + 5.0, 2.0, bid, NAGAI_WHITE, HVAC_SLATE)
						var col_du := 0.85 / (radius_m - b_h)
						for cu_p: float in [lu0 - col_du * 0.6, lu1 + col_du * 0.6]:
							for cz_p: float in [lz0 - 0.5, lz1 + 0.5]:
								_add_bldg_box(st_lot, radius_m, cu_p - col_du, cu_p + col_du, cz_p - 0.85, cz_p + 0.85, b_h - 0.5, b_h + 5.2, 6.0, bid, NAGAI_WHITE, NAGAI_WHITE)
						# Backlit street-level neon signage in shadowed alleys
						var sign_du := (lu1 - lu0) * 0.24
						var sign_uc := 0.5 * (lu0 + lu1)
						_add_bldg_box(st_lot, radius_m, sign_uc - sign_du, sign_uc + sign_du, lz0 - 0.45, lz0 + 0.15, b_h + 3.4, b_h + 4.7, 5.0, bid, civic_c, civic_c)

						# Main tower shaft (chamfered corners or L-stepped massing)
						var use_chamfer := (rng.randf() < 0.65)
						if use_chamfer:
							_add_chamfered_bldg(st_lot, radius_m, lu0 + inset_u, lu1 - inset_u, lz0 + inset_z, lz1 - inset_z, b_h + 5.0, b_h + bh, 0.16, 3.0, bid, wall_c, HVAC_SLATE)
						else:
							_add_bldg_box(st_lot, radius_m, lu0 + inset_u, lu1 - inset_u, lz0 + inset_z, lz1 - inset_z, b_h + 5.0, b_h + bh * 0.72, 3.0, bid, wall_c, HVAC_SLATE)
							_add_bldg_box(st_lot, radius_m, lu0 + inset_u * 1.4, lu1 - inset_u * 1.1, lz0 + inset_z * 1.1, lz1 - inset_z * 1.5, b_h + bh * 0.72, b_h + bh, 3.0, bid, wall_c, HVAC_SLATE)

						# Mid-tower Federation civic accent collar
						var collar_h := b_h + bh * 0.55
						_add_bldg_box(st_lot, radius_m, lu0 + inset_u * 0.65, lu1 - inset_u * 0.65, lz0 + inset_z * 0.65, lz1 - inset_z * 0.65, collar_h, collar_h + 1.15, 6.0, bid, civic_c, NAGAI_WHITE)
						# Projecting top roof cornice
						_add_bldg_box(st_lot, radius_m, lu0 + inset_u * 0.5, lu1 - inset_u * 0.5, lz0 + inset_z * 0.5, lz1 - inset_z * 0.5, b_h + bh - 0.8, b_h + bh + 0.4, 6.0, bid, NAGAI_WHITE, HVAC_SLATE)
						if rng.randf() < 0.65:
							var fin_h0 := b_h + bh * 0.28
							var fin_h1 := b_h + bh * 0.42
							var fin_u := (lu1 - lu0) * 0.30
							_add_bldg_box(st_lot, radius_m, lu0 + fin_u, lu1 - fin_u, lz0 - 0.6, lz1 + 0.6, fin_h0, fin_h1, 6.0, bid, civic_c, NAGAI_WHITE)
						# Darker mechanical setback penthouse + rooftop water tower & comms mast
						var ph_u := (lu1 - lu0) * 0.24
						var ph_z := (lz1 - lz0) * 0.24
						_add_bldg_box(st_lot, radius_m, lu0 + ph_u, lu1 - ph_u, lz0 + ph_z, lz1 - ph_z, b_h + bh, b_h + bh + 5.8, 3.0, bid, HVAC_SLATE, HVAC_DARK)
						var bc_u := 0.5 * (lu0 + lu1)
						var bc_z := 0.5 * (lz0 + lz1)
						_add_water_tower_and_comms(st_lot, radius_m, bc_u - (lu1 - lu0) * 0.08, bc_z, b_h + bh + 5.8, bid, rng)
						# Blinking red aviation beacon + glow halo + rooftop neon billboard
						var du_b := 0.7 / (radius_m - b_h - bh)
						_add_bldg_box(st_lot, radius_m, bc_u - du_b, bc_u + du_b, bc_z - 0.7, bc_z + 0.7, b_h + bh + 5.8, b_h + bh + 7.4, 4.0, bid, Color.RED, Color.RED)
						lot_halos.append({
							"pos": _map_cyl_m(radius_m, bc_u, bc_z, b_h + bh + 7.2),
							"size": 7.5,
							"color": Color(1.0, 0.22, 0.16, 0.85),
							"pulse_speed": 2.6,
							"phase": bid * TAU,
						})
						if rng.randf() < 0.55:
							var bb_du := (lu1 - lu0) * 0.28
							_add_bldg_box(st_lot, radius_m, bc_u - bb_du, bc_u + bb_du, lz0 + inset_z, lz0 + inset_z + 0.9, b_h + bh + 1.0, b_h + bh + 4.8, 5.0, bid, civic_c, civic_c)
					elif roll < 0.30:
						# 80s Shop / Konbini with projecting awning, neon fascia & dark rooftop HVAC
						var bh := float(rng.randi_range(1, 2)) * STOREY_M
						_add_bldg_box(st_lot, radius_m, lu0, lu1, lz0, lz1, b_h - 2.0, b_h + bh, 2.0, bid, NAGAI_WHITE, HVAC_SLATE)
						var du_aw := 1.1 / (radius_m - b_h)
						_add_bldg_box(st_lot, radius_m, lu0 - du_aw, lu1 + du_aw, lz0 - 1.1, lz1 + 1.1, b_h + 3.0, b_h + 3.45, 6.0, bid, civic_c, civic_c)
						_add_bldg_box(st_lot, radius_m, lu0 - 0.3 / (radius_m - b_h), lu1 + 0.3 / (radius_m - b_h), lz0 - 0.3, lz1 + 0.3, b_h + bh - 0.9, b_h + bh, 5.0, bid, trim_c, trim_c)
						# Darker rooftop HVAC unit
						var hvac_u := 0.5 * (lu0 + lu1)
						var hvac_z := 0.5 * (lz0 + lz1)
						var du_hv := 1.9 / (radius_m - b_h - bh)
						_add_bldg_box(st_lot, radius_m, hvac_u - du_hv, hvac_u + du_hv, hvac_z - 1.9, hvac_z + 1.9, b_h + bh, b_h + bh + 1.4, 6.0, bid, HVAC_SLATE, HVAC_DARK)
					elif roll < 0.68:
						# Mid-rise arcology apartments with setbacks, colonnade awning & rooftop mechanical penthouse
						var storeys := rng.randi_range(3, 6)
						var bh := float(storeys) * STOREY_M
						_add_bldg_box(st_lot, radius_m, lu0, lu1, lz0, lz1, b_h - 2.0, b_h + bh, 1.0, bid, wall_c, HVAC_SLATE)
						# Ground-floor entry canopy
						var du_c := 0.9 / (radius_m - b_h)
						_add_bldg_box(st_lot, radius_m, lu0 - du_c, lu1 + du_c, lz0 - 0.9, lz1 + 0.9, b_h + 3.2, b_h + 3.6, 6.0, bid, NAGAI_WHITE, NAGAI_WHITE)
						# Horizontal civic balcony / sunshade slab mid-building
						if storeys >= 4:
							var bal_h := b_h + STOREY_M * 2.0
							var du_b2 := 0.65 / (radius_m - bal_h)
							_add_bldg_box(st_lot, radius_m, lu0 - du_b2, lu1 + du_b2, lz0 - 0.65, lz1 + 0.65, bal_h, bal_h + 0.45, 6.0, bid, civic_c, NAGAI_WHITE)
						# Projecting top roof cornice
						var du_top := 0.55 / (radius_m - b_h - bh)
						_add_bldg_box(st_lot, radius_m, lu0 - du_top, lu1 + du_top, lz0 - 0.55, lz1 + 0.55, b_h + bh - 0.5, b_h + bh + 0.2, 6.0, bid, NAGAI_WHITE, HVAC_SLATE)
						if storeys >= 5:
							var st_u := (lu1 - lu0) * 0.18
							var st_z := (lz1 - lz0) * 0.18
							_add_chamfered_bldg(st_lot, radius_m, lu0 + st_u, lu1 - st_u, lz0 + st_z, lz1 - st_z, b_h + bh + 0.2, b_h + bh + STOREY_M, 0.15, 1.0, bid, trim_c, HVAC_SLATE)
						# Darker rooftop mechanical penthouse & water tank
						var sol_u0 := lu0 + (lu1 - lu0) * 0.25
						var sol_u1 := lu0 + (lu1 - lu0) * 0.75
						var sol_z0 := lz0 + (lz1 - lz0) * 0.25
						var sol_z1 := lz0 + (lz1 - lz0) * 0.75
						_add_bldg_box(st_lot, radius_m, sol_u0, sol_u1, sol_z0, sol_z1, b_h + bh, b_h + bh + 1.5, 6.0, bid, HVAC_SLATE, HVAC_DARK)
						if rng.randf() < 0.45:
							_add_water_tower_and_comms(st_lot, radius_m, 0.5 * (lu0 + lu1), 0.5 * (lz0 + lz1), b_h + bh + 1.5, bid, rng)
					else:
						# Suburban pitched-roof house + Nagai turquoise swimming pool + garden mounds
						var hx0 := lu0 + (lu1 - lu0) * 0.12
						var hx1 := lu0 + (lu1 - lu0) * 0.56
						var hz0 := lz0 + (lz1 - lz0) * 0.12
						var hz1 := lz0 + (lz1 - lz0) * 0.60
						var bh := float(rng.randi_range(1, 2)) * STOREY_M
						_add_pitched_house(st_lot, radius_m, hx0, hx1, hz0, hz1, b_h, b_h + bh, bid, wall_c, trim_c)
						# Turquoise pool in yard
						var px0 := lu0 + (lu1 - lu0) * 0.62
						var px1 := lu0 + (lu1 - lu0) * 0.92
						var pz0 := lz0 + (lz1 - lz0) * 0.35
						var pz1 := lz0 + (lz1 - lz0) * 0.85
						_add_bldg_box(st_lot, radius_m, px0, px1, pz0, pz1, b_h + 0.28, b_h + 0.55, 6.0, bid, POOL_COPING, POOL_WATER)
						# Clipped Nagai garden mound
						lot_mounds.append(_instance_xform(radius_m, 0.5 * (lu0 + lu1), lz0 + (lz1 - lz0) * 0.82, b_h, rng.randf_range(0.7, 1.15), rng.randf() * TAU))
						lot_mound_cols.append(Color(float(rng.randi_range(0, 2)), rng.randf(), 0.0, 0.0))

	# Circular Starport Ring Road (R=96m) + 4 Cardinal Avenues + Connecting Sprawl
	_build_starport_ring_road(st_road, st_line, palm_xforms, palm_customs, radius_m, prom_u, prom_z * scale_factor, 160.0, rng, rail_corridor)

	# Commit Road & Viaduct mesh
	var road_mat := ShaderMaterial.new()
	road_mat.shader = load("res://shaders/nagai_road.gdshader")
	road_mat.set_shader_parameter("radius_m", radius_m)
	var road_mi := MeshInstance3D.new()
	road_mi.name = "NagaiRoadsAndViaducts"
	road_mi.mesh = st_road.commit()
	road_mi.material_override = road_mat
	parent.add_child(road_mi)
	road_mi.create_trimesh_collision()

	# Commit Road Paint Lines mesh
	var line_mat := ShaderMaterial.new()
	line_mat.shader = load("res://shaders/nagai_road_line.gdshader")
	var line_mi := MeshInstance3D.new()
	line_mi.name = "NagaiRoadLines"
	line_mi.mesh = st_line.commit()
	line_mi.material_override = line_mat
	parent.add_child(line_mi)

	# Commit the lawns of the terraced blocks
	var lawn_mat := ShaderMaterial.new()
	lawn_mat.shader = load("res://shaders/nagai_ground.gdshader")
	lawn_mat.set_shader_parameter("radius_m", radius_m)
	NagaiTerrain.apply_photo_textures(lawn_mat)
	var lawn_mi := MeshInstance3D.new()
	lawn_mi.name = "NagaiTerraces"
	lawn_mi.mesh = st_lawn.commit()
	lawn_mi.material_override = lawn_mat
	parent.add_child(lawn_mi)
	if lawn_mi.mesh.get_surface_count() > 0:
		lawn_mi.create_trimesh_collision()

	# Commit Nagai Buildings mesh with 2000s Screaming Brain photo-sourced masonry/concrete/roof textures
	var bldg_mat := ShaderMaterial.new()
	bldg_mat.shader = load("res://shaders/nagai_building.gdshader")
	const SBS_BASE := "res://assets/textures/SBS Textures/"
	var bldg_tex := {
		"tex_brick": SBS_BASE + "SBS - Tiny Texture Pack - 256x256/256x256/Bricks/Bricks_05-256x256.png",
		"tex_wall": SBS_BASE + "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_03-512x512.png",
		"tex_roof_tile": SBS_BASE + "SBS - Tiny Texture Pack - 256x256/256x256/Roofs/Roofs_05-256x256.png",
		"tex_roof_flat": SBS_BASE + "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_07-512x512.png",
	}
	var bldg_tex_ok := true
	for tk: String in bldg_tex.keys():
		var tp: String = bldg_tex[tk]
		if ResourceLoader.exists(tp):
			bldg_mat.set_shader_parameter(tk, load(tp))
		else:
			bldg_tex_ok = false
	bldg_mat.set_shader_parameter("has_photo_tex", bldg_tex_ok)
	if is_commercial:
		bldg_mat.set_shader_parameter("night", 0.58)
	var bldg_mi := MeshInstance3D.new()
	bldg_mi.name = "NagaiCityBuildings"
	bldg_mi.mesh = st_bldg.commit()
	bldg_mi.material_override = bldg_mat
	parent.add_child(bldg_mi)
	bldg_mi.create_trimesh_collision()

	# The land-cover texture goes on the terrain and the terraced lawns, which both exist by now
	cover.apply_to(parent, heightmap)

	# Commit Foliage MultiMeshes + grounded blob shadows
	var foliage_mat := ShaderMaterial.new()
	foliage_mat.shader = load("res://shaders/nagai_foliage.gdshader")

	if palm_xforms.size() > 0:
		var mm_palm := MultiMesh.new()
		mm_palm.transform_format = MultiMesh.TRANSFORM_3D
		mm_palm.use_custom_data = true
		mm_palm.mesh = _make_palm_mesh()
		mm_palm.instance_count = palm_xforms.size()
		for idx in range(palm_xforms.size()):
			mm_palm.set_instance_transform(idx, palm_xforms[idx])
			mm_palm.set_instance_custom_data(idx, palm_customs[idx])
		var palm_mmi := MultiMeshInstance3D.new()
		palm_mmi.name = "NagaiPalms"
		palm_mmi.multimesh = mm_palm
		palm_mmi.material_override = foliage_mat
		parent.add_child(palm_mmi)

		var palm_sh := _shadow_xforms_from_instances(palm_xforms, 6.2, 0.12)
		var palm_alphas: Array[float] = []
		palm_alphas.resize(palm_sh.size())
		palm_alphas.fill(0.42)
		GlowHaloLib.build_blob_shadows(parent, "NagaiPalmShadows", palm_sh, palm_alphas)

	if mound_xforms.size() > 0:
		var mm_mound := MultiMesh.new()
		mm_mound.transform_format = MultiMesh.TRANSFORM_3D
		mm_mound.use_custom_data = true
		mm_mound.mesh = _make_mound_mesh()
		mm_mound.instance_count = mound_xforms.size()
		for idx in range(mound_xforms.size()):
			mm_mound.set_instance_transform(idx, mound_xforms[idx])
			mm_mound.set_instance_custom_data(idx, mound_customs[idx])
		var mound_mmi := MultiMeshInstance3D.new()
		mound_mmi.name = "NagaiGardenMounds"
		mound_mmi.multimesh = mm_mound
		mound_mmi.material_override = foliage_mat
		parent.add_child(mound_mmi)

		var mound_sh := _shadow_xforms_from_instances(mound_xforms, 5.6, 0.10)
		var mound_alphas: Array[float] = []
		mound_alphas.resize(mound_sh.size())
		mound_alphas.fill(0.36)
		GlowHaloLib.build_blob_shadows(parent, "NagaiMoundShadows", mound_sh, mound_alphas)

	# Dreamcast additive glow halos for Tokyo Spire & downtown beacons
	GlowHaloLib.build_halos(parent, "NagaiCityHalos", city_halos)

	# Animated hover-traffic on the 96m Starport Ring Road & Axial Shuto Expressway
	var traffic := NagaiTraffic.create(radius_m, prom_u, prom_z * scale_factor, scale_factor, seed_val, roads)
	parent.add_child(traffic)


## Scatter lush 2000s summer tropical palm groves along golden beaches & coastal headlands (clearing the rail line).
static func _scatter_tropical_coast_palms(
	hm: StationHeightmap,
	radius_m: float,
	prom_u: float,
	prom_z_m: float,
	rail_corridor: PackedVector2Array,
	palm_xforms: Array[Transform3D],
	palm_customs: Array[Color],
	rng: RandomNumberGenerator
) -> void:
	var sea := StationHeightmap.SEA_M
	# Sample coastal cells along the cylinder, denser near Promenade Bay & the rail viaduct shore
	for j in range(12, StationHeightmap.Z_SEGS - 12, 2):
		var z := hm.z_at(j)
		var near_prom := absf(z - prom_z_m) < 4200.0
		var u_step := 2 if near_prom else 4
		for i in range(0, StationHeightmap.U_SEGS, u_step):
			var u := hm.u_at(i)
			var h := hm.height_at(u, z)
			if h < sea + 1.8 or h > sea + 22.0:
				continue
			# Require nearby sea so palms cluster naturally on beaches & coves
			var near_sea := (
				hm.height_at(u + 0.014, z) < sea + 0.5
				or hm.height_at(u - 0.014, z) < sea + 0.5
				or hm.height_at(u, z + 75.0) < sea + 0.5
				or hm.height_at(u, z - 75.0) < sea + 0.5
			)
			if not near_sea:
				continue
			var count := rng.randi_range(2, 4) if near_prom else rng.randi_range(1, 2)
			for _c in count:
				var pu := u + rng.randf_range(-0.006, 0.006)
				var pz := z + rng.randf_range(-28.0, 28.0)
				var ph := hm.height_at(pu, pz)
				if ph < sea + 1.2 or ph > sea + 26.0:
					continue
				var s_rel := NagaiTerrain.wrap_u_diff(pu, prom_u) * (radius_m - ph)
				if _corridor_hits_point(rail_corridor, s_rel, pz - prom_z_m, RAIL_PALM_CLEAR_M + 4.0):
					continue
				palm_xforms.append(_instance_xform(radius_m, pu, pz, ph, rng.randf_range(1.15, 1.95), rng.randf() * TAU))
				palm_customs.append(Color(float(rng.randi_range(0, 2)), rng.randf(), 0.0, 0.0))


## Build sunny tropical boardwalk piers & resort cabanas jutting out into the turquoise bay near Promenade Bay.
static func _build_tropical_marina_piers(
	st_bldg: SurfaceTool,
	city_halos: Array[Dictionary],
	hm: StationHeightmap,
	radius_m: float,
	prom_u: float,
	prom_z_m: float,
	rail_corridor: PackedVector2Array,
	rng: RandomNumberGenerator
) -> void:
	var sea := StationHeightmap.SEA_M
	var wood_deck := Color(0.76, 0.60, 0.40)
	var piling_col := Color(0.36, 0.30, 0.24)
	var cabana_cols := [Color(0.96, 0.46, 0.34), Color(0.16, 0.80, 0.82), Color(0.98, 0.78, 0.24)]
	var placed := 0
	for k in range(18):
		if placed >= 4:
			break
		var u := prom_u + rng.randf_range(-0.22, 0.22)
		var z := prom_z_m + rng.randf_range(-1600.0, 2600.0)
		var h0 := hm.height_at(u, z)
		if h0 < sea + 1.0 or h0 > sea + 12.0:
			continue
		# Find a sea direction (+Z or -Z) where water opens up
		var dir_z := 1.0 if hm.height_at(u, z + 110.0) < sea - 2.0 else (-1.0 if hm.height_at(u, z - 110.0) < sea - 2.0 else 0.0)
		if dir_z == 0.0:
			continue
		var s_rel := NagaiTerrain.wrap_u_diff(u, prom_u) * (radius_m - sea)
		if _corridor_hits_point(rail_corridor, s_rel, z - prom_z_m, 45.0):
			continue
		var pier_len := 72.0
		var z_a := z if dir_z > 0.0 else z - pier_len
		var z_b := z + pier_len if dir_z > 0.0 else z
		var hw_u := 5.5 / (radius_m - sea)
		var deck_h := sea + 3.2
		# Main boardwalk deck + pilings
		_add_bldg_box(st_bldg, radius_m, u - hw_u, u + hw_u, z_a, z_b, deck_h - 0.8, deck_h, 6.0, 0.33 + float(placed) * 0.1, wood_deck, wood_deck)
		for p_i in range(5):
			var pz := lerpf(z_a + 6.0, z_b - 6.0, float(p_i) / 4.0)
			for side_s: float in [-1.0, 1.0]:
				var pu := u + side_s * hw_u * 0.82
				var pdu := 0.55 / (radius_m - sea)
				_add_bldg_box(st_bldg, radius_m, pu - pdu, pu + pdu, pz - 0.55, pz + 0.55, sea - 14.0, deck_h - 0.6, 6.0, 0.4, piling_col, piling_col)
		# End pavilion cabana + warm resort lantern halo
		var z_end := z_b - 8.0 if dir_z > 0.0 else z_a + 8.0
		var cdu := 4.8 / (radius_m - deck_h)
		var cab_c: Color = cabana_cols[placed % cabana_cols.size()]
		_add_bldg_box(st_bldg, radius_m, u - cdu, u + cdu, z_end - 5.0, z_end + 5.0, deck_h, deck_h + 3.6, 2.0, 0.5 + float(placed) * 0.1, NAGAI_WHITE, cab_c)
		_add_bldg_box(st_bldg, radius_m, u - cdu * 1.18, u + cdu * 1.18, z_end - 6.0, z_end + 6.0, deck_h + 3.5, deck_h + 4.3, 6.0, 0.5, cab_c, cab_c)
		city_halos.append({
			"pos": _map_cyl_m(radius_m, u, z_end, deck_h + 5.6),
			"size": 9.0,
			"color": Color(1.0, 0.82, 0.42, 0.88),
			"pulse_speed": 1.1,
			"phase": float(placed) * 1.4,
		})
		placed += 1


## Don Davis O'Neill Cylinder Suspension Bridge spanning the turquoise bay near Promenade Bay.
static func _build_suspension_bridge(
	st_bldg: SurfaceTool,
	city_halos: Array[Dictionary],
	hm: StationHeightmap,
	radius_m: float,
	prom_u: float,
	prom_z_m: float
) -> void:
	var sea := StationHeightmap.SEA_M
	# Span across the bay spinward/fore of Promenade Bay
	var z_br := prom_z_m + 950.0
	var u_a := prom_u - 0.14
	var u_b := prom_u + 0.18
	var deck_h := sea + 52.0
	var span_segs := 28
	var deck_hw := 9.0
	var white_col := Color(0.94, 0.96, 0.98)
	var cable_col := Color(0.24, 0.56, 0.88)
	var road_col := Color(0.24, 0.27, 0.32)
	# Bridge deck ribbon across the bay
	for i in range(span_segs):
		var ua := lerpf(u_a, u_b, float(i) / float(span_segs))
		var ub := lerpf(u_a, u_b, float(i + 1) / float(span_segs))
		var arch := sin(float(i) / float(span_segs) * PI) * 14.0
		_add_bldg_box(st_bldg, radius_m, ua, ub, z_br - deck_hw, z_br + deck_hw, deck_h + arch - 2.6, deck_h + arch, 6.0, 0.77, white_col, road_col)
	# Twin soaring H-pylon suspension towers + sweeping parabolic main cables + vertical suspenders
	var u_t1 := lerpf(u_a, u_b, 0.28)
	var u_t2 := lerpf(u_a, u_b, 0.72)
	var tower_top := deck_h + 155.0
	var leg_du := 3.2 / (radius_m - deck_h)
	for ut: float in [u_t1, u_t2]:
		for sz: float in [-11.5, 11.5]:
			_add_bldg_box(st_bldg, radius_m, ut - leg_du, ut + leg_du, z_br + sz - 2.8, z_br + sz + 2.8, sea - 18.0, tower_top, 6.0, 0.78, white_col, white_col)
		for ch: float in [deck_h + 48.0, deck_h + 102.0, tower_top - 6.0]:
			_add_bldg_box(st_bldg, radius_m, ut - leg_du * 0.85, ut + leg_du * 0.85, z_br - 11.5, z_br + 11.5, ch - 3.5, ch + 3.5, 6.0, 0.78, cable_col, white_col)
		city_halos.append({
			"pos": _map_cyl_m(radius_m, ut, z_br, tower_top + 6.0),
			"size": 16.0,
			"color": Color(1.0, 0.28, 0.20, 0.92),
			"pulse_speed": 2.0,
			"phase": ut * 5.0,
		})
	# Sweeping main cables + vertical suspender hangers
	for i in range(span_segs):
		var t0 := float(i) / float(span_segs)
		var t1 := float(i + 1) / float(span_segs)
		var ua := lerpf(u_a, u_b, t0)
		var ub := lerpf(u_a, u_b, t1)
		var sag := func(t: float) -> float:
			if t < 0.28:
				return lerpf(deck_h + 6.0, tower_top - 4.0, pow(t / 0.28, 1.35))
			elif t > 0.72:
				return lerpf(deck_h + 6.0, tower_top - 4.0, pow((1.0 - t) / 0.28, 1.35))
			var mid := (t - 0.5) / 0.22
			return lerpf(deck_h + 24.0, tower_top - 4.0, mid * mid)
		var ha: float = sag.call(t0)
		var hb: float = sag.call(t1)
		var hm_c := 0.5 * (ha + hb)
		for sz: float in [-10.5, 10.5]:
			_add_bldg_box(st_bldg, radius_m, ua, ub, z_br + sz - 0.9, z_br + sz + 0.9, hm_c - 1.0, hm_c + 1.0, 6.0, 0.79, cable_col, cable_col)
			if i % 2 == 1 and hm_c > deck_h + 16.0:
				var sdu := 0.45 / (radius_m - deck_h)
				_add_bldg_box(st_bldg, radius_m, ua - sdu, ua + sdu, z_br + sz - 0.45, z_br + sz + 0.45, deck_h + 8.0, ha, 6.0, 0.79, white_col, white_col)


## FRUTIGER_TOKYO: Organic coastal skyline of sleek rounded/octagonal glass towers concentrated along the shorelines,
## leaving the inland hills as natural forest, rivers, and farmland (no square inland city pads).
static func _build_frutiger_coastal_skyline(
	st_bldg: SurfaceTool,
	city_halos: Array[Dictionary],
	hm: StationHeightmap,
	radius_m: float,
	prom_u: float,
	prom_z_m: float,
	rail_corridor: PackedVector2Array,
	palm_xforms: Array[Transform3D],
	palm_customs: Array[Color],
	rng: RandomNumberGenerator
) -> void:
	var sea := StationHeightmap.SEA_M
	var aero_cols := [
		Color(0.92, 0.96, 0.99),  # glossy aero white
		Color(0.76, 0.91, 0.98),  # sky glass cyan
		Color(0.84, 0.95, 0.92),  # seafoam glass
		Color(0.96, 0.94, 0.88),  # sunlit pearl
	]
	var accent_cols := [
		Color(0.14, 0.76, 0.92),  # Frutiger cyan
		Color(0.16, 0.48, 0.88),  # cobalt
		Color(0.20, 0.82, 0.66),  # emerald aqua
		Color(1.0, 0.68, 0.24),   # warm gold
	]
	# Concentrate coastal clusters near Promenade Bay & scenic coves along the cylinder
	var placed := 0
	for j in range(16, StationHeightmap.Z_SEGS - 16, 3):
		var z := hm.z_at(j)
		var near_prom := absf(z - prom_z_m) < 5200.0
		var u_step := 3 if near_prom else 5
		for i in range(0, StationHeightmap.U_SEGS, u_step):
			var u := hm.u_at(i)
			var h := hm.height_at(u, z)
			if h < sea + 2.5 or h > sea + 75.0:
				continue
			# Must be coastal (within ~260 m of the bay/sea) so the interior stays pure forest & farmland!
			var coastal := (
				hm.height_at(u + 0.068, z) < sea + 1.5
				or hm.height_at(u - 0.068, z) < sea + 1.5
				or hm.height_at(u, z + 260.0) < sea + 1.5
				or hm.height_at(u, z - 260.0) < sea + 1.5
			)
			if not coastal:
				continue
			# Keep clear of Promenade Bay hub & the JET ORBITAL rail corridor
			var du_p := NagaiTerrain.wrap_u_diff(u, prom_u) * (radius_m - h)
			var dz_p := z - prom_z_m
			if du_p * du_p + dz_p * dz_p < 190.0 * 190.0:
				continue
			if _corridor_hits_point(rail_corridor, du_p, dz_p, 48.0):
				continue
			if not near_prom and rng.randf() > 0.58:
				continue

			# Build a cluster of 3-5 sleek octagonal/rounded Frutiger Aero waterfront towers
			var cluster_n := rng.randi_range(3, 5) if near_prom else rng.randi_range(2, 4)
			for _c in cluster_n:
				var tu := u + rng.randf_range(-0.018, 0.018)
				var tz := z + rng.randf_range(-65.0, 65.0)
				var th := hm.height_at(tu, tz)
				if th < sea + 2.0 or th > sea + 80.0:
					continue
				var s_rel := NagaiTerrain.wrap_u_diff(tu, prom_u) * (radius_m - th)
				if _corridor_hits_point(rail_corridor, s_rel, tz - prom_z_m, 42.0):
					continue
				var hw_m := rng.randf_range(14.0, 28.0)
				var hz_m := rng.randf_range(14.0, 28.0)
				var hw_u := hw_m / (radius_m - th)
				var bh := rng.randf_range(48.0, 175.0) if near_prom else rng.randf_range(32.0, 110.0)
				var bid := rng.randf()
				var wc: Color = aero_cols[rng.randi() % aero_cols.size()]
				var ac: Color = accent_cols[rng.randi() % accent_cols.size()]
				# Deep seated podium + sleek octagonal glass tower (0.28 chamfer = rounded Frutiger Aero silhouette!)
				_add_chamfered_bldg(st_bldg, radius_m, tu - hw_u, tu + hw_u, tz - hz_m, tz + hz_m,
					th - 6.0, th + bh, 0.28, 3.0, bid, wc, ac)
				# Stepped crown spire on taller waterfront towers
				if bh > 62.0:
					var cu := hw_u * 0.52
					var cz := hz_m * 0.52
					_add_chamfered_bldg(st_bldg, radius_m, tu - cu, tu + cu, tz - cz, tz + cz,
						th + bh, th + bh + 22.0, 0.30, 3.0, bid, Color(0.95, 0.98, 1.0), ac)
					var sdu := 0.9 / (radius_m - th - bh)
					_add_bldg_box(st_bldg, radius_m, tu - sdu, tu + sdu, tz - 0.9, tz + 0.9,
						th + bh + 22.0, th + bh + 44.0, 6.0, bid, Color(0.95, 0.98, 1.0), ac)
					city_halos.append({
						"pos": _map_cyl_m(radius_m, tu, tz, th + bh + 45.0),
						"size": 10.0,
						"color": Color(0.35, 0.92, 1.0, 0.85),
						"pulse_speed": 1.6,
						"phase": bid * TAU,
					})
				placed += 1


## Rotated 3D building box on the cylinder surface (for NYC-style angled American city grids).
static func _add_rot_bldg_box(
	st: SurfaceTool,
	radius_m: float,
	u_c: float, z_c: float,
	hw_m: float, hz_m: float,
	rot_rad: float,
	h0_m: float, h1_m: float,
	kind: float,
	bldg_id: float,
	wall_col_srgb: Color,
	roof_col_srgb: Color
) -> void:
	var r_base := radius_m - h0_m
	var ca := cos(rot_rad)
	var sa := sin(rot_rad)
	var corners_2d := [
		Vector2(-hw_m, -hz_m), Vector2(hw_m, -hz_m), Vector2(hw_m, hz_m), Vector2(-hw_m, hz_m)
	]
	var pts_b: Array[Vector3] = []
	var pts_t: Array[Vector3] = []
	for c: Vector2 in corners_2d:
		var rx := c.x * ca - c.y * sa
		var rz := c.x * sa + c.y * ca
		var u_p := u_c + rx / r_base
		var z_p := z_c + rz
		pts_b.append(_map_cyl_m(radius_m, u_p, z_p, h0_m))
		pts_t.append(_map_cyl_m(radius_m, u_p, z_p, h1_m))
	var h_m := maxf(0.1, h1_m - h0_m)
	var col_w := Color(wall_col_srgb.r, wall_col_srgb.g, wall_col_srgb.b, bldg_id)
	var col_r := Color(roof_col_srgb.r, roof_col_srgb.g, roof_col_srgb.b, bldg_id)
	var uv2 := Vector2(kind, h_m)
	var roof_uv := Vector2(0.0, -1.0)
	var widths := [hw_m * 2.0, hz_m * 2.0, hw_m * 2.0, hz_m * 2.0]
	for idx in range(4):
		var ni := (idx + 1) % 4
		var w: float = widths[idx]
		_push_bldg_quad(st, pts_b[idx], pts_b[ni], pts_t[ni], pts_t[idx],
			Vector2(0, 0), Vector2(w, 0), Vector2(w, h_m), Vector2(0, h_m), uv2, col_w)
	_push_bldg_quad(st, pts_t[0], pts_t[1], pts_t[2], pts_t[3], roof_uv, roof_uv, roof_uv, roof_uv, uv2, col_r)


## COMMERCIAL_NEON: NYC-style rotated American city grid spanning major boroughs around the cylinder,
## with stepped Manhattan skyscrapers & towering glowing holo-ad billboards, preserving waterways & parks.
static func _build_commercial_nyc_grid(
	st_bldg: SurfaceTool,
	st_road: SurfaceTool,
	st_line: SurfaceTool,
	city_halos: Array[Dictionary],
	parent: Node3D,
	hm: StationHeightmap,
	radius_m: float,
	districts: Array[Dictionary],
	prom_u: float,
	prom_z_m: float,
	rail_corridor: PackedVector2Array,
	rng: RandomNumberGenerator
) -> void:
	var metro_cols := [
		Color(0.36, 0.40, 0.48),  # smoked glass
		Color(0.52, 0.54, 0.58),  # steel concrete
		Color(0.26, 0.32, 0.44),  # deep sapphire curtain wall
		Color(0.62, 0.58, 0.52),  # limestone art-deco
	]
	var neon_cols := [
		Color(0.20, 0.92, 1.0),
		Color(0.98, 0.22, 0.68),
		Color(1.0, 0.72, 0.16),
		Color(0.36, 1.0, 0.64),
	]
	var sea := StationHeightmap.SEA_M
	# Define 6 sprawling NYC-style rotated boroughs around the cylinder (including overlooking Promenade Bay!)
	var boroughs := [
		{"u": prom_u - 0.16, "z": prom_z_m + 3800.0, "rot": 28.0, "half_u": 1400.0, "half_z": 1800.0},
		{"u": prom_u + 0.34, "z": prom_z_m + 2400.0, "rot": -24.0, "half_u": 1300.0, "half_z": 1600.0},
		{"u": prom_u - 0.22, "z": prom_z_m - 1200.0, "rot": 26.0, "half_u": 1400.0, "half_z": 1700.0},
		{"u": prom_u + 0.28, "z": prom_z_m - 2400.0, "rot": -22.0, "half_u": 1300.0, "half_z": 1600.0},
		{"u": prom_u + 1.85, "z": 0.0, "rot": 28.0, "half_u": 1600.0, "half_z": 2400.0},
		{"u": prom_u - 1.95, "z": 1200.0, "rot": -24.0, "half_u": 1600.0, "half_z": 2400.0},
	]
	for b_def: Dictionary in boroughs:
		var cu: float = float(b_def["u"])
		var cz_m: float = float(b_def["z"])
		var grid_rot := deg_to_rad(float(b_def["rot"]))
		var ca := cos(grid_rot)
		var sa := sin(grid_rot)
		var step_m := 115.0
		var nx := int(float(b_def["half_u"]) / step_m)
		var nz := int(float(b_def["half_z"]) / step_m)
		for gx in range(-nx, nx + 1):
			for gz in range(-nz, nz + 1):
				# Leave occasional wide Manhattan avenues & pocket parks
				if (gx % 4 == 0 and gz % 5 == 0):
					continue
				var lx := float(gx) * step_m
				var lz := float(gz) * step_m
				var rx := lx * ca - lz * sa
				var rz := lx * sa + lz * ca
				var bu := cu + rx / (radius_m - sea)
				var bz := cz_m + rz
				var bh0 := hm.height_at(bu, bz)
				if bh0 < sea + 2.5 or bh0 > sea + 95.0:
					continue
				var du_p := NagaiTerrain.wrap_u_diff(bu, prom_u) * (radius_m - bh0)
				var dz_p := bz - prom_z_m
				if du_p * du_p + dz_p * dz_p < 210.0 * 210.0:
					continue
				if _corridor_hits_point(rail_corridor, du_p, dz_p, 52.0):
					continue
				var bid := rng.randf()
				var dist_n := sqrt(pow(float(gx) / maxf(1.0, float(nx)), 2.0) + pow(float(gz) / maxf(1.0, float(nz)), 2.0))
				var is_core := dist_n < 0.55
				var hw := rng.randf_range(22.0, 34.0)
				var hz := rng.randf_range(22.0, 34.0)
				var h_tot := rng.randf_range(115.0, 245.0) if is_core else rng.randf_range(42.0, 118.0)
				var wc: Color = metro_cols[rng.randi() % metro_cols.size()]
				var nc: Color = neon_cols[rng.randi() % neon_cols.size()]
				# Stepped NYC skyscraper massing aligned to the rotated grid!
				_add_rot_bldg_box(st_bldg, radius_m, bu, bz, hw, hz, grid_rot, bh0 - 8.0, bh0 + h_tot * 0.62, 3.0, bid, wc, HVAC_SLATE)
				_add_rot_bldg_box(st_bldg, radius_m, bu, bz, hw * 0.70, hz * 0.70, grid_rot, bh0 + h_tot * 0.62, bh0 + h_tot, 3.0, bid, wc.lightened(0.10), HVAC_DARK)
				# Towering glowing holo-ad billboard strip on commercial avenue blocks!
				if rng.randf() < 0.58:
					_add_rot_bldg_box(st_bldg, radius_m, bu, bz, hw * 0.90, 2.2, grid_rot, bh0 + h_tot * 0.42, bh0 + h_tot * 0.42 + 24.0, 5.0, bid, nc, nc)
				if is_core and rng.randf() < 0.40:
					city_halos.append({
						"pos": _map_cyl_m(radius_m, bu, bz, bh0 + h_tot + 8.0),
						"size": 18.0,
						"color": Color(nc.r, nc.g, nc.b, 0.92),
						"pulse_speed": 1.8,
						"phase": bid * TAU,
					})


static func _build_tokyo_spire(
	st_bldg: SurfaceTool,
	halos: Array[Dictionary],
	radius_m: float,
	u_c: float,
	z_c_m: float,
	h_base_m: float
) -> void:
	# 7 tapered orange-and-white tiers rising 260 m above Promenade Bay
	var orange := Color(0.96, 0.34, 0.14)
	var white := Color(0.97, 0.94, 0.86)
	var tiers := [
		[0.0, 36.0, 26.0],
		[36.0, 82.0, 18.0],
		[82.0, 126.0, 13.0],
		[126.0, 168.0, 8.5],
		[168.0, 206.0, 5.2],
		[206.0, 238.0, 2.8],
		[238.0, 262.0, 1.2],
	]
	for idx in range(tiers.size()):
		var t: Array = tiers[idx]
		var h0: float = h_base_m + float(t[0])
		var h1: float = h_base_m + float(t[1])
		var half_w: float = float(t[2])
		var du := half_w / (radius_m - h0)
		var col: Color = orange if (idx % 2 == 0) else white
		_add_bldg_box(st_bldg, radius_m, u_c - du, u_c + du, z_c_m - half_w, z_c_m + half_w, h0, h1, 5.0 if idx == 2 else 6.0, 0.91, col, col)

	# Observation deck halo & glowing red-orange aviation beacon at apex
	halos.append({
		"pos": _map_cyl_m(radius_m, u_c, z_c_m, h_base_m + 104.0),
		"size": 36.0,
		"color": Color(1.0, 0.72, 0.36, 0.55),
		"pulse_speed": 0.0,
		"phase": 0.0,
	})
	var du_top := 1.4 / (radius_m - h_base_m - 262.0)
	_add_bldg_box(st_bldg, radius_m, u_c - du_top, u_c + du_top, z_c_m - 1.4, z_c_m + 1.4, h_base_m + 262.0, h_base_m + 266.0, 4.0, 0.99, Color.RED, Color.RED)
	halos.append({
		"pos": _map_cyl_m(radius_m, u_c, z_c_m, h_base_m + 266.0),
		"size": 24.0,
		"color": Color(1.0, 0.28, 0.14, 0.95),
		"pulse_speed": 2.2,
		"phase": 0.0,
	})
