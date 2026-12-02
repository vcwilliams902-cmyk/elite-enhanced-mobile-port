# Prompt for Google AI Studio: "Deck Plan" ship designer

Paste everything below the line into AI Studio's Build mode as one message. The `.ship` format section is also
the spec the game's loader follows, so if you change the format, change it here, in `tools/validate_ship.py`, and in
the game loader together. `ships/linnet.ship` is the reference example; `python3 tools/validate_ship.py <file>`
checks any `.ship` file against these rules.

---

## What to build

Build **Deck Plan**, a single-page web app for designing spaceships on grid paper, in the spirit of the deck plans
from classic tabletop science-fiction role-playing games. A ship is drawn **deck by deck, top-down, on a square
grid**. Every cell is painted with a ship component (bridge, reactor, engine room, cargo hold, corridor, crew
quarters and so on), doors are placed on the edges between cells, and the app checks the design and shows its stats
live. The result is saved as a `.ship` file (JSON, format below) that a separate game reads to build the ship's
interior and generate its outer hull. This app does **not** build the 3D hull itself; it only needs a simple preview.

## Hard constraints

- React + TypeScript, client side only. No backend, no login, no analytics, works offline once loaded.
- **Do not call the Gemini API or any AI service.** The app has no AI features.
- Files are opened with a file picker / drag-and-drop and saved as a download. Autosave the current design to
  `localStorage` every few seconds and restore it on reload.
- The `.ship` format below is a contract with another program. Follow it exactly: same key names, same
  characters, same coordinate rules. When opening a file, **keep any keys the app doesn't know about** and write
  them back out unchanged on save.
- Save files with 2-space indented JSON, decks in level order, and each deck's `rows` as one string per line, so
  files diff cleanly in git.

## Look and feel

- A blueprint on a dark console: page `#16181D`, panels `#22262E`, raised panels `#2A2F39`, borders `#383E4A`,
  text `#F1F3F5`, dim labels `#9BA3B0`. Primary accent amber `#F5A623` (selection, focus, primary buttons), teal
  `#2EC4B6` (good / passing), red `#E63946` (errors), coral `#EE7A34` (warnings).
- The drawing area looks like **grid paper**: thin grid lines every cell, a slightly brighter line every 5 cells,
  a ruler along the top (cells and metres) and the left side. Bow to the right, stern to the left; label "BOW"
  and "STERN", "PORT" (top) and "STARBOARD" (bottom).
- Fonts from Google Fonts: **Chakra Petch** (bold, upper case) for headings, buttons, labels and numbers;
  **IBM Plex Sans** for body text. Use tabular numbers in the stats panel.
- Panels have square corners with a 5 px coloured strip on their left edge. No gradients, no glow.
- Painted cells show the component's colour as a fill and its character in small text when zoomed in enough.
  Walls are drawn as thick lines wherever two different components meet, or a component meets empty space;
  doors are drawn as a gap in that wall with a short perpendicular tick.

## Screen layout

- **Top bar:** file menu (New, Open, Save, Save As, Export PNG), the ship name, undo/redo, and deck tabs
  (one per deck, highest level on the left; buttons to add a deck above/below, duplicate, delete, rename, move).
- **Left:** tool buttons (below) and the component palette: a list of every component with its colour swatch,
  character, name and a one-line description. Number keys 1-9 pick the first nine favourites.
- **Centre:** the grid canvas. Mouse wheel zooms around the cursor, middle-drag or space+drag pans, "fit" button.
  A status line under it shows the hovered cell `(x, y)`, its component, and the size of the region under the cursor.
- **Right**, three stacked panels:
  1. **Stats:** length / beam / height in metres, total cells, and the module list (below) with sizes, cargo
     tonnes, crew berths and hardpoints. Recalculate on every edit.
  2. **Checks:** errors in red and warnings in coral, worded as in the rules below. Clicking one selects the deck
     and flashes the cells it is about. A big status chip: "READY" (teal, no errors) or "N ERRORS" (red).
  3. **Ship settings:** meta fields, grid size, and the hull settings, as a form.

## Tools

- **Paint** (P): click or drag to paint cells with the current component.
- **Rectangle** (R): drag to fill a rectangle; hold Shift for an outline only.
- **Fill** (F): flood-fill the 4-connected area of the same component.
- **Erase** (E): paints empty `.`.
- **Door** (D): hover near a cell edge to highlight it, click to add or remove a door on that edge. Only edges
  between two walkable cells accept a door.
- **Label** (L): click a cell to add, edit or delete a text label.
- **Pick** (I or Alt+click): take the component under the cursor.
- **Select** (S): drag a rectangle, then copy / cut / paste / delete it, move it with the arrow keys, flip it
  horizontally or vertically. Paste can go onto another deck.
- **Mirror** toggle (M, on by default): every paint, erase and door edit is mirrored port/starboard across the
  ship's centreline (row `y` mirrors to `beam_cells - 1 - y`). A door `(x, y, "e")` mirrors to
  `(x, beam_cells - 1 - y, "e")`; a door `(x, y, "s")` mirrors to `(x, beam_cells - 2 - y, "s")`. A cell or door
  that mirrors onto itself is edited once.
- **Ghost deck** toggle (G): draws the deck below at 30% opacity under the current one so decks line up.
- Undo / redo with Ctrl+Z / Ctrl+Y (or Ctrl+Shift+Z), at least 200 steps, one step per drag.
- **Resize grid**: add or remove columns at the bow or stern, and rows on both sides at once (to keep the
  centreline), with a confirmation if painted cells would be lost.

## Panels and extras

- **3D preview** tab: every non-empty cell as a box `cell_m` wide and `deck_height_m` tall, coloured by component,
  decks stacked by level, orbit camera. A toggle shows a rough translucent outline of the hull (the bounding shape
  of all decks padded by `hull.padding_cells`, narrowed at the bow and stern by `bow_taper` / `stern_taper`). Label
  it "Preview only: the game builds the real hull."
- **Export PNG:** each deck as a blueprint image (grid, walls, doors, labels, title block with ship name, deck
  name and scale), one file per deck.
- **New** offers templates: "Empty shuttle" (8 x 5, one deck), "Linnet runabout" (the example below), and
  "Empty frigate" (40 x 15, three decks).

## The `.ship` format (version 1)

A `.ship` file is UTF-8 JSON:

```json
{
  "format": "2kspace.ship",
  "version": 1,
  "meta": {
    "id": "linnet",
    "name": "Linnet-class Runabout",
    "role": "Example small ship",
    "designer": "",
    "description": "",
    "created": "2026-11-30T00:00:00Z",
    "modified": "2026-11-30T00:00:00Z"
  },
  "grid": { "cell_m": 1.5, "deck_height_m": 3.0, "length_cells": 14, "beam_cells": 7 },
  "hull": {
    "style": "streamlined",
    "padding_cells": 0.5,
    "bow_taper": 0.6,
    "stern_taper": 0.2,
    "drive": "warp_ring",
    "paint": { "primary": "#D9DDE3", "secondary": "#2A2F39", "accent": "#F5A623" }
  },
  "decks": [
    {
      "level": 0,
      "name": "Main deck",
      "rows": ["..."],
      "doors": [{ "x": 1, "y": 3, "dir": "e" }],
      "labels": [{ "x": 12, "y": 3, "text": "Bridge" }]
    }
  ],
  "editor": { "symmetry": "mirror" }
}
```

### Fields

- `format` is always `"2kspace.ship"`; `version` is always `1`.
- `meta.id`: lower case letters, digits and underscores; it is also the file name (`linnet.ship`).
  `meta.name` must not be empty. `created` / `modified` are ISO 8601 UTC; update `modified` on every save.
- `grid.cell_m` (default 1.5) and `grid.deck_height_m` (default 3.0) are metres. `length_cells` (along the ship,
  stern to bow) and `beam_cells` (across it) are whole numbers from 1 to 1024. Every deck uses the same grid.
- `hull.style` is one of `streamlined`, `wedge`, `cylinder`, `saucer`, `box`, `dispersed`.
  `padding_cells` is 0.25 to 2 (hull wall thickness). `bow_taper` and `stern_taper` are 0 to 1 (how much the hull
  narrows at that end). `drive` is `warp_ring` or `none`. `paint` colours are `#RRGGBB`.
- `decks`: one object per deck. `level` is a whole number; higher is further up; levels must have no gaps or
  repeats. `name` is free text.
- `rows`: exactly `beam_cells` strings, each exactly `length_cells` characters. **Row 0 is the port side** (top of
  the screen); **character 0 of each row is the stern** (left of the screen), the last character is the bow.
  So the cell at `(x, y)` is `rows[y][x]`.
- `doors`: each is on the edge between two cells. `{"x", "y", "dir": "e"}` is the edge between `(x, y)` and
  `(x+1, y)`; `"dir": "s"` is the edge between `(x, y)` and `(x, y+1)`. Always write doors in this form (never
  `"w"` or `"n"`), with no duplicates.
- `labels`: optional text pinned to a cell.
- `editor`: settings only this app uses (`symmetry`: `"mirror"` or `"none"`). The game ignores it.

### Components

| Char | id | Name | Walkable | Module it gives | Must touch the outside |
|---|---|---|---|---|---|
| `.` | empty | Empty space | no | | |
| `#` | structure | Solid structure (ducts, machinery, filler) | no | | |
| `c` | corridor | Corridor | yes | | |
| `T` | lift | Lift shaft | yes | | |
| `^` | ladder | Ladder / hatch | yes | | |
| `B` | bridge | Bridge | yes | | should (warning) |
| `S` | sensors | Sensor bay | no | sensors (core) | |
| `R` | reactor | Reactor room | yes | power_plant (core) | |
| `P` | power_distributor | Power distributor | no | power_dist (core) | |
| `E` | engine_room | Engine room | yes | thrusters (core) | **aft** |
| `J` | jump_drive | Jump drive room | yes | jump_drive (core) | |
| `L` | life_support | Life support | yes | life_support (core) | |
| `F` | fuel_tank | Fuel tank | no | fuel_tank (core) | |
| `C` | cargo_hold | Cargo hold | yes | cargo | |
| `H` | shield_generator | Shield generator room | yes | shield | |
| `O` | fuel_scoop | Fuel scoop | no | scoop | **fore** |
| `K` | probe_launcher | Probe launcher | no | probes | yes |
| `N` | survey_scanner | Survey scanner | no | scanner | |
| `W` | hardpoint | Weapon hardpoint | no | hardpoint | yes |
| `A` | airlock | Airlock | yes | | yes |
| `V` | shuttle_bay | Shuttle bay | yes | | yes |
| `Q` | crew_quarters | Crew quarters | yes | | |
| `M` | medbay | Medbay | yes | | |
| `G` | galley | Galley / lounge | yes | | |
| `U` | utility | Utility / storage room | yes | | |

Pick clearly different colours for the components on the dark background; engineering in ambers and oranges,
living spaces in purples, command in teal, cargo and corridors in greys, weapons and shields in reds.

### Rules (the checks panel)

Definitions:
- A **region** is a 4-connected group of cells with the same character on one deck (`.` and `#` are not regions).
- **Exterior** cells on a deck are the `.` cells connected (4-way) to the edge of the grid, plus everything outside
  the grid. A region **touches the outside** if any of its cells has an exterior neighbour. **Aft** means the
  neighbour at `x-1`, **fore** means `x+1`.
- Two walkable neighbours on the same deck are **connected** if they have the same character, or both are
  `c`/`T`/`^`, or a door sits on the edge between them. A `T` or `^` cell is connected to the same character at the
  same `(x, y)` on the deck directly above.

Errors (the ship can't be used):
1. Missing any of: bridge `B`, reactor `R`, engine room `E`, airlock `A`, life support `L`, fuel tank `F`
   ("Ship has no bridge").
2. An engine room region that doesn't touch the outside aft ("Engine room must touch the hull at the stern").
   A fuel scoop region that doesn't touch the outside fore. An airlock, shuttle bay, probe launcher or hardpoint
   region that doesn't touch the outside at all.
3. A walkable region that can't be reached from any airlock by walking through connected cells, across decks
   through lifts and ladders ("Crew quarters can't be reached from an airlock (add a door)").
4. A door that isn't between two walkable cells.
5. On a ship with more than one deck, a lift or ladder cell with no matching lift or ladder (same character) at the
   same `(x, y)` on the deck above or below.
6. Bad grid sizes, rows of the wrong length, or unknown characters (only possible in hand-edited files: show
   these on open instead of loading silently).

Warnings (allowed, but worth knowing):
1. No jump drive `J`: "This ship can't leave its system."
2. No power distributor `P` or sensors `S`: "The game fits a size 1 one in the bridge."
3. A bridge that doesn't touch the outside: "Bridge has no windows (viewscreen only)."
4. Enclosed `.` cells not joined to the outside: "N enclosed empty cells will be filled as structure."
5. A door whose two sides are already connected anyway.

### Modules and stats

- **Core modules** (sensors, power_plant, power_dist, thrusters, jump_drive, life_support, fuel_tank): all regions
  of the same kind on the whole ship add up to **one** module; its cell count is the total.
- **Other modules** (cargo, shield, scoop, probes, scanner): **each region is its own module**.
- **Module size** from cells: 1-3 cells = size 1, 4-7 = 2, 8-15 = 3, 16-31 = 4, 32-63 = 5, 64+ = 6.
- **Hardpoint size** (each `W` region is one hardpoint): 1 cell = size 1, 2 = 2, 3-4 = 3, 5+ = 4.
- **Cargo capacity** of a cargo module: `2^size` tonnes (size 3 = 8 t).
- **Crew berths**: total crew quarters cells divided by 4, rounded down.
- **Dimensions**: length = (bow-most minus stern-most occupied column + 1) x `cell_m`; beam the same across rows;
  height = number of decks x `deck_height_m`.
- Show module numbers as "size 3 from 12 cells". Note under the panel: "The game decides grades, mass and prices."

### Example file (load this as the "Linnet runabout" template; it must pass every check)

```json
{
  "format": "2kspace.ship",
  "version": 1,
  "meta": {
    "id": "linnet",
    "name": "Linnet-class Runabout",
    "role": "Example small ship",
    "designer": "",
    "description": "One-deck runabout used as the reference example for the .ship format.",
    "created": "2026-11-30T00:00:00Z",
    "modified": "2026-11-30T00:00:00Z"
  },
  "grid": { "cell_m": 1.5, "deck_height_m": 3.0, "length_cells": 14, "beam_cells": 7 },
  "hull": {
    "style": "streamlined",
    "padding_cells": 0.5,
    "bow_taper": 0.6,
    "stern_taper": 0.2,
    "drive": "warp_ring",
    "paint": { "primary": "#D9DDE3", "secondary": "#2A2F39", "accent": "#F5A623" }
  },
  "decks": [
    {
      "level": 0,
      "name": "Main deck",
      "rows": [
        "...RRFFCCCC...",
        "EEPRRLLCCCCW..",
        "EEPRRLLCCCCSBB",
        "EEccccccccccBB",
        "EE#JJAAQQQQSBB",
        "EE#JJAAQQQQW..",
        "...JJAAQQQQ..."
      ],
      "doors": [
        { "x": 1, "y": 3, "dir": "e" },
        { "x": 4, "y": 2, "dir": "s" },
        { "x": 6, "y": 2, "dir": "s" },
        { "x": 8, "y": 2, "dir": "s" },
        { "x": 4, "y": 3, "dir": "s" },
        { "x": 5, "y": 3, "dir": "s" },
        { "x": 8, "y": 3, "dir": "s" },
        { "x": 11, "y": 3, "dir": "e" }
      ],
      "labels": [
        { "x": 12, "y": 3, "text": "Bridge" },
        { "x": 8, "y": 5, "text": "Crew quarters" }
      ]
    }
  ],
  "editor": { "symmetry": "mirror" }
}
```

Its stats should read: thrusters size 3 (10 cells), sensors 1 (2), power_plant 2 (6), power_dist 1 (2),
life_support 2 (4), jump_drive 2 (6), fuel_tank 1 (2), one cargo module size 3 (12 cells, 8 t), two size 1
hardpoints, 3 crew berths, 0 errors, 0 warnings.

## Done when

- The Linnet template loads, shows exactly the stats above and "READY".
- Erasing the door at `(11, 3, e)` gives the error "Bridge can't be reached from an airlock (add a door)".
- Painting over the engine room's stern column with `#` gives the stern error.
- Save, then open the saved file: the file is identical apart from `meta.modified`.
- A file with an extra unknown key (for example `"custom": {"a": 1}` at the top level) survives open and save.
- Mirror mode paints row `y` and row `beam_cells - 1 - y` together, including doors.
- A three-deck ship with a lift that lines up on all three decks shows no lift errors; moving the top deck's lift cell one square shows a lift error for it (and the rooms it
  served become unreachable).
