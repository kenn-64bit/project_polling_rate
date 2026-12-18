class_name IdleHint
extends Control
## Faint idle hint in the middle of the arena: a dashed circle and
## "Draw a rune anywhere". The owner hides it while drawing or while the
## player's emote bubble shows.

var u: float = 1.0:
	set(value):
		u = value
		var font: Font = HudTheme.title_font()
		var d: float = HudTheme.HINT_CIRCLE * u
		size = Vector2(maxf(d, HudTheme.text_width(font, TEXT, _font_size())), d + 10.0 * u + font.get_height(_font_size()))
		queue_redraw()

const TEXT: String = "Draw a rune anywhere"

## Countdown number drawn inside the circle (0 = none).
var count: int = 0:
	set(value):
		count = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _font_size() -> int:
	return roundi(HudTheme.HINT_FONT * u)


## Centres the circle on `p`.
func center_on(p: Vector2) -> void:
	position = Vector2(p.x - size.x * 0.5, p.y - HudTheme.HINT_CIRCLE * u * 0.5)


func _draw() -> void:
	var d: float = HudTheme.HINT_CIRCLE * u
	var c := Vector2(size.x * 0.5, d * 0.5)
	var pts := PackedVector2Array()
	for i: int in 64:
		pts.append(c + Vector2.from_angle(TAU * float(i) / 64.0) * (d * 0.5 - 2.0 * u))
	HudTheme.draw_dashed(self, pts, HudTheme.HINT_COLOR, 3.0 * u, 10.0 * u, 8.0 * u)
	if count > 0:
		var font: Font = HudTheme.title_font()
		var fs: int = roundi(HudTheme.HINT_COUNT_FONT * u)
		HudTheme.draw_text(self, font, Vector2(0.0, c.y - font.get_height(fs) * 0.5), str(count), fs,
			HudTheme.HINT_COUNT_COLOR, size.x, HORIZONTAL_ALIGNMENT_CENTER)
	HudTheme.draw_text(self, HudTheme.title_font(), Vector2(0.0, d + 10.0 * u), TEXT, _font_size(), HudTheme.HINT_TEXT,
		size.x, HORIZONTAL_ALIGNMENT_CENTER)
