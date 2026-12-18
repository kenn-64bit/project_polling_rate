class_name EmotePanel
extends Control
## Emote picker, toggled by the chat button: a full-width dark card above the
## banner's pole with a small tail pointing down at the chat button, six face
## buttons in one row (faces only, no text), and a "Mute rival emotes" toggle.
## Picking a face closes the panel and reports it; tapping anywhere outside the
## card closes it without sending (a full-screen catcher takes that tap, so it
## never starts a stroke).

signal face_picked(emote: StringName)
signal mute_toggled(muted: bool)
signal closed()

var u: float = 1.0

var _card: _Card
var _faces: Array[Button] = []
var _mute: _MuteToggle


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var catcher := Control.new()
	catcher.name = "Catcher"
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(_on_catcher_input)
	add_child(catcher)
	_card = _Card.new()
	_card.name = "Card"
	add_child(_card)
	for emote: StringName in HudTheme.EMOTES:
		var b := Button.new()
		b.name = "Face_%s" % emote
		b.focus_mode = Control.FOCUS_NONE
		b.icon = HudTheme.face(emote)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = String(emote).capitalize()
		b.pressed.connect(_on_face_pressed.bind(emote))
		_card.add_child(b)
		_faces.append(b)
	_mute = _MuteToggle.new()
	_mute.name = "Mute"
	_mute.toggled.connect(func(on: bool) -> void:
		EventBus.ui_clicked.emit()
		mute_toggled.emit(on))
	_card.add_child(_mute)


func is_open() -> bool:
	return visible


func face_button(emote: StringName) -> Button:
	var i: int = HudTheme.EMOTES.find(emote)
	return _faces[i] if i >= 0 else null


func set_muted(muted: bool) -> void:
	_mute.set_pressed_no_signal(muted)
	_mute.queue_redraw()


## Opens the card: `left`/`right` edges, `bottom` (its bottom y) and the x of
## the chat button the tail points at (all in this control's coordinates).
func open_panel(left: float, right: float, bottom: float, tail_x: float) -> void:
	_layout(left, right, bottom, tail_x)
	visible = true


func close_panel() -> void:
	if visible:
		visible = false
		closed.emit()


func _on_face_pressed(emote: StringName) -> void:
	EventBus.ui_clicked.emit()
	close_panel()
	face_picked.emit(emote)


## Closes on release, not press: the catcher (visible at the press) owns the
## whole tap, so neither the touch nor its emulated mouse twin can reach the
## chat button or start a stroke underneath.
func _on_catcher_input(event: InputEvent) -> void:
	var released: bool = (event is InputEventMouseButton and not (event as InputEventMouseButton).pressed) \
		or (event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed)
	get_viewport().set_input_as_handled()
	if released:
		close_panel()


func _layout(left: float, right: float, bottom: float, tail_x: float) -> void:
	var pad: float = HudTheme.EMOTE_PANEL_PAD * u
	var gap: float = HudTheme.EMOTE_FACE_GAP * u
	var face_h: float = HudTheme.EMOTE_FACE_HEIGHT * u
	var mute_h: float = 26.0 * u
	var w: float = right - left
	var h: float = pad * 2.0 + face_h + 8.0 * u + mute_h
	_card.u = u
	_card.position = Vector2(left, bottom - h)
	_card.size = Vector2(w, h)
	_card.tail_x = tail_x - left
	var n: int = _faces.size()
	var face_w: float = (w - pad * 2.0 - gap * float(n - 1)) / float(n)
	var normal: StyleBoxFlat = UiStyle.box(HudTheme.EMOTE_FACE_BG, roundi(HudTheme.EMOTE_FACE_RADIUS * u), 0)
	var hover: StyleBoxFlat = UiStyle.box(HudTheme.EMOTE_FACE_BG.lightened(0.12), roundi(HudTheme.EMOTE_FACE_RADIUS * u), 0)
	for i: int in n:
		var b: Button = _faces[i]
		b.position = Vector2(pad + float(i) * (face_w + gap), pad)
		b.size = Vector2(face_w, face_h)
		b.add_theme_constant_override("icon_max_width", roundi(HudTheme.EMOTE_FACE_SIZE * u))
		for state: String in ["normal", "focus", "disabled"]:
			b.add_theme_stylebox_override(state, normal)
		for state: String in ["hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, hover)
		UiKit.gloss(b, u)
	_mute.u = u
	_mute.position = Vector2(pad, pad + face_h + 8.0 * u)
	_mute.size = Vector2(w - pad * 2.0, mute_h)


class _Card extends Control:
	var u: float = 1.0
	var tail_x: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		var box := StyleBoxFlat.new()
		box.bg_color = HudTheme.EMOTE_PANEL_BG
		box.set_corner_radius_all(roundi(HudTheme.EMOTE_PANEL_RADIUS * u))
		box.shadow_color = HudTheme.EMOTE_PANEL_SHADOW
		box.shadow_size = roundi(24.0 * u)
		box.shadow_offset = Vector2(0.0, 8.0 * u)
		box.anti_aliasing = true
		draw_style_box(box, Rect2(Vector2.ZERO, size))
		# Tail: a small rotated square half sticking out below, at the chat button.
		var t: float = 9.0 * u
		var c := Vector2(clampf(tail_x, 24.0 * u, size.x - 24.0 * u), size.y)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-t, 0.0), c + Vector2(0.0, -t), c + Vector2(t, 0.0), c + Vector2(0.0, t)]),
			HudTheme.EMOTE_PANEL_BG)


## "Mute rival emotes" toggle with a speaker icon (crossed out when muted).
class _MuteToggle extends Button:
	var u: float = 1.0

	func _init() -> void:
		toggle_mode = true
		flat = true
		focus_mode = Control.FOCUS_NONE
		for state: String in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		toggled.connect(func(_on: bool) -> void: queue_redraw())

	func _draw() -> void:
		var color: Color = HudTheme.EMOTE_MUTE_COLOR
		var s: float = 7.0 * u
		var c := Vector2(s * 1.2, size.y * 0.5)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-s, -s * 0.45), c + Vector2(-s * 0.4, -s * 0.45),
			c + Vector2(s * 0.3, -s), c + Vector2(s * 0.3, s), c + Vector2(-s * 0.4, s * 0.45), c + Vector2(-s, s * 0.45)]), color)
		if button_pressed:
			draw_line(c + Vector2(s * 0.7, -s * 0.5), c + Vector2(s * 1.6, s * 0.5), color, 1.6 * u, true)
			draw_line(c + Vector2(s * 1.6, -s * 0.5), c + Vector2(s * 0.7, s * 0.5), color, 1.6 * u, true)
		else:
			draw_arc(c + Vector2(s * 0.3, 0.0), s * 0.8, -0.8, 0.8, 8, color, 1.6 * u, true)
		var font: Font = HudTheme.body_font()
		var fs: int = roundi(HudTheme.EMOTE_MUTE_FONT * u)
		var text: String = "Rival emotes muted" if button_pressed else "Mute rival emotes"
		HudTheme.draw_text(self, font, Vector2(s * 3.4, (size.y - font.get_height(fs)) * 0.5), text, fs, color)
