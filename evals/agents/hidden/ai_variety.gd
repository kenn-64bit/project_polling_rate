extends SceneTree
## Hidden acceptance test: higher AI tiers repeat less and use more distinct spells.


func _initialize() -> void:
	var rep: Array[float] = []
	var distinct: Array[float] = []
	for tier: int in 3:
		var rng := RandomNumberGenerator.new()
		rng.seed = 99
		var me := WizardState.new(1)
		var foe := WizardState.new(0)
		var seq: Array[StringName] = []
		for i: int in 300:
			foe.statuses.clear()
			if rng.randf() < 0.3:
				foe.add_status(WizardState.SOAKED, 3.0)
			if rng.randf() < 0.3:
				foe.add_status(WizardState.BURNED, 3.0)
			me.stability.reset()
			var spell: SpellData = AiPolicy.choose(tier, me, foe, rng)
			me.echo.register(spell.id)
			seq.append(spell.id)
		var repeats: int = 0
		for i: int in range(1, seq.size()):
			repeats += 1 if seq[i] == seq[i - 1] else 0
		var windows: float = 0.0
		for i: int in range(0, seq.size() - 3):
			var seen: Dictionary = {}
			for k: int in 4:
				seen[seq[i + k]] = true
			windows += float(seen.size())
		rep.append(float(repeats) / float(seq.size() - 1))
		distinct.append(windows / float(seq.size() - 3))
	var ok: bool = rep[0] > rep[1] and rep[1] >= rep[2] and distinct[0] < distinct[1] and distinct[1] <= distinct[2] and rep[2] < 0.05
	print("[hidden ai_variety] repeat %s distinct %s -> %s" % [rep, distinct, "PASS" if ok else "FAIL"])
	if not ok:
		push_error("FAILED: tiers do not separate")
	quit(0 if ok else 1)
