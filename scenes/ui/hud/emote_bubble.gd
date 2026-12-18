class_name EmoteBubble
extends Control
## Emote bubble: a white rounded square with a face and a tail. The player's
## (72 pt) sits above their wizard's head with the tail pointing down; the
## rival's (64 pt) sits beside their head with the tail pointing at it. The
## owner calls anchor_to(head) every frame.
##
## Animation (2.6 s, each keyframe segment eased with cubic-bezier(.2,.9,.3,1.2),
## transform origin at the tail):
##   0%: scale 0.2, y +14, opacity 0 | 12%: scale 1.18, opacity 1 | 20%: 0.94
##   28%: 1.0 | 80%: hold | 100%: y -18, scale 0.9, opacity 0
##   face wiggle: -9 deg (38%), +8 (46%), -4 (54%), 0 (62%)
## A new emote replaces the current one at once.

enum Tail { DOWN, LEFT }

const SCALE_KEYS: Array[Vector2] = [Vector2(0.0, 0.2), Vector2(0.12, 1.18), Vector2(0.2, 0.94), Vector2(0.28, 1.0), Vector2(0.8, 1.0), Vector2(1.0, 0.9)]
const Y_KEYS: Array[Vector2] = [Vector2(0.0, 14.0), Vector2(0.12, 0.0), Vector2(0.8, 0.0), Vector2(1.0, -18.0)]
const ALPHA_KEYS: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(0.12, 1.0), Vector2(0.8, 1.0), Vector2(1.0, 0.0)]
const WIGGLE_KEYS: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(0.3, 0.0), Vector2(0.38, -9.0), Vector2(0.46, 8.0), Vector2(0.54, -4.0), Vector2(0.62, 0.0), Vector2(1.0, 0.0)]
## cubic-bezier(.2,.9,.3,1.2)
const EASE: Vector4 = Vector4(0.2, 0.9, 0.3, 1.2)

var u: float = 1.0:
	set(value):
		u = value
		_resize()
## Bubble side in points (HudTheme.BUBBLE_MINE or BUBBLE_RIVAL).
var bubble_pt: float = HudTheme.BUBBLE_MINE:
	set(value):
		bubble_pt = value
		_resize()
var tail: Tail = Tail.DOWN:
	set(value):
		tail = value
		_resize()

var emote: StringName = &""
var _face: TextureRect
var _tween: Tween
var _anchor := Vector2.ZERO
var _rise: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_face = TextureRect.new()
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	add_child(_face)


func is_showing() -> bool:
	return visible


func play(p_emote: StringName) -> void:
	emote = p_emote
	_face.texture = HudTheme.face(p_emote)
	visible = true
	if _tween:
		_tween.kill()
	_set_progress(0.0)
	_tween = create_tween()
	_tween.tween_method(_set_progress, 0.0, 1.0, HudTheme.BUBBLE_TIME)
	_tween.tween_callback(func() -> void: visible = false)


func stop() -> void:
	if _tween:
		_tween.kill()
	visible = false


## Puts the tail's tip on `head` (screen point).
func anchor_to(head: Vector2) -> void:
	_anchor = head
	_place()


func _bubble_px() -> float:
	return bubble_pt * u


func _resize() -> void:
	var b: float = _bubble_px()
	var t: float = HudTheme.BUBBLE_TAIL * u
	size = Vector2(b, b + t) if tail == Tail.DOWN else Vector2(b + t, b)
	var face: float = b * HudTheme.BUBBLE_FACE_SHARE
	var body_origin := Vector2(0.0, 0.0) if tail == Tail.DOWN else Vector2(t, 0.0)
	_face.size = Vector2.ONE * face
	_face.position = body_origin + Vector2.ONE * (b - face) * 0.5
	_face.pivot_offset = _face.size * 0.5
	pivot_offset = Vector2(b * 0.5, b + t) if tail == Tail.DOWN else Vector2(0.0, b * 0.5)
	_place()
	queue_redraw()


func _place() -> void:
	position = _anchor - pivot_offset + Vector2(0.0, _rise * u)


func _set_progress(t: float) -> void:
	scale = Vector2.ONE * _sample(SCALE_KEYS, t)
	modulate.a = _sample(ALPHA_KEYS, t)
	_rise = _sample(Y_KEYS, t)
	_face.rotation = deg_to_rad(_sample(WIGGLE_KEYS, t))
	_place()


## Keyframe value at t, each segment eased with EASE.
static func _sample(keys: Array[Vector2], t: float) -> float:
	if t <= keys[0].x:
		return keys[0].y
	for i: int in range(1, keys.size()):
		if t <= keys[i].x:
			var a: Vector2 = keys[i - 1]
			var b: Vector2 = keys[i]
			var local: float = (t - a.x) / maxf(b.x - a.x, 1e-6)
			return lerpf(a.y, b.y, bezier_ease(local))
	return keys[keys.size() - 1].y


## CSS cubic-bezier(EASE) timing function: progress for time x in [0, 1].
static func bezier_ease(x: float) -> float:
	if x <= 0.0:
		return 0.0
	if x >= 1.0:
		return 1.0
	# Solve bezier_x(s) = x for s (Newton, then bisection fallback).
	var s: float = x
	for i: int in 6:
		var dx: float = _bezier(s, EASE.x, EASE.z) - x
		var d: float = _bezier_slope(s, EASE.x, EASE.z)
		if absf(dx) < 1e-5:
			break
		if absf(d) < 1e-6:
			break
		s = clampf(s - dx / d, 0.0, 1.0)
	return _bezier(s, EASE.y, EASE.w)


static func _bezier(s: float, p1: float, p2: float) -> float:
	var inv: float = 1.0 - s
	return 3.0 * inv * inv * s * p1 + 3.0 * inv * s * s * p2 + s * s * s


static func _bezier_slope(s: float, p1: float, p2: float) -> float:
	var inv: float = 1.0 - s
	return 3.0 * inv * inv * p1 + 6.0 * inv * s * (p2 - p1) + 3.0 * s * s * (1.0 - p2)


func _draw() -> void:
	var b: float = _bubble_px()
	var t: float = HudTheme.BUBBLE_TAIL * u
	var body := Rect2(Vector2.ZERO if tail == Tail.DOWN else Vector2(t, 0.0), Vector2.ONE * b)
	var shadow := body
	shadow.position += Vector2(0.0, 3.0 * u)
	HudTheme.draw_round_rect(self, shadow, Color(0.0, 0.0, 0.0, 0.18), HudTheme.BUBBLE_RADIUS * u * b / (HudTheme.BUBBLE_MINE * u))
	var radius: float = HudTheme.BUBBLE_RADIUS * u * b / (HudTheme.BUBBLE_MINE * u)
	HudTheme.draw_round_rect(self, body, HudTheme.WHITE, radius)
	if tail == Tail.DOWN:
		draw_colored_polygon(PackedVector2Array([Vector2(b * 0.5 - t * 0.8, b - 1.0), Vector2(b * 0.5 + t * 0.8, b - 1.0), Vector2(b * 0.5, b + t)]), HudTheme.WHITE)
	else:
		draw_colored_polygon(PackedVector2Array([Vector2(t + 1.0, b * 0.5 - t * 0.8), Vector2(t + 1.0, b * 0.5 + t * 0.8), Vector2(0.0, b * 0.5)]), HudTheme.WHITE)
