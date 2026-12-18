class_name SpellData
extends Resource
## One castable spell. Each of the 5 runes casts exactly one spell (CLAUDE.md
## section 6). Instances live as .tres files in res://resources/spells/ and are
## looked up through SpellRegistry. All numbers are the spell's 100% power
## values; Echo Decay, the Red Zone and Overtime scale them at cast time (see
## CombatRules).

enum Kind {
	PROJECTILE, ## Travels down the lane; can clash mid-air; hits the enemy hurtbox.
	INSTANT, ## Hits the enemy the moment the channel ends (lightning arcs).
	BARRIER, ## Raises a barrier on the caster.
}

@export var id: StringName = &""
@export var display_name: String = ""
## The rune (RuneTemplates id) whose glyph casts this spell.
@export var rune: StringName = &""
@export var kind: Kind = Kind.PROJECTILE
@export var damage: float = 0.0
## Lane speed in world units per second (projectiles only).
@export var speed: float = 6.0
## Instability added on cast, in percent.
@export var instability_cost: float = 20.0
## Wind-up before release (s): the visible telegraph the rival can react to.
@export var channel_time: float = 0.5
@export var color: Color = Color.WHITE
@export_multiline var description: String = ""

@export_group("On hit")
@export var applies_burn: bool = false
@export var applies_soaked: bool = false
## Cast lock + channel interrupt on the target, in seconds.
@export var stagger_time: float = 0.0
## Cancels the target's current channel.
@export var interrupts: bool = false
## Shatters a normal (non-perfect) barrier and hits at full damage.
@export var breaks_shields: bool = false
## Not weakened when it wins a mid-air clash.
@export var pierces: bool = false

@export_group("Barrier")
@export var barrier_time: float = 0.0
## Share of damage blocked, 0..1.
@export var block_ratio: float = 0.0


func is_attack() -> bool:
	return kind == Kind.PROJECTILE or kind == Kind.INSTANT


## Short glyph label, e.g. "^".
func glyph_text() -> String:
	return RuneTemplates.glyph(rune)
