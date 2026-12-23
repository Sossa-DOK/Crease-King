extends Node
## Bowling variety: godot --headless --path . res://tools/bowling_test.tscn   (add -- --table to print every ball)
## Checks that every delivery is hittable and really different from the others, that left-arm and round the
## wicket mirror properly, and that computer bowlers mix it up without spraying it everywhere.
const AI = preload("res://scripts/core/ai.gd")
const BP = preload("res://scripts/core/ball_physics.gd")
const Del = preload("res://scripts/core/deliveries.gd")
const Teams = preload("res://scripts/core/teams.gd")
const Nations = preload("res://scripts/core/nations.gd")
const Innings = preload("res://scripts/core/innings.gd")

var bad := 0


func _ready() -> void:
	_check_deliveries()
	_check_hands()
	_check_squads()
	_check_computer()
	print("BOWLING TEST ", "PASSED" if bad == 0 else "FAILED (%d)" % bad)
	Game.quit(1 if bad > 0 else 0)


func _ok(what: String, pass_it: bool) -> void:
	if not pass_it:
		bad += 1
		print("FAILED: ", what)


func _prof(style: String, left := false) -> Dictionary:
	return Del.profile({"name": "Test Bowler", "bowl": 80, "style": style, "left_arm": left})


func _check_deliveries() -> void:
	var table := "--table" in OS.get_cmdline_user_args()
	for style in ["pace", "medium", "off_spin", "leg_spin"]:
		var prof := _prof(style)
		var seen := []
		_ok("%s has at least 7 deliveries" % style, prof["types"].size() >= 7)
		for t: String in prof["types"]:
			var s := Del.build(prof, t, 0.0, Del.start_length(t), 0.9, 0.74, null)
			var p := BP.delivery_path(s)
			var c: Vector3 = p["at_contact"]
			var st: Vector3 = p["at_stumps"]
			if table:
				print("%-9s %-14s %3d km/h  bat in %.2f s  off the straight: bat %+.2f stumps %+.2f  height: bat %.2f stumps %.2f" \
					% [style, t, s["kmh"], p["t_contact"], c.x - lerpf(s["release"].x, 0.0, (s["release"].z - c.z) / (s["release"].z + BP.STUMPS_Z)), st.x, c.y, st.y])
			_ok("%s %s is within reach" % [style, t], c.y < 1.95 and st.y < 1.7 and absf(c.x) < 0.9)
			# Different in at least one way the batter can see: movement, pace or bounce.
			var sig := [st.x / 0.16, s["kmh"] / 7.0, st.y / 0.14, s["target"].z / 1.4, s["swing"] / 2.0]
			for o in seen:
				var gap := 0.0
				for i in sig.size():
					gap = maxf(gap, absf(sig[i] - o[1][i]))
				_ok("%s: %s and %s are different balls (%.2f)" % [style, t, o[0], gap], gap >= 1.0)
			seen.append([t, sig])


## A left-arm bowler to a left-hander is the exact mirror image of right-arm to right-hander.
func _check_hands() -> void:
	for style in ["pace", "medium", "off_spin", "leg_spin"]:
		for t: String in _prof(style)["types"]:
			for rnd in [false, true]:
				var a := BP.delivery_path(Del.build(_prof(style), t, -0.1, 5.0, 0.9, 0.74, null, false, rnd))
				var b := BP.delivery_path(Del.build(_prof(style, true), t, 0.1, 5.0, 0.9, 0.74, null, true, rnd))
				_ok("%s %s mirrors left-arm" % [style, t], absf(a["at_stumps"].x + b["at_stumps"].x) < 0.001)
		var r := _prof(style)
		_ok("%s: over and round are on opposite sides" % style, Del.release_point(r, false).x < 0.0 and Del.release_point(r, true).x > 0.5)
		_ok("%s: left-arm over is the mirror of right-arm over" % style,
			is_equal_approx(Del.release_point(r, false).x, -Del.release_point(_prof(style, true), false).x))


func _check_squads() -> void:
	for t: Dictionary in range(Teams.count()).map(Teams.get_team) + range(Nations.count()).map(Nations.get_team):
		var left := 0
		var labels := {}
		for p: Dictionary in t["players"]:
			if p["style"] != "" and p["bowl"] >= 55:
				left += 1 if p["left_arm"] else 0
				labels[Del.style_label(p)] = true
		_ok("%s has a left-arm bowler and 3+ kinds of bowling (%s)" % [t["name"], labels.keys()], left >= 1 and labels.size() >= 3)


## Plans 60 balls for each kind of bowler and looks at what comes out.
func _check_computer() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var inn = Innings.new()
	inn.setup(Teams.get_team(0), Teams.get_team(1), 20)
	for style in ["pace", "medium", "off_spin", "leg_spin"]:
		for left_bat in [false, true]:
			for rnd in [false, true]:
				var prof := _prof(style)
				var recent := []
				var used := {}
				var wides := 0
				var after_four := 0
				for i in 120:
					var d := AI.choose_delivery(prof, inn, rng, {"left_bat": left_bat, "round": rnd, "bat": 70, "recent": recent})
					if recent.size() > 0 and recent[-1]["runs"] == 4 and recent[-1]["type"] == d["type"]:
						after_four += 1
					recent.append({"type": d["type"], "runs": 4 if i % 6 == 0 else 0})
					used[d["type"]] = int(used.get(d["type"], 0)) + 1
					var st: Vector3 = BP.delivery_path(Del.build(prof, d["type"], d["line"], d["length"], 0.87, 0.74, rng, left_bat, rnd)).get("at_stumps", Vector3.ZERO)
					var x := st.x * (-1.0 if left_bat else 1.0)
					wides += 1 if x < -0.95 or x > 0.78 or st.y > 1.7 else 0
				var who := "%s to %s, %s" % [style, "lh" if left_bat else "rh", "round" if rnd else "over"]
				_ok("%s: uses all its deliveries (%s)" % [who, used], used.size() >= prof["types"].size() - 1)
				_ok("%s: no delivery is more than half of them" % who, used.values().max() <= 60)
				_ok("%s: wides %d of 120" % [who, wides], wides <= 12)
				_ok("%s: repeated the ball just hit for four %d of 20 times" % [who, after_four], after_four <= 8)
