extends Node
## Offline 1v1 LAN session (autoload LanSession): one ENetMultiplayerPeer, host
## or client, no internet. The host runs on a phone's Mobile Hotspot (or any
## local Wi-Fi); the client joins its local IPv4 address.
##
## The peer is polled directly here (no SceneMultiplayer RPCs), so it works in
## headless tests, where two instances of this script can talk over 127.0.0.1,
## and node paths never have to match between host and client scenes.
## Channel 0: reliable ordered events. Channel 1: unreliable ordered snapshots.
## A dropped link is detected within about 5 s (ENet peer timeout).

enum Role { NONE, HOST, CLIENT }
enum State { IDLE, HOSTING, CONNECTING, CONNECTED }

signal peer_connected(peer_id: int)
signal peer_disconnected(peer_id: int)
signal connection_succeeded()
signal connection_failed()
signal packet_received(peer_id: int, msg: Array)
signal session_closed()

## ENet timeout: limit, min and max milliseconds before a silent peer is dropped.
const TIMEOUT_LIMIT: int = 16
const TIMEOUT_MIN_MS: int = 3000
const TIMEOUT_MAX_MS: int = 5000
const PING_INTERVAL_MS: int = 1000
## Seconds a client waits for the host before giving up.
const CONNECT_TIMEOUT: float = 6.0

var role: Role = Role.NONE
var state: State = State.IDLE
## Name the other player gave in HELLO / WELCOME (set by the lobby).
var remote_name: String = ""
var _peer: ENetMultiplayerPeer
var _remote_peer_id: int = 0
var _connect_left: float = 0.0
## A peer being closed gracefully (its last packets still going out).
var _closing: ENetMultiplayerPeer
var _closing_left: float = 0.0
## Seconds a graceful close may take before it is cut.
const GRACEFUL_CLOSE: float = 1.0


func is_active() -> bool:
	return state != State.IDLE


func is_connected_to_peer() -> bool:
	return state == State.CONNECTED


func is_host() -> bool:
	return role == Role.HOST


## Starts hosting on `port` (one client at most).
func host(port: int = LanProtocol.DEFAULT_PORT) -> Error:
	close_session()
	# A link still draining from an earlier graceful close holds the port.
	_end_closing()
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, 1, 2)
	if err != OK:
		return err
	_attach(peer)
	role = Role.HOST
	state = State.HOSTING
	return OK


## Connects to a host at ip:port.
func join(ip: String, port: int = LanProtocol.DEFAULT_PORT) -> Error:
	close_session()
	_end_closing()
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(ip, port, 2)
	if err != OK:
		return err
	_attach(peer)
	role = Role.CLIENT
	state = State.CONNECTING
	_connect_left = CONNECT_TIMEOUT
	return OK


func _attach(peer: ENetMultiplayerPeer) -> void:
	_peer = peer
	_peer.peer_connected.connect(_on_peer_connected)
	_peer.peer_disconnected.connect(_on_peer_disconnected)


## Closes everything (safe to call when idle). graceful: the rival still gets
## the packets already queued (a last FORFEIT): the link is closed with
## peer_disconnect_later() and polled in the background for up to
## GRACEFUL_CLOSE seconds. ENet's close() alone would drop them.
func close_session(graceful: bool = false) -> void:
	var was_active: bool = _peer != null
	if _peer:
		_peer.peer_connected.disconnect(_on_peer_connected)
		_peer.peer_disconnected.disconnect(_on_peer_disconnected)
		var remote: ENetPacketPeer = _peer.get_peer(_remote_peer_id) if graceful and _remote_peer_id != 0 else null
		if remote:
			remote.peer_disconnect_later()
			_end_closing()
			_closing = _peer
			_closing_left = GRACEFUL_CLOSE
		else:
			_peer.close()
	_peer = null
	role = Role.NONE
	state = State.IDLE
	_remote_peer_id = 0
	remote_name = ""
	if was_active:
		session_closed.emit()


func send_reliable(msg: Array) -> void:
	_send(msg, LanProtocol.CHANNEL_RELIABLE, MultiplayerPeer.TRANSFER_MODE_RELIABLE)


func send_unreliable(msg: Array) -> void:
	_send(msg, LanProtocol.CHANNEL_SNAPSHOT, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED)


func _send(msg: Array, channel: int, mode: MultiplayerPeer.TransferMode) -> void:
	if _peer == null or state != State.CONNECTED or _remote_peer_id == 0:
		return
	_peer.transfer_channel = channel
	_peer.transfer_mode = mode
	_peer.set_target_peer(_remote_peer_id)
	_peer.put_packet(LanProtocol.encode(msg))


## Round-trip time to the other player in ms (0 if unknown).
func ping_ms() -> int:
	if _peer == null or _remote_peer_id == 0:
		return 0
	var p: ENetPacketPeer = _peer.get_peer(_remote_peer_id)
	return int(p.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if p else 0


func _process(delta: float) -> void:
	poll(delta)
	if _closing:
		_closing.poll()
		_closing_left -= delta
		if _closing_left <= 0.0 or _closing.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			_end_closing()


func _end_closing() -> void:
	if _closing:
		_closing.close()
	_closing = null


## Polls the peer: connection changes and incoming packets. Called every frame;
## tests call it directly on plain instances.
func poll(delta: float = 0.0) -> void:
	if _peer == null:
		return
	_peer.poll()
	if _peer == null:
		return
	if state == State.CONNECTING:
		var status: MultiplayerPeer.ConnectionStatus = _peer.get_connection_status()
		if status == MultiplayerPeer.CONNECTION_CONNECTED:
			state = State.CONNECTED
			_remote_peer_id = MultiplayerPeer.TARGET_PEER_SERVER
			_tune_timeout(_remote_peer_id)
			connection_succeeded.emit()
		else:
			_connect_left -= delta
			if status == MultiplayerPeer.CONNECTION_DISCONNECTED or _connect_left <= 0.0:
				close_session()
				connection_failed.emit()
				return
	while _peer and _peer.get_available_packet_count() > 0:
		var from: int = _peer.get_packet_peer()
		var data: PackedByteArray = _peer.get_packet()
		if from != _remote_peer_id:
			continue
		var msg: Array = LanProtocol.decode(data)
		if not msg.is_empty():
			packet_received.emit(from, msg)


func _on_peer_connected(id: int) -> void:
	if role == Role.HOST:
		if _remote_peer_id != 0:
			_peer.disconnect_peer(id) # one rival at a time
			return
		_remote_peer_id = id
		state = State.CONNECTED
		_peer.refuse_new_connections = true
		_tune_timeout(id)
		peer_connected.emit(id)


func _on_peer_disconnected(id: int) -> void:
	if id != _remote_peer_id:
		return
	_remote_peer_id = 0
	remote_name = ""
	if role == Role.HOST:
		state = State.HOSTING
		if _peer:
			_peer.refuse_new_connections = false
		peer_disconnected.emit(id)
	else:
		peer_disconnected.emit(id)
		close_session()


func _tune_timeout(id: int) -> void:
	var p: ENetPacketPeer = _peer.get_peer(id)
	if p:
		p.set_timeout(TIMEOUT_LIMIT, TIMEOUT_MIN_MS, TIMEOUT_MAX_MS)
		p.ping_interval(PING_INTERVAL_MS)


func _exit_tree() -> void:
	close_session()
	_end_closing()
