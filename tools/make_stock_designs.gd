extends SceneTree

## Writes the stock prop designs (.2kbp) into res://data/blueprints/. Every prop is built on the 0.1 m micro grid
## from stretched bricks, sitting on y = 0 and centred on x/z. Run from the project folder:
##   godot --headless --path . --script res://tools/make_stock_designs.gd
## (Thumbnails are rendered separately, in a window.)


func _initialize() -> void:
	DesignLibrary.stock_dir = DesignLibrary.STOCK_DIR
	var made := 0
	for spec: Array in [
		["Bench", _bench],
		["Cafe Table", _cafe_table],
		["Planter", _planter],
		["Lamp Post", _lamp_post],
		["Kiosk Counter", _kiosk],
		["Shop Front", _shop_front],
	]:
		var g := BlockGrid.new()
		g.cell_m = 0.1
		g.grid_name = String(spec[0])
		(spec[1] as Callable).call(g)
		var ref := DesignLibrary.save(DesignLibrary.make(g, String(spec[0]), "prop"), "stock")
		print("%s -> %s (%d bricks)" % [spec[0], ref, g.bricks.size()])
		if ref != "":
			made += 1
		g.free()
	print("made %d stock designs in %s" % [made, DesignLibrary.STOCK_DIR])
	quit()


func _put(g: BlockGrid, o: Vector3i, part: String, mat: String, size: Vector3i, ry: int = 0, props: Dictionary = {}) -> void:
	var id := g.place_brick(o, part, mat, ry, 0, true, size)
	if id <= 0:
		push_error("blocked: %s at %s" % [part, o])
	elif not props.is_empty():
		g.set_brick_props(id, props)


## 2.0 m long seat on two slate legs, with a back rest and a rounded top rail.
func _bench(g: BlockGrid) -> void:
	for x: int in [-9, 7]:
		_put(g, Vector3i(x, 0, -2), "brick_1x1", "hull_slate", Vector3i(2, 4, 4))
	_put(g, Vector3i(-10, 4, -3), "seat", "tng_wood", Vector3i(20, 1, 5))   # three sitting spots
	_put(g, Vector3i(-10, 5, -3), "brick_1x1", "tng_wood", Vector3i(20, 4, 1))
	_put(g, Vector3i(-10, 9, -3), "slope_1x1", "tng_wood", Vector3i(20, 1, 1))


## Round 0.6 m table on a white stem and a slate foot, 0.8 m high.
func _cafe_table(g: BlockGrid) -> void:
	_put(g, Vector3i(-4, 0, -4), "pillar_1x2", "hull_slate", Vector3i(8, 1, 8))
	_put(g, Vector3i(-1, 1, -1), "pillar_1x2", "hull_white", Vector3i(2, 6, 2))
	_put(g, Vector3i(-3, 7, -3), "pillar_1x2", "lcars_amber", Vector3i(6, 1, 6))


## 1.2 m square planter box with a mound of green on top.
func _planter(g: BlockGrid) -> void:
	_put(g, Vector3i(-6, 0, -6), "brick_1x1", "hull_slate", Vector3i(12, 4, 12))
	_put(g, Vector3i(-6, 4, -6), "brick_1x1", "hull_white", Vector3i(12, 1, 12))
	_put(g, Vector3i(-5, 5, -5), "pillar_1x2", "leaf_green", Vector3i(10, 4, 10))
	_put(g, Vector3i(-3, 9, -3), "pillar_1x2", "leaf_green", Vector3i(6, 3, 6))


## 3.4 m lamp post with a glowing head.
func _lamp_post(g: BlockGrid) -> void:
	_put(g, Vector3i(-2, 0, -2), "pillar_1x2", "hull_slate", Vector3i(4, 1, 4))
	_put(g, Vector3i(-1, 1, -1), "pillar_1x2", "hull_white", Vector3i(2, 30, 2))
	_put(g, Vector3i(-3, 31, -3), "pillar_1x2", "hull_slate", Vector3i(6, 1, 6))
	_put(g, Vector3i(-2, 32, -2), "light_panel", "glow_light", Vector3i(4, 2, 4), 0, {"color": "warm", "energy": "normal"})


## 2.2 m shop counter: wooden front, white top, a LCARS till at the back.
func _kiosk(g: BlockGrid) -> void:
	_put(g, Vector3i(-10, 0, -4), "brick_1x1", "tng_wood", Vector3i(20, 9, 8))
	_put(g, Vector3i(-11, 9, -5), "brick_1x1", "hull_white", Vector3i(22, 1, 10))
	_put(g, Vector3i(-5, 10, 2), "terminal", "lcars_amber", Vector3i(10, 3, 2), 2, {"service": "shop"})


## 4 m shop front facing +Z (its sign and light on that side): pillars, two glass windows, a sliding door, a lit "SHOP" sign above.
func _shop_front(g: BlockGrid) -> void:
	_put(g, Vector3i(-20, 0, 0), "brick_1x1", "tng_beige", Vector3i(4, 30, 2))       # left pillar
	_put(g, Vector3i(16, 0, 0), "brick_1x1", "tng_beige", Vector3i(4, 30, 2))        # right pillar
	_put(g, Vector3i(-16, 0, 0), "brick_1x1", "tng_beige", Vector3i(12, 4, 2))       # window sills
	_put(g, Vector3i(4, 0, 0), "brick_1x1", "tng_beige", Vector3i(12, 4, 2))
	_put(g, Vector3i(-16, 4, 0), "brick_1x1", "glass_cyan", Vector3i(12, 20, 1))     # windows
	_put(g, Vector3i(4, 4, 0), "brick_1x1", "glass_cyan", Vector3i(12, 20, 1))
	_put(g, Vector3i(-4, 0, 0), "door", "hull_slate", Vector3i(8, 22, 1))            # sliding door, 2.2 m
	_put(g, Vector3i(-4, 22, 0), "brick_1x1", "tng_beige", Vector3i(8, 2, 2))        # over the door
	_put(g, Vector3i(-16, 24, 0), "brick_1x1", "tng_beige", Vector3i(32, 2, 2))      # lintel
	_put(g, Vector3i(-12, 26, 0), "sign_panel", "hull_slate", Vector3i(24, 4, 1), 0, {"text": "SHOP", "color": "amber"})
	_put(g, Vector3i(-20, 30, 0), "brick_1x1", "lcars_amber", Vector3i(40, 2, 3))    # top band
	_put(g, Vector3i(-3, 23, 2), "light_panel", "glow_light", Vector3i(6, 1, 2), 0, {"color": "warm", "energy": "low"})
