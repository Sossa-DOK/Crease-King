extends Node3D
## The match: deliveries, batting, fielding, running, scoring and cameras.
## Everything is built in code so the scene file stays tiny.

const BP = preload("res://scripts/core/ball_physics.gd")
const Shot = preload("res://scripts/core/shot_model.gd")
const AI = preload("res://scripts/core/ai.gd")
const Del = preload("res://scripts/core/deliveries.gd")
const Teams = preload("res://scripts/core/teams.gd")
const FieldBuilder = preload("res://scripts/match/field_builder.gd")
const Figure = preload("res://scripts/match/figure.gd")
const Hud = preload("res://scripts/match/hud.gd")
const PauseMenu = preload("res://scripts/match/pause_menu.gd")
const CameraRig = preload("res://scripts/match/camera_rig.gd")
const HumanSim = preload("res://scripts/core/human_sim.gd")
const QuickSim = preload("res://scripts/core/quick_sim.gd")
const BallFx = preload("res://scripts/match/visual/ball_fx.gd")

enum S { INTRO, PRE_BALL, RUNUP, DELIVERY, IN_PLAY, DEAD, OVER_BREAK, INNINGS_BREAK, MATCH_OVER }

const T_CLOSE_Z := -9.95        # last moment a shot can be played (ball at the pads)
const SQUARE_LATER := 0.03
const FALSE_START := 0.35       # a swing this early is taken back, and another can be played
const SWING_T := 0.07           # a player's bat takes this long to come down: a perfect press is this early
const LINE_UP_T := 0.26
const AIM_GRACE := 0.2          # a direction let go this recently still counts for the shot
const STRIKE_VIEW_T := 0.16     # the delivery view holds this long after the hit, so the strike is seen
const LATE_WINDOW := 0.11       # max seconds after ideal contact a late shot still counts
const PAD_X_MIN := -0.12
const PAD_X_MAX := 0.45
const RUN_LEN := BP.CREASE_Z * 2.0
const NS_X := 2.6      # non-striker's waiting spot (+X, away from the bowler and the delivery view's centre)
const WALK_IN := 1.8    # metres the outfielders walk in as the bowler runs up
const UMP_X := 1.3     # bowler's-end umpire
const THROW_SPEED := 27.0
const FIELD_HOLD := 0.5         # a CPU fielder gathers, sets and throws in this long
const SAFE_REACH := 0.75        # a running batter is home once the bat (stretched out ahead) is over the crease

# [name, angle, distance] for a right-hander (+ angle = leg side); _slot_home() mirrors them for a left-hander.
const FIELD_PACE := [["Slip", -162, 18], ["Point", -95, 24], ["Cover", -55, 27], ["Mid-off", -16, 27],
	["Mid-on", 16, 27], ["Midwicket", 55, 29], ["Square Leg", 95, 26], ["Fine Leg", 150, 56], ["Third Man", -140, 56]]
const FIELD_DEATH := [["Third Man", -140, 56], ["Point", -95, 25], ["Deep Cover", -58, 58], ["Long Off", -17, 60],
	["Long On", 17, 60], ["Deep Midwicket", 58, 58], ["Square Leg", 95, 26], ["Fine Leg", 150, 56], ["Short Cover", -38, 22]]
const FIELD_SPIN := [["Slip", -150, 5], ["Point", -95, 22], ["Cover", -52, 25], ["Long Off", -15, 58],
	["Long On", 15, 58], ["Midwicket", 50, 24], ["Deep Midwicket", 65, 56], ["Square Leg", 100, 21], ["Fine Leg", 145, 52]]
# Human bowler's field presets (K / X between balls): Attacking, Balanced (the automatic field), Defensive.
const FIELD_ATTACK_PACE := [["Slip", -165, 18], ["2nd Slip", -155, 19], ["Gully", -128, 18], ["Point", -95, 24],
	["Cover", -50, 26], ["Mid-off", -16, 26], ["Mid-on", 16, 26], ["Square Leg", 95, 24], ["Fine Leg", 150, 50]]
const FIELD_ATTACK_SPIN := [["Slip", -150, 5], ["Silly Point", -80, 6], ["Short Leg", 95, 6], ["Point", -95, 22],
	["Cover", -50, 25], ["Mid-off", -15, 25], ["Mid-on", 15, 25], ["Midwicket", 55, 25], ["Deep Midwicket", 60, 56]]
const FIELD_DEF_SPIN := [["Point", -95, 24], ["Deep Cover", -55, 58], ["Long Off", -15, 60], ["Long On", 15, 60],
	["Deep Midwicket", 60, 58], ["Square Leg", 100, 24], ["Deep Square", 95, 58], ["Fine Leg", 145, 52], ["Cover", -45, 25]]
const FIELD_DEF_PACE := [["Third Man", -140, 56], ["Deep Point", -95, 57], ["Deep Cover", -58, 58], ["Long Off", -17, 60],
	["Long On", 17, 60], ["Deep Midwicket", 58, 58], ["Deep Square", 95, 57], ["Fine Leg", 150, 56], ["Short Cover", -38, 22]]
const FIELD_PRESETS := ["Attacking", "Balanced", "Defensive"]
var field_preset := 1

var state: int = S.INTRO
var state_t := 0.0
var inn                     # current Innings
var rng: RandomNumberGenerator

# --- nodes ---
var cam: Camera3D
var rig
var hud
var pause_menu
var ball_mesh: MeshInstance3D
var ball_shadow: MeshInstance3D
var stumps: Dictionary
var stump_rest := {}
var fielders: Array = []    # Figure nodes (bowling side), index matches fielder_data
var fielder_data: Array = []  # {"player": idx, "pos_name", "home": Vector3, "skill": float, "keeper": bool, "bowler": bool}
var keeper_i := -1
var bowler_i := -1
var batters: Array = []     # 2 Figure nodes; batters[k].set_meta("slot")
var bat_side := 1.0         # x direction of the striker's leg side this ball: +1 right-hander, -1 left-hander
var bat_state: Array = []   # per batter: {"end": -1/1 current home end, "goal": 0 or end, "speed"}
var umpire: Figure
var umpire2: Figure
var marker: MeshInstance3D  # bowling target marker
var aim_line: MeshInstance3D  # batting aim guide
var dust: MeshInstance3D
var ball_fx: Node3D

# --- delivery ---
var del_choice := {}        # {"type", "line", "length"}
var prof := {}              # Del.profile() of the bowler: arm, pace, action, deliveries
var round_wkt := false      # bowling round the wicket
var _human_round := false   # the human bowler's choice of side, kept for the over
var _round_for := ""        # the bowler that choice belongs to
var _recent := {}           # bowler index -> their last deliveries [{"type", "runs"}], for the CPU's plans
var path_guide: MeshInstance3D   # bowling: where the chosen delivery goes after it pitches
var _guide_key := []
var type_idx := 0
var mark_line := -0.15
var mark_length := 5.5
var meter_active := false
var meter_v := 0.0
var meter_dir := 1.0
var accuracy := -1.0
var runup_time := 1.5
var spec := {}
var path := {}
var t_del := 0.0
var t_close := 0.0
var would_hit := false
var shot_input := {}        # {"shot", "loft", "angle", "press_t"}
var ai_shot := {}
var contact_done := false
var no_ball := false
var ball_passed := false

# --- in play ---
var bstate := {}
var airborne := true        # ball has not touched the ground since leaving the bat
var holder := -1            # fielder index holding the ball
var hold_t := 0.0
var throw_info := {}        # {"from", "vel", "t", "T", "end"}
var touched_by := -1
var chaser := -1
var chase_delay := {}       # fielder idx -> time until they can field again
var runs_done := 0
var run_queued := false
var play_t := 0.0
var fielding_human_choice := 0   # 0 none, -1 striker end, 1 bowler end
var _throw_pref := 0             # human throw press made just before the fielder gathered
var _throw_pref_t := -9.0

# --- outcome of this ball ---
var outcome := {}

var speed_scale := 1.0
var fast_forward := false


func _ready() -> void:
	rng = Game.rng
	speed_scale = Game.ball_speed_scale()
	if Game.innings.is_empty():
		Game.start_match()   # allows running this scene directly from the editor
	inn = Game.cur()
	var built := FieldBuilder.build(self)
	# Evening (floodlit) or day game, from the settings; fixed for the match, always "day" in tests.
	var tod := String(Game.time_of_day()) if Game.has_method("time_of_day") else "day"
	if tod == "evening":
		FieldBuilder.set_time_of_day(self, "evening")
	stumps = built["stumps"]
	for end_name in stumps:
		var arr := []
		for c in stumps[end_name].get_children():
			arr.append([c.position, c.rotation])
		stump_rest[end_name] = arr
	_make_ball()
	_make_markers()
	rig = CameraRig.new()
	add_child(rig)
	cam = rig.cam
	hud = Hud.new()
	add_child(hud)
	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.quit_requested.connect(func(): Game.goto("main_menu"))
	pause_menu.scorecard_requested.connect(func(): hud.toggle_scorecard(Game.innings, Game.current))
	pause_menu.sim_provider = sim_options
	hud.touch_pad.game = self
	Touch.interrupted.connect(_pause)
	pause_menu.sim_requested.connect(request_sim)
	umpire = Figure.new()
	add_child(umpire)
	umpire.setup(Figure.Role.UMPIRE, Color.WHITE, Color.BLACK)
	umpire.position = Vector3(UMP_X, 0, BP.STUMPS_Z + 2.6)   # just +X of the stumps: clear of the bowler and the ball
	umpire.look_toward(Vector3(0, 0, -20))
	umpire2 = Figure.new()
	add_child(umpire2)
	umpire2.setup(Figure.Role.UMPIRE, Color.WHITE, Color.BLACK)
	_place_square_leg_umpire()
	Sfx.crowd(true, -22.0)
	if Game.human_sim != "":
		Game.human_side = 0    # the simulated human plays for the home side
	elif Game.stats != null:
		# Stats harness without a simulated human is CPU v CPU: no side may get the human-only difficulty
		# modifiers (timing window, assist, catch/accuracy factors). With human_side left at 0 the "home"
		# side got them, and the wider timing window turned CPU misses into mistimed catches.
		Game.human_side = -1
	_setup_innings()
	if Game.autotest:
		Engine.time_scale = 1.0


func _make_ball() -> void:
	ball_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08
	sm.height = 0.16
	sm.radial_segments = 8
	sm.rings = 4
	ball_mesh.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.75, 0.05, 0.08)
	m.emission_enabled = true
	m.emission = Color(0.35, 0.0, 0.0)
	ball_mesh.material_override = m
	add_child(ball_mesh)
	ball_fx = BallFx.new()
	ball_fx.ball = ball_mesh
	add_child(ball_fx)
	ball_shadow = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.09
	cm.bottom_radius = 0.09
	cm.height = 0.01
	cm.radial_segments = 8
	ball_shadow.mesh = cm
	var sm2 := StandardMaterial3D.new()
	sm2.albedo_color = Color(0, 0, 0, 0.45)
	sm2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ball_shadow.material_override = sm2
	add_child(ball_shadow)
	dust = MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.25
	dm.bottom_radius = 0.25
	dm.height = 0.01
	dm.radial_segments = 10
	dust.mesh = dm
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.9, 0.85, 0.7, 0.8)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust.material_override = dmat
	dust.visible = false
	add_child(dust)


func _make_markers() -> void:
	marker = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.16
	tm.outer_radius = 0.24
	tm.rings = 12
	tm.ring_segments = 4
	marker.mesh = tm
	var mm := StandardMaterial3D.new()
	mm.albedo_color = Color(1.0, 0.9, 0.1)
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker.material_override = mm
	marker.visible = false
	add_child(marker)
	path_guide = MeshInstance3D.new()
	path_guide.mesh = ImmediateMesh.new()
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.vertex_color_use_as_albedo = true
	pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	path_guide.material_override = pm
	path_guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	path_guide.visible = false
	add_child(path_guide)
	aim_line = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 0.02, 7.0)
	aim_line.mesh = bm
	var am := StandardMaterial3D.new()
	am.albedo_color = Color(1.0, 1.0, 0.3, 0.55)
	am.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aim_line.material_override = am
	aim_line.visible = false
	add_child(aim_line)


# ---------------------------------------------------------------- setup

func _setup_innings() -> void:
	_recent = {}
	_type_for = -1
	_round_for = ""
	inn = Game.cur()
	bat_side = 1.0
	for f in fielders:
		f.queue_free()
	for b in batters:
		b.queue_free()
	fielders.clear()
	fielder_data.clear()
	batters.clear()
	var bowl_team: Dictionary = inn.bowling
	var bat_team: Dictionary = inn.batting
	keeper_i = -1
	for i in bowl_team["players"].size():
		var p: Dictionary = bowl_team["players"][i]
		var f := Figure.new()
		add_child(f)
		var role := Figure.Role.KEEPER if p["keeper"] else Figure.Role.FIELDER
		f.setup(role, bowl_team["color"], bowl_team["trim"], _skin_for(p["name"]))
		var fs: float = clampf((p["bat"] + p["bowl"]) * 0.5 + 25.0, 30.0, 95.0)
		f.speed = 5.5 + fs / 100.0 * 1.3
		fielders.append(f)
		fielder_data.append({"player": i, "pos_name": "", "home": Vector3.ZERO, "skill": fs,
			"keeper": p["keeper"], "bowler": false, "speed": f.speed})
		if p["keeper"]:
			keeper_i = i
	if keeper_i < 0:
		keeper_i = 5
		fielder_data[5]["keeper"] = true
		var kp: Dictionary = bowl_team["players"][5]   # rebuild as a keeper (pads + gloves)
		fielders[5].setup(Figure.Role.KEEPER, bowl_team["color"], bowl_team["trim"], _skin_for(kp["name"]))
	# Reset (not append): the old innings' two entries must not linger as stale / empty dicts.
	bat_state = [{"end": -1, "goal": 0, "speed": 6.5}, {"end": 1, "goal": 0, "speed": 6.5}]
	for k in 2:
		var b := Figure.new()
		add_child(b)
		b.setup(Figure.Role.BATTER, bat_team["color"], bat_team["trim"])
		batters.append(b)
	hud.set_teams(Game.teams, Game.batting_side())
	_inn_deliveries = 0
	_sim_offered = false
	_queued_sim = ""
	_wicket_ball = false
	hud.set_compass_visible(-1)
	if Game.current == 0:
		hud.show_banner("%s  v  %s" % [Game.teams[0]["name"].to_upper(), Game.teams[1]["name"].to_upper()],
			Color(1, 0.9, 0.3), 2.5, "%s bat first  -  %d overs" % [inn.batting["name"], inn.overs_limit])
	else:
		hud.show_banner("SECOND INNINGS", Color(1, 0.9, 0.3), 2.5,
			"%s need %d to win" % [inn.batting["name"], inn.target])
	_set_state(S.INTRO)


func _skin_for(name: String) -> Color:
	var h := name.hash()
	var tones := [Color(0.95, 0.78, 0.62), Color(0.85, 0.66, 0.5), Color(0.68, 0.5, 0.36),
		Color(0.5, 0.36, 0.25), Color(0.36, 0.25, 0.18)]
	return tones[absi(h) % tones.size()]


func _set_state(s: int) -> void:
	state = s
	state_t = 0.0


# ---------------------------------------------------------------- main loop

func _process(delta: float) -> void:
	fast_forward = Input.is_action_pressed("fast_forward") or Game.autotest
	if Game.autotest:
		delta = 1.0 / 30.0
	state_t += delta
	if _queued_sim != "":
		if state != S.IN_PLAY:
			var k := _queued_sim
			_queued_sim = ""
			_run_sim(k)
			return
		elif not _queued_banner:
			_queued_banner = true
			hud.show_banner("SIMULATING", Color(0.8, 0.9, 1.0), 1.2, "after this ball")
	if Input.is_action_just_pressed("scorecard"):
		hud.toggle_scorecard(Game.innings, Game.current)
	if hud.overlay_kind == "scorecard":
		_scorecard_frame = Engine.get_process_frames()
	match state:
		S.INTRO:
			_cam_wide(delta)
			if state_t > (2.6 if not fast_forward else 0.3):
				if _should_offer_sim_choice():
					_offer_sim_choice()
				else:
					_new_ball()
		S.PRE_BALL:
			_update_pre_ball(delta)
		S.RUNUP:
			_update_runup(delta)
		S.DELIVERY:
			_update_delivery(delta)
		S.IN_PLAY:
			_update_in_play(delta)
		S.DEAD:
			# Wicket: hold the close-up for the whole dead ball (returning to the ball-follow camera for the
			# last half second showed bare outfield after stumpings / bowled balls).
			if _wicket_ball and bowler_i >= 0 and not Game.autotest:
				if _closeup_cut:
					_closeup_cut = false
					rig.cut()
				# Side-on from -X, so the non-striker (+X) isn't between camera and bowler.
				rig.close_up(delta, fielders[bowler_i].position, Vector3(-1.0, 0, -0.45))
			else:
				_cam_follow(delta, ball_mesh.position, 0.6)
			if state_t > (2.0 if not fast_forward else 0.25):
				_after_ball()
		S.OVER_BREAK:
			_cam_wide(delta)
			_ensure_overlay_focus()
			# Watchdog: the choice overlay went away without a pick (should not happen): ask again.
			if hud.overlay_kind != "choice" and state_t > 1.0:
				if _pending_choice == "sim":
					_new_ball()
				else:
					_open_bowler_choice()
		S.INNINGS_BREAK:
			_cam_wide(delta)
			_ensure_overlay_focus()
			if Game.autotest and state_t > 0.5:
				_on_innings_break_done()
			elif hud.overlay_kind != "break" and state_t > 1.0:
				_set_state(S.INNINGS_BREAK)
				hud.show_innings_break(Game.innings, func(): _on_innings_break_done())
		S.MATCH_OVER:
			_cam_wide(delta)
			if Game.autotest and state_t > 0.5:
				_autotest_match_done()
	hud.update_live(inn, _striker_name(), _non_striker_name(), _bowler_name())
	hud.update_radar(fielders, ball_mesh.position, batters, state == S.IN_PLAY)


## Pause is event-driven (not polled in _process): the Esc/Start press that closes the pause menu is
## marked handled there, so it can't re-open the menu on the frame the tree un-pauses.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not event.is_echo() and _pause():
		get_viewport().set_input_as_handled()


func _pause() -> bool:
	if state == S.MATCH_OVER or get_tree().paused or pause_menu == null:
		return false
	pause_menu.open()
	return true


func _striker_name() -> String:
	return Teams.short_name(inn.striker_player()["name"])


func _non_striker_name() -> String:
	return Teams.short_name(inn.non_striker_player()["name"])


func _bowler_name() -> String:
	return "" if inn.bowler < 0 else Teams.short_name(inn.bowler_player()["name"])


# ---------------------------------------------------------------- new ball

func _new_ball() -> void:
	if inn.finished:
		_end_innings()
		return
	if inn.bowler < 0 or _needs_new_bowler:
		_needs_new_bowler = false
		if Game.is_human_bowling() and not Game.autotest:
			_open_bowler_choice()
			return
		inn.set_bowler(AI.choose_bowler(inn, rng))
		hud.show_banner("NEW OVER", Color(0.8, 0.9, 1.0), 1.4, "%s to bowl" % inn.bowler_player()["name"])
	_reset_for_ball()


var _needs_new_bowler := false


var _scorecard_frame := -10  # last frame the scorecard overlay was open (its closing B must not send batters back)
var _pending_choice := ""     # "bowler" / "sim": which choice overlay OVER_BREAK is waiting on


func _open_bowler_choice() -> void:
	_set_state(S.OVER_BREAK)
	_pending_choice = "bowler"
	var opts: Array = []
	var ids: Array = []
	# Best bowler first, so the focused option (a quick A/J press) is a front-line bowler.
	var elig: Array = inn.eligible_bowlers().duplicate()
	var plist: Array = inn.bowling["players"]
	elig.sort_custom(func(a, b): return int(plist[a]["bowl"]) > int(plist[b]["bowl"]))
	for i in elig:
		var p: Dictionary = inn.bowling["players"][i]
		var card: Dictionary = inn.bowl_cards.get(i, {})
		var fig := ""
		if card.size() > 0:
			fig = "  %s-%d-%d" % [inn.overs_text(card["balls"]), card["runs"], card["wickets"]]
		opts.append("%s  (%s %d)%s" % [p["name"], Del.style_label(p), p["bowl"], fig])
		ids.append(i)
	hud.show_choice("Choose your bowler", opts, func(k: int):
		inn.set_bowler(ids[k])
		Sfx.play("select")
		_reset_for_ball())


## An overlay opened from another overlay's button callback (e.g. "Simulate the CPU's innings" -> innings
## break) could come up with no focused button, so the first J/A press only focused it. Focus its first button.
func _ensure_overlay_focus() -> void:
	if state_t < 0.05 or get_viewport().gui_get_focus_owner() != null or pause_menu.root.visible:
		return
	if hud.overlay_kind != "choice" and hud.overlay_kind != "break":
		return
	var b := _first_button_in(hud.overlay)
	if b != null:
		b.grab_focus()


func _first_button_in(n: Node) -> Button:
	for c in n.get_children():
		if c is Button and (c as Button).is_visible_in_tree():
			return c
		var r := _first_button_in(c)
		if r != null:
			return r
	return null


func _reset_for_ball() -> void:
	speed_scale = Game.ball_speed_scale()
	var bowler_player: Dictionary = inn.bowler_player()
	var style: String = bowler_player["style"]
	var spin := AI.is_spin(style)
	prof = Del.profile(bowler_player)
	var field: Array = _field_layout(spin)
	# The field, line of attack and stance all mirror when a left-hander takes strike.
	bat_side = -1.0 if inn.striker_player().get("left", false) else 1.0
	hud.set_striker_left(bat_side < 0.0)
	_place_square_leg_umpire()
	_choose_side()
	# Assign fielders
	var k := 0
	bowler_i = inn.bowler
	for i in fielders.size():
		var f: Figure = fielders[i]
		var fd: Dictionary = fielder_data[i]
		fd["bowler"] = i == bowler_i
		f.speed = fd["speed"]     # the bowler's run-up / follow-through speeds must not stick to them
		var home := Vector3.ZERO
		f.left_handed = i == bowler_i and prof["left_arm"]
		if i == bowler_i:
			f.bowl_action = prof["action"]
			f.bowl_spin = spin
			home = _runup_start()
			fd["pos_name"] = "Bowler"
			f.set_target(home)
			f.position = home
			f.look_toward(Vector3(-0.3, 0, -10))
		elif i == keeper_i:
			home = Vector3(-0.5 * bat_side, 0, -BP.STUMPS_Z - (10.0 if not spin else 0.9))
			fd["pos_name"] = "Keeper"
			f.position = home
			f.set_target(home)
			f.look_toward(Vector3(0, 0, 10))
		else:
			var slot: Array = field[k % field.size()]
			k += 1
			home = _slot_home(slot)
			fd["pos_name"] = slot[0]
			f.position = _walk_in_from(home)
			f.set_target(f.position)
			f.look_toward(Vector3(0, 0, -BP.STUMPS_Z))
		fd["home"] = home
		f.visible = true
	# Batters
	batters[0].set_meta("slot", inn.striker)
	batters[1].set_meta("slot", inn.non_striker)
	batters[0].left_handed = bat_side < 0.0
	batters[1].left_handed = inn.non_striker_player().get("left", false)
	batters[0].position = Vector3(0.3 * bat_side, 0, -BP.CREASE_Z + 0.15)   # guard taken just in front of the crease (contact point is BP.CONTACT_Z)
	batters[0].set_target(batters[0].position)
	batters[0].look_toward(Vector3(0.3 * bat_side, 0, 10))
	# non-striker backing up, wide on the +X side so they stay out of the middle of the delivery view
	batters[1].position = Vector3(NS_X, 0, BP.CREASE_Z - 1.0)
	batters[1].set_target(batters[1].position)
	batters[1].look_toward(Vector3(NS_X, 0, -10))
	var sp_a: float = 6.2 + inn.striker_player()["bat"] / 100.0 * 1.2
	var sp_b: float = 6.2 + inn.non_striker_player()["bat"] / 100.0 * 1.2
	batters[0].speed = sp_a
	batters[1].speed = sp_b
	bat_state = [{"end": -1, "goal": 0, "speed": sp_a}, {"end": 1, "goal": 0, "speed": sp_b}]
	_reset_stumps()
	for f in fielders:
		f.set_ready(false)
	for b in batters:
		b.look_point = null
		b.backlift(false)
	if ball_fx != null:
		ball_fx.clear()
	# Delivery defaults
	ball_mesh.visible = false
	ball_shadow.visible = false
	marker.visible = false
	aim_line.visible = false
	dust.visible = false
	shot_input = {}
	ai_shot = {}
	contact_done = false
	ball_passed = false
	hud.radar_aim = NAN
	_leave_anim = false
	_lined_up = false
	no_ball = false
	accuracy = -1.0
	meter_active = false
	holder = -1
	throw_info = {}
	touched_by = -1
	chaser = -1
	chase_delay = {}
	_dived = {}
	_still_t = 0.0
	_still_replanned = false
	_run_buffer_t = -1.0
	_overthrow = false
	runs_done = 0
	run_queued = false
	airborne = true
	outcome = {}
	fielding_human_choice = 0
	_throw_pref = 0
	# Spinners walk / jog in over a short approach; medium pacers come off a few paces less.
	runup_time = 1.25 if spin else lerpf(1.3, 1.5, clampf((float(prof["runup"]) - 7.6) / 2.7, 0.0, 1.0))
	var types: Array = prof["types"]
	if Game.is_human_bowling() and not Game.autotest:
		if _type_for != inn.bowler:
			_type_for = inn.bowler
			type_idx = 0      # a new bowler starts on their stock ball
		type_idx = clampi(type_idx, 0, types.size() - 1)
		mark_line = -0.15 * bat_side
		mark_length = Del.start_length(types[type_idx])
		marker.visible = true
	elif _sim_bowls():
		del_choice = HumanSim.bowl_choice(types, spin, rng)
		del_choice["line"] = float(del_choice["line"]) * bat_side
	else:
		del_choice = AI.choose_delivery(prof, inn, rng, {"left_bat": bat_side < 0.0, "round": round_wkt,
			"bat": inn.striker_player()["bat"], "recent": _recent.get(inn.bowler, [])})
	hud.hide_deliveries()
	path_guide.visible = false
	_guide_key = []
	hud.hide_meter()
	if inn.free_hit:
		hud.show_banner("FREE HIT", Color(1, 0.6, 0.2), 1.2)
	if _human_bats_now():
		hud.set_compass_visible(1)
	elif Game.is_human_batting():
		hud.set_compass_visible(0)
	else:
		hud.set_compass_visible(-1)
	rig.cut()
	_set_state(S.PRE_BALL)


var _type_for := -1   # the bowler type_idx was last chosen for


## Over or round the wicket for this ball. The human bowler's choice lasts until they change it or the bowler.
func _choose_side() -> void:
	if Game.is_human_bowling() and not Game.autotest:
		if _round_for != str(inn.bowler):
			_round_for = str(inn.bowler)
			_human_round = false
		round_wkt = _human_round
	else:
		round_wkt = AI.goes_round(prof, bat_side < 0.0, int(inn.legal_balls / 6.0), hash(inn.bowler_player()["name"]))
	_place_bowlers_umpire()


## The umpire stands on the far side of the stumps from the bowler's run-up.
func _place_bowlers_umpire() -> void:
	umpire.position = Vector3(-UMP_X * Del.body_side(prof, round_wkt), 0, BP.STUMPS_Z + 2.6)
	umpire.set_target(umpire.position)
	umpire.look_toward(Vector3(0, 0, -20))


func _runup_start() -> Vector3:
	return Vector3(0.75 * Del.body_side(prof, round_wkt), 0, BP.STUMPS_Z + float(prof["runup"]))


## Human bowler switched between over and round the wicket: walk across to the new mark.
func _switch_side() -> void:
	_human_round = not _human_round
	_choose_side()
	var f: Figure = fielders[bowler_i]
	f.position = _runup_start()
	f.set_target(f.position)
	f.look_toward(Vector3(0, 0, -10))
	fielder_data[bowler_i]["home"] = f.position


## Field for this ball: the human bowler's preset, else the automatic one (spin / death overs / pace).
func _field_layout(spin: bool) -> Array:
	var death: bool = inn.balls_remaining() <= max(6, int(inn.overs_limit * 6 * 0.2)) and not spin
	var auto: Array = FIELD_SPIN if spin else (FIELD_DEATH if death else FIELD_PACE)
	if not Game.is_human_bowling() or Game.autotest:
		return auto
	match field_preset:
		0:
			return FIELD_ATTACK_SPIN if spin else FIELD_ATTACK_PACE
		2:
			return FIELD_DEF_SPIN if spin else FIELD_DEF_PACE
	return auto


## Keeps the second umpire at square leg, whichever side that is for the batter on strike.
func _place_square_leg_umpire() -> void:
	umpire2.position = Vector3(24.0 * bat_side, 0, -BP.STUMPS_Z)
	umpire2.set_target(umpire2.position)
	umpire2.look_toward(Vector3(0, 0, -BP.STUMPS_Z))


func _slot_home(slot: Array) -> Vector3:
	var a := deg_to_rad(float(slot[1])) * bat_side
	var d: float = slot[2]
	var home := Vector3(sin(a) * d, 0, -BP.STUMPS_Z + cos(a) * d)
	var r := Vector2(home.x, home.z).length()
	if r > BP.BOUNDARY - 3.0:
		home = Vector3(home.x, 0, home.z) * ((BP.BOUNDARY - 3.0) / r)
	return home


## Human bowler changed the field preset between balls: fielders jog to their new spots.
func _apply_field_preset() -> void:
	var field: Array = _field_layout(AI.is_spin(inn.bowler_player()["style"]))
	var k := 0
	for i in fielders.size():
		if i == bowler_i or i == keeper_i:
			continue
		var slot: Array = field[k % field.size()]
		k += 1
		var home := _slot_home(slot)
		fielder_data[i]["home"] = home
		fielder_data[i]["pos_name"] = slot[0]
		fielders[i].set_target(home)
	hud.show_banner("FIELD: %s" % String(FIELD_PRESETS[field_preset]).to_upper(), Color(0.8, 0.9, 1.0), 1.2,
		["Catchers in, gaps on the rope", "The usual field", "Boundary riders out"][field_preset])


func _reset_stumps() -> void:
	# A skipped dead ball (hold F) can reach the next ball while the knock tweens still run: stop them first,
	# or they would finish after the reset and leave bails on the turf / stumps leaning for the next delivery.
	for t in _stump_tweens:
		if t != null and t.is_valid():
			t.kill()
	_stump_tweens.clear()
	for end_name in stumps:
		var g: Node3D = stumps[end_name]
		var rest: Array = stump_rest[end_name]
		var i := 0
		for c in g.get_children():
			c.position = rest[i][0]
			c.rotation = rest[i][1]
			i += 1


# ---------------------------------------------------------------- pre-ball / bowling input

func _update_pre_ball(delta: float) -> void:
	_cam_bowler(delta)
	var types: Array = prof["types"]
	if Game.is_human_bowling() and not Game.autotest:
		if Input.is_action_just_pressed("next_option"):
			_pick_type(type_idx + 1)
		if Input.is_action_just_pressed("prev_option"):
			_pick_type(type_idx - 1)
		if Input.is_action_just_pressed("run") and hud.overlay_kind == "":
			_switch_side()
			Sfx.play("blip")
		if Input.is_action_just_pressed("action_alt") and hud.overlay_kind == "":
			field_preset = [2, 0, 1][field_preset]   # Balanced -> Attacking -> Defensive -> Balanced
			Sfx.play("blip")
			_apply_field_preset()
		var aim: Vector2 = Controls.aim_vector()
		mark_line = clampf((mark_line + aim.x * 1.4 * delta) * bat_side, -1.3, 1.0) * bat_side
		mark_length = clampf(mark_length - aim.y * 6.0 * delta, -0.5, 11.0)
		_place_marker()
		_update_path_guide(types[type_idx])
		var names: Array = types.map(func(t: String) -> String: return Del.label(t, prof["left_arm"]))
		hud.show_deliveries(Del.style_label(inn.bowler_player()), names, type_idx, "%s the wicket" % ["Round" if round_wkt else "Over"])
		hud.set_delivery_info("%s  -  %s" % [names[type_idx], _length_name(mark_length)],
			Del.note(prof, types[type_idx], bat_side < 0.0))
		hud.set_prompts([Controls.prompt("aim", "Line & length"), Controls.prompt("options", "Delivery"),
			Controls.prompt("action_alt", "Field: %s" % FIELD_PRESETS[field_preset]), Controls.prompt("action_main", "Bowl")])
		if Input.is_action_just_pressed("action_main") and state_t > 0.2 and hud.overlay_kind == "":
			del_choice = {"type": types[type_idx], "line": mark_line, "length": mark_length}
			_start_runup()
	else:
		var batting_prompts: Array = []
		if Game.is_human_batting():
			batting_prompts = _batting_prompts()
			_update_aim_guide()
			_practice_swing()
		hud.set_prompts(batting_prompts)
		hud.set_delivery_info("%s  -  %s" % [inn.bowler_player()["name"], Del.style_label(inn.bowler_player())],
			"Round the wicket" if round_wkt else "Over the wicket")
		var wait := 1.2 if not fast_forward else 0.15
		if state_t > wait:
			_start_runup()


## Human bowler picked another delivery: the target jumps to a good length for it.
func _pick_type(i: int) -> void:
	var types: Array = prof["types"]
	type_idx = posmod(i, types.size())
	mark_length = Del.start_length(types[type_idx])
	Sfx.play("blip")


func _batting_prompts() -> Array:
	return [Controls.prompt("aim", "Aim"), Controls.prompt("shot_normal", "Normal"),
		Controls.prompt("shot_loft", "Loft"), Controls.prompt("shot_defend", "Defend")]


func _length_name(l: float) -> String:
	if l < 0.0:
		return "Full toss"
	if l < 1.8:
		return "Yorker"
	if l < 4.0:
		return "Full"
	if l < 7.0:
		return "Good length"
	if l < 9.0:
		return "Short"
	return "Bouncer"


func _place_marker() -> void:
	var tz := -BP.STUMPS_Z + maxf(mark_length, 0.0)
	marker.position = Vector3(Del.pitch_x(Del.release_point(prof, round_wkt), mark_line, tz), 0.05, tz)
	marker.visible = true


## Draws the chosen delivery's path along the ground while a human lines it up: a faint curve through the air,
## then a bright line from the pitch to the stumps showing which way it moves and how far.
func _update_path_guide(type_name: String) -> void:
	var key := [type_name, snappedf(mark_line, 0.005), snappedf(mark_length, 0.02), round_wkt, bat_side, inn.bowler]
	path_guide.visible = true
	if key == _guide_key:
		return
	_guide_key = key
	var s := Del.build(prof, type_name, mark_line, mark_length, 0.9, speed_scale, null, bat_side < 0.0, round_wkt)
	var p := BP.delivery_path(s)
	var im: ImmediateMesh = path_guide.mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 0.06
	var t := 0.0
	var n := 0
	var end_t: float = p["t_stumps"] if p["t_stumps"] > 0.0 else 1.0
	while t < end_t - 0.005:
		var pitched: bool = t >= float(p["t_bounce"]) and not s["full_toss"]
		var next := t + step
		if not pitched and next > float(p["t_bounce"]) and not s["full_toss"]:
			next = float(p["t_bounce"])     # start the solid line exactly where it pitches
		if pitched or n % 2 == 0:       # dashes in the air, a solid line off the pitch
			var a := BP.path_at(p, t)
			var b := BP.path_at(p, minf(next, end_t))
			var w := 0.06 if pitched else 0.028
			im.surface_set_color(Color(1.0, 0.45, 0.1, 0.95) if pitched else Color(1.0, 1.0, 0.8, 0.5))
			for v in [[a, -w], [a, w], [b, w], [a, -w], [b, w], [b, -w]]:
				im.surface_add_vertex(Vector3(v[0].x + v[1], 0.045, v[0].z))
		n += 1
		t = next
	im.surface_end()


## Fielders away from the bat start a couple of metres deep and walk in to their spot with the bowler.
func _walk_in_from(home: Vector3) -> Vector3:
	var away := home - Vector3(0, 0, -BP.STUMPS_Z)
	if away.length() < 18.0:
		return home
	var p := home + away.normalized() * WALK_IN
	return p if Vector2(p.x, p.z).length() < BP.BOUNDARY - 1.0 else home


func _start_runup() -> void:
	var f: Figure = fielders[bowler_i]
	var crease_spot := Del.crease_spot(prof, round_wkt)
	hud.hide_deliveries()
	path_guide.visible = false
	f.speed = maxf(2.5, f.position.distance_to(crease_spot) / runup_time)   # arrive at the crease on release
	f.set_target(crease_spot)
	if Game.is_human_bowling() and not Game.autotest:
		meter_active = true
		meter_v = 0.0
		meter_dir = 1.0
		hud.set_prompts([Controls.prompt("action_main", "Stop the meter in the green")])
	for i in fielders.size():
		if i != bowler_i:
			if i != keeper_i:
				var home: Vector3 = fielder_data[i]["home"]
				var off: float = fielders[i].position.distance_to(home)
				if off > WALK_IN + 0.3:
					# Still jogging to a new field preset spot when the bowler set off: be in place for the ball.
					fielders[i].position = home
				elif off > 0.1:
					fielders[i].speed = off / (runup_time * 0.9)   # walk in with the bowler
				fielders[i].set_target(home)
			fielders[i].look_toward(Vector3(0, 0, -BP.STUMPS_Z))
			fielders[i].set_ready(true)
	_set_state(S.RUNUP)


func _update_runup(delta: float) -> void:
	_cam_bowler(delta)
	if meter_active:
		meter_v += meter_dir * delta * 1.8
		if meter_v >= 1.0:
			meter_v = 1.0
			meter_dir = -1.0
		elif meter_v <= 0.0:
			meter_v = 0.0
			meter_dir = 1.0
		hud.show_meter(meter_v, accuracy)
		if Input.is_action_just_pressed("action_main") and accuracy < 0.0:
			accuracy = clampf(1.0 - absf(meter_v - 0.75) / 0.75, 0.0, 1.0)
			accuracy = pow(accuracy, 0.6)
			meter_active = false
			hud.show_meter(meter_v, accuracy)
			hud.set_prompts([])   # the "Stop the meter" prompt is done with
	if Game.is_human_batting():
		_update_aim_guide()
		_practice_swing()
		hud.set_prompts(_batting_prompts())
	if state_t >= runup_time:
		if accuracy < 0.0:
			if Game.is_human_bowling() and not Game.autotest:
				accuracy = 0.25
			elif _sim_bowls():
				accuracy = del_choice.get("accuracy", 0.7)
			else:
				var bs: float = inn.bowler_player()["bowl"]
				var diff_k: float = [0.8, 0.95, 1.1][Game.difficulty] if Game.is_human_batting() else 1.0
				accuracy = clampf((0.55 + bs / 250.0) * diff_k + rng.randf_range(-0.15, 0.1), 0.2, 1.0)
		_release()


func _release() -> void:
	spec = Del.build(prof, del_choice["type"], del_choice["line"], del_choice["length"], accuracy, speed_scale, rng,
		bat_side < 0.0, round_wkt)
	spec["end_z"] = fielders[keeper_i].position.z + 0.5   # into the keeper's gloves
	# Overstepping: rare, but likely when the meter was badly missed.
	no_ball = (accuracy < 0.12 and rng.randf() < 0.6) or rng.randf() < 0.003
	path = BP.delivery_path(spec)
	t_del = 0.0
	# Find when the batting window closes and whether it would hit the stumps.
	t_close = path["t_stumps"] if path["t_stumps"] > 0.0 else 1.0
	var times: PackedFloat32Array = path["times"]
	var pts: PackedVector3Array = path["points"]
	for i in pts.size():
		if pts[i].z <= T_CLOSE_Z:
			t_close = times[i]
			break
	# Time-based late window so slow balls aren't unfairly long and quick ones not impossibly short.
	t_close = minf(t_close, path["t_contact"] + LATE_WINDOW)
	would_hit = false
	if path.has("at_stumps"):
		var s: Vector3 = path["at_stumps"]
		would_hit = absf(s.x) <= BP.STUMP_HALF_W and s.y <= BP.STUMP_H
	var f: Figure = fielders[bowler_i]
	f.play_bowl()
	batters[0].backlift(true)
	f.speed = 4.0
	f.set_target(_follow_spot())   # follow through, peeling off the line of the ball
	marker.visible = false
	hud.hide_meter()
	if Game.is_human_bowling() and not Game.autotest:
		hud.set_prompts([])   # meter never stopped: clear its prompt at release too
	hud.set_delivery_info("%s  %d km/h" % [Del.label(spec["type"], prof["left_arm"]), int(spec["kmh"])], "")
	ball_mesh.visible = true
	ball_shadow.visible = true
	ball_mesh.position = path["points"][0]
	Sfx.play("whoosh", -14.0)
	# Computer batting decides now.
	if not Game.is_human_batting() or Game.autotest:
		# In a right-hander's terms (+x = leg side), mirrored back below for a left-hander.
		var info := _ball_info()
		var bat_p: Dictionary = inn.striker_player()
		var aggr := AI.aggression(inn)
		var diff: int = Game.difficulty if Game.is_human_bowling() else -1   # -1: CPU v CPU, neutral
		ai_shot = AI.choose_shot(info, bat_p["bat"], aggr, diff, info["fielders"], rng, inn.free_hit)
		if _sim_bats():
			info["aggr"] = aggr
			ai_shot = HumanSim.bat_shot(info, rng)
		ai_shot["angle"] = float(ai_shot["angle"]) * bat_side   # (NAN = no direction stays NAN)
		ai_shot["press_t"] = path["t_contact"] + ai_shot["delta"]
	_aim_seen = Vector2.ZERO
	_aim_seen_t = -9.0
	# Easy / Normal: show where the ball will pitch, to help the player pick a shot. Hard: read it yourself.
	if _human_bats_now() and Game.difficulty < 2 and not spec["full_toss"]:
		marker.position = Vector3(path["bounce_point"].x, 0.05, path["bounce_point"].z)
		marker.visible = true
	_set_state(S.DELIVERY)


## Where the bowler ends up: off the pitch on their own side, inside the non-striker's running lane.
func _follow_spot() -> Vector3:
	return Vector3(-2.2, 0, 5.5) if Del.body_side(prof, round_wkt) < 0.0 else Vector3(1.5, 0, 4.4)


## The keeper shuffles across to the ball's line once it has pitched.
func _keeper_covers(delta: float) -> void:
	if t_del < float(path["t_bounce"]) * 0.7:
		return
	var k: Figure = fielders[keeper_i]
	var pts: PackedVector3Array = path["points"]
	k.position.x = move_toward(k.position.x, clampf(pts[pts.size() - 1].x, -1.6, 1.6), 3.2 * delta)
	k.set_target(k.position)


## What the computer batter sees, in a right-hander's terms (+x / + angle = the striker's leg side).
func _ball_info() -> Dictionary:
	var at: Vector3 = path.get("at_contact", path["points"][path["points"].size() - 1])
	return {"ball": Vector3(at.x * bat_side, at.y, at.z), "fielders": _fielder_angles(), "length": -1.0 if spec["full_toss"] else spec["length"],
		"t_contact": path["t_contact"], "t_stumps": path["t_stumps"], "would_hit_stumps": would_hit,
		"deviation": spec["deviation"] * bat_side, "kmh": spec["kmh"]}


## [angle, distance] of each fielder from the striker, + angle = the striker's leg side.
func _fielder_angles() -> Array:
	var out: Array = []
	var origin := Vector3(0, 0, -BP.STUMPS_Z)
	for i in fielders.size():
		if i == keeper_i:
			continue
		var p: Vector3 = fielder_data[i]["home"] - origin
		if i == bowler_i:
			p = _follow_spot() * Vector3(0.82, 1, 1) - origin   # the bowler in their follow-through
		out.append([rad_to_deg(atan2(p.x * bat_side, p.z)), Vector2(p.x, p.z).length()])
	return out


# ---------------------------------------------------------------- delivery in flight

func _update_delivery(delta: float) -> void:
	_cam_bowler(delta)
	var prev_t := t_del
	t_del += delta
	var pos := BP.path_at(path, t_del)
	ball_mesh.position = pos
	_shadow_at(pos)
	_keeper_covers(delta)
	if prev_t < path["t_bounce"] and t_del >= path["t_bounce"] and not spec["full_toss"]:
		Sfx.play("bounce", -6.0)
		_dust_at(path["bounce_point"])
		marker.visible = false
	# Batting input
	if Game.is_human_batting() and not Game.autotest:
		_update_aim_guide()
		# "Yes!" called any time after release: queued until the shot is played, then the batters set off
		# (dropped if the ball is left or missed). "Stop / Back" during the delivery cancels the call.
		if not Game.settings["auto_run"]:
			if Input.is_action_just_pressed("run") and _run_buffer_t < 0.0:
				_run_buffer_t = t_del
				hud.set_prompts(["YES! Run called", Controls.prompt("send_back", "Cancel run")] + _batting_prompts())
			elif Input.is_action_just_pressed("send_back") and _run_buffer_t >= 0.0 and _shot_button() == "":
				_run_buffer_t = -1.0
				hud.set_prompts(_batting_prompts())
		_read_aim()
		var button := _shot_button()
		if button != "" and shot_input.is_empty() and not contact_done:
			_player_swing(button)
		elif not shot_input.is_empty() and not contact_done:
			_aim_shot()      # the direction can still arrive while the bat is coming down
	elif shot_input.is_empty() and not ai_shot.is_empty():
		if ai_shot["shot"] != "leave" and t_del >= ai_shot["press_t"] - 0.12:
			shot_input = ai_shot.duplicate()
			_play_swing_for(shot_input)
		elif ai_shot["shot"] == "leave":
			shot_input = ai_shot.duplicate()
	if not _lined_up and t_del >= path["t_contact"] - LINE_UP_T and path.has("at_contact"):
		_lined_up = true
		batters[0].line_up(path["at_contact"], LINE_UP_T)
	# Computer leave: shoulder arms just before the ball arrives (no shot is resolved for a leave).
	if not _leave_anim and not shot_input.is_empty() and shot_input["shot"] == "leave" and not contact_done \
			and t_del >= path["t_contact"] - 0.3:
		_leave_anim = true
		batters[0].play_swing("leave", NAN, false, maxf(0.07, path["t_contact"] - t_del))
	# Resolve the shot at contact time
	if not contact_done and not shot_input.is_empty() and shot_input["shot"] != "leave":
		var press_t: float = shot_input["press_t"]
		var t_res: float = shot_input.get("t_res", maxf(press_t, path["t_contact"]))
		if (press_t <= t_close or shot_input.has("t_res")) and t_del >= t_res:
			contact_done = true
			_resolve_shot(t_res, press_t - path["t_contact"])
			if state != S.DELIVERY or not shot_input.has("t_res"):
				return
		elif press_t > t_close and not shot_input.has("t_res"):
			contact_done = true   # too late: a play-and-miss
			outcome["shot"] = {"kind": "late_miss", "contact": false}
	if t_del >= t_close and not ball_passed:
		ball_passed = true
		aim_line.visible = false
		if Game.is_human_batting():
			hud.set_compass_visible(0)
		# Play-and-miss shaving the off stump: the crowd gasps.
		var near := BP.path_at(path, t_close)
		var swung: bool = not shot_input.is_empty() and shot_input["shot"] != "leave"
		var missed: bool = outcome.has("shot") and not outcome["shot"].get("contact", false)
		var near_x := near.x * bat_side
		if swung and missed and not would_hit and near_x < -BP.STUMP_HALF_W and near_x > -0.45 and near.y < 1.2:
			Sfx.play("ooh", -8.0)
		if _check_pad():
			return
	if path["t_stumps"] > 0.0 and t_del >= path["t_stumps"] and not outcome.has("checked_stumps"):
		outcome["checked_stumps"] = true
		if would_hit:
			_bowled()
			return
	# Ball reaches the keeper
	var times: PackedFloat32Array = path["times"]
	if t_del >= times[times.size() - 1]:
		_keeper_takes()


## Starts the striker's swing with everything figure.gd needs passed explicitly (shot kind, intended
## direction, loft, seconds until the bat should meet the ball): figure.gd no longer reads match internals.
func _play_swing_for(si: Dictionary) -> void:
	var press_t: float = si.get("press_t", t_del)
	var ang: float = si.get("angle", NAN)
	var t_hit: float = si.get("t_res", maxf(press_t, path["t_contact"]))
	# A swing that misses doesn't bend to find the ball: the bat goes through early or late.
	var at = BP.path_at(path, t_hit) if si.get("reach", true) else null
	batters[0].play_swing(String(si["shot"]), ang, bool(si.get("loft", false)), maxf(0.0, t_hit - t_del), at)


var _aim_seen := Vector2.ZERO     # last direction the player held this ball, and when
var _aim_seen_t := -9.0


func _read_aim() -> void:
	var aim: Vector2 = Controls.aim_vector()
	if aim != Vector2.ZERO:
		# Letting go of one key of a diagonal a moment before the other keeps the diagonal.
		if not (t_del - _aim_seen_t < 0.06 and aim.length() <= 1.0 and _aim_seen.x != 0.0 and _aim_seen.y != 0.0 \
				and (aim.x == 0.0 or aim.y == 0.0) and aim.dot(_aim_seen) > 0.5):
			_aim_seen = aim
			_aim_seen_t = t_del


## The shot button pressed this frame: "normal", "loft", "defend" or "".
func _shot_button() -> String:
	for b in ["normal", "loft", "defend"]:
		if Input.is_action_just_pressed("shot_" + b):
			return b
	return ""


## Shot buttons before the ball is bowled play a practice swing, so a press is never met with nothing.
func _practice_swing() -> void:
	if not _human_bats_now() or hud.overlay_kind != "" or batters[0].is_busy():
		return
	var b := _shot_button()
	if b != "":
		batters[0].play_swing("defend" if b == "defend" else "attack", _aim_angle(Controls.aim_vector()), b == "loft", SWING_T)


## Puts the direction the player is holding (or has only just let go) into the shot.
func _aim_shot() -> void:
	var aim := _aim_seen if t_del - _aim_seen_t <= AIM_GRACE else Vector2.ZERO
	var a := _aim_angle(aim)
	if not is_nan(a):
		shot_input["angle"] = a
	batters[0].steer_swing(shot_input["angle"], shot_input["loft"])


func _aim_angle(aim: Vector2) -> float:
	var behind := bat_side
	if state == S.DELIVERY and path.has("at_contact") and path["at_contact"].x * bat_side < -0.3:
		behind = -bat_side       # straight down to a wide ball is a late cut, otherwise a leg glance
	return Shot.angle_from_aim(aim, behind)


## The player pressed a shot button. The bat starts down now and arrives SWING_T later; "press_t" is that
## arrival, which is what the timing is judged on. Every shot resolves after the press, never in the past.
func _player_swing(button: String) -> void:
	var kind := "defend" if button == "defend" else "attack"
	var tc: float = path["t_contact"]
	var arrive := t_del + SWING_T
	if arrive < tc - FALSE_START:
		# Much too soon: the batter has time to pick the bat up again and play properly.
		if not batters[0].is_busy():
			batters[0].play_swing(kind, _aim_angle(_aim_seen), button == "loft", SWING_T)
			hud.show_timing(arrive - tc, "miss", Shot.human_window(Game.difficulty, kind))
		return
	var hits := absf(arrive - tc) <= Shot.human_window(Game.difficulty, kind)
	shot_input = {"shot": kind, "loft": button == "loft", "angle": NAN, "press_t": arrive, "t_res": arrive, "reach": hits}
	if hits:
		# Early: met a little in front. Late: hurried, and met beside the body or even behind it.
		shot_input["t_res"] = clampf(arrive, tc - 0.015, tc + 0.03)
	_aim_shot()
	if hits:
		var square: bool = kind == "attack" and absf(shot_input["angle"]) > 55.0   # (NAN: false)
		if square:
			shot_input["t_res"] += SQUARE_LATER     # cuts and pulls are played level with the body
		shot_input["t_res"] = minf(maxf(t_del + 0.02, shot_input["t_res"]), path["t_stumps"] - 0.01)
	_play_swing_for(shot_input)
	hud.set_compass_visible(0)
	if not hits:
		# Judge a miss straight away, so a late one is reported before the ball reaches the stumps or keeper.
		contact_done = true
		_resolve_shot(t_del, arrive - tc)
		if ball_passed:
			shot_input["shot"] = "leave"     # swung after it had gone: counts as leaving it alone


var _lined_up := false        # the striker has started moving to the line of the ball
var _leave_anim := false      # the computer batter's leave animation has been played this ball


func _check_pad() -> bool:
	var at := BP.path_at(path, t_close)
	var at_x := at.x * bat_side   # + = the striker's leg side
	if at_x < PAD_X_MIN or at_x > PAD_X_MAX or at.y > 0.8:
		return false
	# A ball hitting the stumps often beats the pad too: then it's bowled, not lbw.
	if would_hit and rng.randf() < 0.5:
		return false
	# Ball hits the pad: does it hit the stumps?
	Sfx.play("block", -4.0)
	var pitched_outside_leg: bool = path["bounce_point"].x * bat_side > 0.3 and not spec["full_toss"]
	var hit_in_line := at_x <= 0.2
	ball_mesh.position = at
	if would_hit and not pitched_outside_leg and hit_in_line:
		Sfx.play("appeal")
		fielders[bowler_i].appeal()
		if keeper_i >= 0:
			fielders[keeper_i].appeal()
		# Plumb (pitched in line, struck in line, hitting middle below the bails) is given almost always;
		# marginal ones (clipping a stump, the bails, or pitched/struck on the edge of the line) stay a gamble.
		var at_st: Vector3 = path.get("at_stumps", at)
		var bp: Vector3 = path["bounce_point"]
		var plumb: bool = absf(at_st.x) < 0.075 and at_st.y < BP.STUMP_H - 0.12 \
				and absf(at.x) <= BP.STUMP_HALF_W and (spec["full_toss"] or absf(bp.x) <= BP.STUMP_HALF_W)
		var given := rng.randf() < (0.96 if plumb else 0.68)
		if given and not inn.free_hit:
			_finish_ball({"wicket": {"how": "lbw b %s" % _bowler_surname(), "slot": inn.striker, "kind": "lbw"}, "banner": "OUT!  LBW", "banner_col": Color(1, 0.3, 0.3)})
		else:
			Sfx.play("groan", -12.0)
			_finish_ball({"banner": "NOT OUT", "sub": "Free hit" if given else "The appeal is turned down",
				"banner_col": Color(0.8, 0.9, 1)})
		return true
	if would_hit or absf(at.x) < 0.3:
		Sfx.play("appeal", -6.0)
		fielders[bowler_i].appeal()
		Sfx.play("groan", -12.0)
		_finish_ball({"banner": "NOT OUT", "sub": "Going down leg" if pitched_outside_leg else "Hit outside the line",
			"banner_col": Color(0.8, 0.9, 1)})
		return true
	_finish_ball({})
	return true


func _bowled() -> void:
	Sfx.play("stumps")
	_knock_stumps("striker")
	ball_mesh.position = path["at_stumps"]
	if inn.free_hit:
		_finish_ball({"banner": "BOWLED  (free hit)", "banner_col": Color(1, 0.8, 0.3)})
		return
	_finish_ball({"wicket": {"how": "b %s" % _bowler_surname(), "slot": inn.striker, "kind": "bowled"}, "banner": "BOWLED!", "banner_col": Color(1, 0.3, 0.3)})


func _keeper_takes() -> void:
	var at: Vector3 = path.get("at_stumps", ball_mesh.position)
	Sfx.play("catch", -6.0)
	# Stumping: missed attacking shot to a spinner, keeper up.
	var spin := AI.is_spin(inn.bowler_player()["style"])
	var at_x := at.x * bat_side   # + = the striker's leg side
	var wide := at_x < -0.95 or at_x > 0.78 or at.y > 1.7
	if spin and not shot_input.is_empty() and shot_input["shot"] == "attack" and rng.randf() < 0.22 and not inn.free_hit:
		Sfx.play("stumps")
		_knock_stumps("striker")
		# Stumped off a wide still counts the wide (and isn't a legal ball).
		_finish_ball({"wicket": {"how": "st %s b %s" % [_keeper_surname(), _bowler_surname()], "slot": inn.striker, "kind": "stumped"},
			"wide": wide, "banner": "STUMPED!", "banner_col": Color(1, 0.3, 0.3)})
		return
	if wide:
		_finish_ball({"wide": true, "banner": "WIDE", "banner_col": Color(0.9, 0.9, 0.6)})
		return
	_finish_ball({})


func _resolve_shot(t_res: float, delta_t: float) -> void:
	var at := BP.path_at(path, t_res)
	var vel := BP.path_vel(path, t_res)
	var bat_p: Dictionary = inn.striker_player()
	var ctx := {"shot": shot_input["shot"], "loft": shot_input.get("loft", false),
		"angle": shot_input.get("angle", NAN), "delta": delta_t, "ball": at, "ball_vel": vel,
		"length": -1.0 if spec["full_toss"] else spec["length"], "deviation": spec["deviation"],
		"skill": bat_p["bat"], "left": bat_side < 0.0, "rng": rng}
	if Game.is_human_batting():
		ctx["assist"] = [0.4, 0.5, 0.85][clampi(Game.difficulty, 0, 2)]   # kinder to humans on Easy/Normal
		ctx["human"] = true
		ctx["difficulty"] = Game.difficulty
	var res := Shot.resolve(ctx)
	outcome["shot"] = res
	if Game.is_human_batting() and not Game.autotest:
		hud.show_timing(delta_t, res["kind"], Shot.human_window(Game.difficulty, shot_input["shot"]),
			Shot.shot_name(ctx["shot"], ctx["loft"], float(ctx["angle"]) * bat_side, at.y), String(res.get("why", "")))
	if not res["contact"]:
		return   # play and miss: the delivery carries on to the stumps / keeper
	aim_line.visible = false
	if res["played_on"]:
		Sfx.play("edge")
		if would_hit or rng.randf() < 0.6:
			Sfx.play("stumps")
			_knock_stumps("striker")
			if not inn.free_hit and not no_ball:   # free hit / no ball: not out, the ball stays live
				_finish_ball({"wicket": {"how": "b %s" % _bowler_surname(), "slot": inn.striker, "kind": "played on"},
					"banner": "PLAYED ON!", "banner_col": Color(1, 0.3, 0.3)})
				return
	match res["kind"]:
		"clean":
			if shot_input["shot"] == "defend":
				Sfx.play("block")
			else:
				# You can hear the middle of the bat: a full crack, against a dull knock for a mishit.
				var q: float = res["quality"]
				Sfx.play("bat", lerpf(-9.0, 1.5, clampf((q - 0.3) / 0.5, 0.0, 1.0)), lerpf(0.8, 1.05, q))
				if q > 0.75 and Game.is_human_batting():
					rig.shake(0.08)
		_:
			Sfx.play("edge")
	bstate = {"pos": at, "vel": res["vel"], "bounced": false}
	var hv: Vector3 = res["vel"]
	if Vector2(hv.x, hv.z).length() > 0.5:
		batters[0].shot_result(rad_to_deg(atan2(hv.x, hv.z)), hv.y > 3.0)   # follow-through points where it went
	airborne = res["vel"].y > -0.5
	play_t = 0.0
	_begin_in_play()


# ---------------------------------------------------------------- ball in play

func _begin_in_play() -> void:
	_set_state(S.IN_PLAY)
	_ooh_done = false
	for i in fielders.size():
		fielders[i].set_ready(false)
		fielders[i].speed = fielder_data[i]["speed"]   # bowler out of the follow-through jog
	hud.radar_aim = NAN
	hud.set_compass_visible(0 if Game.is_human_batting() else -1)
	var sres: Dictionary = outcome.get("shot", {})
	if airborne and shot_input.get("loft", false) and sres.get("kind", "") == "clean":
		Sfx.crowd_excite(0.35)
	# Bowler and keeper head for the stumps; everyone else waits for the chase plan.
	for i in fielders.size():
		chase_delay[i] = (0.3 if i != keeper_i else 0.15) * _react_k
	_plan_chase()
	_run_roll = rng.randf_range(-0.08, 0.15)
	_turned_back = false
	var nonhuman_running: bool = not Game.is_human_batting() or Game.settings["auto_run"] or Game.autotest
	if nonhuman_running:
		if _should_run():
			_start_run()
	elif _run_buffer_t >= 0.0:
		_start_run()
	hud.set_prompts(_in_play_prompts())


func _in_play_prompts() -> Array:
	var p: Array = []
	if Game.is_human_batting() and not Game.autotest:
		if not Game.settings["auto_run"]:   # automatic running: the human can't call runs
			p.append(Controls.prompt("run", "Run"))
			p.append(Controls.prompt("send_back", "Stop / Back"))
	elif Game.is_human_bowling() and not Game.autotest:
		p.append(Controls.prompt("action_main", "Throw: keeper's end"))
		p.append(Controls.prompt("action_alt", "Throw: bowler's end"))
	p.append(Controls.prompt("fast_forward", "Speed up"))
	return p


## Works out which fielder gets to the ball first and sends them there.
func _plan_chase() -> void:
	var samples := BP.predict(bstate, 9.0, 1.0 / 30.0)
	var best := -1
	var best_t := 1e9
	var best_pos := Vector3.ZERO
	for i in fielders.size():
		var f: Figure = fielders[i]
		var react: float = chase_delay.get(i, 0.3)
		var reach := 1.1
		for s in samples:
			var sp: Vector3 = s["pos"]
			if sp.y > 2.5:
				continue
			var d := Vector2(sp.x - f.position.x, sp.z - f.position.z).length()
			var t_need := react + maxf(0.0, d - reach) / f.speed
			if t_need <= s["t"] or s.has("stopped"):
				var tt: float = maxf(t_need, s["t"])
				if tt < best_t:
					best_t = tt
					best = i
					best_pos = sp
				break
			if s.has("boundary"):
				break
	# Nobody can stop it before the rope: send the nearest fielder after it anyway.
	if best < 0:
		var last: Vector3 = samples[samples.size() - 1]["pos"]
		var bd := 1e9
		for i in fielders.size():
			var d2: float = fielders[i].position.distance_to(Vector3(last.x, 0, last.z))
			if d2 < bd:
				bd = d2
				best = i
		best_pos = last
		best_t = bd / 6.5
	chaser = best
	_intercept_t = best_t
	_intercept_pos = best_pos
	for i in fielders.size():
		var f: Figure = fielders[i]
		if i == chaser:
			f.set_target(best_pos)
		elif i == keeper_i:
			f.set_target(Vector3(0.0, 0, -BP.STUMPS_Z - 0.8))
		elif i == bowler_i:
			f.set_target(Vector3(-0.3, 0, BP.STUMPS_Z + 0.8))
		else:
			# Back up: drift a few metres towards the ball's line.
			var home: Vector3 = fielder_data[i]["home"]
			var toward := (Vector3(best_pos.x, 0, best_pos.z) - home)
			if toward.length() < 22.0:
				f.set_target(home + toward.normalized() * minf(4.0, toward.length() * 0.3))
			else:
				f.set_target(home)


var _intercept_t := 0.0
var _overthrow := false       # the ball is loose again after a throw nobody took at the stumps
var _run_buffer_t := -1.0     # human pressed Run during the delivery (buffered until the shot is played)
var _run_pad := float(OS.get_environment("CK_RUN_PAD")) if OS.has_environment("CK_RUN_PAD") else 0.1   # safety cushion (s)
var _react_k := float(OS.get_environment("CK_REACT_K")) if OS.has_environment("CK_REACT_K") else 1.0   # harness knob
var _third_run_margin := float(OS.get_environment("CK_RUN3")) if OS.has_environment("CK_RUN3") else 1.3   # extra cushion (s) for a 3rd run
var _run_roll := 0.0         # this ball's random part of the CPU's run judgement (rolled once, not per frame)
var _turned_back := false     # batters were sent back this ball: no fresh call for a run
var _still_t := 0.0           # how long a loose ball has sat still (stuck-ball watchdog)
var _still_replanned := false
var _dived := {}              # fielders who have already dived this ball
var _intercept_pos := Vector3.ZERO


func _update_in_play(delta: float) -> void:
	play_t += delta
	for k in chase_delay.keys():
		chase_delay[k] = maxf(0.0, chase_delay[k] - delta)
	_update_running(delta)
	if state != S.IN_PLAY:
		return
	if holder >= 0:
		_update_holding(delta)
	elif not throw_info.is_empty():
		_update_throw(delta)
	else:
		if Game.is_human_bowling() and not Game.autotest:
			if Input.is_action_just_pressed("action_main"):
				_throw_pref = -1
				_throw_pref_t = play_t
			elif Input.is_action_just_pressed("action_alt"):
				_throw_pref = 1
				_throw_pref_t = play_t
		_update_free_ball(delta)
	if state != S.IN_PLAY:
		return
	_cam_follow(delta, ball_mesh.position, 1.0)
	for b in batters:
		b.look_point = ball_mesh.position
	if play_t > 30.0:
		_stat("timeouts")
		_finish_ball({"runs": runs_done})


func _update_free_ball(delta: float) -> void:
	var steps := maxi(1, int(ceil(delta / (1.0 / 240.0))))
	var dt := delta / steps
	for n in steps:
		bstate["bounce_event"] = false
		BP.step(bstate, dt)
		# A ball that starts on the turf (dug out of the blockhole) rolls without a bounce event: grounded.
		if airborne and bstate["pos"].y <= BP.R + 0.002 and bstate["vel"].y <= 0.0:
			airborne = false
		if bstate["bounce_event"] or (bstate["bounced"] and airborne):
			if airborne:
				airborne = false
			if bstate["bounce_event"]:
				var bp: Vector3 = bstate["pos"]
				if absf(bp.x) < 1.6 and absf(bp.z) < 11.0:
					Sfx.play("bounce", -10.0)
				else:
					Sfx.play("bounce_grass", -6.0)
				if not _ooh_done and play_t > 0.6 and _near_miss_fielder(bp):
					_ooh_done = true
					Sfx.play("ooh", -8.0)
		var pos: Vector3 = bstate["pos"]
		if BP.beyond_boundary(pos):
			ball_mesh.position = pos
			_boundary()
			return
		if _try_field(pos):
			return
	ball_mesh.position = bstate["pos"]
	_shadow_at(bstate["pos"])
	if airborne:
		var bpos: Vector3 = bstate["pos"]
		if Vector2(bpos.x, bpos.z).length() > 45.0 and bpos.y > 1.0:
			Sfx.crowd_excite(0.55)
	# Keep the chaser heading for the ball once it has nearly stopped.
	var v: Vector3 = bstate["vel"]
	if chaser >= 0:
		var f: Figure = fielders[chaser]
		if v.length() < 4.0 or play_t > _intercept_t + 0.3:
			f.set_target(bstate["pos"])
	# Watchdog: a ball sitting still that nobody picks up (stuck chaser, odd geometry).
	if v.length() < 0.5 and bstate["pos"].y < 0.3:
		_still_t += delta
		if _still_t > 2.5 and not _still_replanned:
			_still_replanned = true
			_stat("stuck_ball_replans")
			if OS.has_environment("CK_DEBUG_STUCK"):
				var cp: Vector3 = fielders[chaser].position if chaser >= 0 else Vector3.ZERO
				print("STUCK spd %.2f moving %s dived %s ball %s chaser %d at %s target %s delay %s touched %d airborne %s play_t %.1f runs %d running %s" % [
					fielders[chaser].speed, str(fielders[chaser].moving), str(_dived.has(chaser)), str(bstate["pos"]), chaser, str(cp), str(fielders[chaser].get("target") if chaser >= 0 else null),
					str(chase_delay.get(chaser, -1)), touched_by, str(airborne), play_t, runs_done, str(_anyone_running())])
			_plan_chase()
		elif _still_t > 5.0:
			var near := -1
			var nd := 1e9
			for i in fielders.size():
				var d: float = fielders[i].position.distance_to(Vector3(bstate["pos"].x, 0, bstate["pos"].z))
				if d < nd:
					nd = d
					near = i
			if near >= 0:
				fielders[near].position = Vector3(bstate["pos"].x, 0, bstate["pos"].z) + Vector3(0.4, 0, 0)
				_gather(near)
	else:
		_still_t = 0.0


func _try_field(pos: Vector3) -> bool:
	if pos.y > 2.6:
		return false
	for i in fielders.size():
		if chase_delay.get(i, 0.0) > 0.0 or i == touched_by and play_t < 0.6:
			continue
		var f: Figure = fielders[i]
		var d := Vector2(pos.x - f.position.x, pos.z - f.position.z).length()
		var reach := 1.0 if i != keeper_i else 1.25
		if play_t < 0.6 and i != keeper_i:
			reach = 0.55 if i == bowler_i else 0.75   # reflex range: no time to move for a ball fired at you
		var v: Vector3 = bstate["vel"]
		var sp := v.length()
		var diving := false
		if d > reach:
			# Just out of reach and now moving away: a full-length dive.
			if d > reach + 1.5 or pos.y > 1.9 or _dived.has(i) or play_t < 0.45 or sp < 8.0 or (i != chaser and sp < 12.0):
				continue
			var away := Vector2(v.x, v.z).dot(Vector2(f.position.x - pos.x, f.position.z - pos.z)) <= 0.0
			if not away:
				continue
			_dived[i] = true
			var rel := f.to_local(pos)
			f.play_dive(signf(rel.x) if absf(rel.x) > 0.8 else 0.0)
			_stat("dives")
			chase_delay[i] = 0.8     # time to get back up
			if rng.randf() > (0.42 if not airborne else 0.3) * (0.7 + 0.3 * fielder_data[i]["skill"] / 100.0):
				continue             # dived and missed it
			diving = true
		if airborne and pos.y > 0.12:
			# Catch chance: hard when the ball is fast or arrives before you can react.
			var p := 0.96 - maxf(0.0, sp - 11.0) * 0.035
			if play_t < 0.8:
				p *= lerpf(0.12, 1.0, play_t / 0.8)
			if not f.arrived(0.6):
				p -= 0.1
			if pos.y > 2.1 or pos.y < 0.3:
				p -= 0.15
			if diving:
				p *= 0.55                  # full stretch: a screamer if it sticks
			if i == bowler_i and play_t < 1.0:
				p *= 0.7                   # caught off balance in the follow-through
			p *= 0.85 + 0.15 * fielder_data[i]["skill"] / 100.0
			if Game.is_human_batting():
				p *= [0.82, 0.93, 1.0][clampi(Game.difficulty, 0, 2)]   # CPU fielders drop more on Easy/Normal
			p = clampf(p, 0.1, 0.97)
			if rng.randf() < p:
				_caught(i)
				return true
			# Dropped (only a real "drop" if it was a fair chance; otherwise just a hand on it)
			Sfx.play("catch", -4.0)
			if p >= 0.4:
				_stat("dropped")
				Sfx.play("groan", -5.0)
				hud.show_banner("DROPPED!", Color(1, 0.8, 0.4), 1.2)
			bstate["vel"] = Vector3(rng.randf_range(-3, 3), rng.randf_range(0.5, 2.0), rng.randf_range(-3, 3))
			airborne = false
			touched_by = i
			chase_delay[i] = 0.5
			_plan_chase()
			return false
		# Ground fielding
		if sp > 20.0 and rng.randf() < 0.25 or rng.randf() < 0.025:
			# Misfield: the ball squirts on, slowed.
			_stat("misfields")
			bstate["vel"] = v * rng.randf_range(0.25, 0.5)
			touched_by = i
			chase_delay[i] = 0.6
			f.play_dive()
			_plan_chase()
			return false
		_gather(i)
		if diving:
			hold_t = -0.45          # still getting up off the turf
		return true
	return false


func _caught(i: int) -> void:
	Sfx.play("catch")
	var f: Figure = fielders[i]
	holder = i
	ball_mesh.position = f.position + Vector3(0, 1.2, 0)
	var name_f: String = _surname(inn.bowling["players"][fielder_data[i]["player"]]["name"])
	if inn.free_hit or no_ball:
		# Not out: the runs already completed still count (the no ball adds its extra in _finish_ball).
		_finish_ball({"runs": runs_done, "banner": "CAUGHT  (%s)" % ("free hit" if inn.free_hit else "no ball"),
			"banner_col": Color(1, 0.8, 0.3)})
		return
	var how := "c & b %s" % _bowler_surname() if i == bowler_i else "c %s b %s" % [name_f, _bowler_surname()]
	var kind := "caught behind" if i == keeper_i else ("caught & bowled" if i == bowler_i else "caught")
	_finish_ball({"wicket": {"how": how, "slot": batters[0].get_meta("slot"), "new_on_strike": true, "kind": kind},
		"runs": 0, "banner": "CAUGHT!", "sub": "by %s (%s)" % [name_f, fielder_data[i]["pos_name"]],
		"banner_col": Color(1, 0.3, 0.3)})


func _gather(i: int) -> void:
	holder = i
	hold_t = 0.0
	Sfx.play("catch", -10.0)
	var f: Figure = fielders[i]
	f.set_target(f.position)
	bstate["vel"] = Vector3.ZERO
	# A throw button pressed just before the pick-up counts (feels better than a dropped press).
	fielding_human_choice = _throw_pref if play_t - _throw_pref_t < 0.45 else 0
	_throw_pref = 0


func _update_holding(delta: float) -> void:
	hold_t += delta
	var f: Figure = fielders[holder]
	ball_mesh.position = f.position + Vector3(0, 1.1, 0)
	_shadow_at(ball_mesh.position)
	var at_end := _fielder_end(holder)
	# Keeper / bowler standing at the stumps with the ball
	if at_end != 0:
		var danger := _batter_heading_to(at_end)
		if danger >= 0 and not _batter_safe(danger) and hold_t > 0.15:
			_run_out(danger, at_end, holder)
			return
		var other := _batter_heading_to(-at_end)
		if other >= 0 and not _batter_safe(other) and hold_t > 0.2:
			var t_left := _batter_time_left(other)
			if t_left > 0.75:
				_throw_to(-at_end)
				return
		if not _anyone_running() and hold_t > 0.25:
			_finish_ball({"runs": runs_done})
		return
	# Out in the field: decide where to throw.
	var wait := FIELD_HOLD
	if Game.is_human_bowling() and not Game.autotest:
		wait = 0.6     # time for the player to pick an end before the fielder throws to the best one
		if Input.is_action_just_pressed("action_main"):
			fielding_human_choice = -1
		elif Input.is_action_just_pressed("action_alt"):
			fielding_human_choice = 1
		if fielding_human_choice != 0 and hold_t >= 0.05:
			_throw_to(fielding_human_choice)
			return
	if hold_t >= wait:
		_throw_to(_best_throw_end())


func _fielder_end(i: int) -> int:
	var p: Vector3 = fielders[i].position
	if Vector2(p.x, p.z + BP.STUMPS_Z).length() < 2.0:
		return -1
	if Vector2(p.x, p.z - BP.STUMPS_Z).length() < 2.0:
		return 1
	return 0


func _best_throw_end() -> int:
	var from: Vector3 = fielders[holder].position
	var best := -1
	var best_margin := -1e9
	for e in [-1, 1]:
		var b := _batter_heading_to(e)
		if b < 0 or _batter_safe(b):
			continue
		var t_ball := from.distance_to(Vector3(0, 0, e * BP.STUMPS_Z)) / THROW_SPEED
		var margin := _batter_time_left(b) - t_ball
		if margin > best_margin:
			best_margin = margin
			best = e
	if best_margin == -1e9:
		# Nobody running: return it to the nearer end's keeper/bowler.
		best = -1 if from.z < 6.0 else 1
	return best


func _throw_to(end: int) -> void:
	var from: Vector3 = fielders[holder].position + Vector3(0, 1.8, 0)
	var to := Vector3(0.0, 0.9, end * (BP.STUMPS_Z + 0.4))
	var dist := from.distance_to(to)
	var T := maxf(0.25, dist / THROW_SPEED)
	var vel := (to - from) / T + Vector3(0, 0.5 * BP.G * T, 0)
	var receiver := _receiver_for(end, holder)
	throw_info = {"from": from, "vel": vel, "t": 0.0, "T": T, "end": end, "dist": dist, "receiver": receiver,
		"thrower": holder}
	fielders[holder].look_toward(to)
	fielders[holder].play_throw()
	if _batter_heading_to(end) >= 0 and not _batter_safe(_batter_heading_to(end)):
		Sfx.crowd_excite(0.5)
	holder = -1
	Sfx.play("throw", -6.0)
	fielders[receiver].set_target(Vector3(0.0, 0, end * (BP.STUMPS_Z + 0.8)))
	# The nearest spare fielder backs up behind the stumps at that end.
	var back_pos := Vector3(rng.randf_range(-2.0, 2.0), 0, end * (BP.STUMPS_Z + 9.0))
	var backer := -1
	var bd := 1e9
	for i in fielders.size():
		if i == receiver or i == keeper_i or i == bowler_i or i == chaser \
				or fielders[i].position.distance_to(Vector3(from.x, 0, from.z)) < 1.5:   # not the thrower
			continue
		var dd: float = fielders[i].position.distance_to(back_pos)
		if dd < bd:
			bd = dd
			backer = i
	if backer >= 0 and bd < 30.0:
		fielders[backer].set_target(back_pos)


func _update_throw(delta: float) -> void:
	throw_info["t"] += delta
	var t: float = throw_info["t"]
	var p: Vector3 = throw_info["from"] + throw_info["vel"] * t - Vector3(0, 0.5 * BP.G * t * t, 0)
	ball_mesh.position = p
	_shadow_at(p)
	if t >= throw_info["T"]:
		var end: int = throw_info["end"]
		var receiver: int = throw_info.get("receiver", keeper_i if end == -1 else bowler_i)
		var danger := _batter_heading_to(end)
		# Direct hit? Likelier from close in; otherwise the receiver has to gather and break the wicket.
		var dist: float = throw_info["dist"]
		var p_direct := clampf(0.55 - dist * 0.012, 0.12, 0.5)
		if danger >= 0 and not _batter_safe(danger) and rng.randf() < p_direct:
			var thrower: int = throw_info.get("thrower", -1)
			throw_info = {}
			_run_out(danger, end, thrower)
			return
		var spot := Vector3(0.0, 0, end * (BP.STUMPS_Z + 0.8))
		if fielders[receiver].position.distance_to(spot) > 3.0:
			# Nobody at the stumps yet: the throw runs on past them (overthrows are on).
			var hv: Vector3 = throw_info["vel"]
			throw_info = {}
			bstate = {"pos": Vector3(0.0, BP.R, end * (BP.STUMPS_Z + 0.3)), "vel": Vector3(hv.x, 0.0, hv.z) * 0.35,
				"bounced": true, "bounce_event": false}
			airborne = false
			touched_by = -1
			_overthrow = true
			_plan_chase()
			return
		throw_info = {}
		# Receiver takes it at the stumps.
		fielders[receiver].position = spot
		fielders[receiver].set_target(fielders[receiver].position)
		holder = receiver
		hold_t = -rng.randf_range(0.15, 0.4)   # gathering a throw that missed the stumps
		Sfx.play("catch", -8.0)


## Who takes a throw at `end`: keeper (striker's end) or bowler, unless they are the thrower (e.g. the
## keeper chased a nick) or are far from the stumps; then the nearest other fielder runs in to the stumps.
func _receiver_for(end: int, thrower: int) -> int:
	var r := keeper_i if end == -1 else bowler_i
	var spot := Vector3(0, 0, end * BP.STUMPS_Z)
	if r != thrower and fielders[r].position.distance_to(spot) < 12.0:
		return r
	var best := -1
	var bd := 1e9
	for i in fielders.size():
		if i == thrower:
			continue
		var d: float = fielders[i].position.distance_to(spot)
		if d < bd:
			bd = d
			best = i
	return best if best >= 0 else r


# ---------------------------------------------------------------- running between the wickets

func _anyone_running() -> bool:
	for s in bat_state:
		if s["goal"] != 0:
			return true
	return false


## Index of the batter heading to `end` (or standing at it while not running), -1 if none running there.
func _batter_heading_to(end: int) -> int:
	for k in 2:
		if bat_state[k]["goal"] == end:
			return k
	return -1


func _batter_safe(k: int) -> bool:
	var s: Dictionary = bat_state[k]
	var z: float = batters[k].position.z
	var e: int = s["goal"] if s["goal"] != 0 else s["end"]
	return z * e >= BP.CREASE_Z - SAFE_REACH


func _batter_time_left(k: int) -> float:
	var s: Dictionary = bat_state[k]
	var e: int = s["goal"]
	if e == 0:
		return 0.0
	var remain := maxf(0.0, BP.CREASE_Z - SAFE_REACH - batters[k].position.z * e)
	return remain / s["speed"]


func _start_run() -> void:
	if _anyone_running() or state != S.IN_PLAY:
		return
	for k in 2:
		var s: Dictionary = bat_state[k]
		s["goal"] = -s["end"]
		var lane := (1.0 if k == 0 else -1.0) * bat_side
		batters[k].set_target(Vector3(lane * 0.9 + 0.3, 0, s["goal"] * (BP.CREASE_Z + 0.6)))


func _send_back() -> void:
	for k in 2:
		var s: Dictionary = bat_state[k]
		if s["goal"] == 0:
			continue
		var progress: float = (batters[k].position.z * s["goal"] + BP.CREASE_Z) / RUN_LEN
		if progress > 0.55:
			return
	for k in 2:
		var s: Dictionary = bat_state[k]
		if s["goal"] == 0:
			continue
		s["goal"] = s["end"]
		var lane := (1.0 if k == 0 else -1.0) * bat_side
		batters[k].set_target(Vector3(lane * 0.9 + 0.3, 0, s["goal"] * (BP.CREASE_Z + 0.6)))
	run_queued = false
	_turned_back = true


func _update_running(_delta: float) -> void:
	var human_runs: bool = Game.is_human_batting() and not Game.settings["auto_run"] and not Game.autotest
	# Computer batters keep watching a loose ball: a misfield or a ball that beats the fielder is a run.
	if not human_runs and not _turned_back and not _anyone_running() and holder < 0 and throw_info.is_empty() \
			and ((runs_done == 0 and play_t > 0.2 and play_t < 2.5) or _overthrow) and _should_run():
		_start_run()
	if human_runs:
		# Pad B both closes the scorecard (ui_cancel) and sends batters back: ignore run calls while the
		# scorecard is up and on the frame its closing press arrives.
		var calls_ok: bool = Engine.get_process_frames() - _scorecard_frame > 1
		if calls_ok and Input.is_action_just_pressed("run"):
			if _anyone_running():
				run_queued = true
			else:
				_start_run()
		if calls_ok and Input.is_action_just_pressed("send_back"):
			if _anyone_running():
				_send_back()
			run_queued = false
	if not _anyone_running():
		return
	var all_home := true
	for k in 2:
		var s: Dictionary = bat_state[k]
		if s["goal"] == 0:
			continue
		if batters[k].position.z * s["goal"] < BP.CREASE_Z + 0.4:
			all_home = false
	if all_home:
		var completed: bool = bat_state[0]["goal"] != bat_state[0]["end"]
		for k in 2:
			var s: Dictionary = bat_state[k]
			s["end"] = s["goal"]
			s["goal"] = 0
		if completed:
			runs_done += 1
			Sfx.play("blip", -14.0)
			# Winning run scored: the match ends right here.
			if inn.target > 0 and inn.runs + runs_done + (1 if no_ball else 0) >= inn.target:
				_finish_ball({"runs": runs_done, "banner": "%d RUN%s" % [runs_done, "" if runs_done == 1 else "S"],
					"banner_col": Color(0.9, 0.95, 1.0)})
				return
		# Another?
		if human_runs:
			if run_queued:
				run_queued = false
				_start_run()
		else:
			_run_roll = rng.randf_range(-0.08, 0.15)
			if _should_run():
				_start_run()
	elif not human_runs:
		# Computer batters: turn back if a throw is coming and they'd be short.
		if holder >= 0 or not throw_info.is_empty():
			for k in 2:
				if bat_state[k]["goal"] == 0:
					continue
				var progress: float = (batters[k].position.z * bat_state[k]["goal"] + BP.CREASE_Z) / RUN_LEN
				if progress < 0.3 and _ball_time_to(bat_state[k]["goal"]) < _batter_time_left(k) - 0.1:
					_send_back()
					break


func _ball_time_to(end: int) -> float:
	var target := Vector3(0, 0, end * BP.STUMPS_Z)
	if not throw_info.is_empty():
		if throw_info["end"] == end:
			return throw_info["T"] - throw_info["t"]
		return 9.0
	if holder >= 0:
		return maxf(0.0, FIELD_HOLD - hold_t) + fielders[holder].position.distance_to(target) / THROW_SPEED
	return 9.0


## Should the (computer) batters set off for a run now?
func _should_run() -> bool:
	if state != S.IN_PLAY:
		return false
	var run_t: float = (RUN_LEN - SAFE_REACH) / minf(bat_state[0]["speed"], bat_state[1]["speed"]) + _run_pad
	var aggr := AI.aggression(inn)
	var margin := 0.0 - aggr * 0.12 + _run_roll   # a little riskier when slogging / chasing
	if runs_done > 0:
		margin += 0.15     # turning for another: a bit more care
	if runs_done >= 2:
		# A third (or fourth) is only on when it's clearly safe: tired legs, and the deep fielder's pick-up
		# and throw on the run are quicker than the estimate assumes.
		margin += _third_run_margin + 0.4 * (runs_done - 2) + aggr * 0.1
	if inn.target > 0 and inn.runs_needed() - runs_done - (1 if no_ball else 0) <= 0:
		return false   # already won (a no ball's extra counts too): no need to run
	var t_ball := 0.0
	if holder >= 0:
		var from: Vector3 = fielders[holder].position
		# The fielder will throw to the nearer end: that's the throw the batters must beat.
		var far := minf(from.distance_to(Vector3(0, 0, -BP.STUMPS_Z)), from.distance_to(Vector3(0, 0, BP.STUMPS_Z)))
		t_ball = maxf(0.0, FIELD_HOLD - hold_t) + far / THROW_SPEED
		if _fielder_end(holder) != 0:
			return false
	elif not throw_info.is_empty():
		return false
	else:
		var remain := maxf(0.0, _intercept_t - play_t)
		var from2 := _intercept_pos
		var far2 := minf(from2.distance_to(Vector3(0, 0, -BP.STUMPS_Z)), from2.distance_to(Vector3(0, 0, BP.STUMPS_Z)))
		t_ball = remain + FIELD_HOLD + far2 / THROW_SPEED
	return run_t + margin < t_ball


## `by`: fielder who ran the batter out (the direct-hit thrower or whoever broke the wicket); -1 = the
## keeper / bowler at that end.
func _run_out(k: int, end: int, by: int = -1) -> void:
	Sfx.play("stumps")
	_knock_stumps("striker" if end == -1 else "bowler")
	var slot: int = batters[k].get_meta("slot")
	var survivor: int = batters[1 - k].get_meta("slot")
	if by < 0 or by >= fielder_data.size():
		by = keeper_i if end == -1 else bowler_i
	var fielder_name := _surname(inn.bowling["players"][fielder_data[by]["player"]]["name"])
	_finish_ball({"runs": runs_done, "wicket": {"how": "run out (%s)" % fielder_name, "slot": slot, "bowler_credit": false, "kind": "run out",
		"end": end, "survivor": survivor},
		"banner": "RUN OUT!", "banner_col": Color(1, 0.3, 0.3)})


func _boundary() -> void:
	var six := airborne
	Sfx.play("six" if six else "cheer", -1.0 if six else -2.0)
	rig.shake(0.25 if six else 0.12)
	if _overthrow:
		# Overthrows to the rope: four more on top of the runs already run (not a boundary hit).
		_finish_ball({"runs": runs_done + 4, "banner": "OVERTHROWS!", "sub": "%d runs" % (runs_done + 4),
			"banner_col": Color(0.4, 1.0, 0.5)})
		return
	_finish_ball({"runs": 6 if six else 4, "boundary": 6 if six else 4,
		"banner": "SIX!" if six else "FOUR!", "banner_col": Color(0.4, 1.0, 0.5)})


# ---------------------------------------------------------------- end of ball

func _finish_ball(o: Dictionary) -> void:
	for k in outcome.keys():
		if not o.has(k):
			o[k] = outcome[k]
	outcome = o
	aim_line.visible = false
	marker.visible = false
	hud.hide_meter()
	# Stop everyone where they are.
	for k in 2:
		batters[k].set_target(batters[k].position)
		bat_state[k]["goal"] = 0
	var runs: int = o.get("runs", 0)
	var boundary: int = o.get("boundary", 0)
	var wicket: Dictionary = o.get("wicket", {})
	if not _recent.has(inn.bowler):
		_recent[inn.bowler] = []
	_recent[inn.bowler].append({"type": del_choice.get("type", ""), "runs": runs})
	if Game.stats != null:
		var so := o.duplicate()
		if not shot_input.is_empty():
			so["shot_type"] = "loft" if shot_input.get("loft", false) else String(shot_input["shot"])
		if no_ball and wicket.size() > 0 and not wicket.get("kind", "") == "run out":
			so.erase("wicket")
		Game.stats.ball(so, not no_ball, "home" if Game.batting_side() == 0 else "away")
	_inn_deliveries += 1
	if Game.autotest and _inn_deliveries > inn.overs_limit * 6 * 3 + 30:
		_stat("stuck_innings")
		inn.finished = true    # safety net: an innings that never ends
	if no_ball:
		if wicket.size() > 0 and not wicket["how"].begins_with("run out"):
			wicket = {}
		inn.record_no_ball(runs, boundary)
		if wicket.size() > 0:
			inn.record_extra_wicket(wicket)
			_fix_runout_ends(wicket, false)
		if boundary > 0:
			o["sub"] = "No ball  -  free hit next"   # keep the FOUR! / SIX! banner
		else:
			o["banner"] = "NO BALL" if not o.has("banner") or wicket.is_empty() else o["banner"]
			o["sub"] = "Free hit next ball"
	elif o.get("wide", false):
		inn.record_wide(0)
		if wicket.size() > 0:
			inn.record_extra_wicket(wicket)
	else:
		var res: Dictionary = inn.record_ball(runs, 0, wicket, boundary)
		_fix_runout_ends(wicket, res["over_done"])
		if res["over_done"]:
			_needs_new_bowler = true
	if wicket.size() > 0:
		Sfx.play("wicket", -3.0)
		if not o.has("sub"):
			o["sub"] = "%s %d (%d)" % [_out_name(wicket), _out_runs(wicket), _out_balls(wicket)]
	_finish_ball_fx(o, wicket, boundary, runs)
	if o.has("banner"):
		hud.show_banner(o["banner"], o.get("banner_col", Color.WHITE), 1.9, o.get("sub", ""))
	elif runs > 0:
		hud.show_banner("%d RUN%s" % [runs, "" if runs == 1 else "S"], Color(0.9, 0.95, 1.0), 1.2)
	hud.set_prompts([Controls.prompt("fast_forward", "Skip")])
	_set_state(S.DEAD)


## After a run out the new batter walks to the end where the wicket fell and the
## survivor stays at the other end (Innings only knows striker/non-striker slots).
func _fix_runout_ends(w: Dictionary, over_done: bool) -> void:
	if w.get("kind", "") != "run out" or inn.wickets >= 10 or inn.finished:
		return
	var survivor: int = w["survivor"]
	var new_slot: int = inn.striker if inn.non_striker == survivor else inn.non_striker
	if new_slot == survivor:
		return
	if int(w["end"]) == -1:
		inn.striker = new_slot
		inn.non_striker = survivor
	else:
		inn.striker = survivor
		inn.non_striker = new_slot
	if over_done:
		inn.swap_strike()


func _out_name(w: Dictionary) -> String:
	return Teams.short_name(inn.bat_cards[w["slot"]]["name"])


func _out_runs(w: Dictionary) -> int:
	return inn.bat_cards[w["slot"]]["runs"]


func _out_balls(w: Dictionary) -> int:
	return inn.bat_cards[w["slot"]]["balls"]


func _after_ball() -> void:
	if inn.finished:
		_end_innings()
		return
	_new_ball()


func _end_innings() -> void:
	if Game.stats != null:
		Game.stats.end_innings(inn)
	if Game.current == 0:
		_set_state(S.INNINGS_BREAK)
		Sfx.play("whistle")
		Sfx.play("bell", -6.0)
		Music.play("break")
		Sfx.crowd_excite(0.4)
		hud.set_compass_visible(-1)
		hud.show_innings_break(Game.innings, func(): _on_innings_break_done())
	else:
		_set_state(S.MATCH_OVER)
		Game.compute_result()
		Sfx.play("applause", -2.0)
		if Game.autotest:
			print("AUTOTEST RESULT: ", Game.innings[0].summary(), " | ", Game.innings[1].summary(), " | ", Game.result_text)
			return
		Game.goto("result")


func _on_innings_break_done() -> void:
	if Game.autotest:
		print("AUTOTEST INNINGS 1: ", inn.summary())
	Game.begin_second_innings()
	_needs_new_bowler = false
	_setup_innings()


# ---------------------------------------------------------------- instant simulation

var _queued_sim := ""          # "over" / "innings" / "match", run at the next safe moment
var _queued_banner := false
var _sim_offered := false
var _sim_target_balls := -1    # legal-ball count that "simulate to end of over" stops at


## Simulate options that make sense right now, for the pause menu: [[label, kind, confirm_text], ...]
func sim_options() -> Array:
	var out: Array = []
	if Game.autotest or Game.innings.is_empty() or _queued_sim != "":
		return out
	if state == S.MATCH_OVER:
		return out
	if state == S.INNINGS_BREAK:
		if Game.human_side < 0 and Game.current == 0:
			out.append(["Simulate rest of match", "match", "Simulate the rest of the match instantly?"])
		return out
	if inn == null or inn.finished:
		return out
	out.append(["Simulate to end of over", "over", ""])
	if Game.human_side < 0:
		out.append(["Simulate rest of innings", "innings", "Simulate the rest of this innings instantly?"])
		out.append(["Simulate rest of match", "match", "Simulate the rest of the match instantly?"])
	elif Game.is_human_bowling():
		out.append(["Simulate CPU's innings", "innings", "Simulate the rest of the CPU's innings instantly?"])
	else:
		out.append(["Simulate rest of my innings", "innings", "Simulate the rest of your innings instantly?"])
	return out


## Called by the pause menu (while the tree is paused): queue it for the next safe frame.
## If a ball is in play it finishes first.
func request_sim(kind: String) -> void:
	if Game.autotest:
		return
	_queued_sim = kind
	_queued_banner = false
	# "End of over" means the over being bowled now, even if the ball in play finishes it.
	_sim_target_balls = inn.legal_balls - inn.legal_balls % 6 + 6 if inn != null else -1


func _should_offer_sim_choice() -> bool:
	return Game.is_human_bowling() and not Game.autotest and Game.human_sim == "" and not _sim_offered \
		and inn.legal_balls == 0 and not inn.finished


func _offer_sim_choice() -> void:
	_sim_offered = true
	_set_state(S.OVER_BREAK)
	_pending_choice = "sim"
	hud.set_prompts([])
	var title := "%s are batting" % inn.batting["name"]
	if inn.target > 0:
		title = "%s need %d to win" % [inn.batting["name"], inn.target]
	hud.show_choice(title, ["Bowl this innings", "Simulate the CPU's innings"],
		func(k: int):
			if k == 0:
				_new_ball()
			else:
				_run_sim("innings"))


## Throws away a delivery that hasn't been scored yet (run-up / ball in the air) and tidies the scene.
func _abort_ball() -> void:
	ball_mesh.visible = false
	ball_shadow.visible = false
	path_guide.visible = false
	hud.hide_deliveries()
	marker.visible = false
	aim_line.visible = false
	dust.visible = false
	meter_active = false
	hud.hide_meter()
	shot_input = {}
	ai_shot = {}
	holder = -1
	throw_info = {}
	if bat_state.size() == 2:
		for k in 2:
			if bat_state[k].has("goal"):
				bat_state[k]["goal"] = 0
	for k in batters.size():
		batters[k].set_target(batters[k].position)
	for f in fielders:
		f.set_ready(false)
	if ball_fx != null:
		ball_fx.clear()


## QuickSim batting strength for the innings now in progress: the CPU batting against the human follows
## the difficulty (weaker on Easy, stronger on Hard, as when it is played out); the human's own simulated
## innings and CPU v CPU stay neutral.
func _sim_bat_strength() -> float:
	if Game.human_side >= 0 and Game.is_human_bowling():
		return QuickSim.difficulty_bat_strength(Game.difficulty)
	return 1.0


## Finishes (part of) the game instantly with QuickSim, then rejoins the normal flow:
## end of over -> next over (bowler choice etc.), innings -> innings break / result.
func _run_sim(kind: String) -> void:
	hud.close_overlay()
	_abort_ball()
	_wicket_ball = false
	hud.set_delivery_info("", "")
	hud.set_compass_visible(-1)
	if state == S.MATCH_OVER:
		return
	if state == S.INNINGS_BREAK:
		if kind == "match" and Game.current == 0:
			Game.begin_second_innings()
			inn = Game.cur()
			_needs_new_bowler = false
			QuickSim.simulate_innings(inn, rng, -1, _sim_bat_strength())
			_end_innings()
		return
	if not inn.finished:
		var max_balls := -1
		if kind == "over":
			max_balls = 6 - inn.legal_balls % 6
			if _sim_target_balls > 0:
				max_balls = _sim_target_balls - inn.legal_balls
			_sim_target_balls = -1
			if max_balls <= 0:
				return   # the ball that was in play already ended the over: carry on as normal
		_needs_new_bowler = false
		QuickSim.simulate_innings(inn, rng, max_balls, _sim_bat_strength())
	if kind == "match" and Game.current == 0 and inn.finished:
		if Game.stats != null:
			Game.stats.end_innings(inn)
		Game.begin_second_innings()
		inn = Game.cur()
		QuickSim.simulate_innings(inn, rng, -1, _sim_bat_strength())
	if inn.finished:
		_end_innings()
		return
	# Stopped at the end of an over. QuickSim already picked the next bowler; undo that so the
	# normal flow (human bowler choice / AI pick) chooses, without leaving a 0-ball card behind.
	var b: int = inn.bowler
	if b >= 0 and inn.bowl_cards.has(b) and int(inn.bowl_cards[b]["balls"]) == 0 and int(inn.bowl_cards[b]["runs"]) == 0:
		inn.bowl_cards.erase(b)
		inn.bowl_order.erase(b)
	if inn.last_bowler >= 0 and inn.bowl_cards.has(inn.last_bowler):
		inn.bowler = inn.last_bowler
	_needs_new_bowler = true
	hud.show_banner("OVER SIMULATED", Color(0.8, 0.9, 1.0), 1.8,
		"%s %d/%d after %s overs" % [inn.batting["short"], inn.runs, inn.wickets, inn.overs_text()])
	hud.set_prompts([Controls.prompt("fast_forward", "Skip")])
	_set_state(S.DEAD)


# ---------------------------------------------------------------- presentation hooks (audio / visuals)

var _ooh_done := false
var _closeup_cut := false
var _wicket_ball := false


## Seconds a human's batting press is moved earlier (see _update_delivery). Easy / Normal / Hard.
func _human_bats_now() -> bool:
	return Game.is_human_batting() and not Game.autotest and Game.human_sim == ""


## Ball lands just out of a fielder's reach (lofted shot): the crowd gasps.
func _near_miss_fielder(p: Vector3) -> bool:
	if not airborne:
		return false
	for f in fielders:
		var d := Vector2(p.x - f.position.x, p.z - f.position.z).length()
		if d > 1.3 and d < 3.5:
			return true
	return false


## Umpire signals, celebrations, crowd cheer and milestone applause for a finished ball.
func _finish_ball_fx(o: Dictionary, wicket: Dictionary, boundary: int, runs: int) -> void:
	_wicket_ball = wicket.size() > 0
	if wicket.size() > 0:
		umpire.signal_call("out")
		_closeup_cut = true
		for i in fielders.size():
			if Vector2(fielders[i].position.x, fielders[i].position.z).length() < 35.0:
				fielders[i].celebrate()
	elif boundary == 6:
		umpire.signal_call("six")
	elif boundary == 4:
		umpire.signal_call("four")
	elif o.get("wide", false):
		umpire.signal_call("wide")
	elif no_ball:
		umpire.signal_call("noball")
	if boundary > 0 or wicket.size() > 0:
		FieldBuilder.cheer(self, 2.5, 1.0 if boundary == 6 or wicket.size() > 0 else 0.7)
	# Milestones for the batter who faced this ball.
	if runs > 0 and batters.size() > 0 and batters[0].has_meta("slot"):
		var slot: int = batters[0].get_meta("slot")
		if slot >= 0 and slot < inn.bat_cards.size():
			var now: int = inn.bat_cards[slot]["runs"]
			var before := now - runs
			for m in [50, 100]:
				if before < m and now >= m:
					Sfx.play("applause", -3.0)
					if not o.has("banner"):
						o["banner"] = "FIFTY!" if m == 50 else "HUNDRED!"
						o["banner_col"] = Color(1.0, 0.85, 0.3)
						o["sub"] = "%s %d (%d)" % [Teams.short_name(inn.bat_cards[slot]["name"]), now, inn.bat_cards[slot]["balls"]]


# ---------------------------------------------------------------- stats harness / human sim

var _inn_deliveries := 0


func _stat(field: String) -> void:
	if Game.stats != null:
		Game.stats.set(field, Game.stats.get(field) + 1)


func _sim_bats() -> bool:
	return Game.human_sim in ["bat", "both"] and Game.is_human_batting()


func _sim_bowls() -> bool:
	return Game.human_sim in ["bowl", "both"] and Game.is_human_bowling()


## Autotest: one match finished. In stats mode play the next one in place.
var _autotest_quitting := false


func _autotest_match_done() -> void:
	# Game.quit() waits a few frames for the audio server: count/print the last match only once.
	if _autotest_quitting:
		return
	if Game.stats == null:
		_autotest_quitting = true
		Game.quit()
		return
	var st = Game.stats
	st.matches += 1
	var w := Game.winner_side()
	st.wins["tie" if w < 0 else ("home" if w == 0 else "away")] += 1
	if st.matches >= Game.stats_matches:
		var label := "%d ov, diff %d%s" % [Game.overs, Game.difficulty,
			"" if Game.human_sim == "" else ", human-sim " + Game.human_sim]
		print(st.report(label))
		_autotest_quitting = true
		Game.quit()
		return
	Game.home_team = rng.randi_range(0, 7)
	Game.away_team = (Game.home_team + rng.randi_range(1, 7)) % 8
	Game.batting_first = rng.randi_range(0, 1)
	Game.start_match()
	_needs_new_bowler = false
	_setup_innings()


# ---------------------------------------------------------------- helpers

func _surname(full: String) -> String:
	var parts := full.split(" ")
	return parts[parts.size() - 1]


func _bowler_surname() -> String:
	return _surname(inn.bowler_player()["name"])


func _keeper_surname() -> String:
	return _surname(inn.bowling["players"][fielder_data[keeper_i]["player"]]["name"])


func _shadow_at(p: Vector3) -> void:
	ball_shadow.position = Vector3(p.x, 0.03, p.z)
	var s := clampf(1.0 - p.y / 20.0, 0.4, 1.0) * ball_mesh.scale.x
	ball_shadow.scale = Vector3(s, 1, s)


func _dust_at(p: Vector3) -> void:
	dust.position = Vector3(p.x, 0.04, p.z)
	dust.visible = true
	dust.scale = Vector3.ONE
	var tw := create_tween()
	tw.tween_property(dust, "scale", Vector3(3, 1, 3), 0.4)
	tw.tween_callback(func(): dust.visible = false)


func _update_aim_guide() -> void:
	var a := _aim_angle(Controls.aim_vector()) if Game.is_human_batting() else NAN
	hud.radar_aim = a
	if is_nan(a) or not Game.settings["show_aim_guide"]:
		aim_line.visible = false
		return
	var r := deg_to_rad(a)
	var dir := Vector3(sin(r), 0, cos(r))
	aim_line.visible = true
	aim_line.position = Vector3(0.3 * bat_side, 0.06, -BP.CREASE_Z) + dir * 4.0
	aim_line.rotation = Vector3(0, atan2(dir.x, dir.z), 0)


var _stump_tweens: Array = []   # running stump / bail tweens: killed when the stumps are reset


func _knock_stumps(end_name: String) -> void:
	rig.shake(0.6)
	var g: Node3D = stumps[end_name]
	var tw := create_tween().set_parallel(true)
	_stump_tweens.append(tw)
	for c in g.get_children():
		var n: String = c.name
		if n.begins_with("bail"):
			# Two-stage arc: up and away from the stumps, then down onto the turf (not left hanging in mid-air).
			var land: Vector3 = c.position + Vector3(rng.randf_range(-0.7, 0.7), 0.0, (-1.0 if g.position.z < 0.0 else 1.0) * rng.randf_range(0.6, 1.6))   # away from the pitch
			land.y = 0.015
			var peak: Vector3 = c.position.lerp(land, 0.45) + Vector3(0, rng.randf_range(0.35, 0.6), 0)
			var bt := create_tween()
			_stump_tweens.append(bt)
			bt.tween_property(c, "position", peak, 0.16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
			bt.tween_property(c, "position", land, 0.22).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
			tw.tween_property(c, "rotation", Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), 0), 0.38)
		else:
			tw.tween_property(c, "rotation", Vector3(-rng.randf_range(0.3, 1.1), 0, rng.randf_range(-0.4, 0.4)), 0.25)


# ---------------------------------------------------------------- cameras (see camera_rig.gd)

func _cam_bowler(delta: float) -> void:
	rig.bowler_view(delta)


func _cam_follow(delta: float, target: Vector3, _k: float) -> void:
	if state == S.IN_PLAY and play_t < STRIKE_VIEW_T:
		_cam_bowler(delta)
		return
	var focus := Vector3.INF
	if state == S.IN_PLAY and chaser >= 0 and chaser < fielders.size() and holder < 0:
		focus = fielders[chaser].position
	rig.follow(delta, target, focus)


func _cam_wide(delta: float) -> void:
	rig.wide(delta)
