class_name PauseMenu
extends Control
## Pause card (design 13): a hanging cloth card with a "PAUSED" plate over its
## pole and a red close (x) button, music and sound-effect sliders with icons,
## a HAPTICS check, a dashed divider, RESTART DUEL (wood), a square Home button
## (quit to home) and RESUME (gold). Laid out from the design's points.
## Solo: pauses the scene tree and keeps running itself (PROCESS_MODE_ALWAYS).
## LAN 1v1 (set_lan_mode): the live match keeps running behind it; no restart,
## and the Home button forfeits.

signal resume_pressed()
signal restart_pressed()
signal home_pressed()

## Design 13, in points on the 390 x 844 reference (card centred).
const CARD_X: float = 32.0
const CARD_W: float = 326.0
const POLE_Y: float = 199.5
const CARD_BOTTOM: float = 604.0

var _u: float = 1.0
var _card: _Card
var _tab: PanelContainer
var _tab_label: Label
var _close: Button
var _restart: Button
var _home: Button
var _resume: Button
var _note: Label
## [control, Rect2 in design points]
var _placed: Array = []
var _divider: _Divider


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_u = HudTheme.unit(get_viewport_rect().size)
	var u: float = _u
	add_child(UiStyle.backdrop(0.45))
	_card = _Card.new()
	_card.u = u
	add_child(_card)
	var p: ProfileData = SaveManager.profile
	_icon("music", Rect2(62.0, 256.0, 23.0, 23.0))
	var music := HSlider.new()
	_slider(music, p.music_volume, 268.0)
	music.value_changed.connect(func(x: float) -> void:
		SaveManager.profile.music_volume = x
		AudioManager.apply_volumes())
	_icon("sfx", Rect2(60.0, 316.0, 25.0, 24.0))
	var sfx := HSlider.new()
	_slider(sfx, p.sfx_volume, 328.0)
	sfx.value_changed.connect(func(x: float) -> void:
		SaveManager.profile.sfx_volume = x
		AudioManager.apply_volumes())
	_icon("haptics", Rect2(59.0, 375.0, 28.0, 26.0))
	var haptics: Button = UiKit.check_toggle("HAPTICS", u, p.haptics_enabled)
	haptics.add_theme_font_override("font", HudTheme.tracked(HudTheme.title_bold(), roundi(15.0 * u), 0.08))
	for state: String in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
		haptics.add_theme_color_override(state, HudTheme.LABEL)
	haptics.toggled.connect(func(on: bool) -> void: SaveManager.profile.haptics_enabled = on)
	_put(haptics, Rect2(102.0, 366.0, 228.0, 44.0))
	_divider = _Divider.new()
	_divider.u = u
	_put(_divider, Rect2(58.0, 428.0, 274.0, 2.0))
	_note = UiKit.text("Live 1v1 match continues in background", u, 13.0, HudTheme.LABEL, HORIZONTAL_ALIGNMENT_CENTER)
	_note.visible = false
	_put(_note, Rect2(58.0, 456.0, 274.0, 40.0))
	_restart = UiKit.wood_button("RESTART DUEL", u, "refresh", 62.5)
	_restart.add_theme_font_size_override("font_size", roundi(18.0 * u))
	_restart.pressed.connect(func() -> void: restart_pressed.emit())
	_put(_restart, Rect2(58.5, 446.5, 273.0, 62.5))
	_home = UiKit.wood_button("", u, "home", 65.5)
	_home.tooltip_text = "Quit to Home"
	_home.pressed.connect(func() -> void: home_pressed.emit())
	_put(_home, Rect2(58.5, 516.5, 71.0, 65.5))
	_resume = UiKit.gold_button("RESUME", u, "", 65.5)
	_resume.add_theme_font_size_override("font_size", roundi(22.0 * u))
	_resume.pressed.connect(func() -> void: resume_pressed.emit())
	_put(_resume, Rect2(142.0, 516.5, 189.5, 65.5))

	# "PAUSED" plate over the pole and the red close button.
	_tab = PanelContainer.new()
	var ts := StyleBoxFlat.new()
	ts.bg_color = Color("#6b3d22")
	ts.set_corner_radius_all(roundi(14.0 * u))
	ts.set_border_width_all(roundi(2.5 * u))
	ts.border_color = HudTheme.OUTLINE
	ts.shadow_color = HudTheme.WOOD_SHADOW
	ts.shadow_size = 1
	ts.shadow_offset = Vector2(0.0, 5.0 * u)
	ts.anti_aliasing = true
	_tab.add_theme_stylebox_override("panel", ts)
	_tab_label = UiKit.text("PAUSED", u, 21.0, HudTheme.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	_tab_label.add_theme_font_override("font", HudTheme.tracked(HudTheme.title_bold(), roundi(21.0 * u), 0.06))
	_tab_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_tab.add_child(_tab_label)
	_put(_tab, Rect2(120.5, 176.0, 149.0, 43.0))
	_close = UiKit.round_icon_button("close", u, 44.0, HudTheme.RED_BUTTON, Color("#f0a49c"), HudTheme.WHITE)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var cs := _close.get_theme_stylebox(state) as StyleBoxFlat
		if cs:
			cs.shadow_color = HudTheme.RED_SHADOW
	_close.tooltip_text = "Resume"
	_close.pressed.connect(func() -> void: resume_pressed.emit())
	_put(_close, Rect2(328.0, 180.0, 44.0, 44.0))
	resized.connect(_place)
	visibility_changed.connect(_place)
	visible = false


func _put(c: Control, r: Rect2) -> void:
	add_child(c)
	_placed.append([c, r])


func _icon(kind: String, r: Rect2) -> void:
	var ic := UiIcon.new()
	ic.kind = kind
	ic.color = HudTheme.LABEL
	_put(ic, r)


func _slider(sl: HSlider, value: float, center_y: float) -> void:
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = value
	UiKit.style_slider(sl, _u)
	_put(sl, Rect2(100.0, center_y - 22.0, 234.0, 44.0))


func _place() -> void:
	var u: float = _u
	var origin := Vector2((size.x - HudTheme.REFERENCE_SIZE.x * u) * 0.5, size.y * 0.5 - HudTheme.REFERENCE_SIZE.y * u * 0.5)
	var area := Rect2(Vector2(CARD_X - HudTheme.CLOTH_INSET, POLE_Y - HudTheme.FINIAL_RISE),
		Vector2(CARD_W + HudTheme.CLOTH_INSET * 2.0, CARD_BOTTOM - POLE_Y + HudTheme.FINIAL_RISE))
	_card.position = origin + area.position * u
	_card.size = area.size * u
	for it: Array in _placed:
		var c: Control = it[0]
		var r: Rect2 = it[1]
		c.position = origin + r.position * u
		c.size = r.size * u


## LAN 1v1: no Restart (the rival is live), Home forfeits, and a note that the
## match goes on.
func set_lan_mode(enabled: bool) -> void:
	_restart.visible = not enabled
	_home.tooltip_text = "Forfeit & Leave" if enabled else "Quit to Home"
	_tab_label.text = "MENU" if enabled else "PAUSED"
	_note.visible = enabled
	_place.call_deferred()



## Escape resumes. The duel screen is paused while this menu shows, so it
## cannot handle that key itself.
func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if visible and key and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		resume_pressed.emit()


class _Card extends Control:
	var u: float = 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		UiKit.draw_cloth(self, size, u, false, 0.0)


class _Divider extends Control:
	var u: float = 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		HudTheme.draw_dashed(self, PackedVector2Array([Vector2(0.0, size.y * 0.5), Vector2(size.x, size.y * 0.5)]),
			HudTheme.STITCH, 2.0 * u, 7.0 * u, 5.0 * u, false)
