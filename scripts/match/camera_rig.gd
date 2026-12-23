extends Node3D
## Match cameras: a slightly high "behind the bowler" view for deliveries, a
## smooth high follow camera for the ball in play (optionally keeping a chasing
## fielder in frame), and a slowly orbiting wide establishing shot.
## Motion uses critically-damped springs so cuts between modes glide.

var cam: Camera3D
var _look := Vector3.ZERO
var _pos_v := Vector3.ZERO
var _look_v := Vector3.ZERO
var _fov_v := 0.0
var _prev_target := Vector3.INF
var _ball_vel := Vector3.ZERO
var _orbit := 0.0
var _shake := 0.0
var _t := 0.0
var _cut := false
var _side := 1.0  # which side the follow camera swings round on for straight hits
var _mode := ""   # last framing used: "bowler", "follow", "wide", "close"

# Delivery view: a long-lens camera well behind the bowler's end (TV style).
# The long lens flattens perspective, so the striker reads clearly (~65 px
# tall at 640x360, head ~y110, feet ~y178: below the HUD's banner/tip strip
# at the top centre) while the near-end figures (non-striker, umpire, bowler
# at the crease) are only ~1.5x that size instead of 2-3x. The pitch runs up
# the middle of the frame from the bowler's stumps (~y330) to the striker; the
# bowler enters from the bottom halfway through the run-up and lets go just
# below the batter's feet, so the ball is followed all the way to the bat.
# (Pass 2: was (-0.25, 5.9, 22) / (0.15, 0.6, -5.5) / 20 deg: the
# non-striker drew the eye at 2x the striker's size and the near end was cut off.)
const BOWL_POS := Vector3(-0.3, 7.0, 42.0)
const BOWL_LOOK := Vector3(0.1, 0.6, -4.0)
const BOWL_FOV := 10.8


func _init() -> void:
	cam = Camera3D.new()
	cam.fov = 34.0
	cam.near = 0.15
	cam.far = 800.0
	add_child(cam)
	cam.position = Vector3(cos(2.1) * 58.0, 13.0, sin(2.1) * 58.0)
	cam.fov = 50.0
	_look = Vector3(0, 1.0, 0)
	cam.transform = Transform3D(Basis.looking_at(_look - cam.position, Vector3.UP), cam.position)


func _process(delta: float) -> void:
	_t += delta
	_shake = maxf(0.0, _shake - delta * 2.5)
	if OS.has_environment("PERFDBG") and int(_t) != int(_t - delta):
		print("PERFDBG draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			" objs ", Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			" prims ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			" nodes ", Performance.get_monitor(Performance.OBJECT_NODE_COUNT), " fps ", Engine.get_frames_per_second())


## Small camera shake (e.g. stumps shattered, ball hits the rope). 0..1
func shake(amount: float = 0.5) -> void:
	_shake = maxf(_shake, amount)


func bowler_view(delta: float) -> void:
	_prev_target = Vector3.INF
	_mode = "bowler"
	_to(BOWL_POS, BOWL_LOOK, BOWL_FOV, delta, 7.0)


## Follow the ball; `focus` (optional) is a second point to keep in frame,
## e.g. the fielder chasing it.
func follow(delta: float, target: Vector3, focus: Vector3 = Vector3.INF) -> void:
	if _mode == "close":
		# leaving a close-up: hard cut (a glide would sweep across empty grass)
		_cut = true
		_prev_target = Vector3.INF
	_mode = "follow"
	var t := Vector3(target.x, 0, target.z)
	if _prev_target != Vector3.INF and delta > 0.0:
		var v := (t - _prev_target) / delta
		_ball_vel = _ball_vel.lerp(v, clampf(delta * 6.0, 0.0, 1.0))
	else:
		_ball_vel = Vector3.ZERO
	_prev_target = t
	var lead := _ball_vel * 0.35
	if lead.length() > 9.0:
		lead = lead.normalized() * 9.0
	var look := t + lead
	var spread := 0.0
	if focus != Vector3.INF:
		var f := Vector3(focus.x, 0, focus.z)
		spread = f.distance_to(t)
		look = look.lerp((t + f) * 0.5, clampf(spread / 30.0, 0.0, 0.5))
	# Keep a skied ball in frame: aim part-way up to it and pull back a little.
	var bh := clampf(target.y, 0.0, 40.0)
	look.y = 0.5 + bh * 0.55
	var rho := Vector2(look.x, look.z).length()
	if rho > 58.0:   # don't chase the ball out over the stands
		look.x *= 58.0 / rho
		look.z *= 58.0 / rho
		rho = 58.0
	var h := 7.5 + rho * 0.11 + spread * 0.22 + bh * 0.2
	var back := 18.0 + rho * 0.1 + spread * 0.35 + bh * 0.35
	# Sit on the bowler's-end side, swung a little toward the ball's side...
	var dir := Vector3(clampf(look.x / 60.0, -1.0, 1.0) * 0.4, 0, 1.0).normalized()
	# ...but once the ball is out in the deep, come round to the field side of
	# it, looking out toward the rope. (Sitting on the +z side used to put the
	# camera inside the stands / behind the sight screen for straight hits.)
	if rho > 1.0:
		var inward := Vector3(-look.x, 0, -look.z) / rho
		var u := smoothstep(22.0, 46.0, rho) * clampf(0.5 + 0.5 * inward.dot(-dir) * 1.6, 0.0, 1.0)
		# rotate round in the horizontal plane (a straight lerp would pass
		# through zero for straight hits); come round on the ball's side
		if absf(look.x) > 3.0:
			_side = signf(look.x)
		var a0 := atan2(dir.x, dir.z)
		var da := wrapf(atan2(inward.x, inward.z) - a0, -PI, PI)
		if absf(da) > 2.6:
			da = absf(da) * _side
		var a := a0 + da * u
		dir = Vector3(sin(a), 0, cos(a))
	var p := look + dir * back + Vector3(0, h, 0)
	var pr := Vector2(p.x, p.z).length()
	if pr > 57.0:   # never inside the stands
		p.x *= 57.0 / pr
		p.z *= 57.0 / pr
	var fov := clampf(42.0 + spread * 0.2, 42.0, 54.0)
	_to(p, look, fov, delta, 3.2)


func wide(delta: float) -> void:
	_prev_target = Vector3.INF
	if _mode == "close":
		_cut = true
	_mode = "wide"
	_orbit += delta * 0.05
	var a := 2.1 + sin(_orbit) * 0.5
	var p := Vector3(cos(a) * 58.0, 13.0, sin(a) * 58.0)
	_to(p, Vector3(0, 1.0, 0), 50.0, delta, 2.0)


## Low close-up on a point (e.g. the batter after a wicket, a celebrating
## bowler). `from_dir` is the horizontal direction the camera sits in.
func close_up(delta: float, focus: Vector3, from_dir: Vector3 = Vector3(0.6, 0, 1)) -> void:
	_prev_target = Vector3.INF
	var d := Vector3(from_dir.x, 0, from_dir.z)
	d = d.normalized() if d.length() > 0.01 else Vector3(0, 0, 1)
	# Frame the whole figure in the lower half of the screen (feet ~88 %, raised
	# hands ~42 % from the top) so the HUD banner across the upper third never
	# hides the head: 9 m away at 32 deg FOV shows ~5.2 m of height.
	var look := Vector3(focus.x, 1.9, focus.z)
	var p := look + d * 9.0 + Vector3(0, 0.35, 0)
	if _mode != "close":
		_cut = true
	_mode = "close"
	_to(p, look, 32.0, delta, 4.0)


## Next camera call snaps instead of gliding (TV-style hard cut).
func cut() -> void:
	_cut = true


func _spring(x: Vector3, v: Vector3, goal: Vector3, w: float, dt: float) -> Array:
	# critically damped spring (semi-implicit, stable for large dt)
	var f := 1.0 + 2.0 * dt * w
	var w2 := w * w
	var dtw2 := dt * w2
	var det := f + dt * dtw2
	var nx := (x * f + v * dt + goal * (dt * dtw2)) / det
	var nv := (v + (goal - x) * dtw2) / det
	return [nx, nv]


func _to(p: Vector3, look: Vector3, fov: float, delta: float, w: float) -> void:
	if Game.autotest or delta <= 0.0 or _cut:
		_cut = false
		cam.position = p
		_look = look
		cam.fov = fov
		_pos_v = Vector3.ZERO
		_look_v = Vector3.ZERO
	else:
		var a := _spring(cam.position, _pos_v, p, w, delta)
		cam.position = a[0]
		_pos_v = a[1]
		var b := _spring(_look, _look_v, look, w * 1.3, delta)
		_look = b[0]
		_look_v = b[1]
		cam.fov = lerpf(cam.fov, fov, clampf(delta * w, 0.0, 1.0))
	var look_at_p := _look
	if _shake > 0.0:
		var s := _shake * _shake * 0.25
		look_at_p += Vector3(sin(_t * 61.0), sin(_t * 47.0 + 1.3), 0) * s
	if cam.position.distance_to(look_at_p) > 0.1:
		cam.look_at(look_at_p, Vector3.UP)
