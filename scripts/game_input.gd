class_name GameInput

## Controller-first menu input. Every menu is driven by these actions; the mouse and keyboard map onto them.
##
##   ui_accept / ui_cancel   A / B          (Enter, Space / Escape)
##   ui_up/down/left/right   D-pad, left stick (arrow keys)   - Godot's defaults already carry these
##   menu_tab_prev / _next   LB / RB        (Q / E)
##   station_menu            Y              (E while docked, handled by the playground)
##   pause_menu              Start          (Esc, handled by the playground)
##
## Registered at runtime, so project.godot stays as the editor wrote it. Safe to call more than once.

const TAB_PREV := "menu_tab_prev"
const TAB_NEXT := "menu_tab_next"
const STATION_MENU := "station_menu"
const PAUSE := "pause_menu"


static func ensure_actions() -> void:
	_add_joy_button("ui_accept", JOY_BUTTON_A)
	_add_joy_button("ui_cancel", JOY_BUTTON_B)
	_ensure_action(TAB_PREV)
	_add_joy_button(TAB_PREV, JOY_BUTTON_LEFT_SHOULDER)
	_add_key(TAB_PREV, KEY_Q)
	_ensure_action(TAB_NEXT)
	_add_joy_button(TAB_NEXT, JOY_BUTTON_RIGHT_SHOULDER)
	_add_key(TAB_NEXT, KEY_E)
	_ensure_action(STATION_MENU)
	_add_joy_button(STATION_MENU, JOY_BUTTON_Y)
	_ensure_action(PAUSE)
	_add_joy_button(PAUSE, JOY_BUTTON_START)  # Esc is handled by the playground's own key code


static func _ensure_action(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.5)


static func _add_joy_button(action: String, button: JoyButton) -> void:
	_ensure_action(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == button:
			return
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.device = -1  # any controller
	InputMap.action_add_event(action, ev)


static func _add_key(action: String, key: Key) -> void:
	_ensure_action(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventKey and (e as InputEventKey).physical_keycode == key:
			return
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)
