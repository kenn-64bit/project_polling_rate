class_name HudPauseButton
extends Button
## Top-right pause button: 44 pt rounded square, translucent dark green, two
## white bars. Drawn in code; set `u` (pixels per point) to size it.

var u: float = 1.0:
	set(value):
		u = value
		custom_minimum_size = Vector2.ONE * HudTheme.PAUSE_SIZE * u
		size = custom_minimum_size
		queue_redraw()


func _init() -> void:
	flat = true
	focus_mode = Control.FOCUS_NONE
	tooltip_text = "Pause"
	mouse_filter = Control.MOUSE_FILTER_STOP
	for state: String in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	pressed.connect(func() -> void: EventBus.ui_clicked.emit())


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg: Color = HudTheme.PAUSE_BG
	if is_pressed() or button_pressed:
		bg = bg.lightened(0.15)
	HudTheme.draw_round_rect(self, r, bg, HudTheme.PAUSE_RADIUS * u)
	UiKit.draw_gloss(self, r, HudTheme.PAUSE_RADIUS * u, u, is_pressed())
	var bar: Vector2 = HudTheme.PAUSE_BAR * u
	var gap: float = HudTheme.PAUSE_GAP * u
	var left: float = (size.x - bar.x * 2.0 - gap) * 0.5
	var top: float = (size.y - bar.y) * 0.5
	for i: int in 2:
		var bar_rect := Rect2(Vector2(left + float(i) * (bar.x + gap), top), bar)
		HudTheme.draw_round_rect(self, bar_rect, HudTheme.WHITE, bar.x * 0.35)
