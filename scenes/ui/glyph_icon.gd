class_name GlyphIcon
extends Control
## Small drawing of a rune's canonical shape (RuneTemplates.canonical_strokes),
## fitted into the control with padding. Used by the Grimoire list, and large
## and faint as the practice pad's ghost.

const PADDING: float = 10.0
const LINE_WIDTH: float = 5.0

var rune: StringName = &"":
	set(value):
		rune = value
		_strokes = RuneTemplates.canonical_strokes(rune)
		queue_redraw()
var color: Color = Palette.UI_DARK:
	set(value):
		color = value
		queue_redraw()
var line_width: float = LINE_WIDTH:
	set(value):
		line_width = value
		queue_redraw()
var padding: float = PADDING:
	set(value):
		padding = value
		queue_redraw()
## Soft halo and a start dot (off: flat strokes, as on the Grimoire tiles).
var glow: bool = true:
	set(value):
		glow = value
		queue_redraw()

var _strokes: Array[PackedVector2Array] = []


func _init() -> void:
	custom_minimum_size = Vector2(72.0, 72.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if _strokes.is_empty() or _strokes[0].size() < 2:
		return
	var lo: Vector2 = _strokes[0][0]
	var hi: Vector2 = lo
	for stroke: PackedVector2Array in _strokes:
		for p: Vector2 in stroke:
			lo = lo.min(p)
			hi = hi.max(p)
	var span: Vector2 = (hi - lo).max(Vector2(0.001, 0.001))
	var room: Vector2 = (size - Vector2.ONE * padding * 2.0).max(Vector2.ONE)
	var k: float = minf(room.x / span.x, room.y / span.y)
	var offset: Vector2 = (size - span * k) * 0.5 - lo * k
	for stroke: PackedVector2Array in _strokes:
		var fitted := PackedVector2Array()
		for p: Vector2 in stroke:
			fitted.append(p * k + offset)
		if glow:
			draw_polyline(fitted, Color(color, 0.25), line_width + 5.0, true)
		draw_polyline(fitted, color, line_width, true)
		if glow:
			draw_circle(fitted[0], line_width * 0.9, color.darkened(0.25))
