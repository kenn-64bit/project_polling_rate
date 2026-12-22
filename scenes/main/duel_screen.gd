extends Control
## Portrait duel root: Solo vs AI, or a local 1v1 over hotspot / Wi-Fi.
## * SOLO_AI: DuelController + WizardAI.
## * LAN_HOST: DuelController + LanDuelHost (the client plays side 1).
## * LAN_CLIENT: LanDuelClient mirrors the host (no DuelController here).
## In LAN the pause menu does not stop the match, leaving forfeits, and a
## rematch needs both players. The 3D arena fills the whole screen; the
## DuelHud draws the 2D GUI over it: the whole arena is the drawing surface
## (strokes start in the dashed zone), pause + timer top right, the rival plate
## over the rival, the rune row, and the player banner docked at the bottom.
## Results and pause live on the Overlays CanvasLayer.
##
## Debug builds: F3 toggles the recognizer panel (hidden by default), F4 steps
## the HUD through its states (HudPreview).

const HOME_SCENE: String = "res://scenes/main/home_screen.tscn"
const DEBUG_PANEL_INSET: float = 8.0
const RESULT_DELAY: float = 1.6
const HUD_FADE: float = 0.25

@onready var _debug_overlay: CanvasLayer = $DebugOverlay
@onready var _debug_panel: Control = $DebugOverlay/Panel
@onready var _arena_frame: Arena = $ArenaFrame
@onready var _hud: DuelHud = $DuelHud
@onready var _banner: Label = $Banner
@onready var _result_overlay: ResultOverlay = $Overlays/ResultOverlay
@onready var _pause_menu: PauseMenu = $Overlays/PauseMenu

var controller: DuelController
var ais: Array[WizardAI] = []
var lan_host: LanDuelHost
var lan_client: LanDuelClient
## LAN rematch: this player / the rival pressed Rematch.
var _rematch_local: bool = false
var _rematch_remote: bool = false
var _banner_tween: Tween
var _preview: HudPreview


func _ready() -> void:
	get_tree().paused = false
	if OS.is_debug_build():
		# Settings > Casting > Recognizer debug panel (F3 toggles it in a duel).
		GameState.debug_overlay_enabled = SaveManager.profile.debug_panel
		_debug_overlay.visible = GameState.debug_overlay_enabled
		_debug_panel.resized.connect(_place_overlays)
	else:
		# The overlay frees itself in release builds.
		_debug_overlay = null
		_debug_panel = null
	resized.connect(_place_overlays)
	_style_banner()
	_hud.pause_pressed.connect(_open_pause)

	match GameState.match_mode:
		GameState.MatchMode.LAN_CLIENT:
			lan_client = LanDuelClient.new()
			lan_client.name = "LanDuelClient"
			add_child(lan_client)
			lan_client.setup(_arena_frame, LanSession)
			_hud.bind(_arena_frame, lan_client.timer)
			lan_client.match_finished.connect(_on_match_finished)
		_:
			controller = DuelController.new()
			controller.name = "DuelController"
			add_child(controller)
			controller.setup(_arena_frame, _overtime_setting())
			_hud.bind(_arena_frame, controller.timer)
			controller.match_finished.connect(_on_match_finished)
	if GameState.is_lan():
		_pause_menu.set_lan_mode(true)
		LanSession.packet_received.connect(_on_lan_packet)
		LanSession.peer_disconnected.connect(_on_lan_peer_left)
	_place_overlays.call_deferred()

	_pause_menu.resume_pressed.connect(_close_pause)
	_pause_menu.restart_pressed.connect(_restart)
	_pause_menu.home_pressed.connect(_go_home)
	_result_overlay.rematch_pressed.connect(_restart)
	_result_overlay.home_pressed.connect(_go_home)

	EventBus.duel_countdown.connect(_on_countdown)
	EventBus.match_phase_changed.connect(_on_phase_changed)
	EventBus.cast_rejected.connect(_on_cast_rejected)
	EventBus.backfired.connect(_on_backfired)

	if GameState.match_mode == GameState.MatchMode.LAN_HOST:
		lan_host = LanDuelHost.new()
		lan_host.name = "LanDuelHost"
		add_child(lan_host)
		lan_host.setup(controller, LanSession)
		lan_host.rematch_requested.connect(_on_rival_rematch)
	elif GameState.match_mode == GameState.MatchMode.SOLO_AI:
		_add_ai(GameState.RIVAL, GameState.ai_tier)
		if GameState.debug_player_ai_tier >= 0:
			_add_ai(GameState.PLAYER, GameState.debug_player_ai_tier)

	if controller:
		if ScrollTransition.busy:
			# Count down only once the paper has rolled up (audit #4): else "3" ticks unseen.
			ScrollTransition.revealed.connect(_begin_duel, CONNECT_ONE_SHOT)
		else:
			controller.begin()
	AudioManager.start_music()
	AudioManager.start_ambience()


func _begin_duel() -> void:
	if is_inside_tree() and controller:
		controller.begin()


func _add_ai(side: int, tier: int) -> void:
	var ai := WizardAI.new()
	ai.name = "WizardAI%d" % side
	add_child(ai)
	ai.setup(controller, side, tier)
	ais.append(ai)


## Solo: the player's setting. LAN host: the setting it advertised in the lobby.
func _overtime_setting() -> bool:
	return SaveManager.profile.overtime_on_any_unfinished


func _match_started() -> bool:
	if lan_client:
		return lan_client.is_started()
	return controller != null and controller.is_started()


func _match_over() -> bool:
	if lan_client:
		return lan_client.is_over()
	return controller != null and controller.is_over()


func _match_stats() -> Array[Dictionary]:
	return lan_client.stats if lan_client else controller.stats


## Region between the timer and the rune row where the duel is framed.
func arena_band() -> Rect2:
	return _hud.focus_band()


func _place_overlays() -> void:
	_hud.relayout()
	var band: Rect2 = arena_band()
	if _debug_panel:
		# Top left, under the rival plate's row, clear of the drawing hint.
		_debug_panel.position = Vector2(DEBUG_PANEL_INSET, band.position.y + DEBUG_PANEL_INSET)
	var banner_y: float = band.position.y + band.size.y * 0.42
	_banner.offset_top = banner_y - 50.0
	_banner.offset_bottom = banner_y + 50.0
	_banner.pivot_offset = Vector2(size.x * 0.5, 50.0)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		if key.keycode == KEY_F3 and OS.is_debug_build() and _debug_overlay:
			GameState.debug_overlay_enabled = not GameState.debug_overlay_enabled
			_debug_overlay.visible = GameState.debug_overlay_enabled
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_F4 and OS.is_debug_build():
			preview_next_state()
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_ESCAPE:
			# Unpausing with Escape is handled by PauseMenu (this node is paused then).
			_open_pause()
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back_requested()
		return
	# Phone call, app switch: pause the duel instead of losing it.
	var backgrounded: bool = what == NOTIFICATION_APPLICATION_PAUSED or (what == NOTIFICATION_APPLICATION_FOCUS_OUT and OS.has_feature("mobile"))
	# LAN: never pause (the rival plays on); a long absence times out on ENet.
	if backgrounded and not GameState.is_lan():
		if is_node_ready() and _match_started() and not _match_over():
			_open_pause()


## Android Back button / gesture (quit_on_go_back is off): toggles the pause
## menu during the duel, leaves from the result card. Handled only here; the
## notification reaches every node, paused ones included.
func _on_back_requested() -> void:
	if not is_node_ready():
		return
	if _pause_menu.visible:
		_close_pause()
	elif _result_overlay.visible:
		_go_home()
	else:
		_open_pause()


# --- Banner -----------------------------------------------------------------------------


func _style_banner() -> void:
	_banner.add_theme_font_size_override("font_size", HudTheme.PHASE_BANNER_FONT)
	_banner.add_theme_color_override("font_outline_color", HudTheme.PHASE_BANNER_OUTLINE_COLOR)
	_banner.add_theme_constant_override("outline_size", HudTheme.PHASE_BANNER_OUTLINE)
	_banner.modulate.a = 0.0


func show_banner(text: String, color: Color, hold: float = 0.9) -> void:
	if _banner_tween:
		_banner_tween.kill()
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	_banner.modulate.a = 1.0
	_banner.scale = Vector2.ONE * 0.5
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_interval(hold)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.3)


## The 3-2-1 shows inside the HUD's idle circle (with the duel intro); the
## big banner only shouts DUEL!
func _on_countdown(seconds_left: int) -> void:
	if seconds_left <= 0:
		show_banner("DUEL!", Palette.OVERDRIVE_GOLD, 0.5)


func _on_phase_changed(phase: int) -> void:
	match phase:
		MatchTimer.Phase.OVERDRIVE:
			show_banner("2X ARCANE OVERDRIVE!", Palette.OVERDRIVE_GOLD, 1.3)
		MatchTimer.Phase.OVERTIME:
			show_banner("SUDDEN DEATH!", Palette.OVERTIME_RED, 1.3)
		MatchTimer.Phase.TIEBREAKER:
			show_banner("TIEBREAKER!", Palette.OVERTIME_RED, 1.3)
			_hud.show_notice("Casting locked", Palette.OVERTIME_RED.lightened(0.3), 0.0)


# --- Cast feedback ----------------------------------------------------------------------


func _on_cast_rejected(side: int, reason: StringName) -> void:
	if not _is_local_human(side):
		return
	match reason:
		&"staggered":
			_hud.show_notice("Staggered!", Palette.EARTH.lightened(0.4), 0.7)
		&"locked":
			if not _match_started():
				_hud.show_notice("Wait for it...", Palette.UI_CREAM, 0.7)


func _on_backfired(side: int) -> void:
	if _is_local_human(side):
		_hud.show_notice("BACKFIRE!", Palette.STABILITY_OVERLOAD.lightened(0.3), 1.0)


func _is_local_human(side: int) -> bool:
	return side == GameState.PLAYER and GameState.debug_player_ai_tier < 0


# --- Pause and match end ---------------------------------------------------------------


func _open_pause() -> void:
	if get_tree().paused or _pause_menu.visible or _result_overlay.visible or _match_over():
		return
	_hud.on_pause()
	# LAN: the menu opens over the live match (no pausing a 1v1).
	if not GameState.is_lan():
		get_tree().paused = true
	_pause_menu.visible = true


func _close_pause() -> void:
	SaveManager.save()  # volume / haptics changed in the pause menu
	AudioManager.apply_volumes()
	_pause_menu.visible = false
	get_tree().paused = false
	_hud.on_resume()


func _restart() -> void:
	SaveManager.save()
	if GameState.is_lan():
		_request_lan_rematch()
		return
	get_tree().paused = false
	ScrollTransition.reload(ScrollTransition.duel_title())


## LAN: leaving mid-match forfeits; the session closes and Home is Solo again.
func _go_home() -> void:
	SaveManager.save()
	get_tree().paused = false
	if GameState.is_lan():
		if _match_started() and not _match_over():
			LanSession.send_reliable([LanProtocol.Msg.FORFEIT])
		LanSession.close_session(true)
		GameState.match_mode = GameState.MatchMode.SOLO_AI
	ScrollTransition.go(HOME_SCENE, String(PS1Settings.MAP_INFO["home"]["name"]))


# --- LAN rematch / rival leaving ---------------------------------------------------------


## Both players must press Rematch; then the host starts a fresh duel for both.
func _request_lan_rematch() -> void:
	if not LanSession.is_connected_to_peer():
		_result_overlay.set_rematch_available(false)
		return
	_rematch_local = true
	_result_overlay.set_rematch_waiting(true)
	LanSession.send_reliable([LanProtocol.Msg.REMATCH_READY])
	_try_start_rematch()


func _on_rival_rematch() -> void:
	_rematch_remote = true
	_try_start_rematch()


func _try_start_rematch() -> void:
	if GameState.match_mode == GameState.MatchMode.LAN_HOST and _rematch_local and _rematch_remote:
		LanSession.send_reliable([LanProtocol.Msg.DUEL_START, _overtime_setting()])
		ScrollTransition.reload(ScrollTransition.duel_title(), true)


## Client: the host starts the rematch.
func _on_lan_packet(_peer_id: int, msg: Array) -> void:
	if GameState.match_mode == GameState.MatchMode.LAN_CLIENT and int(msg[0]) == LanProtocol.Msg.DUEL_START:
		ScrollTransition.reload(ScrollTransition.duel_title(), true)


func _on_lan_peer_left(_peer_id: int) -> void:
	_result_overlay.set_rematch_available(false)
	if GameState.match_mode == GameState.MatchMode.LAN_HOST:
		# Hosting again is a lobby job; drop the listening server.
		LanSession.close_session()


## Casting stops at once and the match is recorded at the end of this frame
## (deferred, so a save problem cannot stop the result card; not after the KO
## beat, so closing the app during it loses nothing). After a short beat for
## the KO animation the result card shows; that timer runs even if paused.
func _on_match_finished(result: MatchTimer.Result) -> void:
	_hud.on_match_finished()
	if _pause_menu.visible:
		_close_pause()
	var stats: Array[Dictionary] = _match_stats()
	if GameState.is_lan():
		SaveManager.record_lan_match.call_deferred(result, stats[GameState.PLAYER])
	elif GameState.debug_player_ai_tier < 0:
		SaveManager.record_match.call_deferred(GameState.ai_tier, result, stats[GameState.PLAYER])
	await get_tree().create_timer(RESULT_DELAY, true).timeout
	if not is_inside_tree():
		return
	get_tree().paused = false
	_pause_menu.visible = false
	# Design 09 / 10: only the dimmed arena behind the card. The HUD fades out first, then the
	# card slides in, instead of the HUD vanishing in one frame.
	var fade := create_tween()
	fade.tween_property(_hud, "modulate:a", 0.0, HUD_FADE)
	await fade.finished
	if not is_inside_tree():
		return
	_hud.visible = false
	_result_overlay.show_result(result, stats)
	if GameState.is_lan() and not LanSession.is_connected_to_peer():
		_result_overlay.set_rematch_available(false)


# --- HUD preview (debug) ----------------------------------------------------------------


## Debug builds (F4): shows the next HUD state; returns its name.
func preview_next_state() -> String:
	if _preview == null:
		_preview = HudPreview.new()
		_preview.name = "HudPreview"
		_preview.hud = _hud
		add_child(_preview)
	return _preview.step()
