class_name Arena
extends SubViewportContainer
## Static 3D daylight diorama (procedural low-poly placeholders). On the duel
## screen it fills the whole screen behind the HUD and the transparent pad, with
## its framing centered in the top band (set_focus_band).
##
## Layout: ArenaFrame (this container, stretch on) > Viewport (SubViewport) > World.
## A fixed Camera3D looks down at about 50 degrees. KEEP_WIDTH holds the
## horizontal framing, so taller phones show more depth instead of cropping the
## sides. Wizards stand on fixed dueling spots and never move.

const OPPONENT_SPOT: Vector3 = Vector3(0.0, 0.0, -2.9)
const PLAYER_SPOT: Vector3 = Vector3(0.0, 0.0, 2.5)
const CAMERA_FOV: float = 32.0
const WIZARD_SCALE: float = 1.3  # legacy chibi scale (HUD framing math); PS1 wizards use PS1_SCALE
## PS1 look (docs/polling_rate_ps1/INTEGRATION.md §4-5): duel spots and wizard scales of the
## exported maps. The camera is ps1_camera.gd (0, 24, 18.5) -> (0, 0, -0.4), 56 deg portrait.
const PS1_OPPONENT_SPOT: Vector3 = Vector3(0.0, 0.0, -11.6)
const PS1_PLAYER_SPOT: Vector3 = Vector3(0.0, 0.0, 7.0)
const PS1_SCALE := {"wizard_rival": 1.2, "wizard_player": 1.5}
const PROJECTILE_SCENE: PackedScene = preload("res://scenes/arena/projectile.tscn")
## Lane length the spells' speeds were tuned for (the default spots).
const BASE_LANE: float = PLAYER_SPOT.z - OPPONENT_SPOT.z
## Legacy place_wizards() limits (DuelHud framing math still reads them).
const OPPONENT_Z_MIN: float = -10.0
const PLAYER_Z_MAX: float = 7.5
const ARC_SEGMENTS: int = 9
const ARC_JITTER: float = 0.22

@onready var _world: Node3D = $Viewport/World
@onready var _camera: Camera3D = $Viewport/World/Camera
@onready var _sun: DirectionalLight3D = $Viewport/World/Sun
@onready var _environment: WorldEnvironment = $Viewport/World/Environment
@onready var _opponent: Wizard = $Viewport/World/OpponentWizard
@onready var _player: Wizard = $Viewport/World/PlayerWizard

## Projectile speed multiplier so flight times stay the same on a longer lane.
var _lane_scale: float = 1.0
## PS1 map instance (res://ps1/maps/<id>.scn) and its id.
var _map: Node3D
var map_id: String = ""
## HD spell layer: full-resolution view of SpellFx.FX_LAYER drawn above the low-res world.
var _fx_vp: SubViewport
var _fx_cam: Camera3D
var _fx_present: TextureRect
var _screen := "battle"


func _ready() -> void:
	# PS1 view: this container IS the low-res window. It is sized to the retro resolution and
	# scaled up with nearest filtering (get_global_rect includes the scale, so WorldAnchor still
	# maps world points to screen). The old procedural diorama builders below are kept but unused.
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	stretch = true
	stretch_shrink = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var vp: SubViewport = $Viewport
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	_player.rotation.y = PI  # face the opponent; the camera sees the player's back
	_setup_camera()
	_load_map(PS1Settings.current_arena())
	_setup_lighting()
	place_wizards(PS1_PLAYER_SPOT.z, PS1_OPPONENT_SPOT.z)
	_player.set_side(GameState.PLAYER)
	_opponent.set_side(GameState.RIVAL)
	_build_fx_pools()
	_build_fx_view()
	SpellFx.ring_texture()  # build the impact textures now, not on the first hit (audit #7)
	SpellFx.star_mesh()
	get_viewport().size_changed.connect(_fit)
	PS1Settings.changed.connect(_fit)
	_fit()


## Loads res://ps1/maps/<id>.scn and mounts its wizard meshes on the game's Wizard nodes.
func _load_map(id: String) -> void:
	map_id = id
	_map = (load("res://ps1/maps/%s.scn" % id) as PackedScene).instantiate() as Node3D
	_world.add_child(_map)
	_sun.visible = false  # baked vertex lighting only: no real-time lights in PS1 scenes
	_opponent.scale = Vector3.ONE * float(PS1_SCALE["wizard_rival"])
	_player.scale = Vector3.ONE * float(PS1_SCALE["wizard_player"])
	_opponent.position = PS1_OPPONENT_SPOT
	_player.position = PS1_PLAYER_SPOT
	_opponent.use_ps1_body(_map.find_child("wizard_rival", true, false) as Node3D, _map.find_child("wizard_ghost", true, false) as Node3D)
	_player.use_ps1_body(_map.find_child("wizard_player", true, false) as Node3D)
	set_screen("battle")


## Spells in high definition, whatever the graphics preset: a transparent SubViewport sharing
## this World3D at the screen's real pixel size, with a camera that copies the PS1 camera and
## sees only SpellFx.FX_LAYER (the PS1 camera skips that layer). Drawn by a TextureRect above
## the world; the HUD stays above both.
func _build_fx_view() -> void:
	_fx_present = TextureRect.new()
	_fx_present.name = "FxPresent"
	_fx_present.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_present.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fx_present.stretch_mode = TextureRect.STRETCH_SCALE
	_fx_present.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_fx_present)
	_fx_vp = SubViewport.new()
	_fx_vp.name = "FxView"
	_fx_vp.transparent_bg = true
	_fx_vp.world_3d = ($Viewport as SubViewport).world_3d
	_fx_vp.msaa_3d = Viewport.MSAA_DISABLED
	_fx_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_fx_present.add_child(_fx_vp)  # not a direct child: the container must not stretch / draw it
	_fx_cam = Camera3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_fx_cam.environment = env
	_fx_vp.add_child(_fx_cam)
	_fx_cam.current = true
	_fx_present.texture = _fx_vp.get_texture()
	for p: CPUParticles3D in _bursts:
		SpellFx.mark(p)
	_player.mark_fx()
	_opponent.mark_fx()


func _process(_delta: float) -> void:
	if _fx_cam:
		_fx_cam.global_transform = _camera.global_transform
		_fx_cam.fov = _camera.fov
		_fx_cam.near = _camera.near
		_fx_cam.far = _camera.far
		_fx_cam.keep_aspect = _camera.keep_aspect


## "lobby" or "battle" (ps1_map_anim: which exported wizards show).
func set_screen(screen: String) -> void:
	_screen = screen
	if _fx_vp:
		_fit()
	if _map:
		_map.call("set_screen", screen)
	_player.visible = screen != "lobby"
	_opponent.sync_ps1_body()


## Low-res sizing (ps1_view.gd _fit): the short side of the screen gets PS1Settings' resolution.
func _fit() -> void:
	var parent := get_parent() as Control
	var s: Vector2 = parent.size if parent else get_viewport().get_visible_rect().size
	if s.x <= 0.0 or s.y <= 0.0:
		return
	# Real screen pixels, capped at 1080 wide (audit #1): the size of the HD spell overlay.
	var px: Vector2 = Vector2(DisplayServer.window_get_size())
	if px.x <= 0.0 or px.y <= 0.0:
		px = s
	var full := Vector2(minf(px.x, 1080.0), minf(px.x, 1080.0) * s.y / s.x)
	var k: float = float(PS1Settings.low_res_short_side()) / minf(s.x, s.y)
	var low: Vector2 = Vector2(roundf(s.x * k), roundf(s.y * k))
	position = Vector2.ZERO
	size = low
	scale = s / low
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	RenderingServer.global_shader_parameter_set("ps1_snap_res", low)
	_camera.fov = 56.0 if s.x < s.y else 40.0
	if _fx_present:
		_fx_present.position = Vector2.ZERO
		_fx_present.size = low
		# Spells, impacts and floating text always draw in the full-resolution overlay (the
		# lobby shows none). The low-res world camera skips that layer then.
		var hd: bool = _screen != "lobby"
		_camera.cull_mask = (_camera.cull_mask | PS1Settings.SPELL_LAYER) & ~(PS1Settings.SPELL_LAYER if hd else 0)
		_fx_cam.cull_mask = PS1Settings.SPELL_LAYER if hd else 0
		_fx_present.visible = hd
		_fx_present.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_fx_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if hd else SubViewport.UPDATE_DISABLED
		_fx_vp.size = Vector2i(roundi(full.x), roundi(full.y))
	RenderingServer.global_shader_parameter_set("ps1_point_scale", low.y / (2.0 * tan(deg_to_rad(_camera.fov) * 0.5)))


func get_player() -> Wizard:
	return _player


func get_opponent() -> Wizard:
	return _opponent


func get_camera() -> Camera3D:
	return _camera


## Side 0 = player / P1 (bottom), side 1 = rival / P2 (top).
func wizard(side: int) -> Wizard:
	if side == GameState.PLAYER:
		return _player
	if side == GameState.RIVAL:
		return _opponent
	return null  # out-of-range side: callers must tolerate null


# --- Spell effects ------------------------------------------------------------------


## Launches a projectile from caster's staff toward the target's chest.
## visual_only: a LAN client mirror with no collisions (see Projectile).
func spawn_projectile(side: int, spell: SpellData, power: float, speed: float, visual_only: bool = false) -> Projectile:
	var p: Projectile = PROJECTILE_SCENE.instantiate()
	p.visual_only = visual_only
	_world.add_child(p)
	p.launch(side, spell, power, speed * _lane_scale, wizard(side).orb_position(), wizard(1 - side).chest_position())
	p.ground_y = wizard(side).global_position.y
	SpellFx.mark(p)
	return p


## On-hit effect (SpellFx.impact): kind = spell id, &"aegis" for a block, &"break" for a shattered shield.
func impact(at: Vector3, color: Color, kind: StringName, power: float = 1.0) -> void:
	SpellFx.impact(_world, at, color, kind, power)


## Seconds a projectile of `speed` needs to cross from side to the other wizard.
func lane_travel_time(side: int, speed: float) -> float:
	return wizard(side).orb_position().distance_to(wizard(1 - side).chest_position()) / maxf(speed * _lane_scale, 0.5)


## Lightning wind-up: a dark thunder cloud gathers over the CASTER's head for
## `duration` s, flickering faster as the strike nears (parry cue). The bolt
## (lightning_arc) drops from it; it then fades.
func lightning_cloud(caster_side: int, duration: float) -> void:
	if wizard(caster_side) == null:
		return
	var target_side: int = caster_side  # the cloud key / position is the caster
	if _clouds[target_side] and is_instance_valid(_clouds[target_side]):
		_clouds[target_side].queue_free()
	var cloud := Node3D.new()
	cloud.add_to_group(SpellFx.TEMP_GROUP)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.32, 0.33, 0.4, 0.92)
	var puffs: Array[Vector4] = [
		Vector4(0.0, 0.0, 0.0, 0.55),
		Vector4(-0.55, -0.08, 0.05, 0.42),
		Vector4(0.55, -0.06, 0.0, 0.45),
		Vector4(-0.25, 0.2, -0.1, 0.4),
		Vector4(0.3, 0.18, 0.05, 0.38),
		Vector4(0.0, -0.12, 0.3, 0.36)
	]
	for pf: Vector4 in puffs:
		var m := MeshInstance3D.new()
		m.mesh = Shapes3D.sphere(pf.w, 10, 6)
		m.position = Vector3(pf.x, pf.y, pf.z)
		m.scale = Vector3(1.0, 0.72, 1.0)
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cloud.add_child(m)
	_world.add_child(cloud)
	SpellFx.mark(cloud)
	_clouds[target_side] = cloud
	cloud.global_position = cloud_position(target_side)
	cloud.scale = Vector3.ONE * 0.15
	# Tweens live on the temporary node, so they die with it (clear_cloud, lightning_arc).
	var grow := cloud.create_tween()
	grow.tween_property(cloud, "scale", Vector3.ONE * CLOUD_SCALE, minf(duration * 0.45, 0.3)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Yellow flicker inside, quicker toward the strike.
	var flick := cloud.create_tween()
	var t: float = 0.0
	var step: float = 0.22
	while t < duration:
		flick.tween_property(mat, "albedo_color", Color(0.62, 0.58, 0.32, 0.95), 0.04)
		flick.tween_property(mat, "albedo_color", Color(0.32, 0.33, 0.4, 0.92), step)
		t += step + 0.04
		step = maxf(step * 0.7, 0.05)
	# Safety: fades by itself if the channel is interrupted.
	var life := cloud.create_tween()
	life.tween_interval(duration + 0.6)
	life.tween_property(mat, "albedo_color:a", 0.0, 0.3)
	life.tween_callback(cloud.queue_free)
	_mark_strike_target(caster_side, duration)


## Lightning telegraph at the TARGET: a pulsing warning ring on the ground under them and sparks
## crackling around them, so the rival can see the strike coming and raise Aegis.
func _mark_strike_target(caster_side: int, duration: float) -> void:
	_clear_strike_mark(caster_side)
	var target: Wizard = wizard(1 - caster_side)
	if target == null:
		return
	var root := Node3D.new()
	root.add_to_group(SpellFx.TEMP_GROUP)
	_world.add_child(root)
	root.global_position = target.global_position + Vector3(0.0, 0.06, 0.0)
	var warn := Color(1.0, 0.9, 0.3)
	var ring := MeshInstance3D.new()
	var rq := QuadMesh.new()
	rq.size = Vector2(1.0, 1.0)
	ring.mesh = rq
	ring.basis = Basis(Vector3.RIGHT, -PI * 0.5)
	var rm: StandardMaterial3D = SpellFx.additive(Color(warn, 0.9), SpellFx.ring_texture(), false)
	ring.material_override = rm
	ring.scale = Vector3.ONE * 3.4 * SpellFx.SCALE
	root.add_child(ring)
	var glow_disc := SpellFx.glow(Color(warn, 0.35), 3.0 * SpellFx.SCALE)
	glow_disc.position = Vector3(0.0, 0.8, 0.0)
	root.add_child(glow_disc)
	var sparks := SpellFx.crackle(Color(1.0, 0.95, 0.5), 1.3 * SpellFx.SCALE, 5)
	sparks.position = Vector3(0.0, 1.3 * target.scale.y, 0.0)
	root.add_child(sparks)
	# The ring pulses faster and brighter as the strike nears.
	var pulse := root.create_tween()
	var t: float = 0.0
	var step: float = 0.28
	while t < duration:
		pulse.tween_property(rm, "albedo_color:a", 1.0, step * 0.3)
		pulse.tween_property(rm, "albedo_color:a", 0.35, step * 0.7)
		t += step
		step = maxf(step * 0.75, 0.08)
	var grow := root.create_tween()
	grow.tween_property(ring, "scale", Vector3.ONE * 2.2 * SpellFx.SCALE, maxf(duration, 0.1)).from(Vector3.ONE * 3.8 * SpellFx.SCALE)
	SpellFx.mark(root)
	_strike_marks[caster_side] = root
	var life := root.create_tween()
	life.tween_interval(duration + LIGHTNING_MARK_HOLD)
	life.tween_callback(root.queue_free)


func _clear_strike_mark(side: int) -> void:
	if _strike_marks[side] and is_instance_valid(_strike_marks[side]):
		_strike_marks[side].queue_free()
	_strike_marks[side] = null


const LIGHTNING_MARK_HOLD: float = 0.5


## Water cast: a splash and spray burst at the caster's staff, aimed at the rival.
func water_cast(side: int) -> void:
	if wizard(side) == null or wizard(1 - side) == null:
		return
	var toward: Vector3 = (wizard(1 - side).global_position - wizard(side).global_position).normalized()
	SpellFx.water_splash(_world, wizard(side).orb_position(), toward)


var _clouds: Array[Node3D] = [null, null]
## Ground warning ring + crackle over the strike's target, per caster side.
var _strike_marks: Array[Node3D] = [null, null]
const CLOUD_SCALE: float = 0.8 * SpellFx.SCALE


## Where the thunder cloud over a wizard sits.
func cloud_position(side: int) -> Vector3:
	var me: Vector3 = wizard(side).global_position
	var toward: Vector3 = (wizard(1 - side).global_position - me).normalized()
	# Over the caster's head, nudged toward the rival so the rival plate
	# (above the opponent's head) never hides it.
	# Above the hat of the PS1 wizard (WorldAnchor.HEAD_Y in its own scale).
	return me + Vector3(0.0, (WorldAnchor.HEAD_Y + 0.9) * wizard(side).scale.y, 0.0) + toward * 1.4


## Removes a gathering cloud at once (interrupted channel).
func clear_cloud(side: int) -> void:
	_clear_strike_mark(side)
	if _clouds[side] and is_instance_valid(_clouds[side]):
		_clouds[side].queue_free()
	_clouds[side] = null


## Lightning release: a crackling spark races from the caster's cloud to the
## target over `delay` s (the window to raise Aegis), then the full bolt lands.
func lightning_strike(side: int, color: Color, delay: float) -> void:
	if wizard(side) == null:
		return
	# Bolt streaks out in 3 jagged segments within `delay` (the parry window), then lands.
	var to: Vector3 = wizard(1 - side).chest_position()
	SpellFx.streak_bolt(_world, cloud_position(side), to, color, maxf(delay, 0.05), func() -> void: _fade_cloud(side))


## The thunder cloud over the caster puffs and fades once the bolt has landed.
func _fade_cloud(side: int) -> void:
	_clear_strike_mark(side)
	var cloud: Node3D = _clouds[side]
	_clouds[side] = null
	if cloud and is_instance_valid(cloud):
		var t2 := cloud.create_tween()
		t2.tween_property(cloud, "scale", Vector3.ONE * CLOUD_SCALE * 1.15, 0.08)
		t2.tween_property(cloud, "scale", Vector3.ZERO, 0.35).set_delay(0.2)
		t2.tween_callback(cloud.queue_free)


func lightning_arc(side: int, color: Color) -> void:
	var target: int = 1 - side
	var from: Vector3 = cloud_position(side)
	var to: Vector3 = wizard(target).chest_position()
	var jitter: Array[Vector3] = []
	for i: int in range(1, ARC_SEGMENTS + 1):
		jitter.append(Vector3(randf_range(-ARC_JITTER, ARC_JITTER) * 1.6, 0.0, randf_range(-ARC_JITTER, ARC_JITTER) * 0.6))
	for layer: int in 2:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var prev: Vector3 = from
		var width: float = 0.16 if layer == 0 else 0.06
		for i: int in range(1, ARC_SEGMENTS + 1):
			var t: float = float(i) / float(ARC_SEGMENTS)
			var p: Vector3 = from.lerp(to, t) + Vector3(0.0, sin(t * PI) * 0.8, 0.0)
			if i < ARC_SEGMENTS:
				p += jitter[i - 1]
			_add_ribbon(st, prev, p, width)
			prev = p
		var mi := MeshInstance3D.new()
		mi.add_to_group(SpellFx.TEMP_GROUP)
		mi.mesh = st.commit()
		var mat := Shapes3D.unshaded(Color(color.lightened(0.3), 0.9) if layer == 0 else Color(1.0, 1.0, 0.92, 1.0))
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.no_depth_test = layer == 1
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world.add_child(mi)
		var fade := mi.create_tween()
		fade.tween_property(mat, "albedo_color:a", 0.0, 0.3).set_delay(0.12)
		fade.tween_callback(mi.queue_free)
	burst(to, color, 30)
	burst(to, Color(1.0, 1.0, 0.85), 14)
	var cloud: Node3D = _clouds[side]
	_clouds[side] = null
	if cloud and is_instance_valid(cloud):
		var t2 := cloud.create_tween()
		t2.tween_property(cloud, "scale", Vector3.ONE * CLOUD_SCALE * 1.15, 0.08)
		t2.tween_property(cloud, "scale", Vector3.ZERO, 0.35).set_delay(0.2)
		t2.tween_callback(cloud.queue_free)


## Flat ribbon quad between a and b, facing up toward the camera.
func _add_ribbon(st: SurfaceTool, a: Vector3, b: Vector3, width: float) -> void:
	var dir: Vector3 = (b - a).normalized()
	var side_vec: Vector3 = dir.cross(Vector3(0.0, 0.6, 0.8).normalized()).normalized() * width
	st.add_vertex(a - side_vec)
	st.add_vertex(a + side_vec)
	st.add_vertex(b + side_vec)
	st.add_vertex(a - side_vec)
	st.add_vertex(b + side_vec)
	st.add_vertex(b - side_vec)


## Chunky one-shot puff burst (impacts, clashes, parries).
func burst(at: Vector3, color: Color, amount: int = 24) -> void:
	var p: CPUParticles3D = _bursts[_burst_index]
	_burst_index = (_burst_index + 1) % _bursts.size()
	p.global_position = at
	p.color = color
	p.amount = amount  # spell effects are locked to full quality (no Low reduction)
	p.restart()


## Floating damage number (or a short word such as "PARRY!"). Small and softly outlined; rows
## stack per side (at most FLOAT_MAX_PER_SIDE live), and `kind` &"burn" merges ticks into one label.
func float_text(side: int, text: String, color: Color, big: bool = false, kind: StringName = &"callout") -> void:
	var w: Wizard = wizard(side)
	if w == null or _world == null:
		return
	_prune_floats()
	if kind == &"burn":
		for f: Dictionary in _floats:
			if f["side"] == side and f["kind"] == &"burn" and is_instance_valid(f["label"]):
				f["value"] = int(f["value"]) + absi(text.to_int())
				(f["label"] as Label3D).text = "-%d" % int(f["value"])
				_float_life(f)
				return
	var live: Array[Dictionary] = []
	for f: Dictionary in _floats:
		if f["side"] == side:
			live.append(f)
	while live.size() >= FLOAT_MAX_PER_SIDE:
		var oldest: Dictionary = live.pop_front()
		_floats.erase(oldest)
		if is_instance_valid(oldest["label"]):
			(oldest["label"] as Label3D).queue_free()
	var row: int = live.size()
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = (0.009 if big else 0.007) * SpellFx.SCALE * 0.75 * HudTheme.FLOAT_SCALE
	label.font_size = HudTheme.FLOAT_FONT_SIZE
	label.outline_size = HudTheme.FLOAT_OUTLINE_SIZE
	label.modulate = Palette.calm(color)
	label.outline_modulate = Palette.FLOAT_OUTLINE
	var x_off: float = (0.35 if (_float_serial + row) % 2 == 0 else -0.35) * float(w.scale.y) * 0.5
	_float_serial += 1
	label.position = w.global_position + Vector3(x_off, (WorldAnchor.HEAD_Y + 0.5) * w.scale.y + float(row) * FLOAT_ROW_STEP, 0.0)
	label.add_to_group(SpellFx.TEMP_GROUP)
	_world.add_child(label)
	SpellFx.mark(label)  # crisp text in the HD layer
	var entry: Dictionary = {"label": label, "side": side, "kind": kind, "value": absi(text.to_int()), "tween": null}
	_floats.append(entry)
	_float_life(entry)


const FLOAT_MAX_PER_SIDE: int = 3
const FLOAT_ROW_STEP: float = 0.32
var _floats: Array[Dictionary] = []
var _float_serial: int = 0


func live_float_count(side: int) -> int:
	_prune_floats()
	var n: int = 0
	for f: Dictionary in _floats:
		if f["side"] == side:
			n += 1
	return n


func _float_life(entry: Dictionary) -> void:
	var label: Label3D = entry["label"]
	if not is_instance_valid(label):
		return
	if entry["tween"] != null and (entry["tween"] as Tween).is_valid():
		(entry["tween"] as Tween).kill()
	label.modulate.a = 0.92
	label.outline_modulate = Palette.FLOAT_OUTLINE
	var t := label.create_tween()  # dies with the label
	entry["tween"] = t
	t.set_parallel(true)
	t.tween_property(label, "position:y", label.position.y + 0.55, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(label, "modulate:a", 0.0, 0.35).set_delay(0.5)
	t.tween_property(label, "outline_modulate:a", 0.0, 0.35).set_delay(0.5)
	t.set_parallel(false)
	t.tween_callback(label.queue_free)


func _prune_floats() -> void:
	var keep: Array[Dictionary] = []
	for f: Dictionary in _floats:
		if is_instance_valid(f["label"]) and not (f["label"] as Node).is_queued_for_deletion():
			keep.append(f)
	_floats = keep


## Drops every temporary effect at once: thunder clouds, bolts in flight, impact bursts and
## floating text (match end, tiebreaker, scene exit). Safe to call repeatedly.
func clear_fx() -> void:
	for side: int in 2:
		clear_cloud(side)
	if is_inside_tree():
		for n: Node in get_tree().get_nodes_in_group(SpellFx.TEMP_GROUP):
			if is_instance_valid(n) and (n == self or is_ancestor_of(n)):
				n.queue_free()
	_floats.clear()
	for p: CPUParticles3D in _bursts:
		p.emitting = false


var _bursts: Array[CPUParticles3D] = []
var _burst_index: int = 0


func _build_fx_pools() -> void:
	var quad: QuadMesh = Shapes3D.particle_quad(0.28 * SpellFx.SCALE)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	ramp.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	for i: int in 6:
		var p := CPUParticles3D.new()
		p.mesh = quad
		p.one_shot = true
		p.emitting = false
		p.explosiveness = 0.95
		p.lifetime = 0.55
		p.local_coords = false
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.15
		p.spread = 180.0
		p.gravity = Vector3(0.0, -1.5, 0.0)
		p.initial_velocity_min = 1.0
		p.initial_velocity_max = 2.6
		p.damping_min = 2.0
		p.damping_max = 4.0
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.5
		p.color_ramp = ramp
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world.add_child(p)
		_bursts.append(p)


# --- Camera, sun and atmosphere -------------------------------------------------


func _setup_camera() -> void:
	# Camera script: res://ps1/scripts/ps1_camera.gd (set in arena.tscn).
	# ARENA mode: (0, 24, 18.5) -> (0, 0, -0.4), drift + eased settle.
	_camera.call("cut_to", 1)  # starts slightly higher and settles in, like the prototype
	_camera.current = true


func set_focus_band(band: Rect2, zoom: float = 1.0) -> void:
	# PS1 look: the approved camera is fixed (INTEGRATION.md §4), so the band no longer moves it.
	if _map:
		return
	var full: Rect2 = get_global_rect()
	if band.size.y <= 1.0 or full.size.x <= 1.0:
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		return
	var near_width: float = 2.0 * _camera.near * tan(deg_to_rad(CAMERA_FOV) * 0.5) / maxf(zoom, 0.1)
	var shift_px: float = full.get_center().y - band.get_center().y
	_camera.projection = Camera3D.PROJECTION_FRUSTUM
	_camera.size = near_width
	_camera.frustum_offset = Vector2(0.0, -shift_px * near_width / full.size.x)


func _setup_lighting() -> void:
	# PS1: clear colour = map fog, linear tonemap, exposure 1, no glow / SSAO / SSR / SDFGI.
	# Ambient white keeps the (lit) spell VFX materials readable without a real-time light.
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = PS1Settings.use_map_fog(map_id)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 1.0
	_environment.environment = env


func place_wizards(_player_z: float, _opponent_z: float) -> void:
	# PS1 maps: fixed approved spots; projectiles keep their tuned flight times.
	_player.position = PS1_PLAYER_SPOT
	_opponent.position = PS1_OPPONENT_SPOT
	_lane_scale = (PS1_PLAYER_SPOT.z - PS1_OPPONENT_SPOT.z) / BASE_LANE

# --- Props (merged: one solid mesh + one wind-swayed canopy mesh) --------------------
