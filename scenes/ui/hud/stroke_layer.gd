class_name StrokeLayer
extends Control
## Full-screen transparent drawing layer over the arena (replaces the old
## bottom pad). It sits under every other HUD control, so a press reaches it
## unless the pause button, the chat button or the emote panel takes it.
##
## * A stroke may only START inside the drawing zone (set_zone); it is drawn
##   and kept inside it.
## * While a finger is down: a light screen tint, the dashed zone outline and a
##   helper line ("Drag back to your wizard to cancel"). A stroke that ends on
##   the player's wizard (cancel_rect) is dropped without casting.
## * The trail is a soft blue glow + bright core with a glowing fingertip. Two
##   ink sets of MAX_STROKES Line2D pairs are made once and reused (no per-frame
##   allocation); points are appended to them.
## * On a cast a faint ghost of the clean glyph shows where the stroke was; a
##   fizzle shakes the trail and fades it.
## Recognition itself lives in GlyphCapture (shared with the Grimoire pad).

signal drawing_changed(drawing: bool)

const INK_SETS: int = 2
const FADE_TIME: float = 0.35
const TREMBLE_UNSTABLE: float = 1.6
const TREMBLE_OVERLOAD: float = 3.4

var u: float = 1.0:
	set(value):
		u = value
		_apply_widths()
		queue_redraw()
## Stroke colour (HudTheme.STROKE_COLORS index, setting).
var color_index: int = 0:
	set(value):
		color_index = value
		_apply_colors()
		queue_redraw()
## Trail brightness, 0..1 (setting, default 0.7).
var brightness: float = 0.7:
	set(value):
		brightness = clampf(value, 0.0, 1.0)
		_apply_colors()
## Returns the screen Rect2 where releasing cancels the stroke (my wizard).
var cancel_rect: Callable = Callable()

var _capture := GlyphCapture.new()
var _zone := Rect2()
var _zone_points := PackedVector2Array()
var _helper_y: float = 0.0
var _helper_text: String = "Drag back to your wizard to cancel"
## Two reusable ink sets; each holds MAX_STROKES (glow, core) Line2D pairs.
var _inks: Array[Node2D] = []
var _ink_index: int = 0
## Slot (Line2D pair) of the stroke being drawn, and whether a glyph is open.
var _slot: int = 0
var _glyph_open: bool = false
var _fades: Array[Tween] = [null, null]
var _ghost: Control
var _ghost_tween: Tween
var _tip := Vector2.ZERO
var _redraw_pending: bool = false
var _tremble: float = 0.0
var _drawing: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	for i: int in INK_SETS:
		var ink := Node2D.new()
		ink.name = "Ink%d" % i
		add_child(ink)
		for k: int in GlyphCapture.MAX_STROKES:
			for width_is_core: bool in [false, true]:
				var line := Line2D.new()
				line.joint_mode = Line2D.LINE_JOINT_ROUND
				line.begin_cap_mode = Line2D.LINE_CAP_ROUND
				line.end_cap_mode = Line2D.LINE_CAP_ROUND
				line.antialiased = true
				line.set_meta("core", width_is_core)
				ink.add_child(line)
		_inks.append(ink)
	_ghost = _GhostGlyph.new()
	_ghost.visible = false
	add_child(_ghost)
	_apply_widths()
	_apply_colors()


func _ready() -> void:
	Input.set_use_accumulated_input(false)
	_capture.stroke_begun.connect(_on_stroke_begun)
	_capture.point_added.connect(_on_point_added)
	_capture.stroke_ended.connect(_on_point_added)
	_capture.tap_dropped.connect(_on_tap_dropped)
	_capture.glyph_finished.connect(_on_glyph_finished)
	_capture.glyph_discarded.connect(_on_glyph_discarded)
	resized.connect(func() -> void: _capture.record_size = size)
	EventBus.stability_changed.connect(_on_stability_changed)


## The drawing zone (local rect, rounded by `radius`) and the helper line's y.
func set_zone(zone: Rect2, radius: float, helper_y: float) -> void:
	_zone = zone
	_zone_points = HudTheme.rounded_rect_points(zone, radius, 8)
	_helper_y = helper_y
	queue_redraw()


func zone() -> Rect2:
	return _zone


func is_drawing() -> bool:
	return _drawing


func set_enabled(on: bool) -> void:
	_capture.enabled = on
	if not on:
		cancel_stroke()


func is_enabled() -> bool:
	return _capture.enabled


## Drops the glyph in progress (pause, app switch, match end).
func cancel_stroke() -> void:
	_capture.cancel()


## Preview (F4): draws `points` as a held stroke (finger still down), so the
## drawing state shows. cancel_stroke() ends it.
func preview_stroke(points: PackedVector2Array) -> void:
	cancel_stroke()
	if points.is_empty() or not _capture.press(GlyphCapture.NO_TOUCH - 1, _clamp(points[0])):
		return
	for i: int in range(1, points.size()):
		_tip = _clamp(points[i])
		_capture.drag(GlyphCapture.NO_TOUCH - 1, _tip)


func is_ghost_showing() -> bool:
	return _ghost != null and _ghost.visible


## Preview (F4): the cast ghost of `rune` over `rect`.
func preview_ghost(rune: StringName, rect: Rect2) -> void:
	var corners: Array[PackedVector2Array] = [PackedVector2Array([rect.position, rect.end])]
	_show_ghost(rune, corners)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		cancel_stroke()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			# Strokes only start inside the zone; elsewhere the press does nothing.
			if _zone.has_point(touch.position):
				_capture.press(touch.index, _clamp(touch.position))
				accept_event()
		elif touch.index == _capture.active_touch:
			if not touch.canceled and _cancels(touch.position):
				_capture.cancel()
			else:
				_capture.release(touch.index, _clamp(touch.position), touch.canceled)
			accept_event()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _capture.active_touch:
			_tip = _clamp(drag.position)
			_capture.drag(drag.index, _tip)
			accept_event()


func _cancels(at: Vector2) -> bool:
	if not cancel_rect.is_valid():
		return false
	var r: Rect2 = cancel_rect.call()
	return r.has_area() and r.has_point(at + global_position)


func _clamp(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, _zone.position.x, _zone.end.x), clampf(p.y, _zone.position.y, _zone.end.y))


func _process(delta: float) -> void:
	_capture.tick(delta)
	if _redraw_pending:
		_redraw_pending = false
		queue_redraw()
	var ink: Node2D = _inks[_ink_index]
	if _tremble > 0.0 and _capture.has_glyph():
		ink.position = Vector2(randf_range(-_tremble, _tremble), randf_range(-_tremble, _tremble) * 0.6)
	elif ink.position != Vector2.ZERO and (_fades[_ink_index] == null or not _fades[_ink_index].is_running()):
		ink.position = Vector2.ZERO
	var drawing: bool = _capture.has_glyph()
	if drawing != _drawing:
		_drawing = drawing
		queue_redraw()
		drawing_changed.emit(drawing)


# --- Capture callbacks --------------------------------------------------------------


func _on_stroke_begun(p: Vector2) -> void:
	if not _glyph_open:
		_start_ink()
		_glyph_open = true
		_slot = 0
	else:
		_slot = mini(_slot + 1, GlyphCapture.MAX_STROKES - 1)
	var ink: Node2D = _inks[_ink_index]
	for k: int in 2:
		(ink.get_child(_slot * 2 + k) as Line2D).add_point(p)
	_tip = p
	queue_redraw()


func _on_point_added(p: Vector2) -> void:
	var ink: Node2D = _inks[_ink_index]
	for k: int in 2:
		(ink.get_child(_slot * 2 + k) as Line2D).add_point(p)
	_tip = p
	# Raw touch can deliver 120-240 samples/s: redraw at most once per frame.
	_redraw_pending = true


## A tap after a real stroke: drop its ink and free its slot.
func _on_tap_dropped() -> void:
	var ink: Node2D = _inks[_ink_index]
	for k: int in 2:
		(ink.get_child(_slot * 2 + k) as Line2D).clear_points()
	_slot = maxi(_slot - 1, 0)


func _on_glyph_finished(result: RuneRecognizer.Result, strokes: Array[PackedVector2Array]) -> void:
	_glyph_open = false
	if result.is_match():
		_show_ghost(result.rune, strokes)
		_fade_ink(false)
	else:
		_fade_ink(true)


func _on_glyph_discarded() -> void:
	_glyph_open = false
	_fade_ink(false)


## Next ink set, cleared and opaque. The other set may still be fading.
func _start_ink() -> void:
	_ink_index = (_ink_index + 1) % INK_SETS
	if _fades[_ink_index]:
		_fades[_ink_index].kill()
	var ink: Node2D = _inks[_ink_index]
	ink.modulate.a = 1.0
	ink.position = Vector2.ZERO
	for line: Node in ink.get_children():
		(line as Line2D).clear_points()


func _fade_ink(shake: bool) -> void:
	var i: int = _ink_index
	var ink: Node2D = _inks[i]
	if _fades[i]:
		_fades[i].kill()
	var t := create_tween()
	_fades[i] = t
	if shake:
		for offset: float in [10.0, -8.0, 6.0, -4.0, 0.0]:
			t.tween_property(ink, "position:x", offset * u, 0.04)
	t.tween_property(ink, "modulate:a", 0.0, FADE_TIME)


## Compact confirmation of the cast rune: one fixed size (GHOST_SIZE pt), centred in the drawing
## zone, whatever size or place the player drew the stroke at.
func _show_ghost(rune: StringName, _strokes: Array[PackedVector2Array]) -> void:
	var side: float = HudTheme.GHOST_SIZE * u
	var ghost := _ghost as _GhostGlyph
	ghost.set_glyph(rune, HudTheme.rune_color(rune), 4.0 * u, u)
	var center: Vector2 = _zone.get_center() if _zone.has_area() else size * 0.5
	ghost.position = center - Vector2.ONE * side * 0.5
	ghost.size = Vector2.ONE * side
	ghost.visible = true
	ghost.modulate.a = HudTheme.GHOST_ALPHA
	if _ghost_tween:
		_ghost_tween.kill()
	_ghost_tween = create_tween()
	_ghost_tween.tween_interval(HudTheme.GHOST_TIME * 0.5)
	_ghost_tween.tween_property(ghost, "modulate:a", 0.0, HudTheme.GHOST_TIME)
	_ghost_tween.tween_callback(func() -> void: ghost.visible = false)


func _on_stability_changed(side: int, _value: float, zone_value: int) -> void:
	if side != GameState.PLAYER:
		return
	if zone_value == StabilitySystem.Zone.BACKFIRE:
		_tremble = TREMBLE_OVERLOAD
	elif zone_value == StabilitySystem.Zone.UNSTABLE:
		_tremble = TREMBLE_UNSTABLE
	else:
		_tremble = 0.0


# --- Look ---------------------------------------------------------------------------


func _apply_widths() -> void:
	for ink: Node2D in _inks:
		for line: Node in ink.get_children():
			var l := line as Line2D
			l.width = (HudTheme.TRAIL_CORE_WIDTH if bool(l.get_meta("core")) else HudTheme.TRAIL_GLOW_WIDTH) * u


func _apply_colors() -> void:
	var glow := Color(HudTheme.stroke_glow(color_index), 0.2 + 0.45 * brightness)
	var core := Color(HudTheme.stroke_core(color_index), 0.55 + 0.45 * brightness)
	for ink: Node2D in _inks:
		for line: Node in ink.get_children():
			var l := line as Line2D
			l.default_color = core if bool(l.get_meta("core")) else glow


func _draw() -> void:
	if not _drawing or not _zone.has_area():
		return
	draw_rect(Rect2(Vector2.ZERO, size), HudTheme.DRAW_TINT)
	draw_colored_polygon(_zone_points, HudTheme.ZONE_FILL)
	HudTheme.draw_dashed(self, _zone_points, HudTheme.ZONE_LINE, HudTheme.ZONE_STROKE * u, HudTheme.ZONE_DASH * u, HudTheme.ZONE_GAP * u)
	# Fingertip glow.
	if _capture.is_drawing():
		draw_circle(_tip, HudTheme.TRAIL_TIP * u * 1.8, Color(HudTheme.stroke_glow(color_index), 0.25 * (0.5 + brightness)))
		draw_circle(_tip, HudTheme.TRAIL_TIP * u, Color(HudTheme.stroke_core(color_index), 0.6 + 0.4 * brightness))
	# Helper line just above the rune row.
	var font: Font = HudTheme.body_font()
	var fs: int = roundi(HudTheme.HELPER_FONT * u)
	HudTheme.draw_text(
		self,
		font,
		Vector2(0.0, _helper_y),
		_helper_text,
		fs,
		HudTheme.WHITE,
		size.x,
		HORIZONTAL_ALIGNMENT_CENTER,
		maxi(2, roundi(3.0 * u)),
		Color(0.0, 0.0, 0.0, 0.45)
	)


## The faint clean-glyph ghost shown where a cast stroke was.
class _GhostGlyph:
	extends Control
	var _strokes: Array[PackedVector2Array] = []
	var _color: Color = Color.WHITE
	var _width: float = 4.0
	var _u: float = 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_glyph(rune: StringName, color: Color, width: float, u: float = 1.0) -> void:
		_strokes = RuneTemplates.canonical_strokes(rune)
		_color = color
		_width = width
		_u = u
		queue_redraw()

	## Design: the faint glyph inside a dashed circle in the rune's colour.
	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var pts := PackedVector2Array()
		var r: float = size.x * 0.6
		for i: int in 73:
			pts.append(c + Vector2.from_angle(TAU * float(i) / 72.0) * r)
		HudTheme.draw_dashed(self, pts, Color(_color, 0.9), 1.4 * _u, 5.0 * _u, 5.0 * _u, false)
		RuneChip.draw_glyph(self, _strokes, Rect2(Vector2.ZERO, size).grow(-size.x * 0.08), _color, _width)
