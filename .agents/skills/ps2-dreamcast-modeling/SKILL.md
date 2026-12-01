---
name: ps2-dreamcast-modeling
description: Build bespoke 3D models in Blender (via MCP or headless Python) with a PS2 / Dreamcast AAA finish, and stop the usual agent failures - stacked cubes, gaps between parts, floating pieces, missing faces, z-fighting, front-only modelling. Use for ANY asset type (props, vehicles, weapons, buildings, interiors, environments, characters, creatures, plants) whenever Claude is modelling in Blender, when the user says a model looks "blocky", "like stacked cubes", "has gaps", "has holes", "unfinished", or asks for a PS2, Dreamcast, GameCube, sixth-generation, early-2000s or "retro AAA" look.
license: MIT
metadata:
  version: "1.0.0"
  blender: "5.x (tested on 5.3)"
---

# PS2 / Dreamcast Modelling

**The target:** an asset that could ship in a late-PS2 / Dreamcast AAA game, made with modern care. That means
a low-poly but *designed* silhouette, one continuous shape per part, clean smoothing with hard silhouette
edges, a one-segment chamfer that catches light, baked vertex lighting, and a painted texture doing the
fine detail. It does **not** mean blocky. Those games looked rich because every polygon was placed on
purpose.

**Why agents fail at this:** the easy bpy call is `primitive_cube_add(location=guess)`. Every part becomes
a separate box at a typed-in coordinate. Nothing checks contact, and the result is judged from one camera
angle. That gives exactly what you see: stacked cubes, cracks between parts, floating bits, and missing
backs and undersides. This skill replaces each of those habits with a tool and a check.

## The five rules
1. **No raw primitives in the final asset.** Build shapes from cross-sections (`loft`), profiles (`lathe`)
   and outlines (`slab`), then grow detail *out of the same mesh* (`extrude_faces`, `inset_faces`,
   `bevel_edges`). A cube is only acceptable as a blockout you delete later.
2. **Never place a part by guessing coordinates.** Seat it on the real surface with `ps2_attach.attach`,
   sunk in by `embed` (2-5% of the part height, at least 5 mm). Parts overlap; they never just touch.
3. **Model the half, mirror it** (`mirror_x`) for anything symmetric: vehicles, characters, furniture,
   facades. This halves the work and guarantees both sides exist.
4. **Detail goes in shading and texture, not boxes.** Chamfer, smoothing, weighted normals, baked vertex
   light and texture panel lines. Geometry is only for what changes the silhouette or catches light.
5. **Nothing is done until `ps2_qa.run` passes and the 12-view review sheet has been looked at**,
   including the bottom view.

## Setup (every session)
The scripts live next to this file, in `scripts/`. Find the skill's folder (it might be
`~/.claude/skills/ps2-dreamcast-modeling` or a project's `.claude/skills/...`) and add it to the path:
```python
import sys, importlib
SK = "/abs/path/to/ps2-dreamcast-modeling/scripts"     # the real path of this skill
sys.path.insert(0, SK) if SK not in sys.path else None
import ps2_build as B, ps2_attach as A, ps2_finish as F, ps2_qa as Q, ps2_review as R
for m in (B, A, F, Q, R): importlib.reload(m)           # live Blender keeps old copies otherwise
```
- **Live Blender (MCP `execute_blender_code`):** run in steps of one part each and `print()` results.
  Build into a new collection named after the asset (`SM_Name`, `SK_Name` for skinned), never into the
  user's existing objects. Use the MCP `look` tool to see the viewport between steps.
- **Headless:** `blender -b --factory-startup --python build_x.py`. `--factory-startup` wipes nothing on disk,
  but never call `read_factory_settings` inside a live session: it wipes the user's open file.
- Units are metres, real-world scale (a door is 2.1 m, a person 1.75 m, a mug 0.1 m). Check the
  measurements in `references/scale_and_budgets.md` before starting.
- Material colours go on shader node inputs (`F.vc_material` does it). `material.diffuse_color` only
  changes the viewport.

## The method
### 1. Plan on paper first (print it)
Before any geometry, write down: the asset's real dimensions; its 3-5 **big forms** and how each is built
(loft / lathe / slab / mirror); which parts are separate **and why** (moves, swaps, or a different
material that can't be one mesh); the tri budget; and the view the player sees it from most. If the plan
says "box" for a big form, redesign it as a profile you can loft or lathe.

### 2. Big forms: one mesh each
- `B.loft(name, [B.station(profile, pos, sx, sy, axis=...) ...])`: bodies, hulls, torsos, limbs, bottles, pipes,
  roofs, rock bands. Change the section size, offset and shape along the length; that's where character comes from.
  Profiles: `circle`, `superellipse` (power 2.5-4 gives the soft-cornered "pillowed" PS2 box), `rounded_rect`,
  or any outline (resample it to the same count with `B.resample`).
- `B.lathe(name, [(radius, z), ...])`: anything round: columns, lamps, wheels, barrels, bottles, domes, tree trunks.
- `B.slab(name, outline2d, height)`: floors, walls, panels, blades, armour plates, signs.
- `B.mirror_x(obj)` after building the +X half. `B.union(main, [others])` when two forms must read as one
  cast piece (Manifold boolean, then a single shell). `B.subdivide_smooth(obj, 1)` turns a blocky organic loft
  into a soft one.

### 3. Medium forms: grow, don't stack
- `B.extrude_faces(obj, select, distance, scale, inset)`: humps, vents, pads, collars, cornices, toes, knuckles.
- `B.inset_faces(obj, select, thickness, depth<0)`: recessed panels, windows, grilles, tile seams, eye sockets.
- `select` gets each face in local space, e.g. `lambda f: f.normal.z > 0.9 and f.calc_center_median().y > 1`.
  It raises an error if nothing matches, so a wrong selector can't fail silently.

### 4. Small parts: attach, then decide join vs separate
```python
A.set_origin_to_base(bolt)                                   # part built standing on XY, growing +Z
A.attach(bolt, hull, origin=(x, -10, z), direction=(0, 1, 0), embed=0.01)
A.attach_along(make_rivet, hull, [(x, -10, 0.3) for x in xs], (0, 1, 0), embed=0.01)
B.join_into(hull, rivets)                                    # one object, still embedded
A.drop_to_ground(prop, ground)                               # props sit on, and slightly into, the floor
```
The ray must start *outside* the target and point at it. A miss raises an error with the ray in the message.

### 5. Finish
```python
F.finish(obj, "hard")      # or "arch" (buildings/interiors) or "organic" (characters, creatures, rocks, plants)
F.bake_vertex_light([objs...], occluders=[ground])   # AO + edge wear + warm key / cool fill, into "ps2_light"
mat = F.vc_material("M_Hull", (0.55, 0.57, 0.6), roughness=0.5, texture=None)
```
- `finish` applies scale, welds, removes degenerates, adds the angle-limited chamfer (hard and arch only),
  smoothing by angle and weighted normals. **Don't also call `bevel_edges` on the same edges.** Chamfering
  twice inflates the tri count (one test went from 470 to 1,150 tris).
- Vertex light needs vertices to live on. A wall that is one quad gets one flat colour. Add a loop or two
  where you want a gradient (bases of walls, under overhangs, creases), as PS2 artists did.
- For the look itself (palette, texture sizes, glow, what to paint vs model), read `references/look.md`.

### 6. QA gate, then look
```python
rep = Q.run(collection=bpy.data.collections["SM_Name"], budget_tris=3000)
path = R.sheet(list_of_objects, "/abs/out/SM_Name_review.png", front="-Y")   # color="VERTEX" shows the bake
```
Then **open the PNG and look at all 12 cells** (Read the file, or MCP `look` for the live viewport).
Fix every FAIL, then rerun. Exceptions are set on the object, never by skipping the check:
`obj["qa_floating_ok"]=True` (hover rings, holograms), `obj["qa_open_ok"]=True` (single-sided cards:
foliage, hair cards, decals, glass), `obj["qa_ignore"]=True` (the ground plane, helpers).

| QA says | Meaning | Fix |
|---|---|---|
| `GAP: x is 12 mm from y` | parts nearly meet: visible crack | re-`attach` with embed, or extend the form into its neighbour |
| `FLOAT` | piece is nowhere near anything | attach it, or mark `qa_floating_ok` if it really hovers |
| `falls apart into N groups` | the asset is several unconnected clumps | find the group boundary in the message; bridge or embed |
| `open edges` | holes / missing faces | caps missing (`loft(... cap_start=...)`), a deleted face, a bad bisect |
| `non-manifold` / `zero-area` | broken topology | usually from booleans or mirror: rebuild that step, then `F.clean` |
| `flipped neighbours` / `inward` | normals wrong | `F.clean` recalcs; if it comes back, the mesh is self-intersecting |
| `coplanar face pairs` | z-fighting or flush contact | sink one part in (embed) or delete the hidden face |
| `pairs only touch` (warn) | zero-overlap contact | fine on the ground plane; on the asset, embed it |
| `stacked-primitive smell` (warn) | raw boxes/cylinders | rebuild those parts with loft/lathe/slab + chamfer |

### 7. Review sheet: what to look for
- **Silhouette cell:** does it read as one designed shape with big / medium / small rhythm? If it reads as a
  pile of rectangles, go back to step 2. No amount of detail fixes a bad silhouette.
- **Bottom and low 3/4 cells:** missing undersides, open shells, parts hanging in air.
- **Back cells:** is the back as finished as the front? Players see the back of everything.
- **Every cell:** cracks of background showing between parts, shading streaks (bad normals), surfaces that
  flicker or look stippled (z-fighting).
- If the look still isn't right, compare against `references/look.md`, not against memory.

## Per asset type
`references/asset_types.md` has the build recipe, the usual failure, and budgets for: hard-surface props,
vehicles and ships, weapons, buildings and facades, interiors and rooms, terrain and rocks, plants and trees,
characters, creatures, and clothing and hair.

## Mistakes already made once (don't repeat them)
- **Stale positions after moving objects.** After setting `location`/`rotation`, `matrix_world` isn't updated
  until the view layer updates. A join read the old matrix and stacked five studs on top of each other at the
  origin; the weld then deleted four. `attach`, `drop_to_ground` and `join_into` now call
  `bpy.context.view_layer.update()`. Do the same in your own code before reading `matrix_world`.
- **Mirroring a shape that has points on X=0.** Bisecting exactly through on-plane vertices made slivers,
  15 non-manifold edges and 21 zero-area faces. `mirror_x` now snaps and welds first. If you mirror by hand, snap
  `|x| < 0.5 mm` to 0 before and weld after.
- **Joining to hide gaps.** Joining two objects into one doesn't connect them. QA checks every
  connected piece *inside* each object for exactly this reason.
- **Judging from the front.** Every "missing area" complaint so far was on the back, the underside or an inner corner.
- **Flush contact.** A part sitting exactly on a surface z-fights and leaves a hairline seam. Always embed.
- **Chamfering twice** (`bevel_edges` and then `finish`). See step 5.
- **Detail by boxes.** Ten small cubes on a hull read as noise. One inset panel, one extruded vent and a
  texture with panel lines read as design.
- **Running a builder that resets the file in the user's live session.** Build into a new collection, or headless.

## Files
- `scripts/ps2_build.py`: profiles, loft, lathe, slab, extrude/inset/bevel, mirror, union, join, subdivide
- `scripts/ps2_attach.py`: raycast attach, attach_along, drop_to_ground, set_origin_to_base
- `scripts/ps2_finish.py`: clean, apply_scale, chamfer, shade, finish, bake_vertex_light, vc_material, tri_count
- `scripts/ps2_qa.py`: the gate (`run`, `mesh_report`, `contact_report`)
- `scripts/ps2_review.py`: the 12-view review sheet (`sheet`)
- `references/look.md`: what the PS2/Dreamcast AAA look is, shown through choices you can make
- `references/asset_types.md`: recipes per asset type
- `references/scale_and_budgets.md`: real-world sizes, tri and texture budgets
- `references/checklist.md`: the pass/fail list before calling an asset done

If other Blender skills are installed (for example `blender-asset-qa`, `blender-export-pipelines`), use them
too for export and engine-specific checks. This skill is the modelling method and its gate.
