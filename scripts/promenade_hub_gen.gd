class_name PromenadeHubGen
extends RefCounted

## Reusable procedural PS2 / Dreamcast architectural starport promenade generator.
## Builds a multi-story Jet Set Radio / Persona 3 / Sonic Adventure 2 style concourse
## with real architectural geometry (chamfers, overhanging eaves, colonnade fins,
## staircases with smooth ramp colliders, 2nd-floor terraces, skybridge gate,
## streetlamps, vending machines, signage) and vertex-baked AO.
##
## Can be instantiated on either SurfaceKind.CYLINDER or SurfaceKind.DOME and
## parameterized per station via seed_val, station_name, and PaletteResource.

const PLAZA_R := 38.0
const BRIDGE_COUNT := 12
const PAD_DIST := 70.0
const PAD_R := 15.0
const HERO_PAD_DIST := 80.0
const HERO_PAD_R := 26.0
const HERO_SHIP_SCALE := 1.75
const DECK_Y := 0.28


class MeshBuckets:
	var buckets: Dictionary = {}
	var mats: Dictionary = {}

	func add_mat(key: String, mat: Material) -> void:
		mats[key] = mat
		if not buckets.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			buckets[key] = st

	func get_st(key: String) -> SurfaceTool:
		return buckets[key] as SurfaceTool

	func commit_into(parent: Node3D) -> void:
		for key in buckets.keys():
			var st: SurfaceTool = buckets[key]
			var mesh := st.commit()
			if mesh == null or mesh.get_surface_count() == 0:
				continue
			var mi := MeshInstance3D.new()
			mi.name = "HubMesh_" + String(key)
			mi.mesh = mesh
			mi.material_override = mats[key]
			parent.add_child(mi)


static func build(
	parent: Node3D,
	station_name: String,
	seed_val: int,
	palette: PaletteResource = null,
	anchor_xform: Transform3D = Transform3D.IDENTITY
) -> Dictionary:
	var root := Node3D.new()
	root.name = "PromenadeHub"
	root.transform = anchor_xform
	parent.add_child(root)

	var col_body := StaticBody3D.new()
	col_body.name = "PromenadeCollision"
	root.add_child(col_body)

	var pal := _resolve_palette(seed_val, palette)
	var mb := MeshBuckets.new()
	_init_materials(mb, station_name, seed_val, pal)

	var halos: Array[Dictionary] = []
	var shadow_xforms: Array[Transform3D] = []
	var shadow_alphas: Array[float] = []

	# 1. Central circular plaza, radial terrazzo inlays, perimeter parapet & 12 streetlamps
	_build_plaza_and_bridges(mb, col_body, halos, shadow_xforms, shadow_alphas)

	# 2. Central multi-tier Nagai fountain & 4 corner palm planters with benches, ferns & holo-kiosks
	_build_fountain_and_planters(mb, col_body, halos, shadow_xforms, shadow_alphas)

	# 3. Hero Building 1 (West): [Station] Provisions (2-story chamfered konbini + upper terrace)
	_build_provisions_building(mb, col_body, seed_val, shadow_xforms, shadow_alphas)

	# 4. Hero Building 2 (East): Coalition Ship Outfitter (3-story colonnade civic showroom + mast)
	_build_outfitter_building(mb, col_body, seed_val, halos)

	# 5. Hero Building 3 (NW): [Station] Lounge (2-story neon jazz/space bar + patio + upper deck)
	_build_lounge_building(mb, col_body, seed_val, shadow_xforms, shadow_alphas)

	# 6. Hero Building 4 (NE): Coalition Fuel + Repair / Starport Control Tower (3-story gantry + ATC cab)
	_build_repair_tower_building(mb, col_body, seed_val, halos)

	# 7. Grand North Skybridge & Neon Starport Gate spanning the boulevard to Pad 0
	_build_north_skybridge_gate(mb, col_body, root)

	# 8. South Transit Arcade Pavilion & JSR Rooftop Billboard behind player spawn
	_build_south_transit_arcade(mb, col_body, shadow_xforms, shadow_alphas)

	# 9. Elevated Glass Skyway / Monorail Tube spanning East-West above the plaza
	_build_overhead_skyway(mb)

	# 10. Telescoping Boarding Gangway (North Skybridge -> Berth A-1 Floor 2 Airlock)
	_build_boarding_gangway(mb, col_body, halos, root)

	# 11. Border Bazaar Clutter, Amber Bollards, Fuel Conduits & DCT/Pre-Dryas Totems
	_build_bazaar_props_and_dct_kiosks(mb, col_body, halos, shadow_xforms, shadow_alphas)

	# 12. Parked Netronaut Craft on Outer Radial Pads
	_spawn_outer_pad_vehicles(root, shadow_xforms, shadow_alphas)

	mb.commit_into(root)
	GlowHaloLib.build_halos(root, "PromenadeHalos", halos)
	GlowHaloLib.build_blob_shadows(root, "PromenadeBlobShadows", shadow_xforms, shadow_alphas)
	_add_storefront_fill_lights(root)
	root.add_child(PromenadeNPCs.create(seed_val))

	# Interaction points in parent (HullPivot / Dome) local space
	var stations: Array[Dictionary] = [
		{
			"id": "goods",
			"label": "%s Provisions\n[E] Trade Commodities" % station_name,
			"local_pos": anchor_xform * Vector3(-18.5, DECK_Y + 0.8, -3.0),
		},
		{
			"id": "parts",
			"label": "Coalition Ship Outfitter\n[E] Ship Outfitting" % [],
			"local_pos": anchor_xform * Vector3(18.5, DECK_Y + 0.8, -3.0),
		},
		{
			"id": "bar",
			"label": "%s Lounge\n[E] BBS Missions" % station_name,
			"local_pos": anchor_xform * Vector3(-13.5, DECK_Y + 0.8, 14.5),
		},
		{
			"id": "repair",
			"label": "Coalition Fuel + Repair\n[E] Hull & Shields" % [],
			"local_pos": anchor_xform * Vector3(13.5, DECK_Y + 0.8, 14.5),
		},
		{
			"id": "ship",
			"label": "BERTH A-1 DOCKING COLLAR\n[E] Board 5-Deck Corvette Interior" % [],
			"local_pos": anchor_xform * Vector3(0.0, DECK_Y + 22.8, 69.0),
			"radius": 6.5,
		},
	]
	return {
		"root": root,
		"stations": stations,
	}


static func _resolve_palette(seed_val: int, palette: PaletteResource) -> Dictionary:
	if palette != null:
		return {
			"concrete": palette.primary_concrete,
			"trim": palette.secondary_trim,
			"accent": palette.accent_color,
			"overhang": palette.overhang_color,
			"water": palette.water_color,
			"kiosk_body": palette.kiosk_body_color,
			"kiosk_glow": palette.kiosk_glow_color,
			"shadow_tint": palette.shadow_tint,
			"pink": Color(0.96, 0.44, 0.66),
			"coral": Color(0.86, 0.72, 0.62),
			"mint": Color(0.46, 0.78, 0.66),
			"amber": Color(0.92, 0.56, 0.16),
			"gold": Color(0.84, 0.66, 0.24),
			"crimson": Color(0.76, 0.20, 0.22),
			"slate": Color(0.18, 0.22, 0.34),
		}
	var themes := [
		{
			"concrete": Color(0.93, 0.89, 0.80),
			"trim": Color(0.14, 0.32, 0.68),
			"accent": Color(0.88, 0.46, 0.16),
			"overhang": Color(0.96, 0.93, 0.86),
			"water": Color(0.08, 0.58, 0.76),
			"kiosk_body": Color(0.14, 0.22, 0.42),
			"kiosk_glow": Color(0.28, 0.88, 1.0),
			"shadow_tint": Color(0.20, 0.28, 0.56),
			"pink": Color(0.96, 0.44, 0.66),
			"coral": Color(0.86, 0.72, 0.62),
			"mint": Color(0.46, 0.78, 0.66),
			"amber": Color(0.92, 0.56, 0.16),
			"gold": Color(0.84, 0.66, 0.24),
			"crimson": Color(0.76, 0.20, 0.22),
			"slate": Color(0.18, 0.22, 0.34),
		},
		{
			"concrete": Color(0.95, 0.90, 0.82),
			"trim": Color(0.08, 0.42, 0.48),
			"accent": Color(0.96, 0.54, 0.18),
			"overhang": Color(0.98, 0.94, 0.86),
			"water": Color(0.10, 0.66, 0.68),
			"kiosk_body": Color(0.10, 0.32, 0.38),
			"kiosk_glow": Color(1.0, 0.74, 0.28),
			"shadow_tint": Color(0.18, 0.28, 0.44),
			"pink": Color(0.96, 0.48, 0.56),
			"coral": Color(0.88, 0.68, 0.56),
			"mint": Color(0.46, 0.82, 0.74),
			"amber": Color(0.98, 0.70, 0.20),
			"gold": Color(0.86, 0.68, 0.26),
			"crimson": Color(0.76, 0.22, 0.24),
			"slate": Color(0.16, 0.24, 0.30),
		},
		{
			"concrete": Color(0.91, 0.88, 0.82),
			"trim": Color(0.24, 0.22, 0.54),
			"accent": Color(0.82, 0.42, 0.24),
			"overhang": Color(0.95, 0.93, 0.88),
			"water": Color(0.12, 0.66, 0.82),
			"kiosk_body": Color(0.20, 0.18, 0.46),
			"kiosk_glow": Color(0.96, 0.44, 0.78),
			"shadow_tint": Color(0.22, 0.24, 0.54),
			"pink": Color(0.98, 0.42, 0.68),
			"coral": Color(0.86, 0.70, 0.64),
			"mint": Color(0.42, 0.86, 0.68),
			"amber": Color(0.98, 0.76, 0.24),
			"gold": Color(0.84, 0.66, 0.24),
			"crimson": Color(0.76, 0.20, 0.24),
			"slate": Color(0.18, 0.20, 0.32),
		},
	]
	return themes[absi(seed_val) % themes.size()]


static func _init_materials(mb: MeshBuckets, station_name: String, seed_val: int, pal: Dictionary) -> void:
	var st_tint: Color = pal["shadow_tint"]
	var concrete: Color = pal["concrete"]
	var trim: Color = pal["trim"]
	var accent: Color = pal["accent"]
	var coral: Color = pal["coral"]
	var mint: Color = pal["mint"]
	var pink: Color = pal["pink"]
	var amber: Color = pal["amber"]
	var gold: Color = pal["gold"]
	var crimson: Color = pal["crimson"]
	var slate: Color = pal["slate"]

	var plaza_tex := PS2TextureGen.make_plaza_paving_texture(
		Color(0.86, 0.81, 0.72), Color(0.78, 0.73, 0.64), Color(0.46, 0.44, 0.40), concrete
	)
	var asphalt_tex := PS2TextureGen.make_asphalt_street_texture(
		Color(0.22, 0.25, 0.32)
	)
	var pad_tex := PS2TextureGen.make_sidewalk_texture(
		Color(0.34, 0.38, 0.46), Color(0.22, 0.25, 0.34), 128, 32
	)
	var pad_hero_tex := PS2TextureGen.make_landing_pad_texture(
		Color(0.30, 0.34, 0.42), Color(0.95, 0.92, 0.84), amber, "PAD 00", 256
	)
	var tile_white_tex := PS2TextureGen.make_facade_tile_texture(
		concrete, Color(0.72, 0.68, 0.60), slate, gold, 128, seed_val + 11
	)
	var tile_pastel_tex := PS2TextureGen.make_facade_tile_texture(
		Color(0.86, 0.80, 0.70), Color(0.68, 0.62, 0.52), slate, trim, 128, seed_val + 29
	)
	var tile_cream_tex := PS2TextureGen.make_facade_tile_texture(
		Color(0.85, 0.68, 0.54), Color(0.64, 0.50, 0.38), slate, crimson, 128, seed_val + 47
	)
	var civic_port_tex := PS2TextureGen.make_civic_band_wall_texture(
		concrete, trim, gold, "COALITION PORT AUTHORITY", 256, seed_val + 19
	)
	var civic_sec_tex := PS2TextureGen.make_civic_band_wall_texture(
		Color(0.88, 0.82, 0.72), accent, trim, "SEC-B", 256, seed_val + 31
	)
	var civic_bay_tex := PS2TextureGen.make_civic_band_wall_texture(
		concrete, crimson, gold, "BAY 04", 256, seed_val + 43
	)
	var upper_win_tex := PS2TextureGen.make_upper_window_texture(
		concrete, slate, Color(0.10, 0.22, 0.28), Color(0.98, 0.82, 0.44), 128, 2, 2, seed_val + 5
	)
	var shop_glass_tex := PS2TextureGen.make_shopfront_glass_texture(
		slate, Color(0.10, 0.32, 0.40), Color(0.98, 0.80, 0.44), accent
	)
	var shutter_tex := PS2TextureGen.make_shutter_corrugated_texture(
		Color(0.72, 0.76, 0.82), Color(0.26, 0.30, 0.38), amber
	)
	var awning_prov_tex := PS2TextureGen.make_awning_stripe_texture(
		Color(0.98, 0.98, 0.96), amber, trim
	)
	var awning_lounge_tex := PS2TextureGen.make_awning_stripe_texture(
		Color(0.98, 0.98, 0.96), pink, slate
	)
	var checker_tex := PS2TextureGen.make_floor_checker_texture(
		Color(0.94, 0.94, 0.92), mint.lerp(concrete, 0.55), Color(0.55, 0.60, 0.66)
	)
	var terrazzo_tex := PS2TextureGen.make_floor_checker_texture(
		concrete, Color(0.82, 0.86, 0.92), Color(0.45, 0.52, 0.62)
	)
	var shelves_tex := PS2TextureGen.make_shelves_texture(
		Color(0.86, 0.88, 0.92), Color(0.22, 0.26, 0.36)
	)
	var lcars_tex := PS2TextureGen.make_lcars_panel_texture(amber, pal["kiosk_glow"])
	var vend_tex := PS2TextureGen.make_vending_machine_texture(accent, Color(0.98, 0.98, 0.96))
	var poster_tex := PS2TextureGen.make_poster_wall_texture(concrete.darkened(0.06), pink, accent, amber)
	var water_tex := PS2MaterialLib.make_water_texture(pal["water"], Color(0.94, 0.99, 1.0))

	var short_name := station_name.to_upper()
	if short_name.length() > 12:
		short_name = short_name.substr(0, 12)

	var sign_prov_tex := PS2TextureGen.make_sign_texture(
		"PROVISIONS 24H", Color(0.96, 0.97, 0.98), slate, amber, Color(0.16, 0.68, 0.52), amber
	)
	var sign_outfitter_tex := PS2TextureGen.make_sign_texture(
		"SHIP OUTFITTER", trim, Color(0.98, 0.98, 0.96), pal["kiosk_glow"], amber, trim.darkened(0.25)
	)
	var sign_lounge_tex := PS2TextureGen.make_sign_texture(
		"STARPORT LOUNGE", Color(0.10, 0.12, 0.28), Color(0.98, 0.98, 0.96), pink, pal["kiosk_glow"], pink
	)
	var sign_repair_tex := PS2TextureGen.make_sign_texture(
		"FUEL + REPAIR", slate, Color(0.98, 0.96, 0.86), amber, Color(0.16, 0.68, 0.66), amber
	)
	var sign_gate_tex := PS2TextureGen.make_billboard_graphic_texture(
		short_name, "STARPORT GATE 01 // PAD 0", slate, accent, amber, 256, 128, seed_val
	)
	var bill_jsr_tex := PS2TextureGen.make_billboard_graphic_texture(
		"JET ORBITAL", "24H TRANSIT // SECTOR 01", trim, pink, amber, 256, 128, seed_val + 3
	)
	var bill_mart_tex := PS2TextureGen.make_billboard_graphic_texture(
		"COSMO MART", "FRESH PROVISIONS", Color(0.10, 0.24, 0.42), mint, amber, 256, 128, seed_val + 7
	)
	var bill_dct_tex := PS2TextureGen.make_billboard_graphic_texture(
		"DCT CUSTOMS", "EARTH WORK-VISA NOTICE", trim, gold, pal["kiosk_glow"], 256, 128, seed_val + 11
	)
	var bill_atlantis_tex := PS2TextureGen.make_billboard_graphic_texture(
		"ATLANTIS-TECH", "REAL PRE-DRYAS ALLOY", Color(0.24, 0.14, 0.12), accent, gold, 256, 128, seed_val + 13
	)
	var bill_berth_tex := PS2TextureGen.make_billboard_graphic_texture(
		"COALITION PORT", "BERTH A-1 // SKYBRIDGE", slate, pal["kiosk_glow"], amber, 256, 128, seed_val + 17
	)

	mb.add_mat("plaza", PS2MaterialLib.make_material(Color.WHITE, plaza_tex, Vector2(0.25, 0.25), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("asphalt", PS2MaterialLib.make_material(Color.WHITE, asphalt_tex, Vector2(0.35, 0.35), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("pad", PS2MaterialLib.make_material(Color.WHITE, pad_tex, Vector2(0.25, 0.25), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("pad_hero", PS2MaterialLib.make_material(Color.WHITE, pad_hero_tex, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("concrete", PS2MaterialLib.make_material(pal["overhang"], null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("chrome", PS2MaterialLib.make_material(Color(0.84, 0.88, 0.92), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true, 0.0, 0.88))
	mb.add_mat("soffit", PS2MaterialLib.make_material(slate.lerp(concrete, 0.30), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("trim", PS2MaterialLib.make_material(trim, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("accent", PS2MaterialLib.make_material(accent, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("gold", PS2MaterialLib.make_material(gold, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("crimson", PS2MaterialLib.make_material(crimson, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("amber", PS2MaterialLib.make_material(amber, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("pink", PS2MaterialLib.make_material(pink, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("slate", PS2MaterialLib.make_material(slate, null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("lawn", PS2MaterialLib.make_material(Color(0.20, 0.54, 0.24), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("fern", PS2MaterialLib.make_material(Color(0.14, 0.46, 0.24), null, Vector2.ONE, Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("water", PS2MaterialLib.make_material(Color.WHITE, water_tex, Vector2(0.35, 0.35), pal["water"], 0.28, st_tint, true, 0.0, 0.55))

	mb.add_mat("wall_tile_white", PS2MaterialLib.make_material(Color.WHITE, tile_white_tex, Vector2(0.25, 0.25), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("wall_tile_pastel", PS2MaterialLib.make_material(Color.WHITE, tile_pastel_tex, Vector2(0.25, 0.25), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("wall_tile_cream", PS2MaterialLib.make_material(Color.WHITE, tile_cream_tex, Vector2(0.25, 0.25), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("wall_civic_port", PS2MaterialLib.make_material(Color.WHITE, civic_port_tex, Vector2(0.22, 0.24), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("wall_civic_sec", PS2MaterialLib.make_material(Color.WHITE, civic_sec_tex, Vector2(0.22, 0.24), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("wall_civic_bay", PS2MaterialLib.make_material(Color.WHITE, civic_bay_tex, Vector2(0.22, 0.24), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("upper_win", PS2MaterialLib.make_material(Color.WHITE, upper_win_tex, Vector2(0.25, 0.25), Color.BLACK, 0.0, st_tint, true, 0.0, 0.58))
	mb.add_mat("shop_glass", PS2MaterialLib.make_material(Color.WHITE, shop_glass_tex, Vector2(0.35, 0.35), Color(0.45, 0.72, 0.90), 0.14, st_tint, true, 0.0, 0.78))
	mb.add_mat("shutter", PS2MaterialLib.make_material(Color.WHITE, shutter_tex, Vector2(0.35, 0.35), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("awning_prov", PS2MaterialLib.make_material(Color.WHITE, awning_prov_tex, Vector2(0.5, 1.0), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("awning_lounge", PS2MaterialLib.make_material(Color.WHITE, awning_lounge_tex, Vector2(0.5, 1.0), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("floor_checker", PS2MaterialLib.make_material(Color.WHITE, checker_tex, Vector2(0.5, 0.5), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("floor_terrazzo", PS2MaterialLib.make_material(Color.WHITE, terrazzo_tex, Vector2(0.5, 0.5), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("shelves", PS2MaterialLib.make_material(Color.WHITE, shelves_tex, Vector2(0.5, 0.5), Color.BLACK, 0.0, st_tint, true))
	mb.add_mat("lcars", PS2MaterialLib.make_material(Color.WHITE, lcars_tex, Vector2.ONE, Color.WHITE, 0.85, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("vending", PS2MaterialLib.make_material(Color.WHITE, vend_tex, Vector2.ONE, Color.WHITE, 0.42, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("poster_wall", PS2MaterialLib.make_material(Color.WHITE, poster_tex, Vector2(0.35, 0.35), Color.BLACK, 0.0, st_tint, true))

	var sky_glass_mat := ShaderMaterial.new()
	sky_glass_mat.shader = preload("res://shaders/ship_canopy_glass.gdshader")
	sky_glass_mat.set_shader_parameter("tint_color", Color(0.22, 0.64, 0.86))
	sky_glass_mat.set_shader_parameter("base_alpha", 0.22)
	sky_glass_mat.set_shader_parameter("fresnel_alpha", 0.36)
	sky_glass_mat.set_shader_parameter("glint_strength", 0.45)
	mb.add_mat("sky_glass", sky_glass_mat)

	mb.add_mat("glow_cyan", PS2MaterialLib.make_material(pal["kiosk_glow"], null, Vector2.ONE, pal["kiosk_glow"], 1.4, st_tint, false, 0.0, 0.0, false, false, 0.025))
	mb.add_mat("glow_pink", PS2MaterialLib.make_material(pink, null, Vector2.ONE, pink, 1.3, st_tint, false, 0.0, 0.0, false, false, 0.025))
	mb.add_mat("glow_amber", PS2MaterialLib.make_material(amber, null, Vector2.ONE, amber, 1.3, st_tint, false, 0.0, 0.0, false, false, 0.025))
	mb.add_mat("glow_warm", PS2MaterialLib.make_material(Color(1.0, 0.94, 0.78), null, Vector2.ONE, Color(1.0, 0.94, 0.78), 1.3, st_tint, false, 0.0, 0.0, false, false, 0.025))
	mb.add_mat("glow_red", PS2MaterialLib.make_material(Color(1.0, 0.18, 0.14), null, Vector2.ONE, Color(1.0, 0.18, 0.14), 1.8, st_tint))

	mb.add_mat("sign_prov", PS2MaterialLib.make_material(Color.WHITE, sign_prov_tex, Vector2.ONE, Color.WHITE, 0.55, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("sign_outfitter", PS2MaterialLib.make_material(Color.WHITE, sign_outfitter_tex, Vector2.ONE, Color.WHITE, 0.55, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("sign_lounge", PS2MaterialLib.make_material(Color.WHITE, sign_lounge_tex, Vector2.ONE, Color.WHITE, 0.75, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("sign_repair", PS2MaterialLib.make_material(Color.WHITE, sign_repair_tex, Vector2.ONE, Color.WHITE, 0.55, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("sign_gate", PS2MaterialLib.make_material(Color.WHITE, sign_gate_tex, Vector2.ONE, Color.WHITE, 0.65, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("bill_jsr", PS2MaterialLib.make_material(Color.WHITE, bill_jsr_tex, Vector2.ONE, Color.WHITE, 0.55, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("bill_mart", PS2MaterialLib.make_material(Color.WHITE, bill_mart_tex, Vector2.ONE, Color.WHITE, 0.50, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("bill_dct", PS2MaterialLib.make_material(Color.WHITE, bill_dct_tex, Vector2.ONE, Color.WHITE, 0.55, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("bill_atlantis", PS2MaterialLib.make_material(Color.WHITE, bill_atlantis_tex, Vector2.ONE, Color.WHITE, 0.55, st_tint, false, 1.0, 0.0, false, false, 0.025))
	mb.add_mat("bill_berth", PS2MaterialLib.make_material(Color.WHITE, bill_berth_tex, Vector2.ONE, Color.WHITE, 0.55, st_tint, false, 1.0, 0.0, false, false, 0.025))


# ==============================================================================
# 1. PLAZA, RADIAL INLAYS, PERIMETER PARAPET, STREETLAMPS & 12 BRIDGES/PADS
# ==============================================================================

static func _build_plaza_and_bridges(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	halos: Array[Dictionary],
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	const SEGS := 36
	# Main circular plaza deck (y = -1.35 .. DECK_Y) so retaining skirt meets curved cylinder terrain cleanly
	var pts := _circle_pts(PLAZA_R, SEGS)
	_add_extruded_poly(mb.get_st("plaza"), col_body, pts, -1.35, DECK_Y, 0.72, 1.0, 1.0, true)

	# Raised stone curb rim ring + chrome trim band
	for i in range(SEGS):
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(i + 1) / float(SEGS)
		_add_ring_seg(mb.get_st("concrete"), PLAZA_R - 0.8, PLAZA_R + 0.5, a0, a1, -1.25, DECK_Y + 0.04, 0.64, 1.0)
		_add_ring_seg(mb.get_st("chrome"), 22.66, 22.90, a0, a1, DECK_Y, DECK_Y + 0.035, 0.88, 1.0)

	# Inner Station-Square stone courtyard inlay rings (R = 22.92..24.20 and R = 15.8..16.3)
	for i in range(SEGS):
		var a0 := TAU * float(i) / float(SEGS)
		var a1 := TAU * float(i + 1) / float(SEGS)
		_add_ring_seg(mb.get_st("concrete"), 22.92, 24.20, a0, a1, DECK_Y, DECK_Y + 0.025, 0.90, 1.0)
		_add_ring_seg(mb.get_st("trim"), 15.8, 16.3, a0, a1, DECK_Y, DECK_Y + 0.02, 0.90, 1.0)

	# Central North-South Asphalt Boulevard, Stone Curbs & Zebra Crosswalks leading to Pad 0
	_add_box(mb.get_st("asphalt"), null, Vector3(0.0, DECK_Y + 0.030, 22.5), Vector3(8.2, 0.050, 16.4), 0.0, 0.92, 1.0, 0.35, false)
	_add_box(mb.get_st("asphalt"), null, Vector3(0.0, DECK_Y + 0.030, -16.5), Vector3(8.2, 0.050, 12.0), 0.0, 0.92, 1.0, 0.35, false)
	for side_x: float in [-4.25, 4.25]:
		_add_box(mb.get_st("concrete"), null, Vector3(side_x, DECK_Y + 0.055, 22.5), Vector3(0.32, 0.11, 16.4), 0.0, 0.72, 1.0, 0.5, false)
		_add_box(mb.get_st("concrete"), null, Vector3(side_x, DECK_Y + 0.055, -16.5), Vector3(0.32, 0.11, 12.0), 0.0, 0.72, 1.0, 0.5, false)
	for zi in range(-2, 3):
		_add_box(mb.get_st("concrete"), null, Vector3(float(zi) * 1.35, DECK_Y + 0.070, 29.0), Vector3(0.65, 0.030, 3.2), 0.0, 0.96, 1.0)
		_add_box(mb.get_st("concrete"), null, Vector3(float(zi) * 1.35, DECK_Y + 0.070, -14.5), Vector3(0.65, 0.030, 2.8), 0.0, 0.96, 1.0)

	# Perimeter balustrade parapet with civic accent bands + 12 Dreamcast streetlamps + 4 curved civic benches
	for i in range(BRIDGE_COUNT):
		var ang_b := TAU * float(i) / float(BRIDGE_COUNT)
		var ang_mid := ang_b + TAU / float(BRIDGE_COUNT * 2)
		var arc_span := (TAU / float(BRIDGE_COUNT)) - 0.17
		var a_start := ang_mid - arc_span * 0.5
		var a_end := ang_mid + arc_span * 0.5
		var p0 := Vector3(sin(a_start) * (PLAZA_R - 0.35), DECK_Y, cos(a_start) * (PLAZA_R - 0.35))
		var p1 := Vector3(sin(a_end) * (PLAZA_R - 0.35), DECK_Y, cos(a_end) * (PLAZA_R - 0.35))
		var wall_key := "wall_civic_port" if (i % 3 == 0) else ("wall_civic_bay" if (i % 3 == 1) else "concrete")
		_add_box_between(mb.get_st(wall_key), col_body, p0, p1, 0.55, 0.78, 0.58, 1.0, true)
		_add_box_between(mb.get_st("gold" if (i & 1) == 0 else "trim"), null, p0 + Vector3(0, 0.78, 0), p1 + Vector3(0, 0.78, 0), 0.65, 0.14, 0.88, 1.0, false)

		# Arched Dreamcast streetlamp on plaza rim between bridges
		var lamp_pos := Vector3(sin(ang_mid) * (PLAZA_R - 1.8), DECK_Y, cos(ang_mid) * (PLAZA_R - 1.8))
		_add_streetlamp(mb, col_body, lamp_pos, ang_mid + PI, 5.4, halos)

		# Bright white curved civic benches overlooking the archipelago on outer rim quadrants
		if i == 1 or i == 4 or i == 7 or i == 10:
			var bench_pos := Vector3(sin(ang_mid) * (PLAZA_R - 3.6), DECK_Y, cos(ang_mid) * (PLAZA_R - 3.6))
			_add_curved_bench(mb, col_body, bench_pos, ang_mid + PI, shadow_xforms, shadow_alphas)

		# Radial spoke bridge & circular landing pad
		_build_bridge_and_pad(mb, col_body, i, ang_b)


static func _build_bridge_and_pad(mb: MeshBuckets, col_body: StaticBody3D, idx: int, ang: float) -> void:
	var fwd := Vector3(sin(ang), 0.0, cos(ang))
	var right := Vector3(cos(ang), 0.0, -sin(ang))
	var rot_y := ang

	# Bridge deck (from r = 37.0 to r = 55.5)
	var b_center := fwd * 46.25
	_add_box(mb.get_st("plaza"), col_body, Vector3(b_center.x, (DECK_Y - 1.35) * 0.5, b_center.z), Vector3(5.6, DECK_Y + 1.35, 19.0), rot_y, 0.64, 1.0, 0.25, true)

	# Bridge curbs & safety railings
	for side: float in [-1.0, 1.0]:
		var side_off := right * (side * 2.65)
		var curb_pos := b_center + side_off
		_add_box(mb.get_st("concrete"), col_body, Vector3(curb_pos.x, DECK_Y + 0.18, curb_pos.z), Vector3(0.35, 0.36, 18.8), rot_y, 0.68, 1.0, 0.5, true)
		var strip_pos := b_center + right * (side * 2.25)
		_add_box(mb.get_st("glow_cyan" if idx == 0 else "accent"), null, Vector3(strip_pos.x, DECK_Y + 0.035, strip_pos.z), Vector3(0.18, 0.04, 18.2), rot_y, 1.0, 1.0)

		var r0 := fwd * 37.4 + side_off
		var r1 := fwd * 55.2 + side_off
		_add_railing_run(mb.get_st("slate"), col_body, r0, r1, DECK_Y + 0.36, 0.95, 4, true)

	# Circular Landing Pad (Pad 0 is a 52m-diameter Heavy Corvette Berth at r = 80.0m; Pads 1..11 are 30m pads at r = 70.0m)
	var this_pad_dist := HERO_PAD_DIST if idx == 0 else PAD_DIST
	var this_pad_r := HERO_PAD_R if idx == 0 else PAD_R
	var pad_center := fwd * this_pad_dist
	const P_SEGS := 24
	if idx == 0:
		_add_landing_pad_disc(mb.get_st("pad_hero"), col_body, Vector2(pad_center.x, pad_center.z), this_pad_r - 0.4, P_SEGS, -1.35, DECK_Y)
	else:
		var pad_pts := _circle_pts(this_pad_r - 0.4, P_SEGS, Vector2(pad_center.x, pad_center.z))
		_add_extruded_poly(mb.get_st("pad"), col_body, pad_pts, -1.35, DECK_Y, 0.64, 1.0, 0.25, true)

	# Pad outer concrete rim + chrome ring + glowing beacon center
	for k in range(P_SEGS):
		var a0 := TAU * float(k) / float(P_SEGS)
		var a1 := TAU * float(k + 1) / float(P_SEGS)
		_add_ring_seg(mb.get_st("concrete"), this_pad_r - 0.85, this_pad_r + 0.45, a0, a1, -1.25, DECK_Y + 0.08, 0.66, 1.0, Vector2(pad_center.x, pad_center.z))
		_add_ring_seg(mb.get_st("chrome" if idx == 0 else "accent"), this_pad_r - 2.2, this_pad_r - 1.6, a0, a1, DECK_Y + 0.01, DECK_Y + 0.045, 0.92, 1.0, Vector2(pad_center.x, pad_center.z))

	var beacon_pts := _circle_pts(4.5 if idx == 0 else 2.8, 12, Vector2(pad_center.x, pad_center.z))
	_add_extruded_poly(mb.get_st("glow_amber" if idx == 0 else "glow_cyan"), null, beacon_pts, DECK_Y + 0.01, DECK_Y + 0.055, 1.0, 1.0, 1.0, false)


# ==============================================================================
# 2. FOUNTAIN, PALM PLANTERS, CURVED BENCHES & HOLOGRAPHIC KIOSKS
# ==============================================================================

static func _build_fountain_and_planters(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	halos: Array[Dictionary],
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	const F_SEGS := 16
	# Outer stepped white coping ring (R = 6.2 .. 7.2) + chrome coping accent
	for i in range(F_SEGS):
		var a0 := TAU * float(i) / float(F_SEGS)
		var a1 := TAU * float(i + 1) / float(F_SEGS)
		_add_ring_seg(mb.get_st("concrete"), 6.1, 7.2, a0, a1, DECK_Y, DECK_Y + 0.45, 0.56, 1.0)
		_add_ring_seg(mb.get_st("chrome"), 6.05, 6.25, a0, a1, DECK_Y + 0.455, DECK_Y + 0.51, 0.90, 1.0)
	_add_box_collider(col_body, Vector3(0.0, DECK_Y + 0.55, 0.0), Vector3(12.6, 1.1, 12.6), 0.0)

	# Water surface disc
	var water_pts := _circle_pts(6.15, F_SEGS)
	_add_extruded_poly(mb.get_st("water"), null, water_pts, DECK_Y + 0.15, DECK_Y + 0.38, 0.95, 1.0, 0.3, false)

	# Tier 1 pedestal + Tier 2 saucer + Glowing obelisk spire + chrome halo ring
	var t1 := _circle_pts(2.4, 12)
	_add_extruded_poly(mb.get_st("concrete"), null, t1, DECK_Y + 0.35, DECK_Y + 1.35, 0.58, 1.0, 0.5, false)
	var t2 := _circle_pts(1.3, 12)
	_add_extruded_poly(mb.get_st("accent"), null, t2, DECK_Y + 1.35, DECK_Y + 2.55, 0.70, 1.0, 0.5, false)
	var t3 := _circle_pts(0.45, 8)
	_add_extruded_poly(mb.get_st("glow_cyan"), null, t3, DECK_Y + 2.55, DECK_Y + 5.60, 1.0, 1.0, 1.0, false)
	for i in range(12):
		var a0 := TAU * float(i) / 12.0
		var a1 := TAU * float(i + 1) / 12.0
		_add_ring_seg(mb.get_st("chrome"), 1.6, 2.0, a0, a1, DECK_Y + 3.4, DECK_Y + 3.65, 0.9, 1.0)
	halos.append({
		"pos": Vector3(0.0, DECK_Y + 5.75, 0.0),
		"size": 3.8,
		"color": Color(0.32, 0.92, 1.0, 0.85),
		"pulse_speed": 1.6,
		"phase": 0.0,
	})

	# 4 Corner Bio-Planters at (±10.5, ±10.5) with built-in benches, ferns, planter shadows & glowing holo-kiosks
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var px := sx * 10.5
			var pz := sz * 10.5
			_add_chamfered_box(mb.get_st("concrete"), col_body, Vector3(px, DECK_Y + 0.22, pz), Vector3(4.2, 0.44, 4.2), 0.65, 0.0, 0.56, 1.0, 0.5, true)
			_add_box(mb.get_st("lawn"), null, Vector3(px, DECK_Y + 0.45, pz), Vector3(3.2, 0.08, 3.2), 0.0, 0.85, 1.0, 0.5, false)
			_add_planter_ferns(mb, Vector3(px, DECK_Y + 0.48, pz))
			shadow_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(5.4, 1.0, 5.4)), Vector3(px, DECK_Y + 0.04, pz)))
			shadow_alphas.append(0.36)
			var bx := px - sx * 2.55
			_add_bench(mb, col_body, Vector3(bx, DECK_Y, pz), PI * 0.5 if sx > 0 else -PI * 0.5, shadow_xforms, shadow_alphas)
			# Holographic wayfinding kiosk near each plaza quadrant
			var kx := sx * 14.2
			var kz := sz * 6.4
			_add_holo_kiosk(mb, col_body, Vector3(kx, DECK_Y, kz), -PI * 0.5 if sx > 0 else PI * 0.5, (sx * sz) > 0.0, halos, shadow_xforms, shadow_alphas)


# ==============================================================================
# 3. HERO BUILDING 1 (WEST): [STATION] PROVISIONS (2-STORY KONBINI + TERRACE)
# ==============================================================================

static func _build_provisions_building(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	seed_val: int,
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	# Footprint x = -27.5 .. -18.0 (facing +X), z = -10.5 .. +4.5
	var y0 := DECK_Y
	var y1 := y0 + 4.2
	var y2 := y1 + 3.7

	# Interior checkered floor
	_add_box(mb.get_st("floor_checker"), col_body, Vector3(-22.75, y0 + 0.035, -3.0), Vector3(9.0, 0.05, 14.2), 0.0, 0.92, 1.0, 0.5, true)

	# Back wall (-X), Side walls (-Z, +Z) with civic stencil band on North flank & poster wall on South face
	_add_box(mb.get_st("wall_tile_white"), col_body, Vector3(-27.25, y0 + 2.1, -3.0), Vector3(0.5, 4.2, 15.0), 0.0, 0.56, 1.0, 0.25, true)
	_add_box(mb.get_st("poster_wall"), col_body, Vector3(-22.75, y0 + 2.1, -10.25), Vector3(9.0, 4.2, 0.5), 0.0, 0.58, 1.0, 0.3, true)
	_add_box(mb.get_st("wall_civic_sec"), col_body, Vector3(-22.75, y0 + 2.1, 4.25), Vector3(9.0, 4.2, 0.5), 0.0, 0.58, 1.0, 0.25, true)

	# Front wall (+X at x = -18.0) with 4m open central doorway (z = -5.0 .. -1.0) & recessed glass shopfronts
	for pz: float in [-10.0, -5.3, -0.7, 4.0]:
		_add_chamfered_box(mb.get_st("concrete"), col_body, Vector3(-18.1, y0 + 2.1, pz), Vector3(0.85, 4.2, 0.95), 0.18, 0.0, 0.56, 1.0, 0.3, true)
	for bz: float in [-7.65, 1.65]:
		_add_box(mb.get_st("wall_tile_white"), col_body, Vector3(-18.2, y0 + 0.45, bz), Vector3(0.45, 0.90, 4.1), 0.0, 0.54, 0.95, 0.3, true)
		_add_box(mb.get_st("shop_glass"), col_body, Vector3(-18.3, y0 + 2.1, bz), Vector3(0.18, 2.4, 4.1), 0.0, 0.90, 1.0, 0.35, true)
	_add_box(mb.get_st("concrete"), col_body, Vector3(-18.15, y0 + 3.75, -3.0), Vector3(0.6, 0.9, 14.8), 0.0, 0.72, 1.0, 0.3, true)

	# Deep cantilevered overhang canopy (+1.9m out to x = -16.1) with dark soffit & striped awning
	_add_box(mb.get_st("soffit"), null, Vector3(-17.05, y0 + 3.42, -3.0), Vector3(2.1, 0.12, 15.2), 0.0, 0.46, 0.55, 0.5, false)
	_add_box(mb.get_st("awning_prov"), null, Vector3(-17.05, y0 + 3.72, -3.0), Vector3(2.2, 0.52, 15.4), 0.0, 0.90, 1.0, 0.3, false)
	_add_box(mb.get_st("chrome"), null, Vector3(-15.92, y0 + 3.74, -3.0), Vector3(0.12, 0.14, 15.5), 0.0, 0.92, 1.0, 0.3, false)
	_add_box(mb.get_st("slate"), null, Vector3(-16.15, y0 + 4.45, -3.0), Vector3(0.45, 1.15, 11.2), 0.0, 0.9, 1.0, 1.0, false)
	_add_sign_quad(mb.get_st("sign_prov"), Vector3(-15.88, y0 + 4.45, -3.0), Vector3(1.0, 0.0, 0.0), 10.6, 1.0)
	_add_box(mb.get_st("glow_warm"), null, Vector3(-17.6, y0 + 3.35, -3.0), Vector3(0.18, 0.08, 14.2), 0.0, 1.0, 1.0, 1.0, false)

	# Interior Konbini furniture + backlit ceiling light & illuminated counter
	_add_box(mb.get_st("shelves"), col_body, Vector3(-26.4, y0 + 1.25, -3.0), Vector3(0.85, 2.5, 11.0), 0.0, 0.72, 1.0, 0.4, true)
	for sz_off: float in [-5.8, -3.0, 0.2]:
		_add_box(mb.get_st("shelves"), col_body, Vector3(-23.2, y0 + 0.9, sz_off), Vector3(3.6, 1.8, 0.85), 0.0, 0.72, 1.0, 0.5, true)
	_add_box(mb.get_st("accent"), col_body, Vector3(-20.4, y0 + 0.55, 2.2), Vector3(1.1, 1.1, 3.0), 0.0, 0.72, 1.0, 0.5, true)
	_add_box(mb.get_st("glow_warm"), null, Vector3(-20.4, y0 + 1.12, 2.2), Vector3(0.9, 0.08, 2.8), 0.0, 1.0, 1.0, 1.0, false)
	_add_box(mb.get_st("glow_warm"), null, Vector3(-23.0, y0 + 3.82, -3.0), Vector3(0.45, 0.08, 11.5), 0.0, 1.0, 1.0, 1.0, false)

	# Outdoor South Alcove: 2 Vending Machines + Bench facing -Z
	_add_vending_machine(mb, col_body, Vector3(-25.6, y0, -11.05), PI, shadow_xforms, shadow_alphas)
	_add_vending_machine(mb, col_body, Vector3(-24.2, y0, -11.05), PI, shadow_xforms, shadow_alphas)
	_add_bench(mb, col_body, Vector3(-21.2, y0, -11.2), PI, shadow_xforms, shadow_alphas)

	# 2nd Floor Slab & Walkable Balcony Terrace
	_add_box(mb.get_st("concrete"), col_body, Vector3(-22.15, y1 - 0.12, -3.0), Vector3(10.7, 0.24, 15.0), 0.0, 0.68, 1.0, 0.3, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-16.95, 0, -10.35), Vector3(-16.95, 0, 4.35), y1, 1.05, 5, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-16.95, 0, 4.35), Vector3(-27.3, 0, 4.35), y1, 1.05, 3, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-16.95, 0, -10.35), Vector3(-20.6, 0, -10.35), y1, 1.05, 2, true)
	_add_staircase(mb, col_body, Vector3(-15.5, y0, -11.4), Vector3(-1.0, 0.0, 0.0), 2.0, 4.2, 6.2, 14, "concrete", "slate")

	# 2nd Story Chamfered Set-back Upper Structure
	_add_chamfered_box(mb.get_st("upper_win"), col_body, Vector3(-23.2, y1 + 1.85, -3.0), Vector3(8.0, 3.7, 13.0), 1.1, 0.0, 0.70, 1.0, 0.25, true)
	for fz: float in [-8.8, -5.0, -1.0, 2.8]:
		_add_box(mb.get_st("concrete"), null, Vector3(-19.05, y1 + 1.85, fz), Vector3(0.55, 3.7, 0.26), 0.0, 0.70, 1.0, 0.5, false)
	_add_box(mb.get_st("concrete"), null, Vector3(-23.0, y2 + 0.2, -3.0), Vector3(9.2, 0.42, 14.2), 0.0, 0.72, 1.0, 0.3, false)
	_add_box(mb.get_st("gold"), null, Vector3(-18.30, y2 + 0.16, -3.0), Vector3(0.18, 0.26, 14.3), 0.0, 0.96, 1.0, 1.0, false)

	var hvac_z := -6.5 if (seed_val & 1) == 0 else 1.2
	_add_rooftop_hvac(mb, Vector3(-24.8, y2 + 0.4, hvac_z), 2.2, 1.8, 1.1)
	_add_rooftop_hvac(mb, Vector3(-24.5, y2 + 0.4, -hvac_z * 0.4), 1.8, 1.6, 0.95)
	_add_rooftop_billboard(mb, Vector3(-20.2, y2 + 0.4, -3.0), Vector3(1.0, 0.0, 0.0), 6.8, 3.2, "bill_mart" if (seed_val & 2) == 0 else "bill_jsr", seed_val)


# ==============================================================================
# 4. HERO BUILDING 2 (EAST): COALITION SHIP OUTFITTER (3-STORY CIVIC TOWER)
# ==============================================================================

static func _build_outfitter_building(mb: MeshBuckets, col_body: StaticBody3D, seed_val: int, halos: Array[Dictionary]) -> void:
	# Footprint x = +18.0 .. +27.5 (facing -X into plaza), z = -10.5 .. +4.5
	var y0 := DECK_Y
	var y1 := y0 + 4.4
	var y2 := y1 + 3.8
	var y3 := y2 + 3.6

	_add_box(mb.get_st("floor_terrazzo"), col_body, Vector3(22.75, y0 + 0.035, -3.0), Vector3(9.0, 0.05, 14.2), 0.0, 0.92, 1.0, 0.5, true)
	_add_box(mb.get_st("wall_tile_pastel"), col_body, Vector3(27.25, y0 + 2.2, -3.0), Vector3(0.5, 4.4, 15.0), 0.0, 0.56, 1.0, 0.25, true)
	_add_box(mb.get_st("wall_civic_port"), col_body, Vector3(22.75, y0 + 2.2, -10.25), Vector3(9.0, 4.4, 0.5), 0.0, 0.58, 1.0, 0.25, true)
	_add_box(mb.get_st("wall_civic_bay"), col_body, Vector3(22.75, y0 + 2.2, 4.25), Vector3(9.0, 4.4, 0.5), 0.0, 0.58, 1.0, 0.25, true)

	for bz: float in [-7.65, 1.65]:
		_add_box(mb.get_st("wall_tile_pastel"), col_body, Vector3(18.2, y0 + 0.45, bz), Vector3(0.45, 0.90, 4.2), 0.0, 0.54, 0.95, 0.3, true)
		_add_box(mb.get_st("shop_glass"), col_body, Vector3(18.3, y0 + 2.2, bz), Vector3(0.18, 2.6, 4.2), 0.0, 0.90, 1.0, 0.35, true)
	_add_box(mb.get_st("concrete"), col_body, Vector3(18.15, y0 + 3.9, -3.0), Vector3(0.6, 1.0, 14.8), 0.0, 0.72, 1.0, 0.3, true)

	# 4 Projecting Tapered Coalition Civic Colonnade Fins (x = +15.6 .. +18.2)
	for fz: float in [-10.0, -5.3, -0.7, 4.0]:
		var fin_pts: Array[Vector2] = [
			Vector2(15.6, fz - 0.18),
			Vector2(15.6, fz + 0.18),
			Vector2(18.2, fz + 0.38),
			Vector2(18.2, fz - 0.38),
		]
		_add_extruded_poly(mb.get_st("concrete"), col_body, fin_pts, y0, y0 + 4.4, 0.54, 1.0, 0.4, true)
		_add_box(mb.get_st("chrome"), null, Vector3(15.56, y0 + 2.2, fz), Vector3(0.14, 4.2, 0.26), 0.0, 0.88, 1.0, 0.5, false)

	_add_box(mb.get_st("soffit"), null, Vector3(16.9, y0 + 3.65, -3.0), Vector3(2.5, 0.14, 15.2), 0.0, 0.46, 0.55, 0.5, false)
	_add_box(mb.get_st("trim"), null, Vector3(16.9, y0 + 4.15, -3.0), Vector3(2.7, 0.85, 15.4), 0.0, 0.82, 1.0, 0.3, false)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(15.52, y0 + 4.15, -3.0), Vector3(0.08, 0.16, 15.2), 0.0, 1.0, 1.0, 1.0, false)
	_add_sign_quad(mb.get_st("sign_outfitter"), Vector3(15.50, y0 + 4.95, -3.0), Vector3(-1.0, 0.0, 0.0), 10.6, 1.0)

	_add_box(mb.get_st("slate"), col_body, Vector3(26.6, y0 + 1.8, -3.0), Vector3(0.3, 2.4, 6.0), 0.0, 0.82, 1.0, 0.5, true)
	_add_sign_quad(mb.get_st("lcars"), Vector3(26.40, y0 + 2.0, -3.0), Vector3(-1.0, 0.0, 0.0), 5.2, 1.8)
	_add_box(mb.get_st("trim"), col_body, Vector3(21.2, y0 + 0.55, -3.0), Vector3(1.1, 1.1, 5.2), 0.0, 0.72, 1.0, 0.5, true)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(21.2, y0 + 1.14, -3.0), Vector3(0.95, 0.08, 4.8), 0.0, 1.0, 1.0, 1.0, false)
	_add_box(mb.get_st("shelves"), col_body, Vector3(24.6, y0 + 1.1, 2.0), Vector3(2.8, 2.2, 0.85), 0.0, 0.72, 1.0, 0.5, true)
	_add_box(mb.get_st("shelves"), col_body, Vector3(24.6, y0 + 1.1, -8.0), Vector3(2.8, 2.2, 0.85), 0.0, 0.72, 1.0, 0.5, true)

	_add_box(mb.get_st("concrete"), col_body, Vector3(22.15, y1 - 0.12, -3.0), Vector3(10.8, 0.24, 15.0), 0.0, 0.68, 1.0, 0.3, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(16.95, 0, -10.35), Vector3(16.95, 0, 4.35), y1, 1.05, 5, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(16.95, 0, 4.35), Vector3(27.3, 0, 4.35), y1, 1.05, 3, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(16.95, 0, -10.35), Vector3(20.6, 0, -10.35), y1, 1.05, 2, true)
	_add_staircase(mb, col_body, Vector3(15.5, y0, -11.4), Vector3(1.0, 0.0, 0.0), 2.0, 4.4, 6.4, 14, "concrete", "slate")

	# 2nd & 3rd floor chamfered + tapered civic arcology tower with chrome cornice rings
	_add_chamfered_box(mb.get_st("upper_win"), col_body, Vector3(23.2, y1 + 1.9, -3.0), Vector3(7.8, 3.8, 12.8), 1.2, 0.0, 0.70, 1.0, 0.25, true)
	_add_chamfered_box(mb.get_st("chrome"), null, Vector3(23.2, y2 + 0.15, -3.0), Vector3(8.8, 0.35, 13.6), 1.3, 0.0, 0.84, 1.0, 0.3, false)
	_add_tapered_oct_prism(mb.get_st("wall_tile_pastel"), col_body, Vector3(23.5, y2 + 0.32, -3.0), 3.4, 5.4, 2.8, 4.6, 3.1, 0.0, 0.68, 1.0, 0.25, true)
	_add_chamfered_box(mb.get_st("concrete"), null, Vector3(23.5, y3 + 0.12, -3.0), Vector3(7.2, 0.38, 11.2), 1.1, 0.0, 0.76, 1.0, 0.3, false)
	_add_chamfered_box(mb.get_st("gold"), null, Vector3(23.5, y3 - 0.10, -3.0), Vector3(6.6, 0.22, 10.6), 1.0, 0.0, 0.90, 1.0, 0.3, false)

	var mast_h := 2.8 + float(absi(seed_val) % 3) * 0.6
	_add_box(mb.get_st("slate"), null, Vector3(23.5, y3 + mast_h * 0.5 + 0.2, -3.0), Vector3(0.7, mast_h, 0.7), 0.0, 0.78, 1.0, 0.5, false)
	_add_box(mb.get_st("chrome"), null, Vector3(23.5, y3 + mast_h + 0.4, -3.0), Vector3(2.8, 0.35, 2.8), 0.2 + float(seed_val % 5) * 0.3, 0.90, 1.0, 0.5, false)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(23.5, y3 + mast_h + 1.0, -3.0), Vector3(0.35, 0.9, 0.35), 0.0, 1.0, 1.0, 1.0, false)
	halos.append({
		"pos": Vector3(23.5, y3 + mast_h + 1.1, -3.0),
		"size": 3.2,
		"color": Color(0.28, 0.90, 1.0, 0.9),
		"pulse_speed": 1.9,
		"phase": 1.1,
	})


# ==============================================================================
# 5. HERO BUILDING 3 (NW): [STATION] LOUNGE (2-STORY NEON BAR + PATIO)
# ==============================================================================

static func _build_lounge_building(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	seed_val: int,
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	# Footprint x = -20.5 .. -8.5 (12m wide), z = +13.5 .. +23.5 (10m deep), facing -Z toward plaza
	var y0 := DECK_Y
	var y1 := y0 + 4.2
	var y2 := y1 + 3.4

	_add_box(mb.get_st("floor_terrazzo"), col_body, Vector3(-14.5, y0 + 0.035, 18.5), Vector3(11.2, 0.05, 9.2), 0.0, 0.90, 1.0, 0.5, true)
	_add_box(mb.get_st("wall_tile_cream"), col_body, Vector3(-14.5, y0 + 2.1, 23.25), Vector3(12.0, 4.2, 0.5), 0.0, 0.56, 1.0, 0.25, true)
	_add_box(mb.get_st("wall_tile_cream"), col_body, Vector3(-20.25, y0 + 2.1, 18.5), Vector3(0.5, 4.2, 10.0), 0.0, 0.58, 1.0, 0.25, true)
	_add_box(mb.get_st("wall_civic_sec"), col_body, Vector3(-8.75, y0 + 2.1, 18.5), Vector3(0.5, 4.2, 10.0), 0.0, 0.58, 1.0, 0.25, true)

	for bx: float in [-18.3, -10.7]:
		_add_box(mb.get_st("wall_tile_cream"), col_body, Vector3(bx, y0 + 0.45, 13.7), Vector3(3.8, 0.90, 0.45), 0.0, 0.54, 0.95, 0.3, true)
		_add_box(mb.get_st("shop_glass"), col_body, Vector3(bx, y0 + 2.1, 13.75), Vector3(3.8, 2.4, 0.18), 0.0, 0.90, 1.0, 0.35, true)
	_add_box(mb.get_st("concrete"), col_body, Vector3(-14.5, y0 + 3.75, 13.7), Vector3(11.8, 0.9, 0.55), 0.0, 0.72, 1.0, 0.3, true)

	_add_box(mb.get_st("soffit"), null, Vector3(-14.5, y0 + 3.42, 12.6), Vector3(12.4, 0.12, 2.1), 0.0, 0.46, 0.55, 0.5, false)
	_add_box(mb.get_st("awning_lounge"), null, Vector3(-14.5, y0 + 3.72, 12.6), Vector3(12.6, 0.52, 2.2), 0.0, 0.90, 1.0, 0.3, false)
	_add_box(mb.get_st("glow_pink"), null, Vector3(-14.5, y0 + 3.48, 11.42), Vector3(12.4, 0.12, 0.12), 0.0, 1.0, 1.0, 1.0, false)
	_add_sign_quad(mb.get_st("sign_lounge"), Vector3(-14.5, y0 + 4.45, 11.38), Vector3(0.0, 0.0, -1.0), 9.6, 1.0)

	_add_box(mb.get_st("slate"), col_body, Vector3(-14.5, y0 + 0.55, 20.6), Vector3(5.8, 1.1, 1.1), 0.0, 0.72, 1.0, 0.5, true)
	_add_box(mb.get_st("pink"), null, Vector3(-14.5, y0 + 1.14, 20.6), Vector3(6.0, 0.08, 1.25), 0.0, 0.95, 1.0, 0.5, false)
	_add_box(mb.get_st("glow_pink"), null, Vector3(-14.5, y0 + 1.05, 19.91), Vector3(5.6, 0.10, 0.08), 0.0, 1.0, 1.0, 1.0, false)
	_add_box(mb.get_st("shelves"), col_body, Vector3(-14.5, y0 + 1.15, 22.65), Vector3(8.4, 2.3, 0.55), 0.0, 0.74, 1.0, 0.5, true)
	_add_box(mb.get_st("glow_amber"), null, Vector3(-14.5, y0 + 3.65, 18.5), Vector3(6.8, 0.08, 0.35), 0.0, 1.0, 1.0, 1.0, false)
	_add_sign_quad(mb.get_st("lcars"), Vector3(-14.5, y0 + 2.95, 22.88), Vector3(0.0, 0.0, -1.0), 5.6, 1.35)

	_add_bistro_set(mb, col_body, Vector3(-18.6, y0, 11.2), "pink", shadow_xforms, shadow_alphas)
	_add_bistro_set(mb, col_body, Vector3(-15.6, y0, 11.2), "accent", shadow_xforms, shadow_alphas)

	_add_box(mb.get_st("concrete"), col_body, Vector3(-14.5, y1 - 0.12, 18.5), Vector3(12.2, 0.24, 10.4), 0.0, 0.68, 1.0, 0.3, true)
	_add_chamfered_box(mb.get_st("upper_win"), col_body, Vector3(-15.5, y1 + 1.7, 20.6), Vector3(6.4, 3.4, 4.8), 0.85, 0.0, 0.70, 1.0, 0.25, true)
	_add_chamfered_box(mb.get_st("concrete"), null, Vector3(-15.5, y2 + 0.15, 20.6), Vector3(7.2, 0.36, 5.6), 0.95, 0.0, 0.76, 1.0, 0.3, false)
	_add_box(mb.get_st("glow_pink"), null, Vector3(-15.5, y2 + 0.16, 17.75), Vector3(5.6, 0.14, 0.12), 0.0, 1.0, 1.0, 1.0, false)
	if (seed_val & 1) == 0:
		_add_rooftop_hvac(mb, Vector3(-16.2, y2 + 0.33, 21.0), 1.6, 1.4, 0.9)

	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-20.4, 0, 13.45), Vector3(-8.5, 0, 13.45), y1, 1.05, 4, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-8.5, 0, 13.45), Vector3(-8.5, 0, 17.0), y1, 1.05, 2, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-8.5, 0, 21.0), Vector3(-8.5, 0, 23.4), y1, 1.05, 1, true)
	_add_staircase(mb, col_body, Vector3(-21.6, y0, 11.4), Vector3(0.0, 0.0, 1.0), 2.0, 4.2, 6.2, 14, "concrete", "slate")
	_add_box(mb.get_st("concrete"), col_body, Vector3(-21.4, y1 - 0.12, 18.6), Vector3(2.4, 0.24, 2.2), 0.0, 0.70, 1.0, 0.3, true)


# ==============================================================================
# 6. HERO BUILDING 4 (NE): COALITION FUEL + REPAIR // CONTROL TOWER
# ==============================================================================

static func _build_repair_tower_building(mb: MeshBuckets, col_body: StaticBody3D, seed_val: int, halos: Array[Dictionary]) -> void:
	# Footprint x = +8.5 .. +20.5, z = +13.5 .. +23.5, facing -Z toward plaza
	var y0 := DECK_Y
	var y1 := y0 + 4.2
	var y2 := y1 + 3.8
	var y3 := y2 + 4.2

	_add_box(mb.get_st("pad"), col_body, Vector3(14.5, y0 + 0.035, 18.5), Vector3(11.2, 0.05, 9.2), 0.0, 0.90, 1.0, 0.3, true)
	_add_box(mb.get_st("shutter"), col_body, Vector3(14.5, y0 + 2.1, 23.25), Vector3(12.0, 4.2, 0.5), 0.0, 0.56, 1.0, 0.35, true)
	_add_box(mb.get_st("wall_civic_bay"), col_body, Vector3(8.75, y0 + 2.1, 18.5), Vector3(0.5, 4.2, 10.0), 0.0, 0.58, 1.0, 0.25, true)
	_add_box(mb.get_st("shutter"), col_body, Vector3(20.25, y0 + 2.1, 18.5), Vector3(0.5, 4.2, 10.0), 0.0, 0.58, 1.0, 0.35, true)

	_add_box(mb.get_st("shutter"), col_body, Vector3(18.0, y0 + 1.85, 13.7), Vector3(4.2, 3.7, 0.45), 0.0, 0.64, 1.0, 0.35, true)
	_add_box(mb.get_st("concrete"), col_body, Vector3(14.5, y0 + 3.8, 13.7), Vector3(11.8, 0.85, 0.55), 0.0, 0.72, 1.0, 0.3, true)

	_add_box(mb.get_st("soffit"), null, Vector3(14.5, y0 + 3.45, 12.6), Vector3(12.2, 0.14, 2.0), 0.0, 0.46, 0.55, 0.5, false)
	_add_box(mb.get_st("amber"), null, Vector3(14.5, y0 + 3.82, 12.6), Vector3(12.4, 0.55, 2.1), 0.0, 0.88, 1.0, 0.5, false)
	_add_sign_quad(mb.get_st("sign_repair"), Vector3(14.5, y0 + 4.48, 11.48), Vector3(0.0, 0.0, -1.0), 9.6, 1.0)

	_add_box(mb.get_st("trim"), col_body, Vector3(12.2, y0 + 0.55, 20.6), Vector3(4.6, 1.1, 1.0), 0.0, 0.72, 1.0, 0.5, true)
	_add_box(mb.get_st("glow_amber"), null, Vector3(12.2, y0 + 1.12, 20.6), Vector3(4.2, 0.08, 0.8), 0.0, 1.0, 1.0, 1.0, false)
	_add_box(mb.get_st("shelves"), col_body, Vector3(17.2, y0 + 1.2, 21.8), Vector3(4.4, 2.4, 0.85), 0.0, 0.72, 1.0, 0.5, true)
	_add_sign_quad(mb.get_st("lcars"), Vector3(12.2, y0 + 2.3, 22.88), Vector3(0.0, 0.0, -1.0), 4.8, 1.8)
	for tz: float in [20.4, 22.6]:
		var tank_pts := _circle_pts(0.9, 10, Vector2(21.6, tz))
		_add_extruded_poly(mb.get_st("amber"), col_body, tank_pts, y0, y0 + 3.4, 0.58, 1.0, 0.5, true)
		_add_extruded_poly(mb.get_st("chrome"), null, _circle_pts(0.95, 10, Vector2(21.6, tz)), y0 + 2.7, y0 + 2.95, 0.9, 1.0, 0.5, false)

	_add_box(mb.get_st("concrete"), col_body, Vector3(14.5, y1 - 0.12, 18.5), Vector3(12.2, 0.24, 10.4), 0.0, 0.68, 1.0, 0.3, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(8.5, 0, 13.45), Vector3(20.4, 0, 13.45), y1, 1.05, 4, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(8.5, 0, 13.45), Vector3(8.5, 0, 17.0), y1, 1.05, 2, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(8.5, 0, 21.0), Vector3(8.5, 0, 23.4), y1, 1.05, 1, true)
	_add_staircase(mb, col_body, Vector3(21.6, y0, 11.4), Vector3(0.0, 0.0, 1.0), 2.0, 4.2, 6.2, 14, "concrete", "slate")
	_add_box(mb.get_st("concrete"), col_body, Vector3(21.4, y1 - 0.12, 18.4), Vector3(2.4, 0.24, 2.0), 0.0, 0.70, 1.0, 0.3, true)

	# 2nd Floor Chamfered Tower Core + 3rd Floor Cantilevered Air-Traffic Control Cab + Spire
	_add_chamfered_box(mb.get_st("upper_win"), col_body, Vector3(16.0, y1 + 1.9, 19.2), Vector3(6.6, 3.8, 6.6), 1.0, 0.0, 0.70, 1.0, 0.25, true)
	_add_chamfered_box(mb.get_st("chrome"), null, Vector3(16.0, y2 + 0.15, 19.2), Vector3(8.2, 0.35, 8.2), 1.3, 0.0, 0.84, 1.0, 0.3, false)
	var cab_pts := _circle_pts(4.2, 8, Vector2(16.0, 19.2))
	_add_extruded_poly(mb.get_st("shop_glass"), null, cab_pts, y2 + 0.3, y2 + 3.0, 0.86, 1.0, 0.35, false)
	var cab_roof := _circle_pts(4.8, 8, Vector2(16.0, 19.2))
	_add_extruded_poly(mb.get_st("concrete"), null, cab_roof, y2 + 3.0, y2 + 3.55, 0.72, 1.0, 0.3, false)
	_add_box(mb.get_st("glow_amber"), null, Vector3(16.0, y2 + 3.25, 19.2), Vector3(7.0, 0.18, 7.0), 0.0, 1.0, 1.0, 1.0, false)
	var spire_h := 3.8 + float(absi(seed_val) % 4) * 0.5
	_add_box(mb.get_st("slate"), null, Vector3(16.0, y3 + spire_h * 0.45, 19.2), Vector3(0.55, spire_h, 0.55), 0.0, 0.82, 1.0, 0.5, false)
	_add_box(mb.get_st("glow_red"), null, Vector3(16.0, y3 + spire_h * 0.95 + 0.25, 19.2), Vector3(0.45, 0.45, 0.45), 0.0, 1.0, 1.0, 1.0, false)
	halos.append({
		"pos": Vector3(16.0, y3 + spire_h * 0.95 + 0.35, 19.2),
		"size": 4.2,
		"color": Color(1.0, 0.22, 0.14, 0.95),
		"pulse_speed": 2.4,
		"phase": 0.4,
	})


# ==============================================================================
# 7. GRAND NORTH SKYBRIDGE & NEON STARPORT GATE (z = +19.0)
# ==============================================================================

static func _build_north_skybridge_gate(mb: MeshBuckets, col_body: StaticBody3D, root: Node3D) -> void:
	var y_deck := DECK_Y + 4.2
	# Wide twin structural arch piers framing the central boulevard sightline to Pad 0 (x = -7.45 .. +7.45 open)
	for sx: float in [-1.0, 1.0]:
		_add_chamfered_box(mb.get_st("concrete"), col_body, Vector3(sx * 8.0, DECK_Y + 2.1, 19.0), Vector3(1.1, 4.2, 3.6), 0.22, 0.0, 0.56, 1.0, 0.4, true)
		_add_box(mb.get_st("chrome"), null, Vector3(sx * 7.38, DECK_Y + 2.1, 19.0), Vector3(0.16, 3.8, 1.2), 0.0, 0.90, 1.0, 0.5, false)

	_add_box(mb.get_st("concrete"), col_body, Vector3(0.0, y_deck - 0.14, 19.0), Vector3(17.2, 0.28, 3.8), 0.0, 0.68, 1.0, 0.3, true)
	_add_box(mb.get_st("soffit"), null, Vector3(0.0, y_deck - 0.30, 19.0), Vector3(14.8, 0.06, 3.6), 0.0, 0.48, 0.56, 0.5, false)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(0.0, y_deck - 0.32, 19.0), Vector3(13.8, 0.05, 0.28), 0.0, 1.0, 1.0, 1.0, false)

	# Split South railing to open twin direct boarding staircase entries at x = -6.0 and x = +6.0
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-8.5, 0, 17.2), Vector3(-7.1, 0, 17.2), y_deck, 1.05, 1, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-4.9, 0, 17.2), Vector3(4.9, 0, 17.2), y_deck, 1.05, 3, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(7.1, 0, 17.2), Vector3(8.5, 0, 17.2), y_deck, 1.05, 1, true)
	# Twin direct boarding staircases from North Boulevard directly onto the North Skybridge
	_add_staircase(mb, col_body, Vector3(-6.0, DECK_Y, 10.7), Vector3(0.0, 0.0, 1.0), 2.0, 4.2, 6.5, 14, "concrete", "slate")
	_add_staircase(mb, col_body, Vector3(6.0, DECK_Y, 10.7), Vector3(0.0, 0.0, 1.0), 2.0, 4.2, 6.5, 14, "concrete", "slate")
	# Glowing cyan boarding guide strips leading from stair landings to center gangway mouth
	for sx: float in [-1.0, 1.0]:
		_add_box(mb.get_st("glow_cyan"), null, Vector3(sx * 3.0, y_deck + 0.02, 19.0), Vector3(6.0, 0.03, 0.22), 0.0, 1.0, 1.0, 1.0, false)
		_add_box(mb.get_st("glow_amber"), null, Vector3(sx * 6.0, DECK_Y + 0.02, 10.2), Vector3(1.8, 0.03, 0.35), 0.0, 1.0, 1.0, 1.0, false)

	# Split North railing to leave a 3.4m boarding gate directly onto the Telescoping Gangway
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(-8.5, 0, 20.8), Vector3(-1.7, 0, 20.8), y_deck, 1.05, 2, true)
	_add_railing_run(mb.get_st("slate"), col_body, Vector3(1.7, 0, 20.8), Vector3(8.5, 0, 20.8), y_deck, 1.05, 2, true)

	for sx: float in [-1.0, 1.0]:
		_add_box(mb.get_st("slate"), null, Vector3(sx * 6.8, y_deck + 2.2, 19.0), Vector3(0.45, 4.4, 0.45), 0.0, 0.80, 1.0, 0.5, false)
	_add_box(mb.get_st("slate"), null, Vector3(0.0, y_deck + 3.85, 19.0), Vector3(14.6, 2.3, 0.75), 0.0, 0.82, 1.0, 0.5, false)
	_add_box(mb.get_st("glow_amber"), null, Vector3(0.0, y_deck + 5.05, 19.0), Vector3(14.8, 0.16, 0.82), 0.0, 1.0, 1.0, 1.0, false)
	_add_sign_quad(mb.get_st("sign_gate"), Vector3(0.0, y_deck + 3.85, 18.54), Vector3(0.0, 0.0, -1.0), 13.6, 2.0)
	_add_sign_quad(mb.get_st("sign_gate"), Vector3(0.0, y_deck + 3.85, 19.46), Vector3(0.0, 0.0, 1.0), 13.6, 2.0)

	# Plaza -> Skybridge Staircase Access Markers
	for sx: float in [-1.0, 1.0]:
		_add_box(mb.get_st("slate"), col_body, Vector3(sx * 7.35, DECK_Y + 1.35, 10.2), Vector3(0.24, 2.70, 0.24), 0.0, 0.68, 1.0, 0.5, true)
		_add_box(mb.get_st("slate"), null, Vector3(sx * 6.0, DECK_Y + 2.52, 10.2), Vector3(2.8, 0.55, 0.16), 0.0, 0.82, 1.0, 0.5, false)
		_add_box(mb.get_st("glow_cyan"), null, Vector3(sx * 6.0, DECK_Y + 2.84, 10.2), Vector3(2.85, 0.08, 0.20), 0.0, 1.0, 1.0, 1.0, false)
		var access_lbl := Label3D.new()
		access_lbl.name = "StairAccessSign_%s" % ("R" if sx > 0.0 else "L")
		access_lbl.text = "BERTH A-1 // CORVETTE ACCESS"
		access_lbl.position = Vector3(sx * 6.0, DECK_Y + 2.52, 10.08)
		access_lbl.rotation.y = PI
		access_lbl.font_size = 22
		access_lbl.pixel_size = 0.0065
		access_lbl.outline_size = 5
		access_lbl.modulate = Color(0.42, 0.96, 1.0)
		root.add_child(access_lbl)

	var mouth_lbl := Label3D.new()
	mouth_lbl.name = "GangwayMouthSign"
	mouth_lbl.text = "BERTH A-1 // CORVETTE ACCESS"
	mouth_lbl.position = Vector3(0.0, y_deck + 2.55, 20.65)
	mouth_lbl.rotation.y = PI
	mouth_lbl.font_size = 34
	mouth_lbl.pixel_size = 0.0085
	mouth_lbl.outline_size = 6
	mouth_lbl.modulate = Color(0.42, 0.96, 1.0)
	root.add_child(mouth_lbl)


# ==============================================================================
# 8. SOUTH TRANSIT ARCADE PAVILION & BILLBOARD (z = -24.5)
# ==============================================================================

static func _build_south_transit_arcade(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	var y0 := DECK_Y
	_add_box(mb.get_st("poster_wall"), col_body, Vector3(0.0, y0 + 2.0, -26.5), Vector3(22.0, 4.0, 0.6), 0.0, 0.56, 1.0, 0.28, true)
	for cx: float in [-10.5, -3.5, 3.5, 10.5]:
		_add_chamfered_box(mb.get_st("concrete"), col_body, Vector3(cx, y0 + 2.0, -22.8), Vector3(0.70, 4.0, 0.70), 0.14, 0.0, 0.56, 1.0, 0.4, true)
		_add_box(mb.get_st("chrome"), null, Vector3(cx, y0 + 1.8, -22.40), Vector3(0.28, 3.4, 0.12), 0.0, 0.88, 1.0, 0.5, false)

	_add_box(mb.get_st("soffit"), null, Vector3(0.0, y0 + 4.05, -24.6), Vector3(23.2, 0.18, 4.8), 0.0, 0.48, 0.58, 0.5, false)
	_add_box(mb.get_st("concrete"), null, Vector3(0.0, y0 + 4.45, -24.6), Vector3(23.8, 0.62, 5.2), 0.0, 0.80, 1.0, 0.3, false)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(0.0, y0 + 4.30, -21.95), Vector3(23.6, 0.14, 0.12), 0.0, 1.0, 1.0, 1.0, false)

	_add_vending_machine(mb, col_body, Vector3(-8.2, y0, -25.8), 0.0, shadow_xforms, shadow_alphas)
	_add_vending_machine(mb, col_body, Vector3(-6.8, y0, -25.8), 0.0, shadow_xforms, shadow_alphas)
	_add_bench(mb, col_body, Vector3(0.0, y0, -25.6), 0.0, shadow_xforms, shadow_alphas)
	_add_bench(mb, col_body, Vector3(7.0, y0, -25.6), 0.0, shadow_xforms, shadow_alphas)

	_add_rooftop_billboard(mb, Vector3(0.0, y0 + 4.76, -24.8), Vector3(0.0, 0.0, 1.0), 10.8, 4.2, "bill_jsr", 1)


# ==============================================================================
# 9. ELEVATED GLASS SKYWAY / MONORAIL BRIDGE (z = +7.8, y = 10.5, extends to city)
# ==============================================================================

static func _build_overhead_skyway(mb: MeshBuckets) -> void:
	# Spans East-West along the open z = +7.8 corridor (clear of all 4 promenade buildings)
	# and extends out to x = ±150m into the surrounding Nagai city blocks.
	var z_rail := 7.8
	var y_sky := DECK_Y + 10.5
	var span_w := 300.0

	# Structural concrete/slate rail deck & soffit
	_add_box(mb.get_st("slate"), null, Vector3(0.0, y_sky - 0.35, z_rail), Vector3(span_w, 0.60, 3.4), 0.0, 0.78, 1.0, 0.4, false)
	_add_box(mb.get_st("concrete"), null, Vector3(0.0, y_sky + 0.04, z_rail), Vector3(span_w, 0.24, 3.8), 0.0, 0.88, 1.0, 0.3, false)
	# Glass skytube walls & roof deck
	_add_box(mb.get_st("sky_glass"), null, Vector3(0.0, y_sky + 1.25, z_rail - 1.65), Vector3(span_w, 2.2, 0.12), 0.0, 0.90, 1.0, 0.35, false)
	_add_box(mb.get_st("sky_glass"), null, Vector3(0.0, y_sky + 1.25, z_rail + 1.65), Vector3(span_w, 2.2, 0.12), 0.0, 0.90, 1.0, 0.35, false)
	_add_box(mb.get_st("concrete"), null, Vector3(0.0, y_sky + 2.50, z_rail), Vector3(span_w, 0.32, 3.7), 0.0, 0.88, 1.0, 0.3, false)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(0.0, y_sky - 0.68, z_rail), Vector3(span_w - 4.0, 0.08, 0.28), 0.0, 1.0, 1.0, 1.0, false)

	# Hollow portal frame struts along the entire skyway
	var rx := -144.0
	while rx <= 144.0:
		for sz_side: float in [-1.0, 1.0]:
			_add_box(mb.get_st("trim"), null, Vector3(rx, y_sky + 1.25, z_rail + sz_side * 1.82), Vector3(0.36, 2.68, 0.28), 0.0, 0.85, 1.0, 0.5, false)
		_add_box(mb.get_st("trim"), null, Vector3(rx, y_sky + 2.68, z_rail), Vector3(0.36, 0.22, 3.92), 0.0, 0.85, 1.0, 0.5, false)
		rx += 8.0

	# Monorail concrete piers anchored cleanly outside the plaza walkways & into the city
	for px: float in [-132.0, -96.0, -60.0, -29.5, 29.5, 60.0, 96.0, 132.0]:
		var ground_y := -0.5 + (px * px) / 6800.0
		var pier_h := (y_sky - 0.55) - ground_y
		if pier_h > 1.0:
			_add_box(mb.get_st("concrete"), null, Vector3(px, ground_y + pier_h * 0.5, z_rail), Vector3(1.5, pier_h, 2.2), 0.0, 0.80, 1.0, 0.35, false)
			_add_box(mb.get_st("trim"), null, Vector3(px, y_sky - 0.85, z_rail), Vector3(2.0, 0.55, 3.6), 0.0, 0.86, 1.0, 0.5, false)


# ==============================================================================
# 10. TELESCOPING BOARDING GANGWAY (NORTH SKYBRIDGE -> BERTH A-1 AIRLOCK)
# ==============================================================================

static func _build_boarding_gangway(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	halos: Array[Dictionary],
	root: Node3D
) -> void:
	# Ramp from North Skybridge (z = 20.8, y = DECK_Y + 4.2 = 4.48) to over-ring jetway (z = 56.5, y = 21.88)
	var z_start := 20.8
	var y_start := DECK_Y + 4.2
	var z_mid := 56.5
	var y_jet := DECK_Y + 21.60  # matches 1.75x Scaled ParkedHeroShip Deck 2 Airlock Collar (21.88m in hub space)
	var rise := y_jet - y_start
	var run := z_mid - z_start
	var slope_len := sqrt(rise * rise + run * run)
	var slope_ang := atan2(rise, run)
	var ramp_basis := Basis(Vector3.RIGHT, -slope_ang)
	var n_ramp := Vector3(0.0, cos(slope_ang), -sin(slope_ang))
	var top_mid := Vector3(0.0, (y_start + y_jet) * 0.5, (z_start + z_mid) * 0.5)

	# Ramp deck + soffit + smooth collider
	var deck_xf := Transform3D(ramp_basis, top_mid - n_ramp * 0.14)
	_add_box_xform(mb.get_st("pad"), deck_xf, Vector3(3.4, 0.28, slope_len + 0.4), 0.72, 1.0, 0.5)
	_add_box_xform(mb.get_st("glow_cyan"), Transform3D(ramp_basis, top_mid - n_ramp * 0.30), Vector3(0.24, 0.06, slope_len), 1.0, 1.0, 1.0)
	_add_box_xform(mb.get_st("glow_cyan"), Transform3D(ramp_basis, top_mid + n_ramp * 2.24), Vector3(0.28, 0.06, slope_len - 1.0), 1.0, 1.0, 1.0)
	var floor_cs := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(3.4, 0.28, slope_len + 0.6)
	floor_cs.shape = floor_box
	floor_cs.transform = deck_xf
	col_body.add_child(floor_cs)

	# Ramp guardrails, translucent glazed side panels, roof & collision walls
	for sx: float in [-1.0, 1.0]:
		var rail_xf := Transform3D(ramp_basis, top_mid + Vector3(sx * 1.65, 0.0, 0.0) + n_ramp * 0.475)
		_add_box_xform(mb.get_st("slate"), rail_xf, Vector3(0.14, 0.95, slope_len), 0.72, 0.92, 0.5)
		var cap_xf := Transform3D(ramp_basis, top_mid + Vector3(sx * 1.65, 0.0, 0.0) + n_ramp * 0.98)
		_add_box_xform(mb.get_st("chrome"), cap_xf, Vector3(0.18, 0.08, slope_len), 0.90, 1.0, 0.5)
		var glass_xf := Transform3D(ramp_basis, top_mid + Vector3(sx * 1.65, 0.0, 0.0) + n_ramp * 1.70)
		_add_box_xform(mb.get_st("sky_glass"), glass_xf, Vector3(0.08, 1.36, slope_len), 0.90, 1.0, 0.35)
		var wall_xf := Transform3D(ramp_basis, top_mid + Vector3(sx * 1.65, 0.0, 0.0) + n_ramp * 1.15)
		var w_cs := CollisionShape3D.new()
		var w_box := BoxShape3D.new()
		w_box.size = Vector3(0.22, 2.4, slope_len + 0.5)
		w_cs.shape = w_box
		w_cs.transform = wall_xf
		col_body.add_child(w_cs)
	_add_box_xform(mb.get_st("sky_glass"), Transform3D(ramp_basis, top_mid + n_ramp * 2.40), Vector3(3.4, 0.08, slope_len + 0.2), 0.90, 1.0, 0.35)

	# Hollow chrome portal arch ribs & glowing floor chevron strips along ramp
	for ri in range(9):
		var t := float(ri) / 8.0
		var rib_top := Vector3(0.0, lerpf(y_start, y_jet, t), lerpf(z_start, z_mid, t))
		for sx: float in [-1.0, 1.0]:
			_add_box_xform(mb.get_st("chrome"), Transform3D(ramp_basis, rib_top + Vector3(sx * 1.76, 0.0, 0.0) + n_ramp * 1.25), Vector3(0.18, 2.55, 0.28), 0.88, 1.0, 0.5)
		_add_box_xform(mb.get_st("chrome"), Transform3D(ramp_basis, rib_top + n_ramp * 2.48), Vector3(3.70, 0.18, 0.28), 0.88, 1.0, 0.5)
		_add_box_xform(mb.get_st("glow_amber" if (ri & 1) == 0 else "glow_cyan"), Transform3D(ramp_basis, rib_top + n_ramp * 0.03), Vector3(1.6, 0.03, 0.26), 1.0, 1.0, 1.0)

	# Support pylons seated neatly onto Pad 0 bridge curbs (x = ±2.25)
	for pz: float in [39.0, 54.0]:
		var pt := clampf((pz - z_start) / run, 0.0, 1.0)
		var py_top := lerpf(y_start, y_jet, pt) - 0.25
		var ph := py_top - DECK_Y
		for sx: float in [-1.0, 1.0]:
			_add_box(mb.get_st("chrome"), col_body, Vector3(sx * 2.25, DECK_Y + ph * 0.5, pz), Vector3(0.45, ph, 0.65), 0.0, 0.64, 1.0, 0.5, true)

	# Horizontal over-ring jetway (z = 56.5 .. 67.3, clears 1.75x Alcubierre_Ring_2_Outer at 19.3m)
	var j_z0 := 56.5
	var j_z1 := 67.3
	var j_zmid := 0.5 * (j_z0 + j_z1)
	var j_len := j_z1 - j_z0
	_add_box(mb.get_st("pad"), col_body, Vector3(0.0, y_jet - 0.14, j_zmid), Vector3(3.4, 0.28, j_len), 0.0, 0.72, 1.0, 0.5, true)
	_add_box(mb.get_st("sky_glass"), null, Vector3(0.0, y_jet + 2.40, j_zmid), Vector3(3.4, 0.08, j_len), 0.0, 0.90, 1.0, 0.35, false)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(0.0, y_jet + 2.24, j_zmid), Vector3(0.28, 0.06, j_len - 0.4), 0.0, 1.0, 1.0, 1.0, false)
	for jz: float in [58.5, 62.0, 65.5]:
		_add_box(mb.get_st("glow_cyan"), null, Vector3(0.0, y_jet + 0.02, jz), Vector3(1.6, 0.03, 0.24), 0.0, 1.0, 1.0, 1.0, false)
	for sx: float in [-1.0, 1.0]:
		_add_box(mb.get_st("slate"), null, Vector3(sx * 1.65, y_jet + 0.475, j_zmid), Vector3(0.14, 0.95, j_len), 0.0, 0.72, 0.92, 0.5, false)
		_add_box(mb.get_st("chrome"), null, Vector3(sx * 1.65, y_jet + 0.98, j_zmid), Vector3(0.18, 0.08, j_len), 0.0, 0.90, 1.0, 0.5, false)
		_add_box(mb.get_st("sky_glass"), null, Vector3(sx * 1.65, y_jet + 1.70, j_zmid), Vector3(0.08, 1.36, j_len), 0.0, 0.90, 1.0, 0.35, false)
		_add_box_collider(col_body, Vector3(sx * 1.65, y_jet + 1.15, j_zmid), Vector3(0.22, 2.4, j_len), 0.0)
	for j_rib: float in [59.0, 63.0, 67.0]:
		for sx: float in [-1.0, 1.0]:
			_add_box(mb.get_st("chrome"), null, Vector3(sx * 1.76, y_jet + 1.25, j_rib), Vector3(0.18, 2.55, 0.28), 0.0, 0.88, 1.0, 0.5, false)
		_add_box(mb.get_st("chrome"), null, Vector3(0.0, y_jet + 2.48, j_rib), Vector3(3.70, 0.18, 0.28), 0.0, 0.88, 1.0, 0.5, false)

	# Widened Berth A-1 Airlock Vestibule (z = 67.3 .. 70.0, butt-to-butt with 1.75x ParkedHeroShip Docking Collar at z = 69.92)
	var v_zmid := 68.65
	var v_len := 2.70
	_add_box(mb.get_st("pad"), col_body, Vector3(0.0, y_jet - 0.14, v_zmid), Vector3(5.6, 0.28, v_len), 0.0, 0.78, 1.0, 0.5, true)
	_add_box(mb.get_st("concrete"), null, Vector3(0.0, y_jet + 2.85, v_zmid), Vector3(5.8, 0.26, v_len), 0.0, 0.82, 1.0, 0.35, false)
	_add_box(mb.get_st("glow_amber"), null, Vector3(0.0, y_jet + 2.68, v_zmid), Vector3(0.32, 0.06, 2.3), 0.0, 1.0, 1.0, 1.0, false)
	for sx: float in [-1.0, 1.0]:
		_add_box(mb.get_st("wall_civic_bay"), col_body, Vector3(sx * 2.75, y_jet + 0.475, v_zmid), Vector3(0.24, 0.95, v_len), 0.0, 0.66, 1.0, 0.3, true)
		_add_box(mb.get_st("sky_glass"), null, Vector3(sx * 2.75, y_jet + 1.85, v_zmid), Vector3(0.12, 1.75, v_len), 0.0, 0.90, 1.0, 0.35, false)
		_add_box_collider(col_body, Vector3(sx * 2.75, y_jet + 1.40, v_zmid), Vector3(0.24, 2.8, v_len), 0.0)
		_add_box(mb.get_st("slate"), col_body, Vector3(sx * 2.38, y_jet + 1.40, 69.92), Vector3(0.86, 2.8, 0.16), 0.0, 0.68, 1.0, 0.4, true)
	_add_box(mb.get_st("amber"), null, Vector3(0.0, y_jet + 2.80, 69.90), Vector3(5.2, 0.24, 0.20), 0.0, 0.95, 1.0, 0.5, false)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(0.0, y_jet + 2.65, 69.90), Vector3(4.4, 0.10, 0.12), 0.0, 1.0, 1.0, 1.0, false)

	var airlock_lbl := Label3D.new()
	airlock_lbl.name = "AirlockVestibuleSign"
	airlock_lbl.text = "BERTH A-1 // PRESS [E] TO BOARD CORVETTE"
	airlock_lbl.position = Vector3(0.0, y_jet + 2.40, 69.75)
	airlock_lbl.rotation.y = PI
	airlock_lbl.font_size = 32
	airlock_lbl.pixel_size = 0.0085
	airlock_lbl.outline_size = 6
	airlock_lbl.modulate = Color(0.38, 0.98, 0.68)
	root.add_child(airlock_lbl)

	# Quick-Status Airlock Terminal inside Berth A-1 Vestibule
	_add_chamfered_box(mb.get_st("slate"), col_body, Vector3(-2.15, y_jet + 0.65, 68.2), Vector3(0.75, 1.3, 0.65), 0.12, PI * 0.5, 0.64, 0.95, 0.5, true)
	_add_box(mb.get_st("glow_cyan"), null, Vector3(-2.12, y_jet + 1.55, 68.2), Vector3(0.10, 0.70, 0.65), 0.0, 1.0, 1.0, 1.0, false)
	halos.append({
		"pos": Vector3(-2.12, y_jet + 1.55, 68.2),
		"size": 1.8,
		"color": Color(0.30, 0.90, 1.0, 0.72),
		"pulse_speed": 1.6,
		"phase": 0.7,
	})


# ==============================================================================
# 11. BORDER BAZAAR CLUTTER, BOLLARDS, FUEL CONDUITS & DCT/PRE-DRYAS TOTEMS
# ==============================================================================

static func _build_bazaar_props_and_dct_kiosks(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	halos: Array[Dictionary],
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	var y0 := DECK_Y

	# 1. Cargo hover-pallets outside PROVISIONS 24H
	for pz: float in [-8.5, 2.8]:
		var px := -16.2
		_add_box(mb.get_st("slate"), col_body, Vector3(px, y0 + 0.14, pz), Vector3(1.8, 0.24, 1.4), 0.15, 0.60, 1.0, 0.5, true)
		_add_box(mb.get_st("amber"), col_body, Vector3(px - 0.35, y0 + 0.60, pz - 0.15), Vector3(0.75, 0.70, 0.75), 0.15, 0.74, 1.0, 0.5, true)
		_add_box(mb.get_st("trim"), col_body, Vector3(px + 0.40, y0 + 0.52, pz + 0.20), Vector3(0.65, 0.54, 0.65), -0.1, 0.74, 1.0, 0.5, true)
		_add_box(mb.get_st("glow_cyan"), null, Vector3(px, y0 + 0.04, pz), Vector3(1.5, 0.05, 1.1), 0.15, 1.0, 1.0, 1.0, false)
		shadow_xforms.append(Transform3D(Basis(Vector3.UP, 0.15).scaled(Vector3(2.3, 1.0, 1.9)), Vector3(px, y0 + 0.04, pz)))
		shadow_alphas.append(0.46)

	# 2. Spare thruster bells & hull crates outside SHIP OUTFITTER
	for oz: float in [-8.2, 2.6]:
		var ox := 16.0
		_add_box(mb.get_st("slate"), col_body, Vector3(ox, y0 + 0.50, oz), Vector3(1.3, 1.0, 1.3), -0.2, 0.58, 1.0, 0.5, true)
		_add_box(mb.get_st("gold"), null, Vector3(ox, y0 + 0.85, oz), Vector3(1.36, 0.16, 1.36), -0.2, 0.90, 1.0, 0.5, false)
		var bell_pts := _circle_pts(0.55, 8, Vector2(ox - 0.1, oz + 1.25))
		_add_extruded_poly(mb.get_st("chrome"), col_body, bell_pts, y0, y0 + 0.95, 0.62, 1.0, 0.5, true)
		shadow_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(2.1, 1.0, 2.8)), Vector3(ox, y0 + 0.04, oz + 0.5)))
		shadow_alphas.append(0.45)

	# 3. Fuel conduits from FUEL + REPAIR tanks toward Pad 0 bridge approach
	for offset_x: float in [0.0, 0.42]:
		_add_box(mb.get_st("amber" if offset_x == 0.0 else "slate"), null, Vector3(21.6 + offset_x, y0 + 0.12, 29.0), Vector3(0.24, 0.24, 12.8), 0.0, 0.64, 1.0, 0.5, false)
		_add_box(mb.get_st("amber" if offset_x == 0.0 else "slate"), null, Vector3(14.5, y0 + 0.12, 35.4 + offset_x), Vector3(14.6, 0.24, 0.24), 0.0, 0.64, 1.0, 0.5, false)

	# 4. Amber safety bollards along North Boulevard curbs (x = ±4.55)
	for bz: float in [14.5, 19.5, 24.5, 29.5]:
		for sx: float in [-1.0, 1.0]:
			var bpos := Vector3(sx * 4.55, y0, bz)
			_add_box(mb.get_st("slate"), col_body, bpos + Vector3(0.0, 0.45, 0.0), Vector3(0.28, 0.90, 0.28), 0.0, 0.58, 1.0, 1.0, true)
			_add_box(mb.get_st("glow_amber"), null, bpos + Vector3(0.0, 0.80, 0.0), Vector3(0.32, 0.14, 0.32), 0.0, 1.0, 1.0, 1.0, false)
			shadow_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.85, 1.0, 0.85)), bpos + Vector3(0.0, 0.04, 0.0)))
			shadow_alphas.append(0.42)

	# 5. Three DCT / Pre-Dryas Worldbuilding Billboard Totems around the fountain & skybridge approach
	var totems := [
		{"pos": Vector3(8.8, y0, -7.8), "rot": -PI * 0.72, "mat": "bill_dct", "halo": Color(0.30, 0.90, 1.0, 0.68)},
		{"pos": Vector3(-9.2, y0, -8.2), "rot": PI * 0.72, "mat": "bill_atlantis", "halo": Color(1.0, 0.66, 0.26, 0.68)},
		{"pos": Vector3(-5.8, y0, 8.2), "rot": PI, "mat": "bill_berth", "halo": Color(0.30, 0.90, 1.0, 0.68)},
	]
	for t in totems:
		var tpos: Vector3 = t["pos"]
		var rot_y: float = float(t["rot"])
		var fwd := Vector3(sin(rot_y), 0.0, cos(rot_y))
		_add_chamfered_box(mb.get_st("slate"), col_body, tpos + Vector3(0.0, 0.45, 0.0), Vector3(2.9, 0.9, 0.65), 0.14, rot_y, 0.56, 1.0, 0.5, true)
		_add_box(mb.get_st("chrome"), null, tpos + Vector3(0.0, 1.75, 0.0), Vector3(2.8, 1.7, 0.26), rot_y, 0.88, 1.0, 0.5, false)
		_add_sign_quad(mb.get_st(String(t["mat"])), tpos + fwd * 0.17 + Vector3(0.0, 1.75, 0.0), fwd, 2.55, 1.35)
		_add_sign_quad(mb.get_st(String(t["mat"])), tpos - fwd * 0.17 + Vector3(0.0, 1.75, 0.0), -fwd, 2.55, 1.35)
		halos.append({"pos": tpos + Vector3(0.0, 1.85, 0.0), "size": 3.0, "color": t["halo"], "pulse_speed": 1.2, "phase": tpos.x})
		shadow_xforms.append(Transform3D(Basis(Vector3.UP, rot_y).scaled(Vector3(3.4, 1.0, 1.3)), tpos + Vector3(0.0, 0.04, 0.0)))
		shadow_alphas.append(0.45)


static func _add_storefront_fill_lights(root: Node3D) -> void:
	var lights := [
		{"name": "Light_Provisions", "pos": Vector3(-22.5, DECK_Y + 3.2, -3.0), "col": Color(1.0, 0.94, 0.84)},
		{"name": "Light_Outfitter", "pos": Vector3(22.5, DECK_Y + 3.4, -3.0), "col": Color(0.84, 0.95, 1.0)},
		{"name": "Light_Lounge", "pos": Vector3(-14.5, DECK_Y + 3.2, 18.2), "col": Color(1.0, 0.72, 0.86)},
		{"name": "Light_Repair", "pos": Vector3(14.5, DECK_Y + 3.2, 18.2), "col": Color(1.0, 0.84, 0.60)},
		{"name": "Light_GangwayMid", "pos": Vector3(0.0, DECK_Y + 10.2, 37.0), "col": Color(0.75, 0.95, 1.0)},
		{"name": "Light_AirlockVestibule", "pos": Vector3(0.0, DECK_Y + 14.8, 63.5), "col": Color(0.84, 0.96, 1.0)},
	]
	for ld in lights:
		var omni := OmniLight3D.new()
		omni.name = String(ld["name"])
		omni.position = ld["pos"]
		omni.light_color = ld["col"]
		omni.light_energy = 1.55
		omni.omni_range = 13.0
		omni.shadow_enabled = false
		root.add_child(omni)


static func _spawn_outer_pad_vehicles(
	root: Node3D,
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	var shared_mats := NagaiTraffic.make_shared_vehicle_materials(Color(0.20, 0.28, 0.56))
	var parked := [
		{"pad": 2, "kind": "shuttle", "col": Color(0.16, 0.38, 0.78), "sh": Vector2(3.6, 9.6)},
		{"pad": 5, "kind": "skimmer", "col": Color(0.24, 0.78, 0.88), "sh": Vector2(2.6, 5.4)},
		{"pad": 7, "kind": "speeder", "col": Color(0.88, 0.46, 0.16), "sh": Vector2(2.6, 5.4)},
		{"pad": 10, "kind": "van", "col": Color(0.95, 0.92, 0.84), "sh": Vector2(2.8, 6.0)},
	]
	for p in parked:
		var idx: int = int(p["pad"])
		var kind: String = String(p["kind"])
		var scene: PackedScene = NagaiTraffic.VEHICLE_SCENES.get(kind)
		if scene == null:
			continue
		var ang := TAU * float(idx) / float(BRIDGE_COUNT)
		var pad_center := Vector3(sin(ang), 0.0, cos(ang)) * PAD_DIST
		var inst := scene.instantiate() as Node3D
		inst.name = "OuterPadCraft_%d_%s" % [idx, kind]
		inst.position = Vector3(pad_center.x, DECK_Y + 0.35, pad_center.z)
		inst.rotation.y = ang + 0.35
		var shell_mat := PS2MaterialLib.make_material(p["col"], null, Vector2.ONE, Color.BLACK, 0.0, Color(0.20, 0.28, 0.56), false, 0.0, 0.35, false, true)
		NagaiTraffic.style_vehicle_instance(inst, shell_mat, shared_mats)
		root.add_child(inst)

		var sh_sz: Vector2 = p["sh"]
		shadow_xforms.append(Transform3D(Basis(Vector3.UP, inst.rotation.y).scaled(Vector3(sh_sz.x, 1.0, sh_sz.y)), Vector3(pad_center.x, DECK_Y + 0.05, pad_center.z)))
		shadow_alphas.append(0.48)


# ==============================================================================
# ARCHITECTURAL PROP & GEOMETRY HELPERS
# ==============================================================================

static func _add_streetlamp(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	pos: Vector3,
	rot_y: float,
	height: float,
	halos: Array[Dictionary]
) -> void:
	_add_box(mb.get_st("slate"), col_body, Vector3(pos.x, pos.y + 0.35, pos.z), Vector3(0.45, 0.70, 0.45), rot_y, 0.60, 0.95, 1.0, true)
	_add_box(mb.get_st("slate"), null, Vector3(pos.x, pos.y + height * 0.5, pos.z), Vector3(0.20, height, 0.20), rot_y, 0.72, 1.0, 1.0, false)
	var fwd := Vector3(sin(rot_y), 0.0, cos(rot_y))
	var arm_pos := pos + fwd * 0.85 + Vector3(0.0, height - 0.15, 0.0)
	_add_box(mb.get_st("concrete"), null, arm_pos, Vector3(0.26, 0.18, 1.8), rot_y, 0.90, 1.0, 1.0, false)
	var bulb_pos := pos + fwd * 1.45 + Vector3(0.0, height - 0.26, 0.0)
	_add_box(mb.get_st("glow_warm"), null, bulb_pos, Vector3(0.40, 0.12, 0.72), rot_y, 1.0, 1.0, 1.0, false)
	halos.append({
		"pos": bulb_pos + Vector3(0.0, -0.05, 0.0),
		"size": 2.6,
		"color": Color(1.0, 0.90, 0.62, 0.80),
		"pulse_speed": 0.0,
		"phase": 0.0,
	})


static func _add_vending_machine(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	pos: Vector3,
	rot_y: float,
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	_add_box(mb.get_st("slate"), col_body, Vector3(pos.x, pos.y + 1.0, pos.z), Vector3(1.15, 2.0, 0.82), rot_y, 0.60, 1.0, 1.0, true)
	var fwd := Vector3(sin(rot_y), 0.0, cos(rot_y))
	_add_sign_quad(mb.get_st("vending"), pos + fwd * 0.445 + Vector3(0.0, 1.02, 0.0), fwd, 1.02, 1.82)
	shadow_xforms.append(Transform3D(Basis(Vector3.UP, rot_y).scaled(Vector3(1.6, 1.0, 1.25)), pos + Vector3(0.0, 0.05, 0.0)))
	shadow_alphas.append(0.42)


static func _add_bench(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	pos: Vector3,
	rot_y: float,
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	_add_box(mb.get_st("concrete"), col_body, Vector3(pos.x, pos.y + 0.24, pos.z), Vector3(2.2, 0.48, 0.62), rot_y, 0.60, 1.0, 1.0, true)
	var back_off := Vector3(sin(rot_y), 0.0, cos(rot_y)) * -0.25
	_add_box(mb.get_st("amber"), null, Vector3(pos.x + back_off.x, pos.y + 0.66, pos.z + back_off.z), Vector3(2.2, 0.36, 0.12), rot_y, 0.88, 1.0, 1.0, false)
	shadow_xforms.append(Transform3D(Basis(Vector3.UP, rot_y).scaled(Vector3(2.6, 1.0, 1.1)), pos + Vector3(0.0, 0.05, 0.0)))
	shadow_alphas.append(0.38)


static func _add_curved_bench(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	pos: Vector3,
	rot_y: float,
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	var fwd := Vector3(sin(rot_y), 0.0, cos(rot_y))
	var right := Vector3(cos(rot_y), 0.0, -sin(rot_y))
	for seg_i in [-1, 0, 1]:
		var seg_ang := rot_y + float(seg_i) * 0.24
		var seg_pos := pos + right * (float(seg_i) * 1.45) - fwd * (absf(float(seg_i)) * 0.22)
		_add_box(mb.get_st("concrete"), col_body, seg_pos + Vector3(0.0, 0.24, 0.0), Vector3(1.55, 0.48, 0.66), seg_ang, 0.60, 1.0, 1.0, true)
		var back := Vector3(sin(seg_ang), 0.0, cos(seg_ang)) * -0.27
		_add_box(mb.get_st("chrome"), null, seg_pos + back + Vector3(0.0, 0.62, 0.0), Vector3(1.55, 0.28, 0.10), seg_ang, 0.88, 1.0, 1.0, false)
	shadow_xforms.append(Transform3D(Basis(Vector3.UP, rot_y).scaled(Vector3(4.8, 1.0, 1.35)), pos + Vector3(0.0, 0.05, 0.0)))
	shadow_alphas.append(0.38)


static func _add_holo_kiosk(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	pos: Vector3,
	rot_y: float,
	use_amber: bool,
	halos: Array[Dictionary],
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	var glow_mat := "glow_amber" if use_amber else "glow_cyan"
	var halo_col := Color(1.0, 0.74, 0.28, 0.78) if use_amber else Color(0.30, 0.90, 1.0, 0.78)
	_add_chamfered_box(mb.get_st("slate"), col_body, pos + Vector3(0.0, 0.65, 0.0), Vector3(0.95, 1.30, 0.70), 0.16, rot_y, 0.56, 0.95, 0.5, true)
	_add_box(mb.get_st("chrome"), null, pos + Vector3(0.0, 1.35, 0.0), Vector3(1.02, 0.12, 0.76), rot_y, 0.90, 1.0, 0.5, false)
	_add_box(mb.get_st(glow_mat), null, pos + Vector3(0.0, 2.05, 0.0), Vector3(0.92, 1.10, 0.08), rot_y, 1.0, 1.0, 1.0, false)
	_add_box(mb.get_st("chrome"), null, pos + Vector3(0.0, 2.70, 0.0), Vector3(1.10, 0.10, 0.45), rot_y, 0.92, 1.0, 0.5, false)
	halos.append({
		"pos": pos + Vector3(0.0, 2.05, 0.0),
		"size": 2.4,
		"color": halo_col,
		"pulse_speed": 1.4,
		"phase": pos.x * 0.3,
	})
	shadow_xforms.append(Transform3D(Basis(Vector3.UP, rot_y).scaled(Vector3(1.6, 1.0, 1.3)), pos + Vector3(0.0, 0.05, 0.0)))
	shadow_alphas.append(0.42)


static func _add_planter_ferns(mb: MeshBuckets, center: Vector3) -> void:
	var st := mb.get_st("fern")
	for fi in range(6):
		var ang := TAU * float(fi) / 6.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * 0.36
		var base := center + Vector3(0.0, 0.04, 0.0)
		var tip := center + dir * 1.45 + Vector3(0.0, 0.55, 0.0)
		var c0 := Color(0.70, 0.70, 0.70).srgb_to_linear()
		var c1 := Color(1.0, 1.0, 1.0).srgb_to_linear()
		_push_tri_uv(st, base - side, base + side, tip, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1), c0, c0, c1)


static func _add_bistro_set(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	pos: Vector3,
	umbrella_mat: String,
	shadow_xforms: Array[Transform3D],
	shadow_alphas: Array[float]
) -> void:
	_add_box(mb.get_st("slate"), col_body, Vector3(pos.x, pos.y + 0.40, pos.z), Vector3(0.20, 0.80, 0.20), 0.0, 0.62, 1.0, 1.0, true)
	var top_pts := _circle_pts(0.75, 8, Vector2(pos.x, pos.z))
	_add_extruded_poly(mb.get_st("concrete"), null, top_pts, pos.y + 0.78, pos.y + 0.86, 0.92, 1.0, 1.0, false)
	_add_box(mb.get_st("slate"), null, Vector3(pos.x, pos.y + 1.65, pos.z), Vector3(0.10, 1.8, 0.10), 0.0, 0.85, 1.0, 1.0, false)
	var umb_pts := _circle_pts(1.45, 8, Vector2(pos.x, pos.z))
	_add_extruded_poly(mb.get_st(umbrella_mat), null, umb_pts, pos.y + 2.35, pos.y + 2.65, 0.88, 1.0, 1.0, false)
	shadow_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(2.8, 1.0, 2.8)), pos + Vector3(0.0, 0.05, 0.0)))
	shadow_alphas.append(0.40)


static func _add_rooftop_hvac(mb: MeshBuckets, pos: Vector3, w: float, d: float, h: float) -> void:
	_add_box(mb.get_st("slate"), null, pos + Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d), 0.0, 0.80, 1.0, 0.5, false)
	_add_box(mb.get_st("concrete"), null, pos + Vector3(0.0, h + 0.08, 0.0), Vector3(w + 0.12, 0.16, d + 0.12), 0.0, 0.90, 1.0, 0.5, false)


static func _add_rooftop_billboard(mb: MeshBuckets, pos: Vector3, normal_dir: Vector3, w: float, h: float, mat_key: String, _seed: int) -> void:
	var n := Vector3(normal_dir.x, 0.0, normal_dir.z).normalized()
	var right := Vector3(n.z, 0.0, -n.x)
	var rot_y := atan2(n.x, n.z)
	for s: float in [-0.36, 0.36]:
		var p_off := right * (s * w)
		_add_box(mb.get_st("slate"), null, pos + p_off + Vector3(0.0, h * 0.55, 0.0), Vector3(0.24, h * 1.1, 0.24), rot_y, 0.85, 1.0, 1.0, false)
	_add_box(mb.get_st("slate"), null, pos + Vector3(0.0, h * 0.65 + 0.3, 0.0), Vector3(w + 0.3, h + 0.3, 0.26), rot_y, 0.88, 1.0, 1.0, false)
	_add_sign_quad(mb.get_st(mat_key), pos + n * 0.175 + Vector3(0.0, h * 0.65 + 0.3, 0.0), n, w, h)


static func _add_staircase(
	mb: MeshBuckets,
	col_body: StaticBody3D,
	start_pos: Vector3,
	dir_xz: Vector3,
	width: float,
	total_rise: float,
	total_run: float,
	num_steps: int,
	body_mat: String,
	tread_mat: String
) -> void:
	var fwd := Vector3(dir_xz.x, 0.0, dir_xz.z).normalized()
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var rot_y := atan2(fwd.x, fwd.z)
	var step_h := total_rise / float(num_steps)
	var step_d := total_run / float(num_steps)

	for i in range(num_steps):
		var cy := start_pos.y + (float(i) + 0.5) * step_h
		var step_c := start_pos + fwd * ((float(i) + 0.5) * step_d)
		_add_box(mb.get_st(body_mat), null, Vector3(step_c.x, start_pos.y + float(i + 1) * step_h * 0.5, step_c.z), Vector3(width, float(i + 1) * step_h, step_d), rot_y, 0.80, 1.0, 0.5, false)
		_add_box(mb.get_st(tread_mat), null, Vector3(step_c.x, cy + step_h * 0.45, step_c.z), Vector3(width + 0.06, 0.08, step_d + 0.04), rot_y, 0.90, 1.0, 0.5, false)

	# Side handrails sloped along the staircase
	var p_bot_l := start_pos - right * (width * 0.5 + 0.08)
	var p_top_l := start_pos + fwd * total_run - right * (width * 0.5 + 0.08) + Vector3(0.0, total_rise, 0.0)
	var p_bot_r := start_pos + right * (width * 0.5 + 0.08)
	var p_top_r := start_pos + fwd * total_run + right * (width * 0.5 + 0.08) + Vector3(0.0, total_rise, 0.0)
	_add_railing_sloped(mb.get_st("slate"), p_bot_l, p_top_l, 0.95)
	_add_railing_sloped(mb.get_st("slate"), p_bot_r, p_top_r, 0.95)

	# Smooth invisible ramp collider over the staircase so CharacterBody3D glides smoothly
	var slope_len := sqrt(total_rise * total_rise + total_run * total_run)
	var slope_ang := atan2(total_rise, total_run)
	var mid := start_pos + fwd * (total_run * 0.5) + Vector3(0.0, total_rise * 0.5 - 0.14, 0.0)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, 0.28, slope_len + 0.35)
	cs.shape = shape
	var b := Basis(Vector3.UP, rot_y) * Basis(Vector3.RIGHT, -slope_ang)
	cs.transform = Transform3D(b, mid)
	col_body.add_child(cs)


static func _add_railing_sloped(st: SurfaceTool, p0: Vector3, p1: Vector3, height: float) -> void:
	for p: Vector3 in [p0, (p0 + p1) * 0.5, p1]:
		_add_box(st, null, p + Vector3(0.0, height * 0.5, 0.0), Vector3(0.08, height, 0.08), 0.0, 0.85, 1.0, 1.0, false)
	var span := p1 - p0
	var length := span.length()
	var mid := (p0 + p1) * 0.5 + Vector3(0.0, height, 0.0)
	var yaw := atan2(span.x, span.z)
	var pitch := asin(clampf(span.y / maxf(0.001, length), -0.99, 0.99))
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch)
	_add_box_xform(st, Transform3D(basis, mid), Vector3(0.08, 0.08, length + 0.08), 0.92, 1.0, 1.0)


static func _add_railing_run(
	st: SurfaceTool,
	col_body: StaticBody3D,
	p0: Vector3,
	p1: Vector3,
	y_base: float,
	height: float,
	posts: int,
	with_col: bool
) -> void:
	var a := Vector3(p0.x, y_base, p0.z)
	var b := Vector3(p1.x, y_base, p1.z)
	for i in range(posts + 1):
		var t := float(i) / float(maxi(1, posts))
		var p := a.lerp(b, t)
		_add_box(st, null, p + Vector3(0.0, height * 0.5, 0.0), Vector3(0.09, height, 0.09), 0.0, 0.82, 1.0, 1.0, false)
	_add_box_between(st, null, a + Vector3(0.0, height, 0.0), b + Vector3(0.0, height, 0.0), 0.09, 0.08, 0.95, 1.0, false)
	_add_box_between(st, null, a + Vector3(0.0, height * 0.52, 0.0), b + Vector3(0.0, height * 0.52, 0.0), 0.06, 0.05, 0.90, 1.0, false)
	if with_col and col_body != null:
		_add_box_between(st, col_body, a, b, 0.18, height, 1.0, 1.0, true, true)


static func _add_sign_quad(st: SurfaceTool, center: Vector3, normal_dir: Vector3, w: float, h: float) -> void:
	var n := Vector3(normal_dir.x, 0.0, normal_dir.z).normalized()
	var right := Vector3(n.z, 0.0, -n.x)
	var hw := w * 0.5
	var hh := h * 0.5
	var bl := center - right * hw - Vector3(0.0, hh, 0.0)
	var br := center + right * hw - Vector3(0.0, hh, 0.0)
	var tr := center + right * hw + Vector3(0.0, hh, 0.0)
	var tl := center - right * hw + Vector3(0.0, hh, 0.0)
	_push_quad_uv(st, bl, br, tr, tl, Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0), Color.WHITE, Color.WHITE)


static func _circle_pts(radius: float, segs: int, center: Vector2 = Vector2.ZERO) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for i in range(segs):
		# Counter-clockwise in XZ when viewed from +Y: angle decreases or (sin, cos)
		var a := -TAU * float(i) / float(segs)
		pts.append(Vector2(center.x + cos(a) * radius, center.y + sin(a) * radius))
	return pts


static func _add_ring_seg(
	st: SurfaceTool,
	r_in: float,
	r_out: float,
	a0: float,
	a1: float,
	y0: float,
	y1: float,
	ao_bot: float,
	ao_top: float,
	center: Vector2 = Vector2.ZERO
) -> void:
	# Note: in XZ viewed from +Y, increasing angle with (cos(a), sin(a)) goes CW; so negate a to go CCW
	var c0 := cos(-a0)
	var s0 := sin(-a0)
	var c1 := cos(-a1)
	var s1 := sin(-a1)
	var i0b := Vector3(center.x + c0 * r_in, y0, center.y + s0 * r_in)
	var i1b := Vector3(center.x + c1 * r_in, y0, center.y + s1 * r_in)
	var o0b := Vector3(center.x + c0 * r_out, y0, center.y + s0 * r_out)
	var o1b := Vector3(center.x + c1 * r_out, y0, center.y + s1 * r_out)
	var i0t := Vector3(i0b.x, y1, i0b.z)
	var i1t := Vector3(i1b.x, y1, i1b.z)
	var o0t := Vector3(o0b.x, y1, o0b.z)
	var o1t := Vector3(o1b.x, y1, o1b.z)

	var cb := Color(ao_bot, ao_bot, ao_bot).srgb_to_linear()
	var ct := Color(ao_top, ao_top, ao_top).srgb_to_linear()
	var seg_w := (r_out) * absf(a1 - a0)
	var h := y1 - y0
	# Outer wall, inner wall, top face (+Y)
	_push_quad_uv(st, o0b, o1b, o1t, o0t, Vector2(0, h), Vector2(seg_w, h), Vector2(seg_w, 0), Vector2(0, 0), cb, ct)
	_push_quad_uv(st, i1b, i0b, i0t, i1t, Vector2(0, h), Vector2(seg_w, h), Vector2(seg_w, 0), Vector2(0, 0), cb, ct)
	_push_quad_uv(st, i0t, o0t, o1t, i1t, Vector2(0, 0), Vector2(r_out - r_in, 0), Vector2(r_out - r_in, seg_w), Vector2(0, seg_w), ct, ct)


static func _add_landing_pad_disc(
	st: SurfaceTool,
	col_body: StaticBody3D,
	center_xz: Vector2,
	pad_r: float,
	segs: int,
	y0: float,
	y1: float
) -> void:
	var pts := _circle_pts(pad_r, segs, center_xz)
	var cb := Color(0.64, 0.64, 0.64).srgb_to_linear()
	var ct := Color(1.0, 1.0, 1.0).srgb_to_linear()
	var top_c := Vector3(center_xz.x, y1, center_xz.y)
	var bot_c := Vector3(center_xz.x, y0, center_xz.y)
	var inv_d := 1.0 / (pad_r * 2.0)
	var uv_c := Vector2(0.5, 0.5)
	for i in range(segs):
		var p0 := pts[i]
		var p1 := pts[(i + 1) % segs]
		var b0 := Vector3(p0.x, y0, p0.y)
		var b1 := Vector3(p1.x, y0, p1.y)
		var t1 := Vector3(p1.x, y1, p1.y)
		var t0 := Vector3(p0.x, y1, p0.y)
		_push_quad_uv(st, b0, b1, t1, t0, Vector2(0, 0.1), Vector2(0.1, 0.1), Vector2(0.1, 0), Vector2(0, 0), cb, ct)
		var uv0 := Vector2(0.5 - (p0.x - center_xz.x) * inv_d, 0.5 - (p0.y - center_xz.y) * inv_d)
		var uv1 := Vector2(0.5 - (p1.x - center_xz.x) * inv_d, 0.5 - (p1.y - center_xz.y) * inv_d)
		_push_tri_uv(st, top_c, t1, t0, uv_c, uv1, uv0, ct, ct, ct)
		_push_tri_uv(st, bot_c, b0, b1, uv_c, uv0, uv1, cb, cb, cb)

	if col_body != null:
		var verts := PackedVector3Array()
		for p in pts:
			verts.append(Vector3(p.x, y0, p.y))
			verts.append(Vector3(p.x, y1, p.y))
		var shape := ConvexPolygonShape3D.new()
		shape.points = verts
		var cs := CollisionShape3D.new()
		cs.shape = shape
		col_body.add_child(cs)


static func _add_chamfered_box(
	st: SurfaceTool,
	col_body: StaticBody3D,
	pos: Vector3,
	size: Vector3,
	chamfer: float,
	rot_y: float,
	ao_bot: float,
	ao_top: float,
	uv_tile_m: float,
	with_col: bool
) -> void:
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var c := clampf(chamfer, 0.05, minf(hx, hz) * 0.8)
	var local_pts: Array[Vector2] = [
		Vector2(hx, -hz + c),
		Vector2(hx - c, -hz),
		Vector2(-hx + c, -hz),
		Vector2(-hx, -hz + c),
		Vector2(-hx, hz - c),
		Vector2(-hx + c, hz),
		Vector2(hx - c, hz),
		Vector2(hx, hz - c),
	]
	var pts: Array[Vector2] = []
	var cs := cos(-rot_y)
	var sn := sin(-rot_y)
	for p in local_pts:
		pts.append(Vector2(pos.x + p.x * cs - p.y * sn, pos.z + p.x * sn + p.y * cs))
	_add_extruded_poly(st, col_body, pts, pos.y - size.y * 0.5, pos.y + size.y * 0.5, ao_bot, ao_top, uv_tile_m, with_col)


static func _add_tapered_oct_prism(
	st: SurfaceTool,
	col_body: StaticBody3D,
	base_pos: Vector3,
	rx0: float,
	rz0: float,
	rx1: float,
	rz1: float,
	height: float,
	rot_y: float,
	ao_bot: float,
	ao_top: float,
	uv_tile_m: float,
	with_col: bool
) -> void:
	var y0 := base_pos.y
	var y1 := base_pos.y + height
	var cb := Color(ao_bot, ao_bot, ao_bot).srgb_to_linear()
	var ct := Color(ao_top, ao_top, ao_top).srgb_to_linear()
	var top_c := Vector3(base_pos.x, y1, base_pos.z)
	var bot_c := Vector3(base_pos.x, y0, base_pos.z)
	var cs := cos(-rot_y)
	var sn := sin(-rot_y)

	var bot_pts: Array[Vector2] = []
	var top_pts: Array[Vector2] = []
	for i in range(8):
		var a := -TAU * (float(i) + 0.5) / 8.0
		var ca := cos(a)
		var sa := sin(a)
		var bx := ca * rx0
		var bz := sa * rz0
		var tx := ca * rx1
		var tz := sa * rz1
		bot_pts.append(Vector2(base_pos.x + bx * cs - bz * sn, base_pos.z + bx * sn + bz * cs))
		top_pts.append(Vector2(base_pos.x + tx * cs - tz * sn, base_pos.z + tx * sn + tz * cs))

	var h_uv := height * uv_tile_m
	for i in range(8):
		var ni := (i + 1) % 8
		var pb0 := bot_pts[i]
		var pb1 := bot_pts[ni]
		var pt0 := top_pts[i]
		var pt1 := top_pts[ni]
		var b0 := Vector3(pb0.x, y0, pb0.y)
		var b1 := Vector3(pb1.x, y0, pb1.y)
		var t0 := Vector3(pt0.x, y1, pt0.y)
		var t1 := Vector3(pt1.x, y1, pt1.y)
		var w := pb0.distance_to(pb1) * uv_tile_m
		_push_quad_uv(st, b0, b1, t1, t0, Vector2(0, h_uv), Vector2(w, h_uv), Vector2(w, 0), Vector2(0, 0), cb, ct)
		_push_tri_uv(st, top_c, t1, t0, Vector2(base_pos.x, base_pos.z) * uv_tile_m, pt1 * uv_tile_m, pt0 * uv_tile_m, ct, ct, ct)
		_push_tri_uv(st, bot_c, b0, b1, Vector2(base_pos.x, base_pos.z) * uv_tile_m, pb0 * uv_tile_m, pb1 * uv_tile_m, cb, cb, cb)

	if with_col and col_body != null:
		var verts := PackedVector3Array()
		for i in range(8):
			verts.append(Vector3(bot_pts[i].x, y0, bot_pts[i].y))
			verts.append(Vector3(top_pts[i].x, y1, top_pts[i].y))
		var shape := ConvexPolygonShape3D.new()
		shape.points = verts
		var cs_node := CollisionShape3D.new()
		cs_node.shape = shape
		col_body.add_child(cs_node)


static func _add_extruded_poly(
	st: SurfaceTool,
	col_body: StaticBody3D,
	pts: Array[Vector2],
	y0: float,
	y1: float,
	ao_bot: float,
	ao_top: float,
	uv_tile_m: float,
	with_col: bool
) -> void:
	var n := pts.size()
	if n < 3:
		return
	var cb := Color(ao_bot, ao_bot, ao_bot).srgb_to_linear()
	var ct := Color(ao_top, ao_top, ao_top).srgb_to_linear()
	var h := (y1 - y0) * uv_tile_m

	var cx := 0.0
	var cz := 0.0
	for p in pts:
		cx += p.x
		cz += p.y
	cx /= float(n)
	cz /= float(n)
	var top_c := Vector3(cx, y1, cz)
	var bot_c := Vector3(cx, y0, cz)

	for i in range(n):
		var p0 := pts[i]
		var p1 := pts[(i + 1) % n]
		var b0 := Vector3(p0.x, y0, p0.y)
		var b1 := Vector3(p1.x, y0, p1.y)
		var t1 := Vector3(p1.x, y1, p1.y)
		var t0 := Vector3(p0.x, y1, p0.y)
		var w := p0.distance_to(p1) * uv_tile_m
		_push_quad_uv(st, b0, b1, t1, t0, Vector2(0, h), Vector2(w, h), Vector2(w, 0), Vector2(0, 0), cb, ct)
		# Top cap (CW from +Y: top_c -> t1 -> t0)
		_push_tri_uv(st, top_c, t1, t0, Vector2(cx, cz) * uv_tile_m, p1 * uv_tile_m, p0 * uv_tile_m, ct, ct, ct)
		# Bottom cap (CW from -Y: bot_c -> b0 -> b1)
		_push_tri_uv(st, bot_c, b0, b1, Vector2(cx, cz) * uv_tile_m, p0 * uv_tile_m, p1 * uv_tile_m, cb, cb, cb)

	if with_col and col_body != null:
		var verts := PackedVector3Array()
		for p in pts:
			verts.append(Vector3(p.x, y0, p.y))
			verts.append(Vector3(p.x, y1, p.y))
		var shape := ConvexPolygonShape3D.new()
		shape.points = verts
		var cs := CollisionShape3D.new()
		cs.shape = shape
		col_body.add_child(cs)


static func _add_box_between(
	st: SurfaceTool,
	col_body: StaticBody3D,
	p0: Vector3,
	p1: Vector3,
	thickness: float,
	height: float,
	ao_bot: float,
	ao_top: float,
	with_col: bool,
	collider_only: bool = false
) -> void:
	var span := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z)
	var length := span.length()
	if length < 0.01:
		return
	var mid := Vector3((p0.x + p1.x) * 0.5, p0.y + height * 0.5, (p0.z + p1.z) * 0.5)
	var rot_y := atan2(span.x, span.z)
	if collider_only:
		_add_box_collider(col_body, mid, Vector3(thickness, height, length), rot_y)
	else:
		_add_box(st, col_body, mid, Vector3(thickness, height, length), rot_y, ao_bot, ao_top, 0.5, with_col)


static func _add_box_collider(col_body: StaticBody3D, pos: Vector3, size: Vector3, rot_y: float) -> void:
	if col_body == null:
		return
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = Transform3D(Basis(Vector3.UP, rot_y), pos)
	col_body.add_child(cs)


static func _add_box(
	st: SurfaceTool,
	col_body: StaticBody3D,
	pos: Vector3,
	size: Vector3,
	rot_y: float,
	ao_bot: float,
	ao_top: float,
	uv_tile_m: float = 0.5,
	with_col: bool = false
) -> void:
	var xf := Transform3D(Basis(Vector3.UP, rot_y), pos)
	if st != null:
		_add_box_xform(st, xf, size, ao_bot, ao_top, uv_tile_m)
	if with_col and col_body != null:
		_add_box_collider(col_body, pos, size, rot_y)


static func _add_box_xform(
	st: SurfaceTool,
	xf: Transform3D,
	size: Vector3,
	ao_bot: float,
	ao_top: float,
	uv_tile_m: float
) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5

	var b0 := xf * Vector3(-hx, -hy, -hz)
	var b1 := xf * Vector3(hx, -hy, -hz)
	var b2 := xf * Vector3(hx, -hy, hz)
	var b3 := xf * Vector3(-hx, -hy, hz)
	var t0 := xf * Vector3(-hx, hy, -hz)
	var t1 := xf * Vector3(hx, hy, -hz)
	var t2 := xf * Vector3(hx, hy, hz)
	var t3 := xf * Vector3(-hx, hy, hz)

	var cb := Color(ao_bot, ao_bot, ao_bot).srgb_to_linear()
	var ct := Color(ao_top, ao_top, ao_top).srgb_to_linear()
	var ux := size.x * uv_tile_m
	var uy := size.y * uv_tile_m
	var uz := size.z * uv_tile_m

	# Front (+Z), Back (-Z), Right (+X), Left (-X), Top (+Y), Bottom (-Y)
	_push_quad_uv(st, b3, b2, t2, t3, Vector2(0, uy), Vector2(ux, uy), Vector2(ux, 0), Vector2(0, 0), cb, ct)
	_push_quad_uv(st, b1, b0, t0, t1, Vector2(0, uy), Vector2(ux, uy), Vector2(ux, 0), Vector2(0, 0), cb, ct)
	_push_quad_uv(st, b2, b1, t1, t2, Vector2(0, uy), Vector2(uz, uy), Vector2(uz, 0), Vector2(0, 0), cb, ct)
	_push_quad_uv(st, b0, b3, t3, t0, Vector2(0, uy), Vector2(uz, uy), Vector2(uz, 0), Vector2(0, 0), cb, ct)
	_push_quad_uv(st, t0, t3, t2, t1, Vector2(0, 0), Vector2(0, uz), Vector2(ux, uz), Vector2(ux, 0), ct, ct)
	_push_quad_uv(st, b0, b1, b2, b3, Vector2(0, 0), Vector2(ux, 0), Vector2(ux, uz), Vector2(0, uz), cb, cb)


static func _push_quad_uv(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2, uvd: Vector2,
	ca: Color, ct: Color
) -> void:
	# Emit CW front-facing triangles for Godot 4
	_push_tri_uv(st, a, d, c, uva, uvd, uvc, ca, ct, ct)
	_push_tri_uv(st, a, c, b, uva, uvc, uvb, ca, ct, ca)


static func _push_tri_uv(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2,
	ca: Color, cb: Color, cc: Color
) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() > 1e-8:
		n = n.normalized()
	else:
		n = Vector3.UP
	st.set_normal(n)
	st.set_color(ca)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(cb)
	st.set_uv(uvb)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(cc)
	st.set_uv(uvc)
	st.add_vertex(c)
