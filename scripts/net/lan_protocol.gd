class_name LanProtocol
extends RefCounted
## Wire format of the offline 1v1 LAN duel (LAN_HOTSPOT_1V1_IMPLEMENTATION.md).
##
## Every game packet is an Array whose first item is a Msg value, serialized
## with var_to_bytes() and read back with bytes_to_var(data) (never with
## objects allowed). decode() checks each message against its schema (field
## count and types) and returns [] for anything else, so receivers only ever
## see well-formed packets.
##
## Sides: the HOST's numbering is on the wire (0 = host, 1 = client). The client
## flips every side it receives (flip_side), so on both phones the local player
## is side 0 (bottom).
##
## Discovery packets (UDP, separate port) are small JSON dictionaries tagged
## with DISCOVERY_MAGIC.

const DEFAULT_PORT: int = 42420
const DISCOVERY_PORT: int = 42421
const PROTOCOL_VERSION: int = 2
const DISCOVERY_MAGIC: String = "PPR_LAN"
const CHANNEL_RELIABLE: int = 0
const CHANNEL_SNAPSHOT: int = 1

enum Msg {
	HELLO,
	WELCOME,
	REJECT,
	DUEL_START,
	COUNTDOWN,
	CAST_REQ,
	CAST_REJECTED,
	CHANNEL_START,
	CHANNEL_INT,
	SPELL_CAST,
	PROJ_SPAWN,
	PROJ_POWER,
	PROJ_POP,
	PROJ_CLASH,
	HIT_EVENT,
	BACKFIRE,
	BURN_TICK,
	PHASE_CHANGE,
	FINAL_TICK,
	MATCH_END,
	EMOTE,
	REMATCH_READY,
	FORFEIT,
	SNAPSHOT,
	MAP_SELECT,  # appended (PS1 look): older builds have no schema for it and drop it in decode()
}

## Field types after the Msg id, per message (TYPE_FLOAT also accepts ints).
const SCHEMAS: Dictionary = {
	Msg.HELLO: [TYPE_INT, TYPE_STRING, TYPE_STRING],
	Msg.WELCOME: [TYPE_INT, TYPE_STRING, TYPE_BOOL],
	Msg.REJECT: [TYPE_STRING],
	Msg.DUEL_START: [TYPE_BOOL],
	Msg.COUNTDOWN: [TYPE_INT],
	Msg.CAST_REQ: [TYPE_STRING],
	Msg.CAST_REJECTED: [TYPE_INT, TYPE_STRING],
	Msg.CHANNEL_START: [TYPE_INT, TYPE_STRING, TYPE_FLOAT, TYPE_FLOAT, TYPE_BOOL],
	Msg.CHANNEL_INT: [TYPE_INT],
	Msg.SPELL_CAST: [TYPE_INT, TYPE_STRING, TYPE_FLOAT],
	Msg.PROJ_SPAWN: [TYPE_INT, TYPE_INT, TYPE_STRING, TYPE_FLOAT, TYPE_FLOAT],
	Msg.PROJ_POWER: [TYPE_INT, TYPE_FLOAT],
	Msg.PROJ_POP: [TYPE_INT, TYPE_VECTOR3, TYPE_COLOR, TYPE_INT],
	Msg.PROJ_CLASH: [TYPE_INT, TYPE_VECTOR3, TYPE_COLOR],
	## target, damage, reaction, spell id, perfect parry, blocked, shield broken, reactions, utility kept
	Msg.HIT_EVENT: [TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING, TYPE_BOOL, TYPE_BOOL, TYPE_BOOL, TYPE_ARRAY, TYPE_BOOL],
	Msg.BACKFIRE: [TYPE_INT],
	Msg.BURN_TICK: [TYPE_INT, TYPE_FLOAT],
	Msg.PHASE_CHANGE: [TYPE_INT, TYPE_FLOAT],
	Msg.FINAL_TICK: [TYPE_INT],
	## winner, reason, duration, stats [host side 0, host side 1]
	Msg.MATCH_END: [TYPE_INT, TYPE_STRING, TYPE_FLOAT, TYPE_ARRAY],
	Msg.EMOTE: [TYPE_STRING],
	Msg.REMATCH_READY: [],
	Msg.FORFEIT: [],
	## seq, phase, seconds left, wizard 0, wizard 1, projectiles [[id, t], ...]
	Msg.SNAPSHOT: [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_DICTIONARY, TYPE_DICTIONARY, TYPE_ARRAY],
	## Host -> client after WELCOME: the arena map id the host picked ("clearing" / "town").
	Msg.MAP_SELECT: [TYPE_STRING],
}

## Integer fields with a fixed range, per message: field index (1 = first
## field after the Msg id) -> [min, max]. Sides are 0..1, winners -1..1 (-1 =
## draw), phases a MatchTimer.Phase. Receivers index arrays with these, so an
## out-of-range value from a buggy or spoofed peer must never get through.
const SIDE: Array[int] = [0, 1]
const WINNER: Array[int] = [-1, 1]
const PHASE: Array[int] = [0, 5]  # MatchTimer.Phase.PRE_MATCH .. ENDED
const RANGES: Dictionary = {
	Msg.CAST_REJECTED: {1: SIDE},
	Msg.CHANNEL_START: {1: SIDE},
	Msg.CHANNEL_INT: {1: SIDE},
	Msg.SPELL_CAST: {1: SIDE},
	Msg.PROJ_SPAWN: {2: SIDE},
	Msg.PROJ_CLASH: {1: WINNER},
	Msg.HIT_EVENT: {1: SIDE},
	Msg.BACKFIRE: {1: SIDE},
	Msg.BURN_TICK: {1: SIDE},
	Msg.PHASE_CHANGE: {1: PHASE},
	Msg.MATCH_END: {1: WINNER},
	Msg.SNAPSHOT: {2: PHASE},
}

## Largest packet decode() will look at (a snapshot is well under 1 KB).
const MAX_PACKET_BYTES: int = 8192


static func encode(msg: Array) -> PackedByteArray:
	return var_to_bytes(msg)


## The message as an Array (msg[0] = Msg), or [] if malformed.
static func decode(data: PackedByteArray) -> Array:
	if data.is_empty() or data.size() > MAX_PACKET_BYTES:
		return []
	var v: Variant = bytes_to_var(data)
	if not (v is Array):
		return []
	var msg: Array = v
	return msg if is_valid(msg) else []


static func is_valid(msg: Array) -> bool:
	if msg.is_empty() or typeof(msg[0]) != TYPE_INT or not SCHEMAS.has(msg[0]):
		return false
	var schema: Array = SCHEMAS[msg[0]]
	if msg.size() != schema.size() + 1:
		return false
	for i: int in schema.size():
		var want: int = schema[i]
		var got: int = typeof(msg[i + 1])
		if got == want or (want == TYPE_FLOAT and got == TYPE_INT):
			continue
		return false
	var ranges: Dictionary = RANGES.get(msg[0], {})
	for i: int in ranges:
		var r: Array = ranges[i]
		var v: int = msg[i]
		if v < int(r[0]) or v > int(r[1]):
			return false
	return true


## Host side numbering <-> local numbering (the client is host side 1).
static func flip_side(side: int) -> int:
	return 1 - side


## -1 (draw) stays -1.
static func flip_winner(winner: int) -> int:
	return -1 if winner < 0 else 1 - winner


## [host side 0 stats, host side 1 stats] -> [local 0, local 1].
static func flip_stats(stats: Array) -> Array:
	if stats.size() != 2:
		return stats
	return [stats[1], stats[0]]


# --- Discovery (JSON over UDP) ---------------------------------------------------


static func beacon(host_name: String, port: int, overtime_any: bool) -> PackedByteArray:
	return (
		JSON
		. stringify(
			{
				"magic": DISCOVERY_MAGIC,
				"type": "beacon",
				"proto": PROTOCOL_VERSION,
				"port": port,
				"name": host_name.left(24),
				"version": str(ProjectSettings.get_setting("application/config/version", "")),
				"overtime_any": overtime_any,
			}
		)
		. to_utf8_buffer()
	)


static func probe() -> PackedByteArray:
	return JSON.stringify({"magic": DISCOVERY_MAGIC, "type": "probe", "proto": PROTOCOL_VERSION}).to_utf8_buffer()


## A discovery packet as a Dictionary with a valid magic and "type", or {}.
static func decode_discovery(data: PackedByteArray) -> Dictionary:
	if data.is_empty() or data.size() > 1024:
		return {}
	# JSON.new().parse(): no engine error log for junk (stray LAN traffic).
	var json := JSON.new()
	if json.parse(data.get_string_from_utf8()) != OK or not (json.data is Dictionary):
		return {}
	var d: Dictionary = json.data
	if d.get("magic") != DISCOVERY_MAGIC or not (d.get("type") is String):
		return {}
	return d
