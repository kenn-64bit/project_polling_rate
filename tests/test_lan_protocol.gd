extends SceneTree
## Unit tests for the LAN 1v1 protocol and discovery helpers (no sockets):
## encode/decode round trips, malformed-packet rejection, side / winner /
## stats flipping, and the IPv4 heuristics with injected address lists.
##
## Run: godot --headless --path . -s res://tests/test_lan_protocol.gd

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	_protocol()
	_flips()
	_addresses()
	_discovery_packets()
	print("[test_lan_protocol] %d checks, %d failed -> %s" % [_checks, _failures, "PASS" if _failures == 0 else "FAIL"])
	quit(0 if _failures == 0 else 1)


func _protocol() -> void:
	var samples: Array = [
		[LanProtocol.Msg.HELLO, LanProtocol.PROTOCOL_VERSION, "0.9.0", "Kenn"],
		[LanProtocol.Msg.CAST_REQ, "fire"],
		[LanProtocol.Msg.CHANNEL_START, 1, "water", 0.25, 0.6, true],
		[LanProtocol.Msg.PROJ_POP, 3, Vector3(1, 2, 3), Color.RED, 24],
		[LanProtocol.Msg.HIT_EVENT, 0, 12.5, "conduct", "lightning", false, false, false, ["conduct"], true],
		[LanProtocol.Msg.MATCH_END, 1, "ko", 63.2, [{"casts": 4}, {"casts": 7}]],
		[LanProtocol.Msg.SNAPSHOT, 9, 2, 61.5, {"hp": 80.0}, {"hp": 55.0}, [[1, 0.4]]],
		[LanProtocol.Msg.REMATCH_READY],
		[LanProtocol.Msg.MAP_SELECT, "town"],
	]
	for msg: Array in samples:
		var back: Array = LanProtocol.decode(LanProtocol.encode(msg))
		_check(back == msg, "round trip Msg %d" % int(msg[0]))
	# Ints are accepted where floats are expected (JSON-free, but cheap senders).
	_check(not LanProtocol.decode(LanProtocol.encode([LanProtocol.Msg.BURN_TICK, 0, 2])).is_empty(), "int accepted for a float field")
	var bad: Dictionary = {
		"unknown msg id": [999, "x"],
		"missing fields": [LanProtocol.Msg.CAST_REQ],
		"extra fields": [LanProtocol.Msg.FORFEIT, 1],
		"wrong type": [LanProtocol.Msg.CAST_REQ, 5],
		"string id": ["CAST_REQ", "fire"],
		"empty": [],
		"side out of range": [LanProtocol.Msg.BACKFIRE, 5],
		"negative side": [LanProtocol.Msg.HIT_EVENT, -1, 12.5, "", "fire", false, false, false, [], true],
		"winner out of range": [LanProtocol.Msg.MATCH_END, 3, "ko", 10.0, []],
		"bad snapshot phase": [LanProtocol.Msg.SNAPSHOT, 1, 9, 60.0, {}, {}, []],
		"bad projectile side": [LanProtocol.Msg.PROJ_SPAWN, 1, 2, "fire", 1.0, 1.0],
		"map id not a string": [LanProtocol.Msg.MAP_SELECT, 2],
	}
	_check(not LanProtocol.decode(LanProtocol.encode([LanProtocol.Msg.MATCH_END, -1, "tiebreaker", 10.0, []])).is_empty(), "draw winner -1 accepted")
	for label: String in bad:
		_check(LanProtocol.decode(LanProtocol.encode(bad[label])).is_empty(), "rejects %s" % label)
	_check(LanProtocol.decode(var_to_bytes({"not": "an array"})).is_empty(), "rejects a Dictionary payload")
	_check(LanProtocol.decode(PackedByteArray([1, 2, 3])).is_empty(), "rejects garbage bytes")
	_check(LanProtocol.decode(PackedByteArray()).is_empty(), "rejects an empty packet")
	var big := PackedByteArray()
	big.resize(LanProtocol.MAX_PACKET_BYTES + 1)
	_check(LanProtocol.decode(big).is_empty(), "rejects an oversized packet")
	# Objects are never decoded (allow_objects stays false).
	var with_object: PackedByteArray = var_to_bytes_with_objects([LanProtocol.Msg.EMOTE, RefCounted.new()])
	_check(LanProtocol.decode(with_object).is_empty(), "rejects a packet carrying an Object")


func _flips() -> void:
	_check(LanProtocol.flip_side(0) == 1 and LanProtocol.flip_side(1) == 0, "flip_side swaps 0 and 1")
	_check(LanProtocol.flip_winner(0) == 1 and LanProtocol.flip_winner(1) == 0 and LanProtocol.flip_winner(-1) == -1, "flip_winner keeps a draw")
	var stats: Array = [{"who": "host"}, {"who": "client"}]
	_check(LanProtocol.flip_stats(stats) == [{"who": "client"}, {"who": "host"}], "flip_stats swaps the two sides")


func _addresses() -> void:
	var phone_hotspot := PackedStringArray(["127.0.0.1", "fe80::1", "10.120.3.4", "192.168.43.1", "192.168.1.20"])
	_check(LanDiscovery.best_local_ip(phone_hotspot) == "192.168.43.1", "prefers the classic hotspot gateway")
	var android12 := PackedStringArray(["127.0.0.1", "192.168.88.1", "192.168.1.20", "10.0.0.5"])
	_check(LanDiscovery.best_local_ip(android12) == "192.168.88.1", "prefers a 192.168.x.1 gateway (%s)" % LanDiscovery.best_local_ip(android12))
	var wifi := PackedStringArray(["127.0.0.1", "10.0.0.5", "192.168.1.20"])
	_check(LanDiscovery.best_local_ip(wifi) == "192.168.1.20", "then any 192.168 address")
	_check(LanDiscovery.best_local_ip(PackedStringArray(["127.0.0.1", "172.20.10.2"])) == "172.20.10.2", "then 172.16-31")
	_check(LanDiscovery.best_local_ip(PackedStringArray(["127.0.0.1", "169.254.3.3", "fe80::2", "8.8.8.8"])) == "", "no LAN address -> empty")
	# Hotspot interface first (§8.1), else the old ranking over every address.
	var ifaces: Array = [
		{"name": "wlan0", "addresses": ["192.168.1.12"]},
		{"name": "swlan0", "addresses": ["192.168.226.231", "192.168.226.1"]},
	]
	_check(LanDiscovery.hotspot_ip(ifaces) == "192.168.226.1", "hotspot interface address ending in .1 (%s)" % LanDiscovery.hotspot_ip(ifaces))
	_check(
		LanDiscovery.hotspot_ip([{"name": "ap0", "addresses": ["10.20.30.40"]}, {"name": "wlan0", "addresses": ["192.168.1.1"]}]) == "10.20.30.40",
		"any LAN address on ap0 beats Wi-Fi"
	)
	_check(
		LanDiscovery.hotspot_ip([{"name": "wlan0", "addresses": ["192.168.1.12"]}, {"name": "lo", "addresses": ["127.0.0.1"]}]) == "192.168.1.12",
		"no hotspot interface -> best_local_ip"
	)
	var probes: PackedStringArray = LanDiscovery.probe_targets(PackedStringArray(["192.168.120.45", "127.0.0.1"]), true)
	_check(
		probes.has("192.168.120.1") and probes.has("192.168.43.1") and probes.has("127.0.0.1"),
		"probes the .1 gateway, common gateways and loopback (%s)" % probes
	)
	var host_probes: PackedStringArray = LanDiscovery.probe_targets(PackedStringArray(["192.168.43.1"]), false)
	_check(not host_probes.has("192.168.43.1") and not host_probes.has("127.0.0.1"), "never probes its own address; no loopback in release")
	var casts: PackedStringArray = LanDiscovery.broadcast_targets(PackedStringArray(["192.168.43.1", "10.1.2.3", "127.0.0.1"]))
	_check(
		casts.has("255.255.255.255") and casts.has("192.168.43.255") and casts.has("10.1.2.255") and casts.size() == 3,
		"beacons to global and /24 broadcasts (%s)" % casts
	)


func _discovery_packets() -> void:
	var b: Dictionary = LanProtocol.decode_discovery(LanProtocol.beacon("Host", 42420, true))
	_check(b.get("type") == "beacon" and int(b.get("port", 0)) == 42420 and b.get("overtime_any") == true, "beacon decodes")
	_check(LanProtocol.decode_discovery(LanProtocol.probe()).get("type") == "probe", "probe decodes")
	_check(LanProtocol.decode_discovery('{"magic":"OTHER","type":"beacon"}'.to_utf8_buffer()).is_empty(), "foreign magic ignored")
	_check(LanProtocol.decode_discovery("not json".to_utf8_buffer()).is_empty(), "non-JSON ignored")


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("FAILED: " + what)
		print("  FAIL " + what)
