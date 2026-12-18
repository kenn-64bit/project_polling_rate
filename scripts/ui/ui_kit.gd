class_name UiKit
extends RefCounted
## The game's 2D look, shared by the duel HUD and every menu (GUI spec v2):
## * draw_cloth(): the brown cloth banner hanging from a wooden pole with gold
##   knobs, cloth tabs over the pole and a dashed stitch border (ClothPanel and
##   PlayerBanner draw with it).
## * gold_button / wood_button / red_button / round_icon_button: radius 16,
##   a 5 pt solid "press" shadow, min touch 44 pt, optional icon (UiIcon).
## Sizes are points (390 x 844 reference) times `u` (HudTheme.unit()).


## Draws a cloth panel filling `area` (size of the canvas item). docked: hangs
## at the bottom edge (no bottom border, `bottom_pad` extra for the safe area).
## Returns the content rect inside the stitching.
static func draw_cloth(canvas: CanvasItem, area: Vector2, u: float, docked: bool, bottom_pad: float = 0.0) -> Rect2:
	var pole_top: float = HudTheme.FINIAL_RISE * u
	var cloth_top: float = pole_top + HudTheme.CLOTH_TOP * u
	# Docked banners run edge to edge; a free card hangs inset from its area.
	var inset: float = 0.0 if docked else HudTheme.CLOTH_INSET * u
	var cloth := Rect2(Vector2(inset, cloth_top), Vector2(area.x - inset * 2.0, area.y - cloth_top))
	var box := StyleBoxFlat.new()
	box.bg_color = HudTheme.CLOTH_COLOR
	if not docked:
		box.corner_radius_bottom_left = roundi(8.0 * u)
		box.corner_radius_bottom_right = roundi(8.0 * u)
		box.shadow_color = HudTheme.CLOTH_SHADOW
		box.shadow_size = roundi(16.0 * u)
		box.shadow_offset = Vector2(0.0, 6.0 * u)
	box.anti_aliasing = true
	canvas.draw_style_box(box, cloth)
	# Stitching: dashed inner border 7 pt in (no bottom edge when docked).
	var stitch: Rect2 = cloth.grow_individual(-7.0 * u, -(HudTheme.POLE_HEIGHT - HudTheme.CLOTH_TOP + 5.0) * u, -7.0 * u,
		0.0 if docked else -7.0 * u)
	var dash: float = HudTheme.STITCH_DASH * u
	if docked:
		HudTheme.draw_dashed(canvas, PackedVector2Array([Vector2(stitch.position.x, area.y), stitch.position,
			Vector2(stitch.end.x, stitch.position.y), Vector2(stitch.end.x, area.y)]), HudTheme.STITCH, 1.5 * u, dash, dash * 0.6, false)
	else:
		HudTheme.draw_dashed(canvas, HudTheme.rounded_rect_points(stitch, 4.0 * u), HudTheme.STITCH, 1.5 * u, dash, dash * 0.6, true)
	# Pole from knob to knob, tabs over it, gold knobs (touching the screen
	# edges when docked, just outside the cloth otherwise).
	var knob_r: float = HudTheme.FINIAL_SIZE * u * 0.5
	var knob_x: float = (knob_r - 1.5 * u) if docked else (inset - 1.5 * u)
	var pole := Rect2(Vector2(knob_x, pole_top), Vector2(area.x - knob_x * 2.0, HudTheme.POLE_HEIGHT * u))
	if docked:
		pole = Rect2(Vector2(0.0, pole_top), Vector2(area.x, HudTheme.POLE_HEIGHT * u))
	canvas.draw_rect(Rect2(pole.position + Vector2(0.0, pole.size.y), Vector2(pole.size.x, 2.5 * u)), HudTheme.POLE_SHADOW)
	canvas.draw_rect(pole, HudTheme.POLE_COLOR)
	canvas.draw_rect(Rect2(pole.position + Vector2(0.0, 1.0 * u), Vector2(pole.size.x, 2.0 * u)), HudTheme.POLE_HIGHLIGHT)
	for at: float in HudTheme.TAB_AT:
		var tab_size: Vector2 = HudTheme.TAB_SIZE * u
		var x: float = cloth.position.x + cloth.size.x * at - tab_size.x * 0.5
		var tab := StyleBoxFlat.new()
		tab.bg_color = HudTheme.TAB_COLOR
		tab.corner_radius_top_left = roundi(4.0 * u)
		tab.corner_radius_top_right = roundi(4.0 * u)
		tab.anti_aliasing = true
		canvas.draw_style_box(tab, Rect2(Vector2(x, pole_top - 3.0 * u), Vector2(tab_size.x, 3.0 * u + 1.0)))
	var knob_y: float = pole_top + pole.size.y * 0.5
	for x: float in [knob_x, area.x - knob_x]:
		var c := Vector2(x, knob_y)
		canvas.draw_circle(c, knob_r, HudTheme.FINIAL_BORDER)
		canvas.draw_circle(c, knob_r - 1.5 * u, HudTheme.FINIAL_COLOR)
	var pad: Vector4 = HudTheme.BANNER_PAD * u
	return Rect2(stitch.position + Vector2(pad.w, pad.x),
		Vector2(stitch.size.x - pad.w - pad.y, stitch.size.y - pad.x - (bottom_pad + pad.z if docked else pad.z)))


## Height the cloth adds around content of height `h` (pole, tabs, padding).
static func cloth_chrome(u: float, docked: bool, bottom_pad: float = 0.0) -> Vector2:
	var pad: Vector4 = HudTheme.BANNER_PAD * u
	var top: float = (HudTheme.FINIAL_RISE + HudTheme.POLE_HEIGHT + 4.0) * u + pad.x
	var bottom: float = pad.z + (bottom_pad if docked else 6.0 * u)
	return Vector2(top, bottom)


# --- Buttons ----------------------------------------------------------------------

enum Kind { GOLD, WOOD, RED }


static func gold_button(text: String, u: float, icon: String = "", height: float = 56.0) -> Button:
	return _button(text, u, Kind.GOLD, icon, height)


static func wood_button(text: String, u: float, icon: String = "", height: float = 52.0) -> Button:
	return _button(text, u, Kind.WOOD, icon, height)


static func red_button(text: String, u: float, icon: String = "", height: float = 56.0) -> Button:
	return _button(text, u, Kind.RED, icon, height)


static func _colors(kind: Kind) -> Array[Color]:
	match kind:
		Kind.GOLD:
			return [HudTheme.GOLD_BUTTON, HudTheme.GOLD_SHADOW, HudTheme.GOLD_TEXT, HudTheme.GOLD_SHADOW]
		Kind.RED:
			return [HudTheme.RED_BUTTON, HudTheme.RED_SHADOW, HudTheme.CREAM, HudTheme.RED_SHADOW]
	return [HudTheme.WOOD_BUTTON, HudTheme.WOOD_SHADOW, HudTheme.WOOD_TEXT, HudTheme.WOOD_RIM]


static func _button(text: String, u: float, kind: Kind, icon: String, height: float) -> Button:
	var colors: Array[Color] = _colors(kind)
	var fill: Color = colors[0]
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0.0, maxf(height, HudTheme.MIN_TOUCH) * u)
	b.text = text
	b.add_theme_font_override("font", HudTheme.title_bold())
	b.add_theme_font_size_override("font_size", roundi(HudTheme.MENU_BUTTON_FONT * u))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, colors[2])
	b.add_theme_color_override("font_disabled_color", Color(colors[2], 0.45))
	b.add_theme_stylebox_override("normal", _style(fill, colors[1], colors[3], kind, u, false))
	b.add_theme_stylebox_override("hover", _style(fill.lightened(0.06), colors[1], colors[3], kind, u, false))
	b.add_theme_stylebox_override("pressed", _style(fill.darkened(0.06), colors[1], colors[3], kind, u, true))
	b.add_theme_stylebox_override("hover_pressed", _style(fill.darkened(0.06), colors[1], colors[3], kind, u, true))
	b.add_theme_stylebox_override("disabled", _style(fill.lerp(Color(0.5, 0.5, 0.5), 0.55), colors[1].lerp(Color(0.3, 0.3, 0.3), 0.5), colors[3], kind, u, false))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if icon != "":
		var ic := UiIcon.new()
		ic.kind = icon
		ic.color = colors[2]
		ic.custom_minimum_size = Vector2.ONE * 22.0 * u
		b.icon = null
		b.add_theme_constant_override("h_separation", roundi(8.0 * u))
		b.set_meta("icon_control", ic)
		b.add_child(ic)
		b.resized.connect(func() -> void: _place_icon(b, ic, u))
	b.draw.connect(func() -> void: _draw_face_detail(b, kind, u))
	gloss(b, u)
	b.pressed.connect(func() -> void: EventBus.ui_clicked.emit())
	return b


## Design detail over a button face: a lighter top band (gold / red) or a
## 2 pt rim all round (wood), above the press shadow.
static func _draw_face_detail(b: Button, kind: Kind, u: float) -> void:
	var depth: float = HudTheme.BUTTON_SHADOW * u
	if b.get_draw_mode() == BaseButton.DRAW_PRESSED or b.get_draw_mode() == BaseButton.DRAW_HOVER_PRESSED:
		depth = HudTheme.BUTTON_SHADOW * u * 0.3
	var face := Rect2(Vector2.ZERO, Vector2(b.size.x, b.size.y - depth))
	var box := StyleBoxFlat.new()
	box.draw_center = false
	box.anti_aliasing = true
	box.set_corner_radius_all(roundi(HudTheme.BUTTON_RADIUS * u))
	if kind == Kind.WOOD:
		box.set_border_width_all(roundi(2.0 * u))
		box.border_color = HudTheme.WOOD_RIM
	else:
		return # gold / red: the shared gloss (top light + gradient) does it
	b.draw_style_box(box, face)


## Puts a button's icon just left of its centred label.
static func _place_icon(b: Button, ic: Control, u: float) -> void:
	var font: Font = b.get_theme_font("font")
	var text_w: float = font.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, b.get_theme_font_size("font_size")).x
	ic.size = ic.custom_minimum_size
	var y: float = (b.size.y - HudTheme.BUTTON_SHADOW * u - ic.size.y) * 0.5
	if b.text == "":
		ic.position = Vector2((b.size.x - ic.size.x) * 0.5, y)
		return
	# Icon just left of the centred label, never outside the button's edge.
	var x: float = maxf((b.size.x - text_w) * 0.5 - ic.size.x - 12.0 * u, 8.0 * u)
	ic.position = Vector2(x, y)


static func _style(fill: Color, shadow: Color, rim: Color, kind: Kind, u: float, pressed: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.set_corner_radius_all(roundi(HudTheme.BUTTON_RADIUS * u))
	s.anti_aliasing = true
	# Solid press shadow as a thick bottom border; pressing sinks the button.
	var depth: float = HudTheme.BUTTON_SHADOW * u
	s.border_color = shadow
	s.border_width_bottom = roundi(depth * (0.3 if pressed else 1.0))
	s.content_margin_left = 16.0 * u
	s.content_margin_right = 16.0 * u
	# Centre the label on the face (above the press shadow).
	s.content_margin_top = 4.0 * u + (depth * 0.7 if pressed else 0.0)
	s.content_margin_bottom = 4.0 * u + depth * (0.3 if pressed else 1.0)
	s.expand_margin_bottom = 0.0
	_soft_shadow(s, u, pressed)
	return s


## Round icon button (44-56 pt): dark wood with a gold rim, or `fill`.
static func round_icon_button(icon: String, u: float, diameter: float = 48.0, fill: Color = HudTheme.WOOD_BUTTON,
		rim: Color = HudTheme.WOOD_RIM, icon_color: Color = HudTheme.WOOD_TEXT) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2.ONE * maxf(diameter, HudTheme.MIN_TOUCH) * u
	var r: int = roundi(diameter * u * 0.5)
	# Small discs keep the 44 pt touch box but draw at their own size (else a 32 pt disc's
	# radius on a 44 pt box drew a rounded square). Rows give the box its full height.
	var inset: float = maxf(HudTheme.MIN_TOUCH - diameter, 0.0) * u * 0.5
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = fill.darkened(0.08) if state.contains("pressed") else fill
		s.set_corner_radius_all(r)
		s.set_border_width_all(roundi(2.5 * u))
		s.border_color = rim
		# Solid press shadow under the disc (design: dark brown, 4 pt).
		s.shadow_color = HudTheme.WOOD_SHADOW
		s.shadow_size = 1
		s.shadow_offset = Vector2(0.0, (1.0 if state.contains("pressed") else 4.0) * u)
		s.anti_aliasing = true
		s.set_expand_margin_all(-inset)
		b.add_theme_stylebox_override(state, s)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var ic := UiIcon.new()
	ic.kind = icon
	ic.color = icon_color
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.set_anchors_preset(Control.PRESET_FULL_RECT)
	ic.offset_left = inset + diameter * u * 0.34
	ic.offset_right = -inset - diameter * u * 0.34
	ic.offset_top = inset + diameter * u * 0.32
	ic.offset_bottom = -inset - diameter * u * 0.36
	b.add_child(ic)
	gloss(b, u)
	b.pressed.connect(func() -> void: EventBus.ui_clicked.emit())
	return b


## Screen header title (Grimoire, Settings): Fredoka Bold 28, cream, a dark
## drop 3 pt below and no outline.
static func header_title(text_value: String, u: float) -> Label:
	var l: Label = title(text_value, u, 28.0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.add_theme_constant_override("outline_size", 0)
	l.add_theme_constant_override("shadow_outline_size", 0)
	l.add_theme_constant_override("shadow_offset_y", roundi(3.0 * u))
	return l


## Brown pill ribbon above a screen title ("a cozy wizard duel").
static func ribbon_style(u: float) -> StyleBoxFlat:
	var rs := StyleBoxFlat.new()
	rs.bg_color = Color("#6b3d22")
	rs.set_corner_radius_all(roundi(13.0 * u))
	rs.set_border_width_all(roundi(2.0 * u))
	rs.border_color = HudTheme.OUTLINE
	rs.content_margin_left = 16.0 * u
	rs.content_margin_right = 16.0 * u
	rs.content_margin_top = 2.0 * u
	rs.content_margin_bottom = 3.0 * u
	rs.anti_aliasing = true
	return rs


## Label in the menu style (Fredoka slot): cream with a brown outline.
static func title(text: String, u: float, size_pt: float = HudTheme.TITLE_FONT, color: Color = HudTheme.CREAM) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", HudTheme.title_bold())
	l.add_theme_font_size_override("font_size", roundi(size_pt * u))
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", HudTheme.OUTLINE)
	l.add_theme_constant_override("outline_size", roundi(size_pt * u * 0.16))
	# Chunky drop: the outline repeated 4 pt lower.
	l.add_theme_color_override("font_shadow_color", HudTheme.OUTLINE)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", roundi(size_pt * u * 0.09))
	l.add_theme_constant_override("shadow_outline_size", roundi(size_pt * u * 0.16))
	return l


## Body / label text on cloth.
static func text(text_value: String, u: float, size_pt: float = HudTheme.BODY_FONT, color: Color = HudTheme.SECONDARY,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text_value
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_override("font", HudTheme.body_font())
	l.add_theme_font_size_override("font_size", roundi(size_pt * u))
	l.add_theme_color_override("font_color", color)
	return l


## Toggle (CheckButton) styled for cloth.
static func toggle(text_value: String, u: float, value: bool) -> CheckButton:
	var c := CheckButton.new()
	c.text = text_value
	c.button_pressed = value
	c.focus_mode = Control.FOCUS_NONE
	c.custom_minimum_size = Vector2(0.0, HudTheme.MIN_TOUCH * u)
	c.add_theme_font_override("font", HudTheme.body_font())
	c.add_theme_font_size_override("font_size", roundi(15.0 * u))
	for state: String in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
		c.add_theme_color_override(state, HudTheme.CREAM)
	c.toggled.connect(func(_on: bool) -> void: EventBus.ui_clicked.emit())
	return c


## Design checkbox toggle: a 24 pt square, white when off, gold with a dark
## check when on. box_left: the box before the label (CheckBox), else after it
## at the right edge (CheckButton, as in Settings / Pause rows).
static func check_toggle(text_value: String, u: float, value: bool, box_left: bool = false, font_pt: float = 15.0) -> Button:
	var c: Button = CheckBox.new() if box_left else CheckButton.new()
	c.text = text_value
	c.button_pressed = value
	c.focus_mode = Control.FOCUS_NONE
	c.custom_minimum_size = Vector2(0.0, HudTheme.MIN_TOUCH * u)
	c.add_theme_font_override("font", HudTheme.body_font())
	c.add_theme_font_size_override("font_size", roundi(font_pt * u))
	for state: String in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
		c.add_theme_color_override(state, HudTheme.CREAM)
	var blank := Image.create(maxi(1, roundi(26.0 * u)), maxi(1, roundi(26.0 * u)), false, Image.FORMAT_RGBA8)
	var slot := ImageTexture.create_from_image(blank)
	for icon: String in ["checked", "unchecked", "checked_disabled", "unchecked_disabled", "checked_mirrored", "unchecked_mirrored"]:
		c.add_theme_icon_override(icon, slot)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		c.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	c.add_theme_constant_override("h_separation", roundi(12.0 * u))
	c.draw.connect(func() -> void: _draw_check(c, u, box_left))
	c.toggled.connect(func(_on: bool) -> void: EventBus.ui_clicked.emit())
	return c


static func _draw_check(c: Button, u: float, box_left: bool) -> void:
	var side: float = 24.0 * u
	var x: float = 1.0 * u if box_left else c.size.x - side - 1.0 * u
	var r := Rect2(Vector2(x, (c.size.y - side) * 0.5), Vector2.ONE * side)
	if c.button_pressed:
		HudTheme.draw_round_rect(c, r, HudTheme.GOLD_BUTTON, 3.0 * u)
		var ink := Color("#3a3a3a")
		var pts := PackedVector2Array([r.position + Vector2(0.24, 0.52) * side, r.position + Vector2(0.43, 0.72) * side,
			r.position + Vector2(0.78, 0.28) * side])
		c.draw_polyline(pts, ink, 3.2 * u, true)
	else:
		HudTheme.draw_round_rect(c, r, Color.WHITE, 3.0 * u, 1.0 * u, Color(0.0, 0.0, 0.0, 0.25))


## Chunky slider (phone-friendly): a 14 pt dark inset track with a thin rim,
## a gold fill with a light top, and a 30 pt glossy gold knob with a shadow.
## Give the HSlider at least 44 pt of height for the touch row.
static func style_slider(sl: HSlider, u: float) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#241309")
	track.set_border_width_all(maxi(1, roundi(1.5 * u)))
	track.border_color = Color("#6b4428")
	track.set_corner_radius_all(roundi(7.0 * u))
	track.content_margin_top = 7.0 * u
	track.content_margin_bottom = 7.0 * u
	track.anti_aliasing = true
	var fill := StyleBoxFlat.new()
	fill.bg_color = HudTheme.GOLD_BUTTON
	fill.set_border_width_all(maxi(1, roundi(1.5 * u)))
	fill.border_color = HudTheme.GOLD_SHADOW
	fill.border_width_top = maxi(1, roundi(3.0 * u))
	fill.border_color = HudTheme.GOLD_SHADOW
	fill.set_corner_radius_all(roundi(7.0 * u))
	fill.anti_aliasing = true
	sl.add_theme_stylebox_override("slider", track)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)
	var knob: Texture2D = _knob_texture(roundi(30.0 * u), false)
	sl.add_theme_icon_override("grabber", knob)
	sl.add_theme_icon_override("grabber_highlight", _knob_texture(roundi(30.0 * u), true))
	sl.add_theme_icon_override("grabber_disabled", knob)
	sl.focus_mode = Control.FOCUS_NONE


## Glossy gold knob: soft shadow below, dark rim, gold body, light top.
static func _knob_texture(d: int, pressed: bool) -> Texture2D:
	var key: String = "knob:%d:%s" % [d, pressed]
	if _circles.has(key):
		return _circles[key]
	var pad: int = maxi(roundi(d * 0.15), 2)
	var size: int = d + pad * 2
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r: float = d * 0.5
	var c := Vector2(size * 0.5, size * 0.5 - pad * 0.3)
	var gold: Color = HudTheme.GOLD_BUTTON.lightened(0.08 if pressed else 0.0)
	for y: int in size:
		for x: int in size:
			var p := Vector2(x + 0.5, y + 0.5)
			var out := Color(0, 0, 0, 0)
			# Shadow.
			var sd: float = (p - c - Vector2(0.0, pad * 0.7)).length()
			var sa: float = clampf((r + pad * 0.6 - sd) / (pad * 1.2), 0.0, 1.0) * 0.35
			out = Color(0, 0, 0, sa)
			var dist: float = (p - c).length()
			var a: float = clampf(r - dist + 0.5, 0.0, 1.0)
			if a > 0.0:
				var col: Color
				if dist > r - maxf(d * 0.09, 1.5):
					col = HudTheme.GOLD_SHADOW # rim
				else:
					var t: float = (p.y - (c.y - r)) / (2.0 * r)
					col = gold.lerp(Color.WHITE, clampf(0.45 - t, 0.0, 0.45)).lerp(gold.darkened(0.18), clampf(t - 0.6, 0.0, 0.4))
				out = out.blend(Color(col, a))
			img.set_pixel(x, y, out)
	var tex := ImageTexture.create_from_image(img)
	_circles[key] = tex
	return tex


static var _circles: Dictionary = {}


static func _circle_texture(d: int, color: Color) -> Texture2D:
	var key: String = "%d:%s" % [d, color.to_html()]
	if _circles.has(key):
		return _circles[key]
	d = maxi(d, 2)
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r: float = d * 0.5
	for y: int in d:
		for x: int in d:
			var dist: float = Vector2(x + 0.5 - r, y + 0.5 - r).length()
			img.set_pixel(x, y, Color(color, clampf(r - dist + 0.5, 0.0, 1.0)))
	var tex := ImageTexture.create_from_image(img)
	_circles[key] = tex
	return tex


## Slider row: icon + label above an HSlider (0..1).
static func slider(text_value: String, icon: String, u: float, value: float) -> Array:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", roundi(4.0 * u))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(8.0 * u))
	box.add_child(row)
	var ic := UiIcon.new()
	ic.kind = icon
	ic.color = HudTheme.LABEL
	ic.custom_minimum_size = Vector2.ONE * 18.0 * u
	row.add_child(ic)
	row.add_child(text(text_value, u, 15.0, HudTheme.CREAM))
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(0.0, 32.0 * u)
	box.add_child(s)
	return [box, s]


# --- Button gloss: light line on top, soft vertical gradient, drop shadow ----------

const GLOSS_TOP: float = 0.24     ## white at the top edge of the face
const GLOSS_BOTTOM: float = 0.14  ## black at the bottom edge of the face
const GLOSS_LINE: float = 0.55    ## the thin light along the top rim
const SOFT_SHADOW: Color = Color(0.0, 0.0, 0.0, 0.28)


## Gives any Button the shared look: a thin light along its top edge, a
## light-to-dark gradient over its face and a soft drop shadow. Buttons drawn
## by their own _draw() call draw_gloss() at its end instead (the draw signal
## runs before _draw).
static func gloss(b: Button, u: float) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		if not b.has_theme_stylebox_override(state):
			continue
		var st: StyleBox = b.get_theme_stylebox(state)
		if st is StyleBoxFlat and (st as StyleBoxFlat).shadow_size == 0 and (st as StyleBoxFlat).draw_center:
			var copy: StyleBoxFlat = (st as StyleBoxFlat).duplicate()
			_soft_shadow(copy, u, state.contains("pressed"))
			b.add_theme_stylebox_override(state, copy)
	if b.has_meta("gloss"):
		return
	b.set_meta("gloss", true)
	b.draw.connect(func() -> void: _gloss_button(b, u))


static func _soft_shadow(s: StyleBoxFlat, u: float, pressed: bool) -> void:
	s.shadow_color = SOFT_SHADOW
	s.shadow_size = roundi((3.0 if pressed else 7.0) * u)
	s.shadow_offset = Vector2(0.0, (1.5 if pressed else 3.5) * u)


static func _gloss_button(b: Button, u: float) -> void:
	var state: String = "normal"
	match b.get_draw_mode():
		BaseButton.DRAW_PRESSED: state = "pressed"
		BaseButton.DRAW_HOVER: state = "hover"
		BaseButton.DRAW_HOVER_PRESSED: state = "hover_pressed"
		BaseButton.DRAW_DISABLED: state = "disabled"
	var st: StyleBox = b.get_theme_stylebox(state)
	if not (st is StyleBoxFlat) or not (st as StyleBoxFlat).draw_center:
		return
	var f: StyleBoxFlat = st
	var rect := Rect2(-f.expand_margin_left, -f.expand_margin_top,
		b.size.x + f.expand_margin_left + f.expand_margin_right,
		b.size.y + f.expand_margin_top + f.expand_margin_bottom - f.border_width_bottom)
	var pressed: bool = state.contains("pressed")
	draw_gloss(b, rect, float(f.corner_radius_top_left), u, pressed, b.disabled)


## Paints the gloss over a face `rect` with corner `radius` (px) on `ci`.
static func draw_gloss(ci: CanvasItem, rect: Rect2, radius: float, u: float, pressed: bool = false, dim: bool = false) -> void:
	if rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	var k: float = (0.4 if dim else 1.0) * (0.6 if pressed else 1.0)
	radius = minf(radius, minf(rect.size.x, rect.size.y) * 0.5)
	var pts := PackedVector2Array()
	var corners: Array[Vector2] = [
		rect.position + Vector2(rect.size.x - radius, radius), rect.position + Vector2(rect.size.x - radius, rect.size.y - radius),
		rect.position + Vector2(radius, rect.size.y - radius), rect.position + Vector2(radius, radius)]
	var start: Array[float] = [-PI * 0.5, 0.0, PI * 0.5, PI]
	for i: int in 4:
		for j: int in 9:
			var a: float = start[i] + PI * 0.5 * float(j) / 8.0
			pts.append(corners[i] + Vector2(cos(a), sin(a)) * radius)
	var cols := PackedColorArray()
	for p: Vector2 in pts:
		var t: float = (p.y - rect.position.y) / rect.size.y
		if t < 0.5:
			cols.append(Color(1.0, 1.0, 1.0, GLOSS_TOP * k * (1.0 - t / 0.5)))
		else:
			cols.append(Color(0.0, 0.0, 0.0, GLOSS_BOTTOM * k * ((t - 0.5) / 0.5)))
	ci.draw_polygon(pts, cols)
	# The light above: a thin bright rim along the top edge.
	var line := StyleBoxFlat.new()
	line.draw_center = false
	line.anti_aliasing = true
	line.set_corner_radius_all(roundi(radius))
	line.border_width_top = maxi(roundi(1.5 * u), 1)
	line.border_color = Color(1.0, 1.0, 1.0, GLOSS_LINE * k)
	ci.draw_style_box(line, rect)
