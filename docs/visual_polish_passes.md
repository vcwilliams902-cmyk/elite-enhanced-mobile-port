# 2kSpace Vertical Slice — Visual Polish Passes (Claude Handoff Brief)

**Purpose:** Self-contained visual polish playbook derived from the Art Director & Graphics QA audit of the *Mayday: Free Trader Beowulf* vertical slice. Execute these passes sequentially (or pick by priority) in Claude Code / Godot 4.7.

**Locked Visual Targets (Read First):**
- `docs/art_direction_handoff.md` — Cycles-Baked Dreamcast Standard (benchmark: `docs/screens/saucer_interior/dc_01_living_hall.png`). Warm matte materials (`roughness 0.80–0.92`), cool slate shadows + warm amber pools, zero flat-lit untextured prim rooms.
- `docs/ui-style-guide.md` — Coalition Civic-Industrial UI (clipped obsidian panels, amber/cyan accents, `11px` minimum font size, `854×480` handheld safe layout).

---

## Already Completed (Do Not Redo)
The following high-ROI visual fixes are **already landed** on `solar-system-base`:
- `scripts/site/site_zone.gd`: Ambient lowered to `0.28` cool slate + subtle bloom; untextured blue sphere replaced with `assets/textures/planets/2k_earth_daymap.jpg` + additive atmosphere halo; bottom-left controls strip added.
- `scripts/station/hangar_zone.gd`: Ambient lowered to `0.24` cool slate + subtle bloom; bottom-left controls strip added.
- `scripts/ship/ship_interior_mesher.gd`: `OmniLight3D` range tightened (`10.5m` → `6.2m`, emergency `9.0m` → `4.8m`) to stop cross-bulkhead bleed; filtering unified to `LINEAR_WITH_MIPMAPS_ANISOTROPIC`; interior roughness raised to `0.80–0.88`.
- `scripts/away/away_interactable.gd`: Terminals textured with `v4_bridge_T_V4_Screen.png` + local `OmniLight3D` + overhead `Label3D`; energy barriers upgraded with floor/ceiling metallic emitter rails.
- `scripts/away/ground_combat.gd`: Top tactical pill anchor-centered for `854×480` handheld fit; crew slot fonts bumped to `11px`; player phaser beams upgraded to 2-layer glow + white core.

---

## Pass A — Cockpit Holo Readability & UI Style Unification (High ROI)

**Problems to Fix:**
1. **Illegible cockpit holos (`docs/screens/ramp_holo_maps/cockpit_holo.png`):** Left (`NAV // TARGET`) and right (`SHIP // SYSTEMS`) translucent glass panels blend into the light-grey cockpit walls, and the center `NAV1 2.5 km` label collides with the center console screen.
2. **Competing *Elite* Map UI (`docs/screens/ramp_holo_maps/galaxy_map.png`):** Galaxy/System Map still uses *Elite Dangerous* orange/black square borders and literally displays `"UNIVERSAL CARTOGRAPHICS / 9 MAY 3306"` instead of Coalition Civic-Industrial UI.
3. **Controller-only button prompts on Desktop:** Main Menu, `HailUI`, and `StationMenu` display `[A]`, `[B]`, `[LB][RB]`, `[Y]` even when no gamepad is connected.

**Files to Edit:**
- `scripts/starter_cockpit_holo.gd`
- `scripts/starmap/galaxy_map.gd`
- `scripts/main_menu.gd`, `scripts/hail_ui.gd`, `scripts/station_menu.gd`, `scripts/space_ui.gd`

**Concrete Steps:**
1. In `starter_cockpit_holo.gd`, give the left/right holo viewport cards a smoked obsidian backing (`alpha 0.65–0.75`), crisp amber/cyan border trim, and subtle text shadow/outline; raise the center radar target label by ~12–16px so it clears the console screen behind it.
2. In `scripts/starmap/galaxy_map.gd`, restyle sidebars/headers using `SpaceUI` panel styles/colors and replace `"UNIVERSAL CARTOGRAPHICS / 9 MAY 3306"` with Coalition Cartography copy (e.g., `"COALITION ASTROGRAPHY // SOL SECTOR"`).
3. In `space_ui.gd` (or `main_menu.gd`, `hail_ui.gd`, `station_menu.gd`), detect `Input.get_connected_joypads().is_empty()` and render keyboard glyphs (`ENTER`, `ESC`, `Q/E`, `L`) on desktop while keeping `A/B/LB/RB/Y` when a gamepad is active.

**Verify:**
- `godot --headless --path . --script res://tests/beowulf_slice_test.gd`
- `godot --headless --path . --script res://tests/hangar_zone_test.gd`

---

## Pass B — `SiteZone` & `HangarZone` Batching, Vertex AO & Contact Grounding (High ROI)

**Problems to Fix:**
1. **Unbatched box-prim regression:** `SiteZone._rebuild_geometry()` and `HangarZone._build_bay_architecture()` spawn hundreds of individual `MeshInstance3D(BoxMesh)` nodes (400–800 draw calls) with untextured solid-green foliage cubes (`site_zone.gd:179`) and solid emissive color slabs on kiosk monitors.
2. **Zero contact grounding:** Parked ships, crates, and kiosks float slightly under shadowless `OmniLight3D`s.
3. **Promenade polish:** Missing starfield backdrop outside the observation deck, 4 spawned NPCs have no `[E]` bark interaction, and the `"CREW LOUNGE"` kiosk (`id: "recruit"`) routes to the Pilot Rank tab instead of crew info.

**Files to Edit:**
- `scripts/site/site_zone.gd`
- `scripts/station/hangar_zone.gd`
- `sites/pacifica_promenade.site`

**Concrete Steps:**
1. Batch static walls, floors, ceilings, trim, and gantry ribs in `SiteZone` and `HangarZone` into a single multi-surface `ArrayMesh` via `SurfaceTool` with **per-vertex corner AO** (reusing the pattern in `ShipInteriorMesher._emit_quad_ao`). Add 45° canted gantry ribs/sills to break up pure orthogonal boxes.
2. Apply `res://assets/models/interiors/v4_bridge_T_V4_Screen.png` (modulated by kiosk `accent`) to kiosk monitors in both `HangarZone` and `SiteZone` instead of solid color slabs.
3. Place cheap dark **contact blob shadow quads** (`GlowHaloLib.BLOB_SHADER`, already used on away NPCs) under the parked ship in `HangarZone` (scaled to `parked_ship` bounds on `sync_parked_ship()`), plus under cargo crates and kiosks.
4. In `SiteZone`, add a subtle starfield backdrop behind the 2K Earth vista, wire the 4 Promenade NPCs into `terminals` with short Coalition/worldbuilding `[E]` toast barks, and rename `"CREW LOUNGE"` to `"PILOT LOG & INTEL"` (or wire a real crew roster view).

**Verify:**
- `godot --headless --path . --script res://tests/hangar_zone_test.gd`

---

## Pass C — Character & Portrait 3-Point Rig + Model Seam Cleanup (High ROI)

**Problems to Fix (`docs/screens/nell_pso/godot_closeup.png`, `godot_lineup.png`, `docs/screens/ps2_npcs/portraits.png`):**
1. **Flat front-lit portraits:** Frontal lighting erases facial planes completely; bottom half of portrait sheet has unused grey void.
2. **Mesh/rig seams:** Grey horizontal seam/pinch across the upper-arm/shoulder joint; hair reads as two boxy side-slabs attached to a faceted cap; 3rd portrait's glasses temples float outside hair; far-right lineup visor clips into hair.

**Files to Edit:**
- `scripts/npc_portrait.gd` (portrait viewport lighting rig)
- `tools/build_nell_pso.py` / `tools/build_modular_npc_blender.py` (Blender source scripts if rebuilding GLBs)

**Concrete Steps:**
1. In `scripts/npc_portrait.gd`, upgrade the portrait `SubViewport` to a **3-point Dreamcast/PSO rig**:
   - Key `DirectionalLight3D` 35° off-axis, warm neutral (`Color(1.0, 0.95, 0.88)`, energy `1.35`).
   - Rim `DirectionalLight3D` from behind-side, cool cyan (`Color(0.32, 0.84, 1.0)`, energy `0.95`) to carve the jawline and hair silhouette.
   - Soft ambient/fill (`0.22`) so nose, brow, and chin planes read sculpturally.
2. In the Blender NPC kit scripts, smooth the upper-arm/shoulder sleeve seam & UV transition, blend hair side-locks smoothly into the crown volume, taper lower legs slightly, and tighten glasses/visor anchor offsets.

**Verify:**
- Run existing portrait/NPC capture test (`tests/ps2_npc_test.gd`) and inspect updated `docs/screens/ps2_npcs/portraits.png`.

---

## Pass D — `ShipHullMesher` Smooth Normals, Triplanar Shader & Enemy Faction Emissives (Medium ROI)

**Problems to Fix (`docs/screens/starter_ship/ship_ext_front_34.png`, `docs/screens/enemy_armada_showcase.png`):**
1. **45° panel popping:** `shaders/ship_proc_hull.gdshader:41-76` hard-switches projection plane (`xz`/`zy`/`xy`) and `face_id` hash at 45° with zero blending, causing abrupt panel-grid popping on chines, cowlings, and nose cones.
2. **PS1-faceted curves:** `ship_hull_mesher.gd` emits flat per-triangle normals everywhere, faceting curved aft engine cowlings, nose cones, and hemispherical turret domes.
3. **Style clash & enemy readability:** Player `.ship` hulls use hard anime cel-shading (`band_softness = 0.025`) while enemy GLBs use smooth PBR; 4 of 8 enemy ships share the exact same pale-cyan dome emissive.

**Files to Edit:**
- `shaders/ship_proc_hull.gdshader`
- `scripts/ship/ship_hull_mesher.gd`
- `tools/build_enemy_ufos_blender.py` / `scripts/combat/saucer.gd` (or enemy material override)

**Concrete Steps:**
1. In `shaders/ship_proc_hull.gdshader`, replace hard axis switching with smooth triplanar blending (`pow(abs(normal), vec3(6.0))`) and soften `band_softness` (e.g., `0.12–0.18`) so `.ship` hulls match Dreamcast soft-satin shading rather than sharp anime cel bands.
2. In `scripts/ship/ship_hull_mesher.gd`, compute smooth averaged vertex normals for curved aft engine cowlings (`_add_aft_engine_cowlings`), hemispherical domes (`_add_dome`), and nose cones while keeping hard creases on hull chines.
3. Color-code enemy canopies/emissives by faction (Terran amber/cyan, Crimson Clades red-orange, Syndicate gold/lime, Saucer pale-cyan) so faction reads instantly at 500m+.

**Verify:**
- `godot --headless --path . --script res://tests/ship_hull_mesher_test.gd`
- `godot --headless --path . --script res://tests/beowulf_slice_test.gd`

---

## Pass E — Post-Processing, Bloom & Video Preset Defaults (Medium ROI)

**Problems to Fix:**
1. Default `video_preset = 0` (`DREAMCAST_480P`) downscales 3D to blurry 480p with bilinear filtering and zero bloom, hurting `Label3D` readability in Hangar/Promenade.
2. In `DREAMCAST_480P_DITHER`, `scanline_strength = 0.04` creates moiré shimmer at non-integer desktop heights (e.g., 1080p = 2.25×).

**Files to Edit:**
- `scripts/game_state.gd` (default `video_preset`)
- `scripts/ps2_post_layer.gd`
- `shaders/ps2_post.gdshader`
- `scripts/space_playground.gd` (flight environment glow)

**Concrete Steps:**
1. Default desktop `video_preset` to `EMU_2X_960P` (keep `DREAMCAST_480P` selectable via `[F3]`).
2. Gate `scanline_strength` to `0.0` in `ps2_post_layer.gd` whenever `win_h % 480 != 0` so non-integer desktop resolutions never moiré.
3. Enable subtle `Environment.glow_enabled = true` (`glow_hdr_threshold = 1.08`, `glow_intensity = 0.35`, `glow_bloom = 0.08`) on the flight/space `_space_env` and `AwayZone.away_env` so engine bells, phaser beams, and emergency beacons bloom cleanly.

**Verify:**
- `godot --headless --path . --script res://tests/beowulf_slice_test.gd`

---

## Pass F — *Traveller* / *SWN* 1-Parsec Hex Subsector Map & Starport Plaza Polish

**Design Direction (Updated):**
- **Keep the System Map** (`system_map.png` is clean and readable — only apply Coalition `SpaceUI` framing and nudge `"ALLOY BELT"` below the asteroid icons).
- **Replace the 3D sphere Galaxy Map with a 2D *Traveller* / *SWN* 1-Parsec Hex Subsector Map** (`8×10` classic flat-top hex grid, `0101`–`0810`, 1 hex = 1 parsec). This eliminates 3D sphere clutter and label collisions, fits `854×480` handheld + D-pad navigation natively, and makes Jump-1 / Jump-2 / Jump-3 drive ranges immediately readable by counting hexes.

**Problems to Fix:**
1. **Galaxy Map (`scripts/starmap/galaxy_map.gd`):** Current 3D sphere view has muddy overlapping range spheres, colliding labels (`SIRIUS`/`PROCYON`), and duplicate `"GL GJ"` catalog prefixes.
2. **System Map (`system_map.png`):** `"ALLOY BELT"` overlaps the asteroid icons.
3. **Starport Plaza (`plaza_pad_and_tower.png`):** Flat baby-blue sky void and pure `#000000` black voids behind shop counters.

**Files to Edit:**
- `scripts/starmap/galaxy_map.gd` & `scripts/starmap/starmap_data.gd` & `scripts/starmap/galaxy_network.gd`
- `scripts/starport_plaza_hub.gd` / `tools/build_starport_plaza_blender.py`

**Concrete Steps:**
1. **1-Parsec Hex Subsector Map (`galaxy_map.gd` + `starmap_data.gd`):**
   - Project the curated ~20–30 star systems onto an `8×10` flat-top hex grid (`hex_col`, `hex_row`, displayed as `0405`), with Sol centered (e.g., `0405`) and neighbor hex distances matching jump-drive parsec ranges (`1 hex = 1 parsec ≈ 3.26 ly`).
   - Draw crisp Coalition Civic-Industrial hex cells: subtle slate grid lines, 4-digit hex code in top-center of each hex, star/world dot + starport class (`A`–`E`) + gas giant pip, faction hex-tint/border (Coalition cyan, Freeport amber, Unclaimed slate), and **Amber/Red Travel Zone rings** for hazard/Saucer-lead systems.
   - Highlight reachable hexes within the active ship's `jump_range_ly()` (converted to parsec hexes) and draw a clean dashed jump-route line when plotting a multi-hop course.
   - Fix the `"GL GJ"` duplicate catalog prefix in `starmap_data.gd`.
   - Clicking or D-pad moving to a hex populates the right-hand Coalition **World Card** (Name, Hex, Starport, Tech Level, Law Level, Trade/World Tags, Jump distance in parsecs, Fuel %, and `[PLOT ROUTE]` / `[JUMP DRIVE]` / `[SYSTEM MAP]` actions).
2. **System Map:** Keep the existing orbital layout, apply `SpaceUI` Coalition header/panel styling, and nudge `"ALLOY BELT"` below the belt column.
3. **Starport Plaza:** Add warm recessed shop backwalls + dim amber interior fill to eliminate `#000000` voids, and replace the flat sky void with a subtle gradient horizon dome.

**Verify:**
- `godot --headless --path . --script res://tests/starmap_test.gd`
- `godot --headless --path . --script res://tests/beowulf_slice_test.gd`
