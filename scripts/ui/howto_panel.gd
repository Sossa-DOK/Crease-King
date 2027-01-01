extends PanelContainer
## "How to play" — a paged guide. Left/Right (or LB/RB) turn pages, Back closes.
## Create with HowTo.new(on_close) and add to the tree.

const UI = preload("res://scripts/ui/ui_kit.gd")

var on_close: Callable
var page := 0
var body: VBoxContainer
var page_lbl: Label
var title_lbl: Label
var prev_b: Button
var next_b: Button
var diagram: Control


func _init(close_cb: Callable = Callable()) -> void:
	on_close = close_cb


static func _k(a: String) -> String:
	return "[%s]" % Controls.name_of(a)


## The pages that name buttons, for a phone or tablet: shorter too, because the text is bigger there.
const TOUCH_PAGES := [
	["BATTING: TIMING", "bat", [
		"Tap a shot button just before the ball reaches you, so the bat and ball meet. It plays the moment you touch it.",
		"NORMAL goes along the ground. LOFT goes over the field. DEFEND is safest, with hardly any runs.",
		"The timing bar gives the verdict: PERFECT goes where you aim it, EARLY or LATE is weaker, further out misses.",
		"Early drags the ball to the leg side. Late steers it to the off side, and edges can be caught.",
	]],
	["BATTING: SHOT DIRECTION", "dirs", [
		"Hold a direction with your left thumb while you swing. The stick appears wherever your thumb lands.",
		"UP is straight back past the bowler, DOWN glances it behind the wicket, LEFT and RIGHT are the sides of the screen.",
		"The yellow line on the radar shows your aim. Look for a gap.",
		"LOFT a full, short or wide ball for four or six. Mistime it and it balloons up for a catch.",
	]],
	["RUNNING BETWEEN THE WICKETS", "run", [
		"Tap RUN after the shot, and again at the far end to try another.",
		"You can call early, once the bowler lets go: they set off as soon as you hit it. NO! cancels the call.",
		"Tap STOP to send your partner back if the throw is coming.",
		"Prefer not to call runs? Turn on Automatic running in Settings.",
	]],
	["BOWLING", "bowl", [
		"Move the target with your left thumb: left and right set the line, up and down the length.",
		"< and > pick the delivery. The orange line shows which way it moves. Mix them up.",
		"OVER / ROUND changes which side of the wicket you bowl from. FIELD sets catchers in or riders out.",
		"Tap BOWL to run in, then STOP on the white line before the bowler lets go. Red is wild: wides and no-balls.",
	]],
	["FIELDING & MATCH", "field", [
		"Your fielders chase the ball for you. Tap THROW keeper or THROW bowler to pick the end, early or just after they gather.",
		"Choose a bowler at the start of each over. Hold >> to speed play up.",
		"Tap II to pause. The scorecard is there too, and you can simulate an over or an innings.",
		"Chase the target in the second innings to win!",
	]],
]


static func pages() -> Array:
	var all := _key_pages()
	if UI.touch():
		return TOUCH_PAGES + all.slice(TOUCH_PAGES.size())
	return all


static func _key_pages() -> Array:
	return [
		["BATTING: TIMING", "bat", [
			"Watch the bowler's hand and the ball's bounce. Swing just before the ball reaches you, so the bat and ball meet.",
			"%s NORMAL shot along the ground.  %s LOFTED shot over the field.  %s DEFENSIVE shot: safest, hardly any runs." % [_k("shot_normal"), _k("shot_loft"), _k("shot_defend")],
			"The timing bar shows each verdict: PERFECT goes where you aim it, EARLY or LATE is weaker, further out misses.",
			"Early timing drags the ball round to the leg side. Late timing steers it to the off side.",
			"Edges fly off to the slips and the keeper - and can be caught!",
		]],
		["BATTING: SHOT DIRECTION", "dirs", [
			"Hold %s while you swing to pick a direction:" % _k("aim"),
			"UP = straight back past the bowler.  LEFT / RIGHT = that side of the screen: off / leg for a right-hander, the other way round for a left-hander (lh).  DOWN = glance it behind the wicket.",
			"The yellow line on the field radar shows your aim. Look for a gap. With no direction held, the bat follows the line of the ball.",
			"Pick a shot that suits the ball: dragging a wide one to leg, or driving a bouncer, costs you power.",
			"%s LOFTS it. Middle a full, short or wide ball and it can go for four or six; loft a good-length ball and it drops in the deep, mistime it and it balloons up for a catch." % _k("shot_loft"),
		]],
		["RUNNING BETWEEN THE WICKETS", "run", [
			"After the shot, press %s to RUN. Press it again at the far end to try another. You can call YES! early, any time after the bowler lets go: the batters set off as soon as you hit it (%s cancels the call; it's dropped if you leave or miss)." % [_k("run"), _k("send_back")],
			"Press %s to STOP or send your partner back if the throw is coming." % _k("send_back"),
			"Run outs happen if the bails come off before you make your ground. Boundaries score 4 (along the ground) or 6 (on the full).",
			"Prefer not to call runs? Turn on Automatic running in Settings.",
		]],
		["BOWLING", "bowl", [
			"Move the target marker on the pitch with %s: left/right sets the line, up/down sets the length." % _k("aim"),
			"%s picks the delivery: six to ten of them for a front-line bowler. The orange line shows which way it moves. Mix them up: a batter who has just seen two outswingers is waiting for a third." % _k("options"),
			"%s switches between over and round the wicket, which changes the angle. Swing always follows the batter; spin and cutters turn the bowler's way, so they go the other way to a left-hander." % _k("run"),
			"Press %s to run in, then press it again to stop the meter before the bowler lets go. The meter swings right, then back." % _k("action_main"),
			"The white line in the green is perfect. Yellow is a little loose; far left in the red is wild - wides and no-balls. Forget to press and the ball is loose.",
			"Before you run in, %s changes the field: Attacking (catchers round the bat), Balanced, or Defensive (boundary riders out)." % _k("action_alt"),
		]],
		["FIELDING & MATCH", "field", [
			"Your fielders chase the ball for you. Pick where they throw it - press early or just after they gather:",
			"%s = throw to the keeper's end.  %s = throw to the bowler's end. Wait too long and they throw to the better end themselves." % [_k("action_main"), _k("action_alt")],
			"Choose a bowler at the start of each over (each has an over limit). %s speeds play up." % _k("fast_forward"),
			"%s shows the scorecard. %s pauses. Chase the target in the second innings to win!" % [_k("scorecard"), _k("pause")],
			"In a hurry? The Pause menu can simulate to the end of the over or the rest of an innings, and when the CPU comes in to bat you can bowl or simulate its whole innings.",
			"Some matches are played under floodlights. Pick Day, Evening or Auto with Time of day in Settings.",
		]],
		["WORLD CUP", "cup", [
			"Pick a nation, the overs and the difficulty. Ten nations are drawn into two groups of five.",
			"Each group plays once round: a win is worth 2 points, a tie 1. Level on points? Net run rate splits them (a side bowled out counts as using all its overs).",
			"The top two in each group reach the semi-finals (A1 v B2, B1 v A2), then the final. A tied knockout goes to a super over.",
			"Play your match or Simulate it, then Simulate other matches to finish the round. Progress saves after every match - Continue World Cup from the main menu.",
		]],
	]


func _ready() -> void:
	add_theme_stylebox_override("panel", UI.bevel())
	UI.center(self, 616 if UI.touch() else 440, 330 if UI.touch() else 300)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	title_lbl = UI.title("", 14)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	top.add_child(title_lbl)
	page_lbl = UI.label("", 9, UI.DIM)
	top.add_child(page_lbl)
	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 8)
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(mid)
	diagram = Control.new()
	diagram.custom_minimum_size = Vector2(110, 110)
	diagram.draw.connect(_draw_diagram)
	mid.add_child(diagram)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 5)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(body)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 6)
	v.add_child(bar)
	prev_b = UI.button("< Prev", func(): _turn(-1), "blip")
	next_b = UI.button("Next >", func(): _turn(1), "blip")
	var back := UI.button("Back", _close)
	# Prev/Next are for the mouse; keys and pad turn pages with Left/Right, so
	# focus stays on Back and can never get stuck on a disabled button.
	prev_b.focus_mode = Control.FOCUS_NONE
	next_b.focus_mode = Control.FOCUS_NONE
	bar.add_child(prev_b)
	bar.add_child(next_b)
	bar.add_child(back)
	if not UI.touch():
		v.add_child(UI.label("%s or %s / %s to turn pages" % ["D-pad" if Controls.using_gamepad else "Left / Right",
			Controls.name_of("prev_option"), Controls.name_of("next_option")], 8, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER))
	_show()
	UI.defer_focus(back)


func _process(_d: float) -> void:
	diagram.queue_redraw()


func _turn(d: int) -> void:
	var n := pages().size()
	page = clampi(page + d, 0, n - 1)
	_show()


func _show() -> void:
	var all := pages()
	var p: Array = all[page]
	title_lbl.text = p[0]
	page_lbl.text = "%d / %d" % [page + 1, all.size()]
	for c in body.get_children():
		c.queue_free()
	for line in p[2]:
		body.add_child(UI.para("- " + line, 470 if UI.touch() else 300, 12 if UI.touch() else 9))
	prev_b.disabled = page == 0
	next_b.disabled = page == all.size() - 1


func _close() -> void:
	if on_close.is_valid():
		on_close.call()
	else:
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("send_back"):
		_close()
	elif event.is_action_pressed("prev_option") or event.is_action_pressed("ui_left"):
		_turn(-1)
	elif event.is_action_pressed("next_option") or event.is_action_pressed("ui_right"):
		_turn(1)
	else:
		return
	get_viewport().set_input_as_handled()


# ------------------------------------------------------------ diagrams

func _draw_diagram() -> void:
	var s := diagram.size
	var c := s * 0.5
	var t := Time.get_ticks_msec() / 1000.0
	diagram.draw_rect(Rect2(Vector2.ZERO, s), Color(0.06, 0.25, 0.1))
	diagram.draw_rect(Rect2(Vector2.ZERO, s), UI.EDGE, false, 1.0)
	var kind: String = pages()[page][1]
	match kind:
		"cup":
			# Two little group tables feeding a bracket.
			for g in 2:
				var y0 := 8.0 + g * 52.0
				for r in 5:
					var col := Color(0.45, 1.0, 0.55) if r < 2 else Color(0.8, 0.85, 0.9, 0.6)
					diagram.draw_rect(Rect2(6, y0 + r * 8, 38, 6), Color(0.04, 0.08, 0.18))
					diagram.draw_rect(Rect2(8, y0 + r * 8 + 2, 22 - r * 3, 2), col)
			var pulse := 0.6 + 0.4 * sin(t * 3.0)
			for i in 2:
				var y := 18.0 + i * 52.0
				diagram.draw_line(Vector2(46, y), Vector2(60, y), UI.EDGE, 1.0)
				diagram.draw_rect(Rect2(60, y - 6, 20, 12), Color(0.1, 0.15, 0.3))
				diagram.draw_line(Vector2(80, y), Vector2(86, y), UI.EDGE, 1.0)
			diagram.draw_line(Vector2(86, 18), Vector2(86, 70), UI.EDGE, 1.0)
			diagram.draw_circle(Vector2(97, 44), 9, Color(1.0, 0.8, 0.22, pulse))
			diagram.draw_circle(Vector2(97, 44), 5, Color(1.0, 0.95, 0.6))
			diagram.draw_line(Vector2(86, 44), Vector2(88, 44), UI.EDGE, 1.0)
		"bat":
			# Ball travels down the pitch to the bat; below, the timing strip.
			diagram.draw_rect(Rect2(c.x - 8, 6, 16, s.y - 44), Color(0.74, 0.66, 0.44))
			var u := fmod(t, 1.8) / 1.3
			var by := lerpf(10, s.y - 44, minf(u, 1.0))
			diagram.draw_rect(Rect2(c.x - 2, by, 4, 4), Color(0.9, 0.15, 0.1))
			diagram.draw_rect(Rect2(c.x - 12, s.y - 42, 24, 3), Color(0.9, 0.8, 0.5))
			var hit := u > 0.95 and u < 1.25
			if hit:
				diagram.draw_string(ThemeDB.fallback_font, Vector2(c.x - 20, s.y - 46), "SWING!", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UI.GOOD)
			var strip := Rect2(6, s.y - 26, s.x - 12, 6)
			diagram.draw_rect(strip, Color(0.75, 0.25, 0.2))
			diagram.draw_rect(Rect2(strip.position.x + strip.size.x * 0.35, strip.position.y, strip.size.x * 0.3, 6), Color(0.85, 0.7, 0.2))
			diagram.draw_rect(Rect2(strip.position.x + strip.size.x * 0.45, strip.position.y, strip.size.x * 0.1, 6), Color(0.25, 0.9, 0.35))
			var f := ThemeDB.fallback_font
			diagram.draw_string(f, Vector2(6, s.y - 12), "EARLY", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.TEXT)
			diagram.draw_string(f, Vector2(s.x - 28, s.y - 12), "LATE", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.TEXT)
			diagram.draw_string(f, Vector2(6, s.y - 3), "to leg", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
			diagram.draw_string(f, Vector2(s.x - 32, s.y - 3), "to off", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
		"dirs":
			draw_compass(diagram, c, 44.0, Vector2(sin(t), cos(t * 0.7)).limit_length(1.0), true)
		"run":
			diagram.draw_rect(Rect2(c.x - 8, 8, 16, s.y - 16), Color(0.74, 0.66, 0.44))
			diagram.draw_line(Vector2(c.x - 14, 18), Vector2(c.x + 14, 18), Color.WHITE, 1.0)
			diagram.draw_line(Vector2(c.x - 14, s.y - 18), Vector2(c.x + 14, s.y - 18), Color.WHITE, 1.0)
			var u2 := (sin(t * 1.4) + 1.0) * 0.5
			diagram.draw_rect(Rect2(c.x - 12, lerpf(20, s.y - 26, u2), 5, 7), Color(0.95, 0.95, 0.95))
			diagram.draw_rect(Rect2(c.x + 7, lerpf(s.y - 26, 20, u2), 5, 7), Color(0.95, 0.95, 0.95))
		"bowl":
			diagram.draw_rect(Rect2(c.x - 12, 6, 24, s.y - 40), Color(0.74, 0.66, 0.44))
			var mx := c.x + sin(t * 1.3) * 7.0
			var my := 30 + (sin(t * 0.9) + 1.0) * 18.0
			diagram.draw_arc(Vector2(mx, my), 4, 0, TAU, 12, Color(1, 1, 0.3), 1.0)
			draw_meter(diagram, Rect2(6, s.y - 22, s.x - 12, 10), fmod(t * 0.6, 1.0))
		"field":
			diagram.draw_circle(c, 48, Color(0.1, 0.4, 0.15))
			diagram.draw_arc(c, 48, 0, TAU, 32, Color.WHITE, 1.0)
			diagram.draw_rect(Rect2(c.x - 2, c.y - 10, 4, 20), Color(0.74, 0.66, 0.44))
			var fp := c + Vector2(30, -22)
			diagram.draw_rect(Rect2(fp - Vector2(2, 2), Vector2(4, 4)), Color(1, 0.8, 0.3))
			var u3 := fmod(t, 1.5) / 1.5
			var tgt := c + Vector2(0, -10) if fmod(t, 3.0) < 1.5 else c + Vector2(0, 10)
			var bp := fp.lerp(tgt, u3)
			diagram.draw_rect(Rect2(bp - Vector2(1.5, 1.5), Vector2(3, 3)), Color(0.9, 0.15, 0.1))


## Shared drawing helper: a direction compass (used by the HUD too). Off and leg swap for a left-hander.
static func draw_compass(ci: CanvasItem, c: Vector2, r: float, aim: Vector2, labels: bool,
		left_hander: bool = false) -> void:
	ci.draw_circle(c, r, Color(0, 0, 0, 0.45))
	ci.draw_arc(c, r, 0, TAU, 24, Color(1, 1, 1, 0.5), 1.0)
	ci.draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), Color(1, 1, 1, 0.15), 1.0)
	ci.draw_line(c + Vector2(0, -r), c + Vector2(0, r), Color(1, 1, 1, 0.15), 1.0)
	if labels:
		var f := ThemeDB.fallback_font
		ci.draw_string(f, c + Vector2(-20, -r + 9), "STRAIGHT", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
		ci.draw_string(f, c + Vector2(-r + 2, 3), "LEG" if left_hander else "OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
		ci.draw_string(f, c + Vector2(r - 16, 3), "OFF" if left_hander else "LEG", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
		ci.draw_string(f, c + Vector2(-16, r - 3), "BEHIND", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UI.DIM)
	if aim.length() > 0.3:
		var tip := c + Vector2(aim.x, -aim.y).normalized() * (r - 3)
		ci.draw_line(c, tip, UI.ACCENT, 2.0)
		ci.draw_circle(tip, 2.5, UI.ACCENT)
	else:
		ci.draw_circle(c, 2.0, Color(1, 1, 1, 0.6))


## Shared drawing helper: the bowling meter with its zones.
static func draw_meter(ci: CanvasItem, r: Rect2, v: float) -> void:
	ci.draw_rect(r.grow(1), Color(0, 0, 0, 0.85))
	var zones := [[0.0, 0.45, Color(0.75, 0.2, 0.2)], [0.45, 0.65, Color(0.9, 0.72, 0.2)],
		[0.65, 0.85, Color(0.2, 0.85, 0.3)], [0.85, 1.0, Color(0.9, 0.72, 0.2)]]
	for z in zones:
		ci.draw_rect(Rect2(r.position.x + r.size.x * z[0], r.position.y + 2, r.size.x * (z[1] - z[0]), r.size.y - 4), z[2])
	ci.draw_rect(Rect2(r.position.x + r.size.x * 0.75 - 0.5, r.position.y + 1, 1, r.size.y - 2), Color(1, 1, 1, 0.7))
	var x := r.position.x + r.size.x * clampf(v, 0.0, 1.0)
	ci.draw_rect(Rect2(x - 1, r.position.y - 2, 2, r.size.y + 4), Color.WHITE)
