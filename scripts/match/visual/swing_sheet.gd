extends Node3D
## Dev tool: contact sheets of the striker's shots as seen from the bowler-end
## camera (one row per shot, columns = moments around bat-ball contact), with a
## ball that arrives at the contact point on time. Also --bowl / --field rows.
##   DISPLAY=:55 godot --path . --rendering-driver opengl3 --audio-driver Dummy --fixed-fps 30 \
##     res://scripts/match/visual/swing_sheet.tscn -- --out=/tmp/swing [--fov=14] [--set=bat|bowl|field] [--left]
## --left shows the same shots by a left-hander.
const FieldBuilder = preload("res://scripts/match/field_builder.gd")
const Figure = preload("res://scripts/match/figure.gd")
const BallFx = preload("res://scripts/match/visual/ball_fx.gd")
const BP = preload("res://scripts/core/ball_physics.gd")

const BAT_ROWS := [
	["stance", "none", 0.0, false], ["drive", "attack", 0.0, false], ["lofted", "attack", 8.0, true],
	["cover", "attack", -35.0, false], ["pull", "attack", 85.0, true], ["cut", "attack", -85.0, false],
	["glance", "attack", 150.0, false], ["latecut", "attack", -145.0, false], ["defend", "defend", 0.0, false],
	["leave", "leave", 0.0, false],
]
const COLS := [0.1, 0.35, 0.47, 0.55, 0.6, 0.68, 0.8, 1.05]   # contact at 0.55
# [name, spin, camera ("end" = behind the bowler, "side")]
const BOWL_ROWS := [["pace_end", false, "end"], ["pace_side", false, "side"], ["spin_end", true, "end"],
	["spin_side", true, "side"]]
const PACE_COLS := [0.5, 1.0, 1.15, 1.3, 1.45, 1.52, 1.62, 1.85]
const SPIN_COLS := [0.2, 0.45, 0.6, 0.72, 0.85, 0.92, 1.02, 1.25]
const FIELD_ROWS := [["ready"], ["pickup"], ["throw"], ["dive_l"], ["dive_f"], ["catch_hi"], ["celebrate"],
	["appeal"], ["keeper"], ["ump_out"], ["ump_four"], ["ump_six"], ["ump_wide"]]
const FIELD_COLS := [0.1, 0.3, 0.42, 0.55, 0.7, 0.9, 1.2, 1.6]
var out := OS.get_user_data_dir().path_join("swing_sheet")   # --out= to change
var fov := 14.0
var set_name := "bat"
var hand := 1.0        # -1 with --left
var cam: Camera3D
var ball: MeshInstance3D
var fig: Node3D
var keeper: Node3D
var row := 0
var t := 0.0
var col := 0
var sheet: Image
var crop := Vector2i(110, 100)
var scale_k := 2
var rows: Array = []
var _swung := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--fov="):
			fov = float(a.substr(6))
		elif a.begins_with("--set="):
			set_name = a.substr(6)
		elif a == "--left":
			hand = -1.0
	DirAccess.make_dir_recursive_absolute(out)
	FieldBuilder.build(self)
	rows = BAT_ROWS
	if set_name == "bowl":
		rows = BOWL_ROWS
	elif set_name == "field":
		rows = FIELD_ROWS
	cam = Camera3D.new()
	add_child(cam)
	cam.position = Vector3(-0.25, 5.9, 22.0)
	cam.fov = fov
	cam.look_at(Vector3(0.15, 0.6, -5.5))
	ball = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.036
	sm.height = 0.072
	ball.mesh = sm
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.75, 0.05, 0.08)
	ball.material_override = bm
	add_child(ball)
	var fx := BallFx.new()
	fx.ball = ball
	add_child(fx)
	keeper = Figure.new()
	add_child(keeper)
	keeper.setup(Figure.Role.KEEPER, Color(0.7, 0.12, 0.14), Color(0.96, 0.96, 0.96))
	keeper.position = Vector3(0.15, 0, -BP.STUMPS_Z - 10.0)
	keeper.look_toward(Vector3(0, 0, 10))
	sheet = Image.create(crop.x * scale_k * COLS.size(), crop.y * scale_k * rows.size(), false, Image.FORMAT_RGBA8)
	_start_row()


func _start_row() -> void:
	if set_name != "bat":
		_start_row2()
		return
	if fig != null:
		fig.queue_free()
	fig = Figure.new()
	add_child(fig)
	fig.setup(Figure.Role.BATTER, Color(0.12, 0.27, 0.62), Color(0.95, 0.80, 0.20))
	fig.left_handed = hand < 0.0
	fig.position = Vector3(0.3 * hand, 0, -BP.CREASE_Z + 0.15)
	fig.look_toward(Vector3(0.3 * hand, 0, 10))
	t = 0.0
	col = 0
	_swung = false


func _ball_at(tt: float, ang: float, loft: bool, hit: bool) -> Vector3:
	var c := Vector3(-0.05 * hand, 0.5, BP.CONTACT_Z)
	if tt <= 0.55 or not hit:
		return Vector3(-0.15, 1.0, 9.0).lerp(c, clampf(tt / 0.55, 0.0, 2.0)) if tt <= 0.55 else c + Vector3(0, 0, -(tt - 0.55) * 30.0)
	var r := deg_to_rad(ang)
	var d := Vector3(sin(r), 0.35 if loft else 0.02, cos(r))
	return c + d * (tt - 0.55) * 25.0


var _actor: Node3D
var _fired := false


func _start_row2() -> void:
	if fig != null:
		fig.queue_free()
	fig = Figure.new()
	add_child(fig)
	var spec: Array = rows[row]
	var nm: String = spec[0]
	t = 0.0
	col = 0
	_fired = false
	if set_name == "bowl":
		fig.setup(Figure.Role.FIELDER, Color(0.70, 0.12, 0.14), Color(0.96, 0.96, 0.96))
		var spin: bool = spec[1]
		fig.position = Vector3(-0.75, 0, BP.STUMPS_Z + (4.0 if spin else 9.5))
		fig.look_toward(Vector3(-0.3, 0, -10))
		var rt := 0.85 if spin else 1.45
		fig.speed = (BP.STUMPS_Z + 9.5 - BP.CREASE_Z) / rt if rt > 1.0 else 6.0
		fig.set_target(Vector3(-0.55, 0, BP.CREASE_Z + 0.3))
		ball.visible = false
		return
	var role := Figure.Role.FIELDER
	if nm == "keeper":
		role = Figure.Role.KEEPER
	elif nm.begins_with("ump"):
		role = Figure.Role.UMPIRE
	fig.setup(role, Color(0.70, 0.12, 0.14), Color(0.96, 0.96, 0.96))
	fig.position = Vector3(10, 0, 30)
	fig.look_toward(Vector3(10, 0, 40))
	if nm == "ready":
		fig.set_ready(true)
	cam.position = Vector3(10 + 8.0, 1.6, 30 + 10.0)
	cam.fov = 30
	cam.look_at(Vector3(10, 0.8, 30))


func _process2(delta: float) -> void:
	var spec: Array = rows[row]
	var nm: String = spec[0]
	t += delta
	var cols: Array = FIELD_COLS
	if set_name == "bowl":
		var spin: bool = spec[1]
		var rt := 0.85 if spin else 1.45
		cols = SPIN_COLS if spin else PACE_COLS
		if not _fired and t >= rt:
			_fired = true
			fig.play_bowl()
			fig.speed = 4.0
			fig.set_target(Vector3(-2.2, 0, 5.5))
		var fp := fig.position
		if spec[2] == "end":
			cam.position = Vector3(-0.25, 5.9, 22.0)
			cam.fov = 40
			cam.look_at(Vector3(0.15, 0.6, -5.5))
		else:
			cam.position = Vector3(fp.x - 16.0, 1.4, fp.z - 2.0)
			cam.fov = 30
			cam.look_at(Vector3(fp.x, 1.1, fp.z))
	else:
		if not _fired and t >= 0.2:
			_fired = true
			match nm:
				"pickup":
					if fig.has_method("play_pickup"):
						fig.play_pickup()
				"throw": fig.play_throw()
				"dive_l": fig.play_dive(1.0)
				"dive_f": fig.play_dive(0.0)
				"catch_hi":
					if fig.has_method("play_catch"):
						fig.play_catch(Vector3(10.2, 2.1, 30.6))
				"celebrate": fig.celebrate()
				"appeal": fig.appeal()
				"keeper":
					if fig.has_method("play_catch"):
						fig.play_catch(Vector3(10.35, 0.6, 30.5))
				"ump_out": fig.signal_call("out")
				"ump_four": fig.signal_call("four")
				"ump_six": fig.signal_call("six")
				"ump_wide": fig.signal_call("wide")
	if col < cols.size() and t >= cols[col]:
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var c := cam.unproject_position(fig.position + Vector3(0, 0.9, 0))
		var r := Rect2i(clampi(int(c.x) - crop.x / 2, 0, 640 - crop.x), clampi(int(c.y) - crop.y / 2, 0, 360 - crop.y), crop.x, crop.y)
		var sub := img.get_region(r)
		sub.convert(Image.FORMAT_RGBA8)
		sub.resize(crop.x * scale_k, crop.y * scale_k, Image.INTERPOLATE_NEAREST)
		sheet.blit_rect(sub, Rect2i(Vector2i.ZERO, sub.get_size()), Vector2i(col * crop.x * scale_k, row * crop.y * scale_k))
		col += 1
		if col >= cols.size():
			row += 1
			if row >= rows.size():
				sheet.save_png("%s/sheet_%s.png" % [out, set_name])
				print("SHEET saved ", out)
				get_tree().quit()
				return
			_start_row()


func _process(delta: float) -> void:
	if row >= rows.size():
		return
	if set_name != "bat":
		_process2(delta)
		return
	var spec: Array = rows[row]
	var kind: String = spec[1]
	if t == 0.0:
		fig.backlift(kind != "none")
	t += delta
	if not _swung and t >= 0.25 and kind != "none":
		_swung = true
		fig.play_swing(kind, spec[2] * hand, spec[3], 0.3)
		fig.backlift(false)
	if _swung and t >= 0.55 and t - delta < 0.55 and kind == "attack":
		fig.shot_result(spec[2] * hand, spec[3])
	ball.position = _ball_at(t, spec[2] * hand, spec[3], kind == "attack" or kind == "defend")
	if col < COLS.size() and t >= COLS[col]:
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var c := cam.unproject_position(Vector3(0.2 * hand, 0.9, -BP.CREASE_Z))
		var r := Rect2i(int(c.x) - crop.x / 2, int(c.y) - crop.y / 2 - 6, crop.x, crop.y)
		var sub := img.get_region(r)
		sub.convert(Image.FORMAT_RGBA8)
		sub.resize(crop.x * scale_k, crop.y * scale_k, Image.INTERPOLATE_NEAREST)
		sheet.blit_rect(sub, Rect2i(Vector2i.ZERO, sub.get_size()), Vector2i(col * crop.x * scale_k, row * crop.y * scale_k))
		col += 1
		if col >= COLS.size():
			row += 1
			if row >= rows.size():
				sheet.save_png("%s/sheet_%s.png" % [out, set_name])
				print("SHEET saved ", out)
				get_tree().quit()
				return
			_start_row()
