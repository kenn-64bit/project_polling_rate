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
## Ground height under the lane (set by Arena): where water leaves its wet trail.
var ground_y: float = 0.0
## Speed stretch: fast spells are smooth oblongs along the flight axis, slow ones stay round.
var _stretch: Vector3 = Vector3.ONE
var _wet_t: float = 0.0
## Fire: the flame tongues that spin and lick around the ball.
var _flames: Node3D
var _tongues: Array[Node3D] = []
## Fire: a long ribbon of flame left behind the ball (world-space history of its path).
var _ribbon: MeshInstance3D
var _ribbon_mesh: ImmediateMesh
var _ribbon_mat: StandardMaterial3D
var _history: Array[Vector3] = []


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
		create_tween().tween_property(_visual, "scale", _visual_scale(s), 0.12)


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
	if spell and spell.id == &"water" and _t > 0.85 and get_parent() is Node3D:
		# The jet lands: a splash puddle soaks the ground around the target.
		for i: int in 4:
			var at := Vector3(global_position.x + randf_range(-0.7, 0.7), ground_y + 0.04, global_position.z + randf_range(-0.7, 0.7))
			SpellFx.wet_spot(get_parent() as Node3D, at, randf_range(1.0, 1.7) * SpellFx.SCALE * 0.6, 3.5)
	if _ribbon_mat:
		create_tween().tween_property(_ribbon_mat, "albedo_color:a", 0.0, 0.45)  # the flame tail dies out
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
				_drip_ground()
			&"fire":
				var f: float = 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.03)
				_visual.scale = _visual_scale(f * clampf(sqrt(power / _base_power), 0.45, 1.0))
				_animate_flames(delta)
				_update_ribbon()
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


## Visual scale: the spell's size share times the arena scale, stretched along the flight axis.
func _visual_scale(k: float = 1.0) -> Vector3:
	return _stretch * k * SpellFx.SCALE


## Water leaves dark wet patches on the ground it passes over.
func _drip_ground() -> void:
	if _t < 0.06 or _t - _wet_t < 0.045 or not get_parent() is Node3D:
		return
	_wet_t = _t
	var at := Vector3(global_position.x + randf_range(-0.3, 0.3), ground_y + 0.04, global_position.z + randf_range(-0.3, 0.3))
	SpellFx.wet_spot(get_parent() as Node3D, at, randf_range(0.5, 1.0) * SpellFx.SCALE * 0.6)


## Fire: the tongues spin around the ball and lick (stretch and shrink) out of phase.
func _animate_flames(delta: float) -> void:
	if _flames == null:
		return
	_flames.rotate_object_local(Vector3.BACK, delta * 7.0)
	var now: float = Time.get_ticks_msec() * 0.001
	for i: int in _tongues.size():
		var wob: float = sin(now * 21.0 + float(i) * 1.7)
		_tongues[i].scale = Vector3(1.0 + 0.15 * wob, 1.0 + 0.15 * wob, 1.0 + 0.35 * wob)


## Fire: two rings of soft flame puffs (orange, then shorter yellow) leaning out from the ball and trailing behind it.
func _build_flames(radius: float) -> void:
	_flames = Node3D.new()
	_visual.add_child(_flames)
	var layers: Array[Array] = [[5, 0.0, 0.55, 2.2, Color(1.0, 0.5, 0.05, 0.22)], [5, 0.31, 0.4, 1.5, Color(1.0, 0.8, 0.3, 0.22)]]
	for layer: Array in layers:
		var count: int = layer[0]
		var offset: float = layer[1]
		var width: float = layer[2]
		var length: float = layer[3]
		var tint: Color = layer[4]
		for i: int in count:
			var holder := Node3D.new()
			holder.rotation.z = offset + TAU * float(i) / float(count)
			_flames.add_child(holder)
			# The tilt node sits on the rim of the ball and leans the tongue outward.
			var tilt := Node3D.new()
			tilt.position = Vector3(radius * 0.8, 0.0, radius * 0.2)
			tilt.rotation.y = 0.3
			holder.add_child(tilt)
			# A soft rounded teardrop (a stretched ball), not a sharp cone.
			var puff := MeshInstance3D.new()
			puff.mesh = Shapes3D.sphere(radius * width, 12, 8)
			puff.scale = Vector3(1.0, 1.0, length / width)
			puff.position = Vector3(0.0, 0.0, radius * length * 0.5)
			puff.material_override = SpellFx.additive(tint, null, false)
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tilt.add_child(puff)
			_tongues.append(tilt)


const RIBBON_POINTS: int = 30
const RIBBON_STEP: float = 0.25
const RIBBON_HALF_WIDTH: float = 0.5


## Fire: the long, flowing flame tail. Two stacked ribbons follow the ball's path, tapering and
## cooling from white-yellow to orange to dark red and fading out, with a wobble that makes it lick.
func _build_ribbon() -> void:
	_ribbon_mesh = ImmediateMesh.new()
	_ribbon = MeshInstance3D.new()
	_ribbon.mesh = _ribbon_mesh
	_ribbon.top_level = true
	_ribbon_mat = SpellFx.additive(Color.WHITE, null, false)
	_ribbon_mat.vertex_color_use_as_albedo = true
	_ribbon.material_override = _ribbon_mat
	_ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ribbon)
	_history = [global_position]


func _flame_color(u: float, core: bool) -> Color:
	var stops: Array[Color] = [Color(1.0, 0.8, 0.3, 0.7), Color(0.95, 0.42, 0.05, 0.6), Color(0.4, 0.14, 0.06, 0.45), Color(0.18, 0.08, 0.05, 0.0)]
	if core:
		stops = [Color(1.0, 0.9, 0.45, 0.6), Color(1.0, 0.6, 0.1, 0.45), Color(0.8, 0.25, 0.02, 0.25), Color(0.4, 0.1, 0.02, 0.0)]
	var f: float = clampf(u, 0.0, 1.0) * 3.0
	var i: int = mini(int(f), 2)
	return stops[i].lerp(stops[i + 1], f - float(i))


func _update_ribbon() -> void:
	if _ribbon == null:
		return
	if global_position.distance_to(_history[0]) >= RIBBON_STEP:
		_history.push_front(global_position)
		if _history.size() > RIBBON_POINTS:
			_history.pop_back()
	var pts: Array[Vector3] = [global_position]
	pts.append_array(_history)
	_ribbon_mesh.clear_surfaces()
	if pts.size() < 3:
		return
	var now: float = Time.get_ticks_msec() * 0.001
	for core: bool in [false, true]:
		_ribbon_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i: int in pts.size():
			var u: float = float(i) / float(RIBBON_POINTS)
			var a: Vector3 = pts[maxi(i - 1, 0)]
			var b: Vector3 = pts[mini(i + 1, pts.size() - 1)]
			var side: Vector3 = (a - b).cross(SpellFx.ARC_FACING)
			side = side.normalized() if side.length() > 1e-4 else Vector3.RIGHT
			# Fat near the head, tapering to a wisp; the tail sways like flame.
			var w: float = RIBBON_HALF_WIDTH * SpellFx.SCALE * smoothstep(0.0, 0.14, u) * pow(1.0 - minf(u, 1.0), 0.8) * (0.4 if core else 1.0)
			var sway: float = sin(now * 11.0 + float(i) * 0.7) * 0.12 * u * SpellFx.SCALE
			var c: Vector3 = pts[i] + side * sway
			var col: Color = _flame_color(u * (1.4 if core else 1.0), core)
			_ribbon_mesh.surface_set_color(col)
			_ribbon_mesh.surface_add_vertex(c - side * w)
			_ribbon_mesh.surface_set_color(col)
			_ribbon_mesh.surface_add_vertex(c + side * w)
		_ribbon_mesh.surface_end()


func _build_visual() -> void:
	_visual = Node3D.new()
	add_child(_visual)
	var radius: float = 0.2
	# The faster the spell, the longer and smoother it gets (volume roughly kept); the slow boulder stays round.
	var k: float = 1.0 if spell.id == &"earth" else clampf(1.0 + (spell.speed - 3.0) * 0.35, 1.0, 2.6)
	var girth: float = lerpf(1.0, 1.0 / sqrt(k), 0.6)
	_stretch = Vector3(girth, girth, k)
	match spell.id:
		&"fire":
			# Lava fireball: a glowing yellow oblong body with darker orange cracks, a wispy translucent
			# flame shell and swept-back flame tongues, a brown smoke streak with flying embers behind it.
			radius = 0.3
			var core := MeshInstance3D.new()
			core.mesh = Shapes3D.sphere(radius, 16, 10)
			core.material_override = SpellFx.magma_material()
			core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_visual.add_child(core)
			var shell := MeshInstance3D.new()
			shell.mesh = Shapes3D.sphere(radius * 1.45, 16, 10)
			shell.material_override = SpellFx.gas_material(Color(1.0, 0.55, 0.1), 1.0)
			shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_visual.add_child(shell)
			_build_flames(radius)
			_visual.add_child(SpellFx.glow(Color(1.0, 0.6, 0.1, 0.55), radius * 3.8))
			_build_ribbon()
			_trail = _emitter(
				24, 0.5, radius * 0.7, Vector3(0.0, 0.8, 0.0), 0.3, [Color(1.0, 0.95, 0.6, 0.9), Color(1.0, 0.55, 0.0, 0.7), Color(0.4, 0.1, 0.0, 0.0)]
			)
			var embers: CPUParticles3D = _emitter(
				50, 1.0, radius * 0.8, Vector3(0.0, -2.2, 0.0), 0.2, [Color(1.0, 0.95, 0.6, 1.0), Color(1.0, 0.6, 0.1, 1.0), Color(0.7, 0.2, 0.02, 0.0)]
			)
			embers.initial_velocity_min = 1.0 * SpellFx.SCALE
			embers.initial_velocity_max = 2.6 * SpellFx.SCALE
			embers.direction = Vector3.UP
			embers.spread = 80.0
			add_child(embers)
			_extra.append(embers)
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
			# Heavy drips peel off the jet and fall to the ground (where the wet patches appear).
			var drips: CPUParticles3D = _emitter(
				36, 0.9, radius * 0.8, Vector3(0.0, -14.0, 0.0), 0.2, [Color(0.95, 1.0, 1.0, 1.0), Color(0.45, 0.75, 1.0, 0.9), Color(0.3, 0.55, 0.95, 0.0)]
			)
			drips.direction = Vector3.DOWN
			drips.spread = 50.0
			drips.initial_velocity_min = 0.2 * SpellFx.SCALE
			drips.initial_velocity_max = 1.0 * SpellFx.SCALE
			add_child(drips)
			_extra.append(drips)
		&"earth":
			# One big boulder of square / rectangular chunks jammed together
			# (SpellFx.chunk_cluster), tumbling as one, with a dust trail.
			radius = 0.34
			var boulder: Node3D = SpellFx.chunk_cluster(1.1)
			_visual.add_child(boulder)
			_rocks.append(boulder)
			_trail = _emitter(30, 0.8, radius * 0.9, Vector3(0.0, 0.15, 0.0), 0.5, [Color(0.8, 0.7, 0.55, 0.75), Color(0.6, 0.52, 0.42, 0.0)])
			# A dust streak behind the tumbling boulder (it does not tumble with it).
			var streak := Node3D.new()
			add_child(streak)
			if _to.distance_to(_from) > 0.01:
				streak.basis = Basis.looking_at((_to - _from).normalized(), Vector3.UP)
			streak.scale = Vector3.ONE * SpellFx.SCALE
			streak.add_child(SpellFx.cone_tail(0.3, 1.6, SpellFx.additive(Color(0.78, 0.68, 0.52, 0.3), null, false)))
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
	_visual.scale = _visual_scale()  # looks only: the collision sphere keeps its tuned size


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
	# A tapered tail behind the body turns the ball into a teardrop (the stretch lengthens it further).
	_visual.add_child(SpellFx.cone_tail(radius * 0.9, radius * 3.0, Shapes3D.unshaded(Color(outer.lightened(0.15), 0.55))))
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
