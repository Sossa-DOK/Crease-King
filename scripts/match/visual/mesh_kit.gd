extends RefCounted
## Tiny procedural mesh batcher: accumulates vertex-coloured boxes and quads
## into one ArrayMesh so a whole stadium (or a body part) is a single draw call.
## Colours are given in sRGB, like albedo colours.

var st := SurfaceTool.new()
var count := 0

static var _shared := {}


func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


## Shared vertex-colour material. shaded_px = per-pixel (receives shadows nicely);
## otherwise per-vertex lighting (cheap, flat retro look).
static func material(per_pixel: bool = false, unshaded: bool = false) -> StandardMaterial3D:
	var key := "%s_%s" % [per_pixel, unshaded]
	if _shared.has(key):
		return _shared[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.albedo_color = Color.WHITE
	m.roughness = 1.0
	m.metallic_specular = 0.0
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	elif not per_pixel:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	_shared[key] = m
	return m


## Quad from 4 corners (counter-clockwise when seen from the front).
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, col2 = null) -> void:
	var n := (b - a).cross(c - a)
	if n.length() < 1e-9:
		n = Vector3.UP
	n = n.normalized()
	var c2: Color = col if col2 == null else col2
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(c2)
	st.add_vertex(c)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(c2)
	st.add_vertex(d)
	st.set_color(c2)
	st.add_vertex(c)
	count += 1


func tri(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(b)


## Axis box (size, centre) transformed by basis `b` around `origin`.
## `skip_bottom` drops the underside (never seen on the ground).
func box(size: Vector3, center: Vector3, col: Color, b: Basis = Basis.IDENTITY,
		origin: Vector3 = Vector3.ZERO, skip_bottom: bool = false, top_col = null) -> void:
	var h := size * 0.5
	var p := []
	for i in 8:
		var v := Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z)
		p.append(origin + b * (center + v))
	var tc: Color = col if top_col == null else top_col
	var side := col
	# faces: +x, -x, +y, -y, +z, -z
	quad(p[1], p[3], p[7], p[5], side.darkened(0.04))
	quad(p[4], p[6], p[2], p[0], side.darkened(0.04))
	quad(p[2], p[6], p[7], p[3], tc)
	if not skip_bottom:
		quad(p[0], p[1], p[5], p[4], side.darkened(0.2))
	quad(p[5], p[7], p[6], p[4], side)
	quad(p[0], p[2], p[3], p[1], side)


## Box from bottom-centre point with yaw (radians) — handy for stadium blocks.
func block(size: Vector3, base: Vector3, yaw: float, col: Color, top_col = null) -> void:
	box(size, Vector3(0, size.y * 0.5, 0), col, Basis(Vector3.UP, yaw), base, true, top_col)


## Smooth-shaded tube through `rings` (bottom to top or top to bottom), for limbs, torsos and
## heads. Each ring is [centre: Vector3, half width x, half depth z, colour]. Two rings at the same
## place with different colours make a hard colour edge. `square` 0 = oval .. 1 = nearly a box.
func loft(rings: Array, sides: int = 8, square: float = 0.0) -> void:
	var n := rings.size()
	var ex := lerpf(1.0, 0.45, square)
	var pts := []
	var nrm := []
	for i in n:
		var r: Array = rings[i]
		var lo: Array = rings[maxi(i - 1, 0)]
		var hi: Array = rings[mini(i + 1, n - 1)]
		var c: Vector3 = r[0]
		var dy: float = (hi[0] as Vector3).y - (lo[0] as Vector3).y
		var dr: float = (hi[1] + hi[2] - lo[1] - lo[2]) * 0.5
		var slope := 0.0 if absf(dy) < 0.0001 else clampf(-dr / dy, -3.0, 3.0)
		var row := []
		var nrow := []
		for j in sides:
			var a := TAU * (j + 0.5) / sides
			var ca := signf(cos(a)) * pow(absf(cos(a)), ex)
			var sa := signf(sin(a)) * pow(absf(sin(a)), ex)
			row.append(c + Vector3(ca * r[1], 0, sa * r[2]))
			nrow.append(Vector3(cos(a) * maxf(r[2], 0.001), 0, sin(a) * maxf(r[1], 0.001)).normalized() + Vector3(0, slope, 0))
			nrow[j] = nrow[j].normalized()
		pts.append(row)
		nrm.append(nrow)
	var up: float = signf((rings[n - 1][0] as Vector3).y - (rings[0][0] as Vector3).y)
	for i in n - 1:
		if (rings[i][0] as Vector3).is_equal_approx(rings[i + 1][0]) and is_equal_approx(rings[i][1], rings[i + 1][1]):
			continue   # colour edge
		for j in sides:
			var k := (j + 1) % sides
			var quad_v := [[i, j], [i + 1, j], [i + 1, k], [i, j], [i + 1, k], [i, k]]
			if up > 0.0:
				quad_v = [[i, j], [i + 1, k], [i + 1, j], [i, j], [i, k], [i + 1, k]]
			for e in quad_v:
				st.set_normal(nrm[e[0]][e[1]])
				st.set_color(rings[e[0]][3])
				st.add_vertex(pts[e[0]][e[1]])
	# caps
	for e in [[0, -up], [n - 1, up]]:
		var row: Array = pts[e[0]]
		st.set_normal(Vector3(0, e[1], 0))
		st.set_color(rings[e[0]][3])
		for j in range(1, sides - 1):
			var tri_v := [row[0], row[j], row[j + 1]] if e[1] < 0.0 else [row[0], row[j + 1], row[j]]
			for v in tri_v:
				st.add_vertex(v)
	count += 1


## Smooth ellipsoid, or a slice of one: `from`/`to` are heights from -1 (bottom) to 1 (top).
func blob(c: Vector3, radii: Vector3, col: Color, from: float = -1.0, to: float = 1.0, sides: int = 8, steps: int = 5) -> void:
	var rings := []
	var a0 := asin(from)
	var a1 := asin(to)
	for i in steps + 1:
		var a := lerpf(a0, a1, float(i) / steps)
		var r := maxf(cos(a), 0.02)
		rings.append([c + Vector3(0, sin(a) * radii.y, 0), radii.x * r, radii.z * r, col])
	loft(rings, sides)


func commit(m: Material = null) -> ArrayMesh:
	var mesh := st.commit()
	if m != null and mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, m)
	return mesh


func instance(parent: Node3D, per_pixel: bool = false, shadows: bool = true, unshaded: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = commit(material(per_pixel, unshaded))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
