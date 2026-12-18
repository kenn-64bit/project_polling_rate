class_name HurtLayer
extends Control
## Hurt / incoming-spell cues:
## * pulse(): a red inner vignette around the screen when the player is hit.
## * show_counter(): a dashed light-green ring around the player's wizard while
##   a rival spell is on its way (the counter cue). The owner keeps the ring on
##   the wizard with set_ring().

const VIGNETTE_SHADER: Shader = preload("res://assets/shaders/hurt_vignette.gdshader")

var u: float = 1.0:
	set(value):
		u = value
		_apply_size()

var _vignette: ColorRect
var _material: ShaderMaterial
var _vignette_tween: Tween
var _ring_center := Vector2.ZERO
var _ring_radius: float = 0.0
var _ring_on: bool = false
var _ring_points := PackedVector2Array()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette = ColorRect.new()
	_vignette.name = "Vignette"
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_material = ShaderMaterial.new()
	_material.shader = VIGNETTE_SHADER
	_material.set_shader_parameter("tint", HudTheme.VIGNETTE)
	_material.set_shader_parameter("strength", 0.0)
	_vignette.material = _material
	_vignette.visible = false
	add_child(_vignette)
	resized.connect(_apply_size)


func vignette_strength() -> float:
	var v: Variant = _material.get_shader_parameter("strength")
	return float(v) if v is float else 0.0


func is_counter_shown() -> bool:
	return _ring_on


## Red inner vignette: in fast, out over VIGNETTE_TIME.
func pulse() -> void:
	if _vignette_tween:
		_vignette_tween.kill()
	_vignette.visible = true
	_vignette_tween = create_tween()
	_vignette_tween.tween_method(_set_strength, vignette_strength(), 1.0, 0.08)
	_vignette_tween.tween_method(_set_strength, 1.0, 0.0, HudTheme.VIGNETTE_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_vignette_tween.tween_callback(func() -> void: _vignette.visible = false)


func show_counter(on: bool) -> void:
	if on != _ring_on:
		_ring_on = on
		queue_redraw()


## Ring centre and radius (local coordinates).
func set_ring(center: Vector2, radius: float) -> void:
	if center.is_equal_approx(_ring_center) and is_equal_approx(radius, _ring_radius):
		return
	_ring_center = center
	_ring_radius = radius
	_ring_points.resize(48)
	for i: int in 48:
		_ring_points[i] = center + Vector2.from_angle(TAU * float(i) / 48.0) * radius
	if _ring_on:
		queue_redraw()


func _set_strength(v: float) -> void:
	_material.set_shader_parameter("strength", v)


func _apply_size() -> void:
	_material.set_shader_parameter("rect_size", size)
	_material.set_shader_parameter("spread", HudTheme.VIGNETTE_SPREAD * u)
	_material.set_shader_parameter("blur", HudTheme.VIGNETTE_BLUR * u)


func _draw() -> void:
	if not _ring_on or _ring_points.is_empty():
		return
	draw_circle(_ring_center, _ring_radius, HudTheme.COUNTER_FILL)
	HudTheme.draw_dashed(self, _ring_points, HudTheme.COUNTER_RING, HudTheme.COUNTER_WIDTH * u,
		HudTheme.COUNTER_DASH * u, HudTheme.COUNTER_GAP * u)
