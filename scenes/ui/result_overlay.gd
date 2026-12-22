class_name ResultOverlay
extends Control
## End-of-match card (design 09 / 10): a hanging cloth card with stars
## (VICTORY: StarRating), the title (VICTORY! in gold, DEFEAT in pink,
## DRAW), how it ended ("Knockout · vs Apprentice AI" / "· 1v1 Local Wi-Fi"),
## the three star goals (what earned or missed each star), the duel time, the rank
## row (this rank, the change, the next rank) with its bar and points, then HOME
## (wood) and REMATCH / TRY AGAIN (gold). Lives on the duel's Overlays CanvasLayer and
## keeps processing while the tree is paused.

signal rematch_pressed
signal home_pressed

## Design 09 / 10, in points on the 390 x 844 reference (card centred).
const CARD_X: float = 16.0
const CARD_W: float = 358.0
const POLE_Y: float = 96.0
const CARD_BOTTOM: float = 556.0
## Star goals box (3 rows) where the stats table used to be.
const GOALS := Rect2(40.0, 272.0, 310.0, 102.0)
const GOAL_PITCH: float = 33.0
## The card sits this much lower than the 390 x 844 design centre (it is shorter now).
const SHIFT_Y: float = 44.0
const STRIPE: Color = Color("#4a2915")
const YOU_COLOR: Color = Color("#8fb6ff")
const AI_COLOR: Color = Color("#ffaaa5")
const TEXT_COLOR: Color = Color("#f6e6cf")

var _u: float = 1.0
var _card: _Card
var _stars: Array[_Star] = []
var _title: Label
var _reason: Label
var _goals: _Goals
var _duration: Label
var _rank_from: Label
var _rank_delta: Label
var _rank_to: Label
var _rank_bar: _Bar
var _rank_note: Label
var _rematch: Button
var _home: Button
## [control, Rect2 in design points, kind] kind: "" = fixed rect, "base" = label
## whose baseline sits at rect.position.y (centred in rect.size.x unless left).
var _placed: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_u = HudTheme.unit(get_viewport_rect().size)
	var u: float = _u
	add_child(UiStyle.backdrop(0.5))
	_card = _Card.new()
	_card.u = u
	add_child(_card)
	for r: Rect2 in [Rect2(135.0, 145.0, 28.0, 28.0), Rect2(175.0, 132.5, 40.0, 40.0), Rect2(226.5, 145.0, 28.0, 28.0)]:
		var star := _Star.new()
		star.u = u
		_put(star, r)
		_stars.append(star)
	_title = UiKit.title("", u, 40.0)
	_put(_title, Rect2(16.0, 229.0, 358.0, 0.0), "base")
	_reason = UiKit.text("", u, 15.5, Color("#f0dcc0"), HORIZONTAL_ALIGNMENT_CENTER)
	_reason.autowrap_mode = TextServer.AUTOWRAP_OFF
	_put(_reason, Rect2(16.0, 255.0, 358.0, 0.0), "base")
	_goals = _Goals.new()
	_goals.u = u
	_put(_goals, GOALS)
	_duration = UiKit.text("", u, 13.5, HudTheme.SECONDARY, HORIZONTAL_ALIGNMENT_CENTER)
	_duration.autowrap_mode = TextServer.AUTOWRAP_OFF
	_put(_duration, Rect2(16.0, 396.0, 358.0, 0.0), "base")
	_rank_from = _rank_label(HORIZONTAL_ALIGNMENT_LEFT)
	_put(_rank_from, Rect2(40.0, 424.0, 310.0, 0.0), "base")
	_rank_delta = _rank_label(HORIZONTAL_ALIGNMENT_CENTER)
	_rank_delta.add_theme_font_override("font", HudTheme.title_font())
	_rank_delta.add_theme_color_override("font_color", HudTheme.GOLD_BUTTON)
	_put(_rank_delta, Rect2(40.0, 424.0, 280.0, 0.0), "base")
	_rank_to = _rank_label(HORIZONTAL_ALIGNMENT_RIGHT)
	_put(_rank_to, Rect2(40.0, 424.0, 310.0, 0.0), "base")
	_rank_bar = _Bar.new()
	_rank_bar.u = u
	_put(_rank_bar, Rect2(38.0, 431.0, 314.0, 15.0))
	_rank_note = UiKit.text("", u, 13.5, HudTheme.SECONDARY, HORIZONTAL_ALIGNMENT_CENTER)
	_rank_note.autowrap_mode = TextServer.AUTOWRAP_OFF
	_put(_rank_note, Rect2(16.0, 462.0, 358.0, 0.0), "base")
	_home = UiKit.wood_button("HOME", u, "", 58.5)
	_home.add_theme_font_size_override("font_size", roundi(19.0 * u))
	_home.pressed.connect(func() -> void: home_pressed.emit())
	_put(_home, Rect2(40.0, 478.0, 103.75, 58.5))
	_rematch = UiKit.gold_button("REMATCH", u, "", 58.5)
	_rematch.pressed.connect(func() -> void: rematch_pressed.emit())
	_put(_rematch, Rect2(154.0, 478.0, 196.0, 58.5))
	resized.connect(_place)
	visible = false


func _rank_label(align: HorizontalAlignment) -> Label:
	var l: Label = UiKit.text("", _u, 13.0, HudTheme.LABEL, align)
	l.add_theme_font_override("font", HudTheme.tracked(HudTheme.title_bold(), roundi(13.0 * _u), 0.06))
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	return l


func _put(c: Control, r: Rect2, kind: String = "") -> void:
	add_child(c)
	_placed.append([c, r, kind])


func _place() -> void:
	var u: float = _u
	var origin := Vector2((size.x - HudTheme.REFERENCE_SIZE.x * u) * 0.5, size.y * 0.5 - HudTheme.REFERENCE_SIZE.y * u * 0.5 + SHIFT_Y * u)
	var area := Rect2(
		Vector2(CARD_X - HudTheme.CLOTH_INSET, POLE_Y - HudTheme.FINIAL_RISE),
		Vector2(CARD_W + HudTheme.CLOTH_INSET * 2.0, CARD_BOTTOM - POLE_Y + HudTheme.FINIAL_RISE)
	)
	_card.position = origin + area.position * u
	_card.size = area.size * u
	for it: Array in _placed:
		var c: Control = it[0]
		var r: Rect2 = it[1]
		if String(it[2]) == "base":
			var l := c as Label
			l.size = Vector2(r.size.x * u, 0.0)
			l.reset_size()
			l.size.x = r.size.x * u
			var f: Font = l.get_theme_font("font")
			var fs: int = l.get_theme_font_size("font_size")
			var asc: float = (l.size.y - f.get_height(fs)) * 0.5 + f.get_ascent(fs)
			c.position = origin + Vector2(r.position.x * u, r.position.y * u - asc)
		else:
			c.position = origin + r.position * u
			c.size = r.size * u


## stats: per side (index = side). Shows the card and fades it in.
func show_result(result: MatchTimer.Result, stats: Array[Dictionary]) -> void:
	var title: String = "DRAW"
	var color: Color = HudTheme.CREAM
	var won: bool = not result.is_draw() and result.winner == GameState.PLAYER
	var hp: float = GameState.wizards[GameState.PLAYER].hp
	var player_stats: Dictionary = stats[GameState.PLAYER] if GameState.PLAYER < stats.size() else {}
	var rating: Dictionary = StarRating.rate(won, hp, player_stats)
	var stars: int = int(rating["stars"])
	if not result.is_draw():
		if won:
			title = "VICTORY!"
			color = HudTheme.GOLD_BUTTON
		else:
			title = "DEFEAT"
			color = HudTheme.PINK_DEFEAT
	for i: int in 3:
		_stars[i].lit = i < stars
	_title.text = title
	_title.add_theme_color_override("font_color", color)
	if GameState.is_lan():
		_reason.text = "%s · 1v1 Local Wi-Fi" % reason_text(result)
	else:
		_reason.text = "%s · vs %s AI" % [reason_text(result), GameState.tier_name(GameState.ai_tier)]
	_goals.goals = rating["goals"]
	_goals.queue_redraw()
	var seconds: int = roundi(result.duration)
	_duration.text = "Duel time %d:%02d" % [seconds / 60, seconds % 60]
	var p: ProfileData = SaveManager.profile
	var next: String = p.next_rank_title()
	_rank_from.text = p.record_rank_title().to_upper()
	_rank_to.text = next.to_upper()
	_rank_delta.text = "+1 win" if title == "VICTORY!" else "no change"
	_rank_bar.value = p.rank_progress()
	var step: Array[int] = p.rank_step_progress()
	_rank_note.text = "%d/%d points to %s" % [step[0], step[1], next] if next != "" else "Top rank reached"
	_rematch.text = "TRY AGAIN" if title == "DEFEAT" and not GameState.is_lan() else "REMATCH"
	set_rematch_waiting(false)
	set_rematch_available(true)
	visible = true
	_place()
	modulate.a = 0.0
	position.y = 18.0 * _u
	var reveal := create_tween().set_parallel(true)
	reveal.tween_property(self, "modulate:a", 1.0, 0.3)
	reveal.tween_property(self, "position:y", 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


static func reason_text(result: MatchTimer.Result) -> String:
	match result.reason:
		MatchTimer.REASON_KO:
			return "Double knockout" if result.is_draw() else "Knockout"
		MatchTimer.REASON_TIME:
			return "Time up"
		MatchTimer.REASON_TIEBREAKER:
			return "Tiebreaker: equal HP" if result.is_draw() else "Decided by the Tiebreaker"
		MatchTimer.REASON_DISCONNECT:
			return "Opponent disconnected" if result.winner == GameState.PLAYER else "Connection lost"
		MatchTimer.REASON_FORFEIT:
			return "Opponent forfeited" if result.winner == GameState.PLAYER else "Forfeited"
	return ""


## LAN rematch: both players must press Rematch. While waiting for the rival.
func set_rematch_waiting(waiting: bool) -> void:
	_rematch.disabled = waiting
	if waiting:
		_rematch.text = "WAITING..."


## LAN: the rival left, so no rematch.
func set_rematch_available(available: bool) -> void:
	if not available:
		_rematch.disabled = true
		_rematch.text = "RIVAL LEFT"


## The goals as shown on the card (tests): [{text, met}].
func goal_rows() -> Array:
	return _goals.goals


class _Card:
	extends Control
	var u: float = 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		UiKit.draw_cloth(self, size, u, false, 0.0)


## Star with a dark outline: gold when lit, dark brown when not.
class _Star:
	extends Control
	var u: float = 1.0
	var lit: bool = true:
		set(value):
			lit = value
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5 + Vector2(0.0, size.y * 0.04)
		var pts := PackedVector2Array()
		for i: int in 10:
			var r: float = (0.5 if i % 2 == 0 else 0.24) * size.x
			pts.append(c + Vector2.from_angle(-PI * 0.5 + TAU * float(i) / 10.0) * r)
		var outline: Color = HudTheme.OUTLINE if lit else Color("#3d2412")
		draw_colored_polygon(pts, HudTheme.GOLD_BUTTON if lit else Color("#5a3319"))
		var loop := pts.duplicate()
		loop.append(pts[0])
		draw_polyline(loop, outline, 2.5 * u, true)


## The three star goals: a striped rounded box, each row a check (met) or a dim dot (missed)
## and the goal text. Positions in design points relative to GOALS.
class _Goals:
	extends Control
	var u: float = 1.0
	var goals: Array = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var box := StyleBoxFlat.new()
		box.bg_color = Color("#5a3319")
		box.set_corner_radius_all(roundi(14.0 * u))
		box.anti_aliasing = true
		draw_style_box(box, Rect2(Vector2.ZERO, size))
		var body: Font = HudTheme.body_font()
		var fs: int = roundi(13.0 * u)
		var pitch: float = GOAL_PITCH * u
		var pad: float = (size.y - pitch * 3.0) * 0.5
		for i: int in goals.size():
			var top: float = pad + pitch * float(i)
			if i % 2 == 1:
				draw_rect(Rect2(Vector2(0.0, top), Vector2(size.x, pitch)), Color("#4a2915"))
			var met: bool = bool(goals[i]["met"])
			var c := Vector2(22.0 * u, top + pitch * 0.5)
			if met:
				draw_circle(c, 9.0 * u, HudTheme.GOLD_BUTTON)
				draw_polyline(
					PackedVector2Array([c + Vector2(-4.0, 0.0) * u, c + Vector2(-1.0, 3.5) * u, c + Vector2(4.5, -3.5) * u]), Color("#2b1a0e"), 2.4 * u, true
				)
			else:
				draw_arc(c, 8.0 * u, 0.0, TAU, 24, Color("#8a6a4a"), 1.8 * u, true)
			var col: Color = Color("#f6e6cf") if met else Color("#b89c7c")
			draw_string(body, Vector2(40.0 * u, top + pitch * 0.5 + fs * 0.35), String(goals[i]["text"]), HORIZONTAL_ALIGNMENT_LEFT, size.x - 48.0 * u, fs, col)


## Rank progress: a 15 pt groove with a gold fill.
class _Bar:
	extends Control
	var u: float = 1.0
	var value: float = 0.0:
		set(v):
			value = clampf(v, 0.0, 1.0)
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		HudTheme.draw_round_rect(self, r, HudTheme.GROOVE, r.size.y * 0.5, 2.5 * u, HudTheme.OUTLINE)
		var inner: Rect2 = r.grow(-2.5 * u)
		if value > 0.0:
			HudTheme.draw_round_rect(
				self, Rect2(inner.position, Vector2(maxf(inner.size.x * value, inner.size.y), inner.size.y)), HudTheme.GOLD_BUTTON, inner.size.y * 0.5
			)
