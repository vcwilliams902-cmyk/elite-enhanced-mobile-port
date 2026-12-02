class_name BeowulfMaydayQuest
extends RefCounted

## Opening "Mayday: Free Trader Beowulf" quest definition, hails, crew cards,
## and boarding manifest for SpacePlayground + AwayZone.

const BeowulfAwaySandboxRef := preload("res://scripts/away/beowulf_away_sandbox.gd")

const QUEST_ID := "beowulf_mayday"
const STAGE_NOT_STARTED := "NOT_STARTED"
const STAGE_BEACON_ACTIVE := "BEACON_ACTIVE"
const STAGE_SAUCER_CONTACT := "SAUCER_CONTACT"
const STAGE_READY_TO_BOARD := "READY_TO_BOARD"
const STAGE_BOARDED := "BOARDED"
const STAGE_COMPLETED := "COMPLETED"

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
