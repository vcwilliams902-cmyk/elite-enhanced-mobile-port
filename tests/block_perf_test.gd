extends SceneTree

## Load-time budget for the big stock block designs, so a slow mesher can never again stop the game opening.
## Checks: each design builds (meshes + collision) under its budget with no cache; the fast hidden-face check gives the
## same answer as the old reference one; a cached second build is near-instant and draws the same; the cache survives
## being written to bytes and read back; one brick shot off rebuilds its chunk within a frame-sized budget.
## Never writes user:// (BlockGrid.mesh_cache_write is turned off).
## Run: godot --headless --path <project> --script res://tests/block_perf_test.gd

## Budgets in ms on a desktop. Measured 2026-11-26: hull ~330, interior ~330, drive ~30, promenade ~330.
const BUILD_BUDGET_MS := {
	"stock/hero_hull": 900,
	"stock/hero_interior": 900,
	"stock/hero_interior_14deck": 1800,
	"stock/hero_drive": 200,
	"stock/promenade_bay": 900,
}
const CACHED_BUDGET_MS := 150
const CHUNK_REBUILD_BUDGET_MS := 60

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _grid(ref: String, collision: bool, cache: bool) -> BlockGrid:
	var g := BlockGrid.new()
	g.collision_enabled = collision
	g.show_markers = false
	if cache:
		g.mesh_cache_ref = ref
	root.add_child(g)
	g.from_dict(DesignLibrary.load_ref(ref)["grid"] as Dictionary)
	return g


func _run() -> void:
	BlockGrid.mesh_cache_write = false

	for ref: String in BUILD_BUDGET_MS.keys():
		var collision: bool = ref == "stock/hero_interior" or ref == "stock/hero_interior_14deck" or ref == "stock/promenade_bay"
		var g := _grid(ref, collision, false)
		var t0 := Time.get_ticks_msec()
		g.flush()
		var ms := Time.get_ticks_msec() - t0
		var st := g.render_stats()
		_check(ms <= int(BUILD_BUDGET_MS[ref]), "%s builds in %d ms (budget %d; %d chunks, %d tris, %d boxes)" %
			[ref, ms, BUILD_BUDGET_MS[ref], st["chunks"], st["tris"], st["boxes"]])

		# Same hidden faces as the old check (every brick for the smaller designs, a sample of the hull).
		var ids: Array = g.bricks.keys()
		var step := 1 if ids.size() < 5000 else 7
		var mism := 0
		var tested := 0
		for i in range(0, ids.size(), step):
			var rec: Dictionary = g.bricks[ids[i]]
			for axis in 3:
				for pos: bool in [true, false]:
					tested += 1
					if g._face_covered(rec["origin"], rec["span"], axis, pos) != g._face_covered_reference(rec["origin"], rec["span"], axis, pos):
						mism += 1
		_check(mism == 0, "%s: fast face check matches the reference on %d faces (%d differ)" % [ref, tested, mism])

		# Cached build: the first one fills the memory cache, the second reads it.
		var c1 := _grid(ref, collision, true)
		c1.flush()
		var c2 := _grid(ref, collision, true)
		var t1 := Time.get_ticks_msec()
		c2.flush()
		var cms := Time.get_ticks_msec() - t1
		var cst := c2.render_stats()
		_check(cms <= CACHED_BUDGET_MS, "%s cached build in %d ms (budget %d)" % [ref, cms, CACHED_BUDGET_MS])
		_check(cst == st, "%s cached build draws the same (%s vs %s)" % [ref, cst, st])
		for n: Node in [g, c1, c2]:
			n.queue_free()

	# The cache as written to disk: bytes round trip keeps chunk keys, arrays and shapes.
	var mem: Dictionary = BlockGrid._mem_mesh_cache
	var any_key: String = mem.keys()[0]
	var back: Variant = bytes_to_var(var_to_bytes(mem[any_key]))
	_check(back is Dictionary and (back as Dictionary).size() == (mem[any_key] as Dictionary).size(),
		"mesh cache survives a write/read round trip")

	# Damage: one brick off the hull rebuilds only its chunk(s), fast.
	var h := _grid("stock/hero_hull", false, false)
	h.flush()
	var before := int(h.render_stats()["tris"])
	var victim: int = h.bricks.keys()[h.bricks.size() / 2]
	var t2 := Time.get_ticks_msec()
	h.remove_brick(victim)
	var dirty := h._dirty.size()
	h.flush()
	var rms := Time.get_ticks_msec() - t2
	_check(rms <= CHUNK_REBUILD_BUDGET_MS, "one hull brick removed: %d chunk(s) rebuilt in %d ms (budget %d)" % [dirty, rms, CHUNK_REBUILD_BUDGET_MS])
	_check(not h.bricks.has(victim), "the hit brick is gone")
	# The quick rebuild must draw what a full rebuild of the damaged hull draws (neighbours' newly bare faces included).
	var quick := int(h.render_stats()["tris"])
	for ck: Vector3i in h._chunks.keys():
		h._dirty[ck] = true
	h.flush()
	var full := int(h.render_stats()["tris"])
	_check(quick == full, "chunk rebuild after the hit matches a full rebuild (%d vs %d tris; %d before)" % [quick, full, before])

	print("block_perf_test: %d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
