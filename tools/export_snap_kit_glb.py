#!/usr/bin/env python3
"""
Standalone snap-kit piece exporter (Sci-Fi pack).

Builds every `KIT_PIECES` entry from `ship_interior_kit_v2.py` on its own, cleans it up, adds
`SNAP_*` socket Empties and a `COL_<piece>-colonly` collider, and writes:
  - assets/models/snap_kit/scifi/<piece>.glb        (one file per piece)
  - assets/models/snap_kit/scifi/scifi_kit.blend    (all pieces laid out in a row, for hand edits)
  - data/snap_kit_catalog.json                      (bounds, sockets, door / surface metadata)

Pivot rules:
  - Walls, ribs, railings: pivot on the wall line at floor level. Blender +Y is the room side.
  - Stairs: pivot at the centre of the footprint, floor level.
  - Room units and furniture: pivot re-centred on the footprint, bottom at z = 0.

Usage:
  blender --background --python tools/export_snap_kit_glb.py -- [--only wall_pad_2m rib_std] [--fast] [--no-blend]
  Live Blender (MCP):  exec(open(".../tools/export_snap_kit_glb.py").read())   # builds, no export unless main(export=True)
"""

from __future__ import annotations

import argparse
import contextlib
import io
import json
import math
import os
import sys
from typing import Any, Callable

PROJECT = "/home/vivianc/Documents/Projects/Elite Enhanced Mobile Port"
TOOLS_DIR = os.path.join(PROJECT, "tools")
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

import importlib  # noqa: E402

import ship_interior_kit_v2 as kit  # noqa: E402

importlib.reload(kit)

import bmesh  # type: ignore  # noqa: E402
import bpy  # type: ignore  # noqa: E402
from mathutils import Vector  # type: ignore  # noqa: E402

PI = math.pi
WALL_H = kit.WALL_H
DECK_H = kit.DECK_HEIGHT
OUT_DIR = os.path.join(PROJECT, "assets/models/snap_kit/scifi")
CATALOG = os.path.join(PROJECT, "data/snap_kit_catalog.json")
TIER = "living"   # warm white living-deck paint, teal pads
DECK = 7          # deck number the bay dressing reads (warm cove, teal pads, no hazard holds)


# ---------------------------------------------------------------- piece builders (Blender local space)
def _wall_backplate(w: float = 2.0) -> None:
    kit.emit(kit.P, [(-w / 2, 0.012, 0), (w / 2, 0.012, 0), (w / 2, 0.012, WALL_H), (-w / 2, 0.012, WALL_H)],
             [(3, 2, 1, 0)], col="rib_dk")


def _wall_collider(w: float = 2.0) -> None:
    # Flush slab from just behind the wall line to the front of the kick plate, so the
    # player capsule stops on the skirting instead of sinking into it.
    kit.col_box((0, 0.04, WALL_H * 0.5), (w, 0.32, WALL_H))


def wall_bay(kind: str) -> Callable[[], None]:
    def build() -> None:
        if kind == "window":
            kit.bay("window", 2.0, 3, DECK)
        else:
            kit.bay(kind, 2.0 - 0.18, 3, DECK)
            _wall_backplate()
        _wall_collider()
    return build


def wall_door() -> None:
    kit.portal_tng(w=1.6, h=2.48, wall_h=WALL_H, jamb_w=0.20, depth=0.28, accent="amber")


def wall_airlock() -> None:
    # prop_airlock_wall turns itself to face inward; cancel that so the piece faces +Y like the walls.
    with kit.at(0, 0, 0, rz=-PI * 0.5):
        kit.prop_airlock_wall(0.0, 0.0, 0.0, -1.0)
    # The ship build relies on the hull for collision here; a standalone piece needs its own jambs + header.
    for s in (-1, 1):
        kit.col_box((s * 1.34, 0.12, WALL_H * 0.5), (0.44, 0.52, WALL_H))
    kit.col_box((0, 0.12, 2.66 + (WALL_H - 2.66) * 0.5), (3.12, 0.52, WALL_H - 2.66))


def rib_std() -> None:
    kit.rib(0.22)
    kit.col_box((0, 0.15, WALL_H * 0.5), (0.22, 0.30, WALL_H))


def rib_corner() -> None:
    kit.rib(0.34)
    kit.col_box((0, 0.15, WALL_H * 0.5), (0.34, 0.30, WALL_H))


def stair_uturn() -> None:
    # Deck floors are the landings, so each flight runs 2.5 m for a 1.75 m rise (~35 deg, 10 x 17.5 cm risers)
    # instead of the 1.5 m / 49 deg flights the 1 m built-in landing leaves in a 3.5 m well.
    kit.prop_uturn_stairs(0.0, -1.75, -1.0, 3.5, 2.0, DECK_H, landing_m=0.0, steps=10)


def railing() -> None:
    kit.prop_catwalk_railing((-1.0, 0.0), (1.0, 0.0), 0.0)


# kind: "wall" (wall-line pivot), "frame" (as authored), "unit" (re-centred footprint)
BUILDERS: dict[str, tuple[Callable[[], None], str]] = {
    "wall_pad_2m": (wall_bay("pad"), "wall"),
    "wall_screen_2m": (wall_bay("screen"), "wall"),
    "wall_panel_2m": (wall_bay("panel"), "wall"),
    "wall_locker_2m": (wall_bay("locker"), "wall"),
    "wall_pipes_2m": (wall_bay("pipes"), "wall"),
    "wall_window_2m": (wall_bay("window"), "wall"),
    "wall_door_tng_2m": (wall_door, "wall"),
    "wall_airlock_3m": (wall_airlock, "wall"),
    "rib_std": (rib_std, "wall"),
    "rib_corner_16dir": (rib_corner, "wall"),
    "stair_uturn_350": (stair_uturn, "frame"),
    "railing_2m": (railing, "wall"),
    "head_unit": (kit.prop_head_unit, "unit"),
    "shower_unit": (kit.prop_shower_unit, "unit"),
    "lab_bench": (kit.prop_lab_bench, "unit"),
    "bunk_unit": (kit.prop_bunk_unit, "unit"),
    "captain_desk": (kit.prop_captain_desk, "unit"),
    "biobed": (kit.prop_biobed, "unit"),
    "bar_unit": (kit.prop_bar, "unit"),
    "galley_wall": (kit.prop_galley_wall, "unit"),
}

# Extra sockets in the piece's authored coordinates (shifted with the mesh when a unit is re-centred).
EXTRA_SOCKETS: dict[str, dict[str, list[float]]] = {
    "wall_door_tng_2m": {"door": [0.0, 0.0, 0.0]},
    "wall_airlock_3m": {"door": [0.0, 0.0, 0.0]},
    "captain_desk": {"surface_desk_l": [-0.55, -0.22, 0.845], "surface_desk_r": [0.62, 0.12, 0.845]},
    "bar_unit": {"surface_bar_l": [-0.45, -0.22, 1.135], "surface_bar_r": [0.45, -0.22, 1.135]},
    "lab_bench": {"surface_bench": [-0.05, -0.26, 0.915]},
    "galley_wall": {"surface_counter": [0.0, 0.42, 0.925]},
    "head_unit": {"surface_vanity": [-0.70, 0.18, 0.875]},
}

# Yaw (degrees) that turns each unit's usable side to +Y, matching the walls' room side, so
# wall-backed units snap flush to a wall with the same socket logic.
FACE_YAW = {"head_unit": 180.0, "lab_bench": 180.0, "captain_desk": 180.0, "bunk_unit": -90.0}

DOORS = {
    "wall_door_tng_2m": {"style": "standard", "clear_w": 1.6, "clear_h": 2.48},
    "wall_airlock_3m": {"style": "airlock", "clear_w": 2.24, "clear_h": 2.66},
}


# ---------------------------------------------------------------- cleanup helpers
def _join(objs: list[Any], name: str) -> Any:
    objs = [o for o in objs if o.type == "MESH"]
    if not objs:
        return None
    if len(objs) > 1:
        with bpy.context.temp_override(active_object=objs[0], object=objs[0],
                                       selected_objects=objs, selected_editable_objects=objs):
            bpy.ops.object.join()
    ob = objs[0]
    ob.name = name
    ob.data.name = name
    return ob


def _clean_mesh(ob: Any) -> dict[str, int]:
    """Remove degenerate faces / loose verts and make every shell's normals consistent and outward."""
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    n0 = len(bm.faces)
    bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges[:])
    loose = [v for v in bm.verts if not v.link_edges]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    dup = 0
    # Exact duplicate faces (same vertex positions) are pure z-fighting: keep the first.
    seen: set[tuple[Any, ...]] = set()
    kill = []
    for f in bm.faces:
        key = tuple(sorted((round(v.co.x, 4), round(v.co.y, 4), round(v.co.z, 4)) for v in f.verts))
        if key in seen:
            kill.append(f)
        else:
            seen.add(key)
    if kill:
        dup = len(kill)
        bmesh.ops.delete(bm, geom=kill, context="FACES")
    # Hidden / flush faces are handled once, before meshing, by kit.clean_group (single convex coverer rule).
    hidden: list[Any] = []
    nudged = 0
    # No "enclosed part" culling: visibility sampling removed visible faces on the ship interior before
    # (see ship-interior-v2 notes). Only exact geometric tests run here and in kit.clean_group.
    enclosed: list[Any] = []
    bmesh.ops.dissolve_degenerate(bm, dist=1e-4, edges=bm.edges[:])
    # Quads folded so that one diagonal split gives a zero-area triangle (pillow/lathe tips):
    # triangulate just those and drop the slivers so the glTF triangulation can't produce them.
    from mathutils.geometry import area_tri  # type: ignore
    folded = []
    for f in bm.faces:
        if len(f.verts) == 4:
            a, b, c, d = (v.co for v in f.verts)
            if min(area_tri(a, b, c), area_tri(a, c, d), area_tri(a, b, d), area_tri(b, c, d)) < 1e-9:
                folded.append(f)
        elif len(f.verts) > 4:
            folded.append(f)  # n-gons with collinear rim verts fan into zero-area slivers on export
    if folded:
        bmesh.ops.triangulate(bm, faces=folded, quad_method="BEAUTY", ngon_method="BEAUTY")
    thin = [f for f in bm.faces if f.calc_area() < 1e-9]
    bmesh.ops.delete(bm, geom=thin, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(me)
    bm.free()
    me.update()
    return {"faces_before": n0, "faces_after": len(me.polygons), "dup_faces_removed": dup,
            "hidden_faces_removed": len(hidden), "zfight_faces_nudged": nudged, "enclosed_faces_removed": len(enclosed)}


def _shift(ob: Any, d: Vector) -> None:
    for v in ob.data.vertices:
        v.co += d
    ob.data.update()


def _bounds(ob: Any) -> tuple[Vector, Vector]:
    vs = [v.co for v in ob.data.vertices]
    lo = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    hi = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    return lo, hi


def _tris(ob: Any) -> int:
    return sum(len(p.vertices) - 2 for p in ob.data.polygons) if ob else 0


# ---------------------------------------------------------------- per-piece build
def build_piece(pid: str, parent_col: Any, offset_x: float = 0.0, edge_split: float = kit.SPLIT) -> dict[str, Any]:
    fn, kind = BUILDERS[pid]
    kit.reset_stores()
    kit.group(pid, TIER)
    fn()

    col = bpy.data.collections.new(f"SNAP_{pid}")
    parent_col.children.link(col)
    root = bpy.data.objects.new(pid, None)
    root.empty_display_type = "ARROWS"
    root.empty_display_size = 0.4
    col.objects.link(root)

    with contextlib.redirect_stdout(io.StringIO()):
        kit.build_group_visuals(pid, col, root, edge_split)
        if pid in kit.COL:
            kit.build_group_collision(pid, col, root)
    vis_parts = [o for o in col.objects if o.name.startswith("VIS_")]
    vis = _join(vis_parts, f"VIS_{pid}")
    colo = next((o for o in col.objects if o.name.startswith("COL_")), None)
    if colo:
        colo.name = f"COL_{pid}-colonly"
        colo.data.name = f"COL_{pid}"
    clean = _clean_mesh(vis)

    yaw = math.radians(FACE_YAW.get(pid, 0.0))
    extra = {k: Vector(v) for k, v in EXTRA_SOCKETS.get(pid, {}).items()}
    if yaw:
        from mathutils import Matrix  # type: ignore
        rot = Matrix.Rotation(yaw, 4, "Z")
        for o in (vis, colo):
            if o:
                o.data.transform(rot)
                o.data.update()
        extra = {k: rot @ v for k, v in extra.items()}
    lo, hi = _bounds(vis)
    shift = Vector((0, 0, 0))
    if kind == "unit":
        shift = Vector((-(lo.x + hi.x) * 0.5, -(lo.y + hi.y) * 0.5, -lo.z))
        for o in (vis, colo):
            if o:
                _shift(o, shift)
        lo, hi = lo + shift, hi + shift

    spec = kit.KIT_PIECES[pid]
    sockets = {k: list(v) for k, v in spec.get("sockets", {}).items()}
    if pid.startswith("rib_") and "top" in sockets:
        sockets["top"] = [0.0, 0.0, DECK_H]  # ribs stack deck-to-deck like the walls
    for k, v in extra.items():
        sockets[k] = [v.x + shift.x, v.y + shift.y, v.z + shift.z]
    for k, v in sockets.items():
        e = bpy.data.objects.new(f"{pid}__SNAP_{k}", None)  # unique in the .blend; bare name at export
        e.empty_display_type = "SINGLE_ARROW" if k.startswith("surface") else "PLAIN_AXES"
        e.empty_display_size = 0.18
        e.location = v
        col.objects.link(e)
        e.parent = root
        e["snap_socket"] = k
    root["snap_piece"] = pid
    root["snap_pack"] = "scifi"
    root.location.x = offset_x

    entry = {
        "id": pid,
        "pack": "scifi",
        "glb": f"res://assets/models/snap_kit/scifi/{pid}.glb",
        "pivot": {"wall": "wall_line_floor", "frame": "footprint_centre_floor", "unit": "footprint_centre_floor"}[kind],
        "front": "+Y blender / -Z godot",
        "bounds_min": [round(c, 3) for c in lo],
        "bounds_max": [round(c, 3) for c in hi],
        "nominal_size": spec.get("size"),
        "sockets": {k: [round(c, 4) for c in v] for k, v in sockets.items()},
        "tris": _tris(vis),
        "collider_tris": _tris(colo),
        "cleanup": clean,
    }
    if pid in DOORS:
        entry["door"] = DOORS[pid]
    return {"root": root, "vis": vis, "col": colo, "collection": col, "entry": entry}


def export_piece(res: dict[str, Any], path: str) -> None:
    root = res["root"]
    ox = root.location.x
    root.location.x = 0.0
    bpy.ops.object.select_all(action="DESELECT")
    objs = [root] + list(root.children)
    # Blender names are global, so every piece's sockets live as "<piece>__SNAP_x"; free the bare
    # "SNAP_x" names, give them to this piece for the export, then put everything back.
    sock = [o for o in objs if "__SNAP_" in o.name]
    for o in sock:
        bare = o.name.split("__", 1)[1]
        other = bpy.data.objects.get(bare)
        if other is not None:
            other.name = f"_tmp_{bare}"
        o.name = bare
    for o in objs:
        o.hide_set(False)
        o.hide_render = False
        o.select_set(True)
    with contextlib.redirect_stdout(io.StringIO()):
        bpy.ops.export_scene.gltf(
            filepath=path, export_format="GLB", use_selection=True, export_apply=True,
            export_yup=True, export_vertex_color="ACTIVE", export_animations=False, export_extras=True,
        )
    for o in sock:
        o.name = f"{root.name}__{o.name}"
    root.location.x = ox
    if res["col"]:
        res["col"].hide_render = True


def to_godot(v: list[float]) -> list[float]:
    return [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]


def main(only: list[str] | None = None, export: bool = True, fast: bool = False, save_blend: bool = True) -> dict[str, Any]:
    kit._init_dirs(8 if fast else 22)
    edge_split = 1.50 if fast else kit.SPLIT
    for c in list(bpy.data.collections):
        if c.name == "SNAP_KIT_SCIFI" or c.name.startswith("SNAP_"):
            for o in list(c.objects):
                bpy.data.objects.remove(o, do_unlink=True)
            bpy.data.collections.remove(c)
    for m in list(bpy.data.meshes):
        if m.users == 0:
            bpy.data.meshes.remove(m)
    top = bpy.data.collections.new("SNAP_KIT_SCIFI")
    bpy.context.scene.collection.children.link(top)

    ids = [p for p in kit.KIT_PIECES if (not only or p in only)]
    results, x = {}, 0.0
    for pid in ids:
        res = build_piece(pid, top, 0.0, edge_split)
        lo, hi = res["entry"]["bounds_min"], res["entry"]["bounds_max"]
        x += -lo[0]
        res["root"].location.x = x
        x += hi[0] + 1.0
        results[pid] = res
        print(f"[snap_kit] {pid}: {res['entry']['tris']} tris, collider {res['entry']['collider_tris']}, "
              f"bounds {lo} .. {hi}, removed {res['entry']['cleanup']['dup_faces_removed']} dup faces")

    if export:
        os.makedirs(OUT_DIR, exist_ok=True)
        for pid, res in results.items():
            export_piece(res, os.path.join(OUT_DIR, f"{pid}.glb"))
        cat = {"version": 1, "metrics": kit.KIT_METRICS, "axes": "sockets/bounds in Blender (+X starboard, +Y fore, +Z up); "
               "godot_sockets = (x, z, -y)", "pieces": {}}
        if os.path.exists(CATALOG):
            try:
                old = json.load(open(CATALOG, "r", encoding="utf-8"))
                cat["pieces"] = {k: v for k, v in old.get("pieces", {}).items() if v.get("pack") != "scifi" or (k not in results and k in BUILDERS)}  # retired pieces drop out
            except (OSError, ValueError):
                pass
        for pid, res in results.items():
            e = dict(res["entry"])
            e["godot_sockets"] = {k: to_godot(v) for k, v in e["sockets"].items()}
            cat["pieces"][pid] = e
        os.makedirs(os.path.dirname(CATALOG), exist_ok=True)
        with open(CATALOG, "w", encoding="utf-8") as f:
            json.dump(cat, f, indent=1)
        print(f"[snap_kit] wrote {len(results)} GLBs to {OUT_DIR} and {CATALOG}")
    if save_blend and export:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT_DIR, "scifi_kit.blend"), copy=True)
    return results


if __name__ == "__main__" and bpy.app.background:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--fast", action="store_true")
    ap.add_argument("--no-blend", action="store_true")
    a = ap.parse_args(argv)
    main(a.only, True, a.fast, not a.no_blend)
