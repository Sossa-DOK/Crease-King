extends Node
## Quick-sim sanity check: godot --headless --path . res://tools/sim_test.tscn
const QuickSim = preload("res://scripts/core/quick_sim.gd")
const Teams = preload("res://scripts/core/teams.gd")
func _ready() -> void:
	var bad := _check_rosters()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for overs in [5, 20]:
		var runs := 0.0
		var wk := 0.0
		var allout := 0
		var n := 200
		var t0 := Time.get_ticks_msec()
		for i in n:
			var m: Dictionary = QuickSim.simulate_match(Teams.get_team(i % 8), Teams.get_team((i + 3) % 8), overs, i % 2, rng)
			var a = m["innings"][0]
			runs += a.runs
			wk += a.wickets
			if a.wickets >= 10: allout += 1
		print("overs %d: avg 1st inns %.1f/%.1f, rpo %.2f, all out %d%%, %d ms" % [overs, runs / n, wk / n, runs / n / overs, allout * 100 / n, Time.get_ticks_msec() - t0])
	var ex: Dictionary = QuickSim.simulate_match(Teams.get_team(0), Teams.get_team(1), 20, 0, rng)
	print(ex["text"], " | ", ex["innings"][0].summary(), " | ", ex["innings"][1].summary())
	for c in ex["innings"][0].bat_cards:
		if c["batted"]: print("  ", c["name"], " ", c["how"] if c["out"] else "not out", " ", c["runs"], "(", c["balls"], ")")
	print("roster problems: ", bad)
	print("SIM TEST ", "PASSED" if bad == 0 else "FAILED")
	Game.quit(1 if bad > 0 else 0)


## Every side (club teams and nations): 11 players, exactly one keeper, at least 5 bowlers
## (enough to bowl 20 overs at the per-bowler limit), unique names/shorts, sane ratings.
func _check_rosters() -> int:
	var Nations = preload("res://scripts/core/nations.gd")
	var bad := 0
	var names := {}
	var shorts := {}
	var sides: Array = []
	for i in Teams.count():
		sides.append(Teams.get_team(i))
	for i in Nations.count():
		sides.append(Nations.get_team(i))
	for t: Dictionary in sides:
		var keepers := 0
		var bowlers := 0
		if shorts.has(t["short"]):
			print("ROSTER: duplicate short ", t["short"])
			bad += 1
		shorts[t["short"]] = true
		if t["players"].size() != 11:
			print("ROSTER: %s has %d players" % [t["name"], t["players"].size()])
			bad += 1
		for p: Dictionary in t["players"]:
			if p["keeper"]:
				keepers += 1
			if p["style"] != "":
				bowlers += 1
				if not (p["style"] in ["pace", "medium", "off_spin", "leg_spin"]):
					print("ROSTER: bad style ", p["style"])
					bad += 1
			if int(p["bat"]) < 0 or int(p["bat"]) > 100 or int(p["bowl"]) < 0 or int(p["bowl"]) > 100:
				print("ROSTER: rating out of range for ", p["name"])
				bad += 1
			if names.has(p["name"]):
				print("ROSTER: duplicate player name ", p["name"])
				bad += 1
			names[p["name"]] = true
		if keepers != 1 or bowlers < 5:
			print("ROSTER: %s keepers %d bowlers %d" % [t["name"], keepers, bowlers])
			bad += 1
	return bad
