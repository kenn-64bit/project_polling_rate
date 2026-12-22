extends Control
## Main menu (design 07). Behind it: its own live 3D scene, a wizard's camp
## (the PS1 home lake map in PS1View), not the duel arena.
## Top: the "a cozy wizard duel" ribbon above the POLLING RATE title. Centre:
## DUEL (gold, play icon), the rival picker (‹ Apprentice / Adept / Archmage ›
## with your record), 1 VS 1 HOTSPOT / WI-FI (red), GRIMOIRE (wood). Bottom-left:
## the Settings button; bottom-right: the rank badge. Picking a rival sets
## GameState.ai_tier and is remembered.

const DUEL_SCENE: String = "res://scenes/main/duel_screen.tscn"
const GRIMOIRE_SCENE: String = "res://scenes/main/grimoire_screen.tscn"
const LAN_LOBBY_SCENE: String = "res://scenes/main/lan_lobby_screen.tscn"
const SETTINGS_SCENE: String = "res://scenes/main/settings_screen.tscn"
## Measured on the design (points, 390 x 844).
const STACK_WIDTH: float = 290.0
const RIBBON_TOP: float = 172.0
const TITLE_CAP_TOP: float = 212.0
const STACK_TOP: float = 330.0
const STACK_GAP: float = 10.0
const CORNER_MARGIN: float = 16.0
const BOTTOM_MARGIN: float = 25.0

var _u: float = 1.0
var _background: Control
var _ribbon: PanelContainer
var _title: Label
var _stack: VBoxContainer
var _duel_button: Button
var _picker: RivalPicker
var _map_picker: MapPicker
var _settings_button: Button
var _rank_badge: PanelContainer
var _rank_label: Label
var _rank_sub: Label
var _selected_tier: int = GameState.AiTier.ADEPT


func _ready() -> void:
	get_tree().paused = false
	GameState.debug_player_ai_tier = -1
	# Home is always Solo: leaving a LAN duel or lobby ends the session.
	GameState.match_mode = GameState.MatchMode.SOLO_AI
	GameState.rival_name = ""
	LanSession.close_session()
	_selected_tier = clampi(SaveManager.profile.last_ai_tier, 0, 2)
	GameState.ai_tier = _selected_tier as GameState.AiTier
	_u = HudTheme.unit(get_viewport_rect().size)
	_build_background()
	_build()
	resized.connect(_place)
	_place.call_deferred()
	AudioManager.start_music()
	AudioManager.start_ambience()


# --- Background: the wizard's camp (3D) ---------------------------------------


func _build_background() -> void:
	# PS1 look: the home lake map (res://ps1/maps/home.scn) in the low-res PS1View; the menu
	# stays crisp above it. Weak phones get PS1Settings' Low preset (160p, 30 fps) instead of
	# the old static picture.
	var view: Control = preload("res://ps1/ps1_view.tscn").instantiate()
	add_child(view)
	view.call("load_map", "home")
	_background = view
	get_tree().create_timer(3.0).timeout.connect(PS1Settings.probe_and_adjust)


# --- Menu ----------------------------------------------------------------------


func _build() -> void:
	var u: float = _u
	_ribbon = PanelContainer.new()
	_ribbon.add_theme_stylebox_override("panel", UiKit.ribbon_style(u))
	var ribbon_text: Label = UiKit.text("a cozy wizard duel", u, HudTheme.RIBBON_FONT, HudTheme.LABEL, HORIZONTAL_ALIGNMENT_CENTER)
	ribbon_text.add_theme_font_override("font", HudTheme.title_font())
	ribbon_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_ribbon.add_child(ribbon_text)
	add_child(_ribbon)
	_title = UiKit.title("POLLING RATE", u)
	add_child(_title)

	_stack = VBoxContainer.new()
	_stack.add_theme_constant_override("separation", roundi(STACK_GAP * u))
	add_child(_stack)
	_duel_button = UiKit.gold_button("DUEL", u, "play", 68.0)
	_duel_button.add_theme_font_size_override("font_size", roundi(29.0 * u))
	_duel_button.pressed.connect(_start_duel)
	_stack.add_child(_duel_button)
	_picker = RivalPicker.new()
	_picker.setup(u, _selected_tier)
	_picker.tier_changed.connect(_select_tier)
	_stack.add_child(_picker)
	_map_picker = MapPicker.new()
	_map_picker.setup_map(u, SaveManager.profile.arena_map)
	_map_picker.map_changed.connect(PS1Settings.set_arena_map)
	_stack.add_child(_map_picker)
	var lan: Button = UiKit.red_button("1 VS 1 HOTSPOT / WI-FI", u, "wifi", 48.0)
	# Fredoka kerns "space + V" so tightly that "1 VS 1" read as "1VS 1": no kerning here.
	var no_kern := (HudTheme.title_bold() as FontVariation).duplicate() as FontVariation
	no_kern.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("kern"): 0}
	lan.add_theme_font_override("font", no_kern)
	lan.pressed.connect(func() -> void: ScrollTransition.go(LAN_LOBBY_SCENE, PS1Settings.LOBBY_TITLE))
	lan.add_theme_font_size_override("font_size", roundi(17.0 * u))
	_stack.add_child(lan)
	var grimoire: Button = UiKit.wood_button("GRIMOIRE", u, "book", 48.0)
	grimoire.pressed.connect(func() -> void: ScrollTransition.go(GRIMOIRE_SCENE, "Grimoire"))
	grimoire.add_theme_font_size_override("font_size", roundi(17.0 * u))
	_stack.add_child(grimoire)

	_settings_button = UiKit.round_icon_button("gear", u, 56.0)
	_settings_button.tooltip_text = "Settings"
	_settings_button.pressed.connect(open_settings)
	add_child(_settings_button)

	_rank_badge = PanelContainer.new()
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(HudTheme.TIMER_BG, 0.8)
	bs.set_corner_radius_all(roundi(16.0 * u))
	bs.content_margin_left = 10.0 * u
	bs.content_margin_right = 14.0 * u
	bs.content_margin_top = 6.0 * u
	bs.content_margin_bottom = 6.0 * u
	bs.anti_aliasing = true
	_rank_badge.add_theme_stylebox_override("panel", bs)
	_rank_badge.custom_minimum_size = Vector2(0.0, 50.0 * u)
	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", roundi(10.0 * u))
	_rank_badge.add_child(badge_row)
	var shield := UiIcon.new()
	shield.kind = "badge"
	shield.color = Color("#f0b23e")
	shield.custom_minimum_size = Vector2(26.0, 32.0) * u
	shield.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge_row.add_child(shield)
	var lines := VBoxContainer.new()
	lines.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lines.add_theme_constant_override("separation", roundi(-2.0 * u))
	badge_row.add_child(lines)
	_rank_label = UiKit.text("", u, 14.0, HudTheme.WHITE)
	_rank_label.add_theme_font_override("font", HudTheme.title_bold())
	_rank_sub = UiKit.text("", u, 13.0, Color("#d9dcd6"))
	for l: Label in [_rank_label, _rank_sub]:
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		lines.add_child(l)
	add_child(_rank_badge)
	_refresh()


func _place() -> void:
	var u: float = _u
	var insets: Vector4 = UiStyle.safe_insets(get_viewport())
	var w: float = size.x
	var h: float = size.y
	# Centre the 844 pt design column vertically on taller / shorter screens.
	var top: float = (h - HudTheme.REFERENCE_SIZE.y * u) * 0.5
	_ribbon.reset_size()
	_ribbon.position = Vector2((w - _ribbon.size.x) * 0.5, maxf(top + RIBBON_TOP * u, insets.y + 8.0 * u))
	_title.reset_size()
	_title.size.x = w
	var title_font: Font = _title.get_theme_font("font")
	var fs: int = _title.get_theme_font_size("font_size")
	# Label top so the caps start at TITLE_CAP_TOP (cap top = ascent - cap height).
	var cap_offset: float = title_font.get_ascent(fs) - fs * 0.7
	_title.position = Vector2(0.0, _ribbon.position.y + (TITLE_CAP_TOP - RIBBON_TOP) * u - cap_offset)
	var stack_w: float = minf(STACK_WIDTH * u, w - 40.0 * u)
	_stack.custom_minimum_size = Vector2(stack_w, 0.0)
	_stack.reset_size()
	_stack.position = Vector2((w - stack_w) * 0.5, _ribbon.position.y + (STACK_TOP - RIBBON_TOP) * u)
	var margin: float = CORNER_MARGIN * u
	var bottom: float = h - maxf(BOTTOM_MARGIN * u, insets.w + 8.0 * u)
	_settings_button.position = Vector2(margin + insets.x, bottom - _settings_button.size.y)
	_rank_badge.reset_size()
	_rank_badge.position = Vector2(w - margin - insets.z - _rank_badge.size.x, bottom - _rank_badge.size.y)


func _refresh() -> void:
	var p: ProfileData = SaveManager.profile
	_rank_label.text = p.record_rank_title()
	_rank_sub.text = "%d duels" % p.matches_played
	_picker.tier = _selected_tier
	_picker.refresh()


func _select_tier(tier: int) -> void:
	_selected_tier = tier
	GameState.ai_tier = tier as GameState.AiTier
	SaveManager.set_setting("last_ai_tier", tier)
	SaveManager.save()
	_refresh()


func selected_tier() -> int:
	return _selected_tier


func _start_duel() -> void:
	GameState.ai_tier = _selected_tier as GameState.AiTier
	SaveManager.save()
	ScrollTransition.go(DUEL_SCENE, ScrollTransition.duel_title())


func open_settings() -> void:
	ScrollTransition.go(SETTINGS_SCENE, "Settings")


## Android Back button / gesture (quit_on_go_back is off): leaves the app from
## this root menu.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		get_tree().quit()
