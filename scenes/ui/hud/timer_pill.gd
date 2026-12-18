class_name TimerPill
extends Control
## Match clock pill under the pause button: stopwatch icon + "2:28". The time
## pulses gold in Overdrive and red in Overtime; the Tiebreaker shows "TIE".
## Right-aligned: the owner sets `right_edge` (its x) and `position.y`.

var u: float = 1.0:
	set(value):
		u = value
		_resize()
var right_edge: float = 0.0:
	set(value):
		right_edge = value
		_resize()

var _text: String = "3:00"
var _color: Color = HudTheme.WHITE
var _phase: int = MatchTimer.Phase.PRE_MATCH
var _pulse: float = 0.0
var _pulse_tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	EventBus.match_phase_changed.connect(_on_phase_changed)


func bind_timer(timer: MatchTimer) -> void:
	timer.time_changed.connect(_on_time_changed)
	_on_time_changed(timer.seconds_left)


func text() -> String:
	return _text


func _on_time_changed(seconds_left: float) -> void:
	if _phase == MatchTimer.Phase.TIEBREAKER:
		return
	var whole: int = ceili(maxf(seconds_left, 0.0))
	var t: String = "%d:%02d" % [whole / 60, whole % 60]
	if t != _text:
		_text = t
		_resize()


func _on_phase_changed(phase: int) -> void:
	_phase = phase
	if _pulse_tween:
		_pulse_tween.kill()
	_pulse = 0.0
	match phase:
		MatchTimer.Phase.OVERDRIVE:
			_start_pulse(HudTheme.TIMER_OVERDRIVE, 0.5)
		MatchTimer.Phase.OVERTIME:
			_start_pulse(HudTheme.TIMER_OVERTIME, 0.35)
		MatchTimer.Phase.TIEBREAKER:
			_text = "TIE"
			_start_pulse(HudTheme.TIMER_OVERTIME, 0.2)
		_:
			_color = HudTheme.WHITE
	_resize()


func _start_pulse(color: Color, half_period: float) -> void:
	_color = color
	_pulse_tween = create_tween().set_loops()
	_pulse_tween.tween_method(_set_pulse, 0.0, 1.0, half_period).set_trans(Tween.TRANS_SINE)
	_pulse_tween.tween_method(_set_pulse, 1.0, 0.0, half_period).set_trans(Tween.TRANS_SINE)


func _set_pulse(v: float) -> void:
	_pulse = v
	queue_redraw()


func _font_size() -> int:
	return roundi(HudTheme.TIMER_FONT * u)


func _resize() -> void:
	var font: Font = HudTheme.title_font()
	var w: float = (HudTheme.TIMER_PAD_X * 2.0 + HudTheme.TIMER_ICON_SIZE + 6.0) * u \
		+ HudTheme.text_width(font, _text, _font_size())
	size = Vector2(w, HudTheme.TIMER_HEIGHT * u)
	position.x = right_edge - size.x
	pivot_offset = size * 0.5
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	HudTheme.draw_round_rect(self, r, HudTheme.TIMER_BG, HudTheme.TIMER_RADIUS * u)
	# Stopwatch: a ring, a crown and one hand.
	var icon: float = HudTheme.TIMER_ICON_SIZE * u
	var c := Vector2(HudTheme.TIMER_PAD_X * u + icon * 0.5, size.y * 0.5 + icon * 0.06)
	var radius: float = icon * 0.42
	draw_arc(c, radius, 0.0, TAU, 24, HudTheme.TIMER_ICON, maxf(1.5, 2.0 * u), true)
	draw_line(c + Vector2(0.0, -radius), c + Vector2(0.0, -radius - icon * 0.14), HudTheme.TIMER_ICON, maxf(1.5, 2.0 * u), true)
	draw_line(c + Vector2(-icon * 0.12, -radius - icon * 0.16), c + Vector2(icon * 0.12, -radius - icon * 0.16), HudTheme.TIMER_ICON, maxf(1.5, 2.0 * u), true)
	draw_line(c, c + Vector2(radius * 0.45, -radius * 0.45), HudTheme.TIMER_ICON, maxf(1.5, 2.0 * u), true)
	var font: Font = HudTheme.title_font()
	var fs: int = roundi(float(_font_size()) * (1.0 + 0.12 * _pulse))
	var text_x: float = (HudTheme.TIMER_PAD_X + 6.0) * u + icon
	var line_h: float = font.get_height(fs)
	HudTheme.draw_text(self, font, Vector2(text_x, (size.y - line_h) * 0.5), _text, fs, _color)
