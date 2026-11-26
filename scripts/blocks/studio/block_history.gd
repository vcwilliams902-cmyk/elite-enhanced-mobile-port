class_name BlockHistory
extends RefCounted

## Transaction-based Undo / Redo stack for BlockGrid edits (both single bricks and bulk WorldEdit ops).
## Each entry records a list of atomic actions ("add", "remove", "recolor", "props", "resize") with enough
## snapshot data to reverse or reapply them cleanly even when brick IDs change on re-placement.

const MAX_ENTRIES := 100

var _undo: Array = []   # Array of {"label": String, "ops": Array}
var _redo: Array = []
var _active: Dictionary = {}   # currently open transaction, or {}


func is_open() -> bool:
	return not _active.is_empty()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo_label() -> String:
	return String(_undo[-1]["label"]) if not _undo.is_empty() else ""


func redo_label() -> String:
	return String(_redo[-1]["label"]) if not _redo.is_empty() else ""


func clear() -> void:
	_undo.clear()
	_redo.clear()
	_active = {}


## Start recording a group of changes as a single undo step.
func begin(label: String) -> void:
	if not _active.is_empty():
		commit()
	_active = {"label": label, "ops": []}


## Finish the open transaction and push it onto the undo stack (discarded if empty).
func commit() -> void:
	if _active.is_empty():
		return
	var ops: Array = _active["ops"]
	if not ops.is_empty():
		_undo.append(_active)
		if _undo.size() > MAX_ENTRIES:
			_undo.pop_front()
		_redo.clear()
	_active = {}


## Discard an open transaction without pushing it.
func cancel() -> void:
	_active = {}


static func snapshot(rec: Dictionary) -> Dictionary:
	return {
		"part": String(rec["part"]),
		"mat": String(rec["mat"]),
		"origin": rec["origin"] as Vector3i,
		"size": rec["size"] as Vector3i,
		"rot_y": int(rec["rot_y"]),
		"tilt_x": int(rec["tilt_x"]),
		"props": (rec.get("props", {}) as Dictionary).duplicate(true),
	}


func record_add(rec: Dictionary) -> void:
	if _active.is_empty():
		return
	(_active["ops"] as Array).append({"kind": "add", "data": snapshot(rec)})


func record_remove(rec: Dictionary) -> void:
	if _active.is_empty():
		return
	(_active["ops"] as Array).append({"kind": "remove", "data": snapshot(rec)})


func record_modify(before: Dictionary, after: Dictionary) -> void:
	if _active.is_empty():
		return
	(_active["ops"] as Array).append({
		"kind": "modify",
		"before": before.duplicate(true),
		"after": after.duplicate(true),
	})


## Undo the latest transaction on `grid`. Returns its label, or "" if nothing to undo.
func undo(grid: BlockGrid) -> String:
	if not _active.is_empty():
		commit()
	if _undo.is_empty():
		return ""
	var entry: Dictionary = _undo.pop_back()
	var ops: Array = entry["ops"]
	for i in range(ops.size() - 1, -1, -1):
		var op: Dictionary = ops[i]
		match String(op["kind"]):
			"add":
				_remove_matching(grid, op["data"] as Dictionary)
			"remove":
				_place_snapshot(grid, op["data"] as Dictionary)
			"modify":
				_remove_matching(grid, op["after"] as Dictionary)
				_place_snapshot(grid, op["before"] as Dictionary)
	grid.flush()
	_redo.append(entry)
	return String(entry["label"])


## Redo the latest undone transaction on `grid`. Returns its label, or "" if nothing to redo.
func redo(grid: BlockGrid) -> String:
	if not _active.is_empty():
		commit()
	if _redo.is_empty():
		return ""
	var entry: Dictionary = _redo.pop_back()
	var ops: Array = entry["ops"]
	for op: Dictionary in ops:
		match String(op["kind"]):
			"add":
				_place_snapshot(grid, op["data"] as Dictionary)
			"remove":
				_remove_matching(grid, op["data"] as Dictionary)
			"modify":
				_remove_matching(grid, op["before"] as Dictionary)
				_place_snapshot(grid, op["after"] as Dictionary)
	grid.flush()
	_undo.append(entry)
	return String(entry["label"])


static func _place_snapshot(grid: BlockGrid, d: Dictionary) -> int:
	return grid.place_brick(
		d["origin"] as Vector3i,
		String(d["part"]),
		String(d["mat"]),
		int(d["rot_y"]),
		int(d["tilt_x"]),
		true,
		d["size"] as Vector3i,
		(d.get("props", {}) as Dictionary).duplicate(true)
	)


static func _remove_matching(grid: BlockGrid, d: Dictionary) -> bool:
	var target_origin: Vector3i = d["origin"] as Vector3i
	var target_part := String(d["part"])
	var target_size: Vector3i = d["size"] as Vector3i
	for id: int in grid.bricks.keys():
		var r: Dictionary = grid.bricks[id]
		if (r["origin"] as Vector3i) == target_origin \
				and String(r["part"]) == target_part \
				and (r["size"] as Vector3i) == target_size:
			return grid.remove_brick(id)
	# Fallback: match by origin + part only
	for id: int in grid.bricks.keys():
		var r: Dictionary = grid.bricks[id]
		if (r["origin"] as Vector3i) == target_origin and String(r["part"]) == target_part:
			return grid.remove_brick(id)
	return false
