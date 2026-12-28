## WebRtcTransport — WebRTC DataChannel transport for internet P2P.
##
## Uses WebRTCPeerConnection (from godot-webrtc-native GDExtension on Android;
## built-in on Web export). The host creates one DataChannel per client seat
## (star topology). Signaling is handled via SignalingClient over WebSocket.
##
## STUN/TURN endpoints are loaded from webrtc_config.gd (never hardcoded).
##
## Implementation status: IMPLEMENTED — NOT PHYSICALLY VERIFIED ON DEVICE.
## Requires: addons/webrtc/ GDExtension (godot-webrtc-native, ARM64 .so).
class_name WebRtcTransport
extends NetworkTransport

const CHANNEL_LABEL: String = "29cards"

## Per-seat WebRTC connections (host view) or single connection (client view).
## peer_id keys match NetworkSession seat numbers for the host;
## clients use peer_id=1 for the host connection.
var _connections: Dictionary = {}   # peer_id(int) → WebRTCPeerConnection
var _channels: Dictionary   = {}   # peer_id(int) → WebRTCDataChannel
var _channel_open: Dictionary = {}  # peer_id(int) → bool (last seen open)

var _signaling: SignalingClient = null
var _is_host: bool = false
var _ice_servers: Array = []
var local_seat_webrtc: int = -1

func _ready() -> void:
	transport_name    = "WebRTC (Internet P2P)"
	supports_internet = true
	supports_local    = false
	# WebRTCPeerConnection is built-in on Web; needs GDExtension on Android.
	is_available = ClassDB.class_exists("WebRTCPeerConnection")
	_ice_servers = WebRtcConfig.get_ice_servers()

func _process(_delta: float) -> void:
	# WebRTCDataChannel has no signals: poll connections and channels.
	for peer_id in _connections.keys():
		var conn: WebRTCPeerConnection = _connections[peer_id]
		conn.poll()
		var ch: WebRTCDataChannel = _channels.get(peer_id)
		if ch == null:
			continue
		var is_open: bool = ch.get_ready_state() == WebRTCDataChannel.STATE_OPEN
		var was_open: bool = bool(_channel_open.get(peer_id, false))
		if is_open and not was_open:
			_channel_open[peer_id] = true
			state = TransportState.CONNECTED
			peer_connected.emit(peer_id)
		while ch.get_available_packet_count() > 0:
			message_received.emit(peer_id, ch.get_packet())
		var failed: bool = conn.get_connection_state() == WebRTCPeerConnection.STATE_FAILED
		if was_open and (ch.get_ready_state() == WebRTCDataChannel.STATE_CLOSED or failed):
			_channel_open[peer_id] = false
			peer_disconnected.emit(peer_id)
			_drop_peer(peer_id)
		elif not was_open and failed:
			transport_error.emit("WebRTC: could not connect directly to %s. A TURN relay may be needed on this network." % ("the host" if not _is_host else "a player"))
			_drop_peer(peer_id)

func _drop_peer(peer_id: int) -> void:
	var conn: WebRTCPeerConnection = _connections.get(peer_id)
	if conn != null:
		conn.close()
	_connections.erase(peer_id)
	_channels.erase(peer_id)
	_channel_open.erase(peer_id)

# ── Host API ─────────────────────────────────────────────────────────────────
func start_host(session_id: String, options: Dictionary = {}) -> Error:
	if not is_available:
		transport_error.emit("WebRTC: WebRTCPeerConnection is not available. Install the GDExtension.")
		return ERR_UNAVAILABLE
	_is_host = true
	local_seat_webrtc = 0
	var server_url: String = options.get("signaling_url", WebRtcConfig.get_signaling_url())
	_signaling = SignalingClient.new()
	add_child(_signaling)
	_signaling.room_created.connect(_on_room_created)
	_signaling.peer_joined.connect(_on_remote_peer_joined_signaling)
	_signaling.sdp_received.connect(_on_sdp_received)
	_signaling.ice_received.connect(_on_ice_received)
	_signaling.peer_left.connect(_on_remote_peer_left_signaling)
	_signaling.signaling_error.connect(func(d: String) -> void: transport_error.emit(d))
	var err: Error = _signaling.connect_to_server(server_url)
	if err != OK:
		return err
	state = TransportState.HOSTING
	# Queued by the client until the WebSocket is open.
	_signaling.request_create_room()
	return OK

func stop_host() -> void:
	cleanup()

# ── Client API ───────────────────────────────────────────────────────────────
func join_room(room_info: Dictionary) -> Error:
	if not is_available:
		return ERR_UNAVAILABLE
	_is_host = false
	var server_url: String = str(room_info.get("signaling_url", WebRtcConfig.get_signaling_url()))
	var code: String = str(room_info.get("room_code", "")).strip_edges().to_upper()
	if code.is_empty():
		return ERR_INVALID_PARAMETER
	_signaling = SignalingClient.new()
	add_child(_signaling)
	_signaling.room_joined.connect(_on_room_joined)
	_signaling.peer_joined.connect(_on_remote_peer_joined_signaling)
	_signaling.sdp_received.connect(_on_sdp_received)
	_signaling.ice_received.connect(_on_ice_received)
	_signaling.room_full.connect(func() -> void: transport_error.emit("Room %s is full." % code))
	_signaling.room_not_found.connect(func() -> void: transport_error.emit("Room %s was not found. Check the code." % code))
	_signaling.signaling_error.connect(func(d: String) -> void: transport_error.emit(d))
	var err: Error = _signaling.connect_to_server(server_url)
	if err != OK:
		return err
	state = TransportState.CONNECTING
	_signaling.request_join_room(code)
	return OK

# ── Sending ──────────────────────────────────────────────────────────────────
func send_to_peer(peer_id: int, raw: PackedByteArray) -> void:
	var ch: WebRTCDataChannel = _channels.get(peer_id)
	if ch == null or ch.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return
	ch.put_packet(raw)

func broadcast(raw: PackedByteArray) -> void:
	for peer_id in _channels.keys():
		send_to_peer(int(peer_id), raw)

# ── Signaling callbacks ───────────────────────────────────────────────────────
func _on_room_created(room_code: String) -> void:
	# Notify the lobby UI so it can display the room code.
	room_discovered.emit({
		"transport":   "webrtc",
		"room_code":   room_code,
		"host":        true,
	})
	transport_ready.emit()

func _on_remote_peer_left_signaling(seat: int) -> void:
	# A player who never finished connecting left the room.
	if _is_host and _connections.has(seat) and not bool(_channel_open.get(seat, false)):
		_drop_peer(seat)

func _on_room_joined(room_code: String, seat: int) -> void:
	local_seat_webrtc = seat
	# Wait for the host (seat 0) to send us an SDP offer.
	# Host connection will be mapped to peer_id = 1 for uniform send_to_peer(1, ...) routing.

func _on_remote_peer_joined_signaling(seat: int) -> void:
	if _is_host and seat > 0:
		# Host creates the offer for each new client seat.
		_create_peer_connection(seat, true, seat)

func _on_sdp_received(from_seat: int, sdp_type: String, sdp: String) -> void:
	var peer_key: int = from_seat if _is_host else 1
	var conn: WebRTCPeerConnection = _connections.get(peer_key)
	if conn == null:
		if not _is_host:
			# Client received an offer from host (from_seat == 0).
			_create_peer_connection(peer_key, false, from_seat)
			conn = _connections.get(peer_key)
	if conn == null:
		return
	conn.set_remote_description(sdp_type, sdp)
	if sdp_type == "offer":
		conn.create_answer()

func _on_ice_received(from_seat: int, candidate: String, sdp_mid: String, sdp_mline_index: int) -> void:
	var peer_key: int = from_seat if _is_host else 1
	var conn: WebRTCPeerConnection = _connections.get(peer_key)
	if conn != null:
		conn.add_ice_candidate(sdp_mid, sdp_mline_index, candidate)

# ── WebRTC peer connection factory ────────────────────────────────────────────
func _create_peer_connection(peer_id: int, make_offer: bool, remote_sig_seat: int = -1) -> void:
	var target_sig_seat: int = remote_sig_seat if remote_sig_seat >= 0 else (peer_id if _is_host else 0)
	var conn := WebRTCPeerConnection.new()
	var cfg: Dictionary = {"iceServers": _ice_servers}
	conn.initialize(cfg)
	conn.session_description_created.connect(func(sdp_type: String, sdp: String) -> void:
		conn.set_local_description(sdp_type, sdp)
		_signaling.send_sdp(target_sig_seat, sdp_type, sdp)
	)
	conn.ice_candidate_created.connect(func(media: String, index: int, name: String) -> void:
		_signaling.send_ice(target_sig_seat, name, media, index)
	)
	var ch: WebRTCDataChannel = conn.create_data_channel(CHANNEL_LABEL, {"ordered": true, "negotiated": true, "id": 1})
	ch.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
	_connections[peer_id] = conn
	_channels[peer_id] = ch
	_channel_open[peer_id] = false
	# Opening, packets and closing are polled in _process.
	if make_offer:
		conn.create_offer()

func cleanup() -> void:
	for conn in _connections.values():
		conn.close()
	_connections.clear()
	_channels.clear()
	_channel_open.clear()
	if _signaling != null:
		_signaling.disconnect_from_server()
		_signaling.queue_free()
		_signaling = null
	state = TransportState.IDLE
