extends RefCounted
## Helpers for Crease Kings' retro UI look: chunky bevelled panels, outlined
## text, a shared menu theme with a loud focus highlight, and small widgets.

const BG := Color(0.04, 0.06, 0.14, 0.92)
const BG_LIGHT := Color(0.10, 0.15, 0.30, 0.94)
const EDGE := Color(0.98, 0.78, 0.22)
const EDGE_DARK := Color(0.45, 0.30, 0.05)
const TEXT := Color(0.97, 0.96, 0.90)
const DIM := Color(0.62, 0.70, 0.84)
const ACCENT := Color(1.0, 0.84, 0.28)
const GOOD := Color(0.45, 1.0, 0.55)
const BAD := Color(1.0, 0.36, 0.33)
const CYAN := Color(0.40, 0.90, 1.0)
const FOCUS_BG := Color(0.98, 0.74, 0.14)
const FOCUS_TEXT := Color(0.10, 0.05, 0.0)


## Rows a finger can hit: menus are laid out with fewer, taller buttons on a phone or tablet.
static func touch() -> bool:
	return Controls.using_touch


## A menu's list of buttons: one column, or two when they have to be finger-sized.
static func button_list(sep: int = 3) -> Container:
	if not touch():
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", sep)
		return v
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 5)
	return g


## Puts c at (x, y) of the 640-wide layout, kept in the middle of wider screens.
static func place(c: Control, x: float, y: float) -> void:
	c.anchor_left = 0.5
	c.anchor_right = 0.5
	c.offset_left = x - 320.0
	c.offset_right = x - 320.0
	c.offset_top = y
	c.offset_bottom = y


static func style(bg: Color = BG, edge: Color = EDGE, border: int = 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(border)
	s.set_content_margin_all(4)
	s.corner_detail = 1
	return s


## Panel style with a thicker bottom/right edge and a hard drop shadow (retro bevel).
static func bevel(bg: Color = BG, edge: Color = EDGE) -> StyleBoxFlat:
	var s := style(bg, edge, 1)
	s.border_width_bottom = 2
	s.border_width_right = 2
	s.shadow_color = Color(0, 0, 0, 0.55)
	s.shadow_size = 1
	s.shadow_offset = Vector2(3, 3)
	s.set_content_margin_all(5)
	return s


static func panel(bg: Color = BG, edge: Color = EDGE) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", bevel(bg, edge))
	return p


static func label(text: String, size: int = 10, color: Color = TEXT, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 2)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Wrapping paragraph label of a fixed width.
static func para(text: String, width: float, size: int = 9, color: Color = TEXT) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(width, 0)
	return l


## Big title with a two-tone drop shadow.
static func title(text: String, size: int = 20, color: Color = ACCENT) -> Label:
	var l := label(text, size, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_shadow_color", Color(0.55, 0.12, 0.05, 1.0))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l


static func button(text: String, cb: Callable, sound: String = "select") -> Button:
	var b := Button.new()
	b.text = text
	if touch():
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func():
		if sound != "":
			Sfx.play(sound)
		cb.call())
	b.focus_entered.connect(func(): Sfx.play("blip", -10.0))
	b.mouse_entered.connect(func():
		if b.is_inside_tree() and b.focus_mode != Control.FOCUS_NONE:
			b.grab_focus())
	return b


## A small coloured square (team colours etc.).
static func swatch(col: Color, trim: Color, w: int = 10, h: int = 10) -> Control:
	var outer := ColorRect.new()
	outer.color = trim
	outer.custom_minimum_size = Vector2(w, h)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var inner := ColorRect.new()
	inner.color = col
	inner.position = Vector2(1, 1)
	inner.size = Vector2(w - 2, h - 2)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(inner)
	return outer


## Rating bar like "||||||....": n of 10 pips.
static func pips(v: int, n: int = 10) -> String:
	var k := clampi(int(round(v / 100.0 * n)), 0, n)
	return "|".repeat(k) + ".".repeat(n - k)


static func style_name(s: String, left_arm: bool = false) -> String:
	var n: String = {"pace": "Fast", "medium": "Medium", "off_spin": "Off spin", "leg_spin": "Leg spin"}.get(s, "-")
	if left_arm:   # (la) = left-arm, like (lh) for left-handed batters
		n = {"off_spin": "Spin", "leg_spin": "Wrist spin"}.get(s, n) + " (la)"
	return n


## A theme for menus: buttons with a highlighted focus state for pad/keyboard.
static func menu_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 12
	var normal := bevel(Color(0.07, 0.11, 0.24, 0.96), Color(0.28, 0.38, 0.68))
	var focus := bevel(FOCUS_BG, Color(1, 1, 0.85))
	focus.border_color = Color(1.0, 0.98, 0.8)
	focus.shadow_color = Color(0.5, 0.1, 0.0, 0.8)
	var hover := bevel(Color(0.18, 0.27, 0.52, 0.98), Color(0.6, 0.7, 1.0))
	var disabled := bevel(Color(0.08, 0.08, 0.12, 0.8), Color(0.2, 0.2, 0.3))
	for s in [normal, focus, hover, disabled]:
		s.content_margin_left = 8
		s.content_margin_right = 8
		s.content_margin_top = 7 if touch() else 3
		s.content_margin_bottom = 7 if touch() else 3
	for cls in ["Button", "OptionButton"]:
		t.set_stylebox("normal", cls, normal)
		t.set_stylebox("focus", cls, focus)
		t.set_stylebox("hover", cls, hover)
		t.set_stylebox("pressed", cls, focus)
		t.set_stylebox("hover_pressed", cls, focus)
		t.set_stylebox("disabled", cls, disabled)
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_focus_color", cls, FOCUS_TEXT)
		t.set_color("font_hover_color", cls, TEXT)
		t.set_color("font_pressed_color", cls, FOCUS_TEXT)
		t.set_color("font_hover_pressed_color", cls, FOCUS_TEXT)
		t.set_color("font_disabled_color", cls, Color(0.4, 0.4, 0.5))
		t.set_color("font_outline_color", cls, Color(0, 0, 0, 0.0))
		t.set_font_size("font_size", cls, 13 if touch() else 11)
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.9))
	t.set_constant("outline_size", "Label", 2)
	t.set_stylebox("panel", "PanelContainer", bevel())
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.12, 0.2, 0.8)
	t.set_stylebox("scroll", "VScrollBar", sb)
	var gr := StyleBoxFlat.new()
	gr.bg_color = ACCENT
	gr.set_content_margin_all(2)
	t.set_stylebox("grabber", "VScrollBar", gr)
	t.set_stylebox("grabber_highlight", "VScrollBar", gr)
	t.set_stylebox("grabber_pressed", "VScrollBar", gr)
	return t


static func full_rect(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0


## Centres control c on its parent with the given size.
static func center(c: Control, w: float, h: float, dy: float = 0.0) -> void:
	c.anchor_left = 0.5
	c.anchor_right = 0.5
	c.anchor_top = 0.5
	c.anchor_bottom = 0.5
	c.offset_left = -w * 0.5
	c.offset_right = w * 0.5
	c.offset_top = -h * 0.5 + dy
	c.offset_bottom = h * 0.5 + dy


## Grabs focus on the first focusable control under c (deferred).
static func focus_first(c: Node) -> void:
	var f := _find_focusable(c)
	if f:
		defer_focus(f)


static func _find_focusable(n: Node) -> Control:
	if n is Control and (n as Control).focus_mode != Control.FOCUS_NONE and (n as Control).visible \
			and n is BaseButton:
		return n
	for ch in n.get_children():
		var r := _find_focusable(ch)
		if r:
			return r
	return null


## Footer hint like "[Enter] Select   [Esc] Back" using the active device names.
static func nav_hint(extra: String = "") -> String:
	if touch():
		return ""        # you just tap things
	var s := "%s Select    %s Back" % [_k("ui_accept"), _k("ui_cancel")]
	if extra != "":
		s = extra + "    " + s
	return s


static func _k(action: String) -> String:
	return "[%s]" % Controls.name_of(action)


## Deferred grab_focus that is safe if the control left the tree meanwhile.
## Like defer_focus, but only after `secs` (pausing ignored), and not if the player already
## moved focus inside `scope` (default: c's parent). For screens that appear straight after
## gameplay, so a button mashed for the last ball can't instantly press the default button.
static func focus_after(c: Control, secs: float, scope: Node = null) -> void:
	# Weak refs: the screen may be freed before the timer fires (a captured freed object makes
	# Godot print "Lambda capture ... was freed" even though we check is_instance_valid).
	var wc: WeakRef = weakref(c)
	var ws: WeakRef = weakref(scope) if scope != null else null
	var cb := func():
		var c0 = wc.get_ref()
		if c0 == null or not (c0 as Control).is_inside_tree():
			return
		(c0 as Control).get_tree().create_timer(secs, true, false, true).timeout.connect(func():
			var c1 = wc.get_ref()
			if c1 == null or not (c1 as Control).is_inside_tree() or not (c1 as Control).is_visible_in_tree():
				return
			var ctl: Control = c1
			var sc = ws.get_ref() if ws != null else ctl.get_parent()
			var f := ctl.get_viewport().gui_get_focus_owner()
			if f == null or sc == null or not (sc as Node).is_ancestor_of(f):
				ctl.grab_focus())
	cb.call_deferred()


static func defer_focus(c: Control) -> void:
	var wc: WeakRef = weakref(c)
	var cb := func():
		var c0 = wc.get_ref()
		if c0 != null and (c0 as Control).is_inside_tree() and (c0 as Control).is_visible_in_tree():
			(c0 as Control).grab_focus()
	cb.call_deferred()


## A menu row "Name ............ < value >": the value sits right-aligned in its
## own label. Use set_value() to update it.
static func value_button(text: String, font_size: int = 10) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if touch():
		font_size += 1
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", font_size)
	var v := label("", font_size, CYAN, HORIZONTAL_ALIGNMENT_RIGHT)
	v.anchor_left = 0.35
	v.anchor_right = 1.0
	v.anchor_bottom = 1.0
	v.offset_right = -8
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_child(v)
	b.set_meta("val_lbl", v)
	b.gui_input.connect(func(ev: InputEvent):
		b.set_meta("tap_x", ev.position.x if ev is InputEventMouseButton else NAN))
	b.focus_entered.connect(func():
		v.add_theme_color_override("font_color", FOCUS_TEXT)
		v.add_theme_constant_override("outline_size", 0))
	b.focus_exited.connect(func():
		v.add_theme_color_override("font_color", CYAN)
		v.add_theme_constant_override("outline_size", 2))
	b.mouse_entered.connect(func():
		if b.is_inside_tree():
			b.grab_focus())
	return b


## Which way a press on a value row changes it: back for a tap or click on its "<", otherwise forward.
static func tap_dir(b: Button) -> int:
	var x: float = b.get_meta("tap_x", NAN)
	var v: Label = b.get_meta("val_lbl")
	var w := v.get_theme_font("font").get_string_size(v.text, HORIZONTAL_ALIGNMENT_LEFT, -1, v.get_theme_font_size("font_size")).x
	var start := v.position.x + v.size.x - w
	return -1 if not is_nan(x) and x > start - 12.0 and x < start + 16.0 else 1


static func set_value(b: Button, text: String) -> void:
	var v: Label = b.get_meta("val_lbl")
	v.text = "<  %s  >" % text


## Tiny pixel-art cricketer (about 14x26 px) in a team's colours, drawn at
## top-left position p. bob = small vertical offset for idle animation.
static func draw_player(ci: CanvasItem, p: Vector2, shirt: Color, trim: Color, bob: float = 0.0) -> void:
	var skin := Color(0.93, 0.74, 0.58)
	var pants := Color(0.94, 0.93, 0.88)
	var o := p + Vector2(0, bob)
	ci.draw_rect(Rect2(o + Vector2(4, 0), Vector2(6, 2)), trim)            # cap
	ci.draw_rect(Rect2(o + Vector2(9, 1), Vector2(3, 1)), trim)            # peak
	ci.draw_rect(Rect2(o + Vector2(4, 2), Vector2(6, 5)), skin)            # head
	ci.draw_rect(Rect2(o + Vector2(8, 4), Vector2(1, 1)), Color(0.1, 0.1, 0.1))
	ci.draw_rect(Rect2(o + Vector2(3, 7), Vector2(8, 8)), shirt)           # shirt
	ci.draw_rect(Rect2(o + Vector2(3, 7), Vector2(8, 1)), trim)            # collar
	ci.draw_rect(Rect2(o + Vector2(1, 8), Vector2(2, 6)), shirt)           # arm
	ci.draw_rect(Rect2(o + Vector2(11, 8), Vector2(2, 5)), shirt)
	ci.draw_rect(Rect2(o + Vector2(11, 13), Vector2(2, 2)), skin)          # hand
	ci.draw_rect(Rect2(o + Vector2(12, 4), Vector2(2, 10)), Color(0.85, 0.72, 0.45))  # bat blade
	ci.draw_rect(Rect2(o + Vector2(12, 14), Vector2(1, 2)), Color(0.3, 0.2, 0.1))    # handle
	ci.draw_rect(Rect2(p + Vector2(3, 15), Vector2(3, 9)), pants)          # legs (don't bob)
	ci.draw_rect(Rect2(p + Vector2(8, 15), Vector2(3, 9)), pants)
	ci.draw_rect(Rect2(p + Vector2(3, 24), Vector2(3, 2)), Color(0.2, 0.2, 0.2))
	ci.draw_rect(Rect2(p + Vector2(8, 24), Vector2(3, 2)), Color(0.2, 0.2, 0.2))
