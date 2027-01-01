extends PanelContainer
## Settings panel. Up/Down picks a row, Left/Right (or Confirm) changes it,
## Back closes. Every change is saved and applied at once.
## Create with SettingsPanel.new(on_close).

const UI = preload("res://scripts/ui/ui_kit.gd")

const SPEEDS := ["Slow", "Normal", "Fast"]
const TODS := ["auto", "day", "evening"]
const TOD_NAMES := {"auto": "Auto", "day": "Day", "evening": "Evening"}
# key, label, kind ("bool" | "vol" | "speed" | "tod"), help text
const ROWS := [
	["ball_speed", "Ball speed", "speed", "How fast deliveries arrive. Applies from the next ball."],
	["time_of_day", "Time of day", "tod", "Sunny afternoon or floodlit evening. Auto = about 3 matches in 10 under lights. Applies from the next match."],
	["auto_run", "Automatic running", "bool", "Let the computer call your runs when batting."],
	["show_tips", "Match tips", "bool", "Short hints the first few times you bat, bowl, run and field. Turning it on shows them all again."],
	["show_aim_guide", "Shot aim guide", "bool", "Shows where your shot is aimed on the field."],
	["show_compass", "Shot compass (HUD)", "bool", "Small direction dial while you bat."],
	["show_radar", "Field radar (HUD)", "bool", "Mini-map of the fielders and the ball."],
	["sfx_volume", "Sound effects", "vol", "Bat, crowd and umpire sounds."],
	["music_volume", "Music", "vol", "Menu music and result jingles."],
	["retro_pixels", "Retro pixels", "bool", "Chunky 640x360 pixels. Off = smooth, sharp text."],
	["fullscreen", "Fullscreen", "bool", "Switch between window and fullscreen."],
]

var on_close: Callable
var buttons: Array = []
var rows: Array = []      # the ROWS that apply on this device
var help_lbl: Label


func _init(close_cb: Callable = Callable()) -> void:
	on_close = close_cb


func _ready() -> void:
	add_theme_stylebox_override("panel", UI.bevel())
	UI.center(self, 616 if UI.touch() else 330, 300 if UI.touch() else 338)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	add_child(v)
	v.add_child(UI.title("SETTINGS", 14))
	rows = ROWS
	if UI.touch():
		# The stick shows the shot compass itself, and an iPhone's browser has no fullscreen to offer.
		rows = ROWS.filter(func(r): return r[0] != "show_compass" and not (r[0] == "fullscreen" and Touch.fullscreen_blocked()))
	var list := UI.button_list(3)
	v.add_child(list)
	for r in rows:
		var b := UI.value_button(r[1])
		var key: String = r[0]
		b.pressed.connect(func(): _change(key, UI.tap_dir(b), true))
		b.focus_entered.connect(func():
			help_lbl.text = r[3]
			Sfx.play("blip", -10.0))
		b.set_meta("key", key)
		list.add_child(b)
		buttons.append(b)
	help_lbl = UI.para("", 596 if UI.touch() else 310, 10 if UI.touch() else 8, UI.DIM)
	help_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help_lbl.custom_minimum_size.y = 22
	v.add_child(help_lbl)
	var back := UI.button("Back", _close)
	back.focus_entered.connect(func(): help_lbl.text = "Settings are saved automatically.")
	v.add_child(back)
	_refresh()
	Game.fullscreen_changed.connect(_refresh)
	UI.defer_focus(buttons[0])


func _value_text(key: String, kind: String) -> String:
	var val = Game.settings.get(key)
	match kind:
		"bool":
			return "ON" if val else "OFF"
		"speed":
			return SPEEDS[int(val)]
		"tod":
			return str(TOD_NAMES.get(str(val), "Auto"))
		"vol":
			var n := int(round(float(val) * 10.0))
			return "%s %d%%" % ["|".repeat(n) + ".".repeat(10 - n), n * 10]
	return str(val)


func _refresh() -> void:
	for i in rows.size():
		var r: Array = rows[i]
		var b: Button = buttons[i]
		UI.set_value(b, _value_text(r[0], r[2]))


## Left/Right stop at the ends (Left at 0% never jumps to full volume); Confirm/click cycles round.
func _change(key: String, dir: int, wrap: bool = false) -> void:
	var kind := ""
	for r in ROWS:
		if r[0] == key:
			kind = r[2]
	match kind:
		"bool":
			Game.settings[key] = not bool(Game.settings[key])
			if key == "show_tips" and Game.settings[key]:
				Game.settings["seen_tips"] = {}   # turning tips back on shows them all again
		"speed":
			var sp := int(Game.settings[key]) + dir
			Game.settings[key] = (sp + 3) % 3 if wrap else clampi(sp, 0, 2)
		"tod":
			var ti := TODS.find(str(Game.settings.get(key, "auto"))) + dir
			Game.settings[key] = TODS[(ti + 3) % 3] if wrap else TODS[clampi(ti, 0, 2)]
		"vol":
			var x := float(Game.settings[key]) + 0.1 * dir
			if wrap and x > 1.05:
				x = 0.0
			elif wrap and x < -0.05:
				x = 1.0
			Game.settings[key] = snappedf(clampf(x, 0.0, 1.0), 0.1)
	Game.save_settings()
	Game.apply_settings()
	Sfx.play("select")
	_refresh()


func _close() -> void:
	if on_close.is_valid():
		on_close.call()
	else:
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
		return
	var f := get_viewport().gui_get_focus_owner()
	if f in buttons:
		var key: String = f.get_meta("key")
		if event.is_action_pressed("ui_left"):
			_change(key, -1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_right"):
			_change(key, 1)
			get_viewport().set_input_as_handled()
