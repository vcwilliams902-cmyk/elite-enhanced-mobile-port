# 2kSpace — Ship Design Language & 27-Ship Fleet Bible

> **Core Aesthetic Pitch:** *"If someone made a PS2 / Dreamcast / Freelancer-era space sim with modern sensibilities"* — utopian *Star Trek* ceramic alloy & Roddenberry TNG warmth × *Traveller* tabletop miniatures × *Elite: Dangerous* monumental industrial scale × Hiroshi Nagai / Sega NAOMI color clarity.

---

## 1. Lore & Fabrication Philosophy
- **Post-Scarcity Modular Fabrication:** The human Coalition fabricates ships, stations, dry docks, and future Ancient Ring World hubs on the fly from standardized, ceramic-plated modular kits (just as classic sci-fi fleets kitbash hulls, saucer sections, mission pods, and drive rings).
- **Authored Hulls + KSP-Style Refit Pods:** Each of the **27 ship classes** has a bespoke, authored hull silhouette (so proportions, wing-to-ring junctions, and aerodynamics always read intentionally), while **Pacifica Dry Dock** lets players swap **Retractable Alcubierre Drives**, **Mission Cores**, **Fleet Liveries**, **Hull Proportions**, and **surface-snapped equipment pods** (`Cargo Pods`, `Drone Bays`, `Phaser Lances`, `Sensor Dishes`, `Bussard Pods`).
- **IP Hygiene (Hard Rule):**
  - **Alcubierre Warp Rings** replace traditional Starfleet twin dorsal nacelles — giving a harder sci-fi silhouette that is legally distinct from *Star Trek*. Never use `Enterprise`, `NCC-1701`, `USS`, or the Starfleet delta.
  - **Zero *Star Wars* silhouettes:** Avoid circular saucer + twin forward mandibles + offset starboard cylinder cockpit. Bulk freighters use an **original industrial space-truck** language (armored forward chin-cockpit cab + external roll-cage cargo bays).
  - **Original Naming Conventions:** Strictly follow the 3 family naming systems below.

---

## 2. Visual Rules & Technical Specs (The "Hero v3" Bar)

### Proportions & Silhouette
- **Coalition & Combat Ships — 4:1 Low-Profile Aerospace Ratio:** Ships should be **3× to 4× wider than they are tall** (~22m wide × ~26m long × ~5.4m tall for a Corvette). Avoid tall, chunky "submarine loaf" hulls.
- **Cargo Ships — Functional "Dumpy" Industrial Bulk:** Cargo haulers are allowed to look stout, boxy, and purpose-built to haul heavy loads, with exposed structural roll-cages, chin cockpits, and clamped container bays.
- **Smooth Curves Meeting Hard Facets:**
  - **Smooth (`40°–48°` auto-smooth, 32–48 seg curves):** Parabolic nose fuselages, terraced circular bridge domes, concentric saucer rims, Alcubierre warp rings, cylindrical warp nacelles, and 8-ring hemispherical Bussard collector domes.
  - **Crisp Hard Edges (`26°–28°` auto-smooth):** Stepped delta wing-cheeks, notched leading edges, clipped graphite wingtip caps, hardpoint doors, and cargo roll-cages.
- **Stepped, Overlapping Armor Volumes:** Never build a ship as a single extruded loaf. Always step outward from a **raised centerline spine / bridge dome** → **mid-tier wing decks** → **notched outer wing cheeks** → **clipped graphite wingtips**.

### The 65 / 30 / 5 Material & Value Contrast Rule
- **~65% Warm Pearl-Bone Ceramic (`HS_Aztec_Primary` / `HS_Aztec_Secondary`):** Large, calm directional panels (`1024×1024` procedural Albedo + Roughness + OpenGL Tangent-Space Normal Map, `assets/models/ships/hero_v3_aztec*.png`). Avoid noisy small-square "graph paper" wallpaper tiling.
- **~30% Matte Charcoal / Graphite Mechanical Chassis (`HS_Dark_Metal` / `HS_Titanium_Frame`):** Seamless dark nose prow caps, recessed equator trenches, aft louvered radiator humps, hardpoint doors, roll-cages, and engine shrouds.
- **~5% Recessed Human-Scale Glows & Thin Livery Pinstripes (`HS_Aztec_Accent`, `HS_Alcubierre_Cyan`, `HS_Bussard_Red`, `HS_Headlight_White`, `HS_Window_Warm`):**
  - Thin crimson chine pinstripes hugging the hull curve.
  - Tiny recessed circular cyan RCS thruster rings at wing notches, narrow white perimeter LED slits, and warm micro cabin window rows that sell monumental human scale up close.
  - Crimson Bussard collector domes kept rich red (`emit_energy ~1.35–1.45`) so they never blow out to yellow-white.

### Signature Kinetic Tech & Human-Scale Cues
- **Telescoping Alcubierre Warp Rings ↔ Curved TIE-Fighter Wings:**
  - In open space & Supercruise (`fold = 0.0`), the top and bottom curved arcs form a full **360° Alcubierre Warp Ring** around the stern.
  - When docked on Berth A-1, in Docking Gear, or inside Pacifica Station (`fold = 1.0`), the 4 arcs rotate `±60°` around the ship centerline and telescope cleanly **inside** the port & starboard curved wingtip housings (`0.78×` arc thickness for zero z-fighting), transforming the ring into compact **curved TIE-Fighter docking wings**.
- **Starfury-Style Quad-Nacelle Strike Ring (`drive_combat_ring.glb`):** Mounts **4 crimson-dome warp nacelles + 4 forward heavy laser pods** directly onto the 4 telescoping ring arcs at `±44°` for an intimidating X-wing combat profile that folds into twin stacked wingtip batteries.
- **Living Spacecraft Details (Auto-Mounted on Every Ship):**
  - Blinking **Red Port / Green Starboard** aviation nav strobes + alternating **double-flash White** dorsal/ventral anti-collision beacons.
  - **Throttle-reactive Epstein plasma plumes** (idle simmer when docked → elongated roaring cones under boost & Supercruise).
  - **Sweeping astrometrics sensor dishes** on snapped `part_sensor_dish` pods.

### Poly Budgets & Coordinate Convention
- **Target Budget:** `~1,000–4,200 tris` per authored hull + `~5,500–12,600 tris` per retractable drive ring = **`~10,000–16,000 tris`** per complete hero ship (sweet spot for *Freelancer* / GameCube / modern Godot Mobile).
- **Mandatory QA Gate:** Every `.blend` must pass `blender-asset-qa/scripts/qa_check.py --profile game` with **`0` errors, `0` z-fighting, `0` floating parts, `0` non-manifold edges, `0` inside-out normals**.
- **Coordinate Frame (Godot Upright Berth Frame):**
  - Exported GLB: Blender `+Z` → Godot `+Y` (Nose Forward / Tower Up on Berth A-1), Blender `+Y` → Godot `-Z` (Dorsal / Bridge Dome), Blender `+X` → Godot `+X` (Starboard), Alcubierre ring plane centered at `z = 0`.
  - Flight / Dry Dock Horizontal Transform: `rotation_degrees = Vector3(90.0, 180.0, 0.0)`.

---

## 3. The Three Ship Families & Complete 27-Ship Roster (`9 Classes × 3 Families`)

### Family A: Coalition Multipurpose — *NASA / Space Exploration Naming*
- **Design Language:** Smooth parabolic *Delta Flyer* × *Starfleet* centerlines, terraced circular bridge domes or stepped concentric saucers, crisp stepped *Python* delta wing-cheeks, clean pearl-ceramic armor with thin crimson/cobalt livery stripes.
- **Signature Liveries:** `Coalition White / Red`, `Pacifica Cobalt / Gold`.

### Family B: Cargo / Trade — *Sea-Bird Naming*
- **Design Language:** Dumpy, stout, industrial space-trucks — wide beveled armored forward cab with low-slung wraparound glass chin cockpit & amber hazard bumper, long structural spine, exposed external modular cargo containers or cylindrical silos clamped in matte-graphite roll-cages, and heavy quad aft thrusters.
- **Signature Livery:** `Guild Copper / Ochre`.

### Family C: Combat / Warbirds — *Birds-of-Prey Naming*
- **Design Language:** Predatory compact armored rear body, slender curved neck, sculpted cobra/raptor command head with recessed dome, **swept wings that merge directly into the Alcubierre Ring hubs (`x = ±11.6`)**, forward heavy ribbed wingtip phaser lances, and paired with the **Starfury Quad-Nacelle Strike Ring**.
- **Signature Livery:** `Raptor Emerald / Slate`.

### Complete 27-Ship Weight-Class Matrix

| # | Weight Class | **Coalition (NASA / Space)** | **Cargo / Trade (Sea Birds)** | **Combat (Birds of Prey)** | Station Docking |
|---|---|---|---|---|---|
| 1 | **Fighter** | **Mercury** (Compact parabolic dart) | **Tern** (Courier cab + 2 saddle-crates) | **Merlin** (Razor-compact dart + wingtip lances) | Mail-Slot (Small) |
| 2 | **Interceptor** | **Apollo** (Needle-nose delta scout) | **Petrel** (Fast runner + 4 cylindrical pods) | **Kestrel** (Swept ring-merged wings + lances) | Mail-Slot (Small) |
| 3 | **Shuttle** | **Columbia** (Stout orbital runabout) | **Puffin** (Stout 4-bay orbital cargo tender) | **Sparrowhawk** (Armored assault dropship) | Mail-Slot (Small) |
| 4 | **Gunship** | **Challenger** (Broad quad-cannon delta) | **Skua** (Armed Q-ship + dorsal turret) | **Harrier** (Twin forward assault prongs) | Mail-Slot (Small/Med) |
| 5 | **Corvette** | **Gemini** (Hero Delta-Flyer × Python) | **Pelican** (Chin-cab + 6 roll-cage bays) | **Falcon** (Wide predator + quad wing lances) | Mail-Slot (Medium) |
| 6 | **Frigate** | **Magellan** (Stepped concentric saucer) | **Gannet** (Twin-hull catamaran, 8 bays) | **Osprey** (Torpedo prongs + quad lances) | Mail-Slot (Medium) |
| 7 | **Destroyer** | **Cassini** (Stretched notched-prow escort) | **Cormorant** (Long-spine 10-silo tanker) | **Gyrfalcon** (Twin-tier dread-wing, 6 lances) | Mail-Slot (Large) |
| 8 | **Cruiser** | **Voyager** (Elliptical capital saucer) | **Albatross** (Double-deck 20-bay carrier) | **Eagle** (Capital warbird + twin-tier wings) | **Orbit-Moored** |
| 9 | **Battleship** | **Horizon** (Flagship saucer + battle-spines) | **Shearwater** (Super-heavy 24-bay fleet ark) | **Condor** (Apex warbird + spinal plasma lance) | **Orbit-Moored** |

---

## 4. Visual Reference Gallery & Design Notes

### 4.1 Signature Tech: Retractable Alcubierre Ring ↔ Curved TIE-Wings
![Retractable Alcubierre Ring Sketch](refs/ships/01_sketch_retractable_alcubierre_tie_wings.png)
- **What we took:** The exact front-view telescoping mechanism — top & bottom curved warp ring arcs retract around the ship centerline into port & starboard curved TIE-wing housings for mail-slot docking, and deploy to a full 360° Alcubierre ring in open space.

![2kSpace In-Game Supercruise Playtest](refs/ships/15_2kspace_supercruise_playtest.jpg)
- **What we took:** Live in-game validation showing how cleanly the deployed 360° Alcubierre ring reads from the chase camera during Supercruise against the Sega NAOMI / LCARS HUD.

### 4.2 Coalition Multipurpose & Surface Language ("Hero v3" North Star)
![Elite Python Stepped Delta](refs/ships/02_elite_python_stepped_delta.jpg)
- **What we took:** Stepped, overlapping armor tiers (not one continuous loaf), notched leading wing edges housing tiny white headlights & recessed circular cyan RCS thruster rings, clipped matte-graphite wingtips, and the **65% pearl-white / 30% matte-graphite / 5% tiny cyan glow** contrast rule.

![Delta Flyer 3/4 View](refs/ships/03_delta_flyer_3quarter.jpg)
![Delta Flyer Top Plan View](refs/ships/04_delta_flyer_top_plan.jpg)
- **What we took:** Smooth parabolic curved fuselage, recessed dark-titanium multi-pane wraparound cockpit visor, thin crimson chine pinstripe, calm warm bone-grey ceramic hull with sparse taupe accent panels, and flush integrated crimson Bussard scoops & cyan warp plates.

![Spade-Saucer Orthographic](refs/ships/05_spade_saucer_orthographic.jpg)
- **What we took:** The **4:1 wide, sleek, low-profile** side proportions, terraced circular dorsal bridge dome blending smoothly into a wide swept hull, and recessed aft engineering bay.

![Directional Aztec Mask Pattern](refs/ships/06_directional_aztec_mask_pattern.jpg)
- **What we took:** Clean, intentional directional panel lines (concentric radial rings on saucers, longitudinal plates on wedges) framed by calm solid hull borders rather than noisy wallpaper tiling.

![Caspian Explorer Saucer Concept](refs/ships/07_caspian_explorer_saucer_concept.jpg)
- **What we took:** Direct inspiration for the **Magellan-Class Frigate** & **Horizon-Class Battleship** — stepped concentric-ring circular saucer prow, rear-set curved panoramic canopy, hard-edged aft engine sponsons, tiny green/red nav lights, and crisp white rim LED slits.

![Modern Trek Aztec & Bussard Glow](refs/ships/11_modern_trek_aztec_bussard_glow.jpg)
- **What we took:** Subtle specular sheen variation across Aztec hull plating, warm cabin window clusters for human scale, rich crimson Bussard domes, and cyan warp coils.

### 4.3 Combat Family (Birds of Prey)
![Bird of Prey Plan Silhouette](refs/ships/08_bird_of_prey_plan_silhouette.jpg)
![Swept Wing Raider Variants](refs/ships/13_swept_wing_raider_variants.jpg)
- **What we took:** Compact armored rear body, slender curved neck, sculpted predator command head with glowing dome, and wide sweeping wings that merge directly into the Alcubierre Ring / Starfury Quad-Nacelle Strike Ring hubs with heavy wingtip cannons jutting forward.

### 4.4 Cargo / Trade Family (Sea Birds)
![Industrial Bulk Freighter](refs/ships/09_industrial_bulk_freighter.jpg)
- **What we took:** Direct inspiration for the **Pelican-Class Hauler** & entire Sea-Bird cargo line — 100% original industrial space-truck with a wide armored forward chin-cockpit cab, hazard bumper, long central spine, exposed external cargo containers clamped in matte-graphite roll-cages, and quad rear thruster nacelles.

### 4.5 Heritage & Silhouette Inspiration
![Traveller Starship Miniatures](refs/ships/10_traveller_starship_miniatures.jpg)
![Classic Elite Wedge Chart](refs/ships/12_classic_elite_wedge_chart.jpg)
![Crescent Trade Silhouette](refs/ships/14_crescent_trade_silhouette.jpg)
- **What we took:** *Traveller* tabletop miniature readability, bold painted faction stripes, classic *Elite* faceted wedge heritage, and open crescent/half-ring merchant drive concepts (`drive_crescent_arc.glb`).

---

## 5. Key Project Files
- **Ship Catalog & Assembly:** `scripts/shipyard/ship_creator_catalog.gd`
- **Pacifica Dry Dock UI:** `scripts/shipyard/ship_creator_scene.gd`
- **Blender Generators:**
  - `tools/build_hero_ship_v3_blender.py` (`Gemini` Hero Corvette + 1024×1024 Hero v3 Aztec textures)
  - `tools/build_caspian_explorer_blender.py` (`Magellan` Frigate)
  - `tools/build_hero_v3_fleet_and_pods_blender.py` (`Pelican`, `Kestrel`, `Cassini` + all 8 modular cores & KSP pods)
  - `tools/build_fleet_coalition_blender.py` (`Mercury`, `Apollo`, `Columbia`, `Challenger`, `Voyager`, `Horizon`)
  - `tools/build_fleet_seabirds_blender.py` (`Tern`, `Petrel`, `Puffin`, `Skua`, `Gannet`, `Cormorant`, `Albatross`, `Shearwater`)
  - `tools/build_fleet_raptors_blender.py` (`Merlin`, `Sparrowhawk`, `Harrier`, `Falcon`, `Osprey`, `Gyrfalcon`, `Eagle`, `Condor`)
  - `tools/build_modular_ship_parts_blender.py` (all 4 Retractable Alcubierre Drives including the Starfury Quad-Nacelle Strike Ring)
  - `tools/build_stations_blender.py` (Coriolis, Ring, and Outpost exteriors using Hero v3 ceramic Aztec normals)

---

## 6. Polish Pass & House Method (2026-11-27)
- **Shared finish + hero detail kit:** `tools/ship_polish.py`. Every fleet builder calls `ship_polish.install(v3)` and places
  `kit_*` pieces (canopy, louvered hump, hardpoint doors, RCS rings, vent slits, warp plates, headlights, window rows,
  dark wingtip caps, recessed `add_nozzle` engines) from each ship's own proportions.
- **Hero texture stays:** ceramic keeps `hero_v3_aztec*.png` at UV 0.075. Dark metal gets the `dark_plate*.png` louvre set.
- **Portable method for any model/setup:** `docs/skills/blue-sky-studio-ship-helper/` (`SKILL.md` + scripts + hero anatomy +
  review checklist). Read it before authoring or polishing a ship.
- The hero (`hull_wedge`) and the four drive rings are intentionally untouched by the polish pass.
