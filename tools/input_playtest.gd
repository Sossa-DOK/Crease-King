extends Node
## Input-driven playtest (quality pass 1, gameplay). Plays a whole match as the HUMAN through the real
## input paths: key events are injected with Input.parse_input_event, so menus/overlays, the bowling
## marker + meter, batting timing, running, throws and the pause menu all see real presses.
##   godot --headless --fixed-fps 30 --path . res://tools/input_playtest.tscn
## env: BATFIRST=0 (human bats first, default) | 1 (human bowls first), OVERS=2, SEED=n, SIMCPU=1 (pick
## "Simulate the CPU's innings" when offered), AUTORUN=1 (auto_run setting).
## Prints "PLAYTEST PASS" or "PLAYTEST FAIL: ..." lines and quits with code 0/1.

var driver: Node


func _ready() -> void:
	Game.autotest = false
	Game.human_sim = ""
	Game.human_side = 0
	Game.home_team = 0
	Game.away_team = 3
	Game.batting_first = int(OS.get_environment("BATFIRST")) if OS.has_environment("BATFIRST") else 0
	Game.overs = int(OS.get_environment("OVERS")) if OS.has_environment("OVERS") else 2
	Game.settings["auto_run"] = OS.get_environment("AUTORUN") == "1"
	Game.clear_world_cup_match()
	Game.start_match()
	var seed_v := int(OS.get_environment("SEED")) if OS.has_environment("SEED") else 7
	Game.rng.seed = seed_v
	driver = Driver.new()
	driver.rng.seed = seed_v * 31 + 1
	driver.sim_cpu = OS.get_environment("SIMCPU") == "1"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred("res://scenes/match.tscn")


class Driver extends Node:
	var rng := RandomNumberGenerator.new()
	var sim_cpu := false
	var fails := 0
	var finished := false
	var frame := 0
	var releases: Array = []      # [keycode, frame]
	var held: Dictionary = {}     # keycode -> release frame
	var prev_state := -1
	var state_time := 0.0
	var prev_overlay := ""
	var overlay_wait := 0
	var last_deliveries := -1
	var last_inn := -1
	var bowl_pressed_in_pre := false
	var plan := {}                # per-ball plan
	var paused_test_done := false
	var pause_phase := 0
	var pause_frame := 0
	var balls_seen := 0
	var dead_count := 0
	var field_changes := 0
	var choices := 0
	var started := false
	var total_t := 0.0
	var leak_watch := -1.0        # time since a bowler choice closed (leak check)
	var ov_down := false
	var pause2_done := false
	var pause2_phase := 0
	var pause2_frame := 0
	var pause2_t := 0.0
	var last_ov_kind := ""

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS

	func fail(msg: String) -> void:
		fails += 1
		print("PLAYTEST FAIL: ", msg)

	func key_ev(code: int, down: bool) -> void:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = down
		Input.parse_input_event(ev)

	func tap(code: int, frames: int = 2) -> void:
		key_ev(code, true)
		releases.append([code, frame + frames])

	func hold(code: int, frames: int) -> void:
		if not held.has(code):
			key_ev(code, true)
		held[code] = frame + frames

	## Game.quit() waits a few frames for the audio server, so stop driving once we've decided.
	func _end(code: int) -> void:
		finished = true
		Game.quit(code)

	func _process(delta: float) -> void:
		if finished:
			return
		frame += 1
		total_t += delta
		for r in releases.duplicate():
			if frame >= r[1]:
				key_ev(r[0], false)
				releases.erase(r)
		for k in held.keys():
			if frame >= held[k]:
				key_ev(k, false)
				held.erase(k)
		var scene := get_tree().current_scene
		if scene == null:
			return
		var path := scene.scene_file_path
		if path.ends_with("result.tscn"):
			if Game.result_text == "":
				fail("result screen without a result")
			print("PLAYTEST result: ", Game.innings[0].summary(), " | ",
				Game.innings[1].summary() if Game.innings.size() > 1 else "-", " | ", Game.result_text,
				" | balls seen ", balls_seen, " choices ", choices, " field changes ", field_changes)
			print("PLAYTEST PASS" if fails == 0 else "PLAYTEST FAILED (%d)" % fails)
			_end(0 if fails == 0 else 1)
			return
		if not path.ends_with("match.tscn"):
			return
		var m = scene
		if m.get("state") == null or m.hud == null:
			return
		if total_t > 900.0:
			fail("whole match took more than 900 s of game time")
			_end(1)
			return
		_check(m, delta)
		_drive(m, delta)

	# ------------------------------------------------------------ invariants
	func _deliveries(inn) -> int:
		var n: int = inn.legal_balls
		for b in inn.bowl_cards.keys():
			n += int(inn.bowl_cards[b].get("wides", 0)) + int(inn.bowl_cards[b].get("no_balls", 0))
		return n

	func _check(m, delta: float) -> void:
		var inn = Game.cur()
		if Game.current != last_inn:
			last_inn = Game.current
			last_deliveries = _deliveries(inn)
		var st: int = m.state
		var ov: String = m.hud.overlay_kind
		if get_tree().paused:
			return
		if st != prev_state or ov != prev_overlay:
			# Leak check: bowling must only start from a press made in PRE_BALL.
			if prev_state == m.S.PRE_BALL and st == m.S.RUNUP and Game.is_human_bowling() and not bowl_pressed_in_pre:
				fail("run-up started without a bowl press in PRE_BALL (input leaked)")
			if st == m.S.DEAD and prev_state != m.S.DEAD:
				dead_count += 1
				var d := _deliveries(inn)
				# The driver never asks for an over-sim, so every dead ball is exactly one delivery.
				if d - last_deliveries != 1:
					fail("ball accounting: deliveries went %d -> %d on one dead ball (%s)" % [last_deliveries, d, inn.summary()])
				last_deliveries = d
				balls_seen += 1
				if OS.get_environment("VERBOSE") == "1":
					var sh: Dictionary = m.outcome.get("shot", {})
					var w: Dictionary = m.outcome.get("wicket", {})
					print("  ball %s  plan %s  shot %s/%s  runs %d  wkt %s  -> %s" % [inn.overs_text(), str(plan.get("kind", "-")) + ("" if not plan.has("delta") else " %+.3f" % plan["delta"]),
						str(sh.get("kind", "-")), str(m.shot_input.get("shot", "-")), int(m.outcome.get("runs", 0)), str(w.get("kind", "")), inn.summary()])
					if w.get("kind", "") == "run out":
						print("     runout end %d play_t %.2f ball %s bowler_i %d pos %s keeper %s batters %s %s plan %s" % [int(w.get("end", 0)), m.play_t, str(m.ball_mesh.position), m.bowler_i,
							str(m.fielders[m.bowler_i].position), str(m.fielders[m.keeper_i].position), str(m.batters[0].position), str(m.batters[1].position), str(plan)])
			if st == m.S.PRE_BALL:
				bowl_pressed_in_pre = false
				plan = {}
			prev_state = st
			prev_overlay = ov
			state_time = 0.0
		state_time += delta
		var limit := 45.0
		if st == m.S.PRE_BALL and Game.is_human_bowling():
			limit = 20.0     # the driver always bowls within a few seconds
		if state_time > limit and ov == "":
			fail("soft lock: state %d for %.0f s (overlay '%s', inn %s, holder %d, throw %s, running %s)" % [
				st, state_time, ov, inn.summary(), m.holder, str(not m.throw_info.is_empty()), str(m._anyone_running())])
			_end(1)
		if ov != "" and state_time > 30.0:
			fail("overlay '%s' never closed" % ov)
			_end(1)
		if leak_watch >= 0.0:
			leak_watch += delta
			if leak_watch > 0.5:
				leak_watch = -1.0

	# ------------------------------------------------------------ the player
	func _drive(m, delta: float) -> void:
		var st: int = m.state
		var ov: String = m.hud.overlay_kind
		var inn = Game.cur()
		# Pause / resume once, mid-match, at a quiet moment.
		if not paused_test_done and st == m.S.PRE_BALL and inn.legal_balls >= 3 and ov == "":
			match pause_phase:
				0:
					tap(KEY_ESCAPE)
					pause_phase = 1
					pause_frame = frame
					return
				1:
					if frame - pause_frame == 8:
						if not get_tree().paused:
							fail("Esc did not pause")
						tap(KEY_ESCAPE)
					elif frame - pause_frame == 16:
						if get_tree().paused:
							fail("Esc did not resume")
						if m.state != m.S.PRE_BALL:
							fail("state changed while paused (%d)" % m.state)
						paused_test_done = true
					return
		# Second pause check: mid-delivery (ball in the air), the delivery must freeze and carry on.
		if paused_test_done and not pause2_done and st == m.S.DELIVERY and m.t_del > 0.15 and ov == "":
			if pause2_phase == 0:
				tap(KEY_ESCAPE)
				pause2_phase = 1
				pause2_frame = frame
				pause2_t = m.t_del
				return
		if pause2_phase == 1:
			if frame - pause2_frame == 8:
				if not get_tree().paused:
					fail("Esc did not pause mid-delivery")
				tap(KEY_ESCAPE)
			elif frame - pause2_frame == 16:
				if get_tree().paused:
					fail("Esc did not resume mid-delivery")
				pause2_phase = 2
				pause2_done = true
				print("PLAYTEST pause/resume mid-delivery checked")
			elif frame - pause2_frame > 2 and frame - pause2_frame < 8 and absf(m.t_del - pause2_t) > 0.2:
				fail("delivery kept moving while paused")
			return
		if get_tree().paused:
			return
		if ov == "choice" or ov == "break":
			var fb = m._first_button_in(m.hud.overlay)
			var ident := ov + (str(fb.get_instance_id()) if fb != null else "")
			if ident != last_ov_kind:
				last_ov_kind = ident
				overlay_wait = 0
			overlay_wait += 1
			if OS.get_environment("VERBOSE") == "2" and overlay_wait < 45:
				print("ov %s wait %d state %d focus %s paused %s" % [ov, overlay_wait, st, str(m.get_viewport().gui_get_focus_owner()), str(get_tree().paused)])
			if overlay_wait == 12:
				choices += 1
				ov_down = false
				if ov == "choice" and _is_sim_choice(m):
					ov_down = sim_cpu
				elif ov == "choice":
					ov_down = rng.randf() < 0.5    # pick a different bowler sometimes
				if ov_down:
					tap(KEY_DOWN)
				else:
					tap(KEY_J)
			elif overlay_wait == 22 and ov_down:
				tap(KEY_J)
			elif overlay_wait >= 40 and overlay_wait % 20 == 0:
				if overlay_wait == 40:
					fail("overlay '%s' ignored the first press" % ov)
					print("PLAYTEST note: overlay '%s' still up after a press (focus %s)" % [ov, str(m.get_viewport().gui_get_focus_owner())])
				tap(KEY_J)      # another try if the first press didn't land
			return
		overlay_wait = 0
		last_ov_kind = ""
		match st:
			m.S.PRE_BALL:
				if Game.is_human_bowling():
					_bowl_pre(m)
			m.S.RUNUP:
				if Game.is_human_bowling() and m.meter_active:
					var target: float = plan.get("meter", 0.75)
					if target > 0.0 and m.meter_v >= target and m.meter_dir > 0.0:
						tap(KEY_J)
						plan["meter"] = -1.0
			m.S.DELIVERY:
				if Game.is_human_batting():
					_bat(m)
			m.S.IN_PLAY:
				if Game.is_human_batting():
					_run(m)
				elif Game.is_human_bowling():
					_field(m)

	func _overlay_title(m) -> String:
		var s := ""
		for c in m.hud.overlay.get_children():
			s += _texts(c)
		return s

	func _texts(n: Node) -> String:
		var s := ""
		if n is Label:
			s += (n as Label).text + " "
		elif n is Button:
			s += (n as Button).text + " "
		for c in n.get_children():
			s += _texts(c)
		return s

	func _is_sim_choice(m) -> bool:
		return _overlay_title(m).find("Simulate the CPU") >= 0

	func _bowl_pre(m) -> void:
		if not plan.has("t"):
			plan["t"] = 0.0
			plan["aim"] = [KEY_A, KEY_D, KEY_W, KEY_S][rng.randi_range(0, 3)]
			plan["aim_frames"] = rng.randi_range(0, 12)
			plan["opt"] = rng.randf() < 0.3
			plan["meter"] = 0.0 if rng.randf() < 0.08 else rng.randf_range(0.45, 0.95)
		plan["t"] += 1.0 / 30.0
		var t: float = plan["t"]
		if t > 0.1 and plan["aim_frames"] > 0 and not plan.has("aimed"):
			hold(plan["aim"], plan["aim_frames"])
			plan["aimed"] = true
		if t > 0.15 and plan["opt"]:
			tap(KEY_C)
			plan["opt"] = false
		# Over / round the wicket (E): the bowler's mark must move to the other side of the stumps.
		if t > 0.2 and not plan.has("side"):
			plan["side"] = signf(m.fielders[m.bowler_i].position.x) if rng.randf() < 0.3 else 0.0
			plan["side_frame"] = frame
			if plan["side"] != 0.0:
				tap(KEY_E)
		elif plan.get("side", 0.0) != 0.0 and frame - int(plan["side_frame"]) >= 6:
			if signf(m.fielders[m.bowler_i].position.x) == plan["side"]:
				fail("the round the wicket key did not move the bowler")
			plan["side"] = 0.0
		# Field preset (K): cycles Attacking / Balanced / Defensive; the field must actually move.
		if t > 0.3 and t < 0.6 and not plan.has("field") and rng.randf() < 0.1:
			plan["field"] = [m.field_preset, _homes(m)]
			plan["field_frame"] = frame
			tap(KEY_K)
		elif plan.has("field") and plan["field"].size() == 2 and frame - int(plan["field_frame"]) >= 6:
			var before: Array = plan["field"]
			if m.field_preset == int(before[0]):
				fail("field preset key did not change the preset (state %d, t %.2f, overlay '%s', frames since press %d)" % [
					m.state, m.state_t, m.hud.overlay_kind, frame - int(plan.get("field_frame", -1))])
			elif _homes(m) == before[1]:
				fail("field preset changed but no fielder moved")
			field_changes += 1
			plan["field"] = [0]
		if t > 0.9 and not plan.has("bowled"):
			plan["bowled"] = true
			bowl_pressed_in_pre = true
			tap(KEY_J)

	func _homes(m) -> Array:
		var out: Array = []
		for fd in m.fielder_data:
			out.append(fd["home"])
		return out

	func _bat(m) -> void:
		# An early "Yes!" (pressed well before the shot) must be queued, not dropped.
		if plan.has("early_call") and not plan.has("early_checked") and m.t_del >= plan["early_call"] + 0.15:
			plan["early_checked"] = true
			if m._run_buffer_t < 0.0:
				fail("early run call during the delivery was dropped")
		if plan.has("done"):
			if OS.get_environment("VERBOSE") == "1" and not plan.has("seen") and not m.shot_input.is_empty():
				plan["seen"] = true
				print("    match registered shot at frame %d (pressed %d) press_t %.3f" % [Engine.get_process_frames(), plan.get("press_frame", -1), float(m.shot_input["press_t"])])
			return
		if not plan.has("kind"):
			var r := rng.randf()
			plan["kind"] = "leave" if r < 0.05 else ("defend" if r < 0.25 else "attack")
			plan["delta"] = rng.randfn(0.0, 0.05)
			plan["loft"] = rng.randf() < 0.25
			plan["aim"] = [0, KEY_A, KEY_D, KEY_W, KEY_S][rng.randi_range(0, 4)]
		if plan["kind"] == "leave":
			plan["done"] = true
			return
		var press_at: float = m.path["t_contact"] - m.SWING_T + plan["delta"]
		if m.t_del >= press_at - 0.2 and not plan.has("aiming"):
			plan["aiming"] = true
			if plan["aim"] != 0:
				hold(plan["aim"], 12)
			if plan["kind"] == "attack" and rng.randf() < 0.12 and not Game.settings["auto_run"]:
				tap(KEY_E)          # call the run early: match.gd queues it until the shot is played
				plan["early_call"] = m.t_del
				plan["ran"] = true
				plan["decided"] = true
		# Injected key events reach match.gd two frames after parse_input_event (buffered flush + process
		# order), so press two frames early to land on the planned moment.
		if m.t_del >= press_at - 2.5 / 30.0:
			plan["done"] = true
			tap(KEY_L if plan["kind"] == "defend" else (KEY_K if plan["loft"] else KEY_J))
			if plan["kind"] == "attack" and rng.randf() < 0.2 and not Game.settings["auto_run"]:
				tap(KEY_E)          # call the run with the shot (buffered by match.gd until contact)
				plan["ran"] = true
				plan["decided"] = true
			if OS.get_environment("VERBOSE") == "1":
				plan["press_frame"] = Engine.get_process_frames()
				print("    frame %d press %s at t_del %.3f (contact %.3f close %.3f stumps %.3f) kmh %.0f len %.1f" % [Engine.get_process_frames(), plan["kind"], m.t_del, m.path["t_contact"], m.t_close, m.path["t_stumps"], m.spec["kmh"], m.spec["length"]])

	func _run(m) -> void:
		if Game.settings["auto_run"]:
			return
		if not plan.has("run"):
			plan["run"] = rng.randf() < 0.75
			plan["run_at"] = rng.randf_range(0.1, 0.6)
			plan["second"] = rng.randf() < 0.3
			plan["back"] = rng.randf() < 0.1
		# A sensible player: runs when the ball has beaten the field (same judgement as the CPU),
		# and now and then takes a silly risk.
		if m.play_t >= plan["run_at"] and not plan.has("ran") and not plan.has("decided"):
			plan["decided"] = true
			if m._should_run() or rng.randf() < 0.06:
				plan["ran"] = true
				tap(KEY_E)
		if plan.has("ran") and m.play_t >= plan["run_at"] + 1.0 and not plan.has("ran2") and m._should_run():
			plan["ran2"] = true
			tap(KEY_E)
		if plan.has("ran") and plan["back"] and m.play_t >= plan["run_at"] + 0.3 and not plan.has("backed"):
			plan["backed"] = true
			tap(KEY_Q)

	func _field(m) -> void:
		if not plan.has("throw"):
			plan["throw"] = [0, KEY_J, KEY_K][rng.randi_range(0, 2)]
			plan["early"] = rng.randf() < 0.3
		if plan["throw"] == 0 or plan.has("thrown"):
			return
		var gathering: bool = m.holder >= 0
		if gathering or (plan["early"] and m.play_t > 0.8 and m.throw_info.is_empty()):
			plan["thrown"] = true
			tap(plan["throw"])
