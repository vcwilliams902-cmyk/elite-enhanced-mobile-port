# Recipes per asset type

Each recipe gives: **big forms** (how to build them), **attach and joins**, **finish** (`F.finish` kind),
the **usual failure**, and a **budget** in triangles (see `scale_and_budgets.md` for texture sizes).
Always: plan → big forms → grow medium forms → attach small parts → finish → bake → QA → review sheet.

## Hard-surface props (crates, terminals, lamps, furniture, machines)
- Big forms: `slab` from a chamfered `rounded_rect` outline, or `loft` with `superellipse` sections, for the
  body. `lathe` for anything round. Furniture legs are lofts that taper, not boxes.
- Medium: `inset_faces` for panels and screens, `extrude_faces(inset=...)` for buttons, feet, handles and lips.
- Small: knobs, bolts and handles as lathes, `attach`ed with 5-10 mm embed, then `join_into` the body.
- Finish `hard`. Budget 150-1,500 tris.
- Usual failure: a box with smaller boxes on it. Fix: one shaped body, with details grown from it or embedded in it.

## Vehicles, ships, mechs
- Big forms: fuselage or body as a `loft` along Y (nose +Y or -Y: pick one and pass the same `front` to the review),
  8-14 stations, sections that change shape along the length (round nose → squarer middle → flat tail). Build the +X
  half, `mirror_x`. Wings, fins and fenders as `slab` from an outline, rotated, then `union` into the body so
  their roots sit *inside* it. Wheels and engines are `lathe` parts.
- Stepped volumes, never one loaf: spine or cabin → main deck → shoulders/cheeks → tips.
- Small: lights, vents, antennas and nozzles attached with embed. Glow pieces spread over the nose, the
  body, both sides and the tail.
- Finish `hard`. Budget: small vehicle 1.5-4k, hero vehicle or ship 4-10k, mech 5-12k.
- Usual failure: the wing or fin floats beside the body, or touches it along a line. Fix: `union`, or extend the
  root 10-20% into the body.

## Weapons and handheld items
- Big forms: side-profile outline → `slab` (receiver, blade, stock), then chamfer. Barrels and grips as `lathe`
  or `loft`. Mirror if symmetric.
- Model to the first-person camera: the top and right side get the detail, the underside stays simple but
  *closed*.
- Finish `hard`. Budget: 800-3k tris (first person), 300-1k (world model).
- Usual failure: a flat cut-out with no thickness change. Fix: inset the side panels, extrude the rails.

## Buildings and facades
- Big forms: footprint outline → `slab` per storey (each storey slightly different: plinth, body, cornice).
  Roofs as a `loft` of the roof section along the ridge, or a `slab` you `extrude_faces(scale<1)` upward for hips.
- Windows and doors: `inset_faces(depth<0)` into the wall for recesses (2-4% of wall thickness gives
  shadow). Frames and sills by `extrude_faces` on the inset ring, not separate boxes.
- Repeat units (bays, columns) are built once and duplicated *as part of the same mesh* (or as linked
  duplicates, each `attach`ed with embed).
- Finish `arch`. Budget: background building 300-1.5k, hero building 2-6k.
- Usual failure: the walls are four separate slabs with cracks at the corners. Fix: one outline `slab`, or
  `union` the walls into a single shell.

## Interiors and rooms
- Big forms: the room is **one shell**: floor outline → `slab`, then build walls from the same outline
  (an offset outline → `slab`, `union`), with door and window openings cut by boolean with a slightly
  oversized cutter. Ceiling the same way.
- Furniture and fixtures are hard-surface props `drop_to_ground`ed onto the floor with a 5-10 mm embed, and
  wall-mounted items `attach`ed into the wall.
- Mark the room shell `qa_open_ok` only if it is truly single-sided (camera always inside). Even then, run QA
  for gaps.
- Finish `arch` (shell) and `hard` (props). Bake vertex light with the shell as occluder: the corner shadow is
  half of the period look.
- Budget: room shell 500-3k, the room's dressing 3-15k in total.
- Usual failure: walls, floor and ceiling as separate planes with light leaking at the seams. Fix: one shell,
  with each seam overlapping by at least 1 cm.

## Terrain, rocks and cliffs
- Rocks: `loft` 5-7 stations of an irregular outline (jitter the points 10-20%), `subdivide_smooth(1)`,
  then flatten the base. Make 3-5 variants and reuse them rotated and scaled.
- Terrain patch: a gridded `slab` with displaced vertices. Keep it low-res (2-4 m per vertex for open ground),
  and put the detail in vertex colour and texture blends.
- Props on terrain: `drop_to_ground(prop, ground, embed=...)`. Rocks sink 10-30% of their height.
- Finish `organic` for rocks (they still want a hard base edge), `arch` for cut stone.
- Budget: rock 100-600, cliff piece 500-2k.
- Usual failure: rocks balanced on the surface with gaps under them. Fix: embed deeper.

## Plants and trees
- Trunk and branches: `lathe` or `loft` along a bent path (stations with offsets), 6-8 sides, tapering. Branches
  `attach`ed into the trunk with embed, then `join_into`.
- Foliage: crossed or clustered alpha cards (single-sided → `qa_open_ok`), each card's base *inside* the branch.
  Or, for stylised trees, closed low-poly blobs (`loft` + `subdivide_smooth`).
- Finish `organic`, bake vertex light (dark inner canopy, lit outer canopy).
- Budget: bush 200-800, tree 800-3k.
- Usual failure: the canopy floats above the trunk. Fix: attach the cards to the branches, not to world positions.

## Characters (humanoid)
- Big forms: torso as a vertical `loft` (`axis="Z"`) of `superellipse` sections (hips → waist → chest →
  shoulders → neck), built as the +X half. Arms and legs as `loft`s along their bones, 8 sides, with an extra station
  at each joint (elbow, knee, wrist, ankle) so the mesh can bend. `union` the limbs into the torso, `mirror_x`,
  then optionally `subdivide_smooth(1)` and decimate back to budget.
- Head: lathe-like `loft` of 8-12 stations, then shape the face with `extrude_faces` and `inset_faces` (brow,
  nose, eye sockets). Eyes and mouth are painted.
- Hands: mitten plus thumb (PS2 standard), or 3 fused fingers and a thumb for heroes.
- T-pose or A-pose, feet flat on Z=0, facing -Y.
- Finish `organic` (angle 70-80°). Budget: hero 3-8k, NPC 1.5-4k, crowd 500-1.5k.
- Usual failure: the limbs are separate cylinders stuck to a box body. Fix: union, and loft the limbs with joint
  stations.
- For rigging and skinning, use a rigging skill afterwards. This recipe gives a clean, watertight, deformable base.

## Creatures
- As characters, but the body is a horizontal `loft` along Y (head → neck → chest → belly → hips → tail).
  Legs are lofts unioned in at the hips and shoulders. Silhouette first: check the silhouette cell before any detail.
- Budget: small 800-2.5k, large 3-10k.

## Clothing, armour and hair
- Clothing: offset sections of the body loft (same stations, scaled 1.03-1.08) → its own `loft`, sinking into
  the body at the collar, cuffs and hem. Armour plates: `slab` from an outline, bent, `attach`ed with embed.
- Hair: a few big lofted clumps (closed, `subdivide_smooth`) for the PS2 helmet-hair look, or alpha cards
  (`qa_open_ok`) whose roots sit inside the scalp.
- Usual failure: a clothing shell floating 2 cm off the body with gaps at the openings. Fix: tuck every opening
  edge into the body.
