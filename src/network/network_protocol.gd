## NetworkProtocol — versioned message envelope definition and helpers.
## All transports exchange the same message envelope format.
## Never embed raw GameState authoritative dicts — only build_player_view() output.
class_name NetworkProtocol
extends RefCounted

const PROTOCOL_VERSION: int = 1
const MAGIC: String = "29CARDS"

## ── Message types ───────────────────────────────────────────────────────────
enum MsgType {
	# Session setup
	JOIN_REQUEST       = 10,
	JOIN_ACCEPTED      = 11,
	JOIN_REJECTED      = 12,
	SEAT_ASSIGNMENT    = 13,
	SESSION_HANDSHAKE  = 14,
	PLAYER_READY       = 15,
	MATCH_START        = 16,

	# Gameplay
	ACTION_REQUEST     = 20,  # client → host
	ACTION_ACCEPTED    = 21,  # host → all  (broadcast)
	ACTION_REJECTED    = 22,  # host → sender

	# State updates (host → specific client)
	PRIVATE_STATE_UPDATE = 30,
	PUBLIC_STATE_UPDATE  = 31,

	# Host migration
	MIGRATION_NOTICE     = 40,
	MIGRATION_SHARE      = 41,
	MIGRATION_COMPLETE   = 42,

	# Session control
	HEARTBEAT            = 50,
	ACK                  = 51,
	DISCONNECT_NOTICE    = 52,
	RECONNECT_REQUEST    = 53,
	RECONNECT_ACCEPTED   = 54,
	RECONNECT_REJECTED   = 55,

	# Signaling (WebRTC only, over WebSocket)
	SIG_ROOM_CREATE      = 60,
	SIG_ROOM_CREATED     = 61,
	SIG_ROOM_JOIN        = 62,
	SIG_ROOM_JOINED      = 63,
	SIG_ROOM_FULL        = 64,
	SIG_ROOM_NOT_FOUND   = 65,
	SIG_SDP_OFFER        = 66,
	SIG_SDP_ANSWER       = 67,
	SIG_ICE_CANDIDATE    = 68,
	SIG_PEER_JOINED      = 69,
	SIG_PEER_LEFT        = 70,
}

## ── Envelope builder ────────────────────────────────────────────────────────
## Returns a Dictionary ready for JSON serialisation.
static func build(msg_type: MsgType, sender_seat: int, payload: Dictionary,
		match_id: String = "", session_id: String = "", seq: int = 0) -> Dictionary:
	return {
		"v":          PROTOCOL_VERSION,
		"magic":      MAGIC,
		"type":       int(msg_type),
		"match_id":   match_id,
		"session_id": session_id,
		"sender":     sender_seat,
		"seq":        seq,
		"ts":         int(Time.get_ticks_msec()),
		"payload":    payload,
	}

## Serialise envelope to UTF-8 bytes.
static func serialise(envelope: Dictionary) -> PackedByteArray:
	return JSON.stringify(envelope).to_utf8_buffer()

## Parse bytes; returns null on parse failure.
static func parse(raw: PackedByteArray) -> Variant:
	var text: String = raw.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	if parsed.get("magic", "") != MAGIC:
		return null
	if int(parsed.get("v", 0)) != PROTOCOL_VERSION:
		return null
	return parsed

## Validate that a parsed envelope has all mandatory top-level keys.
static func is_valid(envelope: Variant) -> bool:
	if typeof(envelope) != TYPE_DICTIONARY:
		return false
	for key in ["v", "magic", "type", "sender", "seq", "payload"]:
		if not envelope.has(key):
			return false
	return true

## Convenience: extract typed payload field with a default.
static func payload_get(envelope: Dictionary, key: String, default: Variant = null) -> Variant:
	var p: Variant = envelope.get("payload", {})
	if typeof(p) != TYPE_DICTIONARY:
		return default
	return p.get(key, default)
