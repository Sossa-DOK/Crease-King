extends RefCounted
## Aggregate statistics for the headless stats harness.
##   godot --headless --fixed-fps 30 --path . -- --autotest --stats --matches=20 --overs=20
##   add --human-sim=bat | bowl | both to let a simulated human play the home side.
## match.gd feeds it one call per ball; it prints a table when the run ends.

var matches := 0
var innings := 0
var legal := 0
var runs := 0
var wickets := 0
var all_out := 0
var wides := 0
var no_balls := 0
var dropped := 0
var misfields := 0
var dives := 0
var timeouts := 0
var stuck_ball_replans := 0
var stuck_innings := 0
var bad_endings := 0
var throws := 0
var run_out_chances := 0
var outcomes := {0: 0, 1: 0, 2: 0, 3: 0, 4: 0, 6: 0, 5: 0}   # 5 = "other" (5+ run)
var dismissals := {}
var balls_per_innings: Array = []
var runs_per_innings: Array = []
var shot_kinds := {}
var shot_types := {}     # "attack"/"loft"/"defend"/"leave"/"none" -> [balls, runs, wkts]
# Per-side split (the simulated human side is "home").
var side_runs := {"home": 0, "away": 0}
var side_balls := {"home": 0, "away": 0}
var side_wkts := {"home": 0, "away": 0}
var side_bowl_runs := {"home": 0, "away": 0}
var side_bowl_balls := {"home": 0, "away": 0}
var side_bowl_wkts := {"home": 0, "away": 0}
var wins := {"home": 0, "away": 0, "tie": 0}
var side_dismissals := {"home": {}, "away": {}}
var runouts_by_runs := {}   # runs completed before the run out -> count


## One finished delivery. side: "home"/"away" = batting side.
func ball(o: Dictionary, legal_ball: bool, side: String) -> void:
	var r: int = o.get("runs", 0)
	var other := "away" if side == "home" else "home"
	if o.get("wide", false):
		wides += 1
		return
	if not legal_ball:
		no_balls += 1
	else:
		legal += 1
		side_balls[side] += 1
		side_bowl_balls[other] += 1
		var key: int = r if r <= 4 or r == 6 else 5
		outcomes[key] = outcomes.get(key, 0) + 1
	runs += r
	side_runs[side] += r
	side_bowl_runs[other] += r
	var w: Dictionary = o.get("wicket", {})
	if not w.is_empty():
		var kind: String = w.get("kind", "other")
		dismissals[kind] = dismissals.get(kind, 0) + 1
		side_dismissals[side][kind] = side_dismissals[side].get(kind, 0) + 1
		if kind == "run out":
			runouts_by_runs[r] = runouts_by_runs.get(r, 0) + 1
		side_wkts[side] += 1
		side_bowl_wkts[other] += 1
	var st: String = o.get("shot_type", "none")
	if legal_ball:
		var e: Array = shot_types.get(st, [0, 0, 0])
		e[0] += 1
		e[1] += r
		e[2] += 0 if w.is_empty() else 1
		shot_types[st] = e
	var s: Dictionary = o.get("shot", {})
	if not s.is_empty():
		var k: String = s.get("kind", "?")
		shot_kinds[k] = shot_kinds.get(k, 0) + 1


func end_innings(inn) -> void:
	innings += 1
	wickets += inn.wickets
	if inn.wickets >= 10:
		all_out += 1
	balls_per_innings.append(inn.legal_balls)
	# Sanity checks: a chase can overshoot by at most 5 (a six off target-1); never more than the overs.
	if inn.target > 0 and inn.runs - inn.target > 5:
		bad_endings += 1
	if inn.legal_balls > inn.overs_limit * 6:
		bad_endings += 1
	runs_per_innings.append(inn.runs)


func _pct(n: int, d: int) -> String:
	return "%5.1f%%" % (100.0 * n / maxf(1.0, d))


func report(label: String) -> String:
	var lines: Array = []
	lines.append("==== STATS %s: %d matches, %d innings ====" % [label, matches, innings])
	lines.append("runs/over %.2f  (total extras incl.)   wkts/inn %.2f   all out %d/%d" % [
		runs * 6.0 / maxf(1.0, legal), float(wickets) / maxf(1.0, innings), all_out, innings])
	var bsum := 0
	for b in balls_per_innings:
		bsum += b
	var rmin := 9999
	var rmax := 0
	for r in runs_per_innings:
		rmin = mini(rmin, r)
		rmax = maxi(rmax, r)
	lines.append("avg legal balls/inn %.1f   innings scores min %d max %d avg %.1f" % [
		float(bsum) / maxf(1.0, innings), rmin, rmax, float(runs) / maxf(1.0, innings)])
	lines.append("ball outcomes: dot %s  1 %s  2 %s  3 %s  4 %s  6 %s  5+ %s" % [
		_pct(outcomes[0], legal), _pct(outcomes[1], legal), _pct(outcomes[2], legal), _pct(outcomes[3], legal),
		_pct(outcomes[4], legal), _pct(outcomes[6], legal), _pct(outcomes[5], legal)])
	lines.append("wides/inn %.2f   no-balls/inn %.2f   dropped/inn %.2f   misfields/inn %.2f   dives/inn %.2f" % [
		float(wides) / maxf(1.0, innings), float(no_balls) / maxf(1.0, innings), float(dropped) / maxf(1.0, innings),
		float(misfields) / maxf(1.0, innings), float(dives) / maxf(1.0, innings)])
	var dl: Array = []
	for k in dismissals:
		dl.append("%s %d (%s)" % [k, dismissals[k], _pct(dismissals[k], wickets)])
	lines.append("dismissals: " + ", ".join(dl))
	for side in ["home", "away"]:
		var sd: Array = []
		for k in side_dismissals[side]:
			sd.append("%s %d" % [k, side_dismissals[side][k]])
		lines.append("dism %s batting: %s" % [side, ", ".join(sd)])
	lines.append("dism run outs by runs completed first: %s" % str(runouts_by_runs))
	var sl: Array = []
	for k in shot_kinds:
		sl.append("%s %d" % [k, shot_kinds[k]])
	lines.append("shot contacts: " + ", ".join(sl))
	var tl: Array = []
	for k in shot_types:
		var e: Array = shot_types[k]
		tl.append("%s %d balls %.2f r/b %d w" % [k, e[0], float(e[1]) / maxf(1.0, e[0]), e[2]])
	lines.append("by shot: " + ", ".join(tl))
	lines.append("ball timeouts %d   stuck innings %d   bad innings endings %d   stuck-ball replans %d" % [timeouts, stuck_innings, bad_endings, stuck_ball_replans])
	for side in ["home", "away"]:
		lines.append("%s batting: %.2f rpo, %.2f balls/wkt | bowling: %.2f rpo, %d wkts" % [side,
			side_runs[side] * 6.0 / maxf(1.0, side_balls[side]), float(side_balls[side]) / maxf(1.0, side_wkts[side]),
			side_bowl_runs[side] * 6.0 / maxf(1.0, side_bowl_balls[side]), side_bowl_wkts[side]])
	lines.append("wins: home %d  away %d  tie %d" % [wins["home"], wins["away"], wins["tie"]])
	return "\n".join(lines)
