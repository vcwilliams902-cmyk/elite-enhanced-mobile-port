# Implementation Plan: *"Mayday: Free Trader Beowulf"* Vertical Slice

**Target Episode:** Opening stealth-tutorial mission proving the full *Elite × MegaTraveller × ROGUE-FP Away-Team* loop end-to-end with zero throwaway prototype code.  
**Parent Spec:** [GDD.md](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/docs/GDD.md) · **Build Order:** [ground_build_order.md](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/docs/ground_build_order.md)  
**Reused Assets (Already in Repo):** [beowulf.ship](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/ships/beowulf.ship), [linnet.ship](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/ships/linnet.ship), `assets/models/ships/ufo_bell.glb` / `ufo_manta.glb`, `assets/models/interiors/coalition_bridge_3d.glb`, and [studio_avatar.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/addons/studio_avatar/studio_avatar.gd).

---

## Architecture Overview

Rather than hardcoding a one-off mission script, the slice introduces four small, reusable building blocks that directly power future `.ship` boarding jobs and `.site` planetary Away Missions:

1. **Commander, Quest & Crew State** in [game_state.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/game_state.gd) + [save_game.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/save_game.gd).
2. **Scripted Space Encounter Hook** (`scripts/quests/beowulf_mayday.gd` + `"observe_and_ghost"` behavior in [saucer.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/combat/saucer.gd) / [combat_manager.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/combat/combat_manager.gd)).
3. **Reusable `Zone.AWAY` + `RoomKeySpawner`** inside [space_playground.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/space_playground.gd) using [ship_interior_mesher.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/ship/ship_interior_mesher.gd) with emergency lighting.
4. **Minimal Lock-On RPG Ground Combat & Interaction** (`scripts/away/away_actor.gd`, `scripts/away/ground_combat.gd`).

---

## Milestone 1 — Commander, Quest & Crew State

**Files to update:**
- [game_state.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/game_state.gd)
- [save_game.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/save_game.gd)
- [hero_ship.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/hero_ship.gd)
- [starport_plaza_hub.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/starport_plaza_hub.gd)

**Changes:**
- **Commander & Progression State in `GameState`:**
  - `commander_name: String = "Vance"` (and `commander_rank: String = "Ensign"` initially, advancing with pilot rank or quest milestones).
  - `owned_hulls: Array[String] = ["linnet"]` (or active starter shuttle id).
  - `crew_roster: Array[Dictionary] = []` — structured records `{id, name, role, portrait_seed, skills: {pilot, engineering, gunnery, computers, science, liaison, combat}}`, synced cleanly with existing `hired_crew` / `crew_bonuses()` so existing tests stay green.
  - `story_quests: Dictionary` tracking `"beowulf_mayday"` stage (`NOT_STARTED`, `BEACON_ACTIVE`, `SAUCER_CONTACT`, `READY_TO_BOARD`, `BOARDED`, `CAPTAIN_RESCUED`, `COMPLETED`) plus recovered flags (`saucer_telemetry_logged: bool`, `captain_recruited: bool`).
- **Starter Shuttle vs. Earned Beowulf:**
  - Ensure a fresh commander starts in the small starter shuttle (`linnet` from `ships/linnet.ship`, or `wren` if `linnet` is absent) while keeping `"beowulf"` unlocked via salvage in `owned_hulls` / `set_loadout(ShipLoadout.stock("beowulf"))`.
  - Keep a clean test/capture override flag or explicit loader path so [beowulf_interior_capture.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/tests/beowulf_interior_capture.gd) and [ship_file_test.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/tests/ship_file_test.gd) remain unaffected.
- **Persistence in `SaveGame`:**
  - Serialize and restore `commander_name`, `commander_rank`, `owned_hulls`, `crew_roster`, and `story_quests` inside `SaveGame.snapshot()` and `SaveGame.apply()` with safe defaults for older save files.

---

## Milestone 2 — Distress Call, Adrift Beowulf & Saucer Space Encounter

**Files to create / update:**
- *Create:* `scripts/quests/beowulf_mayday.gd` (`class_name BeowulfMaydayQuest`)
- *Update:* [space_playground.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/space_playground.gd), [saucer.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/combat/saucer.gd), [combat_manager.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/combat/combat_manager.gd), [hail_ui.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/hail_ui.gd)

**Changes:**
- **Quest Controller (`BeowulfMaydayQuest`):**
  - Holds stage helpers, Coalition Listening Post distress hail payload, Captain rescue/handover dialogue choices, and the Beowulf room-key entity manifest (spawn coordinates, pirates, locked lift, override terminal, Captain NPC, telemetry console).
- **Trigger & Distress Beacon:**
  - On first launch into Sol (when `beowulf_mayday == NOT_STARTED`), trigger the Coalition Listening Post hail via `HailUI`: *"Mayday, mayday... this is Free Trader Beowulf... drive failure near..."*
  - Accepting/acknowledging sets `BEACON_ACTIVE` and registers a `BEOWULF DISTRESS BEACON` waypoint in `SpacePlayground.waypoints` (positioned in an accessible Sol orbit pocket so cruise arrival takes ~20–30 seconds).
- **Wreck & Saucer Encounter:**
  - When the player drops/arrives within ~4 km of the beacon, instantiate the adrift `beowulf.ship` exterior via `ShipHullMesher.build_ship_node()` with darkened/powered-down running lights and a gentle drift spin.
  - Spawn 1 mysterious `Saucer` (`ufo_bell.glb` or `ufo_manta.glb`) in a new `"observe_and_ghost"` AI state in `Saucer`:
    1. Orbits the adrift Beowulf emitting a subtle sensor chime/pulse.
    2. When the player closes within ~1.4 km or fires, shifts to brief tense standoff (1–2 non-lethal warning volleys / shield graze) for *Kobayashi Maru* tension.
    3. After ~8–10 seconds or when player closes within ~650 m / damages its shields, triggers a bright hyperspace flash and despawns (`SAUCER_CONTACT -> READY_TO_BOARD`).
- **Airlock Proximity Prompt:**
  - Once `READY_TO_BOARD`, flying within ~100 m of the Beowulf's port airlock collar shows `[E] DOCK & BOARD BEOWULF` on the flight HUD.

---

## Milestone 3 — Reusable `Zone.AWAY` & `RoomKeySpawner`

**Files to create / update:**
- *Create:* `scripts/away/away_zone.gd` (`class_name AwayZone`)
- *Create:* `scripts/away/room_key_spawner.gd` (`class_name RoomKeySpawner`)
- *Update:* [space_playground.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/space_playground.gd), [ship_interior_mesher.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/ship/ship_interior_mesher.gd)

**Changes:**
- **Add `Zone.AWAY` to `SpacePlayground`:**
  - Extend `enum Zone { FLIGHT, PROMENADE, SHIP, AWAY }`.
  - Reuse the exact physics/render isolation pattern of `_ensure_ship_zone()` (`ROOM_BODY_BIT`, `ROOM_WALKER_BIT`, `ShipWindows.ROOM_LAYER`, dedicated `AWAY_ZONE_OFFSET`, and `_set_walker_in_rooms(true)`).
  - Entering `Zone.AWAY` builds/activates an `AwayZone` from a `.ship` blueprint (and later `.site`/`.bld`) plus a `room_key` entity manifest, fading cleanly from `Zone.FLIGHT`.
- **Emergency Lighting Mode in `ShipInteriorMesher`:**
  - Add `opts["lighting_mode"]` (`"normal"` default, `"emergency"` for derelicts/boarding): shifts ambient/cove strips to dim amber/red emergency lighting and reduces screen emission so the Beowulf feels dark and tense during boarding—then contrasts warmly once reclaimed.
- **Grid-to-3D `RoomKeySpawner`:**
  - Reads the target `.ship`'s `grid` (`cell_m`, `deck_height_m`, `length_cells`, `beam_cells`) and converts `(deck, x, y)` cells into local `Vector3` coordinates matching `ShipInteriorMesher`'s `to_x` / `to_z` mapping.
  - Spawns Beowulf mission entities from `BeowulfMaydayQuest`'s room key:
    - **Player Boarding Spawn:** Deck 0 Port Airlock (`A` at `(13, 2)` area).
    - **Deck 0 Cargo Pirates (`C`):** 2–3 Freeport scavengers looting near the cargo hold.
    - **Locked Grav-Lift (`T`) & Flanking Route (`^`):** Place a locked security barrier + red status light on Deck 0 `T` (`(10, 5)` area); place an **Engineering Override Terminal** in Deck 0 `J`/`E` (`(5, 3)` / `(2, 3)` area) that unlocks `T` on `[E]` interact, while leaving the aft **Ladder (`^` at `(12, 5)`)** passable as an alternate flank route.
    - **Deck 1 Galley/Corridor Guard (`G`/`c`):** 1 pirate leader + 1 guard positioned ahead of the Bridge doorway.
    - **Deck 1 Bridge (`B`):** Wounded **Beowulf Captain NPC** near the command dais (`coalition_bridge_3d.glb`) + **Saucer Telemetry Console** at the holo-pedestal.

---

## Milestone 4 — *ROGUE-FP* Action-Time Ground Combat & 4-Slot Crew HUD

**Files to create / update:**
- *Create:* `scripts/away/away_actor.gd` (`class_name AwayActor`)
- *Create:* `scripts/away/ground_combat.gd` (`class_name GroundCombat`)
- *Update:* [player_controller.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/player_controller.gd), `scripts/away/away_zone.gd`

**Changes:**
- **Continuous Action-Time Clock (*ROGUE-FP* Style, Active Only While Hostiles Alerted):**
  - Exploring cleared rooms stays smooth real-time. While alerted enemies exist, time advances smoothly with player movement (`walked_m / cell_m` = 1.0 turn beat per `1.5 m` cell) and queues `+1.0` beat per Phaser shot, ability, or `[Space]` Wait. Standing still pauses enemy steps and incoming bolts while keeping subtle breathing idles and red aim-telegraph beams visible.
- **Player Away-Team Stats, Soft Lock & 4-Slot Crew Portrait HUD:**
  - Personal Energy Shield + HP + Phaser Energy bars + 4-slot modular portrait card strip (`NpcPortrait`; Ensign in Slot 1, Captain joins Slot 2 upon rescue).
  - **Soft Target Lock (`Tab` / `R`):** Selects nearest visible pirate in forward cone, showing a target bracket, HP/Shield bar, and `[AIMING]` / `[STUNNED]` tag.
  - **Abilities:** `Phaser` (`LMB`/`F`, `+1` beat), `Stun / Overload Pulse` (`1`, `+1` beat), `Med-Hypospray` (`2`, `+1` beat), and `Wait` (`Space`, `+1` beat).
  - **Unified `[E]` Interact:** Prompts within ~2.2 m of terminals (Engineering lift override, Bridge telemetry), locked barriers, airlock hatch, or Captain NPC.
- **Pirate Actors & Grid-Backed AI (`AwayActor`):**
  - Visuals built with `addons/studio_avatar/studio_avatar.gd` (with PS2 proxy fallback), contact shadow, and glowing red aim-telegraph beam.
  - 5-state loop (`IDLE -> ALERT -> ENGAGE -> STUNNED -> DOWNED`): raycasts LOS against interior colliders, BFS-pathfinds over walkable grid cells (avoiding cargo crates), and fires telegraphed red bolts that crawl across the room strictly in action time.

---

## Milestone 5 — Captain Rescue, Salvage Handover & Verification

**Files to update / create:**
- *Update:* `scripts/quests/beowulf_mayday.gd`, [space_playground.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/space_playground.gd), `scripts/away/away_zone.gd`
- *Create:* `tests/beowulf_slice_test.gd`

**Changes:**
- **Bridge Rescue & Salvage Handover:**
  - Interacting with the Beowulf Captain after clearing the pirates (or interacting with the telemetry console + Captain) opens a `HailUI`-style portrait scene:
    - Reveals what happened (saucer killed drives, crew escaped in pods, Freeport scavengers boarded).
    - Captain signs over the **Beowulf-class Free Trader** as legal salvage (*"I can't do this anymore, Ensign—the ship is yours if you want her"*) and offers to sign on as your first crew member (`Engineering +1, Liaison +1`).
  - Collecting the saucer telemetry logs `saucer_telemetry_logged = true` and updates the active mission log with the next conspiracy lead.
- **Return to Flight in the Earned Beowulf:**
  - Walking back to the airlock (or confirming boarding departure) fades back to `Zone.FLIGHT`, adds `"beowulf"` to `GameState.owned_hulls`, calls `GameState.set_loadout(ShipLoadout.stock("beowulf"))`, rebuilds `HeroShip` as the Beowulf, restores full cabin lighting when walking your own `Zone.SHIP`, and clears the adrift wreck instance.
- **CLI Verification Plan (Headless Godot):**
  1. Write `tests/beowulf_slice_test.gd` verifying:
     - `BeowulfMaydayQuest` state progression (`NOT_STARTED -> COMPLETED`), Captain recruitment into `GameState.crew_roster`, and `"beowulf"` ownership transfer.
     - `RoomKeySpawner` cell-to-world placement on `ships/beowulf.ship` (all spawns fall inside walkable interior bounds).
     - `ShipInteriorMesher.build_interior()` with `lighting_mode = "emergency"` builds cleanly without null meshes or errors.
     - `AwayActor` / `GroundCombat` lock-on damage, shield-before-HP math, and stun/defeat state transitions.
     - `SaveGame.snapshot()` / `SaveGame.apply()` round-trip preserving `commander_name`, `story_quests`, `owned_hulls`, and `crew_roster`.
  2. Run `godot --headless --script res://tests/beowulf_slice_test.gd` plus existing regression tests (`tests/ship_file_test.gd`, `tests/ship_hull_mesher_test.gd`, `tests/save_flow_test.gd`, `tests/economy_save_test.gd`).
