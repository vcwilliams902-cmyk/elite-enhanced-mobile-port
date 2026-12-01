# Game Design Document: *2kSpace*

**Updated:** 2026-12-01  
**Genre:** Full Space-Opera RPG & Starship Captain Sim (*Elite / Freelancer* Spaceflight × *MegaTraveller / SWN* Subsector, Crew & Tabletop Authoring × RPG *Star Trek Online* Away Missions)  
**Aesthetic Target:** Alt-history 2001 Sega Dreamcast / 2003 PS2 *Freelancer* meets *Star Trek* (*TNG*) and *MegaTraveller* — *"that weird lost Dreamcast space opera that never existed"*, blending warm Coalition cabin architecture, Hiroshi Nagai skies, and Shibuya transit UI  
**Tech Stack:** Godot 4.7 (GDScript, Forward+ renderer on Vulkan, Jolt Physics) exporting Windows x86_64 (tested under Steam Proton) and native Linux x86_64 builds  
**Primary Platforms:** Steam on PC — Windows, Linux and Steam Deck via Proton (reference: Steam Deck 1280×800 @ 60 fps; Mouse/Keyboard + Gamepad)  
**Target Build Size:** Compact self-contained Steam depot (embedded assets, offline-capable)

---

## 1. High Concept & Core Fantasy

*2kSpace* puts the full tabletop space-opera RPG loop into one cohesive game without trying to turn every layer into an unsustainable AAA silo:

- **Start small, earn your hero ship:** Begin as an Ensign in a cramped starter shuttle (`linnet.ship` / runabout), answer a Coalition distress call, survive a tense encounter with an unknown saucer, board a pirate-held Free Trader (*Beowulf*), rescue her captain, and take command of your first multi-deck ship as legal salvage—along with your first crewmate and your first conspiracy lead.
- **Live the full loop:** Fly a true-scale Sol and a **curated 20–30 star subsector** with real-time 6DoF spaceflight; dock at lived-in O'Neill cylinder hubs with transit lines, shops, bars, and mahjong; build a small crew that lives aboard your deckplan ship; board derelicts airlock-to-airlock and descend via ship or shuttle to compact **RPG Away-Team adventure zones**.
- **Tabletop-inspired authoring:** Instead of bespoke multi-month levels for every location, ships, buildings, and mission sites are authored like graph-paper RPG modules (`.ship`, `.site`, `.bld`) backed by a compact generic trim-sheet kit and swapped texture/color theme swatches.

---

## 2. Where the Game Is Now (Current Build State — Dec 2026)

The *Elite*-grade spaceflight foundation, O'Neill hubs, and inside-out `.ship` pipeline are already working in-engine:

- **Spaceflight & *Elite* Core Loop (Working):**
  - 6DoF Newtonian-Lite flight controller (`scripts/hero_ship.gd`) with dual Mouse (*Freelancer*-style) and Gamepad input, supercruise, and double-precision `Vec3D` planetary/orbital coordinates (`scripts/solar/`).
  - Curated star network and FSD hyperspace route plotting with jump-drive fuel math (`scripts/starmap/`).
  - Survey probes, system scanning, and cartographics (`scripts/exploration.gd`), fuel scooping, and ring/belt asteroid mining (`scripts/solar/asteroid_field.gd`, `scripts/solar/resource_zones.gd`).
  - Gimballed phaser space combat with power pips, heat/shields, and UFO + faction ship archetypes (`scripts/combat/combat_manager.gd`, `scripts/combat/saucer.gd`, `scripts/combat/ship_archetypes.gd`).
  - Dynamic commodities, BBS contracts, faction spillover reputation, crime/fines, and template subspace hails (`scripts/economy.gd`, `scripts/crime.gd`, `scripts/encounters.gd`).
  - Slot/priority ship outfitting, shipyard tech-level gating, and dock-only persistence (`scripts/ship/ship_modules.gd`, `scripts/ship/ship_loadout.gd`, `scripts/ship/ship_hulls.gd`, `scripts/ship/outfitter_ui.gd`, `scripts/ship/shipyard_ui.gd`, `scripts/save_game.gd`).
- **Walkable O'Neill Hubs & Street Life (Working):**
  - Unified zone architecture in `scripts/space_playground.gd` (`Zone.FLIGHT`, `Zone.PROMENADE`, `Zone.SHIP`) with layer/physics isolation for interiors.
  - Rotating O'Neill cylinder habitat, docking berths, telescoping gangway, and rideable JET ORBITAL transit (`scripts/station.gd`, `scripts/berth_port.gd`, `scripts/boarding_gangway.gd`, `scripts/transit_line.gd`).
  - 12 curated PS2/Dreamcast Blender street buildings (`scripts/curated_building_lib.gd`), procedural Nagai city backdrop (`scripts/nagai_city.gd`), playable Mahjong parlor (`mahjong/`), and modular character/portrait generation (`addons/studio_avatar/`, `scripts/npc_portrait.gd`).
- **Inside-Out `.ship` Deck-Plan Pipeline (Working):**
  - `scripts/ship/ship_file.gd` (`2kspace.ship` v1 parser, connectivity/airlock/exterior validator, and hull stat derivation).
  - `scripts/ship/ship_hull_mesher.gd` (procedural outer hull wrapped around interior decks, with tapered bow/stern, superstructure, drive, and exterior hardpoints).
  - `scripts/ship/ship_interior_mesher.gd` (Coalition walkable interiors built from `data/snap_kit_catalog.json` and `assets/models/interiors/coalition_bridge_3d.glb`), already running `ships/beowulf.ship` and `ships/linnet.ship`.

---

## 3. Explicit Scope Guardrails: What *2kSpace* IS NOT

To keep a full space-RPG loop finishable and cohesive, the following remain **strictly out of scope**:

- **NO In-Game Voxel / Minecraft Ship Building:** Players do not place blocks or pipe conveyors during gameplay. Grid blueprints (`.ship`, `.site`, `.bld`) are a **GM authoring and modding format** ("draw on graph paper, wrap the shell afterward").
- **NO 1,000-Star Empty Procedural Void:** The playable jump network is a **curated 20–30 star subsector** where every world has distinct tags, moons/belts, faction identity, and memorable landmarks.
- **NO Seamless 1:1 Atmospheric Planetary Landings:** No planetary terrain streaming, atmospheric flight physics, or empty 1:1 driving moons. Planetary visits use crisp **3-second ship/shuttle descent cuts** into self-contained landing-zone arenas.
- **NO Twitch FPS Ground Shooter (Avoiding the *Odyssey* / *EVE* Trap):** On-foot confrontations use **third-person / lock-on RPG phaser combat and crew abilities** paired with tabletop skill/terminal checks—never twitch headbox aiming or sprawling FPS AI.
- **NO Hardcore Newtonian Drift Physics:** Flight keeps arcade-assisted Newtonian-Lite damping so dogfights and docking feel snappy on keyboard/mouse and controller.
- **NO Deep Voiced Dialogue Trees or Shiny Plastic PBR:** Conversations use punchy template/portrait hails (`scripts/hail_ui.gd`) and modular 128×128 portraits (`scripts/npc_portrait.gd`). Visuals stay matte PS2/Dreamcast Screaming Brain Studios textures + `ps2_post.gdshader`, offline and self-contained.

---

## 4. Core Gameplay Pillars (The Four Connected Loops)

### A. Spaceflight, Trade, Mining & Space Combat (*Elite / Freelancer*)

- **Newtonian-Lite 6DoF Flight:** Dual mouse-aim and gamepad controls, Docking / Impulse / Supercruise gears, boost capacitor, and orbital/ring drop-ins.
- **Four Core Factions + Mysterious Anomalies:**
  1. **Terran Union / Coalition (Sol Core):** Clean saucer/nacelle & warm Coalition hulls; strict contraband scans.
  2. **Crimson Clades (Border):** Aggressive swept wings; respect combat skill and bold hails.
  3. **Erani Enclave (Tech Hubs):** Crescent couriers; high tech, premium pay for artifacts and survey data.
  4. **Freeport Syndicate (Outer Rim):** Armed freighters and raiders; black-market goods and contraband.
  5. **Unidentified Saucers (Conspiracy Thread):** Silent, high-tech non-standard craft (`ufo_bell.glb`, `ufo_manta.glb`, `ufo_triangle.glb`) that probe, jam, and ghost out—driving the overarching mystery.

### B. Tabletop Subsector, Crew & Upkeep (*MegaTraveller / SWN* Light)

- **UWP-Lite World Cards:** Each star system carries concise tabletop fields (`Starport A–E`, `Tech Level`, `Law Level`, `Faction`, and **2 SWN-style World Tags** such as *Quarantined + Research Outpost* or *Trade Hub + Police State*) that drive commodity spreads, contraband scans, patrol density, and patron job generation.
- **1-Page *Traveller* Crew Rules:**
  - **6–8 Core Skills:** *Pilot, Engineering, Gunnery, Computers, Science/Med, Liaison/Streetwise, Combat*.
  - **Hired Crew (`2–4` specialists):** Crew occupy `.ship` `Q` stateroom berths, stand watches in walkable ship interiors, provide passive ship bonuses (`GameState.crew_bonuses()`), assist in ground/boarding checks, and join Away Teams.
- **Working-Ship Tension:** Fuel, docking fees, ammo/repairs, and crew shares give trade runs, berth passengers, and patron contracts real purpose without turning into spreadsheet micromanagement.

### C. Grounded Transitions & RPG Away Missions (*Star Trek Online* RPG-Style)

- **Hard-ish Sci-Fi Transitions (No Magic Teleporters):**
  - **Planetary Descent Cut:** Orbit a destination → engage descent → 3-second *Freelancer*-style cut showing the ship or shuttle banking toward the cloud layer and shrinking away → fade in at the `.site` landing pad under a planet-tinted skybox.
  - **Hull-Driven Landing Rule (Driven by `.ship`):** Small/streamlined hulls (`hull.style` = `"streamlined"` or `"wedge"` within size limit) land directly on the pad so you walk down your own ramp; large/unstreamlined hulls remain in orbit and deploy a shuttle via the `.ship` **`V` Shuttle Bay**.
  - **Orbital Boarding:** Approach a disabled or derelict `.ship`, match alignment at its airlock collar (`A`), and `[E] Dock & Board` directly into its interior.
- **Lock-On RPG Ground Gameplay:**
  - **Soft Target Lock + Cooldown Abilities:** Lock target (`Tab` / `R` / shoulder button), fire phaser/sidearm with stat-driven hit & shield drain, and trigger 2–4 tactical abilities (*Stun/Overcharge Shot*, *Tricorder Scan*, *Hypospray/Shield Boost*, *Bypass*).
  - **3–4 Reusable Enemy Archetypes:** *Raider*, *Heavy/Enforcer*, *Security Turret/Drone*, and *Officer/Tech*, dressed per faction via `addons/studio_avatar/`.
  - **Multiple Tabletop Paths:** Rooms support fighting, flanking (ladders/vents), terminal overrides (*Engineering/Computers*), or bluff/negotiation (*Liaison*) so Away Missions feel like an RPG episode rather than a shooting gallery.

### D. Tabletop Authoring Pipeline & Generic Kit Architecture (`.ship`, `.site`, `.bld`)

To let one small team author ships, outposts, derelicts, and enterable city venues like graph-paper RPG modules:

- **Shared `PlanGrid` + `RoomKey` Core:**
  - `.ship` (vessels), `.site` (12×12–24×24 instanced Away-Team outposts/compounds), and `.bld` (enterable starport/city buildings) share the same ASCII multi-floor grid, door/stair/lift connectivity checks, interior mesher scaling (`cell_m`, `deck_height_m`), and **GM Room-Key metadata** (spawn points, enemy squads, locked doors, override terminals, loot crates, NPCs, mission triggers).
- **Pluggable Exterior Wrappers:**
  - `.ship` → `ShipHullMesher` (lofted fuselage, chines, engines, hardpoints).
  - `.site` → `OutpostShellMesher` (landing pad apron, modular exterior walls, roof/antennas, planet-tinted skybox ring).
  - `.bld` → `FacadeMesher` (streetfronts, awnings, party walls, floor-repeat ranges, flat/HVAC/skylight roofs, terrain plinths), with merged shell LODs at city scale and lazy interior realization on entry.
- **Generic Trim-Sheet Kit (2 Silhouettes + Theme Swatches):**
  - Instead of hundreds of bespoke meshes, architectural shells use **2 structural silhouettes** (*Sci-Fi Canted* and *Contemporary Orthogonal*) mapped to standardized vertical **trim-sheet UV bands** (bottom kickplate/baseboard, middle panel, top cove/frieze), **3–4 generic roof caps**, and **~15–20 room-anchor props** ("tabletop tokens": bar counter, booth, bunk, biobed, holo pedestal, terminal rack, cargo pallet, mahjong table, shop counter).
  - Swapping a **Theme Swatch** (Screaming Brain Studios textures + palette colors + light warmth/emergency state) produces distinct Coalition ships, Crimson bunkers, Erani labs, or Tokyo street venues with minimal Blender overhead.

---

## 5. Vertical Slice Goal: Opening Episode — *"Mayday: Free Trader Beowulf"*

To prove the entire *Elite × MegaTraveller × RPG Away-Team* loop end-to-end with **zero throwaway prototype work**, the immediate milestone is the playable opening episode (see [beowulf_slice_plan.md](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/docs/beowulf_slice_plan.md)):

1. **Start:** Player begins as **Ensign [Name]** in a small starter shuttle (`linnet`-class runabout).
2. **Distress Call:** A Coalition Listening Post relays a broken mayday (*"Mayday, mayday, this is Free Trader Beowulf..."*) via `HailUI` and sets a beacon waypoint in Sol.
3. **Space Arrival & Saucer Mystery (*Kobayashi Maru* Beat):** Flying to the beacon reveals `beowulf.ship` adrift with an unidentified saucer (`ufo_bell.glb` / `ufo_manta.glb`) hovering nearby. A brief, tense shield/sensor confrontation occurs before the saucer ghosts into hyperspace—seeding the central conspiracy without turning minute-one into an unfair boss fight.
4. **Dock & Board:** Approach the Beowulf's port airlock (`A`) and press `[E]` to board the real 2-deck `beowulf.ship` interior rendered in dim emergency amber/red lighting.
5. **Two-Deck Boarding Episode:**
   - Fight opportunistic Freeport pirates in Deck 0 Cargo (`C`) using lock-on RPG phaser combat.
   - Encounter a locked Deck 0→1 grav-lift (`T`): either restore lift power via an Engineering (`J`/`E`) override terminal or flank up the rear Ladder (`^`).
   - Clear Deck 1 Galley/Corridor (`G`/`c`) and reach the Bridge (`B`).
6. **Captain Rescue & Salvage Handover:** Rescue the shaken Captain by the holo-pedestal and recover the anomalous saucer telemetry log. With crew evacuated and mortgage underwater, the Captain signs over the **Beowulf-class Free Trader** as legal salvage (*"I can't do this anymore, Ensign—the ship is yours if you want her"*) and offers to join as your first crew member.
7. **Payoff:** Cabin lights restore to warm Coalition sand/amber, and the player flies out in their earned multi-deck Free Trader with a crewmate and an open conspiracy lead.

---

## 6. Build Roadmap

- **Phase 1 — Spaceflight, Sol, Hubs & `.ship` Foundation *(Complete)*:** 6DoF flight, double-precision Sol + curated star network, supercruise/FSD, mining, space combat, economy/outfitting/shipyard, O'Neill hubs + curated street buildings + Mahjong, and `.ship` parser/hull/interior meshers.
- **Phase 2 — Vertical Slice: *"Mayday: Free Trader Beowulf"* *(Active Focus)*:** Commander/quest/crew state, distress beacon + saucer ghost encounter, reusable `Zone.AWAY` + `RoomKeySpawner`, emergency `.ship` lighting, lock-on RPG ground combat, and Beowulf salvage + Captain recruitment handover ([beowulf_slice_plan.md](file:///home/vivianc/Documents/Projects/Elite%20Enhanced%20Mobile%20Port/docs/beowulf_slice_plan.md)).
- **Phase 3 — `.site` / `.bld` Generic Trim-Sheet Kit & Planetary Descents:** Extract the shared `PlanGrid` core, build the 2-silhouette generic trim-sheet kit + theme swatches, add the 3-second ship/shuttle descent sequence (`hull.style` vs. `V` shuttle bay rule), and ship the first planetary outpost Away Mission.
- **Phase 4 — Subsector *MegaTraveller* / *SWN* Layer & Conspiracy Arc:** Populate the 20–30 star subsector with UWP-lite cards + World Tags, crew upkeep + berth passenger runs, patron job chains, enterable `.bld` street venues, and the multi-system Saucer Conspiracy storyline.
