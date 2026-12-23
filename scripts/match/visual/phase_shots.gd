extends Node
## Dev tool: plays a CPU v CPU match and saves screenshots of every match
## phase. Frames of each ball are buffered and only written for "interesting"
## balls (wickets, boundaries, the first balls), so one run covers run-up,
## release, flight, shot, chase, throw, run out, boundary, wicket close-up and
## the innings break wide shot.
##   DISPLAY=:55 godot --path . --rendering-driver opengl3 --audio-driver Dummy --fixed-fps 30 \
##     res://scripts/match/visual/phase_shots.tscn -- --out=/tmp/phase --overs=2 --max=60
## Also prints RenderingServer draw-call / object counts.

const S_NAMES := ["INTRO", "PRE_BALL", "RUNUP", "DELIVERY", "IN_PLAY", "DEAD", "OVER_BREAK", "INNINGS_BREAK", "MATCH_OVER"]

var out_dir := OS.get_user_data_dir().path_join("phase_shots")   # --out= to change
var max_shots := 60
var m: Node
var _last_state := -1
var _t := 0.0
var _since := 0.0
var _buf: Array = []      # [name, Image]
var _n := 0
var _ball := 0
var _frames := 0
var _perf_max := Vector3.ZERO
var only_wickets := false    # --wickets: keep only wicket balls
var force_closeup := false   # --closeup: treat every ball as a wicket for the DEAD-ball camera
var contact_shots := false   # --contact: frames just before / at / after bat-ball contact
var _cgrab := 0
var _tod := ""
var _wk0 := 0
var _runs0 := 0


func _ready() -> void:
	var overs := 2
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--max="):
			max_shots = int(a.substr(6))
		elif a.begins_with("--overs="):
			overs = int(a.substr(8))
		elif a.begins_with("--home="):
			Game.home_team = int(a.substr(7))
		elif a.begins_with("--away="):
			Game.away_team = int(a.substr(7))
		elif a.begins_with("--nations="):
			var ab := a.substr(10).split(",")
			var N = load("res://scripts/core/nations.gd")
			Game.custom_teams = [N.get_team(int(ab[0])), N.get_team(int(ab[1]))]
		elif a == "--wickets":
			only_wickets = true
		elif a == "--closeup":
			force_closeup = true
		elif a == "--contact":
			contact_shots = true
		elif a == "--hires":   # the "retro pixels OFF" setting
			Game.settings["retro_pixels"] = false
			get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		elif a.begins_with("--time="):   # "evening": floodlit look (field_builder.set_time_of_day)
			_tod = a.substr(7)
		elif a.begins_with("--seed="):
			Game.rng.seed = int(a.substr(7))
	DirAccess.make_dir_recursive_absolute(out_dir)
	Game.human_side = -1
	Game.overs = overs
	Game.batting_first = 0
	Game.start_match()
	m = load("res://scenes/match.tscn").instantiate()
	add_child(m)
	if _tod != "":
		load("res://scripts/match/field_builder.gd").set_time_of_day(m, _tod)


func _grab(label: String) -> void:
	var img := get_viewport().get_texture().get_image()
	_buf.append([label, img])


func _flush(keep: bool) -> void:
	if keep:
		for e in _buf:
			if _n >= max_shots:
				break
			e[1].save_png("%s/%03d_b%02d_%s.png" % [out_dir, _n, _ball, e[0]])
			_n += 1
	_buf.clear()
	if _n >= max_shots:
		_report()
		get_tree().quit()


func _report() -> void:
	print("PHASE_SHOTS saved ", _n, " frames ", _frames, " max draws/objs/prims ", _perf_max)


func _process(delta: float) -> void:
	if m == null or not is_instance_valid(m):
		_report()
		get_tree().quit()
		return
	_frames += 1
	var d := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var o := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
	var p := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	_perf_max = Vector3(maxf(_perf_max.x, d), maxf(_perf_max.y, o), maxf(_perf_max.z, p))
	if _frames % 300 == 0:
		var mis := 0
		var allg := get_tree().root.find_children("*", "GeometryInstance3D", true, false)
		for nn in allg:
			if nn.is_visible_in_tree():
				mis += 1

		print("PERF draws ", d, " objs ", o, " prims ", p, " state ", S_NAMES[m.state], " nodes ",
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), " visible geoms ", mis, " children ", m.get_child_count())
	var st: int = m.state
	if st == 5 and "--dbgump" in OS.get_cmdline_user_args() and _frames % 6 == 0:
		print("UMP act ", m.umpire._act, " t ", m.umpire._act_t, " arm_r ", m.umpire.arm_r.rotation, " wkt ", m._wicket_ball)
	_since += delta
	if st != _last_state:
		var prev := _last_state
		_last_state = st
		_since = 0.0
		if st == 5 and force_closeup:
			m._wicket_ball = true
			m._closeup_cut = true
		if st == 2:   # RUNUP: new ball
			if _ball == 0 and "--kits" in OS.get_cmdline_user_args():
				for f in m.fielders:
					print("KIT fielder role ", f.role, " shirt ", f.shirt, " trim ", f.trim)
				for b in m.batters:
					print("KIT batter shirt ", b.shirt)
			_wk0 = int(m.inn.wickets)
			_runs0 = int(m.inn.runs)
			_ball += 1
			_cgrab = 0
			_buf.clear()
		if prev == 5 and st != 5:
			# ball finished: keep wickets / boundaries / first balls
			var last := ""
			if m.inn.this_over.size() > 0:
				last = str(m.inn.this_over[-1])
			# (this_over can already be cleared when the wicket was the over's last ball)
			var wkt := last.contains("W") or int(m.inn.wickets) > _wk0
			var bnd := last == "4" or last == "6" or int(m.inn.runs) - _runs0 >= 4
			var keep := force_closeup or _ball <= 1 or wkt or bnd
			if only_wickets:
				keep = wkt
			_flush(keep)
		if st in [0, 7, 8, 6]:
			_grab(S_NAMES[st])
			_flush(true)
		else:
			_grab(S_NAMES[st])
		return
	if contact_shots and st == 3 and m.path is Dictionary and m.path.has("t_contact"):
		var tc: float = m.path["t_contact"]
		var marks := [-0.1, -0.04, 0.0, 0.06, 0.15]
		if _cgrab < marks.size() and m.t_del >= tc + marks[_cgrab]:
			_grab("CONTACT%d" % _cgrab)
			_cgrab += 1
		return
	if contact_shots and st == 4 and _cgrab < 8:
		if _cgrab < 5:
			_cgrab = 5
		if _since >= (_cgrab - 5) * 0.1:
			_grab("CONTACT%d" % _cgrab)
			_cgrab += 1
		return
	# timed frames within a phase
	var step := 0.0
	match st:
		2: step = 0.45
		3: step = 0.18
		4: step = 0.4
		5: step = 0.45
		7: step = 1.5
	if step > 0.0 and _since >= step:
		_since = 0.0
		var cnt := 0
		for e in _buf:
			if e[0].begins_with(S_NAMES[st]):
				cnt += 1
		if st == 7:
			cnt = _n
		if cnt < (10 if st == 4 else 5) or st == 7:
			_grab(S_NAMES[st] + str(cnt))
		if st == 5 and m._wicket_ball and m.bowler_i >= 0:
			print("CLOSEUP bowler ", m.fielders[m.bowler_i].position, " cam ", m.cam.position, " fov ", m.cam.fov)
		if st == 7:
			_flush(true)
			if cnt >= 1:
				# same as pressing "Start second innings"
				if m.hud.has_method("_clear_overlay"):
					m.hud._clear_overlay()
				m._on_innings_break_done()
