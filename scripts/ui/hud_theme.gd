class_name HudTheme
extends RefCounted
## Design tokens for the in-duel HUD (colours, sizes, fonts, timings), from the
## GUI spec. Sizes are points on a 390 x 844 pt portrait reference phone:
## multiply by unit() to get pixels for the current viewport.
##
## Fonts: Fredoka (titles, numbers) and Inter (body text), both OFL, bundled as
## variable-weight WOFF2 in assets/fonts/ (from the design pack). Weights are
## picked with FontVariation (title 600, title_bold 700, body 400/500).

const REFERENCE_SIZE: Vector2 = Vector2(390.0, 844.0)

# --- Fonts ---------------------------------------------------------------------------
const FONT_TITLE_PATHS: Array[String] = ["res://assets/fonts/Fredoka.woff2"]
const FONT_BODY_PATHS: Array[String] = ["res://assets/fonts/Inter.woff2"]

# --- Shared --------------------------------------------------------------------------
const WHITE: Color = Color(1.0, 1.0, 1.0)
const GAIN_FLASH: Color = Color("#fff3c4")
const DIM_WHILE_DRAWING: float = 0.35

# --- Pause + timer (top right) ---------------------------------------------------
const PAUSE_SIZE: float = 44.0
## Spec: top 40 / right 12 (on its reference phone that clears the notch).
## Moved into the corner: the safe-area inset is added on top of this.
const PAUSE_TOP: float = 40.0
const PAUSE_RIGHT: float = 12.0
const PAUSE_RADIUS: float = 14.0
const PAUSE_BG: Color = Color(18.0 / 255.0, 30.0 / 255.0, 22.0 / 255.0, 0.6)
const PAUSE_BAR: Vector2 = Vector2(4.0, 14.0)
const PAUSE_GAP: float = 3.5
## Timer pill: 8 pt under the pause button (spec: pause 40 + 44 + 8 = 92).
const TIMER_TOP: float = PAUSE_TOP + PAUSE_SIZE + 8.0
const TIMER_HEIGHT: float = 40.0
const TIMER_PAD_X: float = 12.0
const TIMER_RADIUS: float = 14.0
const TIMER_BG: Color = Color(16.0 / 255.0, 26.0 / 255.0, 20.0 / 255.0, 0.75)
const TIMER_ICON: Color = Color("#ffe2a6")
const TIMER_ICON_SIZE: float = 16.0
const TIMER_FONT: float = 21.0
const TIMER_OVERDRIVE: Color = Color("#ffc95c")
const TIMER_OVERTIME: Color = Color("#ff7a6e")

# --- Rival plate ----------------------------------------------------------------------
const RIVAL_WIDTH: float = 150.0
const RIVAL_TOP: float = 62.0
const RIVAL_BG: Color = Color(16.0 / 255.0, 26.0 / 255.0, 20.0 / 255.0, 0.8)
const RIVAL_RADIUS: float = 12.0
const RIVAL_PAD: Vector2 = Vector2(10.0, 6.0)
const RIVAL_HEIGHT: float = 39.0
const RIVAL_GAP: float = 5.0
const RIVAL_LABEL: Color = Color("#ffb0a6")
const RIVAL_LABEL_FONT: float = 12.0
const RIVAL_HP_FONT: float = 13.0
const RIVAL_BAR_HEIGHT: float = 7.0
const RIVAL_BAR_RADIUS: float = 4.0
const RIVAL_TRACK: Color = Color(1.0, 1.0, 1.0, 0.22)
const RIVAL_FILL: Color = Color("#ff5d52")
## Gap between the rival's head and the bottom of the plate.
const RIVAL_HEAD_GAP: float = 9.0

## Status tag under the rival plate (BURNED / SHIELDED / ...).
const STATUS_TAG_FONT: float = 10.0
const STATUS_TAG_BG: Color = Color(16.0 / 255.0, 26.0 / 255.0, 20.0 / 255.0, 0.8)

# --- Menus / cloth panels / buttons (GUI v2) ------------------------------------
const CLOTH_DARK: Color = Color("#5a3319")
const GROOVE: Color = Color("#3a200f")
const OUTLINE: Color = Color("#4a2a14")
const CREAM: Color = Color("#fff6e6")
const LABEL: Color = Color("#ffd9a0")
const SECONDARY: Color = Color("#e8cfae")
const GOLD_BUTTON: Color = Color("#ffc95c")
const GOLD_SHADOW: Color = Color("#b07a2a")
const GOLD_TEXT: Color = Color("#3a2414")
const WOOD_BUTTON: Color = Color("#4f2d17")
const WOOD_RIM: Color = Color("#b9803e")
const WOOD_TEXT: Color = Color("#ffd9a0")
const WOOD_SHADOW: Color = Color("#2e1a0c")
const RED_BUTTON: Color = Color("#c0453a")
const RED_SHADOW: Color = Color("#7a2a22")
const BUTTON_RADIUS: float = 16.0
## The solid "press" shadow under every button.
const BUTTON_SHADOW: float = 5.0
const MIN_TOUCH: float = 44.0
const PANEL_PAD: Vector4 = Vector4(20.0, 18.0, 22.0, 18.0)  # top, right, bottom, left
const TITLE_FONT: float = 43.0
const RIBBON_FONT: float = 15.0
const MENU_BUTTON_FONT: float = 20.0
const BODY_FONT: float = 14.0
const PINK_DEFEAT: Color = Color("#ff8fa3")
const STAR_ON: Color = Color("#ffc95c")
const STAR_OFF: Color = Color(1.0, 1.0, 1.0, 0.18)
const GREEN_DOT: Color = Color("#7ee07a")

# --- Damage number ---------------------------------------------------------------------
const DAMAGE_FONT: float = 28.0
const DAMAGE_OUTLINE: Color = Color("#c42c24")
const DAMAGE_OUTLINE_WIDTH: float = 2.0
const DAMAGE_RISE: float = 34.0
const DAMAGE_TIME: float = 0.9

# --- Rune row ---------------------------------------------------------------------------
const CHIP_SIZE: float = 54.0
## Chips are a little wider than tall (58 x 54).
const CHIP_WIDTH: float = 58.0
const CHIP_GAP: float = 8.0
const CHIP_RADIUS: float = 16.0
const CHIP_BG: Color = Color(16.0 / 255.0, 26.0 / 255.0, 20.0 / 255.0, 0.66)
const CHIP_GLYPH: float = 24.0
const CHIP_GLYPH_STROKE: float = 4.0
const CHIP_LABEL_FONT: float = 10.0
const CHIP_RING: float = 2.0
const CHIP_DIMMED: float = 0.45
## Gap between the rune chips and the banner pole (design: 694 -> 706).
const RUNE_ROW_GAP: float = 12.0
## Seconds a cast highlight stays on its chip.
const CHIP_HIGHLIGHT_TIME: float = 1.2

# --- Player banner ---------------------------------------------------------------------
const POLE_INSET: float = 4.0
const POLE_HEIGHT: float = 13.0
const POLE_COLOR: Color = Color("#9a6438")
const POLE_HIGHLIGHT: Color = Color("#c48a55")
const POLE_SHADOW: Color = Color("#4a2a14")
const FINIAL_SIZE: float = 21.0
const FINIAL_COLOR: Color = Color("#f0b23e")
const FINIAL_BORDER: Color = Color("#9a6a1c")
const FINIAL_RISE: float = 5.0
const CLOTH_TOP: float = 8.0
const CLOTH_INSET: float = 10.0
const CLOTH_COLOR: Color = Color("#6e4124")
const CLOTH_SHADOW: Color = Color(0.0, 0.0, 0.0, 0.25)
const TAB_SIZE: Vector2 = Vector2(21.0, 18.0)
const TAB_COLOR: Color = Color("#5a3319")
const TAB_AT: Array[float] = [0.087, 0.308, 0.5, 0.692, 0.913]
const STITCH: Color = Color(1.0, 214.0 / 255.0, 160.0 / 255.0, 0.38)
const STITCH_DASH: float = 6.0
## Content padding inside the stitching: top, right, bottom, left.
const BANNER_PAD: Vector4 = Vector4(12.0, 14.0, 26.0, 12.0)
const BANNER_GAP: float = 12.0
const CHAT_SIZE: float = 54.0
const CHAT_BG: Color = Color("#4f2d17")
const CHAT_RING: Color = Color("#b9803e")
const CHAT_RING_OPEN: Color = Color("#ffc95c")
const DIVIDER: Color = Color(1.0, 214.0 / 255.0, 160.0 / 255.0, 0.28)
const PORTRAIT_SIZE: float = 48.0
const PORTRAIT_BG: Color = Color("#2f63e0")
const PORTRAIT_RING: Color = Color("#e0a83a")
const PORTRAIT_RING_OUTER: Color = Color("#4a2a14")
const YOU_COLOR: Color = Color("#ffd9a0")
const YOU_FONT: float = 14.0
const HP_FONT: float = 22.0
const HP_COLOR: Color = Color("#fff6e6")
const HP_MAX_FONT: float = 13.0
const HP_MAX_COLOR: Color = Color("#e8cfae")
const HP_BAR_HEIGHT: float = 20.0
const HP_TRACK: Color = Color("#3a200f")
const HP_OUTLINE: Color = Color("#4a2a14")
const HP_FILL: Color = Color("#4f8bff")
const HP_SEGMENTS: int = 10
const HP_SEGMENT_LINE: Color = Color(58.0 / 255.0, 32.0 / 255.0, 15.0 / 255.0, 0.55)
const STATS_GAP: float = 9.0
const STABILITY_FONT: float = 11.0
const STABILITY_BAR_HEIGHT: float = 8.0
const STABILITY_FILL: Color = Color("#ffc95c")
const PILL_FONT: float = 9.0
const PILL_TEXT: Color = Color("#2a1e08")
## Tier pill colours per StabilitySystem.Zone (Focused, Unstable, Overload).
const PILL_BG: Array[Color] = [Color("#ffc95c"), Color("#ff9a3c"), Color("#ff5d52")]
const STABILITY_FILLS: Array[Color] = [Color("#ffc95c"), Color("#ff9a3c"), Color("#ff5d52")]
const STABILITY_TICKS: Array[float] = [0.7, 0.95]

# --- Idle hint, drawing zone, trail --------------------------------------------------
const HINT_CIRCLE: float = 104.0
## Countdown number shown inside the idle circle before the duel starts.
const HINT_COUNT_FONT: float = 44.0
const HINT_COUNT_COLOR: Color = Color(70.0 / 255.0, 60.0 / 255.0, 20.0 / 255.0, 0.75)
const HINT_COLOR: Color = Color(70.0 / 255.0, 60.0 / 255.0, 20.0 / 255.0, 0.28)
const HINT_TEXT: Color = Color(60.0 / 255.0, 50.0 / 255.0, 20.0 / 255.0, 0.7)
const HINT_FONT: float = 15.0
const ZONE_SIDE: float = 10.0
## Drawing zone top: 14 pt under the timer pill (spec: 146 = 92 + 40 + 14).
const ZONE_TOP: float = TIMER_TOP + TIMER_HEIGHT + 14.0
const ZONE_RADIUS: float = 26.0
const ZONE_STROKE: float = 3.0
const ZONE_DASH: float = 12.0
const ZONE_GAP: float = 9.0
const ZONE_LINE: Color = Color(1.0, 1.0, 1.0, 0.9)
const ZONE_FILL: Color = Color(1.0, 1.0, 1.0, 0.06)
const DRAW_TINT: Color = Color(10.0 / 255.0, 30.0 / 255.0, 60.0 / 255.0, 0.16)
const TRAIL_CORE: Color = Color("#eaf6ff")
const TRAIL_GLOW: Color = Color("#5fb8ff")
## Stroke colour setting (ProfileData.stroke_color): the six glow colours;
## the core is the glow lightened toward white.
const STROKE_COLORS: Array[Color] = [
	Color("#5fb8ff"),
	Color("#a77bff"),
	Color("#ffc94a"),
	Color("#4fe0a6"),
	Color("#ff7eb6"),
	Color("#f4f4f4"),
]
const STROKE_COLOR_NAMES: Array[String] = ["Sky", "Violet", "Gold", "Mint", "Pink", "White"]


static func stroke_glow(index: int) -> Color:
	return STROKE_COLORS[clampi(index, 0, STROKE_COLORS.size() - 1)]


static func stroke_core(index: int) -> Color:
	return stroke_glow(index).lerp(Color.WHITE, 0.82)


const TRAIL_CORE_WIDTH: float = 4.0
const TRAIL_GLOW_WIDTH: float = 14.0
const TRAIL_TIP: float = 7.0
const HELPER_FONT: float = 13.0
const GHOST_ALPHA: float = 0.28
const GHOST_TIME: float = 0.4
## The cast glyph popup has one size (pt), whatever the player's stroke box was.
const GHOST_SIZE: float = 64.0

## Floating combat text (Label3D): smaller and softer than before.
const FLOAT_SCALE: float = 0.7
const FLOAT_FONT_SIZE: int = 44
const FLOAT_OUTLINE_SIZE: int = 7

## Centre-screen phase banner (DUEL! / OVERDRIVE ...).
const PHASE_BANNER_FONT: int = 40
const PHASE_BANNER_OUTLINE: int = 8
const PHASE_BANNER_OUTLINE_COLOR: Color = Color(0.12, 0.09, 0.08, 0.6)

# --- Cast banner -----------------------------------------------------------------------
const CAST_FONT: float = 18.0
const CAST_TEXT: Color = Color("#d6ecff")
const CAST_BG: Color = Color(12.0 / 255.0, 40.0 / 255.0, 80.0 / 255.0, 0.7)
const CAST_PAD: Vector2 = Vector2(20.0, 8.0)
const CAST_Y: float = 401.0
const CAST_HOLD: float = 1.0
const CAST_TRACKING: float = 0.06
const YOU_TRACKING: float = 0.08
const RIVAL_TRACKING: float = 0.04
## Short status messages (Staggered, Backfire...) use the same pill.
const WARN_BG: Color = Color(80.0 / 255.0, 20.0 / 255.0, 12.0 / 255.0, 0.7)

# --- Hurt / incoming ---------------------------------------------------------------------
const VIGNETTE: Color = Color(220.0 / 255.0, 60.0 / 255.0, 30.0 / 255.0, 0.55)
const VIGNETTE_BLUR: float = 60.0
const VIGNETTE_SPREAD: float = 18.0
const VIGNETTE_TIME: float = 0.6
const COUNTER_RING: Color = Color("#e9ffd2")
const COUNTER_FILL: Color = Color(189.0 / 255.0, 242.0 / 255.0, 138.0 / 255.0, 0.12)
const COUNTER_WIDTH: float = 6.0
const COUNTER_DASH: float = 4.0
const COUNTER_GAP: float = 12.0
## Counter cue length when the threat has no projectile ETA (an instant arc).
const COUNTER_MIN_TIME: float = 0.6

# --- Emotes ------------------------------------------------------------------------------
const EMOTE_PANEL_SIDE: float = 12.0
const EMOTE_PANEL_BOTTOM: float = 144.0
const EMOTE_PANEL_BG: Color = Color("#16221b")
const EMOTE_PANEL_RADIUS: float = 18.0
const EMOTE_PANEL_PAD: float = 12.0
const EMOTE_PANEL_SHADOW: Color = Color(0.0, 0.0, 0.0, 0.3)
const EMOTE_FACE_GAP: float = 6.0
const EMOTE_FACE_HEIGHT: float = 56.0
const EMOTE_FACE_RADIUS: float = 14.0
const EMOTE_FACE_BG: Color = Color("#26372d")
const EMOTE_FACE_SIZE: float = 40.0
const EMOTE_MUTE_FONT: float = 12.0
const EMOTE_MUTE_COLOR: Color = Color("#a9b8ae")
const BUBBLE_MINE: float = 72.0
const BUBBLE_RIVAL: float = 64.0
const BUBBLE_RADIUS: float = 20.0
const BUBBLE_FACE_SHARE: float = 0.75
const BUBBLE_TAIL: float = 12.0
const BUBBLE_TIME: float = 2.6
## Seconds between two emotes from the same side.
const EMOTE_COOLDOWN: float = 3.0
const EMOTES: Array[StringName] = [&"laugh", &"angry", &"cry", &"wow", &"cool", &"love"]

# --- Runes -------------------------------------------------------------------------------
## Rune chip order (left to right).
const CHIP_RUNES: Array[StringName] = [&"fire", &"water", &"lightning", &"earth", &"aegis"]

static var _title_font: Font
static var _body_font: Font
static var _weighted: Dictionary = {}
static var _fonts_loaded: bool = false
static var _faces: Dictionary = {}
static var _tracked: Dictionary = {}


## Pixels per point: the reference phone scaled to fit the viewport.
static func unit(viewport_size: Vector2) -> float:
	return minf(viewport_size.x / REFERENCE_SIZE.x, viewport_size.y / REFERENCE_SIZE.y)


static func rune_color(rune: StringName) -> Color:
	match rune:
		&"fire":
			return Color("#ffa04d")
		&"water":
			return Color("#7cc4ff")
		&"lightning":
			return Color("#d2b4ff")
		&"earth":
			return Color("#e7b072")
		&"aegis":
			return Color("#bdf28a")
	return WHITE


static func rune_label(rune: StringName) -> String:
	return RuneTemplates.display_name(rune)


## Cast banner title per rune.
static func cast_title(rune: StringName) -> String:
	match rune:
		&"fire":
			return "FIREBALL"
		&"water":
			return "WATER BOLT"
		&"lightning":
			return "LIGHTNING ARC"
		&"earth":
			return "BOULDER"
		&"aegis":
			return "AEGIS"
	return RuneTemplates.display_name(rune).to_upper()


## Tier pill text per StabilitySystem.Zone.
static func zone_title(zone: int) -> String:
	match zone:
		StabilitySystem.Zone.UNSTABLE:
			return "UNSTABLE"
		StabilitySystem.Zone.BACKFIRE:
			return "OVERLOAD"
	return "FOCUSED"


## Fredoka SemiBold (600): labels, buttons, numbers.
static func title_font() -> Font:
	return _weight(true, 600)


## Fredoka Bold (700): screen titles, big numbers.
static func title_bold() -> Font:
	return _weight(true, 700)


## Inter Regular (400): body text.
static func body_font() -> Font:
	return _weight(false, 400)


## Inter Medium/SemiBold for emphasised body text.
static func body_medium(weight: int = 500) -> Font:
	return _weight(false, weight)


static func _weight(title: bool, weight: int) -> Font:
	_load_fonts()
	var base: Font = _title_font if title else _body_font
	if base == null:
		return ThemeDB.fallback_font
	var key: String = "%s%d" % ["t" if title else "b", weight]
	if not _weighted.has(key):
		var v := FontVariation.new()
		v.base_font = base
		v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_weighted[key] = v
	return _weighted[key]


static func _load_fonts() -> void:
	if _fonts_loaded:
		return
	_fonts_loaded = true
	_title_font = _first_font(FONT_TITLE_PATHS)
	_body_font = _first_font(FONT_BODY_PATHS)


static func _first_font(paths: Array[String]) -> Font:
	for path: String in paths:
		if ResourceLoader.exists(path):
			var f := load(path) as Font
			if f:
				return f
	return null


## `font` with extra letter spacing (tracking) of `em` x `font_size` pixels, as
## CSS letter-spacing in em. Cached per font, size and spacing.
static func tracked(font: Font, font_size: int, em: float) -> Font:
	var spacing: int = roundi(em * float(font_size))
	if spacing == 0:
		return font
	var key: String = "%d:%d" % [font.get_instance_id(), spacing]
	if not _tracked.has(key):
		var v := FontVariation.new()
		# Nested variations drop the inner one's axes (weight): flatten.
		var fv := font as FontVariation
		if fv:
			v.base_font = fv.base_font
			v.variation_opentype = fv.variation_opentype
		else:
			v.base_font = font
		v.spacing_glyph = spacing
		_tracked[key] = v
	return _tracked[key]


## Emote face texture (assets/sprites/emotes/<id>.svg).
static func face(emote: StringName) -> Texture2D:
	if not _faces.has(emote):
		var path: String = "res://assets/sprites/emotes/%s.svg" % emote
		_faces[emote] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _faces[emote]


# --- Drawing helpers (shared by the custom-drawn components) -------------------------


## Dashed polyline along a closed or open path.
static func draw_dashed(canvas: CanvasItem, points: PackedVector2Array, color: Color, width: float, dash: float, gap: float, closed: bool = true) -> void:
	var n: int = points.size()
	if n < 2:
		return
	var on: bool = true
	var left: float = dash
	var segs: int = n if closed else n - 1
	for i: int in segs:
		var a: Vector2 = points[i]
		var b: Vector2 = points[(i + 1) % n]
		var seg: float = a.distance_to(b)
		var t: float = 0.0
		while t < seg:
			var step: float = minf(left, seg - t)
			if on:
				canvas.draw_line(a.lerp(b, t / seg), a.lerp(b, (t + step) / seg), color, width, true)
			t += step
			left -= step
			if left <= 0.0:
				on = not on
				left = dash if on else gap


## Points along a rounded rectangle's outline (clockwise from the top-left).
static func rounded_rect_points(r: Rect2, radius: float, arc_steps: int = 6) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var rad: float = minf(radius, minf(r.size.x, r.size.y) * 0.5)
	var corners: Array[Vector2] = [
		r.position + Vector2(rad, rad), Vector2(r.end.x - rad, r.position.y + rad), r.end - Vector2(rad, rad), Vector2(r.position.x + rad, r.end.y - rad)
	]
	var starts: Array[float] = [PI, -PI * 0.5, 0.0, PI * 0.5]
	for c: int in 4:
		for k: int in arc_steps + 1:
			var a: float = starts[c] + PI * 0.5 * float(k) / float(arc_steps)
			pts.append(corners[c] + Vector2(cos(a), sin(a)) * rad)
	return pts


## Filled rounded rectangle via a StyleBoxFlat (radius in pixels).
static func draw_round_rect(canvas: CanvasItem, r: Rect2, color: Color, radius: float, border: float = 0.0, border_color: Color = Color.TRANSPARENT) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(roundi(radius))
	if border > 0.0:
		box.set_border_width_all(roundi(border))
		box.border_color = border_color
	box.anti_aliasing = true
	canvas.draw_style_box(box, r)


## Text with its top-left at `pos`, vertically centred in `line_height`.
static func draw_text(
	canvas: CanvasItem,
	font: Font,
	pos: Vector2,
	text: String,
	size: int,
	color: Color,
	width: float = -1.0,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
	outline: int = 0,
	outline_color: Color = Color.BLACK
) -> void:
	var ascent: float = font.get_ascent(size)
	var baseline := Vector2(pos.x, pos.y + ascent)
	if outline > 0:
		canvas.draw_string_outline(font, baseline, text, align, width, size, outline, outline_color)
	canvas.draw_string(font, baseline, text, align, width, size, color)


static func text_width(font: Font, text: String, size: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
