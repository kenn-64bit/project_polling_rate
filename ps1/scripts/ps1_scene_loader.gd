@tool
class_name PS1SceneLoader
extends RefCounted
## Builds a Godot node tree from the prototype export (meshes/<scene>.json + meshes/<scene>.bin).
## Geometry, UVs and the baked vertex lighting are copied 1:1. Run tools/bake_ps1_maps.gd once in the
## editor to turn the result into res://ps1/maps/<scene>.scn (compressed binary) so the game never parses the .bin at runtime.

const SHADER_DIR := "res://ps1/shaders/"
const TEX_DIR := "res://ps1/textures/"


static func build(json_path: String, bin_path: String) -> Node3D:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(bin_path)
	assert(bytes.size() == int(data["bytes"]), "PS1 export: .bin size does not match .json")
	var root := Node3D.new()
	root.name = String(data["scene"])
	var made: Array[Node3D] = []
	var mat_cache := {}
	for n: Dictionary in data["nodes"]:
		var kind := String(n.get("kind", n["type"]))
		var node: Node3D
		match kind:
			"ps1":
				# scenery = a mesh in an unnamed group (not a wizard / bird model)
				var par := int(n["parent"])
				var scenery := par >= 0 and String(data["nodes"][par]["name"]) == ""
				node = _ps1_mesh(n, bytes, mat_cache, String(data["scene"]) + (":scenery" if scenery else ""))
			"points":
				node = _points(n, bytes)
			"sunbeam":
				node = _sunbeam(n, bytes)
			"sunrays_fullscreen":
				# Not a 3D mesh: recreated as a ColorRect (ps1_sunrays.gdshader) by the home screen. Keep a marker.
				node = Node3D.new()
				node.set_meta("sunrays", n["params"])
			_:
				node = Node3D.new()
		node.name = String(n["name"]) if String(n["name"]) != "" else kind
		var p: Array = n["position"]
		var q: Array = n["quaternion"]
		var s: Array = n["scale"]
		# three.js composes T * R * S; quaternion order is (x, y, z, w) in both engines.
		node.transform = Transform3D(Basis(Quaternion(q[0], q[1], q[2], q[3])) * Basis.from_scale(Vector3(s[0], s[1], s[2])), Vector3(p[0], p[1], p[2]))
		node.visible = bool(n["visible"])
		var parent: Node = root if int(n["parent"]) < 0 else made[int(n["parent"])]
		parent.add_child(node, true)
		made.append(node)
	return root


static func _f32(bytes: PackedByteArray, offset: int, floats: int) -> PackedFloat32Array:
	return bytes.slice(offset, offset + floats * 4).to_float32_array()


## three.js front faces are counter-clockwise, Godot's are clockwise: swap the 2nd and 3rd vertex of every triangle.
static func _dst(i: int) -> int:
	var k := i % 3
	return i if k == 0 else i - k + (3 - k)


## Home tower finial (gold spike, in the shared "plain" mesh): the export puts its base 0.35 m
## beside the roof's apex and makes it 0.18 m wide, so at the PS1 resolution it shows as a lone
## pixel floating above the roof. Re-seat it on the apex, sink the base into the cone, widen it.
const HOME_FINIAL_BASE := Vector3(-8.78, 25.33, -60.0)
const HOME_ROOF_APEX := Vector3(-9.13, 25.58, -60.0)
const HOME_FINIAL_WIDEN := 2.4


static func _fix_home_finial(verts: PackedVector3Array) -> void:
	for i: int in verts.size():
		var q := verts[i]
		var off := Vector2(q.x - HOME_FINIAL_BASE.x, q.z - HOME_FINIAL_BASE.z)
		if off.length() > 0.25 or q.y < 25.2 or q.y > 27.0:
			continue
		off *= HOME_FINIAL_WIDEN
		var y := q.y if q.y > 26.0 else 24.95 # base ring sinks into the roof cone
		verts[i] = Vector3(HOME_ROOF_APEX.x + off.x, y, HOME_ROOF_APEX.z + off.y)


## Town Square: the export puts a well in the middle of the duel lane, right in front of the
## player. Its triangles (stone rim and wall, plank roof, rope, bucket) are collapsed; the round
## paving under it stays.
const TOWN_WELL_BOX := AABB(Vector3(-1.25, 0.2, 0.8), Vector3(2.5, 3.2, 2.0))
const TOWN_WELL_MESHES: Array[String] = ["stone", "plank", "plain", "metal"]


static func _remove_town_well(verts: PackedVector3Array) -> void:
	for i: int in range(0, verts.size() - 2, 3):
		var c := (verts[i] + verts[i + 1] + verts[i + 2]) / 3.0
		if TOWN_WELL_BOX.has_point(c):
			verts[i + 1] = verts[i]
			verts[i + 2] = verts[i]


static func _ps1_mesh(n: Dictionary, bytes: PackedByteArray, cache: Dictionary, scene := "") -> MeshInstance3D:
	var cnt := int(n["count"])
	var P := _f32(bytes, int(n["off_pos"]), cnt * 3)
	var U := _f32(bytes, int(n["off_uv"]), cnt * 2)
	var C := _f32(bytes, int(n["off_col"]), cnt * 3)
	var K := _f32(bytes, int(n["off_cut"]), cnt)
	var verts := PackedVector3Array()
	verts.resize(cnt)
	var uvs := PackedVector2Array()
	uvs.resize(cnt)
	var custom := PackedFloat32Array()
	custom.resize(cnt * 4)
	for i in cnt:
		var d := _dst(i)
		verts[d] = Vector3(P[i * 3], P[i * 3 + 1], P[i * 3 + 2])
		uvs[d] = Vector2(U[i * 2], U[i * 2 + 1])          # keep three.js UVs; the shader flips V
		custom[d * 4] = C[i * 3]
		custom[d * 4 + 1] = C[i * 3 + 1]
		custom[d * 4 + 2] = C[i * 3 + 2]
		custom[d * 4 + 3] = K[i]
	if scene.begins_with("home") and String(n["name"]) == "plain":
		_fix_home_finial(verts)
	if scene == "town:scenery" and TOWN_WELL_MESHES.has(String(n["name"])):
		_remove_town_well(verts)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _ps1_material(n["material"], cache)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _ps1_material(m: Dictionary, cache: Dictionary) -> ShaderMaterial:
	var key := JSON.stringify(m)
	if cache.has(key):
		return cache[key]
	var variant := "%s_cull_%s" % ["transparent" if bool(m["transparent"]) else "opaque", String(m["cull"])]
	var sm := ShaderMaterial.new()
	sm.shader = load(SHADER_DIR + "ps1_%s.gdshader" % variant)
	sm.set_shader_parameter("tex", load(TEX_DIR + String(m["texture"]) + ".png"))
	sm.set_shader_parameter("fog_amount", float(m["fog"]))
	sm.set_shader_parameter("sway", float(m["sway"]))
	sm.set_shader_parameter("flow", Vector2(m["flow"][0], m["flow"][1]))
	sm.set_shader_parameter("wave", float(m["wave"]))
	sm.set_shader_parameter("mul", Vector3(m["mul"][0], m["mul"][1], m["mul"][2]))
	sm.set_shader_parameter("alpha", float(m["alpha"]))
	if bool(m["transparent"]):
		sm.render_priority = 1
	cache[key] = sm
	return sm


static func _points(n: Dictionary, bytes: PackedByteArray) -> MeshInstance3D:
	var cnt := int(n["count"])
	var P := _f32(bytes, int(n["off_pos"]), cnt * 3)
	var S := _f32(bytes, int(n["off_seed"]), cnt)
	var verts := PackedVector3Array()
	var custom := PackedFloat32Array()
	for i in cnt:
		verts.append(Vector3(P[i * 3], P[i * 3 + 1], P[i * 3 + 2]))
		custom.append_array([S[i], 0.0, 0.0, 0.0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var pr: Dictionary = n["params"]
	var sm := ShaderMaterial.new()
	sm.shader = load(SHADER_DIR + ("ps1_points_add.gdshader" if bool(pr["additive"]) else "ps1_points_mix.gdshader"))
	sm.set_shader_parameter("mode", float(pr["mode"]))
	sm.set_shader_parameter("size", float(pr["size"]))
	sm.set_shader_parameter("color", Vector3(pr["color"][0], pr["color"][1], pr["color"][2]))
	sm.set_shader_parameter("glow", float(pr["glow"]))
	sm.render_priority = 2
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 50.0 # motes drift away from their rest positions in the shader
	return mi


static func _sunbeam(n: Dictionary, bytes: PackedByteArray) -> MeshInstance3D:
	var cnt := int(n["count"])
	var P := _f32(bytes, int(n["off_pos"]), cnt * 3)
	var U := _f32(bytes, int(n["off_uv"]), cnt * 2)
	var N := _f32(bytes, int(n["off_nrm"]), cnt * 3)
	var verts := PackedVector3Array()
	verts.resize(cnt)
	var uvs := PackedVector2Array()
	uvs.resize(cnt)
	var nrm := PackedVector3Array()
	nrm.resize(cnt)
	for i in cnt:
		var d := _dst(i)
		verts[d] = Vector3(P[i * 3], P[i * 3 + 1], P[i * 3 + 2])
		uvs[d] = Vector2(U[i * 2], U[i * 2 + 1])
		nrm[d] = Vector3(N[i * 3], N[i * 3 + 1], N[i * 3 + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_NORMAL] = nrm
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var pr: Dictionary = n["params"]
	var sm := ShaderMaterial.new()
	sm.shader = load(SHADER_DIR + "ps1_sunbeam.gdshader")
	sm.set_shader_parameter("color", Vector3(pr["color"][0], pr["color"][1], pr["color"][2]))
	sm.set_shader_parameter("intensity", float(pr["intensity"]))
	sm.set_shader_parameter("seed", float(pr["seed"]))
	sm.render_priority = 3
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
