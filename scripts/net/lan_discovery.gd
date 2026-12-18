class_name LanDiscovery
extends Node
## Finds 1v1 rooms on the local network without internet (UDP, port
## LanProtocol.DISCOVERY_PORT). Three tiers, used together because Android
## hotspots often block broadcasts:
## 1. Host beacon (push): every BEACON_INTERVAL the host sends a beacon to
##    255.255.255.255 and to each local /24 broadcast address.
## 2. Client probe (pull): every PROBE_INTERVAL the client sends a probe to the
##    ".1" gateway of each local IPv4 network (a hotspot host is usually that
##    gateway), to common hotspot gateways, and (debug builds) to 127.0.0.1.
##    The host answers each probe with a unicast beacon.
## 3. Manual IP: best_local_ip() picks the address the host lobby shows.
## Active only on the lobby screen; stop() closes the socket.

signal hosts_changed(hosts: Array[Dictionary])

const BEACON_INTERVAL: float = 0.5
const PROBE_INTERVAL: float = 1.0
## Seconds before a room that stopped answering disappears from the list.
const HOST_EXPIRY: float = 3.0
const COMMON_GATEWAYS: Array[String] = ["192.168.43.1", "192.168.137.1", "172.20.10.1"]

enum Mode { OFF, HOST, SCAN }

var mode: Mode = Mode.OFF
var _udp: PacketPeerUDP
var _beacon: PackedByteArray
var _timer: float = 0.0
var _clock: float = 0.0
## ip -> {ip, port, name, version, overtime_any, last_seen}
var _hosts: Dictionary = {}


## Host mode: advertise the room and answer probes.
func start_host(host_name: String, game_port: int, overtime_any: bool) -> Error:
	stop()
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	var err: Error = _udp.bind(LanProtocol.DISCOVERY_PORT)
	if err != OK:
		_udp = null
		return err
	_beacon = LanProtocol.beacon(host_name, game_port, overtime_any)
	mode = Mode.HOST
	_timer = 0.0
	return OK


## Client mode: listen for beacons and probe gateways.
func start_scan() -> Error:
	stop()
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	# Desktop testing: the host may hold the port; an ephemeral port still gets
	# probe answers (the host replies to the sender's port).
	if _udp.bind(LanProtocol.DISCOVERY_PORT) != OK and _udp.bind(0) != OK:
		_udp = null
		return ERR_CANT_OPEN
	mode = Mode.SCAN
	_timer = 0.0
	_hosts.clear()
	return OK


func stop() -> void:
	if _udp:
		_udp.close()
	_udp = null
	mode = Mode.OFF
	_hosts.clear()


func hosts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ip: Variant in _hosts:
		out.append(_hosts[ip])
	return out


func _exit_tree() -> void:
	stop()


func _process(delta: float) -> void:
	if _udp == null:
		return
	_clock += delta
	_timer -= delta
	if _timer <= 0.0:
		if mode == Mode.HOST:
			_timer = BEACON_INTERVAL
			for target: String in broadcast_targets(IP.get_local_addresses()):
				_send(target, _beacon)
		else:
			_timer = PROBE_INTERVAL
			var probe: PackedByteArray = LanProtocol.probe()
			for target: String in probe_targets(IP.get_local_addresses(), OS.is_debug_build()):
				_send(target, probe)
	_receive()
	if mode == Mode.SCAN:
		_expire()


func _send(ip: String, data: PackedByteArray) -> void:
	_udp.set_dest_address(ip, LanProtocol.DISCOVERY_PORT)
	_udp.put_packet(data)


func _receive() -> void:
	while _udp and _udp.get_available_packet_count() > 0:
		var data: PackedByteArray = _udp.get_packet()
		var from_ip: String = _udp.get_packet_ip()
		var from_port: int = _udp.get_packet_port()
		var d: Dictionary = LanProtocol.decode_discovery(data)
		if d.is_empty():
			continue
		if mode == Mode.HOST and d["type"] == "probe":
			_udp.set_dest_address(from_ip, from_port)
			_udp.put_packet(_beacon)
		elif mode == Mode.SCAN and d["type"] == "beacon" and int(d.get("proto", -1)) == LanProtocol.PROTOCOL_VERSION:
			var is_new: bool = not _hosts.has(from_ip)
			_hosts[from_ip] = {
				"ip": from_ip, "port": int(d.get("port", LanProtocol.DEFAULT_PORT)),
				"name": str(d.get("name", "Host")), "version": str(d.get("version", "")),
				"overtime_any": bool(d.get("overtime_any", false)), "last_seen": _clock,
			}
			if is_new:
				hosts_changed.emit(hosts())


func _expire() -> void:
	var gone: Array[String] = []
	for ip: Variant in _hosts:
		if _clock - float((_hosts[ip] as Dictionary)["last_seen"]) > HOST_EXPIRY:
			gone.append(str(ip))
	for ip: String in gone:
		_hosts.erase(ip)
	if not gone.is_empty():
		hosts_changed.emit(hosts())


# --- Address helpers (pure, tested with injected address lists) -------------------

## Private-range IPv4 addresses (no loopback, link-local or IPv6).
static func lan_ipv4(addresses: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for a: String in addresses:
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		if not a.is_valid_ip_address():
			continue
		if a.begins_with("192.168.") or a.begins_with("10.") or _is_172_private(a):
			out.append(a)
	return out


## The address a host should show for manual joining, or "" if no Wi-Fi /
## hotspot network is up. Prefers 192.168.43.1, then any 192.168.x.1, then
## any 192.168.x.x, then 10.x / 172.16-31.x.
static func best_local_ip(addresses: PackedStringArray) -> String:
	var best: String = ""
	var best_rank: int = 99
	for a: String in lan_ipv4(addresses):
		var rank: int = 3
		if a == "192.168.43.1":
			rank = 0
		elif a.begins_with("192.168.") and a.ends_with(".1"):
			rank = 1
		elif a.begins_with("192.168."):
			rank = 2
		if rank < best_rank:
			best_rank = rank
			best = a
	return best


## Hotspot interface names (Android: classic ap0 / swlan0 / wlan1, newer softap* / ap*).
const HOTSPOT_IFACES: Array[String] = ["ap0", "swlan0", "wlan1"]


## The address the host lobby shows (INTEGRATION.md §8.1): a LAN IPv4 on a hotspot interface,
## preferring one ending in .1; otherwise best_local_ip() over every address.
## `interfaces` is IP.get_local_interfaces(): [{"name", "friendly", "index", "addresses"}].
static func hotspot_ip(interfaces: Array) -> String:
	var best: String = ""
	var best_rank: int = 99
	var all := PackedStringArray()
	for iface: Dictionary in interfaces:
		var name: String = str(iface.get("name", "")).to_lower()
		var addrs := PackedStringArray()
		for a: Variant in iface.get("addresses", []):
			addrs.append(str(a))
		all.append_array(addrs)
		var known: bool = HOTSPOT_IFACES.has(name)
		if not (known or name.begins_with("softap") or name.begins_with("ap")):
			continue
		for a: String in lan_ipv4(addrs):
			var rank: int = (0 if known else 2) + (0 if a.ends_with(".1") else 1)
			if rank < best_rank:
				best_rank = rank
				best = a
	return best if best != "" else best_local_ip(all)


## Beacon destinations: global broadcast + each local /24 broadcast.
static func broadcast_targets(addresses: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray(["255.255.255.255"])
	for a: String in lan_ipv4(addresses):
		var b: String = _subnet(a) + ".255"
		if not out.has(b):
			out.append(b)
	return out


## Probe destinations: each local /24's .1 gateway, common hotspot gateways,
## and (debug) loopback for single-machine testing. Never our own address.
static func probe_targets(addresses: PackedStringArray, include_loopback: bool) -> PackedStringArray:
	var own: PackedStringArray = lan_ipv4(addresses)
	var out := PackedStringArray()
	for a: String in own:
		var g: String = _subnet(a) + ".1"
		if not out.has(g) and not own.has(g):
			out.append(g)
	for g: String in COMMON_GATEWAYS:
		if not out.has(g) and not own.has(g):
			out.append(g)
	if include_loopback:
		out.append("127.0.0.1")
	return out


static func _subnet(ip: String) -> String:
	var parts: PackedStringArray = ip.split(".")
	return "%s.%s.%s" % [parts[0], parts[1], parts[2]]


static func _is_172_private(ip: String) -> bool:
	if not ip.begins_with("172."):
		return false
	var second: int = ip.split(".")[1].to_int()
	return second >= 16 and second <= 31
