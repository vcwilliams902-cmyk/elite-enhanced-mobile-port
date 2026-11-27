# Game Design Document: *2kSpace*

**Genre:** Arcade Space Trading, Combat, Mining & Modular Block-Building Sim  
**Aesthetic Target:** Hypothetical 2003 PS2 / Dreamcast Remake of 1984 *Elite* meets broadcast *Star Trek* (*TNG*) and tactile *Blockland* / *Avorion* / *Space Engineers* construction  
**Tech Stack:** Godot 4.7 (GDScript, Mobile renderer, Jolt Physics) exporting to HTML5/PWA and native Android/desktop builds  
**Primary Platforms:** Retroid Pocket 6 (1080p 16:9 / 640×448 internal render option, dual-stick + triggers) & Desktop Browsers (Mouse/Keyboard + Gamepad)  
**Target Cartridge Size:** Under 5 MB total (embedded assets, offline-capable)

## 1. High Concept & Core Fantasy

*2kSpace* captures the **"Starship Captain & Orbital Builder" fantasy**: flying a true-scale Sol system (and an expandable real-star neighborhood), diving into gas giant rings to mine materials and dogfight in asteroid combat zones, stepping off your ship onto lived-in O'Neill cylinder concourses, and snapping mined materials into usable stations, outposts, and ships using a simple, multi-scale **LEGO-bit block system**.

## 2. Explicit Scope Guardrails: What *2kSpace* IS NOT

To keep the project finishable as a focused, ultra-portable Godot cartridge—and to stand apart from both empty modern space sims and over-engineered sandbox spreadsheets—the following features are **strictly out of scope**:

- **NO Engineering Spreadsheets or Conveyor Plumbing:** Building is *"snap LEGO bits together to make something you can use"* (*Blockland* feel with *Avorion* / *Space Engineers* silhouettes), **not** pipe routing, hydrogen networks, power-grid wiring, or center-of-thrust torque math. Functional bits (thrusters, turrets, docking pads, rotors) simply work when snapped onto a grid.
- **NO Seamless Atmospheric Planetary Landings:** There is no procedural terrain generation, atmospheric flight physics, or empty 1:1 rocky moons to drive across. Planetary visits use a 2-second orbital descent transition straight into a curated landing-pad concourse.
- **NO Hardcore Newtonian Drift Physics:** Ships do not drift endlessly at 3,000 m/s until you burn counter-thrust for ten minutes. Flight uses **Newtonian-Lite** arcade damping so dogfights and docking feel crisp on dual thumbsticks.
- **NO Per-Triangle Mesh Collisions or Complex Physics:** All ship/laser/station/block collisions use simple bounding spheres, box colliders, and 2D floor AABBs on foot.
- **NO Deep Dialogue Trees or Voice Acting:** Diplomacy uses short, punchy 2-line template-driven subspace hails with 3–4 D-pad/click choices and 128×128 modular portraits.
- **NO PBR Shaders, High-Poly Meshes, or External Asset Servers:** All ships and procedural block shapes use lightweight low-poly geometry with **128×128 procedural/embedded textures** (PS2/Nagai shader), stored as assets inside the Godot project so the export is fully self-contained.

## 3. Core Gameplay Loop

1. **Cruise & Dive (Sol-First, Galaxy-Ready):** Supercruise across Sol (Earth/Pacifica Station, Mars, Jupiter, Saturn's Rings) or jump through the gate network to neighboring real star systems.
2. **Mine & Fight in Zones:** Drop into **Asteroid Zones** and **Combat Zones**—especially inside the rings of gas giants like Saturn—to shoot mineral asteroids with phasers for `Alloy`, `Silicate`, and `Core Crystal` while fending off hostile UFOs and faction patrols among the rocks.
3. **Snap & Build (LEGO-Bit Grids):** Spend mined materials to snap together usable orbital outposts, spinning O'Neill station modules, or custom ship interiors/exteriors using a single multi-scale block kit (`0.5 m` interior, `2.5 m` ship, `25 m` station) with **grid-in-grid** moving sub-grids.
4. **Dock, Trade & Disembark:** Land on Pacifica Station—or your own player-built docking pads—walk around lived-in TNG/O'Neill interiors, trade commodities, and expand your fleet and orbital foothold.

## 4. Technical & Visual Specifications

| Pillar | Specification | Implementation Notes |
| :--- | :--- | :--- |
| **Renderer** | 640×448 (4:3) or 854×480 (16:9) internal buffer upscaled cleanly | Godot Mobile renderer; toggleable subtle PS2 scanline/dither pass; nearest-neighbor or crisp bilinear filtering via viewport stretch (`canvas_items`, `expand`) |
| **Ship Assets** | 400–500 tris per hull; 128×128 PNG textures (shared 512×512 atlas) | Modeled in Blockbench (or procedural hex-loft in `hero_ship_builder.gd`), imported into the Godot project |
| **Station Assets** | O'Neill Cylinders, Von Braun Rings, Stanford Toruses | Outer habitat ring rotates (`spin_angle += speed * dt`); central docking hub remains stationary (`0.0` roll) for frustration-free entry |
| **Audio** | Retro synth SFX + tracker/MOD space-docking theme | Godot audio bus, embedded in the project with zero external streaming |
| **Physics** | Simple bounding spheres, OBBs, and 2D floor AABBs | Jolt Physics engine (`3d/physics_engine`); no per-triangle mesh collision |

## 5. Mechanics to Implement

### A. Flight & Combat ("Freelancer Meets Elite Dangerous")

- **Newtonian-Lite 6DoF Controller:**
  - Forward/reverse thrust plus vertical and lateral thruster impulses (`vel += accel * dt`), multiplied by subtle Flight Assist velocity damping (`vel *= 0.985` per fixed tick) so ships slide naturally into turns without losing control.
- **Dual Input Profiles:**
  - **Retroid Pocket 6 / Gamepad Mode:** Left Stick = Pitch & Roll (or Pitch & Yaw toggle); Right Stick = Yaw & Vertical Thrust; L2/R2 = Analog Reverse/Forward Throttle; L1/R1 = Lateral Strafe (or Stepped Throttle); Face Buttons = Primary Laser, Missile Lock/Fire, Target Ahead, Hail (D-Pad Up).
  - **Desktop Mouse Mode (*Freelancer*-style):** Virtual flight cursor steers pitch/yaw smoothly with auto-bank; A/D rolls; W/S adjusts throttle; mouse aim slightly leads gimballed pulse lasers.
- **Combat Systems:**
  - Directional or single-pool recharging **Energy Shields** + **Hull Integrity**.
  - **Pulse & Beam Lasers** (heat/energy capacitor gauge) + lock-on **Concussion Missiles** (limited ammo).
  - **Scoopable Cargo Pods:** Destroyed pirates drop floating canisters you can tractor/fly into if you have a Fuel Scoop equipped.

### B. Galaxy & Deterministic World Generation

- **Real 50-Light-Year Star Catalog (`stars.bin`):**
  - Pre-baked offline from the HYG catalog (~1,200 real stars around Sol: Alpha Centauri, Sirius, Tau Ceti, Epsilon Eridani, Wolf 359, 40 Eridani, Vega, Altair) stored as compact `(x, y, z, spectral_class, name)` structs (~40 KB).
- **Seeded "Star Trek Arcade" System Generator:**
  - Using each star's catalog ID as a deterministic seed, generate:
    - **Class-M Habitability Boost:** Artificially high chance of habitable worlds and orbital colonies around F, G, and K stars.
    - **Economy & Tech Level (1–15):** Agricultural, Industrial, High-Tech, Mining, or Black-Market Anarchy.
    - **Station Archetype:** Assigns an O'Neill Cylinder (Core/High-Tech), Von Braun Wheel (Research/Frontier), or Stanford Torus (Mining/Industrial), plus optional Surface Base access.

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

### F. Multi-Scale "LEGO-Bit" Block Kit & Grid-in-Grid Building

- **Blockland UX × Space Engineers / Avorion Silhouettes:**
  - Every buildable object is a `BlockGrid` made of snapped, sized geometric shapes (`cube`, `plate`, `slope`, `corner`, `inv_corner`, `truss`, `cylinder`) textured with `PS2MaterialLib` swatches (Starfleet hull, Crimson armor, TNG beige bulkheads, deck carpet, bridge rail wood, LCARS panels, viewport glass, hazard stripes).
  - Placement uses a translucent face-snapped ghost brick with 90° yaw/tilt rotation, paint swatches, X-axis symmetry mirroring, and compact JSON blueprint serialization.
- **Per-Grid Scale Tiers (`cell_m`):**
  - Instead of separate asset sets, every `BlockGrid` uses the **exact same LEGO shapes scaled by `cell_m`** with proportional UVs:
    - **`0.5 m` Interior Grid:** Walkable Star Trek TNG ship interiors (1.0 m consoles, 0.25 m half-plates, 3.5–4.0 m decks, shuttles) where a `1.75 m` player can walk around comfortably.
    - **`2.5 m` Ship Grid:** Large-ship hull armor, thrusters, and exterior modules.
    - **`25.0 m` Station Grid:** Buildable O'Neill Cylinders, Von Braun rings, and orbital outposts at megastructure scale.
- **Grid-in-Grid Moving Sub-Grids:**
  - Snapping a **Rotor Spinner** block attaches a rotating child `BlockGrid` (with its own optional `cell_m`) that accepts bricks live—enabling spinning O'Neill habitat drums, rotating radar towers, and nested walkable interiors inside moving ships and stations.

## 6. Current Build Roadmap (Sol-First Vertical Slice)

- **Phase 1 — Multi-Scale Block Kit & Builder (`BlockKit`, `BlockGrid`, `BlockBuilder.tscn`):** Sub-meter (`0.5 m`) to station-scale (`25 m`) LEGO-bit shapes, PS2/Nagai & TNG material swatches, Blockland ghost-brick placement, walk-scale testing (`1.75 m`), spinning Rotor sub-grids, and JSON blueprint save/load. *(Implemented in sandbox.)*
- **Phase 2 — Sol Asteroid & Combat Zones:** Navigable Saturn's Rings & Sol Belt zones in `SolarSystem` / `SystemMap`, `MultiMesh` 3D asteroid fields in `Vec3D` coordinates, and multi-ship Ring Combat Zones in `CombatManager`.
- **Phase 3 — Phaser Mining & Sol Materials:** Mineable asteroids dropping `Alloy`, `Silicate`, and `Core Crystal` into `GameState` / `SaveGame`, wired directly into building orbital outposts and custom grids in Sol.
- **Phase 4 — Galaxy Expansion & Voxel Ship/Station Integration:** Roll ringed gas giants, asteroid/combat zones, and buildable frontier outposts out across the connected star network, and progressively port ship interiors/exteriors and custom stations onto the multi-scale `BlockGrid` system.
