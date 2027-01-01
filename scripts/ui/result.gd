extends Control
## Result screen: result banner, match highlights, both scorecards (tabbed),
## Rematch / New match / Main menu.

const UI = preload("res://scripts/ui/ui_kit.gd")
const Scorecard = preload("res://scripts/ui/scorecard.gd")
const Backdrop = preload("res://scripts/ui/backdrop.gd")
const Innings = preload("res://scripts/core/innings.gd")

var page := 1
var holder: Control
var tabs: Array = []
var title: Label
var t := 0.0
var confetti: Array = []
var fx: Control


func _ready() -> void:
	theme = UI.menu_theme()
	if Game.innings.size() < 2:
		_fake_match()   # opened directly (dev screenshots): make demo data so the screen still works
	var bg := Backdrop.new()
	bg.mood = 2
	bg.dim = 0.25
	UI.full_rect(bg)
	add_child(bg)
	fx = Control.new()
	UI.full_rect(fx)
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx.draw.connect(_draw_fx)
	add_child(fx)
	var win := Game.winner_side()
	var col := UI.ACCENT
	var head := "MATCH TIED!" if win < 0 else "%s WIN!" % Game.teams[win]["name"].to_upper()
	if Game.human_side >= 0 and win >= 0:
		col = UI.GOOD if win == Game.human_side else UI.BAD
		head = "VICTORY!" if win == Game.human_side else "DEFEAT"
	title = UI.title(head, 22, col)
	title.anchor_right = 1.0
	title.offset_top = 2
	add_child(title)
	var res_l := UI.label(Game.result_text, 11, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	res_l.anchor_right = 1.0
	res_l.offset_top = 30
	add_child(res_l)
	# Highlights strip
	var strip := HBoxContainer.new()
	strip.anchor_right = 1.0
	strip.offset_left = 8
	strip.offset_right = -8
	strip.offset_top = 46
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	strip.add_theme_constant_override("separation", 4)
	add_child(strip)
	var a: Innings = Game.innings[0]
	var b: Innings = Game.innings[1]
	strip.add_child(_hl_box("%s %d/%d" % [a.batting["short"], a.runs, a.wickets], "%s ov" % a.overs_text(), a.batting["color"]))
	strip.add_child(_hl_box("%s %d/%d" % [b.batting["short"], b.runs, b.wickets], "%s ov" % b.overs_text(), b.batting["color"]))
	strip.add_child(_hl_box("TOP SCORE", _best_bat_text(), UI.BG_LIGHT))
	strip.add_child(_hl_box("BEST BOWLING", _best_bowl_text(), UI.BG_LIGHT))
	# "M. Lenhart" style, like the Top score / Best bowling boxes (and long names fit the strip).
	var potm := preload("res://scripts/core/teams.gd").short_name(_potm())
	strip.add_child(_hl_box("PLAYER OF THE MATCH", potm, Color(0.35, 0.22, 0.02)))
	# Innings tabs
	var tabbar := HBoxContainer.new()
	UI.place(tabbar, 100, 84)
	tabbar.add_theme_constant_override("separation", 4)
	add_child(tabbar)
	for i in 2:
		var inn: Innings = Game.innings[i]
		var k := i
		var tb := UI.button("%s innings" % inn.batting["short" if UI.touch() else "name"], func(): _set_page(k), "blip")
		tb.add_theme_font_size_override("font_size", 11 if UI.touch() else 9)
		tabbar.add_child(tb)
		tabs.append(tb)
	if not UI.touch():
		tabbar.add_child(UI.label("  %s / %s switch" % [Controls.name_of("prev_option"), Controls.name_of("next_option")], 8, UI.DIM))
	holder = Control.new()
	UI.place(holder, 100, 82 if UI.touch() else 102)
	add_child(holder)
	var bar := HBoxContainer.new()
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.anchor_right = 1.0
	bar.offset_top = -36 if UI.touch() else -24
	bar.offset_bottom = -4
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 8)
	add_child(bar)
	if UI.touch():
		bar.offset_left = 8
		bar.offset_right = -8
		tabbar.reparent(bar, false)      # finger-sized tabs don't fit above the card
	var bar_btns: Array = []
	var again: Button
	if Game.is_world_cup_match():
		# World Cup fixture: the result is recorded and saved as soon as this screen opens (closing
		# the game here mustn't lose it); Continue just returns to the hub.
		_record_world_cup()
		var wl := UI.label(_wc_label(), 8, UI.CYAN)
		wl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bar.add_child(wl)
		var gap := Control.new()   # a little more air between the label and the button
		gap.custom_minimum_size.x = 6
		bar.add_child(gap)
		again = UI.button("Continue World Cup  >", _continue_world_cup)
		bar_btns = [again]
	else:
		again = UI.button("Rematch", func():
			Game.set_meta("rematch", true)
			Game.goto("setup"))
		var newm := UI.button("New match", func(): Game.goto("setup"))
		var menu := UI.button("Main menu", func(): Game.goto("main_menu"))
		bar_btns = [again, newm, menu]
	for btn in bar_btns:
		bar.add_child(btn)
	# Focus wiring: tabs <-> buttons with up/down.
	for tb in tabs:
		tb.focus_neighbor_bottom = tb.get_path_to(again)
	for btn in bar_btns:
		btn.focus_neighbor_top = btn.get_path_to(tabs[0])
	_set_page(1)
	# Delayed so a button mashed on the last ball can't press Rematch / Continue at once.
	UI.focus_after(again, 0.6, self)
	if win >= 0 and (Game.human_side < 0 or win == Game.human_side):
		var r := RandomNumberGenerator.new()
		for i in 70:
			confetti.append([Vector2(r.randf() * maxf(640.0, get_viewport_rect().size.x), -r.randf() * 360), r.randf_range(20, 50), Color.from_hsv(r.randf(), 0.8, 1.0)])
		Sfx.play("cheer")
	Sfx.crowd(true, -24.0)


func _hl_box(top: String, bottom: String, col: Color) -> Control:
	var p := PanelContainer.new()
	# Bright kit colours (e.g. gold) get darkened more so white text stays readable.
	var s := UI.bevel(col.darkened(0.2 if col.get_luminance() < 0.45 else 0.45), col.lightened(0.35))
	s.set_content_margin_all(3)
	s.content_margin_left = 5     # the pixel font's last glyph overhangs its box slightly
	s.content_margin_right = 5
	p.add_theme_stylebox_override("panel", s)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -2)
	p.add_child(v)
	v.add_child(UI.label(top, 8, UI.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UI.label(bottom, 9, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER))
	return p


func _best_bat_text() -> String:
	var a: Innings = Game.innings[0]
	var b: Innings = Game.innings[1]
	var ia := Scorecard.top_batter(a)
	var ib := Scorecard.top_batter(b)
	var ra: int = a.bat_cards[ia]["runs"] if ia >= 0 else -1
	var rb: int = b.bat_cards[ib]["runs"] if ib >= 0 else -1
	return Scorecard.top_batter_text(a if ra >= rb else b)


func _best_bowl_text() -> String:
	var best := ""
	var bw := -1
	var br := 9999
	for inn in Game.innings:
		var i: int = Scorecard.best_bowler(inn)
		if i < 0:
			continue
		var c: Dictionary = inn.bowl_cards[i]
		if int(c["wickets"]) > bw or (int(c["wickets"]) == bw and int(c["runs"]) < br):
			bw = c["wickets"]
			br = c["runs"]
			best = Scorecard.best_bowler_text(inn)
	return best if best != "" else "-"


## Simple impact score: runs + 22 per wicket, small bonus for the winning side.
func _potm() -> String:
	var score := {}
	var win := Game.winner_side()
	for i in Game.innings.size():
		var inn: Innings = Game.innings[i]
		var bat_side := Game.batting_first if i == 0 else 1 - Game.batting_first
		var bat_bonus := 1.15 if bat_side == win else 1.0
		var bowl_bonus := 1.15 if (1 - bat_side) == win else 1.0
		for c in inn.bat_cards:
			if c["batted"]:
				score[c["name"]] = float(score.get(c["name"], 0.0)) + (float(c["runs"]) + float(c["sixes"])) * bat_bonus
		for idx in inn.bowl_order:
			var bc: Dictionary = inn.bowl_cards[idx]
			var econ_bonus := maxf(0.0, 9.0 - float(bc["runs"]) / maxf(1.0, float(bc["balls"])) * 6.0)
			score[bc["name"]] = float(score.get(bc["name"], 0.0)) + (22.0 * float(bc["wickets"]) + econ_bonus) * bowl_bonus
	var best := "-"
	var bs := -1.0
	for k in score.keys():
		if float(score[k]) > bs:
			bs = score[k]
			best = k
	return best


func _set_page(p: int) -> void:
	page = p
	for i in tabs.size():
		var tb: Button = tabs[i]
		tb.modulate = Color.WHITE if i == page else Color(0.6, 0.6, 0.7)
	for c in holder.get_children():
		holder.remove_child(c)
		c.queue_free()
	holder.add_child(Scorecard.build(Game.innings[page], 440))


func _process(delta: float) -> void:
	t += delta
	if is_instance_valid(title):
		var s := 1.0 + 0.04 * sin(t * 4.0)
		title.pivot_offset = Vector2(title.size.x * 0.5, 14)
		title.scale = Vector2(s, s)
	if confetti.size() > 0:
		for c in confetti:
			c[0].y += c[1] * delta
			c[0].x += sin(t * 3.0 + c[1]) * 0.3
			if c[0].y > 370:
				c[0].y = -10
		fx.queue_redraw()


func _draw_fx() -> void:
	for c in confetti:
		fx.draw_rect(Rect2(c[0], Vector2(2, 3)), c[2])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("prev_option") or event.is_action_pressed("next_option"):
		_set_page(1 - page)
		Sfx.play("blip")
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if Game.is_world_cup_match():
			_continue_world_cup()   # never lose a World Cup result by backing out
		else:
			Game.goto("main_menu")
	elif get_viewport().gui_get_focus_owner() == null and (event.is_action_pressed("ui_left") \
			or event.is_action_pressed("ui_right") or event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
		UI.focus_first(self)
		get_viewport().set_input_as_handled()


func _wc_label() -> String:
	var wc = Game.world_cup
	if wc == null:
		return "WORLD CUP"
	var f: Dictionary = wc.fixture(Game.wc_fixture)
	if f.is_empty():
		return "WORLD CUP"
	var s := "WORLD CUP  -  %s" % wc.fixture_label(f).to_upper()
	if Game.winner_side() < 0 and wc.is_ko(f):
		# Recorded on open, so the super over has already been played out.
		var t := String(f.get("text", ""))
		s += ("  (%s)" % t.replace("Match tied - ", "")) if bool(f.get("played", false)) and t.contains("super over") \
			else "  (tied: super over next)"
	return s


## Records this match in the World Cup (real scorecards, so NRR uses the real
## runs and overs) and saves. Runs once, when the screen opens.
var _wc_recorded := false
func _record_world_cup() -> void:
	if _wc_recorded:
		return
	_wc_recorded = true
	var wc = Game.world_cup
	if wc == null or not wc.active():
		wc = preload("res://scripts/core/world_cup.gd").new()
		if not wc.load_save():
			wc = null
	if wc != null and Game.innings.size() >= 2:
		wc.record(Game.wc_fixture, Game.innings[0], Game.innings[1], true, Game.rng)
		wc.save()
	Game.world_cup = wc


## Returns to the tournament hub (the result is already recorded).
var _wc_done := false
func _continue_world_cup() -> void:
	if _wc_done:
		return
	_wc_done = true
	_record_world_cup()
	var wc = Game.world_cup
	Game.clear_world_cup_match()
	Game.goto("world_cup" if wc != null else "main_menu")


## Builds a plausible finished match so the screen can be previewed on its own.
func _fake_match() -> void:
	if Game.teams.is_empty() or Game.innings.is_empty():
		Game.start_match()
	var r := RandomNumberGenerator.new()
	r.seed = 42
	_sim(Game.innings[0], r)
	Game.begin_second_innings()
	_sim(Game.innings[1], r)
	Game.compute_result()


func _sim(inn: Innings, r: RandomNumberGenerator) -> void:
	var bowlers: Array = []
	for i in inn.bowling["players"].size():
		if inn.bowling["players"][i]["style"] != "":
			bowlers.append(i)
	var bi := 0
	inn.set_bowler(bowlers[0])
	var guard := 0
	while not inn.finished and guard < 400:
		guard += 1
		var x := r.randf()
		if x < 0.04:
			inn.record_wide()
			continue
		var res: Dictionary
		if x < 0.11:
			var fielder: String = inn.bowling["players"][r.randi_range(0, 10)]["name"]
			res = inn.record_ball(0, 0, {"how": "c %s b %s" % [fielder.split(" ")[1], inn.bowler_player()["name"].split(" ")[1]]})
		elif x < 0.5:
			res = inn.record_ball(0)
		elif x < 0.85:
			res = inn.record_ball(r.randi_range(1, 2))
		elif x < 0.95:
			res = inn.record_ball(4, 0, {}, 4)
		else:
			res = inn.record_ball(6, 0, {}, 6)
		if res.get("over_done", false) and not inn.finished:
			bi = (bi + 1) % bowlers.size()
			if bowlers[bi] == inn.last_bowler:
				bi = (bi + 1) % bowlers.size()
			inn.set_bowler(bowlers[bi])
