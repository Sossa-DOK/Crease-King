extends Control
## Title screen for Crease Kings: animated stadium backdrop, bouncing title,
## main menu, and the How to play / Controls / Settings panels.

const UI = preload("res://scripts/ui/ui_kit.gd")
const Backdrop = preload("res://scripts/ui/backdrop.gd")
const ControlsPanel = preload("res://scripts/ui/controls_panel.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const HowTo = preload("res://scripts/ui/howto_panel.gd")
const WorldCup = preload("res://scripts/core/world_cup.gd")

var menu: Container
var menu_panel: Control
var sub: Control
var title_box: HBoxContainer
var hint: Label
var tag: Label
var desc_lbl: Label
var t := 0.0
var _last_focus: Control


func _ready() -> void:
	theme = UI.menu_theme()
	Game.clear_world_cup_match()
	if Game.autotest:
		_autotest_start()
		return
	var bg := Backdrop.new()
	UI.full_rect(bg)
	add_child(bg)
	# Title: each letter is its own label so it can bob in a wave.
	title_box = HBoxContainer.new()
	title_box.anchor_right = 1.0
	title_box.offset_top = 22
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.add_theme_constant_override("separation", 0)
	add_child(title_box)
	for ch in "CREASE KINGS":
		var l := UI.title(ch if ch != " " else "  ", 38, UI.ACCENT)
		l.add_theme_constant_override("outline_size", 6)
		l.add_theme_constant_override("shadow_offset_x", 3)
		l.add_theme_constant_override("shadow_offset_y", 3)
		title_box.add_child(l)
	tag = UI.label("~  LIMITED-OVERS CRICKET  ~", 11, Color(1, 0.95, 0.85), HORIZONTAL_ALIGNMENT_CENTER)
	tag.anchor_right = 1.0
	tag.offset_top = 74
	add_child(tag)
	menu_panel = UI.panel(Color(0.03, 0.04, 0.12, 0.9), UI.EDGE)
	# A corrupt save would only fall back to the new-tournament screen, so check it really loads.
	var has_wc := false
	if WorldCup.has_save():
		var wcs = WorldCup.new()
		has_wc = wcs.load_save()
	var n_items := 7 + (1 if has_wc else 0) - (1 if OS.get_name() == "Web" else 0)
	# Grow upwards from the original spot when the World Cup items make the list longer.
	var ph := 24.0 * n_items + 10.0
	var top := minf(155.0, 326.0 - ph)
	if UI.touch():
		ph = 40.0 * ceilf(n_items / 2.0) + 6.0
		top = minf(140.0, 326.0 - ph)
	UI.center(menu_panel, 360 if UI.touch() else 170, ph, top + ph * 0.5 - 180.0)
	add_child(menu_panel)
	var strip := ColorRect.new()
	strip.color = Color(0.02, 0.02, 0.08, 0.7)
	strip.anchor_right = 1.0
	strip.anchor_top = 1.0
	strip.anchor_bottom = 1.0
	strip.offset_top = -30
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(strip)
	desc_lbl = UI.label("", 9, Color(1, 0.95, 0.8), HORIZONTAL_ALIGNMENT_CENTER)
	desc_lbl.anchor_right = 1.0
	desc_lbl.anchor_top = 1.0
	desc_lbl.anchor_bottom = 1.0
	desc_lbl.offset_top = -28
	add_child(desc_lbl)
	menu = UI.button_list(2 if n_items > 7 else 3)
	menu_panel.add_child(menu)
	_btn("Play match", func():
		Game.human_side = 0
		Game.goto("setup"), _play_desc())
	if has_wc:
		_btn("Continue World Cup", func():
			Game.world_cup = null
			Game.set_meta("wc_new", false)
			Game.goto("world_cup"), _wc_desc())
	_btn("New World Cup", func():
		Game.world_cup = null
		Game.set_meta("wc_new", true)
		Game.goto("world_cup"), "Lead a nation through the groups, semi-finals and final.")
	_btn("Watch CPU v CPU", func():
		Game.human_side = -1
		Game.goto("setup"), "Sit back and watch two computer sides play it out.")
	_btn("How to play", func(): _open(HowTo.new(_close)), "Batting, running, bowling and fielding explained.")
	_btn("Controls", func(): _open(ControlsPanel.new(_close)), "What every button does.")
	_btn("Settings", func(): _open(SettingsPanel.new(_close)), "Sound, music, ball speed, display and helpers.")
	if OS.get_name() != "Web":
		_btn("Quit", func(): Game.quit(), "Back to the real world.")
	hint = UI.label("", 9, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.anchor_right = 1.0
	hint.offset_top = -14
	add_child(hint)
	Game.human_side = 0
	_update_hint()
	Controls.device_changed.connect(_on_device_changed)
	UI.defer_focus(menu.get_child(0))
	Sfx.crowd(true, -28.0)


## "Play match" description; a first-time player is pointed at How to play and the in-match tips.
func _play_desc() -> String:
	var seen = Game.settings.get("seen_tips", {})
	var fresh: bool = bool(Game.settings.get("show_tips", true)) and typeof(seen) == TYPE_DICTIONARY \
		and (seen as Dictionary).is_empty()
	if fresh:
		return "Pick your team and take on the computer. New to cricket? Tips pop up as you play."
	return "Pick your team and take on the computer."


## "Continue World Cup" description: which nation and how far the saved tournament has got.
func _wc_desc() -> String:
	var wc = WorldCup.new()
	if not wc.load_save():
		return "Pick up your saved World Cup where you left off."
	return "Continue with %s  -  %s." % [preload("res://scripts/core/nations.gd").name_of(wc.player()), wc.stage_name()]


func _on_device_changed(_pad: bool) -> void:
	_update_hint()


func _update_hint() -> void:
	if is_instance_valid(hint):
		if Touch.suggest_home_screen():
			hint.text = "For full screen: Share, then Add to Home Screen, and play from the icon."
			return
		var pad := Controls.using_gamepad
		if sub and is_instance_valid(sub) and sub.get_script() == HowTo:
			# How to play turns pages with Left/Right; it says so itself, so don't offer "Move".
			hint.text = UI.nav_hint("[%s] Pages" % ("D-pad" if pad else "Left / Right"))
		else:
			hint.text = UI.nav_hint("[%s] Move" % ("D-pad / Stick" if pad else "Arrows"))


func _process(delta: float) -> void:
	if title_box == null:
		return
	t += delta
	for i in title_box.get_child_count():
		var l: Label = title_box.get_child(i)
		l.position.y = sin(t * 3.0 - i * 0.45) * 3.0
		var pulse := 0.5 + 0.5 * sin(t * 2.0 - i * 0.3)
		l.add_theme_color_override("font_color", UI.ACCENT.lerp(Color(1, 1, 0.85), pulse * 0.5))


func _btn(text: String, cb: Callable, desc: String = "") -> void:
	var b := UI.button(text, cb)
	b.focus_entered.connect(func():
		if is_instance_valid(desc_lbl):
			desc_lbl.text = desc)
	menu.add_child(b)


func _open(c: Control) -> void:
	_last_focus = get_viewport().gui_get_focus_owner()
	if sub and is_instance_valid(sub):
		sub.queue_free()
	sub = c
	add_child(sub)
	menu_panel.visible = false
	title_box.visible = false
	tag.visible = false
	desc_lbl.visible = false
	_update_hint()


func _close() -> void:
	if sub and is_instance_valid(sub):
		sub.queue_free()
	sub = null
	menu_panel.visible = true
	title_box.visible = true
	tag.visible = true
	desc_lbl.visible = true
	_update_hint()
	Sfx.play("blip")
	if _last_focus and is_instance_valid(_last_focus) and _last_focus.is_inside_tree():
		UI.defer_focus(_last_focus)
	else:
		UI.defer_focus(menu.get_child(0))


func _unhandled_input(event: InputEvent) -> void:
	# Back on the title screen jumps to the last item (Quit) instead of doing nothing.
	if sub == null and event.is_action_pressed("ui_cancel"):
		var last := menu.get_child(menu.get_child_count() - 1) as Control
		if last:
			last.grab_focus()
		get_viewport().set_input_as_handled()
		return
	# Keep a focus owner at all times (e.g. after a mouse click on empty space).
	if sub == null and get_viewport().gui_get_focus_owner() == null and (event.is_action_pressed("ui_up") \
			or event.is_action_pressed("ui_down") or event.is_action_pressed("ui_accept")):
		menu.get_child(0).grab_focus()
		get_viewport().set_input_as_handled()


## Headless self-test: CPU v CPU, fast, prints the result and quits.
func _autotest_start() -> void:
	var a := Game.rng.randi_range(0, 7)
	var b := (a + Game.rng.randi_range(1, 7)) % 8
	Game.home_team = a
	Game.away_team = b
	Game.human_side = -1
	Game.overs = 5
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--overs="):
			Game.overs = int(arg.substr(8))
	Game.batting_first = Game.rng.randi_range(0, 1)
	# --wc: play a CPU v CPU World Cup fixture (national sides via Game.custom_teams).
	if "--wc" in OS.get_cmdline_user_args():
		var wc = WorldCup.new()
		wc.new_tournament(Game.rng.randi_range(0, 9), Game.overs, 1, Game.rng)
		var f: Dictionary = wc.round_fixtures(1)[0]
		wc.s["player"] = int(f["home"])
		Game.world_cup = wc
		Game.custom_teams = wc.match_teams(f)
		Game.wc_fixture = int(f["id"])
		print("WC AUTOTEST: ", Game.custom_teams[0]["name"], " v ", Game.custom_teams[1]["name"])
	Game.start_match()
	Game.goto.call_deferred("match")
