class_name DuelHud
extends Control
## The in-duel 2D GUI over the 3D arena. Builds the components, lays them out
## from the 390 x 844 pt reference (HudTheme), keeps world-anchored pieces on
## the wizards every frame, and connects them to EventBus. It holds no gameplay
## logic: it only listens to game events and sends strokes (StrokeLayer),
## pause (pause_pressed) and emotes (EventBus.emote_sent).
##
## Child order (bottom to top): StrokeLayer (takes every press not claimed
## above it), Dimmable (hurt layer, idle hint, rival plate, timer, rune row,
## cast banner, bubbles, banner), PauseButton, EmotePanel.

signal pause_pressed()

## Points of clear space between the idle hint's text and my hat tip.
const HINT_HAT_GAP: float = 14.0
## Design framing: my wizard's feet stand this many points above the rune
## chips (whole body visible), the rival's hat tip just under its plate.
const PLAYER_FEET_GAP: float = 40.0

var arena: Arena
var stroke_layer: StrokeLayer
var dimmable: Control
var hurt: HurtLayer
var idle_hint: IdleHint
var rival_plate: RivalPlate
var timer_pill: TimerPill
var rune_row: RuneRow
var cast_banner: CastBanner
var my_bubble: EmoteBubble
var rival_bubble: EmoteBubble
var banner: PlayerBanner
var intro: DuelIntro
var pause_button: HudPauseButton
var emote_panel: EmotePanel
var emote_rules := EmoteRules.new()

var _u: float = 1.0
var _insets := Vector4.ZERO
var _focus_band := Rect2()
## Counter cue: seconds left (<= 0 = off).
var _counter_left: float = 0.0
var _match_over: bool = false
var _clock: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	stroke_layer = StrokeLayer.new()
	stroke_layer.name = "StrokeLayer"
	stroke_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(stroke_layer)
	dimmable = Control.new()
	dimmable.name = "Dimmable"
	dimmable.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmable.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dimmable)
	hurt = _add(HurtLayer.new(), "HurtLayer") as HurtLayer
	hurt.set_anchors_preset(Control.PRESET_FULL_RECT)
	idle_hint = _add(IdleHint.new(), "IdleHint") as IdleHint
	rival_plate = _add(RivalPlate.new(), "RivalPlate") as RivalPlate
	timer_pill = _add(TimerPill.new(), "TimerPill") as TimerPill
	rune_row = _add(RuneRow.new(), "RuneRow") as RuneRow
	cast_banner = _add(CastBanner.new(), "CastBanner") as CastBanner
	rival_bubble = _add(EmoteBubble.new(), "RivalBubble") as EmoteBubble
	rival_bubble.bubble_pt = HudTheme.BUBBLE_RIVAL
	rival_bubble.tail = EmoteBubble.Tail.LEFT
	my_bubble = _add(EmoteBubble.new(), "MyBubble") as EmoteBubble
	intro = _add(DuelIntro.new(), "DuelIntro") as DuelIntro
	intro.set_anchors_preset(Control.PRESET_FULL_RECT)
	intro.visible = false
	banner = _add(PlayerBanner.new(), "PlayerBanner") as PlayerBanner
	pause_button = HudPauseButton.new()
	pause_button.name = "PauseButton"
	add_child(pause_button)
	emote_panel = EmotePanel.new()
	emote_panel.name = "EmotePanel"
	emote_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(emote_panel)


func _add(c: Control, node_name: String) -> Control:
	c.name = node_name
	dimmable.add_child(c)
	return c


func _ready() -> void:
	pause_button.pressed.connect(func() -> void: pause_pressed.emit())
	banner.chat_pressed.connect(toggle_emote_panel)
	emote_panel.face_picked.connect(send_emote)
	emote_panel.mute_toggled.connect(_on_mute_toggled)
	emote_panel.closed.connect(func() -> void: banner.chat.open = false)
	emote_panel.set_muted(SaveManager.profile.mute_rival_emotes)
	stroke_layer.brightness = SaveManager.profile.trail_brightness
	stroke_layer.color_index = SaveManager.profile.stroke_color
	stroke_layer.cancel_rect = func() -> Rect2: return WorldAnchor.body_rect(arena, GameState.PLAYER)
	stroke_layer.drawing_changed.connect(_on_drawing_changed)
	EventBus.spell_channel_started.connect(_on_channel_started)
	EventBus.projectile_launched.connect(_on_projectile_launched)
	EventBus.channel_interrupted.connect(_on_channel_interrupted)
	EventBus.wizard_damaged.connect(_on_damaged)
	EventBus.parried.connect(_on_parried)
	EventBus.emote_sent.connect(_on_emote_sent)
	EventBus.duel_countdown.connect(_on_countdown)
	EventBus.match_ended.connect(func(_r: MatchTimer.Result) -> void: _counter_left = 0.0)
	resized.connect(relayout)
	relayout.call_deferred()


func bind(p_arena: Arena, timer: MatchTimer) -> void:
	arena = p_arena
	timer_pill.bind_timer(timer)
	relayout()


## Pixels per point for the current screen.
func unit() -> float:
	return _u


## The band between the timer and the rune row where the duel is framed.
func focus_band() -> Rect2:
	return _focus_band


## Screen point of a wizard at `height` world units above its feet, or null.
func wizard_screen_point(side: int, height: float = 0.0) -> Variant:
	if arena == null:
		return null
	return WorldAnchor.to_screen(arena, arena.get_camera(), arena.wizard(side).global_position + Vector3.UP * height)


# --- Layout ------------------------------------------------------------------------------

func relayout() -> void:
	if size.x < 1.0 or size.y < 1.0:
		return
	_u = HudTheme.unit(size)
	var u: float = _u
	_insets = UiStyle.safe_insets(get_viewport()) if is_inside_tree() else Vector4.ZERO
	var w: float = size.x
	var h: float = size.y
	# Top right: pause, then the timer pill.
	# Design: top 40 on a notched phone; never closer than 8 pt under the inset.
	var top: float = maxf(_insets.y + 8.0 * u, HudTheme.PAUSE_TOP * u)
	var right: float = w - HudTheme.PAUSE_RIGHT * u - _insets.z
	pause_button.u = u
	pause_button.position = Vector2(right - pause_button.size.x, top)
	timer_pill.u = u
	timer_pill.right_edge = right
	timer_pill.position.y = top + (HudTheme.TIMER_TOP - HudTheme.PAUSE_TOP) * u
	# Bottom: banner, then the rune row just above it.
	banner.u = u
	banner.bottom_inset = _insets.w
	banner.size.x = w
	banner.position = Vector2(0.0, h - banner.size.y)
	rune_row.u = u
	var row_bottom: float = banner.position.y + banner.pole_top() - HudTheme.RUNE_ROW_GAP * u
	rune_row.position = Vector2((w - rune_row.size.x) * 0.5, row_bottom - rune_row.size.y)
	# Drawing zone: below the timer, above the rune row.
	var zone_top: float = timer_pill.position.y + HudTheme.TIMER_HEIGHT * u + (HudTheme.ZONE_TOP - HudTheme.TIMER_TOP - HudTheme.TIMER_HEIGHT) * u
	var zone := Rect2(Vector2(HudTheme.ZONE_SIDE * u + _insets.x, zone_top),
		Vector2(w - HudTheme.ZONE_SIDE * u * 2.0 - _insets.x - _insets.z, rune_row.position.y - 8.0 * u - zone_top))
	stroke_layer.u = u
	stroke_layer.set_zone(zone, HudTheme.ZONE_RADIUS * u, rune_row.position.y - 24.0 * u)
	_focus_band = Rect2(Vector2(0.0, timer_pill.position.y + HudTheme.TIMER_HEIGHT * u), Vector2(w, rune_row.position.y - timer_pill.position.y - HudTheme.TIMER_HEIGHT * u))
	_frame_duel()
	idle_hint.u = u
	idle_hint.center_on(zone.get_center())
	intro.u = u
	cast_banner.u = u
	cast_banner.center = Vector2(w * 0.5, clampf(HudTheme.CAST_Y * u, zone.position.y + 30.0 * u, zone.end.y - 30.0 * u))
	rival_plate.u = u
	my_bubble.u = u
	rival_bubble.u = u
	hurt.u = u
	emote_panel.u = u
	if emote_panel.is_open():
		_open_panel()
	_anchor_world()


## Places the duel without zooming (avatars keep their size): the camera is
## centred between the two targets, then the two wizards are MOVED along the
## lane (Arena.place_wizards) so the rival's hat sits just under its nameplate,
## as high as the HUD allows, and this player stands as far below the centre,
## the lower half of its body behind the rune row and banner. Each spot is found by bisection on the
## screen projection.
func _frame_duel() -> void:
	if arena == null or not arena.is_node_ready():
		return
	frame_arena(arena, size, _u, _insets)


## The duel's camera framing for a screen of `screen` px: shared with the LAN
## lobby so the lobby shows the arena exactly as the duel will start.
## Targets follow the HUD layout: rival's hat under its plate, this player's
## feet PLAYER_FEET_GAP above the rune row (which sits on the banner's pole).
static func frame_arena(target: Arena, screen: Vector2, u: float, insets: Vector4) -> void:
	var top_target: float = maxf(HudTheme.RIVAL_TOP * u, insets.y + 8.0 * u) + HudTheme.RIVAL_HEIGHT * u + HudTheme.RIVAL_HEAD_GAP * u
	var banner_top: float = screen.y - (PlayerBanner.BODY_HEIGHT * u + maxf(PlayerBanner.BOTTOM_MIN * u, insets.w))
	var row_top: float = banner_top + HudTheme.FINIAL_RISE * u - HudTheme.RUNE_ROW_GAP * u - HudTheme.CHIP_SIZE * u
	var bottom_target: float = row_top - PLAYER_FEET_GAP * u
	var center: float = (top_target + bottom_target) * 0.5
	# The camera keeps the arena's WIDTH; on a wider screen (tablet) that would
	# blow the wizards up. Widen the view instead so they keep their phone size.
	var view: float = clampf((HudTheme.REFERENCE_SIZE.x * u) / maxf(screen.x, 1.0), 0.3, 1.0)
	target.set_focus_band(Rect2(0.0, center - 1.0, screen.x, 2.0), view)
	var camera: Camera3D = target.get_camera()
	var s: float = Arena.WIZARD_SCALE
	var opponent_z: float = _lane_z_for(target, camera, WorldAnchor.HEAD_Y * s, top_target, Arena.OPPONENT_Z_MIN, 0.0)
	var player_z: float = _lane_z_for(target, camera, 0.0, bottom_target, 0.0, Arena.PLAYER_Z_MAX)
	target.place_wizards(player_z, opponent_z)


## Lane position (z) where a point `height` above the ground shows at screen y
## `target_y`. Screen y grows toward the camera (larger z).
static func _lane_z_for(target: Arena, camera: Camera3D, height: float, target_y: float, lo: float, hi: float) -> float:
	for i: int in 32:
		var mid: float = (lo + hi) * 0.5
		var p: Variant = WorldAnchor.to_screen(target, camera, Vector3(0.0, height, mid))
		if p == null or (p as Vector2).y > target_y:
			hi = mid
		else:
			lo = mid
	return (lo + hi) * 0.5


func _process(delta: float) -> void:
	_clock += delta
	_anchor_world()
	rival_plate.set_statuses(GameState.wizards[GameState.RIVAL].display_statuses())
	if _counter_left > 0.0:
		_counter_left -= delta
		if _counter_left <= 0.0:
			_end_counter()


## Keeps the rival plate, emote bubbles and the counter ring on the wizards.
func _anchor_world() -> void:
	var bounds := Rect2(Vector2(8.0 * _u + _insets.x, _insets.y + 8.0 * _u), Vector2(size.x - 16.0 * _u - _insets.x - _insets.z, size.y * 0.5))
	var rival_head: Variant = WorldAnchor.head(arena, GameState.RIVAL)
	if rival_head != null:
		rival_plate.anchor_to(rival_head as Vector2, bounds)
		if rival_bubble.is_showing():
			rival_bubble.anchor_to((rival_head as Vector2) + Vector2(36.0 * _u, 40.0 * _u))
	else:
		rival_plate.anchor_to(Vector2(size.x * 0.5, HudTheme.RIVAL_TOP * _u + rival_plate.size.y + HudTheme.RIVAL_HEAD_GAP * _u), bounds)
	var my_head: Variant = WorldAnchor.head(arena, GameState.PLAYER)
	# Idle hint between the rival's feet and my hat, so it covers neither.
	if arena and my_head != null:
		var rival_feet: Variant = WorldAnchor.to_screen(arena, arena.get_camera(), arena.wizard(GameState.RIVAL).global_position)
		if rival_feet != null:
			var mid: float = ((rival_feet as Vector2).y + (my_head as Vector2).y) * 0.5
			# Block top so the block is centred, but its text line ends a clear
			# gap above my hat tip.
			var top: float = minf(mid - idle_hint.size.y * 0.5, (my_head as Vector2).y - HINT_HAT_GAP * _u - idle_hint.size.y)
			idle_hint.position = Vector2((size.x - idle_hint.size.x) * 0.5, top)
	if my_bubble.is_showing():
		my_bubble.anchor_to((my_head as Vector2) - Vector2(0.0, 6.0 * _u) if my_head != null else Vector2(size.x * 0.5, size.y * 0.55))
	if hurt.is_counter_shown():
		var body: Rect2 = WorldAnchor.body_rect(arena, GameState.PLAYER)
		if body.has_area():
			hurt.set_ring(body.get_center(), maxf(body.size.x, body.size.y) * 0.62)


## Countdown: the number shows inside the idle circle, with the intro (both
## portraits, VS, a tip) until the duel starts.
func _on_countdown(seconds_left: int) -> void:
	if seconds_left > 0:
		var p: ProfileData = SaveManager.profile
		var wins: int = p.ai_wins[0] + p.ai_wins[1] + p.ai_wins[2] + p.lan_wins
		intro.you_line = "%s · %d W" % [p.record_rank_title(), wins]
		if GameState.is_lan():
			intro.rival_name = GameState.side_name(GameState.RIVAL)
			intro.rival_line = "Local rival"
		else:
			intro.rival_name = GameState.tier_name(GameState.ai_tier)
			intro.rival_line = "%s rival" % ["Easy", "Medium", "Hard"][clampi(GameState.ai_tier, 0, 2)]
		intro.count = seconds_left
		intro.bottom_inset = _insets.w
		intro.show_intro()
	else:
		intro.hide_intro()
	_set_intro_mode(seconds_left > 0)


## While the intro shows, the rest of the HUD stays hidden (design 08).
func _set_intro_mode(on: bool) -> void:
	for c: Control in [rival_plate, timer_pill, rune_row, banner, pause_button, idle_hint]:
		c.visible = not on
	if not on:
		_update_idle_hint()
		pause_button.visible = not _match_over


# --- Drawing / idle state -------------------------------------------------------------

func _on_drawing_changed(drawing: bool) -> void:
	var a: float = HudTheme.DIM_WHILE_DRAWING if drawing else 1.0
	for c: Control in [rival_plate, timer_pill, rune_row, banner, pause_button]:
		c.modulate.a = a
	_update_idle_hint()


func _update_idle_hint() -> void:
	idle_hint.visible = not _match_over and not stroke_layer.is_drawing() and not my_bubble.is_showing() \
		and not stroke_layer.is_ghost_showing()


# --- Combat cues -------------------------------------------------------------------------

func _on_channel_started(side: int, spell: SpellData, channel_seconds: float) -> void:
	if side == GameState.PLAYER:
		# Design: no spell-name pill on a cast; the chip lights up instead and
		# the ghost replaces the idle hint for a moment.
		rune_row.highlight(spell.rune)
		_update_idle_hint()
		get_tree().create_timer(HudTheme.GHOST_TIME * 1.6).timeout.connect(_update_idle_hint)
	elif spell.is_attack():
		_start_counter(channel_seconds + HudTheme.COUNTER_MIN_TIME)


func _on_projectile_launched(side: int, _spell: SpellData, eta: float) -> void:
	if side == GameState.RIVAL:
		_start_counter(eta + 0.1)


func _on_channel_interrupted(side: int) -> void:
	if side == GameState.RIVAL:
		_end_counter()


func _on_damaged(side: int, _amount: float, reaction: StringName) -> void:
	if side != GameState.PLAYER:
		return
	if reaction != &"burn":
		hurt.pulse()
		_end_counter()


func _on_parried(side: int, _perfect: bool) -> void:
	if side == GameState.PLAYER:
		_end_counter()


## Counter cue: the Aegis chip lit (others dimmed) and the green ring around my
## wizard, for `seconds`.
func _start_counter(seconds: float) -> void:
	if _match_over:
		return
	_counter_left = maxf(_counter_left, seconds)
	rune_row.show_counter(&"aegis")
	hurt.show_counter(true)
	_anchor_world()


func _end_counter() -> void:
	_counter_left = 0.0
	rune_row.clear_counter()
	hurt.show_counter(false)


## Short status notice in the cast pill (Staggered!, BACKFIRE!, Casting locked).
func show_notice(message: String, color: Color, hold: float = 1.0) -> void:
	cast_banner.show_notice(message, color, hold)


# --- Emotes ----------------------------------------------------------------------------

func toggle_emote_panel() -> void:
	if emote_panel.is_open():
		emote_panel.close_panel()
	else:
		_open_panel()


func _open_panel() -> void:
	var pole_y: float = banner.position.y + banner.pole_top()
	var bottom: float = minf(size.y - HudTheme.EMOTE_PANEL_BOTTOM * _u, pole_y - 12.0 * _u)
	var chat_center: float = banner.position.x + banner.chat.position.x + banner.chat.size.x * 0.5
	emote_panel.open_panel(HudTheme.EMOTE_PANEL_SIDE * _u + _insets.x, size.x - HudTheme.EMOTE_PANEL_SIDE * _u - _insets.z, bottom, chat_center)
	banner.chat.open = true


## Sends the player's emote, at most one per HudTheme.EMOTE_COOLDOWN seconds.
func send_emote(emote: StringName) -> bool:
	if _match_over or not emote_rules.try_send(GameState.PLAYER, _clock):
		return false
	EventBus.emote_sent.emit(GameState.PLAYER, emote)
	return true


func _on_emote_sent(side: int, emote: StringName) -> void:
	if side == GameState.PLAYER:
		my_bubble.play(emote)
		_anchor_world()
		_update_idle_hint()
		get_tree().create_timer(HudTheme.BUBBLE_TIME + 0.05).timeout.connect(_update_idle_hint)
	elif not SaveManager.profile.mute_rival_emotes:
		rival_bubble.play(emote)
		_anchor_world()


func _on_mute_toggled(muted: bool) -> void:
	SaveManager.profile.mute_rival_emotes = muted
	SaveManager.save()
	if muted:
		rival_bubble.stop()


# --- Match end ---------------------------------------------------------------------------

## Casting and emotes stop; the chat button and the panel go away.
func on_match_finished() -> void:
	_match_over = true
	_set_intro_mode(false)
	stroke_layer.set_enabled(false)
	emote_panel.close_panel()
	banner.chat.visible = false
	pause_button.visible = false
	cast_banner.clear()
	_end_counter()
	_update_idle_hint()


## Pause: drop the stroke in progress and close the emote panel.
func on_pause() -> void:
	stroke_layer.cancel_stroke()
	emote_panel.close_panel()
	# Design 13: the HUD fades behind the pause card.
	dimmable.modulate.a = 0.45
	pause_button.modulate.a = 0.45


func on_resume() -> void:
	dimmable.modulate.a = 1.0
	pause_button.modulate.a = 1.0
