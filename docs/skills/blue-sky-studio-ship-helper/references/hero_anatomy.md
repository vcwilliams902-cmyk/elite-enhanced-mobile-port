# Hero v3 "Gemini" anatomy (the approved bar)

Source: `tools/build_hero_ship_v4_blender.py`, `build_hero_ship_v4()` (Hero_Ship_v4 = v3 + wingtip fix). Frame: +Y nose, +Z up, +X starboard, metres.
Overall: 22.8 m wide x 26.9 m long x ~5 m tall (with ring: 26.8 m). Hull (without ring) 2,964 tris.

## 1. Fuselage (smooth, auto-smooth 48 degrees)
Loft of `smooth_aerofoil_ring` stations, 32 segments: `(y, rx, z_top, z_bot, z_chine)`
```
(-9.8, 2.60, 1.25, -0.85, 0.10)  PRI   aft
(-7.2, 4.45, 2.15, -1.25, 0.15)  PRI
(-3.0, 5.25, 2.55, -1.45, 0.15)  PRI   widest
( 2.0, 5.15, 2.62, -1.45, 0.15)  PRI   tallest
( 6.8, 4.15, 2.25, -1.22, 0.12)  PRI
(10.5, 2.85, 1.52, -0.88, 0.10)  PRI
(13.4, 1.62, 0.86, -0.56, 0.06)  PRI
(13.45,1.59, 0.84, -0.55, 0.06)  GRAPH  <- material switch makes the dark nose cap
(15.2, 0.82, 0.44, -0.32, 0.03)  GRAPH
(16.0, 0.42, 0.24, -0.20, 0.02)  GRAPH
```
Proportion notes: max width/height = 10.5/4.07 = about 2.6 for the body alone, and the wings bring it to 4:1.
The nose is about 10% of length in graphite.

- **Terraced bridge dome** at (0, 1.8): 4 stacked cylinders: SEC r3.15->2.55 h0.36 @z2.52 / PRI 2.35->1.85 h0.28
  @z2.82 / GUN 1.45->1.05 h0.22 @z3.04 / WIN 0.72->0.62 h0.14 @z3.16 (warm skylight).
- **Cockpit**: GUN brow loft over y 7.6..11.9 (6-point rings, 4.7 m wide at the back to 2.5 m at the front,
  top 2.28 -> 1.18), GLASS loft just inside and ~0.03 m proud of the brow top.
- **Twin crimson pinstripes** along the chines: 4-point loft, about 0.18 m wide, following the hull from y 12.2 to -7.5.
- **Window rows**: 6 per side, y -1.5..5.7, z 0.92, GRAPH frame 0.28x0.68x0.24 + WIN pane 0.18x0.44x0.14.

## 2. Stepped delta wings (hard, auto-smooth 26 degrees)
- Inner deck loft: root x 3.2 (y -7.8..9.2, z +/-0.85) -> x 7.6 (y -7.2..4.4, z +/-0.55).
- Outer notched cheek: x 7.3 (y -6.4..2.8) -> x 10.6 (y -5.8..-1.1), thinner (z +/-0.22 at tip).
- **Dark tip cap** (GRAPH loft): x 10.1 -> 11.4, root y -6.3..-1.8 and ~4 cm proud of the wing on both faces (v3 had x 10.4 with faces in the wing's plane, which z-fought). Any cap that overlaps a panel must stand proud of it.
- **Hardpoint door**: GRAPH 1.75x2.55x0.22 + GUN 1.35x2.10x0.08 on top, at (+/-5.8, 1.4, 0.62).
- **RCS ring**: GRAPH r0.58 + CYAN r0.38 at the notch (+/-8.15, 2.35, 0.34).
- **Headlight**: NAV 0.68x0.32x0.22 at the notch (+/-7.65, 3.85, 0.06), yawed 0.35 rad.
- **Bussard scoop**: BUSS 0.85x2.4x0.36 on the inner leading edge (+/-6.5, 5.2).
- **Warp plate**: CYAN 1.65x1.45x0.14 at (+/-8.8, -3.8, 0.28).
- **Vent slits x3**: GRAPH 0.14x0.95x0.14, 0.35 m apart, at (+/-8.4.., -0.6, 0.32).

## 3. Chassis (auto-smooth 30 degrees)
- **Louvered radiator hump**: GRAPH 4-point loft y -7.2..-1.6 (4.3-4.7 m wide, base 1.55-2.05, top 2.55-2.95) +
  7 GUN fins 3.15x0.16x0.28, every 0.72 m.
- Main drive: GRAPH cylinder r1.75 + CYAN disc (the hero still uses a flat disc; the fleet uses `add_nozzle`).
- Flank impulse boxes: GRAPH 2.2x1.6x1.15 + CYAN slot at (+/-3.2, -9.2).
- Nose sensor slit: NAV 0.52x0.12x0.14 at the tip. Ventral docking collar: GUN r1.75.

## Count of "interest points" (the thing that makes it read finished)
Seen from above: nose cap, canopy, dome, hump, 2 doors, 2 RCS rings, 2 headlights, 2 Bussard scoops, 2 warp plates,
6 vent slits, 2 tip caps, 2 pinstripes, flank boxes. That's **about 20 distinct dark or glowing features on a 23 m ship,
roughly one every 4-6 m**. Aim for the same density on every hull. Fewer than ~12 reads as "rough".
