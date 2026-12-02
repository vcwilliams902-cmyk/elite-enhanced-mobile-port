class_name StationTheme
extends RefCounted

## Reusable station identity, visual style, welcome flavor text, holo-ads, and mission vibe for every star system.
## Works across all station archetypes (ONEILL, CORIOLIS, RING, OUTPOST) and maps each system's economy to one of
## three distinct interior aesthetics:
##   - FRUTIGER_TOKYO     : Earth / Coalition Capital & Tourist / Agricultural garden stations (Pacifica Station)
##   - COMMERCIAL_NEON    : Contemporary sleek metropolitan / corporate hubs with towering holo-ads & dusk neon
##   - INDUSTRIAL_FOUNDRY : Bare metal, exposed steel scaffolding, overhead cranes & amber work-lights

enum Style {
	FRUTIGER_TOKYO,
	COMMERCIAL_NEON,
	INDUSTRIAL_FOUNDRY,
}

const STYLE_IDS := {
	Style.FRUTIGER_TOKYO: "FRUTIGER_TOKYO",
	Style.COMMERCIAL_NEON: "COMMERCIAL_NEON",
	Style.INDUSTRIAL_FOUNDRY: "INDUSTRIAL_FOUNDRY",
}

const STYLE_LABELS := {
	Style.FRUTIGER_TOKYO: "COALITION GARDEN CONCOURSE",
	Style.COMMERCIAL_NEON: "METROPOLITAN COMMERCIAL HUB",
	Style.INDUSTRIAL_FOUNDRY: "HEAVY INDUSTRIAL FOUNDRY",
}

const SBS := "res://assets/textures/SBS Textures/"


## Deterministically resolve the interior style for a system + station archetype.
static func style_for(system_name: String, archetype: String = "ONEILL") -> Style:
	if system_name == StarSystems.HOME:
		return Style.FRUTIGER_TOKYO
	var arch := archetype.to_upper()
	if arch == "OUTPOST":
		return Style.INDUSTRIAL_FOUNDRY
	var econ := Economy.kind_of(system_name)
	match econ:
		"Industrial", "Mining":
			return Style.INDUSTRIAL_FOUNDRY
		"High-Tech":
			return Style.COMMERCIAL_NEON
		"Tourist", "Agricultural":
			return Style.FRUTIGER_TOKYO
		_:
			return Style.COMMERCIAL_NEON


## Complete Elite-style station profile: visual theme, palette, textures, welcome text, news, holo-ads, and mission vibe.
static func for_system(system_name: String, station_name: String = "", archetype: String = "ONEILL", style_override: int = -1) -> Dictionary:
	var st: Style = style_override as Style if style_override >= 0 else style_for(system_name, archetype)
	var sname := station_name if station_name != "" else ("%s Station" % StarSystems.system_label(system_name))
	var econ := Economy.kind_of(system_name)
	var tech := Economy.tech_level(system_name)
	var h := absi(hash("station_theme|" + system_name + "|" + sname))

	match st:
		Style.FRUTIGER_TOKYO:
			var greets := [
				"%s Traffic Control: Welcome home to %s. Clear 1.0G skies and Promenade gardens await." % [sname, StarSystems.system_label(system_name)],
				"%s Concourse Authority: Approach vector nominal. Enjoy the coastal boardwalk and JET ORBITAL express." % sname,
				"%s Civic Port: Docking clamps ready. Fresh produce, civic lounges and shipyard bays are open." % sname,
			]
			return {
				"style": st,
				"style_id": STYLE_IDS[st],
				"style_label": STYLE_LABELS[st],
				"station_name": sname,
				"system_name": system_name,
				"archetype": archetype.to_upper(),
				"economy": econ,
				"tech_level": tech,
				"welcome": greets[h % greets.size()],
				"news": [
					"CIVIC BULLETIN: Cherry-blossom canal festival opens along Promenade Bay.",
					"JET ORBITAL: Express densha service running every 30 seconds to the Concourse.",
					"COALITION FLEET: Zero-G Capital Ring hosting cruiser refit at Berth Alpha.",
				],
				"holo_ads": [
					"PACIFICA AQUARIUM // OPEN 24H",
					"JET ORBITAL // PROMENADE EXPRESS",
					"COALITION CIVIC GARDENS",
					"SHIBUYA STARPORT LOUNGE",
				],
				"hide_garden_terrain": false,
				"night_blend": 0.0,
				"palette": {
					"hall_floor": Color(0.26, 0.29, 0.34),
					"hall_accent": Color(0.28, 0.86, 1.0),
					"hall_warn": Color(1.0, 0.64, 0.18),
					"ambient": Color(0.76, 0.88, 1.0),
					"ambient_energy": 0.95,
				},
				"textures": {
					"wall": SBS + "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_03-512x512.png",
					"metal": SBS + "SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_01-256x256.png",
					"floor": SBS + "SBS - Photorealistic Texture Pack 3 - 256x256/256x256/Tile/PTP-Tile_08-256x256.png",
				},
				"clients": ["Coalition Civic Bureau", "Pacifica Trade Authority", "Sol Botanical Exchange", "Orbital Transit Guild"],
				"mission_prefix": {"mining": "Civic Supply", "delivery": "Express Charter", "patrol": "Coalition Patrol"},
			}

		Style.COMMERCIAL_NEON:
			var greets := [
				"%s Exchange Control: Welcome to %s. Corporate docking tariffs apply — 24/7 holo-markets open on Concourse 1." % [sname, StarSystems.system_label(system_name)],
				"%s Commercial Hub: Bay lights green. Check the neon ticker for high-margin tech & luxury contracts." % sname,
				"%s Spire ATC: Cleared for berth approach. Watch for automated courier drones in the upper lanes." % sname,
			]
			return {
				"style": st,
				"style_id": STYLE_IDS[st],
				"style_label": STYLE_LABELS[st],
				"station_name": sname,
				"system_name": system_name,
				"archetype": archetype.to_upper(),
				"economy": econ,
				"tech_level": tech,
				"welcome": greets[h % greets.size()],
				"news": [
					"MARKET WIRE: High-Tech computer exports surging across neighboring jump gates.",
					"SPONSORED: Upgrade your warp coils at Apex Orbital — 0% financing for licensed pilots.",
					"PORT ADVISORY: Automated freight traffic heavy on outer ring lanes.",
				],
				"holo_ads": [
					"APEX HYPERDRIVES // JUMP FURTHER",
					"NEO-ORBITAL SYNTH-RAMEN // LEVEL 2",
					"24H CREDIT EXCHANGE // LOW SPREADS",
					"CYBERNETICS & AVIONICS // BAY 04",
					"STARLINE LUXURY CHARTERS",
					"QUANTUM OPTICS // HUD UPGRADES",
				],
				"hide_garden_terrain": false,
				"night_blend": 0.58,
				"palette": {
					"hall_floor": Color(0.14, 0.16, 0.22),
					"hall_accent": Color(0.95, 0.24, 0.68),
					"hall_warn": Color(0.24, 0.90, 1.0),
					"ambient": Color(0.55, 0.66, 0.96),
					"ambient_energy": 0.80,
				},
				"textures": {
					"wall": SBS + "SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_01-256x256.png",
					"metal": SBS + "SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_05-256x256.png",
					"floor": SBS + "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Concrete/Photoreal_Concrete_07-512x512.png",
				},
				"clients": ["Apex Orbital Corp", "Helios Logistics Syndicate", "Meridian Data Brokers", "Vanguard Credit Union"],
				"mission_prefix": {"mining": "Corporate Requisition", "delivery": "Priority Freight", "patrol": "Lane Enforcement"},
			}

		_:  # Style.INDUSTRIAL_FOUNDRY
			var greets := [
				"%s Foundry Control: Hard-hat zone in %s. Watch your thrusters near the ore gantries, Commander." % [sname, StarSystems.system_label(system_name)],
				"%s Refinery Deck: Mag-locks active. Raw ore buybacks and hull patch bays open on the lower scaffold." % sname,
				"%s Industrial Port: Unpressurized work bays ahead — follow amber strobe lines to Berth A-1." % sname,
			]
			return {
				"style": st,
				"style_id": STYLE_IDS[st],
				"style_label": STYLE_LABELS[st],
				"station_name": sname,
				"system_name": system_name,
				"archetype": archetype.to_upper(),
				"economy": econ,
				"tech_level": tech,
				"welcome": greets[h % greets.size()],
				"news": [
					"FOUNDRY DISPATCH: Smelter Bay 3 paying bonus credits for raw Alloys and Silicates.",
					"SAFETY NOTICE: Exposed scaffolding active along Ring Sector B — keep clear of weld arcs.",
					"MINERS UNION: Belt convoy escort needed on outer asteroid routes.",
				],
				"holo_ads": [
					"CAUTION // HIGH-TEMP SMELTER BAY",
					"UNION ORE BUYBACK // TOP RATES",
					"DOCKING CLAMP SAFETY FIRST",
					"HEAVY HULL PATCH // BAY 09",
				],
				"hide_garden_terrain": true,
				"night_blend": 0.85,
				"palette": {
					"hall_floor": Color(0.15, 0.14, 0.13),
					"hall_accent": Color(1.0, 0.56, 0.12),
					"hall_warn": Color(0.95, 0.72, 0.10),
					"ambient": Color(0.92, 0.68, 0.44),
					"ambient_energy": 0.72,
				},
				"textures": {
					"wall": SBS + "SBS - Tiny Texture Pack 3 - Medium/256x256/Metal/Metal_05-256x256.png",
					"metal": SBS + "SBS - Tiny Texture Pack 3 - Medium/256x256/Grating/Grating_06-256x256.png",
					"floor": SBS + "SBS - Photorealistic Texture Pack 1 - 256x256/256x256/Metal/Photoreal_Metal_07-512x512.png",
				},
				"clients": ["Deep-Core Miners Union", "Ironworks Orbital Foundry", "Frontier Salvage Co-op", "Belt Refinery Authority"],
				"mission_prefix": {"mining": "Foundry Ore Quota", "delivery": "Bulk Hauler Run", "patrol": "Belt Anti-Piracy"},
			}
