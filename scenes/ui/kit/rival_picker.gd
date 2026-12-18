class_name RivalPicker
extends PanelContainer
## Home screen rival picker (design 07): a cream bar with a gold rim and a dark
## press shadow; square ‹ › tiles at both ends; in the middle the tier's hat,
## the tier name and "Easy · 11 W · 8 L". Emits tier_changed when an arrow is
## tapped (wraps around).

signal tier_changed(tier: int)

const TIER_COLORS: Array[Color] = [Color("#8f2f2f"), Color("#2f4fb0"), Color("#5a2a8a")]
const DIFFICULTY: Array[String] = ["Easy", "Medium", "Hard"]
const CREAM: Color = Color("#fff1d8")
const RIM: Color = Color("#d9a23e")
const TILE: Color = Color("#e8d3b0")
const INK: Color = Color("#3a2414")
const SUB: Color = Color("#6b4a33")

var u: float = 1.0
var tier: int = 1

var _hat: UiIcon
var _name: Label
var _desc: Label


func setup(p_u: float, p_tier: int) -> void:
	u = p_u
	tier = clampi(p_tier, 0, 2)
	custom_minimum_size = Vector2(0.0, 54.0 * u)
	var style := StyleBoxFlat.new()
	style.bg_color = CREAM
	style.set_corner_radius_all(roundi(HudTheme.BUTTON_RADIUS * u))
	style.set_border_width_all(roundi(2.0 * u))
	style.border_color = RIM
	style.shadow_color = HudTheme.WOOD_SHADOW
	style.shadow_size = 1
	style.shadow_offset = Vector2(0.0, 6.0 * u)
	style.expand_margin_bottom = 0.0
	style.content_margin_left = 6.0 * u
	style.content_margin_right = 6.0 * u
	style.content_margin_top = 6.0 * u
	style.content_margin_bottom = 6.0 * u
	style.anti_aliasing = true
	add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	add_child(row)
	var prev: Button = _arrow("back")
	prev.pressed.connect(func() -> void: _step(-1))
	row.add_child(prev)
	var mid := HBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", roundi(10.0 * u))
	row.add_child(mid)
	_hat = UiIcon.new()
	_hat.kind = "wizard_hat"
	_hat.custom_minimum_size = Vector2.ONE * 24.0 * u
	_hat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_child(_hat)
	var text := VBoxContainer.new()
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_theme_constant_override("separation", roundi(-3.0 * u))
	mid.add_child(text)
	_name = UiKit.text("", u, 15.0, INK)
	_name.add_theme_font_override("font", HudTheme.title_bold())
	_desc = UiKit.text("", u, 11.5, SUB)
	for l: Label in [_name, _desc]:
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		text.add_child(l)
	var next: Button = _arrow("forward")
	next.pressed.connect(func() -> void: _step(1))
	row.add_child(next)
	refresh()


## Round wood button with a gold rim and cream chevron, the same family as
## the game's other round buttons (Settings, Back), sized to sit inside the card.
func _arrow(icon: String) -> Button:
	var b: Button = UiKit.round_icon_button(icon, u, 36.0)
	b.custom_minimum_size = Vector2.ONE * 38.0 * u
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


func _step(d: int) -> void:
	tier = (tier + d + 3) % 3
	refresh()
	tier_changed.emit(tier)


func refresh() -> void:
	var p: ProfileData = SaveManager.profile
	_hat.color = TIER_COLORS[tier]
	_name.text = GameState.tier_name(tier)
	_desc.text = "%s · %d W · %d L" % [DIFFICULTY[tier], p.ai_wins[tier], p.ai_losses[tier]]
