extends Node
## Registers every gameplay input action at startup (keyboard + gamepad),
## tracks which device the player used last, and gives readable prompt names.
##
## Actions are added at runtime so the project works without editing the
## InputMap by hand. You can still add more bindings in Project Settings.

signal device_changed(is_gamepad: bool)

var using_gamepad := false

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

# Human-readable names for prompts: action -> [keyboard, gamepad]
const PROMPTS := {
	"aim": ["WASD / Arrows", "Left Stick"],
	"aim_left": ["A / Left", "Left"],
	"aim_right": ["D / Right", "Right"],
	"aim_up": ["W / Up", "Up"],
	"aim_down": ["S / Down", "Down"],
	"action_main": ["J / Space", "A"],
	"action_alt": ["K", "X"],
	"shot_normal": ["J / Z", "A"],
	"shot_loft": ["K / X", "X"],
	"shot_defend": ["L / C", "B"],
	"run": ["E / R", "Y"],
	"send_back": ["Q", "B"],
	"prev_option": ["Z", "LB"],
	"next_option": ["C", "RB"],
	"options": ["Z / C", "LB / RB"],
	"pause": ["Esc", "Start"],
	"scorecard": ["Tab", "Back"],
	"fast_forward": ["Hold F", "Hold LT"],
	"ui_accept": ["Enter", "A"],
	"ui_cancel": ["Esc", "B"],
}

const DEADZONE := 0.35


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	if event is InputEventJoypadButton:
		pad = true
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.5:
		pad = true
	elif event is InputEventKey or event is InputEventMouseButton:
		pad = false
	if pad != using_gamepad:
		using_gamepad = pad
		device_changed.emit(using_gamepad)


## Name of the control for an action on the device the player is using now.
func name_of(action: String) -> String:
	if PROMPTS.has(action):
		return PROMPTS[action][1 if using_gamepad else 0]
	return action


## "[J / Space] Bowl" style prompt text.
func prompt(action: String, label: String) -> String:
	return "[%s] %s" % [name_of(action), label]


## The aim vector: x = -1 screen left .. +1 screen right (a right-hander's leg side), y = +1 up (straight) .. -1 down (behind).
func aim_vector() -> Vector2:
	var v := Vector2(
		Input.get_action_strength("aim_right") - Input.get_action_strength("aim_left"),
		Input.get_action_strength("aim_up") - Input.get_action_strength("aim_down"))
	if v.length() < DEADZONE:
		return Vector2.ZERO
	return v.limit_length(1.0)
