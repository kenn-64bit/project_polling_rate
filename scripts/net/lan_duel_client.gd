class_name LanDuelClient
extends Node
## LAN 1v1, client phone: no DuelController here. The host runs the duel; this
## node mirrors it. It sends this player's recognized runes (CAST_REQ) and
## emotes, and applies every host event with the sides flipped
## (LanProtocol.flip_side), so this player is side 0 at the bottom like on the
## host. Effects go through DuelFx, the same presentation the host plays.
## The 10 Hz SNAPSHOT is authoritative for HP, stability, statuses, barriers,
## the clock and projectile progress. Rune recognition stays on this phone.

signal match_finished(result: MatchTimer.Result)

## Display-only clock: never ticks itself (the host owns time).
var timer: MatchTimer
var arena: Arena
var session: Node
var wizards: Array[WizardState] = []
## Per local side, filled at MATCH_END (for the result card).
var stats: Array[Dictionary] = [{}, {}]

var _started: bool = false
var _over: bool = false
var _projs: Dictionary = {}  # host projectile id -> Projectile
var _last_seq: int = -1
var _barrier_shown: Array[String] = ["", ""]


func setup(p_arena: Arena, p_session: Node) -> void:
	arena = p_arena
	session = p_session
	GameState.reset_match()
	wizards = GameState.wizards
	timer = MatchTimer.new()
	timer.name = "DisplayTimer"
	add_child(timer)
	timer.setup(wizards, false)
	timer.set_process(false)
	for side: int in 2:
		EventBus.stability_changed.emit(side, 0.0, StabilitySystem.Zone.FOCUSED)
		EventBus.wizard_hp_changed.emit(side, wizards[side].hp)
	EventBus.rune_drawn.connect(_on_rune_drawn)
	EventBus.rune_failed.connect(_on_rune_failed)
	EventBus.emote_sent.connect(_on_emote_sent)
	session.packet_received.connect(_on_packet)
	session.peer_disconnected.connect(_on_peer_disconnected)


## The duel is live here. Normally COUNTDOWN 0 says so; if that packet was
## lost (it can arrive while this phone is still loading the duel scene), the
## first snapshot past PRE_MATCH does, and replays the "DUEL!" beat so the
## intro HUD is dismissed.
func _mark_started(phase: int, late: bool) -> void:
	if _started:
		return
	_started = true
	timer.phase = phase as MatchTimer.Phase
	if late:
		EventBus.duel_countdown.emit(0)


func _process(delta: float) -> void:
	# The display timer does not tick itself; keep the duel time for the result.
	if _started and not _over:
		timer.elapsed += delta


func is_started() -> bool:
	return _started


func is_over() -> bool:
	return _over


# --- This player -> host -------------------------------------------------------


func _on_rune_drawn(rune: StringName, _confidence: float, _time_ms: float, _stroke_count: int) -> void:
	var spell: SpellData = SpellRegistry.for_rune(rune)
	if spell == null or _over:
		return
	EventBus.spell_requested.emit(GameState.PLAYER, spell)
	session.call("send_reliable", [LanProtocol.Msg.CAST_REQ, String(rune)])


func _on_rune_failed(_best_guess: StringName, _confidence: float, _time_ms: float) -> void:
	if _started and not _over:
		arena.wizard(GameState.PLAYER).cast_pose(RuneTemplates.UNKNOWN)


func _on_emote_sent(side: int, emote: StringName) -> void:
	if side == GameState.PLAYER:
		session.call("send_reliable", [LanProtocol.Msg.EMOTE, String(emote)])


# --- Host -> this phone --------------------------------------------------------


func _on_packet(_peer_id: int, msg: Array) -> void:
	match int(msg[0]):
		LanProtocol.Msg.COUNTDOWN:
			var n: int = msg[1]
			EventBus.duel_countdown.emit(n)
			if n == 0:
				_mark_started(MatchTimer.Phase.REGULATION, false)
		LanProtocol.Msg.CAST_REJECTED:
			EventBus.cast_rejected.emit(_local(msg[1]), StringName(str(msg[2])))
		LanProtocol.Msg.CHANNEL_START:
			var spell: SpellData = _spell(msg[2])
			if spell:
				var side: int = _local(msg[1])
				DuelFx.channel_started(arena, side, spell, float(msg[3]), float(msg[4]), bool(msg[5]), side == GameState.PLAYER)
				EventBus.spell_channel_started.emit(side, spell, float(msg[3]))
		LanProtocol.Msg.CHANNEL_INT:
			var side: int = _local(msg[1])
			arena.wizard(side).cancel_channel()
			arena.clear_cloud(side)
			EventBus.channel_interrupted.emit(side)
		LanProtocol.Msg.SPELL_CAST:
			var spell: SpellData = _spell(msg[2])
			if spell:
				var side: int = _local(msg[1])
				DuelFx.released(arena, side, spell)
				if spell.kind == SpellData.Kind.BARRIER:
					# At once, not at the next snapshot (a parry is about timing).
					arena.wizard(side).show_barrier(spell)
					_barrier_shown[side] = String(spell.rune)
					wizards[side].barrier = spell  # display_statuses() -> SHIELDED tag
					wizards[side].barrier_left = spell.barrier_time
				EventBus.spell_cast.emit(side, spell, float(msg[3]))
		LanProtocol.Msg.PROJ_SPAWN:
			_spawn(int(msg[1]), _local(msg[2]), _spell(msg[3]), float(msg[4]), float(msg[5]))
		LanProtocol.Msg.PROJ_POWER:
			var p: Projectile = _projs.get(int(msg[1]))
			if p and is_instance_valid(p):
				p.set_power(float(msg[2]))
		LanProtocol.Msg.PROJ_POP:
			_pop(int(msg[1]))
		LanProtocol.Msg.PROJ_CLASH:
			# Each phone places its wizards for its own screen, so the host's
			# world point does not map here: burst in the middle of this lane.
			DuelFx.clash(arena, lane_middle(arena), msg[3])
			var winner: int = int(msg[1])
			EventBus.projectiles_clashed.emit(winner if winner < 0 else _local(winner))
		LanProtocol.Msg.HIT_EVENT:
			_hit(msg)
		LanProtocol.Msg.BACKFIRE:
			var side: int = _local(msg[1])
			DuelFx.backfired(arena, side, side == GameState.PLAYER)
			_set_hp(side, wizards[side].hp - CombatRules.BACKFIRE_SELF_DAMAGE)
			EventBus.backfired.emit(side)
			EventBus.wizard_damaged.emit(side, CombatRules.BACKFIRE_SELF_DAMAGE, &"backfire")
		LanProtocol.Msg.BURN_TICK:
			var side: int = _local(msg[1])
			DuelFx.burn_tick(arena, side)
			EventBus.wizard_damaged.emit(side, float(msg[2]), &"burn")
		LanProtocol.Msg.PHASE_CHANGE:
			var phase: int = msg[1]
			timer.phase = phase as MatchTimer.Phase
			_set_clock(float(msg[2]))
			if phase == MatchTimer.Phase.TIEBREAKER:
				_clear_field()
			EventBus.match_phase_changed.emit(phase)
		LanProtocol.Msg.FINAL_TICK:
			EventBus.match_final_tick.emit(int(msg[1]))
		LanProtocol.Msg.EMOTE:
			var emote := StringName(str(msg[1]))
			if HudTheme.EMOTES.has(emote):
				EventBus.emote_sent.emit(GameState.RIVAL, emote)
		LanProtocol.Msg.SNAPSHOT:
			_apply_snapshot(msg)
		LanProtocol.Msg.MATCH_END:
			var result := MatchTimer.Result.new()
			result.winner = LanProtocol.flip_winner(int(msg[1]))
			result.reason = StringName(str(msg[2]))
			result.duration = float(msg[3])
			var flipped: Array = LanProtocol.flip_stats(msg[4])
			for side: int in 2:
				stats[side] = flipped[side] if side < flipped.size() and flipped[side] is Dictionary else {}
			finish(result)


## Ends the mirrored match (MATCH_END, or the host vanished).
func finish(result: MatchTimer.Result) -> void:
	if _over:
		return
	_over = true
	_clear_field()
	timer.phase = MatchTimer.Phase.ENDED
	timer.result = result
	EventBus.match_ended.emit(result)
	match_finished.emit(result)
	DuelFx.match_over(arena, result.winner)


func _on_peer_disconnected(_peer_id: int) -> void:
	if _over:
		return
	var result := MatchTimer.Result.new()
	result.winner = GameState.PLAYER if _started else -1
	result.reason = MatchTimer.REASON_DISCONNECT
	result.duration = timer.elapsed
	finish(result)


func _hit(msg: Array) -> void:
	var target: int = _local(msg[1])
	var spell: SpellData = _spell(msg[4])
	if spell == null:
		return
	var damage: float = msg[2]
	var perfect: bool = msg[5]
	var blocked: bool = msg[6]
	var reactions: Array[StringName] = []
	for rx: Variant in msg[8]:
		reactions.append(StringName(str(rx)))
	var broken: bool = bool(msg[7])
	DuelFx.hit(arena, target, spell, damage, perfect, blocked, broken, reactions, target == GameState.PLAYER, bool(msg[9]))
	EventBus.spell_hit.emit(target, spell, damage, StringName(str(msg[3])), blocked, perfect, broken)
	if broken:
		_barrier_shown[target] = ""  # the next snapshot must not read this as a natural expiry
		arena.wizard(target).hide_barrier(true)
		wizards[target].barrier = null
		EventBus.barrier_broken.emit(target)
	if perfect:
		EventBus.parried.emit(target, true)
		return
	if blocked:
		EventBus.parried.emit(target, false)
	if damage > 0.0:
		_set_hp(target, wizards[target].hp - damage)
		EventBus.wizard_damaged.emit(target, damage, StringName(str(msg[3])))


func _spawn(id: int, side: int, spell: SpellData, power: float, speed: float) -> void:
	if spell == null:
		return
	var p: Projectile = arena.spawn_projectile(side, spell, power, speed, true)
	_projs[id] = p
	EventBus.projectile_launched.emit(side, spell, p.time_to_target())


func _pop(id: int) -> void:
	var p: Projectile = _projs.get(id)
	_projs.erase(id)
	if p and is_instance_valid(p):
		p.pop()


func _clear_field() -> void:
	for id: Variant in _projs.keys():
		_pop(int(id))
	for side: int in 2:
		arena.wizard(side).end_channel()


# --- Snapshot reconciliation --------------------------------------------------


func _apply_snapshot(msg: Array) -> void:
	var seq: int = msg[1]
	if seq <= _last_seq:
		return
	_last_seq = seq
	if not _over:
		_set_clock(float(msg[3]))
		var phase: int = msg[2]
		if phase != MatchTimer.Phase.PRE_MATCH and phase != MatchTimer.Phase.ENDED:
			if not _started:
				_mark_started(phase, true)
			elif phase != timer.phase:
				timer.phase = phase as MatchTimer.Phase
	for host_side: int in 2:
		var d: Dictionary = msg[4 + host_side]
		var side: int = _local(host_side)
		var w: WizardState = wizards[side]
		_set_hp(side, float(d.get("hp", w.hp)))
		var stab: float = float(d.get("stab", w.stability.value))
		var zone: int = int(d.get("zone", 0))
		if absf(stab - w.stability.value) > 0.5 or zone != int(w.stability.zone()):
			w.stability.sync_value(stab)
			EventBus.stability_changed.emit(side, stab, zone)
		var statuses: Dictionary = {}
		var raw: Variant = d.get("statuses", {})
		if raw is Dictionary:
			for key: Variant in raw:
				statuses[StringName(str(key))] = float((raw as Dictionary)[key])
		arena.wizard(side).set_statuses(statuses)
		w.statuses = statuses.duplicate()  # the HUD reads them (rival status tag)
		w.statuses.erase(WizardState.SHIELDED)
		var barrier: String = str(d.get("barrier", ""))
		if barrier != _barrier_shown[side]:
			if barrier == "" and not _over:
				EventBus.barrier_expired.emit(side)  # broken shields were cleared in _hit
			_barrier_shown[side] = barrier
			var spell: SpellData = _spell(barrier) if barrier != "" else null
			if spell:
				arena.wizard(side).show_barrier(spell)
			else:
				arena.wizard(side).hide_barrier()
			w.barrier = spell
			w.barrier_left = spell.barrier_time if spell else 0.0
	var projs: Array = msg[6]
	for entry: Variant in projs:
		if entry is Array and (entry as Array).size() == 2:
			var p: Projectile = _projs.get(int(entry[0]))
			if p and is_instance_valid(p):
				p.sync_progress(float(entry[1]))


## Host time is authoritative; snap the display clock when it drifts.
func _set_clock(seconds: float) -> void:
	if absf(timer.seconds_left - seconds) > 0.05:
		timer.seconds_left = seconds
		timer.time_changed.emit(seconds)


func _set_hp(side: int, hp: float) -> void:
	var w: WizardState = wizards[side]
	var v: float = clampf(hp, 0.0, WizardState.MAX_HP)
	if absf(v - w.hp) > 0.01:
		w.hp = v
		EventBus.wizard_hp_changed.emit(side, v)


static func _local(host_side: Variant) -> int:
	# LanProtocol.is_valid() already rejects other sides; clamp as a backstop.
	return LanProtocol.flip_side(clampi(int(host_side), 0, 1))


static func _spell(rune: Variant) -> SpellData:
	return SpellRegistry.for_rune(StringName(str(rune)))


## Midpoint between the two wizards' chests (where mid-air clashes happen).
static func lane_middle(p_arena: Arena) -> Vector3:
	return (p_arena.wizard(0).chest_position() + p_arena.wizard(1).chest_position()) * 0.5
