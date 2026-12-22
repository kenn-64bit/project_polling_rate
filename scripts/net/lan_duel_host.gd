class_name LanDuelHost
extends Node
## LAN 1v1, host phone: the real DuelController runs the duel here (host side
## 0 = this player, side 1 = the client). This node forwards every event the
## other phone must show over the LanSession (reliable, in order), sends a
## 10 Hz state SNAPSHOT (unreliable) that heals drift, and applies what the
## client sends: cast requests, emotes, rematch and forfeit.
## It adds no combat logic: it only observes DuelController and EventBus.

signal rematch_requested
signal peer_left

const SNAPSHOT_INTERVAL: float = 0.1

var controller: DuelController
## The LanSession autoload (or a plain instance in tests).
var session: Node
var emote_rules := EmoteRules.new()

var _proj_ids: Dictionary = {}  # Projectile -> int
var _next_proj_id: int = 0
var _seq: int = 0
var _snapshot_left: float = 0.0
var _clock: float = 0.0


func setup(p_controller: DuelController, p_session: Node) -> void:
	controller = p_controller
	session = p_session
	controller.channel_begun.connect(_on_channel_begun)
	controller.projectile_spawned.connect(_on_projectile_spawned)
	controller.projectile_power_changed.connect(_on_projectile_power)
	controller.projectile_popped.connect(_on_projectile_popped)
	controller.projectile_clash.connect(_on_clash)
	controller.hit_resolved.connect(_on_hit)
	controller.burn_ticked.connect(func(side: int, amount: float) -> void: _send([LanProtocol.Msg.BURN_TICK, side, amount]))
	controller.match_finished.connect(_on_match_finished)
	EventBus.duel_countdown.connect(func(s: int) -> void: _send([LanProtocol.Msg.COUNTDOWN, s]))
	EventBus.channel_interrupted.connect(func(side: int) -> void: _send([LanProtocol.Msg.CHANNEL_INT, side]))
	EventBus.spell_cast.connect(func(side: int, spell: SpellData, power: float) -> void: _send([LanProtocol.Msg.SPELL_CAST, side, String(spell.rune), power]))
	EventBus.cast_rejected.connect(func(side: int, reason: StringName) -> void: _send([LanProtocol.Msg.CAST_REJECTED, side, String(reason)]))
	EventBus.backfired.connect(func(side: int) -> void: _send([LanProtocol.Msg.BACKFIRE, side]))
	EventBus.match_phase_changed.connect(func(phase: int) -> void: _send([LanProtocol.Msg.PHASE_CHANGE, phase, controller.timer.seconds_left]))
	EventBus.match_final_tick.connect(func(s: int) -> void: _send([LanProtocol.Msg.FINAL_TICK, s]))
	EventBus.emote_sent.connect(_on_emote_sent)
	session.packet_received.connect(_on_packet)
	session.peer_disconnected.connect(_on_peer_disconnected)


func _send(msg: Array) -> void:
	session.call("send_reliable", msg)


func _process(delta: float) -> void:
	_clock += delta
	if controller == null or not controller.is_started() or controller.is_over():
		return
	_snapshot_left -= delta
	if _snapshot_left <= 0.0:
		_snapshot_left = SNAPSHOT_INTERVAL
		send_snapshot()


## Both wizards' state, the clock and projectile progress (host numbering).
func send_snapshot() -> void:
	_seq += 1
	var projs: Array = []
	for key: Variant in _proj_ids:
		var p: Projectile = key
		if is_instance_valid(p) and p.alive:
			projs.append([int(_proj_ids[key]), p.get_progress()])
	session.call(
		"send_unreliable",
		[
			LanProtocol.Msg.SNAPSHOT,
			_seq,
			int(controller.timer.phase),
			controller.timer.seconds_left,
			wizard_state(controller.wizards[0]),
			wizard_state(controller.wizards[1]),
			projs
		]
	)


static func wizard_state(w: WizardState) -> Dictionary:
	var statuses: Dictionary = {}
	var shown: Dictionary = w.display_statuses()
	for key: Variant in shown:
		statuses[String(key)] = float(shown[key])
	return {
		"hp": w.hp,
		"stab": w.stability.value,
		"zone": int(w.stability.zone()),
		"statuses": statuses,
		"barrier": String(w.barrier.rune) if w.barrier else "",
		"barrier_left": w.barrier_left,
	}


# --- Controller events -> client -----------------------------------------------


func _on_channel_begun(side: int, spell: SpellData, channel_s: float, echo_mult: float, unstable: bool) -> void:
	_send([LanProtocol.Msg.CHANNEL_START, side, String(spell.rune), channel_s, echo_mult, unstable])


func _on_projectile_spawned(p: Projectile, side: int, spell: SpellData, power: float, speed: float) -> void:
	_next_proj_id += 1
	_proj_ids[p] = _next_proj_id
	_send([LanProtocol.Msg.PROJ_SPAWN, _next_proj_id, side, String(spell.rune), power, speed])


func _on_projectile_power(p: Projectile, new_power: float) -> void:
	if _proj_ids.has(p):
		_send([LanProtocol.Msg.PROJ_POWER, int(_proj_ids[p]), new_power])


func _on_projectile_popped(p: Projectile) -> void:
	if not _proj_ids.has(p):
		return
	var id: int = _proj_ids[p]
	_proj_ids.erase(p)
	_send([LanProtocol.Msg.PROJ_POP, id, p.global_position, Color.WHITE, 0])


func _on_clash(winner_side: int, mid: Vector3, color: Color) -> void:
	_send([LanProtocol.Msg.PROJ_CLASH, winner_side, mid, color])


func _on_hit(target: int, spell: SpellData, r: CombatRules.HitResult) -> void:
	var reactions: Array = []
	for rx: StringName in r.reactions:
		reactions.append(String(rx))
	var reaction: String = String(r.reactions[0]) if not r.reactions.is_empty() else ""
	_send([LanProtocol.Msg.HIT_EVENT, target, r.damage, reaction, String(spell.rune), r.perfect_parry, r.blocked, r.shield_broken, reactions, r.utility])


func _on_match_finished(result: MatchTimer.Result) -> void:
	send_snapshot()
	_send([LanProtocol.Msg.MATCH_END, result.winner, String(result.reason), result.duration, controller.stats.duplicate(true)])


func _on_emote_sent(side: int, emote: StringName) -> void:
	if side == GameState.PLAYER:
		_send([LanProtocol.Msg.EMOTE, String(emote)])


# --- Client -> host ------------------------------------------------------------


func _on_packet(_peer_id: int, msg: Array) -> void:
	match int(msg[0]):
		LanProtocol.Msg.CAST_REQ:
			var spell: SpellData = SpellRegistry.for_rune(StringName(str(msg[1])))
			if spell and controller:
				EventBus.spell_requested.emit(GameState.RIVAL, spell)
				controller.request_cast(GameState.RIVAL, spell)
		LanProtocol.Msg.EMOTE:
			var emote := StringName(str(msg[1]))
			if HudTheme.EMOTES.has(emote) and emote_rules.try_send(GameState.RIVAL, _clock):
				EventBus.emote_sent.emit(GameState.RIVAL, emote)
		LanProtocol.Msg.FORFEIT:
			if controller and not controller.is_over():
				controller.timer.finish_forced(GameState.PLAYER, MatchTimer.REASON_FORFEIT)
		LanProtocol.Msg.REMATCH_READY:
			rematch_requested.emit()


func _on_peer_disconnected(_peer_id: int) -> void:
	if controller and not controller.is_over():
		controller.timer.finish_forced(GameState.PLAYER, MatchTimer.REASON_DISCONNECT)
	peer_left.emit()
