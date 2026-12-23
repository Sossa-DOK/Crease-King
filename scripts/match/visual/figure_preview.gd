extends Node3D
## Dev-only preview: lines up figures in various poses on the real ground and
## saves screenshots. Run:
## DISPLAY=:55 godot --path . --rendering-driver opengl3 --audio-driver Dummy res://scripts/match/visual/figure_preview.tscn -- --out=/tmp/fig
## Options: --motion=run (film strip of one action), --delivery [--cam=x,y,z,lx,ly,lz,fov] (the delivery view).
const FieldBuilder = preload("res://scripts/match/field_builder.gd")
const Figure = preload("res://scripts/match/figure.gd")
const CameraRig = preload("res://scripts/match/camera_rig.gd")
const BallFx = preload("res://scripts/match/visual/ball_fx.gd")
var ball: MeshInstance3D

var figs := []
var cam: Camera3D
var t := 0.0
var shot := 0
var out := OS.get_user_data_dir().path_join("fig_preview")   # --out= to change


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--motion="):
			_motion_setup(a.substr(9))
			return
		if a == "--delivery":
			_delivery_setup()
			return
	FieldBuilder.build(self)
	FieldBuilder.cheer(self, 5.0)
	var specs := [
		[Figure.Role.BATTER, "stance"], [Figure.Role.BATTER, "attack"], [Figure.Role.BATTER, "defend"],
		[Figure.Role.FIELDER, "bowl"], [Figure.Role.KEEPER, "idle"], [Figure.Role.FIELDER, "ready"],
		[Figure.Role.FIELDER, "run"], [Figure.Role.FIELDER, "throw"], [Figure.Role.FIELDER, "dive"],
		[Figure.Role.FIELDER, "appeal"], [Figure.Role.UMPIRE, "out"], [Figure.Role.FIELDER, "celebrate"],
	]
	for i in specs.size():
		var f := Figure.new()
		add_child(f)
		var r: int = specs[i][0]
		var col := Color(0.12, 0.27, 0.62) if r == Figure.Role.BATTER else Color(0.70, 0.12, 0.14)
		var tr := Color(0.95, 0.80, 0.20) if r == Figure.Role.BATTER else Color(0.96, 0.96, 0.96)
		f.setup(r, col, tr, Color(0.85, 0.66, 0.5))
		f.force_stance = r == Figure.Role.BATTER
		f.position = Vector3(-6.6 + i * 1.2, 0, 30)
		f.look_toward(f.position + Vector3(0, 0, 1))
		if specs[i][1] == "run":
			f.speed = 6.0
			f.set_target(f.position + Vector3(200, 0, 0))
		figs.append([f, specs[i][1]])
	ball = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08
	sm.height = 0.16
	ball.mesh = sm
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.75, 0.05, 0.08)
	ball.material_override = bm
	add_child(ball)
	ball.position = Vector3(-8, 1.5, 34)
	var fx := BallFx.new()
	fx.ball = ball
	add_child(fx)
	cam = Camera3D.new()
	cam.fov = 40
	add_child(cam)
	cam.position = Vector3(0, 2.0, 42.0)
	cam.fov = 26
	for a in OS.get_cmdline_user_args():
		if a == "--side":
			cam.position = Vector3(-14, 1.6, 31.5)
			cam.fov = 30
		if a == "--bat":
			cam.position = Vector3(-6.6 + 1.2, 1.2, 33.5)
			cam.fov = 40
	cam.look_at(Vector3(0, 0.9, 30) if cam.position.x > -10 else Vector3(-4, 0.9, 30))
	if cam.position.z < 34:
		cam.look_at(Vector3(-6.6 + 1.2, 0.9, 30))


# ---------------------------------------------------------------- --delivery
# The match's delivery view (long-lens camera behind the bowler) with the near
# umpire, non-striker, striker, keeper and a bowler running in, at the match's
# positions. Options: --keeper_x=0.15 --ns_x=2.6 --ump_x=0.9 --spin --time=evening
var _dmode := false
var _bowler: Node3D
var _ump: Node3D


func _delivery_setup() -> void:
	_dmode = true
	var kx := 0.15
	var nsx := 2.6
	var ux := 1.3
	var spin := false
	var tod := "day"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--keeper_x="):
			kx = float(a.substr(11))
		elif a.begins_with("--ns_x="):
			nsx = float(a.substr(7))
		elif a.begins_with("--ump_x="):
			ux = float(a.substr(8))
		elif a == "--spin":
			spin = true
		elif a.begins_with("--time="):
			tod = a.substr(7)
	FieldBuilder.build(self)
	FieldBuilder.set_time_of_day(self, tod)
	var home := Color(0.12, 0.27, 0.62)
	var away := Color(0.70, 0.12, 0.14)
	var striker := _dfig(Figure.Role.BATTER, home, Color(0.95, 0.8, 0.2), Vector3(0.3, 0, -8.79), Vector3(0, 0, 1))
	striker.force_stance = true
	_dfig(Figure.Role.BATTER, home, Color(0.95, 0.8, 0.2), Vector3(nsx, 0, 7.94), Vector3(nsx, 0, -10) - Vector3(nsx, 0, 7.94))
	_dfig(Figure.Role.KEEPER, away, Color.WHITE, Vector3(kx, 0, -10.06 - (0.9 if spin else 10.0)), Vector3(0, 0, 1))
	_ump = _dfig(Figure.Role.UMPIRE, Color.WHITE, Color.BLACK, Vector3(ux, 0, 12.66), Vector3(0, 0, -1))
	_ump.ump_watch_force = true
	_dfig(Figure.Role.UMPIRE, Color.WHITE, Color.BLACK, Vector3(24, 0, -10.06), Vector3(-1, 0, 0))
	_bowler = _dfig(Figure.Role.FIELDER, away, Color.WHITE, Vector3(-0.75, 0, 10.06 + (4.0 if spin else 9.5)), Vector3(0, 0, -1))
	_bowler.speed = 3.9 if spin else 6.5
	_bowler.set_target(Vector3(-0.55, 0, 9.14))
	for fp in [Vector3(-14, 0, -18), Vector3(16, 0, 2), Vector3(-25, 0, 20), Vector3(-6, 0, -26), Vector3(28, 0, -30)]:
		_dfig(Figure.Role.FIELDER, away, Color.WHITE, fp, Vector3(0, 0, -10) - fp).set_ready(true)
	cam = Camera3D.new()
	add_child(cam)
	cam.position = CameraRig.BOWL_POS
	cam.fov = CameraRig.BOWL_FOV
	cam.look_at(CameraRig.BOWL_LOOK)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cam="):   # try other framings: position, look-at point, field of view
			var c := a.substr(6).split_floats(",")
			cam.position = Vector3(c[0], c[1], c[2])
			cam.fov = c[6]
			cam.look_at(Vector3(c[3], c[4], c[5]))
	ball = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08
	sm.height = 0.16
	ball.mesh = sm
	ball.material_override = Figure.mat(Color(0.75, 0.05, 0.08))
	add_child(ball)
	ball.position = Vector3(0.0, 1.2, 0.0)
	var fx := BallFx.new()
	fx.ball = ball
	add_child(fx)
	if "--dwide" in OS.get_cmdline_user_args():   # whole ground incl. the floodlight towers
		cam.position = Vector3(30.0, 28.0, 75.0)
		cam.fov = 60
		cam.look_at(Vector3(0, 8.0, -10.0))
	if "--dside" in OS.get_cmdline_user_args():   # side-on look at the near umpire + non-striker
		cam.position = Vector3(-9.0, 1.4, 10.5)
		cam.fov = 30
		cam.look_at(Vector3(1.5, 0.9, 10.5))


func _dfig(r: int, c: Color, tr: Color, p: Vector3, face: Vector3) -> Node3D:
	var f := Figure.new()
	add_child(f)
	f.setup(r, c, tr, Color(0.85, 0.66, 0.5))
	f.position = p
	f.look_toward(p + face)
	return f


func _delivery_process(delta: float) -> void:
	t += delta
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--signal=") and t >= 0.1 and t - delta < 0.1:
			_ump.ump_watch_force = false
			_ump.signal_call(a.substr(9))
	var times := [0.25, 0.8, 1.25]
	if shot < times.size() and t >= times[shot]:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/delivery_%d.png" % [out, shot])
		shot += 1
		if shot >= times.size():
			print("DELIVERY draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			get_tree().quit()


# ---------------------------------------------------------------- --motion=
# Film strip of one action, side-on, 12 frames 1/15 s apart (run with --fixed-fps 60):
# walk, jog, run, bat_run, stop, throw, dive, celebrate, pickup.
var _motion := ""
var _strip: Image
var _mt := 0.0


func _motion_setup(kind: String) -> void:
	_motion = kind
	FieldBuilder.build(self)
	var bat := kind == "bat_run"
	var f := _dfig(Figure.Role.BATTER if bat else Figure.Role.FIELDER, Color(0.12, 0.27, 0.62) if bat else Color(0.70, 0.12, 0.14),
		Color(0.95, 0.8, 0.2) if bat else Color.WHITE, Vector3(-8, 0, 25), Vector3(1, 0, 0))
	f.speed = {"walk": 1.4, "jog": 3.2}.get(kind, 6.5)
	if kind in ["walk", "jog", "run", "bat_run", "stop"]:
		f.set_target(f.position + Vector3(6.5 if kind in ["bat_run", "stop"] else 40.0, 0, 0))
	figs = [f]
	cam = Camera3D.new()
	add_child(cam)
	cam.fov = 26


func _motion_process(delta: float) -> void:
	_mt += delta
	var f: Node3D = figs[0]
	cam.position = Vector3(f.position.x, 1.5, f.position.z + 7.0)
	cam.look_at(Vector3(f.position.x, 1.0, f.position.z))
	if _mt >= 0.5 and _mt - delta < 0.5:
		match _motion:
			"throw": f.play_throw()
			"dive": f.play_dive()
			"celebrate": f.celebrate()
			"pickup": f.play_pickup()
	if _mt < 0.5 + shot / 15.0:
		return
	var i := shot
	shot += 1
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if _strip == null:
		_strip = Image.create(6 * 200, 2 * 330, false, img.get_format())
	_strip.blit_rect(img, Rect2i(220, 20, 200, 330), Vector2i((i % 6) * 200, (i / 6) * 330))
	if i == 11:
		_strip.save_png("%s/motion_%s.png" % [out, _motion])
		get_tree().quit()


func _process(delta: float) -> void:
	if _motion != "":
		if shot < 12:
			_motion_process(delta)
		return
	if _dmode:
		_delivery_process(delta)
		return
	t += delta
	ball.position = Vector3(-8 + t * 25.0, 1.5 + sin(t * 4.0) * 0.8, 34)
	var phase_times := [0.3, 0.42, 0.55, 0.9]
	if shot < phase_times.size() and t >= 0.25:
		pass
	# trigger actions once at t = 0.2
	if t >= 0.2 and t - delta < 0.2:
		for e in figs:
			var f = e[0]
			match e[1]:
				"attack": f.play_swing("attack")
				"defend": f.play_swing("defend")
				"bowl": f.play_bowl()
				"ready": f.set_ready(true)
				"throw": f.play_throw()
				"dive": f.play_dive()
				"appeal": f.appeal()
				"out": f.signal_call("out")
				"celebrate": f.celebrate()
	var times := [0.15, 0.3, 0.36, 0.42, 0.55, 0.8]
	if shot < times.size() and t >= times[shot]:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/pose_%d.png" % [out, shot])
		shot += 1
		if shot >= times.size():
			get_tree().quit()
