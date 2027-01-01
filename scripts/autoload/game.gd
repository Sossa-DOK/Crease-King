extends Node
## Global match setup, settings and scene switching.

const Teams = preload("res://scripts/core/teams.gd")
const Innings = preload("res://scripts/core/innings.gd")

signal fullscreen_changed     # web build: the browser entered or left fullscreen

const SETTINGS_PATH := "user://settings.cfg"

# --- Match setup (filled in by the setup / toss screens) ---
var home_team := 0          # index into Teams.TEAMS
var away_team := 1
var human_side := 0         # 0 = home team is human, 1 = away, -1 = CPU vs CPU
var overs := 5
var difficulty := 1         # 0 easy, 1 normal, 2 hard
var batting_first := 0      # 0 = home bats first, 1 = away
var toss_text := ""

# --- Live match ---
var teams: Array = []       # [home dict, away dict]
var innings: Array = []     # Innings objects
var current := 0            # innings index 0 or 1
var result_text := ""

# --- World Cup (see scripts/core/world_cup.gd) ---
var custom_teams: Array = []   # [home dict, away dict]; used instead of Teams when non-empty
var world_cup = null           # WorldCup model while a tournament is open
var wc_fixture := -1           # fixture id being played, -1 when not a World Cup match

# --- Settings ---
var settings := {
	"ball_speed": 1,        # 0 slow, 1 normal, 2 fast
	"retro_pixels": true,
	"sfx_volume": 0.8,
	"music_volume": 0.6,
	"show_aim_guide": true,
	"auto_run": false,      # let the computer call runs for you
	"show_compass": true,   # HUD shot-direction compass while batting
	"show_radar": true,     # HUD field radar
	"fullscreen": false,
	"show_tips": true,      # one-line "first time" tips in the match HUD
	"seen_tips": {},        # tip key -> times shown (see hud.gd TIPS)
	"time_of_day": "auto",  # "auto" (~3 in 10 matches floodlit evening), "day" or "evening"
}
const TIME_OF_DAY_CHOICES := ["auto", "day", "evening"]

var rng := RandomNumberGenerator.new()

# Headless self-test mode (see tools/ and README).
var autotest := false
# Stats harness: --stats --matches=N runs N CPU matches back to back (see scripts/core/stats.gd).
var stats_mode := false
var stats_matches := 1
var stats = null              # Stats accumulator (created when stats_mode)
# --human-sim=bat|bowl|both: a simulated human plays for the home side in autotest.
var human_sim := ""
var _web_fullscreen_cb: JavaScriptObject   # kept here so the browser callback stays alive


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Window close goes through quit() so audio shuts down cleanly first.
	get_tree().set_auto_accept_quit(false)
	rng.randomize()
	# Command-line flags first, so apply_settings() knows about autotest (no fullscreen in tests).
	for a in OS.get_cmdline_user_args():
		if a == "--autotest":
			autotest = true
		elif a == "--stats":
			stats_mode = true
		elif a.begins_with("--matches="):
			stats_matches = maxi(1, int(a.substr(10)))
		elif a.begins_with("--human-sim="):
			human_sim = a.substr(12)
		elif a.begins_with("--difficulty="):
			difficulty = clampi(int(a.substr(13)), 0, 2)
	if stats_mode or human_sim != "":
		autotest = true
		stats_mode = true
		stats = preload("res://scripts/core/stats.gd").new()
	load_settings()
	if OS.has_feature("web"):
		_watch_web_fullscreen()
	apply_settings()
	# Again once the other autoloads (Sfx buses, Music) exist.
	apply_settings.call_deferred()
	_setup_capture()
	if autotest:
		# Watchdog so a stuck self-test never hangs forever.
		get_tree().create_timer(3600.0 * stats_matches, true, false, true).timeout.connect(func():
			print("AUTOTEST TIMEOUT")
			quit(2))


## Quits cleanly: silences Sfx/Music, lets the audio server release its playbacks for a
## few frames, then exits. Use this instead of get_tree().quit() so exits don't report
## leaked AudioStreamPlayback objects. Also used when the window's close button is pressed.
var _quitting := false
func quit(code: int = 0) -> void:
	if _quitting:
		return
	_quitting = true
	for n in ["Sfx", "Music"]:
		var a := get_node_or_null("/root/" + n)
		if a and a.has_method("shutdown"):
			a.call("shutdown")
	# The mixer runs in real time on its own thread and the main loop frees stopped
	# playbacks a frame later, so wait ~150 ms of wall-clock time (frames can be
	# near-instant under --fixed-fps / headless).
	var tree := get_tree()
	var t0 := Time.get_ticks_msec()
	var frames := 0
	while frames < 3 or (Time.get_ticks_msec() - t0 < 150 and frames < 600):
		await tree.process_frame
		frames += 1
		if Time.get_ticks_msec() - t0 < 150:
			OS.delay_msec(4)
	tree.quit(code)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit()


func ball_speed_scale() -> float:
	if autotest:
		return 0.74   # tests always use the default "Normal" speed
	return [0.62, 0.74, 0.9][int(settings["ball_speed"])]


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) != OK:
		return
	for k in settings.keys():
		var v = cf.get_value("settings", k, settings[k])
		# Keep the stored type consistent with the default (guards hand-edited files).
		if typeof(v) == typeof(settings[k]) or (typeof(settings[k]) == TYPE_FLOAT and typeof(v) == TYPE_INT):
			settings[k] = v
	settings["ball_speed"] = clampi(int(settings["ball_speed"]), 0, 2)
	settings["sfx_volume"] = clampf(float(settings["sfx_volume"]), 0.0, 1.0)
	settings["music_volume"] = clampf(float(settings["music_volume"]), 0.0, 1.0)
	if not (str(settings["time_of_day"]) in TIME_OF_DAY_CHOICES):
		settings["time_of_day"] = "auto"
	# clampf keeps NaN, so a hand-edited "nan" would survive the clamps above.
	for k in ["sfx_volume", "music_volume"]:
		if is_nan(float(settings[k])):
			settings[k] = 0.8 if k == "sfx_volume" else 0.6


func save_settings() -> void:
	var cf := ConfigFile.new()
	for k in settings.keys():
		cf.set_value("settings", k, settings[k])
	cf.save(SETTINGS_PATH)


## Browsers let the player leave fullscreen with Esc without telling the game. Keep the setting in step, or
## the next change to any setting would jump back into fullscreen.
func _watch_web_fullscreen() -> void:
	# Never start in fullscreen: browsers only allow it after a click or key press.
	settings["fullscreen"] = false
	var document := JavaScriptBridge.get_interface("document")
	_web_fullscreen_cb = JavaScriptBridge.create_callback(func(_args: Array) -> void:
		settings["fullscreen"] = document.fullscreenElement != null
		fullscreen_changed.emit())
	document.addEventListener("fullscreenchange", _web_fullscreen_cb)


func apply_settings() -> void:
	var win := get_tree().root
	if settings["retro_pixels"]:
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	else:
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	_scale_for_touch()
	if not autotest and DisplayServer.get_name() != "headless":
		var want_fs: bool = settings["fullscreen"]
		var is_fs := win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN
		if want_fs != is_fs:
			win.mode = Window.MODE_FULLSCREEN if want_fs else Window.MODE_WINDOWED
	# Sound effects: a dedicated "SFX" bus if the audio code made one (Master stays at 0 dB
	# so music isn't scaled too), else Master.
	var sfx_bus := AudioServer.get_bus_index("SFX")
	var master := AudioServer.get_bus_index("Master")
	if sfx_bus < 0:
		sfx_bus = master
	else:
		AudioServer.set_bus_volume_db(master, 0.0)
	AudioServer.set_bus_volume_db(sfx_bus, linear_to_db(maxf(0.001, float(settings["sfx_volume"]))))
	# Music: a "Music" bus and/or the Music autoload, when present.
	var mv := float(settings["music_volume"])
	var mus_bus := AudioServer.get_bus_index("Music")
	if mus_bus >= 0:
		AudioServer.set_bus_volume_db(mus_bus, linear_to_db(maxf(0.001, mv)))
		AudioServer.set_bus_mute(mus_bus, mv <= 0.001)
	var music := get_node_or_null("/root/Music")
	if music and music.has_method("set_volume"):
		music.call("set_volume", mv)


## Phones have small, very sharp screens: 640x360 text is hard to read on one, and full-resolution 3D is too
## much work. So there the text and menus are drawn sharp, and only the 3D keeps the chunky retro pixels (or,
## with Retro pixels off, a smooth picture of at most 720 lines).
func _scale_for_touch() -> void:
	var win := get_tree().root
	if not win.size_changed.is_connected(_scale_for_touch):
		win.size_changed.connect(_scale_for_touch)
		Controls.device_changed.connect(func(_pad: bool): apply_settings())
	# Nearest-pixel 3D scaling arrived after Godot 4.3: on older versions the old look stays.
	var nearest := ClassDB.class_get_integer_constant("Viewport", "SCALING_3D_MODE_NEAREST")
	if not Controls.using_touch or nearest == 0:
		win.scaling_3d_scale = 1.0
		return
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var lines := 360.0 if settings["retro_pixels"] else 720.0
	win.scaling_3d_mode = (nearest if settings["retro_pixels"] else Viewport.SCALING_3D_MODE_BILINEAR) as Viewport.Scaling3DMode
	win.scaling_3d_scale = clampf(lines / maxf(1.0, win.size.y), 0.1, 1.0)


## Builds team dicts and both innings from the current setup.
func start_match() -> void:
	if custom_teams.size() == 2:
		teams = [custom_teams[0].duplicate(true), custom_teams[1].duplicate(true)]
	else:
		teams = [Teams.get_team(home_team), Teams.get_team(away_team)]
	innings.clear()
	current = 0
	result_text = ""
	_match_tod = ""   # a new match (or a restart) picks its time of day again
	var first: Dictionary = teams[batting_first]
	var second: Dictionary = teams[1 - batting_first]
	var a := Innings.new()
	a.setup(first, second, overs)
	innings.append(a)


## Time of day for the match being played: "day" or "evening" (floodlit look, see
## FieldBuilder.set_time_of_day). Optional setting "time_of_day" = "auto" | "day" | "evening"
## (missing = "auto": about 3 matches in 10 are evening games, fixed for the whole match).
## Tests and stats runs are always "day". Uses the global RNG so match seeds aren't disturbed.
var _match_tod := ""
func time_of_day() -> String:
	if autotest:
		return "day"
	var pref := str(settings.get("time_of_day", "auto"))
	if pref == "day" or pref == "evening":
		return pref
	if _match_tod == "":
		_match_tod = "evening" if randf() < 0.3 else "day"
	return _match_tod


## Leaves World Cup match mode (normal friendlies use Teams again).
func clear_world_cup_match() -> void:
	custom_teams = []
	wc_fixture = -1


func is_world_cup_match() -> bool:
	return wc_fixture >= 0 and custom_teams.size() == 2


func begin_second_innings() -> void:
	var first: Innings = innings[0]
	var b := Innings.new()
	b.setup(first.bowling, first.batting, overs, first.runs + 1)
	innings.append(b)
	current = 1


func cur() -> Innings:
	return innings[current]


## Which side index (0 home / 1 away) is batting in the current innings.
func batting_side() -> int:
	return batting_first if current == 0 else 1 - batting_first


func is_human_batting() -> bool:
	return human_side >= 0 and batting_side() == human_side


func is_human_bowling() -> bool:
	return human_side >= 0 and batting_side() != human_side


func compute_result() -> String:
	var a: Innings = innings[0]
	var b: Innings = innings[1]
	if b.runs > a.runs:
		var wk := 10 - b.wickets
		result_text = "%s won by %d wicket%s" % [b.batting["name"], wk, "" if wk == 1 else "s"]
	elif b.runs < a.runs:
		var r := a.runs - b.runs
		result_text = "%s won by %d run%s" % [a.batting["name"], r, "" if r == 1 else "s"]
	else:
		result_text = "Match tied"
	return result_text


## Winner side index (0 home, 1 away) or -1 for a tie.
func winner_side() -> int:
	var a: Innings = innings[0]
	var b: Innings = innings[1]
	if a.runs == b.runs:
		return -1
	var first_won := a.runs > b.runs
	return batting_first if first_won else 1 - batting_first


func goto(scene: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/%s.tscn" % scene)


# --- Screenshot capture for visual checks (dev tool) ---
# godot --path . -- --shots=/tmp/shots --every=0.8 --count=20 [--scene=match]
var _cap_dir := ""
var _cap_every := 0.8
var _cap_count := 20
var _cap_t := 0.0
var _cap_n := 0


func _setup_capture() -> void:
	var scene := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_cap_dir = a.substr(8)
		elif a.begins_with("--every="):
			_cap_every = float(a.substr(8))
		elif a.begins_with("--count="):
			_cap_count = int(a.substr(8))
		elif a.begins_with("--scene="):
			scene = a.substr(8)
	if _cap_dir == "":
		set_process(false)
		return
	DirAccess.make_dir_recursive_absolute(_cap_dir)
	if scene != "":
		home_team = 0
		away_team = 1
		overs = 2
		batting_first = 0
		start_match()
		_capture_goto.call_deferred(scene)


## Deferred so it runs after the main scene's _ready(): the main menu resets human_side to 0, which
## turned the --scene=match capture into a human-v-CPU match (tips, batting prompts, stalls when bowling).
func _capture_goto(scene: String) -> void:
	human_side = -1 if scene == "match" else 0
	goto(scene)


func _process(delta: float) -> void:
	if _cap_dir == "":
		return
	_cap_t += delta
	if _cap_t >= _cap_every:
		_cap_t = 0.0
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/shot_%02d.png" % [_cap_dir, _cap_n])
		_cap_n += 1
		if _cap_n >= _cap_count:
			_cap_dir = ""
			quit()
