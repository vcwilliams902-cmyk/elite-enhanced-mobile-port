# The PS2 / Dreamcast AAA look, as decisions

"Retro" goes wrong in two directions: too crude (stacked cubes, flat colours, sharp shading everywhere) or
too modern (sculpted detail, 4K PBR, noisy realism). The target sits between them: **few polygons, every one
on purpose, and the surface doing the storytelling.**

Reference feel (study the look, never copy assets): late Dreamcast and PS2 to early GameCube/Xbox
first-party work, such as clean sci-fi and racing games, Japanese adventure and action games from 2000 to 2005,
and Freelancer-era PC space sims.

## Shape language
- **Big, medium, small.** One dominant mass, two or three secondary masses, then small accents. Squint at the
  silhouette cell: you should see the big mass first.
- **Soft-cornered volumes.** Superellipse sections (power 2.5-4) and one-segment chamfers. Avoid perfect
  sharp boxes and blobby round shapes.
- **Tapers and offsets.** Real objects narrow, lean and step. A loft whose sections never change size is a tube.
  Vary each station a little.
- **Exaggerate readable features 10-20%:** bigger hands, heads, wheels, handles, lights, door frames. Low-poly
  games pushed proportions so things read at a distance and at 480p.
- **Segment counts are a style choice:** 8 for small round parts, 12-16 for medium ones, 24-32 only for hero
  curves the camera sits close to. Faceting you can see on a small bolt is period-correct. On a hero wheel it isn't.

## Shading
- Smooth by angle: hard-surface 30-40°, architecture 30°, organic 60-80°. Weighted normals on hard-surface,
  so big flat faces shade flat and the chamfer catches the light.
- **Baked vertex light is the signature.** Soft occlusion in creases and under overhangs, lighter convex edges,
  warm light from above and cool from below. It's what glues parts together visually, and it costs nothing at runtime.
- Glow: small emissive accents (lights, screens, eyes, engine rings), 1-5% of the surface, spread around in
  several places rather than one blob. Keep the intensity low enough that the colour survives (no blow-out to white).
- Specular: mostly matte (roughness 0.45-0.7). A few glossy accents (glass, chrome trim, eyes), not glossy everything.

## Value and colour
- **65 / 30 / 5:** about 65% main material, 30% secondary (often darker: rubber, graphite, wood), 5% accent or glow.
  Spread the 30% and the 5% around. A rough asset has all its dark in one lump.
- Limited palette per asset: 2-3 hues plus neutrals. Saturated accents on desaturated mid-tones. Pure black and
  pure white are rare. Darkest darks around 0.04-0.08, lightest lights around 0.8-0.9 linear.
- Avoid flat colour fills. Even without a texture, the vertex light bake gives value variation.

## Texture (painted, not photographed)
- Texture sizes then were 64-256 px. With modern sensibilities, 512-1024 px per hero asset and 256-512 px for props,
  usually one texture set per asset, or a shared trim sheet for architecture.
- Paint panel lines, seams, labels, stencils, grime gradients (darker at the bottom and in corners) and edge
  highlights into the texture. This is where the detail lives that agents keep trying to model as boxes.
- Mid-frequency only: no photo noise, no micro scratches. Detail should read from 3-5 m away.
- Use box or cube projection UVs at a fixed texel density for hard-surface and architecture. Unwrap characters properly.

## What to model vs paint
| Model it | Paint it |
|---|---|
| anything that changes the silhouette | panel lines, seams, rivets smaller than ~1% of the asset |
| recesses deep enough to shadow (windows, vents, sockets) | grilles and meshes (texture with alpha or a dark paint) |
| edges that should catch light (chamfer) | labels, stencils, decals, wear |
| parts that move | stitching, wrinkles smaller than the chamfer width |
| raised features bigger than ~3% of the asset | dirt, rust, scorch, gradients |

## Lighting it for the review
Workbench studio light for QA. For beauty shots, one warm key at 35-50° elevation, a cool fill from the
opposite side at a third of the strength, and a rim light. That's the period's "showroom" lighting.
