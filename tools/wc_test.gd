extends Node
## World Cup self-test: godot --headless --path . res://tools/wc_test.tscn
## Runs many fully simulated tournaments and checks fixtures, tables, NRR,
## knockout bracket, champion, save/load, the all-out NRR rule, recording a
## "played" match, and that the World Cup screens build without errors.
## Prints "WC TEST PASSED" / "WC TEST FAILED (n)" and exits 0 / 1.

const WorldCup = preload("res://scripts/core/world_cup.gd")
const Nations = preload("res://scripts/core/nations.gd")
const QuickSim = preload("res://scripts/core/quick_sim.gd")
const Innings = preload("res://scripts/core/innings.gd")

var fails := 0
var checks := 0
var _backup = null


func _ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL: ", what)


func _ready() -> void:
	if FileAccess.file_exists(WorldCup.SAVE_PATH):
		_backup = FileAccess.get_file_as_string(WorldCup.SAVE_PATH)
	_test_nations()
	_test_all_out_nrr()
	_test_ties()
	_test_hand_nrr()
	_test_orientation()
	_test_bad_saves()
	_test_super_over()
	var rng := RandomNumberGenerator.new()
	var champs := {}
	var t0 := Time.get_ticks_msec()
	for seed_i in 40:
		rng.seed = 1000 + seed_i
		var overs: int = [2, 5, 10, 20][seed_i % 4]
		var wc = WorldCup.new()
		wc.new_tournament(seed_i % Nations.count(), overs, seed_i % 3, rng)
		_test_schedule(wc)
		# Half the runs record the player's matches through the "played" path.
		if seed_i % 2 == 0:
			_play_through(wc, rng)
		else:
			wc.simulate_all(rng)
		_test_complete(wc, seed_i)
		var c := int(wc.s["champion"])
		champs[Nations.name_of(c)] = int(champs.get(Nations.name_of(c), 0)) + 1
		if seed_i == 3:
			_test_save_load(wc)
	print("tournaments: 40 in %d ms; champions: %s" % [Time.get_ticks_msec() - t0, str(champs)])
	await _test_screens(rng)
	await _test_session(rng)
	_restore()
	# Dev aid for screenshots: --leave-save=mid|done leaves a tournament save behind.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--leave-save="):
			var w = WorldCup.new()
			w.new_tournament(2, 5, 1, rng)
			if arg.ends_with("done"):
				w.simulate_all(rng)
			elif arg.ends_with("final"):
				while w.current_round() < WorldCup.FINAL_ROUND and not w.is_done():
					for f in w.round_fixtures(w.current_round()):
						w.simulate(int(f["id"]), rng)
			else:
				for i in 3:
					var nf: Dictionary = w.player_next()
					if not nf.is_empty():
						w.simulate(int(nf["id"]), rng)
					w.simulate_others(rng)
			w.save()
	print("checks: %d, failures: %d" % [checks, fails])
	print("WC TEST PASSED" if fails == 0 else "WC TEST FAILED (%d)" % fails)
	Game.quit(0 if fails == 0 else 1)


func _restore() -> void:
	if _backup != null:
		var fa := FileAccess.open(WorldCup.SAVE_PATH, FileAccess.WRITE)
		fa.store_string(_backup)
		fa.close()
	else:
		WorldCup.delete_save()


func _test_nations() -> void:
	_ok(Nations.count() == 10, "10 nations")
	var st: Array = []
	for i in Nations.count():
		st.append("%s %d" % [Nations.short_of(i), Nations.strength(i)])
	print("ratings: ", ", ".join(st))
	var names := {}
	for i in Nations.count():
		var t: Dictionary = Nations.get_team(i)
		var bowlers := 0
		var keepers := 0
		for p in t["players"]:
			if p["style"] != "":
				bowlers += 1
			if p["keeper"]:
				keepers += 1
			_ok(not names.has(p["name"]), "unique player name %s" % p["name"])
			names[p["name"]] = true
		_ok(t["players"].size() == 11, "%s has 11 players" % t["name"])
		_ok(bowlers >= 5 and bowlers <= 6, "%s has 5-6 bowlers (%d)" % [t["name"], bowlers])
		_ok(keepers == 1, "%s has one keeper" % t["name"])


## A side bowled out counts as facing its full allocation for NRR.
func _test_all_out_nrr() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var wc = WorldCup.new()
	wc.new_tournament(0, 5, 1, rng)
	var f: Dictionary = wc.round_fixtures(1)[0]
	var home: Dictionary = Nations.get_team(int(f["home"]))
	var away: Dictionary = Nations.get_team(int(f["away"]))
	var a := Innings.new()
	a.setup(home, away, 5)
	a.runs = 60
	a.wickets = 10
	a.legal_balls = 18          # all out in 3 overs
	a.finished = true
	var b := Innings.new()
	b.setup(away, home, 5, 61)
	b.runs = 61
	b.wickets = 2
	b.legal_balls = 20          # won in 3.2 overs
	b.finished = true
	wc.record(int(f["id"]), a, b, false, rng)
	var g: Dictionary = wc.fixture(int(f["id"]))
	_ok(int(g["h_nrr_balls"]) == 30, "all-out side charged full 5 overs (got %d balls)" % int(g["h_nrr_balls"]))
	_ok(int(g["a_nrr_balls"]) == 20, "chasing side uses actual balls")
	_ok(int(g["winner"]) == int(f["away"]), "chasing side won")
	var tb: Array = wc.table(wc.group_of(int(f["away"])))
	for r in tb:
		if int(r["team"]) == int(f["away"]):
			var want := 61.0 * 6.0 / 20.0 - 60.0 * 6.0 / 30.0
			_ok(absf(float(r["nrr"]) - want) < 0.0001, "winner NRR %.3f == %.3f" % [float(r["nrr"]), want])
			_ok(int(r["pts"]) == 2, "winner has 2 pts")
		elif int(r["team"]) == int(f["home"]):
			var want2 := 60.0 * 6.0 / 30.0 - 61.0 * 6.0 / 20.0
			_ok(absf(float(r["nrr"]) - want2) < 0.0001, "loser NRR")


func _fake_inn(bat: Dictionary, bowl: Dictionary, overs: int, runs: int, wk: int, balls: int, tgt: int = -1):
	var a := Innings.new()
	a.setup(bat, bowl, overs, tgt)
	a.runs = runs
	a.wickets = wk
	a.legal_balls = balls
	a.finished = true
	return a


## Group tie = 1 point each; knockout tie = super over decides, still a winner.
func _test_ties() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var wc = WorldCup.new()
	wc.new_tournament(5, 5, 1, rng)
	var f: Dictionary = wc.round_fixtures(1)[0]
	var h: Dictionary = Nations.get_team(int(f["home"]))
	var a: Dictionary = Nations.get_team(int(f["away"]))
	wc.record(int(f["id"]), _fake_inn(h, a, 5, 40, 3, 30), _fake_inn(a, h, 5, 40, 6, 30, 41), false, rng)
	var g: Dictionary = wc.fixture(int(f["id"]))
	_ok(int(g["winner"]) == -1 and g["text"] == "Match tied", "group tie has no winner")
	for r in wc.table(wc.group_of(int(f["home"]))):
		if int(r["team"]) == int(f["home"]) or int(r["team"]) == int(f["away"]):
			_ok(int(r["pts"]) == 1 and int(r["t"]) == 1, "tie = 1 point each")
	# Finish the groups, then tie a semi.
	while wc.current_round() <= WorldCup.GROUP_ROUNDS and wc.current_round() > 0:
		for x in wc.round_fixtures(wc.current_round()):
			wc.simulate(int(x["id"]), rng)
	var sf: Dictionary = wc.round_fixtures(WorldCup.SF_ROUND)[0]
	var sh: Dictionary = Nations.get_team(int(sf["home"]))
	var sa: Dictionary = Nations.get_team(int(sf["away"]))
	wc.record(int(sf["id"]), _fake_inn(sh, sa, 5, 55, 10, 27), _fake_inn(sa, sh, 5, 55, 4, 30, 56), true, rng)
	var s2: Dictionary = wc.fixture(int(sf["id"]))
	_ok(int(s2["winner"]) == int(sf["home"]) or int(s2["winner"]) == int(sf["away"]), "tied semi still has a winner")
	_ok("super over" in String(s2["text"]), "tied semi decided by super over")
	_ok(int(s2["h_nrr_balls"]) == 30, "bowled-out side in a semi still charged full overs")


func _test_schedule(wc) -> void:
	_ok(wc.fixtures().size() == 20, "20 group fixtures")
	for g in 2:
		var pairs := {}
		var plays := {}
		for f in wc.fixtures():
			if f["stage"] != "AB"[g]:
				continue
			var h := int(f["home"])
			var a := int(f["away"])
			_ok(h != a, "no self fixture")
			_ok(wc.group_of(h) == g and wc.group_of(a) == g, "fixture within group")
			var key := "%d-%d" % [mini(h, a), maxi(h, a)]
			_ok(not pairs.has(key), "pair plays once")
			pairs[key] = true
			plays[h] = int(plays.get(h, 0)) + 1
			plays[a] = int(plays.get(a, 0)) + 1
		_ok(pairs.size() == 10, "group %d has 10 pairings" % g)
		for k in plays.keys():
			_ok(int(plays[k]) == 4, "each team plays 4")
	for rnd in range(1, 6):
		var seen := {}
		for f in wc.round_fixtures(rnd):
			_ok(not seen.has(int(f["home"])) and not seen.has(int(f["away"])), "nobody plays twice in a round")
			seen[int(f["home"])] = true
			seen[int(f["away"])] = true
		_ok(wc.round_fixtures(rnd).size() == 4, "4 matches per group round")


## Plays the player's fixtures through record() with innings built from
## match_teams() (player always side 0), exactly like the result screen does.
func _play_through(wc, rng: RandomNumberGenerator) -> void:
	var guard := 0
	while not wc.is_done() and guard < 50:
		guard += 1
		var f: Dictionary = wc.player_next()
		if not f.is_empty():
			var mt: Array = wc.match_teams(f)
			_ok(int(mt[0]["nation"]) == wc.player(), "player's nation is side 0")
			var m: Dictionary = QuickSim.simulate_match(mt[0], mt[1], wc.overs(), rng.randi_range(0, 1), rng)
			wc.record(int(f["id"]), m["innings"][0], m["innings"][1], true, rng)
			var g: Dictionary = wc.fixture(int(f["id"]))
			if WorldCup.is_ko(g) and int(g["winner"]) != wc.player():
				_ok(not wc.player_alive(), "player knocked out after losing a knockout")
			if WorldCup.is_ko(g) and int(g["winner"]) == wc.player() and not wc.is_done():
				_ok(wc.player_alive(), "player alive after winning a semi")
			_ok(g["played"] and g["by_player"], "played fixture recorded")
			var first = m["innings"][0]
			var pre := "h_" if int(first.batting["nation"]) == int(g["home"]) else "a_"
			_ok(int(g[pre + "runs"]) == first.runs, "first-innings runs stored on the right side")
		wc.simulate_others(rng)
		if wc.player_next().is_empty() and not wc.is_done():
			wc.simulate_others(rng)


func _test_complete(wc, seed_i: int) -> void:
	_ok(wc.is_done(), "tournament %d complete" % seed_i)
	_ok(wc.current_round() == 0, "no unplayed fixtures")
	_ok(wc.fixtures().size() == 23, "20 group + 2 semis + final")
	for g in 2:
		var tb: Array = wc.table(g)
		var pts := 0
		var w := 0
		var l := 0
		var tt := 0
		for r in tb:
			_ok(int(r["p"]) == 4, "4 played")
			_ok(int(r["w"]) + int(r["l"]) + int(r["t"]) == 4, "W+L+T = P")
			_ok(int(r["pts"]) == 2 * int(r["w"]) + int(r["t"]), "points = 2W + T")
			pts += int(r["pts"])
			w += int(r["w"])
			l += int(r["l"])
			tt += int(r["t"])
			# Independent NRR from the fixture list.
			var rf := 0
			var bf := 0
			var ra := 0
			var ba := 0
			for f in wc.fixtures():
				if f["stage"] != "AB"[g]:
					continue
				var home := int(f["home"]) == int(r["team"])
				var away := int(f["away"]) == int(r["team"])
				if not home and not away:
					continue
				var me := "h_" if home else "a_"
				var op := "a_" if home else "h_"
				rf += int(f[me + "runs"])
				ra += int(f[op + "runs"])
				# full allocation if bowled out
				bf += wc.overs() * 6 if int(f[me + "wkts"]) >= 10 else int(f[me + "balls"])
				ba += wc.overs() * 6 if int(f[op + "wkts"]) >= 10 else int(f[op + "balls"])
			var want := float(rf) * 6.0 / float(bf) - float(ra) * 6.0 / float(ba)
			_ok(absf(want - float(r["nrr"])) < 0.0001, "NRR matches (%.4f vs %.4f)" % [want, float(r["nrr"])])
		_ok(pts == 20, "group points total 20 (got %d)" % pts)
		_ok(w == l, "wins == losses")
		_ok(tt % 2 == 0, "ties come in pairs")
		for i in tb.size() - 1:
			var x: Dictionary = tb[i]
			var y: Dictionary = tb[i + 1]
			_ok(int(x["pts"]) > int(y["pts"]) or (int(x["pts"]) == int(y["pts"]) and float(x["nrr"]) >= float(y["nrr"]) - 0.00001), "table sorted")
	var ta: Array = wc.table(0)
	var tb2: Array = wc.table(1)
	var sf: Array = wc.round_fixtures(WorldCup.SF_ROUND)
	_ok(sf.size() == 2, "two semis")
	_ok(int(sf[0]["home"]) == int(ta[0]["team"]) and int(sf[0]["away"]) == int(tb2[1]["team"]), "SF1 is A1 v B2")
	_ok(int(sf[1]["home"]) == int(tb2[0]["team"]) and int(sf[1]["away"]) == int(ta[1]["team"]), "SF2 is B1 v A2")
	for f in sf:
		_ok(int(f["winner"]) == int(f["home"]) or int(f["winner"]) == int(f["away"]), "semi has a winner")
	var fin: Array = wc.round_fixtures(WorldCup.FINAL_ROUND)
	_ok(fin.size() == 1, "one final")
	_ok(int(fin[0]["home"]) == int(sf[0]["winner"]) and int(fin[0]["away"]) == int(sf[1]["winner"]), "final = SF winners")
	_ok(int(wc.s["champion"]) == int(fin[0]["winner"]) and int(wc.s["champion"]) >= 0, "champion = final winner")
	_ok(not wc.player_alive(), "nobody alive once done")
	var in_sf := false
	for f in sf:
		if int(f["home"]) == wc.player() or int(f["away"]) == wc.player():
			in_sf = true
	if not in_sf:
		_ok(true, "player missed the semis")


func _test_save_load(wc) -> void:
	wc.save()
	_ok(WorldCup.has_save(), "save written")
	var w2 = WorldCup.new()
	_ok(w2.load_save(), "save loads")
	_ok(JSON.stringify(w2.table(0)) == JSON.stringify(wc.table(0)), "table A survives save/load")
	_ok(JSON.stringify(w2.table(1)) == JSON.stringify(wc.table(1)), "table B survives save/load")
	_ok(int(w2.s["champion"]) == int(wc.s["champion"]), "champion survives save/load")
	_ok(w2.player() == wc.player() and w2.overs() == wc.overs(), "settings survive save/load")
	# Mid-tournament save
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var w3 = WorldCup.new()
	w3.new_tournament(4, 5, 2, rng)
	w3.simulate_others(rng)
	w3.save()
	var w4 = WorldCup.new()
	_ok(w4.load_save(), "mid save loads")
	_ok(w4.current_round() == w3.current_round(), "current round survives")
	_ok(JSON.stringify(w4.player_next()) == JSON.stringify(w3.player_next()), "next fixture survives %s vs %s" % [JSON.stringify(w4.player_next()), JSON.stringify(w3.player_next())])
	# Broken save is rejected.
	var fa := FileAccess.open(WorldCup.SAVE_PATH, FileAccess.WRITE)
	fa.store_string("{not json")
	fa.close()
	_ok(not WorldCup.new().load_save(), "corrupt save rejected")


## Builds the hub (new, mid-tournament, finished), a World Cup toss and a
## World Cup result screen as children, to catch runtime script errors.
func _test_screens(rng: RandomNumberGenerator) -> void:
	var Hub = load("res://scripts/ui/world_cup_hub.gd")
	# New-tournament screen
	Game.world_cup = null
	Game.set_meta("wc_new", true)
	var h0: Control = Hub.new()
	add_child(h0)
	await get_tree().process_frame
	_ok(h0.mode == "new", "new screen opens")
	h0._change("nation", 1)
	h0._start_new()
	await get_tree().process_frame
	_ok(h0.mode == "hub" and Game.world_cup != null, "start goes to hub")
	await get_tree().process_frame
	_ok(get_viewport().gui_get_focus_owner() != null, "hub has keyboard/pad focus")
	_ok(h0._qualified(0, Game.world_cup.table(0)).is_empty() and h0._qualified(1, Game.world_cup.table(1)).is_empty(),
		"no qualifier stars before a ball is bowled")
	for v in 3:
		h0._set_view(v)
		await get_tree().process_frame
	h0._sim_others()
	await get_tree().process_frame
	await get_tree().process_frame
	_ok(get_viewport().gui_get_focus_owner() != null, "focus kept after simulating")
	var nf: Dictionary = Game.world_cup.player_next()
	if not nf.is_empty():
		h0._sim_player(int(nf["id"]))
	await get_tree().process_frame
	h0._confirm_abandon()
	await get_tree().process_frame
	h0.queue_free()
	await get_tree().process_frame
	# Finished tournament from the save
	var wc = WorldCup.new()
	wc.new_tournament(1, 2, 1, rng)
	wc.simulate_all(rng)
	wc.save()
	Game.world_cup = null
	var h1: Control = Hub.new()
	add_child(h1)
	await get_tree().process_frame
	_ok(h1.mode == "champion", "finished save shows champion screen")
	await get_tree().process_frame
	var fo := get_viewport().gui_get_focus_owner()
	_ok(fo != null and fo is Button and (fo as Button).text == "View tournament", "champion screen focuses a button")
	var q_done: Dictionary = h1._qualified(0, wc.table(0))
	_ok(q_done.size() == 2 and q_done.has(int(wc.table(0)[0]["team"])) and q_done.has(int(wc.table(0)[1]["team"])),
		"complete group stars exactly the top two")
	for v in 3:
		h1._set_view(v)
		await get_tree().process_frame
	h1.queue_free()
	await get_tree().process_frame
	# World Cup toss + result screens
	var w2 = WorldCup.new()
	w2.new_tournament(2, 2, 1, rng)
	Game.world_cup = w2
	var f: Dictionary = w2.player_next()
	if f.is_empty():
		w2.simulate_others(rng)
		f = w2.player_next()
	Game.custom_teams = w2.match_teams(f)
	Game.wc_fixture = int(f["id"])
	Game.human_side = 0
	Game.overs = 2
	var setup: Control = load("res://scripts/ui/setup.gd").new()
	add_child(setup)
	await get_tree().process_frame
	_ok(setup.phase == "toss", "World Cup fixture goes straight to the toss")
	setup.queue_free()
	await get_tree().process_frame
	Game.batting_first = 1
	Game.start_match()
	_ok(Game.teams[0]["name"] == Nations.name_of(w2.player()), "Game.start_match uses custom teams")
	QuickSim.simulate_innings(Game.innings[0], rng)
	Game.begin_second_innings()
	QuickSim.simulate_innings(Game.innings[1], rng)
	Game.compute_result()
	var res: Control = load("res://scripts/ui/result.gd").new()
	add_child(res)
	await get_tree().process_frame
	# Record exactly as "Continue World Cup" does (without changing scene).
	w2.record(Game.wc_fixture, Game.innings[0], Game.innings[1], true, rng)
	var g: Dictionary = w2.fixture(int(f["id"]))
	_ok(g["played"], "result recorded from Game.innings")
	var mine := "h_" if int(g["home"]) == w2.player() else "a_"
	var my_inn = Game.innings[0] if Game.batting_first == 0 else Game.innings[1]
	_ok(int(g[mine + "runs"]) == my_inn.runs, "player's runs stored on player's side")
	res.queue_free()
	Game.clear_world_cup_match()
	await get_tree().process_frame


## Hand-worked NRR (20 overs): X makes 150/6 (20) and bowls Y1 out for 120 in 18 overs,
## then X is all out for 100 in 15.2 overs and Y2 chases 101/3 in 12.4 overs.
## X: for 250 runs off 240 balls (all out = full 20 overs) = 6.2500 rpo;
##    against 221 runs off 120 (all out = full) + 76 balls = 196 -> 6.765306 rpo.
## NRR = 6.25 - 6.765306 = -0.515306.
func _test_hand_nrr() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var wc = WorldCup.new()
	wc.new_tournament(0, 20, 1, rng)
	var x: int = wc.s["groups"][0][0]
	var mine: Array = []
	for f in wc.fixtures():
		if int(f["home"]) == x or int(f["away"]) == x:
			mine.append(f)
	var f1: Dictionary = mine[0]
	var f2: Dictionary = mine[1]
	var y1 := int(f1["away"]) if int(f1["home"]) == x else int(f1["home"])
	var y2 := int(f2["away"]) if int(f2["home"]) == x else int(f2["home"])
	var tx := Nations.get_team(x)
	var ty1 := Nations.get_team(y1)
	var ty2 := Nations.get_team(y2)
	wc.record(int(f1["id"]), _fake_inn(tx, ty1, 20, 150, 6, 120), _fake_inn(ty1, tx, 20, 120, 10, 108, 151), false, rng)
	wc.record(int(f2["id"]), _fake_inn(tx, ty2, 20, 100, 10, 92), _fake_inn(ty2, tx, 20, 101, 3, 76, 101), false, rng)
	_ok(int(wc.fixture(int(f1["id"]))["winner"]) == x, "hand NRR: X won match 1")
	_ok(int(wc.fixture(int(f2["id"]))["winner"]) == y2, "hand NRR: Y2 won match 2")
	_ok(wc.fixture(int(f1["id"]))["text"] == "%s won by 30 runs" % Nations.name_of(x), "won-by-runs text")
	_ok(wc.fixture(int(f2["id"]))["text"] == "%s won by 7 wickets" % Nations.name_of(y2), "won-by-wickets text")
	for r in wc.table(0):
		if int(r["team"]) == x:
			_ok(absf(float(r["nrr"]) - (-0.515306)) < 0.00001, "hand NRR = -0.515 (got %.6f)" % float(r["nrr"]))
			_ok(WorldCup.nrr_text(float(r["nrr"])) == "-0.515", "NRR text -0.515")
			_ok(int(r["pts"]) == 2 and int(r["w"]) == 1 and int(r["l"]) == 1, "X 1W 1L 2pts")
		elif int(r["team"]) == y1:
			# Y1: 120 off 120 (all out, full) v 150 off 120 -> 6.0 - 7.5 = -1.5
			_ok(absf(float(r["nrr"]) + 1.5) < 0.00001, "Y1 NRR -1.500")
	_ok(WorldCup.nrr_text(0.0) == "+0.000", "zero NRR shows +0.000")


## Recording keeps home/away straight whichever side bats first, and copes with
## team dicts that lost their "nation" key (falls back to the name).
func _test_orientation() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var wc = WorldCup.new()
	wc.new_tournament(3, 5, 1, rng)
	var fs: Array = wc.round_fixtures(1)
	# Away side bats first.
	var f: Dictionary = fs[0]
	var h := Nations.get_team(int(f["home"]))
	var a := Nations.get_team(int(f["away"]))
	wc.record(int(f["id"]), _fake_inn(a, h, 5, 47, 4, 30), _fake_inn(h, a, 5, 33, 10, 25, 48), false, rng)
	var g: Dictionary = wc.fixture(int(f["id"]))
	_ok(int(g["a_runs"]) == 47 and int(g["h_runs"]) == 33, "away batting first stored on away side")
	_ok(int(g["h_nrr_balls"]) == 30 and int(g["a_nrr_balls"]) == 30, "nrr balls per side")
	_ok(int(g["winner"]) == int(f["away"]), "away side won defending")
	# No nation keys: name fallback.
	var f2: Dictionary = fs[1]
	var h2 := Nations.get_team(int(f2["home"]))
	var a2 := Nations.get_team(int(f2["away"]))
	h2.erase("nation")
	a2.erase("nation")
	wc.record(int(f2["id"]), _fake_inn(a2, h2, 5, 50, 2, 30), _fake_inn(h2, a2, 5, 51, 1, 22, 51), false, rng)
	var g2: Dictionary = wc.fixture(int(f2["id"]))
	_ok(int(g2["a_runs"]) == 50 and int(g2["h_runs"]) == 51 and int(g2["winner"]) == int(f2["home"]), "name fallback orientation")
	# Recording twice is ignored.
	wc.record(int(f2["id"]), _fake_inn(a2, h2, 5, 1, 2, 30), _fake_inn(h2, a2, 5, 0, 1, 22, 2), false, rng)
	_ok(int(wc.fixture(int(f2["id"]))["a_runs"]) == 50, "a played fixture is never overwritten")
	# Batting order for display: stored, then inferred from the text for older saves.
	_ok(WorldCup.batting_order(g) == ["a_", "h_"], "batting order: away batted first (stored)")
	_ok(wc.score_line(g).begins_with(Nations.short_of(int(f["away"])) + " 47/4"), "score line lists first innings first")
	var old_g: Dictionary = g.duplicate()
	old_g["bat_first"] = ""
	_ok(WorldCup.batting_order(old_g) == ["a_", "h_"], "batting order inferred from 'won by N runs'")
	var old_g2: Dictionary = wc.fixture(int(f2["id"])).duplicate()
	old_g2["bat_first"] = ""
	_ok(WorldCup.batting_order(old_g2) == ["a_", "h_"], "batting order inferred from 'won by N wickets'")
	# Fresh tournaments store the field (saves round-trip it).
	var fresh = WorldCup.new()
	fresh.new_tournament(3, 5, 1, rng)
	_ok(fresh.s["fixtures"][0].has("bat_first"), "new fixtures carry bat_first")


func _write_save(txt: String) -> void:
	var fa := FileAccess.open(WorldCup.SAVE_PATH, FileAccess.WRITE)
	fa.store_string(txt)
	fa.close()


## Broken, partial, hostile and old saves must never crash and must be refused
## (or repaired where that is safe).
func _test_bad_saves() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var wc = WorldCup.new()
	wc.new_tournament(6, 5, 1, rng)
	wc.simulate_others(rng)
	var good := JSON.stringify(wc.s)
	var bad: Array = ["", "   ", "{not json", "[]", "{}", "42", "null", "\"text\"",
		good.substr(0, good.length() / 2),
		'{"player": 0, "overs": 5, "groups": "x", "fixtures": []}',
		'{"player": 0, "overs": 5, "groups": [[0,1,2,3,4],[5,6,7,8,9]], "fixtures": {}}',
		'{"player": 0, "overs": 5, "groups": [[0,1,2,3,4],[5,6,7,8,9]], "fixtures": [1,2,3]}']
	var mods := {
		"player": [-1, 10, "x", null, 3.5e30],
		"overs": [0, -5, 999, "five", null],
		"version": [99, 0],
	}
	for k in mods.keys():
		for v in mods[k]:
			var d: Dictionary = wc.s.duplicate(true)
			d[k] = v
			bad.append(JSON.stringify(d))
	var dg: Dictionary = wc.s.duplicate(true)
	dg["groups"] = [[0, 1, 2, 3, 4], [5, 6, 7, 8, 8]]
	bad.append(JSON.stringify(dg))
	dg = wc.s.duplicate(true)
	dg["groups"] = [[0, 1, 2, 3, 4]]
	bad.append(JSON.stringify(dg))
	var df: Dictionary = wc.s.duplicate(true)
	df["fixtures"][3]["home"] = 42
	bad.append(JSON.stringify(df))
	df = wc.s.duplicate(true)
	df["fixtures"][3]["id"] = 7
	bad.append(JSON.stringify(df))
	df = wc.s.duplicate(true)
	df["fixtures"].resize(15)
	bad.append(JSON.stringify(df))
	df = wc.s.duplicate(true)
	df["fixtures"][5] = "nope"
	bad.append(JSON.stringify(df))
	for i in bad.size():
		_write_save(bad[i])
		var w = WorldCup.new()
		_ok(not w.load_save() and not w.active(), "bad save %d refused" % i)
	# Wrong-but-harmless field types are repaired, not fatal.
	var dr: Dictionary = wc.s.duplicate(true)
	dr["difficulty"] = 9
	dr["champion"] = 4          # no final played -> not a champion
	dr["fixtures"][0]["text"] = 12
	dr["fixtures"][1]["played"] = "yes"
	_write_save(JSON.stringify(dr))
	var w2 = WorldCup.new()
	_ok(w2.load_save(), "repairable save loads")
	if w2.active():
		_ok(int(w2.s["difficulty"]) == 2 and int(w2.s["champion"]) == -1 and not w2.is_done(), "repaired fields clamped")
		w2.simulate_all(rng)
		_ok(w2.is_done(), "repaired save plays to the end")
	# Old save (no version / nrr_balls fields) after the group stage, saved before the semis existed.
	var w3 = WorldCup.new()
	w3.new_tournament(1, 5, 1, rng)
	while w3.current_round() <= WorldCup.GROUP_ROUNDS and not w3.is_done():
		for f in w3.round_fixtures(w3.current_round()):
			w3.simulate(int(f["id"]), rng)
	var old: Dictionary = w3.s.duplicate(true)
	old.erase("version")
	old["fixtures"].resize(20)
	for f in old["fixtures"]:
		f.erase("h_nrr_balls")
		f.erase("a_nrr_balls")
	_write_save(JSON.stringify(old))
	var w4 = WorldCup.new()
	_ok(w4.load_save(), "old-format save loads")
	if w4.active():
		_ok(w4.round_fixtures(WorldCup.SF_ROUND).size() == 2, "missing semis rebuilt on load")
		_ok(JSON.stringify(w4.table(0)) == JSON.stringify(w3.table(0)), "old save: NRR rebuilt identically")
	# Final played but champion missing -> champion restored on load.
	w3.simulate_all(rng)
	var nc: Dictionary = w3.s.duplicate(true)
	nc["champion"] = -1
	_write_save(JSON.stringify(nc))
	var w5 = WorldCup.new()
	_ok(w5.load_save() and w5.is_done() and int(w5.s["champion"]) == int(w3.s["champion"]), "champion restored from final")
	# Abandon: the save and any temp file go away.
	w5.save()
	_ok(WorldCup.has_save() and not FileAccess.file_exists(WorldCup.SAVE_PATH + ".tmp"), "atomic save leaves no temp file")
	WorldCup.delete_save()
	_ok(not WorldCup.has_save() and not WorldCup.new().load_save(), "abandoned tournament has no save")


## Super over: one over per side, at most two wickets; both orientations; mostly decisive.
func _test_super_over() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 314
	var res := {-1: 0, 0: 0, 1: 0}
	for i in 400:
		var w: int = WorldCup.super_over_once(Nations.get_team(i % 10), Nations.get_team((i + 3) % 10), i % 2, rng)
		res[w] += 1
	print("super overs: A %d, B %d, level %d" % [res[0], res[1], res[-1]])
	_ok(res[0] > 100 and res[1] > 100, "super over can go either way")
	_ok(res[-1] < 120, "super over usually decisive")
	var a := Innings.new()
	a.setup(Nations.get_team(0), Nations.get_team(1), 1)
	WorldCup._super_innings(a, rng)
	_ok(a.finished and a.wickets <= 2 and a.legal_balls <= 6, "super-over innings: <= 6 balls, <= 2 wickets")


## A whole career the way a player meets it: start from the hub, play every one of the
## player's fixtures through Game.start_match + Game.innings (as the match scene does),
## simulate the others from the hub, "quit and continue" (fresh hub from the save) after
## every round, reach the champion screen, start a new World Cup from it, then abandon.
## Also watches the object count so a long session can't leak nodes.
func _test_session(rng: RandomNumberGenerator) -> void:
	var Hub = load("res://scripts/ui/world_cup_hub.gd")
	WorldCup.delete_save()
	Game.world_cup = null
	Game.set_meta("wc_new", true)
	var hub: Control = Hub.new()
	add_child(hub)
	await get_tree().process_frame
	hub._start_new()
	await get_tree().process_frame
	_ok(WorldCup.has_save(), "session: starting saves at once")
	var objs0 := 0
	var rounds := 0
	var guard := 0
	while not Game.world_cup.is_done() and guard < 20:
		guard += 1
		var wc = Game.world_cup
		var f: Dictionary = wc.player_next()
		if not f.is_empty():
			# Play it "for real": the hub's _play() setup, then both innings via Game.
			Game.custom_teams = wc.match_teams(f)
			Game.wc_fixture = int(f["id"])
			Game.human_side = 0
			Game.overs = wc.overs()
			Game.batting_first = rng.randi_range(0, 1)
			Game.start_match()
			QuickSim.simulate_innings(Game.innings[0], rng)
			Game.begin_second_innings()
			QuickSim.simulate_innings(Game.innings[1], rng)
			Game.compute_result()
			wc.record(Game.wc_fixture, Game.innings[0], Game.innings[1], true, rng)
			wc.save()
			Game.clear_world_cup_match()
			_ok(wc.fixture(int(f["id"]))["played"] and wc.fixture(int(f["id"]))["by_player"], "session: player's match recorded")
		# (No fixture = a group-stage bye or knocked out: the hub just simulates the round.)
		if not wc.is_done():
			hub._sim_others()
			await get_tree().process_frame
		# Quit and continue: a brand-new hub that must load the save.
		hub.queue_free()
		await get_tree().process_frame
		Game.world_cup = null
		Game.set_meta("wc_new", false)
		hub = Hub.new()
		add_child(hub)
		await get_tree().process_frame
		_ok(Game.world_cup != null and Game.world_cup.active(), "session: continue loads the save")
		rounds += 1
		if rounds == 2:
			objs0 = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	_ok(Game.world_cup.is_done(), "session: tournament reaches a champion")
	_ok(hub.mode == "champion", "session: champion screen after the last match")
	var objs1 := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	print("session: %d hub rounds, objects after round 2: %d, at the end: %d" % [rounds, objs0, objs1])
	_ok(objs1 - objs0 < 400, "session: no object growth across rounds (%d -> %d)" % [objs0, objs1])
	# New World Cup from the champion screen (what its button does, minus the scene change).
	hub.queue_free()
	await get_tree().process_frame
	Game.set_meta("wc_new", true)
	Game.world_cup = null
	hub = Hub.new()
	add_child(hub)
	await get_tree().process_frame
	_ok(hub.mode == "new", "session: New World Cup after finishing opens the new screen")
	_ok(WorldCup.has_save(), "session: old save kept until the new one starts")
	hub._start_new()
	await get_tree().process_frame
	var fresh = WorldCup.new()
	_ok(fresh.load_save() and not fresh.is_done() and fresh.current_round() == 1, "session: new tournament replaces the finished save")
	# Abandon (the confirm's yes button deletes the save, then goes to the menu).
	hub._confirm_abandon()
	await get_tree().process_frame
	WorldCup.delete_save()
	_ok(not WorldCup.has_save(), "session: abandon removes the save")
	hub.queue_free()
	Game.world_cup = null
	await get_tree().process_frame
