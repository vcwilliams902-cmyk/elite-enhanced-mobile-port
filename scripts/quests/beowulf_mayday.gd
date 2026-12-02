class_name BeowulfMaydayQuest
extends RefCounted

## Opening "Mayday: Free Trader Beowulf" quest definition, hails, crew cards,
## and boarding manifest for SpacePlayground + AwayZone.

const BeowulfAwaySandboxRef := preload("res://scripts/away/beowulf_away_sandbox.gd")
const OutpostPresetsRef := preload("res://scripts/site/outpost_presets.gd")

const QUEST_ID := "beowulf_mayday"
const STAGE_NOT_STARTED := "NOT_STARTED"
const STAGE_BEACON_ACTIVE := "BEACON_ACTIVE"
const STAGE_SAUCER_CONTACT := "SAUCER_CONTACT"
const STAGE_READY_TO_BOARD := "READY_TO_BOARD"
const STAGE_BOARDED := "BOARDED"
const STAGE_COMPLETED := "COMPLETED"

## Phase 2 follow-up quest unlocked on Beowulf handover: jump to Barnard's Star & investigate
## the abandoned OutpostKit listening outpost for Phase 2 UFO telemetry.
const PHASE2_QUEST_ID := "signal_in_the_static"
const PHASE2_NOT_STARTED := "NOT_STARTED"
const PHASE2_TRAVEL := "TRAVEL_TO_OUTPOST"
const PHASE2_AT_OUTPOST := "AT_OUTPOST"
const PHASE2_COMPLETED := "COMPLETED"
const PHASE2_SYSTEM := "Barnard's Star"
const PHASE2_WAYPOINT_LABEL := "ABANDONED LISTENING OUTPOST"
const OUTPOST_BEACON_OFFSET_M := Vector3(-14000.0, 3200.0, -34000.0)
const OUTPOST_DESCENT_RANGE_M := 2200.0

const BEACON_OFFSET_M := Vector3(16000.0, 4200.0, -48000.0)
const ENCOUNTER_SPAWN_RANGE_M := 8500.0
const BOARDING_RANGE_M := 280.0
const BEACON_STOP_M := 1400.0


static func build_distress_hail(commander_name: String = "Vance") -> Dictionary:
	var cname := commander_name if commander_name.strip_edges() != "" else "Vance"
	return {
		"kind": QUEST_ID,
		"title": "PRIORITY DISTRESS RELAY // COALITION LISTENING POST",
		"sender": "COALITION RELAY — SOL OUTER",
		"faction": "TERRAN",
		"profile": ModularNPC.generate_profile(212, "coalition_ops", "earthling", "female"),
		"expression": "stern",
		"system": StarSystems.HOME,
		"body": "\"...Mayday, mayday! This is Free Trader Beowulf, registry S-200... unknown contact killed our jump core—taking hull fire, crew to pods—\"\n\nEnsign %s, Relay Seven caught that burst from the outer Sol lane. You're the nearest Coalition vessel on flight ops. Investigate the distress beacon." % cname,
		"choices": [
			"SET NAV COURSE TO BEOWULF BEACON",
			"LOG COORDINATES FOR LATER",
		],
	}


static func build_ensign_member(commander_name: String = "Vance") -> Dictionary:
	var cname := commander_name if commander_name.strip_edges() != "" else "Vance"
	return {
		"id": "ensign",
		"short_name": "ENSIGN",
		"name": "Ensign %s" % cname,
		"role_tag": "COMMAND",
		"faction": "TERRAN",
		"hired_label": "Cmd: Ensign %s" % cname,
		"profile": ModularNPC.generate_profile(101, "coalition_command", "earthling", "male"),
		"skills": {"pilot": 1, "gunnery": 1, "combat": 1},
	}


static func build_capt_sato_member() -> Dictionary:
	return {
		"id": "capt_sato",
		"short_name": "SATO",
		"name": "Capt. Mara Sato",
		"role_tag": "ENG+1 · LIA+1",
		"faction": "TERRAN",
		"hired_label": "Engineering: Capt. Mara Sato",
		"profile": ModularNPC.generate_profile(509, "coalition_engineer", "earthling", "female"),
		"skills": {"engineering": 1, "liaison": 1, "pilot": 1},
	}


static func boarding_manifest() -> Dictionary:
	var m := BeowulfAwaySandboxRef.default_sandbox_manifest()
	var items: Array = (m.get("interactables", []) as Array).duplicate(true)
	items.append({
		"id": "airlock_return",
		"kind": "terminal",
		"name": "Port Airlock Hatch",
		"prompt_text": "RETURN TO SHIP (UNDOCK AIRLOCK)",
		"deck": 0,
		"x": 14,
		"y": 2,
		"radius": 1.7,
	})
	m["interactables"] = items
	return m


static func build_phase2_lead_hail(commander_name: String = "Vance") -> Dictionary:
	var cname := commander_name if commander_name.strip_edges() != "" else "Vance"
	return {
		"kind": PHASE2_QUEST_ID,
		"title": "PHASE 2 LEAD // SIGNAL IN THE STATIC",
		"sender": "CAPT. MARA SATO — BEOWULF BRIDGE",
		"faction": "TERRAN",
		"profile": build_capt_sato_member()["profile"] as Dictionary,
		"expression": "neutral",
		"system": PHASE2_SYSTEM,
		"body": "Commander %s, I ran the Beowulf's flight recorder through the telemetry buffer. That saucer didn't jump blind—its hyper-wake locked onto an old Coalition listening outpost out at Barnard's Star.\n\nThe outpost was abandoned years ago, which means Freeport scavengers have probably moved in. Jump to Barnard's Star, land at the outpost pad, and pull the deep-band UFO array from the upper command loft." % cname,
		"choices": [
			"PLOT JUMP ROUTE TO BARNARD'S STAR",
			"LOG LEAD IN MISSION LOG [I]",
		],
	}


static func build_phase2_debrief_hail(commander_name: String = "Vance", bonus_relay: bool = false) -> Dictionary:
	var cname := commander_name if commander_name.strip_edges() != "" else "Vance"
	var extra := " Plus the ground relay wake-log gives us an exact harmonic match (+450 CR bonus)." if bonus_relay else ""
	return {
		"kind": PHASE2_QUEST_ID + "_debrief",
		"title": "UFO TELEMETRY VERIFIED // COALITION ARCHIVE",
		"sender": "CAPT. MARA SATO — BEOWULF BRIDGE",
		"faction": "TERRAN",
		"profile": build_capt_sato_member()["profile"] as Dictionary,
		"expression": "pleased",
		"system": PHASE2_SYSTEM,
		"body": "Clean extraction, Commander %s! The upper loft array logged three separate saucer transits—all triangulating toward the Red Zone anomaly at GJ 1111.%s\n\nCoalition Intelligence wired a +1,800 CR research bounty to your account. Whenever you're ready, the whole subsector is open." % [cname, extra],
		"choices": [
			"ACKNOWLEDGED — LOG TO ARCHIVE",
		],
	}


## Planetary OutpostKit manifest for Phase 2 ("Signal in the Static" at Barnard's Star).
static func phase2_outpost_manifest() -> Dictionary:
	return {
		"mission_id": PHASE2_QUEST_ID,
		"style": "freeport",
		"pieces": OutpostPresetsRef.outpost_compound(),
		"player_spawn": Vector3(-11.0, 0.30, -1.0),
		"player_yaw": -PI * 0.5,  # facing East (+X) toward the 2-story outpost & courtyard
		"objective": "BREACH OUTPOST COURTYARD · REACH 2ND-STORY LOFT TO DOWNLOAD UFO TELEMETRY",
		"enemies": [
			{
				"id": "scav_yard",
				"name": "Freeport Lookout",
				"role": "pirate_raider",
				"seed": 612,
				"pos": Vector3(-2.5, 0.22, 2.2),
				"hp": 42.0,
				"shield": 14.0,
				"damage": 7.0,
				"preferred_range_m": 6.5,
			},
			{
				"id": "scav_porch",
				"name": "Syndicate Enforcer",
				"role": "pirate_captain",
				"seed": 629,
				"pos": Vector3(3.4, 0.22, 0.6),
				"hp": 52.0,
				"shield": 22.0,
				"damage": 9.0,
				"preferred_range_m": 7.5,
			},
			{
				"id": "scav_balcony",
				"name": "Outpost Signals Boss",
				"role": "pirate_captain",
				"seed": 644,
				"pos": Vector3(-1.8, 3.97, 0.6),
				"hp": 62.0,
				"shield": 28.0,
				"damage": 10.0,
				"preferred_range_m": 8.0,
			},
		],
		"interactables": [
			{
				"id": "outpost_shuttle_return",
				"kind": "terminal",
				"name": "Landing Pad — Beowulf",
				"prompt_text": "RETURN TO ORBIT (BOARD BEOWULF)",
				"pos": Vector3(-12.5, 0.22, -2.5),
				"radius": 2.4,
			},
			{
				"id": "outpost_relay_log",
				"kind": "terminal",
				"name": "Ground Comm Relay",
				"prompt_text": "PULL OPTIONAL WAKE LOG (+450 CR)",
				"pos": Vector3(5.8, 0.22, 0.2),
				"radius": 2.0,
			},
			{
				"id": "outpost_ufo_array",
				"kind": "terminal",
				"name": "Deep-Band UFO Array",
				"prompt_text": "DOWNLOAD ENCRYPTED UFO TELEMETRY",
				"pos": Vector3(-4.0, 3.97, 0.4),
				"radius": 2.1,
			},
		],
	}


## Structured story quest entries for QuestLogUI (with live target system & waypoint labels).
static func quest_entries(gs: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var st1 := String(gs.call("quest_stage", QUEST_ID)) if gs != null else STAGE_NOT_STARTED
	var desc1 := "Launch into Sol orbit and answer the Coalition distress relay."
	var wp1 := ""
	match st1:
		STAGE_BEACON_ACTIVE, STAGE_SAUCER_CONTACT:
			desc1 = "Cruise to the BEOWULF DISTRESS BEACON in Sol orbit and investigate."
			wp1 = "BEOWULF DISTRESS BEACON"
		STAGE_READY_TO_BOARD, STAGE_BOARDED:
			desc1 = "Close within 280m of the adrift Beowulf and press [ENTER/F] to board and rescue Capt. Sato."
			wp1 = "BEOWULF DISTRESS BEACON"
		STAGE_COMPLETED:
			desc1 = "Capt. Mara Sato rescued and Free Trader Beowulf claimed."
	out.append({
		"id": QUEST_ID,
		"title": "PHASE 1: MAYDAY — FREE TRADER BEOWULF",
		"stage": st1,
		"completed": st1 == STAGE_COMPLETED,
		"target_system": StarSystems.HOME,
		"waypoint_label": wp1,
		"summary": desc1,
	})

	var st2 := String(gs.call("quest_stage", PHASE2_QUEST_ID)) if gs != null else PHASE2_NOT_STARTED
	if st1 == STAGE_COMPLETED or st2 != PHASE2_NOT_STARTED:
		var desc2 := "Jump to Barnard's Star and investigate the Abandoned Listening Outpost for UFO telemetry."
		var wp2 := ""
		if st2 == PHASE2_TRAVEL or st2 == PHASE2_AT_OUTPOST:
			if gs != null and String(gs.get("current_system")) == PHASE2_SYSTEM:
				desc2 = "Cruise to ABANDONED LISTENING OUTPOST in Barnard's Star and press [ENTER/F] to descend."
				wp2 = PHASE2_WAYPOINT_LABEL
			else:
				desc2 = "Jump to Barnard's Star (1 parsec hop from Sol) to locate the Abandoned Listening Outpost."
		elif st2 == PHASE2_COMPLETED:
			desc2 = "Phase 2 UFO telemetry downloaded from Barnard's Star outpost. Coordinates point toward GJ 1111."
		out.append({
			"id": PHASE2_QUEST_ID,
			"title": "PHASE 2: SIGNAL IN THE STATIC (UFO DATA)",
			"stage": st2,
			"completed": st2 == PHASE2_COMPLETED,
			"target_system": PHASE2_SYSTEM,
			"waypoint_label": wp2,
			"summary": desc2,
		})
	return out
