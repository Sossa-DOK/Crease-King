extends Control
## World Cup screens: new-tournament setup (nation, overs, difficulty) and the
## tournament hub (next match, group tables, fixtures, bracket, champion).
## Open with Game.set_meta("wc_new", true) for a new tournament; otherwise the
## saved tournament (or Game.world_cup) is shown.

const UI = preload("res://scripts/ui/ui_kit.gd")
const Backdrop = preload("res://scripts/ui/backdrop.gd")
const Nations = preload("res://scripts/core/nations.gd")
const WorldCup = preload("res://scripts/core/world_cup.gd")

const OVERS := [2, 5, 10, 20]
const DIFFS := ["Easy", "Normal", "Hard"]
const VIEWS := ["Groups", "Fixtures", "Bracket"]

var wc                      # WorldCup
var mode := "hub"           # "new" | "hub" | "confirm" | "champion"
var left: VBoxContainer
var left_panel: PanelContainer
var right_panel: PanelContainer
var right: VBoxContainer
var content: Control
var tab_btns: Array = []
var view := 0
var title_lbl: Label
var sub_lbl: Label
var hint_lbl: Label
var msg := ""
var vals := {"nation": 2, "overs": 1, "diff": 1}
var rows: Array = []
var overlay: Control
var t := 0.0
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	theme = UI.menu_theme()
	rng.randomize()
	var bg := Backdrop.new()
	bg.mood = 1
	bg.dim = 0.45
	UI.full_rect(bg)
	add_child(bg)
	title_lbl = UI.title("CREASE KINGS WORLD CUP", 16)
	title_lbl.anchor_right = 1.0
	title_lbl.offset_top = 3
	add_child(title_lbl)
	sub_lbl = UI.label("", 9, UI.CYAN, HORIZONTAL_ALIGNMENT_CENTER)
	sub_lbl.anchor_right = 1.0
	sub_lbl.offset_top = 24
	add_child(sub_lbl)
	left_panel = UI.panel()
	var ph := 316.0 if UI.touch() else 296.0      # no key hints to leave room for
	left_panel.custom_minimum_size = Vector2(196, ph)
	UI.place(left_panel, 6, 38)
	add_child(left_panel)
	left = VBoxContainer.new()
	left.add_theme_constant_override("separation", 3)
	left_panel.add_child(left)
	right_panel = UI.panel(Color(0.03, 0.05, 0.12, 0.92))
	right_panel.custom_minimum_size = Vector2(426, ph)
	UI.place(right_panel, 208, 38)
	add_child(right_panel)
	right = VBoxContainer.new()
	right.add_theme_constant_override("separation", 3)
	right_panel.add_child(right)
	hint_lbl = UI.label("", 9, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	hint_lbl.anchor_top = 1.0
	hint_lbl.anchor_bottom = 1.0
	hint_lbl.anchor_right = 1.0
	hint_lbl.offset_top = -14
	add_child(hint_lbl)
	Game.clear_world_cup_match()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--wc-view="):   # dev screenshots: open on a given view
			view = clampi(int(arg.substr(10)), 0, VIEWS.size() - 1)
	var want_new: bool = Game.has_meta("wc_new") and Game.get_meta("wc_new")
	Game.set_meta("wc_new", false)
	wc = Game.world_cup
	if want_new:
		wc = null
	elif wc == null or not wc.active():
		wc = WorldCup.new()
		if not wc.load_save():
			wc = null
	Game.world_cup = wc
	if wc == null:
		_build_new()
	else:
		vals["overs"] = maxi(0, OVERS.find(wc.overs()))
		_build_hub()
		if wc.is_done():
			_show_champion()
	Sfx.crowd(true, -26.0)


# ================================================================== new tournament

func _build_new() -> void:
	mode = "new"
	sub_lbl.text = "Pick your nation - 10 teams, 2 groups, semi-finals and a final"
	_clear(left)
	rows.clear()
	left.add_child(UI.label("NEW WORLD CUP", 10, UI.CYAN, HORIZONTAL_ALIGNMENT_CENTER))   # as the match setup panel heading
	for k in [["nation", "Nation"], ["overs", "Overs"], ["diff", "Difficulty"]]:
		var b := UI.value_button(k[1], 10)
		b.set_meta("key", k[0])
		b.custom_minimum_size = Vector2(184, 18)
		var key: String = k[0]
		b.pressed.connect(func(): _change(key, UI.tap_dir(b)))
		rows.append(b)
		left.add_child(b)
	left.add_child(UI.para("Groups of 5 play each other once. Top two in each group reach the semi-finals.", 184, 8, UI.DIM))
	if WorldCup.has_save():
		left.add_child(UI.para("Starting replaces your saved World Cup.", 184, 8, UI.BAD))
	var go := UI.button("Start World Cup  >", _start_new)
	left.add_child(go)
	left.add_child(UI.button("Back", func(): Game.goto("main_menu")))
	_refresh_new()
	hint_lbl.text = UI.nav_hint("[%s] Change" % ("D-pad" if Controls.using_gamepad else "Left/Right"))
	UI.defer_focus(rows[0])


func _change(key: String, dir: int) -> void:
	var n: int = {"nation": Nations.count(), "overs": OVERS.size(), "diff": DIFFS.size()}[key]
	vals[key] = (int(vals[key]) + dir + n) % n
	Sfx.play("blip")
	_refresh_new()


func _refresh_new() -> void:
	UI.set_value(rows[0], Nations.name_of(vals["nation"]))
	UI.set_value(rows[1], "%d overs" % OVERS[vals["overs"]])
	UI.set_value(rows[2], DIFFS[vals["diff"]])
	_clear(right)
	var team: Dictionary = Nations.get_team(vals["nation"])
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(UI.swatch(team["color"], team["trim"], 16, 16))
	head.add_child(UI.label(team["name"].to_upper(), 14, UI.ACCENT))
	var st: int = Nations.strength(vals["nation"])
	head.add_child(UI.label("  Rating %d  %s" % [st, UI.pips(clampi((st - 58) * 5, 0, 100))], 9, UI.CYAN))
	right.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 0)
	for h in ["PLAYER", "BAT", "BOWL", "STYLE"]:      # same headings/colour as the match setup squads
		grid.add_child(UI.label(h, 8, UI.CYAN))
	for p in team["players"]:
		var nm: String = p["name"] + (" (wk)" if p["keeper"] else "") + (" (lh)" if p.get("left", false) else "")
		grid.add_child(UI.label(nm, 9))
		grid.add_child(UI.label(UI.pips(int(p["bat"])), 8, UI.GOOD))
		grid.add_child(UI.label(UI.pips(int(p["bowl"])) if p["style"] != "" else "", 8, UI.CYAN))
		grid.add_child(UI.label(UI.style_name(p["style"], p.get("left_arm", false)), 8, UI.DIM))
	right.add_child(grid)
	right.add_child(UI.para("All player names are fictional.", 400, 8, UI.DIM))


func _start_new() -> void:
	wc = WorldCup.new()
	wc.new_tournament(int(vals["nation"]), OVERS[vals["overs"]], int(vals["diff"]), rng)
	wc.save()
	Game.world_cup = wc
	msg = "The draw is made! Good luck, %s." % Nations.name_of(wc.player())
	_build_hub()


# ================================================================== hub

func _build_hub() -> void:
	mode = "hub"
	if overlay and is_instance_valid(overlay):
		overlay.queue_free()
		overlay = null
	_set_panels_visible(true)
	sub_lbl.text = "%s  |  %d overs  |  %s  |  You: %s" % [wc.stage_name(), wc.overs(),
		DIFFS[clampi(int(wc.s["difficulty"]), 0, 2)], Nations.name_of(wc.player())]
	_build_left()
	_build_right()
	hint_lbl.text = UI.nav_hint("[%s/%s] View" % [Controls.name_of("prev_option"), Controls.name_of("next_option")])


func _build_left() -> void:
	_clear(left)
	var first: Control = null
	if wc.is_done():
		var ch := int(wc.s["champion"])
		left.add_child(UI.label("CHAMPIONS", 11, UI.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
		left.add_child(UI.label(Nations.name_of(ch), 14, UI.GOOD if ch == wc.player() else UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
		first = UI.button("Champions' parade", _show_champion)
		left.add_child(first)
		left.add_child(UI.button("New World Cup", func():
			Game.set_meta("wc_new", true)
			Game.world_cup = null
			Game.goto("world_cup")))
	else:
		var f: Dictionary = wc.player_next()
		if not f.is_empty():
			left.add_child(UI.label("YOUR NEXT MATCH", 9, UI.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
			left.add_child(UI.label(wc.fixture_label(f), 9, UI.CYAN, HORIZONTAL_ALIGNMENT_CENTER))
			left.add_child(_vs_row(f))
			left.add_child(UI.label("%d overs a side" % wc.overs(), 8, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
			var fid := int(f["id"])
			first = UI.button("Play match", func(): _play(fid))
			left.add_child(first)
			left.add_child(UI.button("Simulate match", func(): _sim_player(fid)))
			if _others_pending():
				left.add_child(UI.button("Simulate other matches", _sim_others))
		elif wc.player_alive() and not wc.player_done_this_round().is_empty():
			var pf: Dictionary = wc.player_done_this_round()
			left.add_child(UI.label("YOUR MATCH IS DONE", 10, UI.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
			left.add_child(UI.para(String(pf["text"]), 184, 8, UI.GOOD if int(pf["winner"]) == wc.player() else UI.TEXT))
			left.add_child(UI.para(wc.score_line(pf), 184, 8, UI.DIM))
			first = UI.button("Simulate other matches  >", _sim_others)
			left.add_child(first)
		elif wc.player_alive():
			left.add_child(UI.label("BYE THIS ROUND", 10, UI.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
			left.add_child(UI.para("You sit this round out. Watch how the others get on.", 184, 8, UI.DIM))
			first = UI.button("Simulate round  >", _sim_others)
			left.add_child(first)
		else:
			left.add_child(UI.label("KNOCKED OUT", 11, UI.BAD, HORIZONTAL_ALIGNMENT_CENTER))
			left.add_child(UI.para("%s are out. See who lifts the cup." % Nations.name_of(wc.player()), 184, 8, UI.DIM))
			first = UI.button("Simulate next round  >", _sim_others)
			left.add_child(first)
			left.add_child(UI.button("Simulate to the end", func():
				wc.simulate_all(rng)
				_after_change("All remaining matches simulated.")))
	var ends: Container = left
	if UI.touch():       # side by side, to leave room for taller buttons
		ends = HBoxContainer.new()
		left.add_child(ends)
	if not wc.is_done():
		ends.add_child(UI.button("Abandon" if UI.touch() else "Abandon tournament", _confirm_abandon))
	ends.add_child(UI.button("Main menu", func(): Game.goto("main_menu")))
	if msg != "":
		left.add_child(UI.para(msg, 184, 8, UI.GOOD))
	_my_matches()
	if first:
		UI.defer_focus(first)


## Compact list of the player's fixtures: round, opponent, result.
func _my_matches() -> void:
	var me: int = wc.player()
	var lines: Array = []
	for f in wc.fixtures():
		if int(f["home"]) != me and int(f["away"]) != me:
			continue
		var opp := int(f["away"]) if int(f["home"]) == me else int(f["home"])
		var rnd := int(f["round"])
		var tag := "R%d" % rnd if rnd <= WorldCup.GROUP_ROUNDS else ("SF" if rnd == WorldCup.SF_ROUND else "F")
		var res := "-"
		var col := UI.DIM
		if f["played"]:
			var w := int(f["winner"])
			res = "TIED" if w < 0 else ("WON" if w == me else "LOST")
			col = UI.ACCENT if w < 0 else (UI.GOOD if w == me else UI.BAD)
			if w >= 0 and int(f["h_runs"]) == int(f["a_runs"]):
				res += " (s/o)"
		lines.append([tag, Nations.short_of(opp), res, col, f["by_player"]])
	if lines.is_empty():
		return
	left.add_child(UI.label("YOUR MATCHES", 8, UI.ACCENT))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", -1)
	for l in lines:
		grid.add_child(UI.label(l[0], 8, UI.DIM))
		grid.add_child(UI.label("v " + l[1], 8, UI.TEXT))
		grid.add_child(UI.label(l[2], 8, l[3]))
		grid.add_child(UI.label("played" if l[4] else ("sim" if l[2] != "-" else ""), 8, UI.DIM))
	left.add_child(grid)


func _vs_row(f: Dictionary) -> Control:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 4)
	for side in ["home", "away"]:
		var n := int(f[side])
		var tm: Dictionary = Nations.NATIONS[n]
		h.add_child(UI.swatch(tm["color"], tm["trim"], 10, 10))
		h.add_child(UI.label(tm["name"], 10, UI.GOOD if n == wc.player() else UI.TEXT))
		if side == "home":
			h.add_child(UI.label("v", 9, UI.DIM))
	return h


func _others_pending() -> bool:
	for f in wc.round_fixtures(wc.current_round()):
		if not f["played"] and int(f["home"]) != wc.player() and int(f["away"]) != wc.player():
			return true
	return false


func _build_right() -> void:
	_clear(right)
	tab_btns.clear()
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	right.add_child(bar)
	for i in VIEWS.size():
		var k := i
		var b := UI.button(VIEWS[i], func(): _set_view(k), "blip")
		b.add_theme_font_size_override("font_size", 13 if UI.touch() else 9)
		bar.add_child(b)
		tab_btns.append(b)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 2)
	right.add_child(content)
	_set_view(view)


func _set_view(v: int) -> void:
	view = (v + VIEWS.size()) % VIEWS.size()
	for i in tab_btns.size():
		(tab_btns[i] as Button).modulate = Color.WHITE if i == view else Color(0.6, 0.6, 0.7)
	_clear(content)
	match view:
		0:
			_view_groups()
		1:
			_view_fixtures()
		2:
			_view_bracket()


func _view_groups() -> void:
	for g in 2:
		content.add_child(UI.label("GROUP %s" % "AB"[g], 10, UI.ACCENT))
		var grid := GridContainer.new()
		grid.columns = 8
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 0)
		for h in ["#", "Team", "P", "W", "L", "T/NR", "Pts", "NRR"]:
			grid.add_child(UI.label(h, 8, UI.DIM))
		var tb: Array = wc.table(g)
		var through := _qualified(g, tb)
		for i in tb.size():
			var r: Dictionary = tb[i]
			var team := int(r["team"])
			var col := UI.GOOD if team == wc.player() else UI.TEXT
			var q: bool = through.has(team)
			grid.add_child(UI.label(str(i + 1) + ("*" if q else ""), 9, UI.ACCENT if q else UI.DIM))
			var nm := UI.label(Nations.name_of(team), 9, col)
			nm.custom_minimum_size = Vector2(96, 0)
			grid.add_child(nm)
			for k in ["p", "w", "l", "t", "pts"]:
				grid.add_child(UI.label(str(int(r[k])), 9, col, HORIZONTAL_ALIGNMENT_RIGHT))
			grid.add_child(UI.label(WorldCup.nrr_text(float(r["nrr"])), 9, col, HORIZONTAL_ALIGNMENT_RIGHT))
		content.add_child(grid)
	content.add_child(UI.label("Top two reach the semi-finals (* = through).  Win 2 pts, tie 1.", 8, UI.DIM))


## Teams of group g (rows from wc.table) that are sure of a top-two place: all
## once the group is complete, else a side that at most one rival can still
## catch on points (a points tie goes to NRR, so a rival that can draw level counts).
func _qualified(g: int, tb: Array) -> Dictionary:
	var left := {}
	var all_done := true
	for t in wc.s["groups"][g]:
		left[int(t)] = 0
	for f in wc.fixtures():
		if f["stage"] != "AB"[g] or f["played"]:
			continue
		all_done = false
		left[int(f["home"])] += 1
		left[int(f["away"])] += 1
	var out := {}
	for i in tb.size():
		var team := int(tb[i]["team"])
		if all_done:
			if i < 2:
				out[team] = true
			continue
		var pts := int(tb[i]["pts"])
		var catchers := 0
		for r in tb:
			var other := int(r["team"])
			if other != team and int(r["pts"]) + 2 * int(left[other]) >= pts:
				catchers += 1
		if catchers <= 1:
			out[team] = true
	return out


func _view_fixtures() -> void:
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 8)
	content.add_child(cols)
	var colv: Array = [VBoxContainer.new(), VBoxContainer.new()]
	for c in colv:
		c.add_theme_constant_override("separation", 0)
		c.custom_minimum_size = Vector2(200, 0)
		cols.add_child(c)
	var cur: int = wc.current_round()
	for rnd in range(1, WorldCup.FINAL_ROUND + 1):
		var fx: Array = wc.round_fixtures(rnd)
		var c: VBoxContainer = colv[0] if rnd <= 3 else colv[1]
		var head := "Round %d" % rnd if rnd <= WorldCup.GROUP_ROUNDS else ("Semi-finals" if rnd == WorldCup.SF_ROUND else "Final")
		c.add_child(UI.label(head + ("  <" if rnd == cur else ""), 9, UI.ACCENT if rnd == cur else UI.CYAN))
		if fx.is_empty():
			c.add_child(UI.label("  to be decided", 8, UI.DIM))
			continue
		for f in fx:
			c.add_child(_fixture_line(f))


func _fixture_line(f: Dictionary) -> Control:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size = Vector2(200, 0)
	r.add_theme_font_size_override("normal_font_size", 8)
	r.add_theme_constant_override("outline_size", 2)
	r.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var parts: Array = []
	# Played: the side that batted first is listed first, so "X 38/4 v Y 39/2" reads as a chase.
	var order: Array = WorldCup.batting_order(f) if f["played"] else ["h_", "a_"]
	for p in order:
		var n := WorldCup.side_team(f, p)
		var txt := Nations.short_of(n)
		if f["played"]:
			txt += " %d/%d" % [int(f[p + "runs"]), int(f[p + "wkts"])]
		var col := "#ffffff"
		if f["played"] and int(f["winner"]) == n:
			col = "#73ff8c"
		elif f["played"] and int(f["winner"]) >= 0:
			col = "#9aa6bf"
		if n == wc.player():
			txt = "[u]%s[/u]" % txt
		parts.append("[color=%s]%s[/color]" % [col, txt])
	var tag := "" if f["played"] else "  [color=#9aa6bf]-[/color]"
	if f["played"] and int(f["winner"]) < 0:
		tag = "  [color=#ffd648]tie[/color]"
	r.text = " %s v %s%s" % [parts[0], parts[1], tag]
	return r


func _view_bracket() -> void:
	var box := Control.new()
	box.custom_minimum_size = Vector2(410, 250)
	content.add_child(box)
	var sf: Array = wc.round_fixtures(WorldCup.SF_ROUND)
	var fin: Array = wc.round_fixtures(WorldCup.FINAL_ROUND)
	var ta: Array = wc.table(0)
	var tb: Array = wc.table(1)
	var pending := sf.is_empty()
	var s1 := ["A1  " + (Nations.name_of(int(ta[0]["team"])) + "?" if pending else ""), "B2  " + (Nations.name_of(int(tb[1]["team"])) + "?" if pending else "")]
	var s2 := ["B1  " + (Nations.name_of(int(tb[0]["team"])) + "?" if pending else ""), "A2  " + (Nations.name_of(int(ta[1]["team"])) + "?" if pending else "")]
	if pending:
		_bracket_box(box, Vector2(0, 20), "SEMI-FINAL 1", s1, -1, "")
		_bracket_box(box, Vector2(0, 150), "SEMI-FINAL 2", s2, -1, "")
	else:
		_bracket_box(box, Vector2(0, 20), "SEMI-FINAL 1", _ko_lines(sf[0]), int(sf[0]["winner"]), sf[0]["text"])
		_bracket_box(box, Vector2(0, 150), "SEMI-FINAL 2", _ko_lines(sf[1]), int(sf[1]["winner"]), sf[1]["text"])
	if fin.is_empty():
		_bracket_box(box, Vector2(150, 85), "FINAL", ["Winner SF1", "Winner SF2"], -1, "")
	else:
		_bracket_box(box, Vector2(150, 85), "FINAL", _ko_lines(fin[0]), int(fin[0]["winner"]), fin[0]["text"])
	var champ := "?" if not wc.is_done() else Nations.name_of(int(wc.s["champion"]))
	_bracket_box(box, Vector2(300, 90), "CHAMPIONS", [champ], -1, "")
	var lines := Control.new()
	lines.custom_minimum_size = box.custom_minimum_size
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.draw.connect(func():
		var c := UI.EDGE
		lines.draw_line(Vector2(140, 42), Vector2(145, 42), c, 1)
		lines.draw_line(Vector2(145, 42), Vector2(145, 107), c, 1)
		lines.draw_line(Vector2(140, 172), Vector2(145, 172), c, 1)
		lines.draw_line(Vector2(145, 172), Vector2(145, 107), c, 1)
		lines.draw_line(Vector2(145, 107), Vector2(150, 107), c, 1)
		lines.draw_line(Vector2(290, 107), Vector2(300, 107), c, 1))
	box.add_child(lines)
	box.move_child(lines, 0)


func _ko_lines(f: Dictionary) -> Array:
	# Played: batting order, with overs, so "A 52/4 (5) / B 53/2 (4.3)" reads as a chase.
	var out: Array = []
	var order: Array = WorldCup.batting_order(f) if f["played"] else ["h_", "a_"]
	for p in order:
		var n := WorldCup.side_team(f, p)
		var txt := Nations.name_of(n)
		if f["played"]:
			txt += "  %d/%d (%s)" % [int(f[p + "runs"]), int(f[p + "wkts"]), WorldCup._ov(int(f[p + "balls"]))]
		out.append(txt)
	return out


func _bracket_box(parent: Control, pos: Vector2, head: String, lines: Array, winner: int, foot: String) -> void:
	var p := UI.panel(Color(0.06, 0.09, 0.2, 0.95), UI.EDGE)
	p.position = pos
	p.custom_minimum_size = Vector2(140 if head != "CHAMPIONS" else 108, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	v.add_child(UI.label(head, 8, UI.ACCENT))
	for i in lines.size():
		var col := UI.TEXT
		if winner >= 0:
			col = UI.GOOD if Nations.name_of(winner) in String(lines[i]) else UI.DIM
		if Nations.name_of(wc.player()) in String(lines[i]) and winner < 0:
			col = UI.CYAN
		v.add_child(UI.label(String(lines[i]), 9, col))
	if foot != "":
		v.add_child(UI.para(foot, 130, 8, UI.DIM))
	parent.add_child(p)


# ================================================================== actions

func _play(fid: int) -> void:
	var f: Dictionary = wc.fixture(fid)
	Game.custom_teams = wc.match_teams(f)
	Game.wc_fixture = fid
	Game.human_side = 0
	Game.overs = wc.overs()
	Game.difficulty = clampi(int(wc.s["difficulty"]), 0, 2)
	Game.world_cup = wc
	Game.goto("setup")


func _sim_player(fid: int) -> void:
	wc.simulate(fid, rng)
	_after_change("Your match was simulated.")


func _sim_others() -> void:
	var before: int = wc.current_round()
	var n: int = wc.simulate_others(rng)
	var txt := "%d match%s simulated." % [n, "" if n == 1 else "es"]
	if wc.current_round() != before and not wc.is_done():
		txt += " On to: %s." % wc.stage_name()
	_after_change(txt)


func _after_change(text: String) -> void:
	wc.save()
	msg = text
	Sfx.play("select")
	_build_hub()
	if wc.is_done():
		_show_champion()


func _confirm_abandon() -> void:
	mode = "confirm"
	_clear(left)
	left.add_child(UI.label("ABANDON?", 12, UI.BAD, HORIZONTAL_ALIGNMENT_CENTER))
	left.add_child(UI.para("This deletes your World Cup save. It can't be undone.", 184, 9))
	var keep := UI.button("Keep playing", func():
		msg = ""
		_build_hub())
	left.add_child(keep)
	left.add_child(UI.button("Yes, abandon", func():
		WorldCup.delete_save()
		Game.world_cup = null
		Game.goto("main_menu")))
	UI.defer_focus(keep)


func _show_champion() -> void:
	mode = "champion"
	if overlay and is_instance_valid(overlay):
		overlay.queue_free()
	overlay = Control.new()
	UI.full_rect(overlay)
	add_child(overlay)
	# Hide the hub underneath: its text showed through the dim, and its buttons
	# could take keyboard/pad focus from behind the overlay.
	_set_panels_visible(false)
	var dimr := ColorRect.new()
	dimr.color = Color(0.0, 0.01, 0.04, 0.88)
	UI.full_rect(dimr)
	overlay.add_child(dimr)
	var ch := int(wc.s["champion"])
	var tm: Dictionary = Nations.NATIONS[ch]
	var art := Control.new()
	UI.full_rect(art)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.draw.connect(func(): _draw_medal(art, tm))
	overlay.add_child(art)
	var you: bool = ch == wc.player()
	var head := UI.title("WORLD CHAMPIONS!" if you else "WORLD CUP CHAMPIONS", 22, UI.GOOD if you else UI.ACCENT)
	head.anchor_right = 1.0
	head.offset_top = 20
	overlay.add_child(head)
	var nm := UI.title(tm["name"].to_upper(), 26, tm["trim"] if tm["trim"].get_luminance() > 0.3 else UI.TEXT)
	nm.anchor_right = 1.0
	nm.offset_top = 210
	overlay.add_child(nm)
	var fin: Array = wc.round_fixtures(WorldCup.FINAL_ROUND)
	var line := UI.label(fin[0]["text"] if not fin.is_empty() else "", 10, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	line.anchor_right = 1.0
	line.offset_top = 246
	overlay.add_child(line)
	if not you:
		var sub := UI.label("Better luck next time, %s." % Nations.name_of(wc.player()), 9, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
		sub.anchor_right = 1.0
		sub.offset_top = 262
		overlay.add_child(sub)
	var bar := HBoxContainer.new()
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.anchor_right = 1.0
	bar.offset_top = -58 if UI.touch() else -48
	bar.offset_bottom = -24
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 8)
	overlay.add_child(bar)
	var view_b := UI.button("View tournament", func(): _build_hub())
	bar.add_child(view_b)
	bar.add_child(UI.button("New World Cup", func():
		Game.set_meta("wc_new", true)
		Game.world_cup = null
		Game.goto("world_cup")))
	bar.add_child(UI.button("Main menu", func(): Game.goto("main_menu")))
	UI.defer_focus(view_b)
	if you:
		Sfx.play("cheer")


## A generic gold winner's medal on a ribbon in the champion's colours.
func _draw_medal(ci: Control, tm: Dictionary) -> void:
	var c := Vector2(ci.size.x * 0.5, 140)
	var bob := sin(t * 2.0) * 2.0
	c.y += bob
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-26, -86), c + Vector2(-8, -86), c + Vector2(6, -30), c + Vector2(-10, -30)]), tm["color"])
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(26, -86), c + Vector2(8, -86), c + Vector2(-6, -30), c + Vector2(10, -30)]), tm["trim"])
	ci.draw_circle(c, 34, Color(0.55, 0.38, 0.05))
	ci.draw_circle(c, 31, Color(1.0, 0.80, 0.22))
	ci.draw_circle(c, 24, Color(0.92, 0.68, 0.12))
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2 + TAU * i / 10.0
		var r := 18.0 if i % 2 == 0 else 7.5
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	ci.draw_colored_polygon(pts, Color(1.0, 0.95, 0.6))
	for i in 12:
		var a := t * 1.5 + TAU * i / 12.0
		var p := c + Vector2(cos(a), sin(a)) * (52.0 + 4.0 * sin(t * 3.0 + i))
		ci.draw_rect(Rect2(p, Vector2(2, 2)), Color(1, 0.9, 0.4, 0.8))


# ================================================================== input

func _process(delta: float) -> void:
	t += delta
	if overlay and is_instance_valid(overlay):
		for ch in overlay.get_children():
			if ch is Control and not (ch is Container) and not (ch is Label) and not (ch is ColorRect):
				(ch as Control).queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Sfx.play("blip")
		match mode:
			"new":
				Game.goto("main_menu")
			"confirm":
				msg = ""
				_build_hub()
			"champion":
				_build_hub()
			_:
				Game.goto("main_menu")
		return
	var f := get_viewport().gui_get_focus_owner()
	if mode == "new" and f in rows:
		var key: String = f.get_meta("key")
		if event.is_action_pressed("ui_left"):
			_change(key, -1)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("ui_right"):
			_change(key, 1)
			get_viewport().set_input_as_handled()
			return
	if mode == "hub" and (event.is_action_pressed("prev_option") or event.is_action_pressed("next_option")):
		_set_view(view + (1 if event.is_action_pressed("next_option") else -1))
		Sfx.play("blip")
		get_viewport().set_input_as_handled()
		return
	if f == null and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down") \
			or event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right")):
		UI.focus_first(overlay if overlay and is_instance_valid(overlay) else left)
		get_viewport().set_input_as_handled()


func _set_panels_visible(v: bool) -> void:
	for c in [left_panel, right_panel, title_lbl, sub_lbl, hint_lbl]:
		if c:
			c.visible = v


static func _clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()
