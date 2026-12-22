class_name DuelController
extends Node
## Runs one duel: the cast pipeline, impacts, statuses, stability cooldown, the
## match clock and the pre-match countdown. Both the player's pad (each
## recognized rune casts its spell) and WizardAI cast through request_cast(), so
## both sides play by exactly the same rules.
##
## Cast pipeline:
##   request_cast -> lock checks -> Backfire check (zone read BEFORE the cost)
##   -> Echo + Red Zone multipliers -> add instability -> channel (telegraph)
##   -> release: projectile / instant arc / barrier.
##
## What the player sees and feels for each event is DuelFx (shared with the LAN
## client mirror). The observer signals below let LanDuelHost forward the exact
## events to the other phone without duplicating any combat logic.

signal match_finished(result: MatchTimer.Result)
## LAN host observers (Solo ignores them).
signal channel_begun(side: int, spell: SpellData, channel_s: float, echo_mult: float, unstable: bool)
signal projectile_spawned(p: Projectile, side: int, spell: SpellData, power: float, speed: float)
signal projectile_power_changed(p: Projectile, new_power: float)
signal projectile_popped(p: Projectile)
signal projectile_clash(winner_side: int, mid: Vector3, color: Color)
signal hit_resolved(target: int, spell: SpellData, r: CombatRules.HitResult)
signal burn_ticked(side: int, amount: float)

const COUNTDOWN_SECONDS: float = 3.0
const BURN_TEXT_STEP: float = DuelFx.BURN_TEXT_STEP

var arena: Arena
var timer: MatchTimer
var wizards: Array[WizardState] = []
## Per side: casts, perfect_parries, blocks, backfires, damage, reactions.
var stats: Array[Dictionary] = []

var _time_flowing: bool = false
var _started: bool = false
var _countdown_left: float = 0.0
var _countdown_shown: int = -1
## Per side: {} or {"spell", "left", "power", "speed"}.
var _channels: Array[Dictionary] = [{}, {}]
var _queued: Array[SpellData] = [null, null]
var _projectiles: Array[Projectile] = []
var _burn_accum: Array[float] = [0.0, 0.0]
## Per side: spell ids cast so far (star rating: variety).
var _cast_spells: Array[Dictionary] = [{}, {}]
## Lightning bolts released but not landed yet: {side, spell, dmg, left}.
## Ticked here (not SceneTreeTimers) so _clear_field() can cancel them.
var _pending_strikes: Array[Dictionary] = []


func setup(p_arena: Arena, overtime_any: bool) -> void:
	arena = p_arena
	GameState.reset_match()
	wizards = GameState.wizards
	timer = MatchTimer.new()
	timer.name = "MatchTimer"
	add_child(timer)
	timer.setup(wizards, overtime_any)
	timer.phase_changed.connect(_on_phase_changed)
	timer.final_tick.connect(func(s: int) -> void: EventBus.match_final_tick.emit(s))
	timer.ended.connect(_on_match_ended)
	stats = []
	for side: int in 2:
		var w: WizardState = wizards[side]
		w.hp_changed.connect(_on_hp_changed.bind(side))
		w.statuses_changed.connect(_refresh_statuses.bind(side))
		w.barrier_changed.connect(_on_barrier_changed.bind(side))
		w.barrier_expired.connect(func() -> void: EventBus.barrier_expired.emit(side))
		w.stability.changed.connect(_on_stability_changed.bind(side))
		stats.append({"casts": 0, "perfect_parries": 0, "blocks": 0, "backfires": 0, "damage": 0.0, "reactions": 0, "variety": 0})
		EventBus.stability_changed.emit(side, 0.0, StabilitySystem.Zone.FOCUSED)
		EventBus.wizard_hp_changed.emit(side, w.hp)
	EventBus.rune_drawn.connect(_on_rune_drawn)
	EventBus.rune_failed.connect(_on_rune_failed)


## 3-2-1 countdown, then the clock starts.
func begin() -> void:
	_countdown_left = COUNTDOWN_SECONDS
	_countdown_shown = -1


func is_started() -> bool:
	return _started


func is_over() -> bool:
	return timer == null or timer.phase == MatchTimer.Phase.ENDED


## True when `side` could start a cast right now.
func can_cast(side: int) -> bool:
	if side < 0 or side >= wizards.size() or timer == null:
		return false
	var w: WizardState = wizards[side]
	return _started and not timer.casting_locked() and w.is_alive() and not w.is_cast_locked()


func is_channeling(side: int) -> bool:
	return side >= 0 and side < _channels.size() and not _channels[side].is_empty()


func channel_spell(side: int) -> SpellData:
	if side < 0 or side >= _channels.size():
		return null
	return _channels[side].get("spell", null)


func _arena_ok() -> bool:
	return arena != null and is_instance_valid(arena)


## Same entry point for the pad and the AI. Returns false if refused.
## A cast requested while already channeling is queued (one slot, newest wins).
func request_cast(side: int, spell: SpellData) -> bool:
	if not _valid_request(side, spell):
		return false
	var w: WizardState = wizards[side]
	var reason: StringName = &""
	if not _started or timer.casting_locked():
		reason = &"locked"
	elif not w.is_alive():
		reason = &"ko"
	elif w.has_status(WizardState.STAGGERED):
		reason = &"staggered"
	if reason != &"":
		EventBus.cast_rejected.emit(side, reason)
		return false
	if is_channeling(side):
		# Aegis is a reaction: it cancels your own wind-up instead of waiting
		# behind it, so a parry is always possible in time.
		if spell.kind == SpellData.Kind.BARRIER and (_channels[side]["spell"] as SpellData).kind != SpellData.Kind.BARRIER:
			_interrupt(side)
			_begin_channel(side, spell)
			return true
		_queued[side] = spell
		return true
	_begin_channel(side, spell)
	return true


## A cast request must name a real side, a registered spell and a live duel.
func _valid_request(side: int, spell: SpellData) -> bool:
	var sane: bool = spell != null and side >= 0 and side < wizards.size() and _arena_ok()
	# Not registered = a stale or forged request.
	return sane and SpellRegistry.get_spell(spell.id) != null and timer != null and not is_over()


## Seconds a projectile of `spell` from `side` would take to reach the target.
func estimate_travel(side: int, spell: SpellData) -> float:
	if spell.kind != SpellData.Kind.PROJECTILE:
		return 0.0
	return arena.lane_travel_time(side, spell.speed)


func live_projectiles() -> Array[Projectile]:
	return _projectiles.duplicate()


# --- Main loop ------------------------------------------------------------------------


func _process(delta: float) -> void:
	if _countdown_left > 0.0:
		_tick_countdown(delta)
		return
	if not _time_flowing:
		return
	var running: bool = timer.is_running()
	for side: int in 2:
		var w: WizardState = wizards[side]
		w.tick(delta)
		w.stability.tick(delta, timer.cooldown_mult())
		if running and w.has_status(WizardState.BURNED):
			_tick_burn(side, delta)
	if running:
		# A wizard burned out this frame is down before any channel releases.
		_check_ko()
		if is_over():
			return
		_tick_strikes(delta)
		if is_over():
			return
		# Defensive releases first, so a barrier finishing this frame counts.
		for pass_attacks: bool in [false, true]:
			for side: int in 2:
				var ch: Dictionary = _channels[side]
				if ch.is_empty():
					continue
				var spell: SpellData = ch["spell"]
				if spell.is_attack() != pass_attacks:
					continue
				ch["left"] = float(ch["left"]) - delta
				if float(ch["left"]) <= 0.0:
					if not wizards[side].is_alive():
						continue
					_release(side)
	_check_ko()


func _tick_countdown(delta: float) -> void:
	_countdown_left -= delta
	var shown: int = ceili(_countdown_left)
	if shown != _countdown_shown and shown > 0:
		_countdown_shown = shown
		EventBus.duel_countdown.emit(shown)
	if _countdown_left <= 0.0:
		_countdown_left = 0.0
		EventBus.duel_countdown.emit(0)
		_start_match()


func _start_match() -> void:
	_started = true
	_time_flowing = true
	timer.start()


func _tick_burn(side: int, delta: float) -> void:
	var dmg: float = CombatRules.BURN_DPS * delta
	wizards[side].take_damage(dmg)
	stats[1 - side]["damage"] = float(stats[1 - side]["damage"]) + dmg
	_burn_accum[side] += dmg
	if _burn_accum[side] >= BURN_TEXT_STEP:
		_burn_accum[side] -= BURN_TEXT_STEP
		DuelFx.burn_tick(arena, side)
		burn_ticked.emit(side, BURN_TEXT_STEP)
		EventBus.wizard_damaged.emit(side, BURN_TEXT_STEP, &"burn")


# --- Cast pipeline ----------------------------------------------------------------------


func _begin_channel(side: int, spell: SpellData) -> void:
	var w: WizardState = wizards[side]
	var zone: StabilitySystem.Zone = w.stability.zone()
	if zone == StabilitySystem.Zone.BACKFIRE or CombatRules.echo_overload(spell, w.echo.repeats_of(spell.id)):
		_backfire(side)
		return
	var echo_mult: float = w.echo.multiplier_for(spell.id)
	var utility: bool = CombatRules.keeps_utility(w.echo.repeats_of(spell.id))
	var cost: float = spell.instability_cost * w.echo.cost_multiplier_for(spell.id)
	w.echo.register(spell.id)
	var power: float = CombatRules.cast_power(echo_mult, zone)
	var speed_mult: float = CombatRules.cast_speed(zone)
	w.stability.add(cost)
	var channel_s: float = CombatRules.channel_time(spell, w.has_status(WizardState.SOAKED))
	_channels[side] = {"spell": spell, "left": channel_s, "power": power, "speed": speed_mult, "utility": utility}
	_cast_spells[side][spell.id] = true
	stats[side]["casts"] = int(stats[side]["casts"]) + 1
	stats[side]["variety"] = _cast_spells[side].size()
	var unstable: bool = zone == StabilitySystem.Zone.UNSTABLE
	DuelFx.channel_started(arena, side, spell, channel_s, echo_mult, unstable, _is_human(side))
	channel_begun.emit(side, spell, channel_s, echo_mult, unstable)
	EventBus.spell_channel_started.emit(side, spell, channel_s)


func _release(side: int) -> void:
	var ch: Dictionary = _channels[side]
	_channels[side] = {}
	var spell: SpellData = ch.get("spell", null)
	if spell == null or not _arena_ok():
		return  # a stale or empty channel: nothing to release
	var power: float = float(ch.get("power", 1.0))
	var utility: bool = bool(ch.get("utility", true))
	var w: WizardState = wizards[side]
	DuelFx.released(arena, side, spell)
	# Reported before the hit / projectile it causes, so the other phone plays
	# the cast first (LAN).
	EventBus.spell_cast.emit(side, spell, power)
	match spell.kind:
		SpellData.Kind.PROJECTILE:
			var p_power: float = spell.damage * power
			var p_speed: float = spell.speed * float(ch["speed"])
			var p: Projectile = arena.spawn_projectile(side, spell, p_power, p_speed)
			if p == null:
				return
			p.utility = utility
			p.reached_target.connect(_on_projectile_reached)
			p.clashed.connect(_on_projectiles_clashed)
			_projectiles.append(p)
			projectile_spawned.emit(p, side, spell, p_power, p_speed)
			EventBus.projectile_launched.emit(side, spell, p.time_to_target())
		SpellData.Kind.INSTANT:
			var dmg: float = spell.damage * power
			_pending_strikes.append({"side": side, "spell": spell, "dmg": dmg, "left": CombatRules.LIGHTNING_STRIKE_DELAY, "utility": utility})
		SpellData.Kind.BARRIER:
			w.raise_barrier(spell, spell.barrier_time)
	var queued: SpellData = _queued[side]
	if queued:
		_queued[side] = null
		request_cast(side, queued)


func _backfire(side: int) -> void:
	var w: WizardState = wizards[side]
	w.echo.reset()  # the overload clears the streak: the next spell starts fresh
	w.stability.backfire_reset()
	_interrupt(side)
	w.add_status(WizardState.STAGGERED, CombatRules.BACKFIRE_STAGGER)
	w.take_damage(CombatRules.BACKFIRE_SELF_DAMAGE)
	DuelFx.backfired(arena, side, _is_human(side))
	stats[side]["backfires"] = int(stats[side]["backfires"]) + 1
	EventBus.backfired.emit(side)
	EventBus.wizard_damaged.emit(side, CombatRules.BACKFIRE_SELF_DAMAGE, &"backfire")
	_check_ko()


func _interrupt(side: int) -> void:
	if side < 0 or side >= _queued.size():
		return
	_queued[side] = null
	if not is_channeling(side):
		return
	_channels[side] = {}
	if _arena_ok():
		var view: Wizard = arena.wizard(side)
		if view:
			view.cancel_channel()
		arena.clear_cloud(side)
	EventBus.channel_interrupted.emit(side)


# --- Impacts ----------------------------------------------------------------------------


func _on_projectile_reached(p: Projectile) -> void:
	if p == null or not is_instance_valid(p) or not p.alive:
		return
	if p.spell != null:
		_apply_hit(p.owner_side, p.spell, p.power, p.utility)
	_pop(p)


## Resolves a hit from attacker on the other wizard.
func _tick_strikes(delta: float) -> void:
	var i: int = 0
	while i < _pending_strikes.size():
		var st: Dictionary = _pending_strikes[i]
		st["left"] = float(st["left"]) - delta
		if float(st["left"]) > 0.0:
			i += 1
			continue
		_pending_strikes.remove_at(i)
		_apply_hit(int(st["side"]), st["spell"], float(st["dmg"]), bool(st.get("utility", true)))
		if is_over() or _pending_strikes.is_empty():
			return
		# _apply_hit may have cleared the field (KO): restart the scan safely.
		i = mini(i, _pending_strikes.size())


func _apply_hit(attacker: int, spell: SpellData, damage: float, utility: bool = true) -> void:
	if spell == null or attacker < 0 or attacker > 1 or not _arena_ok():
		return
	var target: int = 1 - attacker
	var tw: WizardState = wizards[target]
	# Casting is locked in the Tiebreaker: nothing in flight may land then.
	if not tw.is_alive() or is_over() or not timer.is_running():
		return
	var r: CombatRules.HitResult = CombatRules.resolve_hit(damage, spell, tw, timer.is_overtime(), utility)
	hit_resolved.emit(target, spell, r)
	DuelFx.hit(arena, target, spell, r.damage, r.perfect_parry, r.blocked, r.shield_broken, r.reactions, _is_human(target))
	EventBus.spell_hit.emit(target, spell, r.damage, r.reactions[0] if not r.reactions.is_empty() else &"", r.blocked, r.perfect_parry, r.shield_broken)
	if r.perfect_parry:
		tw.stability.drain(StabilitySystem.PERFECT_PARRY_DRAIN)
		stats[target]["perfect_parries"] = int(stats[target]["perfect_parries"]) + 1
		EventBus.parried.emit(target, true)
		return
	if r.shield_broken:
		tw.drop_barrier()
		EventBus.barrier_broken.emit(target)
	if r.blocked:
		stats[target]["blocks"] = int(stats[target]["blocks"]) + 1
		EventBus.parried.emit(target, false)

	var reaction: StringName = r.reactions[0] if not r.reactions.is_empty() else &""
	if r.damage > 0.0:
		tw.take_damage(r.damage)
		stats[attacker]["damage"] = float(stats[attacker]["damage"]) + r.damage
		EventBus.wizard_damaged.emit(target, r.damage, reaction)
	for rx: StringName in r.reactions:
		stats[attacker]["reactions"] = int(stats[attacker]["reactions"]) + 1
		if rx == CombatRules.REACTION_CONDUCT:
			tw.remove_status(WizardState.SOAKED)
		elif rx == CombatRules.REACTION_SHATTER:
			tw.remove_status(WizardState.BURNED)
			_interrupt(target)

	if r.landed() and utility:
		if spell.applies_burn:
			tw.add_status(WizardState.BURNED, CombatRules.BURN_TIME)
		if spell.applies_soaked:
			tw.add_status(WizardState.SOAKED, CombatRules.SOAKED_TIME)
		if spell.stagger_time > 0.0:
			tw.add_status(WizardState.STAGGERED, spell.stagger_time)
		if spell.interrupts or spell.stagger_time > 0.0:
			_interrupt(target)
	_check_ko()


func _on_projectiles_clashed(a: Projectile, b: Projectile) -> void:
	if a == null or b == null or not is_instance_valid(a) or not is_instance_valid(b):
		return
	if not a.alive or not b.alive or a.spell == null or b.spell == null:
		return
	var left: Vector2 = CombatRules.clash(a.power, a.spell, b.power, b.spell)
	var mid: Vector3 = (a.global_position + b.global_position) * 0.5
	var color: Color = a.spell.color.lerp(b.spell.color, 0.5)
	DuelFx.clash(arena, mid, color)
	var winner: int = -1
	for pair: Array in [[a, left.x], [b, left.y]]:
		var p: Projectile = pair[0]
		var remaining: float = pair[1]
		if remaining <= 0.0:
			_pop(p)
		else:
			p.set_power(remaining)
			projectile_power_changed.emit(p, remaining)
			winner = p.owner_side
	projectile_clash.emit(winner, mid, color)
	EventBus.projectiles_clashed.emit(winner)


func _pop(p: Projectile) -> void:
	_projectiles.erase(p)
	if p == null or not is_instance_valid(p):
		return
	p.pop()
	projectile_popped.emit(p)


func _check_ko() -> void:
	if not _started or is_over() or timer.phase == MatchTimer.Phase.TIEBREAKER:
		return
	if not wizards[0].is_alive() or not wizards[1].is_alive():
		timer.finish_ko()


## Cancels channels and removes projectiles (tiebreaker, match end).
func _clear_field() -> void:
	_pending_strikes.clear()
	for side: int in 2:
		_queued[side] = null
		if is_channeling(side):
			_channels[side] = {}
			if _arena_ok() and arena.wizard(side):
				arena.wizard(side).end_channel()
	for p: Projectile in _projectiles.duplicate():
		if is_instance_valid(p):
			_pop(p)
	_projectiles.clear()
	if _arena_ok():
		arena.clear_fx()  # thunder clouds, bolts in flight, impact bursts, float text


func _exit_tree() -> void:
	# The duel scene is leaving (rematch, home, transition): drop everything in flight.
	_pending_strikes.clear()
	for side: int in 2:
		_channels[side] = {}
		_queued[side] = null
	_projectiles.clear()
	if EventBus.rune_drawn.is_connected(_on_rune_drawn):
		EventBus.rune_drawn.disconnect(_on_rune_drawn)
	if EventBus.rune_failed.is_connected(_on_rune_failed):
		EventBus.rune_failed.disconnect(_on_rune_failed)


# --- Pad input --------------------------------------------------------------------------


## EventBus is an autoload: these connections are made on this Node, so they end
## with the duel. Each recognized rune casts its spell at once.
func _on_rune_drawn(rune: StringName, _confidence: float, _time_ms: float, _stroke_count: int) -> void:
	if not _is_human(GameState.PLAYER):
		return
	var spell: SpellData = SpellRegistry.for_rune(rune)
	if spell == null:
		return
	EventBus.spell_requested.emit(GameState.PLAYER, spell)
	request_cast(GameState.PLAYER, spell)


func _on_rune_failed(_best_guess: StringName, _confidence: float, _time_ms: float) -> void:
	if _started and not is_over() and _is_human(GameState.PLAYER) and _arena_ok():
		arena.wizard(GameState.PLAYER).cast_pose(RuneTemplates.UNKNOWN)


# --- State relays ------------------------------------------------------------------------


func _is_human(side: int) -> bool:
	return side == GameState.PLAYER and GameState.debug_player_ai_tier < 0


func _on_hp_changed(hp: float, _change: float, side: int) -> void:
	EventBus.wizard_hp_changed.emit(side, hp)


func _refresh_statuses(side: int) -> void:
	if _arena_ok():
		arena.wizard(side).set_statuses(wizards[side].display_statuses())


func _on_barrier_changed(spell: SpellData, side: int) -> void:
	if not _arena_ok():
		return
	if spell:
		arena.wizard(side).show_barrier(spell)
	else:
		arena.wizard(side).hide_barrier()
	_refresh_statuses(side)


func _on_stability_changed(value: float, zone: StabilitySystem.Zone, side: int) -> void:
	EventBus.stability_changed.emit(side, value, zone)


func _on_phase_changed(phase: MatchTimer.Phase) -> void:
	if phase == MatchTimer.Phase.TIEBREAKER:
		_clear_field()
	EventBus.match_phase_changed.emit(phase)


## Match over: stop the game first and report it, then play the KO / victory
## animations. Reporting first means a problem in an animation can never keep
## the result screen from showing.
func _on_match_ended(result: MatchTimer.Result) -> void:
	_time_flowing = false
	_clear_field()
	EventBus.match_ended.emit(result)
	match_finished.emit(result)
	DuelFx.match_over(arena, result.winner)
