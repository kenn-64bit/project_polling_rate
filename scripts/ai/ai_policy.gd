class_name AiPolicy
extends RefCounted
## Spell choice for WizardAI, kept free of nodes and autoloads so it can be simulated
## deterministically in headless tests (tests/test_ai_sim.gd). It reads only what the AI
## may see: its own WizardState (stability, Echo history) and the foe's visible statuses.
##
## Variety by tier (the Echo history `me.echo` holds the last 3 spells cast):
## * Apprentice: casual weighted random with a per-match favourite, so repeats happen.
## * Adept: scores the best spell but is penalised for repeating and favours runes it has
##   not used in its last 2 casts.
## * Archmage: heavy repeat penalty, a bonus for runes not in its last 3 casts, and combo
##   follow-ups (Water -> Lightning Conduct, Fire -> Earth Shatter, shield breakers vs Aegis).

## Same values as GameState.AiTier (kept here so tests can use this class without autoloads).
const TIER_APPRENTICE: int = 0
const TIER_ADEPT: int = 1
const TIER_ARCHMAGE: int = 2

const ATTACK_RUNES: Array[StringName] = [RuneTemplates.FIRE, RuneTemplates.WATER, RuneTemplates.LIGHTNING, RuneTemplates.EARTH]

const FAVOURITE_WEIGHT: float = 2.0
const ADEPT_REPEAT_PENALTY: float = 0.45
const ADEPT_ROTATION_BONUS: float = 0.4
const ARCHMAGE_REPEAT_PENALTY: float = 0.9
const ARCHMAGE_FRESH_BONUS: float = 0.32
const COMBO_BONUS: float = 0.55
## Water's slow + cast cancel, in HP-equivalent, so its low damage does not bury it in the AI's ranking.
const WATER_UTILITY_VALUE: float = 4.0


static func attack_options() -> Array[SpellData]:
	var out: Array[SpellData] = []
	for rune: StringName in ATTACK_RUNES:
		out.append(SpellRegistry.for_rune(rune))
	return out


## Returns the spell to start drawing, or null. `favourite` is the Apprentice's pet rune.
static func choose(
	tier: int, me: WizardState, foe: WizardState, rng: RandomNumberGenerator, favourite: StringName = &"", enemy_aegis_casts: int = 0
) -> SpellData:
	var options: Array[SpellData] = attack_options()
	if tier == TIER_APPRENTICE:
		return _weighted_pick(options, rng, favourite)
	var best: SpellData = null
	var best_score: float = -INF
	for s: SpellData in options:
		var score: float = score_spell(tier, s, me, foe, enemy_aegis_casts) + rng.randf_range(0.0, 0.15)
		if score > best_score:
			best_score = score
			best = s
	return best


static func _weighted_pick(options: Array[SpellData], rng: RandomNumberGenerator, favourite: StringName) -> SpellData:
	var total: float = 0.0
	for s: SpellData in options:
		total += FAVOURITE_WEIGHT if s.rune == favourite else 1.0
	var roll: float = rng.randf() * total
	for s: SpellData in options:
		roll -= FAVOURITE_WEIGHT if s.rune == favourite else 1.0
		if roll <= 0.0:
			return s
	return options.back()


static func score_spell(tier: int, s: SpellData, me: WizardState, foe: WizardState, enemy_aegis_casts: int) -> float:
	var echo: float = me.echo.multiplier_for(s.id)
	var cost: float = s.instability_cost * me.echo.cost_multiplier_for(s.id)
	var dmg: float = s.damage * echo
	if s.rune == RuneTemplates.LIGHTNING and foe.has_status(WizardState.SOAKED):
		dmg *= CombatRules.CONDUCT_MULT
	if s.rune == RuneTemplates.EARTH and foe.has_status(WizardState.BURNED):
		dmg += CombatRules.SHATTER_BONUS
	# Water hits lightly but slows and cancels the rival's casting: that is worth about 4 HP.
	if s.applies_soaked and s.interrupts:
		dmg += WATER_UTILITY_VALUE * echo
	if foe.has_barrier() and not s.breaks_shields:
		dmg *= 0.3
	var score: float = dmg / (cost * 0.5 + 6.0)
	# Do not cast into the Red Zone if it can be helped.
	if me.stability.value + cost >= StabilitySystem.UNSTABLE_AT + 10.0:
		score -= 1.0
	var repeats: int = me.echo.repeats_of(s.id)
	if CombatRules.echo_overload(s, repeats):
		score -= 5.0  # it would backfire
	var recent: Array[StringName] = me.echo.history
	if tier == TIER_ADEPT:
		if repeats >= 1:
			score -= ADEPT_REPEAT_PENALTY * float(repeats)
		if not recent.slice(maxi(recent.size() - 2, 0)).has(s.id):
			score += ADEPT_ROTATION_BONUS
	elif tier == TIER_ARCHMAGE:
		if repeats >= 1:
			score -= ARCHMAGE_REPEAT_PENALTY * float(repeats)
		if not recent.has(s.id):
			score += ARCHMAGE_FRESH_BONUS
		# Reactions: finish what the last spell set up.
		if s.rune == RuneTemplates.LIGHTNING and foe.has_status(WizardState.SOAKED):
			score += COMBO_BONUS
		if s.rune == RuneTemplates.EARTH and foe.has_status(WizardState.BURNED):
			score += COMBO_BONUS
		# Set reactions up.
		if s.applies_soaked and not foe.has_status(WizardState.SOAKED):
			score += 0.25
		if s.applies_burn and not foe.has_status(WizardState.BURNED):
			score += 0.15
		# Punish the player's favorite defence: shield breakers vs Aegis users.
		if s.breaks_shields and enemy_aegis_casts >= 3:
			score += 0.3
	return score
