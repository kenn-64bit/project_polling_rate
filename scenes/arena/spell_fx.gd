class_name SpellFx
extends RefCounted
## Spell visual building blocks: glows, crackling arcs, smoke trails, ring-burst
## impacts, angular rock chunks and the streaking lightning bolt.
##
## Every spell visual lives on FX_LAYER. The arena draws that layer in its own
## full-resolution view above the low-res PS1 world (Arena FxView), so spells
## stay sharp, unpixelated and at full particle counts on every graphics preset.

## Render layer 20: drawn only by the arena's HD FX camera.
const FX_LAYER: int = 1 << 19
## Spell visuals were sized for the old 5.4-unit lane; the PS1 lane is 18.6 units
## and the wizards ~3 units tall, so effects scale up by this (looks only, hitboxes unchanged).
const SCALE: float = 2.2
## Temporary effect roots (impact bursts, lightning bolts) join this group so Arena.clear_fx() can drop them.
const TEMP_GROUP: StringName = &"spell_fx_temp"
const ARC_FACING: Vector3 = Vector3(0.0, 0.79, 0.61)  # toward the arena camera

static var _ring_tex: Texture2D
static var _star_mesh: ArrayMesh
static var _glow_mats: Dictionary = {}


## Puts `n` and everything under it (now and later) on FX_LAYER.
static func mark(n: Node) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = FX_LAYER
	if not n.child_entered_tree.is_connected(mark):
		n.child_entered_tree.connect(mark)
	for c: Node in n.get_children():
		mark(c)


## Additive camera-facing glow (soft radial falloff).
static func glow(color: Color, size: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	mi.mesh = q
	mi.material_override = additive(color, Shapes3D.soft_dot_texture())
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Unshaded additive billboard material (one per call: callers tween its alpha).
static func additive(color: Color, tex: Texture2D = null, billboard: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = color
	m.albedo_texture = tex
	m.no_depth_test = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.render_priority = 10  # glows draw after smoke / particles at the same depth (no dark core)
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	return m


## Thin bright ring with a soft inner fill (impact shockwave).
static func ring_texture() -> Texture2D:
	if _ring_tex:
		return _ring_tex
	var n: int = 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y: int in n:
		for x: int in n:
			var d: float = Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5).length() / (n * 0.5)
			var ring: float = exp(-pow((d - 0.86) / 0.06, 2.0))
			var fill: float = clampf(1.0 - d, 0.0, 1.0) * 0.18
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(ring + fill, 0.0, 1.0)))
	_ring_tex = ImageTexture.create_from_image(img)
	return _ring_tex


## Radial spikes (the star flash of an impact), in the XY plane for billboarding.
static func star_mesh() -> ArrayMesh:
	if _star_mesh:
		return _star_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spikes: int = 12
	for i: int in spikes:
		var a: float = TAU * float(i) / float(spikes) + (0.13 if i % 2 == 0 else -0.09)
		var length: float = 1.0 if i % 2 == 0 else 0.62
		var dir := Vector3(cos(a), sin(a), 0.0)
		var side := Vector3(-dir.y, dir.x, 0.0) * 0.07
		st.set_color(Color(1.0, 1.0, 1.0, 1.0))
		st.add_vertex(side)
		st.add_vertex(-side)
		st.set_color(Color(1.0, 1.0, 1.0, 0.0))
		st.add_vertex(dir * length)
	_star_mesh = st.commit()
	return _star_mesh


## Jagged electric arcs around a core, regenerated every ~0.06 s (reference: glowing orb
## wrapped in lightning). Free it with the parent.
static func crackle(color: Color, radius: float, arcs: int = 4) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	mi.mesh = im
	var mat := additive(color, null, false)
	mat.vertex_color_use_as_albedo = true
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var timer := Timer.new()
	timer.wait_time = 0.06
	timer.autostart = true
	mi.add_child(timer)
	var rebuild := func() -> void:
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for a: int in arcs:
			var start := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)).normalized() * radius * 0.6
			var heading := Vector3(randf_range(-1.0, 1.0), randf_range(-0.6, 1.0), randf_range(-1.0, 1.0)).normalized()
			var prev := start
			var steps: int = 5
			for s: int in steps:
				var p: Vector3 = prev + (heading + Vector3(randf_range(-0.7, 0.7), randf_range(-0.7, 0.7), randf_range(-0.7, 0.7))).normalized() * radius * 0.42
				_ribbon_im(im, prev, p, radius * 0.03 * (1.0 - float(s) / float(steps)) + 0.008, Color(1.0, 1.0, 1.0, 1.0 - float(s) / float(steps + 1)))
				prev = p
		im.surface_end()
	timer.timeout.connect(rebuild)
	rebuild.call()
	return mi


static func _ribbon_im(im: ImmediateMesh, a: Vector3, b: Vector3, width: float, c: Color) -> void:
	var dir: Vector3 = (b - a).normalized()
	var side: Vector3 = dir.cross(ARC_FACING).normalized() * width
	if side.length() < 1e-4:
		side = Vector3.RIGHT * width
	for v: Vector3 in [a - side, a + side, b + side, a - side, b + side, b - side]:
		im.surface_set_color(c)
		im.surface_add_vertex(v)


## Dark, dissipating smoke left behind a projectile (world-space particles).
static func smoke_trail(size: float, amount: int = 40) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = Shapes3D.particle_quad(size)
	p.local_coords = false
	p.amount = amount
	p.lifetime = 0.9
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = size * 0.35
	p.gravity = Vector3(0.0, 0.8, 0.0)
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.5
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.5))
	curve.add_point(Vector2(1.0, 1.4))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.32, 0.22, 0.2, 0.7))
	ramp.set_color(1, Color(0.12, 0.1, 0.1, 0.0))
	p.color_ramp = ramp
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = true
	return p


## One-shot burst of world-space particles (sparks, droplets, shards, smoke).
static func _shot(mesh: Mesh, amount: int, life: float, speed: Vector2, gravity: Vector3, colors: Array[Color], spread: float = 180.0) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.gravity = gravity
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, colors[0])
	ramp.set_color(1, colors[colors.size() - 1])
	if colors.size() > 2:
		ramp.add_point(0.4, colors[1])
	p.color_ramp = ramp
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = true
	return p


## Unshaded box shard mesh tinted by the particle colour (earth debris, shield shards).
static func shard_mesh(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	b.material = m
	return b


## Ring-burst impact (reference: fireball explosion): white-hot flash, star spikes,
## an expanding shockwave ring, radial sparks and smoke, plus per-element extras.
## kind: &"fire" / &"water" / &"earth" / &"lightning" / &"aegis" (block) / &"break" (shield shattered).
static func impact(world: Node3D, at: Vector3, color: Color, kind: StringName, power: float = 1.0) -> void:
	if world == null or not is_instance_valid(world):
		return
	var root := Node3D.new()
	root.add_to_group(TEMP_GROUP)
	world.add_child(root)
	root.global_position = at
	var k: float = SCALE * 1.6 * clampf(0.6 + 0.4 * power, 0.6, 1.2)
	if kind == &"fire":
		color = Color(1.0, 0.55, 0.0)  # the fireball is orange, so is its burst
	var hot := Color(1.0, 0.97, 0.85)
	# Flash core.
	# Rock / shield hits are a duller thud: smaller white flash so the debris reads.
	var heavy: bool = kind == &"earth" or kind == &"break"
	var flash := glow(hot if not heavy else Color(1.0, 0.95, 0.85, 0.6), (0.9 if heavy else 1.6) * k)
	root.add_child(flash)
	var fm := flash.material_override as StandardMaterial3D
	var t := root.create_tween().set_parallel(true)
	flash.scale = Vector3.ONE * 0.4
	t.tween_property(flash, "scale", Vector3.ONE * 1.3, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(fm, "albedo_color:a", 0.0, 0.3).set_delay(0.08)
	# Colour bloom behind it.
	var bloom := glow(Color(color, 0.45 if heavy else 0.85), (1.6 if heavy else 2.4) * k)
	root.add_child(bloom)
	t.tween_property(bloom, "scale", Vector3.ONE * 1.4, 0.35).from(Vector3.ONE * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(bloom.material_override, "albedo_color:a", 0.0, 0.4).set_delay(0.1)
	# Star spikes.
	var star := MeshInstance3D.new()
	star.mesh = star_mesh()
	var sm := additive(color.lightened(0.35))
	sm.vertex_color_use_as_albedo = true
	star.material_override = sm
	star.rotation.z = randf() * TAU
	root.add_child(star)
	t.tween_property(star, "scale", Vector3.ONE * 1.25 * k, 0.16).from(Vector3.ONE * 0.2 * k).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(sm, "albedo_color:a", 0.0, 0.22).set_delay(0.08)
	# Shockwave ring.
	var ring := MeshInstance3D.new()
	var rq := QuadMesh.new()
	rq.size = Vector2(1.0, 1.0)
	ring.mesh = rq
	var rm := additive(color.lightened(0.25), ring_texture())
	ring.material_override = rm
	root.add_child(ring)
	t.tween_property(ring, "scale", Vector3.ONE * 2.6 * k, 0.38).from(Vector3.ONE * 0.3 * k).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(rm, "albedo_color:a", 0.0, 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	# Radial sparks + smoke.
	root.add_child(
		_shot(
			Shapes3D.particle_quad(0.12 * k),
			34,
			0.5,
			Vector2(3.5, 8.0) * k * 0.5,
			Vector3(0.0, -4.0, 0.0),
			[Color(1.0, 1.0, 0.9, 1.0), Color(color.lightened(0.3), 1.0), Color(color, 0.0)]
		)
	)
	root.add_child(
		_shot(
			Shapes3D.particle_quad(0.5 * k),
			10,
			0.9,
			Vector2(0.4, 1.4) * k * 0.5,
			Vector3(0.0, 0.8, 0.0),
			[Color(0.42, 0.36, 0.33, 0.32), Color(0.2, 0.18, 0.17, 0.0)]
		)
	)
	match kind:
		&"fire":
			root.add_child(
				_shot(
					Shapes3D.particle_quad(0.09 * k),
					26,
					0.9,
					Vector2(2.0, 5.0) * k * 0.5,
					Vector3(0.0, -2.5, 0.0),
					[Color(1.0, 0.92, 0.55, 1.0), Color(1.0, 0.55, 0.0, 1.0), Color(0.5, 0.12, 0.0, 0.0)]
				)
			)
		&"water":
			root.add_child(
				_shot(
					Shapes3D.particle_quad(0.14 * k),
					40,
					0.7,
					Vector2(2.5, 5.5) * k * 0.5,
					Vector3(0.0, -9.0, 0.0),
					[Color(0.95, 1.0, 1.0, 1.0), Color(0.45, 0.75, 1.0, 0.9), Color(0.3, 0.55, 0.95, 0.0)],
					70.0
				)
			)
		&"earth", &"break":
			var rock: Color = Color("8d7a62") if kind == &"earth" else Color(0.65, 0.95, 1.0)
			root.add_child(
				_shot(
					shard_mesh(Vector3(0.16, 0.12, 0.14) * k),
					18,
					0.9,
					Vector2(2.5, 6.0) * k * 0.5,
					Vector3(0.0, -10.0, 0.0),
					[Color(rock.lightened(0.2), 1.0), Color(rock, 1.0), Color(rock.darkened(0.3), 0.0)],
					80.0
				)
			)
			root.add_child(
				_shot(
					Shapes3D.particle_quad(0.6 * k),
					8,
					1.0,
					Vector2(0.5, 1.5) * k * 0.5,
					Vector3(0.0, 0.5, 0.0),
					[Color(0.62, 0.55, 0.45, 0.6), Color(0.5, 0.45, 0.38, 0.0)]
				)
			)
		&"lightning":
			var arcs := crackle(Color(0.55, 0.8, 1.0), 0.55 * k, 6)
			root.add_child(arcs)
			var at2 := arcs.create_tween()
			at2.tween_property(arcs.material_override, "albedo_color:a", 0.0, 0.35).set_delay(0.12)
		&"aegis":
			root.add_child(
				_shot(
					shard_mesh(Vector3(0.12, 0.12, 0.02) * k),
					14,
					0.6,
					Vector2(2.0, 4.0) * k * 0.5,
					Vector3(0.0, -3.0, 0.0),
					[Color(0.85, 1.0, 1.0, 1.0), Color(0.35, 0.9, 1.0, 0.9), Color(0.2, 0.6, 1.0, 0.0)]
				)
			)
	mark(root)
	# Owned by the node, so it can never call into a node that was freed early.
	var life := root.create_tween()
	life.tween_interval(1.3)
	life.tween_callback(root.queue_free)


## Angular rock chunk: an irregular box with a dark outline shell and a lighter top slab.
static func make_chunk(size: Vector3) -> Node3D:
	var n := Node3D.new()
	var shell := MeshInstance3D.new()
	shell.mesh = Shapes3D.box(size * 1.1)
	var om := Shapes3D.unshaded(Color("2f261d"))
	om.cull_mode = BaseMaterial3D.CULL_FRONT
	shell.material_override = om
	n.add_child(shell)
	var body := MeshInstance3D.new()
	body.mesh = Shapes3D.box(size)
	body.material_override = Shapes3D.unshaded(Color("857259").lerp(Color("6e5e4a"), randf()))
	n.add_child(body)
	var top := MeshInstance3D.new()
	top.mesh = Shapes3D.box(Vector3(size.x * 0.86, size.y * 0.16, size.z * 0.86))
	top.position = Vector3(0.0, size.y * 0.47, 0.0)
	top.material_override = Shapes3D.unshaded(Color("a8957c"))
	n.add_child(top)
	if randf() < 0.5:
		var moss := MeshInstance3D.new()
		moss.mesh = Shapes3D.box(Vector3(size.x * 0.5, size.y * 0.1, size.z * 0.6))
		moss.position = Vector3(size.x * 0.12, size.y * 0.56, 0.0)
		moss.material_override = Shapes3D.unshaded(Palette.EARTH.lightened(0.15))
		n.add_child(moss)
	for c: Node in n.get_children():
		(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


## A boulder built from big square / rectangular chunks jammed together (~`size` across).
static func chunk_cluster(size: float) -> Node3D:
	var n := Node3D.new()
	var parts: Array[Vector4] = [  # offset xyz, scale
		Vector4(0.0, 0.0, 0.0, 1.0),
		Vector4(0.42, 0.16, 0.1, 0.72),
		Vector4(-0.38, 0.2, -0.08, 0.66),
		Vector4(0.06, 0.42, 0.22, 0.6),
		Vector4(-0.12, -0.3, 0.3, 0.56),
		Vector4(0.25, -0.22, -0.32, 0.52),
	]
	for pt: Vector4 in parts:
		var s: float = pt.w * size * 0.55
		var c := make_chunk(Vector3(s * randf_range(0.9, 1.35), s * randf_range(0.7, 1.0), s * randf_range(0.85, 1.2)))
		c.position = Vector3(pt.x, pt.y, pt.z) * size * 0.5
		c.rotation = Vector3(randf_range(-0.5, 0.5), randf() * TAU, randf_range(-0.5, 0.5))
		n.add_child(c)
	return n


## Lightning bolt from `from` to `to` that streaks out in 3 jagged segments over `delay`
## seconds (segment i at i/3 of it), lands with a flash, then flickers and fades.
## `on_land` runs when the full bolt connects.
static func streak_bolt(world: Node3D, from: Vector3, to: Vector3, color: Color, delay: float, on_land: Callable) -> void:
	if world == null or not is_instance_valid(world):
		return
	var root := Node3D.new()
	root.add_to_group(TEMP_GROUP)
	world.add_child(root)
	mark(root)
	var points: Array[Vector3] = [from]
	var n: int = 15
	var dir: Vector3 = to - from
	var side: Vector3 = dir.cross(ARC_FACING).normalized()
	for i: int in range(1, n):
		var t: float = float(i) / float(n)
		points.append(from.lerp(to, t) + Vector3(0.0, sin(t * PI) * 1.6, 0.0) + side * randf_range(-0.55, 0.55) + Vector3(0.0, randf_range(-0.25, 0.25), 0.0))
	points.append(to)
	var segs: Array[MeshInstance3D] = []
	var per: int = n / 3
	for s: int in 3:
		var a: int = s * per
		var b: int = n if s == 2 else (s + 1) * per
		var seg := Node3D.new()
		root.add_child(seg)
		for layer: int in 2:
			var mi := MeshInstance3D.new()
			var im := ImmediateMesh.new()
			im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			var w: float = (0.32 if layer == 0 else 0.1) * SCALE * 0.5
			for i: int in range(a, b):
				_ribbon_im(im, points[i], points[i + 1], w, Color.WHITE)
			# Small forks off the segment.
			if layer == 0:
				for f: int in 2:
					var o: Vector3 = points[randi_range(a, b)]
					var q: Vector3 = o + (side * randf_range(-1.0, 1.0) + Vector3(0.0, -0.6, 0.0)).normalized() * randf_range(0.6, 1.2)
					_ribbon_im(im, o, q, w * 0.4, Color(1.0, 1.0, 1.0, 0.7))
			im.surface_end()
			mi.mesh = im
			var m := additive(color.lightened(0.35) if layer == 0 else Color(1.0, 1.0, 0.95), null, false)
			m.vertex_color_use_as_albedo = true
			mi.material_override = m
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			seg.add_child(mi)
			segs.append(mi)
		var tip := crackle(Color(0.8, 0.9, 1.0), 0.6 * SCALE * 0.5, 3)
		tip.position = points[b]
		seg.add_child(tip)
		seg.visible = false
		var tip_glow := glow(Color(color.lightened(0.4), 0.9), 1.4 * SCALE * 0.5)
		tip_glow.position = points[b]
		seg.add_child(tip_glow)
		var show := root.create_tween()
		show.tween_interval(delay * float(s) / 3.0)
		show.tween_callback(func() -> void: seg.visible = true)
		# Each tip crackle / glow only lives while it is the leading edge.
		show.tween_interval(delay / 3.0)
		show.tween_callback(
			func() -> void:
				if s < 2:
					tip.queue_free()
					tip_glow.queue_free()
		)
	var land := root.create_tween()
	land.tween_interval(delay)
	land.tween_callback(
		func() -> void:
			if on_land.is_valid():
				on_land.call()
	)
	# Flicker after landing, then fade.
	for i: int in 4:
		land.tween_callback(
			func() -> void:
				for mi: MeshInstance3D in segs:
					(mi.material_override as StandardMaterial3D).albedo_color.a = 0.35 if i % 2 == 0 else 1.0
		)
		land.tween_interval(0.06)
	land.tween_callback(
		func() -> void:
			var fade := root.create_tween().set_parallel(true)
			for mi: MeshInstance3D in segs:
				fade.tween_property(mi.material_override, "albedo_color:a", 0.0, 0.18)
			fade.chain().tween_callback(root.queue_free)
	)


# --- Shared spell shapes and the fire / water / shield effects ----------------------------------

const MAGMA_SHADER_CODE: String = """
shader_type spatial;
render_mode unshaded;
varying vec3 lp;
void vertex() {
	lp = normalize(VERTEX);
}
void fragment() {
	float t = TIME;
	float n = sin(lp.x * 7.0 + t * 1.5) * sin(lp.y * 6.0 - t * 1.2) + 0.8 * sin(lp.z * 6.5 + t * 2.0) + 0.5 * sin((lp.x + lp.y) * 5.0 - t);
	float crack = 1.0 - smoothstep(0.0, 0.28, abs(n));
	vec3 col = mix(vec3(1.0, 0.88, 0.32), vec3(0.95, 0.4, 0.03), crack);
	ALBEDO = col;
}
"""
const GAS_SHADER_CODE: String = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.55, 0.1, 1.0);
uniform float strength = 1.0;
void fragment() {
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
	float flick = 0.7 + 0.3 * sin(TIME * 16.0 + VERTEX.z * 30.0 + VERTEX.x * 20.0);
	ALBEDO = tint.rgb * strength;
	ALPHA = clamp(rim * flick, 0.0, 1.0);
}
"""

static var _magma_shader: Shader
static var _gas_shader: Shader


## Glowing yellow lava body with darker orange cracks crawling over a sphere (the fireball core).
static func magma_material() -> ShaderMaterial:
	if _magma_shader == null:
		_magma_shader = Shader.new()
		_magma_shader.code = MAGMA_SHADER_CODE
	var m := ShaderMaterial.new()
	m.shader = _magma_shader
	return m


## Flickering, additive rim-lit translucent shell (the flame wrapped around the fireball).
static func gas_material(tint: Color, strength: float = 1.0) -> ShaderMaterial:
	if _gas_shader == null:
		_gas_shader = Shader.new()
		_gas_shader.code = GAS_SHADER_CODE
	var m := ShaderMaterial.new()
	m.shader = _gas_shader
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("strength", strength)
	return m


## A cone whose tip points backwards (+Z, a node looks along -Z): flame tongue or speed streak.
static func cone_tail(radius: float, length: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Shapes3D.cylinder(0.0, radius, length, 10)
	mi.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	mi.position = Vector3(0.0, 0.0, length * 0.5)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## A dark, wet patch on the ground that dries (fades) after `life` s. `at` is on the ground.
static func wet_spot(world: Node3D, at: Vector3, size: float, life: float = 2.4) -> void:
	if world == null or not is_instance_valid(world):
		return
	var mi := MeshInstance3D.new()
	mi.add_to_group(TEMP_GROUP)
	var q := QuadMesh.new()
	q.size = Vector2(size, size * randf_range(0.7, 1.0))
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = Shapes3D.soft_dot_texture()
	m.albedo_color = Color(0.06, 0.2, 0.48, 0.6)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	mi.global_position = at
	mi.basis = Basis(Vector3.UP, randf() * TAU) * Basis(Vector3.RIGHT, -PI * 0.5)
	mark(mi)
	var t := mi.create_tween()
	mi.scale = Vector3.ONE * 0.3
	t.tween_property(mi, "scale", Vector3.ONE, 0.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(m, "albedo_color:a", 0.0, life).set_delay(life * 0.25)
	t.tween_callback(mi.queue_free)


## Water cast: a splash ring and a spray cone leaving the staff toward the rival.
static func water_splash(world: Node3D, at: Vector3, toward: Vector3) -> void:
	if world == null or not is_instance_valid(world):
		return
	var root := Node3D.new()
	root.add_to_group(TEMP_GROUP)
	world.add_child(root)
	root.global_position = at
	var k: float = SCALE
	var spray := _shot(
		Shapes3D.particle_quad(0.12 * k),
		36,
		0.55,
		Vector2(3.0, 7.0) * k * 0.5,
		Vector3(0.0, -9.0, 0.0),
		[Color(0.95, 1.0, 1.0, 1.0), Color(0.45, 0.75, 1.0, 0.9), Color(0.3, 0.55, 0.95, 0.0)],
		32.0
	)
	spray.direction = (toward + Vector3(0.0, 0.35, 0.0)).normalized()
	root.add_child(spray)
	var ring := MeshInstance3D.new()
	var rq := QuadMesh.new()
	rq.size = Vector2(1.0, 1.0)
	ring.mesh = rq
	var rm := additive(Color(0.6, 0.85, 1.0, 0.9), ring_texture())
	ring.material_override = rm
	root.add_child(ring)
	var t := root.create_tween().set_parallel(true)
	t.tween_property(ring, "scale", Vector3.ONE * 1.8 * k, 0.3).from(Vector3.ONE * 0.2 * k).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(rm, "albedo_color:a", 0.0, 0.3)
	mark(root)
	var life := root.create_tween()
	life.tween_interval(1.0)
	life.tween_callback(root.queue_free)


## Aegis shattered: crack lines flash across the dome, then glass shards fly out and fall.
static func shield_shatter(world: Node3D, at: Vector3, color: Color, radius: float) -> void:
	if world == null or not is_instance_valid(world):
		return
	var root := Node3D.new()
	root.add_to_group(TEMP_GROUP)
	world.add_child(root)
	root.global_position = at
	var cracks := crackle(Color(0.85, 1.0, 1.0), radius * 1.7, 9)
	root.add_child(cracks)
	cracks.create_tween().tween_property(cracks.material_override, "albedo_color:a", 0.0, 0.25).set_delay(0.12)
	var flash := glow(Color(0.8, 1.0, 1.0, 0.8), radius * 3.2)
	root.add_child(flash)
	var ft := root.create_tween().set_parallel(true)
	ft.tween_property(flash, "scale", Vector3.ONE * 1.4, 0.25).from(Vector3.ONE * 0.5)
	ft.tween_property(flash.material_override, "albedo_color:a", 0.0, 0.3)
	for i: int in 18:
		var dir := Vector3(randf_range(-1.0, 1.0), randf_range(-0.3, 1.0), randf_range(-1.0, 1.0)).normalized()
		var shard := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(radius * randf_range(0.2, 0.34), radius * randf_range(0.26, 0.42), radius * 0.02)
		shard.mesh = prism
		var sm := additive(Color(color.lightened(0.55), 0.85), null, false)
		sm.no_depth_test = false
		shard.material_override = sm
		shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(shard)
		shard.position = dir * radius * 0.85
		shard.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		var out: Vector3 = dir * radius * randf_range(0.7, 1.5)
		# Out (fast, easing out), then down (gravity); spin and fade run beside it.
		var pt := shard.create_tween()
		pt.tween_property(shard, "position", shard.position + out, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		pt.tween_property(shard, "position:y", shard.position.y + out.y - radius * 1.1, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		var rt := shard.create_tween().set_parallel(true)
		rt.tween_property(shard, "rotation", shard.rotation + Vector3(randf_range(-6.0, 6.0), randf_range(-6.0, 6.0), randf_range(-6.0, 6.0)), 0.8)
		rt.tween_property(sm, "albedo_color:a", 0.0, 0.35).set_delay(0.45)
	mark(root)
	var life := root.create_tween()
	life.tween_interval(1.1)
	life.tween_callback(root.queue_free)
