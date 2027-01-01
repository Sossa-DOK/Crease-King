extends RefCounted
## Builds a scorecard panel (batting + bowling) for one innings, plus helpers
## for match highlights (top scorer, best bowler, player of the match).

const UI = preload("res://scripts/ui/ui_kit.gd")
const Teams = preload("res://scripts/core/teams.gd")


static func build(inn, width: float = 440.0) -> PanelContainer:
	var root := UI.panel(UI.BG, inn.batting["trim"] if inn.batting.has("trim") else UI.EDGE)
	root.custom_minimum_size = Vector2(width, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	root.add_child(v)
	var team_col: Color = inn.batting["color"]
	var head := PanelContainer.new()
	var hs := UI.style(team_col.darkened(0.15 if team_col.get_luminance() < 0.45 else 0.4), team_col.lightened(0.4), 1)
	hs.set_content_margin_all(2)
	head.add_theme_stylebox_override("panel", hs)
	v.add_child(head)
	var hh := HBoxContainer.new()
	head.add_child(hh)
	var nm := UI.label(" %s BATTING" % inn.batting["name"].to_upper(), 11, Color.WHITE)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(nm)
	hh.add_child(UI.label("%d/%d  (%s ov) " % [inn.runs, inn.wickets, inn.overs_text()], 11, Color.WHITE))
	var top := top_batter(inn)
	# Long cards (all out, many bowlers) pack their rows a pixel tighter so they fit the result screen.
	var rows: int = inn.bowl_order.size()
	for c0 in inn.bat_cards:
		if c0["batted"] or c0["out"] or not inn.finished:
			rows += 1
	var vsep := -4 if rows > 17 else -3
	# A phone gets the biggest text that still leaves room for the buttons under the card.
	var fs := 8
	if UI.touch():
		fs = 10 if rows <= 14 else (9 if rows <= 17 else 8)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", vsep)
	v.add_child(grid)
	for h in ["BATTER", "", "R", "B", "4s", "6s"]:
		grid.add_child(UI.label(h, fs, UI.CYAN))
	var dnb: Array = []
	for i in inn.bat_cards.size():
		var c: Dictionary = inn.bat_cards[i]
		# Batters who never came in are listed on one "Did not bat" line (keeps long cards on screen).
		if not c["batted"] and not c["out"] and inn.finished:
			dnb.append(Teams.short_name(c["name"]))
			continue
		var how := ""
		if c["out"]:
			how = c["how"]
		elif c["batted"]:
			how = "not out"
		var col := UI.TEXT if c["batted"] else UI.DIM
		if c["batted"] and not c["out"]:
			col = UI.GOOD
		if i == top:
			col = UI.ACCENT
		var star := "*" if c["batted"] and not c["out"] else ""
		var nml := UI.label(c["name"], fs, col)
		nml.custom_minimum_size.x = 110
		grid.add_child(nml)
		var hl := UI.label(how, fs, UI.DIM)
		hl.custom_minimum_size.x = 150
		hl.clip_text = true
		grid.add_child(hl)
		grid.add_child(UI.label(str(c["runs"]) + star if c["batted"] else "", fs, col))
		grid.add_child(UI.label(str(c["balls"]) if c["batted"] else "", fs, UI.DIM))
		grid.add_child(UI.label(str(c["fours"]) if c["batted"] else "", fs, UI.DIM))
		grid.add_child(UI.label(str(c["sixes"]) if c["batted"] else "", fs, UI.DIM))
	if dnb.size() > 0:
		var dtxt := "Did not bat: " + ", ".join(dnb)
		# Nine or ten names overflow one line: drop the initials (surnames only) before the ellipsis.
		if dtxt.length() > int((width - 12.0) / (fs * 0.5625)):
			var sn: Array = []
			for d in dnb:
				var ds := String(d)
				sn.append(ds.substr(ds.find(" ") + 1) if ds.find(". ") == 1 else ds)
			dtxt = "Did not bat: " + ", ".join(sn)
		var dl := UI.label(dtxt, fs, UI.DIM)
		dl.clip_text = true
		dl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		dl.custom_minimum_size.x = width - 12
		v.add_child(dl)
	var ex: Dictionary = inn.extras
	v.add_child(UI.label("Extras %d (wd %d, nb %d, b %d, lb %d)    Run rate %.2f" % [inn.extras_total(), ex["wides"],
		ex["no_balls"], ex["byes"], ex.get("leg_byes", 0), inn.run_rate()], fs, UI.DIM))
	if inn.fow.size() > 0:
		var parts: Array = []
		for f in inn.fow:
			parts.append("%d-%d" % [f["wicket"], f["score"]])
		var fl := UI.label("Fall: " + "  ".join(parts), fs, UI.DIM)
		fl.clip_text = true
		fl.custom_minimum_size.x = width - 12
		v.add_child(fl)
	var bgrid := GridContainer.new()
	bgrid.columns = 6
	bgrid.add_theme_constant_override("h_separation", 12)
	bgrid.add_theme_constant_override("v_separation", vsep)
	v.add_child(bgrid)
	var best := best_bowler(inn)
	for h in ["BOWLER", "O", "M", "R", "W", "ECON"]:
		bgrid.add_child(UI.label(h, fs, UI.CYAN))
	for idx in inn.bowl_order:
		var b: Dictionary = inn.bowl_cards[idx]
		var bc := UI.ACCENT if idx == best else UI.TEXT
		var bn := UI.label(b["name"], fs, bc)
		bn.custom_minimum_size.x = 110
		bgrid.add_child(bn)
		bgrid.add_child(UI.label(inn.overs_text(b["balls"]), fs))
		bgrid.add_child(UI.label(str(b["maidens"]), fs, UI.DIM))
		bgrid.add_child(UI.label(str(b["runs"]), fs))
		bgrid.add_child(UI.label(str(b["wickets"]), fs, UI.ACCENT if int(b["wickets"]) > 0 else UI.TEXT))
		var econ := float(b["runs"]) / maxf(1.0, float(b["balls"])) * 6.0
		bgrid.add_child(UI.label("%.1f" % econ if int(b["balls"]) > 0 else "-", fs, UI.DIM))
	return root


## Batting slot of the top scorer (or -1).
static func top_batter(inn) -> int:
	var best := -1
	var best_r := -1
	for i in inn.bat_cards.size():
		var c: Dictionary = inn.bat_cards[i]
		if not c["batted"]:
			continue
		var r: int = c["runs"]
		if r > best_r or (r == best_r and best >= 0 and int(c["balls"]) < int(inn.bat_cards[best]["balls"])):
			best_r = r
			best = i
	return best


## Bowling-side player index of the best bowler (most wickets, then fewest runs), or -1.
static func best_bowler(inn) -> int:
	var best := -1
	for idx in inn.bowl_order:
		var b: Dictionary = inn.bowl_cards[idx]
		if int(b["balls"]) == 0:
			continue
		if best < 0:
			best = idx
			continue
		var cur: Dictionary = inn.bowl_cards[best]
		if int(b["wickets"]) > int(cur["wickets"]) or (int(b["wickets"]) == int(cur["wickets"]) and int(b["runs"]) < int(cur["runs"])):
			best = idx
	return best


## "T. Varga 54 (38)" for the innings' top scorer.
static func top_batter_text(inn) -> String:
	var i := top_batter(inn)
	if i < 0:
		return "-"
	var c: Dictionary = inn.bat_cards[i]
	return "%s %d%s (%d)" % [Teams.short_name(c["name"]), c["runs"], "" if c["out"] else "*", c["balls"]]


## "D. Marchetti 3/24" for the innings' best bowler.
static func best_bowler_text(inn) -> String:
	var i := best_bowler(inn)
	if i < 0:
		return "-"
	var b: Dictionary = inn.bowl_cards[i]
	return "%s %d/%d" % [Teams.short_name(b["name"]), b["wickets"], b["runs"]]
