extends RefCounted
## Builds the ground: sky, light, outfield with mowing stripes, pitch, creases,
## stumps, boundary rope, boards, sight screens, stands with a MultiMesh crowd,
## roofs, scoreboard, floodlights and trees. Almost everything static is
## batched into a handful of vertex-coloured meshes (see visual/mesh_kit.gd).

const BP = preload("res://scripts/core/ball_physics.gd")
const Figure = preload("res://scripts/match/figure.gd")
const Kit = preload("res://scripts/match/visual/mesh_kit.gd")

# Palette (sRGB). Warm, sunny, slightly saturated.
const GRASS_A := Color(0.21, 0.45, 0.15)
const GRASS_B := Color(0.29, 0.55, 0.20)
const GRASS_EDGE := Color(0.18, 0.36, 0.13)
const APRON := Color(0.17, 0.32, 0.12)
const PITCH := Color(0.67, 0.57, 0.41)
const PITCH_WORN := Color(0.50, 0.38, 0.25)
const CHALK := Color(0.97, 0.97, 0.94)
const CONCRETE := Color(0.62, 0.60, 0.56)
const CONCRETE_DK := Color(0.44, 0.43, 0.42)
const ROOF := Color(0.80, 0.80, 0.82)
const STEEL := Color(0.34, 0.36, 0.40)
const SIGHT := Color(0.90, 0.91, 0.90)

const STRIPE_W := 6.0
const FIELD_R := BP.BOUNDARY + 4.0
const BOARD_R := BP.BOUNDARY + 4.5
const STAND_R := BP.BOUNDARY + 8.0
const ROWS := 9
const ROW_D := 0.95
const ROW_H := 0.5
const GAP_DEG := 11.0   # half-width of the sight-screen gaps at each end


static func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Figure.mat(color)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(parent, b, pos, color, rot)


static func _in_gap(a: float) -> bool:
	# a: angle around the ground (radians, 0 = +x). Ends are at +-90 deg (+-z).
	var deg := fposmod(rad_to_deg(a), 360.0)
	return absf(deg - 90.0) < GAP_DEG or absf(deg - 270.0) < GAP_DEG


static func _polar(a: float, r: float, y: float = 0.0) -> Vector3:
	return Vector3(cos(a) * r, y, sin(a) * r)


## Returns {"stumps": {"striker": Node3D, "bowler": Node3D}}
static func build(root: Node3D, rng_seed: int = 7) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	_environment(root)
	var ground := Node3D.new()
	ground.name = "Ground"
	root.add_child(ground)
	_outfield(ground, rng)
	_pitch(ground, rng)
	var stumps := {
		"striker": _stumps(ground, -BP.STUMPS_Z),
		"bowler": _stumps(ground, BP.STUMPS_Z),
	}
	_stadium(ground, rng)
	return {"stumps": stumps}


# ------------------------------------------------------------------ light/sky

static func _environment(root: Node3D) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var psky := ProceduralSkyMaterial.new()
	psky.sky_top_color = Color(0.16, 0.38, 0.78)
	psky.sky_horizon_color = Color(0.60, 0.74, 0.90)
	psky.sky_curve = 0.12
	psky.ground_horizon_color = Color(0.55, 0.62, 0.55)
	psky.ground_bottom_color = Color(0.25, 0.32, 0.22)
	psky.sun_angle_max = 20.0
	sky.sky_material = psky
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.62, 0.68, 0.80)
	e.ambient_light_energy = 0.32
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.tonemap_exposure = 1.0
	e.tonemap_white = 1.0
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.1
	e.adjustment_contrast = 1.05
	e.fog_enabled = true
	e.fog_light_color = Color(0.70, 0.78, 0.90)
	e.fog_density = 0.0016
	e.fog_sky_affect = 0.0
	env.environment = e
	root.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.light_color = Color(1.0, 0.95, 0.84)
	sun.light_energy = 0.62
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 90.0
	root.add_child(sun)
	# Cheap shadows for integrated GPUs: a 2048 atlas and hard (unfiltered)
	# shadow edges are plenty at 640x360 and suit the chunky retro look.
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)


## Match look: "day" (sunny afternoon, the default built by build()) or
## "evening" (floodlit: dusk sky, flat cool light from the towers, softer and
## shorter shadows, the lamp banks lit). Cheap: changes the existing
## environment and sun, plus one unshaded mesh for the lit lamps (+1 draw call
## in evening only). Call after build(); safe to call again to switch back.
static func set_time_of_day(root: Node3D, tod: String) -> void:
	var env: WorldEnvironment = null
	var sun: DirectionalLight3D = null
	for c in root.get_children():
		if c is WorldEnvironment:
			env = c
		elif c is DirectionalLight3D and c.name == "Sun":
			sun = c
	if env == null or sun == null or env.environment == null:
		return
	var e: Environment = env.environment
	var psky := e.sky.sky_material as ProceduralSkyMaterial if e.sky != null else null
	var ground := root.get_node_or_null("Ground")
	var old := ground.get_node_or_null("FloodLamps") if ground != null else null
	if old != null:
		old.queue_free()
	var clouds: MeshInstance3D = ground.get_node_or_null("Clouds") if ground != null else null
	if tod == "evening":
		if psky != null:
			psky.sky_top_color = Color(0.04, 0.07, 0.20)
			psky.sky_horizon_color = Color(0.52, 0.36, 0.44)
			psky.sky_curve = 0.2
			psky.ground_horizon_color = Color(0.30, 0.30, 0.34)
			psky.sun_angle_max = 0.0
		e.ambient_light_color = Color(0.74, 0.78, 0.90)
		e.ambient_light_energy = 0.48
		# dusk haze: the stands and the far outfield sink into the evening while
		# the floodlit square stays bright
		e.fog_light_color = Color(0.13, 0.13, 0.24)
		e.fog_density = 0.0042
		e.adjustment_saturation = 1.15
		# the floodlights: high, near-overhead, white, softer shadows
		sun.rotation_degrees = Vector3(-68, 20, 0)
		sun.light_color = Color(0.96, 0.98, 1.0)
		sun.light_energy = 0.55
		sun.shadow_opacity = 0.7
		if clouds != null:
			clouds.visible = false
		if ground != null:
			var k := Kit.new()
			for fa in [45.0, 135.0, 225.0, 315.0]:
				var a := deg_to_rad(fa)
				var base := _polar(a, STAND_R + 20.0)
				var tb := Basis(Vector3.UP, -a - PI * 0.5)
				k.box(Vector3(6.6, 3.5, 0.08), Vector3(0, 38.9, 0.92), Color(1.0, 0.98, 0.86), tb, base, true)
			var mi := k.instance(ground, false, false, true)
			mi.name = "FloodLamps"
	else:
		if psky != null:
			psky.sky_top_color = Color(0.16, 0.38, 0.78)
			psky.sky_horizon_color = Color(0.60, 0.74, 0.90)
			psky.sky_curve = 0.12
			psky.ground_horizon_color = Color(0.55, 0.62, 0.55)
			psky.sun_angle_max = 20.0
		e.ambient_light_color = Color(0.62, 0.68, 0.80)
		e.ambient_light_energy = 0.32
		e.fog_light_color = Color(0.70, 0.78, 0.90)
		e.fog_density = 0.0016
		e.adjustment_saturation = 1.1
		sun.rotation_degrees = Vector3(-52, -28, 0)
		sun.light_color = Color(1.0, 0.95, 0.84)
		sun.light_energy = 0.62
		sun.shadow_opacity = 1.0
		if clouds != null:
			clouds.visible = true


# ------------------------------------------------------------------ outfield

static func _outfield(ground: Node3D, rng: RandomNumberGenerator) -> void:
	var k := Kit.new()
	# Field disc split into mowing stripes running along the pitch, with a
	# slight darkening towards the rope for depth.
	var n := int(ceil(FIELD_R * 2.0 / STRIPE_W))
	var x0 := -n * STRIPE_W * 0.5
	for i in n:
		var col: Color = GRASS_B if i % 2 == 0 else GRASS_A
		var sub := 4
		for j in sub:
			var xa := x0 + i * STRIPE_W + j * STRIPE_W / sub
			var xb := xa + STRIPE_W / sub
			var ha := sqrt(maxf(0.0, FIELD_R * FIELD_R - xa * xa))
			var hb := sqrt(maxf(0.0, FIELD_R * FIELD_R - xb * xb))
			if ha < 0.01 and hb < 0.01:
				continue
			# split each column into bands along z so the edge can darken
			var bands := [-1.0, -0.75, -0.4, 0.4, 0.75, 1.0]
			for bi in bands.size() - 1:
				var fa: float = bands[bi]
				var fb: float = bands[bi + 1]
				var ca := col.lerp(GRASS_EDGE, pow(absf(fa), 3.0) * 0.6)
				var cb := col.lerp(GRASS_EDGE, pow(absf(fb), 3.0) * 0.6)
				var a := Vector3(xa, 0, ha * fa)
				var b := Vector3(xb, 0, hb * fa)
				var c := Vector3(xb, 0, hb * fb)
				var d := Vector3(xa, 0, ha * fb)
				k.quad(b, a, d, c, ca, cb)
	# "The square": a slightly drier, lighter block of turf around the pitch,
	# keeping the mowing stripes.
	var sq_x := 10.0
	var sq_z := 15.0
	for i in n:
		var col: Color = GRASS_B if i % 2 == 0 else GRASS_A
		var xa := maxf(x0 + i * STRIPE_W, -sq_x)
		var xb := minf(x0 + (i + 1) * STRIPE_W, sq_x)
		if xb <= xa:
			continue
		var sc := col.lerp(Color(0.46, 0.58, 0.28), 0.28)
		k.quad(Vector3(xb, 0.005, -sq_z), Vector3(xa, 0.005, -sq_z), Vector3(xa, 0.005, sq_z), Vector3(xb, 0.005, sq_z), sc)
	# Apron ring beyond the field up to the stands
	var segs := 72
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		k.quad(_polar(a0, FIELD_R, -0.01), _polar(a1, FIELD_R, -0.01), _polar(a1, STAND_R + 2.0, -0.01),
			_polar(a0, STAND_R + 2.0, -0.01), APRON)
		# far ground plane (under the stands / beyond)
		k.quad(_polar(a0, STAND_R + 2.0, -0.02), _polar(a1, STAND_R + 2.0, -0.02), _polar(a1, 260.0, -0.02),
			_polar(a0, 260.0, -0.02), Color(0.28, 0.42, 0.20))
	# 30-yard circle: small white discs
	for i in 56:
		var a := TAU * i / 56.0
		var c := _polar(a, 27.4, 0.012)
		k.box(Vector3(0.36, 0.01, 0.36), c, CHALK, Basis(Vector3.UP, a), Vector3.ZERO, true)
	# Boundary rope: thick cushion with alternating segments
	var rs := 120
	for i in rs:
		var a0 := TAU * i / rs
		var a1 := TAU * (i + 1) / rs
		var col := Color(0.96, 0.96, 0.96) if int(i / 3.0) % 2 == 0 else Color(0.85, 0.16, 0.14)
		var r_in := BP.BOUNDARY - 0.14
		var r_out := BP.BOUNDARY + 0.14
		var hgt := 0.16
		k.quad(_polar(a0, r_in, hgt), _polar(a1, r_in, hgt), _polar(a1, r_out, hgt), _polar(a0, r_out, hgt), col)
		k.quad(_polar(a0, r_in, 0.0), _polar(a1, r_in, 0.0), _polar(a1, r_in, hgt), _polar(a0, r_in, hgt), col.darkened(0.15))
	var mi := k.instance(ground, true, false)
	mi.name = "Outfield"


static func _pitch(ground: Node3D, rng: RandomNumberGenerator) -> void:
	var k := Kit.new()
	# Pitch strip: grid with worn ends and subtle patchiness.
	var w := 3.05
	var length := 22.6
	var nx := 6
	var nz := 48
	var cols := []
	for j in nz + 1:
		var row := []
		var z := -length * 0.5 + j * length / nz
		for i in nx + 1:
			var x := -w * 0.5 + i * w / nx
			var c := PITCH
			# lighter, drier centre; worn footmarks around both creases
			var zf := absf(z)
			var wear := clampf(1.0 - absf(zf - (BP.CREASE_Z + 0.4)) / 2.2, 0.0, 1.0)
			wear *= clampf(1.0 - absf(x) / 1.6, 0.0, 1.0)
			c = c.lerp(PITCH_WORN, wear * 0.75)
			c = c.lerp(Color(0.74, 0.64, 0.47), clampf(1.0 - zf / 6.0, 0.0, 1.0) * 0.35)
			# grassy tinge at the edges
			c = c.lerp(Color(0.60, 0.62, 0.38), clampf((absf(x) - 1.2) / 0.4, 0.0, 1.0) * 0.5)
			c = c.darkened(rng.randf_range(-0.03, 0.05))
			row.append(c)
		cols.append(row)
	var y := 0.012
	for j in nz:
		for i in nx:
			var xa := -w * 0.5 + i * w / nx
			var xb := xa + w / nx
			var za := -length * 0.5 + j * length / nz
			var zb := za + length / nz
			var c00: Color = cols[j][i]
			var c11: Color = cols[j + 1][i + 1]
			# simple per-cell colour (average) keeps the chunky look
			var cc := c00.lerp(c11, 0.5)
			k.quad(Vector3(xa, y, za), Vector3(xa, y, zb), Vector3(xb, y, zb), Vector3(xb, y, za), cc)
	# pitch edge lip so it reads from low angles
	k.box(Vector3(0.04, 0.012, length), Vector3(-w * 0.5, 0.006, 0), PITCH_WORN.darkened(0.2), Basis.IDENTITY, Vector3.ZERO, true)
	k.box(Vector3(0.04, 0.012, length), Vector3(w * 0.5, 0.006, 0), PITCH_WORN.darkened(0.2), Basis.IDENTITY, Vector3.ZERO, true)
	# Creases (slightly exaggerated width so they stay crisp at 640x360)
	var ly := 0.022
	var lw := 0.075
	for s in [-1.0, 1.0]:
		k.box(Vector3(3.66, 0.006, lw), Vector3(0, ly, s * BP.CREASE_Z), CHALK, Basis.IDENTITY, Vector3.ZERO, true)
		k.box(Vector3(2.64, 0.006, lw), Vector3(0, ly, s * BP.STUMPS_Z), CHALK, Basis.IDENTITY, Vector3.ZERO, true)
		for side in [-1.0, 1.0]:
			# return creases run from the popping crease back past the stumps
			var zc: float = s * (BP.CREASE_Z + 1.22)
			k.box(Vector3(lw, 0.006, 2.44 + 0.6), Vector3(side * 1.32, ly, zc), CHALK, Basis.IDENTITY, Vector3.ZERO, true)
			# wide guide lines
			k.box(Vector3(lw * 0.8, 0.006, 0.9), Vector3(side * 0.89, ly, s * (BP.CREASE_Z - 0.45)), CHALK, Basis.IDENTITY, Vector3.ZERO, true)
	var mi := k.instance(ground, true, false)
	mi.name = "Pitch"


# ------------------------------------------------------------------ stadium

static func _stadium(ground: Node3D, rng: RandomNumberGenerator) -> void:
	var k := Kit.new()
	var section_cols := [Color(0.18, 0.36, 0.72), Color(0.80, 0.22, 0.18), Color(0.92, 0.72, 0.16),
		Color(0.15, 0.55, 0.40)]
	var board_cols := [
		[Color(0.88, 0.18, 0.16), Color(0.98, 0.92, 0.80)],
		[Color(0.14, 0.32, 0.76), Color(0.98, 0.84, 0.20)],
		[Color(0.98, 0.80, 0.16), Color(0.16, 0.16, 0.20)],
		[Color(0.10, 0.56, 0.34), Color(0.95, 0.95, 0.92)],
		[Color(0.55, 0.20, 0.62), Color(0.98, 0.98, 0.98)],
		[Color(0.95, 0.48, 0.12), Color(0.18, 0.20, 0.42)],
	]

	# --- Perimeter boards: plain colour panels with abstract shapes, no text ---
	var nb := 56
	for i in nb:
		var a := TAU * (i + 0.5) / nb
		var wdt := TAU * BOARD_R / nb * 0.98
		var yaw := -a + PI * 0.5
		var base := _polar(a, BOARD_R)
		var pal: Array = board_cols[(i * 7 + 3) % board_cols.size()]
		var bc: Color = pal[0]
		var fc: Color = pal[1]
		k.block(Vector3(wdt, 0.9, 0.12), base, yaw, bc)
		# inner face decorations (slightly towards the field)
		var inward := -Vector3(cos(a), 0, sin(a)) * 0.07
		var tb := Basis(Vector3.UP, yaw)
		match i % 3:
			0:
				k.box(Vector3(wdt * 0.6, 0.22, 0.02), Vector3(0, 0.45, 0), fc, tb, base + inward, true)
			1:
				k.box(Vector3(0.5, 0.5, 0.02), Vector3(-wdt * 0.28, 0.45, 0), fc, tb, base + inward, true)
				k.box(Vector3(wdt * 0.4, 0.14, 0.02), Vector3(wdt * 0.1, 0.45, 0), fc, tb, base + inward, true)
			_:
				k.box(Vector3(wdt * 0.95, 0.12, 0.02), Vector3(0, 0.78, 0), fc, tb, base + inward, true)
				k.box(Vector3(wdt * 0.95, 0.12, 0.02), Vector3(0, 0.12, 0), fc, tb, base + inward, true)

	# --- Sight screens behind each end ---
	for s in [-1.0, 1.0]:
		var zc: float = s * (BOARD_R + 2.5)
		k.box(Vector3(14.0, 7.0, 0.5), Vector3(0, 3.5, zc), SIGHT, Basis.IDENTITY, Vector3.ZERO, true)
		k.box(Vector3(14.4, 0.4, 0.7), Vector3(0, 7.1, zc), STEEL, Basis.IDENTITY, Vector3.ZERO, true)
		for px in [-6.5, 0.0, 6.5]:
			k.box(Vector3(0.3, 7.0, 0.3), Vector3(px, 3.5, zc + s * 0.5), STEEL, Basis.IDENTITY, Vector3.ZERO, true)

	# --- Stands: stepped tiers, seats, back wall, roofs on the side stands ---
	var ns := 64
	var seats := []   # [Transform3D, Color]
	var heads := []   # [Transform3D, Color]
	var skins := [Color(0.95, 0.78, 0.62), Color(0.86, 0.66, 0.50), Color(0.68, 0.50, 0.36),
		Color(0.50, 0.36, 0.25), Color(0.36, 0.25, 0.18)]
	var shirt_pal := [Color(0.95, 0.95, 0.95), Color(0.90, 0.20, 0.18), Color(0.20, 0.40, 0.85),
		Color(0.98, 0.82, 0.20), Color(0.18, 0.62, 0.38), Color(0.95, 0.55, 0.15), Color(0.20, 0.20, 0.25),
		Color(0.70, 0.30, 0.70), Color(0.40, 0.75, 0.95)]
	for i in ns:
		var a0 := TAU * i / ns
		var a1 := TAU * (i + 1) / ns
		var am := (a0 + a1) * 0.5
		if _in_gap(am):
			continue
		var deg := fposmod(rad_to_deg(am), 360.0)
		var section := int(floor(deg / 45.0))
		var seat_col: Color = section_cols[section % section_cols.size()]
		var side_stand := absf(sin(am)) < 0.72   # stands along the sides get a roof and extra rows
		var rows := ROWS + (4 if side_stand else 0)
		# front wall
		var r := STAND_R
		k.quad(_polar(a0, r, 0), _polar(a1, r, 0), _polar(a1, r, 1.3), _polar(a0, r, 1.3), CONCRETE_DK, CONCRETE)
		var y := 1.3
		for row in rows:
			var r0 := r + row * ROW_D
			var r1 := r0 + ROW_D
			var yt := y + row * ROW_H
			# tread
			k.quad(_polar(a0, r0, yt), _polar(a1, r0, yt), _polar(a1, r1, yt), _polar(a0, r1, yt),
				CONCRETE if row % 2 == 0 else CONCRETE.darkened(0.06))
			# riser (faces the field)
			k.quad(_polar(a0, r1, yt), _polar(a1, r1, yt), _polar(a1, r1, yt + ROW_H), _polar(a0, r1, yt + ROW_H),
				seat_col.darkened(0.25), seat_col)
			# crowd for this row segment
			var arc := (a1 - a0) * (r0 + 0.5)
			var nseat := int(arc / 0.62)
			for q in nseat:
				if rng.randf() > 0.78:
					continue
				var aa := a0 + (a1 - a0) * (q + 0.5) / nseat
				var pos := _polar(aa, r0 + 0.45, yt)
				var yaw := -aa - PI * 0.5   # face the middle
				var sc := rng.randf_range(0.9, 1.1)
				var bt := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(1, sc, 1)), pos + Vector3(0, 0.33 * sc, 0))
				var shirt: Color = shirt_pal[rng.randi() % shirt_pal.size()]
				if rng.randf() < 0.35:
					shirt = Color.from_hsv(rng.randf(), rng.randf_range(0.35, 0.8), rng.randf_range(0.45, 0.95))
				seats.append([bt, shirt])
				var ht := Transform3D(Basis(Vector3.UP, yaw), pos + Vector3(0, 0.33 * sc * 2.0 + 0.12, 0))
				heads.append([ht, skins[rng.randi() % skins.size()]])
		var rb := r + rows * ROW_D
		var ytop := y + rows * ROW_H
		# back wall
		var wall_h := 2.2 if not side_stand else 5.0
		k.quad(_polar(a0, rb, 0), _polar(a1, rb, 0), _polar(a1, rb, ytop + wall_h), _polar(a0, rb, ytop + wall_h),
			CONCRETE_DK, CONCRETE_DK.lightened(0.1))
		# outer face of the back wall
		k.quad(_polar(a1, rb + 0.3, 0), _polar(a0, rb + 0.3, 0), _polar(a0, rb + 0.3, ytop + wall_h),
			_polar(a1, rb + 0.3, ytop + wall_h), CONCRETE_DK.darkened(0.2), CONCRETE_DK)
		k.quad(_polar(a0, rb, ytop + wall_h), _polar(a1, rb, ytop + wall_h), _polar(a1, rb + 0.3, ytop + wall_h),
			_polar(a0, rb + 0.3, ytop + wall_h), CONCRETE_DK)
		if side_stand:
			# cantilever roof sloping down towards the field
			var rh := ytop + wall_h
			var rf := r + 3.0
			var fh := rh - 1.0
			k.quad(_polar(a0, rf, fh), _polar(a1, rf, fh), _polar(a1, rb + 0.5, rh), _polar(a0, rb + 0.5, rh),
				ROOF.darkened(0.1), ROOF)   # top
			k.quad(_polar(a0, rb + 0.5, rh - 0.25), _polar(a1, rb + 0.5, rh - 0.25), _polar(a1, rf, fh - 0.25),
				_polar(a0, rf, fh - 0.25), STEEL.darkened(0.2))  # underside
			k.quad(_polar(a0, rf, fh - 0.25), _polar(a1, rf, fh - 0.25), _polar(a1, rf, fh), _polar(a0, rf, fh),
				STEEL)  # fascia
			if i % 3 == 0:
				var pc := _polar(a0, rb - 0.3)
				k.block(Vector3(0.3, rh, 0.3), pc, -a0, STEEL)

	# --- Scoreboard (behind the striker's end, off to one side) ---
	var sb_a := deg_to_rad(250.0)
	var sb_base := _polar(sb_a, STAND_R + ROWS * ROW_D + 3.0)
	var sb_yaw := -sb_a - PI * 0.5
	var sbb := Basis(Vector3.UP, sb_yaw)
	k.box(Vector3(16.0, 7.0, 1.0), Vector3(0, 11.5, 0), Color(0.12, 0.13, 0.16), sbb, sb_base, true)
	k.box(Vector3(16.8, 0.6, 1.4), Vector3(0, 15.2, 0), Color(0.80, 0.22, 0.18), sbb, sb_base, true)
	for lx in [-6.5, 6.5]:
		k.box(Vector3(0.8, 8.0, 0.8), Vector3(lx, 4.0, 0.3), STEEL, sbb, sb_base, true)
	# lamp-dot panels (abstract, no text)
	var lamp_rng := RandomNumberGenerator.new()
	lamp_rng.seed = 99
	for row in 4:
		for colx in 12:
			var on := lamp_rng.randf() < 0.55
			var lc := Color(1.0, 0.86, 0.25) if on else Color(0.24, 0.22, 0.16)
			if row == 0:
				lc = Color(0.92, 0.92, 0.88) if on else Color(0.22, 0.22, 0.22)
			k.box(Vector3(0.8, 0.8, 0.1), Vector3(-6.6 + colx * 1.2, 13.6 - row * 1.5, 0.55), lc, sbb, sb_base, true)

	# --- Pavilion behind the bowler's end ---
	var pv_a := deg_to_rad(68.0)
	var pv_base := _polar(pv_a, STAND_R + ROWS * ROW_D + 6.0)
	var pvb := Basis(Vector3.UP, -pv_a - PI * 0.5)
	k.box(Vector3(22.0, 9.0, 8.0), Vector3(0, 4.5, 0), Color(0.93, 0.88, 0.76), pvb, pv_base, true)
	k.box(Vector3(24.0, 0.6, 10.0), Vector3(0, 9.3, 0), Color(0.55, 0.20, 0.16), pvb, pv_base, true)
	k.box(Vector3(6.0, 3.0, 6.0), Vector3(0, 11.0, 0), Color(0.55, 0.20, 0.16), pvb, pv_base, true)
	k.box(Vector3(5.0, 2.2, 5.0), Vector3(0, 11.0, 0), Color(0.93, 0.88, 0.76), pvb, pv_base, true)
	for wx in 6:
		k.box(Vector3(2.2, 1.6, 0.1), Vector3(-8.5 + wx * 3.4, 5.8, 4.05), Color(0.25, 0.35, 0.45), pvb, pv_base, true)

	# --- Floodlight towers ---
	for fa in [45.0, 135.0, 225.0, 315.0]:
		var a := deg_to_rad(fa)
		var base := _polar(a, STAND_R + 20.0)
		var yaw := -a - PI * 0.5
		var tb := Basis(Vector3.UP, yaw)
		k.box(Vector3(1.0, 38.0, 1.0), Vector3(0, 19.0, 0), STEEL, tb, base, true)
		k.box(Vector3(7.0, 4.0, 0.6), Vector3(0, 39.0, 0.5), STEEL.darkened(0.2), tb, base, true)
		for lx in 4:
			for ly in 2:
				k.box(Vector3(1.3, 1.3, 0.1), Vector3(-2.4 + lx * 1.6, 38.0 + ly * 1.8, 0.85),
					Color(0.95, 0.95, 0.85), tb, base, true)

	# --- Trees beyond the stands ---
	for t in 46:
		var a := rng.randf() * TAU
		var tr := rng.randf_range(STAND_R + 22.0, STAND_R + 45.0)
		var base := _polar(a, tr)
		var h := rng.randf_range(7.0, 13.0)
		var tc := Color(0.18, 0.38, 0.16).lerp(Color(0.30, 0.48, 0.18), rng.randf())
		k.block(Vector3(0.7, h * 0.4, 0.7), base, a, Color(0.40, 0.28, 0.18))
		k.block(Vector3(h * 0.45, h * 0.45, h * 0.45), base + Vector3(0, h * 0.35, 0), a + 0.4, tc, tc.lightened(0.12))
		k.block(Vector3(h * 0.3, h * 0.3, h * 0.3), base + Vector3(0, h * 0.7, 0), a + 1.1, tc.lightened(0.05), tc.lightened(0.18))

	var mi := k.instance(ground, false, true)
	mi.name = "Stadium"

	# --- A few chunky clouds (separate mesh, no shadows) ---
	var kc := Kit.new()
	for cl in 12:
		var a := rng.randf() * TAU
		var cr := rng.randf_range(300.0, 400.0)
		var base := _polar(a, cr, rng.randf_range(60.0, 95.0))
		var yaw := rng.randf() * TAU
		var puffs := rng.randi_range(3, 5)
		for pf in puffs:
			var sz := Vector3(rng.randf_range(14.0, 26.0), rng.randf_range(5.0, 9.0), rng.randf_range(10.0, 18.0))
			var off := Vector3(rng.randf_range(-16.0, 16.0), rng.randf_range(-2.0, 3.0), rng.randf_range(-6.0, 6.0))
			kc.box(sz, off, Color(0.96, 0.97, 1.0), Basis(Vector3.UP, yaw), base, false, Color(1, 1, 1))
	var cmi := kc.instance(ground, false, false)
	cmi.name = "Clouds"

	# --- Crowd: two MultiMeshes (bodies + heads) ---
	_crowd(ground, seats, Vector3(0.46, 0.66, 0.34), "Crowd")
	_crowd(ground, heads, Vector3(0.24, 0.24, 0.24), "CrowdHeads")


const CROWD_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, vertex_lighting;
uniform float excite = 0.0;
varying vec3 col;
varying float lift;
void vertex() {
	float id = float(INSTANCE_ID);
	float r = fract(sin(id * 12.9898) * 43758.5453);
	// when excited: random jumping plus a wave sweeping round the stands
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float wave = pow(max(0.0, sin(atan(wp.x, wp.z) * 2.0 - TIME * 2.8)), 6.0);
	float jump = max(0.0, sin(TIME * (7.0 + r * 5.0) + id * 2.399)) * step(0.25, r);
	float k = excite * max(jump, wave * 1.15);
	VERTEX.y += k * 0.32 + 0.012 * sin(TIME * 1.7 + id);
	lift = k;
	col = COLOR.rgb;
}
void fragment() {
	vec3 c = clamp(col, vec3(0.0), vec3(1.0));
	c = mix(c, vec3(1.0), lift * 0.22);   // arms / scarves up: a lighter flicker across the crowd
	ALBEDO = mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), vec3(lessThan(c, vec3(0.04045))));
	ROUGHNESS = 1.0;
}
"""

static var _crowd_mat: ShaderMaterial


static func crowd_material() -> ShaderMaterial:
	if _crowd_mat == null:
		var sh := Shader.new()
		sh.code = CROWD_SHADER
		_crowd_mat = ShaderMaterial.new()
		_crowd_mat.shader = sh
	return _crowd_mat


## Make the crowd jump up and down (boundaries, wickets). Purely visual.
## e.g. FieldBuilder.cheer(self, 2.5)
static func cheer(node: Node, seconds: float = 2.5, strength: float = 1.0) -> void:
	var m := crowd_material()
	var tw := node.create_tween()
	tw.tween_method(func(v: float): m.set_shader_parameter("excite", v), 0.0, strength, 0.25)
	tw.tween_interval(maxf(0.0, seconds - 0.9))
	tw.tween_method(func(v: float): m.set_shader_parameter("excite", v), strength, 0.0, 0.65)


static func _crowd(ground: Node3D, items: Array, size: Vector3, nm: String) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	crowd_material().set_shader_parameter("excite", 0.0)
	bm.material = crowd_material()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = bm
	mm.instance_count = items.size()
	for i in items.size():
		var it: Array = items[i]
		mm.set_instance_transform(i, it[0])
		mm.set_instance_color(i, it[1])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.add_child(mmi)


## Three stumps and two bails at z. Returns the parent node; children named
## stump0..2 and bail0..1 so they can be knocked over.
static func _stumps(parent: Node3D, z: float) -> Node3D:
	var g := Node3D.new()
	g.position = Vector3(0, 0, z)
	parent.add_child(g)
	var stump_col := Color(0.96, 0.92, 0.80)
	for i in 3:
		var c := CylinderMesh.new()
		c.top_radius = 0.022
		c.bottom_radius = 0.022
		c.height = 0.711
		c.radial_segments = 6
		c.rings = 1
		var mi := _mesh(g, c, Vector3((i - 1) * 0.1, 0.3555, 0), stump_col)
		mi.name = "stump%d" % i
	for i in 2:
		var b := _box(g, Vector3(0.105, 0.026, 0.026), Vector3((i - 0.5) * 0.1, 0.724, 0), stump_col)
		b.name = "bail%d" % i
	return g
