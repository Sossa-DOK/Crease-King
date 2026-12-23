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
