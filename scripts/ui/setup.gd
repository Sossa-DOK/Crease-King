extends Control
## Match setup: pick teams (with colours and squads), overs and difficulty,
## then the coin toss (animated) and the bat/bowl choice. Also used for
## CPU v CPU (Game.human_side == -1), where the toss is automatic.

const UI = preload("res://scripts/ui/ui_kit.gd")
const Teams = preload("res://scripts/core/teams.gd")
const Backdrop = preload("res://scripts/ui/backdrop.gd")

const OVERS := [2, 5, 10, 20]
const DIFFS := ["Easy", "Normal", "Hard"]
const DIFF_HELP := ["Slower deliveries, forgiving shots, and CPU batters who make mistakes.",
	"A fair contest.", "Quicker deliveries, little shot assistance and sharp CPU batters."]

var rows: Array = []
var values := {"you": 0, "opp": 1, "overs": 1, "diff": 1}
var phase := "setup"     # setup -> toss -> choose
var left: VBoxContainer
var left_panel: PanelContainer
var cards: HBoxContainer
var title_lbl: Label
var hint_lbl: Label
var bg: Control
var _kits: Array = []

# Coin animation state
var coin: Control
var coin_t := -1.0
var coin_result := 0
var coin_done_cb: Callable
const COIN_TIME := 1.6


func _ready() -> void:
	theme = UI.menu_theme()
	if not Game.is_world_cup_match():
		Game.clear_world_cup_match()
	values["you"] = Game.home_team
	values["opp"] = Game.away_team if Game.away_team != Game.home_team else (Game.home_team + 1) % Teams.count()
	values["overs"] = maxi(0, OVERS.find(Game.overs))
	values["diff"] = clampi(Game.difficulty, 0, 2)
	bg = Backdrop.new()
	bg.mood = 1
	bg.dim = 0.35
	UI.full_rect(bg)
	add_child(bg)
	title_lbl = UI.title("MATCH SETUP" if Game.human_side >= 0 else "CPU v CPU", 18)
	title_lbl.anchor_right = 1.0
	title_lbl.offset_top = 6
	add_child(title_lbl)
	left_panel = UI.panel()
	left_panel.custom_minimum_size = Vector2(214, 0)
	add_child(left_panel)
	left = VBoxContainer.new()
	left.add_theme_constant_override("separation", 4)
	left_panel.add_child(left)
	cards = HBoxContainer.new()
	cards.add_theme_constant_override("separation", 6)
	add_child(cards)
	hint_lbl = UI.label("", 9, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	hint_lbl.anchor_top = 1.0
	hint_lbl.anchor_bottom = 1.0
	hint_lbl.anchor_right = 1.0
	hint_lbl.offset_top = -14
	add_child(hint_lbl)
	resized.connect(_fit_cards)
	_fit_cards()
	if Game.is_world_cup_match():
		# World Cup fixture: teams come from the tournament; straight to the toss.
		title_lbl.text = "WORLD CUP MATCH"
		if Game.world_cup != null:
			var fx: Dictionary = Game.world_cup.fixture(Game.wc_fixture)
			if not fx.is_empty():
				title_lbl.text = "WORLD CUP  -  " + String(Game.world_cup.fixture_label(fx)).to_upper()
		values["you"] = 0
		values["opp"] = 1
		_refresh_cards()
		_to_toss()
	elif Game.has_meta("rematch") and Game.get_meta("rematch"):
		Game.set_meta("rematch", false)
		_apply()
		_refresh_cards()
		_to_toss()
	else:
		_build_setup()


# ------------------------------------------------------------------ setup

func _build_setup() -> void:
	if Game.is_world_cup_match():
		Game.goto("world_cup")   # Back from a World Cup toss returns to the hub
		return
	phase = "setup"
	coin_t = -1.0
	_clear_left()
	rows.clear()
	var you_label := "Your team" if Game.human_side >= 0 else "Home"
	var opp_label := "Opponent" if Game.human_side >= 0 else "Away"
	left.add_child(UI.label("CHOOSE YOUR MATCH", 10, UI.CYAN, HORIZONTAL_ALIGNMENT_CENTER))
	_row("you", you_label)
	_row("opp", opp_label)
	_row("overs", "Overs")
	_row("diff", "Difficulty")
	var info := UI.para("", 200, 8, UI.DIM)
	info.name = "Info"
	left.add_child(info)
	var go := UI.button("Go to the toss  >" if Game.human_side >= 0 else "Toss & start  >", _to_toss)
	left.add_child(go)
	var back := UI.button("Back", func(): Game.goto("main_menu"))
	left.add_child(back)
	_refresh()
	UI.defer_focus(rows[0])
	hint_lbl.text = UI.nav_hint("[%s] Change" % ("D-pad" if Controls.using_gamepad else "Left/Right"))


func _clear_left() -> void:
	for c in left.get_children():
		left.remove_child(c)
		c.queue_free()


func _row(key: String, text: String) -> void:
	var b := UI.value_button(text)
	b.set_meta("key", key)
	b.set_meta("text", text)
	b.pressed.connect(func(): _change(key, UI.tap_dir(b)))
	b.focus_entered.connect(func():
		Sfx.play("blip", -10.0)
		_update_info(key))
	left.add_child(b)
	rows.append(b)


func _update_info(key: String) -> void:
	var info := left.get_node_or_null("Info")
	if info == null:
		return
	match key:
		"you", "opp":
			info.text = "Squads are shown on the right. BAT and BWL are skill ratings out of 100."
		"overs":
			info.text = "Each side bowls %d overs. Bowlers may bowl at most %d each." % [OVERS[values["overs"]],
				maxi(1, int(ceil(OVERS[values["overs"]] / 5.0)))]
		"diff":
			info.text = DIFF_HELP[values["diff"]]


func _refresh() -> void:
	for b in rows:
		var key: String = b.get_meta("key")
		var v := ""
		match key:
			"you", "opp":
				v = Teams.TEAMS[values[key]]["name"]
			"overs":
				v = "%d overs" % OVERS[values["overs"]]
			"diff":
				v = DIFFS[values["diff"]]
		UI.set_value(b, v)
	var f := get_viewport().gui_get_focus_owner()
	if f in rows:
		_update_info(f.get_meta("key"))
	_refresh_cards()


func _refresh_cards() -> void:
	for c in cards.get_children():
		cards.remove_child(c)
		c.queue_free()
	_kits.clear()
	var tags := ["YOU", "CPU"] if Game.human_side >= 0 else ["HOME", "AWAY"]
	cards.add_child(_team_card(values["you"], tags[0]))
	cards.add_child(_team_card(values["opp"], tags[1]))


func _team_card(idx: int, tag: String) -> Control:
	var t: Dictionary = _team_dict(idx)
	var col: Color = t["color"]
	var trim: Color = t["trim"]
	var p := UI.panel(Color(0.03, 0.05, 0.12, 0.94), trim)
	p.custom_minimum_size = Vector2(197, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	# Header strip in team colours.
	var head := PanelContainer.new()
	var hs := UI.style(col if col.get_luminance() < 0.5 else col.darkened(0.35), trim, 1)
	hs.set_content_margin_all(2)
	head.add_theme_stylebox_override("panel", hs)
	v.add_child(head)
	var hh := HBoxContainer.new()
	head.add_child(hh)
	hh.add_child(UI.swatch(trim, col.darkened(0.4), 8, 12))
	var nm := UI.label(" %s" % t["name"].to_upper(), 11, Color.WHITE)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(nm)
	hh.add_child(UI.label(tag + " ", 9, trim if trim.get_luminance() > 0.4 else Color.WHITE))
	# Kit preview: a little cricketer in the team's colours, next to the ratings.
	var kit := Control.new()
	kit.custom_minimum_size = Vector2(16, 28)
	kit.draw.connect(func(): UI.draw_player(kit, Vector2(1, 1), col, trim, roundf(sin(Time.get_ticks_msec() / 300.0))))
	kit.set_meta("anim", true)
	_kits.append(kit)
	# Team ratings
	var bat_sum := 0
	var bowl_list: Array = []
	for pl in t["players"]:
		bat_sum += int(pl["bat"])
		if pl["style"] != "":
			bowl_list.append(int(pl["bowl"]))
	bowl_list.sort()
	bowl_list.reverse()
	var bowl_sum := 0
	for i in mini(5, bowl_list.size()):
		bowl_sum += bowl_list[i]
	var bat_avg := bat_sum / maxi(1, t["players"].size())
	var bowl_avg := bowl_sum / maxi(1, mini(5, bowl_list.size()))
	var rh := HBoxContainer.new()
	rh.add_theme_constant_override("separation", 6)
	v.add_child(rh)
	rh.add_child(kit)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", -3)
	rh.add_child(rv)
	rv.add_child(UI.label("Batting  %d" % bat_avg, 8, UI.ACCENT))
	rv.add_child(UI.label("Bowling  %d" % bowl_avg, 8, UI.ACCENT))
	var quicks := 0
	var spinners := 0
	for pl in t["players"]:
		if pl["style"] == "pace" or pl["style"] == "medium":
			quicks += 1
		elif pl["style"] != "":
			spinners += 1
	rv.add_child(UI.label("Seamers %d   Spinners %d" % [quicks, spinners], 8, UI.DIM))
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 5)
	g.add_theme_constant_override("v_separation", -2)
	v.add_child(g)
	for h in ["PLAYER", "BAT", "BWL", "STYLE"]:
		g.add_child(UI.label(h, 8, UI.CYAN))
	var n := 0
	for pl in t["players"]:
		n += 1
		var name_s := "%2d %s" % [n, Teams.short_name(pl["name"])]
		if pl.get("keeper", false):
			name_s += " (wk)"
		if pl.get("left", false):
			name_s += " (lh)"
		g.add_child(UI.label(name_s, 8, UI.TEXT))
		var bat: int = pl["bat"]
		var bowl: int = pl["bowl"]
		g.add_child(UI.label(str(bat), 8, UI.GOOD if bat >= 75 else UI.TEXT))
		g.add_child(UI.label(str(bowl) if pl["style"] != "" else "-", 8, UI.GOOD if bowl >= 75 and pl["style"] != "" else UI.DIM))
		g.add_child(UI.label(UI.style_name(pl["style"], pl.get("left_arm", false)) if pl["style"] != "" else "", 8, UI.DIM))
	return p


func _change(key: String, dir: int) -> void:
	match key:
		"you", "opp":
			var other := "opp" if key == "you" else "you"
			var n := Teams.count()
			var v: int = (values[key] + dir + n) % n
			if v == values[other]:
				v = (v + dir + n) % n
			values[key] = v
		"overs":
			values["overs"] = (values["overs"] + dir + OVERS.size()) % OVERS.size()
		"diff":
			values["diff"] = (values["diff"] + dir + 3) % 3
	Sfx.play("blip")
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Sfx.play("blip")
		if phase == "setup":
			Game.goto("main_menu")
		elif coin_t < 0.0 or coin_t >= COIN_TIME:
			_build_setup()
		return
	var f := get_viewport().gui_get_focus_owner()
	if f == null and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
		UI.focus_first(left)
		get_viewport().set_input_as_handled()
		return
	if phase != "setup":
		return
	if f in rows:
		var key: String = f.get_meta("key")
		if event.is_action_pressed("ui_left"):
			_change(key, -1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_right"):
			_change(key, 1)
			get_viewport().set_input_as_handled()


## Team dict for a card: World Cup sides come from Game.custom_teams (idx = side).
func _team_dict(idx: int) -> Dictionary:
	if Game.is_world_cup_match():
		return Game.custom_teams[clampi(idx, 0, 1)]
	return Teams.get_team(idx)


func _apply() -> void:
	if Game.is_world_cup_match():
		return   # overs/difficulty/teams were set by the World Cup hub
	Game.home_team = values["you"]
	Game.away_team = values["opp"]
	Game.overs = OVERS[values["overs"]]
	Game.difficulty = values["diff"]


# ------------------------------------------------------------------ toss

func _team_name(side: int) -> String:
	if Game.is_world_cup_match():
		return Game.custom_teams[side]["name"]
	return Teams.TEAMS[[Game.home_team, Game.away_team][side]]["name"]


func _toss_header(sub: String) -> void:
	_clear_left()
	left.add_child(UI.title("THE TOSS", 14))
	left.add_child(UI.label(sub, 9, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	coin = Control.new()
	coin.custom_minimum_size = Vector2(200, 92)
	coin.draw.connect(_draw_coin)
	left.add_child(coin)


func _to_toss() -> void:
	_apply()
	Sfx.play("select")
	phase = "toss"
	hint_lbl.text = UI.nav_hint()
	if Game.human_side < 0:
		_toss_header("%s call..." % _team_name(1))
		var call := Game.rng.randi_range(0, 1)
		left.add_child(UI.label("\"%s!\"" % ("Heads" if call == 0 else "Tails"), 11, UI.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
		_flip(func(res: int):
			var winner := 1 if res == call else 0
			var bats := Game.rng.randf() < 0.55
			var first := winner if bats else 1 - winner
			var txt := "%s won the toss and chose to %s" % [_team_name(winner), "bat" if bats else "bowl"]
			_result_line("It's %s!" % ("heads" if res == 0 else "tails"), txt, UI.ACCENT)
			var go := UI.button("Start match  >", func(): _start(first, txt))
			left.add_child(go)
			left.add_child(UI.button("Back", _build_setup))
			UI.defer_focus(go))
		return
	_toss_header("You call it in the air!")
	left.add_child(UI.label("Heads: the crown    Tails: crossed bats", 8, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 8)
	left.add_child(h)
	var hb := UI.button("Heads", func(): _call(0))
	var tb := UI.button("Tails", func(): _call(1))
	h.add_child(hb)
	h.add_child(tb)
	left.add_child(UI.button("Back", _build_setup))
	UI.defer_focus(hb)


func _call(c: int) -> void:
	_toss_header("You called %s..." % ("heads" if c == 0 else "tails"))
	_flip(func(res: int):
		var you_name := _team_name(0)
		var opp_name := _team_name(1)
		var face := "It's %s!" % ("heads" if res == 0 else "tails")
		if res == c:
			phase = "choose"
			_result_line(face, "You won the toss! What will you do?", UI.GOOD)
			var bat := UI.button("Bat first", func(): _start(0, "%s won the toss and chose to bat" % you_name))
			var bowl := UI.button("Bowl first", func(): _start(1, "%s won the toss and chose to bowl" % you_name))
			left.add_child(bat)
			left.add_child(bowl)
			UI.defer_focus(bat)
		else:
			phase = "choose"
			var cpu_bats := Game.rng.randf() < 0.5
			var txt := "%s won the toss and chose to %s" % [opp_name, "bat" if cpu_bats else "bowl"]
			_result_line(face, txt, UI.BAD)
			var go := UI.button("Walk out to %s  >" % ("bowl" if cpu_bats else "bat"), func(): _start(1 if cpu_bats else 0, txt))
			left.add_child(go)
			UI.defer_focus(go)
		left.add_child(UI.button("Back", _build_setup)))


func _result_line(face: String, txt: String, col: Color) -> void:
	left.add_child(UI.label(face, 12, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	left.add_child(UI.para(txt, 200, 9, col))


func _flip(done: Callable) -> void:
	coin_result = Game.rng.randi_range(0, 1)
	coin_done_cb = done
	coin_t = 0.0
	Sfx.play("blip", -4.0, 1.5)
	# Park focus on the coin area so stray presses do nothing during the flip.
	get_viewport().gui_release_focus()


## On a wide phone the squad lists grow into the spare width, where their small print needs it most.
func _fit_cards() -> void:
	var wide := get_viewport_rect().size.x
	var k := clampf((wide - 246.0) / 402.0, 1.0, 1.3) if UI.touch() else 1.0
	var x := 320.0 - (222.0 + 402.0 * k) * 0.5      # both panels together, centred
	cards.scale = Vector2(k, k)
	UI.place(left_panel, x if k > 1.0 else 8.0, 34)
	UI.place(cards, x + 222.0 if k > 1.0 else 230.0, 34)


func _process(delta: float) -> void:
	for k in _kits:
		if is_instance_valid(k):
			k.queue_redraw()
	if coin_t < 0.0:
		return
	if coin_t < COIN_TIME:
		coin_t += delta
		if coin_t >= COIN_TIME:
			coin_t = COIN_TIME
			Sfx.play("select")
			if coin_done_cb.is_valid():
				coin_done_cb.call(coin_result)
	if is_instance_valid(coin):
		coin.queue_redraw()


func _draw_coin() -> void:
	var s := coin.size
	var u := clampf(coin_t / COIN_TIME, 0.0, 1.0) if coin_t >= 0.0 else 0.0
	# Height: a throw up and back down; spin slows to land on the result face.
	var hgt := sin(u * PI) * 50.0
	var c := Vector2(s.x * 0.5, s.y - 26 - hgt)
	var spins := 6.0
	var ang := (1.0 - pow(1.0 - u, 2.0)) * spins * PI + (PI if coin_result == 1 else 0.0)
	if coin_t < 0.0:
		ang = 0.0
	var sx := absf(cos(ang))
	var heads := cos(ang) >= 0.0
	# Shadow on the grass
	coin.draw_rect(Rect2(s.x * 0.5 - 14 + hgt * 0.1, s.y - 8, 28 - hgt * 0.2, 3), Color(0, 0, 0, 0.35))
	var r := 18.0
	var face := Color(1.0, 0.82, 0.25) if heads else Color(0.78, 0.8, 0.86)
	var rim := face.darkened(0.35)
	var pts := PackedVector2Array()
	var pts2 := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * r * maxf(sx, 0.08), sin(a) * r))
		pts2.append(c + Vector2(cos(a) * (r - 3) * maxf(sx, 0.05), sin(a) * (r - 3)))
	coin.draw_colored_polygon(pts, rim)
	coin.draw_colored_polygon(pts2, face)
	if sx > 0.3:
		var ink := rim.darkened(0.35)
		if heads:
			# A little crown.
			var cw := 11.0 * sx
			var crown := PackedVector2Array([c + Vector2(-cw, 6), c + Vector2(-cw, -4), c + Vector2(-cw * 0.5, 1),
				c + Vector2(0, -7), c + Vector2(cw * 0.5, 1), c + Vector2(cw, -4), c + Vector2(cw, 6)])
			coin.draw_colored_polygon(crown, ink)
		else:
			# Crossed bats and a ball.
			coin.draw_line(c + Vector2(-8 * sx, 8), c + Vector2(8 * sx, -8), ink, 3.0)
			coin.draw_line(c + Vector2(8 * sx, 8), c + Vector2(-8 * sx, -8), ink, 3.0)
			coin.draw_circle(c + Vector2(0, 9), 2.5, Color(0.7, 0.1, 0.1))
	# (No "HEADS"/"TAILS" caption on the landed coin: the result line under it says "It's heads!".)


func _start(first: int, txt: String) -> void:
	Sfx.play("select")
	Game.batting_first = first
	Game.toss_text = txt
	Game.start_match()
	Game.goto("match")
