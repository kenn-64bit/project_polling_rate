class_name UiIcon
extends Control
## Small code-drawn icon (no image assets): play, wifi, gear, home, close,
## music, sfx, haptics, shield, hat, chat, refresh, back, star, sword, check,
## book, badge (rank shield with an A), mute, wizard_hat (cone + brim + band), houses (map picker).
## Drawn in a unit box scaled to the control's size, in `color`.

var kind: String = "":
	set(value):
		kind = value
		queue_redraw()
var color: Color = Color.WHITE:
	set(value):
		color = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _p(x: float, y: float) -> Vector2:
	var s: float = minf(size.x, size.y)
	return (size - Vector2.ONE * s) * 0.5 + Vector2(x, y) * s


func _w(v: float) -> float:
	return maxf(1.5, v * minf(size.x, size.y))


func _draw() -> void:
	var c: Color = color
	match kind:
		"play":
			draw_colored_polygon(PackedVector2Array([_p(0.22, 0.12), _p(0.88, 0.5), _p(0.22, 0.88)]), c)
		"wifi":
			for i: int in 3:
				var r: float = 0.18 + 0.17 * float(i)
				var center: Vector2 = _p(0.5, 0.86)
				draw_arc(center, r * minf(size.x, size.y), -PI * 0.78, -PI * 0.22, 14, c, _w(0.09), true)
			draw_circle(_p(0.5, 0.82), _w(0.07), c)
		"gear":
			var center: Vector2 = _p(0.5, 0.5)
			var s: float = minf(size.x, size.y)
			for i: int in 8:
				var a: float = TAU * float(i) / 8.0
				draw_line(center + Vector2.from_angle(a) * s * 0.26, center + Vector2.from_angle(a) * s * 0.46, c, _w(0.14))
			draw_circle(center, s * 0.3, c)
			draw_arc(center, s * 0.11, 0.0, TAU, 16, Color(0.3, 0.17, 0.08), _w(0.09), true)
		"home":
			draw_colored_polygon(PackedVector2Array([_p(0.5, 0.1), _p(0.92, 0.48), _p(0.08, 0.48)]), c)
			draw_rect(Rect2(_p(0.2, 0.46), _p(0.8, 0.9) - _p(0.2, 0.46)), c)
			draw_rect(Rect2(_p(0.42, 0.62), _p(0.58, 0.9) - _p(0.42, 0.62)), Color(0.3, 0.17, 0.08))
		"close":
			draw_line(_p(0.2, 0.2), _p(0.8, 0.8), c, _w(0.16), true)
			draw_line(_p(0.8, 0.2), _p(0.2, 0.8), c, _w(0.16), true)
		"music":
			draw_line(_p(0.42, 0.75), _p(0.42, 0.15), c, _w(0.1))
			draw_line(_p(0.42, 0.15), _p(0.8, 0.08), c, _w(0.1))
			draw_line(_p(0.8, 0.08), _p(0.8, 0.65), c, _w(0.1))
			draw_circle(_p(0.32, 0.77), _w(0.13), c)
			draw_circle(_p(0.7, 0.67), _w(0.13), c)
		"sfx":
			draw_colored_polygon(PackedVector2Array([_p(0.1, 0.38), _p(0.3, 0.38), _p(0.55, 0.15), _p(0.55, 0.85), _p(0.3, 0.62), _p(0.1, 0.62)]), c)
			draw_arc(_p(0.55, 0.5), _w(0.22), -0.9, 0.9, 8, c, _w(0.08), true)
			draw_arc(_p(0.55, 0.5), _w(0.38), -0.9, 0.9, 10, c, _w(0.08), true)
		"haptics":
			draw_rect(Rect2(_p(0.33, 0.12), _p(0.67, 0.88) - _p(0.33, 0.12)), c, false, _w(0.09))
			for x: float in [0.14, 0.86]:
				draw_line(_p(x, 0.32), _p(x, 0.68), c, _w(0.08))
		"shield":
			draw_colored_polygon(PackedVector2Array([_p(0.5, 0.06), _p(0.9, 0.2), _p(0.84, 0.58), _p(0.5, 0.94), _p(0.16, 0.58), _p(0.1, 0.2)]), c)
		"hat":
			draw_colored_polygon(PackedVector2Array([_p(0.2, 0.78), _p(0.52, 0.08), _p(0.66, 0.2), _p(0.6, 0.3), _p(0.8, 0.78)]), c)
			draw_rect(Rect2(_p(0.05, 0.74), _p(0.95, 0.88) - _p(0.05, 0.74)), c)
		"chat":
			draw_rect(Rect2(_p(0.1, 0.18), _p(0.9, 0.7) - _p(0.1, 0.18)), c)
			draw_colored_polygon(PackedVector2Array([_p(0.25, 0.68), _p(0.48, 0.68), _p(0.22, 0.9)]), c)
		"refresh":
			draw_arc(_p(0.5, 0.5), _w(0.32), 0.4, TAU - 0.5, 18, c, _w(0.1), true)
			draw_colored_polygon(PackedVector2Array([_p(0.86, 0.22), _p(0.88, 0.52), _p(0.6, 0.42)]), c)
		"back":
			draw_line(_p(0.7, 0.15), _p(0.3, 0.5), c, _w(0.14), true)
			draw_line(_p(0.3, 0.5), _p(0.7, 0.85), c, _w(0.14), true)
		"forward":
			draw_line(_p(0.3, 0.15), _p(0.7, 0.5), c, _w(0.14), true)
			draw_line(_p(0.7, 0.5), _p(0.3, 0.85), c, _w(0.14), true)
		"star":
			var pts := PackedVector2Array()
			for i: int in 10:
				var r: float = 0.46 if i % 2 == 0 else 0.2
				pts.append(_p(0.5, 0.54) + Vector2.from_angle(-PI * 0.5 + TAU * float(i) / 10.0) * r * minf(size.x, size.y))
			draw_colored_polygon(pts, c)
		"sword":
			draw_line(_p(0.2, 0.8), _p(0.82, 0.18), c, _w(0.12), true)
			draw_line(_p(0.18, 0.56), _p(0.44, 0.82), c, _w(0.1), true)
		"book":
			draw_rect(Rect2(_p(0.18, 0.1), _p(0.82, 0.78) - _p(0.18, 0.1)), c)
			draw_rect(Rect2(_p(0.18, 0.74), _p(0.82, 0.92) - _p(0.18, 0.74)), c.darkened(0.15))
			for y: float in [0.3, 0.46]:
				draw_line(_p(0.3, y), _p(0.56, y), Color(0.3, 0.17, 0.08), _w(0.07))
			draw_colored_polygon(PackedVector2Array([_p(0.62, 0.1), _p(0.76, 0.1), _p(0.76, 0.36), _p(0.69, 0.3), _p(0.62, 0.36)]), Color("#d0453a"))
		"badge":
			var shield := PackedVector2Array([_p(0.5, 0.04), _p(0.94, 0.18), _p(0.9, 0.56), _p(0.5, 0.96), _p(0.1, 0.56), _p(0.06, 0.18)])
			draw_colored_polygon(shield, Color("#9a6a1c"))
			var inner := PackedVector2Array([_p(0.5, 0.13), _p(0.84, 0.24), _p(0.8, 0.54), _p(0.5, 0.86), _p(0.2, 0.54), _p(0.16, 0.24)])
			draw_colored_polygon(inner, c)
			var ink := Color("#5a3319")
			draw_line(_p(0.34, 0.7), _p(0.5, 0.26), ink, _w(0.09), true)
			draw_line(_p(0.5, 0.26), _p(0.66, 0.7), ink, _w(0.09), true)
			draw_line(_p(0.4, 0.55), _p(0.6, 0.55), ink, _w(0.08), true)
		"mute":
			draw_colored_polygon(PackedVector2Array([_p(0.06, 0.38), _p(0.24, 0.38), _p(0.46, 0.16), _p(0.46, 0.84), _p(0.24, 0.62), _p(0.06, 0.62)]), c)
			draw_line(_p(0.6, 0.38), _p(0.86, 0.62), c, _w(0.09), true)
			draw_line(_p(0.86, 0.38), _p(0.6, 0.62), c, _w(0.09), true)
		"wizard_hat":
			# Tier hat: cone + brim in `color`, gold band.
			var brim := PackedVector2Array()
			for i: int in 25:
				var a: float = TAU * float(i) / 24.0
				brim.append(_p(0.5, 0.8) + Vector2(cos(a) * 0.46, sin(a) * 0.14) * minf(size.x, size.y))
			draw_colored_polygon(brim, c.darkened(0.2))
			draw_colored_polygon(PackedVector2Array([_p(0.2, 0.8), _p(0.5, 0.04), _p(0.8, 0.8)]), c)
			draw_arc(_p(0.5, 0.38), 0.42 * minf(size.x, size.y), PI * 0.3, PI * 0.7, 14, Color("#f0a93a"), _w(0.08), true)
		"houses":
			# Map picker (PS1 home menu, 01_home.png): a red and a blue house side by side.
			for h: Array in [[0.04, Color("#d8564a")], [0.5, Color("#4a78c8")]]:
				var x: float = h[0]
				draw_colored_polygon(PackedVector2Array([_p(x + 0.23, 0.2), _p(x + 0.46, 0.46), _p(x, 0.46)]), (h[1] as Color))
				draw_rect(Rect2(_p(x + 0.04, 0.44), _p(x + 0.42, 0.9) - _p(x + 0.04, 0.44)), Color("#f4ead8"))
				draw_rect(Rect2(_p(x + 0.16, 0.62), _p(x + 0.3, 0.9) - _p(x + 0.16, 0.62)), (h[1] as Color).darkened(0.25))
		"check":
			draw_line(_p(0.15, 0.55), _p(0.4, 0.8), c, _w(0.14), true)
			draw_line(_p(0.4, 0.8), _p(0.85, 0.22), c, _w(0.14), true)
