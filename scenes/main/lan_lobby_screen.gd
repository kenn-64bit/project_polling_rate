extends Control
## Local 1v1 lobby (design 15 / 16 / 17; offline: phone hotspot or Wi-Fi).
## Top: a "‹ Home" button, the "hotspot host · wi-fi rival · no internet"
## ribbon and the LOCAL 1 VS 1 DUEL title, over the live arena. Bottom: a docked
## cloth panel (pole at y 516 on the 844 pt reference) with segmented tabs.
## * Host (Hotspot): steps, the Hotspot IP box (Refresh IP, auto-refresh), a
##   status line, Stop and START DUEL! (enabled once the rival's HELLO checks
##   out). Opening the tab starts hosting; Stop ends it (the button then reads
##   Host to start again).
## * Join (Wi-Fi): steps, "Scanning local Wi-Fi •••", room cards (portrait,
##   name, IP, Join), and a manual IP field with a Join button.
## Rival presence: the rival wizard is greyscale with "Waiting for rival •••"
## (Join: "Host not found yet") until a rival is connected; then its colour
## sweeps up from the feet and "Rival joined!" shows, with a green dot and the
## rival's device name on the status line.

const HOME_SCENE: String = "res://scenes/main/home_screen.tscn"
const DUEL_SCENE: String = "res://scenes/main/duel_screen.tscn"
const ARENA_SCENE: PackedScene = preload("res://scenes/arena/arena.tscn")
const IP_REFRESH: float = 2.0
const SWEEP_TIME: float = 2.0
const PANEL_POLE_Y: float = 516.0
const BOX_BG: Color = Color("#5a3319")
const STEP_COLOR: Color = Color("#f0dcc0")
const JOINED_GREEN: Color = Color("#a6e07a")

var _u: float = 1.0
var _arena: Arena
var _discovery: LanDiscovery
var _panel: _Cloth
var _host_tab: Button
var _join_tab: Button
var _tabs_box: Panel
var _host_view: Control
var _join_view: Control
var _ip_label: RichTextLabel
var _host_status: Label
var _start_hosting: Button
var _start_duel: Button
var _join_status: Label
var _rooms: VBoxContainer
var _ip_edit: LineEdit
## Keyboard lift of the bottom card (px, <= 0) and its controls' resting y.
var _kb_shift: float = 0.0
var _kb_bases: Dictionary = {}
var _back: Button
var _ribbon: PanelContainer
var _title: Label
var _presence: Label
var _status_dot: Control
var _ip_timer: float = 0.0
var _dots_timer: float = 0.0
var _dots: int = 0
var _hosting: bool = false
var _rival_ready: bool = false
var _rival_shown: bool = false
## [control, Rect2 in design points (y on the 844 pt screen)]
var _placed: Array = []
var _status_base: String = ""
var _join_base: String = ""


func _ready() -> void:
	get_tree().paused = false
	LanSession.close_session()
	PS1Settings.session_map = "" # this phone's pick until a host sends MAP_SELECT
	_u = HudTheme.unit(get_viewport_rect().size)
	var u: float = _u
	_make_arena()

	_ribbon = PanelContainer.new()
	_ribbon.add_theme_stylebox_override("panel", UiKit.ribbon_style(u))
	var ribbon_text: Label = UiKit.text("hotspot host · wi-fi rival · no internet", u, 12.5, HudTheme.LABEL, HORIZONTAL_ALIGNMENT_CENTER)
	ribbon_text.add_theme_font_override("font", HudTheme.title_font())
	ribbon_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_ribbon.add_child(ribbon_text)
	add_child(_ribbon)
	_title = UiKit.title("LOCAL 1 VS 1 DUEL", u, 34.0)
	var tf := _title.get_theme_font("font") as FontVariation
	if tf:
		tf = tf.duplicate() as FontVariation
		tf.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("kern"): 0} # "1 VS 1", not "1VS 1"
		_title.add_theme_font_override("font", tf)
	add_child(_title)
	_back = UiKit.wood_button("Home", u, "back", 46.0)
	_back.add_theme_font_size_override("font_size", roundi(15.0 * u))
	_back.tooltip_text = "Home"
	_back.pressed.connect(_leave)
	add_child(_back)
	_presence = UiKit.text("", u, 14.0, Color("#f0e6d0"), HORIZONTAL_ALIGNMENT_CENTER)
	_presence.add_theme_font_override("font", HudTheme.title_bold())
	_presence.autowrap_mode = TextServer.AUTOWRAP_OFF
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.12, 0.16, 0.13, 0.85)
	ps.set_corner_radius_all(roundi(15.0 * u))
	ps.content_margin_left = 14.0 * u
	ps.content_margin_right = 14.0 * u
	ps.content_margin_top = 4.0 * u
	ps.content_margin_bottom = 5.0 * u
	ps.anti_aliasing = true
	_presence.add_theme_stylebox_override("normal", ps)
	add_child(_presence)

	_discovery = LanDiscovery.new()
	_discovery.name = "LanDiscovery"
	add_child(_discovery)
	_discovery.hosts_changed.connect(_on_hosts_changed)
	LanSession.peer_connected.connect(_on_peer_connected)
	LanSession.peer_disconnected.connect(_on_peer_disconnected)
	LanSession.connection_succeeded.connect(_on_connection_succeeded)
	LanSession.connection_failed.connect(_on_connection_failed)
	LanSession.packet_received.connect(_on_packet)

	_build_card()
	_show_tab(true)
	resized.connect(_place)
	_place.call_deferred()
	_set_rival_waiting.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		_leave()


## The arena behind the lobby (PS1Settings.current_arena()), lobby view: only the grey ghost on
## the rival's spot. Rebuilt when the host's MAP_SELECT names another map.
func _make_arena() -> void:
	var joined: bool = _rival_shown
	if _arena:
		_arena.queue_free()
	_arena = ARENA_SCENE.instantiate()
	_arena.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_arena)
	move_child(_arena, 0)
	if not joined:
		_arena.get_opponent().set_greyscale(true)
	_arena.set_screen("lobby")


func _leave() -> void:
	_discovery.stop()
	LanSession.close_session()
	ScrollTransition.go(HOME_SCENE, String(PS1Settings.MAP_INFO["home"]["name"]))


# --- Layout ------------------------------------------------------------------------

func _put(parent: Control, c: Control, r: Rect2) -> Control:
	parent.add_child(c)
	_placed.append([c, r])
	return c


func _build_card() -> void:
	var u: float = _u
	_panel = _Cloth.new()
	_panel.u = u
	add_child(_panel)
	_tabs_box = Panel.new()
	var tb := StyleBoxFlat.new()
	tb.bg_color = HudTheme.GROOVE
	tb.set_corner_radius_all(roundi(18.0 * u))
	tb.anti_aliasing = true
	_tabs_box.add_theme_stylebox_override("panel", tb)
	_put(self, _tabs_box, Rect2(22.0, 548.0, 345.5, 51.5))
	_host_tab = _tab("Host (Hotspot)")
	_join_tab = _tab("Join (Wi-Fi)")
	_host_tab.pressed.connect(_show_tab.bind(true))
	_join_tab.pressed.connect(_show_tab.bind(false))
	_put(self, _host_tab, Rect2(27.0, 553.0, 165.0, 44.5))
	_put(self, _join_tab, Rect2(198.0, 553.0, 164.5, 44.5))

	# Host view.
	_host_view = Control.new()
	_host_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_host_view)
	_put(_host_view, _steps("1. Turn on your phone’s Mobile Hotspot\n2. Share it with your rival, then wait here"), Rect2(26.0, 627.5, 340.0, 0.0))
	_put(_host_view, _box(), Rect2(22.0, 669.0, 345.5, 49.75))
	_ip_label = RichTextLabel.new()
	_ip_label.bbcode_enabled = true
	_ip_label.fit_content = true
	_ip_label.scroll_active = false
	_ip_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_ip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ip_label.add_theme_font_override("normal_font", HudTheme.body_font())
	_ip_label.add_theme_font_override("bold_font", HudTheme.title_bold())
	_ip_label.add_theme_font_size_override("normal_font_size", roundi(15.0 * u))
	_ip_label.add_theme_font_size_override("bold_font_size", roundi(15.5 * u))
	_ip_label.add_theme_color_override("default_color", HudTheme.CREAM)
	_put(_host_view, _ip_label, Rect2(34.0, 683.0, 240.0, 24.0))
	var refresh := Button.new()
	refresh.text = "Refresh IP"
	_small_wood(refresh, 14.0)
	refresh.pressed.connect(_refresh_ip)
	_put(_host_view, refresh, Rect2(277.0, 677.0, 82.5, 33.75))
	_status_dot = _Dot.new()
	_status_dot.visible = false
	_put(_host_view, _status_dot, Rect2(0.0, 734.0, 11.0, 11.0))
	_host_status = _status_label()
	_put(_host_view, _host_status, Rect2(0.0, 745.0, 390.0, 0.0))
	_start_hosting = UiKit.wood_button("Stop", u, "", 62.0)
	_start_hosting.add_theme_font_size_override("font_size", roundi(17.0 * u))
	_start_hosting.pressed.connect(_toggle_hosting)
	_put(_host_view, _start_hosting, Rect2(22.5, 760.5, 92.0, 62.0))
	_start_duel = UiKit.gold_button("START DUEL!", u, "", 62.0)
	_start_duel.add_theme_font_size_override("font_size", roundi(21.0 * u))
	var off := StyleBoxFlat.new()
	off.bg_color = BOX_BG
	off.set_corner_radius_all(roundi(16.0 * u))
	off.anti_aliasing = true
	off.content_margin_bottom = 5.0 * u
	_start_duel.add_theme_stylebox_override("disabled", off)
	_start_duel.add_theme_color_override("font_disabled_color", Color("#8a6a4c"))
	_start_duel.disabled = true
	_start_duel.pressed.connect(_start_duel_as_host)
	_put(_host_view, _start_duel, Rect2(125.0, 760.5, 242.5, 62.0))

	# Join view.
	_join_view = Control.new()
	_join_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_join_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_join_view)
	_put(_join_view, _steps("1. Connect your Wi-Fi to the host’s hotspot\n2. Tap their room below"), Rect2(26.0, 627.5, 340.0, 0.0))
	_join_status = _status_label()
	_put(_join_view, _join_status, Rect2(0.0, 683.0, 390.0, 0.0))
	_rooms = VBoxContainer.new()
	_rooms.add_theme_constant_override("separation", roundi(6.0 * u))
	_put(_join_view, _rooms, Rect2(22.0, 698.0, 345.5, 59.5))
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "Host IP, e.g. 192.168.43.1"
	_ip_edit.add_theme_font_override("font", HudTheme.body_font())
	_ip_edit.add_theme_font_size_override("font_size", roundi(16.0 * u))
	var es := StyleBoxFlat.new()
	es.bg_color = HudTheme.GROOVE
	es.set_corner_radius_all(roundi(14.0 * u))
	es.content_margin_left = 12.0 * u
	es.anti_aliasing = true
	_ip_edit.add_theme_stylebox_override("normal", es)
	_ip_edit.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_ip_edit.add_theme_color_override("font_color", HudTheme.CREAM)
	_ip_edit.add_theme_color_override("font_placeholder_color", Color("#7a746c"))
	_ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_put(_join_view, _ip_edit, Rect2(22.0, 770.0, 270.5, 47.5))
	var join_ip: Button = UiKit.wood_button("Join", u, "", 52.5)
	join_ip.add_theme_font_size_override("font_size", roundi(16.0 * u))
	join_ip.pressed.connect(func() -> void: _join(_ip_edit.text.strip_edges(), LanProtocol.DEFAULT_PORT))
	_put(_join_view, join_ip, Rect2(301.0, 770.0, 66.5, 52.5))


func _steps(text: String) -> Label:
	var l: Label = UiKit.text(text, _u, 15.0, STEP_COLOR)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.add_theme_constant_override("line_spacing", roundi(4.5 * _u))
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return l


func _status_label() -> Label:
	var l: Label = UiKit.text("", _u, 15.0, HudTheme.LABEL, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_font_override("font", HudTheme.title_font())
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	return l


func _box() -> Panel:
	var p := Panel.new()
	var st := StyleBoxFlat.new()
	st.bg_color = BOX_BG
	st.set_corner_radius_all(roundi(16.0 * _u))
	st.anti_aliasing = true
	p.add_theme_stylebox_override("panel", st)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## Small flat wood button with a gold-brown rim (Refresh IP).
func _small_wood(b: Button, font_pt: float) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", HudTheme.title_bold())
	b.add_theme_font_size_override("font_size", roundi(font_pt * _u))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, HudTheme.LABEL)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var st := StyleBoxFlat.new()
		st.bg_color = Color("#4a2a16").darkened(0.1 if state.contains("pressed") else 0.0)
		st.set_corner_radius_all(roundi(12.0 * _u))
		st.set_border_width_all(roundi(2.5 * _u))
		st.border_color = HudTheme.WOOD_RIM
		st.anti_aliasing = true
		b.add_theme_stylebox_override(state, st)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	UiKit.gloss(b, _u)
	b.pressed.connect(func() -> void: EventBus.ui_clicked.emit())


## Segmented tab: gold with a press shadow when selected, dark with a rim
## otherwise.
func _tab(text: String) -> Button:
	var u: float = _u
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", HudTheme.title_bold())
	b.add_theme_font_size_override("font_size", roundi(15.5 * u))
	for pressed: bool in [false, true]:
		var st := StyleBoxFlat.new()
		st.set_corner_radius_all(roundi(14.0 * u))
		st.anti_aliasing = true
		if pressed:
			st.bg_color = HudTheme.GOLD_BUTTON
			st.border_color = HudTheme.GOLD_SHADOW
			st.border_width_bottom = roundi(4.0 * u)
			st.content_margin_bottom = 4.0 * u
		else:
			st.bg_color = Color("#4a2a16")
			st.border_color = Color("#6b4428")
			st.set_border_width_all(roundi(2.0 * u))
			st.expand_margin_bottom = -3.5 * u
		for state: String in (["pressed", "hover_pressed"] if pressed else ["normal", "hover"]):
			b.add_theme_stylebox_override(state, st)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	UiKit.gloss(b, u)
	b.add_theme_color_override("font_color", STEP_COLOR)
	b.add_theme_color_override("font_hover_color", HudTheme.CREAM)
	b.add_theme_color_override("font_pressed_color", HudTheme.GOLD_TEXT)
	b.add_theme_color_override("font_hover_pressed_color", HudTheme.GOLD_TEXT)
	b.pressed.connect(func() -> void: EventBus.ui_clicked.emit())
	return b


func _place() -> void:
	var u: float = _u
	var insets: Vector4 = UiStyle.safe_insets(get_viewport())
	var top: float = insets.y
	_back.reset_size()
	_back.size = Vector2(118.0, 46.0) * u
	_back.position = Vector2(13.0 * u + insets.x, top + 17.0 * u)
	_ribbon.reset_size()
	_ribbon.size.y = 23.5 * u
	_ribbon.position = Vector2((size.x - _ribbon.size.x) * 0.5, top + 70.5 * u)
	_title.reset_size()
	_title.size.x = size.x
	var tf: Font = _title.get_theme_font("font")
	var fs: int = _title.get_theme_font_size("font_size")
	_title.position = Vector2(0.0, top + 104.0 * u - ((_title.size.y - tf.get_height(fs)) * 0.5 + tf.get_ascent(fs) - fs * 0.7))
	# Panel content keeps the design's points; on a taller screen the panel
	# stays docked at the bottom, so everything below the pole shifts down.
	var dy: float = size.y - HudTheme.REFERENCE_SIZE.y * u
	var dx: float = (size.x - HudTheme.REFERENCE_SIZE.x * u) * 0.5
	_panel.position = Vector2(0.0, PANEL_POLE_Y * u + dy - HudTheme.FINIAL_RISE * u)
	_panel.size = Vector2(size.x, size.y - _panel.position.y)
	for it: Array in _placed:
		var c: Control = it[0]
		var r: Rect2 = it[1]
		if c is Label and r.size.y == 0.0:
			var l := c as Label
			l.size = Vector2(r.size.x * u, 0.0)
			l.reset_size()
			l.size.x = r.size.x * u
			var f: Font = l.get_theme_font("font")
			var lfs: int = l.get_theme_font_size("font_size")
			var asc: float = f.get_ascent(lfs) + (0.0 if l.vertical_alignment == VERTICAL_ALIGNMENT_TOP else (l.size.y - f.get_height(lfs) - l.get_line_count() * 0.0) * 0.5)
			if l.get_line_count() > 1:
				asc = f.get_ascent(lfs)
			l.position = Vector2(dx + r.position.x * u, dy + r.position.y * u - asc)
		else:
			c.position = Vector2(dx + r.position.x * u, dy + r.position.y * u)
			c.size = r.size * u
	_place_dot()
	_frame_lobby(top)
	_kb_bases.clear()
	for c: Control in [_panel, _tabs_box, _host_tab, _join_tab]:
		_kb_bases[c] = c.position.y # just placed by _place (unshifted)
	_kb_bases[_host_view] = 0.0 # full-rect views
	_kb_bases[_join_view] = 0.0
	_apply_kb_shift()


## Same framing as the duel (DuelHud.frame_arena), so Start Duel does not
## jump to a different view of the arena.
func _frame_lobby(_top: float) -> void:
	if _arena == null or not _arena.is_node_ready():
		return
	DuelHud.frame_arena(_arena, size, _u, UiStyle.safe_insets(get_viewport()))
	# Same camera as the duel; only the rival steps a little closer so its hat
	# clears the title block (the duel then moves it back by a few steps).
	var clear_y: float = _title.position.y + _title.size.y + 14.0 * _u
	var camera: Camera3D = _arena.get_camera()
	var hat: float = WorldAnchor.HEAD_Y * Arena.WIZARD_SCALE
	var opponent_z: float = _arena.get_opponent().position.z
	var p: Variant = WorldAnchor.to_screen(_arena, camera, Vector3(0.0, hat, opponent_z))
	if p != null and (p as Vector2).y < clear_y:
		opponent_z = DuelHud._lane_z_for(_arena, camera, hat, clear_y, opponent_z, 0.0)
		_arena.place_wizards(_arena.get_player().position.z, opponent_z)


## The green dot sits just left of the centred status text.
func _place_dot() -> void:
	if not _status_dot.visible:
		return
	var f: Font = _host_status.get_theme_font("font")
	var w: float = f.get_string_size(_host_status.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _host_status.get_theme_font_size("font_size")).x
	_status_dot.position.x = (size.x - w) * 0.5 - _status_dot.size.x - 10.0 * _u
	_status_dot.position.y = _host_status.position.y + (_host_status.size.y - _status_dot.size.y) * 0.5


func _show_tab(host: bool) -> void:
	_host_tab.set_pressed_no_signal(host)
	_join_tab.set_pressed_no_signal(not host)
	_host_view.visible = host
	_join_view.visible = not host
	_discovery.stop()
	LanSession.close_session()
	_hosting = false
	_rival_ready = false
	_start_duel.disabled = true
	_status_dot.visible = false
	_set_rival_waiting()
	if host:
		_refresh_ip()
		_start_host()
	else:
		_join_base = "Scanning local Wi-Fi"
		_on_hosts_changed([] as Array[Dictionary])
		if _discovery.start_scan() != OK:
			_join_base = "Could not scan this network. Type the host's IP below."
		_join_status.text = _join_base
	_place.call_deferred()


func _process(delta: float) -> void:
	_avoid_keyboard(delta)
	if _host_view.visible:
		_ip_timer -= delta
		if _ip_timer <= 0.0:
			_refresh_ip()
	# Animated "•••" on the waiting lines and the presence tag over the rival.
	_dots_timer -= delta
	if _dots_timer <= 0.0:
		_dots_timer = 0.4
		_dots = (_dots + 1) % 4
		var dots: String = "   " + "•".repeat(_dots) + " ".repeat(3 - _dots)
		if not _rival_shown:
			_presence.text = ("Waiting for rival" + dots) if _host_view.visible else "Host not found yet"
		if _host_view.visible and _hosting and not _rival_ready and not _rival_shown:
			_host_status.text = _status_base + dots
		if _join_view.visible and _join_base.begins_with("Scanning"):
			_join_status.text = _join_base + dots
	var head: Variant = WorldAnchor.head(_arena, GameState.RIVAL)
	if head != null:
		_presence.reset_size()
		var feet: Variant = WorldAnchor.to_screen(_arena, _arena.get_camera(), _arena.get_opponent().global_position)
		var below: float = (feet as Vector2).y if feet != null else (head as Vector2).y
		_presence.position = Vector2((size.x - _presence.size.x) * 0.5, below + 22.0 * _u)


## On a phone the on-screen keyboard covers the bottom of the screen, where
## the manual IP box sits: while it is open, only the bottom card (Host /
## Join tabs and their content) slides up above the keyboard; the title and
## the arena stay where they are.
func _avoid_keyboard(delta: float) -> void:
	var kb_px: int = DisplayServer.virtual_keyboard_get_height()
	var win_h: float = float(DisplayServer.window_get_size().y)
	var target: float = 0.0
	if kb_px > 0 and win_h > 0.0 and _ip_edit and _ip_edit.has_focus():
		var kb: float = float(kb_px) * size.y / win_h
		var bottom: float = _ip_edit.get_global_rect().end.y - _kb_shift + 14.0 * _u
		target = -maxf(bottom - (size.y - kb), 0.0)
	var shift: float = lerpf(_kb_shift, target, minf(delta * 14.0, 1.0))
	if absf(shift - _kb_shift) < 0.01:
		return
	_kb_shift = shift
	_apply_kb_shift()


func _apply_kb_shift() -> void:
	for c: Control in _kb_bases:
		c.position.y = float(_kb_bases[c]) + _kb_shift


func _refresh_ip() -> void:
	_ip_timer = IP_REFRESH
	var ip: String = LanDiscovery.hotspot_ip(IP.get_local_interfaces())
	if ip == "":
		ip = LanDiscovery.best_local_ip(IP.get_local_addresses())
	_ip_label.text = "Hotspot IP [b][color=#ffffff]%s[/color][/b]" % ip if ip != "" else "No hotspot yet: turn it on"


static func player_name() -> String:
	var model: String = OS.get_model_name()
	return "Wizard" if model == "" or model == "GenericDevice" else model.left(18)


# --- Rival presence ----------------------------------------------------------------

## No rival connected: the rival wizard turns greyscale.
func _set_rival_waiting() -> void:
	_rival_shown = false
	if _arena and _arena.is_node_ready():
		_arena.get_opponent().set_greyscale(true)
	_presence.add_theme_color_override("font_color", Color("#f0e6d0"))


## A rival is in: colour sweeps up from its feet, "Rival joined!" + green dot.
func _show_rival_joined(rival: String) -> void:
	if _rival_shown:
		return
	_rival_shown = true
	_arena.get_opponent().sweep_to_color(SWEEP_TIME)
	_presence.text = "Rival joined!"
	_presence.add_theme_color_override("font_color", JOINED_GREEN)
	_host_status.text = "Rival joined · %s" % rival
	_host_status.add_theme_color_override("font_color", JOINED_GREEN)
	_status_dot.visible = true
	_place_dot.call_deferred()


func rival_shown() -> bool:
	return _rival_shown


# --- Host -----------------------------------------------------------------------

func _toggle_hosting() -> void:
	if _hosting:
		_discovery.stop()
		LanSession.close_session()
		_hosting = false
		_rival_ready = false
		_start_duel.disabled = true
		_status_dot.visible = false
		_set_rival_waiting()
		_set_host_status("Not hosting", HudTheme.LABEL)
		_start_hosting.text = "Host"
		return
	_start_host()


func _start_host() -> void:
	_start_hosting.text = "Stop"
	var err: Error = LanSession.host(LanProtocol.DEFAULT_PORT)
	if err != OK:
		_set_host_status("Could not open port %d (%s)" % [LanProtocol.DEFAULT_PORT, error_string(err)], HudTheme.LABEL)
		_start_hosting.text = "Host"
		return
	_hosting = true
	if _discovery.start_host(player_name(), LanProtocol.DEFAULT_PORT, SaveManager.profile.overtime_on_any_unfinished) != OK:
		_set_host_status("Hosting · share your IP", HudTheme.LABEL)
	else:
		_set_host_status("Hosting · waiting for a rival", HudTheme.LABEL)


func _set_host_status(text: String, color: Color) -> void:
	_status_base = text
	_host_status.text = text
	_host_status.add_theme_color_override("font_color", color)


func _on_peer_connected(_peer_id: int) -> void:
	if _hosting:
		_set_host_status("A rival is joining", HudTheme.LABEL)


func _start_duel_as_host() -> void:
	if not (_hosting and _rival_ready and LanSession.is_connected_to_peer()):
		return
	LanSession.send_reliable([LanProtocol.Msg.DUEL_START, SaveManager.profile.overtime_on_any_unfinished])
	_discovery.stop()
	GameState.match_mode = GameState.MatchMode.LAN_HOST
	ScrollTransition.go(DUEL_SCENE, ScrollTransition.duel_title())


# --- Join -----------------------------------------------------------------------

func _on_hosts_changed(hosts: Array[Dictionary]) -> void:
	for child: Node in _rooms.get_children():
		child.queue_free()
	for h: Dictionary in hosts:
		_rooms.add_child(_room_card(h))


## Room card: portrait, room name + IP, and a Join button.
func _room_card(h: Dictionary) -> Panel:
	var u: float = _u
	var card: Panel = _box()
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.custom_minimum_size = Vector2(0.0, 59.5 * u)
	var portrait := _Portrait.new()
	portrait.u = u
	portrait.position = Vector2(8.5, 8.0) * u
	portrait.size = Vector2.ONE * 43.0 * u
	card.add_child(portrait)
	var name_label: Label = UiKit.text(str(h["name"]), u, 16.0, HudTheme.WHITE)
	name_label.add_theme_font_override("font", HudTheme.title_bold())
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.position = Vector2(60.0, 9.0) * u
	card.add_child(name_label)
	var sub: Label = UiKit.text("%s%s" % [h["ip"], " · overtime: any" if bool(h["overtime_any"]) else ""], u, 13.5, STEP_COLOR)
	sub.autowrap_mode = TextServer.AUTOWRAP_OFF
	sub.position = Vector2(60.0, 29.0) * u
	card.add_child(sub)
	var join: Button = UiKit.gold_button("Join", u, "", 44.5)
	join.add_theme_font_size_override("font_size", roundi(15.0 * u))
	join.position = Vector2(269.0, 10.0) * u
	join.size = Vector2(66.5, 44.5) * u
	join.pressed.connect(_join.bind(str(h["ip"]), int(h["port"])))
	card.add_child(join)
	return card


func _join(ip: String, port: int) -> void:
	if not ip.is_valid_ip_address():
		_set_join("That is not an IP address.")
		return
	_set_join("Connecting to %s..." % ip)
	if LanSession.join(ip, port) != OK:
		_set_join("Could not connect to %s." % ip)


func _set_join(text: String) -> void:
	_join_base = text
	_join_status.text = text


func _on_connection_succeeded() -> void:
	_set_join("Connected, saying hello...")
	LanSession.send_reliable([LanProtocol.Msg.HELLO, LanProtocol.PROTOCOL_VERSION,
		str(ProjectSettings.get_setting("application/config/version", "")), player_name()])


func _on_connection_failed() -> void:
	_set_join("Could not reach the host. Same Wi-Fi?")


func _on_peer_disconnected(_peer_id: int) -> void:
	_rival_ready = false
	_start_duel.disabled = true
	_set_rival_waiting()
	if _hosting:
		_set_host_status("Rival left · waiting for a rival", HudTheme.LABEL)
	elif _join_view.visible:
		_set_join("The host closed the room.")


# --- Handshake ------------------------------------------------------------------

func _on_packet(_peer_id: int, msg: Array) -> void:
	match int(msg[0]):
		LanProtocol.Msg.HELLO:
			if not _hosting:
				return
			if int(msg[1]) != LanProtocol.PROTOCOL_VERSION:
				LanSession.send_reliable([LanProtocol.Msg.REJECT, "Update the app to match the host (v%s)." %
					str(ProjectSettings.get_setting("application/config/version", ""))])
				_set_host_status("A rival with another app version tried to join", HudTheme.LABEL)
				return
			LanSession.remote_name = str(msg[3]).left(18)
			GameState.rival_name = LanSession.remote_name
			LanSession.send_reliable([LanProtocol.Msg.WELCOME, LanProtocol.PROTOCOL_VERSION, player_name(),
				SaveManager.profile.overtime_on_any_unfinished])
			# The host decides the map (ignored by builds without MAP_SELECT).
			LanSession.send_reliable([LanProtocol.Msg.MAP_SELECT, PS1Settings.current_arena()])
			_rival_ready = true
			_start_duel.disabled = false
			_show_rival_joined(LanSession.remote_name)
		LanProtocol.Msg.WELCOME:
			LanSession.remote_name = str(msg[2]).left(18)
			GameState.rival_name = LanSession.remote_name
			_set_join("Connected to %s · waiting for the host" % LanSession.remote_name)
			_discovery.stop()
			_show_rival_joined(LanSession.remote_name)
		LanProtocol.Msg.MAP_SELECT:
			if LanSession.role == LanSession.Role.CLIENT and PS1Settings.ARENA_MAPS.has(str(msg[1])):
				var changed: bool = str(msg[1]) != PS1Settings.current_arena()
				PS1Settings.session_map = str(msg[1])
				if changed:
					_make_arena()
		LanProtocol.Msg.REJECT:
			_set_join(str(msg[1]))
			LanSession.close_session()
		LanProtocol.Msg.DUEL_START:
			if LanSession.role == LanSession.Role.CLIENT:
				_discovery.stop()
				GameState.match_mode = GameState.MatchMode.LAN_CLIENT
				ScrollTransition.go(DUEL_SCENE, ScrollTransition.duel_title(), true) # never dropped (audit #9)


class _Cloth extends Control:
	var u: float = 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		UiKit.draw_cloth(self, size, u, true, 0.0)


class _Dot extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_circle(size * 0.5, size.x * 0.5, HudTheme.GREEN_DOT)


## Rival portrait on a room card: red disc, gold ring, dark-red hat.
class _Portrait extends Control:
	var u: float = 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = size.x * 0.5
		draw_circle(c, r, Color("#e8a93a"))
		draw_circle(c, r - 2.0 * u, Color("#e24c4c"))
		var brim := PackedVector2Array()
		for i: int in 25:
			var a: float = TAU * float(i) / 24.0
			brim.append(c + Vector2(cos(a) * r * 0.48, r * 0.3 + sin(a) * r * 0.14))
		draw_colored_polygon(brim, Color("#7a2626"))
		draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.3, r * 0.28), c + Vector2(0.0, -r * 0.45),
			c + Vector2(r * 0.3, r * 0.28)]), Color("#8f2f2f"))
		draw_arc(c + Vector2(0.0, -r * 0.3), r * 0.55, PI * 0.33, PI * 0.67, 12, Color("#f0a93a"), 2.0 * u, true)
