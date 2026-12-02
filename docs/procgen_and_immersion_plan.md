# 2kSpace — Procedural Scale, Tabletop Authoring & Immersion Plan

**Core Thesis:** Like *Elite* (1984), stretch deterministic procedural generation and crisp geometric abstraction to create the **illusion of colossal scale** without AAA content debt. Every playable location in the galaxy is a **compact, instanced diorama** (~15×15 to 35×25 grid cells) wrapped in **diegetic seams** (airlocks, hangar elevators, turbolifts, 3-second shuttle descents, and panoramic `O` observation windows synced to the live solar system).

**Related Docs:** [GDD.md](GDD.md) · [ground_build_order.md](ground_build_order.md) · [ship_designer_prompt.md](ship_designer_prompt.md) · [visual_polish_passes.md](visual_polish_passes.md)

---

## Guiding Guardrails (Anti-Bloat)

1. **One Format Everywhere:** All ships use `2kspace.ship` and all stations, outposts, caves, ruins, and suites use `2kspace.site` (plus `OutpostKit` / `SiteZone` themes). Every procedural generator outputs standard `.site` / `.ship` JSON so anything generated can be inspected, tweaked, and saved in the **Drafting Table**.
2. **Authored Grammar, Procedural Assembly:** Never rely on random fantasy dungeon noise. Author clean 10×10 / 12×12 **Geomorphs** and sci-fi layout grammars (Pad → Spine → Hub → Wings), then assemble deterministically from the star system's seed + World Card tags.
3. **Hero Sets Over Empty Volume:** Just like *Babylon 5* and *Star Trek: TNG*, model only the iconic spaces players actually use (Bridge, Lounge, Shuttlebay, Engineering, Zocalo, Vista Suite) — never 40 decks of identical corridors.
4. **Always Anchor the Vista:** Every major interior should have at least one panoramic `O` window or viewport looking out onto the real rotating station, planet, or starfield.

---

## Phase 1 — External HTML Star Catalog & Sector Atlas
*Goal: A standalone, offline-friendly browser atlas generated directly from the game's live star data so players (and designers) can browse the sector outside the game.*

### Deliverables
- **`tools/export_star_catalog.py`** (or headless Godot exporter):
  - Reads `data/starmap/stars.csv`, `data/starmap/planets.csv`, and extracts lore/factions/world tags from `scripts/starmap/system_lore.gd`.
  - Applies the exact `HexChart` coordinate math (`1 hex = 3.26 LY`, Sol at `0405`, `CCRR` hex codes, jump-lane graph).
- **`docs/star_catalog.html`** (single self-contained HTML file, zero external dependencies):
  - Crisp **interactive SVG Traveller hex chart** styled in the Coalition blueprint palette (`#16181D`, `#F5A623`, `#2EC4B6`).
  - Click any hex to open its **World Card** (spectral class, distance from Sol, faction, Tech/Law level, planet list, trade goods, lore blurb).
  - Search/filter by faction, spectral class, or jump range from Sol.
  - One-click **Export PNG Poster** button (renders the SVG onto an HTML `<canvas>` for printing/sharing).

### Verification
- Run `python3 tools/export_star_catalog.py` and confirm `docs/star_catalog.html` generates cleanly with all charted systems, Sol at `0405`, and valid JSON/SVG markup.

---

## Phase 2 — Non-Lethal Phase Pistols & Jolt Ragdoll Stun
*Goal: Give away-mission combat tactile physicality while keeping the optimistic, Starfleet/Coalition non-lethal tone.*

### Deliverables
- **`scripts/away/ragdoll_builder.gd`** (`class_name RagdollBuilder`):
  - Procedurally attaches a lightweight `PhysicalBoneSimulator3D` to any `StudioAvatar.skeleton()` (`Hips`, `Spine/Chest`, `Head`, `UpperArm/LowerArm L/R`, `UpperLeg/LowerLeg L/R`).
  - Configures Jolt-safe cone/hinge angular limits so limbs collapse naturally without spaghetti distortion.
  - Sets ragdoll collision layers to collide with floors, walls, and cargo crates (`ROOM_BODY_BIT`) while **not blocking the `PlayerController`** in tight corridors.
- **Stun Collapse Sequence** (`scripts/away/away_actor.gd` & `scripts/away/ground_combat.gd`):
  - When HP hits `0` (`State.DOWNED`), play a `0.15s` cyan/amber neural stun shimmer on the avatar, apply a subtle directional knockback impulse from the phaser bolt, and trigger `physical_bones_start_simulation()`.
  - Auto-freeze/sleep the ragdoll after `~2.5s` so downed NPCs cost zero ongoing physics CPU.
- **Non-Lethal Lore & HUD Polish**:
  - Replace lethal wording in combat logs/HUD with `STUNNED` / `UNCONSCIOUS` and add a tricorder/target readout (`VITALS: STABLE — NEURAL STUN`).

### Verification
- Headless test (`tests/ragdoll_stun_test.gd`) verifying `RagdollBuilder` builds valid `PhysicalBone3D` chains on a `StudioAvatar`, activates simulation on `State.DOWNED`, excludes the player collision layer, and freezes cleanly after the settle timer.

---

## Phase 3 — *Elite: Dangerous* 1.0 Sound Design Upgrade
*Goal: Elevate ship flight, docking, and boarding interiors from placeholder synth beeps to tactile, physical, living-machine audio.*

### Deliverables
- **Hybrid Asset + Synth Pipeline** (`scripts/audio/sfx.gd`):
  - Update `Sfx.stream(name)` to load `res://assets/audio/<name>.ogg` or `.wav` if present, falling back seamlessly to `SfxSynth.make(name)`.
  - Add a pooled `AudioStreamPlayer3D` bank (`Sfx.play_3d(sound, pos, volume_db, pitch, bus)`) for spatial shots, sliding doors, and NPC barks.
  - Add micro-variation helpers (`pitch_jitter`, `db_jitter`) so repeated footsteps, impacts, and phase bolts never sound robotic.
- **Bus Architecture & Dynamic Mix** (`scripts/audio/sfx.gd`):
  - Buses: `Master` (with `AudioEffectLimiter`), `Ship` (low-pass hull muffle), `Interior` (subtle metallic `AudioEffectReverb`), `Ambience` (room tones), `Voice` (bandpass + subtle radio compression for hails/COVAS), `UI` (clean, unmuffled).
  - Duck `Ship` and `Ambience` by `-4 dB` briefly during radio chatter, hails, and major jump/boost transients.
- **Reactive Multi-Layer Ship Stems** (`scripts/audio/ship_audio.gd`):
  - Drive independent stems from flight derivatives: idle reactor sub-hum, throttle load growl, **angular/lateral thruster bursts** (from pitch/yaw/roll acceleration), and **G-force hull stress creaks** during hard turns/braking.
  - Add per-hull timbre profiles (snappy turbine for `linnet`, heavy diesel-electric thrum for `beowulf`, deep warp hum for capital ships).
  - Upgrade jump/boost events to a 3-stage arc: *Charge wind-up → 150ms vacuum drop/silence → Sub-bass release + mechanical cool-down*.
- **Ambient Room-Tone Beds**:
  - Soft bridge warp-core hum, muted Pacifica Promenade crowd murmur, and tense derelict hull creaks on wrecks.

### Verification
- Extend `tests/sfx_synth_test.gd` to assert all buses (`Ship`, `Interior`, `Ambience`, `Voice`, `UI`), `Master` limiter, hybrid fallback loading, and 3D voice pooling initialize cleanly headless.

---

## Phase 4 — Sci-Fi Procgen Suite & Geomorph Station Pipeline
*Goal: Deterministically generate believable sci-fi locations per star system from authored kits and geomorphs — and expose every generator inside the Drafting Table.*

### Deliverables
- **Geomorph Library** (`sites/geomorphs/`):
  - Standardized `10×10` or `12×12` `.site` tiles authored in the **Drafting Table** with 2-cell corridor sockets on N/S/E/W edges:
    - *Anchors*: Hangar Elevator Lobby (`E`), Central Zocalo (`P`).
    - *Venues*: Cantina/Bar (`C`), Casino/Mahjong Parlor, Zen Hydroponics Garden, Commodity Exchange (`S`), Shipyard Showroom, Panoramic Observation Deck (`O`), Frontier Supply Depot.
- **Four Sci-Fi Generators** (`scripts/site/site_procgen.gd`):
  1. **Station / Ring Concourse Snapper (`generate_station(seed, world_card)`)**: Snaps `Elevator` → `Zocalo` → 2–4 faction/tech-appropriate Venue Geomorphs along a concourse spine, automatically marking outer edges as panoramic `O` windows.
  2. **Planetary Outpost Campus (`generate_outpost(seed, style)`)**: Places Landing Pad/Airlock (`E`) → Pressurized Spine (`c`) → Central Hub (`P`) → 2–4 functional wings (Ops/Observation, Mess, Supply, Hab), themed via `OutpostKit.STYLES`.
  3. **Ruined Settlement Catastrophe Pass (`apply_ruin_pass(site_dict, seed)`)**: Takes any generated outpost and applies 1–2 breach craters, converts interior cells to rubble cover (`#`), switches lighting to flickering `emergency`, and places salvage/log terminals.
  4. **Classic *Star Trek* Cave (`generate_cave(seed, palette)`)**: Anchors 3 theatrical chambers (Cave Mouth → Tactical Bottleneck/Fork → Hero Cavern), connects them with organic paths + 2–3 Cellular Automata smoothing passes, and dresses them with a faceted PS2 rock/stalagmite + colored mineral uplight theme.
- **Drafting Table Integration** (`scripts/authoring/drafting_table_scene.gd`):
  - Add a **GENERATE ▾** menu in the Drafting Table to roll any of the 4 generators from a seed, inspect immediately in the 3D live preview, hand-edit if desired, and save as a custom `.site`.

### Verification
- Headless test (`tests/site_procgen_test.gd`) verifying all 4 generators are deterministic (same seed = identical JSON), pass `SiteFile.from_dict()` with 0 errors, have connected walkable paths from `player_spawn` to every interactable, and build cleanly in `SiteZone.load_site_data()`.

---

## Phase 5 — Diegetic Seams, Vista Suites & Enterprise-Class Capital Ships
*Goal: Deliver the full illusion of massive stations and capital ships using lightweight streamed slices.*

### Deliverables
- **Coriolis Pad Landing → Physical Hangar Elevator → Seeded Promenade**:
  - Land on Coriolis pad → hydraulic descent into hangar bay → walk off ship into the Hangar Elevator → 1.5s elevator hum/chime seamlessly swaps in the station's authored or geomorph-generated `.site` promenade.
- **Player Vista Suite (Credit Sink)** (`sites/suites/`):
  - 2–3 unlockable suite tiers (*Frontier Loft*, *Coalition Executive*, *Panoramic Penthouse*) with wide `O` windows over the live orbital vista.
  - Purchasing/leasing a suite at a station adds `PRIVATE SUITE` to that station's Hangar Elevator directory.
  - Persistent unlockables stored in `GameState`: scale models of owned/salvaged hulls, charted sector wall maps, Zen garden nook, private market/contract desk, and off-duty crew lounge spots.
- **Enterprise-Class Capital Ships ("Macro Hull + Hero Deck Slices")**:
  - Extend `.ship` (or introduce `capital_decks` manifest) so large ships pair a **macro exterior hull** (300m–600m+) with **5–6 compact `.ship`/`.site` hero deck slices**:
    - `Deck 01`: Bridge & Captain's Ready Room
    - `Deck 04`: Main Shuttlebay (holds player's active shuttle for away missions)
    - `Deck 10`: Forward Lounge (panoramic `O` viewports synced to live ship orientation)
    - `Deck 12`: Sickbay & Quarters
    - `Deck 24`: Cargo Bay (visually reflects cargo load)
    - `Deck 36`: Main Engineering (2-deck Warp Core)
  - Stepping into any Turbolift (`T`) opens the deck directory and swaps the active deck slice during a `1.2s` turbolift hum — keeping frame cost identical to a small freighter while feeling massive.

### Verification
- Headless integration test verifying Hangar Elevator transitions (Hangar ↔ Seeded Promenade ↔ Purchased Vista Suite) and Capital Ship Turbolift deck-slice swapping with save/load persistence.

---

## Recommended Execution Order

| Order | Phase | Why This Order |
| :---: | :--- | :--- |
| **1** | **Phase 1 — HTML Star Catalog** | Fast, self-contained win; gives you an external atlas of your galaxy immediately. |
| **2** | **Phase 2 — Ragdoll Stun Pistols** | Quick, high-feel upgrade to the away-mission combat loop you just finished. |
| **3** | **Phase 3 — *E:D* 1.0 Sound Design** | Upgrades every minute of flight, docking, and boarding across the whole game. |
| **4** | **Phase 4 — Sci-Fi Procgen & Geomorphs** | Unlocks infinite outposts, ruins, caves, and station promenades right inside the Drafting Table. |
| **5** | **Phase 5 — Elevator Seams, Vista Suites & Capital Ships** | Combines Phases 3 & 4 into the full *Babylon 5* / *TNG* / *Elite* fantasy. |
