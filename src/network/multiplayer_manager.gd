## MultiplayerManager — authoritative game-session manager.
##
## M2 additions (all behind the transport abstraction):
##   - host_room_with_transport() / join_room_with_transport()
##   - Per-seat private state distribution over any transport.
##   - JOIN_REQUEST / SEAT_ASSIGNMENT / SESSION_HANDSHAKE handshake.
##   - Reconnection handshake (RECONNECT_REQUEST / RECONNECT_ACCEPTED).
##   - Incoming ACTION_REQUEST from remote clients.
##   - Host migration (trigger_host_migration unchanged but wired to session).
##
## The offline solo path (start_solo_ai_match) is COMPLETELY UNCHANGED.
## The old host_multiplayer_room / join_multiplayer_room stubs are preserved for
## backward compatibility with AppShell but now delegate to the transport layer.
extends Node

signal player_view_updated(player_view: Dictionary)
signal action_rejected(error_code: String)
signal host_migration_started(new_host_seat: int)
signal host_migration_completed(new_host_seat: int)
signal seat_connection_changed(seat: int, is_connected_human: bool)
## Emitted on host: a room code / QR data the UI should display.
signal room_ready(info: Dictionary)
## Emitted on any device when a room is discovered (LAN, Wi-Fi Direct, Nearby, WebRTC).
signal room_discovered(info: Dictionary)
## Emitted on client: successfully assigned a seat and ready to play.
signal joined_room(seat: int)
## Emitted on any device: transport-level connectivity error.
signal connection_error(description: String)
## Emitted on host & clients whenever lobby seats, mode, or ready states change.
signal lobby_updated(lobby_snapshot: Dictionary)

const GAME_PORT: int = 29030
const NON_TRICK_GRACE_SEC: float = 5.0
const AI_THINK_DELAY_SEC: float = 0.55
const UI_TRICK_COLLECTION_MAX_WAIT_SEC: float = 2.5

var is_offline_solo: bool = true
var is_authoritative_host: bool = true
var local_seat: int = 0
var ai_difficulty: int = AIController.Difficulty.STANDARD
var active_host_seat: int = 0

# Host-Only Authoritative State
var authoritative_state: GameState = null
var _processed_action_tokens: Dictionary = {}  # token → state_revision
# Legacy peer maps (kept so existing RPC stubs compile; not used in M2 flow).
var _seat_to_peer_id: Dictionary = {0: 1}
var _peer_id_to_seat: Dictionary = {1: 0}
var _seat_reconnect_tokens: Dictionary = {}
var _disconnect_grace_timers: Dictionary = {}  # seat → remaining_seconds

# Client-Side Cached State & Migration Shares
var latest_player_view: Dictionary = {}
var _cached_encrypted_envelope: Dictionary = {}
var _cached_my_key_share: Dictionary = {}
var _migration_collected_shares: Array[Dictionary] = []
var _ai_turn_cooldown: float = 0.0
var ui_trick_collection_busy: bool = false
var _ui_trick_collection_elapsed: float = 0.0

# M2: transport abstraction
var _transport: NetworkTransport = null       # active transport (null in solo)
var _session: NetworkSession = null           # host-only session bookkeeping
var _hosted_room_code: String = ""            # room code reported by the hosting transport
var _reconnect_token: String = ""             # client-side token for my seat
var latest_lobby_snapshot: Dictionary = {}    # cached lobby state for host & clients

# ── Trick-collection busy flag ────────────────────────────────────────────────
func set_trick_collection_busy(busy: bool) -> void:
	ui_trick_collection_busy = busy
	_ui_trick_collection_elapsed = 0.0
	if busy:
		_ai_turn_cooldown = 0.0

# ══════════════════════════════════════════════════════════════════════════════
# SOLO (unchanged)
# ══════════════════════════════════════════════════════════════════════════════
func start_solo_ai_match(difficulty: int, resume_saved: bool = false) -> void:
	is_offline_solo = true
	is_authoritative_host = true
	local_seat = 0
	active_host_seat = 0
	ai_difficulty = difficulty
	_cleanup_transport()

	if resume_saved and SaveManager.has_valid_solo_save():
		authoritative_state = SaveManager.load_solo_save()
		PlayerProfile.initialize_match_ai_profiles(authoritative_state.match_seed)
	else:
		authoritative_state = GameState.new()
		authoritative_state.session_id = "SOLO_%d" % Time.get_unix_time_from_system()
		authoritative_state.match_seed = int(Time.get_unix_time_from_system())
		authoritative_state.seat_is_ai = [false, true, true, true]
		PlayerProfile.initialize_match_ai_profiles(authoritative_state.match_seed)
		var dealer_rng := RandomNumberGenerator.new()
		dealer_rng.seed = authoritative_state.match_seed ^ 0x29A11
		var initial_dealer: int = dealer_rng.randi_range(0, 3)
		RulesEngine.start_new_hand(authoritative_state, initial_dealer, authoritative_state.match_seed)

	_ai_turn_cooldown = 0.0
	ui_trick_collection_busy = false
	_ui_trick_collection_elapsed = 0.0
	_broadcast_state_from_host()

# ══════════════════════════════════════════════════════════════════════════════
# MULTIPLAYER — Transport-agnostic API (M2)
# ══════════════════════════════════════════════════════════════════════════════

## Select and start a transport then host a room.
## transport_type: "enet" | "hotspot" | "wifi_direct" | "nearby" | "webrtc"
## options: passed through to transport.start_host() (e.g. signaling_url for WebRTC).
func host_room_with_transport(transport_type: String, options: Dictionary = {}) -> Error:
	var t: NetworkTransport = _create_transport(transport_type)
	if t == null:
		connection_error.emit("Unknown transport: %s" % transport_type)
		return ERR_INVALID_PARAMETER

	# Attach first: _attach_transport() tears down any previous transport and
	# clears _session, so the new session must be created afterwards.
	_attach_transport(t)

	is_offline_solo = false
	is_authoritative_host = true
	local_seat = 0
	active_host_seat = 0

	authoritative_state = GameState.new()
	authoritative_state.session_id = "MP_%d" % randi()
	authoritative_state.match_seed = int(Time.get_unix_time_from_system())
	authoritative_state.seat_is_ai = [false, true, true, true]

	_session = NetworkSession.new()
	_session.session_id = authoritative_state.session_id
	_session.match_id   = "MATCH_%d" % randi()
	_session.seat_names[0] = PlayerProfile.display_name if PlayerProfile else "Host"
	var initial_mode: NetworkSession.LobbyMode = int(options.get("lobby_mode", NetworkSession.LobbyMode.FOUR_HUMAN)) as NetworkSession.LobbyMode
	_session.configure_lobby_mode(initial_mode)
	authoritative_state.seat_is_ai = _session.get_seat_is_ai_array()
	_broadcast_lobby_snapshot()

	var err: Error = t.start_host(authoritative_state.session_id, options)
	return err

## Select and start a transport then join an existing room.
## room_info: dict describing the room (host_ip for enet, room_code for webrtc, etc.)
func join_room_with_transport(transport_type: String, room_info: Dictionary) -> Error:
	var t: NetworkTransport = _create_transport(transport_type)
	if t == null:
		connection_error.emit("Unknown transport: %s" % transport_type)
		return ERR_INVALID_PARAMETER

	is_offline_solo = false
	is_authoritative_host = false

	_attach_transport(t)
	var err: Error = t.join_room(room_info)
	return err

## Legacy wrapper — kept for AppShell compatibility. Delegates to ENet transport.
func host_multiplayer_room() -> Error:
	return host_room_with_transport("enet")

## Legacy wrapper — kept for AppShell compatibility.
func join_multiplayer_room(host_ip: String, _reconnect_token_unused: String = "") -> Error:
	return join_room_with_transport("enet", {"host_ip": host_ip})

## Configure the lobby team arrangement before the match begins (host only).
func set_lobby_mode(mode: NetworkSession.LobbyMode) -> bool:
	if not is_authoritative_host or _session == null or authoritative_state == null:
		return false
	if authoritative_state.phase != GameState.Phase.WAITING_FOR_PLAYERS:
		return false
	if not _session.configure_lobby_mode(mode):
		return false
	authoritative_state.seat_is_ai = _session.get_seat_is_ai_array()
	# Notify any already-connected remote human of their updated seat & lobby state.
	_broadcast_lobby_snapshot()
	return true

## Toggle or set local player's ready state in the lobby.
func set_local_ready(ready: bool) -> void:
	if is_authoritative_host:
		if _session != null:
			_session.set_seat_ready(0, ready)
			_broadcast_lobby_snapshot()
	elif _transport != null:
		var sid: String = str(latest_player_view.get("session_id", ""))
		var env := NetworkProtocol.build(
			NetworkProtocol.MsgType.PLAYER_READY,
			local_seat,
			{"ready": ready},
			"", sid, _transport._next_seq()
		)
		_transport.send_to_peer(1, NetworkProtocol.serialise(env))

func can_start_multiplayer_match() -> bool:
	if not is_authoritative_host or _session == null or authoritative_state == null:
		return false
	return _session.can_start_match()

## Start the multiplayer match from the lobby (host only).
## Preserves all connected human seats; remaining seats are AI per lobby_mode.
func start_multiplayer_match(difficulty: int = AIController.Difficulty.STANDARD) -> bool:
	if not is_authoritative_host or authoritative_state == null:
		return false
	if _session != null and not _session.can_start_match():
		return false
	ai_difficulty = difficulty
	if _session != null:
		authoritative_state.seat_is_ai = _session.get_seat_is_ai_array()
	PlayerProfile.initialize_match_ai_profiles(authoritative_state.match_seed)
	var dealer_rng := RandomNumberGenerator.new()
	dealer_rng.seed = authoritative_state.match_seed ^ 0x29A11
	var initial_dealer: int = dealer_rng.randi_range(0, 3)
	RulesEngine.start_new_hand(authoritative_state, initial_dealer, authoritative_state.match_seed)
	_ai_turn_cooldown = 0.0
	ui_trick_collection_busy = false
	_ui_trick_collection_elapsed = 0.0
	_broadcast_state_from_host()
	return true

## Begin discovering rooms on the chosen transport ("enet", "wifi_direct", "nearby").
func start_room_discovery(transport_type: String) -> void:
	var t: NetworkTransport = _create_transport(transport_type)
	if t == null:
		connection_error.emit("Unknown transport: %s" % transport_type)
		return
	_attach_transport(t)
	t.start_discovery()

func stop_room_discovery() -> void:
	if _transport != null:
		_transport.stop_discovery()

func leave_multiplayer_room() -> void:
	_cleanup_transport()
	is_offline_solo = true
	is_authoritative_host = true
	local_seat = 0
	active_host_seat = 0
	authoritative_state = null

## Returns descriptor list for all 5 M2 transports so the UI can show availability
## and clear instructions when a transport is unavailable on the current device.
func get_transport_availability() -> Array[Dictionary]:
	var webrtc_ok: bool = ClassDB.class_exists("WebRTCPeerConnection")
	# Without the native LocalHotspot plugin the transport still works: the host
	# turns on the phone's personal hotspot and the others join it over Wi-Fi.
	var hotspot_ok: bool = true
	var hotspot_native: bool = Engine.has_singleton("LocalHotspot")
	var wifidirect_ok: bool = Engine.has_singleton("WifiDirect")
	var nearby_ok: bool = Engine.has_singleton("NearbyConnections")
	return [
		{
			"id": "enet",
			"name": "Local Wi-Fi / LAN",
			"available": true,
			"supports_internet": false,
			"supports_local": true,
			"note": "Connect all phones to the same Wi-Fi router or personal hotspot."
		},
		{
			"id": "webrtc",
			"name": "Internet P2P (WebRTC)",
			"available": webrtc_ok,
			"supports_internet": true,
			"supports_local": false,
			"note": "Play over the internet with a 6-character room code." if webrtc_ok else "WebRTC library is not available on this device."
		},
		{
			"id": "hotspot",
			"name": "Mobile Hotspot",
			"available": hotspot_ok,
			"supports_internet": false,
			"supports_local": true,
			"note": "Creates a local-only hotspot (Android 8+) or uses your phone's personal hotspot." if hotspot_native else "Host: turn on your phone's personal hotspot. Others join that Wi-Fi, then tap Scan or enter the host IP."
		},
		{
			"id": "wifi_direct",
			"name": "Wi-Fi Direct",
			"available": wifidirect_ok,
			"supports_internet": false,
			"supports_local": true,
			"note": "Direct peer-to-peer Wi-Fi without a router." if wifidirect_ok else "Available on Android with the WifiDirect plugin installed."
		},
		{
			"id": "nearby",
			"name": "Nearby Connections",
			"available": nearby_ok,
			"supports_internet": false,
			"supports_local": true,
			"note": "Uses Bluetooth / BLE / Wi-Fi Direct automatically." if nearby_ok else "Available on Android with Google Play Services & NearbyConnections plugin."
		},
	]

## Returns human/AI status per seat for the lobby UI.
func get_lobby_seat_summary() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in range(4):
		var status_str: String = "AI"
		if _session != null:
			match _session.seat_status[s]:
				NetworkSession.SeatStatus.HUMAN:
					status_str = "HUMAN"
				NetworkSession.SeatStatus.SUSPENDED:
					status_str = "RECONNECTING"
				NetworkSession.SeatStatus.EMPTY:
					status_str = "AI (OPEN)"
		elif s == 0:
			status_str = "HOST"
		out.append({"seat": s, "status": status_str})
	return out

# ── Transport factory ─────────────────────────────────────────────────────────
func _create_transport(transport_type: String) -> NetworkTransport:
	var t: NetworkTransport
	match transport_type:
		"enet":
			t = EnetTransport.new()
		"hotspot":
			t = HotspotTransport.new()
		"wifi_direct":
			t = WifiDirectTransport.new()
		"nearby":
			t = NearbyConnectionsTransport.new()
		"webrtc":
			t = WebRtcTransport.new()
		_:
			return null
	# Network messages find this node by its path, which must be the same on
	# every phone. An unnamed node gets a made-up name from a counter, which
	# differs when the guest scanned first (an extra transport) — then every
	# message failed with "Requested node was not found". Free the name first.
	if _transport != null:
		_transport.name = "ClosingTransport%d" % randi()
	t.name = "Transport"
	add_child(t)
	return t

func _attach_transport(t: NetworkTransport) -> void:
	_cleanup_transport()
	_transport = t
	t.peer_connected.connect(_on_transport_peer_connected)
	t.peer_disconnected.connect(_on_transport_peer_disconnected)
	t.message_received.connect(_on_transport_message_received)
	t.transport_error.connect(func(d: String) -> void: connection_error.emit(d))
	t.transport_ready.connect(_on_transport_ready)
	t.room_discovered.connect(func(info: Dictionary) -> void:
		# Transports report their own hosted room (e.g. a WebRTC room code)
		# through room_discovered with host=true; only that is a "room ready".
		if bool(info.get("host", false)):
			_hosted_room_code = str(info.get("room_code", ""))
			room_ready.emit(info)
		room_discovered.emit(info)
	)

func _cleanup_transport() -> void:
	if _transport != null:
		if _transport.peer_connected.is_connected(_on_transport_peer_connected):
			_transport.peer_connected.disconnect(_on_transport_peer_connected)
		if _transport.peer_disconnected.is_connected(_on_transport_peer_disconnected):
			_transport.peer_disconnected.disconnect(_on_transport_peer_disconnected)
		if _transport.message_received.is_connected(_on_transport_message_received):
			_transport.message_received.disconnect(_on_transport_message_received)
		_transport.cleanup()
		if _transport.name == "Transport":
			_transport.name = "ClosingTransport%d" % randi()
		_transport.queue_free()
		_transport = null
	_session = null
	_hosted_room_code = ""

# ══════════════════════════════════════════════════════════════════════════════
# TRANSPORT SIGNAL HANDLERS
# ══════════════════════════════════════════════════════════════════════════════

func _on_transport_ready() -> void:
	if is_authoritative_host:
		# Emit room_ready with whichever info the transport provides.
		var info: Dictionary = {
			"session_id": authoritative_state.session_id,
			"match_id":   _session.match_id if _session else "",
		}
		if not _hosted_room_code.is_empty():
			info["room_code"] = _hosted_room_code
		elif _transport is HotspotTransport and not (_transport as HotspotTransport).hotspot_ssid.is_empty():
			var hs: HotspotTransport = _transport as HotspotTransport
			info["hotspot_ssid"] = hs.hotspot_ssid
			info["hotspot_passphrase"] = hs.hotspot_passphrase
			var hs_ip: String = hs.get_hotspot_address()
			if not hs_ip.is_empty():
				info["host_ip"] = hs_ip
		elif _transport is WifiDirectTransport:
			info["room_name"] = "Wi-Fi Direct table open. Players: tap Scan Nearby, then Join."
		elif _transport is NearbyConnectionsTransport:
			info["room_name"] = "Nearby table open. Players: tap Scan Nearby, then Join."
		elif _transport is EnetTransport:
			# LAN / hotspot: players may need to type the host's address when
			# broadcast discovery is blocked by the router or phone.
			var ips: Array[String] = get_local_lan_ips()
			if not ips.is_empty():
				info["host_ip"] = ips[0]
		room_ready.emit(info)

## Private IPv4 addresses of this device (Wi-Fi / hotspot interfaces first).
func get_local_lan_ips() -> Array[String]:
	var preferred: Array[String] = []
	var others: Array[String] = []
	for addr in IP.get_local_addresses():
		var a: String = str(addr)
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		var parts: PackedStringArray = a.split(".")
		if parts.size() != 4:
			continue
		var second: int = int(parts[1])
		if a.begins_with("192.168.") or a.begins_with("10.") or (a.begins_with("172.") and second >= 16 and second <= 31):
			preferred.append(a)
		else:
			others.append(a)
	return preferred if not preferred.is_empty() else others

func _on_transport_peer_connected(peer_id: int) -> void:
	if is_authoritative_host:
		# Host waits for the client's JOIN_REQUEST message; nothing to do yet.
		pass
	else:
		# Only the host (peer 1) matters: other guests can also appear here,
		# and greeting them as the host made the host seat one guest twice.
		if peer_id != 1:
			return
		# As a client, send JOIN_REQUEST immediately.
		var payload: Dictionary = {
			"display_name": PlayerProfile.display_name if PlayerProfile else "Player",
			"protocol_version": NetworkProtocol.PROTOCOL_VERSION,
		}
		if not _reconnect_token.is_empty():
			payload["reconnect_token"] = _reconnect_token

		var env := NetworkProtocol.build(
			NetworkProtocol.MsgType.JOIN_REQUEST,
			-1, payload,
			"", ""
		)
		_transport.send_to_peer(peer_id, NetworkProtocol.serialise(env))

func _on_transport_peer_disconnected(peer_id: int) -> void:
	if is_authoritative_host and _session != null:
		if authoritative_state != null and authoritative_state.phase == GameState.Phase.WAITING_FOR_PLAYERS:
			var released_seat: int = _session.release_pre_match_seat(peer_id)
			if released_seat >= 0:
				authoritative_state.seat_is_ai[released_seat] = false
				seat_connection_changed.emit(released_seat, false)
				_broadcast_lobby_snapshot()
		else:
			var seat: int = _session.get_seat_for_peer(peer_id)
			if seat >= 0:
				_session.peer_to_seat.erase(peer_id)
				_session.seat_to_peer.erase(seat)
				handle_player_disconnect(seat)
	else:
		# Client: lost connection to host.
		connection_error.emit("Lost connection to host.")

func _on_transport_message_received(peer_id: int, raw: PackedByteArray) -> void:
	var env: Variant = NetworkProtocol.parse(raw)
	if env == null or not NetworkProtocol.is_valid(env):
		return

	# Reject duplicate/out-of-order messages (host only; clients trust host).
	if is_authoritative_host and _session != null:
		var seq: int = int(env.get("seq", 0))
		if not _session.accept_seq(peer_id, seq):
			return  # duplicate; drop silently

	var t: int = int(env.get("type", -1))

	# ── Host receives from clients ──
	if is_authoritative_host:
		match t:
			int(NetworkProtocol.MsgType.JOIN_REQUEST):
				_host_handle_join_request(peer_id, env)
			int(NetworkProtocol.MsgType.PLAYER_READY):
				_host_handle_player_ready(peer_id, env)
			int(NetworkProtocol.MsgType.ACTION_REQUEST):
				_host_handle_action_request(peer_id, env)
			int(NetworkProtocol.MsgType.RECONNECT_REQUEST):
				_host_handle_reconnect_request(peer_id, env)
			int(NetworkProtocol.MsgType.HEARTBEAT):
				_host_send_to_peer(peer_id, NetworkProtocol.MsgType.ACK, {}, local_seat)
			int(NetworkProtocol.MsgType.MIGRATION_SHARE):
				_host_handle_migration_share(peer_id, env)
		return

	# ── Client receives from host ──
	match t:
		int(NetworkProtocol.MsgType.JOIN_ACCEPTED):
			_client_handle_join_accepted(env)
		int(NetworkProtocol.MsgType.JOIN_REJECTED):
			connection_error.emit("Join rejected: %s" % NetworkProtocol.payload_get(env, "reason", "unknown"))
		int(NetworkProtocol.MsgType.SEAT_ASSIGNMENT):
			_client_handle_lobby_sync(env)
		int(NetworkProtocol.MsgType.PRIVATE_STATE_UPDATE):
			_client_handle_state_update(env)
		int(NetworkProtocol.MsgType.PUBLIC_STATE_UPDATE):
			_client_handle_state_update(env)
		int(NetworkProtocol.MsgType.ACTION_REJECTED):
			action_rejected.emit(str(NetworkProtocol.payload_get(env, "error_code", "ERR_REJECTED")))
		int(NetworkProtocol.MsgType.MIGRATION_NOTICE):
			_client_handle_migration_notice(env)
		int(NetworkProtocol.MsgType.RECONNECT_ACCEPTED):
			_client_handle_reconnect_accepted(env)
		int(NetworkProtocol.MsgType.RECONNECT_REJECTED):
			connection_error.emit("Reconnect rejected: %s" % NetworkProtocol.payload_get(env, "reason", "unknown"))

# ══════════════════════════════════════════════════════════════════════════════
# HOST-SIDE HANDLERS
# ══════════════════════════════════════════════════════════════════════════════

func _host_handle_join_request(peer_id: int, env: Dictionary) -> void:
	if _session == null or authoritative_state == null:
		return

	var payload: Dictionary = env.get("payload", {})

	# Check for reconnect token first.
	var rtoken: String = str(payload.get("reconnect_token", ""))
	if not rtoken.is_empty():
		# Try reconnect path.
		for seat in range(NetworkSession.MAX_SEATS):
			if _session.validate_reconnect_token(seat, rtoken):
				_session.mark_seat_reconnected(seat, peer_id)
				handle_player_reconnect(seat, peer_id)
				_host_send_to_peer(peer_id, NetworkProtocol.MsgType.JOIN_ACCEPTED, {
					"seat":            seat,
					"session_id":      authoritative_state.session_id,
					"reconnect_token": _session.get_reconnect_token(seat),
				}, 0)
				_send_private_state_to_seat(seat)
				return
		# Token not found — reject.
		_host_send_to_peer(peer_id, NetworkProtocol.MsgType.JOIN_REJECTED,
			{"reason": "ERR_INVALID_TOKEN"}, 0)
		return

	# Fresh join: assign seat.
	if _session.is_full():
		_host_send_to_peer(peer_id, NetworkProtocol.MsgType.JOIN_REJECTED,
			{"reason": "ERR_ROOM_FULL"}, 0)
		return

	var display_name: String = str(payload.get("display_name", ""))
	var seat: int = _session.assign_next_seat(peer_id, display_name)
	if seat < 0:
		_host_send_to_peer(peer_id, NetworkProtocol.MsgType.JOIN_REJECTED,
			{"reason": "ERR_ROOM_FULL"}, 0)
		return

	# Mark this seat as human in authoritative state.
	authoritative_state.seat_is_ai[seat] = false

	_host_send_to_peer(peer_id, NetworkProtocol.MsgType.JOIN_ACCEPTED, {
		"seat":            seat,
		"session_id":      authoritative_state.session_id,
		"match_id":        _session.match_id,
		"reconnect_token": _session.get_reconnect_token(seat),
		"lobby":           _session.build_lobby_snapshot(),
	}, 0)

	seat_connection_changed.emit(seat, true)
	joined_room.emit(seat)   # Host-side notification for the lobby UI.
	_broadcast_lobby_snapshot()

	# Only send gameplay state if the match has already started.
	if authoritative_state.phase != GameState.Phase.WAITING_FOR_PLAYERS:
		_send_private_state_to_seat(seat)

func _host_handle_player_ready(peer_id: int, env: Dictionary) -> void:
	if _session == null:
		return
	var seat: int = _session.get_seat_for_peer(peer_id)
	if seat < 0:
		return
	var ready: bool = bool(NetworkProtocol.payload_get(env, "ready", false))
	_session.set_seat_ready(seat, ready)
	_broadcast_lobby_snapshot()

func _broadcast_lobby_snapshot() -> void:
	if _session == null:
		return
	latest_lobby_snapshot = _session.build_lobby_snapshot()
	lobby_updated.emit(latest_lobby_snapshot)
	if _transport != null:
		for peer_id in _session.human_peer_ids():
			var assigned_seat: int = _session.get_seat_for_peer(peer_id)
			var payload: Dictionary = {
				"your_seat": assigned_seat,
				"lobby": latest_lobby_snapshot,
			}
			_host_send_to_peer(peer_id, NetworkProtocol.MsgType.SEAT_ASSIGNMENT, payload, 0)

func _host_handle_action_request(peer_id: int, env: Dictionary) -> void:
	if authoritative_state == null or _session == null:
		return
	var claimed_seat: int = int(env.get("sender", -1))
	if _session.get_seat_for_peer(peer_id) != claimed_seat:
		return  # peer claiming wrong seat; drop silently
	var envelope: Dictionary = {
		"session_id":       authoritative_state.session_id,
		"seat":             claimed_seat,
		"expected_revision": int(NetworkProtocol.payload_get(env, "expected_revision", -1)),
		"action_token":    str(NetworkProtocol.payload_get(env, "action_token", "")),
		"action":          NetworkProtocol.payload_get(env, "action", {}),
	}
	_process_authoritative_action_envelope(envelope)

func _host_handle_reconnect_request(peer_id: int, env: Dictionary) -> void:
	if _session == null:
		return
	var result: Dictionary = SessionRecovery.process_reconnect_request(
		_session, peer_id, env.get("payload", {}))
	if result["ok"]:
		var seat: int = result["seat"]
		handle_player_reconnect(seat, peer_id)
		_host_send_to_peer(peer_id, NetworkProtocol.MsgType.RECONNECT_ACCEPTED, {
			"seat": seat,
			"reconnect_token": _session.get_reconnect_token(seat),
		}, 0)
		_send_private_state_to_seat(seat)
	else:
		_host_send_to_peer(peer_id, NetworkProtocol.MsgType.RECONNECT_REJECTED,
			{"reason": result["error"]}, 0)

func _host_handle_migration_share(peer_id: int, env: Dictionary) -> void:
	var share: Dictionary = NetworkProtocol.payload_get(env, "key_share", {})
	_migration_collected_shares.append(share)

func _host_send_to_peer(peer_id: int, msg_type: NetworkProtocol.MsgType,
		payload: Dictionary, sender_seat: int) -> void:
	if _transport == null:
		return
	var sid: String = authoritative_state.session_id if authoritative_state else ""
	var mid: String = _session.match_id if _session else ""
	var env := NetworkProtocol.build(msg_type, sender_seat, payload, mid, sid,
		_transport._next_seq() if _transport else 0)
	_transport.send_to_peer(peer_id, NetworkProtocol.serialise(env))

func _send_private_state_to_seat(seat: int) -> void:
	if _session == null or authoritative_state == null or _transport == null:
		return
	var peer_id: int = _session.get_peer_for_seat(seat)
	if peer_id <= 1:   # peer_id 1 == host itself
		return
	var view: Dictionary = authoritative_state.build_player_view(seat)
	view["tram_available"] = RulesEngine.can_call_tram(authoritative_state, seat)

	# Build encrypted migration bundle for this client.
	var rep_bundle: Dictionary = CryptoStateReplicator.create_replicated_checkpoint(
		authoritative_state, active_host_seat)
	var share_for_seat: Dictionary = rep_bundle["seat_shares"].get(seat, {})

	_host_send_to_peer(peer_id, NetworkProtocol.MsgType.PRIVATE_STATE_UPDATE, {
		"view":              view,
		"encrypted_envelope": rep_bundle["envelope"],
		"key_share":         share_for_seat,
	}, 0)

# ══════════════════════════════════════════════════════════════════════════════
# CLIENT-SIDE HANDLERS
# ══════════════════════════════════════════════════════════════════════════════

func _client_handle_join_accepted(env: Dictionary) -> void:
	local_seat = int(NetworkProtocol.payload_get(env, "seat", 0))
	_reconnect_token = str(NetworkProtocol.payload_get(env, "reconnect_token", ""))
	var lobby: Variant = NetworkProtocol.payload_get(env, "lobby", null)
	if typeof(lobby) == TYPE_DICTIONARY:
		latest_lobby_snapshot = lobby
		lobby_updated.emit(latest_lobby_snapshot)
	joined_room.emit(local_seat)

func _client_handle_lobby_sync(env: Dictionary) -> void:
	var new_seat: int = int(NetworkProtocol.payload_get(env, "your_seat", local_seat))
	if new_seat >= 0:
		local_seat = new_seat
	var lobby: Variant = NetworkProtocol.payload_get(env, "lobby", null)
	if typeof(lobby) == TYPE_DICTIONARY:
		latest_lobby_snapshot = lobby
		lobby_updated.emit(latest_lobby_snapshot)

func _client_handle_state_update(env: Dictionary) -> void:
	var view: Variant = NetworkProtocol.payload_get(env, "view", null)
	if typeof(view) == TYPE_DICTIONARY:
		latest_player_view = view
		player_view_updated.emit(latest_player_view)
	# Cache encrypted envelope and key share for host migration.
	var ee: Variant = NetworkProtocol.payload_get(env, "encrypted_envelope", null)
	if typeof(ee) == TYPE_DICTIONARY:
		_cached_encrypted_envelope = ee
	var ks: Variant = NetworkProtocol.payload_get(env, "key_share", null)
	if typeof(ks) == TYPE_DICTIONARY:
		_cached_my_key_share = ks

func _client_handle_migration_notice(env: Dictionary) -> void:
	var new_host_seat: int = int(NetworkProtocol.payload_get(env, "new_host_seat", -1))
	host_migration_started.emit(new_host_seat)
	# Send key share to the new host.
	if _transport != null:
		# Find peer_id of new host — for ENet this is the network-level host;
		# for other transports route via whatever peer_id == new_host_seat.
		var payload: Dictionary = {"key_share": _cached_my_key_share}
		var sid: String = str(latest_player_view.get("session_id", ""))
		var env_out := NetworkProtocol.build(
			NetworkProtocol.MsgType.MIGRATION_SHARE, local_seat, payload, "", sid)
		_transport.broadcast(NetworkProtocol.serialise(env_out))

func _client_handle_reconnect_accepted(env: Dictionary) -> void:
	local_seat = int(NetworkProtocol.payload_get(env, "seat", local_seat))
	_reconnect_token = str(NetworkProtocol.payload_get(env, "reconnect_token", ""))

# ══════════════════════════════════════════════════════════════════════════════
# ACTION SUBMISSION
# ══════════════════════════════════════════════════════════════════════════════

func submit_local_action(action: Dictionary) -> void:
	var envelope: Dictionary = {
		"session_id":       latest_player_view.get("session_id", ""),
		"seat":             local_seat,
		"expected_revision": int(latest_player_view.get("state_revision", 0)),
		"action_token":    "%d_%d_%d" % [local_seat, Time.get_ticks_usec(), randi()],
		"action":          action
	}
	if is_authoritative_host:
		_process_authoritative_action_envelope(envelope)
	elif _transport != null:
		# Send ACTION_REQUEST over transport.
		var sid: String = str(latest_player_view.get("session_id", ""))
		var mid: String = str(latest_player_view.get("match_id", ""))
		var env_out := NetworkProtocol.build(
			NetworkProtocol.MsgType.ACTION_REQUEST, local_seat, {
				"expected_revision": envelope["expected_revision"],
				"action_token":      envelope["action_token"],
				"action":            envelope["action"],
			}, mid, sid, _transport._next_seq())
		# In ENet, peer_id 1 is the host server.
		_transport.send_to_peer(1, NetworkProtocol.serialise(env_out))
	else:
		# Legacy ENet RPC path (backward compat with old stubs).
		_rpc_submit_action.rpc_id(1, envelope)

# ══════════════════════════════════════════════════════════════════════════════
# PROCESS LOOP (unchanged logic, kept intact)
# ══════════════════════════════════════════════════════════════════════════════

func _process(delta: float) -> void:
	if not is_authoritative_host or authoritative_state == null:
		return

	# 1. Tick disconnect grace timers for non-trick phases
	var expired_seats: Array[int] = []
	for seat in _disconnect_grace_timers.keys():
		_disconnect_grace_timers[seat] -= delta
		if _disconnect_grace_timers[seat] <= 0.0:
			expired_seats.append(int(seat))
	for seat in expired_seats:
		_disconnect_grace_timers.erase(seat)
		authoritative_state.seat_is_ai[seat] = true
		if _session != null:
			_session.set_seat_ai(seat)
		_broadcast_state_from_host()

	# 2. Do not let the authoritative AI play ahead of the visual deal or
	# while the 4 played cards are still sitting on the table being collected.
	if authoritative_state.deal_animation_pending:
		_ai_turn_cooldown = 0.0
		return

	if ui_trick_collection_busy:
		_ui_trick_collection_elapsed += delta
		if _ui_trick_collection_elapsed < UI_TRICK_COLLECTION_MAX_WAIT_SEC:
			_ai_turn_cooldown = 0.0
			return
		ui_trick_collection_busy = false
		_ui_trick_collection_elapsed = 0.0

	# Pace AI auction/stake turns cleanly behind spoken announcements.
	if authoritative_state.phase in [
		GameState.Phase.BIDDING,
		GameState.Phase.DOUBLE_DECISION,
		GameState.Phase.REDOUBLE_DECISION
	] and AudioManager.is_voice_playing():
		_ai_turn_cooldown = minf(_ai_turn_cooldown, AI_THINK_DELAY_SEC - 0.22)
		return

	# 3. Drive AI turns
	if authoritative_state.phase in [
		GameState.Phase.BIDDING,
		GameState.Phase.SET_HIDDEN_TRUMP,
		GameState.Phase.DOUBLE_DECISION,
		GameState.Phase.REDOUBLE_DECISION,
		GameState.Phase.PAIR_DECISION,
		GameState.Phase.TRICK_PLAY
	]:
		var turn_seat: int = authoritative_state.current_turn_seat
		if authoritative_state.phase == GameState.Phase.REDOUBLE_DECISION:
			var declaring_team: int = GameState.get_team(authoritative_state.high_bidder_seat)
			var has_human_declaring_player: bool = false
			for candidate_seat in range(4):
				if GameState.get_team(candidate_seat) == declaring_team and not authoritative_state.seat_is_ai[candidate_seat] and not _disconnect_grace_timers.has(candidate_seat):
					has_human_declaring_player = true
					break
			if has_human_declaring_player:
				_ai_turn_cooldown = 0.0
				return
			turn_seat = authoritative_state.high_bidder_seat
		if authoritative_state.seat_is_ai[turn_seat] and not _disconnect_grace_timers.has(turn_seat):
			if authoritative_state.phase == GameState.Phase.TRICK_PLAY and RulesEngine.check_and_apply_automatic_trump_reveal(authoritative_state):
				_broadcast_state_from_host()
				_ai_turn_cooldown = 0.15
				return
			_ai_turn_cooldown += delta
			if _ai_turn_cooldown >= AI_THINK_DELAY_SEC:
				_ai_turn_cooldown = 0.0
				var ai_view: Dictionary = authoritative_state.build_player_view(turn_seat)
				ai_view["tram_available"] = RulesEngine.can_call_tram(authoritative_state, turn_seat)
				var ai_action: Dictionary = AIController.choose_action(ai_view, ai_difficulty)
				if ai_action.get("type", "NONE") != "NONE":
					var res: Dictionary = RulesEngine.apply_action(authoritative_state, turn_seat, ai_action)
					if res.get("ok", false):
						_broadcast_state_from_host()

## The table calls this only after its complete clockwise deal queue has
## finished. Only the authoritative host may clear the game-state deal barrier.
func notify_local_deal_animation_completed() -> void:
	if not is_authoritative_host or authoritative_state == null:
		return
	if not authoritative_state.deal_animation_pending:
		return
	var completion: Dictionary = RulesEngine.complete_deal_animation(authoritative_state)
	if not bool(completion.get("ok", false)):
		push_warning("Deal animation completion was rejected: %s" % str(completion))
		return
	_broadcast_state_from_host()


func _reject_action(seat: int, error_code: String) -> void:
	if seat == local_seat:
		action_rejected.emit(error_code)
	elif _session != null and _transport != null:
		var peer_id: int = _session.get_peer_for_seat(seat)
		if peer_id > 1:
			_host_send_to_peer(peer_id, NetworkProtocol.MsgType.ACTION_REJECTED,
				{"error_code": error_code}, 0)

func _process_authoritative_action_envelope(envelope: Dictionary) -> void:
	if authoritative_state == null:
		return

	var seat: int = int(envelope.get("seat", -1))
	var token: String = str(envelope.get("action_token", ""))
	if token.is_empty() or _processed_action_tokens.has(token):
		_reject_action(seat, "ERR_DUPLICATE_OR_MISSING_TOKEN")
		return

	if str(envelope.get("session_id", "")) != authoritative_state.session_id:
		_reject_action(seat, "ERR_SESSION_MISMATCH")
		return

	var expected_rev: int = int(envelope.get("expected_revision", -1))
	if expected_rev != authoritative_state.state_revision:
		_reject_action(seat, "ERR_STALE_REVISION")
		return

	if seat < 0 or seat >= 4 or authoritative_state.seat_is_ai[seat]:
		_reject_action(seat, "ERR_SEAT_UNDER_AI_CONTROL")
		return

	var res: Dictionary = RulesEngine.apply_action(authoritative_state, seat, envelope.get("action", {}))
	if not res.get("ok", false):
		_reject_action(seat, str(res.get("error", "ERR_ACTION_REJECTED")))
		return

	_processed_action_tokens[token] = authoritative_state.state_revision
	if _processed_action_tokens.size() > 512:
		var cutoff: int = authoritative_state.state_revision - 256
		for k in _processed_action_tokens.keys():
			if int(_processed_action_tokens[k]) < cutoff:
				_processed_action_tokens.erase(k)
	_broadcast_state_from_host()

func _broadcast_state_from_host() -> void:
	if authoritative_state == null:
		return

	# Persist durable checkpoint automatically
	if is_offline_solo:
		SaveManager.save_solo_state(authoritative_state)
	else:
		SaveManager.save_multiplayer_recovery_state(authoritative_state)

	if is_offline_solo:
		# Solo: just update local view.
		var sanitized_view: Dictionary = authoritative_state.build_player_view(local_seat)
		sanitized_view["tram_available"] = RulesEngine.can_call_tram(authoritative_state, local_seat)
		latest_player_view = sanitized_view
		player_view_updated.emit(latest_player_view)
		return

	# Multiplayer: send each seat its private view.
	var rep_bundle: Dictionary = CryptoStateReplicator.create_replicated_checkpoint(
		authoritative_state, active_host_seat)

	for seat in range(4):
		var sanitized_view: Dictionary = authoritative_state.build_player_view(seat)
		sanitized_view["tram_available"] = RulesEngine.can_call_tram(authoritative_state, seat)
		if seat == local_seat:
			latest_player_view = sanitized_view
			player_view_updated.emit(latest_player_view)
		elif _transport != null and _session != null:
			var peer_id: int = _session.get_peer_for_seat(seat)
			if peer_id > 1:   # > 1 means it's a remote client (1 is host)
				var share_for_seat: Dictionary = rep_bundle["seat_shares"].get(seat, {})
				_host_send_to_peer(peer_id, NetworkProtocol.MsgType.PRIVATE_STATE_UPDATE, {
					"view":               sanitized_view,
					"encrypted_envelope": rep_bundle["envelope"],
					"key_share":          share_for_seat,
				}, 0)
		elif not is_offline_solo and _seat_to_peer_id.has(seat):
			# Legacy ENet RPC fallback (backward compat).
			var peer_id: int = int(_seat_to_peer_id[seat])
			var share_for_seat: Dictionary = rep_bundle["seat_shares"].get(seat, {})
			_rpc_receive_sanitized_view.rpc_id(peer_id, sanitized_view,
				rep_bundle["envelope"], share_for_seat)

# ══════════════════════════════════════════════════════════════════════════════
# LEGACY ENet RPC STUBS (preserved for backward compatibility)
# ══════════════════════════════════════════════════════════════════════════════

@rpc("any_peer", "reliable")
func _rpc_submit_action(envelope: Dictionary) -> void:
	if not is_authoritative_host:
		return
	var sender_peer: int = multiplayer.get_remote_sender_id()
	var claimed_seat: int = int(envelope.get("seat", -1))
	if _peer_id_to_seat.get(sender_peer, -99) != claimed_seat:
		return
	_process_authoritative_action_envelope(envelope)

@rpc("authority", "reliable")
func _rpc_receive_sanitized_view(view: Dictionary, encrypted_envelope: Dictionary, my_key_share: Dictionary) -> void:
	latest_player_view = view
	_cached_encrypted_envelope = encrypted_envelope
	_cached_my_key_share = my_key_share
	player_view_updated.emit(latest_player_view)

# ══════════════════════════════════════════════════════════════════════════════
# DISCONNECT / RECONNECT / MIGRATION (unchanged logic)
# ══════════════════════════════════════════════════════════════════════════════

## Handles Player Disconnect → Grace Timer / Immediate AI Takeover
func handle_player_disconnect(disconnected_seat: int) -> void:
	if not is_authoritative_host or authoritative_state == null:
		return
	seat_connection_changed.emit(disconnected_seat, false)
	if authoritative_state.phase == GameState.Phase.TRICK_PLAY:
		authoritative_state.seat_is_ai[disconnected_seat] = true
		_broadcast_state_from_host()
	else:
		# 8-second grace period during Bidding / Trump Set / Double
		_disconnect_grace_timers[disconnected_seat] = NON_TRICK_GRACE_SEC
		if _session != null:
			_session.mark_seat_suspended(disconnected_seat)

## Handles Player Reconnect → Restores control strictly at the next Safe Point
func handle_player_reconnect(reconnected_seat: int, peer_id: int) -> void:
	if not is_authoritative_host or authoritative_state == null:
		return
	_seat_to_peer_id[reconnected_seat] = peer_id
	_peer_id_to_seat[peer_id] = reconnected_seat
	seat_connection_changed.emit(reconnected_seat, true)

	if _disconnect_grace_timers.has(reconnected_seat):
		_disconnect_grace_timers.erase(reconnected_seat)
		authoritative_state.seat_is_ai[reconnected_seat] = false
	elif authoritative_state.is_safe_point_for_seat(reconnected_seat):
		authoritative_state.seat_is_ai[reconnected_seat] = false
		authoritative_state.seat_pending_human_reclaim[reconnected_seat] = false
	else:
		# Defer human control restoration until current trick completes
		authoritative_state.seat_pending_human_reclaim[reconnected_seat] = true

	_broadcast_state_from_host()

## Deterministic Host Migration Protocol (Lowest Connected Seat ID Elected)
func trigger_host_migration(connected_seats: Array[int], peer_key_shares: Array[Dictionary]) -> bool:
	if connected_seats.is_empty():
		return false
	connected_seats.sort()
	var elected_host_seat: int = connected_seats[0]
	var previous_host_seat: int = active_host_seat
	active_host_seat = elected_host_seat
	host_migration_started.emit(elected_host_seat)

	if local_seat == elected_host_seat:
		var all_shares: Array[Dictionary] = [_cached_my_key_share]
		all_shares.append_array(peer_key_shares)
		var recovered: GameState = CryptoStateReplicator.recover_state_from_shares(
			_cached_encrypted_envelope, all_shares)
		if recovered == null:
			return false

		is_authoritative_host = true
		authoritative_state = recovered
		authoritative_state.seat_is_ai[previous_host_seat] = true
		authoritative_state.state_revision += 1

		# Rebuild session for new host role.
		if _session != null:
			_session.next_migration_epoch()

		_broadcast_state_from_host()
		host_migration_completed.emit(elected_host_seat)
		return true

	return true

# ══════════════════════════════════════════════════════════════════════════════
# LEGACY SIGNAL BINDING (ENet MultiplayerAPI; kept for backward compat)
# ══════════════════════════════════════════════════════════════════════════════

func _bind_multiplayer_signals() -> void:
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)

func _on_peer_disconnected(peer_id: int) -> void:
	if is_authoritative_host and _peer_id_to_seat.has(peer_id):
		var seat: int = int(_peer_id_to_seat[peer_id])
		_peer_id_to_seat.erase(peer_id)
		_seat_to_peer_id.erase(seat)
		handle_player_disconnect(seat)
