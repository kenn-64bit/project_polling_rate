class_name UiStyle
extends RefCounted
## Shared cozy parchment UI styling for code-built screens and overlays.


static func box(color: Color, radius: int = 14, border: int = 0, border_color: Color = Palette.PARCHMENT_BORDER) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = color
	b.set_corner_radius_all(radius)
	b.set_border_width_all(border)
	b.border_color = border_color
	b.content_margin_left = 14.0
	b.content_margin_right = 14.0
	b.content_margin_top = 8.0
	b.content_margin_bottom = 8.0
	return b


static func label(text: String, size: int = 20, color: Color = Palette.UI_DARK, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## Chunky rounded button. Emits EventBus.ui_clicked on press (click sound).
static func button(text: String, fill: Color = Palette.PLAYER_ROBE, size: int = 24, min_height: float = 68.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0.0, min_height)
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", Palette.UI_CREAM)
	b.add_theme_color_override("font_hover_color", Palette.UI_CREAM)
	b.add_theme_color_override("font_pressed_color", Palette.UI_CREAM)
	b.add_theme_color_override("font_focus_color", Palette.UI_CREAM)
	b.add_theme_color_override("font_disabled_color", Color(Palette.UI_CREAM, 0.5))
	var normal: StyleBoxFlat = box(fill, 18, 3, fill.darkened(0.3))
	normal.shadow_color = Color(0.0, 0.0, 0.0, 0.2)
	normal.shadow_size = 4
	normal.shadow_offset = Vector2(0.0, 3.0)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", box(fill.lightened(0.08), 18, 3, fill.darkened(0.3)))
	b.add_theme_stylebox_override("pressed", box(fill.darkened(0.12), 18, 3, fill.darkened(0.35)))
	b.add_theme_stylebox_override("focus", box(Color(0, 0, 0, 0), 18, 0))
	b.add_theme_stylebox_override("disabled", box(fill.lerp(Palette.FIZZLE, 0.6), 18, 3, Palette.FIZZLE))
	b.pressed.connect(func() -> void: EventBus.ui_clicked.emit())
	return b


## Full-rect dim backdrop that blocks input underneath.
static func backdrop(alpha: float = 0.55) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(0.12, 0.09, 0.08, alpha)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


## Centered parchment card (PanelContainer) with a VBox inside; returns the VBox.
static func card(parent: Control, min_width: float = 520.0) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(min_width, 0.0)
	var style: StyleBoxFlat = box(Palette.PARCHMENT, 24, 4)
	style.content_margin_left = 28.0
	style.content_margin_right = 28.0
	style.content_margin_top = 24.0
	style.content_margin_bottom = 24.0
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.3)
	style.shadow_size = 10
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	return v


## Screen safe-area insets (notch, gesture bar) in viewport units:
## x = left, y = top, z = right, w = bottom. Zero where the platform reports none.
static func safe_insets(viewport: Viewport) -> Vector4:
	# Desktop windows report the desktop's own panels as the "safe area";
	# only phones and tablets have cutouts / gesture bars to avoid.
	if not OS.has_feature("mobile"):
		return Vector4.ZERO
	var window_size: Vector2 = Vector2(DisplayServer.window_get_size())
	var safe: Rect2 = Rect2(DisplayServer.get_display_safe_area())
	var visible_size: Vector2 = viewport.get_visible_rect().size
	if window_size.x < 1.0 or window_size.y < 1.0 or safe.size.x < 1.0 or safe.size.y < 1.0:
		return Vector4.ZERO
	var k: Vector2 = visible_size / window_size
	var end: Vector2 = safe.end
	return Vector4(
		maxf(safe.position.x * k.x, 0.0),
		maxf(safe.position.y * k.y, 0.0),
		maxf((window_size.x - end.x) * k.x, 0.0),
		maxf((window_size.y - end.y) * k.y, 0.0))


## Small round translucent icon button (pause).
static func icon_button(b: Button, text: String) -> void:
	b.text = text
	b.add_theme_font_size_override("font_size", 22)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, Palette.UI_CREAM)
	var fill := Color(0.15, 0.1, 0.08, 0.55)
	b.add_theme_stylebox_override("normal", box(fill, 28, 2, Color(Palette.UI_CREAM, 0.5)))
	b.add_theme_stylebox_override("hover", box(fill.lightened(0.1), 28, 2, Color(Palette.UI_CREAM, 0.7)))
	b.add_theme_stylebox_override("pressed", box(Color(0.1, 0.07, 0.05, 0.75), 28, 2, Palette.UI_CREAM))
	b.add_theme_stylebox_override("focus", box(Color(0, 0, 0, 0), 28, 0))
	b.pressed.connect(func() -> void: EventBus.ui_clicked.emit())
