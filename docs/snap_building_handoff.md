# Snap-Point Building System Handoff (2kSpace)

**Baseline Checkpoint:** Commit `34c6a87` on branch `solar-system-base` (curved 8-deck TNG procedural ship interior, restored smooth GLB Promenade with live sliding doors, and 5-deck interior backup preserved via `force_5deck`).

**Current Status:** Standardized modular metrics (`KIT_METRICS` and 20 `KIT_PIECES`) are defined in `tools/ship_interior_kit_v2.py`. The existing ship interior and exterior parts look good overall — the next art step before writing the Godot runtime placement tools is **cleaning up the ship parts in Blender** and exporting clean standalone `.glb` pieces alongside planning a **Contemporary Parts Pack** on the exact same socket system.

---

## 1. Creative Direction: Why Snap-Point Over Block Grid

* **Problem with `BlockGrid`:** Cube/voxel grids force rooms, angled bulkheads, ribs, and props into chunky stepped blocks.
* **Solution — Valheim-Style 16-Direction (`22.5°`) Socket Kit:** Every piece is a smooth, chamfered Blender `.glb` mesh with explicit snap sockets and `16` rotational increments (`22.5°`), allowing slight structural overlap tucked cleanly behind vertical corner ribs with zero jagged stairs or blockiness.
* **One Shared System Across Four Uses:**
  1. **Procedural & Custom Ship Interiors:** Spacious TNG-style decks curving smoothly inside hull slices.
  2. **Pacifica Station Promenade & O'Neill Habitats:** Bringing Promenade shop rings, galleries, cafés, and coastal city terraces onto the same piece/socket standard.
  3. **Player Base / Outpost / Cabin Building:** Mixing **Sci-Fi** hardware and **Contemporary** architecture/furnishings seamlessly.
  4. **User-Imported Custom `.glb` Models ("Captain's Trinket Shelf"):** Because everything is real-world `.glb` geometry rather than voxels, Godot can load arbitrary user models at runtime via `GLTFDocument` onto shelf, desk, or floor sockets without losing the smooth Next-Gen sci-fi look.
* **Ship Destruction Note (Separate Follow-Up):** Moving interiors off `BlockGrid` does not drop ship battle damage — exterior destruction is planned separately as layered "Mario Sunshine" damage-mask erasing (`Shields -> Intact Aztec Hull -> Scorched Hull -> Erased Breach -> Internal Deck/Rib Skeleton`).

---

## 2. Standardized Modular Metrics & Technical Contract

Defined in `tools/ship_interior_kit_v2.py`:

* **Coordinate Frame:** Blender `+X` starboard, `+Y` fore, `+Z` up; glTF export (`export_yup=True`) maps Blender `(bx, by, bz)` -> Godot `(bx, bz, -by)`. Piece pivot origin sits on floor centerline `(0, 0, 0)`.
* **Bay Width (`KIT_METRICS`):** `module_w_m = 2.0 m` primary bay width, `half_w_m = 1.0 m` half-module.
* **Storey / Deck Height:** `deck_height_m = 3.75 m` floor-to-floor (`slab_h_m = 0.18 m`, clear floor-to-ceiling `wall_h_m = 3.57 m`).
  * *Height Reconciliation Note:* Promenade upper gallery currently sits at `4.2 m` (`UP = Z0 + 4.2` in `tools/build_promenade_interior_v2_blender.py`) and Nagai city blocks use `STOREY_M = 3.5 m` (`scripts/nagai_city.gd`). When unifying Promenade and Contemporary kits onto the snap system, decide whether to standardize every kit on `3.75 m` or ship dedicated `0.45 m` / `0.25 m` trim and mezzanine spacer strips.
* **Rotational Snap:** `snap_directions = 16` (`snap_step_deg = 22.5°`) with `rib_overlap_m = 0.14 m` so angled walls tuck behind vertical ribs (`rib_std`, `rib_corner_16dir`) cleanly without corner gaps or z-fighting.
* **Player Clearances (`scenes/Player.tscn`):** `CapsuleShape3D` `radius = 0.28 m`, `height = 1.65 m`, eye `Head.y = 1.52 m`. Minimum clearances: doorways `>= 1.60 m x 2.48 m` (`wall_door_tng_2m`), airlocks `2.20 m x 2.65 m` (`wall_airlock_3m`), corridors `>= 2.50 m`.
* **Glass & Material Rules:**
  * `TNG_Glass` = exterior viewport glass **only** (converted into live space portals by `scripts/ship_windows.gd`).
  * `TNG_Partition_Glass` / `DoorGlass` = interior partitions, showers, storefronts, and sliding doors (**never** portalized).
  * Keep baked cobalt-tinted vertex AO (`Color` attribute) and the shared atlas / tiled `PS2MaterialLib` shader pipeline for lightweight performance on desktop, Steam Proton, and handheld devices.
* **Recommended Blender Socket & Collider Naming Convention:** Author Blender `Empty` children directly on each standalone piece before `.glb` export:
  * Structural / edge / stack sockets: `SNAP_left`, `SNAP_right`, `SNAP_top`, `SNAP_bottom`, `SNAP_center`, `SNAP_corner`.
  * Door / opening sockets: `SNAP_door` (spawns live `TNGSlidingDoor` at runtime).
  * Surface / trinket sockets: `SNAP_surface_*` (mounted on shelves, desks, counters, bar tops, and tables for props and user-imported `.glb` trinkets).
  * Collision children: `COL_<piece>-colonly` (lightweight boxes/ramps; never protrude door jamb colliders inward into the doorway opening).

---

## 3. Current Ship Parts Inventory & Blender Cleanup Checklist

Overall impression: **the current ship parts look good and are structurally solid** — they primarily need a cleanup pass in Blender to refine topology/UVs and split out individual snap-ready assets.

### Existing Assets & Scripts
* **Ship Interior v2 Kit (`tools/ship_interior_kit_v2.py` — 20 `KIT_PIECES`):**
  * **Walls (8):** `wall_pad_2m`, `wall_screen_2m`, `wall_panel_2m`, `wall_locker_2m`, `wall_pipes_2m`, `wall_window_2m`, `wall_door_tng_2m`, `wall_airlock_3m`.
  * **Framing & Circulation (4):** `rib_std`, `rib_corner_16dir`, `stair_uturn_375`, `railing_2m`.
  * **Room Units & Furniture (8):** `head_unit`, `shower_unit`, `lab_bench`, `bunk_unit`, `captain_desk`, `biobed`, `bar_unit`, `galley_wall`.
  * **Interior Pipeline & Backups:** `assets/models/interiors/gemini_corvette_14deck.glb`, `tools/build_procedural_interior_blender.py`, `tools/generate_ship_blueprint.py`, `tools/gen_ship_interior_textures.py`, and 5-deck backup `assets/models/ship_interior_tng.blend` / `.glb`.
* **Interactive Doors (`scripts/ship_sliding_door.gd`):** Reusable `TNGSlidingDoor` twin-leaf pocket doors (`"standard"`, `"airlock"`, `"head"`, `"glass"`). Keep doors as live runtime nodes attached to `SNAP_door` rather than static baked geometry.
* **Promenade & Props:** `assets/models/promenade_interior.glb`, `assets/models/promenade_kit.blend`, `tools/build_promenade_interior_v2_blender.py`, `scripts/promenade_kit.gd`, `assets/models/space_konbini.glb`, and `assets/models/props/prop_*.glb` (café chair/table/set, lounge chair, stool, shop shelf, palm/planter/potted plant/vines, pendant light, departures board).
* **Exterior Modular Ship Parts (for reference if also touching up in Blender):** `assets/models/ships/modular/*.glb` (27 hulls, 4 drives, 3 mission cores, 5 surface pods; generated by `tools/build_modular_ship_parts_blender.py` and `tools/build_hero_v3_fleet_and_pods_blender.py`, documented in `docs/ship_design_bible.md`).

### Blender Cleanup Checklist
1. Split/export standalone piece `.blend` / `.glb` files with floor-center `(0, 0, 0)` pivots and applied transforms (`Scale = 1, 1, 1`).
2. Polish bevels/chamfers, smoothing angles, and UV alignment; fix any minor seam pinches or coplanar overlapping faces.
3. Verify clean `-colonly` collision primitives (flush outer wall bounds, recessed/clear doorway jambs, smooth sloped stair ramps).
4. Place `SNAP_*` Empties at exact `KIT_METRICS` offsets (`±1.0 m`, `z = 3.75 m`, etc.) plus `SNAP_surface_*` Empties on furniture tops and shelves.
5. Run `blender-asset-qa/scripts/qa_check.py --profile game` on every cleaned `.blend` / `.glb` (target: `0` errors, `0` z-fighting, `0` non-manifold edges, `0` flipped normals).

---

## 4. Planned Addition: Contemporary Parts Pack

Build a **Contemporary Architectural & Interior Parts Pack** adhering to the **exact same `2.0 m` / `1.0 m` bay width, `3.75 m` height, and `22.5°` (16-direction) snap sockets** as the sci-fi ship kit so players and designers can mix contemporary and sci-fi pieces freely across O'Neill cylinder towns, Promenades, apartments, cafés, konbini storefronts, and personalized Captain quarters.

* **Visual Fit:** Matches the existing Hiroshi Nagai / Sega NAOMI coastal-modern palette (`scripts/nagai_city.gd`: warm white, sandstone, terracotta/ochre, brushed concrete, muted gold-cream, dark slate trim, walnut wood, clear teal glass) and `PS2MaterialLib` vertex-AO shading.
* **Proposed Contemporary Part Families:**
  * **Walls & Openings (`2.0 m` / `1.0 m` / `1.2 m` half-walls):** Smooth plaster/stucco walls, board-formed concrete walls, warm wood-slat accent walls, brick/ceramic tile walls, full-height aluminum-framed glass curtain walls and corner glazing, sliding glass patio/storefront doors (reusing `TNGSlidingDoor` `"glass"` or a contemporary single/twin slider), storefront awnings and fascia/signage headers (extending `space_konbini.glb` and Promenade shopfronts).
  * **Floors, Terraces & Roofs (`2.0 m x 2.0 m`, `2.0 m x 1.0 m`, `22.5°` wedge fills):** Hardwood/parquet flooring, terrazzo and travertine plaza tiles, exterior cedar deck / boardwalk planks, concrete patio/sidewalk slabs, pool coping and raised planter curbs, modern flat overhang roofs with soffits, sloped/shed roofs, and framed glass skylights.
  * **Structure & Circulation:** Slim matte-slate steel posts and warm timber columns (`16-dir` corner friendly), glass balustrades and slim metal handrails, open-riser timber/steel staircases (`3.75 m` rise matching `stair_uturn_375`, plus straight and L-turn variants), exterior terrace steps, overhead pergolas and louver sun-shades.
  * **Contemporary Furniture & Decor (with `SNAP_surface_*` trinket sockets):** Modular bookshelves and display cases (the **Captain's Trinket Shelf**), modern sofas/lounge chairs/coffee tables, kitchen island and counter units, dining and café sets (building on `assets/models/props/prop_cafe_*`), beds/nightstands/rugs, studio desks, potted palms and planters, pendant and floor lamps.

---

## 5. Future Godot Snap-Builder Implementation Plan (Post-Cleanup)

1. **Standalone Piece Export Pipeline:** Add a dedicated Blender exporter (`tools/export_snap_kit_glb.py` or a new mode in `tools/ship_interior_kit_v2.py`) that outputs individual cleaned pieces into `assets/models/snap_kit/{scifi,contemporary,promenade}/` and generates `data/snap_kit_catalog.json` (piece ID, pack, bounds, sockets, door/interactable metadata).
2. **Godot Runtime Snap Engine (`scripts/snap_builder/`):**
   * `SnapKitCatalog`: Loads piece metadata, preloads `.glb` meshes, and registers `SNAP_*` `Node3D` socket markers automatically.
   * `SnapPlacementController`: `16`-direction (`22.5°`) rotation stepping, closest socket-to-socket ghost snapping, socket-cycle input (switch which ghost socket attaches), hold-modifier free-place mode for fine props/clutter, and surface-normal alignment for wall decor.
   * `SnapStructure`: Root container spawning static pieces + live interactables (`TNGSlidingDoor`, bridge consoles, lights) and serializing builds to compact JSON (`piece_id` / `custom_glb`, `pos`, `yaw_step_16` or exact rotation, `scale`, `tint_override`).
3. **Runtime Custom Model Importer ("Captain's Trinket Shelf"):**
   * Scan `user://custom_props/*.glb`, import via Godot `GLTFDocument`, auto-center X/Z and zero bottom Y, optionally add a simple bounding-box collider, and expose imported props in a "Custom Imports" builder tab.
4. **Promenade Migration & Batching Optimization:**
   * Express Promenade shopfronts, galleries, and café terraces using shared Sci-Fi + Contemporary snap pieces so Pacifica Station and player bases share one unified architecture.
   * Batch static placed geometry per material (`MeshInstance3D` merge or `MultiMeshInstance3D`) when finalizing a build — leaving `TNGSlidingDoor` and interactive stations live — to preserve mobile/handheld frame rates.
5. **Legacy UX Reference:** `scenes/BlockBuilder.tscn` and `scripts/blocks/` (`block_builder_scene.gd`, `design_library.gd`) remain useful references for builder UI/UX and save/load flow while keeping the new snap engine cleanly decoupled from `BlockGrid`.

---

## 6. Environment & Verification Quick Reference

* **Blender 5.3 CLI:** `/usr/bin/blender`
* **Passing Godot Headless Checks (verified on commit `34c6a87`, 0 failures):**
  * `godot --headless --path . --fixed-fps 60 --script res://tests/hero_blocks_test.gd`
  * `godot --headless --path . --fixed-fps 60 --script res://tests/launch_dock_loop_test.gd`
