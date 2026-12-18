extends Node3D
## Runtime behaviour of a baked PS1 map (attached by tools/bake_ps1_maps.gd).
## 1:1 with the per-frame code in reference/prototype.html (search "function frame(").

@export_enum("home", "clearing", "town") var map_id := "clearing"

# Ground height under each duel spot (prototype: H(0,-11.6) and H(0,7) for the clearing, 0 in town).
const BASE_Y := {
	"clearing": {"wizard_rival": 0.068493, "wizard_ghost": 0.068493, "wizard_player": 0.186964},
	"town": {"wizard_rival": 0.0, "wizard_ghost": 0.0, "wizard_player": 0.0},
}
const BIRD_INDEX := {"clearing": 0, "home": 1, "town": 2}   # phase offset used by the prototype
const BIRD_REST := {"clearing": Vector2(2.98, -1.2), "home": Vector2(2.2, 0.5), "town": Vector2(2.98, -1.2)} # (y, rotation.y)

var _wiz := {}
var _birds: Array[Node3D] = []
var _boat: Node3D
var _boat_mirror: Node3D
var _bird_on_boat: Node3D
var _bird_mirror: Node3D
## Reflection in the lake plane (y = 0).
const _FLIP_Y := Transform3D(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3.ZERO)
var _points := {}   # MeshInstance3D -> full points ArrayMesh (PS1Settings particle share trims a copy)


func _ready() -> void:
	for nm: String in ["wizard_rival", "wizard_ghost", "wizard_player"]:
		var w := find_child(nm, true, false) as Node3D
		if w:
			_wiz[nm] = w
	for b: Node in find_children("cockatiel*", "", true, false):
		_birds.append(b as Node3D)
	_boat = find_child("boat", true, false) as Node3D
	_boat_mirror = find_child("boat_mirror", true, false) as Node3D
	if _boat:
		_boat.rotation_order = EULER_ORDER_XYZ   # three.js Euler order
		_bird_on_boat = _boat.find_child("cockatiel*", false, false) as Node3D
	if _boat_mirror:
		for c: Node in _boat_mirror.get_children():
			if not c is MeshInstance3D and c is Node3D:
				_bird_mirror = c as Node3D # the reflected cockatiel (unnamed group)
	for mi: Node in find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh as ArrayMesh
		if m and m.get_surface_count() == 1 and m.surface_get_primitive_type(0) == Mesh.PRIMITIVE_POINTS:
			_points[mi] = m
	var settings := get_node_or_null("/root/PS1Settings")
	if settings:
		settings.changed.connect(_apply_particle_share)
		_apply_particle_share()


## Low preset: draw only the first count x particle_share() points (a trimmed copy of each mesh).
func _apply_particle_share() -> void:
	var share: float = get_node("/root/PS1Settings").call("particle_share")
	for mi: MeshInstance3D in _points:
		var full: ArrayMesh = _points[mi]
		if share >= 1.0:
			mi.mesh = full
			continue
		var arrays: Array = full.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var keep := maxi(1, int(verts.size() * share))
		arrays[Mesh.ARRAY_VERTEX] = verts.slice(0, keep)
		var custom: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		arrays[Mesh.ARRAY_CUSTOM0] = custom.slice(0, keep * 4)
		var trimmed := ArrayMesh.new()
		trimmed.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		trimmed.surface_set_material(0, full.surface_get_material(0))
		mi.mesh = trimmed


## Which wizards are shown: "lobby" shows only the grey placeholder on the rival's spot.
func set_screen(screen: String) -> void:
	if _wiz.has("wizard_rival"): _wiz["wizard_rival"].visible = screen != "lobby"
	if _wiz.has("wizard_ghost"): _wiz["wizard_ghost"].visible = screen == "lobby"
	if _wiz.has("wizard_player"): _wiz["wizard_player"].visible = screen != "lobby"


func _process(_dt: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if BASE_Y.has(map_id):
		var b: Dictionary = BASE_Y[map_id]
		if _wiz.has("wizard_rival"): _wiz["wizard_rival"].position.y = b["wizard_rival"] + sin(t * 2.0) * 0.06
		if _wiz.has("wizard_player"): _wiz["wizard_player"].position.y = b["wizard_player"] + sin(t * 2.0 + 2.0) * 0.06
		if _wiz.has("wizard_ghost"): _wiz["wizard_ghost"].position.y = b["wizard_ghost"] + sin(t * 1.5) * 0.08
	var i: int = BIRD_INDEX[map_id]
	for bird: Node3D in _birds:
		var rest: Vector2 = BIRD_REST[map_id]
		var ph := fmod(t * 0.6 + i * 1.7, 4.0)
		bird.position.y = rest.x + (sin(ph / 0.35 * PI) * 0.12 if ph < 0.35 else 0.0)
		bird.rotation.y = rest.y + sin(t * 0.9 + i) * 0.35 + (0.6 if ph > 2.0 and ph < 2.6 else 0.0)
	if _boat:
		_boat.position.y = sin(t * 1.1) * 0.06
		_boat.rotation = Vector3(sin(t * 0.7) * 0.02, 0.18, sin(t * 0.9) * 0.03)
		if _boat_mirror:
			# Whole transform, not Euler angles: a (1,-1,1) scale decomposes as (-1,-1,-1) plus a
			# half turn, so setting .rotation on the mirror spun the reflection 180 degrees.
			_boat_mirror.transform = _FLIP_Y * _boat.transform
			if _bird_on_boat and _bird_mirror:
				_bird_mirror.transform = _bird_on_boat.transform
