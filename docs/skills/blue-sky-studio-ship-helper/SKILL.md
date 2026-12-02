---
name: blue-sky-studio-ship-helper
description: House method for building and polishing low-poly spaceships in Blender with Python so they match the approved 2kSpace hero ship (PS2 / Dreamcast / Freelancer-era finish). Use when creating a new ship hull, polishing a ship that "looks rough" next to the hero, adding surface detail, or reviewing ship models before export. Covers the hero's anatomy in numbers, the reusable detail kit, placement rules, budgets, the review loop and the mistakes already made once.
license: MIT
metadata:
  author: 2kSpace
  version: "1.0.0"
---

# Blue-Sky-Studio Ship Helper

The target is **"a PS2 / Dreamcast space sim with modern sensibilities"**: clean low-poly silhouettes, detail painted
and kit-bashed on, not sculpted. One ship is approved as the bar: the **Hero v3 Gemini corvette**
(`hull_wedge`, now built as **Hero_Ship_v4** by `tools/build_hero_ship_v4_blender.py`: v3 with the wingtip-cap z-fight fixed; v3's builder is kept for reference). Every other ship should look like it came off the same
production line.

**The core lesson (learned the hard way):** a ship can have the right silhouette and still look rough. The hero
doesn't look finished because of its shape. It looks finished because of **many small dark and glowing pieces spread
over a busy-but-organised ceramic surface**. When a ship looks rough, add hero kit details. Don't simplify the
texture or "clean it up".

## When to use
- A new hull is being authored, in any family.
- The user says a ship "looks rough", "unfinished", "plain" or "not like the hero".
- Before exporting any ship GLB (run the QA gate and the side-by-side review below).

## Files in this skill
- `scripts/ship_primitives.py`: the hero's own primitive helpers (`add_box`, `add_cyl`, `add_loft`, `finish_obj`,
  `make_solid_mat`, `make_ceramic_mat`, `smooth_aerofoil_ring`). Use them, not new ones.
- `scripts/ship_polish.py`: the finish pass plus the **hero detail kit** (`kit_*` functions, `add_nozzle`).
- `scripts/hero_v3_aztec*.png`: the approved hull texture set (albedo, roughness, normal).
- `references/hero_anatomy.md`: every hero part with its size and position, to copy proportions from.
- `references/review_checklist.md`: the pass/fail list to run before calling a ship done.
- `references/polish_falcon_vs_hero.png`, `references/polish_fleet_overview.png`: what "done" looks like.

In the 2kSpace repo the canonical copies live in `tools/` (`ship_polish.py`, `build_hero_ship_v4_blender.py`); the
fleet builders are `tools/build_fleet_{coalition,seabirds,raptors}_blender.py`.

## Coordinate frame and setup
- Build in Blender with **+Y = nose, +Z = dorsal (up), +X = starboard**. Units are metres.
- The export bakes the Godot berth frame: `rot_z(180) @ rot_x(+90)` then `+4.2` on Z (see `export_upright`). Never
  rotate objects by hand; transform mesh data.
- Material slots are by **role**, always in this order and with these exact names (Godot recolours by name):
  `PRI=HS_Aztec_Primary, SEC=HS_Aztec_Secondary, ACC=HS_Aztec_Accent, GRAPH=HS_Dark_Metal, GUN=HS_Titanium_Frame,
  GLASS=HS_Canopy_Glass, CYAN=HS_Alcubierre_Cyan, BUSS=HS_Bussard_Red, AMBER=HS_Accent_Amber,
  NAV=HS_Headlight_White, WIN=HS_Window_Warm`. Pass the kit a dict `M` mapping role name -> slot index.
- At the top of every builder:
  ```python
  import ship_primitives as v3        # in 2kSpace: import build_hero_ship_v4_blender as v3 (same helpers as v3)
  import ship_polish
  ship_polish.install(v3)             # swaps in chamfer finish, dark-metal texture, emission caps, add_nozzle
  ```
- Run builders headless (`blender -b --factory-startup --python build_x.py`). Builders call
  `read_factory_settings`, which wipes a live session. When reviewing live through MCP, append the saved `.blend`
  into a review scene instead of running the builder in the user's open file.

## Step 1: Proportions (silhouette first)
- Coalition and combat ships: **3-4x wider than tall**. Corvette is about 22 m wide x 26 m long x 5.4 m tall. No tall "submarine loaf".
- Cargo (Sea-Birds) may be stout and boxy: chin cab, long spine, clamped containers, roll-cages.
- **Stepped volumes, never one loaf:** raised spine or bridge -> mid wing deck -> notched outer cheek -> clipped dark wingtip.
- Smooth parts (fuselage lofts, domes, rings, nacelles): 24-48 segments, auto-smooth 40-48 degrees.
  Hard parts (wing cheeks, caps, doors, cages): auto-smooth 26-28 degrees.
- Wing roots must sit **inside** the body loft; ring-hub junctions at x = +/-11.6, y = -4.2 (drives snap there).

## Step 2: Surface. Keep the hero texture.
- Ceramic hull uses `hero_v3_aztec*.png` with box UVs at **0.075 scale** (`finish_obj` does this). That gives an
  8x12 plate grid with sparse taupe sub-panels. It reads "busy but organised", which is the PS2 look.
- **Do not replace it with large calm plates.** That was tried and made ships look like plain plastic next to
  the hero. (`ship_polish` keeps a calm-plate option behind `SHIP_POLISH_CALM_HULL=1`. It is off on purpose.)
- Dark metal (`HS_Dark_Metal`, `HS_Titanium_Frame`) gets the graphite plate + louvre texture from `ship_polish`.
  That's free detail on humps, shrouds and caps.
- Emissives are capped (`HS_Alcubierre_Cyan` 2.2, `HS_Drive_Glow` 2.6, `HS_Headlight_White` 2.4). Bussard red stays at
  1.35-1.45 so it never blows out to white.

## Step 3: Value distribution: the 65 / 30 / 5 rule, spread out
About 65% warm pearl ceramic, 30% matte graphite, 5% glow. The key word is **spread**. On a rough ship all the dark
sits in one or two blobs (nose cap, one radiator box). On the hero, dark and glow appear in 10+ places, each
1-3 m in size, across the nose, body, both wings and the tail. Before adding geometry, look at a top view and ask:
"Is there a 6 m x 6 m patch of plain ceramic anywhere?" If yes, it needs a kit piece.

## Step 4: The hero detail kit (`ship_polish.kit_*`)
Each function puts the part **slightly proud of the surface point you give it**. You supply the surface height.
Sizes in brackets are the hero's own.

| Kit piece | Call | Where it goes | Per ship |
|---|---|---|---|
| Wraparound canopy | `kit_canopy(bm, M, y0, y1, z0, z1, w0, w1, h0, h1)` | forward slope of the body or nose; z0/z1 = hull top minus ~0.2 m so the base is buried | 1 |
| Terraced bridge dome | `kit_terraced_dome(bm, M, c, r)` | body crown (hero r = 3.15) | 0-1 |
| Louvered radiator hump | `kit_louvered_hump(bm, M, y0, y1, z_base, half_w, height)` | aft spine, behind the canopy; at least 2 m long (fins every ~0.8 m) | 1 |
| Hardpoint door | `kit_hardpoint_door(bm, M, c, w, l, tilt)` | flat inner wing deck, spine plates [1.75 x 2.55] | 2-4 |
| Vent slits x3 | `kit_vent_slits(bm, M, c, n, step, along_x, length)` | aft inner wing deck, thruster banks | 2 |
| Cyan RCS ring | `kit_rcs_ring(bm, M, c, r)` | wing notch / outer deck, thruster bank top [r 0.58] | 2 |
| Cyan warp plate | `kit_warp_plate(bm, M, c, w, l, tilt)` | aft outer wing deck, pylons [1.65 x 1.45] | 2 |
| White headlight | `kit_headlight(bm, M, c, sx, w)` | wing leading-edge notch, chin bumper | 2 |
| Warm window row | `kit_window_row(bm, M, sx, [(x, y, z, lean), ...])` | body cheeks above the wing root; 4-6 windows | 2 rows |
| Dark wingtip cap | `kit_tip_cap(bm, M, sx, x0, x1, ...)` | last ~1.2 m of each wing | 2 |
| Recessed engine | `add_nozzle(bm, c, r, length, segs, GRAPH, GUN, CYAN, GLASS)` | aft; front face buried 0.2 m in the hull | 1-3 |
| Pinstripe | `add_box(..., Vector((0.28-0.30, length, 0.12-0.20)), ACC)` | spine centreline, wing chord, chines | 2-4 |

Placement rules:
- **Derive positions from the ship's own parameters** (`body_rx`, `body_h`, `y_aft`, `y_neck0`...), never from
  absolute numbers copied from another ship. Then one function polishes a whole family (all 8 raptors share one).
- To find surface height on a `smooth_aerofoil_ring` loft, invert the curve (see `_side_x` in the raptor builder):
  `sa = ((z - z_chine) / (z_top - z_chine)) ** (1/0.78); x = rx * sqrt(1 - sa^2)`. Interpolate station values
  linearly between loft stations.
- On lofted wings, interpolate the top-surface height between the root ring and the next ring at your x. Never use one
  z for parts at different x, because thin wings slope.
- Keep kit pieces about 0.3 m clear of each other and of stripes, lance housings and pylons.

## Step 5: Finish pass (automatic via `install`)
- One-segment **chamfer, 0.07 m**, on edges sharper than 50 degrees, **only between faces larger than
  `CHAMFER_MIN_FACE`** (0.6 m^2 by default; cargo builders raise it to 8.0 so dozens of crates stay cheap).
- Weighted normals (face area), sharp edges kept above 48 degrees. Chamfers catch light the way the reference models do.
- `dissolve_degenerate` runs after the chamfer. Collapsed chamfer edges otherwise fail QA.

## Step 6: Budget
- Hull: **1,000-4,200 tris**. Capital ships (cruiser/battleship) may reach about 5,000. Drives: 5,500-12,600.
  Complete ship: 10,000-16,000.
- The expensive mistake is chamfering small cylinder caps: 4 lances took a hull from 1,300 to 4,000 tris. Use 10
  segments for small cylinders (lances, rings, muzzles) and let `CHAMFER_MIN_FACE` skip their caps.
- Print the tri count per hull after every build and compare it with the previous build.

## Step 7: Review loop (do not skip)
1. **Numbers:** QA gate on every `.blend`:
   `blender -b hull_x.blend -P blender-asset-qa/scripts/qa_check.py -- --profile game` -> must be `"pass": true`.
2. **Side by side with the hero, same camera:** append the hero (`hull_wedge.blend`) and the new ship into one review
   scene, rotate both into flight pose (`rotation_euler.x = 90 degrees` on a parent empty), and render with one camera
   (85 mm lens or orthographic, from 3/4 above-front). Compare ship to hero, not to the previous version of the ship.
3. **Fleet sheet:** an orthographic top-3/4 render of the whole family in rows. Ships in a family should read as one line.
4. Run `references/review_checklist.md`. Show the user the before/after and the hero comparison before exporting for real.
5. Build into a scratch folder first (override `fl.MOD_DIR` / `fl.BLEND_DIR` / `v3.OUT_DIR`), and only then
   overwrite real assets. Make sure the originals are committed in git first.

## Mistakes already made once (don't repeat)
| Symptom | Cause | Fix |
|---|---|---|
| Ship looks like plain plastic | replaced the hero grid texture with "calm" large plates | keep `hero_v3_aztec` at UV 0.075 |
| Canopy reads as a dark cage | mullion bars laid over the glass; glass sitting below the brow top | glass rides 0.04 m above the brow, `mullions=0` |
| Window rows look like black notches | windows facing sideways on an upward-sloping hull | pass the hull normal's lean per window (`lean = atan2(x(z-0.05) - x(z+0.05), 0.10)`) |
| Flickering at the tail (z-fighting) | nozzle glow core landed exactly on the body's aft cap plane | bury the nozzle front 0.2 m, so the core ends up behind the cap |
| Overlapping louver fins | fixed fin count on a short hump | fins = hump length / 0.8 m (the kit does this) |
| QA "floating" vents | one z used across a sloped wing | interpolate wing-top z at the vent's x; slits are 0.26 m tall so they sink in |
| QA "degenerate faces" | clamped chamfer collapsed short edges | `dissolve_degenerate` after bevel |
| Thick red slabs look like stickers | livery boxes 0.6-2.2 m wide | pinstripes 0.28-0.30 m wide |
| Flat white engine discs blow out | full-bright emissive disc at the tail | `add_nozzle`: dark lip, dim blue rim, small bright core |
| Hauler over budget (7k tris) | chamfer on every crate | raise `CHAMFER_MIN_FACE` for cargo builders |

## IP hygiene (hard rule)
Alcubierre rings instead of Starfleet nacelle pairs; no saucer + twin forward mandibles + offset cockpit; original
names only (Coalition = NASA/space, cargo = sea birds, combat = birds of prey). Never `Enterprise`, `NCC-1701`, `USS`
or the Starfleet delta.
