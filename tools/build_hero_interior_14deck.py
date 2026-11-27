#!/usr/bin/env python3
"""
Compile the 14-deck Gemini-Class Corvette deckplan JSON into a playable Godot
BlockGrid blueprint (`data/blueprints/hero_interior_14deck.2kbp`) plus runtime
metadata (`data/deckplans/gemini_corvette_interior_meta.json`).

Coordinate mapping:
  - Blueprint `(X, Z)` in meters maps 1:1 to Godot `(X, Z)` (`+X` starboard,
    `-Z` dorsal/forward canopy, `+Z` ventral/aft).
  - Blueprint `0.50 m` grid cell `(ix, iz)` expands to `2 x 2` cells at
    `CELL_M = 0.25 m`.
  - Deck `d` (`1..14`) sits at `y = (d - 1) * 3.75 m` (`15` cells per deck:
    `y = fy - 1` floor slab, `y = fy .. fy + 13` interior (`3.50 m` clear),
    `y = fy + 14` ceiling/next-deck slab).

Usage:
  python3 tools/build_hero_interior_14deck.py
"""

from __future__ import annotations

import datetime
import json
import math
import os
from typing import Any

CELL_M = 0.25
DECK_CELLS_H = 15       # 15 * 0.25 = 3.75 m floor-to-floor
INTERIOR_CELLS_H = 14   # 14 * 0.25 = 3.50 m clear ceiling height
MAX_DECKS = 14          # Decks 1..14 (skip Deck 15 unpressurized nose cone)

DECKPLAN_JSON = "data/deckplans/gemini_corvette_deckplan.json"
OUT_2KBP = "data/blueprints/hero_interior_14deck.2kbp"
OUT_META = "data/deckplans/gemini_corvette_interior_meta.json"

# Exact unrotated prop cell sizes on 0.25 m grid (matching BlockKit.part_cells)
PROP_CELLS: dict[str, tuple[int, int, int]] = {
    "prop_stool": (2, 3, 2),
    "prop_cafe_chair": (2, 4, 2),
    "prop_cafe_chair_mustard": (2, 4, 2),
    "prop_cafe_table": (4, 4, 4),
    "prop_lounge_chair": (3, 6, 3),
    "prop_potted_plant": (4, 4, 3),
}

DEFAULT_SIZES: dict[str, tuple[int, int, int]] = {
    "brick_1x1": (1, 1, 1),
    "stairs_1x1": (1, 1, 1),
    "pillar_1x2": (1, 2, 1),
    "lcars_console": (2, 2, 1),
    "print_panel": (8, 1, 1),
    "light_panel": (2, 1, 2),
    "sign_panel": (4, 2, 1),
    "door": (2, 4, 1),
    "spawn": (1, 1, 1),
}

WALL_PALETTES = {
    1: ("pr_d1_wall", "pr_d1_wall2", "pr_d1_rib"),
    2: ("pr_d1_wall", "pr_d1_wall2", "pr_d1_rib"),
    3: ("pr_d1_wall", "pr_d1_wall2", "pr_d1_rib"),
    4: ("pr_d1_wall", "pr_d1_wall2", "pr_d1_rib"),
    5: ("pr_d1_wall", "pr_d1_wall2", "pr_d1_rib"),
    6: ("pr_d1_wall", "pr_d1_wall2", "pr_d1_rib"),
    7: ("pr_d3_wall", "pr_d3_wall2", "pr_d3_rib"),
    8: ("pr_d3_wall", "pr_d3_wall2", "pr_d3_rib"),
    9: ("pr_d3_wall", "pr_d3_wall2", "pr_d3_rib"),
    10: ("pr_d3_wall", "pr_d3_wall2", "pr_d3_rib"),
    11: ("pr_d3_wall", "pr_d3_wall2", "pr_d3_rib"),
    12: ("pr_d5_wall", "pr_d5_wall2", "pr_d5_rib"),
    13: ("pr_d5_wall", "pr_d5_wall2", "pr_d5_rib"),
    14: ("pr_d5_wall", "pr_d5_wall2", "pr_d5_rib"),
}


# ---------------------------------------------------------------------------
# Brick Builder with 3D Occupancy Guard
# ---------------------------------------------------------------------------

class GridBuilder:
    def __init__(self, name: str) -> None:
        self.name = name
        self.bricks: list[dict[str, Any]] = []
        self.occ: set[tuple[int, int, int]] = set()
        self.floor_cells: set[tuple[int, int, int]] = set()
        self.mat_counts: dict[str, int] = {}
        self.rejected: int = 0

    @staticmethod
    def rotated_span(size: tuple[int, int, int], rot_y: int) -> tuple[int, int, int]:
        sx, sy, sz = size
        if rot_y % 2 == 1:
            return (sz, sy, sx)
        return (sx, sy, sz)

    def is_free(self, ox: int, oy: int, oz: int, sx: int, sy: int, sz: int) -> bool:
        for y in range(oy, oy + sy):
            for z in range(oz, oz + sz):
                for x in range(ox, ox + sx):
                    if (x, y, z) in self.occ:
                        return False
        return True

    def place(
        self,
        ox: int,
        oy: int,
        oz: int,
        part: str,
        mat: str,
        size: tuple[int, int, int] | None = None,
        rot_y: int = 0,
        tilt_x: int = 0,
        props: dict[str, Any] | None = None,
        is_floor: bool = False,
        record_reject: bool = True,
    ) -> bool:
        if part in PROP_CELLS:
            eff_size = PROP_CELLS[part]
            write_size = False
        elif size is not None:
            eff_size = size
            write_size = (eff_size != DEFAULT_SIZES.get(part))
        else:
            eff_size = DEFAULT_SIZES.get(part, (1, 1, 1))
            write_size = False

        sp_x, sp_y, sp_z = self.rotated_span(eff_size, rot_y)
        if not self.is_free(ox, oy, oz, sp_x, sp_y, sp_z):
            if record_reject:
                self.rejected += 1
            return False

        for y in range(oy, oy + sp_y):
            for z in range(oz, oz + sp_z):
                for x in range(ox, ox + sp_x):
                    self.occ.add((x, y, z))
                    if is_floor:
                        self.floor_cells.add((x, y, z))

        entry: dict[str, Any] = {
            "part": part,
            "mat": mat,
            "origin": [int(ox), int(oy), int(oz)],
            "rot_y": int(rot_y % 4),
            "tilt_x": int(tilt_x % 4),
        }
        if write_size:
            entry["size"] = [int(eff_size[0]), int(eff_size[1]), int(eff_size[2])]
        if props:
            entry["props"] = dict(props)
        self.bricks.append(entry)
        mat_key = mat if mat else "prop"
        self.mat_counts[mat_key] = self.mat_counts.get(mat_key, 0) + (sp_x * sp_y * sp_z)
        return True

    def place_merged_layer(
        self,
        cells_mat: dict[tuple[int, int], str],
        y0: int,
        height: int = 1,
        is_floor: bool = False,
        record_reject: bool = True,
    ) -> None:
        """Greedy 2D maximal-rectangle merge over `(bx, bz) -> mat` into minimal brick_1x1 slabs."""
        by_mat: dict[str, set[tuple[int, int]]] = {}
        for pos, mat in cells_mat.items():
            by_mat.setdefault(mat, set()).add(pos)

        for mat, remaining in by_mat.items():
            while remaining:
                bx, bz = min(remaining, key=lambda p: (p[1], p[0]))
                # Expand X along bz
                w = 1
                while (bx + w, bz) in remaining and self.is_free(bx + w, y0, bz, 1, height, 1):
                    w += 1
                # Expand Z downward keeping full width w
                d = 1
                while True:
                    row_ok = all(
                        (bx + dx, bz + d) in remaining and self.is_free(bx + dx, y0, bz + d, 1, height, 1)
                        for dx in range(w)
                    )
                    if not row_ok:
                        break
                    d += 1
                if self.place(bx, y0, bz, "brick_1x1", mat, size=(w, height, d), is_floor=is_floor, record_reject=record_reject):
                    for dz in range(d):
                        for dx in range(w):
                            remaining.discard((bx + dx, bz + dz))
                else:
                    remaining.discard((bx, bz))

    def to_2kbp(self) -> dict[str, Any]:
        lo = [10**9, 10**9, 10**9]
        hi = [-10**9, -10**9, -10**9]
        for b in self.bricks:
            ox, oy, oz = b["origin"]
            p = b["part"]
            sz = tuple(b["size"]) if "size" in b else PROP_CELLS.get(p, DEFAULT_SIZES.get(p, (1, 1, 1)))
            sx, sy, sz_r = self.rotated_span(sz, b["rot_y"])
            lo[0] = min(lo[0], ox)
            lo[1] = min(lo[1], oy)
            lo[2] = min(lo[2], oz)
            hi[0] = max(hi[0], ox + sx)
            hi[1] = max(hi[1], oy + sy)
            hi[2] = max(hi[2], oz + sz_r)

        now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S")
        return {
            "format": "2kbp",
            "version": 1,
            "name": self.name,
            "kind": "ship",
            "cell_m": CELL_M,
            "bounds": {
                "origin": lo,
                "size": [hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]],
            },
            "stats": {
                "bricks": len(self.bricks),
                "mass": float(len(self.bricks) * 2.5),
                "thrust": 0.0,
                "materials": self.mat_counts,
            },
            "created": now,
            "modified": now,
            "grid": {
                "format": 2,
                "name": self.name,
                "cell_m": CELL_M,
                "spin_rpm": 0.0,
                "bricks": self.bricks,
            },
        }


# ---------------------------------------------------------------------------
# Layout Helpers
# ---------------------------------------------------------------------------

def bp_to_build_origin(ox_m: float, oz_m: float, ix: int, iz: int) -> tuple[int, int]:
    """Convert 0.50 m blueprint cell (ix, iz) into bottom-left 0.25 m cell (bx, bz) covering 2x2."""
    bx0 = round((ox_m + ix * 0.5) / CELL_M) - 1
    bz0 = round((oz_m + iz * 0.5) / CELL_M) - 1
    return bx0, bz0


def m_range_to_cells(a_m: float, b_m: float) -> tuple[int, int]:
    return round(a_m / CELL_M), round(b_m / CELL_M)


def room_floor_mat(deck_num: int, rid: int, rooms_by_id: dict[int, dict[str, Any]]) -> str:
    if rid == 0:
        return "pr_graphite" if deck_num <= 6 else "pr_rib_dk"
    rm = rooms_by_id.get(rid)
    if rm is None:
        return "pr_grate"
    fix = rm["fixture"]
    dept = rm["department"]
    if fix in ("head", "showers", "sickbay"):
        return "pr_terrazzo"
    if fix in ("turbolift", "main_stairs", "aux_stairs"):
        return "pr_steel_lt"
    if dept in ("engineering", "hangar", "utility", "locker"):
        return "pr_grate"
    if dept == "lounge":
        return "pr_lounge_floor"
    if dept in ("command", "science"):
        return "pr_carpet_bridge"
    if dept == "medical":
        return "pr_terrazzo"
    return "pr_carpet_teal"


def compute_shaft_box_cells(shaft_dict: dict[str, Any] | None) -> tuple[int, int, int, int] | None:
    if not shaft_dict:
        return None
    x0, x1 = m_range_to_cells(shaft_dict["x_range_m"][0], shaft_dict["x_range_m"][1])
    z0, z1 = m_range_to_cells(shaft_dict["z_range_m"][0], shaft_dict["z_range_m"][1])
    return (x0, x1, z0, z1)


def short_sign_text(name: str) -> str:
    rep = {
        "OBSERVATION LOUNGE": "TEN-FORWARD",
        "CREW MESS HALL": "CREW MESS",
        "GALLEY KITCHEN": "GALLEY",
        "SICKBAY & SURGICAL": "SICKBAY",
        "ASTROMETRICS LAB": "ASTROMETRICS",
        "XENO-BIO & CHEM LAB": "XENO-BIO LAB",
        "CAPTAIN QUARTERS": "CAPTAIN SUITE",
        "CONN & HELM BRIDGE": "BRIDGE",
        "BERTH A-1 AIRLOCK": "AIRLOCK A-1",
        "FLIGHT CONTROL BOOTH": "FLIGHT CTRL",
        "MAIN SHUTTLE BAY": "SHUTTLE BAY",
        "SHUTTLE BAY VOID (OPEN BELOW)": "HANGAR BAY",
        "SHUTTLE MAINT SHOP": "SHUTTLE MAINT",
        "WARP CORE CHAMBER": "WARP CORE",
        "WARP CORE ATRIUM (OPEN BELOW)": "CORE ATRIUM",
        "CREW HEAD & SHOWERS": "HEAD / SHOWER",
        "WATER RECLAMATION": "WATER RECLAM",
        "ATMOS & LIFE SUPPORT": "LIFE SUPPORT",
        "DAMAGE CONTROL HQ": "DAMAGE CTRL",
        "ORDNANCE MAGAZINE": "ORDNANCE MAG",
        "DRONE CONTROL BAY": "DRONE CTRL",
        "TACTICAL FIRE CTRL": "TACTICAL",
        "FAB & MACHINE SHOP": "FAB SHOP",
        "HYDROPONICS BAY": "HYDROPONICS",
        "SECURITY & BRIG": "SECURITY BRIG",
    }
    if name in rep:
        return rep[name]
    return name[:14]


def find_clear_spot(
    gb: GridBuilder,
    cell_set: set[tuple[int, int]],
    fy: int,
    w_cells: int,
    d_cells: int,
    h_cells: int,
    prefer_center: tuple[float, float] | None = None,
    require_floor: bool = True,
) -> tuple[int, int] | None:
    """Find a free (bx, bz) origin of size (w_cells x h_cells x d_cells) strictly inside cell_set."""
    if not cell_set:
        return None
    xs_c = sorted({x for x, _ in cell_set})
    zs_c = sorted({z for _, z in cell_set})
    if prefer_center is None:
        cx = 0.5 * (xs_c[0] + xs_c[-1])
        cz = 0.5 * (zs_c[0] + zs_c[-1])
    else:
        cx, cz = prefer_center

    candidates: list[tuple[float, int, int]] = []
    for bz in range(zs_c[0], zs_c[-1] - d_cells + 2):
        for bx in range(xs_c[0], xs_c[-1] - w_cells + 2):
            inside = all((bx + dx, bz + dz) in cell_set for dz in range(d_cells) for dx in range(w_cells))
            if not inside:
                continue
            if require_floor:
                has_fl = all((bx + dx, fy - 1, bz + dz) in gb.floor_cells for dz in range(d_cells) for dx in range(w_cells))
                if not has_fl:
                    continue
            if gb.is_free(bx, fy, bz, w_cells, h_cells, d_cells):
                dist = abs((bx + w_cells * 0.5) - cx) + abs((bz + d_cells * 0.5) - cz)
                candidates.append((dist, bx, bz))
    if not candidates:
        return None
    candidates.sort()
    return candidates[0][1], candidates[0][2]


# ---------------------------------------------------------------------------
# Per-Room Interior Furnishing
# ---------------------------------------------------------------------------

def furnish_shuttle_craft(gb: GridBuilder, cell_set: set[tuple[int, int]], fy: int, cx_b: int, cz_b: int) -> None:
    """Build a compact walkable-around Coalition Shuttlepod parked on the Deck 5 Shuttle Bay pad."""
    # Find largest clear 16x10 (4.0m x 2.5m) pad
    spot = find_clear_spot(gb, cell_set, fy, 16, 10, 7, (float(cx_b), float(cz_b)))
    if spot is None:
        spot = find_clear_spot(gb, cell_set, fy, 12, 8, 7, (float(cx_b), float(cz_b)))
        if spot is None:
            return
        sx, sz = spot
        # Smaller 3.0m x 2.0m shuttlecraft
        gb.place(sx + 1, fy, sz + 2, "brick_1x1", "pr_hs_dark", (10, 1, 4))
        gb.place(sx + 1, fy + 1, sz + 1, "brick_1x1", "pr_hs_silver", (9, 3, 6))
        gb.place(sx + 10, fy + 1, sz + 2, "brick_1x1", "glass_cyan", (2, 2, 4))
        gb.place(sx + 1, fy + 2, sz, "brick_1x1", "pr_hs_cobalt", (5, 1, 1))
        gb.place(sx + 1, fy + 2, sz + 7, "brick_1x1", "pr_hs_cobalt", (5, 1, 1))
        gb.place(sx, fy + 2, sz, "brick_1x1", "neon_red", (1, 1, 1))
        gb.place(sx, fy + 2, sz + 7, "brick_1x1", "neon_red", (1, 1, 1))
        return

    sx, sz = spot
    # Landing skids
    gb.place(sx + 3, fy, sz + 2, "brick_1x1", "pr_hs_dark", (9, 1, 1))
    gb.place(sx + 3, fy, sz + 7, "brick_1x1", "pr_hs_dark", (9, 1, 1))
    # Lower hull + upper ceramic cabin
    gb.place(sx + 2, fy + 1, sz + 2, "brick_1x1", "pr_hs_dark", (11, 1, 6))
    gb.place(sx + 2, fy + 2, sz + 2, "brick_1x1", "pr_hs_silver", (10, 3, 6))
    # Forward tapered nose + cockpit canopy
    gb.place(sx + 12, fy + 2, sz + 3, "brick_1x1", "glass_cyan", (2, 2, 4))
    gb.place(sx + 14, fy + 2, sz + 3, "brick_1x1", "pr_hs_dark", (1, 1, 4))
    gb.place(sx + 4, fy + 5, sz + 3, "brick_1x1", "pr_hs_cobalt", (6, 1, 4))
    # Twin outboard warp nacelles + glowing Bussard domes + blue impulse rear
    for n_z in (sz, sz + 8):
        gb.place(sx + 1, fy + 3, n_z, "brick_1x1", "pr_hs_silver", (7, 2, 2))
        gb.place(sx + 8, fy + 3, n_z, "brick_1x1", "neon_red", (1, 2, 2))
        gb.place(sx, fy + 3, n_z, "brick_1x1", "neon_cyan", (1, 2, 2))
    gb.place(sx + 1, fy + 2, sz + 4, "brick_1x1", "neon_cyan", (1, 2, 2))


def furnish_room(
    gb: GridBuilder,
    deck_num: int,
    rm: dict[str, Any],
    cell_set: set[tuple[int, int]],
    fy: int,
    door_keepout: set[tuple[int, int]],
    bridge_meta: dict[str, Any],
    stations: list[dict[str, Any]],
) -> None:
    """Populate functional, walkable 3D props inside a room strictly honoring door keepouts."""
    walkable = cell_set - door_keepout
    if not walkable:
        return
    fix = rm["fixture"]
    bx_list = [x for x, _ in cell_set]
    bz_list = [z for _, z in cell_set]
    bx0, bx1 = min(bx_list), max(bx_list)
    bz0, bz1 = min(bz_list), max(bz_list)
    cx_b = (bx0 + bx1) // 2
    cz_b = (bz0 + bz1) // 2
    cy_floor = float(fy) * CELL_M

    # --- Deck 1-2: Warp Core Chamber & Atrium ---
    if fix == "warp_core":
        # 2-deck tall pulsing Warp Core column spanning Decks 1 & 2 (fy .. fy + 28)!
        spot = find_clear_spot(gb, walkable, fy, 4, 4, 28, (float(cx_b), float(cz_b)))
        if spot:
            wx, wz = spot
            # Base plinth + containment collars + pulsing neon_core column
            gb.place(wx, fy, wz, "brick_1x1", "pr_graphite", (4, 2, 4))
            gb.place(wx, fy + 2, wz, "pillar_1x2", "neon_core", (4, 12, 4))
            gb.place(wx, fy + 14, wz, "brick_1x1", "pr_brass", (4, 2, 4))
            gb.place(wx, fy + 16, wz, "pillar_1x2", "neon_core", (4, 12, 4))
            gb.place(wx, fy + 28, wz, "brick_1x1", "pr_graphite", (4, 1, 4))
            bridge_meta["warp_core_pos"] = [
                round((wx + 2.0) * CELL_M, 2),
                round((fy + 15) * CELL_M, 2),
                round((wz + 2.0) * CELL_M, 2),
            ]
        # Engineering Situation Table on Deck 1
        tspot = find_clear_spot(gb, walkable, fy, 4, 2, 4, (float(cx_b), float(bz1 - 1)))
        if tspot:
            tx, tz = tspot
            gb.place(tx, fy, tz, "brick_1x1", "pr_rib_dk", (4, 3, 2))
            gb.place(tx, fy + 3, tz, "print_panel", "pr_black", (4, 1, 2), props={"sheet": "ship_screen", "cell": "reactor"})
            stations.append({
                "id": "eng_pool",
                "label": "ENGINEERING SITUATION TABLE\n[E] Warp Core, Repairs & Outfitting",
                "pos": [round((tx + 2) * CELL_M, 2), round(cy_floor + 1.0, 2), round((tz + 1) * CELL_M, 2)],
                "radius": 2.8,
            })
        return

    if fix == "core_void":
        return

    # --- Deck 2 Upper Engineering Control Console (next to Core Atrium) ---
    if deck_num == 2 and rm["name"] == "ALCUBIERRE COUPLER":
        cspot = find_clear_spot(gb, walkable, fy, 4, 2, 4, (float(bx0 + 4), float(cz_b)))
        if cspot:
            tx, tz = cspot
            gb.place(tx, fy, tz, "lcars_console", "lcars_amber", (4, 3, 2), rot_y=0)
            stations.append({
                "id": "eng_pool",
                "label": "UPPER ENGINEERING CORE CONTROL\n[E] Warp Core, Repairs & Outfitting",
                "pos": [round((tx + 2) * CELL_M, 2), round(cy_floor + 1.0, 2), round((tz + 1) * CELL_M, 2)],
                "radius": 2.8,
            })
        return

    # --- Deck 5: Main Shuttle Bay ---
    if fix == "shuttle_bay":
        furnish_shuttle_craft(gb, walkable, fy, cx_b, cz_b)
        return

    # --- Deck 14: Command Bridge ---
    if fix == "bridge":
        # Center Captain's Chair around X = -0.75 m (-3 cells), Z = +0.25 m facing dorsal (-Z) canopy glass!
        chair_x, chair_z = -4, 0
        spot = find_clear_spot(gb, walkable, fy, 6, 6, 8, (-2.0, 0.0))
        if spot:
            sx, sz = spot
            chair_x = sx + 2
            chair_z = sz + 2
        # Build Captain's Chair facing -Z (north toward canopy)
        gb.place(chair_x, fy, chair_z, "brick_1x1", "pr_steel_lt", (2, 1, 2))
        gb.place(chair_x, fy + 1, chair_z, "brick_1x1", "pr_burgundy", (2, 1, 2))
        gb.place(chair_x, fy + 2, chair_z + 1, "brick_1x1", "pr_burgundy", (2, 2, 1))
        # Helm & Ops LCARS consoles in front of Captain's Chair (-Z), near dorsal canopy (-2.75 m)
        helm_spot = find_clear_spot(gb, walkable, fy, 6, 2, 4, (float(chair_x), float(chair_z - 7)))
        if helm_spot:
            hx, hz = helm_spot
            gb.place(hx, fy, hz, "lcars_console", "lcars_amber", (4, 3, 2), rot_y=2)
            gb.place(hx + 4, fy, hz, "print_panel", "pr_black", (2, 3, 1), rot_y=2, props={"sheet": "ship_screen", "cell": "nav"})
        # Tactical console tucked on far starboard flank so center sightline to canopy stays open
        tac_spot = find_clear_spot(gb, walkable, fy, 2, 4, 4, (float(bx1 - 1), float(cz_b + 1)))
        if tac_spot:
            tx, tz = tac_spot
            gb.place(tx, fy, tz, "lcars_console", "lcars_amber", (4, 3, 2), rot_y=1)
            stations.append({
                "id": "bridge_aft_lcars",
                "label": "BRIDGE TACTICAL & SYSTEMS STATION\n[E] Ship Systems & Hardpoint Outfitting",
                "pos": [round((tx + 1) * CELL_M, 2), round(cy_floor + 1.0, 2), round((tz + 2) * CELL_M, 2)],
                "radius": 2.6,
            })

        chair_wx = (chair_x + 1.0) * CELL_M
        chair_wz = (chair_z + 1.0) * CELL_M
        # Stand beside chair where floor is open
        stand_spot = find_clear_spot(gb, walkable, fy, 3, 3, 8, (float(chair_x + 4), float(chair_z + 1)))
        if stand_spot:
            st_wx = (stand_spot[0] + 1.5) * CELL_M
            st_wz = (stand_spot[1] + 1.5) * CELL_M
        else:
            st_wx = chair_wx + 1.0
            st_wz = chair_wz + 0.5

        bridge_meta["bridge_anchor"] = {
            "bridge_deck": deck_num,
            "eye": [round(chair_wx, 2), round(cy_floor + 1.36, 2), round(chair_wz - 0.08, 2)],
            "stand_pos": [round(st_wx, 2), round(cy_floor + 0.15, 2), round(st_wz, 2)],
            "screen_pos": [round(chair_wx, 2), round(cy_floor + 2.05, 2), round(max(-2.40, chair_wz - 2.35), 2)],
            "radar_pos": [round(chair_wx, 2), round(cy_floor + 1.05, 2), round(chair_wz - 1.35, 2)],
            "starmap_pos": [round(chair_wx, 2), round(cy_floor + 1.02, 2), round(chair_wz - 1.30, 2)],
        }
        stations.append({
            "id": "captain_chair",
            "label": "CAPTAIN'S CHAIR\n[E] Take the Helm",
            "pos": [round(chair_wx, 2), round(cy_floor + 0.30, 2), round(chair_wz, 2)],
            "radius": 1.65,
        })
        stations.append({
            "id": "bridge_helm",
            "label": "BRIDGE CONN & OPS CONSOLE\n[E] Star Chart, Course Plotter & Launch",
            "pos": [round(chair_wx, 2), round(cy_floor + 1.0, 2), round(chair_wz - 1.6, 2)],
            "radius": 2.8,
        })
        return

    # --- Heads & Showers ---
    if fix in ("head", "showers"):
        # Toilet stall + sink vanity + optional shower tray
        spot = find_clear_spot(gb, walkable, fy, 4, 3, 6, (float(bx0 + 2), float(bz0 + 2)))
        if spot:
            tx, tz = spot
            gb.place(tx, fy, tz, "brick_1x1", "pr_white", (2, 2, 2))
            gb.place(tx, fy + 2, tz, "brick_1x1", "pr_white", (2, 2, 1))
            gb.place(tx + 2, fy, tz, "brick_1x1", "pr_steel_lt", (2, 3, 2))
        if fix == "showers":
            sspot = find_clear_spot(gb, walkable, fy, 4, 4, 8, (float(bx1 - 2), float(bz1 - 2)))
            if sspot:
                sx, sz = sspot
                gb.place(sx, fy, sz, "brick_1x1", "pr_pool", (3, 1, 3))
                gb.place(sx + 3, fy, sz, "brick_1x1", "pr_white", (1, 8, 3))
        return

    # --- Enlisted Crew Berthing & Officer Cabins ---
    if fix in ("bunk2", "bunk4", "officer_cabin"):
        bspot = find_clear_spot(gb, walkable, fy, 6, 3, 8, (float(bx0 + 3), float(bz0 + 2)))
        if bspot:
            kx, kz = bspot
            # Lower bunk
            gb.place(kx, fy, kz, "brick_1x1", "pr_steel", (6, 1, 3))
            gb.place(kx, fy + 1, kz, "brick_1x1", "pr_blanket", (5, 1, 3))
            gb.place(kx + 5, fy + 1, kz, "brick_1x1", "pr_sheet", (1, 1, 3))
            if fix in ("bunk2", "bunk4"):
                # Upper bunk + ladder posts
                gb.place(kx, fy + 4, kz, "brick_1x1", "pr_steel", (6, 1, 3))
                gb.place(kx, fy + 5, kz, "brick_1x1", "pr_blanket", (5, 1, 3))
                gb.place(kx + 5, fy + 5, kz, "brick_1x1", "pr_sheet", (1, 1, 3))
        dspot = find_clear_spot(gb, walkable, fy, 4, 2, 5, (float(bx1 - 2), float(cz_b)))
        if dspot:
            dx, dz = dspot
            gb.place(dx, fy, dz, "brick_1x1", "pr_walnut", (4, 3, 2))
            gb.place(dx, fy + 3, dz, "print_panel", "pr_black", (2, 1, 1), props={"sheet": "ship_screen", "cell": "systems"})
        cspot = find_clear_spot(gb, walkable, fy, 2, 2, 4, (float(bx1 - 2), float(cz_b + 3)))
        if cspot:
            gb.place(cspot[0], fy, cspot[1], "prop_cafe_chair", "", rot_y=0)
        if fix == "officer_cabin" and rm["name"] == "CAPTAIN QUARTERS":
            stations.append({
                "id": "capt_codex",
                "label": "CAPTAIN'S QUARTERS DESK\n[E] Ship Log, Crew & DCT Codex",
                "pos": [round((bx1 - 2) * CELL_M, 2), round(cy_floor + 1.0, 2), round(cz_b * CELL_M, 2)],
                "radius": 2.8,
            })
        return

    # --- Sickbay ---
    if fix == "sickbay":
        for bi in range(3):
            bspot = find_clear_spot(gb, walkable, fy, 3, 6, 6, (float(bx0 + 3 + bi * 5), float(cz_b)))
            if bspot:
                kx, kz = bspot
                gb.place(kx, fy, kz, "brick_1x1", "pr_steel_lt", (3, 2, 6))
                gb.place(kx, fy + 2, kz, "brick_1x1", "pr_sheet", (3, 1, 5))
                gb.place(kx, fy + 2, kz + 5, "brick_1x1", "pr_white", (3, 1, 1))
                gb.place(kx, fy + 4, kz, "print_panel", "pr_black", (3, 2, 1), props={"sheet": "ship_screen", "cell": "bio"})
        stations.append({
            "id": "capt_codex",
            "label": "SICKBAY MEDICAL TERMINAL\n[E] Ship Log, Crew Vitals & DCT Codex",
            "pos": [round(cx_b * CELL_M, 2), round(cy_floor + 1.0, 2), round(cz_b * CELL_M, 2)],
            "radius": 2.8,
        })
        return

    # --- Ten-Forward Observation Lounge & Mess Hall ---
    if fix in ("lounge", "mess"):
        if fix == "lounge":
            # Curved/straight Ten-Forward replicator bar + bar stools
            bspot = find_clear_spot(gb, walkable, fy, 8, 2, 4, (float(cx_b), float(bz1 - 3)))
            if bspot:
                bx, bz = bspot
                gb.place(bx, fy, bz, "brick_1x1", "pr_walnut_dk", (8, 3, 2))
                gb.place(bx, fy + 3, bz, "brick_1x1", "pr_walnut", (8, 1, 2))
                for sx_off in (1, 4, 6):
                    gb.place(bx + sx_off, fy, bz - 3, "prop_stool", "")
            stations.append({
                "id": "lounge_bbs",
                "label": "TEN-FORWARD OPS & BBS TABLE\n[E] Coalition Contracts & Replicator",
                "pos": [round(cx_b * CELL_M, 2), round(cy_floor + 1.0, 2), round(cz_b * CELL_M, 2)],
                "radius": 3.0,
            })
        for ti in range(2):
            tspot = find_clear_spot(gb, walkable, fy, 4, 4, 4, (float(bx0 + 4 + ti * 8), float(cz_b)))
            if tspot:
                tx, tz = tspot
                gb.place(tx, fy, tz, "prop_cafe_table", "")
                gb.place(tx - 2, fy, tz + 1, "prop_cafe_chair", "", rot_y=3)
                gb.place(tx + 4, fy, tz + 1, "prop_cafe_chair_mustard", "", rot_y=1)
        pspot = find_clear_spot(gb, walkable, fy, 4, 3, 5, (float(bx0 + 2), float(bz0 + 2)))
        if pspot:
            gb.place(pspot[0], fy, pspot[1], "prop_potted_plant", "")
        return

    # --- Astrometrics & Briefing ---
    if fix in ("astrometrics", "briefing"):
        hspot = find_clear_spot(gb, walkable, fy, 4, 4, 5, (float(cx_b), float(cz_b)))
        if hspot:
            hx, hz = hspot
            gb.place(hx, fy, hz, "pillar_1x2", "pr_rib_dk", (4, 3, 4))
            gb.place(hx + 1, fy + 3, hz + 1, "brick_1x1", "neon_cyan", (2, 1, 2))
        return

    # --- Hydroponics Bay ---
    if fix == "hydroponics":
        for bi in range(2):
            gspot = find_clear_spot(gb, walkable, fy, 5, 3, 5, (float(bx0 + 3 + bi * 7), float(cz_b)))
            if gspot:
                gx, gz = gspot
                gb.place(gx, fy, gz, "brick_1x1", "pr_steel_lt", (5, 2, 3))
                gb.place(gx, fy + 2, gz, "brick_1x1", "pr_leaf", (5, 2, 3))
                gb.place(gx + 1, fy + 7, gz + 1, "brick_1x1", "neon_green", (3, 1, 1))
        return

    # --- Security & Brig ---
    if fix == "brig":
        bspot = find_clear_spot(gb, walkable, fy, 6, 4, 10, (float(cx_b), float(bz0 + 2)))
        if bspot:
            kx, kz = bspot
            gb.place(kx, fy, kz, "brick_1x1", "pr_steel", (5, 1, 3))
            gb.place(kx, fy, kz + 3, "brick_1x1", "pr_rib_dk", (1, 10, 1))
            gb.place(kx + 2, fy, kz + 3, "brick_1x1", "neon_amber", (1, 10, 1))
            gb.place(kx + 4, fy, kz + 3, "brick_1x1", "pr_rib_dk", (1, 10, 1))
        return

    # --- Cargo Hold & Manifest ---
    if fix == "cargo":
        if rm["name"] == "MAIN CARGO HOLD":
            bridge_meta["cargo_crate_origin"] = [round(cx_b * CELL_M, 2), round(cy_floor, 2), round(cz_b * CELL_M, 2)]
        for ci in range(2):
            cspot = find_clear_spot(gb, walkable, fy, 4, 4, 5, (float(bx0 + 3 + ci * 6), float(bz0 + 2)))
            if cspot:
                kx, kz = cspot
                mat_c = "pr_bluecase" if (ci + deck_num) % 2 == 0 else "pr_orange"
                gb.place(kx, fy, kz, "brick_1x1", mat_c, (3, 3, 3))
                gb.place(kx, fy + 3, kz, "brick_1x1", "pr_hazard", (3, 1, 3))
        return

    # --- Airlock (Deck 6) & Manifest (Cargo Deck 4) ---
    if fix == "airlock":
        bridge_meta["airlock_spawn"] = [round(cx_b * CELL_M, 2), round(cy_floor + 0.15, 2), round(cz_b * CELL_M, 2)]
        stations.append({
            "id": "airlock_exit",
            "label": "STARBOARD AIRLOCK // BERTH A-1\n[E] Step Out to Promenade",
            "pos": [round((bx1 - 1) * CELL_M, 2), round(cy_floor + 1.2, 2), round(cz_b * CELL_M, 2)],
            "radius": 3.0,
        })
        # Hazard framing around starboard airlock bulkhead
        aspot = find_clear_spot(gb, walkable, fy, 2, 4, 6, (float(bx1 - 1), float(cz_b)))
        if aspot:
            gb.place(aspot[0], fy, aspot[1], "brick_1x1", "pr_hazard", (1, 1, 4), record_reject=False)
            gb.place(aspot[0], fy + 1, aspot[1], "print_panel", "pr_black", (1, 3, 4), rot_y=1, props={"sheet": "ship_detail", "cell": "door"}, record_reject=False)
        return

    if fix in ("tactical", "drone_ctrl", "flight_ctrl", "computer", "lab", "galley", "workshop", "eps", "lifesupport"):
        cell_name = {
            "tactical": "tactical",
            "drone_ctrl": "comms",
            "flight_ctrl": "nav",
            "computer": "systems",
            "lab": "bio",
            "galley": "galley",
            "workshop": "systems",
            "eps": "reactor",
            "lifesupport": "systems",
        }.get(fix, "systems")
        cspot = find_clear_spot(gb, walkable, fy, 4, 2, 4, (float(cx_b), float(cz_b)))
        if cspot:
            cx0, cz0 = cspot
            if fix == "lifesupport":
                gb.place(cx0, fy, cz0, "pillar_1x2", "pr_pool", (2, 10, 2))
                gb.place(cx0 + 2, fy, cz0, "pillar_1x2", "pr_steel_lt", (2, 8, 2))
            elif fix == "eps":
                gb.place(cx0, fy, cz0, "brick_1x1", "pr_graphite", (4, 6, 2))
                gb.place(cx0 + 1, fy + 6, cz0, "brick_1x1", "neon_amber", (2, 1, 2))
            elif fix == "computer":
                gb.place(cx0, fy, cz0, "brick_1x1", "pr_black", (4, 10, 2))
                gb.place(cx0 + 1, fy + 2, cz0, "brick_1x1", "neon_cyan", (2, 6, 1))
            else:
                gb.place(cx0, fy, cz0, "lcars_console", "lcars_amber", (4, 3, 2))
                gb.place(cx0, fy + 3, cz0, "print_panel", "pr_black", (4, 2, 1), props={"sheet": "ship_screen", "cell": cell_name})
            if deck_num == 4 and rm["name"] == "MANIFEST OFFICE":
                stations.append({
                    "id": "cargo_trade",
                    "label": "CARGO BAY MANIFEST CONSOLE\n[E] Commodities Market & Hold",
                    "pos": [round((cx0 + 2) * CELL_M, 2), round(cy_floor + 1.0, 2), round((cz0 + 1) * CELL_M, 2)],
                    "radius": 2.8,
                })


# ---------------------------------------------------------------------------
# Main 14-Deck Compiler
# ---------------------------------------------------------------------------

def main() -> None:
    with open(DECKPLAN_JSON, "r", encoding="utf-8") as f:
        plan = json.load(f)

    decks = [d for d in plan["decks"] if int(d["deck"]) <= MAX_DECKS]
    decks.sort(key=lambda d: int(d["deck"]))
    shafts_m = plan["vertical_shafts"]
    tl_box = compute_shaft_box_cells(shafts_m.get("turbolift"))
    ms_box = compute_shaft_box_cells(shafts_m.get("main_stairs"))
    aux_box = compute_shaft_box_cells(shafts_m.get("aux_stairs"))
    wet_box = compute_shaft_box_cells(shafts_m.get("wet_riser"))
    aux_decks_set = set(shafts_m.get("aux_decks", []))
    wet_decks_set = set(shafts_m.get("wet_decks", []))

    gb = GridBuilder("Hero Interior 14Deck")

    # Build expanded 0.25 m room-id lookup per deck first so floor/ceiling/wall/stair logic sees neighbors
    deck_cells: dict[int, dict[tuple[int, int], int]] = {}
    deck_rooms_by_id: dict[int, dict[int, dict[str, Any]]] = {}
    deck_room_cells: dict[int, dict[int, set[tuple[int, int]]]] = {}

    for dk in decks:
        dn = int(dk["deck"])
        ox_m, oz_m = dk["grid_origin_m"]
        g2d = dk["grid"]
        rmap: dict[tuple[int, int], int] = {}
        rcells: dict[int, set[tuple[int, int]]] = {}
        rbyid = {int(r["id"]): r for r in dk["rooms"]}
        for iz, row in enumerate(g2d):
            for ix, val in enumerate(row):
                if val < 0:
                    continue
                bx0, bz0 = bp_to_build_origin(ox_m, oz_m, ix, iz)
                for dz in range(2):
                    for dx in range(2):
                        pos = (bx0 + dx, bz0 + dz)
                        rmap[pos] = int(val)
                        rcells.setdefault(int(val), set()).add(pos)
        deck_cells[dn] = rmap
        deck_rooms_by_id[dn] = rbyid
        deck_room_cells[dn] = rcells

    meta_spawns: dict[str, list[float]] = {}
    meta_titles: dict[str, str] = {}
    meta_hull_y: list[float] = []
    meta_lights: list[dict[str, Any]] = []
    meta_stations: list[dict[str, Any]] = []
    bridge_meta: dict[str, Any] = {}
    world_scale = float(plan.get("world_scale", 2.60))

    for dk in decks:
        dn = int(dk["deck"])
        fy = (dn - 1) * DECK_CELLS_H
        cy_floor = fy * CELL_M
        rmap = deck_cells[dn]
        rbyid = deck_rooms_by_id[dn]
        rcells = deck_room_cells[dn]
        meta_titles[str(dn)] = f"DECK {dn:02d}: {dk['title']}"
        meta_hull_y.append(round(float(dk["y_min_m"]) / world_scale, 4))

        # Find special shaft/void room IDs on this deck
        def find_rid_by_fix(fx: str) -> int | None:
            for rk, rv in rbyid.items():
                if rv["fixture"] == fx:
                    return rk
            return None

        rid_tl = find_rid_by_fix("turbolift")
        rid_ms = find_rid_by_fix("main_stairs")
        rid_aux = find_rid_by_fix("aux_stairs")
        rid_wet = find_rid_by_fix("wet_riser")
        rid_void = find_rid_by_fix("hangar_void") or find_rid_by_fix("core_void")

        # --- 1. Floor Slabs (y = fy - 1), leaving shafts & multi-deck voids OPEN ---
        floor_mats: dict[tuple[int, int], str] = {}
        for pos, rid in rmap.items():
            if rid == rid_void:
                continue  # 2-deck open void!
            if rid == rid_tl and dn > 1:
                continue  # continuous turbolift shaft!
            if rid == rid_ms and dn > 1 and ms_box is not None:
                # Keep Left Landing (4 cells = 1.0m wide) solid, leave Flight+Mid-landing (lx >= 4) OPEN!
                if pos[0] >= ms_box[0] + 4:
                    continue
            if rid == rid_aux and dn > 2 and aux_box is not None:
                if pos[0] >= aux_box[0] + 4:
                    continue
            floor_mats[pos] = room_floor_mat(dn, rid, rbyid)
        gb.place_merged_layer(floor_mats, fy - 1, height=1, is_floor=True)

        # --- 2. Overhang Ceiling Cap (y = fy + 14) where Deck d+1 doesn't cover Deck d ---
        next_rmap = deck_cells.get(dn + 1, {})
        cap_mats: dict[tuple[int, int], str] = {}
        _, _, rib_mat = WALL_PALETTES[dn]
        for pos in rmap:
            if dn == MAX_DECKS or pos not in next_rmap:
                cap_mats[pos] = rib_mat
        gb.place_merged_layer(cap_mats, fy + INTERIOR_CELLS_H, height=1, is_floor=False)

        # --- 3. Wet Riser Sealed Chase (Decks 2..13) ---
        if rid_wet is not None and wet_box is not None:
            wx0, wx1, wz0, wz1 = wet_box
            gb.place(wx0, fy, wz0, "brick_1x1", "pr_d1_rib", (wx1 - wx0, INTERIOR_CELLS_H, wz1 - wz0))

        # --- 4. Companionway Stairwells (Main Stairs D1..D13, Aux Stairs D2..D11) ---
        def build_stairwell(box: tuple[int, int, int, int]) -> None:
            sx0, sx1, sz0, sz1 = box
            w_tot = sx1 - sx0
            d_tot = sz1 - sz0
            if w_tot >= 14 and d_tot >= 8:
                # U-turn companionway: 4-cell Left Landing, 6-cell Flights, 4-cell Mid-Landing
                # Flight 1 (south lane lz in [4..8)): rises -X -> +X (rot_y=3), 7 cells tall (1.75m)
                gb.place(sx0 + 4, fy, sz0 + 4, "stairs_1x1", "pr_grate", size=(4, 7, 6), rot_y=3)
                # Mid-Landing at right end (lx in [10..14)): top at fy + 7
                gb.place(sx0 + 10, fy + 6, sz0, "brick_1x1", "pr_steel_lt", size=(4, 1, 8), is_floor=True)
                # Flight 2 (north lane lz in [0..4)): rises +X -> -X (rot_y=1), 8 cells tall (2.00m) -> arrives at fy+15!
                gb.place(sx0 + 4, fy + 7, sz0, "stairs_1x1", "pr_grate", size=(4, 8, 6), rot_y=1)
            else:
                # Straight flight fallback
                gb.place(sx0 + 4, fy, sz0, "stairs_1x1", "pr_grate", size=(d_tot, DECK_CELLS_H, max(4, w_tot - 4)), rot_y=3)

        if dn < MAX_DECKS and ms_box is not None and rid_ms is not None:
            build_stairwell(ms_box)
        if dn in aux_decks_set and (dn + 1) in aux_decks_set and aux_box is not None and rid_aux is not None:
            build_stairwell(aux_box)

        # --- 5. Outer Perimeter Walls (1 cell outside hab_mask) & Live Windows (`pr_glass`) ---
        wall_mat, wall2_mat, rib_mat = WALL_PALETTES[dn]
        win_spans = dk.get("win_spans", []) + dk.get("canopy_spans", [])
        outer_wall_cols: dict[tuple[int, int], tuple[str, bool]] = {}  # (bx, bz) -> (mat, is_dorsal_glass)

        for (bx, bz), rid in rmap.items():
            for dx, dz, is_north in ((0, -1, True), (0, 1, False), (-1, 0, False), (1, 0, False)):
                nb_pos = (bx + dx, bz + dz)
                if nb_pos in rmap:
                    continue
                if nb_pos in outer_wall_cols:
                    continue
                x_m = (nb_pos[0] + 0.5) * CELL_M
                has_gl = False
                if is_north:
                    rm_adj = rbyid.get(rid)
                    if dn == 14 and -2.25 <= x_m <= 4.25:
                        has_gl = True
                    elif 6 <= dn <= 12 and rm_adj is not None and not rm_adj["is_shaft"] and not rm_adj["is_void"]:
                        has_gl = True
                # Keep glass in rhythmic bays (5 cells glass, 2 cells rib) so walls read crisply
                if has_gl and (nb_pos[0] % 7 in (0, 1)):
                    has_gl = False
                is_rib = (nb_pos[0] % 8 == 0) or (nb_pos[1] % 8 == 0)
                outer_wall_cols[nb_pos] = (rib_mat if is_rib else wall_mat, has_gl)

        # Fill outer corner pixels so no diagonal corner slits appear
        extra_corners: dict[tuple[int, int], tuple[str, bool]] = {}
        for (bx, bz) in rmap:
            for dx, dz in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
                cpos = (bx + dx, bz + dz)
                if cpos not in rmap and cpos not in outer_wall_cols:
                    if (bx + dx, bz) in outer_wall_cols or (bx, bz + dz) in outer_wall_cols:
                        extra_corners[cpos] = (rib_mat, False)
        outer_wall_cols.update(extra_corners)

        # Emit outer wall segments by height band (sill 0..3, window/wall 4..10, lintel 11..13)
        band_low: dict[tuple[int, int], str] = {}
        band_mid: dict[tuple[int, int], str] = {}
        band_top: dict[tuple[int, int], str] = {}
        for pos, (wmat, is_gl) in outer_wall_cols.items():
            band_low[pos] = rib_mat if wmat == rib_mat else wall2_mat
            band_mid[pos] = "pr_glass" if is_gl else wmat
            band_top[pos] = rib_mat
        gb.place_merged_layer(band_low, fy, height=4)
        gb.place_merged_layer(band_mid, fy + 4, height=6)
        gb.place_merged_layer(band_top, fy + 10, height=4)

        # --- 6. Interior Bulkhead Walls, Railings & Sliding Doors ---
        # Compute interior wall cells on the non-corridor/non-shaft room side of every (a != b) boundary
        door_centers: list[tuple[int, int, str, int, int]] = []
        for dr in dk["doors"]:
            dx_c = round(float(dr["x_m"]) / CELL_M)
            dz_c = round(float(dr["z_m"]) / CELL_M)
            door_centers.append((dx_c, dz_c, str(dr["orientation"]), int(dr["connects"][0]), int(dr["connects"][1])))

        door_keepout: set[tuple[int, int]] = set()
        # Reserve doorway clear cells around Turbolift south entrance and Stairs Left Landing south entrance
        if tl_box is not None and rid_tl is not None:
            tx0, tx1, tz0, tz1 = tl_box
            tcx = (tx0 + tx1) // 2
            for wx in range(tcx - 2, tcx + 2):
                for wz in range(tz1 - 2, tz1 + 3):
                    door_keepout.add((wx, wz))
            # Turbolift neon guide strips in dorsal corners + deck sign
            gb.place(tx0, fy, tz0, "brick_1x1", "neon_cyan", (1, INTERIOR_CELLS_H, 1))
            gb.place(tx1 - 1, fy, tz0, "brick_1x1", "neon_cyan", (1, INTERIOR_CELLS_H, 1))
            gb.place(tcx - 2, fy + 10, tz1, "sign_panel", rib_mat, (4, 2, 1), rot_y=0,
                     props={"text": f"TL D{dn:02d}", "color": "blue"})
            meta_stations.append({
                "id": "turbolift",
                "label": f"PORT TURBOLIFT SPINE (DECK {dn})\n[E] Select Deck  |  [ / ] Step Deck",
                "pos": [round((tcx) * CELL_M, 2), round(cy_floor + 1.2, 2), round((tz1 + 1) * CELL_M, 2)],
                "radius": 2.4,
            })

        for st_box, rid_s in ((ms_box, rid_ms), (aux_box, rid_aux)):
            if st_box is not None and rid_s is not None:
                sx0, _, _, sz1 = st_box
                for wx in range(sx0, sx0 + 4):
                    for wz in range(sz1 - 2, sz1 + 3):
                        door_keepout.add((wx, wz))

        # Collect interior wall segments (pos -> ("full"|"rail"|"door_h"|"door_v"|"open", wall_mat))
        int_walls: dict[tuple[int, int], str] = {}
        railing_cells: set[tuple[int, int]] = set()
        open_doorway_cells: set[tuple[int, int]] = set()
        placed_doors: set[tuple[int, int]] = set()

        def is_shaft_id(rid_v: int) -> bool:
            return rid_v in (rid_tl, rid_ms, rid_aux, rid_wet)

        # For every boundary between two differing >= 0 cells, choose the wall-owning cell
        for (bx, bz), a in list(rmap.items()):
            for dx, dz in ((0, 1), (1, 0)):
                nb = (bx + dx, bz + dz)
                if nb not in rmap:
                    continue
                b = rmap[nb]
                if a == b:
                    continue

                # Determine which cell owns the wall: shafts NEVER lose interior cells; corridor stays clear vs rooms!
                if is_shaft_id(a) and not is_shaft_id(b):
                    wall_pos, other_pos, owner_id, other_id = nb, (bx, bz), b, a
                elif is_shaft_id(b) and not is_shaft_id(a):
                    wall_pos, other_pos, owner_id, other_id = (bx, bz), nb, a, b
                elif a == 0:
                    wall_pos, other_pos, owner_id, other_id = nb, (bx, bz), b, a
                elif b == 0:
                    wall_pos, other_pos, owner_id, other_id = (bx, bz), nb, a, b
                else:
                    # Two rooms: non-void side owns wall; else larger ID
                    if a == rid_void:
                        wall_pos, other_pos, owner_id, other_id = nb, (bx, bz), b, a
                    elif b == rid_void:
                        wall_pos, other_pos, owner_id, other_id = (bx, bz), nb, a, b
                    elif a > b:
                        wall_pos, other_pos, owner_id, other_id = (bx, bz), nb, a, b
                    else:
                        wall_pos, other_pos, owner_id, other_id = nb, (bx, bz), b, a

                # Void railings (Deck 6 Shuttle Bay mezzanine / Deck 2 Warp Core atrium)
                if rid_void is not None and (owner_id == rid_void or other_id == rid_void):
                    railing_cells.add(wall_pos)
                    continue

                # Turbolift & Stairwell doorways: open chest-height pass-throughs
                if rid_tl is not None and (owner_id == rid_tl or other_id == rid_tl):
                    tx0, tx1, _, tz1 = tl_box
                    tcx = (tx0 + tx1) // 2
                    if wall_pos[1] == tz1 and (tcx - 2 <= wall_pos[0] < tcx + 2):
                        open_doorway_cells.add(wall_pos)
                        continue
                if rid_ms is not None and (owner_id == rid_ms or other_id == rid_ms) and ms_box is not None:
                    sx0, _, _, sz1 = ms_box
                    if wall_pos[1] == sz1 and (sx0 <= wall_pos[0] < sx0 + 4):
                        open_doorway_cells.add(wall_pos)
                        continue
                if rid_aux is not None and (owner_id == rid_aux or other_id == rid_aux) and aux_box is not None:
                    ax0, _, _, az1 = aux_box
                    if wall_pos[1] == az1 and (ax0 <= wall_pos[0] < ax0 + 4):
                        open_doorway_cells.add(wall_pos)
                        continue

                # Regular partition wall
                if wall_pos not in open_doorway_cells:
                    int_walls[wall_pos] = wall_mat

        # Cut doorways & place sliding doors along `door_centers`
        for dx_c, dz_c, orient, ca, cb in door_centers:
            if rid_tl in (ca, cb) or rid_ms in (ca, cb) or rid_aux in (ca, cb) or rid_wet in (ca, cb) or rid_void in (ca, cb):
                continue
            # Find the closest wall cell in int_walls near (dx_c, dz_c) belonging to pair (ca, cb)
            best_w = None
            best_d = 1e9
            for wx, wz in int_walls:
                dist = abs(wx - dx_c) + abs(wz - dz_c)
                if dist <= 6 and dist < best_d:
                    best_d = dist
                    best_w = (wx, wz)
            if best_w is None:
                continue
            wx, wz = best_w
            if orient == "H":
                # Cut 4 horizontal wall cells centered on wx
                cut = [(wx + k, wz) for k in range(-2, 2) if (wx + k, wz) in int_walls]
                if len(cut) >= 3:
                    for p in cut:
                        del int_walls[p]
                        open_doorway_cells.add(p)
                    for k in range(-2, 2):
                        for dz_k in range(-2, 3):
                            door_keepout.add((wx + k, wz + dz_k))
                    d_ox = min(p[0] for p in cut)
                    if (d_ox, wz) not in placed_doors and len(cut) == 4:
                        gb.place(d_ox, fy, wz, "door", "pr_rib_dk", size=(4, 10, 1), rot_y=0, record_reject=False)
                        placed_doors.add((d_ox, wz))
                        # Sign beside/above doorway
                        rname = rbyid[cb]["name"] if cb in rbyid else (rbyid[ca]["name"] if ca in rbyid else "")
                        if rname:
                            gb.place(d_ox, fy + 10, wz, "sign_panel", rib_mat, size=(4, 2, 1), rot_y=0,
                                     props={"text": short_sign_text(rname), "color": "amber"}, record_reject=False)
            else:
                cut = [(wx, wz + k) for k in range(-2, 2) if (wx, wz + k) in int_walls]
                if len(cut) >= 3:
                    for p in cut:
                        del int_walls[p]
                        open_doorway_cells.add(p)
                    for k in range(-2, 2):
                        for dx_k in range(-2, 3):
                            door_keepout.add((wx + dx_k, wz + k))
                    d_oz = min(p[1] for p in cut)
                    if (wx, d_oz) not in placed_doors and len(cut) == 4:
                        gb.place(wx, fy, d_oz, "door", "pr_rib_dk", size=(4, 10, 1), rot_y=1, record_reject=False)
                        placed_doors.add((wx, d_oz))

        # Emit solid interior walls, open doorway lintels (skipping sign_panel cells), and void guardrails
        gb.place_merged_layer(int_walls, fy, height=INTERIOR_CELLS_H)
        lintel_mid = {pos: rib_mat for pos in open_doorway_cells if gb.is_free(pos[0], fy + 10, pos[1], 1, 2, 1)}
        lintel_top = {pos: rib_mat for pos in open_doorway_cells if gb.is_free(pos[0], fy + 12, pos[1], 1, 2, 1)}
        gb.place_merged_layer(lintel_mid, fy + 10, height=2)
        gb.place_merged_layer(lintel_top, fy + 12, height=2)

        railing_cells -= set(int_walls.keys())
        railing_cells -= open_doorway_cells
        if railing_cells:
            rail_low = {pos: "pr_rib_dk" for pos in railing_cells if gb.is_free(pos[0], fy, pos[1], 1, 2, 1)}
            rail_top = {pos: ("pr_hazard" if dn == 6 else "pr_brass") for pos in railing_cells if gb.is_free(pos[0], fy + 3, pos[1], 1, 1, 1)}
            gb.place_merged_layer(rail_low, fy, height=2, record_reject=False)
            gb.place_merged_layer(rail_top, fy + 3, height=1, record_reject=False)
            for bx, bz in sorted(railing_cells):
                if (bx + bz) % 6 == 0:
                    gb.place(bx, fy + 2, bz, "brick_1x1", "pr_rib_dk", (1, 1, 1), record_reject=False)

        # --- 7. Per-Deck Spawn Point (in open Corridor or Bridge center) ---
        if dn == 14:
            sp_c = find_clear_spot(gb, rcells.get(find_rid_by_fix("bridge") or 0, set()), fy, 3, 3, 8, (-1.0, 2.0))
        elif dn == 6 and find_rid_by_fix("airlock") is not None:
            # Spawn inside Berth A-1 Airlock / Starboard boarding gallery on Deck 6!
            air_cells = rcells[find_rid_by_fix("airlock")]
            sp_c = find_clear_spot(gb, air_cells - door_keepout, fy, 3, 3, 8, (18.0, -4.0))
            if sp_c is None:
                sp_c = find_clear_spot(gb, rcells.get(0, set()), fy, 3, 3, 8, (0.0, 2.0))
        else:
            sp_c = find_clear_spot(gb, rcells.get(0, set()), fy, 3, 3, 8, (0.0, 2.0))

        if sp_c is None:
            # Fallback anywhere on solid floor of this deck
            all_solid = {p for p in rmap if (p[0], fy - 1, p[1]) in gb.floor_cells}
            sp_c = find_clear_spot(gb, all_solid, fy, 3, 3, 8, (0.0, 2.0))
        if sp_c is not None:
            sx, sz = sp_c
            gb.place(sx + 1, fy, sz + 1, "spawn", "neon_cyan", rot_y=0, props={"who": "player"}, record_reject=False)
            meta_spawns[str(dn)] = [
                round((sx + 1.5) * CELL_M, 2),
                round(cy_floor + 0.15, 2),
                round((sz + 1.5) * CELL_M, 2),
            ]

        # --- 8. Room Furnishings & Interactive Consoles ---
        for rk, rm in rbyid.items():
            if rm["fixture"] in ("turbolift", "main_stairs", "aux_stairs", "wet_riser", "hangar_void"):
                continue
            furnish_room(gb, dn, rm, rcells.get(rk, set()), fy, door_keepout, bridge_meta, meta_stations)

        # --- 9. Flush Ceiling Emissive Strips + Lean OmniLight3D Budget (2-3 per deck) ---
        light_strips: list[tuple[int, int, str]] = []
        corr_cells = rcells.get(0, set())
        if corr_cells:
            cxs = sorted({x for x, _ in corr_cells})
            cz_mid = sorted({z for _, z in corr_cells})[len({z for _, z in corr_cells}) // 2]
            for lx in range(cxs[0] + 4, cxs[-1] - 3, 18):
                if (lx, cz_mid) in corr_cells and (lx + 1, cz_mid) in corr_cells:
                    light_strips.append((lx, cz_mid, "warm"))

        room_lights: list[tuple[int, int, int, str]] = []
        for rk, rm in rbyid.items():
            if rm["is_shaft"] or rm["is_void"]:
                continue
            cset = rcells.get(rk, set())
            if len(cset) >= 24:
                rxs = sorted({x for x, _ in cset})
                rzs = sorted({z for _, z in cset})
                lc = find_clear_spot(gb, cset, fy + INTERIOR_CELLS_H - 1, 2, 2, 1,
                                     (0.5 * (rxs[0] + rxs[-1]), 0.5 * (rzs[0] + rzs[-1])), require_floor=False)
                if lc:
                    lcol = "cool" if rm["department"] in ("science", "medical", "command") else "warm"
                    light_strips.append((lc[0], lc[1], lcol))
                    room_lights.append((len(cset), lc[0], lc[1], lcol))

        for lx, lz, _ in light_strips:
            gb.place(lx, fy + INTERIOR_CELLS_H - 1, lz, "brick_1x1", "pr_ceiling_light",
                     size=(2, 1, 2), record_reject=False)

        # Spawn max 3 dynamic OmniLight3Ds per deck (corridor/center + top 2 largest rooms)
        deck_light_added = 0
        if corr_cells:
            cxs = sorted({x for x, _ in corr_cells})
            czs = sorted({z for _, z in corr_cells})
            meta_lights.append({
                "pos": [round(0.5 * (cxs[0] + cxs[-1]) * CELL_M, 2), round((fy + INTERIOR_CELLS_H - 2) * CELL_M, 2), round(0.5 * (czs[0] + czs[-1]) * CELL_M, 2)],
                "color": "cool" if dn >= 12 else "warm",
                "deck": dn,
            })
            deck_light_added += 1
        room_lights.sort(reverse=True)
        for _, lx, lz, lcol in room_lights[:max(1, 3 - deck_light_added)]:
            meta_lights.append({
                "pos": [round((lx + 1.0) * CELL_M, 2), round((fy + INTERIOR_CELLS_H - 2) * CELL_M, 2), round((lz + 1.0) * CELL_M, 2)],
                "color": lcol,
                "deck": dn,
            })

    # --- Validate all 14 spawns & open Turbolift shaft ---
    for dn in range(1, MAX_DECKS + 1):
        assert str(dn) in meta_spawns, f"Missing spawn for Deck {dn}"
        sx_m, sy_m, sz_m = meta_spawns[str(dn)]
        bx = round(sx_m / CELL_M - 0.5)
        bz = round(sz_m / CELL_M - 0.5)
        fy = (dn - 1) * DECK_CELLS_H
        assert (bx, fy - 1, bz) in gb.floor_cells, f"Deck {dn} spawn lacks floor!"

    if tl_box is not None:
        tcx = (tl_box[0] + tl_box[1]) // 2
        tcz = (tl_box[2] + tl_box[3]) // 2
        for y_c in range(0, (MAX_DECKS * DECK_CELLS_H) - 1):
            assert (tcx, y_c, tcz) not in gb.occ, f"Turbolift blocked at y_cell={y_c}"

    # Write .2kbp blueprint
    os.makedirs(os.path.dirname(OUT_2KBP), exist_ok=True)
    with open(OUT_2KBP, "w", encoding="utf-8") as f:
        json.dump(gb.to_2kbp(), f, separators=(",", ":"))

    # Write runtime metadata JSON
    meta = {
        "ship_name": plan["ship_name"],
        "registry": plan["registry"],
        "deck_count": MAX_DECKS,
        "deck_height_m": float(plan["deck_height_m"]),
        "default_boarding_deck": 6,
        "bridge_deck": MAX_DECKS,
        "turbolift_box": {
            "x_min_m": shafts_m["turbolift"]["x_range_m"][0],
            "x_max_m": shafts_m["turbolift"]["x_range_m"][1],
            "z_min_m": shafts_m["turbolift"]["z_range_m"][0],
            "z_max_m": shafts_m["turbolift"]["z_range_m"][1],
        },
        "deck_spawns": meta_spawns,
        "deck_titles": meta_titles,
        "deck_hull_y": meta_hull_y,
        "bridge_anchor": bridge_meta.get("bridge_anchor", {}),
        "warp_core_pos": bridge_meta.get("warp_core_pos", [0.0, 3.75, -1.5]),
        "cargo_crate_origin": bridge_meta.get("cargo_crate_origin", [0.0, 11.25, -3.5]),
        "stations": meta_stations,
        "lights": meta_lights,
    }
    os.makedirs(os.path.dirname(OUT_META), exist_ok=True)
    with open(OUT_META, "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)

    print(f"Built {OUT_2KBP}: {len(gb.bricks)} bricks, rejected={gb.rejected}, decks={MAX_DECKS}")
    print(f"Built {OUT_META}: {len(meta_stations)} stations, {len(meta_lights)} lights")
    print(f"  Bridge anchor: {meta['bridge_anchor']}")


if __name__ == "__main__":
    main()
