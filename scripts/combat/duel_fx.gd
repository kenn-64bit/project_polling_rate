class_name DuelFx
extends RefCounted
## What the player sees and feels for each combat event: wizard animations,
## float text, bursts, lightning arcs and haptics. Pure presentation, no rules.
## Shared by DuelController (Solo and LAN host, which compute the events) and
## LanDuelClient (which receives them from the host), so both phones show the
## same thing. `human`: the side is the player on THIS phone (haptics).

const HAPTIC_RED_ZONE: int = 40
const HAPTIC_BACKFIRE: int = 120
const HAPTIC_HIT: int = 30
const HAPTIC_PARRY: int = 60
const BURN_TEXT_STEP: float = 2.0


static func _ok(arena: Arena) -> bool:
	return arena != null and is_instance_valid(arena) and arena.is_inside_tree()


static func channel_started(arena: Arena, side: int, spell: SpellData, channel_s: float, echo_mult: float, unstable: bool, human: bool) -> void:
	if not _ok(arena) or spell == null or arena.wizard(side) == null:
		return
	arena.wizard(side).start_channel(spell, channel_s)
	if spell.kind == SpellData.Kind.INSTANT:
		arena.lightning_cloud(side, channel_s)
	if echo_mult < 1.0:
		arena.float_text(side, "ECHO %d%%" % roundi(echo_mult * 100.0), Palette.FIZZLE)
	if unstable and human:
		Haptics.vibrate(HAPTIC_RED_ZONE)


## Channel finished: the cast animation, and the arc for an instant spell.
static func released(arena: Arena, side: int, spell: SpellData) -> void:
	if not _ok(arena) or spell == null or arena.wizard(side) == null:
		return
	var view: Wizard = arena.wizard(side)
	view.end_channel()
	view.cast_spell(spell)
	if spell.id == &"water":
		arena.water_cast(side)
	if spell.kind == SpellData.Kind.INSTANT:
		arena.lightning_strike(side, spell.color, CombatRules.LIGHTNING_STRIKE_DELAY)


static func backfired(arena: Arena, side: int, human: bool) -> void:
	if not _ok(arena) or arena.wizard(side) == null:
		return
	arena.wizard(side).backfire(CombatRules.BACKFIRE_STAGGER)
	arena.float_text(side, "BACKFIRE -%d" % int(CombatRules.BACKFIRE_SELF_DAMAGE), Palette.STABILITY_OVERLOAD, true)
	if human:
		Haptics.vibrate(HAPTIC_BACKFIRE)


static func burn_tick(arena: Arena, side: int) -> void:
	if _ok(arena):
		arena.float_text(side, "-%d" % int(BURN_TEXT_STEP), Palette.status_color(WizardState.BURNED), false, &"burn")


## A resolved hit on `target` (see CombatRules.HitResult).
static func hit(
	arena: Arena,
	target: int,
	spell: SpellData,
	damage: float,
	perfect_parry: bool,
	blocked: bool,
	shield_broken: bool,
	reactions: Array[StringName],
	human: bool,
	utility: bool = true
) -> void:
	if not _ok(arena) or spell == null:
		return
	var tv: Wizard = arena.wizard(target)
	if tv == null:
		return
	var at: Vector3 = tv.chest_position()
	if perfect_parry:
		tv.barrier_ping(true)
		arena.impact(at, Color("fff3b0"), &"aegis", 1.2)
		arena.float_text(target, "PERFECT PARRY!", Palette.OVERDRIVE_GOLD, true)
		if human:
			Haptics.vibrate(HAPTIC_PARRY)
		return
	if shield_broken:
		arena.float_text(target, "SHIELD BROKEN", Palette.STONE)
		arena.impact(at, Palette.AEGIS, &"break", 1.1)
	if blocked:
		tv.barrier_ping(false)
		if not shield_broken:
			arena.impact(at, Palette.AEGIS, &"aegis", 0.8)
	if damage > 0.0:
		tv.hit_flash(spell.color.lightened(0.5))
		# On-hit effect per element (SpellFx.impact: flash, ring, sparks, smoke + extras).
		arena.impact(at, spell.color, spell.id, clampf(damage / 18.0, 0.6, 1.2))
		arena.float_text(target, "-%d" % maxi(1, roundi(damage)), Palette.DAMAGE_TEXT, damage >= 15.0, &"damage")
		if human:
			Haptics.vibrate(HAPTIC_HIT)
	for rx: StringName in reactions:
		if rx == CombatRules.REACTION_CONDUCT:
			arena.float_text(target, "CONDUCT!", Palette.LIGHTNING, true)
		elif rx == CombatRules.REACTION_SHATTER:
			arena.float_text(target, "SHATTER!", Palette.EARTH.lightened(0.3), true)
	if not (blocked or perfect_parry) and utility and spell.stagger_time > 0.0:
		tv.stagger(spell.stagger_time)


static func clash(arena: Arena, mid: Vector3, color: Color) -> void:
	if not _ok(arena):
		return
	arena.impact(mid, color, &"clash", 1.0)


static func match_over(arena: Arena, winner: int) -> void:
	if _ok(arena) and winner >= 0 and winner <= 1:
		arena.wizard(winner).celebrate()
		arena.wizard(1 - winner).knock_out()
