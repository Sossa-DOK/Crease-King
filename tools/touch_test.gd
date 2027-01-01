extends Node
## Phones and tablets: godot --headless --path . res://tools/touch_test.tscn
## Real finger events go through the on-screen stick and buttons into match.gd, two thumbs at once. Then every
## menu is opened at phone shapes to check its buttons are on screen, apart, and big enough to hit.

const FRAME := 1.0 / 60.0
const MIN_H := 30.0              # of a 360-high screen: about a 32 px target on a small phone
const SHAPES := [Vector2i(1280, 720), Vector2i(1558, 720), Vector2i(1600, 720)]     # 16:9, a tall iPhone, 20:9

var bad := 0
var m
var pad


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.settings["show_tips"] = false
	Game.settings["auto_run"] = false
	get_tree().root.size = SHAPES[0]       # (a headless window starts out tiny)
	await _check_device()
	await _check_match()
	await _check_menus()
	print("TOUCH TEST ", "PASSED" if bad == 0 else "FAILED (%d)" % bad)
	Game.quit(1 if bad > 0 else 0)


func _ok(what: String, pass_it: bool) -> void:
	if not pass_it:
		bad += 1
		print("FAILED: ", what)


func _frames(n: int = 1) -> void:
	for i in n:
		await get_tree().process_frame


## A finger at a place on the 640x360 layout (events arrive in window pixels).
func _finger(i: int, at: Vector2, down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = i
	ev.position = get_tree().root.get_final_transform() * at
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _drag(i: int, at: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = i
	ev.position = get_tree().root.get_final_transform() * at
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _spot(id: String) -> Vector2:
	pad.refresh()
	var b: Dictionary = pad._find(id)
	_ok("%s is on screen" % id, not b.is_empty())
	return b.get("pos", Vector2.ZERO)


func _check_device() -> void:
	_ok("a desktop starts without the touch layout", not Controls.using_touch)
	_finger(0, Vector2(5, 5), true)
	_finger(0, Vector2(5, 5), false)
	_ok("a touch switches to it (and the mouse click made from that touch doesn't switch back)", Controls.using_touch)
	var k := InputEventKey.new()
	k.physical_keycode = KEY_F12
	k.pressed = true
	Input.parse_input_event(k)
	Input.flush_buffered_events()
	_ok("a key switches back", not Controls.using_touch)
	_finger(0, Vector2(5, 5), true)
	_finger(0, Vector2(5, 5), false)
	await _frames(2)


func _start(batting_first: int) -> void:
	if m:
		m.queue_free()
		await _frames(2)
	Game.autotest = false
	Game.human_side = 0
	Game.batting_first = batting_first
	Game.home_team = 0
	Game.away_team = 3
	Game.start_match()
	Game.rng.seed = 21
	m = load("res://scenes/match.tscn").instantiate()
	add_child(m)
	m.set_process(false)           # stepped by hand below
	pad = m.hud.touch_pad
	await _frames(2)


func _new_delivery() -> void:
	m._reset_for_ball()
	m.del_choice = {"type": "Stock", "line": -0.15 * m.bat_side, "length": 5.0}
	m.accuracy = 1.0
	m._release()


func _check_match() -> void:
	# ---- batting
	await _start(0)
	Game.cur().set_bowler(8)
	var stick: Vector2 = Vector2(0, pad.size.y) + pad.STICK_REST
	for c in [["normal", "attack", false, Vector2(0, -40)], ["loft", "attack", true, Vector2(-40, 0)], ["defend", "defend", false, Vector2(40, 0)]]:
		_new_delivery()
		await _frames()
		_finger(0, stick, true)
		_drag(0, stick + c[3])
		var press_at: float = m.path["t_contact"] - m.SWING_T
		while m.t_del + FRAME < press_at:
			m._update_delivery(FRAME)
		_finger(1, _spot(c[0]), true)
		m._update_delivery(FRAME)
		_ok("%s plays its shot on the frame the finger lands" % c[0],
			m.shot_input.get("shot", "") == c[1] and m.shot_input.get("loft", false) == c[2])
		var want: float = m._aim_angle(Vector2(c[3].x, -c[3].y).normalized())
		_ok("%s goes where the other thumb points (%s, not %s)" % [c[0], m.shot_input.get("angle"), want],
			absf(float(m.shot_input.get("angle", 999.0)) - want) < 1.0)
		_finger(1, Vector2.ZERO, false)
		_finger(0, Vector2.ZERO, false)
		_ok("lifting the thumb centres the stick", Controls.aim_vector() == Vector2.ZERO)
		await _frames()
	# A tap shorter than a frame still counts.
	_new_delivery()
	await _frames()
	while m.t_del + FRAME < m.path["t_contact"] - m.SWING_T:
		m._update_delivery(FRAME)
	_finger(0, _spot("normal"), true)
	_finger(0, Vector2.ZERO, false)
	m._update_delivery(FRAME)
	_ok("a very quick tap plays the shot", m.shot_input.get("shot", "") == "attack")
	await _frames()
	# The stick comes to the thumb, and a thumb that lands there aims from there.
	_new_delivery()
	_finger(0, Vector2(150, 200), true)
	_ok("landing off the stick aims nowhere yet", Controls.aim_vector() == Vector2.ZERO)
	_drag(0, Vector2(150, 160))
	_ok("the stick starts where the thumb landed", Controls.aim_vector().y > 0.9)
	_finger(0, Vector2.ZERO, false)
	# Calling a run early, and cancelling it.
	_finger(0, _spot("run"), true)
	m._update_delivery(FRAME)
	_finger(0, Vector2.ZERO, false)
	_ok("RUN calls a run while the ball is on its way", m._run_buffer_t >= 0.0)
	await _frames()
	_finger(0, _spot("cancel"), true)
	m._update_delivery(FRAME)
	_finger(0, Vector2.ZERO, false)
	_ok("NO! cancels it", m._run_buffer_t < 0.0)
	# The shot buttons' place must not hold RUN once the ball is hit: a late tap would run someone out.
	var normal_at := _spot("normal")
	m.state = m.S.IN_PLAY
	pad.refresh()
	_ok("a late shot tap can't call a run", pad.button_at(normal_at).get("id", "") != "run")
	# Pausing with a finger still on a button lets go of it.
	m.state = m.S.IN_PLAY
	_finger(0, _spot("fast"), true)
	_ok(">> speeds up while it's held", Input.is_action_pressed("fast_forward"))
	_finger(1, _spot("pause"), true)
	_ok("the pause button pauses", m.pause_menu.root.visible and get_tree().paused)
	await _frames(2)
	_ok("pausing lets go of the other buttons", not Input.is_action_pressed("fast_forward"))
	_finger(1, Vector2.ZERO, false)
	_finger(0, Vector2.ZERO, false)
	m.pause_menu.close()
	await _frames(2)
	Touch.interrupted.emit()
	_ok("leaving the page pauses", m.pause_menu.root.visible)
	m.pause_menu.close()
	await _frames(2)
	# ---- bowling
	await _start(1)
	Game.cur().set_bowler(8)
	m._reset_for_ball()
	await _frames()
	var line: float = m.mark_line
	var length: float = m.mark_length
	_finger(0, stick, true)
	_drag(0, stick + Vector2(40, -40))
	for i in 10:
		m._update_pre_ball(FRAME)
	_ok("the stick moves the target", m.mark_line > line and m.mark_length < length)
	_finger(0, Vector2.ZERO, false)
	for c in [["next", "type_idx"], ["field", "field_preset"], ["wicket", "round_wkt"]]:
		await _frames()
		var was = m.get(c[1])
		_finger(0, _spot(c[0]), true)
		m._update_pre_ball(FRAME)
		_finger(0, Vector2.ZERO, false)
		_ok("%s changes %s" % c, m.get(c[1]) != was)
	await _frames()
	m.state_t = 1.0
	_finger(0, _spot("bowl"), true)
	m._update_pre_ball(FRAME)
	_finger(0, Vector2.ZERO, false)
	_ok("BOWL starts the run-up", m.state == m.S.RUNUP and m.meter_active)
	await _frames()
	_finger(0, _spot("meter"), true)
	m._update_runup(FRAME)
	_finger(0, Vector2.ZERO, false)
	_ok("STOP stops the meter", m.accuracy >= 0.0)
	# ---- fielding
	for c in [["keeper", -1], ["bowler", 1]]:
		await _frames()
		m.state = m.S.IN_PLAY
		m.holder = 2
		m.hold_t = 0.0
		m.fielding_human_choice = 0
		_finger(0, _spot(c[0]), true)
		m._update_holding(FRAME)
		_finger(0, Vector2.ZERO, false)
		_ok("THROW %s picks that end" % c[0], m.fielding_human_choice == c[1])
	# ---- every set of buttons, at every shape
	for shape in SHAPES:
		get_tree().root.size = shape
		await _frames(2)
		_ok("the layout follows the screen's shape (%s)" % pad.size, is_equal_approx(pad.size.y, 360.0) \
			and absf(pad.size.x - 360.0 * shape.x / shape.y) < 1.5)
		for side in 2:
			await _start(side)
			Game.cur().set_bowler(8)
			m._reset_for_ball()
			for s in m.S.values():
				m.state = s
				m.meter_active = s == m.S.RUNUP
				m.hud._touch_flow()
				pad.refresh()
				for b in pad.buttons:
					var r := Rect2(b["pos"] - Vector2.ONE * b["r"], Vector2.ONE * b["r"] * 2.0)
					_ok("%s is on screen at %s" % [b["id"], shape], Rect2(Vector2.ZERO, pad.size).encloses(r))
					_ok("%s is clear of the radar at %s" % [b["id"], shape], not r.grow(-4).intersects(m.hud.radar.get_rect()))
					for o in pad.buttons:
						if o["id"] != b["id"]:
							_ok("%s and %s are apart at %s" % [b["id"], o["id"], shape],
								(b["pos"] as Vector2).distance_to(o["pos"]) >= b["r"] + o["r"] + 3.0)
	m.queue_free()
	m = null
	await _frames(2)


# ---------------------------------------------------------------- menus

func _check_menus() -> void:
	for shape in SHAPES:
		get_tree().root.size = shape
		await _frames(2)
		for s in ["main_menu", "setup", "world_cup"]:
			Game.human_side = 0
			Game.set_meta("wc_new", true)
			var n: Node = load("res://scenes/%s.tscn" % s).instantiate()
			await _look_at(n, "%s %s" % [s, shape])
		# The tournament hub at its fullest: a match to play, others to simulate, and a message.
		var wc = load("res://scripts/core/world_cup.gd").new()
		for nation in 10:
			wc.new_tournament(nation, 5, 1, Game.rng)
			if not wc.player_next().is_empty():
				break
		Game.world_cup = wc
		Game.set_meta("wc_new", false)
		var hub: Node = load("res://scenes/world_cup.tscn").instantiate()
		hub.msg = "The draw is made! Good luck, South Africa."
		await _look_at(hub, "world cup hub %s" % shape)
		Game.world_cup = null
		for p in ["howto_panel", "controls_panel", "settings_panel"]:
			var c: Control = load("res://scripts/ui/%s.gd" % p).new()
			c.theme = preload("res://scripts/ui/ui_kit.gd").menu_theme()
			await _look_at(c, "%s %s" % [p, shape])
		# The longest scorecard there can be: all out, with every bowler used.
		Game.start_match()
		_all_out(Game.innings[0])
		Game.begin_second_innings()
		_all_out(Game.innings[1])
		Game.compute_result()
		await _look_at(load("res://scenes/result.tscn").instantiate(), "result %s" % shape)
		await _start(0)
		_all_out(Game.innings[0])
		m.hud.show_innings_break(Game.innings, func(): pass)
		await _look_in(m.hud.overlay, "innings break %s" % shape)
		m.hud.close_overlay()
		Game.begin_second_innings()
		m.hud.toggle_scorecard(Game.innings, 0)
		await _look_in(m.hud.overlay, "scorecard %s" % shape)
		m.hud.close_overlay()
		m.hud.show_choice("Choose your bowler", range(11).map(func(i): return "Bartholomew Fotheringay  (Left-arm medium 45)  %d.0-10-1" % i), func(_i): pass)
		await _look_in(m.hud.overlay, "bowler choice %s" % shape)
		m.hud.close_overlay()
		m.pause_menu.sim_provider = func(): return [["Simulate to end of over", "a"], ["Simulate rest of innings", "b"], ["Simulate rest of match", "c"]]
		m.pause_menu.open()
		await _look_in(m.pause_menu.root, "pause %s" % shape)
		m.pause_menu.close()
		await _frames(2)
		m.queue_free()
		m = null
		await _frames(2)
	# Upright: ask for the phone to be turned, and hold the game until it is.
	get_tree().root.size = Vector2i(720, 1558)
	await _frames(3)
	_ok("upright shows the turn-your-phone screen", Touch._turn.visible and get_tree().paused)
	get_tree().root.size = SHAPES[1]
	await _frames(3)
	_ok("sideways carries on", not Touch._turn.visible and not get_tree().paused)


func _all_out(inn) -> void:
	for c in inn.bat_cards:
		c["batted"] = true
		c["out"] = true
		c["how"] = "c Ostergaard b Hollingsworth"
	inn.bat_cards[10]["out"] = false
	inn.wickets = 10
	inn.runs = 88
	inn.finished = true
	for i in 10:
		inn.fow.append({"wicket": i + 1, "score": 10 * i, "name": inn.bat_cards[i]["name"]})
	for i in inn.bowling["players"].size():
		if inn.bowling["players"][i]["style"] != "":
			inn.finished = false
			inn.set_bowler(i)
			inn.finished = true


func _look_at(n: Node, what: String) -> void:
	add_child(n)
	await _look_in(n, what)
	n.queue_free()
	await _frames(2)


func _look_in(n: Node, what: String) -> void:
	await _frames(3)
	var screen: Rect2 = get_tree().root.get_visible_rect()
	var seen: Array = []
	for b in n.find_children("*", "BaseButton", true, false):
		if not b.is_visible_in_tree():
			continue
		var r: Rect2 = b.get_global_rect()
		_ok("%s: '%s' is on screen (%s)" % [what, b.text, r], screen.encloses(r))
		_ok("%s: '%s' is big enough (%s)" % [what, b.text, r.size], r.size.y >= MIN_H and r.size.x >= 44.0)
		for o in seen:
			_ok("%s: '%s' overlaps '%s'" % [what, b.text, o[0]], not r.grow(-0.5).intersects(o[1]))
		seen.append([b.text, r])
	_ok("%s has buttons" % what, seen.size() > 0)
	for p in n.find_children("*", "PanelContainer", true, false):
		if p.is_visible_in_tree():
			_ok("%s: a panel runs off the screen (%s)" % [what, p.get_global_rect()], screen.grow(1).encloses(p.get_global_rect()))
