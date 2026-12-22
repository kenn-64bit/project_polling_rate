class_name Palette
extends RefCounted
## Daylight v1 palette (CLAUDE.md section 2). Soft, warm environment tones, with
## saturated colors reserved for wizards, runes and spell effects.

# Sky, haze and meadow (slightly muted naturals so spells pop)
const SKY: Color = Color("bfe3f2")
const AMBIENT: Color = Color("cfe4f5")
const HAZE: Color = Color("dcebf2")
const SUN: Color = Color("fff1d6")
const MEADOW: Color = Color("93c174")
const MEADOW_LIGHT: Color = Color("a9cf88")
const MEADOW_DARK: Color = Color("78a95d")

# Clearing, wood and stone
const DIRT: Color = Color("ecdcb8")
const DIRT_LIGHT: Color = Color("f3e8cc")
const DIRT_EDGE: Color = Color("d6c199")
const WOOD: Color = Color("a0714c")
const WOOD_DARK: Color = Color("6e4b30")
const STONE: Color = Color("b6bab3")
const STONE_DARK: Color = Color("939890")
const LANTERN: Color = Color("ffd88a")

# Foliage
const FOLIAGE: Color = Color("6ea862")
const FOLIAGE_LIGHT: Color = Color("94c57b")
const FOLIAGE_DARK: Color = Color("4f8a52")
const FRUIT: Color = Color("f4a35c")

# Wildflowers
const FLOWERS: Array[Color] = [
	Color("ff6b7a"),
	Color("ffd447"),
	Color("ffffff"),
	Color("f7a1d0"),
	Color("6f9cff"),
]

# Wizards
const PLAYER_ROBE: Color = Color("3a74d6")
const OPPONENT_ROBE: Color = Color("d6454f")
const SKIN: Color = Color("ffdcbf")
const HAIR: Color = Color("7a4b2e")
const EYE: Color = Color("2b2233")

# Drawing pad and UI
const PARCHMENT: Color = Color("fbf3df")
const PARCHMENT_GRID: Color = Color(0.58, 0.45, 0.28, 0.14)
const PARCHMENT_BORDER: Color = Color("c9a874")
const DESK: Color = Color("8a5d3b")
const INK: Color = Color("4b3a72")
const INK_GLOW: Color = Color(0.56, 0.45, 0.98, 0.32)
const FIZZLE: Color = Color("9a948a")
const UI_DARK: Color = Color("3b2f2a")
const UI_CREAM: Color = Color("fff8e8")
const UI_PANEL: Color = Color(1.0, 0.97, 0.9, 0.88)
const STABILITY_CALM: Color = Color("e9c44a")

# Runes (vibrant pops)
const FIRE: Color = Color("e63946")
const WATER: Color = Color("2f6fdb")
const LIGHTNING: Color = Color("f2b200")
const EARTH: Color = Color("2a9d5c")
const AEGIS: Color = Color("17b3a8")


static func rune_color(rune: StringName) -> Color:
	match rune:
		RuneTemplates.FIRE:
			return FIRE
		RuneTemplates.WATER:
			return WATER
		RuneTemplates.LIGHTNING:
			return LIGHTNING
		RuneTemplates.EARTH:
			return EARTH
		RuneTemplates.AEGIS:
			return AEGIS
	return FIZZLE


# --- Milestone 3+ -----------------------------------------------------------------

const STABILITY_UNSTABLE: Color = Color("f07a2e")
const STABILITY_OVERLOAD: Color = Color("d6283a")
const OVERDRIVE_GOLD: Color = Color("e8a800")
const OVERTIME_RED: Color = Color("d6283a")
const HEAL_GREEN: Color = Color("2a9d5c")
const DAMAGE_TEXT: Color = Color("fff1d6")
## Floating text keeps a soft, translucent outline so it never dominates the arena.
const FLOAT_OUTLINE: Color = Color(0.16, 0.12, 0.1, 0.55)
const FLOAT_CALM: float = 0.22


## A colour eased toward cream and slightly translucent, for floating combat text.
static func calm(c: Color) -> Color:
	var mixed: Color = c.lerp(UI_CREAM, FLOAT_CALM)
	mixed.a = 0.92
	return mixed


static func stability_color(zone: int) -> Color:
	match zone:
		StabilitySystem.Zone.UNSTABLE:
			return STABILITY_UNSTABLE
		StabilitySystem.Zone.BACKFIRE:
			return STABILITY_OVERLOAD
	return STABILITY_CALM


static func status_color(status: StringName) -> Color:
	match status:
		WizardState.BURNED:
			return FIRE.lightened(0.2)
		WizardState.SOAKED:
			return WATER.lightened(0.35)
		WizardState.STAGGERED:
			return EARTH.lightened(0.35)
		WizardState.SHIELDED:
			return AEGIS.lightened(0.4)
	return Color.WHITE


static func status_tag(status: StringName) -> String:
	match status:
		WizardState.BURNED:
			return "BURNED"
		WizardState.SOAKED:
			return "SOAKED"
		WizardState.STAGGERED:
			return "STAGGERED"
		WizardState.SHIELDED:
			return "SHIELDED"
	return String(status).to_upper()
