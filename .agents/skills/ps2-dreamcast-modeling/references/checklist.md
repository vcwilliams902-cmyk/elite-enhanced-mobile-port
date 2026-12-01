# Done checklist

Run in this order. An asset is done only when every box is ticked. Say which boxes you could not check.

## Automatic (`ps2_qa.run` → RESULT: PASS)
- [ ] no GAP / FLOAT pieces, and the asset is one connected group
- [ ] no open edges (except objects marked `qa_open_ok`, which must really be single-sided)
- [ ] no non-manifold edges, zero-area faces, flipped or inward normals, negative scale
- [ ] no coplanar face pairs (z-fighting / flush contact)
- [ ] the stacked-primitive warning is absent, or each raw box is explained (e.g. a genuinely boxy crate that was then chamfered)
- [ ] triangle count within budget (`budget_tris=`)

## Visual (`ps2_review.sheet`, looked at cell by cell)
- [ ] silhouette cell reads as one designed shape with big / medium / small rhythm
- [ ] front, back and both sides equally finished
- [ ] bottom and low 3/4 cells: closed, nothing hanging, no missing faces
- [ ] no background showing through cracks between parts
- [ ] no shading streaks or dark smears (normals), no stippling (z-fighting)
- [ ] chamfer catches light along the main edges, and big flat faces shade flat
- [ ] baked vertex light visible (`color="VERTEX"`): dark creases and contact shadows, lit edges
- [ ] value spread: dark and accent pieces spread out in several places, not one lump
- [ ] proportions match `scale_and_budgets.md` (check one known dimension in the scene)

## Hand-off
- [ ] scale and rotation applied, origin where the engine needs it (base centre for props, feet for characters)
- [ ] names: objects `SM_`/`SK_`, materials `M_`, textures `T_`. No `Cube.001`.
- [ ] materials set on node inputs (not `diffuse_color` only); colour attribute `ps2_light` present if baked
- [ ] review sheet PNG saved next to the asset, with the QA text, so the user can see what was checked
