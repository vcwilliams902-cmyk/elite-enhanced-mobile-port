# Shipyard & Fleet Handoff (2kSpace)

## Creative Direction
* **Aesthetic:** *Blockland* (for stations, interiors, ancient ring worlds) × *Elite (1984 / Dangerous Demake)* × *Sega NAOMI / Hiroshi Nagai Dreamcast* × *Traveller* miniatures × utopian *Star Trek* alloy/Aztec vibe (legally distinct: **Alcubierre warp rings** instead of traditional saucer+nacelles, Coalition / Pacifica naming).
* **Station Name:** Renamed from `Lave Orbital` → **Pacifica Station** everywhere.
* **Ship Design Language:**
  * Curated **Blender 5.3** `.glb` ships with a **2-layer build**: `HeroShip_Skeleton` (dark titanium frame) + `HeroShip_Panels` (UV-mapped 512×512 procedural **Starfleet Aztec** albedo + roughness sheen variation + *Traveller* livery stripes + micro cabin windows).
  * **Signature Feature:** **Retractable Alcubierre Warp Rings ↔ TIE-Fighter Wings** — 4 curved arcs telescope out from port/starboard wingtip housings into a full 360° glowing warp ring in open space & Supercruise, and retract cleanly inside the curved TIE-wing panels (with forward-facing glowing red Bussard domes) for docking / Pacifica Station mail-slot transit.
  * **Fleet Size Rule:** Small & Medium ships fit through Pacifica Station’s mail slot; Capital / Carrier-sized ships moor in orbit outside.

## Completed & Verified in This Session
1. **Hero Ship v2 (Blender 5.3 Aztec + Retractable TIE-Wings):**
   * Generator: `tools/build_hero_ship_v2_blender.py` → `assets/models/ships/hero_ship_v2.glb` (+ `hero_ship_aztec.png` / `hero_ship_aztec_rough.png`).
   * QA (`blender-asset-qa --profile game`): **PASS** (0 errors, 0 z-fighting, 0 floating parts, 5,220 tris / 8 meshes).
   * Wired as default Hero Ship in `scripts/hero_ship_builder.gd` (`USE_HERO_V2_GLB = true`, `set_ring_fold()`).
   * Animated automatically in `scripts/hero_ship.gd` (`_ring_fold` retracts when docked / docking gear / inside Pacifica Station; extends to 360° ring in space).
   * Preview: `docs/screens/hero_v2_aztec_wings.png`.
2. **Pacifica Dry Dock // Starship Creator:**
   * `scenes/ShipCreator.tscn`, `scripts/shipyard/ship_creator_scene.gd`, `scripts/shipyard/ship_creator_catalog.gd`.
   * Launched from Pacifica Station’s **Coalition Ship Outfitter** and **Berth A-1 Quick Airlock Service** (`scripts/oneill_promenade.gd`), with live 3D turntable, `[F]` Fold/Unfold TIE-Wings toggle, live stats, and **Commission & Fly Ship** (`GameState.ship_config`).
   * Also hooked `scenes/BlockBuilder.tscn` with a return-to-berth flow and fixed its HUD toast overlap.
3. **Human Fleet Traffic (Kit-Block Stretched Limo-Wedges):**
   * `tools/make_fleet_ship_designs.gd` → `data/blueprints/ship_freighter.2kbp` (Medium Freighter, triple stern Alcubierre rings) & `data/blueprints/ship_cargo_hauler.2kbp` (Large Heavy Cargo Hauler, 6 chamfered cargo pods + giant stern ring), flying live around Pacifica Station in `scripts/space_playground.gd`.
   * Previews: `docs/screens/fleet_ships_preview.png`, `docs/screens/ship_creator_showcase.png`.
4. **Tests Passing (0 failures):** `tests/hero_blocks_test.gd`, `tests/launch_dock_loop_test.gd`, `tests/block_kit_test.gd`, `tests/galaxy_network_test.gd`.

## Next Up (Continue Shipyard Work)
1. **Build Modular Blender Aztec Ship Parts** matching `hero_ship_v2.glb`’s shared Aztec material, dark skeleton layer, and retractable TIE-wing socket frame (`+Z` nose, `+Y` dorsal, `+X` starboard in Blender):
   * **Corellian Saucer-Trader** (YT-style low-profile saucer + twin mandibles + offset starboard cockpit + retractable ring/arc).
   * **Raptor Swept-Wing** (Bird-of-Prey aggressive swept wings + predator beak + wingtip cannon lances).
   * **Pacifica Limo-Wedge Freighter** (stretched aerodynamic wedge + notched prow + triple heavy rings).
   * **Snap-In Mission Modules** (External Cargo Pods, AI Wingman / Drone Launch Bays, Ring Mining Refinery) + livery tint swaps in `ShipCreatorCatalog`.
2. **Environment Note:**
   * Godot 4.7.2 binary: `/home/vivianc/.local/share/Steam/steamapps/common/Godot Engine/godot.x11.opt.tools.64`
   * Blender 5.3.0 CLI: `/usr/bin/blender` (run headless with `-b --factory-startup --python-exit-code 1 -P ...`, needs `BypassSandbox: true` for ROCm libs).
