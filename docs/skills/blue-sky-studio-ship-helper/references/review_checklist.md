# Ship review checklist (run before calling a ship done)

Tick every line. Any "no" means the ship goes back for another pass.

## Silhouette
- [ ] Width : height is at least 3:1 (cargo excepted) and the ship is built from stepped volumes, not one loaf.
- [ ] Wing roots are buried in the body; ring hubs at x = +/-11.6, y = -4.2 if the ship takes a drive.
- [ ] Nose has a graphite cap (material switch on the last loft stations).

## Surface and value
- [ ] Ceramic uses the hero `hero_v3_aztec` texture at UV scale 0.075. No calm-plate texture.
- [ ] Top view: no plain ceramic patch larger than about 6 x 6 m.
- [ ] At least ~12 distinct dark or glowing features, spread over nose, body, both wings and tail (hero has about 20).
- [ ] Dark metal appears in 4+ separate places (cap, hump, doors, tip caps, nozzles), not one blob.
- [ ] Livery stripes are 0.28-0.30 m wide pinstripes. No slab wider than 0.4 m in `HS_Aztec_Accent`.

## Hero kit present
- [ ] Canopy: blue glass visible inside a dark frame, no bars across it.
- [ ] Radiator hump with fins about 0.8 m apart (or a reason it has none: shuttle pod, etc.).
- [ ] Engines are recessed nozzles (dark lip, blue rim, small bright core), not flat white discs.
- [ ] Wing (or pylon) has: hardpoint door, RCS ring, vent slits, warp plate, headlight, dark tip cap.
- [ ] Window rows glow warm when seen from above at 3/4 (not black notches).

## Numbers
- [ ] QA gate `qa_check.py --profile game` -> `"pass": true` (0 z-fighting, 0 floating, 0 degenerate, 0 non-manifold).
- [ ] Hull tris 1,000-4,200 (capital ships up to about 5,000). Compared with the previous build: no unexplained jump.
- [ ] Material names are the standard `HS_*` set, in role order.

## Comparison renders (show the user)
- [ ] Same-camera render: hero on the left, this ship on the right.
- [ ] Before/after render of this ship.
- [ ] Family sheet if more than one ship changed.
- [ ] Built to a scratch folder first; originals committed in git before overwriting real assets.
