## NetworkTransport — abstract base class for all physical transports.
## Concrete implementations: EnetTransport, WebRtcTransport,
##   HotspotTransport, WifiDirectTransport, NearbyConnectionsTransport.
##
## The game layer (MultiplayerManager) talks only to this interface and
## never to transport internals. The gameplay protocol is identical across
## all transports.
class_name NetworkTransport
extends Node

# ── Signals emitted by every transport ──────────────────────────────────────
## Fired when this transport has gone to a "ready to use" state.
signal transport_ready()
## A remote peer appeared (peer_id is transport-local).
signal peer_connected(peer_id: int)
## A remote peer disappeared.
signal peer_disconnected(peer_id: int)
## A raw byte payload arrived from peer_id.
signal message_received(peer_id: int, raw: PackedByteArray)
## Something went wrong; human-readable description.
signal transport_error(description: String)
## A LAN/local room was discovered (passes the room_info dict broadcast by host).
signal room_discovered(room_info: Dictionary)

# ── Capability flags (override in subclasses) ────────────────────────────────
## Human-readable name shown in the connection selector.
var transport_name: String = "AbstractTransport"
## True if this transport can reach the internet.
var supports_internet: bool = false
## True if this transport works without internet (LAN / BT / Direct).
var supports_local: bool = false
## True if the platform supports this transport at all.
var is_available: bool = false

# ── State ─────────────────────────────────────────────────────────────────────
enum TransportState { IDLE, HOSTING, DISCOVERING, CONNECTING, CONNECTED, ERROR }
var state: TransportState = TransportState.IDLE

## Sequence counter for outgoing messages; monotonically increasing per session.
var _seq: int = 0

# ── Lifecycle ─────────────────────────────────────────────────────────────────
## Called once when the transport is selected. Override to initialise resources.
func initialise() -> void:
	pass

## Release all resources. Must be idempotent.
func cleanup() -> void:
	state = TransportState.IDLE

# ── Host API ──────────────────────────────────────────────────────────────────
## Start accepting connections. Returns OK or an error code.
func start_host(session_id: String, _options: Dictionary = {}) -> Error:
	push_error("%s: start_host() not implemented." % transport_name)
	return ERR_METHOD_NOT_FOUND

## Stop hosting and disconnect all clients.
func stop_host() -> void:
	push_error("%s: stop_host() not implemented." % transport_name)

# ── Client API ────────────────────────────────────────────────────────────────
## Begin discovering nearby rooms (LAN beacon, Bluetooth LE, etc.).
func start_discovery() -> void:
	push_error("%s: start_discovery() not implemented." % transport_name)

func stop_discovery() -> void:
	pass

## Connect to a specific room. `room_info` is the dict from room_discovered.
func join_room(room_info: Dictionary) -> Error:
	push_error("%s: join_room() not implemented." % transport_name)
	return ERR_METHOD_NOT_FOUND

## Disconnect from the host.
func disconnect_from_host() -> void:
	push_error("%s: disconnect_from_host() not implemented." % transport_name)

# ── Sending ───────────────────────────────────────────────────────────────────
## Send raw bytes to a specific peer (transport-local peer_id). Reliable ordered.
func send_to_peer(peer_id: int, raw: PackedByteArray) -> void:
	push_error("%s: send_to_peer() not implemented. peer=%d bytes=%d" % [transport_name, peer_id, raw.size()])

## Broadcast raw bytes to every connected peer.
func broadcast(raw: PackedByteArray) -> void:
	push_error("%s: broadcast() not implemented." % transport_name)

# ── Helpers available to subclasses ──────────────────────────────────────────
## Returns the next sequence number.
func _next_seq() -> int:
	_seq += 1
	return _seq

## Convenience: build, serialise, and send a protocol envelope to one peer.
func send_envelope(peer_id: int, msg_type: NetworkProtocol.MsgType,
		sender_seat: int, payload: Dictionary,
		match_id: String = "", session_id: String = "") -> void:
	var env := NetworkProtocol.build(msg_type, sender_seat, payload, match_id, session_id, _next_seq())
	send_to_peer(peer_id, NetworkProtocol.serialise(env))

## Convenience: build, serialise, and broadcast a protocol envelope.
func broadcast_envelope(msg_type: NetworkProtocol.MsgType,
		sender_seat: int, payload: Dictionary,
		match_id: String = "", session_id: String = "") -> void:
	var env := NetworkProtocol.build(msg_type, sender_seat, payload, match_id, session_id, _next_seq())
	broadcast(NetworkProtocol.serialise(env))
