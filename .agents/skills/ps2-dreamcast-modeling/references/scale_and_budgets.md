# Real-world sizes and budgets

Working targets for a PS2 / Dreamcast look on modern hardware. They describe the *look* (polygon economy),
not a hardware limit. Going 2x over is fine if the silhouette needs it. Going 10x over usually means
detail that should be texture.

## Sizes (metres) to check every asset against
| Thing | Size |
|---|---|
| adult human | 1.65-1.85 tall, shoulders 0.45 wide, eye height 1.6 |
| door | 0.9 × 2.1, frame 0.08-0.12 |
| ceiling | 2.4-3.0 domestic, 3.5-5 commercial, 6+ hall |
| stair | rise 0.17-0.19, run 0.25-0.30 |
| table | height 0.74, counter 0.9, bar 1.05 |
| chair seat | height 0.45, depth 0.42 |
| handrail | 0.9-1.0 high, 0.04-0.05 diameter |
| car | 4.2-4.8 × 1.8 × 1.45 |
| shipping crate | 1.2 cube; ammo box 0.3 × 0.15 × 0.2 |
| street lamp | 4-8 tall |
| tree | 5-20 tall, trunk 0.3-0.8 diameter |
| rifle | 0.9-1.1 long; pistol 0.2 |
| mug | 0.1 tall, 0.08 diameter |

## Triangle budgets (after the finish modifiers, as `ps2_qa` counts them)
| Asset | Tris |
|---|---|
| small prop (cup, tool, sign) | 50-400 |
| medium prop (crate, chair, terminal) | 150-1,500 |
| large prop (vending machine, car wreck) | 800-3,000 |
| first-person weapon | 800-3,000 |
| hero vehicle or ship | 4,000-10,000 |
| hero character | 3,000-8,000 |
| NPC | 1,500-4,000 |
| crowd or background character | 500-1,500 |
| background building | 300-1,500 |
| hero building or landmark | 2,000-6,000 |
| interior room shell | 500-3,000 (plus dressing 3,000-15,000) |
| rock | 100-600 |
| tree | 800-3,000 |

## Textures
| Asset | Texture set |
|---|---|
| hero character, vehicle or ship | 1024² albedo, optional 1024² normal/rough |
| prop | 256-512² |
| architecture | shared 1024² trim sheet + tiling 512² materials |
| foliage | 512² atlas with alpha |
Texel density: about 256 px per metre for props and characters, 128 px per metre for architecture. Keep it consistent
across one scene, since mixed density is the quickest way to look amateur.

## Segment counts
| Part | Sides |
|---|---|
| bolt, rivet, stud, small knob | 6-8 |
| handle, pipe, limb | 8-10 |
| wheel, barrel, column, head | 12-16 |
| hero round part close to the camera | 24-32 |

## Embed depths for `attach`
| Part size | Embed |
|---|---|
| < 5 cm (rivets, studs) | 3-5 mm |
| 5-50 cm (handles, lights, vents) | 5-15 mm |
| 0.5-3 m (wings, limbs, antennas) | 2-5% of the part's length, min 2 cm |
| on terrain | rocks 10-30% of their height, props 1-3 cm |
