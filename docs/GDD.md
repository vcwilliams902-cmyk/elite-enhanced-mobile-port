# Game Design Document: *2kSpace*

**Genre:** Accessible Space Trading, Combat, Mining & Starship Captain Sim  
**Aesthetic Target:** Alt-history 2001 Sega Dreamcast / 2003 PS2 *Freelancer* meets *Star Trek* (*TNG*) — *"that weird lost Dreamcast space opera that never existed"*, blending warm modern cabin architecture, Hiroshi Nagai skies, and Shibuya transit UI  
**Tech Stack:** Godot 4.7 (GDScript, Forward+ renderer on Vulkan, Jolt Physics) exporting Windows x86_64 (tested under Steam Proton) and native Linux x86_64 builds  
**Primary Platforms:** Steam on PC — Windows, Linux and Steam Deck via Proton (reference: Steam Deck 1280×800 @ 60 fps; Mouse/Keyboard + Gamepad). Mobile renderer, Retroid Pocket and HTML5/PWA targets dropped 2026-11-29  
**Target Build Size:** Compact self-contained Steam depot (embedded assets, offline-capable)

## 1. High Concept & Core Fantasy

*2kSpace* captures the **"Starship Captain in a Lived-In Universe" fantasy**: flying a true-scale, richly populated Sol system (planets, major moons, dwarf planets, active comets, Jupiter & Saturn ring mining zones) and a **curated 20–30 star neighborhood**, dropping into bustling asteroid & combat zones, taking episodic *Star Trek*-style subspace missions, walking your own cozy Cycles-baked multi-deck starship alongside hired crew, and docking at warm O'Neill cylinder hubs plastered with retro travel posters of the worlds you can actually visit.

## 2. Explicit Scope Guardrails: What *2kSpace* IS NOT

To keep the project finishable, cohesive, and distinct from both lonely modern space sims and over-engineered sandbox spreadsheets, the following features are **strictly out of scope**:

- **NO Voxel / LEGO-Bit / Snap Kit Building (Retired 2026-11-29):** Ships and station interiors are **bespoke Blender-authored assets** with baked Dreamcast/PS2 lighting and molded hull-conforming geometry—not player-built block/voxel grids, conveyor plumbing, or engineering spreadsheets.
- **NO 1,000-Star Procedural Void:** Rather than stretching thin detail across a 50 ly / 1,200-star catalog of empty red dwarfs, the playable jump-gate network is a **curated 20–30 star system neighborhood** where every system has moons, comets, belts, faction identity, and memorable landmarks.
- **NO Seamless Atmospheric Planetary Landings:** There is no procedural terrain generation, atmospheric flight physics, or empty 1:1 rocky moons to drive across. Planetary visits use orbital hubs and curated landing-pad concourses.
- **NO Hardcore Newtonian Drift Physics:** Ships do not drift endlessly at 3,000 m/s until you burn counter-thrust for ten minutes. Flight uses **Newtonian-Lite** arcade damping so dogfights and docking feel crisp on dual thumbsticks.
- **NO Per-Triangle Mesh Collisions for Space Combat:** All ship/laser/station/asteroid space collisions use simple bounding spheres and box colliders; on-foot ship interiors use clean baked collision meshes.
- **NO Deep Dialogue Trees or Voice Acting:** Diplomacy and episodic missions use short, punchy 2-line template-driven subspace hails with 3–4 D-pad/click choices and 128×128 modular portraits.
- **NO Shiny Plastic PBR or External Asset Servers:** All interiors and props use **matte Screaming Brain Studios textures + Cycles-baked soft shadows / GI / Ambient Occlusion** (1 baked draw call per cabin + crisp emissive screens/lamps), stored locally inside the Godot project.

## 3. Core Gameplay Loop

1. **Cruise & Explore (Rich Sol + Curated 20–30 Stars):** Supercruise across a full Sol (8 planets, Galilean/Saturnian/Neptunian moons, Ceres/Pluto/Eris, Halley's Comet, Hale-Bopp, Encke) or jump through the gate network to ~20–30 curated, memorable star systems with boosted Class-M worlds.
2. **Mine, Fight & Take Episodic Missions:** Drop into **Jupiter & Saturn Ring Zones**, **Asteroid Belts**, and **Comet Wakes** to mine `Alloys`, `Silicates`, and `Core Crystals`, fend off hostile patrols, and respond to procedural *Star Trek*-style subspace hails (distress beacons, comet/moon sensor sweeps, miner escorts, diplomatic runs) so space always feels alive.
3. **Dock, Trade & Disembark:** Land at cozy O'Neill Cylinder, Von Braun Ring, and Coriolis hubs—walk promenades lined with in-engine travel posters of neighboring worlds, ride the JET ORBITAL transit, trade commodities, accept BBS contracts, and hire crew.
4. **Live Aboard Your Ship:** Walk your bespoke 3-deck Cycles-baked starship interior (Engineering/Cargo/Airlock ↔ Living Hall & Mahjong Lounge ↔ Command Bridge) with hired department-uniformed crew working stations and living in ship cabins.

## 4. Technical & Visual Specifications

| Pillar | Specification | Implementation Notes |
| :--- | :--- | :--- |
| **Renderer** | Native resolution by default; optional "Authentic" 640×480 (4:3) / 854×480 (16:9) internal buffer with integer upscale | Godot Forward+ on Vulkan, MSAA 4x; SDFGI/VoxelGI/SSR/SSIL/volumetric fog/TAA off by design; optional PS2 scanline/dither pass in `ps2_post.gdshader`; viewport stretch (`canvas_items`, `expand`). See the Art Direction doc |
| **Ship Assets** | 400–500 tris per hull; 128×128 PNG textures (shared 512×512 atlas) | Modeled in Blockbench (or procedural hex-loft in `hero_ship_builder.gd`), imported into the Godot project |
| **Station Assets** | O'Neill Cylinders, Von Braun Rings, Stanford Toruses | Outer habitat ring rotates (`spin_angle += speed * dt`); central docking hub remains stationary (`0.0` roll) for frustration-free entry |
| **Audio** | Retro synth SFX + tracker/MOD space-docking theme | Godot audio bus, embedded in the project with zero external streaming |
| **Physics** | Simple bounding spheres, OBBs, and 2D floor AABBs | Jolt Physics engine (`3d/physics_engine`); no per-triangle mesh collision |

## 5. Mechanics to Implement

### A. Flight & Combat ("Freelancer Meets Elite Dangerous")

- **Newtonian-Lite 6DoF Controller:**
  - Forward/reverse thrust plus vertical and lateral thruster impulses (`vel += accel * dt`), multiplied by subtle Flight Assist velocity damping (`vel *= 0.985` per fixed tick) so ships slide naturally into turns without losing control.
- **Dual Input Profiles:**
  - **Gamepad Mode (Steam Deck / controller):** Left Stick = Pitch & Roll (or Pitch & Yaw toggle); Right Stick = Yaw & Vertical Thrust; L2/R2 = Analog Reverse/Forward Throttle; L1/R1 = Lateral Strafe (or Stepped Throttle); Face Buttons = Primary Laser, Missile Lock/Fire, Target Ahead, Hail (D-Pad Up).
  - **Desktop Mouse Mode (*Freelancer*-style):** Virtual flight cursor steers pitch/yaw smoothly with auto-bank; A/D rolls; W/S adjusts throttle; mouse aim slightly leads gimballed pulse lasers.
- **Combat Systems:**
  - Directional or single-pool recharging **Energy Shields** + **Hull Integrity**.
  - **Pulse & Beam Lasers** (heat/energy capacitor gauge) + lock-on **Concussion Missiles** (limited ammo).
  - **Scoopable Cargo Pods:** Destroyed pirates drop floating canisters you can tractor/fly into if you have a Fuel Scoop equipped.

### B. Curated 20–30 Star System Galaxy & Rich System Generation

- **Curated 20–30 Real-Star Playable Network (Replacing 50 ly / 1,200-Star Void):**
  - Instead of flooding the jump-gate graph with hundreds of empty catalog red dwarfs, the playable jump-gate network focuses on **~20–30 iconic real star systems** (Sol + core neighbors like Alpha Centauri, Sirius, Wolf 359, Tau Ceti, Epsilon Eridani, Barnard's Star, Procyon, Altair, 61 Cygni, Vega, etc.—roughly 5–6 systems per faction).
  - Unlinked stars from the HYG catalog may remain as background starmap flavor without cluttering jump routes.
- **Sol-Grade System Richness Everywhere:**
  - Every playable system is built to the same standard as Sol (`SolarBodies`): planets, **major moon systems** around gas giants, **dwarf planets**, **eccentric inclined comets with anti-solar tails**, **ringed mining pockets**, and a boosted chance of vibrant **Class-M habitable worlds**.
- **In-Engine Retro Travel Posters:**
  - Because the universe is a curated ~30 systems, docking platforms, JET ORBITAL transit stations, and O'Neill promenade billboards display **backlit retro-futurist travel posters** (*"VISIT TITAN"*, *"ALPHA CENTAURI B — YOUR NEW HOME"*, *"JUPITER GOSSAMER BELT"*) captured directly from the game's real planet/ring renderer and packed into a single lightweight poster atlas.

### C. Factions & Data-Driven Subspace Diplomacy

- **Four Core Factions (Mapped to Spatial Sectors):**
  1. **Terran Union (Sol Core):** Clean saucer/nacelle hulls; strict contraband scans; primary-color tunic portraits.
  2. **Crimson Clades (Wolf 359 / Border):** Forward-swept aggressive wings; heavy forehead ridges; respect combat kills and bold hails.
  3. **Erani Enclave (40 Eridani / Tech Hubs):** Vertical crescent hulls; pointed ears; pay premium prices for alien artifacts and data cores.
  4. **Freeport Syndicate (Outer Rim):** Bulky gold-trimmed freighters; broad nasal ridges; buy/sell illegal narcotics, weapons, and black-market upgrades.
- **Template-Driven Hail Engine:**
  - Embedded RON/JSON table of ~20 encounter templates (`Stranded`, `PatrolScan`, `PirateToll`, `DiplomaticCourier`) filled dynamically from slot arrays (`{system}` = *"warp coil"*, *"life support"*; `{cargo}` = *"medical isotopes"*, *"dilithium ore"*).
  - Each hail displays a modular 128×128 portrait (base face + forehead/uniform overlay) and 3–4 quick choices that shift faction reputation (-100 to +100), transfer cargo/credits, or trigger combat.

### D. Compact Settlement Concourses (On-Foot Mode)

- **Two Modular Set-Dressed Interiors:**
  - **Changi Bio-Dome:** Curved glass atrium, central fountain, low-poly tropical planters, and panoramic viewport showing your parked ship and orbital rings.
  - **Modular Box Outpost:** Ribbed industrial shipping modules, amber work lights, exposed piping, and a gritty cantina corner.
- **Deterministic Re-Skinning:** System seed swaps wall trim colors, lighting mood, NPC count, and local cantina name without extra 3D models.
- **Controls & Interactions:** Simple 2D AABB floor collision (`y = 0.0`), Left Stick walk, Right Stick camera turn, and A button interaction within 2 meters of:
  - **Trade Terminal:** Buy/sell *Elite*-style commodities (Food, Textiles, Alloys, Computers, Narcotics, Alien Artifacts) with price fluctuations driven by system economy.
  - **Shipyard Kiosk:** Purchase lasers, shield boosters, cargo expansions, fuel scoops, and hull repairs.
  - **Lounge NPCs:** Trigger local subspace hails, accept procedural BBS missions (cargo runs, VIP transport, pirate bounties), or pay fines to clear hostile bounties.

### E. Asteroid Zones, Combat Zones & Phaser Mining (Sol-First, Galaxy-Ready)

- **Gas Giant Ring Zones & Orbital Belts:**
  - Build and polish the full zone experience inside **Sol** first (anchored by **Saturn's Rings** and a Sol belt), using a data-driven `Zone` POI format that scales out to ringed gas giants across the ~100 connected star systems later.
  - Supercruise waypoints let the pilot drop directly into the ring plane: distant rings remain the lightweight `planet_rings.gdshader` sheet while a local `MultiMeshInstance3D` 3D asteroid field streams in around the ship in double-precision `Vec3D` coordinates as the gas giant looms overhead.
- **Combat Zones:**
  - Multi-ship encounters (UFO waves and faction skirmishes tied to `GalaxyNetwork` security & factions) fought in open space or inside planetary rings using asteroids as cover, paying out bounties and rare materials.
- **Phaser Mining & Simple Materials:**
  - Shooting mineral-veined asteroids with the ship's phasers breaks off collectible chunks feeding three clean building materials:
    1. **Alloy** *(rocky belts / outer rings)* — structural hull bricks, plates, slopes, and trusses.
    2. **Silicate** *(icy Saturnian rings)* — viewport glass, LCARS consoles, and light panels.
    3. **Core Crystal** *(dense inner rings & defended Combat Zones)* — functional LEGO bits (thrusters, turrets, docking pads, and spinning rotors).

### F. Bespoke Blender Ship Interiors & Hired Crew (Dreamcast / PS2 Standard)

- **Molded Aircraft/Starship Cabin Architecture:**
  - Ship interiors are **bespoke Blender-authored 3D spaces** (`tools/build_dreamcast_hero_interior.py`) molded to the curved hull cross-section: arched dark-navy structural ribs, vaulted warm wood ceilings, recessed shoulder cove lighting, exposed overhead ducts & copper pipes, continuous C-profile flush consoles, and rounded-profile upholstered seating (no freestanding boxy prims, no LEGO/voxel kit building).
- **Cycles-Baked Dreamcast Lighting (`2048×2048` Combined Bake):**
  - Opaque cabin geometry is baked in Cycles with OIDN denoising into a single packed lightmap/albedo atlas (`M_Dreamcast_CabinBaked`, 1 draw call) carrying real soft shadows, warm cove falloff, contact AO, and cyan reactor bounce—paired with calm matte Screaming Brain Studios textures and crisp unbaked emissive screens, lamps, and signage.
- **Hired Crew & Department Uniforms:**
  - Players can hire crew (using the **NPC Kit** project) wearing tailored department uniforms (Navy-Slate + Gold Command, Emerald Ops/Science, Cobalt Flight/Security, Off-White Medical, Charcoal + Crimson Engineering).
  - Interiors export explicit `crew_slots` in metadata JSON so hired crew staff Bridge consoles, Engineering, Lounge seats, and sleep in onboard Crew Cabins.

## 6. Current Build Roadmap

- **Phase 1 — Rich Sol Vertical Slice *(Complete)*:** Expanded Sol with 8 planets, 11 major moons (Galilean, Saturnian, Titania, Triton, Charon), 3 dwarf planets (Ceres, Pluto, Eris), 3 active Keplerian comets with volumetric anti-solar tails (Encke, Halley's Comet, Hale-Bopp), Jupiter's gossamer rings, and 6 mining zones (Main Belt, Saturn Ice/Core, Jupiter Gossamer/Core, Halley Wake).
- **Phase 2 — Bespoke Dreamcast Hero Ship Interior *(In Progress)*:** 3-deck molded-hull Cycles-baked interior (`gemini_saucer_3deck.glb`) with central Turbolift + open stairwells, working consoles, and `crew_slots` ready for NPC Kit crew.
- **Phase 3 — Cozy Station Hubs & Travel Posters *(Parallel Session)*:** Upgrade O'Neill station building generation to match the ring vista and populate docking halls, transit stops, and billboards with in-engine retro travel posters of the curated star systems.
- **Phase 4 — Curated 20–30 Star Network & Episodic Star Trek Missions:** Tighten `GalaxyNetwork` to ~20–30 richly generated systems (with moons, comets, belts, boosted Class-M worlds) and layer in ambient traffic, bridge hails, and episodic missions (distress beacons, comet/moon sensor sweeps, ring miner escorts, diplomatic runs).
