# Ground & Away-Mission Build Order (*ROGUE-FP* + *Traveller* RPG)

**Goal:** Build and prove the *ROGUE-FP*-style action-time + *Ultima Underworld*-light ground RPG layer **risk-first**, verifying how boarding combat inside `beowulf.ship` feels before wiring space-to-ground plumbing or generalizing to `.site` / `.bld` worlds.  
**Related Specs:** [GDD.md](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/docs/GDD.md) · [beowulf_slice_plan.md](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/docs/beowulf_slice_plan.md)

---

## Anti-Bloat Guardrails

Keep ground gameplay tactile, atmospheric, and finishable by enforcing three rules throughout every step:

1. **Action-Time Active Only During Alerted Combat:** Exploring cleared rooms, hacking terminals, and talking to NPCs stays smooth real-time. Tactical time engages only while alerted hostiles exist, accompanied by breathing idle motion, glowing aim-telegraph beams, crawling bolts, and a crisp `TACTICAL TIME` status pill so enemies never look "frozen/bugged."
2. **Continuous Distance/Action Clock (No Twitchy Tile Borders):** Walking `cell_m` (`1.5 m` aboard ships) smoothly advances `1.0` turn beat; firing a phaser, triggering a crew ability, or pressing `[Space]` (Wait) queues `1.0` crisp beat. Standing still pauses enemy movement and bolts completely.
3. **Lean 3-Slot *Traveller* Gear (No Survival/Paperdoll Bloat):** Keep ground loadouts to **Sidearm**, **Shield/Armor**, and **Tool**, with room interactions handled through tabletop hotspots (terminals, locked hatches, crates, clues, NPCs) and the 4-portrait Away-Team HUD.

---

## Build Sequence

### Step 1 — The 2-Minute Combat Sandbox *(Complete)*
Prove the core *ROGUE-FP* boarding feel inside Cargo Hold (`C`) of [beowulf.ship](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/ships/beowulf.ship):
- Added `lighting_mode = "emergency"` + live `set_lighting_mode()` toggle and `grid_meta` / `prop_blocked_cells` metadata to [ship_interior_mesher.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/ship/ship_interior_mesher.gd).
- Built `RoomKeySpawner` ([room_key_spawner.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/away/room_key_spawner.gd)) for `(deck, x, y)` → 3D conversion and crate-aware grid BFS pathfinding.
- Built `AwayActor` ([away_actor.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/away/away_actor.gd)) and `GroundCombat` ([ground_combat.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/away/ground_combat.gd)) implementing the continuous action-time clock, soft target lock (`Tab`/`R`), Phaser (`LMB`/`F`), Stun Pulse (`1`), Med-Hypospray (`2`), Wait (`Space`), `Sfx` audio, shield flash, and elongated crawling blaster bolts.

### Step 2 — Complete 2-Deck Beowulf Mini-Dungeon *(Complete in Sandbox)*
- Built [away_interactable.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/away/away_interactable.gd) and upgraded [BeowulfAwaySandbox.tscn](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scenes/BeowulfAwaySandbox.tscn) / [beowulf_away_sandbox.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/away/beowulf_away_sandbox.gd) to the full 2-deck boarding loop:
  - Locked Deck 0 `T` grav-lift barrier + Engineering (`J`/`E`) override terminal, with the aft `^` ladder (`LadderShaft` mask fixed for Player layer 2) open as an alternate flanking route.
  - Deck 1 corridor pirates (`Freeport Breacher`, `Corsair Lt. Vex`), Bridge (`B`) wounded **Capt. Mara Sato**, and **Saucer Telemetry Console**.
  - **4-Slot Crew Portrait HUD** (Ensign in Slot 1; rescuing Capt. Sato drops her portrait into Slot 2 and restores cabin lighting to warm Coalition sand/amber).
- **Backlog Note (AI Cover Polish):** After the slice loop is wired end-to-end, upgrade `AwayActor` BFS targets to score grid cells adjacent to cargo crates / doorway corners so pirates fight in classic *Star Trek* cover-shootout beats without twitch-shooter complexity.

### Step 3 — Space Approach & Saucer Beat *(Complete)*
- Added `commander_name`, `commander_rank`, `owned_hulls`, `crew_roster`, and `story_quests` to [game_state.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/game_state.gd) and [save_game.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/save_game.gd) with backward-compatible save defaults.
- Created [beowulf_mayday.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/quests/beowulf_mayday.gd) for the Coalition Listening Post distress hail, crew cards, and `airlock_return` boarding manifest.
- Added `"observe_and_ghost"` standoff behavior (`ghosted_out`) to [saucer.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/combat/saucer.gd) and exact Sol-frame spawning (`spawn_saucer_at_sol`, `despawn_saucer`) to [combat_manager.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/combat/combat_manager.gd).
- Built reusable [away_zone.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/away/away_zone.gd) (`Zone.AWAY` at `AWAY_ZONE_OFFSET` with `frame_node` local-space math + `ROOM_BODY_BIT` isolation) and wired distress hail → beacon waypoint → adrift `beowulf.ship` + saucer standoff → `[E] DOCK & BOARD` → airlock return in [space_playground.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/space_playground.gd).

### Step 4 — Starter Shuttle → Salvage Handover *(Complete)*
- Switched default starter shuttle in [hero_ship.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/hero_ship.gd) and [starport_plaza_hub.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/starport_plaza_hub.gd) to `linnet.ship` with `starter_ship_override` preserved for test/capture scripts, and added `sync_parked_ship_hull()` in [station.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/station.gd).
- Added `GameState.claim_salvage_hull()` in [game_state.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/game_state.gd) and wired `_perform_return_from_away()` in [space_playground.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/space_playground.gd) to switch the active loadout, `HeroShip` exterior, and station parked ship to the warm-lit `beowulf`, recruit Capt. Sato, and clear the wreck and distress beacon waypoint.
- Fixed `ShipFile.to_hull()` in [ship_file.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/scripts/ship/ship_file.gd) so `.ship` hulls (including `beowulf`) size their stock reactor to power their stock loadout and jump drive.
- Added [beowulf_slice_test.gd](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/tests/beowulf_slice_test.gd) and verified end-to-end plus regression tests in headless Godot.

### Step 5 — Post-Slice Generalization
- First `.site` planetary outpost + 3-second ship/shuttle descent cut (`hull.style` vs. `V` shuttle bay rule) + 2-silhouette generic trim-sheet kit (`Sci-Fi Canted` + `Contemporary Orthogonal`).
- Curated 20–30 star *SWN / Traveller* world cards (Tech Level, Law Level, 2 World Tags), patron job board, berth passengers, and crew upkeep.
- Enterable `.bld` starport venues (shell LOD + lazy interior streaming) and multi-system Saucer Conspiracy arc.
