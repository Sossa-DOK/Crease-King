extends PanelContainer
## Lists every control for keyboard and gamepad. The key/button names are read
## straight from Controls.BINDINGS so this screen can never drift out of date.
## Create with ControlsPanel.new(on_close).

const UI = preload("res://scripts/ui/ui_kit.gd")

# [section or label, action(s) joined by "+" for combos, prefix]
const ROWS := [
	["BATTING", ""],
	["Aim the shot", "aim"],
	["Normal shot, along the ground", "shot_normal"],
	["Lofted shot, in the air", "shot_loft"],
	["Defensive shot", "shot_defend"],
	["Run / call another run", "run"],
	["Stop / send back", "send_back"],
	["BOWLING", ""],
	["Move line & length marker", "aim"],
	["Change delivery", "prev_option/next_option"],
	["Over / round the wicket", "run"],
	["Run in, then stop the meter", "action_main"],
	["Change the field (before the ball)", "action_alt"],
	["FIELDING", ""],
	["Throw to keeper's end", "action_main"],
	["Throw to bowler's end", "action_alt"],
	["GENERAL", ""],
	["Speed up play (hold)", "fast_forward"],
	["Scorecard", "scorecard"],
	["Pause", "pause"],
	["Menus: select / back", "ui_accept/ui_cancel"],
]

const TOUCH_ROWS := [
	["BATTING", ""],
	["Aim the shot", "Left thumb, hold"],
	["Along the ground", "NORMAL"],
	["In the air", "LOFT"],
	["Safe block", "DEFEND"],
	["Run / run another", "RUN"],
	["Cancel / send back", "NO! / STOP"],
	["GENERAL", ""],
	["Speed up (hold)", ">>"],
	["Pause, scorecard, simulate", "II"],
	["BOWLING", ""],
	["Move the target", "Left thumb"],
	["Change delivery", "<  >"],
	["Side of the wicket", "OVER / ROUND"],
	["Set the field", "FIELD"],
	["Run in", "BOWL"],
	["Stop the meter", "STOP"],
	["FIELDING", ""],
	["Throw to an end", "THROW keeper / bowler"],
]

const PAD_BUTTONS := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_START: "Start",
	JOY_BUTTON_BACK: "Back", JOY_BUTTON_DPAD_LEFT: "D-pad", JOY_BUTTON_DPAD_RIGHT: "D-pad",
	JOY_BUTTON_DPAD_UP: "D-pad", JOY_BUTTON_DPAD_DOWN: "D-pad",
}

var on_close: Callable


func _init(close_cb: Callable = Callable()) -> void:
	on_close = close_cb


static func keys_for(action: String) -> String:
	if action == "aim":
		return "WASD / Arrows"
	if action == "ui_accept":
		return "Enter / J / Space"
	if action == "ui_cancel":
		return "Esc"
	var out: Array = []
	if Controls.BINDINGS.has(action):
		for k in Controls.BINDINGS[action][0]:
			out.append(OS.get_keycode_string(k))
	return " / ".join(out)


static func pad_for(action: String) -> String:
	if action == "aim":
		return "Left stick / D-pad"
	if action == "ui_accept":
		return "A"
	if action == "ui_cancel":
		return "B"
	var out: Array = []
	if Controls.BINDINGS.has(action):
		for b in Controls.BINDINGS[action][1]:
			var nm: String = PAD_BUTTONS.get(b, "Btn %d" % b)
			if not out.has(nm):
				out.append(nm)
		for pair in Controls.BINDINGS[action][2]:
			var ax: int = pair[0]
			var nm2 := "Stick"
			if ax == JOY_AXIS_TRIGGER_RIGHT:
				nm2 = "RT"
			elif ax == JOY_AXIS_TRIGGER_LEFT:
				nm2 = "LT"
			if not out.has(nm2):
				out.append(nm2)
	return " / ".join(out)


static func _combo(spec: String, pad: bool) -> String:
	var sep := " + " if spec.contains("+") else ", "
	var parts := spec.split("+") if spec.contains("+") else spec.split("/")
	var names: Array = []
	for p in parts:
		names.append(pad_for(p) if pad else keys_for(p))
	return sep.join(names)


func _ready() -> void:
	add_theme_stylebox_override("panel", UI.bevel())
	UI.center(self, 470, 340)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	add_child(v)
	v.add_child(UI.title("CONTROLS", 14))
	if UI.touch():
		_build_touch(v)
		return
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", -1)
	v.add_child(g)
	g.add_child(UI.label("", 9))
	g.add_child(UI.label("KEYBOARD", 9, UI.CYAN))
	g.add_child(UI.label("GAMEPAD", 9, UI.CYAN))
	for r in ROWS:
		var head: bool = r[1] == ""
		g.add_child(UI.label(r[0], 10 if head else 9, UI.ACCENT if head else UI.TEXT))
		g.add_child(UI.label("" if head else _combo(r[1], false), 9))
		g.add_child(UI.label("" if head else _combo(r[1], true), 9))
	v.add_child(UI.label("Simulate an over, an innings or the match from the Pause menu.  The mouse works in every menu too.",
		8, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	var b := UI.button("Back", _close)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(b)
	UI.defer_focus(b)


func _build_touch(v: VBoxContainer) -> void:
	UI.center(self, 600, 320)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 24)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	var g: GridContainer
	for r in TOUCH_ROWS:
		if r[0] == "BATTING" or r[0] == "BOWLING":      # the two columns
			g = GridContainer.new()
			g.columns = 2
			g.add_theme_constant_override("h_separation", 14)
			g.add_theme_constant_override("v_separation", 3)
			g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(g)
		var head: bool = r[1] == ""
		g.add_child(UI.label(r[0], 12, UI.ACCENT if head else UI.TEXT))
		g.add_child(UI.label(r[1], 12, UI.CYAN))
	v.add_child(UI.label("A keyboard or gamepad works too, if you connect one.", 10, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	var b := UI.button("Back", _close)
	v.add_child(b)
	UI.defer_focus(b)


func _close() -> void:
	if on_close.is_valid():
		on_close.call()
	else:
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
