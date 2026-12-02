# Game Design Document: *2kSpace*

**Updated:** 2026-12-02  
**Branch:** `coalition-privateer`  
**Genre:** Open-Ended Space-Opera Flight & Career Sim (*Elite Dangerous* × *Wing Commander: Privateer* × *Star Trek* Coalition Service)  
**Aesthetic Target:** Alt-history 2001 Sega Dreamcast / 2003 PS2 *Freelancer* meets *Star Trek* (*TNG* / *DS9*) — *"that weird lost Dreamcast space opera that never existed"*, blending warm Coalition architecture, Hiroshi Nagai skies, and Shibuya transit UI  
**Tech Stack:** Godot 4.7 (GDScript, Forward+ renderer on Vulkan, Jolt Physics) exporting Windows x86_64 (tested under Steam Proton) and native Linux x86_64 builds  
**Primary Platforms:** Steam on PC — Windows, Linux and Steam Deck via Proton (reference: Steam Deck 1280×800 @ 60 fps; Mouse/Keyboard + Gamepad)  
**Target Build Size:** Compact self-contained Steam depot (embedded assets, offline-capable)

---

## 1. High Concept & Core Fantasy

*2kSpace* pairs the freedom of *Elite* / *Wing Commander: Privateer* spaceflight with the optimism and progression of a Starfleet-like **Coalition Service**:

1. **Who You Are:** A newly commissioned **Coalition Officer (Ensign)**. The Coalition is not a rigid military—its standing orders are open-ended. Your commission gives you wide latitude to patrol the frontier, take contracts, explore and catalog star systems, aid stations, and investigate anomalies.
2. **Core Loop:** Fly real-time 6DoF spaceflight across Sol and a curated 20–30 star subsector; run contracts (patrols, bounties, cargo, recon, distress calls), mine, scan systems, and earn **Coalition Rank** (Ensign → Lieutenant → Commander → Captain → Admiral) to requisition bigger ships and unlock higher-clearance missions.
3. **O'Neill Promenade (Shore Leave):** Docking at a major O'Neill cylinder hub lets you step out onto a cozy, walkable 3D promenade—a tactile replacement for *Elite*'s station menu where you visit actual storefronts (mission desk, outfitter, shipyard, trade terminal), ride the JET ORBITAL transit, play minigames (Mahjong), and soak in the Dreamcast atmosphere.
4. **Planetary Outposts (Vista + Menu):** Small planetary outposts use a crisp **landing-pad vista + station menu** (*Freelancer* / *Privateer* style): your ship sits on the pad beneath an alien skybox and terrain vista while you check contracts, trade, refuel, or hail local contacts—no full 3D planet walking or FPS combat.
5. **The Hook:** The pull of climbing Coalition ranks, earning bigger ships, exploring the subsector, and unraveling the overarching mystery of the **Unidentified Saucers**.

---

## 2. Architecture: Headless Core → Thin 3D Views

To keep the codebase clean and testable without god-script bloat:

- **Headless Core (`GameState` + pure data/sim modules):**
  - Owns all persistent career state and rules with **zero `Node3D` or UI dependencies**: Coalition rank & XP, credits, ship hull & loadout, fuel/cargo, subsector systems, markets, active contracts, saucer mystery flags, save/load, and active view mode (`FLIGHT`, `PROMENADE`, `OUTPOST_VISTA`).
  - Fully verifiable via fast `godot --headless` CLI tests.
- **Thin 3D Views (render & handle real-time input for the current mode):**
  1. **Flight View:** 6DoF ship (`hero_ship.gd`), `CockpitRig`, double-precision solar system, space combat, mining, survey probes, and saucer encounters.
  2. **Promenade View:** Walkable O'Neill cylinder hub, transit line, storefronts (opening UIs bound to `GameState`), and Mahjong parlor.
  3. **Outpost Vista View:** Ship parked on a compact planetary landing pad against a planet-tinted vista + `StationMenu` bound to `GameState`.

---

## 3. Explicit Scope Guardrails: What *2kSpace* IS NOT

To keep the project focused, fun, and finishable, the following are **explicitly cut / out of scope**:

- **NO Walkable Player Ship Interiors:** You fly from your cockpit (`CockpitRig`) and exterior chase view. Cutting inside-out deckplans frees every flyable ship to have a great PS2/Dreamcast silhouette and eliminates hallway tax between flying and docking.
- **NO 3D First-Person Ground Combat / Away-Mission Shooters:** No 3D FPS levels, corridor cover AI, or walkable planetary outpost dungeons. Frontier visits use planetary vistas + station menus and portrait hails.
- **NO In-Game Voxel / Block Ship Building:** Players buy and outfit curated Coalition and civilian hulls at shipyards.
- **NO 1,000-Star Empty Procedural Void:** Focus on Sol + a curated 20–30 star subsector with distinct UWP-lite world cards, tags, factions, and landmarks.
- **NO Seamless 1:1 Atmospheric Planetary Landings:** Planetary outpost visits use crisp descent cuts into compact pad-and-vista landing scenes.
- **NO Hardcore Newtonian Drift Physics:** Arcade-assisted Newtonian-Lite damping keeps dogfights and docking snappy on mouse/keyboard and gamepad.

---

## 4. Core Gameplay Pillars

### A. Spaceflight, Contracts, Exploration & Combat (*Elite / Privateer*)
- **Newtonian-Lite 6DoF Flight:** Dual mouse-aim and gamepad controls, Docking / Impulse / Supercruise gears, boost capacitor, `CockpitRig` with canopy reactivity and freelook.
- **Contracts & Exploration:** BBS / Coalition Dispatch contracts (bounties, patrols, courier/cargo, recon, distress beacons), discovery scans, survey probes, cartographics, fuel scooping, and ring/belt asteroid mining.
- **Factions & The Saucer Mystery:**
  1. **Terran Union / Coalition:** Your service; warm sand/amber hulls, O'Neill hubs, open-ended frontier charter.
  2. **Crimson Clades:** Swept-wing border raiders and mercenaries.
  3. **Erani Enclave:** High-tech couriers and research hubs; top payouts for survey data and anomalies.
  4. **Freeport Syndicate:** Outer-rim freighters, smugglers, and black-market outposts.
  5. **Unidentified Saucers (Central Conspiracy):** Silent, high-tech craft (`ufo_bell`, `ufo_manta`, `ufo_triangle`) probing the frontier—driving special Coalition investigation assignments as you gain rank.

### B. Coalition Rank & Ship Progression
- **Rank Ladder:** *Ensign → Lieutenant JG → Lieutenant → Lt. Commander → Commander → Captain → Rear Admiral → Admiral*.
- **Rank Unlocks:** Higher ranks unlock larger Coalition ship hulls, higher-clearance contracts, deeper saucer conspiracy leads, and increased command prestige.
- **Ship Outfitting & Shipyards:** Slot/priority module outfitting, tech-level gated shipyards, and distinct ship classes (runabouts, scouts, cutters, corvettes, cruisers).

### C. O'Neill Promenades (Shore Leave) & Outpost Vistas
- **Major O'Neill Hubs:** Walkable 3D streetfront promenade replacing static station menus—visit the Shipyard, Outfitter, Trade Exchange, Coalition Mission Desk, ride the JET ORBITAL rail, and play Mahjong.
- **Frontier Outposts:** Compact 3D planetary landing pad + alien skybox/vista with a *Privateer*-style outpost menu and portrait hails.

---

## 5. Build Roadmap (`coalition-privateer` Branch)

- **Milestone 1 — Prune & Headless Core *(Active)*:** Cut `Zone.SHIP`, `Zone.AWAY`, and walkable `OutpostKit` combat from `space_playground.gd`; wire `GameState` as the headless driver for mode (`FLIGHT`, `PROMENADE`, `OUTPOST_VISTA`) and Coalition Rank (Ensign → Admiral); verify with headless CLI tests.
- **Milestone 2 — Outpost Vista & Clean View Split:** Add the planetary landing-pad vista + outpost menu mode and split `space_playground.gd` into thin `FlightView` / `PromenadeView` / `OutpostVistaView` scenes under a lean `GameShell`.
- **Milestone 3 — Coalition Career & Saucer Arc:** Wire rank-gated ship requisitions, Coalition investigation contracts, and the multi-system Saucer Mystery progression across the curated subsector.
