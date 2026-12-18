class_name Shapes3D
extends RefCounted
## Procedural 3D placeholder geometry. Chunky low-poly parts are made from
## Godot's primitive meshes, so the arena needs no external models. Low segment
## counts give the "softly faceted" toy look.
##
## Mobile performance: parts are not separate nodes. They are merged with
## MeshBatch into a few vertex-colored ArrayMeshes, so the whole diorama is a
## handful of draw calls instead of hundreds.

const TOON_SHADER: Shader = preload("res://assets/shaders/toon_wrap.gdshader")

static var _materials: Dictionary = {}
static var _soft_dot: GradientTexture2D
static var _particle_quads: Dictionary = {}


## Merges many primitive meshes (each with its own color and transform) into one
## ArrayMesh with vertex colors.
class MeshBatch extends RefCounted:
	var _verts := PackedVector3Array()
	var _normals := PackedVector3Array()
	var _uvs := PackedVector2Array()
	var _colors := PackedColorArray()
	var _indices := PackedInt32Array()

	func add(mesh: Mesh, color: Color, xform: Transform3D) -> void:
		var arrays: Array = mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var base: int = _verts.size()
		var count: int = verts.size()
		_verts.append_array(xform * verts)
		var normal_basis: Basis = xform.basis.inverse().transposed()
		for i: int in count:
			_normals.append((normal_basis * normals[i]).normalized())
		if uvs.size() == count:
			_uvs.append_array(uvs)
		else:
			var blank := PackedVector2Array()
			blank.resize(count)
			_uvs.append_array(blank)
		var fill := PackedColorArray()
		fill.resize(count)
		fill.fill(color)
		_colors.append_array(fill)
		if indices.is_empty():
			for i: int in count:
				_indices.append(base + i)
		else:
			for i: int in indices.size():
				_indices.append(base + indices[i])

	func is_empty() -> bool:
		return _verts.is_empty()

	func build() -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _verts
		arrays[Mesh.ARRAY_NORMAL] = _normals
		arrays[Mesh.ARRAY_TEX_UV] = _uvs
		arrays[Mesh.ARRAY_COLOR] = _colors
		arrays[Mesh.ARRAY_INDEX] = _indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

	## Builds the merged mesh into a MeshInstance3D.
	func to_instance(material: Material, casts_shadow: bool = true) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = build()
		mi.material_override = material
		if not casts_shadow:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mi


## Transform in the same order as a Node3D: translate * rotate * scale.
static func xform(pos: Vector3, scale: Vector3 = Vector3.ONE, rot: Vector3 = Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(rot) * Basis.from_scale(scale), pos)


## Shared toon material. Uses vertex/instance colors (MeshBatch, MultiMesh).
static func toon_material(wind: float = 0.0) -> ShaderMaterial:
	var key: String = "toon|%.3f" % wind
	if _materials.has(key):
		return _materials[key]
	var mat := ShaderMaterial.new()
	mat.shader = TOON_SHADER
	mat.set_shader_parameter("albedo", Color.WHITE)
	mat.set_shader_parameter("wind_strength", wind)
	mat.set_shader_parameter("use_vertex_color", true)
	_materials[key] = mat
	return mat


## Shared material for soft contact shadows (MeshBatch of blob planes).
static func blob_material() -> StandardMaterial3D:
	if _materials.has("blob"):
		return _materials["blob"]
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_texture = soft_dot_texture()
	_materials["blob"] = mat
	return mat


## Adds a soft ground-contact shadow (fakes ambient occlusion) to a blob batch.
static func add_blob(batch: MeshBatch, center: Vector3, radii: Vector2, opacity: float = 0.34) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	batch.add(plane, Color(0.1, 0.17, 0.08, opacity), xform(center, Vector3(radii.x * 2.0, 1.0, radii.y * 2.0)))


## Unique unshaded material (glowing orbs, lanterns). Transparent if alpha < 1.
static func unshaded(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


static func sphere(radius: float, segments: int = 12, rings: int = 6) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = segments
	m.rings = rings
	return m


## top_radius 0 makes a cone.
static func cylinder(top_radius: float, bottom_radius: float, height: float, segments: int = 10) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_radius
	m.bottom_radius = bottom_radius
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	return m


static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


## Soft white radial dot, generated at runtime (blob shadows, pollen motes).
static func soft_dot_texture() -> GradientTexture2D:
	if _soft_dot:
		return _soft_dot
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_soft_dot = GradientTexture2D.new()
	_soft_dot.gradient = gradient
	_soft_dot.fill = GradientTexture2D.FILL_RADIAL
	_soft_dot.fill_from = Vector2(0.5, 0.5)
	_soft_dot.fill_to = Vector2(1.0, 0.5)
	_soft_dot.width = 64
	_soft_dot.height = 64
	return _soft_dot


## Billboard particle quad (soft dot, vertex colours) of the given size,
## cached so every emitter of that size shares one mesh and material.
static func particle_quad(size: float) -> QuadMesh:
	var key: int = roundi(size * 1000.0)
	if _particle_quads.has(key):
		return _particle_quads[key]
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = soft_dot_texture()
	quad.material = mat
	_particle_quads[key] = quad
	return quad
