extends Node3D
## A low-poly cricketer built from smooth vertex-coloured tapered meshes (one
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
var _idle_seed := randf() * TAU
var _target_set := false         # until set_target() is called, hold the spawn position

var mirror: Node3D               # parent of the body: x scale -1 for a left-hander
var body: Node3D
var hips: Node3D
var chest: Node3D
var head: Node3D
var foot_l: Node3D
var foot_r: Node3D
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
const SHOULDER_X := 0.215
const ANKLE := 0.38        # knee -> ankle
const FOOT_H := 0.07       # ankle -> sole
const FORE_SLEEVE := 0.31  # umpires: sleeve to the elbow and beyond
const BAT_RIG_POS := Vector3(0, 0.36, 0.3)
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
	var glove := Color(0.96, 0.96, 0.92) if role == Role.BATTER else (Color(0.80, 0.30, 0.16) if role == Role.KEEPER else skin)
	var ck := "%s_%s_%s_%s_%d" % [top.to_html(), trousers.to_html(), accent.to_html(), skin.to_html(), role]

	mirror = Node3D.new()
	mirror.scale.x = _hand()
	add_child(mirror)
	body = Node3D.new()
	body.name = "Body"
	mirror.add_child(body)
	hips = _joint(body, Vector3(0, HIP_Y, 0))
	_part(hips, "hips" + ck, func(k):
		k.loft([[Vector3(0, -0.13, 0), 0.13, 0.1, trousers], [Vector3(0, -0.06, -0.005), 0.175, 0.125, trousers],
			[Vector3(0, 0.03, 0), 0.165, 0.115, trousers], [Vector3(0, 0.09, 0), 0.15, 0.1, trousers]], 10, 0.2))
	# Legs: thigh, shin (with the pad) and a foot on its own ankle joint
	var legs := []
	for side in [1.0, -1.0]:
		var th := _joint(hips, Vector3(side * 0.095, -0.06, 0))
		_part(th, "thigh%s%d" % [ck, int(side)], func(k):
			k.loft([[Vector3(0, 0.06, -0.005), 0.07, 0.085, trousers], [Vector3(0, -0.06, 0), 0.092, 0.105, trousers],
				[Vector3(0, -0.24, 0.004), 0.08, 0.09, trousers], [Vector3(0, -THIGH, 0.002), 0.067, 0.073, trousers]], 8, 0.15)
			if not ump:
				k.box(Vector3(0.014, THIGH * 0.8, 0.045), Vector3(side * 0.083, -THIGH * 0.5, 0), accent, Basis(Vector3(0, 0, 1), side * -0.045))
			if padded:   # knee roll and thigh flap of the pad
				k.loft([[Vector3(0, -THIGH - 0.02, 0.035), 0.09, 0.075, pad], [Vector3(0, -THIGH + 0.07, 0.035), 0.098, 0.082, pad],
					[Vector3(0, -THIGH + 0.15, 0.03), 0.088, 0.075, pad]], 8, 0.3))
		var sh := _joint(th, Vector3(0, -THIGH, 0))
		_part(sh, "shin%s%d" % [ck, int(side)], func(k):
			k.blob(Vector3.ZERO, Vector3(0.067, 0.07, 0.074), trousers, -1.0, 1.0, 8, 4)   # knee
			k.loft([[Vector3(0, 0.0, 0), 0.066, 0.073, trousers], [Vector3(0, -0.12, -0.008), 0.068, 0.076, trousers],
				[Vector3(0, -ANKLE + 0.02, -0.004), 0.06, 0.066, trousers]], 8, 0.15)
			if padded:
				k.loft([[Vector3(0, 0.02, 0.035), 0.09, 0.07, pad], [Vector3(0, -0.14, 0.035), 0.094, 0.072, pad],
					[Vector3(0, -ANKLE + 0.03, 0.03), 0.08, 0.062, pad], [Vector3(0, -ANKLE - 0.005, 0.045), 0.07, 0.066, pad]], 8, 0.35)
				for gx in [-0.032, 0.032]:   # the pad's vertical canes
					k.box(Vector3(0.008, 0.3, 0.012), Vector3(gx, -0.17, 0.104), pad.darkened(0.22)))
		var ft := _joint(sh, Vector3(0, -ANKLE, 0))
		_part(ft, "foot%s%d" % [ck, int(side)], func(k):
			k.loft([[Vector3(0, 0.045, -0.005), 0.042, 0.055, shoe], [Vector3(0, 0.0, 0.03), 0.047, 0.105, shoe],
				[Vector3(0, -0.05, 0.045), 0.052, 0.14, shoe]], 8, 0.3)
			k.loft([[Vector3(0, -0.045, 0.045), 0.055, 0.144, shoe.darkened(0.45)],
				[Vector3(0, -FOOT_H, 0.045), 0.053, 0.142, shoe.darkened(0.45)]], 8, 0.3))
		legs.append([th, sh, ft])
	leg_l = legs[0][0]
	shin_l = legs[0][1]
	foot_l = legs[0][2]
	leg_r = legs[1][0]
	shin_r = legs[1][1]
	foot_r = legs[1][2]
	# Chest
	chest = _joint(hips, Vector3(0, 0.04, 0))
	torso = _part(chest, "chest" + ck, func(k):
		if ump:   # long coat, open over the hips
			k.loft([[Vector3(0, -0.24, 0), 0.215, 0.155, top.darkened(0.06)], [Vector3(0, 0.08, 0), 0.175, 0.125, top],
				[Vector3(0, 0.32, 0.004), 0.205, 0.135, top], [Vector3(0, 0.45, -0.005), 0.19, 0.105, top],
				[Vector3(0, 0.52, -0.01), 0.075, 0.065, top]], 10, 0.25)
			k.box(Vector3(0.018, 0.5, 0.01), Vector3(0, 0.1, 0.143), UMP_COAT.darkened(0.3))
		else:
			k.loft([[Vector3(0, 0.0, 0), 0.168, 0.118, top], [Vector3(0, 0.05, 0), 0.165, 0.118, accent],
				[Vector3(0, 0.05, 0), 0.168, 0.119, top], [Vector3(0, 0.14, 0.004), 0.165, 0.118, top],
				[Vector3(0, 0.33, 0.006), 0.198, 0.132, top], [Vector3(0, 0.45, -0.005), 0.185, 0.105, top],
				[Vector3(0, 0.52, -0.01), 0.075, 0.065, top]], 10, 0.25)
			k.box(Vector3(0.06, 0.07, 0.012), Vector3(0.085, 0.36, 0.125), accent)
		k.loft([[Vector3(0, 0.495, -0.008), 0.085, 0.076, accent], [Vector3(0, 0.535, -0.008), 0.068, 0.066, accent]], 8)
		k.loft([[Vector3(0, 0.5, -0.008), 0.052, 0.055, skin], [Vector3(0, 0.63, 0), 0.05, 0.055, skin]], 8))
	# Head
	head = _joint(chest, Vector3(0, SHOULDER_Y + 0.15, 0))
	head.scale = Vector3.ONE * 1.08
	var hair := Color(0.15, 0.1, 0.07)
	_part(head, "head" + ck, func(k):
		k.loft([[Vector3(0, -0.125, 0.025), 0.035, 0.04, skin], [Vector3(0, -0.085, 0.015), 0.062, 0.078, skin],
			[Vector3(0, -0.01, 0.005), 0.079, 0.096, skin], [Vector3(0, 0.06, 0), 0.08, 0.098, skin],
			[Vector3(0, 0.115, -0.005), 0.05, 0.065, skin]], 10)
		k.box(Vector3(0.022, 0.035, 0.025), Vector3(0, -0.02, 0.105), skin.darkened(0.06))
		for ex in [-0.032, 0.032]:
			k.box(Vector3(0.026, 0.013, 0.01), Vector3(ex, 0.012, 0.094), Color(0.12, 0.1, 0.1))
		if padded:
			var helm := trim.darkened(0.1) if role == Role.BATTER else shirt.darkened(0.15)
			k.blob(Vector3(0, 0.03, -0.008), Vector3(0.108, 0.125, 0.128), helm, -0.1, 1.0, 10)
			k.loft([[Vector3(0, -0.07, -0.05), 0.09, 0.075, helm], [Vector3(0, 0.03, -0.03), 0.107, 0.106, helm]], 10)   # ears and neck
			k.box(Vector3(0.17, 0.014, 0.075), Vector3(0, 0.042, 0.135), helm.darkened(0.1), Basis(Vector3(1, 0, 0), 0.15))
			for gy in [-0.035, -0.072, -0.105]:
				k.box(Vector3(0.15, 0.011, 0.012), Vector3(0, gy, 0.127), Color(0.62, 0.64, 0.68))
		elif ump:
			k.blob(Vector3(0, 0.0, -0.02), Vector3(0.086, 0.1, 0.09), hair, -0.55, 0.7, 10)
			k.loft([[Vector3(0, 0.052, 0), 0.185, 0.2, UMP_HAT.darkened(0.12)], [Vector3(0, 0.068, 0), 0.18, 0.195, UMP_HAT]], 12)
			k.loft([[Vector3(0, 0.066, -0.004), 0.1, 0.116, Color(0.13, 0.14, 0.18)], [Vector3(0, 0.092, -0.004), 0.098, 0.114, Color(0.13, 0.14, 0.18)],
				[Vector3(0, 0.092, -0.004), 0.098, 0.114, UMP_HAT], [Vector3(0, 0.15, -0.004), 0.088, 0.1, UMP_HAT],
				[Vector3(0, 0.165, -0.004), 0.06, 0.07, UMP_HAT]], 10)
		else:
			k.blob(Vector3(0, 0.0, -0.02), Vector3(0.086, 0.115, 0.092), hair, -0.6, 0.75, 10)
			k.blob(Vector3(0, 0.045, -0.006), Vector3(0.094, 0.1, 0.112), accent, 0.0, 1.0, 10)   # cap
			k.box(Vector3(0.12, 0.012, 0.09), Vector3(0, 0.05, 0.135), accent.darkened(0.12), Basis(Vector3(1, 0, 0), 0.18)))
	# Arms
	var arms := []
	for side in [1.0, -1.0]:
		var ua := _joint(chest, Vector3(side * SHOULDER_X, SHOULDER_Y - 0.08, 0))
		var sleeve := FORE_SLEEVE if ump else 0.17
		_part(ua, "upper%s%d" % [ck, int(side)], func(k):
			k.blob(Vector3(0, 0.0, 0), Vector3(0.068, 0.062, 0.074), top, 0.0, 1.0, 8, 3)
			k.loft([[Vector3(0, 0.0, 0), 0.068, 0.074, top], [Vector3(0, -sleeve + 0.03, 0), 0.062, 0.066, top],
				[Vector3(0, -sleeve + 0.03, 0), 0.063, 0.067, accent if not ump else top],
				[Vector3(0, -sleeve, 0), 0.062, 0.066, accent if not ump else top]], 8)
			if not ump:
				k.loft([[Vector3(0, -0.12, 0), 0.046, 0.05, skin], [Vector3(0, -UPPER - 0.015, 0), 0.038, 0.042, skin]], 8))
		var fa := _joint(ua, Vector3(0, -UPPER, 0))
		var arm_c: Color = top if ump else skin
		var fmi := _part(fa, "fore%s%d" % [ck, int(side)], func(k):
			k.loft([[Vector3(0, 0.02, 0), 0.036, 0.04, arm_c], [Vector3(0, -0.07, 0), 0.042, 0.045, arm_c],
				[Vector3(0, -FORE + 0.05, 0), 0.029, 0.031, arm_c]], 8)
			if role == Role.KEEPER:
				k.loft([[Vector3(0, -FORE + 0.1, 0), 0.05, 0.05, glove.darkened(0.25)], [Vector3(0, -FORE + 0.04, 0), 0.052, 0.055, glove],
					[Vector3(0, -FORE - 0.04, 0.005), 0.078, 0.05, glove], [Vector3(0, -FORE - 0.12, 0.01), 0.055, 0.035, glove]], 8, 0.2)
			elif role == Role.BATTER:
				k.loft([[Vector3(0, -FORE + 0.09, 0), 0.046, 0.046, glove], [Vector3(0, -FORE + 0.02, 0), 0.054, 0.054, glove],
					[Vector3(0, -FORE - 0.05, 0), 0.05, 0.052, glove]], 8, 0.25)
			else:
				k.loft([[Vector3(0, -FORE + 0.055, 0), 0.03, 0.032, skin], [Vector3(0, -FORE, 0.004), 0.034, 0.042, skin],
					[Vector3(0, -FORE - 0.085, 0.012), 0.022, 0.032, skin]], 8, 0.2))
		fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		arms.append([ua, fa])
	arm_l = arms[0][0]
	fore_l = arms[0][1]
	arm_r = arms[1][0]
	fore_r = arms[1][1]
	if role == Role.BATTER:
		# Full-size bat: 0.86 m from the top of the handle to the toe. The batting swing relies on these lengths.
		bat_rig = _joint(chest, BAT_RIG_POS)
		bat = _joint(bat_rig, Vector3.ZERO)
		_part(bat, "bat", func(k):
			var grip := Color(0.12, 0.12, 0.14)
			var wood := Color(0.90, 0.80, 0.58)
			k.loft([[Vector3(0, -GRIP_R + 0.03, 0), 0.02, 0.02, grip], [Vector3(0, -GRIP_R - 0.24, 0), 0.017, 0.018, grip]], 8)
			k.loft([[Vector3(0, -GRIP_R - 0.22, 0), 0.018, 0.02, wood], [Vector3(0, -GRIP_R - 0.29, 0), 0.02, 0.054, wood],
				[Vector3(-0.006, -GRIP_R - 0.68, 0), 0.032, 0.055, wood], [Vector3(-0.004, -GRIP_R - 0.8, 0), 0.02, 0.054, wood],
				[Vector3(0, -GRIP_R - 0.83, 0), 0.014, 0.045, wood.darkened(0.15)]], 8, 0.7))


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
	var mv := 0.0
	if moving:
		var step := minf(dist, speed * delta)
		position += to / dist * step
		_turn_to(to / dist, delta * 10.0)
		mv = step / maxf(delta, 0.0001)
	_dist_left = dist
	# The drawn gait catches up with the real speed over a fraction of a second, so setting off
	# leans in and pulling up leans back.
	_surge = lerpf(_surge, clampf((mv - _gait_v) / 6.5, -1.0, 1.0), clampf(delta * 14.0, 0.0, 1.0))
	_gait_v = move_toward(_gait_v, mv, delta * (22.0 if mv > _gait_v else 30.0))
	_phase = fposmod(_phase + delta * maxf(_gait_v, 0.8) * PI / _step_len(_gait_v), TAU)
	_run_k = move_toward(_run_k, 1.0 if moving else 0.0, delta * 5.0)
	if not moving:
		_watch_ball(delta)
	_auto_gather(dist)
	_update_reach(delta)
	if role == Role.UMPIRE:
		_update_ump_watch(delta)
	if face_dir.length() > 0.01:
		var want := atan2(face_dir.x, face_dir.z)
		if _last_pos == Vector3.INF or _last_pos.distance_to(position) > 2.0:
			rotation.y = want   # just placed here: no turning on the spot
		else:
			rotation.y = lerp_angle(rotation.y, want, 1.0 - exp(-delta * 12.0))
	_last_pos = position
	_animate(delta)


var _last_pos := Vector3.INF
var _gait_v := 0.0       # speed the legs are showing (m/s)
var _surge := 0.0        # -1 pulling up .. 1 setting off
var _dist_left := 0.0
var _pose_q := {}        # joint -> last shown rotation, for easing between poses


## Metres covered per step: a stroll takes short steps, a sprint long ones.
static func _step_len(v: float) -> float:
	return clampf(0.45 + 0.21 * v, 0.55, 1.9)


## One leg of the walk / run cycle: [thigh, knee]. ph 0 = foot reaching forward to land,
## 0..PI on the ground, PI..TAU swinging through.
static func _gait_leg(ph: float, amp: float, run: float) -> Array:
	var swing := maxf(0.0, -sin(ph + 0.3))
	var thigh := -(lerpf(0.06, 0.2, run) + amp * cos(ph))
	var knee := lerpf(0.07, 0.24, run) + lerpf(0.85, 1.65, run) * pow(swing, 1.2)
	return [thigh, knee]


func _turn_to(d: Vector3, k: float) -> void:
	var a := lerp_angle(atan2(face_dir.x, face_dir.z), atan2(d.x, d.z), clampf(k, 0.0, 1.0))
	face_dir = Vector3(sin(a), 0, cos(a))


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
	_hands_to(tgt + Vector3(0.07, 0, 0), tgt - Vector3(0.07, 0, 0), _reach_w)


## Blends both arms from their current pose to hands at two points (chest space).
func _hands_to(l: Vector3, r: Vector3, w: float) -> void:
	for e in [[arm_l, fore_l, l], [arm_r, fore_r, r]]:
		var ua: Node3D = e[0]
		var fa: Node3D = e[1]
		var qu := ua.quaternion
		var qf := fa.quaternion
		_aim_arm(ua, fa, e[2])
		ua.quaternion = qu.slerp(ua.quaternion, w)
		fa.quaternion = qf.slerp(fa.quaternion, w)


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
	_turn_to(d.normalized(), delta * 5.0)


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

	var hip_yaw := 0.0
	var hip_roll := 0.0
	var hands := []                   # [left, right, weight]: hands placed at points in chest space

	var r := _run_k
	var breath := sin(_t * 2.2) * 0.015
	lean = breath
	ua_l.z = 0.12 + breath
	ua_r.z = -0.12 - breath
	var run := smoothstep(2.0, 4.6, _gait_v)   # 0 walking .. 1 running
	if r > 0.01:
		var c := cos(_phase)
		var amp := asin(clampf(_step_len(_gait_v) / (PI * 0.88), 0.0, 0.8)) * lerpf(1.25, 1.0, run)
		var gl := _gait_leg(_phase, amp, run)
		var gr := _gait_leg(_phase + PI, amp, run)
		th_l.x = gl[0] * r
		th_r.x = gr[0] * r
		sh_l = gl[1] * r
		sh_r = gr[1] * r
		var arm := lerpf(0.4, 0.85, run) * r
		ua_l.x = (c * arm + 0.12 * run) * r
		ua_r.x = (-c * arm + 0.12 * run) * r
		fa_l = -lerpf(0.25, 1.45 + 0.25 * c, run) * r
		fa_r = -lerpf(0.25, 1.45 - 0.25 * c, run) * r
		hip_yaw = -lerpf(0.08, 0.16, run) * c * r
		hip_roll = lerpf(0.03, 0.05, run) * sin(_phase) * r
		twist = lerpf(0.06, 0.2, run) * c * r
		body_shift.x = 0.02 * sin(_phase) * r
		head_yaw = -twist
		lean = lerpf(lean, lerpf(0.04, 0.22, run) + _surge * 0.3, r)
	if r < 0.99 and role == Role.FIELDER and not ready_pose:
		# Between balls: shift the weight from foot to foot, hands on hips now and then.
		var k0 := 1.0 - r
		var sway := sin(_t * 0.55 + _idle_seed)
		body_shift.x += 0.035 * sway * k0
		hip_roll += 0.05 * sway * k0
		th_l.z = 0.07 * k0
		th_r.z = -0.07 * k0
		sh_l = lerpf(sh_l, 0.22 * maxf(0.0, -sway), k0)
		th_l.x = lerpf(th_l.x, -0.12 * maxf(0.0, -sway), k0)
		sh_r = lerpf(sh_r, 0.22 * maxf(0.0, sway), k0)
		th_r.x = lerpf(th_r.x, -0.12 * maxf(0.0, sway), k0)
		head_yaw = lerpf(head_yaw, 0.35 * sin(_t * 0.31 + _idle_seed * 2.0), k0)
		var hh := smoothstep(0.35, 0.7, sin(_t * 0.4 + _idle_seed * 3.0)) * k0
		if hh > 0.0:
			hands = [Vector3(0.2, 0.05, 0.05), Vector3(-0.2, 0.05, 0.05), hh]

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
				body_yaw = 0.7 * idle   # half turned towards the pitch, watching the bowler come past
				head_yaw = -0.35 * idle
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
					head_pitch = 0.5 * idle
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
					head_pitch = 0.45 * idle
					# hands cupped in front, rocking gently on the balls of the feet
					var rock := sin(_t * 3.1 + _idle_seed)
					body_shift.x += 0.025 * rock * idle
					body_shift.z += 0.04 * idle
					hands = [Vector3(0.12, 0.02, 0.4), Vector3(-0.12, 0.02, 0.4), idle]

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
			# leaning on the bat: toe grounded just in front, hands on the handle
			use_dir = true
			bat_dir = BAT_REST
			bat_face = Vector3(0, 0, 1)
		elif _swing_t < 0.0:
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
	var carry := 0.0     # batter running: bat in one hand, arms pumping
	var slide := 0.0     # ... and reaching out to ground it over the last couple of metres
	if role == Role.BATTER and r > 0.05 and _swing_t < 0.0:
		carry = _ease((r - 0.05) / 0.55)
		if _gait_v > 4.0:
			slide = _ease(1.0 - _dist_left / 2.4) * carry
			lean += 0.45 * slide
			ua_r = ua_r.lerp(Vector3(-1.15, 0, -0.1), slide)
			fa_r = lerpf(fa_r, -0.1, slide)
	_bat_theta = theta

	# ---------------- other actions
	if _act_t >= 0.0:
		_act_t += delta
		var t := _act_t
		var dur := 0.6
		match _act:
			"throw":
				# step in with the front foot, arm drawn back, then over the top and across the body
				dur = 0.62
				var k1 := _ease(t / 0.14)
				var k2 := _ease((t - 0.13) / 0.12)
				var w := k1 * (1.0 - _ease((t - 0.34) / 0.28))
				# (once over the top, the same angle a full turn back: the arm drops, not swings up again)
				var over := lerpf(PI * 0.62, PI * 1.78, k2) - (TAU if k2 >= 1.0 else 0.0)
				ua_r = ua_r.lerp(Vector3(over, 0, lerpf(-0.5, 0.15, k2)), w)
				fa_r = lerpf(fa_r, lerpf(-1.7, -0.1, k2), w)
				ua_l = ua_l.lerp(Vector3(lerpf(-PI * 0.52, 0.5, k2), 0, 0.25), w)
				fa_l = lerpf(fa_l, lerpf(-0.1, -1.2, k2), w)
				twist = lerpf(twist, lerpf(-0.75, 0.55, k2), w)
				lean = lerpf(lean, lerpf(-0.12, 0.5, k2), w)
				th_l = th_l.lerp(Vector3(lerpf(-0.75, -0.5, k2), 0, 0.05), w)
				sh_l = lerpf(sh_l, lerpf(0.5, 0.35, k2), w)
				th_r = th_r.lerp(Vector3(lerpf(0.15, 0.6, k2), 0, -0.1), w)
				sh_r = lerpf(sh_r, lerpf(0.4, 0.7, k2), w)
				head_yaw = lerpf(head_yaw, -twist, w)
			"celebrate":
				dur = 1.8
				var j := absf(sin(t * 8.0)) * (1.0 - _ease((t - 1.4) / 0.4))
				lift += j * 0.28
				ua_l = Vector3(-PI + 0.25, 0, 0.45)
				ua_r = Vector3(-PI + 0.25, 0, -0.45)
				fa_l = -0.2 * j
				fa_r = -0.2 * j
				if _idle_seed > PI:   # some punch the air with one fist instead
					ua_l = Vector3(-0.5, 0, 0.5)
					fa_l = -1.9
				sh_l = 0.25 + 0.75 * j   # heels kick up in the jump
				sh_r = 0.25 + 0.45 * j
				th_l = Vector3(-0.2 - 0.25 * j, 0, 0.12)
				th_r = Vector3(-0.15, 0, -0.12)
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
		lift += sin(clampf(t / 0.3, 0.0, 1.0) * PI) * 0.25 + 0.07 * down
		ua_l = ua_l.lerp(Vector3(-PI + 0.15, 0, 0.15), down)
		ua_r = ua_r.lerp(Vector3(-PI + 0.15, 0, -0.15), down)
		fa_l = lerpf(fa_l, 0.0, down)
		fa_r = lerpf(fa_r, 0.0, down)
		th_l = th_l.lerp(Vector3(0.15, 0, 0.1), down)
		th_r = th_r.lerp(Vector3(0.1, 0, -0.1), down)
		sh_l = lerpf(sh_l, 0.3, down)
		sh_r = lerpf(sh_r, 0.6, down)
		lean = lerpf(lean, 0.0, down)
		# up again through one knee
		var kneel := _ease((t - 0.72) / 0.2) * (1.0 - _ease((t - 0.92) / 0.25))
		th_l = th_l.lerp(Vector3(-1.45, 0, 0.1), kneel)
		sh_l = lerpf(sh_l, 1.5, kneel)
		sh_r = lerpf(sh_r, 1.5, kneel)
		lean = lerpf(lean, 0.5, kneel)
		if t > 1.17:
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
			th_l = th_l.lerp(Vector3(-1.45, 0, 0.25), lowk)
			th_r = th_r.lerp(Vector3(-0.6, 0, -0.2), lowk)
			sh_l = lerpf(sh_l, 1.75, lowk)
			sh_r = lerpf(sh_r, 1.85, lowk)
			lean = lerpf(lean, 1.0, lowk)
			head_pitch = lerpf(head_pitch, 0.35, lowk)

	# ---------------- head look
	if look_point is Vector3 and _dive_t < 0.0:
		var lp: Vector3 = look_point
		var d := to_local(lp)
		var want := atan2(d.x * _hand(), d.z) - body_yaw - twist
		head_yaw = clampf(wrapf(want, -PI, PI), -1.3, 1.3)

	# ---------------- apply
	# Ease between poses so nothing snaps when an action starts or ends. Timed actions (batting,
	# bowling) are shown exactly as posed.
	var ek := 1.0
	if _swing_t < 0.0 and _gather_t < 0.0:
		ek = 1.0 - exp(-delta * (45.0 if _act == "throw" and _act_t >= 0.0 else 26.0))
	_ease_joint(leg_l, Basis.from_euler(th_l), ek)
	_ease_joint(leg_r, Basis.from_euler(th_r), ek)
	_ease_joint(shin_l, Basis.from_euler(Vector3(sh_l, 0, 0)), ek)
	_ease_joint(shin_r, Basis.from_euler(Vector3(sh_r, 0, 0)), ek)
	# soles flat on the turf as far as the ankle bends; a trailing foot points its toes
	foot_l.rotation = Vector3(clampf(-(th_l.x + sh_l), -0.4, 0.5), 0, -th_l.z)
	foot_r.rotation = Vector3(clampf(-(th_r.x + sh_r), -0.4, 0.5), 0, -th_r.z)
	hips.rotation = Vector3(0, hip_yaw, hip_roll)
	_ease_joint(chest, Basis.from_euler(Vector3(lean, twist - hip_yaw, -hip_roll)), ek)
	_ease_joint(head, Basis.from_euler(Vector3(-head_pitch, head_yaw, 0)), ek)
	body.rotation = Vector3(body_roll.x, body_yaw, body_roll.z)
	if role == Role.BATTER and bat_rig != null and _act_t < 0.0 and (_dive_t < 0.0):
		if use_dir:
			_pose_bat_dir(bat_dir, bat_face)
		else:
			_pose_bat(theta, bat_yaw)
		if carry > 0.0:
			_pose_bat_carry(ua_l, ua_r, fa_l, fa_r, slide, carry)
	else:
		arm_l.scale = Vector3.ONE
		arm_r.scale = Vector3.ONE
		_ease_joint(arm_l, Basis.from_euler(ua_l), ek)
		_ease_joint(arm_r, Basis.from_euler(ua_r), ek)
		_ease_joint(fore_l, Basis.from_euler(Vector3(fa_l, 0, 0)), ek)
		_ease_joint(fore_r, Basis.from_euler(Vector3(fa_r, 0, 0)), ek)
		if bat_rig != null:
			_bat_in_hand(Vector3(0.1, 0.5, 0.85))
		if hands.size() == 3 and _act_t < 0.0 and _dive_t < 0.0 and _swing_t < 0.0 and _gather_t < 0.0:
			_hands_to(hands[0], hands[1], hands[2])
		if _reach_w > 0.01 and role != Role.BATTER and role != Role.UMPIRE:
			_apply_reach()
	# keep the lowest foot on the ground
	var reach := maxf(_leg_reach(leg_l, shin_l, foot_l), _leg_reach(leg_r, shin_r, foot_r))
	var ground_y := reach - HIP_Y
	if r * run > 0.0:
		# running: both feet leave the ground between strides and the hips stay nearly level
		var level := -0.055 + 0.03 * cos(_phase * 2.0)
		ground_y = lerpf(ground_y, maxf(ground_y, level), r * run)
	if _dive_t >= 0.0:
		ground_y = lerpf(ground_y, 0.0, clampf(absf(body_roll.x) + absf(body_roll.z), 0.0, 1.0))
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


## How far below the hip joint this leg's sole reaches (heel or toe, whichever is lower).
func _leg_reach(th: Node3D, sh: Node3D, ft: Node3D) -> float:
	var sb := sh.basis
	var low := -INF
	for z in [-0.09, 0.17]:
		var p := th.basis * (Vector3(0, -THIGH, 0) + sb * (Vector3(0, -ANKLE, 0) + ft.basis * Vector3(0, -FOOT_H, z)))
		low = maxf(low, -p.y)
	return low + 0.06


func _ease_joint(j: Node3D, goal: Basis, k: float) -> void:
	var q := goal.get_rotation_quaternion()
	if k < 1.0 and _pose_q.has(j):
		q = (_pose_q[j] as Quaternion).slerp(q, k)
	_pose_q[j] = q
	j.quaternion = q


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
	bat_rig.transform = Transform3D(Basis(x, y, z), BAT_RIG_POS)
	_cur_bat_dir = dir_fig.normalized()
	var grip := bat_rig.position + bat_rig.basis * Vector3(0, -GRIP_R, 0)
	_aim_arm(arm_l, fore_l, grip + Vector3(0.0, 0.05, 0.0))
	_aim_arm(arm_r, fore_r, grip + Vector3(0.0, -0.06, 0.0))


## Bat in the vertical bowler-keeper plane of the chest; both arms reach the grip.
func _pose_bat(theta: float, yaw: float) -> void:
	bat_rig.position = BAT_RIG_POS
	bat_rig.rotation = Vector3(0, yaw, theta)
	_cur_bat_dir = (body.basis * hips.basis * chest.basis * bat_rig.basis * Vector3.DOWN).normalized()
	var grip := bat_rig.position + bat_rig.basis * Vector3(0, -GRIP_R, 0)
	_aim_arm(arm_l, fore_l, grip + Vector3(0.0, 0.05, 0.0))
	_aim_arm(arm_r, fore_r, grip + Vector3(0.0, -0.06, 0.0))


## Holds the bat in the right hand, the blade pointing along `dir_fig` (figure frame).
func _bat_in_hand(dir_fig: Vector3) -> void:
	var hand := arm_r.position + arm_r.basis * (Vector3(0, -UPPER, 0) + fore_r.basis * Vector3(0, -FORE, 0))
	var y := -((body.basis * hips.basis * chest.basis).inverse() * dir_fig).normalized()
	var x := (Vector3(1, 0, 0) - y * y.x).normalized()
	var b := Basis(x, y, x.cross(y).normalized())
	bat_rig.transform = Transform3D(b, hand + y * (GRIP_R + 0.04))


## Running between the wickets: arms pump with the bat in one hand; `slide` 0..1 stretches it out
## in front to ground it. `k` blends from the two-handed pose already set.
func _pose_bat_carry(ua_l: Vector3, ua_r: Vector3, fa_l: float, fa_r: float, slide: float, k: float) -> void:
	var from := [arm_l.quaternion, arm_r.quaternion, fore_l.quaternion, fore_r.quaternion]
	var to := [Basis.from_euler(ua_l), Basis.from_euler(ua_r),
		Basis.from_euler(Vector3(fa_l, 0, 0)), Basis.from_euler(Vector3(fa_r, 0, 0))]
	var joints := [arm_l, arm_r, fore_l, fore_r]
	for i in 4:
		joints[i].scale = Vector3.ONE
		joints[i].quaternion = (from[i] as Quaternion).slerp((to[i] as Basis).get_rotation_quaternion(), k)
	var two_handed := bat_rig.transform
	_bat_in_hand(Vector3(0.0, lerpf(-0.25 - 0.35 * ua_r.x, -0.5, slide), 0.9))
	bat_rig.transform = two_handed.interpolate_with(bat_rig.transform, k)
	_cur_bat_dir = (body.basis * hips.basis * chest.basis * bat_rig.basis * Vector3.DOWN).normalized()


## Two-bone arm: puts the hand at `p` (chest space), the elbow bending down and outwards.
func _aim_arm(ua: Node3D, fa: Node3D, p: Vector3) -> void:
	var dir := p - ua.position
	var d := dir.length()
	if d < 0.01:
		return
	dir /= d
	# a little stretch hides the last few centimetres when the hands can't quite get there
	var s := clampf(d / (UPPER + FORE), 1.0, 1.15)
	var l := clampf(d / s, 0.12, UPPER + FORE - 0.002)
	var pole := Vector3(0.55 * signf(ua.position.x), -0.7, -0.45)
	pole = pole - dir * pole.dot(dir)
	if pole.length() < 0.05:
		pole = Vector3(0, 0, -1) - dir * -dir.z
	pole = pole.normalized()
	var ca := clampf((UPPER * UPPER + l * l - FORE * FORE) / (2.0 * UPPER * l), -1.0, 1.0)
	var up_dir := dir * ca + pole * sqrt(1.0 - ca * ca)
	# elbow hinge axis: turning the forearm by a negative angle about local x brings it to the target
	var y := -up_dir
	var x := dir.cross(pole).normalized()
	ua.basis = Basis(x, y * s, x.cross(y).normalized())
	var cb := clampf((UPPER * UPPER + FORE * FORE - l * l) / (2.0 * UPPER * FORE), -1.0, 1.0)
	fa.rotation = Vector3(-(PI - acos(cb)), 0, 0)
