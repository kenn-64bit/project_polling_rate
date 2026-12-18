extends SceneTree
## LAN 1v1 end-to-end test in one headless process, in three parts:
## 1. Sessions: two LanSession instances talk over ENet on 127.0.0.1 (connect,
##    reliable + snapshot channels, junk rejection, disconnect detection).
## 2. Host: a real duel (arena + DuelController) with LanDuelHost on a fake
##    session. A client CAST_REQ becomes the host's side 1 casting; every event
##    is recorded as the packets the client would receive; emotes, forfeit and
##    disconnect end the match the right way.
## 3. Client: LanDuelClient replays those recorded host packets on its own
##    arena: sides flipped (the client's own cast lands on ITS side 0), visual
##    projectiles, HP from hits and snapshots, emotes, the winner and stats
##    flipped at MATCH_END, its runes sent as CAST_REQ.
## (Host and client in one process would share the EventBus / GameState
## autoloads, so parts 2 and 3 run one after the other with a fake session; the
## desktop two-window test covers two real processes.)
##
## Run: godot --headless --path . -s res://tests/test_lan_loopback.gd

const ARENA_SCENE: String = "res://scenes/arena/arena.tscn"
const PORT: int = 42490

var _failures: int = 0
var _checks: int = 0


class FakeSession extends Node:
	signal packet_received(peer_id: int, msg: Array)
	signal peer_disconnected(peer_id: int)
	var sent: Array = []
	var sent_unreliable: Array = []

	func send_reliable(msg: Array) -> void:
		sent.append(msg)

	func send_unreliable(msg: Array) -> void:
		sent_unreliable.append(msg)

	func deliver(msg: Array) -> void:
		packet_received.emit(1, msg)

	func of_type(t: int) -> Array:
		var out: Array = []
		for m: Variant in sent:
			if int((m as Array)[0]) == t:
				out.append(m)
		return out


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _sessions()
	var recorded: Array = await _host()
	await _client(recorded)
	print("[test_lan_loopback] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


# --- 1. Real ENet sessions on 127.0.0.1 ------------------------------------------

func _sessions() -> void:
	var script: GDScript = load("res://autoload/LanSession.gd")
	var host: Node = script.new()
	var client: Node = script.new()
	root.add_child(host)
	root.add_child(client)
	var got_host: Array = []
	var got_client: Array = []
	var events: Array[String] = []
	host.connect("packet_received", func(_id: int, msg: Array) -> void: got_host.append(msg))
	client.connect("packet_received", func(_id: int, msg: Array) -> void: got_client.append(msg))
	host.connect("peer_connected", func(_id: int) -> void: events.append("host:peer_connected"))
	host.connect("peer_disconnected", func(_id: int) -> void: events.append("host:peer_disconnected"))
	client.connect("connection_succeeded", func() -> void: events.append("client:connected"))
	_check(host.call("host", PORT) == OK, "host listens on 127.0.0.1:%d" % PORT)
	_check(client.call("join", "127.0.0.1", PORT) == OK, "client starts connecting")
	await _until(func() -> bool: return events.has("client:connected") and events.has("host:peer_connected"), 3.0)
	_check(events.has("client:connected") and events.has("host:peer_connected"), "both sides see the connection (%s)" % [events])
	client.call("send_reliable", [LanProtocol.Msg.HELLO, LanProtocol.PROTOCOL_VERSION, "0.9.0", "P2"])
	host.call("send_reliable", [LanProtocol.Msg.WELCOME, LanProtocol.PROTOCOL_VERSION, "P1", false])
	host.call("send_unreliable", [LanProtocol.Msg.SNAPSHOT, 1, 1, 170.0, {"hp": 90.0}, {"hp": 100.0}, []])
	await _until(func() -> bool: return got_host.size() >= 1 and got_client.size() >= 2, 2.0)
	_check(got_host.size() == 1 and int(got_host[0][0]) == LanProtocol.Msg.HELLO and got_host[0][3] == "P2", "host receives HELLO")
	var client_types: Array = got_client.map(func(m: Array) -> int: return int(m[0]))
	_check(client_types.has(LanProtocol.Msg.WELCOME) and client_types.has(LanProtocol.Msg.SNAPSHOT), "client receives WELCOME (reliable) and SNAPSHOT (snapshot channel)")
	# A second client is refused while one is connected.
	var third: Node = script.new()
	root.add_child(third)
	var third_ok: Array[bool] = [false]
	third.connect("connection_succeeded", func() -> void: third_ok[0] = true)
	third.call("join", "127.0.0.1", PORT)
	await _until(func() -> bool: return not bool(third.call("is_active")) or third_ok[0], 7.0)
	_check(not third_ok[0], "a second client is refused (one rival at a time)")
	third.queue_free()
	# The client leaving is seen by the host.
	client.call("close_session")
	await _until(func() -> bool: return events.has("host:peer_disconnected"), 6.0)
	_check(events.has("host:peer_disconnected"), "host notices the client leaving")
	host.call("close_session")
	host.queue_free()
	client.queue_free()
	await process_frame
	await _rehost_after_graceful_close(script)


## Leaving a duel closes gracefully (the link drains for up to 1 s and holds
## the port); hosting again at once must still bind.
func _rehost_after_graceful_close(script: GDScript) -> void:
	var host: Node = script.new()
	var client: Node = script.new()
	root.add_child(host)
	root.add_child(client)
	var joined: Array[bool] = [false]
	client.connect("connection_succeeded", func() -> void: joined[0] = true)
	host.call("host", PORT + 1)
	client.call("join", "127.0.0.1", PORT + 1)
	await _until(func() -> bool: return joined[0] and int(host.get("_remote_peer_id")) != 0, 3.0)
	host.call("close_session", true)
	_check(host.call("host", PORT + 1) == OK, "re-host right after a graceful close binds the port")
	host.call("close_session")
	client.call("close_session")
	host.queue_free()
	client.queue_free()
	await process_frame


# --- 2. Host: a real duel, LanDuelHost on a fake session -------------------------

func _host() -> Array:
	root.get_node("GameState").set("match_mode", 1) # LAN_HOST
	var arena: Node = (load(ARENA_SCENE) as PackedScene).instantiate()
	root.add_child(arena)
	var controller: Node = load("res://scripts/combat/duel_controller.gd").new()
	root.add_child(controller)
	controller.call("setup", arena, false)
	var fake := FakeSession.new()
	root.add_child(fake)
	var host_node: Node = load("res://scripts/net/lan_duel_host.gd").new()
	root.add_child(host_node)
	host_node.call("setup", controller, fake)
	var emotes: Array = []
	var bus: Node = root.get_node("EventBus")
	var on_emote: Callable = func(side: int, e: StringName) -> void: emotes.append([side, e])
	bus.connect("emote_sent", on_emote)
	controller.call("begin")
	await _until(func() -> bool: return bool(controller.call("is_started")), 5.0)
	_check(fake.of_type(LanProtocol.Msg.COUNTDOWN).size() >= 4, "countdown 3-2-1-DUEL forwarded")

	# The client (host side 1) casts Fire: channel, release, projectile, hit.
	fake.deliver([LanProtocol.Msg.CAST_REQ, "fire"])
	await _until(func() -> bool: return not fake.of_type(LanProtocol.Msg.HIT_EVENT).is_empty(), 5.0)
	var ch: Array = fake.of_type(LanProtocol.Msg.CHANNEL_START)
	_check(not ch.is_empty() and int(ch[0][1]) == 1 and ch[0][2] == "fire", "client's cast is a host side-1 channel (%s)" % [ch])
	var spawn: Array = fake.of_type(LanProtocol.Msg.PROJ_SPAWN)
	_check(not spawn.is_empty() and int(spawn[0][2]) == 1, "projectile spawn forwarded with an id")
	var hits: Array = fake.of_type(LanProtocol.Msg.HIT_EVENT)
	_check(not hits.is_empty() and int(hits[0][1]) == 0 and float(hits[0][2]) > 0.0, "the hit lands on host side 0 (%s)" % [hits])
	_check(not fake.of_type(LanProtocol.Msg.PROJ_POP).is_empty(), "projectile pop forwarded")
	await _until(func() -> bool: return not fake.sent_unreliable.is_empty(), 1.0)
	_check(not fake.sent_unreliable.is_empty() and int(fake.sent_unreliable[0][0]) == LanProtocol.Msg.SNAPSHOT, "10 Hz snapshots sent")
	await create_timer(0.25).timeout # at least one snapshot after the hit
	var snap: Array = fake.sent_unreliable[fake.sent_unreliable.size() - 1]
	_check(float((snap[4] as Dictionary)["hp"]) < 100.0, "snapshot carries the damaged host HP")

	# Emotes: the client's arrives as the rival's; junk ids are ignored.
	fake.deliver([LanProtocol.Msg.EMOTE, "laugh"])
	fake.deliver([LanProtocol.Msg.EMOTE, "not_a_face"])
	_check(emotes.size() == 1 and emotes[0] == [1, &"laugh"], "client emote shown as the rival's (%s)" % [emotes])
	bus.emit_signal("emote_sent", 0, &"cool")
	var out_emotes: Array = fake.of_type(LanProtocol.Msg.EMOTE)
	_check(out_emotes.size() == 1 and out_emotes[0][1] == "cool", "the host's own emote is sent (not echoed back)")
	bus.disconnect("emote_sent", on_emote)

	# Forfeit ends the match for the host; MATCH_END goes out.
	fake.deliver([LanProtocol.Msg.FORFEIT])
	await process_frame
	var ends: Array = fake.of_type(LanProtocol.Msg.MATCH_END)
	_check(ends.size() == 1 and int(ends[0][1]) == 0 and ends[0][2] == "forfeit", "forfeit: host wins, MATCH_END sent (%s)" % [ends])
	_check((ends[0][4] as Array).size() == 2 if not ends.is_empty() else false, "MATCH_END carries both sides' stats")
	var recorded: Array = fake.sent.duplicate()

	# A disconnect mid-match also ends it (fresh duel).
	controller.queue_free()
	host_node.queue_free()
	await process_frame
	var controller2: Node = load("res://scripts/combat/duel_controller.gd").new()
	root.add_child(controller2)
	controller2.call("setup", arena, false)
	var fake2 := FakeSession.new()
	root.add_child(fake2)
	var host2: Node = load("res://scripts/net/lan_duel_host.gd").new()
	root.add_child(host2)
	host2.call("setup", controller2, fake2)
	controller2.call("begin")
	await _until(func() -> bool: return bool(controller2.call("is_started")), 5.0)
	fake2.peer_disconnected.emit(2)
	await process_frame
	var ends2: Array = fake2.of_type(LanProtocol.Msg.MATCH_END)
	_check(bool(controller2.call("is_over")) and not ends2.is_empty() and ends2[0][2] == "disconnect", "a dropped client ends the duel (disconnect)")
	for n: Node in [controller2, host2, fake, fake2, arena]:
		n.queue_free()
	await process_frame
	await process_frame
	return recorded


# --- 3. Client: replay the host's packets -----------------------------------------

func _client(recorded: Array) -> void:
	root.get_node("GameState").set("match_mode", 2) # LAN_CLIENT
	var arena: Node = (load(ARENA_SCENE) as PackedScene).instantiate()
	root.add_child(arena)
	var fake := FakeSession.new()
	root.add_child(fake)
	var client: Node = load("res://scripts/net/lan_duel_client.gd").new()
	root.add_child(client)
	client.call("setup", arena, fake)
	var bus: Node = root.get_node("EventBus")
	var channels: Array = []
	var damaged: Array = []
	var launched: Array = []
	var results: Array = []
	bus.connect("spell_channel_started", func(side: int, _s: Resource, _c: float) -> void: channels.append(side))
	bus.connect("wizard_damaged", func(side: int, amount: float, _r: StringName) -> void: damaged.append([side, amount]))
	bus.connect("projectile_launched", func(side: int, _s: Resource, _e: float) -> void: launched.append(side))
	client.connect("match_finished", func(r: Object) -> void: results.append(r))

	# This player's rune goes to the host as CAST_REQ.
	bus.emit_signal("rune_drawn", &"water", 0.95, 0.5, 1)
	var reqs: Array = fake.of_type(LanProtocol.Msg.CAST_REQ)
	_check(reqs.size() == 1 and reqs[0][1] == "water", "local rune sent as CAST_REQ (%s)" % [reqs])

	# Replay everything up to (not including) MATCH_END, in order.
	var match_end: Array = []
	for m: Variant in recorded:
		var msg: Array = m
		if int(msg[0]) == LanProtocol.Msg.MATCH_END:
			match_end = msg
			continue
		fake.deliver(msg)
		await process_frame
	_check(bool(client.call("is_started")), "countdown 0 starts the mirrored duel")
	_check(channels.has(0), "the client's own cast plays on ITS side 0 (bottom) (%s)" % [channels])
	_check(launched.has(0), "its projectile launches from side 0")
	var hp_rival: float = (_wizards()[1] as Object).get("hp")
	_check(not damaged.is_empty() and int(damaged[0][0]) == 1 and hp_rival < 100.0, "the hit lands on the host = side 1 here (hp %.1f)" % hp_rival)
	# A late snapshot is authoritative (and an older one is ignored).
	fake.deliver([LanProtocol.Msg.SNAPSHOT, 1000, 1, 120.0, {"hp": 42.0, "stab": 30.0, "zone": 0, "statuses": {"burned": 2.0}, "barrier": "", "barrier_left": 0.0},
		{"hp": 77.0, "stab": 10.0, "zone": 0, "statuses": {}, "barrier": "", "barrier_left": 0.0}, []])
	fake.deliver([LanProtocol.Msg.SNAPSHOT, 999, 1, 150.0, {"hp": 5.0}, {"hp": 5.0}, []])
	_check(is_equal_approx(float((_wizards()[1] as Object).get("hp")), 42.0) and is_equal_approx(float((_wizards()[0] as Object).get("hp")), 77.0),
		"snapshot sets both HPs, flipped; an older seq is ignored")
	var display_timer: Object = client.get("timer")
	_check(is_equal_approx(float(display_timer.get("seconds_left")), 120.0), "snapshot drives the display clock")
	# The host's emote shows as the rival's.
	var emotes: Array = []
	bus.connect("emote_sent", func(side: int, e: StringName) -> void: emotes.append([side, e]))
	fake.deliver([LanProtocol.Msg.EMOTE, "angry"])
	_check(emotes.size() == 1 and emotes[0] == [1, &"angry"], "host emote shown as the rival's")
	# MATCH_END: the host won by forfeit -> the client lost; stats flipped.
	_check(not match_end.is_empty(), "a MATCH_END was recorded")
	if not match_end.is_empty():
		fake.deliver(match_end)
		await process_frame
		_check(results.size() == 1 and int(results[0].get("winner")) == 1 and results[0].get("reason") == &"forfeit", "winner flipped: the host (side 1 here) won")
		var stats: Array = client.get("stats")
		var host_stats: Array = match_end[4]
		_check(stats.size() == 2 and stats[0] == host_stats[1] and stats[1] == host_stats[0], "stats flipped to local sides")
	# A host vanishing mid-match ends a fresh mirror with a disconnect.
	var client2: Node = load("res://scripts/net/lan_duel_client.gd").new()
	var fake2 := FakeSession.new()
	root.add_child(fake2)
	root.add_child(client2)
	client2.call("setup", arena, fake2)
	var results2: Array = []
	client2.connect("match_finished", func(r: Object) -> void: results2.append(r))
	fake2.deliver([LanProtocol.Msg.COUNTDOWN, 0])
	fake2.peer_disconnected.emit(1)
	_check(results2.size() == 1 and results2[0].get("reason") == &"disconnect" and int(results2[0].get("winner")) == 0, "host lost -> disconnect finish, this player wins")
	# COUNTDOWN 0 lost while this phone loaded the duel: the first snapshot
	# past PRE_MATCH starts the mirror anyway, and syncs the phase.
	var client3: Node = load("res://scripts/net/lan_duel_client.gd").new()
	var fake3 := FakeSession.new()
	root.add_child(fake3)
	root.add_child(client3)
	client3.call("setup", arena, fake3)
	var counted: Array = []
	bus.connect("duel_countdown", func(n: int) -> void: counted.append(n))
	fake3.deliver([LanProtocol.Msg.SNAPSHOT, 1, MatchTimer.Phase.OVERDRIVE, 55.0,
		{"hp": 90.0, "stab": 80.0, "zone": 1, "statuses": {}, "barrier": "aegis", "barrier_left": 0.5},
		{"hp": 90.0, "stab": 0.0, "zone": 0, "statuses": {}, "barrier": "", "barrier_left": 0.0}, []])
	_check(bool(client3.call("is_started")), "a snapshot past PRE_MATCH starts a mirror that missed COUNTDOWN 0")
	_check(int((client3.get("timer") as Object).get("phase")) == MatchTimer.Phase.OVERDRIVE, "snapshot phase synced")
	_check(counted.has(0), "late start replays countdown 0 (dismisses the intro)")
	var rival_w: WizardState = _wizards()[1]
	_check(rival_w.stability.zone() == StabilitySystem.Zone.UNSTABLE, "client stability zone follows the value")
	_check(rival_w.display_statuses().has(WizardState.SHIELDED), "rival barrier shows SHIELDED on the client")
	root.get_node("GameState").set("match_mode", 0)
	for n: Node in [client, client2, client3, fake, fake2, fake3, arena]:
		n.queue_free()
	await process_frame


# --- Helpers -------------------------------------------------------------------

func _wizards() -> Array:
	return root.get_node("GameState").get("wizards")


func _until(cond: Callable, timeout: float) -> void:
	var start: int = Time.get_ticks_msec()
	while not bool(cond.call()) and Time.get_ticks_msec() - start < int(timeout * 1000.0):
		await process_frame


func _check(cond: bool, what: String) -> void:
	_checks += 1
	print("  %s %s" % ["ok  " if cond else "FAIL", what])
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)
