class_name Wizard
extends Node3D
## Stationary 3D chibi wizard (procedural low-poly placeholder).
##
## Static combat: the wizard NEVER changes position. All life comes from
## squash-and-stretch, wobble and flop on the Body node. Body's origin sits at
## the feet, so the feet stay planted. The face points along +Z; the arena turns
## the player's wizard 180 degrees so the camera sees its back.
##
## Visual feedback only. DuelController decides what happens and calls these.

@export var robe_color: Color = Color("3a74d6")
@export var idle_period: float = 1.8

const IDLE_SQUASH: Vector3 = Vector3(1.035, 0.965, 1.035)
# Effect anchors in wizard-local units, fitted to the PS1 wizard model (hat top y 3.0, staff top
# (0.62, 2.05, 0.05), body radius 1.0; see use_ps1_body). Status tags sit above the hat (§8.3).
const GLYPH_REST_Y: float = 3.5
const ORB_POS: Vector3 = Vector3(0.62, 2.05, 0.05)
const CHARGE_POS: Vector3 = Vector3(0.62, 2.45, 0.05)
const CHEST_Y: float = 1.2
const STATUS_Y: float = 3.3
const BARRIER_RADIUS: float = 1.45
const BARRIER_Y: float = 1.4

@onready var _body: Node3D = $Body
@onready var _glyph: Label3D = $Glyph

var side: int = 0
var _orb_material: StandardMaterial3D
var _orb_glow_material: StandardMaterial3D
var _orb_glow: MeshInstance3D
var _body_material: ShaderMaterial
var _charge: MeshInstance3D
var _charge_material: StandardMaterial3D
var _barrier: MeshInstance3D
var _barrier_material: StandardMaterial3D
var _status_label: Label3D
var _smoke: CPUParticles3D
var _hurtbox: Area3D
var _idle_tween: Tween
var _cast_tween: Tween
var _orb_tween: Tween
var _glyph_tween: Tween
var _charge_tween: Tween
var _windup_label: Label3D
var _windup_fx: CPUParticles3D
var _rising: Array[Node3D] = []
var _flash_tween: Tween
var _wobble_tween: Tween
var _barrier_tween: Tween
var _barrier_ping_tween: Tween
## Shield rings: three tilted bands, studded with rune plates, that circle the dome.
var _shield_root: Node3D
var _shield_spinners: Array[Node3D] = []
var _shield_mats: Array[StandardMaterial3D] = []
var _shield_tween: Tween
var _shield_boost: float = 1.0
## Barrier color without any ping flash (set by show_barrier).
var _barrier_base_color: Color = Color(Palette.AEGIS, 0.32)
var _down: bool = false
# PS1 look: the exported wizard meshes mounted under Body (use_ps1_body) and their own
# material copies, which mirror the toon body's gray / sweep / flash parameters.
var _ps1_main: Node3D
var _ps1_ghost: Node3D
var _ps1_materials: Array[ShaderMaterial] = []


func _ready() -> void:
	_build_body()
	_build_effects()
	_glyph.visible = false
	_start_idle()
	set_process(false)


## LAN lobby: the rival shows fully greyscale while no one has joined.
func set_greyscale(on: bool) -> void:
	_set_body_param("gray_amount", 1.0 if on else 0.0)
	_set_body_param("color_height", -1000.0)
	_show_ghost(on)


## The rival joined: colour sweeps up from the feet to the hat tip (soft band).
func sweep_to_color(duration: float = 2.0) -> void:
	var base_y: float = global_position.y - 0.3
	var top_y: float = global_position.y + (3.2 if _ps1_main else 2.2) * scale.y + 0.3
	var t := create_tween()
	_show_ghost(false)
	t.tween_method(func(h: float) -> void: _set_body_param("color_height", h), base_y, top_y, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_callback(func() -> void: _set_body_param("gray_amount", 0.0))


## Current colour-sweep height (world y; tests and the lobby read it).
func color_height() -> float:
	return float(_body_material.get_shader_parameter("color_height"))


func gray_amount() -> float:
	return float(_body_material.get_shader_parameter("gray_amount"))


## Assigns the combat side; the hurtbox reports it to projectiles.
func set_side(p_side: int) -> void:
	side = p_side
	_hurtbox.set_meta("hurtbox_side", side)


## World position of the staff orb (projectile launch point).
func orb_position() -> Vector3:
	return global_transform * ORB_POS


## World position projectiles aim at.
func chest_position() -> Vector3:
	return global_position + Vector3(0.0, CHEST_Y * scale.y, 0.0)


## Fizzle or plain rune pose. rune = &"unknown" plays a small gray fizzle.
func cast_pose(rune: StringName) -> void:
	_cast_anim(rune != RuneTemplates.UNKNOWN, Palette.rune_color(rune), RuneTemplates.glyph(rune))


## Release pose for a spell (shows its glyph, e.g. "^").
func cast_spell(spell: SpellData) -> void:
	_cast_anim(true, spell.color, spell.glyph_text())


# --- Channel telegraph ------------------------------------------------------------


## Grows a charge orb in the spell's color above the staff for `duration` seconds.
func start_channel(spell: SpellData, duration: float) -> void:
	_charge_material.albedo_color = Color(spell.color.lightened(0.2), 0.85)
	_charge.scale = Vector3.ONE * 0.2
	_charge.visible = true
	if _charge_tween:
		_charge_tween.kill()
	_charge_tween = create_tween()
	# Lightning's telegraph is the most visible: a bigger, brighter charge at the staff.
	var peak: float = 1.9 if spell.kind == SpellData.Kind.INSTANT else 1.0
	_charge_tween.tween_property(_charge, "scale", Vector3.ONE * peak, maxf(duration, 0.05)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_show_windup(spell, duration)


## Skill indicator: the spell's glyph in its colour above the head (grows
## over the wind-up) and element particles swirling at the staff.
func _show_windup(spell: SpellData, duration: float) -> void:
	if _windup_label == null:
		_windup_label = Label3D.new()
		_windup_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_windup_label.no_depth_test = true
		_windup_label.font_size = 96
		_windup_label.outline_size = 26
		_windup_label.pixel_size = 0.008
		_windup_label.outline_modulate = Color(0.12, 0.09, 0.08, 0.95)
		_windup_label.position = Vector3(0.95, 1.05, 0.1)  # beside the staff: clear of the rival plate above the head
		_body.add_child(_windup_label)
		SpellFx.mark(_windup_label)
		_windup_fx = CPUParticles3D.new()
		_windup_fx.mesh = Shapes3D.particle_quad(0.2)
		_windup_fx.amount = 36  # spell effects are locked to full quality
		_windup_fx.lifetime = 0.45
		_windup_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_windup_fx.emission_sphere_radius = 0.32
		_windup_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_windup_fx.emitting = false
		_body.add_child(_windup_fx)
		SpellFx.mark(_windup_fx)
		_windup_fx.position = CHARGE_POS
	_windup_label.text = spell.glyph_text()
	_windup_label.modulate = spell.color.lightened(0.25)
	_windup_label.visible = true
	_windup_label.scale = Vector3.ONE * 0.5
	var g := create_tween()
	g.tween_property(_windup_label, "scale", Vector3.ONE * 1.15, maxf(duration, 0.05)).set_trans(Tween.TRANS_SINE)
	match spell.id:
		&"fire":  # embers rising
			_windup_fx.gravity = Vector3(0.0, 1.6, 0.0)
			_windup_fx.color = Color("ffb347")
		&"water":  # droplets swirling and dripping
			_windup_fx.gravity = Vector3(0.0, -1.2, 0.0)
			_windup_fx.color = Color("8fd6ff")
		&"earth":  # pebbles gathering
			_windup_fx.gravity = Vector3(0.0, -0.3, 0.0)
			_windup_fx.color = Color("9c8a72")
		&"lightning":  # sparks crackling
			_windup_fx.gravity = Vector3.ZERO
			_windup_fx.color = Color("fff07a")
		_:
			_windup_fx.gravity = Vector3(0.0, 0.4, 0.0)
			_windup_fx.color = spell.color.lightened(0.3)
	_windup_fx.initial_velocity_min = 0.2
	_windup_fx.initial_velocity_max = 0.9 if spell.id == &"lightning" else 0.4
	_windup_fx.emitting = true
	if spell.id == &"earth":
		_raise_rocks(duration)


## Earth wind-up: three separate rocks of different sizes burst out of the
## ground around the wizard, hover apart, then pull together at the staff into
## one clump, which is what gets thrown (Projectile earth look).
func _raise_rocks(duration: float) -> void:
	_clear_rocks()
	var specs: Array[Vector4] = [Vector4(1.0, 0.45, 0.0, 0.34), Vector4(-0.85, 0.6, 0.1, 0.24), Vector4(0.15, 1.05, 0.2, 0.17)]
	# Where each one ends up in the combined clump (same as the projectile).
	var clump: Array[Vector3] = [Vector3.ZERO, Vector3(0.24, 0.16, 0.1), Vector3(-0.2, 0.2, 0.14)]
	var target: Vector3 = CHARGE_POS
	for i: int in specs.size():
		var sp: Vector4 = specs[i]
		# Big angular chunks (SpellFx), same look as the thrown boulder.
		var rock: Node3D = SpellFx.make_chunk(Vector3(1.3, 1.0, 1.15) * sp.w * 1.7)
		add_child(rock)
		SpellFx.mark(rock)
		_rising.append(rock)
		rock.position = Vector3(sp.x, -sp.w, sp.y)
		rock.rotation = Vector3(randf() * TAU, randf() * TAU, 0.0)
		var t := rock.create_tween()  # dies with the rock if _clear_rocks() frees it early
		var d: float = maxf(duration, 0.2)
		# 1) burst out of the ground, one after another,
		t.tween_interval(sp.z * d)
		t.tween_property(rock, "position", Vector3(sp.x, sp.w + 0.25, sp.y), d * 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		# 2) hover apart, rising a little,
		t.tween_property(rock, "position", Vector3(sp.x * 0.9, 1.0 + sp.w, sp.y * 0.8), d * (0.4 - sp.z)).set_trans(Tween.TRANS_SINE)
		# 3) snap together into one clump at the staff.
		t.tween_property(rock, "position", target + clump[i], d * 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	_puff(Color("b39a78"), 12)


func _clear_rocks() -> void:
	for r: Node3D in _rising:
		if is_instance_valid(r):
			r.queue_free()
	_rising.clear()


func _hide_windup() -> void:
	_clear_rocks()
	if _windup_label:
		_windup_label.visible = false
	if _windup_fx:
		_windup_fx.emitting = false


func end_channel() -> void:
	if _charge_tween:
		_charge_tween.kill()
	_charge.visible = false
	_hide_windup()


## Interrupted channel: the charge pops into a small gray puff.
func cancel_channel() -> void:
	end_channel()
	_puff(Color(0.6, 0.6, 0.62), 10)


# --- Barrier, statuses, hits -------------------------------------------------------


func show_barrier(spell: SpellData) -> void:
	if _barrier_ping_tween:
		_barrier_ping_tween.kill()
	_raise_shield_rings(spell.color.lightened(0.5))
	_barrier_base_color = Color(spell.color.lightened(0.25), 0.32)
	_barrier_material.albedo_color = _barrier_base_color
	_barrier.visible = true
	_barrier.scale = Vector3.ONE * 0.6
	if _barrier_tween:
		_barrier_tween.kill()
	_barrier_tween = create_tween()
	_barrier_tween.tween_property(_barrier, "scale", Vector3.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func hide_barrier(shattered: bool = false) -> void:
	if not _barrier.visible:
		return
	if _barrier_ping_tween:
		_barrier_ping_tween.kill()
	_barrier_material.albedo_color = _barrier_base_color
	if _barrier_tween:
		_barrier_tween.kill()
	if _shield_tween:
		_shield_tween.kill()
	if shattered:
		# Glass breaking: the dome and rings vanish at once; cracks flash and shards fly out.
		_barrier.hide()
		_shield_root.visible = false
		set_process(false)
		if get_parent() is Node3D:
			SpellFx.shield_shatter(
				get_parent() as Node3D, global_position + Vector3(0.0, BARRIER_Y * scale.y, 0.0), _barrier_base_color, BARRIER_RADIUS * scale.y
			)
		return
	# Turning off: the dome and rings flicker, then shrink away.
	var a: float = _barrier_base_color.a
	_barrier_tween = create_tween()
	for i: int in 3:
		_barrier_tween.tween_property(_barrier_material, "albedo_color:a", a * 0.2, 0.06)
		_barrier_tween.tween_property(_barrier_material, "albedo_color:a", a, 0.06)
	_barrier_tween.set_parallel(false)
	_barrier_tween.tween_property(_barrier, "scale", Vector3.ONE * 0.7, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_barrier_tween.parallel().tween_property(_barrier_material, "albedo_color:a", 0.0, 0.16)
	_barrier_tween.tween_callback(_barrier.hide)
	_shield_tween = create_tween()
	for m: StandardMaterial3D in _shield_mats:
		var base: float = m.albedo_color.a
		_shield_tween.parallel().tween_property(m, "albedo_color:a", base * 0.2, 0.08)
	_shield_tween.chain().tween_interval(0.12)
	_shield_tween.chain().tween_property(_shield_root, "scale", Vector3.ONE * 0.5, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for m: StandardMaterial3D in _shield_mats:
		_shield_tween.parallel().tween_property(m, "albedo_color:a", 0.0, 0.2)
	_shield_tween.chain().tween_callback(
		func() -> void:
			_shield_root.visible = false
			set_process(false)
	)


## Builds the three orbiting shield bands (hidden until the shield is raised).
func _build_shield_rings() -> void:
	_shield_root = Node3D.new()
	_shield_root.position = Vector3(0.0, BARRIER_Y, 0.0)
	_shield_root.visible = false
	add_child(_shield_root)
	var tilts: Array[Vector3] = [Vector3(0.0, 0.0, 0.0), Vector3(PI * 0.33, 0.0, 0.0), Vector3(0.0, 0.0, -PI * 0.33)]
	for i: int in tilts.size():
		var tilt := Node3D.new()
		tilt.rotation = tilts[i]
		_shield_root.add_child(tilt)
		var spinner := Node3D.new()
		tilt.add_child(spinner)
		var mat: StandardMaterial3D = SpellFx.additive(Color(Palette.AEGIS.lightened(0.5), 0.0), null, false)
		_shield_mats.append(mat)
		var band := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = BARRIER_RADIUS - 0.03
		torus.outer_radius = BARRIER_RADIUS + 0.03
		torus.rings = 40
		torus.ring_segments = 6
		band.mesh = torus
		band.material_override = mat
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spinner.add_child(band)
		# Rune plates studded on the band, facing outward.
		for j: int in 3:
			var ang: float = TAU * float(j) / 3.0 + float(i)
			var plate := MeshInstance3D.new()
			plate.mesh = Shapes3D.box(Vector3(0.3, 0.17, 0.04))
			plate.material_override = mat
			plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			plate.position = Vector3(cos(ang), 0.0, sin(ang)) * BARRIER_RADIUS
			plate.rotation.y = PI * 0.5 - ang
			spinner.add_child(plate)
		_shield_spinners.append(spinner)


## Shield raised: the bands swoop in from a wider orbit, spinning fast, then settle into a steady circle.
func _raise_shield_rings(color: Color) -> void:
	if _shield_tween:
		_shield_tween.kill()
	_shield_root.visible = true
	_shield_root.scale = Vector3.ONE * 1.9
	for m: StandardMaterial3D in _shield_mats:
		m.albedo_color = Color(color, 0.0)
	_shield_boost = 5.0
	set_process(true)
	_shield_tween = create_tween().set_parallel(true)
	_shield_tween.tween_property(_shield_root, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for m: StandardMaterial3D in _shield_mats:
		_shield_tween.tween_property(m, "albedo_color:a", 0.7, 0.2)
	_shield_tween.tween_property(self, "_shield_boost", 1.0, 0.7)


func _process(delta: float) -> void:
	for i: int in _shield_spinners.size():
		var dir: float = -1.0 if i == 1 else 1.0
		_shield_spinners[i].rotate_y(delta * dir * (1.3 + 0.5 * float(i)) * _shield_boost)


## Flashes the barrier bright (blocked or parried hit).
func barrier_ping(perfect: bool) -> void:
	if not _barrier.visible:
		return
	if _barrier_ping_tween:
		_barrier_ping_tween.kill()
	var base: Color = _barrier_base_color
	_barrier_ping_tween = create_tween()
	_barrier_ping_tween.tween_property(_barrier_material, "albedo_color", Color(1.0, 1.0, 0.85, 0.75) if perfect else Color(base, 0.6), 0.05)
	_barrier_ping_tween.tween_property(_barrier_material, "albedo_color", base, 0.25)


## statuses: WizardState.statuses (id -> seconds left).
func set_statuses(statuses: Dictionary) -> void:
	var tags: PackedStringArray = PackedStringArray()
	var color: Color = Color.WHITE
	var order: Array[StringName] = [WizardState.STAGGERED, WizardState.BURNED, WizardState.SOAKED, WizardState.SHIELDED]
	for id: StringName in order:
		if statuses.has(id):
			if tags.is_empty():
				color = Palette.status_color(id)
			tags.append(Palette.status_tag(id))
	_status_label.text = "  ".join(tags)
	_status_label.modulate = color
	_status_label.visible = not tags.is_empty()


func hit_flash(color: Color = Color.WHITE) -> void:
	if _flash_tween:
		_flash_tween.kill()
	_set_body_param("flash_color", color)
	_set_body_param("flash_amount", 0.85)
	_flash_tween = create_tween()
	_flash_tween.tween_method(_set_flash, 0.85, 0.0, 0.25)
	_flash_tween.tween_callback(_set_flash.bind(0.0))


## Cast-locked wobble in place (stagger, backfire).
func stagger(duration: float) -> void:
	if _down:
		return
	if _wobble_tween:
		_wobble_tween.kill()
	_wobble_tween = create_tween()
	var swings: int = maxi(2, int(duration / 0.12))
	for i: int in swings:
		var amp: float = 0.22 * (1.0 - float(i) / float(swings))
		_wobble_tween.tween_property(_body, "rotation:z", amp if i % 2 == 0 else -amp, 0.06)
	_wobble_tween.tween_property(_body, "rotation:z", 0.0, 0.06)


## Backfire: cartoon smoke puff + stagger.
func backfire(duration: float) -> void:
	_puff(Color(0.42, 0.4, 0.44), 30)
	hit_flash(Color(0.35, 0.33, 0.38))
	stagger(duration)
	_pop_glyph("!", Palette.FIZZLE)


## Knocked out: flops over backwards in place.
func knock_out() -> void:
	_down = true
	_kill_body_tweens()
	end_channel()
	hide_barrier()
	var t := create_tween()
	t.tween_property(_body, "scale", Vector3(1.15, 0.8, 1.15), 0.1)
	t.tween_property(_body, "rotation:x", -1.35, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_puff(Color(0.85, 0.82, 0.75), 16)


func celebrate() -> void:
	if _down:
		return
	_kill_body_tweens()  # a cast or stagger in progress must not fight the hop
	var t := create_tween().set_loops(4)
	_idle_tween = t
	t.tween_property(_body, "scale", Vector3(0.9, 1.18, 0.9), 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(_body, "scale", Vector3(1.12, 0.88, 1.12), 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(_body, "scale", Vector3.ONE, 0.12)
	t.finished.connect(_start_idle)  # settle back into the idle breathing, no snap


## Stops every body-pose tween (idle, cast, stagger wobble) so the next pose starts from
## where the body is now instead of fighting an older tween.
func _kill_body_tweens() -> void:
	for t: Tween in [_idle_tween, _cast_tween, _wobble_tween]:
		if t:
			t.kill()


func _set_flash(v: float) -> void:
	_set_body_param("flash_amount", v)


# --- HD spell layer ------------------------------------------------------------------


## Puts this wizard's spell effects (charge orb, barrier, glyph, status tag, smoke, staff
## glow) on SpellFx.FX_LAYER, so they draw in the arena's full-resolution spell view.
func mark_fx() -> void:
	for n: Node in [_charge, _barrier, _shield_root, _status_label, _glyph, _smoke, _orb_glow, _windup_label, _windup_fx]:
		if n:
			SpellFx.mark(n)


# --- PS1 body ---------------------------------------------------------------------


## Mounts the exported PS1 wizard (and, for the rival, the grey lobby ghost) under Body in
## Body. A holder undoes this node's rotation and scale, so the
## meshes keep their exact world size and facing; Body's squash / tilt / KO still move them.
## Call after the arena has set this wizard's position, rotation and scale.
func use_ps1_body(main: Node3D, ghost: Node3D = null) -> void:
	var holder := Node3D.new()
	holder.name = "PS1Body"
	holder.transform = Transform3D(global_transform.basis.inverse(), Vector3.ZERO)
	_body.add_child(holder)
	for n: Node3D in [main, ghost]:
		if n == null:
			continue
		var b: Basis = n.global_transform.basis if n.is_inside_tree() else n.transform.basis
		var y: float = n.position.y
		if n.get_parent():
			n.get_parent().remove_child(n)
		holder.add_child(n)
		n.transform = Transform3D(b, Vector3(0.0, y, 0.0))
		for mi: Node in n.find_children("*", "MeshInstance3D", true, false):
			var m := (mi as MeshInstance3D).material_override as ShaderMaterial
			if m:
				m = m.duplicate() as ShaderMaterial  # own copy: the flash / sweep must not tint the map
				(mi as MeshInstance3D).material_override = m
				_ps1_materials.append(m)
	_ps1_main = main
	_ps1_ghost = ghost
	_show_ghost(false)


## Re-applies which PS1 mesh shows (after ps1_map_anim.set_screen touched them): the grey ghost
## while fully greyscale (LAN lobby, no rival yet), else the coloured wizard.
func sync_ps1_body() -> void:
	var g: Variant = _body_material.get_shader_parameter("gray_amount")
	var h: Variant = _body_material.get_shader_parameter("color_height")
	_show_ghost(g != null and float(g) > 0.5 and h != null and float(h) < -999.0)


func _show_ghost(on: bool) -> void:
	if _ps1_main == null:
		return
	_ps1_main.visible = not (on and _ps1_ghost != null)
	if _ps1_ghost:
		_ps1_ghost.visible = on


func _set_body_param(param: StringName, value: Variant) -> void:
	_body_material.set_shader_parameter(param, value)
	for m: ShaderMaterial in _ps1_materials:
		m.set_shader_parameter(param, value)


# --- Animation helpers -----------------------------------------------------------


func _cast_anim(matched: bool, color: Color, text: String) -> void:
	if _down:
		return
	if _idle_tween:
		_idle_tween.kill()
	if _cast_tween:
		_cast_tween.kill()
	_cast_tween = create_tween()
	var squash: Vector3 = Vector3(1.14, 0.86, 1.14) if matched else Vector3(1.06, 0.94, 1.06)
	var stretch: Vector3 = Vector3(0.9, 1.12, 0.9) if matched else Vector3(0.97, 1.03, 0.97)
	_cast_tween.tween_property(_body, "scale", squash, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_cast_tween.tween_property(_body, "scale", stretch, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_cast_tween.tween_property(_body, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_cast_tween.tween_callback(_start_idle)

	_orb_material.albedo_color = color.lightened(0.15)
	_orb_glow_material.albedo_color = Color(color, 0.35)
	if _orb_tween:
		_orb_tween.kill()
	_orb_glow.scale = Vector3.ONE * 1.8
	_orb_tween = create_tween()
	_orb_tween.tween_property(_orb_glow, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	_pop_glyph(text, color)


func _start_idle() -> void:
	if _down:
		return
	if _idle_tween:
		_idle_tween.kill()
	# No snap: the loop's first tween starts from the current pose, and any leftover tilt eases out.
	if not is_equal_approx(_body.rotation.z, 0.0) and (_wobble_tween == null or not _wobble_tween.is_running()):
		create_tween().tween_property(_body, "rotation:z", 0.0, 0.12)
	_idle_tween = create_tween().set_loops()
	var half: float = idle_period * 0.5
	_idle_tween.tween_property(_body, "scale", IDLE_SQUASH, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_idle_tween.tween_property(_body, "scale", Vector3.ONE, half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _pop_glyph(text: String, color: Color) -> void:
	if _glyph_tween:
		_glyph_tween.kill()
	_glyph.text = text
	_glyph.modulate = color
	_glyph.outline_modulate = Color.WHITE
	_glyph.position.y = GLYPH_REST_Y
	_glyph.scale = Vector3.ONE * 0.4
	_glyph.visible = true
	_glyph_tween = create_tween()
	_glyph_tween.tween_property(_glyph, "scale", Vector3.ONE * 1.15, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_glyph_tween.tween_property(_glyph, "scale", Vector3.ONE, 0.08)
	_glyph_tween.tween_interval(0.35)
	_glyph_tween.set_parallel(true)
	_glyph_tween.tween_property(_glyph, "position:y", GLYPH_REST_Y + 0.35, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_glyph_tween.tween_property(_glyph, "modulate:a", 0.0, 0.4)
	_glyph_tween.tween_property(_glyph, "outline_modulate:a", 0.0, 0.4)
	_glyph_tween.set_parallel(false)
	_glyph_tween.tween_callback(_glyph.hide)


func _puff(color: Color, amount: int) -> void:
	_smoke.color = color
	_smoke.amount = amount
	_smoke.restart()


# --- Body state + staff orb ---------------------------------------------------------


## The body is the exported PS1 model (use_ps1_body). The old procedural chibi is gone;
## _body_material is kept without a mesh: it holds the gray / colour-sweep / flash state that
## the PS1 materials mirror (color_height(), gray_amount(), sync_ps1_body() read it).
func _build_body() -> void:
	_body_material = Shapes3D.toon_material().duplicate() as ShaderMaterial

	# Glowing orb (unshaded, own materials so it can take the rune color).
	_orb_glow_material = Shapes3D.unshaded(Color(Palette.UI_CREAM, 0.35))
	_orb_glow = MeshInstance3D.new()
	_orb_glow.mesh = Shapes3D.sphere(0.17, 12, 6)
	_orb_glow.material_override = _orb_glow_material
	_orb_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orb_glow.position = ORB_POS
	_body.add_child(_orb_glow)
	_orb_material = Shapes3D.unshaded(Palette.UI_CREAM)
	var orb := MeshInstance3D.new()
	orb.mesh = Shapes3D.sphere(0.1, 12, 6)
	orb.material_override = _orb_material
	orb.position = ORB_POS
	_body.add_child(orb)


func _build_effects() -> void:
	# Channel telegraph: charge orb above the staff.
	_charge_material = Shapes3D.unshaded(Color(1.0, 1.0, 1.0, 0.85))
	_charge = MeshInstance3D.new()
	_charge.mesh = Shapes3D.sphere(0.2, 12, 6)
	_charge.material_override = _charge_material
	_charge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_charge.position = CHARGE_POS
	_charge.visible = false
	_body.add_child(_charge)

	# Barrier bubble.
	_barrier_material = Shapes3D.unshaded(Color(Palette.AEGIS, 0.32))
	_barrier_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_barrier = MeshInstance3D.new()
	_barrier.mesh = Shapes3D.sphere(BARRIER_RADIUS, 18, 10)
	_barrier.material_override = _barrier_material
	_barrier.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_barrier.position = Vector3(0.0, BARRIER_Y, 0.0)
	_barrier.visible = false
	add_child(_barrier)
	_build_shield_rings()

	# Billboard status tags (Soaked, Burned, Staggered...).
	_status_label = Label3D.new()
	_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_label.no_depth_test = true
	_status_label.pixel_size = 0.006
	_status_label.font_size = 48
	_status_label.outline_size = 14
	_status_label.outline_modulate = Color(0.15, 0.12, 0.1, 0.9)
	_status_label.position = Vector3(0.0, STATUS_Y, 0.0)
	_status_label.visible = false
	add_child(_status_label)

	# Puff particles (backfire smoke, interrupted channel, KO dust).
	_smoke = CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.35, 0.35)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = Shapes3D.soft_dot_texture()
	quad.material = mat
	_smoke.mesh = quad
	_smoke.one_shot = true
	_smoke.emitting = false
	_smoke.explosiveness = 0.85
	_smoke.lifetime = 0.8
	_smoke.position = Vector3(0.0, 1.2, 0.0)
	_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_smoke.emission_sphere_radius = 0.3
	_smoke.direction = Vector3.UP
	_smoke.spread = 70.0
	_smoke.gravity = Vector3(0.0, 0.6, 0.0)
	_smoke.initial_velocity_min = 0.4
	_smoke.initial_velocity_max = 1.2
	_smoke.scale_amount_min = 0.7
	_smoke.scale_amount_max = 1.6
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 1.0, 1.0, 0.9))
	ramp.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_smoke.color_ramp = ramp
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_smoke)

	# Hurtbox (layer 2) that projectiles detect.
	_hurtbox = Area3D.new()
	_hurtbox.collision_layer = Projectile.LAYER_HURTBOX
	_hurtbox.collision_mask = 0
	_hurtbox.monitoring = false
	_hurtbox.monitorable = true
	_hurtbox.set_meta("hurtbox_side", side)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.6
	shape.shape = capsule
	shape.position = Vector3(0.0, 0.8, 0.0)
	_hurtbox.add_child(shape)
	add_child(_hurtbox)
