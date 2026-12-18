class_name RuneTemplates
extends RefCounted
## Rune ids and display data: names, glyph characters, how-to-draw text, and
## the clean canonical strokes the UI draws (Grimoire icons, the practice
## ghost, HUD rune chips, the cast ghost). Shapes are parametric, in unit space
## with y pointing down. Recognition itself is the CNN (RuneRecognizer); these
## shapes are display only.

const FIRE: StringName = &"fire"
const WATER: StringName = &"water"
const LIGHTNING: StringName = &"lightning"
const EARTH: StringName = &"earth"
const AEGIS: StringName = &"aegis"
const UNKNOWN: StringName = &"unknown"

const _CURVE_SAMPLES: int = 48


static func all_runes() -> Array[StringName]:
	return [FIRE, WATER, LIGHTNING, EARTH, AEGIS]


static func glyph(rune: StringName) -> String:
	match rune:
		FIRE:
			return "^"
		WATER:
			return "@"
		LIGHTNING:
			return "Z"
		EARTH:
			return "∞"
		AEGIS:
			return "O"
	return "?"


static func display_name(rune: StringName) -> String:
	match rune:
		FIRE:
			return "Fire"
		WATER:
			return "Water"
		LIGHTNING:
			return "Lightning"
		EARTH:
			return "Earth"
		AEGIS:
			return "Aegis"
	return "Unknown"


## How to draw the rune, for the Grimoire. Every rune is ONE stroke: the game
## recognizes it the moment the finger lifts.
static func how_to_draw(rune: StringName) -> String:
	match rune:
		FIRE:
			return "A peak (^): up and down, in one stroke."
		WATER:
			return "A spiral (@), about two turns, either way round."
		LIGHTNING:
			return "A Z in one stroke."
		EARTH:
			return "An infinity loop (∞) lying on its side, in one stroke."
		AEGIS:
			return "A circle (O) in one stroke."
	return ""


## The five glyphs in rune order, for hints ("^   @   Z   ∞   O").
static func glyph_hint() -> String:
	var glyphs: PackedStringArray = PackedStringArray()
	for rune: StringName in all_runes():
		glyphs.append(glyph(rune))
	return "   ".join(glyphs)


## The strokes that show the rune on screen (Grimoire icons), in unit space.
static func canonical_strokes(rune: StringName) -> Array[PackedVector2Array]:
	match rune:
		FIRE:
			return [_caret()]
		WATER:
			return [_spiral(2.0, 1.0, 0.0, 0.15)]
		LIGHTNING:
			return [_zigzag()]
		EARTH:
			return [_infinity()]
		AEGIS:
			return [_ellipse(Vector2(0.5, 0.5), Vector2(0.5, 0.5), 0.0)]
	return []


static func _caret() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0.0, 1.0), Vector2(0.5, 0.0), Vector2(1.0, 1.0)])


static func _zigzag() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(1.0, 1.0)])


## Closed ellipse with the given center and radii, rotated by `tilt`.
static func _ellipse(center: Vector2, radii: Vector2, tilt: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var rot := Transform2D(tilt, Vector2.ZERO)
	for i: int in _CURVE_SAMPLES + 1:
		var a: float = -PI * 0.5 - TAU * float(i) / float(_CURVE_SAMPLES)
		pts.append(center + rot * Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return pts


## Archimedean spiral from radius `inner` out to 1, `turns` turns. chirality 1
## turns counter-clockwise on screen, -1 clockwise. `phase` rotates the outer
## tail.
static func _spiral(turns: float, chirality: float, phase: float, inner: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n: int = _CURVE_SAMPLES * 2
	for i: int in n + 1:
		var t: float = float(i) / float(n)
		var a: float = phase - chirality * t * turns * TAU
		pts.append(Vector2(cos(a), sin(a)) * (inner + (1.0 - inner) * t))
	return pts


## Infinity loop lying on its side (lemniscate of Bernoulli), one stroke.
static func _infinity() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i: int in _CURVE_SAMPLES * 2 + 1:
		var a: float = TAU * float(i) / float(_CURVE_SAMPLES * 2)
		var d: float = 1.0 + sin(a) * sin(a)
		pts.append(Vector2(cos(a) / d, sin(a) * cos(a) / d))
	return pts
