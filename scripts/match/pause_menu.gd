extends CanvasLayer
## Pause menu: resume, scorecard, how to play, controls, settings, restart, quit.

signal quit_requested
signal scorecard_requested
signal sim_requested(kind: String)

const UI = preload("res://scripts/ui/ui_kit.gd")
const ControlsPanel = preload("res://scripts/ui/controls_panel.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const HowTo = preload("res://scripts/ui/howto_panel.gd")

var root: Control
var menu: VBoxContainer
var btns: Container
var menu_panel: Control
var info_lbl: Label
var sub: Control
var confirm_box: Control
var _opened_frame := -1
var _last_focus: Control
var _pre_focus: Control      # focus owner before the menu opened (e.g. a HUD choice button)
var sim_box: Container   # "Simulate ..." buttons, rebuilt each time the menu opens
var quit_btn: Button
## Optional: returns [[label, kind, confirm_text], ...] (match.gd sim_options). Unset = no sim buttons.
var sim_provider: Callable


func _init() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	root = Control.new()
	UI.full_rect(root)
	root.theme = UI.menu_theme()
	root.visible = false
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0.05, 0.62)
	UI.full_rect(dim)
	root.add_child(dim)
	menu_panel = UI.panel()
	UI.center(menu_panel, 190, 236)
	root.add_child(menu_panel)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 3)
	menu_panel.add_child(menu)
	menu.add_child(UI.title("PAUSED", 16))
	info_lbl = UI.label("", 9, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	menu.add_child(info_lbl)
	btns = UI.button_list(3)
	menu.add_child(btns)
	_btn("Resume", close)
	_btn("Scorecard", func():
		close()
		scorecard_requested.emit())
	sim_box = UI.button_list(3)
	# One column: between Scorecard and How to play. Two columns (touch): a block of its own underneath.
	(menu if UI.touch() else btns).add_child(sim_box)
	_btn("How to play", func(): _open_sub(HowTo.new(_close_sub)))
	_btn("Controls", func(): _open_sub(ControlsPanel.new(_close_sub)))
	_btn("Settings", func(): _open_sub(SettingsPanel.new(_close_sub)))
	_btn("Restart match", func(): _confirm("Restart this match from the first ball?", func():
		close()
		Game.start_match()
		Game.goto("match")))
	quit_btn = _btn("Quit to main menu", func(): _confirm(_quit_question(), func():
		close()
		quit_requested.emit()))


## World Cup fixtures aren't forfeited by quitting: the match stays unplayed in the hub.
func _quit_label() -> String:
	return "Quit to main menu (match stays unplayed)" if Game.is_world_cup_match() and not UI.touch() else "Quit to main menu"


func _quit_question() -> String:
	if Game.is_world_cup_match():
		return "Quit to the main menu? This World Cup match stays unplayed - play or simulate it later from the World Cup screen."
	return "Quit to the main menu? This match will be lost."


func _rebuild_sim_buttons() -> void:
	for c in sim_box.get_children():
		sim_box.remove_child(c)
		c.queue_free()
	var opts: Array = []
	if sim_provider.is_valid():
		opts = sim_provider.call()
	for o in opts:
		var label: String = o[0]
		var kind: String = o[1]
		var ask: String = o[2] if o.size() > 2 else ""
		var go := func():
			close()
			sim_requested.emit(kind)
		var b := UI.button(label, go if ask == "" else func(): _confirm(ask, go))
		sim_box.add_child(b)
	sim_box.visible = opts.size() > 0
	quit_btn.text = _quit_label()
	var w := 190.0 if opts.is_empty() else 214.0
	if Game.is_world_cup_match():
		w = 250.0
	if UI.touch():
		UI.center(menu_panel, 460, 210.0 + ceilf(opts.size() / 2.0) * 40.0)
		return
	UI.center(menu_panel, w, 236.0 + opts.size() * 25.0)


func _btn(text: String, cb: Callable) -> Button:
	var b := UI.button(text, cb)
	btns.add_child(b)
	return b


func _first_button() -> Button:
	for c in btns.get_children():
		if c is Button:
			return c
	return null


func open() -> void:
	if root.visible:
		return
	var f := root.get_viewport().gui_get_focus_owner()
	_pre_focus = f if f and not root.is_ancestor_of(f) else null
	root.visible = true
	get_tree().paused = true
	_opened_frame = Engine.get_process_frames()
	if Game.innings.size() > 0:
		var inn = Game.innings[Game.current]
		info_lbl.text = "%s %d/%d  (%s ov)" % [inn.batting["short"], inn.runs, inn.wickets, inn.overs_text()]
	_rebuild_sim_buttons()
	UI.defer_focus(_first_button())
	Sfx.play("select")


func close() -> void:
	_close_confirm()
	_close_sub()
	var was_open := root.visible
	root.visible = false
	if was_open and _pre_focus and is_instance_valid(_pre_focus):
		UI.defer_focus(_pre_focus)
	_pre_focus = null
	# Unpause at the end of the frame. The closing Esc/Start press itself is marked handled in
	# _unhandled_input below, and match.gd opens the menu from its own _unhandled_input, so that
	# press can't re-open the menu (polling is_action_just_pressed would see it next frame).
	get_tree().set_deferred("paused", false)


func _open_sub(c: Control) -> void:
	_last_focus = root.get_viewport().gui_get_focus_owner()
	_close_sub()
	sub = c
	root.add_child(sub)
	menu_panel.visible = false


func _close_sub() -> void:
	if sub and is_instance_valid(sub):
		sub.queue_free()
	sub = null
	if menu_panel:
		menu_panel.visible = true
		if root.visible:
			_refocus()


func _refocus() -> void:
	if _last_focus and is_instance_valid(_last_focus) and _last_focus.is_inside_tree() and _last_focus.is_visible_in_tree():
		UI.defer_focus(_last_focus)
	else:
		UI.defer_focus(_first_button())


func _confirm(text: String, yes: Callable) -> void:
	_last_focus = root.get_viewport().gui_get_focus_owner()
	_close_confirm()
	menu_panel.visible = false
	var p := UI.panel()
	var tall := text.length() > 80
	UI.center(p, 260 if tall else 240, 100 if tall else 84)
	root.add_child(p)
	confirm_box = p
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	v.add_child(UI.para(text, 248 if tall else 228, 10))
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var no := UI.button("No", func():
		_close_confirm()
		_refocus())
	var ok := UI.button("Yes", yes)
	h.add_child(no)
	h.add_child(ok)
	UI.defer_focus(no)


func _close_confirm() -> void:
	if confirm_box and is_instance_valid(confirm_box):
		confirm_box.queue_free()
	confirm_box = null
	if menu_panel:
		menu_panel.visible = sub == null


func _unhandled_input(event: InputEvent) -> void:
	if not root.visible or Engine.get_process_frames() == _opened_frame:
		return
	if confirm_box != null:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
			_close_confirm()
			_refocus()
			get_viewport().set_input_as_handled()
		return
	if sub != null:
		# Sub panels handle Back themselves; Pause closes the whole menu.
		if event.is_action_pressed("pause") and not event.is_action_pressed("ui_cancel"):
			close()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
	elif get_viewport().gui_get_focus_owner() == null and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
		_first_button().grab_focus()
		get_viewport().set_input_as_handled()
