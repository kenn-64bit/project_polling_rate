extends Control
## Grimoire (design 11). Top: a "Grimoire" header (round back button) over the
## forest, then a scrollable list of the five rune cards: a glyph tile framed in
## the rune's colour, the name, a DAMAGE / DEFEND tag, the description, a stats
## line in the rune's colour, a "Draw:" hint and (debug builds) a sample count.
## The selected card has a 3 pt gold ring.
##
## Bottom (from y 462 on the 844 pt reference): a docked cloth "Practice pad"
## with a "Practising: <Rune>" pill, the Record samples toggle and Discard last,
## then one large edge-to-edge dark drawing area with a faint guide of the
## selected glyph and "Trace the <shape> in one stroke". Recognition results
## replace that hint line until the next pick.
##
## Tapping a card picks it as the practice target (tap it again for free
## practice: any rune). With nothing picked, the card of the last recognized
## rune gets the ring; a fizzle clears it.
##
## Debug builds: Record saves every glyph drawn while a card is picked as a
## labeled sample (StrokeRecorder) for training the rune CNN; an extra "Noise"
## card collects things that must not cast. "Discard last" drops a bad one.

const HOME_SCENE: String = "res://scenes/main/home_screen.tscn"
const PAD_SCENE: PackedScene = preload("res://scenes/ui/drawing_pad.tscn")
const BACKGROUND: Texture2D = preload("res://assets/sprites/backgrounds/menu_bg.svg")
## A press that moves further than this (px) is a scroll, not a tap.
const TAP_SLOP: float = 14.0
const GHOST_COLOR: Color = Color(1.0, 1.0, 1.0, 0.13)
const GHOST_LINE_WIDTH: float = 10.0
## Measured on the design (points).
const LIST_TOP: float = 77.0
const LIST_SIDE: float = 14.0
const CARD_GAP: float = 13.0
const PANEL_POLE_Y: float = 462.0
const PAD_TOP: float = 117.0 # from the panel's top edge
const CARD_BG: Color = Color("#5a3319")
const CARD_TEXT: Color = Color("#f6e6cf")
const COUNT_TEXT: Color = Color("#bfa58a")
const PAD_COLOR: Color = Color("#3a200f")
const HINT_GOLD: Color = Color("#ffd36b")
const HINT_SUB: Color = Color("#c8ac8a")
const PILL_INK: Color = Color("#1d2a3a")
const DEFEND_TAG: Color = Color("#3f7a3a")

var _u: float = 1.0
var _insets := Vector4.ZERO
var _list: VBoxContainer
var _scroll: ScrollContainer
var _back: Button
var _title: Label
var _panel: _PracticePanel
var _panel_title: Label
var _pill: PanelContainer
var _pill_label: Label
var _pad_area: Control
var _rows: Dictionary = {} # rune -> PanelContainer
var _card_title: Label
var _card_body: Label
var _pad: Control
var _ghost: GlyphIcon
var _highlight_tween: Tween
## Practice target (tapped card), or &"" for free practice.
var _pinned: StringName = &""
## Card lit for the last recognized rune (only while nothing is pinned).
var _highlighted: StringName = &""
var _recording: bool = false
var _record_toggle: Button
var _discard: Button
var _count_labels: Dictionary = {} # label -> Label
var _press_pos: Vector2 = Vector2.ZERO
var _press_rune: StringName = &""


func _ready() -> void:
	get_tree().paused = false
	_u = HudTheme.unit(get_viewport_rect().size)
	var u: float = _u
	var bg := TextureRect.new()
	bg.texture = BACKGROUND
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var shade := ColorRect.new()
	shade.color = Color(0.13, 0.11, 0.06, 0.8)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	# Rune cards (scroll), under the practice panel.
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	add_child(_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", roundi(LIST_SIDE * u))
	margin.add_theme_constant_override("margin_right", roundi(LIST_SIDE * u))
	margin.add_theme_constant_override("margin_top", roundi(3.0 * u))
	margin.add_theme_constant_override("margin_bottom", roundi(24.0 * u))
	_scroll.add_child(margin)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", roundi(CARD_GAP * u))
	margin.add_child(_list)

	# Header: round back button + title.
	_back = UiKit.round_icon_button("back", u, 44.0)
	_back.tooltip_text = "Home"
	_back.pressed.connect(func() -> void: ScrollTransition.go(HOME_SCENE, String(PS1Settings.MAP_INFO["home"]["name"])))
	add_child(_back)
	_title = UiKit.header_title("Grimoire", u)
	add_child(_title)

	# Practice pad panel (docked cloth), drawn over the list.
	_panel = _PracticePanel.new()
	_panel.u = u
	add_child(_panel)
	_panel_title = UiKit.text("Practice pad", u, 18.0, HudTheme.CREAM)
	_panel_title.add_theme_font_override("font", HudTheme.title_bold())
	_panel_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_panel.add_child(_panel_title)
	_pill = PanelContainer.new()
	_pill_label = UiKit.text("", u, 13.0, PILL_INK, HORIZONTAL_ALIGNMENT_CENTER)
	_pill_label.add_theme_font_override("font", HudTheme.title_font())
	_pill_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_pill.add_child(_pill_label)
	_panel.add_child(_pill)
	if OS.is_debug_build():
		_build_recorder(_panel)
	_pad_area = Panel.new()
	var pad_style := StyleBoxFlat.new()
	pad_style.bg_color = PAD_COLOR
	pad_style.shadow_color = Color(0.0, 0.0, 0.0, 0.25)
	pad_style.shadow_size = roundi(6.0 * u)
	_pad_area.add_theme_stylebox_override("panel", pad_style)
	_pad_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_pad_area)
	_ghost = GlyphIcon.new()
	_ghost.line_width = GHOST_LINE_WIDTH * u
	_ghost.padding = 0.0
	_ghost.glow = false
	_ghost.color = GHOST_COLOR
	_ghost.visible = false
	_pad_area.add_child(_ghost)
	_card_title = UiKit.text("", u, 15.0, HINT_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_card_title.add_theme_font_override("font", HudTheme.title_font())
	_pad_area.add_child(_card_title)
	_card_body = UiKit.text("", u, 12.0, HINT_SUB, HORIZONTAL_ALIGNMENT_CENTER)
	_card_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_pad_area.add_child(_card_body)
	_pad = PAD_SCENE.instantiate()
	_pad.set("plain", true)
	_pad_area.add_child(_pad)

	EventBus.recognition_completed.connect(_on_recognition_completed)
	EventBus.sample_recorded.connect(func(_label: StringName, _total: int) -> void: _update_counts())
	tree_exiting.connect(func() -> void: GameState.recording_label = &"")
	_build_list()
	set_pinned(RuneTemplates.all_runes()[0])
	resized.connect(_place_safe_area)
	_place_safe_area.call_deferred()


## Android Back button / gesture (quit_on_go_back is off): back to Home.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		ScrollTransition.go(HOME_SCENE, String(PS1Settings.MAP_INFO["home"]["name"]))


func _place_safe_area() -> void:
	apply_safe_area(UiStyle.safe_insets(get_viewport()))


## Lays the screen out from the design numbers, keeping the header clear of
## notches and the pad clear of the gesture bar. insets: x = left, y = top,
## z = right, w = bottom.
func apply_safe_area(insets: Vector4) -> void:
	_insets = insets
	var u: float = _u
	var w: float = size.x
	var h: float = size.y
	var top: float = maxf(insets.y, 0.0)
	_back.position = Vector2(12.0 * u + insets.x, top + 16.0 * u)
	_title.reset_size()
	_title.position = Vector2(_back.position.x + 57.0 * u, _back.position.y + (_back.size.y - _title.size.y) * 0.5 - 3.0 * u)
	var list_top: float = top + LIST_TOP * u
	# The panel takes the bottom 382 pt of the 844 design (more on tall screens).
	var panel_top: float = maxf(h - (HudTheme.REFERENCE_SIZE.y - PANEL_POLE_Y) * u, list_top + 200.0 * u) - HudTheme.FINIAL_RISE * u
	_scroll.position = Vector2(insets.x, list_top - 3.0 * u)
	_scroll.size = Vector2(w - insets.x - insets.z, panel_top + 14.0 * u - _scroll.position.y)
	_panel.position = Vector2(0.0, panel_top)
	_panel.size = Vector2(w, h - panel_top)
	var side: float = 22.0 * u
	_panel_title.reset_size()
	_panel_title.position = Vector2(side + insets.x, 55.0 * u - _baseline(_panel_title))
	_pill.reset_size()
	_pill.size.y = 20.0 * u
	_pill.position = Vector2(w - side - insets.z - _pill.size.x, 38.5 * u)
	if _record_toggle:
		_record_toggle.reset_size()
		_record_toggle.position = Vector2(25.0 * u + insets.x, 88.0 * u - _record_toggle.size.y * 0.5)
		_discard.size = Vector2(94.0, 33.0) * u
		_discard.position = Vector2(w - side - insets.z - _discard.size.x, 71.5 * u)
	var pad_rect := Rect2(Vector2(8.0 * u, PAD_TOP * u), Vector2(w - 16.0 * u, _panel.size.y - PAD_TOP * u))
	_pad_area.position = pad_rect.position
	_pad_area.size = pad_rect.size
	var pad_h: float = pad_rect.size.y
	var ghost_side: float = 106.0 * u
	_ghost.size = Vector2.ONE * ghost_side
	_ghost.position = Vector2((pad_rect.size.x - ghost_side) * 0.5, pad_h * 0.46 - ghost_side * 0.5)
	var text_w: float = minf(340.0 * u, pad_rect.size.x - 24.0 * u)
	_card_title.custom_minimum_size.x = text_w
	_card_body.custom_minimum_size.x = text_w
	_card_title.reset_size()
	_card_body.reset_size()
	_card_title.position = Vector2((pad_rect.size.x - text_w) * 0.5, pad_h * 0.733 - _baseline(_card_title))
	_card_body.position = Vector2((pad_rect.size.x - text_w) * 0.5, _card_title.position.y + _card_title.size.y + 2.0 * u)
	_pad.position = Vector2.ZERO
	_pad.size = Vector2(pad_rect.size.x, pad_h - maxf(insets.w, 0.0))


## Distance from a label's top to its first baseline.
func _baseline(l: Label) -> float:
	var f: Font = l.get_theme_font("font")
	var fs: int = l.get_theme_font_size("font_size")
	return (l.size.y - f.get_height(fs)) * 0.5 + f.get_ascent(fs) if l.size.y > 0.0 else f.get_ascent(fs)


# --- Practice target ---------------------------------------------------------------

func pinned_rune() -> StringName:
	return _pinned


func highlighted_rune() -> StringName:
	return _highlighted


## Pins `rune` as the practice target, or unpins it if it already is.
func toggle_pin(rune: StringName) -> void:
	set_pinned(&"" if _pinned == rune else rune)


## Pins a practice target (&"" unpins): shows its ghost on the pad and keeps
## its card lit.
func set_pinned(rune: StringName) -> void:
	_pinned = rune
	_highlighted = &""
	_ghost.visible = rune != &"" and rune != StrokeRecorder.NOISE
	if _ghost.visible:
		_ghost.rune = rune
	var pill_style := StyleBoxFlat.new()
	var has_rune: bool = rune != &"" and rune != StrokeRecorder.NOISE
	pill_style.bg_color = HudTheme.rune_color(rune) if has_rune else HudTheme.LABEL
	pill_style.set_corner_radius_all(roundi(10.0 * _u))
	pill_style.content_margin_left = 18.0 * _u
	pill_style.content_margin_right = 18.0 * _u
	pill_style.anti_aliasing = true
	_pill.add_theme_stylebox_override("panel", pill_style)
	_pill_label.text = "Practising: %s" % _label_name(rune) if rune != &"" else "Any rune"
	_set_title(_idle_title(), HINT_GOLD)
	_card_body.text = _idle_text()
	_sync_recording()
	_refresh_rows(rune)
	if is_node_ready() and size.x > 0.0:
		_place_safe_area.call_deferred()


func _idle_title() -> String:
	if _pinned == StrokeRecorder.NOISE:
		return "Draw things that must NOT cast"
	if _pinned != &"":
		return "Trace the %s in one stroke" % shape_name(_pinned)
	return "Draw any rune in one stroke"


func _idle_text() -> String:
	if _pinned == StrokeRecorder.NOISE:
		return "Scribbles, lines, taps, one bar of a Z, half an O."
	return "Read the moment you lift your finger · tap a rune above to switch"


## The shape a rune is drawn as, for the pad hint.
static func shape_name(rune: StringName) -> String:
	match rune:
		&"fire":
			return "peak"
		&"water":
			return "spiral"
		&"lightning":
			return "Z"
		&"earth":
			return "infinity loop"
		&"aegis":
			return "circle"
	return "rune"


## Tap (press and release without scrolling) on a spell card toggles its pin.
## Mouse events only: touches arrive as emulated mouse events too, so a tap is
## seen once. The card passes events on, so the list still scrolls.
func _on_row_input(event: InputEvent, rune: StringName) -> void:
	var button := event as InputEventMouseButton
	if button == null or button.button_index != MOUSE_BUTTON_LEFT:
		return
	if button.pressed:
		_press_pos = button.global_position
		_press_rune = rune
	elif _press_rune == rune and button.global_position.distance_to(_press_pos) <= TAP_SLOP:
		_press_rune = &""
		toggle_pin(rune)


# --- Spell list ------------------------------------------------------------------

func _build_list() -> void:
	for spell: SpellData in SpellRegistry.all():
		var row: PanelContainer = _spell_row(spell)
		_rows[spell.rune] = row
		_list.add_child(row)
	if OS.is_debug_build():
		var noise: PanelContainer = _noise_row()
		_rows[StrokeRecorder.NOISE] = noise
		_list.add_child(noise)
	_update_counts()
	_refresh_rows(&"")


func _card(rune: StringName) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.gui_input.connect(_on_row_input.bind(rune))
	return panel


func _spell_row(spell: SpellData) -> PanelContainer:
	var u: float = _u
	var color: Color = HudTheme.rune_color(spell.rune)
	var panel: PanelContainer = _card(spell.rune)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(10.0 * u))
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_child(row)
	# Glyph tile: dark, framed in the rune's colour.
	var tile := PanelContainer.new()
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ts := StyleBoxFlat.new()
	ts.bg_color = PAD_COLOR
	ts.set_corner_radius_all(roundi(12.0 * u))
	ts.set_border_width_all(roundi(2.0 * u))
	ts.border_color = color
	ts.anti_aliasing = true
	tile.add_theme_stylebox_override("panel", ts)
	tile.custom_minimum_size = Vector2.ONE * 54.0 * u
	tile.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(tile)
	var icon := GlyphIcon.new()
	icon.rune = spell.rune
	icon.color = color
	icon.glow = false
	icon.line_width = 3.0 * u
	icon.padding = 14.0 * u
	icon.custom_minimum_size = Vector2.ONE * 50.0 * u
	tile.add_child(icon)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_PASS
	text.add_theme_constant_override("separation", roundi(3.0 * u))
	row.add_child(text)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_PASS
	text.add_child(head)
	var name_label: Label = UiKit.text(spell.display_name, u, 16.0, HudTheme.CREAM)
	name_label.add_theme_font_override("font", HudTheme.title_bold())
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(name_label)
	var defend: bool = spell.kind == SpellData.Kind.BARRIER
	var tag_panel := PanelContainer.new()
	tag_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tag_style := StyleBoxFlat.new()
	tag_style.bg_color = DEFEND_TAG if defend else HudTheme.RED_BUTTON
	tag_style.set_corner_radius_all(roundi(8.0 * u))
	tag_style.content_margin_left = 8.0 * u
	tag_style.content_margin_right = 8.0 * u
	tag_style.anti_aliasing = true
	tag_panel.add_theme_stylebox_override("panel", tag_style)
	tag_panel.custom_minimum_size = Vector2(62.0, 15.0) * u
	var tag_label: Label = UiKit.text("DEFEND" if defend else "DAMAGE", u, 9.0, HudTheme.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	tag_label.add_theme_font_override("font", HudTheme.tracked(HudTheme.title_bold(), roundi(9.0 * u), 0.1))
	tag_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	tag_panel.add_child(tag_label)
	head.add_child(tag_panel)
	var desc: Label = UiKit.text(spell.description, u, 12.0, CARD_TEXT)
	desc.add_theme_constant_override("line_spacing", roundi(3.0 * u))
	text.add_child(desc)
	var stats: Label = UiKit.text(stat_line(spell), u, 11.5, color)
	stats.add_theme_font_override("font", HudTheme.body_medium(500))
	text.add_child(stats)
	var draw := RichTextLabel.new()
	draw.bbcode_enabled = true
	draw.fit_content = true
	draw.scroll_active = false
	draw.mouse_filter = Control.MOUSE_FILTER_PASS
	draw.add_theme_font_override("normal_font", HudTheme.body_font())
	draw.add_theme_font_override("bold_font", HudTheme.body_medium(700))
	draw.add_theme_font_size_override("normal_font_size", roundi(11.0 * u))
	draw.add_theme_font_size_override("bold_font_size", roundi(11.0 * u))
	draw.add_theme_color_override("default_color", HudTheme.SECONDARY)
	draw.add_theme_constant_override("line_separation", roundi(3.0 * u))
	draw.text = "[b][color=#ffd9a0]Draw:[/color][/b] %s" % RuneTemplates.how_to_draw(spell.rune)
	text.add_child(draw)
	_add_row_extras(text, spell.rune)
	return panel


## Sample count (debug builds) under a card's text.
func _add_row_extras(text: VBoxContainer, label: StringName) -> void:
	if OS.is_debug_build():
		var count: Label = UiKit.text("", _u, 10.0, COUNT_TEXT)
		text.add_child(count)
		_count_labels[label] = count


## Debug builds: the "not a rune" card for recording noise samples.
func _noise_row() -> PanelContainer:
	var panel: PanelContainer = _card(StrokeRecorder.NOISE)
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_child(text)
	var name_label: Label = UiKit.text("Noise (not a rune)", _u, 16.0, HudTheme.CREAM)
	name_label.add_theme_font_override("font", HudTheme.title_bold())
	text.add_child(name_label)
	text.add_child(UiKit.text("Recording only: scribbles, lines, taps and partial strokes the game must never cast.",
		_u, 12.0, CARD_TEXT))
	_add_row_extras(text, StrokeRecorder.NOISE)
	return panel


# --- Recording (debug builds) -------------------------------------------------------

func _build_recorder(parent: Control) -> void:
	_record_toggle = UiKit.check_toggle("Record samples", _u, false, true, 15.0)
	_record_toggle.toggled.connect(set_recording)
	parent.add_child(_record_toggle)
	_discard = Button.new()
	_discard.text = "Discard last"
	_discard.focus_mode = Control.FOCUS_NONE
	_discard.add_theme_font_override("font", HudTheme.title_font())
	_discard.add_theme_font_size_override("font_size", roundi(14.0 * _u))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		_discard.add_theme_color_override(state, HudTheme.LABEL)
	_discard.add_theme_color_override("font_disabled_color", Color("#a88762"))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var st := StyleBoxFlat.new()
		st.bg_color = CARD_BG.darkened(0.08) if state.contains("pressed") else CARD_BG
		st.set_corner_radius_all(roundi(10.0 * _u))
		st.anti_aliasing = true
		_discard.add_theme_stylebox_override(state, st)
	_discard.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	UiKit.gloss(_discard, _u)
	_discard.disabled = true
	_discard.pressed.connect(_discard_last)
	parent.add_child(_discard)


## Records every glyph drawn while a card is pinned, labeled with that card.
func set_recording(on: bool) -> void:
	_recording = on
	if _record_toggle:
		_record_toggle.set_pressed_no_signal(on)
	_sync_recording()


func is_recording() -> bool:
	return _recording and GameState.recording_label != &""


func _sync_recording() -> void:
	GameState.recording_label = _pinned if _recording and _pinned != &"" else &""


func _discard_last() -> void:
	if StrokeRecorder.discard_last():
		_set_title("Sample discarded", Palette.UI_CREAM)
	_update_counts()


func _update_counts() -> void:
	var counts: Dictionary = StrokeRecorder.count_by_rune()
	for key: Variant in _count_labels:
		var label: Label = _count_labels[key]
		label.text = "%d samples recorded" % int(counts.get(key, 0))
	if _discard:
		_discard.disabled = StrokeRecorder.last_saved_path == ""


static func _label_name(label: StringName) -> String:
	return "Noise" if label == StrokeRecorder.NOISE else RuneTemplates.display_name(label)


## Restyles every card: the picked (or last recognized) one gets the 3 pt
## gold ring. `flash` (if any) pulses and scrolls into view.
func _refresh_rows(flash: StringName) -> void:
	if _highlight_tween:
		_highlight_tween.kill()
	var lit: StringName = _pinned if _pinned != &"" else _highlighted
	for key: Variant in _rows:
		var rune: StringName = key
		var row: PanelContainer = _rows[rune]
		row.modulate = Color.WHITE
		var style := StyleBoxFlat.new()
		style.bg_color = CARD_BG
		style.set_corner_radius_all(roundi(16.0 * _u))
		style.anti_aliasing = true
		style.content_margin_left = 10.0 * _u
		style.content_margin_right = 10.0 * _u
		style.content_margin_top = 10.0 * _u
		style.content_margin_bottom = 10.0 * _u
		if rune == lit:
			style.set_border_width_all(roundi(3.0 * _u))
			style.border_color = HudTheme.GOLD_BUTTON
			style.set_expand_margin_all(2.0 * _u)
			style.set_corner_radius_all(roundi(18.0 * _u))
		else:
			style.shadow_color = HudTheme.WOOD_SHADOW
			style.shadow_size = 1
			style.shadow_offset = Vector2(0.0, 4.0 * _u)
		row.add_theme_stylebox_override("panel", style)
	var target: PanelContainer = _rows.get(flash)
	if target and flash != _pinned:
		target.modulate = Color(1.25, 1.25, 1.1)
		_highlight_tween = create_tween()
		_highlight_tween.tween_property(target, "modulate", Color.WHITE, 0.6)
		_scroll.ensure_control_visible(target)


# --- Practice results ------------------------------------------------------------

func _on_recognition_completed(result: RuneRecognizer.Result) -> void:
	var details: String = "Confidence %d%% · margin %d%% · %d stroke%s" % [
		roundi(result.score * 100.0), roundi(result.margin * 100.0), result.stroke_count, "" if result.stroke_count == 1 else "s"]
	if _pinned != &"":
		_show_practice_result(result, details)
		return
	if result.is_match():
		var spell: SpellData = SpellRegistry.for_rune(result.rune)
		_set_title(spell.display_name, spell.color.lightened(0.35))
		_card_body.text = details
		_highlighted = result.rune
		_refresh_rows(result.rune)
		return
	_set_title("Fizzle", Palette.FIZZLE.lightened(0.4))
	_card_body.text = "%s\n%s" % [_fizzle_reason(result), details]
	# A fizzle clears the highlight, so it never looks stuck on an old cast.
	_highlighted = &""
	_refresh_rows(&"")


## Judges an attempt against the pinned target.
func _show_practice_result(result: RuneRecognizer.Result, details: String) -> void:
	var saved: String = " · saved" if is_recording() else ""
	if _pinned == StrokeRecorder.NOISE:
		var cast: bool = result.is_match()
		_set_title("Would cast %s!" % RuneTemplates.display_name(result.rune) if cast else "Fizzle - good",
			Palette.FIZZLE.lightened(0.4) if not cast else Palette.rune_color(result.rune).lightened(0.35))
		_card_body.text = details + saved
		_refresh_rows(&"")
		return
	var wanted: String = RuneTemplates.display_name(_pinned)
	if result.is_match() and result.rune == _pinned:
		_set_title("%s - matched!" % wanted, Palette.rune_color(_pinned).lightened(0.35))
		_card_body.text = details + saved
		_refresh_rows(_pinned)
		return
	if result.is_match():
		_set_title("Got %s" % RuneTemplates.display_name(result.rune), Palette.rune_color(result.rune).lightened(0.35))
		_card_body.text = "Wanted %s.\n%s" % [wanted, details]
	else:
		_set_title("Fizzle", Palette.FIZZLE.lightened(0.4))
		_card_body.text = "Wanted %s. %s\n%s" % [wanted, _fizzle_reason(result), details]
	_refresh_rows(&"")


func _set_title(text: String, color: Color) -> void:
	_card_title.text = text
	_card_title.add_theme_color_override("font_color", color)


static func _fizzle_reason(result: RuneRecognizer.Result) -> String:
	var why: String = "Too short - draw a bigger rune."
	match result.reject_reason:
		RuneRecognizer.REJECT_LOW_CONFIDENCE:
			why = "Not clear enough."
		RuneRecognizer.REJECT_AMBIGUOUS:
			why = "Too close between two runes."
	if result.reject_reason != RuneRecognizer.REJECT_TOO_SHORT and RuneTemplates.all_runes().has(result.best_guess):
		why += " Closest: %s." % RuneTemplates.display_name(result.best_guess)
	return why


static func stat_line(spell: SpellData) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if spell.damage > 0.0:
		parts.append("%d dmg" % int(spell.damage))
	parts.append("+%d%% instability" % int(spell.instability_cost))
	match spell.kind:
		SpellData.Kind.PROJECTILE:
			parts.append("projectile" if spell.speed >= 5.0 else "slow projectile")
		SpellData.Kind.INSTANT:
			parts.append("instant")
		SpellData.Kind.BARRIER:
			parts.append("barrier %.1f s" % spell.barrier_time)
	return " · ".join(parts)


## The docked cloth behind the practice pad.
class _PracticePanel extends Control:
	var u: float = 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		UiKit.draw_cloth(self, size, u, true, 0.0)
