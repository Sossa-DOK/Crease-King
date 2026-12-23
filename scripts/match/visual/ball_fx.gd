extends Node3D
## Ball readability helper: a fading camera-facing trail behind the ball, a dark
## outline shell, and a minimum size on screen so the ball stays a few pixels
## wide at 640x360 without looking as big as a head. Purely visual; it only reads ball.position.
##
## Hook (match.gd, end of _make_ball()):
##   var fx := BallFx.new(); fx.ball = ball_mesh; add_child(fx)
## with  const BallFx = preload("res://scripts/match/visual/ball_fx.gd")

var ball: Node3D
var max_points := 14
const MESH_R := 0.08      # radius of the ball mesh at scale 1
const MIN_R := 0.045      # smallest drawn radius in metres (a real ball is 0.036)
const MIN_PX := 2.0       # ... and on screen, in 640x360 pixels
var max_len := 4.5
var color := Color(1.0, 0.86, 0.35)

## Pitch wear: a scuff is left on the strip wherever the ball bounces on it
## (one MultiMesh = one draw call; marks build up over the match).
var wear_max := 48
var _wear: MultiMeshInstance3D
var _wear_n := 0
var _vy := 0.0
var _prev_p := Vector3.INF

var _pts: Array[Vector3] = []
var _im := ImmediateMesh.new()
var _mi := MeshInstance3D.new()
var _outline: MeshInstance3D
var _last := Vector3.INF


func _ready() -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	_mi.mesh = _im
	_mi.material_override = m
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mi.top_level = true
	add_child(_mi)
	if ball is MeshInstance3D:
		_outline = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.08 * 1.35
		sm.height = 0.16 * 1.35
		sm.radial_segments = 8
		sm.rings = 4
		_outline.mesh = sm
		var om := StandardMaterial3D.new()
		om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		om.albedo_color = Color(0.08, 0.02, 0.02)
		om.cull_mode = BaseMaterial3D.CULL_FRONT   # inverted hull = outline
		_outline.material_override = om
		_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ball.add_child(_outline)


func _make_wear() -> void:
	var qm := QuadMesh.new()
	qm.size = Vector2(0.16, 0.11)
	qm.orientation = PlaneMesh.FACE_Y
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.42, 0.31, 0.2, 0.55)
	qm.material = m
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = qm
	mm.instance_count = wear_max
	mm.visible_instance_count = 0
	_wear = MultiMeshInstance3D.new()
	_wear.multimesh = mm
	_wear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wear.top_level = true
	add_child(_wear)


func _add_wear(p: Vector3) -> void:
	if _wear == null:
		_make_wear()
	var mm := _wear.multimesh
	var i := _wear_n % wear_max
	var b := Basis(Vector3.UP, randf() * TAU).scaled(Vector3.ONE * randf_range(0.8, 1.25))
	mm.set_instance_transform(i, Transform3D(b, Vector3(p.x, 0.012 + 0.0005 * float(i % 8), p.z)))
	_wear_n += 1
	mm.visible_instance_count = mini(_wear_n, wear_max)


## Forget all pitch marks (e.g. a new match).
func clear_wear() -> void:
	_wear_n = 0
	if _wear != null:
		_wear.multimesh.visible_instance_count = 0


func _detect_bounce(p: Vector3, delta: float) -> void:
	if _prev_p == Vector3.INF or _prev_p.distance_to(p) > 6.0 or delta <= 0.0:
		_prev_p = p
		_vy = 0.0
		return
	var vy := (p.y - _prev_p.y) / delta
	# the lowest sample (the previous frame) is within one frame of the bounce
	if _vy < -0.5 and vy >= 0.0 and _prev_p.y < 0.6 and absf(_prev_p.x) < 1.4 and absf(_prev_p.z) < 10.0:
		_add_wear(_prev_p)
	_vy = vy
	_prev_p = p


func clear() -> void:
	_pts.clear()
	_last = Vector3.INF


func _process(_delta: float) -> void:
	_im.clear_surfaces()
	if ball == null or not is_instance_valid(ball) or not ball.is_visible_in_tree():
		clear()
		_prev_p = Vector3.INF
		return
	var p := ball.global_position
	_detect_bounce(p, _delta)
	var cam := get_viewport().get_camera_3d()
	# distance-based scaling for readability
	var rad := MIN_R
	if cam != null:
		var d := cam.global_position.distance_to(p)
		var px_per_m := 180.0 / maxf(0.1, d * tan(deg_to_rad(cam.fov) * 0.5))
		rad = maxf(MIN_R, MIN_PX / px_per_m)
		ball.scale = Vector3.ONE * (rad / MESH_R)
	if _last != Vector3.INF and _last.distance_to(p) > 6.0:
		clear()   # teleported (new delivery) – don't draw a streak across the ground
	_last = p
	if _pts.is_empty() or _pts[_pts.size() - 1].distance_to(p) > 0.05:
		_pts.append(p)
	elif not _pts.is_empty():
		# stationary: let the trail shrink away
		_pts.remove_at(0)
	while _pts.size() > max_points:
		_pts.remove_at(0)
	var total := 0.0
	for i in range(_pts.size() - 1, 0, -1):
		total += _pts[i].distance_to(_pts[i - 1])
		if total > max_len:
			for j in i - 1:
				_pts.remove_at(0)
			break
	if _pts.size() < 2 or cam == null:
		return
	var n := _pts.size()
	var cpos := cam.global_position
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _mi.material_override)
	for i in n:
		var a := _pts[i]
		var dir := (_pts[mini(i + 1, n - 1)] - _pts[maxi(i - 1, 0)])
		if dir.length() < 1e-4:
			dir = Vector3.FORWARD
		var side := dir.cross(cpos - a).normalized()
		var f := float(i) / float(n - 1)
		var w := rad * 0.95 * (0.3 + 0.7 * f)
		var c := color
		c.a = 0.1 + 0.6 * f
		_im.surface_set_color(c)
		_im.surface_add_vertex(a + side * w)
		_im.surface_set_color(c)
		_im.surface_add_vertex(a - side * w)
	_im.surface_end()
