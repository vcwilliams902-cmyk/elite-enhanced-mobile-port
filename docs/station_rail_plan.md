# Station rail plan

Status: steps 1 to 6 done and run in Godot 2026-11-22. The curve is 70 m rather than 80 m: 80 m passed the second lot with only
0.3 m to spare.

## Goal

The promenade's rail spur (`RAIL_HOOK`) continues spinward as a real generated line, so the track no longer stops in
mid-air at 78 m. The same generator should later serve any station built from a `StationSpec`.

Positions below are metres spinward of the hub centre (along the floor) and metres along the axis from it.

## First version: one line, one stop

Hook (78, 20) → S-curve → the spinward avenue (axis offset 0) → terminus at about 422, near the edge of Promenade Bay.
Roughly 350 m of new track. Looks only at first: trains run and stop, nobody rides yet.

The avenue is the only clear way out. It is an existing street with city lots starting 10.5 m either side of its centre, so a
6.8 m deck fits above it with no buildings to remove.

## What is in the way

| Where | What | Plan |
| :--- | :--- | :--- |
| 81 to 138 | One city lot, 10.5 to 62.5 off axis (the tower at the end of the track in the screenshots) | Clear this lot |
| 143 to 201 | The next lot, same offset | Missed if the S-curve radius is about 80 m. A gentler 120 m curve would clip it |
| 104 to 120 | Ring road with traffic | Track keeps climbing at 4.5%. About 4.5 m between road and girder at the near edge, about 1 m above the tallest vehicle. Below Netronaut's 7.5 m rule, but the climb cannot start earlier than the platform end |
| 118 onward | Avenue and its palms (10.5 m tall, fronds reach over the deck) | Straddle piers with legs 9.5 m off centre, and no palms inside the corridor |
| 211, 352 | Cross streets | No pier legs within 9 m of them |
| 646 | Axial expressway, deck only 12 m above the floor | Not reached in the first version. Later, the line must climb to about 18.5 m to pass over it |

## Reuse from Netronaut's `RegionRail`

- **Keep:** deck, girder, rail and car sizes, 4.5% grade, 11.5 m target height, the forward and backward grade-smoothing passes,
  arc-length sampling, MultiMesh trains, station size (14.5 x 58 m).
- **Rewrite:** everything that calls `RegionGround`, `RegionStreets` or `WalkGrid`, and the land routing. They assume a flat world.
- **Drop for now:** block streaming and worker threads. One short line does not need them.

Geometry is built in cylinder coordinates (`u`, `z`, height) through the same mapping as `NagaiCity`, so up always points at the axis.

## Steps

Each step is separate and can be checked on its own.

1. **Order.** In `interior_gen.gd`, build the hub before the city, so the city knows where the hook is. No visual change.
2. **Route.** New `scripts/station_rail.gd` turns the hook into a list of points: S-curve, avenue, terminus, with the height profile.
   Data only, nothing drawn.
3. **Track and terminus.** Deck, rails, piers and stop, using the promenade kit's materials, with footprint collision.
4. **Corridor.** `nagai_city.gd` skips the lot and palms inside the corridor. See the warning below.
5. **Trains.** One train shuttling between the promenade and the terminus. The parked train in the kit is removed, so there are not two.
6. **Spec.** Add the rail fields to `station_spec.md` and reword `train_loop`.

### Warning for step 4

The city draws every building from one random sequence. Simply skipping a lot would change every building after it. Skipped lots must
still draw their random numbers and throw the result away. The check: outside the corridor, the city is the same before and after.

## Later, not now

- **Full loop.** Spinward all the way round (about 21 km), stopping at the other districts. They sit between 5,000 and 15,600 m away
  along the axis, so this is a helix rather than a ring. It also crosses water and ridges up to 850 m. It needs a terrain profile
  first, which is a small calculation to run with your OK.
- **Riding.** Fade to the terminus and back, the way boarding the ship already works.
- **Walking the terminus.** Stairs down to the avenue pavement.

## Decisions needed

1. **How far?** Recommended: the one-stop line above. The full loop is a much larger job.
2. **Is clearing that one tower all right?** Recommended: yes. Otherwise the line cannot leave the station spinward.
3. **Tight curve and low clearance?** Recommended: accept the 80 m curve and 4.5 m over the ring road, with trains slow near the station.
4. **Base it on `RegionRail`'s sizes?** Assumed so far, and the kit already uses them.

## Checks, each Godot run only with a yes

- Same seed builds the same line twice.
- City unchanged outside the corridor.
- Track meets the hook with no gap or kink, and the train does not pass through anything.
- Frame rate and draw calls at the spawn point, before and after.
