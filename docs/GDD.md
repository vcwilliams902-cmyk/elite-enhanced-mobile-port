# Game Design Document: *2kSpace*

**Genre:** Arcade Space Trading, Combat & Diplomacy Sim  
**Aesthetic Target:** Hypothetical 2003 PS2 Remake of 1984 *Elite* meets broadcast *Star Trek*  
**Tech Stack:** Godot 4.7 (GDScript, Mobile renderer, Jolt Physics) exporting to HTML5/PWA and native Android/desktop builds  
**Primary Platforms:** Retroid Pocket 6 (1080p 16:9 / 640×448 internal render option, dual-stick + triggers) & Desktop Browsers (Mouse/Keyboard + Gamepad)  
**Target Cartridge Size:** Under 5 MB total (embedded assets, offline-capable)

## 1. High Concept & Core Fantasy

*2kSpace* captures the **"Starship Captain" fantasy**: charting routes through a real 50-light-year stellar neighborhood, trading cargo between spinning O'Neill cylinders and lush bio-dome colonies, talking or blasting your way past forehead-alien border patrols, and stepping off your ship onto compact, lived-in station concourses.

## 2. Explicit Scope Guardrails: What *2kSpace* IS NOT

To keep the project finishable as a focused, ultra-portable Godot cartridge—and to avoid the empty-content traps of modern space sims—the following features are **strictly out of scope**:

- **NO Seamless Atmospheric Planetary Landings:** There is no procedural terrain generation, atmospheric flight physics, or empty 1:1 rocky moons to drive across. Planetary visits use a 2-second orbital descent transition straight into a curated landing-pad concourse.
- **NO Hardcore Newtonian Drift Physics:** Ships do not drift endlessly at 3,000 m/s until you burn counter-thrust for ten minutes. Flight uses **Newtonian-Lite** arcade damping so dogfights and docking feel crisp on dual thumbsticks.
- **NO Per-Triangle Mesh Collisions or Complex Physics:** All ship/laser/station collisions use simple bounding spheres, oriented bounding boxes (OBBs), and 2D floor AABBs on foot.
- **NO Deep Dialogue Trees or Voice Acting:** Diplomacy uses short, punchy 2-line template-driven subspace hails with 3–4 D-pad/click choices and 128×128 modular portraits.
- **NO PBR Shaders, High-Poly Meshes, or External Asset Servers:** All ships sit at **400–500 triangles** with **128×128 textures** (Gouraud/vertex-lit), stored as assets inside the Godot project so the export is fully self-contained.

## 3. Core Gameplay Loop

1. **Chart & Jump:** Open the 3D rotatable hologram starmap (real stars within 50 LY of Sol), pick a destination within fuel range (7–12 LY), and initiate a witchspace jump.
2. **Encounter & Hail:** Drop out near an orbital habitat or planetary beacon. Respond to incoming subspace hails from border patrols, stranded freighters, or pirates—negotiate, bribe, intimidate, or engage in 6DoF dogfighting.
3. **Dock / Descend:** Align with the zero-G central axis of a spinning O'Neill cylinder / wheel station, or trigger a surface shuttle descent to a planetary colony.
4. **Disembark & Upgrade:** Walk around the compact settlement concourse (Changi-style Bio-Dome or Modular Box Outpost) to trade commodities, accept BBS diplomatic/escort contracts, and upgrade weapons, shields, or warp coils.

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

## 6. Weekend Build Milestones

- **Milestone 1 (Core Flight):** Godot 4.7 project exporting to Web (`wasm32`) + Linux/Android; starfield, quaternion 6DoF flight controller, and Retroid Pocket 6 gamepad mapping.
- **Milestone 2 (Space Loop):** 4 low-poly ships + 1 spinning O'Neill/Wheel station from Blockbench (or procedural hex-loft); laser combat, bounding-sphere hits, and central-axis docking.
- **Milestone 3 (Galaxy & Concourse):** Baked 50-LY `stars.bin` starmap, commodity market screen, template hail popup, and 1 walk-around Bio-Dome/Box concourse scene.
