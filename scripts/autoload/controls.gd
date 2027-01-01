extends Node
## Registers every gameplay input action at startup (keyboard + gamepad),
## tracks which device (keyboard, gamepad or touch) the player used last, and gives readable prompt names.
##
## Actions are added at runtime so the project works without editing the
## InputMap by hand. You can still add more bindings in Project Settings.

signal device_changed(is_gamepad: bool)

var using_gamepad := false
var using_touch := false        # a finger was used last: on-screen controls and bigger menus
var touch_device := false       # a phone or tablet: starts with the touch layout, before the first tap
var touch_aim := Vector2.ZERO   # the on-screen stick (scripts/match/touch_pad.gd), same axes as aim_vector()
var _touched_ms := -100000

# action -> [keys, joypad buttons, [axis, direction] pairs]
const BINDINGS := {
	"aim_left": [[KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]]],
	"aim_right": [[KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]]],
	"aim_up": [[KEY_W, KEY_UP], [JOY_BUTTON_DPAD_UP], [[JOY_AXIS_LEFT_Y, -1.0]]],
	"aim_down": [[KEY_S, KEY_DOWN], [JOY_BUTTON_DPAD_DOWN], [[JOY_AXIS_LEFT_Y, 1.0]]],
	"action_main": [[KEY_J, KEY_SPACE], [JOY_BUTTON_A], []],
	"action_alt": [[KEY_K], [JOY_BUTTON_X], []],
	# One button per kind of shot. J K L for a player aiming with WASD, Z X C for one aiming with the arrows.
	"shot_normal": [[KEY_J, KEY_Z, KEY_SPACE], [JOY_BUTTON_A], []],
	"shot_loft": [[KEY_K, KEY_X], [JOY_BUTTON_X], []],
	"shot_defend": [[KEY_L, KEY_C], [JOY_BUTTON_B], []],
	"run": [[KEY_E, KEY_R], [JOY_BUTTON_Y], []],
	"send_back": [[KEY_Q], [JOY_BUTTON_B], []],
	"prev_option": [[KEY_Z], [JOY_BUTTON_LEFT_SHOULDER], []],
	"next_option": [[KEY_C], [JOY_BUTTON_RIGHT_SHOULDER], []],
	"pause": [[KEY_ESCAPE, KEY_P], [JOY_BUTTON_START], []],
	"scorecard": [[KEY_TAB], [JOY_BUTTON_BACK], []],
	"fast_forward": [[KEY_F], [], [[JOY_AXIS_TRIGGER_LEFT, 1.0]]],
}

# Human-readable names for prompts: action -> [keyboard, gamepad, touch]
const PROMPTS := {
	"aim": ["WASD / Arrows", "Left Stick", "Stick"],
	"aim_left": ["A / Left", "Left", "Left"],
	"aim_right": ["D / Right", "Right", "Right"],
	"aim_up": ["W / Up", "Up", "Up"],
	"aim_down": ["S / Down", "Down", "Down"],
	"action_main": ["J / Space", "A", "BOWL"],
	"action_alt": ["K", "X", "FIELD"],
	"shot_normal": ["J / Z", "A", "NORMAL"],
	"shot_loft": ["K / X", "X", "LOFT"],
	"shot_defend": ["L / C", "B", "DEFEND"],
	"run": ["E / R", "Y", "RUN"],
	"send_back": ["Q", "B", "STOP"],
	"prev_option": ["Z", "LB", "<"],
	"next_option": ["C", "RB", ">"],
	"options": ["Z / C", "LB / RB", "< >"],
	"pause": ["Esc", "Start", "II"],
	"scorecard": ["Tab", "Back", "Pause"],
	"fast_forward": ["Hold F", "Hold LT", "Hold >>"],
	"ui_accept": ["Enter", "A", "Tap"],
	"ui_cancel": ["Esc", "B", "Back"],
}

const DEADZONE := 0.35


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	touch_device = _is_touch_device()
	using_touch = touch_device
	for action in BINDINGS.keys():
		_register(action, BINDINGS[action])
	# Let J also confirm menus, and make sure gamepad A/B drive the UI.
	_add_key("ui_accept", KEY_J)
	_add_button("ui_accept", JOY_BUTTON_A)
	_add_button("ui_cancel", JOY_BUTTON_B)


func _register(action: String, spec: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEADZONE)
	for k in spec[0]:
		_add_key(action, k)
	for b in spec[1]:
		_add_button(action, b)
	for pair in spec[2]:
		var ev := InputEventJoypadMotion.new()
		ev.axis = pair[0]
		ev.axis_value = pair[1]
		ev.device = -1
		InputMap.action_add_event(action, ev)


func _add_key(action: String, key: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEADZONE)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	for existing in InputMap.action_get_events(action):
		if existing is InputEventKey and existing.physical_keycode == key:
			return
	InputMap.action_add_event(action, ev)


func _add_button(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEADZONE)
	for existing in InputMap.action_get_events(action):
		if existing is InputEventJoypadButton and existing.button_index == button:
			return
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.device = -1
	InputMap.action_add_event(action, ev)


func _input(event: InputEvent) -> void:
	var pad := using_gamepad
	var touch := using_touch
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touched_ms = Time.get_ticks_msec()
		touch = true
		pad = false
	elif event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		pad = true
		touch = false
	elif event is InputEventKey:
		pad = false
		touch = false
	elif event is InputEventMouseButton:
		# Taps also arrive as made-up mouse clicks, so that menus work. They're still taps.
		if event.device == InputEvent.DEVICE_ID_EMULATION or Time.get_ticks_msec() - _touched_ms < 1000:
			return
		pad = false
		touch = false
	if pad != using_gamepad or touch != using_touch:
		using_gamepad = pad
		using_touch = touch
		device_changed.emit(using_gamepad)


## Phones and tablets, not laptops with a touchscreen: those get the touch layout once it's touched.
## The pointer check is for iPads, whose browser says it's a Mac. --touch tries the layout on a desktop.
func _is_touch_device() -> bool:
	if "--touch" in OS.get_cmdline_user_args() or OS.has_feature("mobile"):
		return true
	return OS.has_feature("web") and bool(JavaScriptBridge.eval(
		"navigator.maxTouchPoints > 0 && matchMedia('(pointer: coarse)').matches", true))


## Name of the control for an action on the device the player is using now.
func name_of(action: String) -> String:
	if PROMPTS.has(action):
		return PROMPTS[action][2 if using_touch else (1 if using_gamepad else 0)]
	return action


## "[J / Space] Bowl" style prompt text.
func prompt(action: String, label: String) -> String:
	return "[%s] %s" % [name_of(action), label]


## The aim vector: x = -1 screen left .. +1 screen right (a right-hander's leg side), y = +1 up (straight) .. -1 down (behind).
func aim_vector() -> Vector2:
	if touch_aim.length() >= DEADZONE:
		return touch_aim
	var v := Vector2(
		Input.get_action_strength("aim_right") - Input.get_action_strength("aim_left"),
		Input.get_action_strength("aim_up") - Input.get_action_strength("aim_down"))
	if v.length() < DEADZONE:
		return Vector2.ZERO
	return v.limit_length(1.0)
