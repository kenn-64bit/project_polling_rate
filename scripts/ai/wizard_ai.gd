class_name WizardAI
extends Node
## Offline AI opponent (CLAUDE.md section 8B). It plays by exactly the same rules
## as the player: it casts through DuelController.request_cast(), has the same
## Stability bar, Echo Decay, channel times and Overdrive.
##
## Fairness:
## * Every cast costs a simulated "draw time" (DRAW_TIME per tier, 0.4-0.9 s per
##   rune).
## * It only reacts to what is visible in the arena: channel telegraphs and
##   projectiles in flight. It never sees the pad.
##
## Tiers:
## * Apprentice: random runes, slow, careless with stability, rarely defends.
## * Adept: picks the best spell, avoids Echo Decay, keeps stability under the
##   Red Zone, blocks heavy attacks half the time.
## * Archmage: models the player's habits, sets up reactions (Soaked -> Lightning,
##   Burned -> Earth), times Aegis for Perfect Parries on telegraphed attacks,
##   counters projectiles with the right element, and presses in Overdrive.
##
## Emotes: now and then it reacts with a face (EventBus.emote_sent): laugh when
## its foe backfires, wow when the foe perfect-parries it, angry after a big
## hit, cool when it wins, cry when it loses. At most one per EMOTE_COOLDOWN.

const PARRY_LEAD: float = 0.12
## Seconds before retrying an attack that would overlap a planned defense.
const DEFENSE_RETRY: float = 0.15

## Per tier: [min, max] seconds to draw one rune.
const DRAW_TIME: Array[Vector2] = [Vector2(0.72, 0.9), Vector2(0.55, 0.78), Vector2(0.4, 0.6)]
## Per tier: [min, max] seconds of "thinking" between casts.
const THINK_TIME: Array[Vector2] = [Vector2(1.3, 2.3), Vector2(0.8, 1.5), Vector2(0.5, 1.0)]
## Per tier: chance to defend against a heavy attack it sees coming.
const DEFEND_CHANCE: Array[float] = [0.15, 0.5, 0.85]
## Per tier: instability it will not cast above (except Aegis to survive).
const STABILITY_LIMIT: Array[float] = [92.0, 66.0, 70.0]
## Emote reactions: seconds between two, chance per reaction, and how big a
## hit must be to make it angry.
const EMOTE_COOLDOWN: float = 8.0
const EMOTE_CHANCE: float = 0.45
const EMOTE_BIG_HIT: float = 12.0

var controller: DuelController
var side: int = GameState.RIVAL
var tier: int = GameState.AiTier.ADEPT
var _rng := RandomNumberGenerator.new()
var _think_left: float = 1.0
## The spell being "drawn" and the time left to finish drawing it.
var _drawing: SpellData = null
var _draw_left: float = 0.0
## Planned defensive cast: start drawing at _defend_start_at (match seconds).
var _planned_defense: SpellData = null
var _defend_start_at: float = -1.0
var _clock: float = 0.0
## How often the opponent cast each rune (Archmage habit model).
var _enemy_counts: Dictionary = {}
var _last_emote_at: float = -INF


func setup(p_controller: DuelController, p_side: int, p_tier: int, seed_value: int = 0) -> void:
	controller = p_controller
	side = p_side
	tier = clampi(p_tier, 0, 2)
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_think_left = _rng.randf_range(0.6, 1.2)
	EventBus.spell_channel_started.connect(_on_channel_started)
	EventBus.projectile_launched.connect(_on_projectile_launched)
	EventBus.channel_interrupted.connect(_on_channel_interrupted)
	EventBus.backfired.connect(_on_backfired)
	EventBus.parried.connect(_on_parried)
	EventBus.wizard_damaged.connect(_on_damaged)
	EventBus.match_ended.connect(_on_match_ended)


func _process(delta: float) -> void:
	if controller == null or not controller.is_started() or controller.is_over():
		return
	_clock += delta
	# A planned defense that is due goes first, even over an attack still being
	# drawn (that attack is dropped), so the barrier is never late.
	if _planned_defense and _clock >= _defend_start_at and (_drawing == null or _drawing.is_attack()):
		_start_drawing(_planned_defense)
		_planned_defense = null
		return
	if _drawing:
		_draw_left -= delta
		if _draw_left <= 0.0:
			var spell: SpellData = _drawing
			_drawing = null
			if controller.can_cast(side):
				controller.request_cast(side, spell)
			_think_left = _think_time()
		return
	if not controller.can_cast(side) or controller.is_channeling(side):
		return
	_think_left -= delta
	if _think_left > 0.0:
		return
	var choice: SpellData = _choose_attack()
	if choice == null:
		_think_left = 0.35
		return
	var draw: float = _draw_seconds(choice)
	if _planned_defense:
		# Only attack if drawing and channeling it ends before the defense starts.
		var channel: float = CombatRules.channel_time(choice, controller.wizards[side].has_status(WizardState.SOAKED))
		if _clock + draw + channel > _defend_start_at:
			_think_left = DEFENSE_RETRY
			return
	_start_drawing(choice, draw)


## seconds < 0: sample a draw time for this tier.
func _start_drawing(spell: SpellData, seconds: float = -1.0) -> void:
	_drawing = spell
	_draw_left = seconds if seconds >= 0.0 else _draw_seconds(spell)


func _draw_seconds(_spell: SpellData) -> float:
	var r: Vector2 = DRAW_TIME[tier]
	return _rng.randf_range(r.x, r.y)


func _think_time() -> float:
	var r: Vector2 = THINK_TIME[tier]
	var t: float = _rng.randf_range(r.x, r.y)
	var phase: MatchTimer.Phase = controller.timer.phase
	if phase == MatchTimer.Phase.OVERDRIVE or phase == MatchTimer.Phase.OVERTIME:
		t *= 0.6 if tier == GameState.AiTier.ARCHMAGE else 0.85
	return t


# --- Offense ---------------------------------------------------------------------------

func _choose_attack() -> SpellData:
	var me: WizardState = controller.wizards[side]
	var foe: WizardState = controller.wizards[1 - side]
	var limit: float = STABILITY_LIMIT[tier]
	var aggressive: bool = controller.timer.cooldown_mult() > 1.0 and tier == GameState.AiTier.ARCHMAGE
	if aggressive:
		limit += 12.0
	if me.stability.value >= limit:
		return null # wait for the meter to cool

	var options: Array[SpellData] = []
	for rune: StringName in [RuneTemplates.FIRE, RuneTemplates.WATER, RuneTemplates.LIGHTNING, RuneTemplates.EARTH]:
		options.append(SpellRegistry.for_rune(rune))

	if tier == GameState.AiTier.APPRENTICE:
		return options[_rng.randi_range(0, options.size() - 1)]

	var best: SpellData = null
	var best_score: float = -INF
	for s: SpellData in options:
		var score: float = _score(s, me, foe)
		if score > best_score:
			best_score = score
			best = s
	return best


func _score(s: SpellData, me: WizardState, foe: WizardState) -> float:
	var echo: float = me.echo.multiplier_for(s.id)
	var dmg: float = s.damage * echo
	if s.rune == RuneTemplates.LIGHTNING and foe.has_status(WizardState.SOAKED):
		dmg *= CombatRules.CONDUCT_MULT
	if s.rune == RuneTemplates.EARTH and foe.has_status(WizardState.BURNED):
		dmg += CombatRules.SHATTER_BONUS
	if foe.has_barrier() and not s.breaks_shields:
		dmg *= 0.3
	var score: float = dmg / (s.instability_cost * 0.5 + 6.0)
	# Do not cast into the Red Zone if it can be helped.
	if me.stability.value + s.instability_cost >= StabilitySystem.UNSTABLE_AT + 10.0:
		score -= 1.0
	if tier == GameState.AiTier.ARCHMAGE:
		# Set up reactions.
		if s.applies_soaked and not foe.has_status(WizardState.SOAKED):
			score += 0.25
		if s.applies_burn and not foe.has_status(WizardState.BURNED):
			score += 0.15
		# Punish the player's favorite defence: shield breakers vs Aegis users.
		if s.breaks_shields and int(_enemy_counts.get(RuneTemplates.AEGIS, 0)) >= 3:
			score += 0.3
	return score + _rng.randf_range(0.0, 0.15)


# --- Defence (reacts to visible telegraphs only) ----------------------------------------

func _on_channel_started(caster: int, spell: SpellData, channel_seconds: float) -> void:
	if caster == side or controller == null or controller.is_over():
		return
	_enemy_counts[spell.rune] = int(_enemy_counts.get(spell.rune, 0)) + 1
	if not spell.is_attack():
		return
	var heavy: bool = spell.damage >= 12.0
	if not heavy and tier != GameState.AiTier.ARCHMAGE:
		return
	if _drawing and _drawing.kind == SpellData.Kind.BARRIER:
		return
	var chance: float = DEFEND_CHANCE[tier] * (1.0 if heavy else 0.35)
	if _rng.randf() >= chance:
		return
	var impact_in: float = channel_seconds + controller.estimate_travel(caster, spell)
	_plan_defense(SpellRegistry.for_rune(RuneTemplates.AEGIS), impact_in)


## The opponent's channel was interrupted: the attack it telegraphed will never
## come, so drop the parry planned for it.
func _on_channel_interrupted(interrupted_side: int) -> void:
	if interrupted_side != 1 - side:
		return
	_planned_defense = null
	_defend_start_at = -1.0


func _on_projectile_launched(caster: int, spell: SpellData, eta: float) -> void:
	if caster == side or controller == null or tier != GameState.AiTier.ARCHMAGE:
		return
	if _drawing or _planned_defense or controller.is_channeling(side):
		return
	# Counter-element clash: meet the projectile mid-lane with what beats it.
	var counter: StringName = &""
	for attacker_rune: StringName in CombatRules.COUNTERS.keys():
		if spell.rune == CombatRules.COUNTERS[attacker_rune]:
			counter = attacker_rune
			break
	if counter == &"" or counter == RuneTemplates.LIGHTNING:
		return
	var reply: SpellData = SpellRegistry.for_rune(counter)
	var ready_in: float = _draw_seconds(reply) + CombatRules.channel_time(reply, controller.wizards[side].has_status(WizardState.SOAKED))
	if ready_in < eta * 0.6 and _rng.randf() < 0.4:
		_start_drawing(reply)


## Starts drawing so the barrier goes up PARRY_LEAD seconds before impact, inside
## the Perfect Parry window if there is time; otherwise as soon as possible.
func _plan_defense(spell: SpellData, impact_in: float) -> void:
	var me: WizardState = controller.wizards[side]
	var needed: float = _draw_seconds(spell) + CombatRules.channel_time(spell, me.has_status(WizardState.SOAKED))
	var wait: float = impact_in - PARRY_LEAD - needed
	if tier != GameState.AiTier.ARCHMAGE:
		wait = minf(wait, 0.0) # lower tiers just raise it right away
	if wait <= 0.0:
		if _drawing == null or not _drawing.is_attack() or tier == GameState.AiTier.ARCHMAGE:
			_drawing = spell
			_draw_left = maxf(needed - CombatRules.channel_time(spell, me.has_status(WizardState.SOAKED)), 0.05)
		return
	_planned_defense = spell
	_defend_start_at = _clock + wait


# --- Emotes ------------------------------------------------------------------------------

## Sends `emote` if the cooldown allowed it and the dice agree (always = skip
## the dice, for the match result).
func _emote(emote: StringName, always: bool = false) -> void:
	if _clock - _last_emote_at < EMOTE_COOLDOWN:
		return
	if not always and _rng.randf() > EMOTE_CHANCE:
		return
	_last_emote_at = _clock
	EventBus.emote_sent.emit(side, emote)


func _on_backfired(backfired_side: int) -> void:
	if backfired_side != side:
		_emote(&"laugh")


func _on_parried(defender: int, perfect: bool) -> void:
	if defender != side and perfect:
		_emote(&"wow")


func _on_damaged(target: int, amount: float, _reaction: StringName) -> void:
	if target == side and amount >= EMOTE_BIG_HIT:
		_emote(&"angry")


func _on_match_ended(result: MatchTimer.Result) -> void:
	if result.winner == side:
		_emote(&"cool", true)
	elif result.winner >= 0:
		_emote(&"cry", true)
