extends CanvasLayer
## In-match heads-up display: score box, batters/bowler, this over, animated
## banners, control prompt bar, bowling meter, timing feedback, shot compass,
## field radar, and the scorecard / choice / innings-break overlays.

const UI = preload("res://scripts/ui/ui_kit.gd")
const Shot = preload("res://scripts/core/shot_model.gd")
const Scorecard = preload("res://scripts/ui/scorecard.gd")
const Teams = preload("res://scripts/core/teams.gd")
const HowTo = preload("res://scripts/ui/howto_panel.gd")
const TouchPad = preload("res://scripts/match/touch_pad.gd")

var root: Control
var score_lbl: Label
var sub_lbl: Label
var chase_lbl: Label
var stage_lbl: Label          # "WORLD CUP - GROUP A" tag (World Cup fixtures only)
var score_panel: Control
var batters_panel: Control
var info_box: Control
var prompt_panel: Control
var flag_lbl: Label
var team_chip: ColorRect
var bat1_lbl: Label
var bat2_lbl: Label
var bowl_lbl: Label
var pship_lbl: Label
var over_draw: Control
var _over_balls: Array = []
# Banner
var banner_root: Control
var banner_band: ColorRect
var banner_lbl: Label
var banner_sub: Label
var banner_t := 0.0
var banner_total := 1.0
var banner_shake := false
# Prompts / info
var prompt_lbl: RichTextLabel
var info_lbl: Label
var info2_lbl: Label
# Meter
var meter: Control
var _meter_v := 0.0
var _meter_locked := -1.0
# Timing
var timing_root: Control
var timing_lbl: Label
var timing_t := 0.0
var _timing_delta := 0.0
var _timing_col := Color.WHITE
var _timing_window := 0.12
var _timing_shot := ""
var _timing_why := ""
# Compass
var radar_aim := NAN           # direction the player is aiming (match degrees), NAN = none
var compass: Control
var _striker_left := false      # left-hander on strike: OFF and LEG swap sides on the dial
var compass_override := -1      # -1 auto, 0 hidden, 1 shown (see set_compass_visible)
# Radar
var radar: Control
var overlay: Control       # scorecard / choice / innings break
var overlay_kind := ""
var choice_buttons: Array = []
var choice_cb: Callable
var _sc_innings: Array = []
var _sc_page := 0
var _break_opened_ms := 0
var _choice_age := 0.0          # seconds since show_choice (game time, so fixed-fps tests agree)
const CHOICE_GRACE := 0.25      # a J/A mashed as the over ends can't pick an option this early
# First-match tips: a small box under the score box, each shown a few times ever (Game.settings).
var tip_panel: Control
var tip_lbl: RichTextLabel
var tip_key := ""
var _tip_req := ""              # last key asked for (set_prompts runs every frame)
var _tip_t := 0.0
const TIP_SHOWS := 2            # how many times each tip appears before it's considered learned

var _radar_fielders: Array = []
var _radar_ball := Vector3.ZERO
var _radar_trail: Array = []
var _radar_batters: Array = []
var _radar_active := false
var _team_cols := [Color.WHITE, Color.WHITE]
var _t := 0.0
var touch_pad: Control          # on-screen match controls; match.gd sets its `game`
var _desk := {}                 # where each box sits without touch, to go back to (see _relayout)

const BANNER_Y := 66.0
const TIMING_Y := 6.0
var _banner_top := false     # minor banner shown in the top strip between the score boxes
const TOP_BAND_HALF := 0.215  # half-width (anchor units) of that strip: clear of both boxes


func _init() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	root = Control.new()
	UI.full_rect(root)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.menu_theme()
	add_child(root)
	_build_score_box()
	_build_batters_box()
	_build_banner()
	_build_timing()
	_build_bottom()
	_build_tip()
	Controls.device_changed.connect(func(_pad: bool):
		if tip_key != "":
			tip_lbl.text = "[color=#7fe0ff]TIP[/color]  " + tip_text(tip_key)
		_relayout())
	touch_pad = TouchPad.new()
	touch_pad.hud = self
	root.add_child(touch_pad)
	overlay = Control.new()
	UI.full_rect(overlay)
	overlay.visible = false
	root.add_child(overlay)
	_relayout()


# ---------------------------------------------------------------- touch layout

## With touch, the thumbs need both bottom corners: the radar goes up under the batters' box, and the bowling
## info into the left column. The boxes at the top grow on a wide phone, where there's room.
func _relayout() -> void:
	var boxes := [score_panel, batters_panel, radar, info_box, deliveries_box, tip_panel, meter]
	if _desk.is_empty():
		for c in boxes:
			_desk[c] = [c.anchor_left, c.anchor_top, c.anchor_right, c.anchor_bottom,
				c.offset_left, c.offset_top, c.offset_right, c.offset_bottom, c.grow_vertical]
	if Controls.using_touch:
		for c in [info_box, deliveries_box]:
			c.set_anchors_preset(Control.PRESET_TOP_LEFT)
			c.grow_vertical = Control.GROW_DIRECTION_END
		radar.anchor_top = 0.0
		radar.anchor_bottom = 0.0
		_touch_flow()
		return
	for c in boxes:
		var d: Array = _desk[c]
		c.scale = Vector2.ONE
		c.grow_vertical = d[8]
		for i in 4:
			c.set_anchor(i, d[i], false, false)
		for i in 4:
			c.set_offset(i, d[i + 4])


## Stacks the left column and places the radar. Every frame, because the boxes' heights follow their text.
func _touch_flow() -> void:
	var wide := root.size.x
	var k := clampf(wide / 650.0, 1.0, 1.2)
	score_panel.scale = Vector2(k, k)
	batters_panel.pivot_offset = Vector2(batters_panel.size.x, 0)
	batters_panel.scale = Vector2(k, k)
	radar.offset_top = batters_panel.position.y + batters_panel.size.y * k + 6.0
	radar.offset_bottom = radar.offset_top + 72.0
	meter.pivot_offset = Vector2(0, meter.size.y)
	meter.scale = Vector2(1.4, 1.4)
	var y := score_panel.position.y + score_panel.size.y * k + 4.0
	if info_box.visible:
		info_box.position = Vector2(4, y)
		info_box.reset_size()
		y += info_box.size.y + 3.0
	if deliveries_box.visible:
		deliveries_box.position = Vector2(4, y)
	# The bowler's list fills the column, so that tip goes along the bottom between the thumbs.
	var low := tip_key == "bowl"
	var x := wide * 0.5 - 100.0 if low else 4.0
	tip_panel.position = Vector2(x, root.size.y - tip_panel.size.y - 4.0 if low else y)
	tip_panel.size = Vector2(200, 0)


func _build_score_box() -> void:
	var sp := UI.panel(Color(0.03, 0.05, 0.13, 0.9), UI.EDGE)
	sp.position = Vector2(4, 4)
	sp.custom_minimum_size = Vector2(168, 0)
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sp)
	score_panel = sp
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", -2)
	sp.add_child(sv)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	sv.add_child(row)
	team_chip = ColorRect.new()
	team_chip.custom_minimum_size = Vector2(5, 16)
	row.add_child(team_chip)
	score_lbl = UI.label("", 15, UI.TEXT)
	score_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(score_lbl)
	flag_lbl = UI.label("", 8, Color(1, 0.6, 0.2))
	row.add_child(flag_lbl)
	sub_lbl = UI.label("", 9, UI.DIM)
	sv.add_child(sub_lbl)
	chase_lbl = UI.label("", 9, UI.ACCENT)
	sv.add_child(chase_lbl)
	stage_lbl = UI.label(_stage_text(), 7, UI.CYAN)
	stage_lbl.clip_text = true
	stage_lbl.custom_minimum_size = Vector2(160, 0)
	stage_lbl.visible = stage_lbl.text != ""
	sv.add_child(stage_lbl)


## World Cup stage tag for the score box ("" outside a World Cup fixture).
func _stage_text() -> String:
	if not Game.is_world_cup_match() or Game.world_cup == null:
		return ""
	var f: Dictionary = Game.world_cup.fixture(Game.wc_fixture)
	if f.is_empty():
		return "WORLD CUP"
	return "WORLD CUP - " + String(Game.world_cup.fixture_label(f)).to_upper()


func _build_batters_box() -> void:
	var bp := UI.panel(Color(0.03, 0.05, 0.13, 0.9), UI.EDGE)
	bp.anchor_left = 1.0
	bp.anchor_right = 1.0
	bp.offset_left = -178
	bp.offset_right = -4
	bp.offset_top = 4
	bp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bp)
	batters_panel = bp
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", -2)
	bp.add_child(bv)
	bat1_lbl = UI.label("", 10, UI.TEXT)
	bat2_lbl = UI.label("", 9, UI.DIM)
	bowl_lbl = UI.label("", 9, UI.CYAN)
	bat1_lbl.clip_text = true
	bat2_lbl.clip_text = true
	bowl_lbl.clip_text = true
	bv.add_child(bat1_lbl)
	bv.add_child(bat2_lbl)
	bv.add_child(bowl_lbl)
	pship_lbl = UI.label("", 8, UI.DIM)
	pship_lbl.clip_text = true
	bv.add_child(pship_lbl)
	over_draw = Control.new()
	over_draw.custom_minimum_size = Vector2(160, 13)
	over_draw.draw.connect(_draw_over)
	bv.add_child(over_draw)


func _build_banner() -> void:
	banner_root = Control.new()
	banner_root.anchor_right = 1.0
	banner_root.offset_top = BANNER_Y
	banner_root.offset_bottom = BANNER_Y + 54
	banner_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(banner_root)
	banner_band = ColorRect.new()
	banner_band.anchor_right = 1.0
	banner_band.anchor_bottom = 1.0
	banner_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_root.add_child(banner_band)
	banner_lbl = UI.title("", 28, UI.ACCENT)
	banner_lbl.anchor_right = 1.0
	banner_lbl.offset_top = 1
	banner_lbl.offset_bottom = 40
	banner_lbl.pivot_offset = Vector2(320, 18)
	banner_root.add_child(banner_lbl)
	banner_sub = UI.label("", 10, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	banner_sub.anchor_right = 1.0
	banner_sub.offset_top = 39
	banner_root.add_child(banner_sub)
	banner_root.visible = false


func _build_timing() -> void:
	timing_root = Control.new()
	timing_root.anchor_left = 0.5
	timing_root.anchor_right = 0.5
	# Top strip between the score box and the batters box (shared with the minor banners, which
	# hide it): with the long-lens delivery camera the middle of the screen is the batter, the
	# pitch and the ball's path, and a shot can leave the bat in any direction.
	timing_root.offset_left = -80
	timing_root.offset_right = 80
	timing_root.offset_top = TIMING_Y
	timing_root.offset_bottom = TIMING_Y + 46
	timing_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	timing_root.draw.connect(_draw_timing)
	root.add_child(timing_root)
	timing_lbl = UI.label("", 12, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	timing_lbl.anchor_right = 1.0
	timing_lbl.add_theme_constant_override("outline_size", 3)
	timing_root.add_child(timing_lbl)
	timing_root.visible = false


var deliveries_box: PanelContainer   # the bowler's choice of deliveries (human bowling, before the run-up)
var _deliveries_list: VBoxContainer
var _deliveries_key := []


## Bottom-left, just above the delivery info. It's gone before the meter comes up in the same place.
func _build_deliveries() -> void:
	deliveries_box = PanelContainer.new()
	var st := UI.style(Color(0.02, 0.04, 0.1, 0.82), UI.EDGE.darkened(0.3), 1)
	st.content_margin_left = 4
	st.content_margin_right = 6
	st.content_margin_top = 1
	st.content_margin_bottom = 2
	deliveries_box.add_theme_stylebox_override("panel", st)
	deliveries_box.anchor_top = 1.0
	deliveries_box.anchor_bottom = 1.0
	deliveries_box.offset_left = 4
	deliveries_box.offset_top = -56
	deliveries_box.offset_bottom = -53
	deliveries_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	deliveries_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(deliveries_box)
	_deliveries_list = VBoxContainer.new()
	_deliveries_list.add_theme_constant_override("separation", -3)
	_deliveries_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	deliveries_box.add_child(_deliveries_list)
	deliveries_box.visible = false


## title: the bowler's style. side: "Over the wicket" / "Round the wicket".
func show_deliveries(title: String, names: Array, sel: int, side: String) -> void:
	deliveries_box.visible = score_panel.visible
	var key := [title, names, sel, side, Controls.using_gamepad, Controls.using_touch]
	if key == _deliveries_key:
		return
	_deliveries_key = key
	for c in _deliveries_list.get_children():
		_deliveries_list.remove_child(c)
		c.queue_free()
	# Touch has its own buttons for these, so there's nothing to name here.
	var keys := "" if Controls.using_touch else "   " + Controls.prompt("options", "")
	_deliveries_list.add_child(UI.label(title.to_upper() + keys, 8, UI.CYAN))
	for i in names.size():
		_deliveries_list.add_child(UI.label(("> " if i == sel else "   ") + String(names[i]), 9, UI.ACCENT if i == sel else UI.TEXT))
	if not Controls.using_touch:
		_deliveries_list.add_child(UI.label(Controls.prompt("run", side), 8, UI.CYAN))
	deliveries_box.reset_size()


func hide_deliveries() -> void:
	deliveries_box.visible = false


func _build_bottom() -> void:
	# Delivery info (bottom-left), on the same dark backing as the tip box so it reads on grass.
	var ib := PanelContainer.new()
	var ist := UI.style(Color(0.02, 0.04, 0.1, 0.82), UI.EDGE.darkened(0.3), 1)
	ist.content_margin_left = 4
	ist.content_margin_right = 4
	ist.content_margin_top = 1
	ist.content_margin_bottom = 1
	ib.add_theme_stylebox_override("panel", ist)
	ib.anchor_top = 1.0
	ib.anchor_bottom = 1.0
	ib.offset_left = 4
	ib.offset_top = -50
	ib.offset_bottom = -19
	ib.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ib.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(ib)
	info_box = ib
	ib.visible = false
	var ip := VBoxContainer.new()
	ip.add_theme_constant_override("separation", -2)
	ip.alignment = BoxContainer.ALIGNMENT_CENTER
	ip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ib.add_child(ip)
	info_lbl = UI.label("", 10, UI.TEXT)
	info2_lbl = UI.label("", 9, UI.ACCENT)
	ip.add_child(info_lbl)
	ip.add_child(info2_lbl)
	_build_deliveries()
	# Prompt bar
	var pp := PanelContainer.new()
	var ps := UI.style(Color(0, 0, 0, 0.7), Color(0, 0, 0, 0), 0)
	ps.border_width_top = 1
	ps.border_color = UI.EDGE.darkened(0.3)
	ps.set_content_margin_all(1)
	pp.add_theme_stylebox_override("panel", ps)
	pp.anchor_right = 1.0
	pp.anchor_top = 1.0
	pp.anchor_bottom = 1.0
	pp.offset_top = -16
	pp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pp)
	prompt_panel = pp
	prompt_lbl = RichTextLabel.new()
	prompt_lbl.bbcode_enabled = true
	prompt_lbl.fit_content = true
	prompt_lbl.scroll_active = false
	prompt_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	prompt_lbl.add_theme_font_size_override("normal_font_size", 9)
	prompt_lbl.add_theme_color_override("default_color", UI.TEXT)
	prompt_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pp.add_child(prompt_lbl)
	# Bowling meter
	meter = Control.new()
	# Bottom-left, above the delivery info (the compass isn't shown while bowling). The bowler runs
	# in from the bottom middle of the delivery view, so the meter stays out of the run-up.
	meter.anchor_top = 1.0
	meter.anchor_bottom = 1.0
	meter.offset_left = 8
	meter.offset_right = 178
	meter.offset_top = -86
	meter.offset_bottom = -56
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.draw.connect(_draw_meter)
	root.add_child(meter)
	meter.visible = false
	# Shot compass (bottom-left, above the info text)
	compass = Control.new()
	compass.anchor_top = 1.0
	compass.anchor_bottom = 1.0
	compass.offset_left = 6
	compass.offset_right = 66
	compass.offset_top = -119
	compass.offset_bottom = -55
	compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	compass.draw.connect(_draw_compass)
	root.add_child(compass)
	compass.visible = false
	# Radar (bottom-right)
	radar = Control.new()
	radar.anchor_left = 1.0
	radar.anchor_right = 1.0
	radar.anchor_top = 1.0
	radar.anchor_bottom = 1.0
	radar.offset_left = -76
	radar.offset_right = -4
	radar.offset_top = -92
	radar.offset_bottom = -20
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	radar.draw.connect(_draw_radar)
	root.add_child(radar)


func _build_tip() -> void:
	var tp := PanelContainer.new()
	var st := UI.style(Color(0.02, 0.04, 0.1, 0.88), UI.ACCENT.darkened(0.2), 1)
	st.set_content_margin_all(3)
	tp.add_theme_stylebox_override("panel", st)
	# Left column under the score box: clear of the pitch, the batter and the bowler's run-up
	# whatever the camera framing (the action is always in the middle of the screen).
	tp.offset_left = 4
	tp.offset_right = 172
	tp.offset_top = 66
	tp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tp)
	tip_panel = tp
	tip_lbl = RichTextLabel.new()
	tip_lbl.bbcode_enabled = true
	tip_lbl.fit_content = true
	tip_lbl.scroll_active = false
	tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_lbl.add_theme_font_size_override("normal_font_size", 9)
	tip_lbl.add_theme_color_override("default_color", UI.TEXT)
	tip_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tp.add_child(tip_lbl)
	tp.visible = false


# ---------------------------------------------------------------- first-match tips

static func _tk(action: String) -> String:
	return "[color=#ffd84a]%s[/color]" % Controls.name_of(action).replace("[", "[lb]")


## The tip text for a key ("" = no tip). Worded to match the real mechanics in match.gd.
func tip_text(key: String) -> String:
	if Controls.using_touch:
		return _touch_tip(key)
	match key:
		"bowl":
			return "Move the yellow target with %s. %s picks the delivery: the orange line shows where it goes. %s goes round the wicket, %s sets the field, %s runs in." \
				% [_tk("aim"), _tk("options"), _tk("run"), _tk("action_alt"), _tk("action_main")]
		"meter":
			return "Press %s again to stop the meter before the bowler lets go. The white line in the green is perfect." \
				% _tk("action_main")
		"bat":
			return "Swing just before the ball reaches the bat: %s normal, %s lofted, %s defends. Hold %s to aim." \
				% [_tk("shot_normal"), _tk("shot_loft"), _tk("shot_defend"), _tk("aim")]
		"run":
			return "%s to run (again at the far end for another), %s to stop or send your partner back." \
				% [_tk("run"), _tk("send_back")]
		"field":
			return "When your fielder has the ball: %s throws to the keeper's end, %s to the bowler's end." \
				% [_tk("action_main"), _tk("action_alt")]
	return ""


func _touch_tip(key: String) -> String:
	var on := func(t: String) -> String: return "[color=#ffd84a]%s[/color]" % t
	match key:
		"bowl":
			return "Move the yellow target with your left thumb. %s pick the delivery: the orange line shows where it goes. Then tap %s." \
				% [on.call("<  >"), on.call("BOWL")]
		"meter":
			return "Tap %s before the bowler lets go. The white line in the green is perfect." % on.call("STOP")
		"bat":
			return "Aim with your left thumb. Tap %s, %s or %s just before the ball reaches the bat." \
				% [on.call("NORMAL"), on.call("LOFT"), on.call("DEFEND")]
		"run":
			return "%s to run, and again at the far end for another. %s sends them back." % [on.call("RUN"), on.call("STOP")]
		"field":
			return "Pick where your fielder throws it: the keeper's end or the bowler's end."
	return ""


## Which tip (if any) fits the prompt bar match.gd just set.
func _tip_for_prompts(items: Array) -> String:
	var all := " | ".join(items)
	if all.contains("Line & length"):
		return "bowl"
	if all.contains("Stop the meter"):
		return "meter"
	if all.contains("Normal") and all.contains("Defend"):
		return "bat"
	if all.contains("] Run") and not bool(Game.settings.get("auto_run", false)):
		return "run"
	if all.contains("Throw: keeper"):
		return "field"
	return ""


func _tips_allowed() -> bool:
	return bool(Game.settings.get("show_tips", true)) and not Game.autotest and Game.human_side >= 0


func _tip_seen_count(key: String) -> int:
	var seen = Game.settings.get("seen_tips", {})
	if typeof(seen) != TYPE_DICTIONARY:
		return TIP_SHOWS
	return int((seen as Dictionary).get(key, 0))


func _want_tip(key: String) -> void:
	if key == _tip_req:
		return
	_tip_req = key
	tip_key = ""
	tip_panel.visible = false
	if key == "" or not _tips_allowed() or _tip_seen_count(key) >= TIP_SHOWS:
		return
	var txt := tip_text(key)
	if txt == "":
		return
	tip_key = key
	_tip_t = 0.0
	tip_lbl.text = "[color=#7fe0ff]TIP[/color]  " + txt
	tip_panel.visible = true
	var seen = Game.settings.get("seen_tips", {})
	if typeof(seen) != TYPE_DICTIONARY:
		seen = {}
	var d: Dictionary = (seen as Dictionary).duplicate()
	d[key] = int(d.get(key, 0)) + 1
	Game.settings["seen_tips"] = d
	Game.save_settings()


func _update_tip(delta: float) -> void:
	if tip_key == "":
		return
	if not _tips_allowed():          # Match tips switched off (e.g. from the pause menu): gone at once
		tip_key = ""
		tip_panel.visible = false
		return
	_tip_t += delta
	if not Controls.using_touch:     # (_touch_flow places it)
		tip_panel.offset_top = score_panel.position.y + score_panel.size.y + 4.0
		tip_panel.offset_bottom = tip_panel.offset_top   # height follows the text
	# Gone once the meter is stopped, or while a big banner / overlay needs the space.
	var hide := (tip_key == "meter" and _meter_locked >= 0.0) or overlay_kind != "" \
		or (banner_root.visible and not _banner_top)
	tip_panel.visible = not hide
	if tip_key == "meter" and _meter_locked >= 0.0:
		tip_key = ""


## Turns tips back on and forgets which ones were seen (Settings row).
static func reset_tips() -> void:
	Game.settings["show_tips"] = true
	Game.settings["seen_tips"] = {}


# ---------------------------------------------------------------- live data

func set_teams(teams: Array, batting_side: int) -> void:
	_team_cols = [teams[batting_side]["color"], teams[1 - batting_side]["color"]]
	var col: Color = teams[batting_side]["color"]
	team_chip.color = col.lightened(0.2) if col.get_luminance() < 0.45 else col
	if stage_lbl:
		stage_lbl.text = _stage_text()
		stage_lbl.visible = stage_lbl.text != ""


func update_live(inn, striker: String, non_striker: String, bowler: String) -> void:
	score_lbl.text = "%s %d/%d" % [inn.batting["short"], inn.runs, inn.wickets]
	sub_lbl.text = "Over %s of %d    RR %.2f" % [inn.overs_text(), inn.overs_limit, inn.run_rate()]
	flag_lbl.text = "FREE HIT" if inn.free_hit else ""
	if inn.target > 0:
		var need: int = maxi(0, inn.runs_needed())
		var balls: int = maxi(0, inn.balls_remaining())
		var rrr := float(need) / maxf(1.0, float(balls)) * 6.0
		if need <= 0:
			chase_lbl.text = "Target %d reached!" % inn.target
		elif balls <= 0 or inn.wickets >= 10:
			chase_lbl.text = "Target %d - %d short" % [inn.target, need]
		else:
			chase_lbl.text = "Need %d off %d   RRR %.2f" % [need, balls, rrr]
		var crr: float = inn.run_rate()
		chase_lbl.add_theme_color_override("font_color", UI.GOOD if rrr <= crr + 0.5 else (UI.ACCENT if rrr < crr + 3.0 else UI.BAD))
	else:
		var proj: int = inn.runs + int(round(inn.run_rate() * float(inn.balls_remaining()) / 6.0))
		chase_lbl.text = "Projected %d" % proj if inn.legal_balls >= 6 else ""
		chase_lbl.add_theme_color_override("font_color", UI.DIM)
	var sc: Dictionary = inn.striker_card()
	var nc: Dictionary = inn.non_striker_card()
	_set_bat_line(bat1_lbl, "> ", striker, sc, inn.striker_player().get("left", false))
	_set_bat_line(bat2_lbl, "   ", non_striker, nc, inn.non_striker_player().get("left", false))
	if inn.bowler >= 0:
		var b: Dictionary = inn.bowl_cards[inn.bowler]
		bowl_lbl.text = "%s  %s-%d-%d-%d" % [bowler, inn.overs_text(b["balls"]), b["maidens"], b["runs"], b["wickets"]]
	else:
		bowl_lbl.text = ""
	var last_score: int = 0
	var last_txt := ""
	if inn.fow.size() > 0:
		var lf: Dictionary = inn.fow[-1]
		last_score = int(lf["score"])
		var lc := _card_by_name(inn, str(lf["name"]))
		if lc.size() > 0:
			last_txt = "   Last: %s %d" % [Teams.short_name(str(lf["name"])), int(lc["runs"])]
	pship_lbl.text = "Partnership %d%s" % [int(inn.runs) - last_score, last_txt]
	var balls_now: Array = inn.this_over.duplicate()
	if balls_now != _over_balls:
		_over_balls = balls_now
		over_draw.queue_redraw()


## "> T. Varga (lh)  12 (9)". The left-hander tag gives way when a long name needs the room.
func _set_bat_line(lbl: Label, prefix: String, who: String, card: Dictionary, left: bool) -> void:
	var score := "  %d (%d)" % [card["runs"], card["balls"]]
	var txt := prefix + who + (" (lh)" if left else "") + score
	if left and lbl.get_theme_font("font").get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1,
			lbl.get_theme_font_size("font_size")).x > lbl.size.x:
		txt = prefix + who + score
	lbl.text = txt


func _card_by_name(inn, nm: String) -> Dictionary:
	for c in inn.bat_cards:
		if c["name"] == nm:
			return c
	return {}


func _draw_over() -> void:
	var f := ThemeDB.fallback_font
	over_draw.draw_string(f, Vector2(0, 10), "THIS OVER", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
	var x := 46.0
	for s in _over_balls:
		var c := Color(0.35, 0.38, 0.45)
		var tc := Color.WHITE
		if s == "W":
			c = UI.BAD.darkened(0.1)
		elif s == "4" or s == "6":
			c = Color(0.15, 0.7, 0.3)
		elif s.contains("wd") or s.contains("nb"):
			c = Color(0.85, 0.65, 0.1)
			tc = Color.BLACK
		elif s != ".":
			c = Color(0.85, 0.87, 0.92)
			tc = Color.BLACK
		var w := maxf(11.0, 5.0 * s.length() + 4.0)
		var r := Rect2(x, 1, w, 11)
		over_draw.draw_rect(r, c)
		over_draw.draw_rect(r, Color(0, 0, 0, 0.6), false, 1.0)
		var label: String = "" if s == "." else str(s)
		if label != "":
			var tw := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
			over_draw.draw_string(f, Vector2(x + (w - tw) * 0.5, 10), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, tc)
		else:
			over_draw.draw_circle(r.get_center(), 1.5, Color(0.8, 0.8, 0.85))
		x += w + 2
		if x > over_draw.size.x - 10:
			break


func show_banner(text: String, color: Color = UI.ACCENT, time: float = 1.6, sub: String = "") -> void:
	banner_lbl.text = text
	banner_lbl.add_theme_color_override("font_color", color)
	banner_sub.text = sub
	banner_root.visible = true
	banner_root.modulate.a = 1.0
	banner_t = maxf(0.4, time)
	banner_total = banner_t
	banner_band.color = Color(color.r * 0.25, color.g * 0.25, color.b * 0.25, 0.7)
	var up := text.to_upper()
	banner_shake = up.contains("OUT") or up.contains("BOWLED") or up.contains("CAUGHT") or up.contains("LBW") \
		or up.contains("STUMPED") or up.contains("WICKET")
	var big := up.begins_with("FOUR") or up.begins_with("SIX") or banner_shake
	if up.begins_with("NOT OUT") or up.contains("(FREE HIT)") or up.contains("(NO BALL)"):
		banner_shake = false      # still the big band, but no "wicket" shake for a reprieve
	_banner_top = not big and text.length() <= 16 and sub.length() <= 44   # e.g. "FIELD: DEFENSIVE"
	if _banner_top:
		timing_t = 0.0                 # same strip as the timing bar: the newer message wins
		timing_root.visible = false
	banner_root.offset_top = 4.0 if _banner_top else BANNER_Y
	banner_root.offset_bottom = banner_root.offset_top + (40.0 if _banner_top else 54.0)
	banner_lbl.offset_bottom = 30 if _banner_top else 40
	banner_sub.offset_top = 27 if _banner_top else 39
	banner_lbl.add_theme_font_size_override("font_size", 38 if big else (18 if _banner_top else 24))
	banner_sub.add_theme_font_size_override("font_size", 9 if _banner_top else 10)


## Timing verdict for the player's shot. delta: bat minus ball, in seconds (- = early). window: the largest
## delta that still touches the ball. shot: its name; why: what made it the wrong shot for that ball, if anything.
func show_timing(delta: float, kind: String, window: float = 0.12, shot: String = "", why: String = "") -> void:
	var t := "PERFECT!"
	var c := UI.GOOD
	var side := "EARLY" if delta < 0.0 else "LATE"
	if absf(delta) > window:
		t = "TOO %s - MISSED" % side
		c = UI.BAD
	elif kind == "miss":
		t = "OUT OF REACH"
		c = UI.BAD
	elif absf(delta) > Shot.HUMAN_GOOD:
		t = side
		c = UI.ACCENT
	elif absf(delta) > Shot.HUMAN_MIDDLE:
		t = "GOOD - A BIT %s" % side
		c = Color(0.7, 1.0, 0.7)
	if kind == "edge" or kind == "inside_edge" or kind == "top_edge":
		t += " - EDGED"
		c = UI.BAD
	timing_lbl.text = t
	timing_lbl.add_theme_color_override("font_color", c)
	_timing_delta = delta
	_timing_col = c
	_timing_window = window
	_timing_shot = shot
	_timing_why = why
	timing_t = 1.8
	timing_root.visible = true
	timing_root.queue_redraw()


func _draw_timing() -> void:
	# A strip from too early (left) to too late (right) with a marker for this shot.
	var w := timing_root.size.x
	var y := 18.0
	timing_root.draw_rect(Rect2(-6, -1, w + 12, 48), Color(0, 0, 0, 0.55))
	timing_root.draw_rect(Rect2(-1, y - 1, w + 2, 8), Color(0, 0, 0, 0.75))
	var span := maxf(0.2, _timing_window * 1.3)
	var red := Color(0.75, 0.25, 0.2)
	var amber := Color(0.85, 0.7, 0.2)
	var green := Color(0.25, 0.9, 0.35)
	for z in [[span, red], [_timing_window, amber], [Shot.HUMAN_GOOD, Color(0.55, 0.75, 0.3)], [Shot.HUMAN_MIDDLE, green]]:
		var half: float = z[0] / span * w * 0.5
		timing_root.draw_rect(Rect2(w * 0.5 - half, y + 1, half * 2.0, 4), z[1])
	var mx := (clampf(_timing_delta / span, -1.0, 1.0) + 1.0) * 0.5 * w
	timing_root.draw_rect(Rect2(mx - 1, y - 3, 3, 12), Color.WHITE)
	var f := ThemeDB.fallback_font
	timing_root.draw_string(f, Vector2(0, y + 15), "early", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
	timing_root.draw_string(f, Vector2(w - 16, y + 15), "late", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
	if _timing_shot != "":
		var line := _timing_shot + ("" if _timing_why == "" else "  -  " + _timing_why)
		timing_root.draw_string(f, Vector2(-4, y + 25), line, HORIZONTAL_ALIGNMENT_CENTER, w + 8, 8,
			UI.TEXT if _timing_why == "" else UI.ACCENT)


## Prompts like "[J / Space] Attack" are drawn with the key in a highlight colour.
func set_prompts(items: Array) -> void:
	var parts: Array = []
	for it in items:
		var s := str(it)
		var k := ""
		var rest := s
		if s.begins_with("[") and s.find("]") > 0:
			k = s.substr(1, s.find("]") - 1)
			rest = s.substr(s.find("]") + 1).strip_edges()
		var esc := rest.replace("[", "[lb]")
		if k != "":
			parts.append("[bgcolor=#3a2a05][color=#ffd84a] %s [/color][/bgcolor] %s" % [k.replace("[", "[lb]"), esc])
		else:
			parts.append(esc)
	prompt_lbl.text = "[center]" + "     ".join(parts) + "[/center]"
	_want_tip(_tip_for_prompts(items))


func set_delivery_info(a: String, b: String) -> void:
	info_lbl.text = a
	info2_lbl.text = b
	info_lbl.visible = a != ""
	info2_lbl.visible = b != ""
	info_box.visible = (a != "" or b != "") and score_panel.visible


func show_meter(v: float, locked: float) -> void:
	meter.visible = true
	_meter_v = v
	_meter_locked = locked
	meter.queue_redraw()


func hide_meter() -> void:
	meter.visible = false


func _draw_meter() -> void:
	var w := meter.size.x
	var f := ThemeDB.fallback_font
	var head := "STOP IN THE GREEN"
	var col := UI.TEXT
	if _meter_locked >= 0.0:
		var d := absf(_meter_v - 0.75)
		if d < 0.04:
			head = "PERFECT LINE"
			col = UI.GOOD
		elif d < 0.1:
			head = "ON THE SPOT"
			col = UI.GOOD
		elif d < 0.3:
			head = "A LITTLE LOOSE"
			col = UI.ACCENT
		else:
			head = "WAYWARD!"
			col = UI.BAD
	var tw := f.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	meter.draw_string(f, Vector2((w - tw) * 0.5 + 1, 10), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0, 0, 0, 0.8))
	meter.draw_string(f, Vector2((w - tw) * 0.5, 9), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col)
	HowTo.draw_meter(meter, Rect2(0, 14, w, 12), _meter_v)
	if _meter_locked >= 0.0:
		var x := w * clampf(_meter_v, 0.0, 1.0)
		meter.draw_rect(Rect2(x - 2, 11, 4, 18), Color(0.3, 0.7, 1.0), false, 1.0)


## Optional hook for match.gd: force the shot compass on/off (-1 returns to automatic).
func set_compass_visible(v: int) -> void:
	compass_override = v


## Which hand the batter on strike bats with (swaps the compass's OFF / LEG labels).
func set_striker_left(left: bool) -> void:
	_striker_left = left


func _draw_compass() -> void:
	var c := Vector2(30, 30)
	var aim: Vector2 = Controls.aim_vector()
	HowTo.draw_compass(compass, c, 26.0, aim, true, _striker_left)


func update_radar(fielders: Array, ball: Vector3, batters: Array, active: bool) -> void:
	_radar_fielders = fielders
	_radar_ball = ball
	_radar_batters = batters
	if active:
		if _radar_trail.is_empty() or (_radar_trail[-1] as Vector3).distance_to(ball) > 1.5:
			_radar_trail.append(ball)
			if _radar_trail.size() > 14:
				_radar_trail.pop_front()
	elif not _radar_active:
		_radar_trail.clear()
	_radar_active = active
	radar.queue_redraw()


func _draw_radar() -> void:
	var size := radar.size
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	radar.draw_circle(c, r, Color(0.08, 0.32, 0.12, 0.8))
	radar.draw_arc(c, r, 0, TAU, 32, Color(1, 1, 1, 0.7), 1.0)
	radar.draw_arc(c, r * 27.4 / 62.0, 0, TAU, 24, Color(1, 1, 1, 0.22), 1.0)
	radar.draw_rect(Rect2(c + Vector2(-1.5, -r * 10.0 / 62.0), Vector2(3, r * 20.0 / 62.0)), Color(0.8, 0.7, 0.5))
	var k := r / 64.0
	# Radar is drawn as seen from behind the bowler: +z (bowler end) at the bottom.
	if not is_nan(radar_aim):
		# Where the player is aiming, so gaps in the field can be picked out.
		var from := c + Vector2(0, -10.0) * k
		var ar := deg_to_rad(radar_aim)
		var reach := Vector2(sin(ar), cos(ar))
		var far := from
		while (far + reach - c).length() < r - 1.0:
			far += reach
		radar.draw_line(from, far, Color(1, 1, 0.3, 0.9), 1.0)
	for f in _radar_fielders:
		if not is_instance_valid(f) or not f.visible:
			continue
		var p := c + Vector2(f.position.x, f.position.z) * k
		radar.draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), _team_cols[1].lightened(0.35))
		radar.draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), Color(0, 0, 0, 0.6), false, 1.0)
	for b in _radar_batters:
		if is_instance_valid(b):
			var p2 := c + Vector2(b.position.x, b.position.z) * k
			radar.draw_rect(Rect2(p2 - Vector2(1.5, 1.5), Vector2(3, 3)), Color(1, 1, 1))
	if _radar_active:
		for i in _radar_trail.size():
			var tp: Vector3 = _radar_trail[i]
			var q := c + Vector2(tp.x, tp.z) * k
			radar.draw_rect(Rect2(q - Vector2(0.5, 0.5), Vector2(1, 1)), Color(1, 0.4, 0.3, float(i) / _radar_trail.size()))
		var pb := c + Vector2(_radar_ball.x, _radar_ball.z) * k
		var pulse := 2.0 + 0.8 * sin(_t * 12.0)
		radar.draw_circle(pb, pulse, Color(1, 0.2, 0.2))


func _process(delta: float) -> void:
	_t += delta
	_choice_age += delta
	_update_tip(delta)
	if banner_t > 0.0:
		banner_t -= delta
		var age := banner_total - banner_t
		var pop := clampf(age / 0.18, 0.0, 1.0)
		var s := lerpf(1.7, 1.0, 1.0 - pow(1.0 - pop, 3.0))
		if pop >= 1.0 and age < 0.3:
			s = 1.0 + 0.06 * sin((age - 0.18) / 0.12 * PI)
		banner_lbl.scale = Vector2(s, s)
		banner_lbl.pivot_offset = Vector2(banner_lbl.size.x * 0.5, banner_lbl.size.y * 0.5)
		var band := clampf(age / 0.15, 0.0, 1.0)
		var half := TOP_BAND_HALF if _banner_top else 0.5
		banner_band.anchor_left = 0.5 - half * band
		banner_band.anchor_right = 0.5 + half * band
		if banner_shake and age < 0.45:
			banner_root.position.x = sin(age * 70.0) * 4.0 * (1.0 - age / 0.45)
		else:
			banner_root.position.x = 0.0
		if banner_t < 0.3:
			banner_root.modulate.a = maxf(0.0, banner_t / 0.3)
		if banner_t <= 0.0:
			banner_root.visible = false
	if timing_t > 0.0:
		timing_t -= delta
		if timing_t < 0.3:
			timing_root.modulate.a = maxf(0.0, timing_t / 0.3)
		else:
			timing_root.modulate.a = 1.0
		if timing_t <= 0.0:
			timing_root.visible = false
	var show_c := Game.is_human_batting() and bool(Game.settings.get("show_compass", true)) and overlay_kind == "" \
		and not meter.visible
	if compass_override >= 0:
		show_c = compass_override == 1 and overlay_kind == "" and bool(Game.settings.get("show_compass", true))
	show_c = show_c and not Controls.using_touch       # the on-screen stick is the compass
	compass.visible = show_c
	if show_c:
		compass.queue_redraw()
	radar.visible = bool(Game.settings.get("show_radar", true)) and overlay_kind != "break"
	# The innings break is a full summary: hide the live boxes it would otherwise overlap.
	var live := overlay_kind != "break"
	score_panel.visible = live
	batters_panel.visible = live
	info_box.visible = live and (info_lbl.text != "" or info2_lbl.text != "")
	prompt_panel.visible = live and not Controls.using_touch
	if Controls.using_touch:
		_touch_flow()


func _unhandled_input(event: InputEvent) -> void:
	if overlay_kind == "choice" and get_viewport().gui_get_focus_owner() == null and choice_buttons.size() > 0 \
			and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down") or event.is_action_pressed("ui_accept")):
		choice_buttons[0].grab_focus()
		get_viewport().set_input_as_handled()
	elif overlay_kind == "break" and get_viewport().gui_get_focus_owner() == null \
			and Time.get_ticks_msec() - _break_opened_ms > 600 \
			and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down") or event.is_action_pressed("ui_accept")):
		UI.focus_first(overlay)
		get_viewport().set_input_as_handled()
	elif overlay_kind == "scorecard":
		if _sc_innings.size() > 1 and (event.is_action_pressed("prev_option") or event.is_action_pressed("next_option")):
			_sc_page = 1 - _sc_page
			_build_scorecard()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_cancel") and not event.is_action_pressed("pause"):
			_clear_overlay()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- overlays

## Closes whatever overlay is up (choice, scorecard, innings break) without calling its callback.
func close_overlay() -> void:
	_clear_overlay()


func _clear_overlay() -> void:
	for c in overlay.get_children():
		overlay.remove_child(c)
		c.queue_free()
	overlay.visible = false
	overlay_kind = ""
	choice_buttons.clear()


func _dim(a: float) -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0.04, a)
	UI.full_rect(dim)
	overlay.add_child(dim)


func toggle_scorecard(innings: Array, current: int) -> void:
	if overlay_kind == "scorecard":
		_clear_overlay()
		return
	if overlay_kind != "":
		return
	_clear_overlay()
	overlay_kind = "scorecard"
	overlay.visible = true
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sc_innings = innings
	_sc_page = clampi(current, 0, innings.size() - 1)
	_build_scorecard()


func _build_scorecard() -> void:
	for c in overlay.get_children():
		overlay.remove_child(c)
		c.queue_free()
	_dim(0.55)
	var v := VBoxContainer.new()
	UI.place(v, 100, 6 if UI.touch() else 22)
	v.add_theme_constant_override("separation", 2)
	overlay.add_child(v)
	var card := Scorecard.build(_sc_innings[_sc_page], 440)
	v.add_child(card)
	if UI.touch():
		var bar := HBoxContainer.new()
		v.add_child(bar)
		if _sc_innings.size() > 1:
			bar.add_child(UI.button("Other innings", func():
				_sc_page = 1 - _sc_page
				_build_scorecard.call_deferred(), "blip"))
		bar.add_child(UI.button("Close", func(): _clear_overlay.call_deferred()))
		return
	var tip := "%s close" % UI._k("scorecard")
	if _sc_innings.size() > 1:
		tip = "%s / %s other innings     %s" % [UI._k("prev_option"), UI._k("next_option"), tip]
	v.add_child(UI.label(tip, 9, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER))


func show_choice(title: String, options: Array, cb: Callable) -> void:
	_clear_overlay()
	overlay_kind = "choice"
	overlay.visible = true
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	choice_cb = cb
	_dim(0.45)
	var p := UI.panel()
	var h := clampf(56.0 + options.size() * 19.0, 100.0, 340.0)
	var two: bool = UI.touch() and options.size() > 3
	if UI.touch():
		h = 50.0 + 38.0 * (ceilf(options.size() / 2.0) if two else float(options.size()))
	UI.center(p, 620 if two else 360, h)
	overlay.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	v.add_child(UI.title(title.to_upper(), 13))
	var list := UI.button_list(2)
	if UI.touch() and not two:
		(list as GridContainer).columns = 1
	if options.size() > 14 and not two:
		var sc := ScrollContainer.new()
		sc.custom_minimum_size = Vector2(340, 270)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.follow_focus = true
		v.add_child(sc)
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(list)
	else:
		v.add_child(list)
	_choice_age = 0.0
	for i in options.size():
		var idx := i
		var b := UI.button(str(options[i]), func(): _on_choice_pressed(idx))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 11 if UI.touch() else 10)
		b.clip_text = two
		list.add_child(b)
		choice_buttons.append(b)
	var help := _choice_help(title, options)
	if help != "":
		v.add_child(UI.label(help, 8, UI.CYAN, HORIZONTAL_ALIGNMENT_CENTER))
	if not UI.touch():
		v.add_child(UI.label(UI.nav_hint().split("    ")[0], 8, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	if choice_buttons.size() > 0:
		UI.defer_focus(choice_buttons[0])


## One line explaining a choice to a new player ("" for none).
func _choice_help(title: String, options: Array) -> String:
	if title.to_lower().contains("bowler"):
		return "The number is bowling skill out of 100. Each bowler has an over limit."
	for o in options:
		if str(o).begins_with("Simulate"):
			if Game.current == 0:
				return "Simulate plays their whole innings in an instant - then you bat."
			return "Simulate plays their whole chase in an instant and settles the match."
	return ""


## Button handler: ignores presses in the first CHOICE_GRACE seconds (key/pad mashing).
func _on_choice_pressed(i: int) -> void:
	if _choice_age < CHOICE_GRACE:
		return
	_choose(i)


func _choose(i: int) -> void:
	var cb := choice_cb
	_clear_overlay()
	if cb.is_valid():
		# Deferred: the callback may open another overlay (e.g. the innings break) and that one's
		# focus must not be set up while the pressed button is still being removed.
		cb.call_deferred(i)


func show_innings_break(innings: Array, cb: Callable) -> void:
	_clear_overlay()
	overlay_kind = "break"
	_break_opened_ms = Time.get_ticks_msec()
	banner_t = 0.0
	banner_root.visible = false
	timing_t = 0.0
	timing_root.visible = false
	overlay.visible = true
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim(0.6)
	var inn0 = innings[0]
	var v := VBoxContainer.new()
	UI.place(v, 100, 0 if UI.touch() else 4)
	v.custom_minimum_size = Vector2(440, 0)
	v.add_theme_constant_override("separation", 2)
	overlay.add_child(v)
	v.add_child(UI.title("INNINGS BREAK", 16))
	var hl := HBoxContainer.new()
	hl.alignment = BoxContainer.ALIGNMENT_CENTER
	hl.add_theme_constant_override("separation", 14)
	v.add_child(hl)
	hl.add_child(UI.label("Top score: " + Scorecard.top_batter_text(inn0), 9, UI.ACCENT))
	hl.add_child(UI.label("Best bowling: " + Scorecard.best_bowler_text(inn0), 9, UI.ACCENT))
	v.add_child(Scorecard.build(inn0, 440))
	var need: int = inn0.runs + 1
	var rr := float(need) / maxf(1.0, float(inn0.overs_limit))
	v.add_child(UI.label("%s need %d to win from %d overs  (%.2f an over)" % [inn0.bowling["name"], need, inn0.overs_limit, rr],
		11, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	if Game.human_side >= 0:
		# Tell a new player what their job is in the second innings.
		var human_bats_next: bool = Game.human_side == 1 - Game.batting_first
		v.add_child(UI.label("You bat next - chase it down!" if human_bats_next else "You bowl next - defend the total!",
			9, UI.CYAN, HORIZONTAL_ALIGNMENT_CENTER))
	var b := UI.button("Start second innings  >", func():
		_clear_overlay()
		cb.call())
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(b)
	# Delayed so the shot/throw press that ended the innings can't skip the summary.
	UI.focus_after(b, 0.6, overlay)
