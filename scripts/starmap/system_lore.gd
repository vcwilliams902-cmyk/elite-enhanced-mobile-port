class_name SystemLore
extends RefCounted

## Elite (1984) + Frontier: Elite II + Freelancer system profile, government, legality,
## tech-level derivation, Goat-Soup lore generator, and live market newsfeed.
## Deterministic per system (and market_day for news), with curated infocards for anchor systems.

const GOVERNMENTS := {
	"COALITION_DEMOCRACY": {
		"name": "Coalition Democracy",
		"short": "DEMOCRACY",
		"tech_mod": 2,
		"scan_risk": "HIGH",
		"pirate_risk": 0.15,   # chance hostiles wait at the arrival gate
		"pirate_max": 1,
		"illegal": ["Narcotics", "Battle Weapons"],
		"desc": "Chartered Terran civic governance with strict customs patrols and reliable orbital infrastructure.",
	},
	"ENCLAVE_TECHNOCRACY": {
		"name": "Enclave Technocracy",
		"short": "TECHNOCRACY",
		"tech_mod": 3,
		"scan_risk": "HIGH",
		"pirate_risk": 0.2,   # chance hostiles wait at the arrival gate
		"pirate_max": 1,
		"illegal": ["Narcotics", "Battle Weapons"],
		"desc": "Research-led starport council prioritizing high-tech manufacturing, data archives, and xenobiology.",
	},
	"CORPORATE_CHARTER": {
		"name": "Corporate Charter",
		"short": "CORPORATE",
		"tech_mod": 1,
		"scan_risk": "MEDIUM",
		"pirate_risk": 0.35,   # chance hostiles wait at the arrival gate
		"pirate_max": 2,
		"illegal": ["Narcotics"],
		"desc": "Megacorp-administered commercial hub with 24/7 exchanges, low docking tariffs, and private lane security.",
	},
	"CLAN_HOLD": {
		"name": "Crimson Clan Hold",
		"short": "CLAN HOLD",
		"tech_mod": -1,
		"scan_risk": "LOW",
		"pirate_risk": 0.6,   # chance hostiles wait at the arrival gate
		"pirate_max": 2,
		"illegal": ["Narcotics"],
		"desc": "Hard-edged border domain governed by mining and mercenary houses; heavy armament is openly traded.",
	},
	"FREEPORT_ANARCHY": {
		"name": "Freeport Syndicate",
		"short": "FREEPORT",
		"tech_mod": -2,
		"scan_risk": "NONE",
		"pirate_risk": 0.85,   # chance hostiles wait at the arrival gate
		"pirate_max": 3,
		"illegal": [],
		"desc": "Unregulated outer-rim haven where customs transponders stay off and every cargo manifest has a buyer.",
	},
}

const ECON_BASE_TECH := {
	"High-Tech": 9,
	"Tourist": 7,
	"Industrial": 6,
	"Agricultural": 5,
	"Mining": 4,
}

## Curated infocards for the iconic anchor systems in GalaxyNetwork.ANCHOR_SYSTEMS.
const ANCHOR_LORE := {
	"Sol": "Cradle of the Terran Union and home to Pacifica Station's sunlit O'Neill gardens. Sol's orbital ring-yards, Saturnian ice belts, and thriving consumer markets make it the wealthiest trade hub in human space.",
	"Rigil Kentaurus": "Humanity's first interstellar colony, famed for its sun-drenched orbital hydro-rings and twin-star sunsets. Alpha Centauri feeds half the Terran core with fresh produce and fine spun textiles.",
	"Wolf 359": "A flaring red-dwarf frontier dominated by Crimson Clade ore smelters and armored belt prospectors. Pirates prowl the outer debris lanes, but cheap alloys and raw core crystals draw bold haulers daily.",
	"Sirius": "Glittering white-star metropolis of the Coalition's foremost avionics labs and quantum chip foundries. Sirius Exchange sets galactic benchmarks for computers, medical isotopes, and starship upgrades.",
	"52Tau Cet": "Peaceful agricultural ring-world celebrated for its calm 1.0G habitats, botanical canals, and heirloom teas. Steady exports of food and textiles keep Tau Ceti's jump lanes busy year-round.",
	"Ran": "Seat of the Erani Enclave, where obsidian-and-glass spires orbit a brisk orange sun. Eridani Spire's curators pay premium credits for ancient artifacts, rare data cores, and pure core crystals.",
	"Barnard's Star": "Gritty low-security anchorage carved from a retired ore-carrier hull on the edge of Terran space. Barnard's Star asks no questions at the docking clamps and runs a brisk off-manifest trade.",
	"Procyon": "High-tech Erani research concourse suspended beneath twin brilliant stars. Procyon's automated shipyards and optical labs stock some of the most advanced civilian hardware in the sector.",
	"Altair": "Bustling Freeport crossroads famous for neon cantinas, black-market auctions, and high-stakes courier runs. Fortunes are won and lost overnight along Altair Freehub's crowded trade decks.",
}

## Elite-1984-style "Goat Soup" token tables keyed by economy and flavor.
const SOUP_FAMOUS := [
	"best known for",
	"widely celebrated for",
	"mildly notorious for",
	"quietly prized by traders for",
	"famed across the jump lanes for",
]

const SOUP_ADJ := [
	"sun-bleached",
	"neon-lit",
	"zero-G",
	"flare-shielded",
	"cobalt-rimmed",
	"vintage",
	"chrome-plated",
	"mist-draped",
]

const SOUP_LANDMARK_BY_ECON := {
	"Agricultural": ["hydroponic cedar rings", "orbital rice terraces", "botanical glass domes", "tidal kelp arcologies"],
	"Industrial": ["automated smelter gantries", "heavy truss drydocks", "alloy-stamping rings", "fusion forge bays"],
	"Mining": ["magnetized ore-catcher nets", "deep-belt refinery hulks", "crystalline ice quarries", "slag-ring prospectors"],
	"High-Tech": ["quantum optic spires", "clean-room wafer habitats", "subspace relay arrays", "autonomous drone yards"],
	"Tourist": ["panoramic observatory lounges", "retro seaside promenades", "low-G sky-gardens", "midnight jazz concourses"],
}

const SOUP_QUIRK := [
	"spicy synth-ramen stalls",
	"strict docking-clamp etiquette",
	"all-night mahjong parlors",
	"legendary orbital espresso",
	"eccentric salvage auctions",
	"old-school analog flight boards",
	"fluorescent transit music",
	"fiercely competitive courier guilds",
]

const SOUP_SECOND_BY_GOV := {
	"COALITION_DEMOCRACY": [
		"Coalition customs corvettes sweep the approach lanes on the hour.",
		"Civic inspectors keep station markets orderly and contraband out of sight.",
	],
	"ENCLAVE_TECHNOCRACY": [
		"Enclave researchers regularly post generous bounties for rare artifacts and crystals.",
		"Precision traffic control and clean-room shipyards attract discerning captains.",
	],
	"CORPORATE_CHARTER": [
		"Corporate trade tickers flash nonstop across the main docking concourse.",
		"Licensed haulers enjoy swift turnaround times—provided their tariffs are paid.",
	],
	"CLAN_HOLD": [
		"Clan patrol wings respect bold pilots and pay handsomely for belt security.",
		"Armored ore barges crowd the outer buoys under watchful turret grids.",
	],
	"FREEPORT_ANARCHY": [
		"Syndicate brokers welcome unregistered cargo and rarely scan incoming holds.",
		"Keep your shields charged near the outer buoy—law ends at the docking ring.",
	],
}


## Deterministic government ID for a star system.
## Pass p_faction/p_security when called during GalaxyNetwork.build() to avoid re-entering get_galaxy().
static func government_id(system: String, p_faction: String = "", p_security: String = "") -> String:
	var fac := p_faction.to_upper()
	var sec := p_security.to_upper()
	if fac == "" or sec == "":
		var meta := GalaxyNetwork.system_info(system)
		if fac == "":
			fac = String(meta.get("faction", "TERRAN")).to_upper()
		if sec == "":
			sec = String(meta.get("security", "MEDIUM")).to_upper()
	var h := absi(hash("gov|" + system))

	if system == "Sol" or system == "Rigil Kentaurus" or system == "52Tau Cet":
		return "COALITION_DEMOCRACY"
	if system == "Sirius":
		return "CORPORATE_CHARTER"
	if system == "Ran" or system == "Procyon":
		return "ENCLAVE_TECHNOCRACY"
	if system == "Wolf 359":
		return "CLAN_HOLD"
	if system == "Barnard's Star" or system == "Altair":
		return "FREEPORT_ANARCHY"

	match fac:
		"TERRAN":
			return "COALITION_DEMOCRACY" if (sec == "HIGH" or h % 3 != 0) else "CORPORATE_CHARTER"
		"ERANI":
			return "ENCLAVE_TECHNOCRACY" if (h % 4 != 0) else "CORPORATE_CHARTER"
		"CRIMSON":
			return "CLAN_HOLD"
		"FREEPORT":
			return "FREEPORT_ANARCHY" if (sec == "LOW" or h % 3 != 0) else "CORPORATE_CHARTER"
		_:
			return "FREEPORT_ANARCHY" if sec == "LOW" else "CORPORATE_CHARTER"


static func government_info(system: String, p_faction: String = "", p_security: String = "") -> Dictionary:
	var gid := government_id(system, p_faction, p_security)
	var d: Dictionary = GOVERNMENTS.get(gid, GOVERNMENTS["CORPORATE_CHARTER"]).duplicate(true)
	d["id"] = gid
	return d


## Elite's rule of thumb: the looser the government, the likelier pirates. Sol is home space and always quiet.
static func pirate_risk(system: String) -> float:
	if system == StarSystems.HOME:
		return 0.0
	return float(government_info(system).get("pirate_risk", 0.35))


static func pirate_risk_label(system: String) -> String:
	var r := pirate_risk(system)
	if r <= 0.0:
		return "NONE"
	if r < 0.25:
		return "LOW"
	if r < 0.5:
		return "MEDIUM"
	if r < 0.75:
		return "HIGH"
	return "EXTREME"


## How many hostiles wait at the arrival gate, from two rolls in 0..1: the first decides whether any do, the second
## how many (up to the government's pirate_max).
static func arrival_hostiles(system: String, roll_any: float, roll_count: float) -> int:
	if roll_any >= pirate_risk(system):
		return 0
	var most := maxi(1, int(government_info(system).get("pirate_max", 1)))
	return 1 + mini(most - 1, int(roll_count * float(most)))


## Elite-style legible Tech Level (1..15) derived from economy + government + deterministic offset.
static func tech_level(system: String, p_faction: String = "", p_security: String = "") -> int:
	if system == "Sol":
		return 12
	if system == "Sirius":
		return 13
	if system == "Procyon":
		return 14
	if system == "Ran":
		return 11
	if system == "Wolf 359":
		return 4
	if system == "Barnard's Star":
		return 5
	var econ := Economy.kind_of(system)
	var gov := government_info(system, p_faction, p_security)
	var base := int(ECON_BASE_TECH.get(econ, 5))
	var gmod := int(gov.get("tech_mod", 0))
	var jitter := (absi(hash("tl_jit|" + system)) % 4) - 1  # -1..+2
	return clampi(base + gmod + jitter, 1, 15)


## Commodities illegal to carry or openly trade in this system.
static func illegal_goods(system: String) -> Array[String]:
	var gov := government_info(system)
	var out: Array[String] = []
	for g in (gov.get("illegal", []) as Array):
		out.append(String(g))
	return out


static func is_illegal(system: String, item: String) -> bool:
	return illegal_goods(system).has(item)


## Deterministic population & gross productivity strings (Frontier: Elite II / Elite 1984 style).
static func population_info(system: String) -> Dictionary:
	if system == "Sol":
		return {"pop_text": "14.2 Billion", "gdp_text": "98,400 M Cr"}
	if system == "Rigil Kentaurus":
		return {"pop_text": "3.4 Billion", "gdp_text": "31,200 M Cr"}
	if system == "Sirius":
		return {"pop_text": "2.9 Billion", "gdp_text": "44,800 M Cr"}
	if system == "Wolf 359":
		return {"pop_text": "420 Million", "gdp_text": "6,400 M Cr"}

	if Frontier.is_frontier(system):
		return {"pop_text": "Unknown", "gdp_text": "Unknown"}
	var meta := GalaxyNetwork.system_info(system)
	var inhabited := bool(meta.get("inhabited", true))
	var h := absi(hash("pop|" + system))
	if not inhabited:
		var k := 12 + (h % 85)
		return {"pop_text": "%d Thousand" % k, "gdp_text": "%d M Cr" % (k * 4)}

	var tl := tech_level(system)
	var dist := float(meta.get("distance_ly", 12.0))
	var scale := clampf(1.6 - dist * 0.05, 0.25, 1.5) * (0.6 + float(tl) * 0.08)
	var millions := maxi(18, roundi(scale * float(80 + (h % 920))))
	var pop_text := ("%.1f Billion" % (float(millions) / 1000.0)) if millions >= 1000 else ("%d Million" % millions)
	var gdp := maxi(120, roundi(float(millions) * float(4 + tl)))
	return {"pop_text": pop_text, "gdp_text": "%d M Cr" % gdp}


## Two-sentence system description: curated for anchor systems, Goat-Soup procedural for all others.
static func blurb(system: String, surveyed: Dictionary = {}) -> String:
	if Frontier.is_frontier(system) and not Frontier.has_survey_data(system, surveyed):
		return frontier_stub_text(system)
	if ANCHOR_LORE.has(system):
		return String(ANCHOR_LORE[system])
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash("soup|" + system))
	var label := StarSystems.system_label(system)
	var econ := Economy.kind_of(system)
	var gid := government_id(system)

	var famous := String(SOUP_FAMOUS[rng.randi() % SOUP_FAMOUS.size()])
	var adj := String(SOUP_ADJ[rng.randi() % SOUP_ADJ.size()])
	var marks: Array = SOUP_LANDMARK_BY_ECON.get(econ, SOUP_LANDMARK_BY_ECON["Industrial"])
	var landmark := String(marks[rng.randi() % marks.size()])
	var quirk := String(SOUP_QUIRK[rng.randi() % SOUP_QUIRK.size()])
	var seconds: Array = SOUP_SECOND_BY_GOV.get(gid, SOUP_SECOND_BY_GOV["CORPORATE_CHARTER"])
	var line2 := String(seconds[rng.randi() % seconds.size()])

	return "%s is %s its %s %s and %s. %s" % [label, famous, adj, landmark, quirk, line2]


## Complete system dossier dictionary for Galaxy Map and Terminal Intel screens.
static func dossier(system: String, surveyed: Dictionary = {}) -> Dictionary:
	if Frontier.is_frontier(system):
		if not Frontier.has_survey_data(system, surveyed):
			return frontier_dossier(system)
		var fmeta := Frontier.system_info(system)
		var srec: Dictionary = surveyed.get(system, {}) if surveyed.get(system, {}) is Dictionary else {}
		return {
			"system": system,
			"label": String(fmeta.get("label", StarSystems.system_label(system))),
			"station_name": "",
			"faction": Frontier.FACTION_ID,
			"security": "UNKNOWN",
			"economy": "Unclaimed",
			"tech_level": 0,
			"government": "None",
			"government_short": "NONE",
			"scan_risk": "NONE",
			"illegal_goods": [] as Array[String],
			"population": "Uninhabited",
			"gdp": "None",
			"bodies": int(srec.get("bodies", 0)),
			"blurb": blurb(system, surveyed),
			"uncharted": false,
		}
	var meta := GalaxyNetwork.system_info(system)
	var gov := government_info(system)
	var pop := population_info(system)
	return {
		"system": system,
		"label": StarSystems.system_label(system),
		"station_name": String(meta.get("station_name", "%s Station" % StarSystems.system_label(system))),
		"faction": String(meta.get("faction", "TERRAN")),
		"security": String(meta.get("security", "MEDIUM")),
		"economy": Economy.kind_of(system),
		"tech_level": tech_level(system),
		"government": String(gov["name"]),
		"government_short": String(gov["short"]),
		"scan_risk": String(gov["scan_risk"]),
		"illegal_goods": illegal_goods(system),
		"population": String(pop["pop_text"]),
		"gdp": String(pop["gdp_text"]),
		"blurb": blurb(system),
	}


## What is known of an unsurveyed frontier star: its name and class from the catalog, nothing else.
static func frontier_stub_text(system: String) -> String:
	var s := Frontier.star(system)
	var spect := String(s.get("spect", ""))
	return "%s. %s, %.1f LY from Sol. No probe has surveyed this system; its planets are unknown." % [
		Frontier.STATUS_TEXT, "Class %s star" % spect if spect != "" else "Unclassified star", float(s.get("dist_sol", 0.0))]


## Dossier for a frontier star, with the same keys as dossier() but no planet, lore or market data.
static func frontier_dossier(system: String) -> Dictionary:
	var s := Frontier.star(system)
	return {
		"system": system,
		"label": String(s.get("label", StarSystems.system_label(system))),
		"station_name": "",
		"faction": Frontier.FACTION_ID,
		"security": "UNKNOWN",
		"economy": "",
		"tech_level": 0,
		"government": "None",
		"government_short": "NONE",
		"scan_risk": "NONE",
		"illegal_goods": [] as Array[String],
		"population": "Unknown",
		"gdp": "Unknown",
		"blurb": frontier_stub_text(system),
		"spect": String(s.get("spect", "")),
		"uncharted": true,
	}


## Freelancer-style live station newsfeed combining real market rumors, local security, and station color.
static func news_feed(system: String, day: int, neighbor_systems: Array = []) -> Array[String]:
	var out: Array[String] = []

	# 1. Local or neighbor real market rumor (actionable trade tip!)
	var local_rumor := Economy.market_rumor(system, day)
	if not local_rumor.is_empty():
		out.append("MARKET WIRE: %s" % String(local_rumor["headline"]))

	for nb in neighbor_systems:
		var ns := String(nb)
		var nr := Economy.market_rumor(ns, day)
		if not nr.is_empty():
			out.append("LANE RUMOR: %s" % String(nr["headline"]))
			break

	# 2. Government / customs / security advisory
	var gov := government_info(system)
	var illegal := illegal_goods(system)
	if illegal.is_empty():
		out.append("PORT NOTICE: %s maintains open-manifest berths. Customs scanners offline." % StarSystems.system_label(system))
	else:
		out.append("CUSTOMS ADVISORY: %s enforces %s scans — prohibited cargo: %s." % [
			String(gov["name"]),
			String(gov["scan_risk"]),
			", ".join(illegal),
		])

	# 3. Station-themed local flavor
	var theme := StationTheme.for_system(system)
	var theme_news: Array = theme.get("news", [])
	if not theme_news.is_empty():
		var idx := absi(hash("news|" + system + "|" + str(day))) % theme_news.size()
		out.append(String(theme_news[idx]))

	return out
