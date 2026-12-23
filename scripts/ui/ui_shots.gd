extends Node
## Dev tool: walks every menu screen, overlay and HUD state and saves a named
## 640x360 PNG of each. Needs a real display (Xvfb), not --headless:
##   DISPLAY=:55 godot --path . --rendering-driver opengl3 --audio-driver Dummy \
##       res://scenes/ui_shots.tscn -- --out=/tmp/shots_ui [--part=menus|wc|match]
## Backs up and restores user://world_cup.save.

const HowTo = preload("res://scripts/ui/howto_panel.gd")
const ControlsPanel = preload("res://scripts/ui/controls_panel.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const PauseMenu = preload("res://scripts/match/pause_menu.gd")
const WorldCup = preload("res://scripts/core/world_cup.gd")
const SAVE := "user://world_cup.save"
const BAK := "user://world_cup.save.uishots_bak"

var out := OS.get_user_data_dir().path_join("shots_ui")   # --out= to change
var part := "all"
var n := 0
var smooth := false     # --smooth: shots with Retro pixels OFF (setting restored afterwards)
var _retro_bak := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--part="):
			part = a.substr(7)
		elif a == "--smooth":
			smooth = true
	DirAccess.make_dir_recursive_absolute(out)
	_retro_bak = bool(Game.settings.get("retro_pixels", true))
	if smooth:
		Game.settings["retro_pixels"] = false
		get_window().size = Vector2i(1280, 720)
		Game.apply_settings()
	_run.call_deferred()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _shot(name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%02d_%s.png" % [out, n, name])
	print("shot ", n, " ", name)
	n += 1


## Saves settings with the player's own Retro pixels value (--smooth only changes it for this run).
func _save_settings_clean() -> void:
	var now: bool = bool(Game.settings["retro_pixels"])
	Game.settings["retro_pixels"] = _retro_bak
	Game.save_settings()
	Game.settings["retro_pixels"] = now


func _cur() -> Node:
	return get_tree().current_scene


func _goto(scene: String) -> void:
	Game.goto(scene)
	await _wait(0.6)


func _press(action: String, hold: float = 0.05) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(hold)
	var r := InputEventAction.new()
	r.action = action
	Input.parse_input_event(r)
	await get_tree().process_frame


func _run() -> void:
	# Become a direct child of root so scene changes don't free us.
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	if FileAccess.file_exists(SAVE):
		DirAccess.copy_absolute(SAVE, BAK)
	if part in ["all", "menus"]:
		await _menus()
	if part in ["all", "wc"]:
		await _wc()
	if part in ["all", "match"]:
		await _match()
	if part in ["all", "long"]:
		await _long_names()
	# Restore any real World Cup save.
	if FileAccess.file_exists(BAK):
		DirAccess.copy_absolute(BAK, SAVE)
		DirAccess.remove_absolute(BAK)
	else:
		DirAccess.remove_absolute(SAVE)
	print("UI SHOTS DONE ", n)
	Game.settings["retro_pixels"] = _retro_bak
	Game.quit()


func _until(cond: Callable, timeout: float) -> void:
	var t := 0.0
	while t < timeout and not cond.call():
		await _wait(0.1)
		t += 0.1


func _menus() -> void:
	Game.clear_world_cup_match()
	await _goto("main_menu")
	await _wait(0.6)
	await _shot("title")
	var m = _cur()
	m._open(HowTo.new(m._close))
	await _wait(0.3)
	for i in HowTo.pages().size():
		await _shot("howto_p%d" % (i + 1))
		m.sub._turn(1)
		await _wait(0.2)
	m._open(ControlsPanel.new(m._close))
	await _wait(0.3)
	await _shot("controls")
	m._open(SettingsPanel.new(m._close))
	await _wait(0.3)
	await _shot("settings")
	m._close()
	# Club match setup + toss
	Game.human_side = 0
	await _goto("setup")
	await _shot("setup_club")
	var s = _cur()
	s._to_toss()
	await _wait(0.3)
	await _shot("toss_call")
	s._call(0)
	await _wait(2.2)
	await _shot("toss_result")
	Game.human_side = -1
	await _goto("setup")
	await _shot("setup_cpu")
	_cur()._to_toss()
	await _wait(2.2)
	await _shot("toss_cpu")
	# Result screens
	Game.human_side = 0
	Game.clear_world_cup_match()
	Game.start_match()
	await _goto("result")
	await _shot("result_club")
	Game.human_side = -1
	Game.start_match()
	await _goto("result")
	await _shot("result_cpu")


func _wc() -> void:
	DirAccess.remove_absolute(SAVE)
	Game.world_cup = null
	Game.set_meta("wc_new", true)
	await _goto("world_cup")
	await _shot("wc_new")
	var h = _cur()
	h.vals["nation"] = 1  # a bright kit for contrast checks
	h._refresh_new()
	h._start_new()
	await _wait(0.3)
	for v in 3:
		h._set_view(v)
		await _wait(0.2)
		await _shot("wc_hub_view%d" % v)
	# Play-a-fixture flow: setup/toss screen for a World Cup match.
	var wc = h.wc
	var f: Dictionary = {}
	for fx in wc.fixtures():
		if int(fx["home"]) == wc.player() or int(fx["away"]) == wc.player():
			f = fx
			break
	h._play(int(f["id"]))
	await _wait(0.6)
	await _shot("wc_toss")
	# World Cup result screen from a fake match of that fixture.
	Game.custom_teams = wc.match_teams(f)
	Game.wc_fixture = int(f["id"])
	Game.world_cup = wc
	Game.human_side = 0
	Game.start_match()
	await _goto("result")
	await _shot("wc_result")
	# Simulate round by round to the knockouts and the end.
	Game.clear_world_cup_match()
	Game.world_cup = wc
	await _goto("world_cup")
	h = _cur()
	var guard := 0
	while not wc.is_done() and wc.current_round() < WorldCup.SF_ROUND and guard < 20:
		guard += 1
		var pf: Dictionary = wc.player_next()
		if not pf.is_empty():
			wc.simulate(int(pf["id"]), h.rng)
		wc.simulate_others(h.rng)
	wc.save()
	h._build_hub()
	await _wait(0.3)
	await _shot("wc_hub_sf_left")
	h._set_view(2)
	await _wait(0.2)
	await _shot("wc_bracket_sf")
	h._set_view(1)
	await _wait(0.2)
	await _shot("wc_fixtures_sf")
	h._confirm_abandon()
	await _wait(0.2)
	await _shot("wc_abandon")
	wc.simulate_all(h.rng)
	h._after_change("All remaining matches simulated.")
	await _wait(0.5)
	await _shot("wc_champion")
	h._build_hub()
	h._set_view(2)
	await _wait(0.3)
	await _shot("wc_bracket_done")


func _match() -> void:
	# Show the first-match tips (the player's tip state is put back at the end).
	var tips_bak := [Game.settings.get("show_tips", true), Game.settings.get("seen_tips", {})]
	Game.settings["show_tips"] = true
	Game.settings["seen_tips"] = {}
	# Human bowls first: simulate choice, bowler choice, bowling HUD, meter.
	Game.clear_world_cup_match()
	Game.home_team = 3
	Game.away_team = 5
	Game.human_side = 0
	Game.overs = 2
	Game.batting_first = 1
	Game.start_match()
	await _goto("match")
	var mt = _cur()
	await _until(func(): return mt.hud.overlay_kind == "choice", 10.0)
	await _shot("m_sim_choice")
	await _wait(0.3)               # choices ignore presses for their first 0.25 s
	await _press("ui_accept")      # Bowl this innings
	await _until(func(): return mt.hud.overlay_kind == "choice" and mt.hud.choice_buttons.size() > 2, 5.0)
	await _wait(0.3)
	await _shot("m_bowler_choice")
	await _press("ui_accept")
	await _until(func(): return mt.state == mt.S.PRE_BALL, 5.0)
	await _wait(1.0)
	await _shot("m_bowl_preball")
	if "field_preset" in mt:
		await _press("action_alt", 0.1)     # field preset: Balanced -> Defensive (banner in the top strip)
		await _wait(0.5)
		await _shot("m_bowl_field")
		await _wait(1.3)
	await _press("action_main", 0.2)
	await _until(func(): return mt.hud.meter.visible, 5.0)
	await _wait(0.3)
	await _shot("m_bowl_meter")
	await _press("action_main", 0.2)
	for i in 4:
		await _wait(0.7)
		await _shot("m_bowl_play%d" % i)
	# Pause menu + simulate options + confirm
	mt.pause_menu.open()
	await _wait(0.3)
	await _shot("m_pause")
	var last: Button = null
	for b in mt.pause_menu.sim_box.get_children():
		last = b
	if last:
		last.pressed.emit()
		await _wait(0.2)
		await _shot("m_pause_sim_confirm")
	mt.pause_menu.close()
	await _wait(0.3)
	mt.hud.toggle_scorecard(Game.innings, Game.current)
	await _wait(0.3)
	await _shot("m_scorecard")
	mt.hud.toggle_scorecard(Game.innings, Game.current)
	# Human bats: intro banner, batting HUD, delivery
	Game.batting_first = 0
	Game.home_team = 2   # bright kit
	Game.start_match()
	await _goto("match")
	await _wait(0.8)
	await _shot("m_bat_intro")
	await _wait(2.6)
	await _shot("m_bat_preball")
	for i in 5:
		await _wait(0.45)
		await _shot("m_bat_deliv%d" % i)
	mt = _cur()
	mt.hud.show_banner("FOUR!", Color(0.4, 1.0, 0.5), 1.5, "Driven through the covers")
	mt.hud.show_timing(-0.01, "clean")
	await _wait(0.25)
	await _shot("m_bat_banner")
	# Innings break overlay on top of a finished first innings.
	var res = load("res://scripts/ui/result.gd").new()
	Game.start_match()
	res._sim(Game.innings[0], RandomNumberGenerator.new())
	res.free()
	mt.hud.show_innings_break(Game.innings, func(): pass)
	await _wait(0.3)
	await _shot("m_innings_break")
	mt.hud.close_overlay()
	# CPU v CPU HUD
	Game.human_side = -1
	Game.start_match()
	await _goto("match")
	await _wait(4.0)
	await _shot("m_cpu")
	mt = _cur()
	mt.pause_menu.open()
	await _wait(0.3)
	await _shot("m_cpu_pause")
	mt.pause_menu.close()
	# World Cup fixture HUD (stage tag) with a bright kit, plus its pause menu.
	var wc = WorldCup.new()
	wc.new_tournament(1, 2, 1, RandomNumberGenerator.new())
	var f: Dictionary = {}
	for fx in wc.fixtures():
		if int(fx["home"]) == wc.player() or int(fx["away"]) == wc.player():
			f = fx
			break
	Game.world_cup = wc
	Game.custom_teams = wc.match_teams(f)
	Game.wc_fixture = int(f["id"])
	Game.human_side = 0
	Game.batting_first = 0
	Game.start_match()
	await _goto("match")
	await _wait(4.0)
	await _shot("m_wc_bat")
	mt = _cur()
	mt.pause_menu.open()
	await _wait(0.3)
	await _shot("m_wc_pause")
	mt.pause_menu._confirm(mt.pause_menu._quit_question(), func(): pass)
	await _wait(0.2)
	await _shot("m_wc_quit_confirm")
	mt.pause_menu.close()
	Game.clear_world_cup_match()
	Game.settings["show_tips"] = tips_bak[0]
	Game.settings["seen_tips"] = tips_bak[1]
	_save_settings_clean()


## Longest names in the game: Sri Lanka (Wanigasekara) v South Africa (Strydom-Ross) in a World Cup
## semi-style fixture, plus the club side "Duskridge Union" (Mabena-Lowe): HUD, scorecard, break, result.
func _long_names() -> void:
	var wc = WorldCup.new()
	wc.new_tournament(6, 20, 1, RandomNumberGenerator.new())
	var f: Dictionary = {}
	for fx in wc.fixtures():
		if int(fx["home"]) == 6 or int(fx["away"]) == 6:
			f = fx
			break
	Game.world_cup = wc
	Game.custom_teams = wc.match_teams(f)
	Game.wc_fixture = int(f["id"])
	Game.human_side = 0
	Game.overs = 20
	Game.batting_first = 0
	Game.start_match()
	await _goto("match")
	await _wait(3.0)
	var mt = _cur()
	var inn = Game.innings[0]
	inn.runs = 188
	inn.wickets = 7
	if inn.bowler >= 0:
		var bc: Dictionary = inn.bowl_cards[inn.bowler]
		bc["balls"] = 22
		bc["runs"] = 47
		bc["wickets"] = 3
		bc["maidens"] = 1
	mt.hud.update_live(inn, "T. Wanigasekara", "H. Gokhale", "M. Strydom-Ross")
	await _shot("long_hud")
	inn.runs = 0
	inn.wickets = 0
	var res = load("res://scripts/ui/result.gd").new()
	var r := RandomNumberGenerator.new()
	r.seed = 7
	Game.start_match()
	res._sim(Game.innings[0], r)
	mt.hud.toggle_scorecard(Game.innings, 0)
	await _wait(0.3)
	await _shot("long_scorecard")
	mt.hud.toggle_scorecard(Game.innings, 0)
	mt.hud.show_innings_break(Game.innings, func(): pass)
	await _wait(0.3)
	await _shot("long_break")
	mt.hud.close_overlay()
	Game.begin_second_innings()
	res._sim(Game.innings[1], r)
	res.free()
	Game.compute_result()
	await _goto("result")
	await _shot("long_result")
	# Club side with the longest team name.
	Game.clear_world_cup_match()
	Game.home_team = 5
	Game.away_team = 6
	Game.human_side = 0
	Game.batting_first = 0
	Game.start_match()
	var res2 = load("res://scripts/ui/result.gd").new()
	res2._fake_match()
	res2._sim(Game.innings[1], r)
	res2.free()
	Game.compute_result()
	await _goto("result")
	await _shot("long_result_club")
