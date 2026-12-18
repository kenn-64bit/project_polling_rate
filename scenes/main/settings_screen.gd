extends Control
## Settings (design 12). Header over the forest: a round back button and the
## "Settings" title. Below, a docked cloth panel (from y 78 on the 844 pt
## reference) with three dark section boxes:
## * MATCH: Overtime on any unfinished match, Haptics (vibration), Graphics, Retro (PS1) ›.
## * SOUND: Sound effects, Spell sounds, Music (sliders with a % value).
## Retro (PS1) is a second page in this screen (master switch, parts, effects); Back returns to the main page.
## * CASTING: Stroke trail brightness, Recognizer debug panel.
## Then the version. Back (top-left, or Android Back) saves and returns Home.
## Positions are the design's, in points (times u).

const HOME_SCENE: String = "res://scenes/main/home_screen.tscn"
const BACKGROUND: Texture2D = preload("res://assets/sprites/backgrounds/menu_bg.svg")
const POLE_Y: float = 78.0
const SECTION_X: float = 22.0
const SECTION_W: float = 346.0
const ROW_X: float = 14.0 # text inset inside a section
const ROW_RIGHT: float = 15.5
const SECTION_BG: Color = Color("#5a3319")
const PCT_COLOR: Color = Color("#e8cfae")

var _u: float = 1.0
var _panel: _Cloth
var _back: Button
var _title: Label
## [section Panel, top (pt, from the pole), height (pt)]
var _sections: Array = []
## [control, section index, kind ("label"/"toggle"/"text"/"pct"/"slider"), y (pt in section)]
var _items: Array = []
var _version: Button


func _ready() -> void:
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
	shade.color = Color(0.06, 0.1, 0.05, 0.62)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	_back = UiKit.round_icon_button("back", u, 44.0)
	_back.tooltip_text = "Back"
	_back.pressed.connect(_leave)
	add_child(_back)
	_title = UiKit.header_title("Settings", u)
	add_child(_title)
	_panel = _Cloth.new()
	_panel.u = u
	add_child(_panel)

	_build()
	resized.connect(_place)
	_place.call_deferred()


## Which page shows: "main" or "retro" (Settings > Retro (PS1)).
var _page := "main"
var _version_y := 724.0


## Clears the panel and builds the current page.
func _build() -> void:
	for c: Node in _panel.get_children():
		c.queue_free()
	_sections.clear()
	_items.clear()
	_version = null
	_title.text = "Retro (PS1)" if _page == "retro" else "Settings"
	if _page == "retro":
		_build_retro()
	else:
		_build_main()
	if is_node_ready():
		_place.call_deferred()


func _build_main() -> void:
	var u: float = _u
	var p: ProfileData = SaveManager.profile
	var match_box: int = _section("MATCH", 34.0, 210.0)
	_toggle(match_box, 52.0, "Overtime on any unfinished match", p.overtime_on_any_unfinished,
		func(on: bool) -> void: SaveManager.profile.overtime_on_any_unfinished = on)
	_toggle(match_box, 96.0, "Haptics (vibration)", p.haptics_enabled,
		func(on: bool) -> void: SaveManager.profile.haptics_enabled = on)
	# Graphics Low / Medium / High: PS1 resolution + frame-rate cap (Low = 30 fps).
	_selector(match_box, 140.0, "Graphics", ["Low", "Medium", "High"], ["low", "medium", "high"].find(PS1Settings.preset),
		func(i: int) -> void: PS1Settings.set_preset(["low", "medium", "high"][i]))
	_link(match_box, 184.0, "Retro (PS1)", "On" if PS1Settings.enabled else "Off", func() -> void:
		_page = "retro"
		_build())
	var sound: int = _section("SOUND", 256.0, 224.0)
	_slider(sound, 50.0, "Sound effects", p.sfx_volume, func(x: float) -> void: SaveManager.profile.sfx_volume = x)
	_slider(sound, 112.0, "Spell sounds", p.spell_sfx_volume, func(x: float) -> void: SaveManager.profile.spell_sfx_volume = x)
	_slider(sound, 174.0, "Music", p.music_volume, func(x: float) -> void: SaveManager.profile.music_volume = x)
	var debug: bool = OS.is_debug_build() # the recognizer panel is a debug-build tool only
	var casting_h: float = 222.0 if debug else 180.0
	var casting: int = _section("CASTING", 492.0, casting_h)
	_slider(casting, 50.0, "Stroke trail brightness", p.trail_brightness, func(x: float) -> void: SaveManager.profile.trail_brightness = x)
	_color_row(casting, 116.0)
	if debug:
		_toggle(casting, 196.0, "Recognizer debug panel", p.debug_panel,
			func(on: bool) -> void: SaveManager.profile.debug_panel = on)
	_version_y = 492.0 + casting_h + 28.0
	# Version line doubles as the Diagnostics button (crash log viewer).
	var crashed: bool = CrashLog.previous_run_crashed
	_version = Button.new()
	_version.flat = true
	_version.focus_mode = Control.FOCUS_NONE
	_version.text = "Polling Rate v%s  ·  %s" % [str(ProjectSettings.get_setting("application/config/version", "")),
		"Last run crashed: tap for diagnostics" if crashed else "Diagnostics"]
	_version.add_theme_font_size_override("font_size", roundi(13.0 * u))
	var vcol: Color = Color("#ff9a8a") if crashed else PCT_COLOR
	for k: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_version.add_theme_color_override(k, vcol)
	_version.pressed.connect(_show_diagnostics)
	_panel.add_child(_version)


## Retro (PS1): master switch, "All PS1", then which parts are drawn PS1-style and which effects.
func _build_retro() -> void:
	var look: int = _section("PS1 LOOK", 34.0, 122.0 if PS1Settings.enabled else 78.0)
	_toggle(look, 52.0, "PS1 look", PS1Settings.enabled, func(on: bool) -> void:
		PS1Settings.set_option("enabled", on)
		_build.call_deferred())
	if not PS1Settings.enabled:
		return
	_toggle(look, 96.0, "All PS1 (everything retro)", PS1Settings.all_ps1(), func(on: bool) -> void:
		if on:
			PS1Settings.set_all(true)
		else:
			PS1Settings.set_option("spells_ps1", false) # back to the default mix: HD spells
		_build.call_deferred())
	var parts: int = _section("PS1 PARTS", 168.0, 210.0)
	var rows: Array = [["Background / map", "world_ps1"], ["Wizards", "wizards_ps1"], ["Spells", "spells_ps1"], ["Page transition", "scroll_ps1"]]
	for i: int in rows.size():
		_retro_toggle(parts, 52.0 + 44.0 * i, rows[i][0], rows[i][1])
	var fx: int = _section("PS1 EFFECTS", 390.0, 210.0)
	rows = [["Vertex wobble", "snap"], ["Texture warp", "affine"], ["Colour dither", "dither"], ["Distance fog", "fog"]]
	for i: int in rows.size():
		_retro_toggle(fx, 52.0 + 44.0 * i, rows[i][0], rows[i][1])


func _retro_toggle(section: int, y: float, text: String, key: String) -> void:
	_toggle(section, y, text, bool(PS1Settings.get(key)), func(on: bool) -> void:
		PS1Settings.set_option(key, on)
		_build.call_deferred()) # refresh "All PS1"


## A row "Name      Value  ›" that opens a sub-page.
func _link(section: int, center_y: float, text: String, value_text: String, on_press: Callable) -> void:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		EventBus.ui_clicked.emit()
		on_press.call())
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", roundi(8.0 * _u))
	b.add_child(row)
	var name_label: Label = UiKit.text(text, _u, 15.0, HudTheme.CREAM)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(name_label)
	var value: Label = UiKit.text(value_text, _u, 15.0, PCT_COLOR, HORIZONTAL_ALIGNMENT_RIGHT)
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(value)
	var arrow: Button = UiKit.round_icon_button("forward", _u, 32.0)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arrow)
	(_sections[section][0] as Control).add_child(b)
	_items.append([b, section, "toggle", center_y])


## A dark section box `top` pt below the pole; returns its index.
func _section(text: String, top: float, height: float) -> int:
	var box := Panel.new()
	var st := StyleBoxFlat.new()
	st.bg_color = SECTION_BG
	st.set_corner_radius_all(roundi(16.0 * _u))
	st.anti_aliasing = true
	box.add_theme_stylebox_override("panel", st)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	_sections.append([box, top, height])
	var idx: int = _sections.size() - 1
	var l: Label = UiKit.text(text, _u, 11.5, HudTheme.LABEL)
	l.add_theme_font_override("font", HudTheme.tracked(HudTheme.title_bold(), roundi(11.5 * _u), 0.08))
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(l)
	_items.append([l, idx, "label", 24.0])
	return idx


func _toggle(section: int, center_y: float, text: String, value: bool, on_change: Callable) -> void:
	var t: Button = UiKit.check_toggle(text, _u, value)
	t.toggled.connect(func(on: bool) -> void: on_change.call(on))
	(_sections[section][0] as Control).add_child(t)
	_items.append([t, section, "toggle", center_y])


## A row "Name      ‹ Value ›" that steps through `options` (wraps around).
func _selector(section: int, center_y: float, text: String, options: Array, index: int, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(8.0 * _u))
	var name_label: Label = UiKit.text(text, _u, 15.0, HudTheme.CREAM)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(name_label)
	var value: Label = UiKit.text("", _u, 15.0, HudTheme.CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	value.add_theme_font_override("font", HudTheme.title_bold())
	value.custom_minimum_size = Vector2(70.0 * _u, 0.0)
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var state := {"i": clampi(index, 0, options.size() - 1)}
	value.text = str(options[state["i"]])
	for d: int in [-1, 1]:
		var b: Button = UiKit.round_icon_button("back" if d < 0 else "forward", _u, 32.0)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(func() -> void:
			state["i"] = (int(state["i"]) + d + options.size()) % options.size()
			value.text = str(options[state["i"]])
			on_change.call(int(state["i"])))
		row.add_child(b)
		if d < 0:
			row.add_child(value)
	(_sections[section][0] as Control).add_child(row)
	_items.append([row, section, "toggle", center_y])


func _slider(section: int, baseline: float, text: String, value: float, on_change: Callable) -> void:
	var box: Control = _sections[section][0]
	var name_label: Label = UiKit.text(text, _u, 15.0, HudTheme.CREAM)
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(name_label)
	_items.append([name_label, section, "text", baseline])
	var pct: Label = UiKit.text("", _u, 15.0, PCT_COLOR, HORIZONTAL_ALIGNMENT_RIGHT)
	pct.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(pct)
	_items.append([pct, section, "pct", baseline])
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	UiKit.style_slider(s, _u)
	pct.text = "%d%%" % roundi(value * 100.0)
	s.value_changed.connect(func(x: float) -> void:
		pct.text = "%d%%" % roundi(x * 100.0)
		on_change.call(x)
		AudioManager.apply_volumes())
	box.add_child(s)
	_items.append([s, section, "slider", baseline + 27.0])


func _place() -> void:
	var u: float = _u
	var insets: Vector4 = UiStyle.safe_insets(get_viewport())
	var top: float = insets.y
	_back.position = Vector2(12.0 * u + insets.x, top + 16.0 * u)
	_title.reset_size()
	_title.position = Vector2(_back.position.x + 57.0 * u, _back.position.y + (_back.size.y - _title.size.y) * 0.5 - 3.0 * u)
	var pole_y: float = top + POLE_Y * u
	_panel.position = Vector2(0.0, pole_y - HudTheme.FINIAL_RISE * u)
	_panel.size = Vector2(size.x, size.y - _panel.position.y)
	var origin: float = HudTheme.FINIAL_RISE * u # pole top inside the panel
	var sx: float = (size.x - SECTION_W * u) * 0.5
	for sec: Array in _sections:
		var box: Control = sec[0]
		box.position = Vector2(sx, origin + float(sec[1]) * u)
		box.size = Vector2(SECTION_W * u, float(sec[2]) * u)
	var inner_w: float = SECTION_W * u - (ROW_X + ROW_RIGHT) * u
	for it: Array in _items:
		var c: Control = it[0]
		var y: float = float(it[3]) * u
		match String(it[2]):
			"label":
				c.reset_size()
				c.position = Vector2(ROW_X * u, y - _ascent(c as Label))
			"toggle":
				c.size = Vector2(inner_w + 2.0 * u, HudTheme.MIN_TOUCH * u)
				c.position = Vector2(ROW_X * u, y - c.size.y * 0.5)
			"text":
				c.reset_size()
				c.position = Vector2(ROW_X * u, y - _ascent(c as Label))
			"pct":
				c.reset_size()
				c.position = Vector2(ROW_X * u + inner_w + 1.0 * u - c.size.x, y - _ascent(c as Label))
			"slider":
				c.size = Vector2(inner_w + 1.0 * u, HudTheme.MIN_TOUCH * u)
				c.position = Vector2(ROW_X * u + 1.0 * u, y - c.size.y * 0.5)
			"swatches":
				c.size = Vector2(inner_w, 40.0 * u)
				c.position = Vector2(ROW_X * u, y - c.size.y * 0.5)
	if _version:
		_version.reset_size()
		_version.size.y = maxf(_version.size.y, HudTheme.MIN_TOUCH * u)
		_version.position = Vector2((size.x - _version.size.x) * 0.5, origin + _version_y * u - _version.size.y * 0.5)


## "Stroke colour" label and six round swatches (HudTheme.STROKE_COLORS).
func _color_row(section: int, baseline: float) -> void:
	var box: Control = _sections[section][0]
	var l: Label = UiKit.text("Stroke colour", _u, 15.0, HudTheme.CREAM)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(l)
	_items.append([l, section, "text", baseline])
	var row := _Swatches.new()
	row.u = _u
	row.selected = SaveManager.profile.stroke_color
	row.picked.connect(func(i: int) -> void:
		SaveManager.profile.stroke_color = i
		EventBus.ui_clicked.emit())
	box.add_child(row)
	_items.append([row, section, "swatches", baseline + 32.0])


func stroke_swatches() -> Control:
	for it: Array in _items:
		if String(it[2]) == "swatches":
			return it[0]
	return null


## Six 36 pt colour discs; the picked one has a gold ring and a check.
class _Swatches extends Control:
	signal picked(index: int)
	var u: float = 1.0
	var selected: int = 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _centers() -> Array[Vector2]:
		var n: int = HudTheme.STROKE_COLORS.size()
		var out: Array[Vector2] = []
		var step: float = size.x / float(n)
		for i: int in n:
			out.append(Vector2(step * (i + 0.5), size.y * 0.5))
		return out

	func pick(i: int) -> void:
		selected = i
		picked.emit(i)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		var pos := Vector2.INF
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			pos = event.position
		elif event is InputEventScreenTouch and event.pressed:
			pos = event.position
		if pos == Vector2.INF:
			return
		var c: Array[Vector2] = _centers()
		var best: int = 0
		for i: int in c.size():
			if pos.distance_to(c[i]) < pos.distance_to(c[best]):
				best = i
		pick(best)
		accept_event()

	func _draw() -> void:
		var r: float = 18.0 * u
		var c: Array[Vector2] = _centers()
		for i: int in c.size():
			var col: Color = HudTheme.STROKE_COLORS[i]
			draw_circle(c[i] + Vector2(0.0, 2.5 * u), r, Color(0, 0, 0, 0.3))
			draw_circle(c[i], r, col)
			draw_circle(c[i] - Vector2(0.0, r * 0.35), r * 0.55, Color(1, 1, 1, 0.22))
			if i == selected:
				draw_arc(c[i], r + 3.5 * u, 0.0, TAU, 40, HudTheme.GOLD_BUTTON, 3.5 * u, true)
				var k: float = r * 0.45
				var ink: Color = Color("#2b1a0e")
				draw_polyline(PackedVector2Array([c[i] + Vector2(-k, 0.0), c[i] + Vector2(-k * 0.25, k * 0.7), c[i] + Vector2(k, -k * 0.6)]), ink, 3.0 * u, true)
			else:
				draw_arc(c[i], r, 0.0, TAU, 40, Color(0, 0, 0, 0.35), 1.5 * u, true)


## Label top to its first baseline.
static func _ascent(l: Label) -> float:
	var f: Font = l.get_theme_font("font")
	var fs: int = l.get_theme_font_size("font_size")
	return (l.size.y - f.get_height(fs)) * 0.5 + f.get_ascent(fs)


## Full-screen viewer for CrashLog.diagnostics() with Copy / Close.
func _show_diagnostics() -> void:
	var u: float = _u
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.85)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var insets: Vector4 = UiStyle.safe_insets(get_viewport())
	box.offset_left = 12.0 * u + insets.x
	box.offset_top = 12.0 * u + insets.y
	box.offset_right = -12.0 * u - insets.z
	box.offset_bottom = -12.0 * u - insets.w
	box.add_theme_constant_override("separation", roundi(10.0 * u))
	shade.add_child(box)
	var text: String = CrashLog.diagnostics()
	var view := TextEdit.new()
	view.text = text
	view.editable = false
	view.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	view.add_theme_font_size_override("font_size", roundi(11.0 * u))
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(view)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(10.0 * u))
	box.add_child(row)
	var copy: Button = UiKit.gold_button("Copy", u, "", 48.0)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(text)
		copy.text = "Copied!")
	row.add_child(copy)
	var close: Button = UiKit.wood_button("Close", u, "", 48.0)
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(shade.queue_free)
	row.add_child(close)
	view.scroll_vertical = view.get_line_count()


func _leave() -> void:
	if _page != "main":
		_page = "main"
		_build()
		return
	SaveManager.save()
	AudioManager.apply_volumes()
	ScrollTransition.go(HOME_SCENE, String(PS1Settings.MAP_INFO["home"]["name"]))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_leave()


## Docked cloth (edge to edge) behind the settings.
class _Cloth extends Control:
	var u: float = 1.0

	func _draw() -> void:
		UiKit.draw_cloth(self, size, u, true, 0.0)
