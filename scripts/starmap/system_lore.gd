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

## Traveller-style Starport classifications (A = premier orbital shipyard, E = bare frontier pad, X = none).
const STARPORT_INFO := {
	"A": {"label": "Class A — Excellent", "short": "A-HIGHPORT", "desc": "Full orbital shipyard, refined fuel, dry-dock overhaul, and Coalition customs."},
	"B": {"label": "Class B — Good", "short": "B-STARPORT", "desc": "Orbital dry-dock repairs, refined fuel, and active commercial exchange."},
	"C": {"label": "Class C — Routine", "short": "C-ROUTINE", "desc": "Standard berths, unrefined fuel, and hull patch bays."},
	"D": {"label": "Class D — Frontier", "short": "D-FRONTIER", "desc": "Limited landing pads, basic fuel skimmers, minimal port authority."},
	"E": {"label": "Class E — Bare Pad", "short": "E-BARE", "desc": "Marked beacon and bare docking collar; no fuel or shipyard services."},
	"X": {"label": "Class X — No Starport", "short": "X-NONE", "desc": "Uncharted or interdicted orbital space; no dockable port."},
}

## SWN / Traveller-inspired World Tags that drive World Cards and local Patron contracts.
const WORLD_TAGS := {
	"ORBITAL_RINGYARDS": {
		"name": "Orbital Ring-Yards",
		"desc": "Massive dry-docks and ring-habitats dominate orbital traffic and hull contracts.",
		"job_kind": "delivery",
		"patron_role": "Yardmaster",
		"hook": "Urgent shipyard component haul needed before the dry-dock window closes.",
	},
	"CIVIC_GARDENS": {
		"name": "Civic Gardens",
		"desc": "Sunlit O'Neill botanical parks and high-trust Terran civic governance.",
		"job_kind": "courier",
		"patron_role": "Civic Attache",
		"hook": "Sealed diplomatic pouch requires a discreet, fast-jump courier.",
	},
	"DIPLOMATIC_SEAT": {
		"name": "Diplomatic Seat",
		"desc": "Treaty councils and sector envoys keep VIP charter demand steady.",
		"job_kind": "courier",
		"patron_role": "Consulate Envoy",
		"hook": "Priority treaty dispatch must reach a neighboring starport ahead of the wire.",
	},
	"TERRAFORMING_RING": {
		"name": "Hydroponic Ring",
		"desc": "Vast agricultural ring-habitats export fresh produce across the subsector.",
		"job_kind": "delivery",
		"patron_role": "Agri-Factor",
		"hook": "Perishable hydroponic culture stock needs immediate express haulage.",
	},
	"FLARE_MINERS": {
		"name": "Flare-Belt Miners",
		"desc": "Armored belt prospectors harvest core crystals between red-dwarf CME storms.",
		"job_kind": "mining",
		"patron_role": "Belt Foreman",
		"hook": "Smelter quota is short on raw ore before the next flare window.",
	},
	"OUTLAW_CLANS": {
		"name": "Outlaw Clans",
		"desc": "Armed mercenary houses and border raiders contest the outer jump lanes.",
		"job_kind": "patrol",
		"patron_role": "Lane Warden",
		"hook": "Raider pickets are ambushing freighters near the outer beacon.",
	},
	"AVIONICS_HUB": {
		"name": "Avionics Hub",
		"desc": "Quantum chip foundries and helm-computer labs set subsector tech standards.",
		"job_kind": "delivery",
		"patron_role": "Chief Architect",
		"hook": "Prototype avionics wafers require an insured transfer to an allied lab.",
	},
	"CORPORATE_CHARTER": {
		"name": "Corporate Charter",
		"desc": "Megacorp trade syndicates run 24/7 exchanges with private lane security.",
		"job_kind": "courier",
		"patron_role": "Charter Broker",
		"hook": "Encrypted quarterly ledger must beat the rival syndicate's jump packet.",
	},
	"XENO_ARCHIVES": {
		"name": "Xeno Archives",
		"desc": "Curators and xenobiologists pay top credits for Pre-Dryas relics and deep telemetry.",
		"job_kind": "courier",
		"patron_role": "Archivist",
		"hook": "Sealed survey telemetry core needs hand-delivery to an Enclave vault.",
	},
	"SAUCER_SIGHTINGS": {
		"name": "Saucer Sightings",
		"desc": "Unexplained trans-medium contacts and silent distress beacons haunt the outer shell.",
		"job_kind": "patrol",
		"patron_role": "Listening Officer",
		"hook": "Sweep the outer sensor lane and log hostile contacts near the anomaly.",
	},
	"FREEPORT_HAVEN": {
		"name": "Freeport Haven",
		"desc": "No-questions-asked docking clamps and booming off-manifest broker decks.",
		"job_kind": "smuggle",
		"patron_role": "Freeport Fixer",
		"hook": "Quiet off-manifest cargo needs a captain who ignores customs transponders.",
	},
	"BLACK_MARKET": {
		"name": "Black Market",
		"desc": "Restricted hardware, synth-stims, and unmarked salvage change hands after dark.",
		"job_kind": "smuggle",
		"patron_role": "Shadow Broker",
		"hook": "High-margin restricted lot waiting for a discreet berth transfer.",
	},
	"LISTEN_POST": {
		"name": "Listening Post",
		"desc": "Deep-space Coalition relay arrays monitor subsector jump signatures.",
		"job_kind": "courier",
		"patron_role": "Signals Chief",
		"hook": "Encrypted burst-log cassette needs physical courier verification.",
	},
	"SALVAGE_GRAVEYARD": {
		"name": "Salvage Graveyard",
		"desc": "Decommissioned hulks and derelict tugs drift in slow parking orbits.",
		"job_kind": "mining",
		"patron_role": "Salvage Boss",
		"hook": "Hull-breakers need refined alloys and silicates to finish a tug refit.",
	},
	"ICE_HARVESTERS": {
		"name": "Ice Harvesters",
		"desc": "Cryo-tankers skim cometary water and deuterium for frontier fuel depots.",
		"job_kind": "mining",
		"patron_role": "Cryo-Captain",
		"hook": "Skimmer fleet needs mineral ballast and hull metals at the depot.",
	},
	"BORDER_CLASH": {
		"name": "Border Clash",
		"desc": "Terran patrols and Crimson privateers trade warning shots along the rim.",
		"job_kind": "patrol",
		"patron_role": "Patrol Commander",
		"hook": "Hostile picket vessels have crossed the buffer line; clear them out.",
	},
	"QUARANTINE_ZONE": {
		"name": "Quarantine Zone",
		"desc": "Strict bio-containment protocols and amber travel advisories limit dock traffic.",
		"job_kind": "delivery",
		"patron_role": "Medical Officer",
		"hook": "Stabilized medical isotopes and supplies are urgently needed past the cordon.",
	},
	"PRETECH_RUINS": {
		"name": "Pretech Ruins",
		"desc": "Silent Pre-Dryas orbital beacons and fractured monoliths draw bold prospectors.",
		"job_kind": "courier",
		"patron_role": "Relic Factor",
		"hook": "Authenticated ruin survey chips need rapid transport to a buyer.",
	},
	"REFUGEE_CONCOURSE": {
		"name": "Refugee Concourse",
		"desc": "Crowded transit rings swell with colonists seeking berths to core worlds.",
		"job_kind": "delivery",
		"patron_role": "Aid Coordinator",
		"hook": "Relief food and textiles are running short on the lower concourse.",
	},
	"DEBT_COLONY": {
		"name": "Debt Colony",
		"desc": "Company-scrip mining contracts and tight port tariffs keep haulers hustling.",
		"job_kind": "mining",
		"patron_role": "Factor Steward",
		"hook": "Independent ore delivery bypasses the company monopoly for cash.",
	},
	"DEEP_SURVEY": {
		"name": "Deep Survey",
		"desc": "Cartographic vessels stage here before plunging into uncharted frontier hexes.",
		"job_kind": "courier",
		"patron_role": "Survey Director",
		"hook": "Fresh stellar drift charts need delivery to Universal Cartographics.",
	},
	"PILGRIMAGE_SHRINE": {
		"name": "Pilgrimage Ring",
		"desc": "Quiet contemplative habitats draw travelers and scholars from across the sector.",
		"job_kind": "courier",
		"patron_role": "Ring Curator",
		"hook": "Historic archival manuscripts require safe, unhurried passage.",
	},
	"SMUGGLER_COVE": {
		"name": "Smuggler's Cove",
		"desc": "Shadowed asteroid pockets hide cold-running freighters from customs sweeps.",
		"job_kind": "smuggle",
		"patron_role": "Dockmaster's Cousin",
		"hook": "Unlisted crates sit in Bay 9—no manifests, double hazard pay.",
	},
	"RESTRICTED_ORBIT": {
		"name": "Restricted Orbit",
		"desc": "Military sensor buoys and active exclusion zones guard sensitive installations.",
		"job_kind": "patrol",
		"patron_role": "Sector Marshal",
		"hook": "Unidentified intruders are probing the exclusion perimeter.",
	},
}

## Curated 24-star subsector World Cards (Sol + 23 real nearby stars around the 1-parsec hex chart).
const CURATED_WORLDS := {
	"Sol": {
		"starport": "A", "law": 6, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["ORBITAL_RINGYARDS", "CIVIC_GARDENS"],
	},
	"Rigil Kentaurus": {
		"starport": "A", "law": 5, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["TERRAFORMING_RING", "DIPLOMATIC_SEAT"],
	},
	"Barnard's Star": {
		"starport": "C", "law": 2, "gas_giant": false, "travel_zone": "AMBER",
		"tags": ["FREEPORT_HAVEN", "SALVAGE_GRAVEYARD"],
	},
	"Wolf 359": {
		"starport": "C", "law": 2, "gas_giant": false, "travel_zone": "AMBER",
		"tags": ["FLARE_MINERS", "OUTLAW_CLANS"],
	},
	"Lalande 21185": {
		"starport": "C", "law": 5, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["LISTEN_POST", "BORDER_CLASH"],
		"blurb": "Coalition signals relay perched along the Wolf 359 border corridor. Listening Post crews monitor flare-band traffic and pay generously for courier runs and outer-lane sweeps.",
	},
	"Gl 65A": {
		"starport": "D", "law": 3, "gas_giant": false, "travel_zone": "AMBER",
		"tags": ["FLARE_MINERS", "SAUCER_SIGHTINGS"],
		"blurb": "Twin flare-star binary Luyten 726-8 hosts hardy ore-skimmers and nervous sensor operators. Persistent reports of silent metallic discs near the outer belt keep hazard premiums high.",
	},
	"Sirius": {
		"starport": "A", "law": 7, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["AVIONICS_HUB", "CORPORATE_CHARTER"],
	},
	"Ross 154": {
		"starport": "D", "law": 2, "gas_giant": false, "travel_zone": "AMBER",
		"tags": ["SMUGGLER_COVE", "ICE_HARVESTERS"],
		"blurb": "A cold red-dwarf ice depot tucked off the main Terran patrol grid. Cryo-haulers top off deuterium tanks here while discreet brokers move unmanifested crates through the shadows.",
	},
	"Ross 248": {
		"starport": "D", "law": 4, "gas_giant": false, "travel_zone": "GREEN",
		"tags": ["DEEP_SURVEY", "ICE_HARVESTERS"],
		"blurb": "Quiet frontier staging anchorage favored by cartographers mapping the outer rim. Modest ice-refineries supply cheap fuel to scouts heading beyond the jump-gate web.",
	},
	"Ran": {
		"starport": "A", "law": 6, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["XENO_ARCHIVES", "PRETECH_RUINS"],
	},
	"Lacaille 9352": {
		"starport": "B", "law": 5, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["CORPORATE_CHARTER", "ORBITAL_RINGYARDS"],
		"blurb": "Orderly charter-corp transfer hub linking the inner core to the southern mining arc. Precision dry-docks and punctual freight schedules make Lacaille 9352 a favorite of tramp captains.",
	},
	"Ross 128": {
		"starport": "B", "law": 6, "gas_giant": false, "travel_zone": "GREEN",
		"tags": ["TERRAFORMING_RING", "QUARANTINE_ZONE"],
		"blurb": "Calm red-dwarf colony world under strict Coalition bio-survey protocols. Medical isotopes and clean-room hardware command premium rates at the orbital quarantine ring.",
	},
	"EZ Aqr": {
		"starport": "D", "law": 1, "gas_giant": false, "travel_zone": "AMBER",
		"tags": ["BLACK_MARKET", "SALVAGE_GRAVEYARD"],
		"blurb": "Triple-star salvage boneyard where retired freighters are stripped down to bare ribs. Freeport fixers run midnight auctions out of hollowed-out cargo barges.",
	},
	"Struve 2398 A": {
		"starport": "C", "law": 4, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["DEBT_COLONY", "ICE_HARVESTERS"],
		"blurb": "Twin-dwarf industrial outpost built around company-owned ore barges and comet skimmers. Independent haulers who bypass factor tariffs are quietly welcomed by the dock crews.",
	},
	"61    Cyg": {
		"starport": "B", "law": 5, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["DEEP_SURVEY", "SAUCER_SIGHTINGS"],
		"blurb": "Historic twin-orange jump crossroads and staging yard for deep-rim expeditions. Survey captains swap rumors of anomalous hyper-wakes logged beyond the outer comets.",
	},
	"Procyon": {
		"starport": "A", "law": 7, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["AVIONICS_HUB", "XENO_ARCHIVES"],
	},
	"Groombridge 34": {
		"starport": "C", "law": 3, "gas_giant": false, "travel_zone": "GREEN",
		"tags": ["REFUGEE_CONCOURSE", "DEBT_COLONY"],
		"blurb": "Bustling waystation habitat housing displaced frontier miners and outer-rim transit passengers. Food staples and passenger berths heading coreward are always in short supply.",
	},
	"Eps Ind": {
		"starport": "B", "law": 6, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["LISTEN_POST", "RESTRICTED_ORBIT"],
		"blurb": "Fortified Coalition naval anchorage watching the southern approaches. Strict customs checks keep lanes safe, while military couriers pay well for reliable bonded haulers.",
	},
	"GJ 1111": {
		"starport": "E", "law": 0, "gas_giant": false, "travel_zone": "RED",
		"tags": ["SAUCER_SIGHTINGS", "PRETECH_RUINS"],
		"blurb": "Dim red-dwarf anomaly zone under Coalition Red Travel Advisory. Only a bare emergency beacon orbits a field of silent Pre-Dryas debris where patrol probes routinely vanish.",
	},
	"52Tau Cet": {
		"starport": "A", "law": 6, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["TERRAFORMING_RING", "PILGRIMAGE_SHRINE"],
	},
	"Luyten's Star": {
		"starport": "C", "law": 5, "gas_giant": false, "travel_zone": "GREEN",
		"tags": ["PILGRIMAGE_SHRINE", "XENO_ARCHIVES"],
		"blurb": "Quiet academic orbital retreat tucked near the Procyon jump lane. Scholars and archivists charter steady middle-berth passage between Luyten's Star and the Erani cores.",
	},
	"Kapteyn's Star": {
		"starport": "D", "law": 2, "gas_giant": false, "travel_zone": "AMBER",
		"tags": ["PRETECH_RUINS", "BORDER_CLASH"],
		"blurb": "Ancient halo-star system scarred by Pre-Dryas orbital shards and contested claim beacons. Bold prospectors brave raider skirmishes to haul relics back to Eridani Spire.",
	},
	"Lacaille 8760": {
		"starport": "C", "law": 4, "gas_giant": true, "travel_zone": "GREEN",
		"tags": ["ICE_HARVESTERS", "REFUGEE_CONCOURSE"],
		"blurb": "Bright southern red-dwarf refueling depot with sprawling transit concourses. Gas-giant skimmers keep fuel cheap for long-range merchants.",
	},
	"Altair": {
		"starport": "B", "law": 1, "gas_giant": true, "travel_zone": "AMBER",
		"tags": ["FREEPORT_HAVEN", "BLACK_MARKET"],
	},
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


## Two-sentence system description: curated for anchor & subsector worlds, Goat-Soup procedural for all others.
static func blurb(system: String, surveyed: Dictionary = {}) -> String:
	if Frontier.is_frontier(system) and not Frontier.has_survey_data(system, surveyed):
		return frontier_stub_text(system)
	if ANCHOR_LORE.has(system):
		return String(ANCHOR_LORE[system])
	if CURATED_WORLDS.has(system) and (CURATED_WORLDS[system] as Dictionary).has("blurb"):
		return String((CURATED_WORLDS[system] as Dictionary)["blurb"])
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


## Human-readable Traveller Law Level label (0 = No Law .. 9 = Martial Lockdown).
static func law_label(law_level: int) -> String:
	if law_level <= 0:
		return "NONE (OPEN)"
	if law_level <= 2:
		return "LOW (PERMISSIVE)"
	if law_level <= 4:
		return "MODERATE"
	if law_level <= 6:
		return "STRICT (COALITION)"
	if law_level <= 8:
		return "HIGH (HEAVY SCANS)"
	return "EXTREME (LOCKDOWN)"


## Traveller / SWN World Card: Starport class, Tech Level, Law Level, Gas Giant, Travel Zone, and 2 World Tags.
## Uses CURATED_WORLDS for the 24-star Sol subsector and deterministic derivation for every other star.
static func world_card(system: String) -> Dictionary:
	if Frontier.is_frontier(system):
		var rng_f := RandomNumberGenerator.new()
		rng_f.seed = absi(hash("wc_front|" + system))
		var gg_f := rng_f.randf() < 0.45
		var t_ids_f := ["DEEP_SURVEY", "PRETECH_RUINS"] if rng_f.randf() < 0.5 else ["DEEP_SURVEY", "SAUCER_SIGHTINGS"]
		var tags_f: Array[Dictionary] = []
		for tid in t_ids_f:
			var td: Dictionary = (WORLD_TAGS[tid] as Dictionary).duplicate()
			td["id"] = tid
			tags_f.append(td)
		return {
			"system": system,
			"starport": "X",
			"starport_info": STARPORT_INFO["X"],
			"tech_level": 0,
			"law_level": 0,
			"law_label": law_label(0),
			"gas_giant": gg_f,
			"travel_zone": "AMBER",
			"tag_ids": t_ids_f,
			"tags": tags_f,
			"uwp_line": "SP-X · TL0 · LAW 0 · %s · FRONTIER" % ("GG" if gg_f else "NO-GG"),
			"curated": false,
		}

	var meta := GalaxyNetwork.system_info(system)
	var inhabited := bool(meta.get("inhabited", true))
	var tl := tech_level(system) if inhabited else 0
	var sp := "C"
	var law := 4
	var gg := false
	var zone := "GREEN"
	var tag_ids: Array[String] = []
	var is_curated := CURATED_WORLDS.has(system)

	if is_curated:
		var cw: Dictionary = CURATED_WORLDS[system]
		sp = String(cw.get("starport", "C"))
		law = int(cw.get("law", 4))
		gg = bool(cw.get("gas_giant", false))
		zone = String(cw.get("travel_zone", "GREEN"))
		for t in cw.get("tags", []):
			tag_ids.append(String(t))
	else:
		var rng := RandomNumberGenerator.new()
		rng.seed = absi(hash("wc|" + system))
		if not inhabited:
			sp = "X"
			law = 0
			gg = rng.randf() < 0.45
			zone = "AMBER" if rng.randf() < 0.3 else "GREEN"
		else:
			var stype := String(meta.get("station_type", "OUTPOST"))
			var sec := String(meta.get("security", "MEDIUM"))
			var gid := government_id(system)
			match stype:
				"ONEILL":
					sp = "A"
				"RING":
					sp = "A" if sec == "HIGH" else "B"
				"CORIOLIS":
					sp = "B" if tl >= 7 else "C"
				_:
					sp = "C" if sec != "LOW" else ("D" if rng.randf() < 0.7 else "E")
			match gid:
				"COALITION_DEMOCRACY":
					law = rng.randi_range(5, 7)
				"ENCLAVE_TECHNOCRACY":
					law = rng.randi_range(5, 8)
				"CORPORATE_CHARTER":
					law = rng.randi_range(3, 5)
				"CLAN_HOLD":
					law = rng.randi_range(1, 3)
				"FREEPORT_ANARCHY":
					law = rng.randi_range(0, 2)
			gg = rng.randf() < 0.55
			if gid == "FREEPORT_ANARCHY" or (sec == "LOW" and rng.randf() < 0.55):
				zone = "AMBER"
			elif rng.randf() < 0.06:
				zone = "RED"
			else:
				zone = "GREEN"

		var all_keys := WORLD_TAGS.keys()
		var idx1 := rng.randi() % all_keys.size()
		var idx2 := (idx1 + 1 + (rng.randi() % (all_keys.size() - 1))) % all_keys.size()
		tag_ids = [String(all_keys[idx1]), String(all_keys[idx2])]

	var tags: Array[Dictionary] = []
	for tid in tag_ids:
		if WORLD_TAGS.has(tid):
			var td: Dictionary = (WORLD_TAGS[tid] as Dictionary).duplicate()
			td["id"] = tid
			tags.append(td)

	var sp_info: Dictionary = STARPORT_INFO.get(sp, STARPORT_INFO["C"])
	var uwp := "SP-%s · TL%d · LAW %d · %s · %s" % [sp, tl, law, "GG" if gg else "NO-GG", zone]
	return {
		"system": system,
		"starport": sp,
		"starport_info": sp_info,
		"tech_level": tl,
		"law_level": law,
		"law_label": law_label(law),
		"gas_giant": gg,
		"travel_zone": zone,
		"tag_ids": tag_ids,
		"tags": tags,
		"uwp_line": uwp,
		"curated": is_curated,
	}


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
			"world_card": world_card(system),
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
		"world_card": world_card(system),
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
