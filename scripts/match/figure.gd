extends Node3D
## A low-poly cricketer built from batched vertex-coloured box meshes (one mesh
## per bone), with procedural animation: idle, run cycle with knees, batting
## stance + backlift + swings, bowling gather/delivery, fielder ready crouch,
## keeper squat, dives, throws, appeals, celebrations and umpire signals.
##
## Every batting pose is written for a right-hander; `left_handed` mirrors the whole
## body, so angles passed in are always match directions (+ = towards +X).
##
## Figure frame: forward +Z, left +X, up +Y. Feet are kept on the ground
## automatically from the leg pose.

const Kit = preload("res://scripts/match/visual/mesh_kit.gd")

enum Role { FIELDER, BATTER, BOWLER, KEEPER, UMPIRE }

var role: int = Role.FIELDER
var shirt := Color(0.9, 0.9, 0.9)
var trim := Color(0.2, 0.2, 0.6)
var skin := Color(0.85, 0.66, 0.5)

var target := Vector3.ZERO      # where the figure is heading
var speed := 6.5                # run speed m/s
var moving := false
var face_dir := Vector3(0, 0, 1)
var ready_pose := false         # fielders: crouched "walking in" ready position
var look_point = null           # optional Vector3: head turns toward it
var left_handed := false:       # batters: stance, bat and every shot mirrored
	set(v):
		left_handed = v
		if mirror != null:
			mirror.scale.x = _hand()

var _phase := 0.0
var _run_k := 0.0               # 0 idle .. 1 full sprint (smoothed)
var _swing_t := -1.0            # >= 0 while a bat swing / bowling action plays
var _swing_kind := ""
var _dive_t := -1.0
var _dive_side := 0.0
var _act_t := -1.0              # throw / celebrate / appeal / signal timer
var _act := ""
var _gather_t := -1.0
var _backlift := 0.0            # 0..1 target, batter's bat raised waiting for the ball
var _backlift_s := 0.0
var _bat_theta := -0.1          # current bat angle in the swing plane
var _swing_angle := 0.0         # intended shot direction (deg, + leg side)
var _swing_ft_angle := 0.0      # direction the ball went (follow-through)
var _swing_loft := false
var _swing_tc := 0.13           # swing time at which the bat meets the ball
var _swing_hit_known := false
var _swing_fresh := false       # started this frame: its clock runs from the next one, in step with match.gd
var _swing_ball = null          # Vector3 the blade should meet the ball at (figure frame), null = swing at air
var _step := Vector3.ZERO       # how far the batter has moved to get to the ball (figure frame)
var _step_goal := Vector3.ZERO
var _step_rate := 1.0
var _swing_from := Vector3(-0.12, -0.97, -0.2)
var _cur_bat_dir := Vector3(-0.12, -0.97, -0.2)   # bat grip->toe, figure frame
var _t := 0.0
var _target_set := false         # until set_target() is called, hold the spawn position

var mirror: Node3D               # parent of the body: x scale -1 for a left-hander
var body: Node3D
var hips: Node3D
var chest: Node3D
var head: Node3D
var leg_l: Node3D
var leg_r: Node3D
var shin_l: Node3D
var shin_r: Node3D
var arm_l: Node3D
var arm_r: Node3D
var fore_l: Node3D
var fore_r: Node3D
var bat_rig: Node3D
var bat: Node3D
var torso: MeshInstance3D

const HIP_Y := 0.92
const THIGH := 0.45
const SHIN := 0.45
const UPPER := 0.30
const FORE := 0.30
const SHOULDER_Y := 0.54   # above hips
const SHOULDER_X := 0.24
const BLADE_MID := 0.85    # bat rig origin -> middle of the blade
const STANCE_BALL_X := 0.4 # a straight ball passes this far to the off side of the body
const GRIP_R := 0.30       # bat rig origin -> hands

var trousers_override := Color(0, 0, 0, 0)   # alpha 0 = derive from the shirt

## Rendered-ish outfield colour, used to keep kits readable against the grass.
const GRASS_REF := Color(0.25, 0.50, 0.18)
const CREAM := Color(0.93, 0.91, 0.84)
const UMP_COAT := Color(0.66, 0.66, 0.63)
const UMP_HAT := Color(0.80, 0.78, 0.71)

static var _mat_cache := {}
static var _mesh_cache := {}


func setup(p_role: int, p_shirt: Color, p_trim: Color, p_skin: Color = Color(0.85, 0.66, 0.5)) -> void:
	role = p_role
	shirt = p_shirt
	trim = p_trim
	skin = p_skin
	_resolve_kit()
	_build()
	target = position
	_target_set = false
	_t = randf() * 10.0


static func mat(c: Color) -> StandardMaterial3D:
	var key := c.to_html()
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	m.metallic_specular = 0.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	_mat_cache[key] = m
	return m


# ------------------------------------------------------------------ kits

## Perceptual-ish colour distance (~0 same .. ~1 black/white).
static func kit_distance(a: Color, b: Color) -> float:
	var rm := (a.r + b.r) * 0.5
	var dr := a.r - b.r
	var dg := a.g - b.g
	var db := a.b - b.b
	return sqrt((2.0 + rm) * dr * dr + 4.0 * dg * dg + (3.0 - rm) * db * db) / 3.0


## Two shirts too alike to tell apart at fielding distance. Two dark shirts
## (navy v maroon, black v dark green) need a wider margin: shading flattens
## dark hues on small, far-away figures.
static func kits_clash(a: Color, b: Color) -> bool:
	var d := kit_distance(a, b)
	if a.get_luminance() < 0.25 and b.get_luminance() < 0.25:
		return d < 0.3
	return d < 0.22


## The kit a team wears against `other_shirt`. Returns [shirt, trim, trousers]
## (trousers alpha 0 = derive from the shirt). When the two shirts clash, the
## team whose name sorts later (`is_alt`) changes to an alternate shirt, so
## both innings of a match look the same. Kits that melt into the grass get
## cream trousers so fielders still read at a distance.
static func resolve_kit(p_shirt: Color, p_trim: Color, other_shirt: Color, is_alt: bool) -> Array:
	var s := p_shirt
	var t := p_trim
	var tr := Color(0, 0, 0, 0)
	if is_alt and kits_clash(p_shirt, other_shirt):
		var cands := [p_trim, p_shirt.lightened(0.5), p_shirt.darkened(0.6), CREAM]
		for c in cands:
			var cc: Color = c
			if kit_distance(cc, other_shirt) >= 0.25 and kit_distance(cc, GRASS_REF) >= 0.2:
				s = cc
				t = p_shirt if kit_distance(cc, p_shirt) > 0.2 else p_trim
				# two-tone: light alternate shirts keep the team colour on the legs
				tr = p_shirt if cc.get_luminance() > 0.45 else Color(0, 0, 0, 0)
				break
	if tr.a == 0.0 and kit_distance(s, GRASS_REF) < 0.2:
		tr = CREAM
	return [s, t, tr]


func _resolve_kit() -> void:
	if role == Role.UMPIRE or Game.innings.is_empty():
		return
	var inn = Game.cur()
	if inn == null or not (inn.batting is Dictionary) or not (inn.bowling is Dictionary):
		return
	var mine: Dictionary = inn.batting if role == Role.BATTER else inn.bowling
	var other: Dictionary = inn.bowling if role == Role.BATTER else inn.batting
	if not mine.has("color") or not other.has("color"):
		return
	var my_col: Color = mine["color"]
	if not my_col.is_equal_approx(shirt):
		return   # caller passed custom colours: leave them alone
	var is_alt := str(mine.get("name", "")) > str(other.get("name", ""))
	var k := resolve_kit(shirt, trim, other["color"], is_alt)
	shirt = k[0]
	trim = k[1]
	trousers_override = k[2]


# ------------------------------------------------------------------ building

func _part(parent: Node3D, key: String, builder: Callable, shadow: bool = true) -> MeshInstance3D:
	var mesh: ArrayMesh
	if _mesh_cache.has(key):
		mesh = _mesh_cache[key]
	else:
		var k := Kit.new()
		builder.call(k)
		mesh = k.commit(Kit.material(false))
		_mesh_cache[key] = mesh
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _joint(parent: Node3D, pos: Vector3) -> Node3D:
	var j := Node3D.new()
	j.position = pos
	parent.add_child(j)
	return j


func _build() -> void:
	for c in get_children():
		c.queue_free()
	var ump := role == Role.UMPIRE
	var padded := role == Role.BATTER or role == Role.KEEPER
	# Umpires wear a muted stone-grey coat: the bowler's-end umpire stands close
	# to the delivery camera, and a bright white coat out-shouted the pitch.
	var top: Color = UMP_COAT if ump else shirt
	var trousers: Color = Color(0.13, 0.14, 0.18) if ump else (trousers_override if trousers_override.a > 0.0 else shirt.darkened(0.28))
	var accent: Color = Color(0.13, 0.14, 0.18) if ump else trim
	var pad := Color(0.97, 0.97, 0.95)
	var shoe := Color(0.95, 0.95, 0.95) if not ump else Color(0.08, 0.08, 0.08)
	var glove := Color(0.96, 0.96, 0.92) if role == Role.BATTER else (Color(0.92, 0.78, 0.45) if role == Role.KEEPER else skin)
	var ck := "%s_%s_%s_%s_%d" % [top.to_html(), trousers.to_html(), accent.to_html(), skin.to_html(), role]

	mirror = Node3D.new()
	mirror.scale.x = _hand()
	add_child(mirror)
	body = Node3D.new()
	body.name = "Body"
	mirror.add_child(body)
	hips = _joint(body, Vector3(0, HIP_Y, 0))
	_part(hips, "hips" + ck, func(k):
		k.box(Vector3(0.36, 0.2, 0.22), Vector3(0, -0.02, 0), trousers))
	# Legs (thigh + shin with pad/shoe)
	var legs := []
	for side in [1.0, -1.0]:
		var th := _joint(hips, Vector3(side * 0.1, -0.06, 0))
		_part(th, "thigh%s%d" % [ck, int(side)], func(k):
			k.box(Vector3(0.16, THIGH, 0.18), Vector3(0, -THIGH * 0.5, 0), trousers)
			if not ump:
				k.box(Vector3(0.02, THIGH * 0.9, 0.1), Vector3(side * 0.085, -THIGH * 0.5, 0), accent)
			if padded:
				k.box(Vector3(0.18, 0.16, 0.08), Vector3(0, -THIGH + 0.08, 0.1), pad))
		var sh := _joint(th, Vector3(0, -THIGH, 0))
		_part(sh, "shin%s%d" % [ck, int(side)], func(k):
			if padded:
				k.box(Vector3(0.18, SHIN - 0.06, 0.2), Vector3(0, -SHIN * 0.45, 0.03), pad)
				k.box(Vector3(0.05, SHIN - 0.1, 0.04), Vector3(0, -SHIN * 0.45, 0.14), pad.darkened(0.12))
			else:
				k.box(Vector3(0.14, SHIN - 0.06, 0.16), Vector3(0, -SHIN * 0.45, 0), trousers)
			k.box(Vector3(0.14, 0.08, 0.28), Vector3(0, -SHIN + 0.04, 0.05), shoe))
		legs.append([th, sh])
	leg_l = legs[0][0]
	shin_l = legs[0][1]
	leg_r = legs[1][0]
	shin_r = legs[1][1]
	# Chest
	chest = _joint(hips, Vector3(0, 0.04, 0))
	torso = _part(chest, "chest" + ck, func(k):
		var coat := 0.12 if ump else 0.0
		k.box(Vector3(0.4, 0.42, 0.24), Vector3(0, 0.25 - coat * 0.5, 0), top, Basis.IDENTITY, Vector3.ZERO, false)
		if ump:
			k.box(Vector3(0.42, 0.2, 0.26), Vector3(0, -0.02, 0), top.darkened(0.04))
		k.box(Vector3(0.46, 0.12, 0.26), Vector3(0, SHOULDER_Y - 0.08, 0), top)   # shoulders
		k.box(Vector3(0.2, 0.05, 0.27), Vector3(0, SHOULDER_Y - 0.03, 0), accent)  # collar
		if not ump:
			k.box(Vector3(0.41, 0.06, 0.25), Vector3(0, 0.08, 0), accent)          # waist band
			k.box(Vector3(0.1, 0.12, 0.02), Vector3(0.09, 0.36, 0.125), accent)    # chest badge
		else:
			k.box(Vector3(0.06, 0.34, 0.02), Vector3(0, 0.28, 0.125), UMP_COAT.darkened(0.22))
		k.box(Vector3(0.1, 0.08, 0.1), Vector3(0, SHOULDER_Y + 0.02, 0), skin))   # neck
	# Head
	head = _joint(chest, Vector3(0, SHOULDER_Y + 0.17, 0))
	_part(head, "head" + ck, func(k):
		k.box(Vector3(0.22, 0.25, 0.23), Vector3(0, 0, 0), skin)
		k.box(Vector3(0.05, 0.05, 0.04), Vector3(0, -0.01, 0.125), skin.darkened(0.08))   # nose
		k.box(Vector3(0.14, 0.03, 0.01), Vector3(0, 0.04, 0.117), Color(0.12, 0.1, 0.1))  # brow/eyes
		if padded:
			var helm := trim.darkened(0.1) if role == Role.BATTER else shirt.darkened(0.15)
			k.box(Vector3(0.27, 0.17, 0.28), Vector3(0, 0.1, -0.01), helm)
			k.box(Vector3(0.29, 0.03, 0.12), Vector3(0, 0.03, 0.14), helm)            # peak
			k.box(Vector3(0.24, 0.025, 0.03), Vector3(0, -0.04, 0.15), Color(0.7, 0.72, 0.75))
			k.box(Vector3(0.24, 0.025, 0.03), Vector3(0, -0.1, 0.15), Color(0.7, 0.72, 0.75))
			k.box(Vector3(0.03, 0.1, 0.03), Vector3(0, -0.07, 0.155), Color(0.7, 0.72, 0.75))
		elif ump:
			k.box(Vector3(0.42, 0.03, 0.42), Vector3(0, 0.11, 0), UMP_HAT)
			k.box(Vector3(0.24, 0.1, 0.24), Vector3(0, 0.17, 0), UMP_HAT)
			k.box(Vector3(0.245, 0.025, 0.245), Vector3(0, 0.135, 0), Color(0.13, 0.14, 0.18))   # hat band
		else:
			k.box(Vector3(0.24, 0.08, 0.25), Vector3(0, 0.13, 0), accent)               # cap
			k.box(Vector3(0.2, 0.025, 0.14), Vector3(0, 0.095, 0.17), accent)           # brim
			k.box(Vector3(0.23, 0.05, 0.24), Vector3(0, 0.07, -0.01), Color(0.18, 0.13, 0.1))  # hair
			# back of the head: hair, so a figure seen from behind (the bowler from the
			# bowler-end camera) doesn't read as a face
			k.box(Vector3(0.232, 0.15, 0.03), Vector3(0, 0.0, -0.11), Color(0.18, 0.13, 0.1)))
	# Arms
	var arms := []
	for side in [1.0, -1.0]:
		var ua := _joint(chest, Vector3(side * SHOULDER_X, SHOULDER_Y - 0.06, 0))
		_part(ua, "upper%s%d" % [ck, int(side)], func(k):
			k.box(Vector3(0.12, 0.16, 0.13), Vector3(0, -0.07, 0), top)
			k.box(Vector3(0.122, 0.04, 0.132), Vector3(0, -0.15, 0), accent)
			k.box(Vector3(0.1, UPPER - 0.14, 0.1), Vector3(0, -UPPER * 0.5 - 0.08, 0), skin if not ump else top))
		var fa := _joint(ua, Vector3(0, -UPPER, 0))
		var gs := 0.15 if role == Role.KEEPER else 0.11
		var fmi := _part(fa, "fore%s%d" % [ck, int(side)], func(k):
			k.box(Vector3(0.09, FORE - 0.08, 0.09), Vector3(0, -FORE * 0.4, 0), skin)
			k.box(Vector3(gs, 0.12, gs), Vector3(0, -FORE + 0.02, 0), glove))
		fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		arms.append([ua, fa])
	arm_l = arms[0][0]
	fore_l = arms[0][1]
	arm_r = arms[1][0]
	fore_r = arms[1][1]
	if role == Role.BATTER:
		bat_rig = _joint(chest, Vector3(0, 0.36, 0.3))
		bat = _joint(bat_rig, Vector3.ZERO)
		_part(bat, "bat", func(k):
			k.box(Vector3(0.035, 0.3, 0.035), Vector3(0, -GRIP_R - 0.12, 0), Color(0.12, 0.12, 0.14))
			k.box(Vector3(0.05, 0.56, 0.11), Vector3(0, -GRIP_R - 0.27 - 0.28, 0), Color(0.90, 0.80, 0.58))
			k.box(Vector3(0.03, 0.5, 0.06), Vector3(-0.035, -GRIP_R - 0.27 - 0.28, 0), Color(0.80, 0.68, 0.46)))
	elif role == Role.KEEPER:
		pass


# ------------------------------------------------------------------ public API

func _hand() -> float:
	return -1.0 if left_handed else 1.0


func set_target(p: Vector3) -> void:
	target = Vector3(p.x, 0.0, p.z)
	_target_set = true


func look_toward(p: Vector3) -> void:
	var d := Vector3(p.x - position.x, 0, p.z - position.z)
	if d.length() > 0.01:
		face_dir = d.normalized()


## kind: "attack", "defend" (also "loft"/"leave" accepted).
## Optional: `angle` = intended shot direction in degrees (0 straight back past
## the bowler, + towards +X, - towards -X, +-180 behind; NAN = unknown), `loft`,
## and `t_to_contact` = seconds from now until the bat should meet the ball
## (-1 = a plain ~0.13 s swing). The swing holds the
## backlift and times the downswing so the bat arrives at that moment, then
## follows through towards the direction the ball actually went (see
## shot_result(), which match.gd calls when the shot is resolved).
## `ball_at`: where the ball will be then (world); the batter moves so the middle of the bat meets it there.
func play_swing(kind: String = "attack", angle: float = NAN, loft: bool = false, t_to_contact: float = -1.0,
		ball_at = null) -> void:
	_swing_ball = _to_fig(ball_at) if ball_at is Vector3 else null
	_swing_t = 0.0
	_swing_kind = kind
	_swing_from = _cur_bat_dir
	_swing_hit_known = false
	_swing_loft = loft
	_swing_angle = angle * _hand()   # from here on: + = the batter's own leg side
	if t_to_contact < 0.0:
		t_to_contact = 0.13   # no timing given: a plain ~0.13 s swing
	if is_nan(_swing_angle):
		_swing_angle = 0.0
	_swing_ft_angle = _swing_angle
	_swing_tc = clampf(t_to_contact, 0.02, 0.7)
	_swing_fresh = true


## The player changed the direction or loft while the bat was already coming down.
func steer_swing(angle: float, loft: bool) -> void:
	_swing_loft = loft
	_swing_angle = 0.0 if is_nan(angle) else angle * _hand()
	_swing_ft_angle = _swing_angle


## Before the shot: the batter shuffles across towards the line of the ball. ball_at: world, secs: time to do it.
func line_up(ball_at: Vector3, secs: float) -> void:
	var x := clampf((_to_fig(ball_at).x + STANCE_BALL_X) * 0.7, -0.45, 0.3)
	_step_to(Vector3(x, 0.0, 0.0), secs)


func _step_to(goal: Vector3, secs: float) -> void:
	_step_goal = goal
	_step_rate = _step.distance_to(goal) / maxf(secs, 0.02)


func _to_fig(p: Vector3) -> Vector3:
	var l := to_local(p)
	return Vector3(l.x * _hand(), l.y, l.z)


## The direction the ball actually left the bat (degrees, as play_swing) and
## whether it was in the air: the follow-through points that way.
func shot_result(angle: float, lofted: bool = false) -> void:
	if is_nan(angle):
		return
	_swing_ft_angle = angle * _hand()
	_swing_loft = lofted
	_swing_hit_known = true


## Batter lifts the bat while the ball is on its way (call at release).
func backlift(on: bool = true) -> void:
	_backlift = 1.0 if on else 0.0
	if on and _swing_t >= 0.0:
		_swing_t = -1.0        # the bowler has let go: drop any practice swing and get ready
	if not on:
		_step = Vector3.ZERO
		_step_goal = Vector3.ZERO


## Bowler's leap into the delivery stride (call ~0.35 s before release).
func play_gather() -> void:
	if _gather_t < 0.0:
		_gather_t = 0.0


## Bowlers: the shape of their action (Deliveries.Action: 0 classic, 1 tall high-arm, 2 low slinger) and
## whether they're a spinner. A left-arm bowler is the same action mirrored (left_handed).
var bowl_action := 0
var bowl_spin := false


## How far the bowling arm swings out from the vertical (radians).
func _bowl_arm_out() -> float:
	return [0.1, 0.02, 0.62][bowl_action]


func _bowl_leap() -> float:
	return 0.12 if bowl_spin else [0.28, 0.36, 0.2][bowl_action]


func play_bowl() -> void:
	_gather_t = -1.0
	_swing_t = 0.0
	_swing_kind = "bowl"


## side: 0 = full-length forward dive, -1 / +1 = dive to the figure's right / left.
func play_dive(side: float = 0.0) -> void:
	_dive_t = 0.0
	_dive_side = side


## Overarm throw (ball leaves the hand ~0.22 s in).
func play_throw() -> void:
	_start_act("throw")


## Both hands reach for a world point for ~0.7 s (a catch / keeper take).
## Fielders and the keeper also reach for a nearby ball by themselves.
func play_catch(p: Vector3) -> void:
	_forced_reach_pt = p
	_forced_reach_t = 0.0
	_forced_dur = 0.7


## Bend and scoop the ball up from the turf just in front.
func play_pickup() -> void:
	_forced_reach_pt = global_position + global_transform.basis.z.normalized() * 0.6 + Vector3(0, 0.08, 0)
	_forced_reach_t = 0.0
	_forced_dur = 0.5


func celebrate() -> void:
	_start_act("celebrate")


func appeal() -> void:
	_start_act("appeal")


## Umpire signals: "out", "four", "six", "wide", "noball", "bye", "legbye".
func signal_call(kind: String) -> void:
	_start_act("sig_" + kind)


func set_ready(on: bool) -> void:
	ready_pose = on


func is_busy() -> bool:
	return _swing_t >= 0.0


func arrived(tol: float = 0.15) -> bool:
	return Vector2(target.x - position.x, target.z - position.z).length() <= tol


func _start_act(a: String) -> void:
	_act = a
	_act_t = 0.0


# ------------------------------------------------------------------ update

func _process(delta: float) -> void:
	_t += delta
	if not _target_set:
		target = Vector3(position.x, 0.0, position.z)
		_target_set = true
	var to := Vector3(target.x - position.x, 0, target.z - position.z)
	var dist := to.length()
	moving = dist > 0.05
	var run_target := 0.0
	if moving:
		var step := minf(dist, speed * delta)
		position += to / dist * step
		face_dir = face_dir.lerp(to / dist, clampf(delta * 10.0, 0.0, 1.0)).normalized()
		run_target = clampf(speed / 6.5, 0.5, 1.0)
		# Cadence matched to stride length (thigh swing +-0.85*r over a 0.9 m leg)
		# so feet don't skate at jogging / walking speeds.
		var mv := step / maxf(delta, 0.0001)
		_phase += delta * clampf(mv * PI / (1.8 * sin(0.85 * run_target)), 5.0, 17.0)
	_run_k = move_toward(_run_k, run_target, delta * 6.0)
	if not moving:
		_watch_ball(delta)
	_auto_gather(dist)
	_update_reach(delta)
	if role == Role.UMPIRE:
		_update_ump_watch(delta)
	if face_dir.length() > 0.01:
		rotation.y = atan2(face_dir.x, face_dir.z)
	_animate(delta)


var _gathered_for := Vector3.INF
var _reach_w := 0.0
var _reach_pt := Vector3.ZERO
var _forced_reach_t := -1.0
var _forced_reach_pt := Vector3.ZERO
var _forced_dur := 0.6


## Fielders / keeper reach for the ball when it comes close, the keeper's gloves
## meet the delivery, and whoever holds the ball cradles it. Reads the match
## node's ball_mesh / state / holder / fielders read-only, like _watch_ball.
func _update_reach(delta: float) -> void:
	var want := false
	if _forced_reach_t >= 0.0:
		_forced_reach_t += delta
		if _forced_reach_t < _forced_dur:
			want = true
			_reach_pt = _forced_reach_pt
		else:
			_forced_reach_t = -1.0
	elif (role == Role.FIELDER or role == Role.KEEPER) and _act_t < 0.0 and _swing_t < 0.0 and _gather_t < 0.0 and _dive_t < 0.0:
		var m := get_parent()
		if m != null and "ball_mesh" in m and "state" in m and "holder" in m and "fielders" in m and m.ball_mesh != null:
			var st := int(m.state)
			var bp: Vector3 = m.ball_mesh.position
			var h := int(m.holder)
			if st == 4 and h >= 0:
				if h < m.fielders.size() and m.fielders[h] == self:
					want = true
					_reach_pt = position + face_dir * 0.32 + Vector3(0, 1.05, 0)
			elif (st == 4 or (st == 3 and role == Role.KEEPER)) and m.ball_mesh.visible:
				var d := Vector2(bp.x - position.x, bp.z - position.z).length()
				var rr := 2.4 if role == Role.KEEPER else 1.7
				var ahead := Vector2(bp.x - position.x, bp.z - position.z).dot(Vector2(face_dir.x, face_dir.z)) > -0.3
				if d < rr and bp.y < 2.7 and ahead:
					want = true
					_reach_pt = bp
	if _act_t >= 0.0 or _dive_t >= 0.0:
		_reach_w = 0.0
	_reach_w = move_toward(_reach_w, 1.0 if want else 0.0, delta * (9.0 if want else 4.0))


func _apply_reach() -> void:
	var inv := chest.global_transform.affine_inverse()
	var tgt := inv * _reach_pt
	for e in [[arm_l, fore_l, 0.07], [arm_r, fore_r, -0.07]]:
		var ua: Node3D = e[0]
		var fa: Node3D = e[1]
		var fk := ua.position + ua.basis * (Vector3(0, -UPPER, 0) + fa.basis * Vector3(0, -FORE, 0))
		_aim_arm(ua, fa, fk.lerp(tgt + Vector3(e[2], 0, 0), _reach_w))


## Standing fielders turn to keep the ball in front of them while it is in play
## (they used to keep whatever heading their last run left them with). Reads the
## match node's ball/state if present; does nothing anywhere else.
func _watch_ball(delta: float) -> void:
	if role != Role.FIELDER and role != Role.KEEPER:
		return
	if _act_t >= 0.0 or _dive_t >= 0.0 or _swing_t >= 0.0 or _gather_t >= 0.0:
		return
	var m := get_parent()
	if m == null or not ("ball_mesh" in m) or not ("state" in m):
		return
	if int(m.state) != 4 or m.ball_mesh == null:   # 4 = IN_PLAY in match.gd
		return
	var bp: Vector3 = m.ball_mesh.position
	var d := Vector3(bp.x - position.x, 0, bp.z - position.z)
	if d.length() < 0.6:
		return
	var nd := face_dir.lerp(d.normalized(), clampf(delta * 5.0, 0.0, 1.0))
	nd.y = 0.0
	if nd.length() > 0.05:
		face_dir = nd.normalized()


var _ump_watch := 0.0
var ump_watch_force := false   # dev previews: hold the "watching the delivery" crouch


## Bowler's-end umpire: crouch while the bowler runs in / delivers (match
## state RUNUP or DELIVERY, read-only like _watch_ball), straighten after.
func _update_ump_watch(delta: float) -> void:
	var want := ump_watch_force
	if not want and position.z > 5.0 and _act_t < 0.0:
		var m := get_parent()
		if m != null and "state" in m:
			var st := int(m.state)
			want = st == 2 or st == 3     # RUNUP / DELIVERY in match.gd
	_ump_watch = move_toward(_ump_watch, 1.0 if want else 0.0, delta * (2.2 if want else 3.0))


## The bowler's leap happens by itself when a fielder runs in to the bowling
## crease from behind (no hook needed in match.gd).
func _auto_gather(dist: float) -> void:
	if role != Role.FIELDER or not moving or _gather_t >= 0.0 or _swing_t >= 0.0:
		return
	if target == _gathered_for:
		return
	if target.z < 8.7 or target.z > 9.6 or absf(target.x) > 1.2 or position.z < target.z + 0.3:
		return
	if dist < speed * 0.34 and speed > 3.0:
		_gathered_for = target
		play_gather()


func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _animate(delta: float) -> void:
	if body == null:
		return
	# ---------------- base pose (all angles in radians)
	var th_l := Vector3.ZERO   # thigh rotation
	var th_r := Vector3.ZERO
	var sh_l := 0.0            # knee bend (x)
	var sh_r := 0.0
	var ua_l := Vector3(0, 0, 0.12)   # upper arm rotation (x forward/back, z out to side)
	var ua_r := Vector3(0, 0, -0.12)
	var fa_l := 0.0                   # elbow bend (negative = forearm forward)
	var fa_r := 0.0
	var lean := 0.0                   # chest pitch forward
	var twist := 0.0                  # chest yaw
	var body_yaw := 0.0
	var lift := 0.0                   # extra vertical offset
	var head_yaw := 0.0
	var head_pitch := 0.0
	var body_roll := Vector3.ZERO     # body rotation (dives)
	var body_shift := Vector3.ZERO

	var r := _run_k
	if r > 0.01:
		var s := sin(_phase)
		var c := cos(_phase)
		th_l.x = -s * 0.85 * r
		th_r.x = s * 0.85 * r
		sh_l = (0.25 + 0.95 * maxf(0.0, c)) * r
		sh_r = (0.25 + 0.95 * maxf(0.0, -c)) * r
		ua_l.x = s * 0.8 * r
		ua_r.x = -s * 0.8 * r
		fa_l = -1.1 * r
		fa_r = -1.1 * r
		lean = 0.18 * r
		lift = absf(c) * 0.05 * r
	else:
		# idle breathing
		var b := sin(_t * 2.2) * 0.015
		lean = b
		ua_l.z = 0.12 + b
		ua_r.z = -0.12 - b

	var idle := 1.0 - r
	if idle > 0.0:
		match role:
			Role.BATTER when not _striker_pose():
				# Non-striker: relaxed, leaning on the bat grounded in front, feet
				# together and weight on one leg (narrow: doesn't compete with the
				# pitch in the delivery view).
				th_l = th_l.lerp(Vector3(-0.06, 0, 0.03), idle)
				th_r = th_r.lerp(Vector3(0.1, 0, -0.02), idle)
				sh_r = lerpf(sh_r, 0.22, idle)
				lean = lerpf(lean, 0.2, idle)
				head_pitch = lerpf(head_pitch, 0.08, idle)
			Role.BATTER:
				# Side-on stance, knees flexed, head turned to the bowler.
				body_yaw = -1.2 * idle
				head_yaw = 1.05 * idle
				th_l = th_l.lerp(Vector3(-0.25, 0, 0.12), idle)
				th_r = th_r.lerp(Vector3(-0.2, 0, -0.12), idle)
				sh_l = lerpf(sh_l, 0.4, idle)
				sh_r = lerpf(sh_r, 0.35, idle)
				lean = lerpf(lean, 0.22, idle)
			Role.KEEPER:
				if true:
					th_l = th_l.lerp(Vector3(-1.45, 0, 0.35), idle)
					th_r = th_r.lerp(Vector3(-1.45, 0, -0.35), idle)
					sh_l = lerpf(sh_l, 1.75, idle)
					sh_r = lerpf(sh_r, 1.75, idle)
					lean = lerpf(lean, 0.55, idle)
					ua_l = ua_l.lerp(Vector3(-0.9, 0, 0.12), idle)
					ua_r = ua_r.lerp(Vector3(-0.9, 0, -0.12), idle)
					fa_l = lerpf(fa_l, -0.5, idle)
					fa_r = lerpf(fa_r, -0.5, idle)
					head_pitch = -0.4 * idle
			Role.UMPIRE:
				ua_l = ua_l.lerp(Vector3(0.35, 0, 0.18), idle)
				ua_r = ua_r.lerp(Vector3(0.35, 0, -0.18), idle)
				fa_l = lerpf(fa_l, -0.6, idle)
				fa_r = lerpf(fa_r, -0.6, idle)
				th_l.z = 0.06
				th_r.z = -0.06
				# Bowler's-end umpire bends forward, hands on knees, while the bowler
				# runs in and delivers (lower and narrower in the delivery view).
				var wk := _ease(_ump_watch) * idle
				if wk > 0.0:
					th_l = th_l.lerp(Vector3(-0.4, 0, 0.05), wk)
					th_r = th_r.lerp(Vector3(-0.4, 0, -0.05), wk)
					sh_l = lerpf(sh_l, 0.55, wk)
					sh_r = lerpf(sh_r, 0.55, wk)
					lean = lerpf(lean, 0.42, wk)
					ua_l = ua_l.lerp(Vector3(-0.55, 0, 0.1), wk)
					ua_r = ua_r.lerp(Vector3(-0.55, 0, -0.1), wk)
					fa_l = lerpf(fa_l, -0.15, wk)
					fa_r = lerpf(fa_r, -0.15, wk)
					head_pitch = lerpf(head_pitch, 0.3, wk)
			_:
				if ready_pose:
					th_l = th_l.lerp(Vector3(-0.65, 0, 0.18), idle)
					th_r = th_r.lerp(Vector3(-0.65, 0, -0.18), idle)
					sh_l = lerpf(sh_l, 0.95, idle)
					sh_r = lerpf(sh_r, 0.95, idle)
					lean = lerpf(lean, 0.55, idle)
					ua_l = ua_l.lerp(Vector3(-0.55, 0, 0.3), idle)
					ua_r = ua_r.lerp(Vector3(-0.55, 0, -0.3), idle)
					fa_l = lerpf(fa_l, -0.3, idle)
					fa_r = lerpf(fa_r, -0.3, idle)
					head_pitch = -0.35 * idle

	# ---------------- bowling gather (leap, front arm up)
	if _gather_t >= 0.0:
		_gather_t += delta
		var g := _ease(_gather_t / 0.32)
		# front arm reaches high then starts to pull down; bowling arm circles
		# up from behind so it is near vertical at release (no snap)
		var g1 := _ease(_gather_t / 0.2)
		var g2 := _ease((_gather_t - 0.2) / 0.14)
		ua_l = ua_l.lerp(Vector3(-PI * 0.95, 0, 0.1), g1).lerp(Vector3(-PI * 0.62, 0, 0.15), g2)
		fa_l = lerpf(fa_l, 0.0, g)
		ua_r = ua_r.lerp(Vector3(PI * (0.4 if bowl_action == 2 else 0.55), 0, -_bowl_arm_out()), g1)
		ua_r.x = lerpf(ua_r.x, PI * 0.88, g2)
		fa_r = lerpf(fa_r, -0.3, g1) * (1.0 - g2)
		# A spinner only hops into the crease; a tall fast bowler leaps.
		lift += sin(clampf(_gather_t / 0.4, 0.0, 1.0) * PI) * _bowl_leap()
		twist = (-0.75 if bowl_spin or bowl_action == 2 else -0.5) * g
		th_l.x = lerpf(th_l.x, -0.9, g)
		sh_l = lerpf(sh_l, 1.0, g)
		if _gather_t > 1.0:
			_gather_t = -1.0

	# ---------------- batting / bowling actions
	var theta := -0.1    # bat angle in the swing plane: 0 = hanging, <0 behind (keeper), >0 towards bowler
	var bat_yaw := 0.0
	var use_dir := false              # striker: bat posed by a figure-frame direction instead
	var bat_dir := BAT_STANCE
	var bat_face := Vector3(0, 0, 1)
	_backlift_s = move_toward(_backlift_s, _backlift, delta * 4.0)
	if role == Role.BATTER:
		theta = lerpf(-0.1, -1.7, _ease(_backlift_s))
		if not _striker_pose() and _swing_t < 0.0:
			theta = 0.45
			if r < 0.6:
				# leaning on the bat: toe grounded just in front, hands on the handle
				use_dir = true
				bat_dir = BAT_REST
				bat_face = Vector3(0, 0, 1)
		elif _swing_t < 0.0 and r < 0.6:
			use_dir = true
			bat_dir = _slerp_dir(BAT_STANCE, BAT_BACK, _ease(_backlift_s))
			# small trigger movement: weight onto the back foot as the bat goes up
			body_shift.z = -0.06 * _ease(_backlift_s)
	if _swing_t >= 0.0:
		if not _swing_fresh:
			_swing_t += delta
		_swing_fresh = false
		var t := _swing_t
		if _swing_kind == "bowl":
			# Arm over the top (release at t=0), follow through across the body.
			var k := _ease(t / 0.32)
			ua_r = Vector3(lerpf(PI * 0.88, PI * 2.0 + 0.5, k), 0, -_bowl_arm_out() * (1.0 - 0.6 * k) - 0.3 * sin(k * PI))
			fa_r = 0.0
			ua_l = Vector3(lerpf(-PI * 0.62, 0.7, _ease(t / 0.22)), 0, 0.25)
			fa_l = -0.4
			lift += 0.46 * _bowl_leap() * (1.0 - _ease(t / 0.12))   # landing from the leap (gather lift ends here)
			lean = lerpf(0.0, 0.3 if bowl_spin else 0.55, sin(clampf(t / 0.55, 0.0, 1.0) * PI))
			# Spinners and slingers start more side-on and swing the body right round.
			twist = lerpf(-0.75 if bowl_spin or bowl_action == 2 else -0.5, 0.95 if bowl_spin else 0.6, k)
			th_l.x = lerpf(-0.5, -0.2, k)
			th_r.x = lerpf(0.2, -0.7, _ease((t - 0.1) / 0.3))
			sh_r = lerpf(0.2, 0.9, _ease((t - 0.1) / 0.3))
			if t > 0.7:
				_swing_t = -1.0
		elif role == Role.BATTER:
			# Direction-keyed swing: wind up / hold the backlift, downswing timed
			# to meet the ball at t = _swing_tc, follow through where it went.
			var u := t - _swing_tc
			var defend := _swing_kind == "defend"
			var leave := _swing_kind == "leave"
			var cls := _shot_class(_swing_angle, defend, leave)
			var fcls := cls if defend or leave else _shot_class(_swing_ft_angle, false, false)
			var d_back: Vector3 = BAT_BACK_SHORT if defend else (BAT_LEAVE if leave else BAT_BACK)
			var d_mid := _bat_key(cls, "mid", _swing_angle)
			var d_imp := _bat_key(cls, "imp", _swing_angle)
			var d_ft := _bat_key(fcls, "ft", _swing_ft_angle)
			if _swing_ball is Vector3 and not leave:
				# Bend the impact position to the height of the ball, and step so the blade's middle is on it.
				var b: Vector3 = _swing_ball
				var piv := mirror.to_local(bat_rig.global_position) - _step
				var dy := clampf((b.y - piv.y) / BLADE_MID, -0.97, 0.35)
				var flat := Vector2(d_imp.x, d_imp.z)
				flat = (flat.normalized() if flat.length() > 0.01 else Vector2(0, 1)) * sqrt(1.0 - dy * dy)
				d_imp = Vector3(flat.x, dy, flat.y)
				if u < 0.0:
					var hit := piv + d_imp * BLADE_MID
					_step_to(Vector3(clampf(b.x - hit.x, -0.8, 0.6), 0, clampf(b.z - hit.z, -0.8, 0.8)), -u)
			var t_down := 0.12 if defend else 0.13
			var td := minf(t_down, _swing_tc)
			var hold_end := 0.5 if defend else 0.42
			if leave:
				bat_dir = _slerp_dir(_swing_from, BAT_LEAVE, _ease(t / 0.15))
				if u > 0.6:
					bat_dir = _slerp_dir(BAT_LEAVE, BAT_STANCE, _ease((u - 0.6) / 0.35))
			elif u < -td:
				bat_dir = _slerp_dir(_swing_from, d_back, _ease(t / maxf(0.06, _swing_tc - td)))
			elif u < 0.0:
				var s0: Vector3 = d_back if _swing_tc > t_down else _swing_from
				var k := (u + td) / td
				if k < 0.5:
					bat_dir = _slerp_dir(s0, d_mid, k * 2.0)
				else:
					bat_dir = _slerp_dir(d_mid, d_imp, (k - 0.5) * 2.0)
			elif u < 0.2:
				var ko := clampf(u / 0.2, 0.0, 1.0)
				bat_dir = _slerp_dir(d_imp, d_ft, 1.0 - (1.0 - ko) * (1.0 - ko))
			elif u < hold_end:
				bat_dir = d_ft
			else:
				bat_dir = _slerp_dir(d_ft, BAT_STANCE, _ease((u - hold_end) / 0.38))
			bat_face = _hit_vec(_swing_ft_angle if u >= 0.0 else _swing_angle)
			use_dir = true
			# Body: stride lands at contact, opens up after it.
			var w := _ease((u + 0.15) / 0.15) * (1.0 - _ease((u - hold_end) / 0.38)) * idle
			if leave:
				w = _ease(t / 0.2) * (1.0 - _ease((u - 0.6) / 0.35)) * idle
			var openk := _ease(u / 0.25) * (1.0 - _ease((u - hold_end) / 0.38)) * idle
			var sl := Vector3.ZERO
			var sr := Vector3.ZERO
			var kl := 0.4
			var kr := 0.35
			var shift := Vector3.ZERO
			var lean_t := 0.25
			var yaw_t := -1.2
			match cls:
				"drive":
					sl = Vector3(-0.45, 0, 0.6)
					kl = 0.55
					sr = Vector3(0.15, 0, -0.35)
					kr = 0.45
					shift = Vector3(-0.05, 0, 0.35)
					lean_t = 0.15 if _swing_loft else 0.35
				"leg":
					sl = Vector3(0.1, 0, 0.25)
					kl = 0.35
					sr = Vector3(-0.15, 0, -0.1)
					kr = 0.5
					shift = Vector3(0.05, 0, -0.12)
					lean_t = 0.1
				"off":
					sl = Vector3(-0.2, 0, 0.25)
					kl = 0.45
					sr = Vector3(-0.55, 0, -0.05)
					kr = 0.6
					shift = Vector3(-0.2, 0, 0.0)
					lean_t = 0.4
				"fine_leg":
					sl = Vector3(-0.35, 0, 0.45)
					kl = 0.5
					sr = Vector3(0.1, 0, -0.2)
					shift = Vector3(0.0, 0, 0.2)
					lean_t = 0.35
				"fine_off":
					sl = Vector3(-0.15, 0, 0.2)
					sr = Vector3(-0.5, 0, -0.1)
					kr = 0.55
					shift = Vector3(-0.15, 0, -0.05)
					lean_t = 0.4
				"defend":
					sl = Vector3(-0.55, 0, 0.5)
					kl = 0.7
					sr = Vector3(0.15, 0, -0.25)
					kr = 0.4
					shift = Vector3(0, 0, 0.25)
					lean_t = 0.5
				"leave":
					sl = Vector3(-0.3, 0, 0.3)
					kl = 0.5
					lean_t = 0.2
			match fcls:
				"drive":
					yaw_t = clampf(-0.55 + deg_to_rad(_swing_ft_angle) * 0.5, -1.4, 0.2)
				"leg":
					yaw_t = 0.35
				"off":
					yaw_t = -1.4
				"fine_leg":
					yaw_t = -0.85
				"fine_off":
					yaw_t = -1.35
				_:
					yaw_t = -1.1
			th_l = th_l.lerp(sl, w)
			th_r = th_r.lerp(sr, w)
			sh_l = lerpf(sh_l, kl, w)
			sh_r = lerpf(sh_r, kr, w)
			lean = lerpf(lean, lean_t, w)
			body_shift = body_shift.lerp(shift, w)
			body_yaw = lerpf(body_yaw, yaw_t, openk)
			if fcls == "leg":
				twist = lerpf(twist, 0.35, openk)
			if u > hold_end:
				_step_to(Vector3.ZERO, 0.3)
			if u > hold_end + 0.38:
				_swing_t = -1.0
			_backlift = 0.0
			_backlift_s = 0.0 if u > -0.05 else _backlift_s
		else:
			if t > 0.5:
				_swing_t = -1.0
	if role == Role.BATTER and r > 0.05 and _swing_t < 0.0:
		var ct := 0.5 + sin(_phase) * 0.15   # carry the bat while running
		if use_dir and r < 0.6:
			# blend from the stance / resting bat into the carry over a few frames
			# (it used to snap in one frame when a batter set off)
			var cb := body.basis * hips.basis * chest.basis
			var rb := Basis.from_euler(Vector3(0, 0, ct))
			var kk := _ease((r - 0.05) / 0.55)
			bat_dir = _slerp_dir(bat_dir, cb * rb * Vector3.DOWN, kk)
			bat_face = bat_face.lerp(cb * rb * Vector3(1, 0, 0), kk).normalized()
		else:
			theta = ct
			use_dir = false
	_bat_theta = theta

	# ---------------- other actions
	if _act_t >= 0.0:
		_act_t += delta
		var t := _act_t
		var dur := 0.6
		match _act:
			"throw":
				dur = 0.6
				var k1 := _ease(t / 0.16)
				var k2 := _ease((t - 0.16) / 0.14)
				ua_r = Vector3(lerpf(lerpf(ua_r.x, PI * 0.75, k1), PI * 1.85, k2), 0, -0.25)
				fa_r = lerpf(-1.2, 0.0, k2)
				ua_l = Vector3(lerpf(ua_l.x, -PI * 0.5, k1) * (1.0 - k2 * 0.6), 0, 0.2)
				twist = lerpf(0.0, -0.6, k1) + k2 * 1.0
				lean = lean + k2 * 0.3
			"celebrate":
				dur = 1.8
				var j := absf(sin(t * 8.0)) * (1.0 - _ease((t - 1.4) / 0.4))
				lift += j * 0.28
				ua_l = Vector3(-PI + 0.25, 0, 0.45)
				ua_r = Vector3(-PI + 0.25, 0, -0.45)
				fa_l = -0.2 * j
				fa_r = -0.2 * j
				head_pitch = 0.3
			"appeal":
				dur = 1.3
				var k3 := _ease(t / 0.15)
				ua_l = ua_l.lerp(Vector3(-PI + 0.35, 0, 0.55), k3)
				ua_r = ua_r.lerp(Vector3(-PI + 0.35, 0, -0.55), k3)
				fa_l = 0.0
				fa_r = 0.0
				lean = lerpf(lean, -0.15, k3)
				head_pitch = 0.35 * k3
				th_l.x = lerpf(th_l.x, -0.3, k3)
			"sig_out":
				dur = 1.8
				var k4 := _ease(t / 0.25)
				# finger up, angled a little forward and out so it clears the hat
				# from the side-on wicket close-up (straight up it hid behind the head)
				ua_r = ua_r.lerp(Vector3(-PI + 0.3, 0, -0.32), k4)
				fa_r = 0.0
			"sig_four":
				dur = 2.0
				var k5 := _ease(t / 0.2)
				ua_r = ua_r.lerp(Vector3(-PI * 0.5, 0, -0.2 + sin(t * 9.0) * 0.6), k5)
				fa_r = 0.0
			"sig_six":
				dur = 2.0
				var k6 := _ease(t / 0.25)
				ua_l = ua_l.lerp(Vector3(-PI + 0.1, 0, 0.1), k6)
				ua_r = ua_r.lerp(Vector3(-PI + 0.1, 0, -0.1), k6)
				fa_l = 0.0
				fa_r = 0.0
			"sig_wide":
				dur = 1.8
				var k7 := _ease(t / 0.25)
				ua_l = ua_l.lerp(Vector3(0, 0, PI * 0.5), k7)
				ua_r = ua_r.lerp(Vector3(0, 0, -PI * 0.5), k7)
				fa_l = 0.0
				fa_r = 0.0
			"sig_noball":
				dur = 1.8
				var k8 := _ease(t / 0.25)
				ua_r = ua_r.lerp(Vector3(0, 0, -PI * 0.5), k8)
				fa_r = 0.0
			"sig_bye":
				dur = 1.6
				var k9 := _ease(t / 0.25)
				ua_r = ua_r.lerp(Vector3(-PI + 0.05, 0, -0.05), k9)
				fa_r = 0.0
			"sig_legbye":
				dur = 1.6
				var k10 := _ease(t / 0.25)
				th_l = th_l.lerp(Vector3(-1.2, 0, 0), k10)
				sh_l = lerpf(sh_l, 1.4, k10)
				ua_l = ua_l.lerp(Vector3(-0.8, 0, 0.1), k10)
				fa_l = -0.6
			_:
				dur = 0.5
		if t > dur:
			_act_t = -1.0

	# ---------------- dive
	if _dive_t >= 0.0:
		_dive_t += delta
		var t := _dive_t
		var down := _ease(t / 0.22) * (1.0 - _ease((t - 0.75) / 0.35))
		if absf(_dive_side) < 0.5:
			body_roll.x = 1.42 * down
		else:
			body_roll.z = -signf(_dive_side) * 1.4 * down
			body_roll.x = 0.3 * down
		lift += sin(clampf(t / 0.3, 0.0, 1.0) * PI) * 0.25
		ua_l = ua_l.lerp(Vector3(-PI + 0.15, 0, 0.15), down)
		ua_r = ua_r.lerp(Vector3(-PI + 0.15, 0, -0.15), down)
		fa_l = lerpf(fa_l, 0.0, down)
		fa_r = lerpf(fa_r, 0.0, down)
		th_l = th_l.lerp(Vector3(0.15, 0, 0.1), down)
		th_r = th_r.lerp(Vector3(0.1, 0, -0.1), down)
		sh_l = lerpf(sh_l, 0.3, down)
		sh_r = lerpf(sh_r, 0.6, down)
		lean = lerpf(lean, 0.0, down)
		if t > 1.1:
			_dive_t = -1.0

	# ---------------- reaching for the ball: get low for a low ball; the keeper
	# rises out of the squat for one that comes through high
	if _reach_w > 0.01 and role != Role.BATTER and role != Role.UMPIRE:
		var lt := to_local(_reach_pt)
		var lowk := clampf((0.85 - lt.y) / 0.7, 0.0, 1.0) * _reach_w
		if role == Role.KEEPER:
			var rise := clampf((lt.y - 0.45) / 0.7, 0.0, 1.0) * _reach_w
			th_l = th_l.lerp(Vector3(-0.55, 0, 0.3), rise)
			th_r = th_r.lerp(Vector3(-0.55, 0, -0.3), rise)
			sh_l = lerpf(sh_l, 0.7, rise)
			sh_r = lerpf(sh_r, 0.7, rise)
			lean = lerpf(lean, 0.25, rise)
		elif lowk > 0.0:
			th_l = th_l.lerp(Vector3(-1.0, 0, 0.25), lowk)
			th_r = th_r.lerp(Vector3(-0.35, 0, -0.2), lowk)
			sh_l = lerpf(sh_l, 1.2, lowk)
			sh_r = lerpf(sh_r, 1.3, lowk)
			lean = lerpf(lean, 0.95, lowk)
			head_pitch = lerpf(head_pitch, -0.5, lowk)

	# ---------------- head look
	if look_point is Vector3 and _dive_t < 0.0:
		var lp: Vector3 = look_point
		var d := to_local(lp)
		var want := atan2(d.x * _hand(), d.z) - body_yaw - twist
		head_yaw = clampf(wrapf(want, -PI, PI), -1.3, 1.3)

	# ---------------- apply
	leg_l.rotation = th_l
	leg_r.rotation = th_r
	shin_l.rotation = Vector3(sh_l, 0, 0)
	shin_r.rotation = Vector3(sh_r, 0, 0)
	chest.rotation = Vector3(lean, twist, 0)
	head.rotation = Vector3(-head_pitch, head_yaw, 0)
	body.rotation = Vector3(body_roll.x, body_yaw, body_roll.z)
	if role == Role.BATTER and bat_rig != null and _act_t < 0.0 and (_dive_t < 0.0):
		if use_dir:
			_pose_bat_dir(bat_dir, bat_face)
		else:
			_pose_bat(theta, bat_yaw)
	else:
		arm_l.rotation = ua_l
		arm_r.rotation = ua_r
		arm_l.scale = Vector3.ONE
		arm_r.scale = Vector3.ONE
		fore_l.rotation = Vector3(fa_l, 0, 0)
		fore_r.rotation = Vector3(fa_r, 0, 0)
		if bat_rig != null:
			bat_rig.rotation = Vector3(0, 0, 0.5)
		if _reach_w > 0.01 and role != Role.BATTER and role != Role.UMPIRE:
			_apply_reach()
	# keep the lowest foot on the ground
	var reach := maxf(_leg_reach(leg_l, shin_l), _leg_reach(leg_r, shin_r))
	var ground_y := reach - HIP_Y
	if _dive_t >= 0.0:
		ground_y = 0.0
	body.position = Vector3(body_shift.x, ground_y + lift, body_shift.z)
	if role == Role.BATTER:
		if r > 0.05 and _swing_t < 0.0:
			_step_goal = Vector3.ZERO       # off for a run
			_step_rate = 2.0
		_step = _step.move_toward(_step_goal, _step_rate * delta)
		body.position += _step


## Batting stance only for the batter at the striker's end facing the bowler
## (or whenever `force_stance` is set).
var force_stance := false


func _striker_pose() -> bool:
	return force_stance or (position.z < -6.0 and face_dir.z > 0.3)


func _leg_reach(th: Node3D, sh: Node3D) -> float:
	var foot := th.basis * (Vector3(0, -THIGH, 0) + sh.basis * Vector3(0, -SHIN, 0))
	return -foot.y + 0.06


# Bat directions (grip -> toe) in the figure frame: +Z towards the bowler,
# +X the batter's leg side (mirrored in the scene for a left-hander), +Y up.
const BAT_STANCE := Vector3(-0.12, -0.97, -0.2)
const BAT_BACK := Vector3(-0.3, 0.55, -0.78)        # high backlift towards the slips
const BAT_BACK_SHORT := Vector3(-0.15, -0.2, -0.95)  # defensive: short backlift
const BAT_LEAVE := Vector3(0.15, 0.8, -0.5)         # shouldering arms
const BAT_REST := Vector3(0.1, -0.94, 0.33)          # non-striker leaning on the bat


static func _hit_vec(a: float) -> Vector3:
	var r := deg_to_rad(a)
	return Vector3(sin(r), 0.0, cos(r))


## Shot family from the direction (deg, + leg side).
static func _shot_class(a: float, defend: bool, leave: bool) -> String:
	if leave:
		return "leave"
	if defend:
		return "defend"
	if a > 125.0:
		return "fine_leg"
	if a > 55.0:
		return "leg"
	if a < -125.0:
		return "fine_off"
	if a < -55.0:
		return "off"
	return "drive"


## Key bat directions of each shot family: "mid" (half-way down), "imp" (at
## the ball) and "ft" (follow-through).
func _bat_key(cls: String, which: String, a: float) -> Vector3:
	var h := _hit_vec(a)
	var p := Vector3(h.z, 0.0, -h.x)   # horizontal, square to the shot, toe towards the bowler
	if p.z < 0.0:
		p = -p
	var U := Vector3.UP
	var F := Vector3(0, 0, 1)
	var L := Vector3(1, 0, 0)
	var drive_mid := Vector3(-0.1, -0.45, -0.9)
	var v := Vector3.DOWN
	match cls:
		"drive":
			match which:
				"mid": v = drive_mid
				"imp": v = -U + h * 0.4 - L * 0.12
				_: v = h * 0.55 + U * (1.0 if _swing_loft else 0.5) - F * (0.25 if _swing_loft else 0.0)
		"leg":
			match which:
				"mid": v = -L * 0.7 - F * 0.35 + U * 0.25
				"imp": v = p * 0.8 - U * 0.6 - h * 0.45   # across the body, face to leg
				_: v = h * 0.45 - F * 0.55 + U * 0.6
		"off":
			match which:
				"mid": v = -F * 0.5 + U * 0.6 - L * 0.3
				"imp": v = p * 0.8 - U * 0.5 + h * 0.3
				_: v = h * 0.8 + F * 0.15 + U * (0.6 if _swing_loft else -0.1)
		"fine_leg":
			match which:
				"mid": v = drive_mid
				"imp": v = -U + h * 0.2 + F * 0.15
				_: v = -U * 0.55 + h * 0.6
		"fine_off":
			match which:
				"mid": v = drive_mid
				"imp": v = -U * 0.8 + h * 0.35 - L * 0.2
				_: v = -U * 0.45 + h * 0.7
		"defend":
			match which:
				"mid": v = Vector3(-0.1, -0.7, -0.55)
				_: v = Vector3(-0.1, -1.0, -0.25)   # handle ahead of the blade, dead bat
		"leave":
			v = BAT_LEAVE
	if v.length() < 0.01:
		v = Vector3.DOWN
	return v.normalized()


static func _slerp_dir(a: Vector3, b: Vector3, k: float) -> Vector3:
	k = clampf(k, 0.0, 1.0)
	var an := a.normalized()
	var bn := b.normalized()
	if an.dot(bn) < -0.995:
		bn = (bn + Vector3(0, 0, -0.05)).normalized()   # avoid the undefined antipodal arc
	return an.slerp(bn, k)


## Striker's bat from a figure-frame direction; the blade face turned towards `face`.
func _pose_bat_dir(dir_fig: Vector3, face_fig: Vector3) -> void:
	var cb := body.basis * hips.basis * chest.basis
	var inv := cb.inverse()
	var d := (inv * dir_fig).normalized()
	var y := -d
	var f := inv * face_fig
	var x := f - y * f.dot(y)
	if x.length() < 0.05:
		x = Vector3(0, 0, 1) - y * y.z
		if x.length() < 0.05:
			x = Vector3(1, 0, 0) - y * y.x
	x = x.normalized()
	var z := x.cross(y).normalized()
	bat_rig.basis = Basis(x, y, z)
	_cur_bat_dir = dir_fig.normalized()
	var grip := bat_rig.position + bat_rig.basis * Vector3(0, -GRIP_R, 0)
	_aim_arm(arm_l, fore_l, grip + Vector3(0.0, 0.05, 0.0))
	_aim_arm(arm_r, fore_r, grip + Vector3(0.0, -0.06, 0.0))


## Bat in the vertical bowler-keeper plane of the chest; both arms reach the grip.
func _pose_bat(theta: float, yaw: float) -> void:
	bat_rig.rotation = Vector3(0, yaw, theta)
	_cur_bat_dir = (body.basis * hips.basis * chest.basis * bat_rig.basis * Vector3.DOWN).normalized()
	var grip := bat_rig.position + bat_rig.basis * Vector3(0, -GRIP_R, 0)
	_aim_arm(arm_l, fore_l, grip + Vector3(0.0, 0.05, 0.0))
	_aim_arm(arm_r, fore_r, grip + Vector3(0.0, -0.06, 0.0))


func _aim_arm(ua: Node3D, fa: Node3D, p: Vector3) -> void:
	var dir := p - ua.position
	var d := dir.length()
	if d < 0.01:
		return
	var y := -dir / d
	var ref := Vector3(0, 0, 1)
	if absf(y.dot(ref)) > 0.95:
		ref = Vector3(1, 0, 0)
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	var s := clampf(d / (UPPER + FORE), 0.55, 1.15)
	ua.basis = Basis(x, y * s, z)
	fa.rotation = Vector3.ZERO
