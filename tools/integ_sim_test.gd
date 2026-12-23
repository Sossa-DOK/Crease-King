extends Node
## Integration worker's headless check of the "Simulate" flows in match.gd.
##   godot --headless --path . res://tools/integ_sim_test.tscn
## env SIDE=0 (human bats first) | 1 (human bowls first) | -1 (CPU v CPU); MID=delivery | play (request the
## over sim with the ball in the air / in play). Human input the flow needs is injected (pass 2): the bowl
## press in PRE_BALL, "Bowl this innings" on the start-of-innings choice, and a test-only forward-defence
## shot (written straight into match.shot_input) while waiting for MID=play with the human batting.
## All 6 SIDE x MID combinations (plus no MID) finish:  for s in 0 1 -1; do for m in delivery play; do ...

var m
var step := 0
var t := 0.0
var fails := 0
var _release_bowl := false


func _ready() -> void:
	Game.human_side = int(OS.get_environment("SIDE")) if OS.has_environment("SIDE") else 0
	Game.batting_first = 0
	Game.overs = 4
	Game.start_match()
	m = load("res://scenes/match.tscn").instantiate()
	add_child(m)


func _check(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
		print("SIMTEST FAIL: ", what)
	else:
		print("SIMTEST ok: ", what)


## Per-frame stand-in for the human (only what the step being tested needs).
func _drive() -> void:
	if _release_bowl:
		_release_bowl = false
		Input.action_release("action_main")
	if m == null or not is_instance_valid(m) or m.inn == null:
		return
	if step == 0:
		if m.hud.overlay_kind == "choice" and m.state_t > 0.3:
			m.hud._choose(0)          # "Bowl this innings" / the first (best) bowler
			return
		if m.state == m.S.PRE_BALL and Game.is_human_bowling() and m.state_t > 0.3 and m.hud.overlay_kind == "":
			Input.action_press("action_main")   # bowl (meter left alone: auto accuracy)
			_release_bowl = true
		elif OS.get_environment("MID") == "play" and m.state == m.S.DELIVERY and Game.is_human_batting() \
				and m.shot_input.is_empty() and not m.contact_done:
			m.shot_input = {"shot": "defend", "loft": false, "angle": 0.0, "press_t": float(m.path["t_contact"])}


func _process(delta: float) -> void:
	_drive()
	t += delta
	if t < 0.25:
		return
	t = 0.0
	var inn = Game.cur()
	match step:
		0:
			var want: int = m.S.IN_PLAY if OS.get_environment("MID") == "play" else m.S.DELIVERY
			if OS.has_environment("MID"):
				t = 0.25
				if m.state != want:
					return
			print("state ", m.state, " opts ", m.sim_options(), " balls ", inn.legal_balls)
			m.request_sim("over")
		1:
			if m._queued_sim != "":
				return
			_check(inn.legal_balls == 6 and m.state != m.S.IN_PLAY, "over sim -> 6 balls (got %d, state %d)" % [inn.legal_balls, m.state])
			_check(inn.bowl_order.size() == 1, "no 0-ball bowler card (%d cards)" % inn.bowl_order.size())
			_check(m._needs_new_bowler, "needs new bowler after over sim")
			print(inn.summary(), " state ", m.state)
		2, 3, 4:
			print("state ", m.state, " balls ", inn.legal_balls, " bowler ", inn.bowler, " overlay ", m.hud.overlay_kind)
			if m.hud.overlay_kind == "choice":
				m.hud._choose(0)
		5:
			m.request_sim("innings")
		6:
			_check(m.state == m.S.INNINGS_BREAK, "innings sim -> innings break (state %d)" % m.state)
			print(Game.innings[0].summary())
			if Game.human_side >= 0:
				m.hud.close_overlay()
				m._on_innings_break_done()
		7, 8, 9:
			print("state ", m.state, " overlay ", m.hud.overlay_kind, " opts ", m.sim_options())
			if Game.human_side < 0:
				if step == 9:
					m.request_sim("match" if Game.current == 0 else "innings")
			elif m.hud.overlay_kind == "choice":
				m.hud._choose(1)   # simulate CPU's innings
				step = 9
			elif m.hud.overlay_kind == "break":
				m.hud.close_overlay()
				return
			elif Game.is_human_batting() and m.state == m.S.PRE_BALL and not m.sim_options().is_empty():
				m.request_sim("innings")   # human bats second (SIDE=1): simulate "my innings" to finish
				step = 9
			else:
				return
		10:
			print("result: ", Game.result_text, " innings ", Game.innings.size())
			_check(Game.result_text != "", "match finished with a result")
			print("SIMTEST DONE fails=", fails)
			Game.quit()
	step += 1


func _exit_tree() -> void:
	# Game.goto("result") replaces this scene when the match ends.
	print("SIMTEST exit: result='", Game.result_text, "' innings=", Game.innings.size(), " fails=", fails)
	for i in Game.innings.size():
		print("  ", Game.innings[i].summary(), " bowlers=", Game.innings[i].bowl_order.size())
	Game.quit()
