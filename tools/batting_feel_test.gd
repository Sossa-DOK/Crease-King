extends Node
## How batting feels, measured: godot --headless --path . res://tools/batting_feel_test.tscn
## The other tests check that the game runs. This one checks that a player's timing, aim and shot choice decide
## what happens, that the hit never comes before the press, and that the bat is on the ball when it is hit.
const BP = preload("res://scripts/core/ball_physics.gd")
const Shot = preload("res://scripts/core/shot_model.gd")
const FRAME := 1.0 / 60.0

var bad := 0
var m


func _ready() -> void:
	_check_timing()
	_check_aim()
	await _check_match()
	print("BATTING FEEL TEST ", "PASSED" if bad == 0 else "FAILED (%d)" % bad)
	Game.quit(1 if bad > 0 else 0)


func _ok(what: String, pass_it: bool) -> void:
	if not pass_it:
		bad += 1
		print("FAILED: ", what)


func _play(delta: float, angle: float, rng: RandomNumberGenerator, difficulty: int = 1) -> Dictionary:
	return Shot.resolve({"shot": "attack", "loft": false, "angle": angle, "delta": delta, "skill": 60, "rng": rng,
		"ball": Vector3(-0.2, 0.6, BP.CONTACT_Z), "ball_vel": Vector3(0, 1, -27), "length": 5.5,
		"human": true, "difficulty": difficulty, "assist": 0.5})


func _check_timing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for d in 3:
		var w: float = Shot.human_window(d, "attack")
		var last := 9.0
		for step in 6:
			var speed := 0.0
			var clean := 0
			for n in 300:
				var r := _play(w * step / 5.0 * 0.99 * (1 if n % 2 else -1), -36.0, rng, d)
				if r["kind"] == "clean":
					clean += 1
					speed += (r["vel"] as Vector3).length()
			speed /= maxi(1, clean)
			_ok("worse timing never hits harder (difficulty %d, step %d: %.1f after %.1f m/s)" % [d, step, speed, last],
				step == 0 or speed <= last + 0.3)
			if step == 0:
				_ok("perfect timing always connects cleanly", clean == 300)
			if step == 5:
				_ok("the edge of the window is a poor shot (%d clean, %.1f m/s)" % [clean, speed], clean < 260 and speed < 18.0)
			last = speed
		for s in [-1.0, 1.0]:
			_ok("outside the window misses", _play(s * (w + 0.005), 0.0, rng, d)["kind"] == "miss")
	_ok("harder means tighter", Shot.HUMAN_WINDOW[0] > Shot.HUMAN_WINDOW[1] and Shot.HUMAN_WINDOW[1] > Shot.HUMAN_WINDOW[2])


func _check_aim() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for v in [Vector2(0, 1), Vector2(-1, 1), Vector2(-1, 0), Vector2(1, 1), Vector2(1, 0), Vector2(1, -1), Vector2(-1, -1)]:
		var want := Shot.angle_from_aim(v)
		var off := 0
		for n in 300:
			if absf(angle_difference(deg_to_rad(float(_play(0.0, want, rng)["angle"])), deg_to_rad(want))) > deg_to_rad(9.0):
				off += 1
		_ok("a middled shot goes where it is aimed %s (%d of 300 strayed)" % [v, off], off < 25)
	# Early goes to leg, late goes to off.
	_ok("early to leg, late to off", float(_play(-0.08, 0.0, rng)["angle"]) > 0.0 and float(_play(0.08, 0.0, rng)["angle"]) < 0.0)


## Real presses through match.gd.
func _check_match() -> void:
	Game.autotest = false
	Game.human_side = 0
	Game.batting_first = 0
	Game.difficulty = 1
	Game.home_team = 0
	Game.away_team = 3
	Game.start_match()
	Game.rng.seed = 21
	m = load("res://scenes/match.tscn").instantiate()
	add_child(m)
	m.set_process(false)
	for b in m.batters:
		b.set_process(false)       # stepped by hand below, in time with the ball
	await get_tree().process_frame
	Game.cur().set_bowler(8)
	# The keyboard's directions in front of the wicket must not point at a ring fielder.
	m._reset_for_ball()
	for v in [Vector2(0, 1), Vector2(-1, 1), Vector2(-1, 0), Vector2(1, 1), Vector2(1, 0)]:
		var a := Shot.angle_from_aim(v)
		for fa in m._fielder_angles():
			if float(fa[1]) < 40.0 and float(fa[1]) > 20.0:
				_ok("aim %s points into a gap (fielder at %.0f, shot at %.0f)" % [v, fa[0], a], absf(float(fa[0]) - a) > 12.0)
	var worst_gap := 0.0
	for left in [false, true]:
		for early in [-0.2, -0.09, -0.04, 0.0, 0.04, 0.09, 0.2]:
			for i in 4:
				worst_gap = maxf(worst_gap, await _ball(early, ["aim_up", "aim_left", "aim_right", ""][i], left))
	await _check_buttons()
	print("furthest the ball was from the blade when hit: %.2f m" % worst_gap)


## One delivery with the bat arriving `early` seconds from ideal. Returns blade-to-ball distance if it was hit.
func _ball(early: float, aim: String, left: bool) -> float:
	var inn = Game.cur()
	inn.striker_player()["left"] = left
	inn.finished = false
	inn.wickets = 0
	m._reset_for_ball()
	m.del_choice = {"type": "Stock", "line": -0.15 * m.bat_side, "length": 5.0}
	m.accuracy = 1.0
	m._release("medium")
	var tc: float = m.path["t_contact"]
	var press_at: float = tc + early - m.SWING_T
	var pressed := -1.0
	var gap := 0.0
	var before: Vector3 = m.ball_mesh.position
	var label := "%+.2f %s %s" % [early, aim, "left-hander" if left else ""]
	if aim != "":
		Input.action_press(aim)
	while m.state == m.S.DELIVERY and m.t_del < tc + 0.4:
		if pressed < 0.0 and m.t_del + FRAME >= press_at:
			Input.action_press("shot_normal")
			pressed = m.t_del + FRAME
		m._update_delivery(FRAME)
		m.batters[0]._process(FRAME)
		if m.state == m.S.DELIVERY and pressed >= 0.0 and m.outcome.has("shot") and m.outcome["shot"]["contact"]:
			_ok("%s: a hit starts play" % label, false)
		if m.state == m.S.IN_PLAY:
			var bat: Node3D = m.batters[0].bat_rig
			var mid := bat.to_global(Vector3(0, -m.batters[0].BLADE_MID, 0))
			gap = mid.distance_to(m.bstate["pos"])
			if OS.has_environment("DBG"): print(label, " bat-ball ", mid - m.bstate["pos"], " u ", m.batters[0]._swing_t - m.batters[0]._swing_tc, " step ", m.batters[0]._step)
			_ok("%s: ball doesn't jump when hit (%.2f m)" % [label, (m.bstate["pos"] as Vector3).distance_to(before)],
				(m.bstate["pos"] as Vector3).distance_to(before) < 0.8)
			_ok("%s: the hit comes after the press" % label, m.t_del - pressed >= 0.0 if early > 0.05 else m.t_del - pressed > 0.03)
			_ok("%s: the blade is on the ball (%.2f m away)" % [label, gap], gap < 0.45)
			break
		before = m.ball_mesh.position
		await get_tree().process_frame
		Input.action_release("shot_normal")
	if aim != "":
		Input.action_release(aim)
	Input.action_release("shot_normal")
	var hit: bool = m.outcome.get("shot", {}).get("contact", false)
	_ok("%s: %s" % [label, "misses" if absf(early) > 0.15 else "connects"], hit == (absf(early) <= 0.15))
	await get_tree().process_frame
	return gap


## Each shot button plays its own shot, every press swings the bat, and a tap shorter than a frame counts.
func _check_buttons() -> void:
	for c in [["shot_normal", "attack", false], ["shot_loft", "attack", true], ["shot_defend", "defend", false]]:
		for when in [-0.45, -0.25, -0.1, 0.0, 0.1, 0.25]:
			m._reset_for_ball()
			m.del_choice = {"type": "Stock", "line": -0.9 * m.bat_side, "length": 5.0}
			m.accuracy = 1.0
			m._release("medium")
			var press_at: float = m.path["t_contact"] + when
			while m.t_del + FRAME < press_at and m.state == m.S.DELIVERY:
				m._update_delivery(FRAME)
			if m.state != m.S.DELIVERY:
				continue
			Input.action_press(c[0])
			Input.action_release(c[0])
			m._update_delivery(FRAME)
			_ok("%s at %+.2f swings the bat" % [c[0], when], m.batters[0].is_busy())
			if when > -0.3 and when < 0.05:
				_ok("%s plays its own shot" % c[0], m.shot_input.get("shot", "") == c[1] and m.shot_input.get("loft", false) == c[2])
			elif when < -0.4:
				_ok("a false start can be taken again", m.shot_input.is_empty())
			await get_tree().process_frame
