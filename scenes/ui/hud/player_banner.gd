class_name PlayerBanner
extends Control
## The player's panel: a brown cloth banner hanging from a wooden flag pole,
## docked to the bottom edge. Left to right: chat (emote) button, a dashed
## divider, the portrait, and the stats column (YOU + HP, a 20 pt segmented HP
## bar, STABILITY + zone pill, an 8 pt stability bar with the zone ticks).
## Everything except the chat button is drawn here.
##
## The owner sets `u` (pixels per point), `bottom_inset` (safe area) and the
## width; the banner computes its height and sits on the bottom edge.

signal chat_pressed()

const HP_EASE: float = 0.25
const GAIN_FLASH_TIME: float = 0.45

var u: float = 1.0:
	set(value):
		u = value
		_layout()
var bottom_inset: float = 0.0:
	set(value):
		bottom_inset = value
		_layout()
var max_hp: float = CombatRules.MAX_HP

var chat: ChatButton
var _hp: float = CombatRules.MAX_HP
var _shown_hp: float = CombatRules.MAX_HP
var _stability: float = 0.0
var _zone: int = StabilitySystem.Zone.FOCUSED
## Stability gain being flashed: from _flash_from to the current value.
var _flash_from: float = 0.0
var _flash: float = 0.0
var _hp_tween: Tween
var _flash_tween: Tween
var _phase: int = MatchTimer.Phase.PRE_MATCH


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	chat = ChatButton.new()
	chat.name = "ChatButton"
	add_child(chat)
	chat.pressed.connect(func() -> void: chat_pressed.emit())


func _ready() -> void:
	EventBus.wizard_hp_changed.connect(_on_hp_changed)
	EventBus.stability_changed.connect(_on_stability_changed)
	EventBus.match_phase_changed.connect(func(p: int) -> void: _phase = p)


# --- Geometry (pixels) --------------------------------------------------------------------

## Top of the pole, from the banner's top edge.
func pole_top() -> float:
	return HudTheme.FINIAL_RISE * u


## Layout in points from the banner's top edge, measured on the design
## (390 x 844): pole at 5, chat / portrait centres at 76, stats from x 160.
const CENTER_Y: float = 76.0
const CHAT_X: float = 20.0
const DIVIDER_X: float = 87.0
const PORTRAIT_X: float = 124.0
const STATS_X: float = 160.0
const STATS_RIGHT: float = 22.0
const YOU_BASELINE: float = 54.0
const HP_BAR_TOP: float = 62.0
const STAB_BASELINE: float = 102.0
const PILL_TOP: float = 92.0
const PILL_SIZE: Vector2 = Vector2(59.0, 13.0)
const STAB_BAR_TOP: float = 109.0
## Banner height above the bottom padding; the padding is the safe area, at
## least BOTTOM_MIN.
const BODY_HEIGHT: float = 124.0
const BOTTOM_MIN: float = 19.0


func _layout() -> void:
	size.y = BODY_HEIGHT * u + maxf(BOTTOM_MIN * u, bottom_inset)
	chat.u = u
	chat.position = Vector2(CHAT_X * u, CENTER_Y * u - chat.size.y * 0.5)
	queue_redraw()


func set_values(hp: float, stability: float, zone: int) -> void:
	_hp = hp
	_shown_hp = hp
	_stability = stability
	_zone = zone
	queue_redraw()


func zone() -> int:
	return _zone


func hp() -> float:
	return _hp


func _on_hp_changed(side: int, value: float) -> void:
	if side != GameState.PLAYER:
		return
	_hp = maxf(value, 0.0)
	if _hp_tween:
		_hp_tween.kill()
	if _phase == MatchTimer.Phase.TIEBREAKER:
		_set_shown_hp(_hp)
		return
	_hp_tween = create_tween()
	_hp_tween.tween_method(_set_shown_hp, _shown_hp, _hp, HP_EASE).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _on_stability_changed(side: int, value: float, zone_value: int) -> void:
	if side != GameState.PLAYER:
		return
	# Casts add instability in jumps (decay is gradual): flash a jump.
	if value > _stability + 4.0:
		_flash_from = _stability
		if _flash_tween:
			_flash_tween.kill()
		_flash_tween = create_tween()
		_flash_tween.tween_method(_set_flash, 1.0, 0.0, GAIN_FLASH_TIME)
	_stability = value
	_zone = zone_value
	queue_redraw()


func _set_shown_hp(v: float) -> void:
	_shown_hp = v
	queue_redraw()


func _set_flash(v: float) -> void:
	_flash = v
	queue_redraw()


# --- Drawing ----------------------------------------------------------------------------

func _draw() -> void:
	UiKit.draw_cloth(self, size, u, true, bottom_inset)
	_draw_contents()


func _draw_contents() -> void:
	HudTheme.draw_dashed(self, PackedVector2Array([Vector2(DIVIDER_X, 49.0) * u, Vector2(DIVIDER_X, 103.0) * u]),
		HudTheme.DIVIDER, 2.0 * u, 4.0 * u, 4.0 * u, false)
	var pr: float = HudTheme.PORTRAIT_SIZE * u * 0.5
	var pc := Vector2(PORTRAIT_X, CENTER_Y) * u
	draw_circle(pc, pr + 4.75 * u, HudTheme.PORTRAIT_RING_OUTER)
	draw_circle(pc, pr + 2.75 * u, HudTheme.PORTRAIT_RING)
	draw_circle(pc, pr, HudTheme.PORTRAIT_BG)
	_draw_hat(pc, pr)
	_draw_stats(STATS_X * u, size.x - STATS_RIGHT * u)


## Navy wizard hat with a gold band (as on the design's portrait).
func _draw_hat(c: Vector2, r: float) -> void:
	var navy := Color("#1f2f8a")
	var brim_c := c + Vector2(0.0, r * 0.42)
	var pts := PackedVector2Array()
	for i: int in 33:
		var a: float = TAU * float(i) / 32.0
		pts.append(brim_c + Vector2(cos(a) * r * 0.5, sin(a) * r * 0.16))
	draw_colored_polygon(pts, navy)
	draw_colored_polygon(PackedVector2Array([Vector2(c.x - r * 0.3, brim_c.y - r * 0.04), Vector2(c.x + r * 0.02, c.y - r * 0.38),
		Vector2(c.x + r * 0.32, brim_c.y - r * 0.04)]), Color("#2a3aa6"))
	draw_arc(brim_c + Vector2(0.0, -r * 0.55), r * 0.5, PI * 0.28, PI * 0.72, 16, Color("#f0a93a"), 2.2 * u, true)


func _draw_stats(x0: float, x1: float) -> void:
	var title: Font = HudTheme.title_font()
	var bold: Font = HudTheme.title_bold()
	var hp_size: int = roundi(HudTheme.HP_FONT * u)
	var max_size: int = roundi(HudTheme.HP_MAX_FONT * u)
	var you_size: int = roundi(HudTheme.YOU_FONT * u)
	var base: float = YOU_BASELINE * u
	draw_string(HudTheme.tracked(bold, you_size, HudTheme.YOU_TRACKING), Vector2(x0, base), "YOU",
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, you_size, HudTheme.YOU_COLOR)
	var max_text: String = " / %d" % roundi(max_hp)
	var max_w: float = HudTheme.text_width(title, max_text, max_size)
	var hp_text: String = str(maxi(ceili(_hp), 0))
	var hp_w: float = HudTheme.text_width(bold, hp_text, hp_size)
	draw_string(bold, Vector2(x1 - max_w - hp_w, base), hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, hp_size, HudTheme.HP_COLOR)
	draw_string(title, Vector2(x1 - max_w, base), max_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, max_size, HudTheme.HP_MAX_COLOR)
	# HP bar: 20 pt inside a 2 pt groove, 10 segments.
	var hp_bar := Rect2(Vector2(x0 - 2.0 * u, HP_BAR_TOP * u - 2.0 * u), Vector2(x1 - x0 + 4.0 * u, (HudTheme.HP_BAR_HEIGHT + 4.0) * u))
	_draw_track(hp_bar)
	var inner: Rect2 = hp_bar.grow(-2.0 * u)
	var fill_w: float = inner.size.x * clampf(_shown_hp / max_hp, 0.0, 1.0)
	if fill_w > 0.5:
		var fill := Rect2(inner.position, Vector2(fill_w, inner.size.y))
		_left_round(fill, HudTheme.HP_FILL.darkened(0.06), inner.size.y * 0.5, fill_w >= inner.size.x - 1.0)
		_left_round(Rect2(fill.position, Vector2(fill.size.x, fill.size.y * 0.5)), HudTheme.HP_FILL.lightened(0.06), inner.size.y * 0.5,
			fill_w >= inner.size.x - 1.0, true)
	for i: int in range(1, HudTheme.HP_SEGMENTS):
		var sx: float = inner.position.x + inner.size.x * float(i) / float(HudTheme.HP_SEGMENTS)
		if sx < inner.position.x + fill_w:
			draw_line(Vector2(sx, inner.position.y), Vector2(sx, inner.end.y), HudTheme.HP_SEGMENT_LINE, 2.0 * u)
	# STABILITY ...... [FOCUSED]
	var st_size: int = roundi(HudTheme.STABILITY_FONT * u)
	draw_string(HudTheme.tracked(bold, st_size, 0.08), Vector2(x0, STAB_BASELINE * u), "STABILITY",
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, st_size, HudTheme.YOU_COLOR)
	var pill_size: int = roundi(HudTheme.PILL_FONT * u)
	var pill_font: Font = HudTheme.tracked(bold, pill_size, 0.1)
	var pill_text: String = HudTheme.zone_title(_zone)
	var pill_w: float = maxf(PILL_SIZE.x * u, HudTheme.text_width(pill_font, pill_text, pill_size) + 12.0 * u)
	var pill := Rect2(Vector2(x1 - pill_w, PILL_TOP * u), Vector2(pill_w, PILL_SIZE.y * u))
	HudTheme.draw_round_rect(self, pill, HudTheme.PILL_BG[clampi(_zone, 0, 2)], pill.size.y * 0.5)
	var pill_base: float = pill.position.y + (pill.size.y + pill_font.get_ascent(pill_size) - pill_font.get_descent(pill_size)) * 0.5
	draw_string(pill_font, Vector2(pill.position.x, pill_base), pill_text, HORIZONTAL_ALIGNMENT_CENTER, pill.size.x, pill_size, HudTheme.PILL_TEXT)
	# Stability bar: 8 pt in its groove, ticks at the zone limits, gains flash.
	var bar := Rect2(Vector2(x0 - 2.0 * u, STAB_BAR_TOP * u - 2.0 * u), Vector2(x1 - x0 + 4.0 * u, (HudTheme.STABILITY_BAR_HEIGHT + 4.0) * u))
	_draw_track(bar)
	var sin_: Rect2 = bar.grow(-2.0 * u)
	var value_w: float = sin_.size.x * clampf(_stability / StabilitySystem.MAX_VALUE, 0.0, 1.0)
	if value_w > 0.5:
		_left_round(Rect2(sin_.position, Vector2(value_w, sin_.size.y)), HudTheme.STABILITY_FILLS[clampi(_zone, 0, 2)],
			sin_.size.y * 0.5, value_w >= sin_.size.x - 1.0)
	if _flash > 0.0:
		var from_w: float = sin_.size.x * clampf(_flash_from / StabilitySystem.MAX_VALUE, 0.0, 1.0)
		if value_w > from_w:
			draw_rect(Rect2(Vector2(sin_.position.x + from_w, sin_.position.y), Vector2(value_w - from_w, sin_.size.y)),
				Color(HudTheme.GAIN_FLASH, _flash))
	for tick: float in HudTheme.STABILITY_TICKS:
		var tx: float = sin_.position.x + sin_.size.x * tick
		draw_line(Vector2(tx, sin_.position.y), Vector2(tx, sin_.end.y), Color(HudTheme.HP_TRACK, 0.9), 2.0 * u)


## Bar fill rounded on the left (and on the right only when full).
func _left_round(r: Rect2, color: Color, radius: float, full: bool, top_only: bool = false) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.anti_aliasing = true
	box.corner_radius_top_left = roundi(radius)
	box.corner_radius_bottom_left = 0 if top_only else roundi(radius)
	if full:
		box.corner_radius_top_right = roundi(radius)
		box.corner_radius_bottom_right = 0 if top_only else roundi(radius)
	draw_style_box(box, r)


## Dark recessed track with an outline and an inner shadow.
func _draw_track(r: Rect2) -> void:
	HudTheme.draw_round_rect(self, r, HudTheme.HP_TRACK, r.size.y * 0.5, 2.0 * u, HudTheme.HP_OUTLINE)
