# Station spec: one generator for every station and dome

Status: draft for review. Nothing here is built yet. Defaults are taken from the current code where it exists, and are marked as such.

## The idea

Every station, and every domed city on a world, is built by one generator from one data file: a `StationSpec` resource. A new
faction station is a new `.tres` file with different palette, lights and signs. The generator stays the same.

Current code this builds on:

- `scripts/interior_gen.gd` (`InteriorGen`): generic generator with `SurfaceKind.CYLINDER` and `SurfaceKind.DOME`.
- `scripts/station.gd` (`ONeillStation`): already exports `seed_value`, `palette`, `station_name`, `station_scale`.
- `scripts/promenade_hub_gen.gd` (`PromenadeHubGen`): pad and plaza layout, currently hardcoded constants. These move into the spec.
- `scripts/station_promenade.gd`: applies a `PaletteResource`.

## Fields

### 1. Identity

| Field | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `station_name` | String | "Pacifica Station" | Shown in HUD and on the terminal. |
| `seed` | int | 42 | Drives all randomness: lots, heights, sign picks. Same seed, same station. |
| `faction` | enum | `coalition` | Picks the default sign set and palette if not set below. |

### 2. Surface

| Field | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `surface_kind` | enum | `CYLINDER` | `CYLINDER` for O'Neill stations, `DOME` for worlds. |
| `radius_m` | float | 3560.0 | Real metres. The current in-game radius: `35.6` in the code times `station_scale` 100. The spec stores metres, and scale becomes 1 Godot unit per metre. |
| `z_min_m` | float | -13200.0 | Real metres. Axial start, `-132` times `station_scale`. |
| `z_max_m` | float | 12200.0 | Real metres. Axial end, `122` times `station_scale`. Length is 25,400 m. Unused for domes. |
| `station_scale` | float | 100.0 | Existing export. Kept as is. |
| `spin_rpm` | float | 0.5 | Existing `rpm`. Gives the artificial gravity. |

### 3. Layout

| Field | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `pad_count` | int | from `promenade_hub_gen.gd` | Landing pads on the floor, slightly raised. |
| `pad_dist_m` | float | 70.0 | `PAD_DIST`. |
| `pad_radius_m` | float | 15.0 | `PAD_R`. |
| `hero_pad_dist_m` | float | 80.0 | `HERO_PAD_DIST`. |
| `hero_pad_radius_m` | float | 26.0 | `HERO_PAD_R`. |
| `plaza_radius_m` | float | 38.0 | `PLAZA_R`. |
| `bridge_count` | int | 12 | `BRIDGE_COUNT`. |
| `deck_y_m` | float | 0.28 | `DECK_Y`. Height of pads above the floor. |
| `train_loop` | bool | true | A promenade train platform, with a rail line leaving spinward. Off the walker's path on the ground. See `station_rail_plan.md`. |
| `rail_end_m` | float | 444.0 | Where the line ends, in metres spinward of the hub. `END_S` in `station_rail.gd`. |
| `rail_curve_m` | float | 70.0 | Radius of the curve from the platform onto the avenue. `CURVE_R`. |
| `rail_clear_m` | float | 11.5 | Deck height the line climbs to. `CLEAR_H`. |
| `elevator_anchor` | bool | false | Domes only. Marks the space elevator base. |

### 4. Districts

Each Voronoi cell is given a district. A district holds plot-type weights for Netronaut's plot system.

| Field | Type | Notes |
| :--- | :--- | :--- |
| `districts` | Array of `District` | Each has a `name`, a `weight` (share of cells), and `plot_weights`. |
| `district.name` | String | `coalition_core`, `downtown`, `bazaar`, `edge`. |
| `district.plot_weights` | Dictionary | Plot type to weight, e.g. `{"tower": 0.2, "block": 0.5, "home": 0.3}`. |
| `district.max_floors` | int | Sets the height ceiling for the district. |
| `district.lot_seed_salt` | int | Lets two districts with the same plot weights look different. |

The Coalition core has the only real architectural detail. Other districts use boxes, awnings and signage.

### 5. Palette and lighting

| Field | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `palette` | `PaletteResource` | `palette_station_a.tres` | Existing export. Base colours. |
| `faction_tint` | Color | white | Multiplied over the palette. This is the main faction lever. |
| `light_color` | Color | warm white | Main light colour. |
| `light_energy` | float | 1.0 | Main light intensity. |
| `ambient_color` | Color | cool grey | Fill light. |
| `fog_color` | Color | dusk blue | Hides the far tier. |
| `fog_density` | float | 0.0 | Zero until the far tier is built. |
| `grime` | float | 0.2 | 0 is clean, 1 is worn. Drives the decal pass on lower levels and edges. |

Two stations with the same layout can differ only in these fields.

### 6. Signage

| Field | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `sign_set` | Resource | per faction | Templates with colours and layout. |
| `language_mix` | Dictionary | per district | Share of Russian, Chinese, Japanese and English in each district's bazaar signs. |
| `coalition_signs_localised` | bool | true | Coalition signs use the system locale for basic text (see Notes). |
| `sign_text_source` | enum | `generic` | `generic` uses real but simple words. `authored` is for named shops. |

Signs are baked into one atlas per locale at build time, not rendered live.

### 7. Look and LOD

| Field | Type | Default | Notes |
| :--- | :--- | :--- | :--- |
| `lod_near_m` | float | 60.0 | Full architecture inside this distance. |
| `lod_far_m` | float | 400.0 | Boxes and flat planes beyond this. |
| `collision_mode` | enum | `footprint` | Footprint rectangles and cylinders for every tier. Never the visual mesh. |

## Build order

1. Move the hardcoded layout values into a `StationSpec` resource, with no visual change. This is the cheapest first slice and proves the spec works.
2. Add `faction_tint`, `light_*`, `fog_*` and `grime`, so two factions can differ by spec alone.
3. Add districts and plot weights, once Netronaut's plot system is ported.
4. Add the sign atlas per locale, once the string table exists.
5. Add `DOME` with `elevator_anchor`, for the world city.

## Notes and open points

- **Coalition signage** uses the player's system language for basic words only (pad, exit, open, station). Everything else is generic.
- **Dome vs cylinder.** Domes use the same spec, with `surface_kind = DOME` and an elevator anchor. Their radius and gravity are separate from a station's.
- **Tests.** Each spec should build the same output twice from the same seed. That is the check that the spec is the only source of the layout.
- **Radius and length** match the game as it is now. In code they are `35.6` and `-132..122`, multiplied by `station_scale` 100, so the real size is radius 3,560 m and length 25,400 m. Step 1 keeps these exact values, stored in metres. The `35.6` is hardcoded twice in `station.gd` (`_ready` and `promenade_world_pose`), and the spec replaces both. The deck height `1.612` there is a near copy of `InteriorGen`'s `1.6095`, so step 1 should check for drift.
- **No visual change** in step 1: the same station, the same layout, only the numbers now come from the spec.
