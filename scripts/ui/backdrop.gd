extends Control
## Animated procedural backdrop for the menus: a dusk sky in hard colour bands,
## stadium stands with twinkling crowd, floodlight towers, a striped outfield in
## perspective and a ball arcing across the sky. Pure _draw(), no assets.

var t := 0.0
var mood := 0          # 0 = dusk (title), 1 = day (setup), 2 = night (result)
var dim := 0.0         # extra darkening 0..1 for busy screens
var _stars: Array = []
var _crowd: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var r := RandomNumberGenerator.new()
	r.seed = 1997
	for i in 40:
		_stars.append(Vector3(r.randf(), r.randf() * 0.35, r.randf() * TAU))
	for i in 220:
		_crowd.append(Vector3(r.randf(), r.randf(), r.randf()))


func _process(delta: float) -> void:
	t += delta
	queue_redraw()


func _sky_cols() -> Array:
	match mood:
		1:
			return [Color(0.25, 0.45, 0.85), Color(0.35, 0.58, 0.92), Color(0.5, 0.7, 0.95), Color(0.68, 0.82, 0.97)]
		2:
			return [Color(0.01, 0.02, 0.07), Color(0.03, 0.04, 0.12), Color(0.05, 0.07, 0.18), Color(0.09, 0.1, 0.24)]
	return [Color(0.08, 0.05, 0.22), Color(0.28, 0.10, 0.35), Color(0.70, 0.25, 0.30), Color(0.98, 0.55, 0.25)]


func _draw() -> void:
	var w := size.x
	var h := size.y
	var horizon := h * 0.52
	# Sky in hard bands (retro gradient).
	var cols := _sky_cols()
	var bands := 12
	for i in bands:
		var f := float(i) / (bands - 1)
		var idx := minf(f * (cols.size() - 1), cols.size() - 1.001)
		var c: Color = (cols[int(idx)] as Color).lerp(cols[int(idx) + 1], idx - int(idx))
		draw_rect(Rect2(0, horizon * i / bands, w, horizon / bands + 1), c)
	if mood != 1:
		for s in _stars:
			var a := 0.4 + 0.4 * sin(t * 2.0 + s.z)
			draw_rect(Rect2(s.x * w, s.y * h, 1, 1), Color(1, 1, 0.9, a * (1.0 if mood == 2 else 0.6)))
	# Setting sun / moon
	if mood == 0:
		var sc := Vector2(w * 0.72, horizon - 18)
		for k in 6:
			draw_circle(sc, 30.0 - k * 4, Color(1.0, 0.6 + k * 0.06, 0.25 + k * 0.05, 0.25 + k * 0.12))
	elif mood == 2:
		# Top-left corner: clear of the result screen's title and highlight strip (which widens with long names).
		draw_circle(Vector2(w * 0.07, h * 0.075), 9, Color(0.95, 0.95, 0.85))
		draw_circle(Vector2(w * 0.07 + 4, h * 0.075 - 2), 8, _sky_cols()[0])
	# Stands: stepped silhouette with crowd specks.
	var stand_top := horizon - 34
	var stand_col := Color(0.12, 0.10, 0.18) if mood != 1 else Color(0.32, 0.30, 0.38)
	var pts := PackedVector2Array()
	pts.append(Vector2(0, horizon))
	var steps := 16
	for i in steps + 1:
		var x := w * i / steps
		var y := stand_top + 10 * sin(i * 0.9) + (8 if i % 3 == 0 else 0)
		pts.append(Vector2(x, y))
	pts.append(Vector2(w, horizon))
	draw_colored_polygon(pts, stand_col)
	for c in _crowd:
		var x: float = c.x * w
		var y: float = lerpf(stand_top + 12, horizon - 3, c.y)
		var flick := sin(t * (3.0 + c.z * 5.0) + c.z * 40.0) > 0.6
		var cc := Color.from_hsv(c.z, 0.5, 0.9 if flick else 0.55, 0.9)
		draw_rect(Rect2(x, y - (1 if flick else 0), 2, 2), cc)
	# Floodlight towers
	for fx in [0.08, 0.36, 0.64, 0.92]:
		var x: float = w * fx
		draw_rect(Rect2(x - 1, stand_top - 52, 3, 60), Color(0.08, 0.08, 0.1))
		var head := Rect2(x - 9, stand_top - 62, 19, 10)
		draw_rect(head, Color(0.15, 0.15, 0.18))
		var on := mood != 1
		for k in 4:
			var lc := Color(1, 1, 0.8) if on else Color(0.5, 0.5, 0.5)
			draw_rect(Rect2(head.position.x + 2 + k * 4, head.position.y + 2, 3, 3), lc)
			draw_rect(Rect2(head.position.x + 2 + k * 4, head.position.y + 6, 3, 3), lc)
		if on:
			var glow := 0.10 + 0.03 * sin(t * 1.7 + fx * 10.0)
			draw_circle(head.get_center(), 22, Color(1, 1, 0.8, glow))
	# Outfield: perspective stripes converging to a vanishing point.
	var ground_cols := [Color(0.10, 0.42, 0.16), Color(0.13, 0.50, 0.20)]
	if mood == 2:
		ground_cols = [Color(0.07, 0.30, 0.13), Color(0.09, 0.36, 0.16)]
	draw_rect(Rect2(0, horizon, w, h - horizon), ground_cols[0])
	var vp := Vector2(w * 0.5, horizon - 60)
	var n := 14
	var scroll := fmod(t * 0.15, 2.0)
	for i in range(-n, n + 1, 2):
		var x0 := w * 0.5 + (i + scroll) * w / n * 1.6
		var x1 := w * 0.5 + (i + 1 + scroll) * w / n * 1.6
		var a0 := vp.lerp(Vector2(x0, h), (horizon - vp.y) / (h - vp.y))
		var a1 := vp.lerp(Vector2(x1, h), (horizon - vp.y) / (h - vp.y))
		draw_colored_polygon(PackedVector2Array([a0, a1, Vector2(x1, h), Vector2(x0, h)]), ground_cols[1])
	# Boundary rope
	draw_line(Vector2(0, horizon + 5), Vector2(w, horizon + 5), Color(0.95, 0.95, 0.95, 0.7), 1.0)
	# Pitch strip in perspective with creases and stumps.
	var p_top := horizon + 18
	var p_bot := h + 10
	var pitch := PackedVector2Array([Vector2(w * 0.5 - 9, p_top), Vector2(w * 0.5 + 9, p_top),
		Vector2(w * 0.5 + 48, p_bot), Vector2(w * 0.5 - 48, p_bot)])
	draw_colored_polygon(pitch, Color(0.74, 0.66, 0.44))
	draw_line(Vector2(w * 0.5 - 14, p_top + 6), Vector2(w * 0.5 + 14, p_top + 6), Color(1, 1, 1, 0.8), 1.0)
	draw_line(Vector2(w * 0.5 - 52, h - 26), Vector2(w * 0.5 + 52, h - 26), Color(1, 1, 1, 0.8), 1.0)
	for k in 3:
		draw_rect(Rect2(w * 0.5 - 3 + k * 2.5, p_top - 4, 1, 9), Color(0.95, 0.9, 0.75))
		draw_rect(Rect2(w * 0.5 - 9 + k * 8, h - 50, 2, 24), Color(0.95, 0.9, 0.75))
	# A ball arcing across the sky every few seconds, with a pixel trail.
	var cycle := fmod(t, 5.5) / 3.2
	if cycle <= 1.0:
		for k in 8:
			var u := cycle - k * 0.02
			if u < 0.0:
				continue
			var bx := lerpf(w * 0.5, w * 1.05, u)
			var by := lerpf(h - 40, horizon - 10, u) - sin(u * PI) * h * 0.55
			var sz := 3.0 - k * 0.3
			draw_rect(Rect2(bx - sz * 0.5, by - sz * 0.5, sz, sz), Color(0.9, 0.15, 0.1, 1.0 - k * 0.12))
	# Dim layer + scanlines for the CRT feel.
	if dim > 0.0:
		draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, dim))
	for y in range(0, int(h), 3):
		draw_rect(Rect2(0, y, w, 1), Color(0, 0, 0, 0.12))
