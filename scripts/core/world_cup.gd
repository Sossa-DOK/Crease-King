extends RefCounted
## World Cup tournament model: 10 nations, 2 groups of 5 (single round robin),
## top two into the semi-finals (A1 v B2, B1 v A2), then the final.
## Pure data + rules (no nodes) so it can be saved as JSON and self-tested.
##
## Points: win 2, tie / no result 1, loss 0.
## Table order: points, then net run rate, then wins, then name.
## Net run rate = runs scored / overs faced - runs conceded / overs bowled,
## where a side bowled out counts as having faced its full allocation of overs.
## Knockout ties: a super over (one over a side, two wickets) is simulated, repeated up
## to 5 times; if it is still level the higher group finisher goes through
## (group winner beats runner-up; equal finish -> better group NRR).

const Nations = preload("res://scripts/core/nations.gd")
const QuickSim = preload("res://scripts/core/quick_sim.gd")
const Innings = preload("res://scripts/core/innings.gd")

const SAVE_PATH := "user://world_cup.save"
const GROUP_ROUNDS := 5
const SF_ROUND := 6
const FINAL_ROUND := 7
const SAVE_VERSION := 1

var s: Dictionary = {}


# ------------------------------------------------------------------ creation

func new_tournament(player: int, overs: int, difficulty: int, rng: RandomNumberGenerator) -> void:
	var order: Array = []
	for i in Nations.count():
		order.append(i)
	# Random draw into two groups.
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	var ga: Array = order.slice(0, 5)
	var gb: Array = order.slice(5, 10)
	s = {
		"version": SAVE_VERSION, "player": player, "overs": overs, "difficulty": difficulty,
		"groups": [ga, gb], "fixtures": [], "champion": -1, "seed": rng.randi(),
	}
	var fid := 0
	for g in 2:
		var teams: Array = s["groups"][g]
		var rounds := _round_robin(teams)
		for r in rounds.size():
			for pair in rounds[r]:
				s["fixtures"].append(_fixture(fid, "AB"[g], r + 1, pair[0], pair[1]))
				fid += 1


static func _fixture(id: int, stage: String, rnd: int, home: int, away: int) -> Dictionary:
	return {"id": id, "stage": stage, "round": rnd, "home": home, "away": away, "played": false,
		"winner": -1, "h_runs": 0, "h_wkts": 0, "h_balls": 0, "h_nrr_balls": 0,
		"a_runs": 0, "a_wkts": 0, "a_balls": 0, "a_nrr_balls": 0, "text": "", "by_player": false,
		"bat_first": ""}


## Circle method for 5 teams (one bye per round): 5 rounds of 2 matches.
func _round_robin(teams: Array) -> Array:
	var t: Array = teams.duplicate()
	t.append(-1)   # bye
	var n := t.size()
	var rounds: Array = []
	for r in n - 1:
		var games: Array = []
		for i in n / 2:
			var a: int = t[i]
			var b: int = t[n - 1 - i]
			if a >= 0 and b >= 0:
				games.append([a, b] if (r + i) % 2 == 0 else [b, a])
		rounds.append(games)
		# rotate all but the first
		var last = t.pop_back()
		t.insert(1, last)
	return rounds


# ------------------------------------------------------------------ queries

func active() -> bool:
	return not s.is_empty()


func player() -> int:
	return int(s["player"])


func overs() -> int:
	return int(s["overs"])


func fixtures() -> Array:
	return s["fixtures"]


func fixture(id: int) -> Dictionary:
	for f in s["fixtures"]:
		if int(f["id"]) == id:
			return f
	return {}


func group_of(team: int) -> int:
	for g in 2:
		if team in s["groups"][g]:
			return g
	return -1


func is_done() -> bool:
	return int(s["champion"]) >= 0


## Lowest round that still has an unplayed fixture (or 0 if none).
func current_round() -> int:
	var best := 999
	for f in s["fixtures"]:
		if not f["played"]:
			best = mini(best, int(f["round"]))
	return 0 if best == 999 else best


func round_fixtures(rnd: int) -> Array:
	var out: Array = []
	for f in s["fixtures"]:
		if int(f["round"]) == rnd:
			out.append(f)
	return out


## The player's unplayed fixture in the current round, or {}.
func player_next() -> Dictionary:
	var rnd := current_round()
	for f in round_fixtures(rnd):
		if not f["played"] and (int(f["home"]) == player() or int(f["away"]) == player()):
			return f
	return {}


func player_alive() -> bool:
	if is_done():
		return false
	var me := player()
	var in_sf := false
	for f in s["fixtures"]:
		var mine := int(f["home"]) == me or int(f["away"]) == me
		if not mine or not is_ko(f):
			continue
		if f["stage"] != "F":
			in_sf = true
		if f["played"] and int(f["winner"]) != me:
			return false
	if _has_round(SF_ROUND) and not in_sf:
		return false
	return true


## The player's already-played fixture in the current round, or {}.
func player_done_this_round() -> Dictionary:
	for f in round_fixtures(current_round()):
		if f["played"] and (int(f["home"]) == player() or int(f["away"]) == player()):
			return f
	return {}


func stage_name(rnd: int = -1) -> String:
	if rnd < 0:
		rnd = current_round()
	if is_done():
		return "Tournament complete"
	if rnd <= GROUP_ROUNDS:
		return "Group stage - round %d of %d" % [rnd, GROUP_ROUNDS]
	if rnd == SF_ROUND:
		return "Semi-finals"
	return "Final"


## Group table rows sorted. Each: {team, p, w, l, t, pts, rf, bf, ra, ba, nrr}
func table(g: int) -> Array:
	var rows := {}
	for t in s["groups"][g]:
		rows[int(t)] = {"team": int(t), "p": 0, "w": 0, "l": 0, "t": 0, "pts": 0,
			"rf": 0, "bf": 0, "ra": 0, "ba": 0, "nrr": 0.0}
	for f in s["fixtures"]:
		if f["stage"] != "AB"[g] or not f["played"]:
			continue
		var h: Dictionary = rows[int(f["home"])]
		var a: Dictionary = rows[int(f["away"])]
		h["p"] += 1
		a["p"] += 1
		h["rf"] += int(f["h_runs"])
		h["bf"] += int(f["h_nrr_balls"])
		h["ra"] += int(f["a_runs"])
		h["ba"] += int(f["a_nrr_balls"])
		a["rf"] += int(f["a_runs"])
		a["bf"] += int(f["a_nrr_balls"])
		a["ra"] += int(f["h_runs"])
		a["ba"] += int(f["h_nrr_balls"])
		var w := int(f["winner"])
		if w < 0:
			h["t"] += 1
			a["t"] += 1
			h["pts"] += 1
			a["pts"] += 1
		elif w == int(f["home"]):
			h["w"] += 1
			a["l"] += 1
			h["pts"] += 2
		else:
			a["w"] += 1
			h["l"] += 1
			a["pts"] += 2
	var out: Array = rows.values()
	for r in out:
		r["nrr"] = nrr(int(r["rf"]), int(r["bf"]), int(r["ra"]), int(r["ba"]))
	out.sort_custom(func(x, y):
		if x["pts"] != y["pts"]:
			return x["pts"] > y["pts"]
		if absf(x["nrr"] - y["nrr"]) > 0.00001:
			return x["nrr"] > y["nrr"]
		if x["w"] != y["w"]:
			return x["w"] > y["w"]
		return Nations.name_of(x["team"]) < Nations.name_of(y["team"]))
	return out


static func nrr(rf: int, bf: int, ra: int, ba: int) -> float:
	var f := 0.0 if bf <= 0 else float(rf) * 6.0 / float(bf)
	var c := 0.0 if ba <= 0 else float(ra) * 6.0 / float(ba)
	return f - c


static func nrr_text(v: float) -> String:
	return ("+%.3f" % v) if v >= 0.0 else ("%.3f" % v)


# ------------------------------------------------------------------ results

## Records a finished match from two Innings objects whose batting dicts carry
## "nation". Works for played matches (Game.innings) and QuickSim results.
func record(fid: int, inn1, inn2, by_player: bool, rng: RandomNumberGenerator) -> void:
	var f := fixture(fid)
	if f.is_empty() or f["played"] or inn1 == null or inn2 == null:
		return
	var ov := overs()
	# Which side of the fixture batted first: by nation id, else by team name; the
	# second innings is always the other side (never both on one side).
	var k1 := _side_key(inn1.batting, f)
	var k2 := _side_key(inn2.batting, f)
	if k1 == "":
		k1 = "a_" if k2 == "h_" else "h_"
	if k2 == "" or k2 == k1:
		k2 = "a_" if k1 == "h_" else "h_"
	var keys := [k1, k2]
	var inns := [inn1, inn2]
	for i in 2:
		var inn = inns[i]
		var key: String = keys[i]
		f[key + "runs"] = int(inn.runs)
		f[key + "wkts"] = int(inn.wickets)
		f[key + "balls"] = int(inn.legal_balls)
		# All out = charged the full allocation (standard net run rate rule).
		f[key + "nrr_balls"] = ov * 6 if int(inn.wickets) >= 10 else maxi(1, int(inn.legal_balls))
	var first_team := int(f["home"]) if k1 == "h_" else int(f["away"])
	var second_team := int(f["home"]) if k2 == "h_" else int(f["away"])
	var text := ""
	var winner := -1
	if inn2.runs > inn1.runs:
		winner = second_team
		var wk: int = 10 - inn2.wickets
		text = "%s won by %d wicket%s" % [Nations.name_of(second_team), wk, "" if wk == 1 else "s"]
	elif inn1.runs > inn2.runs:
		winner = first_team
		var rr: int = inn1.runs - inn2.runs
		text = "%s won by %d run%s" % [Nations.name_of(first_team), rr, "" if rr == 1 else "s"]
	else:
		text = "Match tied"
		if is_ko(f):
			winner = _super_over(int(f["home"]), int(f["away"]), rng)
			text = "Match tied - %s won the super over" % Nations.name_of(winner)
	f["winner"] = winner
	f["text"] = text
	f["bat_first"] = k1
	f["played"] = true
	f["by_player"] = by_player
	_advance()


## "h_" / "a_" for the fixture side a team dict belongs to, or "" if unknown.
func _side_key(team: Dictionary, f: Dictionary) -> String:
	var n := int(team.get("nation", -1))
	if n >= 0:
		if n == int(f["home"]):
			return "h_"
		if n == int(f["away"]):
			return "a_"
	var nm := String(team.get("name", ""))
	if nm != "":
		if nm == Nations.name_of(int(f["home"])):
			return "h_"
		if nm == Nations.name_of(int(f["away"])):
			return "a_"
	return ""


func simulate(fid: int, rng: RandomNumberGenerator) -> void:
	var f := fixture(fid)
	if f.is_empty() or f["played"]:
		return
	var res: Dictionary = QuickSim.simulate_match(Nations.get_team(int(f["home"])),
		Nations.get_team(int(f["away"])), overs(), rng.randi_range(0, 1), rng)
	record(fid, res["innings"][0], res["innings"][1], false, rng)


## Simulates every unplayed fixture in the current round except the player's.
func simulate_others(rng: RandomNumberGenerator) -> int:
	var rnd := current_round()
	var n := 0
	for f in round_fixtures(rnd):
		if f["played"]:
			continue
		if int(f["home"]) == player() or int(f["away"]) == player():
			continue
		simulate(int(f["id"]), rng)
		n += 1
	return n


## Simulates everything that is left (used once the player is knocked out, and by tests).
func simulate_all(rng: RandomNumberGenerator) -> void:
	var guard := 0
	while not is_done() and guard < 100:
		guard += 1
		var rnd := current_round()
		for f in round_fixtures(rnd):
			if not f["played"]:
				simulate(int(f["id"]), rng)


func _super_over(a: int, b: int, rng: RandomNumberGenerator) -> int:
	for i in 5:
		var w := super_over_once(Nations.get_team(a), Nations.get_team(b), rng.randi_range(0, 1), rng)
		if w == 0:
			return a
		if w == 1:
			return b
	return a if _seed_rank(a) <= _seed_rank(b) else b


## One simulated super over: one over per side, an innings ends at two wickets.
## Returns 0 if team_a wins, 1 if team_b wins, -1 if level.
static func super_over_once(team_a: Dictionary, team_b: Dictionary, a_bats_first: int,
		rng: RandomNumberGenerator) -> int:
	var first: Dictionary = team_a if a_bats_first == 0 else team_b
	var second: Dictionary = team_b if a_bats_first == 0 else team_a
	var i1 := Innings.new()
	i1.setup(first, second, 1)
	_super_innings(i1, rng)
	var i2 := Innings.new()
	i2.setup(second, first, 1, i1.runs + 1)
	_super_innings(i2, rng)
	if i1.runs == i2.runs:
		return -1
	var first_won := i1.runs > i2.runs
	return (0 if first_won else 1) if a_bats_first == 0 else (1 if first_won else 0)


static func _super_innings(inn, rng: RandomNumberGenerator) -> void:
	var guard := 0
	while not inn.finished and inn.wickets < 2 and guard < 60:
		guard += 1
		QuickSim.simulate_ball(inn, rng)
	inn.finished = true


## Lower is better: finishing position * 10 - small NRR term.
func _seed_rank(team: int) -> float:
	var g := group_of(team)
	var tb := table(g)
	for i in tb.size():
		if int(tb[i]["team"]) == team:
			return i * 10.0 - clampf(float(tb[i]["nrr"]), -5.0, 5.0)
	return 99.0


func _has_round(rnd: int) -> bool:
	return not round_fixtures(rnd).is_empty()


## Creates knockout fixtures once the previous stage is complete.
func _advance() -> void:
	var rnd := current_round()
	if rnd != 0 and rnd <= GROUP_ROUNDS:
		return
	if not _has_round(SF_ROUND):
		if rnd != 0:
			return
		var ta := table(0)
		var tb := table(1)
		var id: int = s["fixtures"].size()
		s["fixtures"].append(_fixture(id, "SF1", SF_ROUND, int(ta[0]["team"]), int(tb[1]["team"])))
		s["fixtures"].append(_fixture(id + 1, "SF2", SF_ROUND, int(tb[0]["team"]), int(ta[1]["team"])))
		return
	if not _has_round(FINAL_ROUND):
		if rnd == SF_ROUND:
			return
		var sf: Array = round_fixtures(SF_ROUND)
		var id2: int = s["fixtures"].size()
		s["fixtures"].append(_fixture(id2, "F", FINAL_ROUND, int(sf[0]["winner"]), int(sf[1]["winner"])))
		return
	var fin: Array = round_fixtures(FINAL_ROUND)
	if fin[0]["played"]:
		s["champion"] = int(fin[0]["winner"])


# ------------------------------------------------------------------ helpers for the match scene

## Team dicts for playing fixture f: the player's nation is always side 0 (home, human).
func match_teams(f: Dictionary) -> Array:
	var opp := int(f["away"]) if int(f["home"]) == player() else int(f["home"])
	return [Nations.get_team(player()), Nations.get_team(opp)]


static func is_ko(f: Dictionary) -> bool:
	return String(f["stage"]) in ["SF1", "SF2", "F"]


func fixture_label(f: Dictionary) -> String:
	var st: String = f["stage"]
	if st == "A" or st == "B":
		return "Group %s" % st
	return "Semi-final %s" % st.substr(2) if st.begins_with("SF") else "Final"


## Fixture side prefixes in batting order: ["h_", "a_"] when the home side batted
## first. Uses the stored "bat_first"; older saves infer it from the result text
## (won by runs = winner batted first, by wickets = winner chased); else home first.
static func batting_order(f: Dictionary) -> Array:
	var bf := String(f.get("bat_first", ""))
	if bf != "h_" and bf != "a_":
		bf = "h_"
		var w := int(f.get("winner", -1))
		var txt := String(f.get("text", ""))
		if bool(f.get("played", false)) and w >= 0 and txt.find(" won by ") >= 0 and txt.find("super over") < 0:
			var w_side := "h_" if w == int(f["home"]) else "a_"
			var l_side := "a_" if w_side == "h_" else "h_"
			var how := txt.substr(txt.find(" won by "))
			if how.find(" run") >= 0:
				bf = w_side
			elif how.find(" wicket") >= 0:
				bf = l_side
	return ["h_", "a_"] if bf == "h_" else ["a_", "h_"]


## Team id for a side prefix ("h_" home / "a_" away).
static func side_team(f: Dictionary, side: String) -> int:
	return int(f["home"]) if side == "h_" else int(f["away"])


## Played: "AUS 38/4 (5)  v  WIN 39/2 (4.3)" with the side that batted first on the left.
func score_line(f: Dictionary) -> String:
	if not f["played"]:
		return "%s v %s" % [Nations.short_of(int(f["home"])), Nations.short_of(int(f["away"]))]
	var o := batting_order(f)
	var a: String = o[0]
	var b: String = o[1]
	return "%s %d/%d (%s)  v  %s %d/%d (%s)" % [
		Nations.short_of(side_team(f, a)), int(f[a + "runs"]), int(f[a + "wkts"]), _ov(int(f[a + "balls"])),
		Nations.short_of(side_team(f, b)), int(f[b + "runs"]), int(f[b + "wkts"]), _ov(int(f[b + "balls"]))]


static func _ov(balls: int) -> String:
	return "%d.%d" % [balls / 6, balls % 6] if balls % 6 != 0 else str(balls / 6)


# ------------------------------------------------------------------ save / load

func save() -> bool:
	if s.is_empty():
		return false
	# Write to a temp file first, then swap it in, so a crash mid-write never
	# leaves a half-written save behind.
	var tmp := SAVE_PATH + ".tmp"
	var fa := FileAccess.open(tmp, FileAccess.WRITE)
	if fa == null:
		return false
	fa.store_string(JSON.stringify(s))
	fa.close()
	var abs_tmp := ProjectSettings.globalize_path(tmp)
	var abs_dst := ProjectSettings.globalize_path(SAVE_PATH)
	if DirAccess.rename_absolute(abs_tmp, abs_dst) != OK:
		# Some platforms refuse to rename over an existing file.
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(abs_dst)
		if DirAccess.rename_absolute(abs_tmp, abs_dst) != OK:
			return false
	return true


static func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


static func delete_save() -> void:
	for p in [SAVE_PATH, SAVE_PATH + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


## Loads the save; returns false (and leaves s empty) if missing or broken.
## Every field is type- and range-checked so a hand-edited, truncated or old
## save can never crash the hub; a save from a newer version is refused.
func load_save() -> bool:
	s = {}
	if not has_save():
		return false
	var txt := FileAccess.get_file_as_string(SAVE_PATH)
	if txt.strip_edges() == "":
		return false
	var j := JSON.new()
	if j.parse(txt) != OK:
		return false
	var d = _validated(j.data)
	if d == null:
		return false
	s = d
	# A save written between stages may lack the next knockout fixtures or the
	# champion: rebuild them from the results.
	_advance()
	return true


static func _int_of(v, fallback: int) -> int:
	if typeof(v) == TYPE_INT:
		return v
	if typeof(v) == TYPE_FLOAT and is_finite(v):
		return int(v)
	return fallback


static func _bool_of(v) -> bool:
	return typeof(v) == TYPE_BOOL and v


## Normalised copy of a parsed save, or null when it isn't a usable tournament.
static func _validated(data):
	if typeof(data) != TYPE_DICTIONARY:
		return null
	var src: Dictionary = data
	if _int_of(src.get("version", 1), -1) > SAVE_VERSION or _int_of(src.get("version", 1), -1) < 1:
		return null
	var nt := Nations.count()
	var d := {
		"version": SAVE_VERSION,
		"player": _int_of(src.get("player"), -1),
		"overs": _int_of(src.get("overs"), -1),
		"difficulty": clampi(_int_of(src.get("difficulty"), 1), 0, 2),
		"champion": _int_of(src.get("champion"), -1),
		"seed": _int_of(src.get("seed"), 0),
		"groups": [], "fixtures": [],
	}
	if int(d["player"]) < 0 or int(d["player"]) >= nt:
		return null
	if int(d["overs"]) < 1 or int(d["overs"]) > 50:
		return null
	if int(d["champion"]) < -1 or int(d["champion"]) >= nt:
		d["champion"] = -1
	# Groups: two groups of five distinct nations.
	var groups = src.get("groups")
	if typeof(groups) != TYPE_ARRAY or (groups as Array).size() != 2:
		return null
	var seen := {}
	for g in groups:
		if typeof(g) != TYPE_ARRAY or (g as Array).size() != 5:
			return null
		var row: Array = []
		for t in g:
			var ti := _int_of(t, -1)
			if ti < 0 or ti >= nt or seen.has(ti):
				return null
			seen[ti] = true
			row.append(ti)
		d["groups"].append(row)
	# Fixtures: ids 0..n-1 in order; 20 group games, then semis, then the final.
	var fx = src.get("fixtures")
	if typeof(fx) != TYPE_ARRAY or not ((fx as Array).size() in [20, 22, 23]):
		return null
	for idx in (fx as Array).size():
		var rf = fx[idx]
		if typeof(rf) != TYPE_DICTIONARY:
			return null
		var stage := String(rf.get("stage", ""))
		var rnd := _int_of(rf.get("round"), -1)
		var home := _int_of(rf.get("home"), -1)
		var away := _int_of(rf.get("away"), -1)
		if _int_of(rf.get("id"), -1) != idx or home < 0 or home >= nt or away < 0 or away >= nt or home == away:
			return null
		var want_stage := ""
		if idx < 20:
			if stage != "A" and stage != "B":
				return null
			var gi := 0 if stage == "A" else 1
			if not (home in d["groups"][gi]) or not (away in d["groups"][gi]):
				return null
			if rnd < 1 or rnd > GROUP_ROUNDS:
				return null
			want_stage = stage
		else:
			want_stage = ["SF1", "SF2", "F"][idx - 20]
			if stage != want_stage or rnd != (FINAL_ROUND if want_stage == "F" else SF_ROUND):
				return null
		var f := _fixture(idx, want_stage, rnd, home, away)
		f["played"] = _bool_of(rf.get("played", false))
		f["winner"] = _int_of(rf.get("winner"), -1)
		f["text"] = String(rf.get("text", "")) if typeof(rf.get("text", "")) == TYPE_STRING else ""
		f["by_player"] = _bool_of(rf.get("by_player", false))
		var bfs = rf.get("bat_first", "")
		f["bat_first"] = String(bfs) if typeof(bfs) == TYPE_STRING and String(bfs) in ["h_", "a_"] else ""
		for k in ["h_runs", "h_wkts", "h_balls", "a_runs", "a_wkts", "a_balls"]:
			f[k] = maxi(0, _int_of(rf.get(k), 0))
		f["h_wkts"] = mini(int(f["h_wkts"]), 10)
		f["a_wkts"] = mini(int(f["a_wkts"]), 10)
		var full := int(d["overs"]) * 6
		for side in ["h_", "a_"]:
			var nb := maxi(0, _int_of(rf.get(side + "nrr_balls"), 0))
			if nb <= 0 and f["played"]:   # older saves: derive from wickets/balls
				nb = full if int(f[side + "wkts"]) >= 10 else maxi(1, int(f[side + "balls"]))
			f[side + "nrr_balls"] = nb
		var w := int(f["winner"])
		if not f["played"]:
			f["winner"] = -1
		elif w != home and w != away:
			if is_ko(f):
				return null   # a played knockout must have a winner
			f["winner"] = -1
		d["fixtures"].append(f)
	# Knockouts only once the stage before is complete; champion only from a played final.
	var nfx: int = d["fixtures"].size()
	for i in range(20, nfx):
		var limit := 20 if i < 22 else 22
		for k in limit:
			if not d["fixtures"][k]["played"]:
				return null
	if nfx < 23 or not d["fixtures"][22]["played"] or int(d["fixtures"][22]["winner"]) != int(d["champion"]):
		d["champion"] = -1
	# Group fixtures: each pair exactly once.
	var pairs := {}
	for i in 20:
		var f: Dictionary = d["fixtures"][i]
		var key := "%d-%d" % [mini(int(f["home"]), int(f["away"])), maxi(int(f["home"]), int(f["away"]))]
		if pairs.has(key):
			return null
		pairs[key] = true
	return d
