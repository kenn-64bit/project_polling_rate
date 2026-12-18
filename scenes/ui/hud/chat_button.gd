class_name ChatButton
extends Button
## Round chat (emote) button on the player banner: dark brown circle, gold-brown
## inset ring (brighter and thicker while the emote panel is open), white
## speech bubble with three dots.

var u: float = 1.0:
	set(value):
		u = value
		custom_minimum_size = Vector2.ONE * HudTheme.CHAT_SIZE * u
		size = custom_minimum_size
		queue_redraw()
var open: bool = false:
	set(value):
		open = value
		queue_redraw()


func _init() -> void:
	flat = true
	focus_mode = Control.FOCUS_NONE
	tooltip_text = "Emotes"
	mouse_filter = Control.MOUSE_FILTER_STOP
	for state: String in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	pressed.connect(func() -> void: EventBus.ui_clicked.emit())


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var radius: float = size.x * 0.5
	draw_circle(c + Vector2(0.0, 2.5 * u), radius, Color(0.0, 0.0, 0.0, 0.22))
	draw_circle(c, radius, HudTheme.CHAT_BG)
	UiKit.draw_gloss(self, Rect2(Vector2.ZERO, size), radius, u, is_pressed())
	var ring: float = (3.0 if open else 2.0) * u
	draw_arc(c, radius - ring * 0.5, 0.0, TAU, 40, HudTheme.CHAT_RING_OPEN if open else HudTheme.CHAT_RING, ring, true)
	# Speech bubble: rounded body + tail, three dots.
	var body := Rect2(c + Vector2(-11.0, -9.0) * u, Vector2(22.0, 15.0) * u)
	HudTheme.draw_round_rect(self, body, HudTheme.WHITE, 6.0 * u)
	draw_colored_polygon(PackedVector2Array([
		body.position + Vector2(5.0, body.size.y / u - 1.0) * u,
		body.position + Vector2(11.0, body.size.y / u - 1.0) * u,
		body.position + Vector2(4.0, body.size.y / u + 5.0) * u]), HudTheme.WHITE)
	for i: int in 3:
		draw_circle(body.get_center() + Vector2(float(i - 1) * 5.5, 0.0) * u, 1.6 * u, HudTheme.CHAT_BG)
