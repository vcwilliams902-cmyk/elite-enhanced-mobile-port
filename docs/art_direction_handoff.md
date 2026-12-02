# Art Direction & Design Pivot Handoff (2026-11-29)

This document records the **new standard art direction and product scope** locked in on 2026-11-29 so all sessions (ship interiors, station generation, galaxy/missions, and NPC crew) stay aligned.

---

## 1. Core Identity: "The Lost 2001 Dreamcast *Freelancer* Game"

*2kSpace* is an **accessible, lived-in *Elite* / *Freelancer* × *Star Trek* starship captain sim** styled as an alt-history **Sega Dreamcast / early PS2** space opera (*Shenmue*, *Phantasy Star Online*, *Skies of Arcadia*, *Freelancer*):
- **Not lonely:** Active mining zones, ambient traffic, episodic *Star Trek*-style subspace hails/missions, cozy station hubs to come home to, and hired crew aboard your ship.
- **Block / LEGO-bit kit building is RETIRED.** Do not add new `BlockKit` / `BlockGrid` interior or station building features. All hero spaces are **bespoke Blender-authored meshes** with baked lighting.

---

## 2. Visual Standard: Dreamcast Baked Lighting (Not "Second Life Prims")

We explicitly moved away from flat-lit, untextured, or shiny PBR primitive rooms (which read as PS1 / Second Life) to the **Cycles-Baked Dreamcast Standard** proved in `tools/build_dreamcast_hero_interior.py` (`docs/screens/saucer_interior/dc_01_living_hall.png` – `dc_03_console_closeup.png`):

### Architectural & Modeling Rules
1. **Molded Aircraft/Starship Cabin Geometry:** Interiors conform to the curved hull cross-section (smooth 19-point arched dark-navy ribs, vaulted warm wood ceilings, recessed shoulder cove lighting, exposed ceiling air ducts, steel conduits, and copper pipes).
2. **Continuous Extruded Profiles (No Stacked Boxes / No `bmesh.ops.bevel` on Thin Slabs):**
   - Consoles are extruded from a single continuous `C`-profile with flush-mounted dual screens (`add_molded_console`)—no floating monitor hoods or hovering quads.
   - Sofas, window seats, and cushions use clean 2D rounded-rectangle extrusions (`add_rounded_cushion`)—zero jagged bevel wafer artifacts.
   - Proportions stay sleek and architectural (thin 2.5–3 cm brass handrails, slender 5-spoke chairs, recessed bulkhead alcoves).
3. **Calm Matte Materials (Screaming Brain Studios + Low Specular):**
   - Source base grain from `assets/textures/SBS Textures/` (`Photoreal_Wood_01/03`, `Plaster_01`, `Grating_06`), color-graded via `tools/gen_hero_interior_textures_v3.py`.
   - Keep `Roughness` high (`0.82–0.95`), `Specular IOR Level` low (`0.08–0.18`), and avoid noisy high-contrast blotches or mirror-like plastic shine.
4. **Cycles-Baked Combined Lightmap (`2048×2048` + OIDN Denoising):**
   - Join opaque architectural/furniture meshes into a single baked mesh (`1 draw call`), pack non-overlapping UVs via a **pure-`bmesh` shelf packer** (avoid `bpy.ops.uv.smart_project` in headless mode—it needs a 3D View!).
   - **Blender 5.3 Gotcha:** `bmesh.loops.layers.uv.verify()` names the first UV layer `"Float2"`, not `"UVMap"`. Always read `src_uv_name = obj.data.uv_layers[0].name` before baking, wire `ShaderNodeUVMap(uv_map=src_uv_name)` to tiling textures, bake to `UVMap_Bake`, and remove all UV layers except `UVMap_Bake` before glTF export.
   - Keep screens, backlit signs, lamps, cove lights, reactor core, and glass as **separate unbaked `VIS_` meshes** so they remain razor-sharp and glowing.

---

## 3. Curated 20–30 Star System Universe & Retro Travel Posters

- **Universe Size:** Tighten the playable jump-gate network from a 50 ly / 1,200-star void down to **~20–30 curated, memorable real star systems** (~5–6 per faction: Terran Union, Crimson Clades, Erani Enclave, Freeport Syndicate, plus Frontier).
- **Sol-Grade Richness (Already Implemented in Sol):**
  - `scripts/solar/solar_bodies.gd` now supports hierarchical moons (arbitrary `all_bodies` lookup), elliptical & inclined 3D Keplerian orbits (`_solve_kepler`), custom tinted rings (Jupiter gossamer + Saturn ice), and volumetric anti-solar comet tails (`shaders/comet_tail.gdshader`).
  - Sol now has **8 planets, 11 major moons, 3 dwarf planets (Ceres, Pluto, Eris), 3 active comets (Encke, Halley's Comet, Hale-Bopp), and 6 mining zones** (`scripts/solar/resource_zones.gd`).
  - Next galaxy pass should mirror this richness into `StarSystemGen` with boosted Class-M habitable worlds.
- **Station Integration — In-Engine Retro Travel Posters:**
  - Docking platforms, JET ORBITAL transit stops, and O'Neill city billboards should include **backlit poster mounts** displaying retro-futurist travel posters (*"VISIT TITAN"*, *"ALPHA CENTAURI B — YOUR NEW HOME"*, *"JUPITER GOSSAMER BELT"*) captured directly from the game's solar renderer and packed into a single 1024×1024 atlas.

---

## 4. Hired Crew & Department Uniforms (NPC Kit Integration)

- Crew hiring is **in scope** to make the ship feel inhabited alongside the captain.
- **Uniform Palette** (tailored, non-pajama, department-coded — harmonized with the ship interior):
  - **Command:** Navy-slate dress tunic + gold-ochre shoulder yoke & brass buttons
  - **Science / Ops:** Deep emerald double-breasted blazer + charcoal slacks
  - **Medical / Bridge Ops:** Crisp off-white zip flight tunic + slate sleeves
  - **Pilot / Security:** Cobalt blue + charcoal padded flight suit
  - **Engineering / Deck:** Charcoal utility jacket + crimson shoulder trim & tool belt
- **Interior Hooks:** `data/deckplans/gemini_saucer_interior_meta.json` exports `crew_slots` (positions, decks, facing angles for Helm, Tactical, Comms, Chief Engineer, Ops, Science, and Crew Cabins) and working `stations` (`turbolift` on all 3 decks, `captain_chair`, `bridge_helm`, `lounge_bbs`, `eng_pool`, `cargo_trade`, `airlock_exit`).

---

## 5. Key Reference Files

- Hero Interior Builder & Baker: `tools/build_dreamcast_hero_interior.py`
- SBS Texture Grader & Screen/Sign Generator: `tools/gen_hero_interior_textures_v3.py`
- Exported Hero Interior: `assets/models/interiors/gemini_saucer_3deck.glb` + `data/deckplans/gemini_saucer_interior_meta.json`
- Approved Visual Benchmark Renders: `docs/screens/saucer_interior/dc_01_living_hall.png`, `dc_02_bridge.png`, `dc_03_console_closeup.png`
- Expanded Sol & Mining Zones: `scripts/solar/solar_bodies.gd`, `scripts/solar/solar_system.gd`, `scripts/solar/resource_zones.gd`, `shaders/comet_tail.gdshader`
