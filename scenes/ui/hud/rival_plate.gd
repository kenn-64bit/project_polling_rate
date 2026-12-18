class_name RivalPlate
extends Control
## Rival nameplate: "RIVAL" + HP number over a thin red bar. The owner moves it
## above the rival's head every frame (anchor_to). When the rival takes damage
## the lost chunk flashes pale gold and then drains; a damage number ("-12")
## floats up beside the plate.

const DAMAGE_POOL: int = 6
const DRAIN_DELAY: float = 0.25
const DRAIN_TIME: float = 0.45

var u: float = 1.0:
	set(value):
		u = value
		_resize()
var max_hp: float = CombatRules.MAX_HP

var _hp: float = CombatRules.MAX_HP
## The bar's trailing value: drops to _hp after the flash.
var _trail: float = CombatRules.MAX_HP
var _flash: float = 0.0
var _drain_tween: Tween
var _numbers: Array[Label] = []
## Status tag shown under the plate ("" = none) and its colour.
var _status: String = ""
var _status_color: Color = Color.WHITE
var _next_number: int = 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	for i: int in DAMAGE_POOL:
		var l := Label.new()
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.visible = false
		l.top_level = true
		add_child(l)
		_numbers.append(l)
	_style_numbers()
	EventBus.wizard_hp_changed.connect(_on_hp_changed)
	EventBus.wizard_damaged.connect(_on_damaged)


func hp() -> float:
	return _hp


## Places the plate centred above `head` (screen point), clamped into `bounds`.
func anchor_to(head: Vector2, bounds: Rect2) -> void:
	var p := Vector2(head.x - size.x * 0.5, head.y - HudTheme.RIVAL_HEAD_GAP * u - size.y)
	p.x = clampf(p.x, bounds.position.x, bounds.end.x - size.x)
	p.y = clampf(p.y, bounds.position.y, bounds.end.y - size.y)
	if not p.is_equal_approx(position):
		position = p


## Shows the rival's most important status (BURNED, SHIELDED...) under the
## plate, from WizardState.display_statuses().
func set_statuses(statuses: Dictionary) -> void:
	var text: String = ""
	var color: Color = Color.WHITE
	for id: StringName in [WizardState.STAGGERED, WizardState.BURNED, WizardState.SOAKED, WizardState.SHIELDED]:
		if statuses.has(id):
			text = Palette.status_tag(id)
			color = Palette.status_color(id)
			break
	if text != _status:
		_status = text
		_status_color = color
		queue_redraw()


func status_text() -> String:
	return _status


func set_hp(value: float) -> void:
	_hp = value
	_trail = value
	queue_redraw()


func _on_hp_changed(side: int, value: float) -> void:
	if side != GameState.RIVAL:
		return
	var lost: bool = value < _hp
	_hp = maxf(value, 0.0)
	if not lost:
		_trail = _hp
		queue_redraw()
		return
	if _drain_tween:
		_drain_tween.kill()
	_drain_tween = create_tween()
	_drain_tween.tween_method(_set_flash, 1.0, 0.0, DRAIN_DELAY)
	_drain_tween.tween_method(_set_trail, _trail, _hp, DRAIN_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _on_damaged(side: int, amount: float, _reaction: StringName) -> void:
	if side == GameState.RIVAL and amount >= 0.5:
		show_damage(amount)


## Floats "-N" up from beside the plate.
func show_damage(amount: float) -> void:
	var l: Label = _numbers[_next_number]
	_next_number = (_next_number + 1) % _numbers.size()
	# ASCII minus: the fallback font may lack U+2212.
	l.text = "-%d" % roundi(amount)
	l.reset_size()
	# Design: the number's right edge 16 pt left of the plate, caps from the
	# plate's top + 5 pt.
	var start := global_position + Vector2(-16.0 * u - l.size.x, -3.0 * u)
	l.global_position = start
	l.modulate.a = 1.0
	l.visible = true
	var t := l.create_tween()
	t.set_parallel(true)
	t.tween_property(l, "global_position:y", start.y - HudTheme.DAMAGE_RISE * u, HudTheme.DAMAGE_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(l, "modulate:a", 0.0, HudTheme.DAMAGE_TIME * 0.5).set_delay(HudTheme.DAMAGE_TIME * 0.5)
	t.set_parallel(false)
	t.tween_callback(func() -> void: l.visible = false)


func _set_flash(v: float) -> void:
	_flash = v
	queue_redraw()


func _set_trail(v: float) -> void:
	_trail = v
	queue_redraw()


func _style_numbers() -> void:
	for l: Label in _numbers:
		l.add_theme_font_override("font", HudTheme.title_bold())
		l.add_theme_font_size_override("font_size", roundi(HudTheme.DAMAGE_FONT * u))
		l.add_theme_color_override("font_color", HudTheme.WHITE)
		l.add_theme_color_override("font_outline_color", HudTheme.DAMAGE_OUTLINE)
		l.add_theme_constant_override("outline_size", maxi(2, roundi(HudTheme.DAMAGE_OUTLINE_WIDTH * 2.0 * u)))


func _resize() -> void:
	size = Vector2(HudTheme.RIVAL_WIDTH, HudTheme.RIVAL_HEIGHT) * u
	if not _numbers.is_empty():
		_style_numbers()
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	HudTheme.draw_round_rect(self, r, HudTheme.RIVAL_BG, HudTheme.RIVAL_RADIUS * u)
	# Measured on the design: RIVAL / HP baseline 18 pt, bar 26..33 pt, pad 10.
	var pad: Vector2 = HudTheme.RIVAL_PAD * u
	var font: Font = HudTheme.title_font()
	var bold: Font = HudTheme.title_bold()
	var hp_size: int = roundi(HudTheme.RIVAL_HP_FONT * u)
	var label_size: int = roundi(HudTheme.RIVAL_LABEL_FONT * u)
	var inner_w: float = size.x - pad.x * 2.0
	draw_string(HudTheme.tracked(font, label_size, HudTheme.RIVAL_TRACKING), Vector2(pad.x, 18.0 * u), "RIVAL",
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, label_size, HudTheme.RIVAL_LABEL)
	draw_string(bold, Vector2(pad.x, 18.0 * u), str(maxi(ceili(_hp), 0)), HORIZONTAL_ALIGNMENT_RIGHT, inner_w, hp_size, HudTheme.WHITE)
	var bar := Rect2(Vector2(pad.x, 26.0 * u), Vector2(inner_w, HudTheme.RIVAL_BAR_HEIGHT * u))
	var radius: float = HudTheme.RIVAL_BAR_RADIUS * u
	HudTheme.draw_round_rect(self, bar, HudTheme.RIVAL_TRACK, radius)
	var trail_w: float = bar.size.x * clampf(_trail / max_hp, 0.0, 1.0)
	var fill_w: float = bar.size.x * clampf(_hp / max_hp, 0.0, 1.0)
	if trail_w > fill_w + 0.5:
		var chunk_color: Color = HudTheme.GAIN_FLASH.lerp(HudTheme.RIVAL_FILL.lightened(0.35), 1.0 - _flash)
		HudTheme.draw_round_rect(self, Rect2(bar.position, Vector2(trail_w, bar.size.y)), chunk_color, radius)
	if fill_w > 0.5:
		HudTheme.draw_round_rect(self, Rect2(bar.position, Vector2(fill_w, bar.size.y)), HudTheme.RIVAL_FILL, radius)
	# Status tag, hanging just under the plate.
	if _status != "":
		var fs: int = roundi(HudTheme.STATUS_TAG_FONT * u)
		var tag_font: Font = HudTheme.tracked(font, fs, 0.06)
		var w: float = HudTheme.text_width(tag_font, _status, fs) + 14.0 * u
		var h: float = tag_font.get_height(fs) + 4.0 * u
		var tag := Rect2(Vector2((size.x - w) * 0.5, size.y + 3.0 * u), Vector2(w, h))
		HudTheme.draw_round_rect(self, tag, HudTheme.STATUS_TAG_BG, h * 0.5)
		HudTheme.draw_text(self, tag_font, tag.position + Vector2(0.0, 2.0 * u), _status, fs, _status_color, w, HORIZONTAL_ALIGNMENT_CENTER)
