class_name DuelIntro
extends Control
## Pre-duel intro during the 3-2-1 countdown (design 08): the arena dimmed, the
## two portraits (you in blue, the rival in red) with "VS" between them, names
## and a line under each, "DUEL STARTS IN" over a brown countdown disc, and a
## docked cloth TIP banner at the bottom. The HUD hides meanwhile (DuelHud).
## Fades out when the duel starts. Positions are the design's points.

const TIPS: Array[String] = [
	"When the screen edge glows red, trace a circle to shield.",
	"Draw each rune in ONE stroke: it casts the moment you lift.",
	"Raise Aegis (O) just before a hit for a Perfect Parry.",
	"Lightning on a Soaked rival deals +40% (Conduct).",
	"Earth on a Burned rival shatters for bonus damage.",
	"Casting the same rune again and again weakens it (Echo).",
	"Stay out of the red: at Overload your next spell backfires.",
]
const DIM: Color = Color(0.0, 0.0, 0.0, 0.52)
const PORTRAIT: float = 108.0
const LEFT_X: float = 93.5
const RIGHT_X: float = 296.5
const ROW_Y: float = 282.0
const DISC_Y: float = 546.5
const DISC: float = 106.0
const TIP_POLE: float = 712.0
const YOU_BG: Color = Color("#2f63e0")
const YOU_HAT: Color = Color("#2a3aa6")
const RIVAL_BG: Color = Color("#e24c4c")
const RIVAL_HAT: Color = Color("#8f2f2f")

var u: float = 1.0:
	set(value):
		u = value
		queue_redraw()
## Kept for callers; the layout follows the design points.
var row_y: float = 0.0
var tip_y: float = 0.0
var rival_name: String = "Rival"
var rival_line: String = ""
var you_line: String = ""
var count: int = 3:
	set(value):
		count = value
		queue_redraw()
var bottom_inset: float = 0.0

var _tip: String = ""
var _tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip = TIPS[randi() % TIPS.size()]


func tip() -> String:
	return _tip


func show_intro() -> void:
	if _tween:
		_tween.kill()
	visible = true
	modulate.a = 1.0
	queue_redraw()


func hide_intro() -> void:
	if not visible:
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 0.0, 0.35)
	_tween.tween_callback(func() -> void: visible = false)


func is_showing() -> bool:
	return visible and modulate.a > 0.01


## Design point -> pixels (the 390 pt column centred).
func _p(x: float, y: float) -> Vector2:
	return Vector2((size.x - HudTheme.REFERENCE_SIZE.x * u) * 0.5 + x * u, (size.y - HudTheme.REFERENCE_SIZE.y * u) * 0.5 + y * u)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), DIM)
	var bold: Font = HudTheme.title_bold()
	_portrait(_p(LEFT_X, ROW_Y), YOU_BG, YOU_HAT, "You", you_line)
	_portrait(_p(RIGHT_X, ROW_Y), RIVAL_BG, RIVAL_HAT, rival_name, rival_line)
	_shadowed(bold, "VS", Vector2(0.0, _p(0.0, 326.0).y), 46, HudTheme.GOLD_BUTTON, size.x, 3.0)
	# DUEL STARTS IN + countdown disc.
	var fs: int = roundi(13.0 * u)
	draw_string(HudTheme.tracked(bold, fs, 0.1), Vector2(0.0, _p(0.0, 484.0).y), "DUEL STARTS IN", HORIZONTAL_ALIGNMENT_CENTER,
		size.x, fs, HudTheme.LABEL)
	var c: Vector2 = _p(195.0, DISC_Y)
	var r: float = DISC * u * 0.5
	draw_circle(c, r, HudTheme.OUTLINE)
	draw_circle(c, r - 3.0 * u, Color("#6b3d22"))
	var ring := PackedVector2Array()
	for i: int in 73:
		ring.append(c + Vector2.from_angle(TAU * float(i) / 72.0) * (r - 9.0 * u))
	HudTheme.draw_dashed(self, ring, Color("#e8b98a"), 2.0 * u, 5.0 * u, 4.0 * u, false)
	if count > 0:
		var ns: int = roundi(48.0 * u)
		var asc: float = bold.get_ascent(ns)
		draw_string(bold, Vector2(c.x - size.x * 0.5, c.y + asc * 0.36), str(count), HORIZONTAL_ALIGNMENT_CENTER, size.x, ns, HudTheme.CREAM)
	_draw_tip()


func _portrait(c: Vector2, bg: Color, hat: Color, name_text: String, line: String) -> void:
	var r: float = PORTRAIT * u * 0.5
	draw_circle(c + Vector2(0.0, 5.0 * u), r + 6.0 * u, Color(0.0, 0.0, 0.0, 0.18))
	draw_circle(c, r + 6.0 * u, HudTheme.OUTLINE)
	draw_circle(c, r + 3.5 * u, Color("#e8a93a"))
	draw_circle(c, r, bg)
	# Hat: brim ellipse, cone, gold band.
	var brim_c := c + Vector2(0.0, r * 0.28)
	var brim := PackedVector2Array()
	for i: int in 33:
		var a: float = TAU * float(i) / 32.0
		brim.append(brim_c + Vector2(cos(a) * r * 0.5, sin(a) * r * 0.14))
	draw_colored_polygon(brim, hat.darkened(0.15))
	draw_colored_polygon(PackedVector2Array([brim_c + Vector2(-r * 0.36, -r * 0.02), c + Vector2(r * 0.02, -r * 0.48),
		c + Vector2(r * 0.14, -r * 0.36), brim_c + Vector2(r * 0.36, -r * 0.02)]), hat)
	draw_arc(brim_c + Vector2(0.0, -r * 0.62), r * 0.6, PI * 0.33, PI * 0.67, 16, Color("#f0a93a"), 3.0 * u, true)
	var bold: Font = HudTheme.title_bold()
	var width: float = 180.0 * u
	_shadowed(bold, name_text, Vector2(c.x - width * 0.5, _p(0.0, 363.5).y), 18, HudTheme.WHITE, width, 2.0)
	draw_string(HudTheme.body_font(), Vector2(c.x - width * 0.5, _p(0.0, 382.5).y), line, HORIZONTAL_ALIGNMENT_CENTER, width,
		roundi(13.0 * u), Color("#e8dcc8"))


## Bold text with a dark drop and outline (baseline at pos.y).
func _shadowed(f: Font, text: String, pos: Vector2, size_pt: int, color: Color, width: float, drop: float) -> void:
	var fs: int = roundi(size_pt * u)
	var outline: int = roundi(size_pt * u * 0.14)
	draw_string_outline(f, pos + Vector2(0.0, drop * u), text, HORIZONTAL_ALIGNMENT_CENTER, width, fs, outline, HudTheme.OUTLINE)
	draw_string(f, pos + Vector2(0.0, drop * u), text, HORIZONTAL_ALIGNMENT_CENTER, width, fs, HudTheme.OUTLINE)
	draw_string_outline(f, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, fs, outline, HudTheme.OUTLINE)
	draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, fs, color)


## Docked cloth banner with TIP and the tip text (two centred lines).
func _draw_tip() -> void:
	var top: float = minf(_p(0.0, TIP_POLE).y, size.y - 132.0 * u - bottom_inset) - HudTheme.FINIAL_RISE * u
	draw_set_transform(Vector2(0.0, top))
	UiKit.draw_cloth(self, Vector2(size.x, size.y - top), u, true, bottom_inset)
	draw_set_transform(Vector2.ZERO)
	var bold: Font = HudTheme.title_bold()
	var fs: int = roundi(13.0 * u)
	draw_string(HudTheme.tracked(bold, fs, 0.04), Vector2(0.0, top + 50.0 * u), "TIP", HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, HudTheme.LABEL)
	var body: Font = HudTheme.body_font()
	var bs: int = roundi(15.0 * u)
	var width: float = minf(318.0 * u, size.x - 40.0 * u)
	var lines: PackedStringArray = _wrap(body, _tip, bs, width)
	for i: int in lines.size():
		draw_string(body, Vector2(0.0, top + (79.5 + 21.0 * float(i)) * u), lines[i], HORIZONTAL_ALIGNMENT_CENTER, size.x, bs, HudTheme.CREAM)


static func _wrap(f: Font, text: String, fs: int, width: float) -> PackedStringArray:
	var out := PackedStringArray()
	var line: String = ""
	for word: String in text.split(" "):
		var test: String = word if line == "" else line + " " + word
		if line != "" and f.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x > width:
			out.append(line)
			line = word
		else:
			line = test
	if line != "":
		out.append(line)
	return out
