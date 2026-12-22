class_name Projectile
extends Area3D
## Reusable spell projectile. It flies a fixed, gently arced path down the lane
## from the caster's staff to the target's chest. Static combat: nothing steers.
##
## Collisions (Area3D):
## * Another side's projectile -> `clashed` (emitted once, by the lower instance id).
## * The enemy wizard's hurtbox (meta "hurtbox_side") -> `reached_target`.
## Reaching the end of the path also counts as reaching the target.
## DuelController resolves both and calls pop() / set_power().

signal reached_target(projectile: Projectile)
signal clashed(a: Projectile, b: Projectile)

const LAYER_PROJECTILE: int = 1
const LAYER_HURTBOX: int = 2
const ARC_HEIGHT: float = 0.35
const HEAVY_SPEED: float = 5.0
const FREE_DELAY: float = 0.6
## Visual-only projectiles stop here until the host pops them.
const VISUAL_MAX_T: float = 0.98
## Snapshot drift (path share) before a visual projectile is eased back.
const SYNC_TOLERANCE: float = 0.08
## Particle count factor in Low graphics mode.
const LOW_PARTICLES: float = 0.35

var owner_side: int = 0
var spell: SpellData
## False when Echo Decay stripped the spell's on-hit utility (stagger, statuses...).
var utility: bool = true
## Current damage (shrinks after a lost clash share).
var power: float = 0.0
var speed: float = 6.0
var alive: bool = false
## LAN client mirror: no collisions (the host decides clashes and hits); it
## flies the path, waits just short of the target and is popped by the host.
var visual_only: bool = false

var _from: Vector3 = Vector3.ZERO
var _to: Vector3 = Vector3.ZERO
var _t: float = 0.0
var _length: float = 1.0
var _base_power: float = 1.0
var _visual: Node3D
var _trail: CPUParticles3D
var _extra: Array[CPUParticles3D] = []
var _rocks: Array[Node3D] = []
var _beam: Node3D
var _beam_mats: Array[StandardMaterial3D] = []
var _beam_blobs: MultiMesh
var _beam_foam: MultiMesh
var _beam_seeds: PackedFloat32Array = PackedFloat32Array()


func _ready() -> void:
	collision_layer = LAYER_PROJECTILE
	collision_mask = LAYER_PROJECTILE | LAYER_HURTBOX
	if visual_only:
		monitoring = false
		monitorable = false
		return
	monitoring = true
	monitorable = true
	area_entered.connect(_on_area_entered)


func launch(side: int, p_spell: SpellData, p_power: float, p_speed: float, from: Vector3, to: Vector3) -> void:
	owner_side = side
	spell = p_spell
	power = p_power
	_base_power = maxf(p_power, 0.01)
	speed = maxf(p_speed, 0.5)
	_set_path(from, to)
	global_position = from
	alive = true
	_build_visual()


## Seconds until it reaches the end of its path.
func time_to_target() -> float:
	return (1.0 - _t) * _length / speed


func set_power(p: float) -> void:
	power = p
	if _visual:
		var s: float = clampf(sqrt(power / _base_power), 0.45, 1.0)
		create_tween().tween_property(_visual, "scale", Vector3.ONE * s, 0.12)


## Removes it from play with a short delay so the trail can fade.
func pop() -> void:
	if not alive:
		return
	alive = false
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)
	if _visual:
		_visual.visible = false
	if _trail:
		_trail.emitting = false
	if _beam:
		var bt := create_tween().set_parallel(true)
		for m: StandardMaterial3D in _beam_mats:
			bt.tween_property(m, "albedo_color:a", 0.0, 0.25)
	for e: CPUParticles3D in _extra:
		e.emitting = false
	if is_inside_tree():
		var life := create_tween()
		life.tween_interval(FREE_DELAY)
		life.tween_callback(queue_free)
	else:
		queue_free()  # already detached (audit #11)


func _set_path(from: Vector3, to: Vector3) -> void:
	_from = from
	_to = to
	_t = 0.0
	_length = maxf(from.distance_to(to), 0.1)


func _physics_process(delta: float) -> void:
	if not alive:
		return
	_t = minf(_t + speed * delta / _length, VISUAL_MAX_T if visual_only else 1.0)
	global_position = _from.lerp(_to, _t) + Vector3(0.0, sin(_t * PI) * ARC_HEIGHT, 0.0)
	if _visual:
		match spell.id:
			&"earth":
				_visual.rotate_object_local(Vector3.RIGHT, delta * 7.0)  # the clump tumbles as one
			&"water":
				_update_beam()
			&"fire":
				var f: float = 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.03)
				_visual.scale = Vector3.ONE * f * clampf(sqrt(power / _base_power), 0.45, 1.0) * SpellFx.SCALE
	if _t >= 1.0 and not visual_only:
		reached_target.emit(self)


## Progress along the path, 0..1 (LAN snapshots).
func get_progress() -> float:
	return _t


## LAN client: eases toward the host's progress when they drift apart.
func sync_progress(t: float) -> void:
	if not alive:
		return
	if absf(t - _t) > SYNC_TOLERANCE:
		_t = clampf(lerpf(_t, t, 0.5), 0.0, VISUAL_MAX_T if visual_only else 1.0)


func _on_area_entered(area: Area3D) -> void:
	if not alive:
		return
	var other := area as Projectile
	if other:
		if other.alive and other.owner_side != owner_side and get_instance_id() < other.get_instance_id():
			clashed.emit(self, other)
		return
	if area.has_meta("hurtbox_side") and int(area.get_meta("hurtbox_side")) != owner_side:
		reached_target.emit(self)


func _build_visual() -> void:
	_visual = Node3D.new()
	add_child(_visual)
	var radius: float = 0.2
	match spell.id:
		&"fire":
			# Fireball: dark-red outline, orange body, yellow-white core,
			# a thick flame trail and falling sparks left behind.
			radius = 0.32
			_outline(radius * 1.06, Color("7a1606"))
			_ball(radius, Color("ff5a12"), Color("fff1a8"), 0.55)
			# Flame tail streaming back from the ball (local +Z = behind).
			for k: Vector3 in [Vector3(radius * 1.05, radius * 2.6, 0.0), Vector3(radius * 0.7, radius * 1.9, 1.0)]:
				var tail := MeshInstance3D.new()
				tail.mesh = Shapes3D.cylinder(0.0, k.x, k.y, 10)
				tail.rotation = Vector3(PI * 0.5, 0.0, 0.0)
				tail.position = Vector3(0.0, 0.0, k.y * 0.5 + radius * 0.2)
				tail.material_override = Shapes3D.unshaded(Color("ff8a2a", 0.9) if k.z == 0.0 else Color("ffd35a"))
				tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_visual.add_child(tail)
			_trail = _emitter(
				60, 0.55, radius * 0.8, Vector3(0.0, 1.0, 0.0), 0.5, [Color(1.0, 0.95, 0.55, 1.0), Color(1.0, 0.45, 0.1, 0.9), Color(0.45, 0.3, 0.25, 0.0)]
			)
			var sparks: CPUParticles3D = _emitter(
				60, 1.0, radius * 0.7, Vector3(0.0, -2.2, 0.0), 0.24, [Color(1.0, 1.0, 0.8, 1.0), Color(1.0, 0.7, 0.2, 1.0), Color(1.0, 0.3, 0.05, 0.0)]
			)
			sparks.initial_velocity_min = 1.0 * SpellFx.SCALE
			sparks.initial_velocity_max = 2.4 * SpellFx.SCALE
			sparks.direction = Vector3.UP
			sparks.spread = 80.0
			add_child(sparks)
			_extra.append(sparks)
			# Reference look: white-hot glow wrapped in crackling arcs, a smoky trail behind.
			_visual.add_child(SpellFx.glow(Color(1.0, 0.6, 0.2, 0.85), radius * 4.2))
			_visual.add_child(SpellFx.glow(Color(1.0, 0.95, 0.75, 0.9), radius * 1.8))
			_visual.add_child(SpellFx.crackle(Color(1.0, 0.85, 0.5), radius * 1.9, 4))
			var smoke: CPUParticles3D = SpellFx.smoke_trail(radius * 1.6 * SpellFx.SCALE, 46)
			add_child(smoke)
			_extra.append(smoke)
		&"water":
			# Water cannon: a thick, wobbling jet from the caster's staff to the
			# head (see _update_beam), a foamy head and heavy spray.
			radius = 0.34
			_outline(radius * 1.05, Color("1d4f9e"), Vector3(1.0, 1.0, 1.3))
			var head := MeshInstance3D.new()
			head.mesh = Shapes3D.sphere(radius, 16, 8)
			head.scale = Vector3(1.0, 1.0, 1.3)
			head.material_override = Shapes3D.unshaded(Color(0.4, 0.74, 1.0, 0.85))
			head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_visual.add_child(head)
			var foam := MeshInstance3D.new()
			foam.mesh = Shapes3D.sphere(radius * 0.6, 12, 6)
			foam.position = Vector3(0.0, 0.0, -radius * 0.45)
			foam.material_override = Shapes3D.unshaded(Color(0.92, 0.98, 1.0))
			_visual.add_child(foam)
			_visual.add_child(SpellFx.glow(Color(0.5, 0.8, 1.0, 0.8), radius * 4.0))
			_build_beam(radius * SpellFx.SCALE)
			_trail = _emitter(
				120, 0.6, radius * 0.9, Vector3(0.0, -2.0, 0.0), 0.36, [Color(0.95, 0.99, 1.0, 0.95), Color(0.45, 0.75, 1.0, 0.85), Color(0.3, 0.55, 0.95, 0.0)]
			)
		&"earth":
			# One big boulder of square / rectangular chunks jammed together
			# (SpellFx.chunk_cluster), tumbling as one, with a dust trail.
			radius = 0.34
			var boulder: Node3D = SpellFx.chunk_cluster(1.1)
			_visual.add_child(boulder)
			_rocks.append(boulder)
			_trail = _emitter(30, 0.8, radius * 0.9, Vector3(0.0, 0.15, 0.0), 0.5, [Color(0.8, 0.7, 0.55, 0.75), Color(0.6, 0.52, 0.42, 0.0)])
		_:
			_ball(radius, spell.color, spell.color.lightened(0.4), 0.35)
			_trail = _emitter(24, 0.45, radius * 0.6, Vector3(0.0, 0.4, 0.0), 0.22, [Color(spell.color.lightened(0.3), 0.9), Color(spell.color, 0.0)])
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	# Hit size stays as tuned (light 0.22, heavy 0.34), whatever the look.
	sphere.radius = 0.34 if spell.speed < HEAVY_SPEED else 0.22
	shape.shape = sphere
	add_child(shape)
	add_child(_trail)
	_trail.emitting = true
	# Face the flight direction (water jet stretches along it).
	if _to.distance_to(_from) > 0.01:
		_visual.basis = Basis.looking_at((_to - _from).normalized(), Vector3.UP)
	_visual.scale = Vector3.ONE * SpellFx.SCALE  # looks only: the collision sphere keeps its tuned size


## A rough rock with a dark outline, lighter top and a moss cap.
static func make_rock(r: float) -> Node3D:
	var n := Node3D.new()
	var shell := MeshInstance3D.new()
	shell.mesh = Shapes3D.sphere(r * 1.16, 8, 5)
	var om := Shapes3D.unshaded(Color("3b2f24"))
	om.cull_mode = BaseMaterial3D.CULL_FRONT
	shell.material_override = om
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(shell)
	var body := MeshInstance3D.new()
	body.mesh = Shapes3D.sphere(r, 8, 5)
	body.scale = Vector3(1.0, 0.85, 0.95)
	body.material_override = Shapes3D.unshaded(Color("8d7a62"))
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(body)
	var top := MeshInstance3D.new()
	top.mesh = Shapes3D.sphere(r * 0.55, 6, 4)
	top.position = Vector3(r * 0.2, r * 0.45, r * 0.2)
	top.material_override = Shapes3D.unshaded(Color("a8957c"))
	n.add_child(top)
	var moss := MeshInstance3D.new()
	moss.mesh = Shapes3D.sphere(r * 0.6, 8, 4)
	moss.position = Vector3(-r * 0.15, r * 0.6, 0.0)
	moss.scale = Vector3(1.0, 0.35, 1.0)
	moss.material_override = Shapes3D.unshaded(Palette.EARTH.lightened(0.15))
	n.add_child(moss)
	return n


## Water cannon: a rushing stream of wobbling water blobs and foam that
## flow from the caster's staff to the head (repositioned every frame), so it
## reads as gushing water, not a solid column.
const STREAM_BLOBS: int = 22
const STREAM_FOAM: int = 12


func _build_beam(radius: float) -> void:
	# Two MultiMeshes (stream blobs, foam) instead of 34 MeshInstance3D nodes:
	# two draw calls, and no per-node look_at() every physics tick.
	_beam = Node3D.new()
	_beam.top_level = true
	add_child(_beam)
	var blob_mat := Shapes3D.unshaded(Color(1.0, 1.0, 1.0, 0.72))
	blob_mat.vertex_color_use_as_albedo = true
	var foam_mat := Shapes3D.unshaded(Color(0.94, 0.99, 1.0, 0.9))
	_beam_mats = [blob_mat, foam_mat]
	var blobs: int = STREAM_BLOBS  # spell effects are locked to full quality
	var foam: int = STREAM_FOAM
	_beam_blobs = _beam_multimesh(Shapes3D.sphere(radius * 0.85, 10, 6), blob_mat, blobs, true)
	_beam_foam = _beam_multimesh(Shapes3D.sphere(radius * 0.42, 10, 6), foam_mat, foam, false)
	_beam_seeds.clear()
	for i: int in blobs + foam:
		_beam_seeds.append(randf())
	_update_beam()


func _beam_multimesh(mesh: Mesh, mat: Material, count: int, colors: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = count
	if colors:
		var water := Color(0.38, 0.7, 1.0)
		var deep := Color(0.22, 0.52, 0.95)
		for i: int in count:
			mm.set_instance_color(i, deep if i % 3 == 0 else water)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.add_child(mmi)
	return mm


func _update_beam() -> void:
	if _beam == null:
		return
	var head: Vector3 = global_position
	var from: Vector3 = _from
	var length: float = from.distance_to(head)
	_beam.global_position = Vector3.ZERO
	_beam.visible = length > 0.05
	if not _beam.visible:
		return
	var dir: Vector3 = (head - from).normalized()
	var side: Vector3 = dir.cross(Vector3.UP).normalized()
	var facing := Basis.looking_at(dir, Vector3.UP)
	var now: float = Time.get_ticks_msec() * 0.001
	var n_blobs: int = _beam_blobs.instance_count
	for i: int in _beam_seeds.size():
		var is_foam: bool = i >= n_blobs
		var mm: MultiMesh = _beam_foam if is_foam else _beam_blobs
		var idx: int = i - n_blobs if is_foam else i
		var sd: float = _beam_seeds[i]
		var n: float = float(mm.instance_count)
		# Each blob rushes forward along the stream and wraps around.
		var t: float = fposmod(float(idx) / n + now * (2.4 if is_foam else 1.8) + sd * 0.07, 1.0)
		var wob := (side * sin(now * 13.0 + sd * 20.0) * 0.09 + Vector3.UP * cos(now * 11.0 + sd * 17.0) * 0.07) * SpellFx.SCALE
		if is_foam:
			wob *= 2.2
		# Thicker toward the head, pulsing.
		var k: float = (0.55 + 0.6 * t) * (1.0 + 0.18 * sin(now * 15.0 + sd * 9.0))
		mm.set_instance_transform(idx, Transform3D(facing.scaled(Vector3(k, k, k * 1.6)), from.lerp(head, t) + wob))


## Cartoon outline: a slightly bigger back-face shell in a dark colour.
func _outline(radius: float, color: Color, stretch: Vector3 = Vector3.ONE) -> void:
	var shell := MeshInstance3D.new()
	shell.mesh = Shapes3D.sphere(radius * 1.16, 14, 8)
	shell.scale = stretch
	var mat := Shapes3D.unshaded(color)
	mat.cull_mode = BaseMaterial3D.CULL_FRONT
	shell.material_override = mat
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(shell)


## Glowing ball: a bright inner core seen through a translucent outer shell,
## plus a soft halo.
func _ball(radius: float, outer: Color, inner: Color, halo_alpha: float) -> void:
	var glow := MeshInstance3D.new()
	glow.mesh = Shapes3D.sphere(radius * 1.6, 12, 6)
	glow.material_override = Shapes3D.unshaded(Color(outer.lightened(0.2), halo_alpha * 0.6))
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(glow)
	var hot := MeshInstance3D.new()
	hot.mesh = Shapes3D.sphere(radius * 0.72, 12, 6)
	hot.material_override = Shapes3D.unshaded(inner)
	hot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(hot)
	var core := MeshInstance3D.new()
	core.mesh = Shapes3D.sphere(radius, 14, 8)
	core.material_override = Shapes3D.unshaded(Color(outer, 0.62))
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(core)


## World-space trail particles with a colour ramp.
func _emitter(amount: int, lifetime: float, emit_radius: float, gravity: Vector3, size: float, ramp_colors: Array) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	# Sized for the PS1 arena (SpellFx.SCALE); full counts on every preset (HD spell layer).
	size *= SpellFx.SCALE
	emit_radius *= SpellFx.SCALE
	p.mesh = Shapes3D.particle_quad(size)  # shared mesh + material, not one per cast
	p.local_coords = false
	p.amount = amount
	p.lifetime = lifetime
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = emit_radius
	p.gravity = gravity
	p.initial_velocity_min = 0.05
	p.initial_velocity_max = 0.35
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var ramp := Gradient.new()
	ramp.set_color(0, ramp_colors[0])
	ramp.set_color(1, ramp_colors[ramp_colors.size() - 1])
	if ramp_colors.size() > 2:
		ramp.add_point(0.45, ramp_colors[1])
	p.color_ramp = ramp
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
