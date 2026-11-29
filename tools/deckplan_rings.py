#!/usr/bin/env python3
"""
Ring-corridor deck layout ("corridor first") for generate_ship_blueprint.py.

Instead of partitioning rooms first and calling the leftovers corridor, every deck is
laid out the way classic starship deckplans are:

  hull ── systems band (thick, unwalkable: conduits, tubes, lockers)
       ── outer rooms (fixed depth, sector walls perpendicular to the corridor)
       ── ring corridor (fixed width, wraps the core, rounded at the ends)
       ── core spine (turbolift, stairs, wet riser + closets / ODN / heads)

The core is a rectangle through the vertical shafts, so it is the same on every deck.
Room sectors are measured along a stadium curve around the core, which makes the end
caps fan out radially like the Constitution plans. Any band too shallow for a room
becomes stores or systems space, never corridor.

Used with:  python3 tools/generate_ship_blueprint.py --layout rings
"""

from __future__ import annotations

import math
from typing import Any

import numpy as np

import generate_ship_blueprint as gsb

SYSTEMS = -3           # grid value: unwalkable systems band / poché
_CORE = -4             # temporary grid value while laying out

POCHE_M = 0.5          # extra systems band inside the hab outline (hab is already 1 m in from the skin)
CORR_W_M = 2.25        # ring corridor width
END_ROOM_D_M = 3.5     # room depth kept at the ship's port/stbd tips
ROOM_D_MIN_M = 2.0     # shallower than this -> stores locker
SIDE_ROOM_D_M = 2.75   # a long side needs this much room depth beyond its corridor to hold real rooms
STORE_D_MIN_M = 1.25   # shallower than this -> systems band
CLOSET_W_M = 3.0       # target width of core closets

CORE_CLOSETS = [
    ("ODN JUNCTION", "utility", "eps"),
    ("HEAD", "utility", "head"),
    ("DAMAGE CTRL LOCKER", "locker", "locker"),
    ("JEFFERIES ACCESS", "utility", "jefferies"),
    ("EMERGENCY STORES", "locker", "storage"),
    ("EPS TAP", "engineering", "eps"),
]


# ---------------------------------------------------------------------------
# Ring-mode room programs (smaller, more numerous rooms than the band layout)
# Each side lists entries: (name, dept, fixture, width_m or None=flex, flags)
#   flags: "fill"   -> repeat this entry to fill the side at width_m each
#          "absorb" -> the corridor beside this room becomes part of the room
# Sides: dorsal (-Z, top of sheet), east (stbd tip), ventral, west (port tip)
# ---------------------------------------------------------------------------

def _ring_programs_8() -> list[dict[str, Any]]:
    return [
        {  # Deck 1
            "title": "MAIN ENGINEERING & WARP CORE",
            "subtitle": "WARP CORE CHAMBER / EPS DISTRIBUTION / DAMAGE CONTROL",
            "center_void": ("WARP CORE CHAMBER", "engineering", "warp_core"),
            "dorsal": [("PROPULSION & EPS", "engineering", "eps", None, ""),
                       ("DAMAGE CONTROL", "engineering", "workshop", None, "")],
            "east": [("PLASMA MANIFOLD", "engineering", "eps", None, "")],
            "west": [("AUX REACTOR CTRL", "engineering", "tactical", None, "")],
            "ventral": [("ENG HEAD", "utility", "head", 3.0, ""),
                        ("TOOL CRIB", "locker", "locker", 3.0, "fill")],
        },
        {  # Deck 2
            "title": "CARGO HOLD & CORE MEZZANINE",
            "subtitle": "WARP CORE GALLERY / CARGO / LIFE SUPPORT",
            "center_void": ("WARP CORE ATRIUM (OPEN BELOW)", "void", "core_void"),
            "dorsal": [("MAIN CARGO HOLD", "hangar", "cargo", None, ""),
                       ("LIFE SUPPORT", "utility", "lifesupport", None, "")],
            "east": [("FAB BAY", "engineering", "workshop", None, "")],
            "west": [("ATMOS RECYCLER", "utility", "lifesupport", None, "")],
            "ventral": [("CARGO OFFICE", "hangar", "tactical", 4.0, ""),
                        ("ENG HEAD", "utility", "head", 3.0, ""),
                        ("CARGO STORES", "locker", "storage", 3.0, "fill")],
        },
        {  # Deck 3
            "title": "MAIN SHUTTLE BAY (2-DECK HIGH)",
            "subtitle": "RUNABOUT DECK / FLIGHT OPS / EVA PREP",
            "port_void": ("MAIN SHUTTLE BAY", "hangar", "shuttle_bay"),
            "dorsal": [("SHUTTLE MAINT", "engineering", "workshop", None, ""),
                       ("FLIGHT CREW READY", "hangar", "briefing", None, "")],
            "east": [("EVA PRE-BREATHE", "hangar", "eva", None, "")],
            "west": [],
            "ventral": [("HANGAR HEAD", "utility", "showers", 3.5, ""),
                        ("SUIT LOCKERS", "locker", "eva", 3.0, "fill")],
        },
        {  # Deck 4
            "title": "SHUTTLE MEZZANINE & BERTH A-1 AIRLOCK",
            "subtitle": "HANGAR OBSERVATION / FLIGHT CONTROL / BOARDING AIRLOCK",
            "port_void": ("SHUTTLE BAY VOID (OPEN BELOW)", "void", "hangar_void"),
            "dorsal": [("FLIGHT CONTROL", "hangar", "flight_ctrl", None, ""),
                       ("CUSTOMS & SECURITY", "security", "armory", None, "")],
            "east": [("BERTH A-1 AIRLOCK", "hangar", "airlock", None, "")],
            "west": [],
            "ventral": [("DECON HEAD", "utility", "showers", 3.5, ""),
                        ("SECURITY LOCKERS", "locker", "locker", 3.0, "fill")],
        },
        {  # Deck 5
            "title": "CREW QUARTERS",
            "subtitle": "CREW CABINS / OFFICER CABINS / HEAD & SHOWERS",
            "dorsal": [("CREW CABIN 05-{n}", "quarters", "bunk2", 3.5, "fill")],
            "east": [("OFFICER CABIN 05-E", "quarters", "officer_cabin", None, "")],
            "west": [("OFFICER CABIN 05-W", "quarters", "officer_cabin", None, "")],
            "ventral": [("HEAD & SHOWERS", "utility", "showers", 4.5, ""),
                        ("LAUNDRY", "utility", "laundry", 3.0, ""),
                        ("CREW STORES", "locker", "storage", 3.0, "fill")],
        },
        {  # Deck 6
            "title": "TEN-FORWARD LOUNGE & MESS",
            "subtitle": "OBSERVATION LOUNGE / MESS HALL / GALLEY",
            "dorsal": [("CREW MESS", "lounge", "mess", None, ""),
                       ("GALLEY", "lounge", "galley", 4.0, "")],
            "east": [("OBSERVATION LOUNGE", "lounge", "lounge", None, "absorb")],
            "west": [("ARBORETUM", "science", "hydroponics", None, "")],
            "ventral": [("LOUNGE HEAD", "utility", "head", 3.0, ""),
                        ("PANTRY", "locker", "storage", 3.0, "fill")],
        },
        {  # Deck 7
            "title": "SICKBAY, SCIENCE & CAPTAIN",
            "subtitle": "SICKBAY / ASTROMETRICS / CAPTAIN'S READY ROOM",
            "dorsal": [("SICKBAY", "medical", "sickbay", None, ""),
                       ("ASTROMETRICS", "science", "astrometrics", None, "")],
            "east": [("CAPTAIN'S READY ROOM", "command", "officer_cabin", None, "")],
            "west": [("BRIEFING ROOM", "command", "briefing", None, "")],
            "ventral": [("CMO OFFICE", "medical", "tactical", 3.5, ""),
                        ("MED STORES", "locker", "storage", 3.0, "fill")],
        },
        None,  # Deck 8 bridge: keep the open bridge layout
    ]


def ring_specs(decks: list[dict[str, Any]], band_specs: list[dict[str, Any]]) -> list[dict[str, Any] | None]:
    """Ring programs per deck; None means 'use the band builder' (bridge, nose loft)."""
    if len(decks) == 8:
        return _ring_programs_8()
    out: list[dict[str, Any] | None] = []
    for sp in band_specs:
        if sp.get("bridge_open") or sp.get("no_corr"):
            out.append(None)
            continue
        rs = {k: sp[k] for k in ("title", "subtitle", "center_void", "port_void") if k in sp}
        dors = [(n, d, f, None, "") for n, d, f, _ in sp.get("dorsal", [])]
        vent = [(n, d, f, None, "") for n, d, f, _ in sp.get("ventral", [])]
        rs["dorsal"] = dors[1:-1] or dors
        rs["east"] = dors[-1:] if len(dors) > 2 else []
        rs["west"] = dors[:1] if len(dors) > 2 else []
        rs["ventral"] = vent + [("STORES", "locker", "storage", 3.0, "fill")]
        out.append(rs)
    return out


# ---------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------

def _dist_to(target: np.ndarray, cell: float) -> np.ndarray:
    """Euclidean distance (m) from every cell centre to the nearest True cell centre."""
    H, W = target.shape
    tz, tx = np.where(target)
    if len(tz) == 0:
        return np.full((H, W), np.inf)
    pts_z = tz.astype(np.float64)[None, :]
    pts_x = tx.astype(np.float64)[None, :]
    Z, X = np.mgrid[0:H, 0:W]
    fz = Z.ravel().astype(np.float64)
    fx = X.ravel().astype(np.float64)
    out = np.empty(H * W)
    step = 1024
    for i in range(0, H * W, step):
        dz = fz[i:i + step, None] - pts_z
        dx = fx[i:i + step, None] - pts_x
        out[i:i + step] = np.sqrt((dz * dz + dx * dx).min(axis=1))
    return out.reshape(H, W) * cell


class _Stadium:
    """Perimeter coordinate around the core rectangle, with quarter-arc corners."""

    def __init__(self, x0: float, x1: float, z0: float, z1: float, r: float) -> None:
        self.x0, self.x1, self.z0, self.z1, self.r = x0, x1, z0, z1, r
        self.lx = max(0.0, x1 - x0)
        self.lz = max(0.0, z1 - z0)
        self.qa = r * math.pi / 2.0
        # Side ranges in shifted coordinate (each side owns half of its two corners)
        q = self.qa
        self.sides = {
            "dorsal": (0.0, self.lx + q),
            "east": (self.lx + q, self.lx + self.lz + 2 * q),
            "ventral": (self.lx + self.lz + 2 * q, 2 * self.lx + self.lz + 3 * q),
            "west": (2 * self.lx + self.lz + 3 * q, 2 * self.lx + 2 * self.lz + 4 * q),
        }
        self.perim = 2 * self.lx + 2 * self.lz + 4 * q

    def s(self, x: float, z: float) -> float:
        x0, x1, z0, z1, r, lx, lz, q = self.x0, self.x1, self.z0, self.z1, self.r, self.lx, self.lz, self.qa
        if z < z0 and x0 <= x <= x1:
            raw = x - x0
        elif x > x1 and z0 <= z <= z1:
            raw = lx + q + (z - z0)
        elif z > z1 and x0 <= x <= x1:
            raw = lx + lz + 2 * q + (x1 - x)
        elif x < x0 and z0 <= z <= z1:
            raw = 2 * lx + lz + 3 * q + (z1 - z)
        elif x > x1 and z < z0:      # NE
            raw = lx + math.atan2(x - x1, z0 - z) * r
        elif x > x1 and z > z1:      # SE
            raw = lx + lz + q + math.atan2(z - z1, x - x1) * r
        elif x < x0 and z > z1:      # SW
            raw = 2 * lx + lz + 2 * q + math.atan2(x0 - x, z - z1) * r
        else:                        # NW (or inside)
            raw = 2 * lx + 2 * lz + 3 * q + math.atan2(z0 - z, x0 - x) * r
        return (raw + q * 0.5) % self.perim

    def side_of(self, s: float) -> str:
        for name, (a, b) in self.sides.items():
            if a <= s < b:
                return name
        return "west"


# ---------------------------------------------------------------------------
# Builder
# ---------------------------------------------------------------------------

def build_deck_plan_rings(
    deck_data: dict[str, Any],
    spec: dict[str, Any],
    shafts: dict[str, Any],
    xs: np.ndarray,
    zs: np.ndarray,
    cell: float,
) -> gsb.DeckPlan:
    Room = gsb.Room
    hab = deck_data["hab_mask"]
    H, W = hab.shape
    grid = np.where(hab, -2, -1).astype(np.int32)
    rooms: dict[int, Any] = {}
    rid = 1
    dn = deck_data["deck_num"]

    def new_room(code: str, name: str, dept: str, cells: list[tuple[int, int]], **kw: Any) -> int:
        nonlocal rid
        for z, x in cells:
            grid[z, x] = rid
        rooms[rid] = Room(rid, code, name, dept, list(cells), **kw)
        rid += 1
        return rid - 1

    # 1. Vertical shafts (same boxes on every deck)
    shaft_boxes = []
    for key, name, dept, fix in (
        ("turbolift", "TURBOLIFT", "shaft", "turbolift"),
        ("main_stairs", "MAIN STAIRS", "shaft", "main_stairs"),
        ("wet_riser", "WET RISER", "utility", "wet_riser"),
    ):
        box = shafts.get(key)
        if box is None:
            continue
        if key == "wet_riser" and dn not in shafts.get("wet_decks", shafts["primary_decks"]):
            continue
        if dn not in shafts["primary_decks"]:
            continue
        shaft_boxes.append(box)
        pts = gsb._stamp_box(grid, hab, box, rid)
        if pts:
            rooms[rid] = Room(rid, "TL" if fix == "turbolift" else ("WR" if fix == "wet_riser" else "ST"),
                              name, dept, pts, fixture=fix, is_shaft=True)
            rid += 1

    # 2. Core rectangle through the shafts, stretched along the deck's long axis
    d_hull = _dist_to(~hab, cell) - cell * 0.5
    if shaft_boxes:
        cz0 = min(b[2] for b in shaft_boxes)
        cz1 = max(b[3] for b in shaft_boxes)
        sx0 = min(b[0] for b in shaft_boxes)
        sx1 = max(b[1] for b in shaft_boxes)
    else:
        cz = int(np.argmax(hab.sum(axis=1)))
        cz0, cz1 = cz - 2, cz + 3
        sx0 = sx1 = int(np.argmin(np.abs(xs)))
    full_cols = np.where(hab[cz0:cz1, :].all(axis=0))[0]
    end_m = round((POCHE_M + END_ROOM_D_M + CORR_W_M) / cell)
    if len(full_cols):
        cx0 = min(sx0, int(full_cols[0]) + end_m)
        cx1 = max(sx1, int(full_cols[-1]) + 1 - end_m)
    else:
        cx0, cx1 = sx0, sx1
    cx1 = max(cx1, cx0 + 1)

    # Which long sides can hold real rooms beyond the corridor? Measured across the shaft span.
    def _gap(rows_iter) -> float:
        gaps = []
        for x in range(sx0, sx1):
            n = 0
            for z in rows_iter:
                if hab[z, x] and d_hull[z, x] >= POCHE_M:
                    n += 1
                else:
                    break
            gaps.append(n * cell)
        return float(np.median(gaps)) if gaps else 0.0
    need = CORR_W_M + SIDE_ROOM_D_M
    side_ok = {
        "dorsal": _gap(range(cz0 - 1, -1, -1)) >= need,
        "ventral": _gap(range(cz1, H)) >= need,
    }
    spec = dict(spec)
    if not side_ok["dorsal"] and not side_ok["ventral"]:
        # Narrow deck: keep the core short so the port/stbd caps become the big rooms
        cx0, cx1 = sx0, sx1
    caps = ["east", "west"]
    ci_cap = 0
    for side in ("dorsal", "ventral"):
        if side_ok[side]:
            continue
        movers = [e for e in spec.get(side, []) if "fill" not in e[4]]
        keep = [("STORES", "locker", "storage", 3.0, "fill")]
        if side == "ventral":
            keep = [e for e in spec.get(side, []) if e[2] in ("head", "showers")][:1] + keep
            movers = [e for e in movers if e[2] not in ("head", "showers")]
        spec[side] = keep
        for e in movers:
            cap = caps[ci_cap % 2]
            ci_cap += 1
            spec[cap] = list(spec.get(cap, [])) + [(e[0], e[1], e[2], None, e[4])]

    # 3. Multi-deck voids (stamped before the systems band so bays reach the hull)
    tl = shafts.get("turbolift")
    ms = shafts.get("main_stairs")
    if "port_void" in spec:
        vname, vdept, vfix = spec["port_void"]
        edge = min([b[0] for b in shaft_boxes] or [W // 2]) - 1
        pts = [(z, x) for z in range(H) for x in range(0, max(1, edge)) if grid[z, x] == -2]
        if pts:
            new_room(gsb.DEPT_STYLE[vdept]["tag"], vname, vdept, pts, fixture=vfix, is_void=("void" in vfix))
        cx0 = max(cx0, edge + 1)
    if "center_void" in spec and tl is not None and ms is not None:
        vname, vdept, vfix = spec["center_void"]
        vx0, vx1 = tl[1], ms[0]
        pts = [(z, x) for z in range(0, cz1) for x in range(vx0, vx1)
               if grid[z, x] == -2 and d_hull[z, x] >= POCHE_M]
        if pts:
            new_room(gsb.DEPT_STYLE[vdept]["tag"], vname, vdept, pts, fixture=vfix, is_void=("void" in vfix))

    # 4. Systems band hugging the hull
    grid[(grid == -2) & (d_hull < POCHE_M)] = SYSTEMS

    # 5. Core cells
    core_mask = np.zeros_like(hab)
    core_mask[cz0:cz1, cx0:cx1] = True
    core_mask &= hab
    grid[core_mask & (grid == -2)] = _CORE

    # 6. Ring corridor around the core (rounded ends come from the euclidean distance)
    d_core = _dist_to(core_mask, cell) - cell * 0.5
    grid[(grid == -2) & (d_core < CORR_W_M)] = 0

    # 7. Perimeter coordinate for room sectors
    st = _Stadium(
        float(xs[cx0] - cell * 0.5), float(xs[cx1 - 1] + cell * 0.5),
        float(zs[cz0] - cell * 0.5), float(zs[cz1 - 1] + cell * 0.5),
        CORR_W_M + END_ROOM_D_M * 0.5,
    )
    s_map = np.full((H, W), -1.0)
    for z in range(H):
        for x in range(W):
            if grid[z, x] in (-2, 0):
                s_map[z, x] = st.s(float(xs[x]), float(zs[z]))

    # 8. Partition each side's room band by its program
    absorb_ranges: list[tuple[int, float, float, str]] = []
    for side in ("dorsal", "east", "ventral", "west"):
        entries = spec.get(side, [])
        a, b = st.sides[side]
        band = [(z, x) for z in range(H) for x in range(W)
                if grid[z, x] == -2 and a <= s_map[z, x] < b]
        if not band:
            continue
        if not entries:
            entries = [("STORES", "locker", "storage", 3.0, "fill")]
        # Use the true occupied s-range so tips that lose their band don't eat widths
        s_vals = [s_map[z, x] for z, x in band]
        sa, sb = min(s_vals), max(s_vals) + 1e-6
        length = sb - sa
        fixed = sum(w for _, _, _, w, fl in entries if w and "fill" not in fl)
        flex = [e for e in entries if not e[3]]
        fills = [e for e in entries if "fill" in e[4]]
        rest = max(0.0, length - fixed)
        layout: list[tuple[tuple, float]] = []
        if flex:
            each = rest / len(flex)
            if fills:
                each = rest * 0.6 / len(flex)
            for e in entries:
                if "fill" in e[4]:
                    continue
                layout.append((e, e[3] if e[3] else each))
            rest = max(0.0, length - sum(w for _, w in layout))
        else:
            layout = [(e, e[3]) for e in entries if "fill" not in e[4]]
        for e in fills:
            n = max(1, int(round(rest / e[3]))) if rest > e[3] * 0.5 else 0
            for i in range(n):
                layout.append(((e[0].replace("{n}", chr(ord("A") + i)), e[1], e[2], e[3], e[4]), rest / n))
        if not layout:
            continue
        total = sum(w for _, w in layout)
        scale = length / total if total > 0 else 1.0
        cuts = []
        acc = sa
        for e, w in layout:
            cuts.append((e, acc, acc + w * scale))
            acc += w * scale
        for e, c0, c1 in cuts:
            name, dept, fix, _, flags = e
            pts = [(z, x) for z, x in band if c0 <= s_map[z, x] < c1 and grid[z, x] == -2]
            if not pts:
                continue
            r = new_room(gsb.DEPT_STYLE[dept]["tag"], name, dept, pts, fixture=fix)
            if "absorb" in flags:
                absorb_ranges.append((r, c0, c1, side))

    # 9. Corridors that turn into room space (lounges open onto the ring)
    for r, c0, c1, side in absorb_ranges:
        for z in range(H):
            for x in range(W):
                if grid[z, x] == 0 and c0 <= s_map[z, x] < c1:
                    grid[z, x] = r
                    rooms[r].cells.append((z, x))

    # 10. Shallow rooms become stores; slivers become systems
    for rk in list(rooms.keys()):
        rm = rooms[rk]
        if rm.is_shaft or rm.is_void or rm.fixture in ("warp_core", "shuttle_bay"):
            continue
        depth = _room_min_dim(rm.cells) * cell
        area = len(rm.cells) * cell * cell
        if depth < STORE_D_MIN_M or area < 2.0:
            for z, x in rm.cells:
                grid[z, x] = SYSTEMS
            del rooms[rk]
        elif depth < ROOM_D_MIN_M and rm.dept != "locker":
            rm.name, rm.dept, rm.fixture, rm.code = "STORES", "locker", "storage", "SVC"

    # 11. Core closets between and beside the shafts
    ci = 0
    core_rows = range(cz0, cz1)
    runs: list[list[int]] = []
    cur: list[int] = []
    for x in range(cx0, cx1):
        if any(grid[z, x] == _CORE for z in core_rows):
            cur.append(x)
        elif cur:
            runs.append(cur)
            cur = []
    if cur:
        runs.append(cur)
    cw = max(2, round(CLOSET_W_M / cell))
    for run in runs:
        n = max(1, round(len(run) / cw))
        for k in range(n):
            seg = run[k * len(run) // n:(k + 1) * len(run) // n]
            pts = [(z, x) for z in core_rows for x in seg if grid[z, x] == _CORE]
            if len(pts) * cell * cell < 2.0:
                for z, x in pts:
                    grid[z, x] = 0
                continue
            name, dept, fix = CORE_CLOSETS[ci % len(CORE_CLOSETS)]
            ci += 1
            new_room(gsb.DEPT_STYLE[dept]["tag"], name, dept, pts, fixture=fix)
    grid[grid == _CORE] = 0

    # 12. Leftover free cells: anything not reached by the ring is systems space, not corridor
    grid[grid == -2] = SYSTEMS

    doors = gsb._ensure_connectivity_and_cleanup(grid, hab, rooms, cell)
    doors_m = [(float(xs[0] + fx * cell), float(zs[0] + fz * cell), o, a, b) for fx, fz, o, a, b in doors]

    return gsb.DeckPlan(
        deck_num=dn,
        y0=deck_data["y0"],
        y1=deck_data["y1"],
        title=spec["title"],
        subtitle=spec["subtitle"],
        raw_mask=deck_data["raw_mask"],
        hab_mask=hab,
        wing_mask=deck_data["raw_mask"] & (~hab),
        hull_segs=deck_data["hull_segs"],
        grid=grid,
        rooms=rooms,
        doors=doors_m,
        win_xs=deck_data["win_xs"],
        canopy_xs=deck_data["canopy_xs"],
        bussard_xs=deck_data["bussard_xs"],
        win_spans=deck_data["win_spans"],
        canopy_spans=deck_data["canopy_spans"],
        hull_area_m2=deck_data["raw_area"],
        hab_area_m2=deck_data["hab_area"],
        outer_contour_m=deck_data.get("outer_contour_m", []),
    )


def _room_min_dim(cells: list[tuple[int, int]]) -> int:
    """Smaller of the room's longest row run and longest column run, in cells."""
    rows: dict[int, list[int]] = {}
    cols: dict[int, list[int]] = {}
    for z, x in cells:
        rows.setdefault(z, []).append(x)
        cols.setdefault(x, []).append(z)

    def best(d: dict[int, list[int]]) -> int:
        m = 0
        for vals in d.values():
            s = sorted(set(vals))
            ln = 0
            prev = None
            for v in s:
                ln = ln + 1 if prev is not None and v == prev + 1 else 1
                prev = v
                m = max(m, ln)
        return m

    return min(best(rows), best(cols))


def verify_rings(decks: list[gsb.DeckPlan], cell: float) -> list[str]:
    """Ring-mode checks: no hull pokes, every room has a door, one walkable network per deck."""
    problems: list[str] = []
    for dp in decks:
        g = dp.grid
        if ((g >= 0) & (~dp.hab_mask)).any():
            problems.append(f"D{dp.deck_num}: cells outside hull")
        connected = {a for *_, a, b in dp.doors} | {b for *_, a, b in dp.doors}
        for rk, rm in dp.rooms.items():
            if rm.fixture in ("wet_riser", "hangar_void", "core_void"):
                continue
            if rk not in connected and len(dp.rooms) > 1:
                problems.append(f"D{dp.deck_num}: {rm.name} has no door")
        # Corridor network must be one piece (or reachable via doors through rooms)
        H, W = g.shape
        adj: dict[int, set[int]] = {}
        for _, _, _, a, b in dp.doors:
            adj.setdefault(a, set()).add(b)
            adj.setdefault(b, set()).add(a)
        # Split corridor into components, give each a negative id
        comp = np.zeros_like(g)
        n_comp = 0
        for z in range(H):
            for x in range(W):
                if g[z, x] == 0 and comp[z, x] == 0:
                    n_comp += 1
                    stack = [(z, x)]
                    comp[z, x] = n_comp
                    while stack:
                        cz, cx = stack.pop()
                        for dz, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                            nz, nx = cz + dz, cx + dx
                            if 0 <= nz < H and 0 <= nx < W and g[nz, nx] == 0 and comp[nz, nx] == 0:
                                comp[nz, nx] = n_comp
                                stack.append((nz, nx))
        if n_comp > 1:
            problems.append(f"D{dp.deck_num}: corridor split into {n_comp} pieces")
    return problems
