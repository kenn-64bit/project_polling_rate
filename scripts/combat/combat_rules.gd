class_name CombatRules
extends RefCounted
## Pure combat math (CLAUDE.md sections 5 and 6), kept free of nodes so it can be
## unit tested. Damage stacks in this order:
##   Echo -> Red Zone -> (mid-air clash loss) -> reactions -> Overtime -> barrier
##   -> clamp to DAMAGE_CAP.

## The one HP knob for the whole game. Raise it to make duels last longer:
## the guardrails below are shares of it, so they scale along.
const MAX_HP: float = 100.0
## No single hit may deal more than 28% of max HP.
const DAMAGE_CAP: float = MAX_HP * 0.28

const RED_ZONE_DAMAGE: float = 0.85
const RED_ZONE_SPEED: float = 0.75
const OVERTIME_DAMAGE: float = 1.25
const CONDUCT_MULT: float = 1.4
const SHATTER_BONUS: float = 8.0

const BASE_CHANNEL: float = 0.25
const SOAKED_CHANNEL_MULT: float = 1.5

const BURN_DPS: float = 2.0
const BURN_TIME: float = 3.0
const SOAKED_TIME: float = 3.0

## Backfire costs 10% of max HP.
const BACKFIRE_SELF_DAMAGE: float = MAX_HP * 0.1
const BACKFIRE_STAGGER: float = 0.6

## Barrier raised at most this long before impact = Perfect Parry.
const PERFECT_PARRY_WINDOW: float = 0.45
## Lightning lands this long after its release: the bolt crackles across from
## the cloud, so an Aegis drawn on seeing the strike can still catch it.
const LIGHTNING_STRIKE_DELAY: float = 0.3

## Mid-air clashes: an element that counters the other gets this power bonus.
const COUNTER_MULT: float = 1.5
## Powers within this share of each other: both projectiles pop.
const CLASH_TIE_SHARE: float = 0.1
## The winner loses this share of the loser's power (unless it pierces).
const CLASH_LOSS_SHARE: float = 0.5
## attacker rune -> rune it beats in a clash.
const COUNTERS: Dictionary = {
	&"water": &"fire",
	&"earth": &"lightning",
	&"fire": &"earth",
	&"lightning": &"water",
}

## From this many previous consecutive casts of one spell on (Echo 30% or less), a
## spell keeps only its damage: no stagger, interrupt, shield break or statuses.
const UTILITY_LOST_AT_REPEATS: int = 2

## The attack spell cast a 4th time in a row (3 previous repeats) overloads its caster: a
## backfire instead of a cast. Spamming one rune is a self-inflicted loss, not a loop.
const ECHO_OVERLOAD_REPEATS: int = 3

const REACTION_CONDUCT: StringName = &"conduct"
const REACTION_SHATTER: StringName = &"shatter"


## Result of one hit landing on a wizard.
class HitResult:
	extends RefCounted
	var damage: float = 0.0
	var blocked: bool = false
	var perfect_parry: bool = false
	var shield_broken: bool = false
	var reactions: Array[StringName] = []
	## False when Echo Decay stripped the spell's utility (stagger, statuses, shield break, reactions).
	var utility: bool = true

	## True when the hit's on-hit effects (statuses, stagger) apply.
	func landed() -> bool:
		return not (blocked or perfect_parry)


## Seconds the caster channels before the spell releases.
static func channel_time(spell: SpellData, soaked: bool) -> float:
	return (spell.channel_time if spell else BASE_CHANNEL) * (SOAKED_CHANNEL_MULT if soaked else 1.0)


## Damage multiplier fixed at cast time: Echo Decay x Red Zone.
static func cast_power(echo_mult: float, zone: StabilitySystem.Zone) -> float:
	return echo_mult * (RED_ZONE_DAMAGE if zone == StabilitySystem.Zone.UNSTABLE else 1.0)


static func cast_speed(zone: StabilitySystem.Zone) -> float:
	return RED_ZONE_SPEED if zone == StabilitySystem.Zone.UNSTABLE else 1.0


## Reactions a spell triggers on the target's current statuses.
static func reactions_for(spell: SpellData, target: WizardState) -> Array[StringName]:
	var out: Array[StringName] = []
	if spell.rune == RuneTemplates.LIGHTNING and target.has_status(WizardState.SOAKED):
		out.append(REACTION_CONDUCT)
	if spell.rune == RuneTemplates.EARTH and target.has_status(WizardState.BURNED):
		out.append(REACTION_SHATTER)
	return out


## True when casting `spell` after `repeats` consecutive casts of itself backfires. Aegis is
## exempt: it is a reaction, and its instability surcharge already limits it.
static func echo_overload(spell: SpellData, repeats: int) -> bool:
	return spell != null and spell.is_attack() and repeats >= ECHO_OVERLOAD_REPEATS


## True when a spell cast after `repeats` consecutive casts of itself keeps its utility.
static func keeps_utility(repeats: int) -> bool:
	return repeats < UTILITY_LOST_AT_REPEATS


## Resolves a hit of `damage` (already scaled by cast_power and clash losses) on
## target. Does not change any state. utility = false (a spammed spell) turns off
## shield breaking and reactions; the caller also skips statuses and stagger.
static func resolve_hit(damage: float, spell: SpellData, target: WizardState, overtime: bool, utility: bool = true) -> HitResult:
	var r := HitResult.new()
	r.utility = utility
	var dmg: float = damage
	if target.barrier != null:
		if target.barrier_age <= PERFECT_PARRY_WINDOW:
			r.perfect_parry = true
			return r
		if spell.breaks_shields and utility:
			r.shield_broken = true
		else:
			r.blocked = true

	# A barrier that blocks the hit also stops its elemental reactions, as a
	# perfect parry does. Shield breakers get through, reactions too.
	if not r.blocked and utility:
		r.reactions = reactions_for(spell, target)
		if r.reactions.has(REACTION_CONDUCT):
			dmg *= CONDUCT_MULT
		if r.reactions.has(REACTION_SHATTER):
			dmg += SHATTER_BONUS
	if overtime:
		dmg *= OVERTIME_DAMAGE
	if r.blocked:
		dmg *= 1.0 - target.barrier.block_ratio
	r.damage = minf(dmg, DAMAGE_CAP)
	return r


## True if a's rune beats b's rune in a clash.
static func counters(a: SpellData, b: SpellData) -> bool:
	var beaten: StringName = COUNTERS.get(a.rune, &"")
	return beaten != &"" and beaten == b.rune


## Mid-air clash of two projectiles with current powers pa and pb.
## Returns the remaining powers (x for a, y for b); 0 means destroyed.
static func clash(pa: float, a: SpellData, pb: float, b: SpellData) -> Vector2:
	var ea: float = pa * (COUNTER_MULT if counters(a, b) else 1.0)
	var eb: float = pb * (COUNTER_MULT if counters(b, a) else 1.0)
	if absf(ea - eb) <= CLASH_TIE_SHARE * maxf(ea, eb):
		return Vector2.ZERO
	if ea > eb:
		var left_a: float = pa if a.pierces else maxf(pa - pb * CLASH_LOSS_SHARE, pa * 0.25)
		return Vector2(left_a, 0.0)
	var left_b: float = pb if b.pierces else maxf(pb - pa * CLASH_LOSS_SHARE, pb * 0.25)
	return Vector2(0.0, left_b)
