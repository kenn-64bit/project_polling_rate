extends Control
## Rune drawing pad: a bounded transparent drawing area with glowing ink. Used
## by the Grimoire practice screen (the duel draws on the full-screen
## StrokeLayer instead).
##
## Input: raw InputEventScreenTouch / InputEventScreenDrag only. Mouse events are
## ignored; on desktop, project setting emulate_touch_from_mouse turns the mouse
## into touch. One finger draws at a time; other fingers are ignored.
##
## Stroke grouping and recognition live in GlyphCapture (shared with the duel's
## StrokeLayer); this script only draws. All strokes of a glyph stay on screen
## until it is recognized.
##
## Two point streams per stroke:
## * raw points: unsmoothed samples (min 2 px apart). These go to the recognizer.
## * ink: lightly smoothed copy, drawn with three Line2Ds (dark outline for
##   contrast over the arena, glow, core). Display only.
##
## The pad trembles in the Red Zone and shakes harder in Overload
## (EventBus.stability_changed for the player). A message line shows short
## notices.

const PAD_MARGIN: float = 14.0
const INK_SMOOTHING: float = 0.55 # 1 = no smoothing
const CORE_WIDTH: float = 7.0
const OUTLINE_WIDTH: float = 12.0
const GLOW_WIDTH: float = 24.0
const TREMBLE_UNSTABLE: float = 1.6
const TREMBLE_OVERLOAD: float = 3.4
const HAPTIC_RED_ZONE: int = 40
## Very light tint over the arena: top and bottom alpha of the drawing area.
const TINT_TOP: Color = Color(0.1, 0.08, 0.14, 0.04)
const TINT_BOTTOM: Color = Color(0.1, 0.08, 0.14, 0.22)
const OUTLINE_COLOR: Color = Color(1.0, 0.97, 0.9, 0.35)
const INK_OUTLINE: Color = Color(0.13, 0.1, 0.2, 0.55)


@onready var _surface: Control = $Surface
@onready var _hint: Label = $Surface/Hint
@onready var _tip_sparkles: CPUParticles2D = $Surface/TipSparkles
@onready var _burst: CPUParticles2D = $Surface/Burst

var _capture := GlyphCapture.new()
## Ink of the current glyph: one Node2D holding three Line2Ds per stroke.
var _glyph_ink: Node2D
## Outline, glow and core lines of the stroke being drawn.
var _lines: Array[Line2D] = []
var _smoothed: Vector2 = Vector2.ZERO
var _shake_tween: Tween
var _hint_tween: Tween
## Plain: no tint, outline or hint (the owner draws its own pad, as the
## Grimoire does).
var plain: bool = false:
	set(value):
		plain = value
		if _surface:
			_surface.queue_redraw()
		if _hint:
			_hint.visible = not value
var _tremble: float = 0.0
var _message: Label
var _message_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	Input.set_use_accumulated_input(false)
	_surface.draw.connect(_draw_surface)
	_surface.resized.connect(_surface.queue_redraw)
	# Built from the rune list, so the hint cannot drift from the real glyphs.
	_hint.text = "Draw a rune\n" + RuneTemplates.glyph_hint()
	_style_label(_hint, 26, Color(Palette.UI_CREAM, 0.8), 8)
	_hint.visible = not plain
	_setup_particles()
	_message = Label.new()
	_message.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_message.offset_top = PAD_MARGIN + 8.0
	_message.offset_bottom = PAD_MARGIN + 44.0
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(_message, 24, Palette.UI_CREAM, 8)
	_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message.modulate.a = 0.0
	_surface.add_child(_message)
	_capture.stroke_begun.connect(_on_stroke_begun)
	_capture.point_added.connect(_on_point_added)
	_capture.stroke_ended.connect(_on_stroke_ended)
	_capture.tap_dropped.connect(_on_tap_dropped)
	_capture.glyph_finished.connect(_on_glyph_finished)
	_capture.glyph_discarded.connect(_on_glyph_discarded)
	resized.connect(func() -> void: _capture.record_size = size)
	EventBus.stability_changed.connect(_on_stability_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		cancel_stroke()


## Turns drawing on or off. Off drops any glyph in progress.
func set_enabled(on: bool) -> void:
	_capture.enabled = on
	if not on:
		cancel_stroke()
	_set_hint_visible(on)


func is_enabled() -> bool:
	return _capture.enabled


## Drops the glyph in progress, if any. Call before the pad stops getting input
## (pause): Godot drops a finger-up that arrives while the pad is paused, which
## would leave the pad waiting for it forever.
func cancel_stroke() -> void:
	_capture.cancel()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_capture.press(touch.index, _to_paper(touch.position))
		else:
			_capture.release(touch.index, _to_paper(touch.position), touch.canceled)
		accept_event()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_capture.drag(drag.index, _to_paper(drag.position))
		accept_event()


func _process(delta: float) -> void:
	_capture.tick(delta)
	if _shake_tween and _shake_tween.is_running():
		return
	if _tremble > 0.0:
		_surface.position = Vector2(randf_range(-_tremble, _tremble), randf_range(-_tremble, _tremble) * 0.6)
	elif _surface.position != Vector2.ZERO:
		_surface.position = Vector2.ZERO


# --- Ink from the capture ---------------------------------------------------------

func _on_stroke_begun(p: Vector2) -> void:
	if _glyph_ink == null:
		_start_glyph()
	_lines = [_new_line(OUTLINE_WIDTH, INK_OUTLINE), _new_line(GLOW_WIDTH, _ink_glow()), _new_line(CORE_WIDTH, _ink_core())]
	_smoothed = p
	_add_ink_point(p)
	_tip_sparkles.position = p - _surface.position
	_tip_sparkles.emitting = true
	_set_hint_visible(false)


func _on_point_added(p: Vector2) -> void:
	_smoothed = _smoothed.lerp(p, INK_SMOOTHING)
	_add_ink_point(_smoothed)
	_tip_sparkles.position = _smoothed - _surface.position


## Closes the gap between the smoothed ink and the real finger-up point.
func _on_stroke_ended(p: Vector2) -> void:
	_add_ink_point(p)
	_tip_sparkles.emitting = false


func _on_tap_dropped() -> void:
	_tip_sparkles.emitting = false
	for line: Line2D in _lines:
		line.free() # at once: _flash_glyph relies on 3 lines per stroke
	_lines.clear()


func _on_glyph_finished(result: RuneRecognizer.Result, strokes: Array[PackedVector2Array]) -> void:
	_tip_sparkles.emitting = false
	if result.is_match():
		var color: Color = Palette.rune_color(result.rune)
		_flash_glyph(color)
		_emit_burst(strokes, color, true)
	else:
		_flash_glyph(Palette.FIZZLE)
		_emit_burst(strokes, Palette.FIZZLE, false)
		_shake()
	_set_hint_visible(true)


func _on_glyph_discarded() -> void:
	_tip_sparkles.emitting = false
	_fade_glyph(0.15)
	_set_hint_visible(true)


# --- Messages and tremble ---------------------------------------------------------

## Shows a short line at the top of the pad. duration <= 0 keeps it until cleared.
func show_message(text: String, color: Color = Palette.UI_CREAM, duration: float = 1.2) -> void:
	if _message_tween:
		_message_tween.kill()
	_message.text = text
	_message.add_theme_color_override("font_color", color)
	_message.modulate.a = 1.0
	if duration > 0.0:
		_message_tween = create_tween()
		_message_tween.tween_interval(duration)
		_message_tween.tween_property(_message, "modulate:a", 0.0, 0.3)


func clear_message() -> void:
	if _message_tween:
		_message_tween.kill()
	_message.modulate.a = 0.0


func _on_stability_changed(side: int, _value: float, zone: int) -> void:
	if side != GameState.PLAYER:
		return
	var target: float = _tremble_for(zone)
	if target > _tremble and target > 0.0:
		Haptics.vibrate(HAPTIC_RED_ZONE)
	_tremble = target


static func _tremble_for(zone: int) -> float:
	if zone == StabilitySystem.Zone.UNSTABLE:
		return TREMBLE_UNSTABLE
	if zone == StabilitySystem.Zone.BACKFIRE:
		return TREMBLE_OVERLOAD
	return 0.0


# --- Particles ------------------------------------------------------------------

func _setup_particles() -> void:
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))

	# Soft sparkles trailing the pen tip (world-space, so they stay behind).
	_tip_sparkles.emitting = false
	_tip_sparkles.local_coords = false
	_tip_sparkles.amount = 28
	_tip_sparkles.lifetime = 0.45
	_tip_sparkles.texture = Shapes3D.soft_dot_texture()
	_tip_sparkles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	_tip_sparkles.emission_sphere_radius = 4.0
	_tip_sparkles.spread = 180.0
	_tip_sparkles.gravity = Vector2(0.0, -30.0)
	_tip_sparkles.initial_velocity_min = 10.0
	_tip_sparkles.initial_velocity_max = 40.0
	_tip_sparkles.scale_amount_min = 0.12
	_tip_sparkles.scale_amount_max = 0.3
	_tip_sparkles.color = Color(_ink_glow(), 0.9).lightened(0.3)
	_tip_sparkles.color_ramp = fade

	# One-shot burst along the drawn glyph when it is evaluated.
	_burst.emitting = false
	_burst.one_shot = true
	_burst.explosiveness = 0.9
	_burst.amount = 40
	_burst.lifetime = 0.6
	_burst.texture = Shapes3D.soft_dot_texture()
	_burst.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINTS
	_burst.spread = 180.0
	_burst.gravity = Vector2.ZERO
	_burst.damping_min = 60.0
	_burst.damping_max = 120.0
	_burst.scale_amount_min = 0.25
	_burst.scale_amount_max = 0.6
	_burst.color_ramp = fade


## Burst of particles along the glyph: rune color on a match, gray puff on a fizzle.
func _emit_burst(strokes: Array[PackedVector2Array], color: Color, matched: bool) -> void:
	var points := PackedVector2Array()
	var total: int = 0
	for s: PackedVector2Array in strokes:
		total += s.size()
	var step: int = maxi(1, total >> 5)
	for s: PackedVector2Array in strokes:
		for i: int in range(0, s.size(), step):
			points.append(s[i] - _surface.position)
	_burst.emission_points = points
	_burst.color = color
	_burst.amount = 56 if matched else 22
	_burst.initial_velocity_min = 60.0 if matched else 15.0
	_burst.initial_velocity_max = 160.0 if matched else 45.0
	_burst.restart()


# --- Ink rendering ------------------------------------------------------------

## New ink container for a glyph. The previous glyph keeps fading on its own.
func _start_glyph() -> void:
	_glyph_ink = Node2D.new()
	_surface.add_child(_glyph_ink)
	# Keep the burst particles and the message above the ink.
	_surface.move_child(_glyph_ink, _hint.get_index() + 1)


static var _taper_curve: Curve


## Pen-like taper (thin start, full body, slightly thinner tip), shared by
## every ink line instead of a new Curve per line.
static func _taper() -> Curve:
	if _taper_curve == null:
		_taper_curve = Curve.new()
		_taper_curve.add_point(Vector2(0.0, 0.45))
		_taper_curve.add_point(Vector2(0.12, 1.0))
		_taper_curve.add_point(Vector2(0.88, 1.0))
		_taper_curve.add_point(Vector2(1.0, 0.65))
	return _taper_curve


func _new_line(width: float, color: Color) -> Line2D:
	var line := Line2D.new()
	line.width = width
	line.default_color = color
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.antialiased = true
	line.width_curve = _taper()
	_glyph_ink.add_child(line)
	return line


func _add_ink_point(p: Vector2) -> void:
	var local: Vector2 = p - _surface.position
	for line: Line2D in _lines:
		line.add_point(local)


## Recolor the glyph in the result color, pulse the glow, then fade out.
func _flash_glyph(color: Color) -> void:
	var ink: Node2D = _glyph_ink
	if ink == null:
		return
	_glyph_ink = null
	_lines.clear()
	var glows: Array[Line2D] = []
	for i: int in ink.get_child_count():
		var line: Line2D = ink.get_child(i)
		match i % 3:
			1:
				line.default_color = Color(color, 0.5)
				glows.append(line)
			2:
				line.default_color = color.lightened(0.35)
	var t := ink.create_tween()
	t.set_parallel(true)
	for line: Line2D in glows:
		t.tween_property(line, "width", GLOW_WIDTH * 1.6, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.set_parallel(false)
	t.tween_interval(0.18)
	t.tween_property(ink, "modulate:a", 0.0, 0.35)
	t.tween_callback(ink.queue_free)


func _fade_glyph(duration: float) -> void:
	var ink: Node2D = _glyph_ink
	_glyph_ink = null
	_lines.clear()
	if ink == null:
		return
	var t := ink.create_tween()
	t.tween_property(ink, "modulate:a", 0.0, duration)
	t.tween_callback(ink.queue_free)


func _shake() -> void:
	if _shake_tween:
		_shake_tween.kill()
	_surface.position = Vector2.ZERO
	_shake_tween = create_tween()
	for offset: float in [10.0, -8.0, 6.0, -4.0, 0.0]:
		_shake_tween.tween_property(_surface, "position:x", offset, 0.04)


func _set_hint_visible(show_hint: bool) -> void:
	if _hint_tween:
		_hint_tween.kill()
	if not show_hint or not _capture.enabled:
		_hint.modulate.a = 0.0
		return
	_hint_tween = create_tween()
	_hint_tween.tween_interval(0.5)
	_hint_tween.tween_property(_hint, "modulate:a", 1.0, 0.25)


static func _style_label(label: Label, font_size: int, color: Color, outline: int) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(Palette.UI_DARK, 0.85))
	label.add_theme_constant_override("outline_size", outline)


# --- Drawing area ------------------------------------------------------------------

func _paper_rect() -> Rect2:
	return Rect2(Vector2(PAD_MARGIN, PAD_MARGIN), size - Vector2(PAD_MARGIN, PAD_MARGIN) * 2.0)


## Pad-local position clamped onto the drawing area.
func _to_paper(pos: Vector2) -> Vector2:
	var r: Rect2 = _paper_rect()
	return Vector2(clampf(pos.x, r.position.x, r.end.x), clampf(pos.y, r.position.y, r.end.y))


## No opaque background: a faint tint that darkens toward the bottom (so light
## ink reads over the meadow) and a thin rounded outline of the drawing area.
func _draw_surface() -> void:
	if plain:
		return
	var r: Rect2 = _paper_rect()
	_surface.draw_polygon(
		PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([TINT_TOP, TINT_TOP, TINT_BOTTOM, TINT_BOTTOM]))
	var outline := StyleBoxFlat.new()
	outline.draw_center = false
	outline.set_corner_radius_all(18)
	outline.set_border_width_all(2)
	outline.border_color = OUTLINE_COLOR
	_surface.draw_style_box(outline, r)


## Ink colours from the stroke colour setting.
func _ink_glow() -> Color:
	return Color(HudTheme.stroke_glow(SaveManager.profile.stroke_color), 0.5)


func _ink_core() -> Color:
	return HudTheme.stroke_core(SaveManager.profile.stroke_color)
