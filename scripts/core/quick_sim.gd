extends RefCounted
## Instant ball-by-ball simulation that writes believable scorecards straight
## into an Innings object. Used for "Simulate innings" and for World Cup
## fixtures the player isn't in. No nodes, no physics: just weighted odds
## driven by batting/bowling ratings and match situation.

const AI = preload("res://scripts/core/ai.gd")
const Innings = preload("res://scripts/core/innings.gd")


static func _surname(full: String) -> String:
	var parts := full.split(" ")
	return parts[parts.size() - 1]


## Picks a bowler if the innings needs one (start of innings / new over).
static func ensure_bowler(inn, rng: RandomNumberGenerator) -> void:
	if inn.bowler < 0 or (inn.is_over_complete() and inn.this_over.size() >= 6):
		inn.set_bowler(AI.choose_bowler(inn, rng))


## Simulates one delivery. Returns a short code for the ball ("." "1" "4" "W" "wd" ...).
## bat_strength scales the batting side: 1.0 neutral (CPU v CPU, World Cup fixtures); below 1 the batters
## get out more and hit fewer boundaries, above 1 the reverse. match.gd passes it so a simulated CPU innings
## against the human matches the chosen difficulty (see difficulty_bat_strength()).
static func simulate_ball(inn, rng: RandomNumberGenerator, bat_strength: float = 1.0) -> String:
	if inn.finished:
		return ""
	ensure_bowler(inn, rng)
	var bat: float = inn.striker_player()["bat"]
	var bowler_p: Dictionary = inn.bowler_player()
	var bowl: float = bowler_p["bowl"]
	if bowler_p["style"] == "":
		bowl = minf(bowl, 35.0)
	var aggr: float = AI.aggression(inn)
	var edge := (bat - bowl) / 100.0      # -1..1, + favours the batter

	# Extras
	var r := rng.randf()
	if r < 0.022:
		inn.record_wide(0)
		return "wd"
	if r < 0.026:
		var nb_runs := 0 if rng.randf() < 0.6 else rng.randi_range(1, 4)
		inn.record_no_ball(nb_runs, 4 if nb_runs == 4 else 0)
		return "nb"

	# Wicket chance per legal ball (~1 in 20 baseline)
	# Hitting out (short games, death overs) is worth more boundaries and costs more wickets, like the
	# ball-by-ball match engine.
	var hit_out := maxf(0.0, aggr - 0.7)
	var p_w := 0.05 - edge * 0.035 + (aggr - 0.4) * 0.05 + hit_out * 0.08
	if inn.free_hit:
		p_w = 0.0
	if inn.striker_player()["bat"] < 30:
		p_w += 0.02
	p_w = clampf(p_w, 0.012, 0.16)
	if bat_strength != 1.0:
		p_w = clampf(p_w * pow(1.0 / maxf(bat_strength, 0.3), 1.6), 0.008, 0.22)
	if rng.randf() < p_w:
		var w := _wicket(inn, rng)
		var runs_before := 0
		if w["how"].begins_with("run out"):
			runs_before = rng.randi_range(0, 1)
		var res: Dictionary = inn.record_ball(runs_before, 0, w, 0)
		if res["over_done"] and not inn.finished:
			inn.set_bowler(AI.choose_bowler(inn, rng))
		return "W"

	# Runs off the bat
	var p6 := clampf(0.025 + aggr * 0.06 + hit_out * 0.2 + edge * 0.04, 0.004, 0.16)
	var p4 := clampf(0.07 + aggr * 0.06 + hit_out * 0.14 + edge * 0.06, 0.02, 0.24)
	if bat_strength != 1.0:
		p6 *= bat_strength
		p4 *= bat_strength
	var p3 := 0.012
	var p2 := 0.07 + edge * 0.02
	var p1 := clampf(0.34 + edge * 0.05 - aggr * 0.04, 0.2, 0.45)
	var x := rng.randf()
	var runs := 0
	var boundary := 0
	if x < p6:
		runs = 6
		boundary = 6
	elif x < p6 + p4:
		runs = 4
		boundary = 4
	elif x < p6 + p4 + p3:
		runs = 3
	elif x < p6 + p4 + p3 + p2:
		runs = 2
	elif x < p6 + p4 + p3 + p2 + p1:
		runs = 1
	# Don't run past the target
	if inn.target > 0 and boundary == 0:
		runs = mini(runs, maxi(inn.runs_needed(), 0)) if inn.runs_needed() > 0 else runs
	var res2: Dictionary = inn.record_ball(runs, 0, {}, boundary)
	if res2["over_done"] and not inn.finished:
		inn.set_bowler(AI.choose_bowler(inn, rng))
	return "." if runs == 0 else str(runs)


static func _wicket(inn, rng: RandomNumberGenerator) -> Dictionary:
	var bowler_p: Dictionary = inn.bowler_player()
	var bname := _surname(bowler_p["name"])
	var spin: bool = AI.is_spin(bowler_p["style"])
	var players: Array = inn.bowling["players"]
	var fielder := ""
	var keeper := ""
	for i in players.size():
		if players[i]["keeper"]:
			keeper = _surname(players[i]["name"])
	var picks: Array = []
	for i in players.size():
		if i != inn.bowler and not players[i]["keeper"]:
			picks.append(i)
	fielder = _surname(players[picks[rng.randi_range(0, picks.size() - 1)]]["name"])
	if keeper == "":
		keeper = fielder
	var x := rng.randf()
	var striker: int = inn.striker
	if x < 0.43:
		return {"how": "c %s b %s" % [fielder, bname], "slot": striker, "new_on_strike": true}
	if x < 0.56:
		return {"how": "c %s b %s" % [keeper, bname], "slot": striker, "new_on_strike": true}
	if x < 0.73:
		return {"how": "b %s" % bname, "slot": striker}
	if x < 0.84:
		return {"how": "lbw b %s" % bname, "slot": striker}
	if x < 0.87:
		return {"how": "c & b %s" % bname, "slot": striker, "new_on_strike": true}
	if spin and x < 0.92:
		return {"how": "st %s b %s" % [keeper, bname], "slot": striker}
	var slot: int = striker if rng.randf() < 0.55 else inn.non_striker
	return {"how": "run out (%s)" % fielder, "slot": slot, "bowler_credit": false}


## Batting strength of a CPU side simulated against the human at difficulty 0 Easy / 1 Normal / 2 Hard:
## playing it out, the CPU bats worse on Easy and better on Hard, so a simulated innings does the same.
static func difficulty_bat_strength(difficulty: int) -> float:
	return [0.85, 1.0, 1.12][clampi(difficulty, 0, 2)]


## Simulates until the innings ends, or until `max_legal_balls` more legal balls.
static func simulate_innings(inn, rng: RandomNumberGenerator, max_legal_balls: int = -1,
		bat_strength: float = 1.0) -> void:
	var start: int = inn.legal_balls
	var guard := 0
	while not inn.finished and guard < 2000:
		guard += 1
		simulate_ball(inn, rng, bat_strength)
		if max_legal_balls > 0 and inn.legal_balls - start >= max_legal_balls and inn.is_over_complete():
			break


## Simulates a whole match. team dicts like Teams.get_team(). bat_first 0 = home.
## Returns {"innings": [inn1, inn2], "winner": 0 home / 1 away / -1 tie, "text": String}
static func simulate_match(home: Dictionary, away: Dictionary, overs: int, bat_first: int,
		rng: RandomNumberGenerator) -> Dictionary:
	var first: Dictionary = home if bat_first == 0 else away
	var second: Dictionary = away if bat_first == 0 else home
	var a := Innings.new()
	a.setup(first, second, overs)
	simulate_innings(a, rng)
	var b := Innings.new()
	b.setup(second, first, overs, a.runs + 1)
	simulate_innings(b, rng)
	var winner := -1
	var text := "Match tied"
	if b.runs > a.runs:
		winner = 1 - bat_first
		var wk: int = 10 - b.wickets
		text = "%s won by %d wicket%s" % [second["name"], wk, "" if wk == 1 else "s"]
	elif a.runs > b.runs:
		winner = bat_first
		var rr: int = a.runs - b.runs
		text = "%s won by %d run%s" % [first["name"], rr, "" if rr == 1 else "s"]
	return {"innings": [a, b], "winner": winner, "text": text}
