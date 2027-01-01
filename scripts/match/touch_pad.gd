extends Control
## On-screen match controls for phones and tablets: an aiming stick under the left thumb and, under the
## right, only the buttons that do something at this moment. Each one sends the same input actions as the
## keyboard and pad, so match.gd plays exactly the same whichever is used.
##
## A button acts the moment the finger lands, not when it lifts: batting is all timing.

const UI = preload("res://scripts/ui/ui_kit.gd")

const STICK_R := 42.0           # thumb travel for full aim
const STICK_REST := Vector2(72, -72)     # from the bottom-left corner
const SLOP := 9.0               # a finger this far outside a button still presses it
const GREEN := Color(0.16, 0.55, 0.25)
const RED := Color(0.68, 0.2, 0.17)
const BLUE := Color(0.16, 0.32, 0.66)
const GREY := Color(0.1, 0.13, 0.22)

var game                        # the match scene (match.gd)
var hud
var buttons: Array = []         # [{"id", "action", "label", "sub", "pos", "r", "col", "on"}]
var stick_on := false
var _stick_finger := -1
var _stick_at := Vector2.ZERO   # where the stick is centred while it's held
var _held := {}                 # finger -> button id
var _held_action := {}          # finger -> action it pressed
var _drawn := []


func _ready() -> void:
	UI.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	refresh()


func _exit_tree() -> void:
	_let_go()


## Works out which controls belong on screen now, and lets go of any that have just left it.
func refresh() -> void:
	visible = game != null and Controls.using_touch and hud.overlay_kind == "" and not get_tree().paused
	buttons = _wanted() if visible else []
	stick_on = visible and _stick_wanted()
	if not stick_on and _stick_finger >= 0:
		_drop_stick()
	for finger in _held.keys():
		if _find(_held[finger]).get("action", "") != _held_action[finger]:
			_release(finger)
	var now := [buttons, stick_on, _stick_finger, _stick_at, Controls.touch_aim, _held.values(), game != null and game.bat_side, size]
	if now.hash() != _drawn.hash():
		_drawn = now
		queue_redraw()


func _stick_wanted() -> bool:
	if Game.is_human_batting():
		return game.state in [game.S.PRE_BALL, game.S.RUNUP, game.S.DELIVERY]
	return Game.is_human_bowling() and game.state == game.S.PRE_BALL


func _wanted() -> Array:
	var out: Array = []
	var s: int = game.state
	var S = game.S
	if s == S.MATCH_OVER:
		return out
	# Pause and speed-up sit beside the radar, away from the thumbs.
	var y: float = hud.radar.position.y + 19.0
	out.append(_b("pause", "pause", "II", "", Vector2(size.x - 104, y), 17, GREY))
	if s in [S.INTRO, S.IN_PLAY, S.DEAD] or not (Game.is_human_batting() or Game.is_human_bowling()):
		out.append(_b("fast", "fast_forward", ">>", "", Vector2(size.x - 104, y + 42), 17, GREY))
	# The four thumb spots, round the bottom-right corner.
	var main := size - Vector2(48, 50)
	var top := size - Vector2(46, 130)
	var side := size - Vector2(126, 38)
	var mid := size - Vector2(120, 108)
	if Game.is_human_batting():
		var calls: bool = not Game.settings["auto_run"]
		if s in [S.PRE_BALL, S.RUNUP, S.DELIVERY]:
			out.append(_b("normal", "shot_normal", "NORMAL", "", main, 36, GREEN))
			out.append(_b("loft", "shot_loft", "LOFT", "", top, 29, RED))
			out.append(_b("defend", "shot_defend", "DEFEND", "", side, 29, BLUE))
			if calls:
				if s == S.DELIVERY and game._run_buffer_t >= 0.0:
					out.append(_b("cancel", "send_back", "NO!", "run called", mid, 26, Color(0.75, 0.55, 0.1)))
				else:
					out.append(_b("run", "run", "RUN", "", mid, 26, GREY, s == S.DELIVERY))
		elif s == S.IN_PLAY and calls:
			# RUN stays where it was: a late swing must not land on it and run someone out.
			out.append(_b("run", "run", "RUN", "", mid, 34, GREEN))
			out.append(_b("back", "send_back", "STOP", "go back", size - Vector2(46, 50), 30, RED))
	elif Game.is_human_bowling():
		if s == S.PRE_BALL:
			out.append(_b("bowl", "action_main", "BOWL", "", main, 36, GREEN))
			out.append(_b("field", "action_alt", "FIELD", String(game.FIELD_PRESETS[game.field_preset]), top, 31, BLUE))
			out.append(_b("wicket", "run", "ROUND" if game.round_wkt else "OVER", "the wicket", mid, 28, BLUE))
			out.append(_b("prev", "prev_option", "<", "ball", size - Vector2(178, 34), 24, GREY))
			out.append(_b("next", "next_option", ">", "ball", side + Vector2(4, 4), 24, GREY))
		elif s == S.RUNUP and game.meter_active:
			out.append(_b("meter", "action_main", "STOP", "the meter", main - Vector2(6, 6), 44, GREEN))
		elif s == S.IN_PLAY:
			out.append(_b("keeper", "action_main", "THROW", "keeper", main, 36, GREEN))
			out.append(_b("bowler", "action_alt", "THROW", "bowler", top, 31, BLUE))
	return out


func _b(id: String, action: String, label: String, sub: String, pos: Vector2, r: float, col: Color, on := true) -> Dictionary:
	return {"id": id, "action": action, "label": label, "sub": sub, "pos": pos, "r": r, "col": col, "on": on}


func _find(id: String) -> Dictionary:
	for b in buttons:
		if b["id"] == id:
			return b
	return {}


func button_at(p: Vector2) -> Dictionary:
	var best := {}
	var best_d := SLOP
	for b in buttons:
		var d: float = p.distance_to(b["pos"]) - b["r"]
		if b["on"] and d <= best_d:
			best = b
			best_d = d
	return best


# ---------------------------------------------------------------- fingers

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			_down(event.index, event.position)
		else:
			_release(event.index)
			if event.index == _stick_finger:
				_drop_stick()
	elif event is InputEventScreenDrag and event.index == _stick_finger:
		_aim(event.position)


func _down(finger: int, p: Vector2) -> void:
	refresh()       # the game may have moved on since the last frame, or this may be the first touch
	_release(finger)
	var b := button_at(p)
	if not b.is_empty():
		_held[finger] = b["id"]
		_held_action[finger] = b["action"]
		_send(b["action"], true)
		if b["action"].begins_with("shot_") or b["action"] == "action_main":
			Input.vibrate_handheld(12)
	elif stick_on and _stick_finger < 0 and p.x < size.x * 0.45 and p.y > size.y * 0.4:
		# The stick comes to the thumb, wherever it lands. Landing on the resting stick's rim aims at once.
		_stick_finger = finger
		var rest := Vector2(0, size.y) + STICK_REST
		_stick_at = rest if p.distance_to(rest) < STICK_R + 12.0 else p
		_aim(p)
	queue_redraw()


func _release(finger: int) -> void:
	if _held.has(finger):
		var action: String = _held_action[finger]
		_held.erase(finger)
		_held_action.erase(finger)
		_send(action, false)
		queue_redraw()


func _aim(p: Vector2) -> void:
	var v := (p - _stick_at) / STICK_R
	if v.length() > 1.4:
		_stick_at = p - v.normalized() * STICK_R * 1.4     # follow a thumb that wanders off, so turning back is quick
	Controls.touch_aim = Vector2(v.x, -v.y).limit_length(1.0)


func _drop_stick() -> void:
	_stick_finger = -1
	Controls.touch_aim = Vector2.ZERO


func _let_go() -> void:
	for finger in _held.keys():
		_release(finger)
	_drop_stick()


func _send(action: String, down: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = down
	Input.parse_input_event(ev)


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if stick_on:
		_draw_stick()
	for b in buttons:
		var down: bool = b["id"] in _held.values()
		var a := (0.95 if down else 0.62) if b["on"] else 0.28
		var col: Color = b["col"].lightened(0.25) if down else b["col"]
		var p: Vector2 = b["pos"]
		var r: float = b["r"]
		draw_circle(p, r, Color(col, a))
		draw_arc(p, r, 0, TAU, 40, Color(UI.ACCENT if down else Color.WHITE, a), 1.5, true)
		var ink := Color(1, 1, 1, 1.0 if b["on"] else 0.45)
		if b["id"] == "pause":
			draw_rect(Rect2(p + Vector2(-5.5, -6), Vector2(4, 12)), ink)
			draw_rect(Rect2(p + Vector2(1.5, -6), Vector2(4, 12)), ink)
			continue
		var big: int = 20 if String(b["label"]).length() <= 2 else (14 if r >= 34 else 12)
		_text(b["label"], p + Vector2(0, -4 if b["sub"] != "" else 0), big, r * 1.9, ink)
		if b["sub"] != "":
			_text(b["sub"], p + Vector2(0, 9), 9, r * 1.9, ink)


func _text(t: String, at: Vector2, font_size: int, max_w: float, col: Color) -> void:
	var f := ThemeDB.fallback_font
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	while w > max_w and font_size > 7:
		font_size -= 1
		w = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var o := at + Vector2(-w * 0.5, (f.get_ascent(font_size) - f.get_descent(font_size)) * 0.5)
	draw_string_outline(f, o, t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 3, Color(0, 0, 0, col.a * 0.7))
	draw_string(f, o, t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)


func _draw_stick() -> void:
	var held := _stick_finger >= 0
	var c := _stick_at if held else Vector2(0, size.y) + STICK_REST
	draw_circle(c, STICK_R, Color(0, 0, 0, 0.4))
	draw_arc(c, STICK_R, 0, TAU, 48, Color(1, 1, 1, 0.75 if held else 0.45), 1.5, true)
	# Batting: the stick is the shot compass too.
	var names := ["STRAIGHT", "OFF", "LEG", "BEHIND"] if Game.is_human_batting() else ["FULL", "", "", "SHORT"]
	if Game.is_human_batting() and game.bat_side < 0.0:
		names = ["STRAIGHT", "LEG", "OFF", "BEHIND"]
	var ink := Color(1, 1, 1, 0.85)
	_text(names[0], c + Vector2(0, -STICK_R + 9), 8, 60, ink)
	_text(names[1], c + Vector2(-STICK_R + 12, 0), 8, 30, ink)
	_text(names[2], c + Vector2(STICK_R - 12, 0), 8, 30, ink)
	_text(names[3], c + Vector2(0, STICK_R - 9), 8, 60, ink)
	var aim: Vector2 = Controls.touch_aim
	var knob := c + Vector2(aim.x, -aim.y) * STICK_R
	var aiming := aim.length() >= Controls.DEADZONE
	if aiming:
		draw_line(c, knob, UI.ACCENT, 2.5, true)
	draw_circle(knob, 17.0, Color(UI.ACCENT if aiming else Color.WHITE, 0.85 if held else 0.35))
