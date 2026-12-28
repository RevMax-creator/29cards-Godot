## EnetTransport — ENet-based transport for LAN, Wi-Fi hotspot, and USB-tether.
##
## Uses Godot's built-in ENetMultiplayerPeer and MultiplayerAPI RPCs to route
## raw byte arrays so the game layer stays transport-independent.
## Discovery is handled by the existing LanDiscoveryService (UDP broadcast).
##
## Implementation status: IMPLEMENTED — NOT PHYSICALLY VERIFIED ON DEVICE.
class_name EnetTransport
extends NetworkTransport

const GAME_PORT: int = 29030

var _peer: ENetMultiplayerPeer = null
var _lan_discovery: LanDiscoveryService = null
var _is_host: bool = false

func _ready() -> void:
	transport_name    = "ENet (LAN / Hotspot)"
	supports_internet = false
	supports_local    = true
	is_available      = true          # ENet is always available in Godot
	_lan_discovery    = LanDiscoveryService.new()
	add_child(_lan_discovery)
	_lan_discovery.room_discovered.connect(_on_lan_room_discovered)

# ── Host API ─────────────────────────────────────────────────────────────────
func start_host(session_id: String, _options: Dictionary = {}) -> Error:
	_reset_enet()
	_peer = ENetMultiplayerPeer.new()
	var err: Error = _peer.create_server(GAME_PORT, 3)   # 3 clients + 1 implicit host
	if err != OK:
		transport_error.emit("ENet: could not bind port %d — %s" % [GAME_PORT, error_string(err)])
		state = TransportState.ERROR
		return err
	_attach_peer()
	_is_host = true
	state = TransportState.HOSTING
	_lan_discovery.start_hosting_beacon(
		PlayerProfile.display_name if PlayerProfile else "Host",
		session_id,
		GAME_PORT,
		1   # start with 1 occupied seat (host)
	)
	transport_ready.emit()
	return OK

func stop_host() -> void:
	_lan_discovery.stop_all()
	cleanup()

# ── Client API ───────────────────────────────────────────────────────────────
func start_discovery() -> void:
	_lan_discovery.start_listening()
	state = TransportState.DISCOVERING

func stop_discovery() -> void:
	_lan_discovery.stop_all()
	if state == TransportState.DISCOVERING:
		state = TransportState.IDLE

func join_room(room_info: Dictionary) -> Error:
	var host_ip: String = str(room_info.get("host_ip", ""))
	var port: int = int(room_info.get("game_port", GAME_PORT))
	if host_ip.is_empty():
		return ERR_INVALID_PARAMETER
	return _connect_to_host(host_ip, port)

func disconnect_from_host() -> void:
	cleanup()

# ── Low-level send ────────────────────────────────────────────────────────────
func send_to_peer(peer_id: int, raw: PackedByteArray) -> void:
	if multiplayer == null or multiplayer.multiplayer_peer == null:
		return
	_rpc_relay_bytes.rpc_id(peer_id, raw)

func broadcast(raw: PackedByteArray) -> void:
	if multiplayer == null or multiplayer.multiplayer_peer == null:
		return
	_rpc_relay_bytes.rpc(raw)

# ── Incoming RPC ──────────────────────────────────────────────────────────────
@rpc("any_peer", "reliable")
func _rpc_relay_bytes(raw: PackedByteArray) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	message_received.emit(sender, raw)

# ── ENet signal routing ───────────────────────────────────────────────────────
func _on_peer_connected(peer_id: int) -> void:
	state = TransportState.CONNECTED
	peer_connected.emit(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	peer_disconnected.emit(peer_id)

func _on_lan_room_discovered(room_info: Dictionary) -> void:
	room_discovered.emit(room_info)

# ── Helpers ───────────────────────────────────────────────────────────────────
func _connect_to_host(host_ip: String, port: int) -> Error:
	_reset_enet()
	_peer = ENetMultiplayerPeer.new()
	var err: Error = _peer.create_client(host_ip, port)
	if err != OK:
		transport_error.emit("ENet: could not connect to %s:%d — %s" % [host_ip, port, error_string(err)])
		state = TransportState.ERROR
		return err
	_attach_peer()
	_is_host = false
	state = TransportState.CONNECTING
	return OK

func _attach_peer() -> void:
	# Everything goes through the host: guests don't need to see each other.
	if multiplayer is SceneMultiplayer:
		(multiplayer as SceneMultiplayer).server_relay = false
	multiplayer.multiplayer_peer = _peer
	if not multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.connect(_on_peer_connected)
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)

## Full teardown. Subclasses extend this to also close their Wi-Fi Direct
## group / hotspot, so ENet itself must only ever be reset with _reset_enet().
func cleanup() -> void:
	_reset_enet()

## Closes the ENet peer and discovery without touching the underlying network
## (a Wi-Fi Direct group or hotspot the subclass has just set up).
func _reset_enet() -> void:
	if _lan_discovery != null:
		_lan_discovery.stop_all()
	if multiplayer != null and multiplayer.multiplayer_peer != null and _peer != null:
		multiplayer.peer_connected.disconnect(_on_peer_connected)
		multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
		multiplayer.multiplayer_peer = null
	_peer = null
	_is_host = false
	state = TransportState.IDLE
