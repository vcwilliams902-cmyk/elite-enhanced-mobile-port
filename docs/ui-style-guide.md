# 2kSpace UI style guide: Coalition Civic-Industrial

Taken from the HTML prototype (`2kspace_coalition_ui_prototype.html`). Everything here lives in
`scripts/space_ui.gd` (`SpaceUI`): use its constants and builders, never a raw `Color(...)` in a screen.

## Palette

| Role | Constant | Hex |
|---|---|---|
| Page / rail background | `COL_BG_DARK` | #16181D (94%) |
| Panel | `COL_SURFACE` | #22262E |
| Raised panel, focused row | `COL_SURFACE_HI` | #2A2F39 |
| Inset well (stat cards, tracks) | `COL_WELL` / `COL_TRACK` | #16181D |
| Bevel border | `COL_BORDER` | #383E4A |
| Strong border | `COL_BORDER_HI` | #495162 |
| Primary: credits, buy, nav, focus | `COL_AMBER` | #F5A623 |
| Systems, shields, sell, good news | `COL_CYAN` / `COL_GREEN` | #2EC4B6 |
| Danger, damage, illegal, back | `COL_RED` | #E63946 |
| Caution | `COL_CORAL` | #EE7A34 |
| Text | `COL_TEXT` | #F1F3F5 |
| Body text | `COL_BODY` | #D0D5DD |
| Labels, hints | `COL_TEXT_DIM` | #9BA3B0 |
| Ink on a filled colour | `COL_INK` | #16181D |

There are three accents (amber, teal, vermilion). Green is the same teal, so "good" always reads the same way.

## Type

- Headers, labels, numbers and buttons: **Chakra Petch** bold, upper case. `make_label(..., true)` and buttons use it.
- Body text: **IBM Plex Sans**. `make_label(..., false)`.
- Numbers use tabular figures (`tnum`), so columns of prices don't jitter.
- Sizes: small-caps labels are at least 11 px, body text at least 14 px. That keeps screens legible at the
  Retroid Pocket 6's 854 x 480 logical size.
- Font files go in `assets/fonts/` (both are SIL Open Font License). Until they are there, the closest system fonts
  stand in.

## Shapes

- **Panel** (`TacticalPanel`, `make_panel_style`): obsidian fill, 1 px bevel border, a 1 px light line along the
  inner top edge, and a **5 px left anchor** in the panel's accent. Corners are clipped 14 px, top-left and/or
  bottom-right.
- **Well** (`make_stat_well`): an inset #16181D box with an 11 px dim label over a header-font value.
- **Tag / badge** (`make_badge`): a parallelogram slanted 16 degrees. Tags and pips only, never containers of body
  text.
- **Bars**: a dark track with flat segments. Shields are teal, hull is amber, fuel is slanted amber pips.

## Buttons and focus (controller first)

- At rest: panel fill, bevel border, accent left edge.
- Focused or hovered: raised fill, a **2 px accent border** and a thick accent left edge. It has to read from across
  a room.
- Primary (one per screen, e.g. LAUNCH, CONFIRM): solid accent fill with ink text.
- Disabled: #383E4A fill with dim text, and the reason is written on the button ("REQ TL 8", not just greyed out).

## Screen frame

Every full screen uses `TerminalShell`:
- **Top rail**: the screen title, a slanted context badge, a one-line subtitle, and on the right the credits block
  (amber anchor).
- **Body**: panels.
- **Bottom rail**: telemetry on the left, **prompt pills** on the right (`make_prompt`): A teal, B vermilion,
  X blue-grey, Y amber, LB/RB grey. Pills are buttons too, so a mouse can click them.
