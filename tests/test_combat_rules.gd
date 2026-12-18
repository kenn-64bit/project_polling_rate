extends SceneTree
## Headless unit tests for the pure combat rules: Echo Decay, Arcane Stability,
## damage math (Red Zone, reactions, Overtime, the 28 HP cap), barriers and
## parries, mid-air clashes and the spell registry (5 spells, one per rune).
##
## Run: godot --headless --path . -s res://tests/test_combat_rules.gd
## Exit code: 0 = pass, 1 = fail.

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	_test_echo()
	_test_stability()
	_test_registry()
	_test_channel()
	_test_damage()
	_test_barriers()
	_test_clash()
	print("[test_combat_rules] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)


func _near(a: float, b: float, what: String) -> void:
	_check(absf(a - b) < 0.001, "%s (got %.3f, want %.3f)" % [what, a, b])


func _test_echo() -> void:
	var e := EchoDecay.new()
	var got: Array[float] = []
	for i: int in 5:
		got.append(e.multiplier_for(&"fire"))
		e.register(&"fire")
	_check(got == [1.0, 0.6, 0.3, 0.1, 0.1], "echo sequence %s" % [got])
	_near(e.multiplier_for(&"water"), 1.0, "different spell is full power")
	e.register(&"water")
	_near(e.multiplier_for(&"fire"), 1.0, "fire resets after water")
	_check(e.history.size() == EchoDecay.HISTORY_SIZE, "history holds 3")
	e.reset()
	_check(e.history.is_empty() and e.streak == 0, "echo reset")


func _test_stability() -> void:
	_check(StabilitySystem.zone_for(69.9) == StabilitySystem.Zone.FOCUSED, "69.9 focused")
	_check(StabilitySystem.zone_for(70.0) == StabilitySystem.Zone.UNSTABLE, "70 unstable")
	_check(StabilitySystem.zone_for(94.9) == StabilitySystem.Zone.UNSTABLE, "94.9 unstable")
	_check(StabilitySystem.zone_for(95.0) == StabilitySystem.Zone.BACKFIRE, "95 backfire")
	var s := StabilitySystem.new()
	s.add(60.0)
	s.tick(1.0)
	_near(s.value, 46.0, "decays 14%/s")
	s.tick(1.0, 2.0)
	_near(s.value, 18.0, "decays 28%/s in overdrive")
	s.add(200.0)
	_near(s.value, 100.0, "clamps at 100")
	s.drain(25.0)
	_near(s.value, 75.0, "perfect parry drain -25")
	s.backfire_reset()
	_near(s.value, 50.0, "backfire resets to 50")
	s.tick(100.0)
	_near(s.value, 0.0, "never below 0")


func _test_registry() -> void:
	_check(SpellRegistry.all().size() == 5, "5 spells")
	var runes: Array[StringName] = RuneTemplates.all_runes()
	_check(runes.size() == 5, "5 runes")
	var seen: Dictionary = {}
	for rune: StringName in runes:
		var spell: SpellData = SpellRegistry.for_rune(rune)
		_check(spell != null and spell.rune == rune, "rune %s casts its own spell" % rune)
		if spell:
			_check(SpellRegistry.get_spell(spell.id) == spell, "get_spell(%s)" % spell.id)
			_check(not seen.has(spell.id), "%s used by one rune only" % spell.id)
			seen[spell.id] = true
	_check(SpellRegistry.for_rune(&"unknown") == null, "unknown rune has no spell")
	_check(SpellRegistry.get_spell(&"magma_boulder") == null, "weave spells are gone")
	_check(SpellRegistry.for_rune(&"fire").id == &"fire" and SpellRegistry.for_rune(&"aegis").kind == SpellData.Kind.BARRIER, "fire / aegis ids and kinds")
	for s: SpellData in SpellRegistry.all():
		_check(s.instability_cost >= 27.0 and s.instability_cost <= 45.0, "%s cost in 27..45" % s.id)
		_check(s.damage <= CombatRules.DAMAGE_CAP, "%s base damage under cap" % s.id)


func _test_channel() -> void:
	_near(CombatRules.channel_time(SpellRegistry.for_rune(&"fire"), false), 0.5, "fire wind-up")
	_near(CombatRules.channel_time(SpellRegistry.for_rune(&"lightning"), false), 1.2, "lightning wind-up")
	_near(CombatRules.channel_time(SpellRegistry.for_rune(&"aegis"), false), 0.15, "aegis is quick")
	_near(CombatRules.channel_time(SpellRegistry.for_rune(&"earth"), true), 1.05, "soaked channel x1.5")
	_near(CombatRules.cast_power(0.6, StabilitySystem.Zone.UNSTABLE), 0.51, "echo x red zone")
	_near(CombatRules.cast_speed(StabilitySystem.Zone.UNSTABLE), 0.75, "red zone speed")


func _test_damage() -> void:
	var fire: SpellData = SpellRegistry.for_rune(&"fire")
	var lightning: SpellData = SpellRegistry.for_rune(&"lightning")
	var earth: SpellData = SpellRegistry.for_rune(&"earth")
	var target := WizardState.new(1)
	_near(CombatRules.resolve_hit(8.0, fire, target, false).damage, 8.0, "plain hit")
	_near(CombatRules.resolve_hit(8.0, fire, target, true).damage, 10.0, "overtime +25%")
	target.add_status(WizardState.SOAKED, 3.0)
	var conduct: CombatRules.HitResult = CombatRules.resolve_hit(5.0, lightning, target, false)
	_near(conduct.damage, 7.0, "conduct +40%")
	_check(conduct.reactions.has(CombatRules.REACTION_CONDUCT), "conduct reaction reported")
	target.statuses.clear()
	target.add_status(WizardState.BURNED, 3.0)
	_near(CombatRules.resolve_hit(12.0, earth, target, false).damage, 20.0, "shatter +8")
	_near(CombatRules.resolve_hit(12.0, earth, target, true).damage, 25.0, "shatter in overtime")
	target.statuses.clear()
	var huge := SpellData.new()
	huge.damage = 40.0
	_near(CombatRules.resolve_hit(40.0, huge, target, true).damage, CombatRules.DAMAGE_CAP, "28 HP cap")
	# Every spell at full power, with every reaction and Overtime, stays capped.
	for s: SpellData in SpellRegistry.all():
		var t := WizardState.new(1)
		t.add_status(WizardState.SOAKED, 3.0)
		t.add_status(WizardState.BURNED, 3.0)
		_check(CombatRules.resolve_hit(s.damage, s, t, true).damage <= CombatRules.DAMAGE_CAP, "%s capped" % s.id)


func _test_barriers() -> void:
	var fire: SpellData = SpellRegistry.for_rune(&"fire")
	var earth: SpellData = SpellRegistry.for_rune(&"earth")
	var lightning: SpellData = SpellRegistry.for_rune(&"lightning")
	var aegis: SpellData = SpellRegistry.for_rune(&"aegis")
	var t := WizardState.new(1)
	t.raise_barrier(aegis, aegis.barrier_time)
	t.tick(0.1)
	_check(CombatRules.resolve_hit(8.0, fire, t, false).perfect_parry, "barrier 0.1 s old = perfect parry")
	_check(CombatRules.resolve_hit(12.0, earth, t, false).perfect_parry, "perfect parry beats shield breakers")
	t.tick(0.4)
	var blocked: CombatRules.HitResult = CombatRules.resolve_hit(8.0, fire, t, false)
	_check(blocked.blocked and not blocked.perfect_parry, "barrier 0.5 s old = normal block")
	_near(blocked.damage, 2.4, "aegis blocks 70%")
	var broken: CombatRules.HitResult = CombatRules.resolve_hit(12.0, earth, t, false)
	_check(broken.shield_broken and not broken.blocked, "earth breaks shield")
	_near(broken.damage, 12.0, "shield breaker full damage")
	_check(CombatRules.resolve_hit(5.0, lightning, t, false).blocked, "aegis blocks instants")
	t.tick(1.0)
	_check(not t.has_barrier(), "barrier expires")
	# A normal block stops elemental reactions; a shield breaker keeps them.
	var b := WizardState.new(1)
	b.add_status(WizardState.BURNED, 3.0)
	b.add_status(WizardState.SOAKED, 3.0)
	b.raise_barrier(aegis, aegis.barrier_time)
	b.tick(0.5)
	var zap: CombatRules.HitResult = CombatRules.resolve_hit(5.0, lightning, b, false)
	_check(zap.blocked and zap.reactions.is_empty(), "blocked lightning: no conduct through aegis")
	_near(zap.damage, 1.5, "blocked lightning: plain 70% block, no conduct bonus")
	var quake: CombatRules.HitResult = CombatRules.resolve_hit(12.0, earth, b, false)
	_check(quake.shield_broken and quake.reactions.has(CombatRules.REACTION_SHATTER), "earth breaks aegis and shatters")
	_near(quake.damage, 20.0, "shield breaker keeps the shatter bonus")


func _test_clash() -> void:
	var fire: SpellData = SpellRegistry.for_rune(&"fire")
	var water: SpellData = SpellRegistry.for_rune(&"water")
	var earth: SpellData = SpellRegistry.for_rune(&"earth")
	_check(CombatRules.clash(8.0, fire, 8.0, fire) == Vector2.ZERO, "equal clash pops both")
	var w: Vector2 = CombatRules.clash(6.0, water, 8.0, fire)
	_check(w.x == 6.0 and w.y == 0.0, "water counters fire and pierces (%s)" % w)
	var e: Vector2 = CombatRules.clash(12.0, earth, 4.0, water)
	_check(e.y == 0.0 and absf(e.x - 10.0) < 0.001, "earth beats weak water, loses half its power (%s)" % e)
