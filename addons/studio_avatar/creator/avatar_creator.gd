extends Control
## Mini character creator / wardrobe viewer. Dev tool for hand-crafting named NPCs, or a player-facing
## Mii-maker. Tabs: Face, Hair, Body, Species, Outfit, Gear, Colors, DNA (copy/paste). Everything edits one AvatarDNA.

signal dna_changed(dna: AvatarDNA)

@export var packs: PackedStringArray = AvatarCatalog.ALL_PACKS
## "ps2": the ps2_kit bodies (converted packs only: no fantasy, gear or species yet). "classic": the original kit.
@export_enum("ps2", "classic") var style: String = "ps2"
## Species the Randomize button draws from (AvatarRandomizer.SPECIES keys).
@export var species_pool: PackedStringArray = AvatarRandomizer.species_names()
## Odds that Randomize makes an animal species fully anthro (muzzle and fur) instead of ears and tail only.
@export_range(0.0, 1.0) var anthro_chance: float = 0.4

var dna: AvatarDNA
var avatar: StudioAvatar
var rng := RandomNumberGenerator.new()
var _pivot: Node3D
var _tabs: TabContainer
var _code: TextEdit
var _status: Label
var _building := false


func _ready() -> void:
	rng.randomize()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var split := HSplitContainer.new()
	split.set_anchors_preset(Control.PRESET_FULL_RECT)
	split.split_offset = 560
	add_child(split)
	split.add_child(_make_viewport())
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(380, 0)
	split.add_child(side)
	var top := HBoxContainer.new()
	side.add_child(top)
	_button(top, "Randomize", _on_randomize)
	_button(top, "Random face", _on_random_face)
	_button(top, "Random colours", _on_random_colors)
	var anims := OptionButton.new()
	for a in ["Idle", "Walk", "Run", "Talk", "Wave", "Sit"]:
		anims.add_item(a)
	anims.item_selected.connect(func(i): avatar.play(anims.get_item_text(i)))
	top.add_child(anims)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(_tabs)
	_status = Label.new()
	side.add_child(_status)
	dna = _roll({"packs": packs, "species_pool": species_pool, "anthro_chance": anthro_chance})
	avatar.dna = dna
	_rebuild_tabs()


func _process(delta: float) -> void:
	if _pivot and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_pivot.rotate_y(delta * 0.35)


func _make_viewport() -> Control:
	var box := SubViewportContainer.new()
	box.stretch = true
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vp := SubViewport.new()
	vp.size = Vector2i(560, 720)
	vp.msaa_3d = Viewport.MSAA_4X
	box.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.20, 0.24, 0.34)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.60, 0.75)
	env.environment.ambient_light_energy = 0.6
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -32, 0)
	sun.light_energy = 1.3
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 38
	vp.add_child(cam)
	cam.ready.connect(func(): cam.look_at_from_position(Vector3(0, 1.05, 2.6), Vector3(0, 0.92, 0)))
	_pivot = Node3D.new()
	vp.add_child(_pivot)
	avatar = StudioAvatar.new()
	avatar.style = style
	avatar.packs = packs
	avatar.dna = AvatarDNA.new()
	_pivot.add_child(avatar)
	box.gui_input.connect(func(e):
		if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_pivot.rotate_y(e.relative.x * 0.01))
	return box


# ------------------------------------------------------------------ tabs
func _rebuild_tabs() -> void:
	_building = true
	for c in _tabs.get_children():
		_tabs.remove_child(c)
		c.queue_free()
	var b := dna.body_type
	var face := _tab("Face")
	_choice(face, "Eyes", AvatarCatalog.face_options("eyes"), dna.eyes, func(v): dna.eyes = v)
	_color(face, "Eye colour", dna.eye_color, func(c): dna.eye_color = c)
	_choice(face, "Brows", AvatarCatalog.face_options("brows"), dna.brows, func(v): dna.brows = v)
	_choice(face, "Nose", AvatarCatalog.face_options("noses"), dna.nose, func(v): dna.nose = v)
	_choice(face, "Mouth", AvatarCatalog.face_options("mouths"), dna.mouth, func(v): dna.mouth = v)
	_slider(face, "Eye height", dna.eye_offset_y, func(v): dna.eye_offset_y = v)
	_slider(face, "Eye spacing", dna.eye_spacing, func(v): dna.eye_spacing = v)
	_slider(face, "Mouth height", dna.mouth_offset_y, func(v): dna.mouth_offset_y = v)
	_multi(face, "Details", AvatarCatalog.face_options("details"), dna.face_details, 4, func(v): dna.face_details = v)

	var hair := _tab("Hair")
	_choice(hair, "Hairstyle", _list("hair", b), dna.hair, func(v): dna.hair = v)
	_choice(hair, "Hat", _with_none(_list("hat", "")), dna.hat, func(v): dna.hat = v)
	_color(hair, "Hair colour", dna.palette.get("hair", Color.BLACK), func(c): dna.palette["hair"] = c)
	var hs := Label.new()
	hs.text = "Flat-crown styles for hats: " + ", ".join(AvatarCatalog.hat_safe_hair()).replace("Hair_", "")
	hs.autowrap_mode = TextServer.AUTOWRAP_WORD
	hair.add_child(hs)

	var body := _tab("Body")
	_choice(body, "Body type", PackedStringArray(["M", "F"]), b, func(v): _set_body(v), false)
	if not _ps2():  # the ps2 body is the head: no separate head shapes yet
		_choice(body, "Head", AvatarCatalog.parts("head", b), dna.head, func(v): dna.head = v)
	_fslider(body, "Height", dna.height_scale, func(v): dna.height_scale = v)
	_fslider(body, "Build", dna.width_scale / dna.height_scale, func(v): dna.width_scale = dna.height_scale * v)
	_color(body, "Skin", dna.palette.get("skin", Color.WHITE), func(c): dna.palette["skin"] = c)

	var spt := _tab("Species")
	var sp_names := _with_none(species_pool)
	_choice(spt, "Roll species", sp_names, "", func(v): _roll_species(v, false))
	var anthro_names := _with_none(PackedStringArray(Array(species_pool).filter(func(n): return AvatarRandomizer.has_anthro(n))))
	_choice(spt, "Roll anthro", anthro_names, "", func(v): _roll_species(v, true))
	for f in [["Muzzle", "muzzle"], ["Horns", "horns"], ["Tusks", "tusks"], ["Beard", "beard"], ["Ears", "ears"], ["Tail", "tail"]]:
		var key: String = f[1]
		_choice(spt, f[0], _with_none(AvatarCatalog.parts(key)), dna.get(key), func(v): dna.set(key, v))
	_color(spt, "Horn colour", dna.palette.get("horn", AvatarCatalog.default_color("horn")), func(c): dna.palette["horn"] = c)
	_color(spt, "Markings", dna.palette.get("markings", AvatarCatalog.default_color("markings")), func(c): dna.palette["markings"] = c)
	_color(spt, "Nose", dna.palette.get("nose", AvatarCatalog.default_color("nose")), func(c): dna.palette["nose"] = c)
	var note := Label.new()
	note.text = "Ears and tails take the hair colour; fins, muzzles, devil, lizard and shark tails take the skin colour (fur, for anthro characters). Markings colour inner ears, tail tips, bellies and the underside of muzzles. A muzzle replaces the drawn nose and mouth."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	spt.add_child(note)
	var issues := dna.conflicts()
	if not issues.is_empty():
		var warn := Label.new()
		warn.text = "Clashes: " + "; ".join(issues)
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD
		warn.modulate = Color(1.0, 0.75, 0.4)
		spt.add_child(warn)

	if _ps2():  # species features are not converted to the ps2 style yet
		var page := spt.get_parent()  # the tab page is the ScrollContainer around it
		_tabs.remove_child(page)
		page.queue_free()

	var outfit := _tab("Outfit")
	_choice(outfit, "Torso", _list("torso", b), dna.torso, func(v): _set_torso(v))
	var suggested := AvatarCatalog.legs_for(dna.torso)
	_choice(outfit, "Legs", _list("legs", b), dna.legs, func(v): dna.legs = v)
	if not suggested.is_empty():
		var tip := Label.new()
		tip.text = "Clip-tested with: " + ", ".join(suggested)
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD
		outfit.add_child(tip)
	_choice(outfit, "Shoes", _list("shoes", ""), dna.shoes, func(v): dna.shoes = v)
	_multi(outfit, "Accessories", _list("acc", ""), dna.accessories, 3, func(v): dna.accessories = v)

	if packs.has("pack_gear") and not _ps2():
		var gt := _tab("Gear")
		var worn := [dna.torso, dna.legs, dna.shoes]
		for f in [["Shoulders", "shoulders"], ["Wrists", "wrists"], ["Belt", "belt"], ["Back", "back"], ["Shins", "shins"]]:
			var key: String = f[1]
			var fits := PackedStringArray(Array(AvatarCatalog.parts(key, b, packs)).filter(
				func(g): return g == dna.get(key) or not Array(AvatarCatalog.gear_clashes(g)).any(func(p): return worn.has(p))))
			_choice(gt, f[0], _with_none(fits), dna.get(key), func(v): dna.set(key, v))
		_color(gt, "Gear colour", dna.palette.get("gear", AvatarCatalog.default_color("gear")), func(c): dna.palette["gear"] = c)
		var gn := Label.new()
		gn.text = "Only pieces that fit the current torso, legs and shoes are listed. Gear colour is for cloaks, sashes, fur and pads; metal and leather follow the Colors tab."
		gn.autowrap_mode = TextServer.AUTOWRAP_WORD
		gt.add_child(gn)
		var gi := dna.conflicts()
		if not gi.is_empty():
			var gw := Label.new()
			gw.text = "Clashes: " + "; ".join(gi)
			gw.autowrap_mode = TextServer.AUTOWRAP_WORD
			gw.modulate = Color(1.0, 0.75, 0.4)
			gt.add_child(gw)

	var cols := _tab("Colors")
	for k in ["primary", "secondary", "pants", "shoes", "accent", "metal", "leather", "sole"]:
		_color(cols, k.capitalize(), dna.palette.get(k, AvatarCatalog.default_color(k)), func(c): dna.palette[k] = c)

	var dtab := _tab("DNA")
	_code = TextEdit.new()
	_code.custom_minimum_size = Vector2(0, 160)
	_code.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_code.text = dna.to_code()
	dtab.add_child(_code)
	var row := HBoxContainer.new()
	dtab.add_child(row)
	_button(row, "Copy", func(): DisplayServer.clipboard_set(dna.to_code()); _say("DNA copied"))
	_button(row, "Paste", func(): _code.text = DisplayServer.clipboard_get())
	_button(row, "Apply", _on_apply_code)
	_button(row, "Save .tres", _on_save)
	_building = false


func _tab(title: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = title
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	return v


func _row(parent: Control, label: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(110, 0)
	h.add_child(l)
	return h


func _choice(parent: Control, label: String, items: PackedStringArray, current: String, apply: Callable, refresh := true) -> void:
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in items.size():
		o.add_item(items[i] if items[i] != "" else "(none)")
		if items[i] == current:
			o.select(i)
	o.item_selected.connect(func(i): apply.call(items[i]); _changed(refresh))
	_row(parent, label).add_child(o)


func _color(parent: Control, label: String, c: Color, apply: Callable) -> void:
	var p := ColorPickerButton.new()
	p.color = c
	p.edit_alpha = false
	p.custom_minimum_size = Vector2(120, 28)
	p.color_changed.connect(func(nc): apply.call(nc); _changed(false))
	_row(parent, label).add_child(p)


func _slider(parent: Control, label: String, v: int, apply: Callable) -> void:
	var s := HSlider.new()
	s.min_value = -4
	s.max_value = 4
	s.step = 1
	s.value = v
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(x): apply.call(int(x)); _changed(false))
	_row(parent, label).add_child(s)


func _fslider(parent: Control, label: String, v: float, apply: Callable) -> void:
	var s := HSlider.new()
	s.min_value = 0.85
	s.max_value = 1.15
	s.step = 0.01
	s.value = v
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(x): apply.call(x); _changed(false))
	_row(parent, label).add_child(s)


func _multi(parent: Control, label: String, items: PackedStringArray, current: PackedStringArray, limit: int, apply: Callable) -> void:
	var l := Label.new()
	l.text = "%s (up to %d)" % [label, limit]
	parent.add_child(l)
	var grid := GridContainer.new()
	grid.columns = 2
	parent.add_child(grid)
	var boxes: Array[CheckBox] = []
	for it in items:
		var cb := CheckBox.new()
		cb.text = it.replace("Acc_", "")
		cb.button_pressed = current.has(it)
		boxes.append(cb)
		grid.add_child(cb)
		cb.toggled.connect(func(_on):
			var sel := PackedStringArray()
			for i in boxes.size():
				if boxes[i].button_pressed:
					sel.append(items[i])
			if sel.size() > limit:
				cb.set_pressed_no_signal(false)
				sel.remove_at(sel.find(it))
			apply.call(sel)
			_changed(false))


func _with_none(items: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray([""])
	out.append_array(items)
	return out


func _button(parent: Control, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)


# ------------------------------------------------------------------ edits
func _changed(refresh_tabs: bool) -> void:
	if _building:
		return
	avatar.dna = dna
	if _code:
		_code.text = dna.to_code()
	dna_changed.emit(dna)
	if refresh_tabs:
		_rebuild_tabs.call_deferred()


func _ps2() -> bool:
	return style == "ps2"


## A whole random character; in the ps2 style only converted parts and plain humans.
func _roll(opts: Dictionary) -> AvatarDNA:
	if not _ps2():
		return AvatarRandomizer.random(rng, opts)
	var o := opts.duplicate()
	o["packs"] = AvatarCatalog.PS2_PACKS
	o.erase("species_pool")
	o.erase("anthro_chance")
	o["species"] = "human"
	var d := AvatarRandomizer.random(rng, o)
	StudioAvatar.ps2_sanitize(d, rng)
	return d


## Parts offered for a slot: converted ones for the current body in the ps2 style.
func _list(slot: String, body: String) -> PackedStringArray:
	if _ps2():
		return AvatarCatalog.ps2_parts(slot, dna.body_type)
	return AvatarCatalog.parts(slot, body, packs if slot != "hair" else AvatarCatalog.ALL_PACKS)


func _set_body(b: String) -> void:
	if b == dna.body_type:
		return
	var keep := dna
	var fresh := _roll({"packs": packs, "body": b})
	fresh.palette = keep.palette
	fresh.eyes = keep.eyes
	fresh.brows = keep.brows
	fresh.nose = keep.nose
	fresh.mouth = keep.mouth
	fresh.eye_color = keep.eye_color
	fresh.hair = keep.hair
	for k in AvatarDNA.FEATURES:
		fresh.set(k, keep.get(k))
	for k in AvatarDNA.GEAR:  # same piece in the other body size, if it fits the new outfit
		var g: String = keep.get(k).replace("_%s_" % keep.body_type, "_%s_" % b)
		var ok := g != "" and AvatarCatalog.has_part(g)
		for p in AvatarCatalog.gear_clashes(g):
			ok = ok and not [fresh.torso, fresh.legs, fresh.shoes].has(p)
		fresh.set(k, g if ok else "")
	dna = fresh


func _set_torso(t: String) -> void:
	dna.torso = t
	var ok := AvatarCatalog.legs_for(t)
	if not ok.is_empty() and not ok.has(dna.legs):
		dna.legs = ok[0]
	var hint := AvatarCatalog.palette_hint(t)  # a new uniform starts in its usual colours
	for k: String in hint:
		if k != "match":
			dna.palette[k] = AvatarRandomizer.pick(rng, hint[k])
	for k: String in hint.get("match", {}):
		dna.palette[k] = dna.palette[hint["match"][k]]


func _on_randomize() -> void:
	dna = _roll({"packs": packs, "species_pool": species_pool, "anthro_chance": anthro_chance})
	_changed(true)


## Re-roll only the species parts and skin / hair / horn colours, keeping face and outfit.
func _roll_species(sp_name: String, anthro: bool) -> void:
	if sp_name == "":
		AvatarRandomizer.apply_species(rng, dna, {})
		return
	var r := AvatarRandomizer.random(rng, {"packs": packs, "species": sp_name, "body": dna.body_type, "anthro": anthro})
	for k in AvatarDNA.FEATURES:
		dna.set(k, r.get(k))
	for k in ["skin", "hair", "horn", "markings", "nose"]:
		dna.palette[k] = r.palette[k]
	if dna.muzzle != "":
		dna.eye_offset_y = mini(dna.eye_offset_y, -1)
		var det := dna.face_details.duplicate()
		for d in ["whiskers", "fur_cheeks", "scales"]:
			if r.face_details.has(d) and not det.has(d) and det.size() < 4:
				det.append(d)
		dna.face_details = det
	if sp_name == "elf":
		dna.head = r.head
	if r.eyes == "slit":
		dna.eyes = r.eyes
	if not dna.conflicts().is_empty():
		dna.hat = ""


func _on_random_face() -> void:
	var r := AvatarRandomizer.random(rng, {"packs": packs, "body": dna.body_type})
	for k in ["eyes", "brows", "nose", "mouth", "face_details", "eye_color", "eye_offset_y", "eye_spacing", "mouth_offset_y"]:
		dna.set(k, r.get(k))
	_changed(true)


func _on_random_colors() -> void:
	var r := AvatarRandomizer.random(rng, {"packs": packs})
	dna.palette = r.palette
	_changed(true)


func _on_apply_code() -> void:
	var d := AvatarDNA.from_code(_code.text)
	if d == null:
		_say("Not a valid DNA code")
		return
	var missing := d.missing_parts(packs)
	if not missing.is_empty():
		_say("Missing in this game's packs: " + ", ".join(missing))
	dna = d
	_changed(true)


func _on_save() -> void:
	var dir := "user://avatars"
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/avatar_%d.tres" % [dir, Time.get_unix_time_from_system()]
	ResourceSaver.save(dna.duplicate(true), path)
	_say("Saved " + ProjectSettings.globalize_path(path))


func _say(t: String) -> void:
	_status.text = t
