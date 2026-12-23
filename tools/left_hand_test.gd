extends Node
## Left-handed batters: godot --headless --path . res://tools/left_hand_test.tscn
## Checks that a left-hander's shots, field, stance, wides and lbws are the mirror image of a right-hander's,
## that swing follows the batter while spin does not, and that every squad has some of each.
const Del = preload("res://scripts/core/deliveries.gd")
const BP = preload("res://scripts/core/ball_physics.gd")
const Shot = preload("res://scripts/core/shot_model.gd")
const Teams = preload("res://scripts/core/teams.gd")
const Nations = preload("res://scripts/core/nations.gd")

var bad := 0


func _ready() -> void:
	_check_squads()
	_check_shots()
	_check_deliveries()
	await _check_match()
	print("LEFT HAND TEST ", "PASSED" if bad == 0 else "FAILED (%d)" % bad)
	Game.quit(1 if bad > 0 else 0)


func _ok(what: String, pass_it: bool) -> void:
	if not pass_it:
		bad += 1
		print("FAILED: ", what)


func _check_squads() -> void:
	var sides: Array = []
	for i in Teams.count():
		sides.append(Teams.get_team(i))
	for i in Nations.count():
		sides.append(Nations.get_team(i))
	for t: Dictionary in sides:
		var left := 0
		for p: Dictionary in t["players"]:
			left += 1 if p["left"] else 0
		_ok("%s has 2-5 left-handers (%d)" % [t["name"], left], left >= 2 and left <= 5)


## The same ball and shot, mirrored, with the same dice: the result must be the exact mirror image.
func _check_shots() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var kinds := {}
	for i in 4000:
		var ang := NAN if i % 4 == 0 else rng.randf_range(-170.0, 170.0)
		var ball := Vector3(rng.randf_range(-1.2, 1.1), rng.randf_range(0.1, 2.1), BP.CONTACT_Z)
		var vel := Vector3(rng.randf_range(-2.0, 2.0), rng.randf_range(-3.0, 3.0), -rng.randf_range(18.0, 38.0))
		var a := {"shot": ["attack", "attack", "defend"][i % 3], "loft": i % 5 == 0, "angle": ang,
			"delta": rng.randfn(0.0, 0.05), "ball": ball, "ball_vel": vel, "length": rng.randf_range(-1.0, 10.0),
			"deviation": rng.randf_range(-2.0, 2.0), "skill": 60, "rng": RandomNumberGenerator.new()}
		var b := a.duplicate()
		b["left"] = true
		b["ball"] = Shot.mirror_x(ball)
		b["ball_vel"] = Shot.mirror_x(vel)
		b["angle"] = -ang
		b["rng"] = RandomNumberGenerator.new()
		a["rng"].seed = i
		b["rng"].seed = i
		var ra := Shot.resolve(a)
		var rb := Shot.resolve(b)
		kinds[ra["kind"]] = true
		var same: bool = ra["kind"] == rb["kind"] and ra["played_on"] == rb["played_on"] \
			and (ra["vel"] as Vector3).is_equal_approx(Shot.mirror_x(rb["vel"]))
		if not same:
			_ok("shot %d mirrors: %s / %s" % [i, ra, rb], false)
			return
	for k in ["clean", "edge", "inside_edge", "top_edge", "miss"]:
		_ok("shot kinds covered: %s" % k, kinds.has(k))


## Swing is relative to the batter; breaks and cutters keep turning the bowler's way.
func _check_deliveries() -> void:
	for d in [["pace", "Outswinger", "swing", true], ["pace", "Inswinger", "swing", true],
			["pace", "Off Cutter", "deviation", false], ["off_spin", "Off Break", "deviation", false],
			["leg_spin", "Leg Break", "deviation", false], ["leg_spin", "Googly", "deviation", false]]:
		var v := []
		for left in [false, true]:
			var rng := RandomNumberGenerator.new()
			rng.seed = 3
			var prof := Del.profile({"name": "Test", "bowl": 75, "style": d[0]})
			v.append(Del.build(prof, d[1], 0.0, 5.0, 1.0, 1.0, rng, left)[d[2]])
		_ok("%s to a left-hander" % d[1], is_equal_approx(v[1], -v[0] if d[3] else v[0]) and absf(v[0]) > 0.1)


func _check_match() -> void:
	Game.human_side = -1
	Game.home_team = 0
	Game.away_team = 1
	Game.batting_first = 0
	Game.start_match()
	var m = load("res://scenes/match.tscn").instantiate()
	add_child(m)
	m.set_process(false)
	await get_tree().process_frame
	var inn = Game.cur()
	inn.set_bowler(8)
	var homes := []
	for left in [false, true]:
		inn.striker_player()["left"] = left
		inn.non_striker_player()["left"] = not left
		m._reset_for_ball()
		var h := {}
		for i in m.fielders.size():
			if i != m.bowler_i:
				h[m.fielder_data[i]["pos_name"]] = m.fielder_data[i]["home"]
		h["striker"] = m.batters[0].position
		h["umpire"] = m.umpire2.position
		homes.append(h)
		var hand := -1.0 if left else 1.0
		_ok("striker's body mirrored", m.batters[0].mirror.scale.x == hand)
		_ok("non-striker keeps their own hand", m.batters[1].mirror.scale.x == -hand)
		_ok("compass labels follow the striker", m.hud._striker_left == left)
		_ok("point is on the off side, square leg on the leg side", h["Point"].x * hand < 0.0 and h["Square Leg"].x * hand > 0.0)
		# Wides: tighter down leg than outside off, measured from the striker's own leg side.
		for w in [[-0.9, false], [-1.0, true], [0.7, false], [0.85, true]]:
			m.outcome = {}
			m.shot_input = {}
			m.no_ball = false
			m.path = {"at_stumps": Vector3(w[0] * hand, 0.5, -BP.STUMPS_Z)}
			var strike := [inn.striker, inn.non_striker]
			m._keeper_takes()
			inn.striker = strike[0]   # these balls can complete an over, which swaps the strike
			inn.non_striker = strike[1]
			_ok("wide at %.2f (left %s)" % [w[0], left], m.outcome.get("wide", false) == w[1])
			m._reset_for_ball()
		# Pitched outside leg: hits the pad and would hit the stumps, but can't be lbw.
		for x in [0.4, -0.05]:
			var outs := 0
			for n in 60:
				m.outcome = {}
				m.would_hit = true
				m.no_ball = false
				m.t_close = 0.0
				m.spec = {"full_toss": false}
				m.path = {"times": PackedFloat32Array([0.0, 1.0]), "bounce_point": Vector3(x * hand, 0, -4),
					"points": PackedVector3Array([Vector3(0.1 * hand, 0.3, -9.9), Vector3(0.1 * hand, 0.3, -9.9)]),
					"at_stumps": Vector3(0, 0.3, -BP.STUMPS_Z)}
				inn.wickets = 0
				inn.free_hit = false
				var keep := [inn.striker, inn.non_striker, inn.next_in]
				m._check_pad()
				outs += 1 if m.outcome.has("wicket") else 0
				inn.striker = keep[0]
				inn.non_striker = keep[1]
				inn.next_in = keep[2]
				inn.finished = false
			_ok("lbw pitching at %.2f (left %s): %d of 60" % [x, left, outs], outs == 0 if x > 0.3 else outs > 5)
	for k in homes[0]:
		_ok("%s mirrors" % k, homes[1].has(k) and (homes[0][k] as Vector3).is_equal_approx(Shot.mirror_x(homes[1].get(k, Vector3.ZERO))))
	m.queue_free()
