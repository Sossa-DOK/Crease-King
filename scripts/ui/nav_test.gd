extends Node
## Dev test: drives every menu, the World Cup screens, the pause menu and the
## in-match overlays with simulated ui_* actions (plus a few real gamepad
## button events). Buttons are found by their text, never by position.
## Checks that a control always has focus, Back always backs out, and that a
## press never "falls through" (the A that picks a bowler doesn't also bowl,
## the Start that closes the pause menu doesn't reopen it).
##   godot --headless --path . res://scenes/nav_test.tscn   -> NAV TEST PASS/FAIL
## Backs up and restores user://world_cup.save.

const WorldCup = preload("res://scripts/core/world_cup.gd")
const SAVE := "user://world_cup.save"
const BAK := "user://world_cup.save.navtest_bak"

var fails := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


# ------------------------------------------------------------------ helpers

func _wait(n: int = 4) -> void:
	for i in n:
		await get_tree().process_frame


func _secs(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _press(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().process_frame
	var r := InputEventAction.new()
	r.action = action
	r.pressed = false
	Input.parse_input_event(r)
	await _wait(2)


## A real gamepad button event (checks the pad bindings, not just the actions).
func _joy(button: int) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	e.device = 0
	Input.parse_input_event(e)
	await get_tree().process_frame
	var r := InputEventJoypadButton.new()
	r.button_index = button
	r.pressed = false
	r.device = 0
	Input.parse_input_event(r)
	await _wait(2)


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func _focus_text() -> String:
	var f := _focus()
	if f == null:
		return "<none>"
	return str(f.get("text")) if f is Button else f.get_class() + ":" + str(f.name)


func _scene() -> Node:
	return get_tree().current_scene


func _ok(label: String, cond: bool, extra: String = "") -> void:
	if not cond:
		fails += 1
	var sc: String = _scene().name if _scene() else "?"
	print("%s  [%s] scene=%s focus=%s %s" % ["ok  " if cond else "FAIL", label, sc, _focus_text(), extra])


func _has_focus(label: String) -> void:
	_ok(label, _focus() != null and _focus().is_visible_in_tree())


## Moves focus with ui_down (or another direction) until a button whose text starts with `text` has it.
func _nav_to(text: String, dir: String = "ui_down", tries: int = 14) -> bool:
	for i in tries:
		if _focus_text().begins_with(text):
			return true
		await _press(dir)
	var hit := _focus_text().begins_with(text)
	if not hit:
		fails += 1
		print("FAIL  could not reach '%s' with %s (focus=%s)" % [text, dir, _focus_text()])
	return hit


func _activate(text: String, dir: String = "ui_down") -> void:
	if await _nav_to(text, dir):
		await _press("ui_accept")
	await _wait(6)


func _find_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text.begins_with(text) and (n as Button).is_visible_in_tree():
		return n
	for c in n.get_children():
		var b := _find_button(c, text)
		if b:
			return b
	return null


func _change_scene(path: String) -> void:
	var m: Node = load(path).instantiate()
	var old := _scene()
	get_tree().root.add_child(m)
	get_tree().current_scene = m
	if old and old != self:
		old.queue_free()
	await _wait(8)


# ------------------------------------------------------------------ run

func _run() -> void:
	if FileAccess.file_exists(SAVE):
		DirAccess.copy_absolute(SAVE, BAK)
	DirAccess.remove_absolute(SAVE)
	# Tips state is the player's: start fresh for the test, put theirs back afterwards.
	var tips_bak := [Game.settings.get("show_tips", true), Game.settings.get("seen_tips", {})]
	Game.settings["show_tips"] = true
	Game.settings["seen_tips"] = {}
	# Layout checks assume the default chunky-pixel (viewport) stretch.
	var retro_bak: bool = bool(Game.settings.get("retro_pixels", true))
	Game.settings["retro_pixels"] = true
	Game.apply_settings()
	await _menus()
	await _setups()
	await _world_cup()
	await _pause_menu()
	await _hud_overlays()
	await _match_flow()
	if FileAccess.file_exists(BAK):
		DirAccess.copy_absolute(BAK, SAVE)
		DirAccess.remove_absolute(BAK)
	else:
		DirAccess.remove_absolute(SAVE)
	Game.settings["show_tips"] = tips_bak[0]
	Game.settings["seen_tips"] = tips_bak[1]
	Game.settings["retro_pixels"] = retro_bak
	Game.save_settings()
	print("NAV TEST %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	Game.quit(fails)


func _menus() -> void:
	await _change_scene("res://scenes/main_menu.tscn")
	_ok("title focus", _focus_text() == "Play match")
	_ok("no Continue World Cup without a save", _find_button(_scene(), "Continue World Cup") == null)
	_ok("first-timer pointer on Play match", _scene().desc_lbl.text.contains("New to cricket"))
	var bad := FileAccess.open(SAVE, FileAccess.WRITE)
	bad.store_string("{ not json")
	bad.close()
	await _change_scene("res://scenes/main_menu.tscn")
	_ok("no Continue World Cup for a corrupt save", _find_button(_scene(), "Continue World Cup") == null)
	DirAccess.remove_absolute(SAVE)
	await _change_scene("res://scenes/main_menu.tscn")
	await _activate("How to play")
	var m = _scene()
	_ok("how to play open", m.sub != null and _focus_text() == "Back")
	await _press("ui_right")
	await _press("ui_right")
	_ok("how to play page 3", m.sub.page == 2, "page=%d" % m.sub.page)
	await _press("next_option")
	_ok("how to play page 4 (RB/C)", m.sub.page == 3)
	for i in 8:
		await _press("ui_right")
	_ok("how to play last page clamps", m.sub.page == m.sub.pages().size() - 1)
	await _press("ui_cancel")
	await _wait()
	_ok("back to title, focus restored", m.sub == null and _focus_text() == "How to play")
	await _activate("Settings")
	_has_focus("settings open")
	await _nav_to("Match tips")
	Game.settings["seen_tips"] = {"bat": 2}
	await _press("ui_accept")
	_ok("settings: tips off", not Game.settings["show_tips"])
	await _press("ui_accept")
	_ok("settings: tips back on and reset", Game.settings["show_tips"] and (Game.settings["seen_tips"] as Dictionary).is_empty())
	await _nav_to("Automatic running", "ui_up")
	var before: bool = Game.settings["auto_run"]
	await _press("ui_right")
	_ok("settings: auto run toggled", Game.settings["auto_run"] != before)
	await _press("ui_left")
	_ok("settings: auto run back", Game.settings["auto_run"] == before)
	await _settings_robustness()
	await _press("ui_cancel")
	await _wait()
	_ok("settings closed", m.sub == null and _focus_text() == "Settings")
	await _activate("Controls", "ui_up")
	_ok("controls open", m.sub != null and _focus_text() == "Back")
	await _joy(JOY_BUTTON_B)
	await _wait()
	_ok("controls closed with pad B", m.sub == null and _focus_text() == "Controls")
	await _press("ui_cancel")
	_ok("Back on title jumps to Quit", _focus_text() == "Quit" or OS.get_name() == "Web")


## Settings apply at once, persist to settings.cfg, Left/Right stop at the ends, and first-launch defaults
## are sensible. Leaves every value as it found it.
func _settings_robustness() -> void:
	var fresh: Node = load("res://scripts/autoload/game.gd").new()
	var defaults: Dictionary = (fresh.get("settings") as Dictionary).duplicate(true)
	fresh.free()
	_ok("settings: first-launch defaults", defaults["retro_pixels"] == true and defaults["show_tips"] == true \
		and int(defaults["ball_speed"]) == 1 and is_equal_approx(float(defaults["sfx_volume"]), 0.8) \
		and is_equal_approx(float(defaults["music_volume"]), 0.6) and defaults["auto_run"] == false \
		and defaults["fullscreen"] == false and defaults["show_compass"] and defaults["show_radar"] \
		and defaults["show_aim_guide"] and str(defaults.get("time_of_day", "")) == "auto", str(defaults))
	var bak := [Game.settings["sfx_volume"], Game.settings["music_volume"], Game.settings["ball_speed"],
		Game.settings["time_of_day"]]
	# Sound effects: Left at 0% stays at 0% (no jump to full), Right steps up; bus follows at once.
	Game.settings["sfx_volume"] = 0.0
	await _nav_to("Sound effects")
	await _press("ui_left")
	_ok("settings: sfx Left at 0% stays 0%", is_zero_approx(float(Game.settings["sfx_volume"])))
	await _press("ui_right")
	_ok("settings: sfx Right steps up", is_equal_approx(float(Game.settings["sfx_volume"]), 0.1))
	var bus := AudioServer.get_bus_index("SFX")
	if bus < 0:
		bus = AudioServer.get_bus_index("Master")
	_ok("settings: sfx bus applied", absf(AudioServer.get_bus_volume_db(bus) - linear_to_db(0.1)) < 0.2,
		"%.2f dB" % AudioServer.get_bus_volume_db(bus))
	var cf := ConfigFile.new()
	_ok("settings: saved to settings.cfg", cf.load(Game.SETTINGS_PATH) == OK \
		and is_equal_approx(float(cf.get_value("settings", "sfx_volume", -1.0)), 0.1))
	Game.settings["sfx_volume"] = 1.0
	await _press("ui_right")
	_ok("settings: sfx Right at 100% stays 100%", is_equal_approx(float(Game.settings["sfx_volume"]), 1.0))
	# Music: applied to the Music player/bus at once.
	await _nav_to("Music")
	Game.settings["music_volume"] = 0.5
	await _press("ui_right")
	_ok("settings: music Right steps up", is_equal_approx(float(Game.settings["music_volume"]), 0.6))
	# Ball speed: Left at Slow stays Slow; Confirm cycles round.
	await _nav_to("Ball speed", "ui_up")
	Game.settings["ball_speed"] = 0
	await _press("ui_left")
	_ok("settings: speed Left at Slow stays Slow", int(Game.settings["ball_speed"]) == 0)
	await _press("ui_accept")
	_ok("settings: speed Confirm cycles", int(Game.settings["ball_speed"]) == 1)
	# Time of day: Auto / Day / Evening, Left at Auto stays, Confirm wraps round; bad saved values -> Auto.
	await _nav_to("Time of day")
	Game.settings["time_of_day"] = "auto"
	await _press("ui_left")
	_ok("settings: time of day Left at Auto stays", Game.settings["time_of_day"] == "auto")
	await _press("ui_right")
	_ok("settings: time of day Right -> Day", Game.settings["time_of_day"] == "day")
	await _press("ui_accept")
	_ok("settings: time of day Confirm -> Evening", Game.settings["time_of_day"] == "evening" \
		and Game.time_of_day() == "evening")
	await _press("ui_right")
	_ok("settings: time of day Right at Evening stays", Game.settings["time_of_day"] == "evening")
	await _press("ui_accept")
	_ok("settings: time of day Confirm wraps to Auto", Game.settings["time_of_day"] == "auto")
	var tcf := ConfigFile.new()
	tcf.load(Game.SETTINGS_PATH)
	tcf.set_value("settings", "time_of_day", "midnight")
	tcf.save(Game.SETTINGS_PATH)
	Game.settings["time_of_day"] = "day"
	Game.load_settings()
	_ok("settings: unknown saved time of day -> Auto", Game.settings["time_of_day"] == "auto")
	tcf.set_value("settings", "time_of_day", 3)
	tcf.save(Game.SETTINGS_PATH)
	Game.settings["time_of_day"] = "day"
	Game.load_settings()
	_ok("settings: wrong-type saved time of day ignored", Game.settings["time_of_day"] == "day")
	# Retro pixels: the stretch mode switches immediately.
	await _nav_to("Retro pixels")
	await _press("ui_accept")
	_ok("settings: retro OFF applies now", get_tree().root.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS)
	await _press("ui_accept")
	_ok("settings: retro ON applies now", get_tree().root.content_scale_mode == Window.CONTENT_SCALE_MODE_VIEWPORT)
	Game.settings["sfx_volume"] = bak[0]
	Game.settings["music_volume"] = bak[1]
	Game.settings["ball_speed"] = bak[2]
	Game.settings["time_of_day"] = bak[3]
	Game.save_settings()
	Game.apply_settings()
	await _nav_to("Match tips", "ui_up")


func _setups() -> void:
	# Club match setup (gamepad d-pad + A)
	await _nav_to("Play match", "ui_up")
	await _joy(JOY_BUTTON_A)
	await _wait(8)
	_ok("setup (pad A)", _scene().name == "Setup" and _focus_text().begins_with("Your team"))
	var t0: int = _scene().values["you"]
	await _joy(JOY_BUTTON_DPAD_RIGHT)
	_ok("setup: team changed with d-pad", _scene().values["you"] != t0)
	await _joy(JOY_BUTTON_DPAD_DOWN)
	_ok("setup: d-pad down", _focus_text().begins_with("Opponent"))
	await _activate("Go to the toss")
	_ok("toss: focus on Heads", _focus_text() == "Heads")
	await _press("ui_accept")
	await _secs(2.0)
	await _wait()
	_has_focus("toss result")
	await _press("ui_cancel")
	await _wait()
	_ok("Back from toss returns to setup", _focus_text().begins_with("Your team"))
	await _press("ui_cancel")
	await _wait(8)
	_ok("Back from setup to title", _scene().name == "MainMenu" and _focus_text() == "Play match")
	# CPU v CPU
	await _activate("Watch CPU v CPU")
	_ok("cpu setup", _scene().name == "Setup" and Game.human_side == -1 and _focus_text().begins_with("Home"))
	await _activate("Toss & start")
	await _secs(2.0)
	await _wait()
	_ok("cpu toss done", _focus_text().begins_with("Start match"))
	await _press("ui_cancel")
	await _wait()
	_ok("cpu toss Back", _focus_text().begins_with("Home"))
	await _press("ui_cancel")
	await _wait(8)
	_ok("cpu setup Back to title", _scene().name == "MainMenu")


func _world_cup() -> void:
	await _activate("New World Cup")
	var h = _scene()
	_ok("wc new screen", h.name == "WorldCup" and h.mode == "new" and _focus_text().begins_with("Nation"))
	var n0: int = h.vals["nation"]
	await _press("ui_right")
	_ok("wc nation changed", h.vals["nation"] != n0)
	await _press("ui_cancel")
	await _wait(8)
	_ok("wc new: Back to title", _scene().name == "MainMenu")
	await _activate("New World Cup")
	h = _scene()
	await _activate("Start World Cup")
	# Round 1 may be a bye for the player (5-team groups), so accept either first button.
	_ok("wc hub", h.mode == "hub" and (_focus_text() == "Play match" or _focus_text().begins_with("Simulate round")))
	var v0: int = h.view
	await _press("next_option")
	_ok("wc hub: RB/C changes view", h.view == (v0 + 1) % 3)
	await _press("prev_option")
	_ok("wc hub: LB/Z changes view back", h.view == v0)
	await _activate("Simulate match" if _find_button(h, "Simulate match") else "Simulate round")
	_has_focus("wc after simulating")
	await _press("ui_cancel")
	await _wait(8)
	_ok("wc hub Back to title", _scene().name == "MainMenu")
	_ok("Continue World Cup offered", _find_button(_scene(), "Continue World Cup") != null)
	await _activate("Continue World Cup")
	h = _scene()
	_ok("continue -> hub", h.name == "WorldCup" and h.mode == "hub")
	_has_focus("continue focus")
	# Play a fixture: goes to the World Cup toss; Back returns to the hub.
	if _find_button(h, "Play match"):
		await _activate("Play match", "ui_up")
		_ok("wc toss", _scene().name == "Setup" and _focus_text() == "Heads")
		await _press("ui_cancel")
		await _wait(8)
		_ok("wc toss Back -> hub", _scene().name == "WorldCup")
		h = _scene()
	# A played World Cup fixture is saved as soon as the result screen opens (closing there keeps it).
	var pf: Dictionary = {}
	for fx in h.wc.fixtures():
		if not fx["played"] and (int(fx["home"]) == h.wc.player() or int(fx["away"]) == h.wc.player()):
			pf = fx
			break
	if not pf.is_empty():
		Game.world_cup = h.wc
		Game.custom_teams = h.wc.match_teams(pf)
		Game.wc_fixture = int(pf["id"])
		Game.human_side = 0
		Game.start_match()
		var rsim = load("res://scripts/ui/result.gd").new()
		rsim._sim(Game.innings[0], RandomNumberGenerator.new())
		Game.begin_second_innings()
		rsim._sim(Game.innings[1], RandomNumberGenerator.new())
		rsim.free()
		Game.compute_result()
		await _change_scene("res://scenes/result.tscn")
		var chk = WorldCup.new()
		chk.load_save()
		_ok("wc result saved on open", bool(chk.fixture(int(pf["id"])).get("played", false)))
		await _secs(0.7)
		_ok("wc result focus", _focus_text().begins_with("Continue World Cup"))
		await _press("ui_accept")
		await _wait(8)
		h = _scene()
		_ok("wc result -> hub", h.name == "WorldCup" and h.mode == "hub")
	# Abandon: cancel keeps the tournament.
	await _activate("Abandon tournament")
	_ok("abandon confirm", h.mode == "confirm" and _focus_text() == "Keep playing")
	await _press("ui_cancel")
	await _wait()
	_ok("abandon cancelled", h.mode == "hub")
	_has_focus("hub focus after cancel")
	# Champion overlay: the hub underneath is hidden and can't take focus.
	h.wc.simulate_all(h.rng)
	h._after_change("All remaining matches simulated.")
	await _wait(6)
	_ok("champion overlay", h.mode == "champion" and _focus_text() == "View tournament")
	_ok("hub hidden under overlay", not h.left_panel.visible)
	for d in ["ui_up", "ui_down", "ui_left"]:
		await _press(d)
		_ok("champion focus stays on overlay (%s)" % d, _focus() != null and h.overlay.is_ancestor_of(_focus()))
	await _press("ui_cancel")
	await _wait()
	_ok("champion Back -> hub", h.mode == "hub" and h.left_panel.visible and _focus_text() == "Champions' parade")
	await _activate("Main menu")
	_ok("hub Main menu", _scene().name == "MainMenu")


func _pause_menu() -> void:
	Game.clear_world_cup_match()
	Game.start_match()
	var pm = load("res://scripts/match/pause_menu.gd").new()
	_scene().add_child(pm)
	var sims := []
	pm.sim_provider = func(): return [["Simulate to end of over", "over", ""],
		["Simulate rest of match", "match", "Simulate the rest of the match instantly?"]]
	pm.sim_requested.connect(func(k: String): sims.append(k))
	await _wait()
	pm.open()
	await _wait()
	_ok("pause open", get_tree().paused and _focus_text() == "Resume")
	_ok("pause: quit label (friendly)", pm.quit_btn.text == "Quit to main menu")
	await _activate("Controls")
	_ok("pause > controls", pm.sub != null and _focus_text() == "Back")
	await _press("ui_cancel")
	await _wait()
	_ok("pause > controls closed", pm.sub == null and _focus_text() == "Controls" and get_tree().paused)
	await _activate("How to play", "ui_up")
	_ok("pause > how to play", pm.sub != null)
	await _press("pause")
	await _wait()
	_ok("Start inside a sub panel closes the whole menu", not pm.root.visible)
	await _wait(3)
	_ok("unpaused", not get_tree().paused)
	pm.open()
	await _wait()
	await _activate("Simulate rest of match")
	_ok("sim confirm", pm.confirm_box != null and _focus_text() == "No")
	await _press("ui_cancel")
	await _wait()
	_ok("sim confirm cancelled, focus back", pm.confirm_box == null and _focus_text() == "Simulate rest of match")
	await _press("ui_accept")
	await _wait()
	await _press("ui_right")
	_ok("confirm: Yes", _focus_text() == "Yes")
	await _press("ui_accept")
	await _wait(4)
	_ok("sim requested + menu closed", sims == ["match"] and not pm.root.visible and not get_tree().paused, str(sims))
	pm.open()
	await _wait()
	await _activate("Simulate to end of over")
	_ok("sim over (no confirm)", sims == ["match", "over"] and not pm.root.visible)
	# World Cup wording
	Game.custom_teams = [Game.teams[0], Game.teams[1]]
	Game.wc_fixture = 0
	pm.open()
	await _wait()
	_ok("pause: World Cup quit label", pm.quit_btn.text.contains("unplayed"), pm.quit_btn.text)
	await _activate("Quit to main menu")
	_ok("WC quit confirm", pm.confirm_box != null and _focus_text() == "No")
	await _press("pause")
	await _wait()
	_ok("Start closes the confirm only", pm.confirm_box == null and pm.root.visible)
	await _joy(JOY_BUTTON_START)
	await _wait(3)
	_ok("pad Start closes pause", not pm.root.visible and not get_tree().paused)
	Game.clear_world_cup_match()
	pm.queue_free()
	await _wait()


func _hud_overlays() -> void:
	var hud = load("res://scripts/match/hud.gd").new()
	_scene().add_child(hud)
	await _wait()
	hud.set_teams(Game.teams, 0)
	# Delivery-camera layout: nothing in the HUD may sit over the middle column where the batter
	# (~x305-335, y108-177), keeper, pitch, ball path and the bowler's run-up (from the bottom) are.
	hud.show_meter(0.4, -1.0)
	hud.show_timing(0.0, "middle")
	hud.tip_panel.visible = true
	hud.tip_lbl.text = "TIP  A long tip line that wraps over a few lines to test the box height here."
	var aspect_bak := get_tree().root.content_scale_aspect
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP   # exactly 640x360
	await _wait(3)
	_ok("hud layout: 640x360 frame", get_viewport().get_visible_rect().size == Vector2(640, 360),
		str(get_viewport().get_visible_rect().size))
	var action := Rect2(200, 78, 240, 266)
	for pair in [["score box", hud.score_panel], ["batters box", hud.batters_panel], ["meter", hud.meter],
			["timing bar", hud.timing_root], ["tip box", hud.tip_panel], ["compass", hud.compass],
			["radar", hud.radar], ["delivery info", hud.info_box]]:
		var r: Rect2 = (pair[1] as Control).get_global_rect()
		_ok("hud layout: %s clear of the action" % pair[0], not r.intersects(action), str(r))
	get_tree().root.content_scale_aspect = aspect_bak
	hud.hide_meter()
	hud.timing_root.visible = false
	hud.tip_panel.visible = false
	await _wait(2)
	var picked := [-1]
	hud.show_choice("Choose your bowler", ["A", "B", "C"], func(k: int): picked[0] = k)
	await _wait()
	_ok("hud choice focus", _focus_text() == "A")
	await _press("ui_accept")
	await _wait()
	_ok("hud choice: mashed A right away is ignored", picked[0] == -1 and hud.overlay_kind == "choice")
	await _secs(0.3)
	await _press("ui_down")
	await _press("ui_accept")
	await _wait()
	_ok("hud choice picked B", picked[0] == 1)
	# A choice whose callback opens the innings break: the break must get focus by itself.
	var res0 = load("res://scripts/ui/result.gd").new()
	Game.start_match()
	res0._sim(Game.innings[0], RandomNumberGenerator.new())
	res0.free()
	var went0 := [false]
	hud.show_choice("Sim?", ["Bowl", "Simulate"], func(k: int):
		if k == 1:
			hud.show_innings_break(Game.innings, func(): went0[0] = true))
	await _secs(0.3)
	await _press("ui_down")
	await _press("ui_accept")
	await _wait()
	_ok("choice -> innings break opened", hud.overlay_kind == "break")
	await _secs(0.7)
	_ok("choice -> innings break focused", _focus_text().begins_with("Start second innings"))
	await _press("ui_accept")
	await _wait()
	_ok("choice -> innings break: one press continues", went0[0])
	# First-match tips follow the prompt bar and are shown a limited number of times.
	Game.human_side = 0
	Game.settings["seen_tips"] = {}
	hud.set_prompts([Controls.prompt("aim", "Line & length"), Controls.prompt("action_main", "Bowl")])
	await _wait()
	_ok("tip: bowling tip shown", hud.tip_panel.visible and hud.tip_key == "bowl")
	hud.set_prompts([Controls.prompt("action_main", "Stop the meter in the green")])
	hud.show_meter(0.3, -1.0)
	await _wait()
	_ok("tip: meter tip shown", hud.tip_panel.visible and hud.tip_key == "meter")
	hud.show_meter(0.7, 0.9)
	await _wait()
	hud.set_prompts([Controls.prompt("action_main", "Stop the meter in the green")])
	await _wait()
	_ok("tip: meter tip gone once stopped", not hud.tip_panel.visible)
	hud.hide_meter()
	hud.set_prompts([])
	await _wait()
	_ok("tip: gone with its prompt", not hud.tip_panel.visible)
	for i in 3:
		hud.set_prompts([Controls.prompt("shot_normal", "Normal shot"), Controls.prompt("shot_defend", "Defend")])
		await _wait(2)
		hud.set_prompts([])
		await _wait(2)
	_ok("tip: batting tip shown twice, then learned", int(Game.settings["seen_tips"].get("bat", 0)) == 2)
	hud.set_prompts([Controls.prompt("shot_normal", "Normal shot"), Controls.prompt("shot_defend", "Defend")])
	await _wait()
	_ok("tip: learned tip stays hidden", not hud.tip_panel.visible)
	hud.set_prompts([])
	Game.settings["seen_tips"] = {}
	var res = load("res://scripts/ui/result.gd").new()
	Game.start_match()
	res._sim(Game.innings[0], RandomNumberGenerator.new())
	res.free()
	var went := [false]
	hud.show_innings_break(Game.innings, func(): went[0] = true)
	await _wait()
	await _press("ui_accept")
	_ok("innings break: an early A doesn't skip it", not went[0] and hud.overlay_kind == "break")
	await _secs(0.7)
	_ok("innings break focus", _focus_text().begins_with("Start second innings"))
	_ok("innings break hides live boxes", not hud.score_panel.visible and not hud.prompt_panel.visible)
	await _press("ui_accept")
	await _wait()
	_ok("innings break continued", went[0] and hud.score_panel.visible)
	hud.toggle_scorecard(Game.innings, 0)
	await _wait()
	_ok("scorecard open", hud.overlay_kind == "scorecard")
	await _press("ui_cancel")
	_ok("scorecard closed with Back", hud.overlay_kind == "")
	hud.queue_free()
	await _wait()
	# Worst-case scorecard (all 11 batted, 8 bowlers) must fit the result screen's space (y 102..336).
	Game.clear_world_cup_match()
	Game.home_team = 5
	Game.away_team = 6
	Game.overs = 20
	Game.start_match()
	var rs = load("res://scripts/ui/result.gd").new()
	rs._sim(Game.innings[0], RandomNumberGenerator.new())
	rs.free()
	var winn = Game.innings[0]
	for c in winn.bat_cards:
		c["batted"] = true
		c["out"] = true
		c["how"] = "c Strydom-Ross b Mabena-Lowe"
	for k in winn.bowling["players"].size():
		if winn.bowl_order.size() >= 8:
			break
		winn.bowler_card(k)
	var card: Control = load("res://scripts/ui/scorecard.gd").build(winn, 440)
	_scene().add_child(card)
	await _wait()
	_ok("worst-case scorecard fits the result screen", card.get_combined_minimum_size().y <= 234.0,
		"h=%.0f bowlers=%d" % [card.get_combined_minimum_size().y, winn.bowl_order.size()])
	if card.get_combined_minimum_size().y > 234.0:
		for ch in card.get_child(0).get_children():
			print("  card part ", ch.get_class(), " ", (ch as Control).get_combined_minimum_size())
	card.queue_free()
	Game.overs = 2
	# Result screen: an A mashed on the last ball mustn't press Rematch straight away.
	Game.clear_world_cup_match()
	Game.human_side = 0
	Game.start_match()
	await _change_scene("res://scenes/result.tscn")
	await _press("ui_accept")
	await _wait(4)
	_ok("result: early A ignored", _scene().name == "Result")
	await _secs(0.7)
	_ok("result focus", _focus_text() == "Rematch")
	await _press("next_option")
	_ok("result: C/RB switches innings", _scene().page == 0)
	await _press("ui_up")
	_has_focus("result: up to tabs")
	await _press("ui_cancel")
	await _wait(8)
	_ok("result: Back to title", _scene().name == "MainMenu")


## A real match: simulate choice, bowler choice, input fall-through, pause, simulate.
func _match_flow() -> void:
	Game.clear_world_cup_match()
	Game.home_team = 0
	Game.away_team = 1
	Game.human_side = 0
	Game.overs = 2
	Game.batting_first = 1      # CPU bats first -> human bowls
	Game.start_match()
	await _change_scene("res://scenes/match.tscn")
	var mt = _scene()
	for i in 40:
		if mt.hud.overlay_kind == "choice":
			break
		await _secs(0.15)
	_ok("match: simulate choice offered", mt.hud.overlay_kind == "choice" and _focus_text() == "Bowl this innings")
	await _secs(0.3)
	await _joy(JOY_BUTTON_A)
	await _wait(4)
	_ok("match: bowler choice", mt.hud.overlay_kind == "choice" and _focus_text() != "Bowl this innings")
	await _joy(JOY_BUTTON_A)
	await _wait(3)
	_ok("match: A mashed as the bowler choice opens is ignored", mt.hud.overlay_kind == "choice")
	await _secs(0.3)
	await _joy(JOY_BUTTON_A)
	await _wait(3)
	_ok("match: bowler picked, A didn't also bowl", mt.state == mt.S.PRE_BALL and mt.hud.overlay_kind == "", "state=%d" % mt.state)
	await _wait(3)
	_ok("match: first-ball bowling tip", mt.hud.tip_panel.visible and mt.hud.tip_key == "bowl")
	Game.settings["show_tips"] = false
	await _wait(2)
	_ok("match: tips switched off hide the tip at once", not mt.hud.tip_panel.visible)
	Game.settings["show_tips"] = true
	# Field preset (human bowler, before the ball): pad X and key K cycle it; banner in the top strip.
	if "field_preset" in mt:
		var fp0: int = mt.field_preset
		await _joy(JOY_BUTTON_X)
		await _wait(3)
		var fp1: int = mt.field_preset
		var want: String = mt.FIELD_PRESETS[fp1]
		_ok("match: pad X changes the field", fp1 != fp0 and mt.state == mt.S.PRE_BALL, "preset=%d" % fp1)
		_ok("match: field banner in the top strip", mt.hud.banner_root.visible and mt.hud._banner_top \
			and mt.hud.banner_lbl.text.contains(want.to_upper()), mt.hud.banner_lbl.text)
		_ok("match: prompt shows the field", mt.hud.prompt_lbl.text.contains("Field: " + want), mt.hud.prompt_lbl.text)
		_ok("match: bowling tip mentions the field", mt.hud.tip_lbl.text.contains("field"))
		await _press("action_alt")
		await _wait(3)
		_ok("match: K changes the field", mt.field_preset != fp1 and mt.state == mt.S.PRE_BALL)
		for i in 4:
			if mt.field_preset == fp0:
				break
			await _press("action_alt")
			await _wait(2)
		_ok("match: field cycles back round", mt.field_preset == fp0)
	await _joy(JOY_BUTTON_START)
	await _wait(2)
	_ok("match: Start pauses", mt.pause_menu.root.visible and get_tree().paused)
	await _joy(JOY_BUTTON_START)
	await _wait(6)
	_ok("match: Start resumes and doesn't reopen", not mt.pause_menu.root.visible and not get_tree().paused)
	await _press("pause")
	await _wait(2)
	if await _nav_to("Resume", "ui_up"):
		await _joy(JOY_BUTTON_A)     # pad A is ui_accept AND action_main (bowl)
	await _wait(6)
	_ok("match: Resume with A doesn't bowl", not get_tree().paused and mt.state == mt.S.PRE_BALL, "state=%d" % mt.state)
	await _press("scorecard")
	await _wait(2)
	_ok("match: Tab opens scorecard", mt.hud.overlay_kind == "scorecard")
	await _press("scorecard")
	await _wait(2)
	_ok("match: Tab closes scorecard", mt.hud.overlay_kind == "")
	# Simulate the CPU's innings from the pause menu.
	await _press("pause")
	await _wait(2)
	await _activate("Simulate CPU's innings")
	_ok("match: sim innings confirm", mt.pause_menu.confirm_box != null)
	await _press("ui_right")
	await _press("ui_accept")
	for i in 30:
		if Game.innings.size() > 1 or mt.hud.overlay_kind == "break":
			break
		await _secs(0.1)
	_ok("match: CPU innings simulated", Game.innings[0].finished, "overlay=%s" % mt.hud.overlay_kind)
	if mt.hud.overlay_kind == "break":
		await _secs(0.7)
		_ok("match: innings break focus", _focus_text().begins_with("Start second innings"))
