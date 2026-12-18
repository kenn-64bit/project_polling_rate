class_name RuneChip
extends Control
## One rune in the rune row: a 54 pt rounded square with the rune's glyph and
## name. Display only (spells are cast by drawing). States: normal,
## highlighted (inset ring in the rune's colour) and dimmed (45% opacity).

enum State { NORMAL, HIGHLIGHTED, DIMMED }

var rune: StringName = &"":
	set(value):
		rune = value
		_strokes = RuneTemplates.canonical_strokes(rune)
		queue_redraw()
var u: float = 1.0:
	set(value):
		u = value
		size = Vector2(HudTheme.CHIP_WIDTH, HudTheme.CHIP_SIZE) * u
		queue_redraw()
var state: State = State.NORMAL:
	set(value):
		state = value
		modulate.a = HudTheme.CHIP_DIMMED if value == State.DIMMED else 1.0
		queue_redraw()

var _strokes: Array[PackedVector2Array] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var color: Color = HudTheme.rune_color(rune)
	HudTheme.draw_round_rect(self, r, HudTheme.CHIP_BG, HudTheme.CHIP_RADIUS * u)
	if state == State.HIGHLIGHTED:
		var ring: float = HudTheme.CHIP_RING * u
		var inner := r.grow(-ring * 0.5)
		var box := StyleBoxFlat.new()
		box.draw_center = false
		box.set_border_width_all(maxi(1, roundi(ring)))
		box.border_color = color
		box.set_corner_radius_all(roundi(HudTheme.CHIP_RADIUS * u - ring * 0.5))
		box.anti_aliasing = true
		draw_style_box(box, inner)
	# Measured on the design: glyph box 18 pt from y 12, label baseline 44.5.
	var font: Font = HudTheme.body_medium(500)
	var label_size: int = roundi(HudTheme.CHIP_LABEL_FONT * u)
	var glyph_box: float = 18.0 * u
	draw_glyph(self, _strokes, Rect2(Vector2((size.x - glyph_box) * 0.5, 12.0 * u), Vector2.ONE * glyph_box), color, 2.4 * u)
	draw_string(font, Vector2(0.0, 44.5 * u), HudTheme.rune_label(rune), HORIZONTAL_ALIGNMENT_CENTER, size.x, label_size,
		Color(HudTheme.WHITE, 0.92))


## Draws unit-space strokes fitted (aspect kept) into `box`.
static func draw_glyph(canvas: CanvasItem, strokes: Array[PackedVector2Array], box: Rect2, color: Color, width: float) -> void:
	if strokes.is_empty() or strokes[0].size() < 2:
		return
	var lo: Vector2 = strokes[0][0]
	var hi: Vector2 = lo
	for stroke: PackedVector2Array in strokes:
		for p: Vector2 in stroke:
			lo = lo.min(p)
			hi = hi.max(p)
	var span: Vector2 = (hi - lo).max(Vector2(0.001, 0.001))
	var k: float = minf(box.size.x / span.x, box.size.y / span.y)
	var offset: Vector2 = box.position + (box.size - span * k) * 0.5 - lo * k
	for stroke: PackedVector2Array in strokes:
		var fitted := PackedVector2Array()
		fitted.resize(stroke.size())
		for i: int in stroke.size():
			fitted[i] = stroke[i] * k + offset
		canvas.draw_polyline(fitted, color, width, true)
