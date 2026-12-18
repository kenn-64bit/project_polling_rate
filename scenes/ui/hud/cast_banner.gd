class_name CastBanner
extends Control
## Pill banner in the arena: the spell name on a cast ("WATER BOLT"), or a short
## notice (Staggered!, BACKFIRE!, Casting locked). Pops in and fades after about
## a second. The owner sets `u` and `center` (screen point of the pill's centre).

var u: float = 1.0
var center: Vector2 = Vector2.ZERO:
	set(value):
		center = value
		_place()

var _text: String = ""
var _text_color: Color = HudTheme.CAST_TEXT
var _bg: Color = HudTheme.CAST_BG
var _tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0
	visible = false


func text() -> String:
	return _text if visible else ""


## Spell name pill.
func show_cast(title: String) -> void:
	_show(title, HudTheme.CAST_TEXT, HudTheme.CAST_BG, HudTheme.CAST_HOLD)


## Status notice. hold <= 0 keeps it until clear().
func show_notice(message: String, color: Color, hold: float = 1.0) -> void:
	_show(message, color, HudTheme.WARN_BG, hold)


func clear() -> void:
	if _tween:
		_tween.kill()
	visible = false
	modulate.a = 0.0


func _show(message: String, color: Color, bg: Color, hold: float) -> void:
	_text = message
	_text_color = color
	_bg = bg
	_place()
	visible = true
	modulate.a = 1.0
	scale = Vector2.ONE * 0.6
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if hold > 0.0:
		_tween.tween_interval(hold)
		_tween.tween_property(self, "modulate:a", 0.0, 0.3)
		_tween.tween_callback(func() -> void: visible = false)


func _font_size() -> int:
	return roundi(HudTheme.CAST_FONT * u)


func _font() -> Font:
	return HudTheme.tracked(HudTheme.title_font(), _font_size(), HudTheme.CAST_TRACKING)


func _place() -> void:
	var font: Font = _font()
	var pad: Vector2 = HudTheme.CAST_PAD * u
	size = Vector2(HudTheme.text_width(font, _text, _font_size()), font.get_height(_font_size())) + pad * 2.0
	position = center - size * 0.5
	pivot_offset = size * 0.5
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	HudTheme.draw_round_rect(self, r, _bg, size.y * 0.5)
	var pad: Vector2 = HudTheme.CAST_PAD * u
	HudTheme.draw_text(self, _font(), Vector2(0.0, pad.y), _text, _font_size(), _text_color,
		size.x, HORIZONTAL_ALIGNMENT_CENTER)
