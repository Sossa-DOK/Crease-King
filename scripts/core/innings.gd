extends RefCounted
## Scoring state for one innings: total, wickets, balls, batting and bowling cards.
## Pure data + rules, no nodes, so it can be tested headless.

const Teams = preload("res://scripts/core/teams.gd")

var batting: Dictionary   # team dict
var bowling: Dictionary   # team dict
var overs_limit := 5
var target := -1          # runs needed to win (second innings), -1 if none

var runs := 0
var wickets := 0
var legal_balls := 0
var extras := {"wides": 0, "no_balls": 0, "byes": 0, "leg_byes": 0}

var bat_cards: Array = []     # per batting-order slot
var bowl_cards: Dictionary = {}  # player index -> card
var bowl_order: Array = []    # bowler indices in order of first over
var fow: Array = []           # [{"score", "wicket", "name", "over"}]

var striker := 0              # batting-order slot
var non_striker := 1
var next_in := 2
var bowler := -1              # bowling side player index
var last_bowler := -1
var this_over: Array = []     # strings like ".", "1", "4", "W", "wd"
var over_runs := 0
var maiden_possible := true
var free_hit := false
var finished := false


func setup(bat_team: Dictionary, bowl_team: Dictionary, overs: int, tgt: int = -1) -> void:
	batting = bat_team
	bowling = bowl_team
	overs_limit = overs
	target = tgt
	bat_cards.clear()
	for p in batting["players"]:
		bat_cards.append({"name": p["name"], "runs": 0, "balls": 0, "fours": 0, "sixes": 0,
			"out": false, "how": "", "batted": false})
	bat_cards[0]["batted"] = true
	bat_cards[1]["batted"] = true


func max_overs_per_bowler() -> int:
	return maxi(1, int(ceil(overs_limit / 5.0)))


func bowler_card(idx: int) -> Dictionary:
	if not bowl_cards.has(idx):
		bowl_cards[idx] = {"name": bowling["players"][idx]["name"], "balls": 0, "runs": 0,
			"wickets": 0, "maidens": 0, "wides": 0, "no_balls": 0}
		bowl_order.append(idx)
	return bowl_cards[idx]


func set_bowler(idx: int) -> void:
	bowler = idx
	bowler_card(idx)
	this_over.clear()
	over_runs = 0
	maiden_possible = true


func overs_text(balls: int = -1) -> String:
	if balls < 0:
		balls = legal_balls
	return "%d.%d" % [balls / 6, balls % 6]


func balls_remaining() -> int:
	return overs_limit * 6 - legal_balls


func runs_needed() -> int:
	return target - runs if target > 0 else -1


func run_rate() -> float:
	return 0.0 if legal_balls == 0 else runs * 6.0 / legal_balls


func required_rate() -> float:
	if target <= 0 or balls_remaining() <= 0:
		return 0.0
	return runs_needed() * 6.0 / balls_remaining()


func striker_card() -> Dictionary:
	return bat_cards[striker]


func non_striker_card() -> Dictionary:
	return bat_cards[non_striker]


func striker_player() -> Dictionary:
	return batting["players"][striker]


func non_striker_player() -> Dictionary:
	return batting["players"][non_striker]


func bowler_player() -> Dictionary:
	return bowling["players"][bowler]


## Records a legal delivery. bat_runs go to the striker, byes are extras.
## wicket: {} or {"how": String, "slot": batting slot out, "bowler_credit": bool}
## Returns a dict describing over/innings changes.
func record_ball(bat_runs: int, byes: int = 0, wicket: Dictionary = {}, boundary: int = 0) -> Dictionary:
	var card := striker_card()
	var bc := bowler_card(bowler)
	card["balls"] += 1
	card["runs"] += bat_runs
	if boundary == 4:
		card["fours"] += 1
	elif boundary == 6:
		card["sixes"] += 1
	runs += bat_runs + byes
	extras["byes"] += byes
	bc["runs"] += bat_runs
	bc["balls"] += 1
	legal_balls += 1
	over_runs += bat_runs + byes
	if bat_runs > 0:
		maiden_possible = false
	free_hit = false
	var sym := "."
	if wicket.size() > 0:
		sym = "W"
	elif boundary > 0:
		sym = str(boundary)
	elif bat_runs + byes > 0:
		sym = str(bat_runs + byes)
	this_over.append(sym)
	var res := {"wicket": false, "over_done": false}
	if wicket.size() > 0:
		_apply_wicket(wicket, bc)
		res["wicket"] = true
	# Strike changes on odd runs (unless the wicket already handled positions).
	if (bat_runs + byes) % 2 == 1:
		swap_strike()
	if legal_balls % 6 == 0:
		res["over_done"] = true
		_end_over(bc)
	_check_finished()
	return res


## Wide: 1 + any runs run. Not a legal ball.
func record_wide(extra_runs: int = 0) -> void:
	var total := 1 + extra_runs
	runs += total
	extras["wides"] += total
	var bc := bowler_card(bowler)
	bc["runs"] += total
	bc["wides"] += 1
	over_runs += total
	maiden_possible = false
	this_over.append("wd" if extra_runs == 0 else "%dwd" % total)
	if extra_runs % 2 == 1:
		swap_strike()
	_check_finished()


## No ball: 1 extra + bat runs, striker faces a ball, next ball is a free hit.
func record_no_ball(bat_runs: int = 0, boundary: int = 0) -> void:
	runs += 1 + bat_runs
	extras["no_balls"] += 1
	var card := striker_card()
	card["balls"] += 1
	card["runs"] += bat_runs
	if boundary == 4:
		card["fours"] += 1
	elif boundary == 6:
		card["sixes"] += 1
	var bc := bowler_card(bowler)
	bc["runs"] += 1 + bat_runs
	bc["no_balls"] += 1
	over_runs += 1 + bat_runs
	maiden_possible = false
	this_over.append("nb" if bat_runs == 0 else "nb+%d" % bat_runs)
	free_hit = true
	if bat_runs % 2 == 1:
		swap_strike()
	_check_finished()


## Run out on a wide/no ball etc: wicket without a legal ball.
func record_extra_wicket(wicket: Dictionary) -> void:
	_apply_wicket(wicket, bowler_card(bowler))
	this_over.append("W")
	_check_finished()


func _apply_wicket(wicket: Dictionary, bc: Dictionary) -> void:
	var slot: int = wicket.get("slot", striker)
	var c: Dictionary = bat_cards[slot]
	c["out"] = true
	c["how"] = wicket.get("how", "out")
	wickets += 1
	if wicket.get("bowler_credit", true):
		bc["wickets"] += 1
	fow.append({"score": runs, "wicket": wickets, "name": c["name"], "over": overs_text()})
	if wickets >= 10 or next_in >= bat_cards.size():
		return
	var new_slot := next_in
	next_in += 1
	bat_cards[new_slot]["batted"] = true
	if slot == striker:
		striker = new_slot
	else:
		non_striker = new_slot
	# Caught: the new batter takes strike.
	if wicket.get("new_on_strike", false) and slot != striker and new_slot == non_striker:
		swap_strike()


func _end_over(bc: Dictionary) -> void:
	if maiden_possible and this_over.size() >= 6:
		bc["maidens"] += 1
	last_bowler = bowler
	swap_strike()


func swap_strike() -> void:
	var t := striker
	striker = non_striker
	non_striker = t


func _check_finished() -> void:
	# All out at 10 wickets, or sooner for a squad of fewer than 11 (no one left to come in).
	if wickets >= mini(10, bat_cards.size() - 1) or legal_balls >= overs_limit * 6:
		finished = true
	if target > 0 and runs >= target:
		finished = true


func is_over_complete() -> bool:
	return legal_balls > 0 and legal_balls % 6 == 0


## Bowlers allowed to bowl the next over (has a style, not the last bowler, quota left).
func eligible_bowlers() -> Array:
	var out: Array = []
	var cap := max_overs_per_bowler()
	for i in bowling["players"].size():
		var p: Dictionary = bowling["players"][i]
		if p["style"] == "" or i == last_bowler:
			continue
		var balls_bowled: int = bowl_cards[i]["balls"] if bowl_cards.has(i) else 0
		if balls_bowled >= cap * 6:
			continue
		out.append(i)
	if out.is_empty():
		# Safety net for tiny squads: anyone but the last bowler.
		for i in bowling["players"].size():
			if i != last_bowler:
				out.append(i)
	return out


func summary() -> String:
	return "%s %d/%d (%s ov)" % [batting["short"], runs, wickets, overs_text()]


func extras_total() -> int:
	return extras["wides"] + extras["no_balls"] + extras["byes"] + extras["leg_byes"]
