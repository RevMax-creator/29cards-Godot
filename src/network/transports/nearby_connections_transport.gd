## NearbyConnectionsTransport — Google Nearby Connections transport.
##
## Uses Bluetooth + BLE + Wi-Fi Aware / Wi-Fi hotspot for discovery and
## low-latency data transfer without internet, ideal for nearby devices.
## Requires Android GMS (Google Play Services) and the NearbyConnectionsPlugin.
##
## Topology: one device advertises as "host", others discover and connect.
## Once connected, bytes are relayed via the existing NetworkProtocol envelope.
##
## Implementation status: IMPLEMENTED — NOT PHYSICALLY VERIFIED ON DEVICE.
## Requires: NearbyConnectionsPlugin.java (see src/network/android/nearby_connections_plugin/).
class_name NearbyConnectionsTransport
extends NetworkTransport

const SERVICE_ID: String = "com.sovereign.cards.29"
const STRATEGY_STAR: int = 2    # Nearby Connections STRATEGY_STAR constant

var _plugin: Object = null
## Transport-local peer_id counter (Nearby uses string endpoint IDs; we map to ints).
var _endpoint_to_peer: Dictionary = {}   # endpoint_id(String) → peer_id(int)
var _peer_to_endpoint: Dictionary = {}   # peer_id(int) → endpoint_id(String)
var _next_peer_id: int = 10
var _is_host: bool = false

func _ready() -> void:
	transport_name    = "Google Nearby Connections"
	supports_internet = false
	supports_local    = true
	if Engine.has_singleton("NearbyConnections"):
		_plugin = Engine.get_singleton("NearbyConnections")
		is_available = true
		_plugin.connect("endpoint_found",       _on_endpoint_found)
		_plugin.connect("endpoint_lost",        _on_endpoint_lost)
		_plugin.connect("connection_initiated", _on_connection_initiated)
		_plugin.connect("connection_result",    _on_connection_result)
		_plugin.connect("disconnected",         _on_disconnected)
		_plugin.connect("payload_received",     _on_payload_received)
		_plugin.connect("nearby_error",         _on_nearby_error)
	else:
		is_available = false

# ── Host API ─────────────────────────────────────────────────────────────────
func start_host(session_id: String, _options: Dictionary = {}) -> Error:
	if _plugin == null:
		transport_error.emit("Nearby Connections plugin not loaded.")
		return ERR_UNAVAILABLE
	_is_host = true
	_plugin.call("startAdvertising", PlayerProfile.display_name if PlayerProfile else "Host",
		SERVICE_ID, STRATEGY_STAR)
	state = TransportState.HOSTING
	transport_ready.emit()
	return OK

func stop_host() -> void:
	if _plugin != null:
		_plugin.call("stopAdvertising")
	cleanup()

# ── Client API ───────────────────────────────────────────────────────────────
func start_discovery() -> void:
	if _plugin == null:
		transport_error.emit("Nearby Connections plugin not loaded.")
		return
	_plugin.call("startDiscovery", SERVICE_ID, STRATEGY_STAR)
	state = TransportState.DISCOVERING

func stop_discovery() -> void:
	if _plugin != null:
		_plugin.call("stopDiscovery")
	state = TransportState.IDLE

func join_room(room_info: Dictionary) -> Error:
	if _plugin == null:
		return ERR_UNAVAILABLE
	_is_host = false
	var endpoint_id: String = str(room_info.get("endpoint_id", ""))
	if endpoint_id.is_empty():
		return ERR_INVALID_PARAMETER
	_plugin.call("requestConnection", PlayerProfile.display_name if PlayerProfile else "Player",
		endpoint_id)
	state = TransportState.CONNECTING
	return OK

func disconnect_from_host() -> void:
	cleanup()

# ── Sending ──────────────────────────────────────────────────────────────────
func send_to_peer(peer_id: int, raw: PackedByteArray) -> void:
	if _plugin == null:
		return
	var ep: String = str(_peer_to_endpoint.get(peer_id, ""))
	if ep.is_empty():
		return
	_plugin.call("sendPayload", ep, raw)

func broadcast(raw: PackedByteArray) -> void:
	for peer_id in _peer_to_endpoint.keys():
		send_to_peer(int(peer_id), raw)

# ── Plugin callbacks ─────────────────────────────────────────────────────────
func _on_endpoint_found(endpoint_id: String, endpoint_name: String, _service_id: String) -> void:
	if _is_host:
		return
	room_discovered.emit({
		"transport":   "nearby",
		"room_name":   endpoint_name,
		"endpoint_id": endpoint_id,
	})

func _on_endpoint_lost(endpoint_id: String) -> void:
	pass   # UI list deduplication handles stale entries.

func _on_connection_initiated(endpoint_id: String, _info: Dictionary) -> void:
	# Auto-accept all connections (session validation is at protocol level).
	if _plugin != null:
		_plugin.call("acceptConnection", endpoint_id)

func _on_connection_result(endpoint_id: String, resolution: int) -> void:
	if resolution == 0:   # SUCCESS
		var peer_id: int = 1 if not _is_host else _next_peer_id
		if _is_host:
			_next_peer_id += 1
		_endpoint_to_peer[endpoint_id] = peer_id
		_peer_to_endpoint[peer_id] = endpoint_id
		state = TransportState.CONNECTED
		peer_connected.emit(peer_id)
	else:
		transport_error.emit("Nearby: connection to %s failed (code %d)" % [endpoint_id, resolution])

func _on_disconnected(endpoint_id: String) -> void:
	var peer_id: int = int(_endpoint_to_peer.get(endpoint_id, -1))
	if peer_id >= 0:
		_peer_to_endpoint.erase(peer_id)
		_endpoint_to_peer.erase(endpoint_id)
		peer_disconnected.emit(peer_id)

func _on_payload_received(endpoint_id: String, raw: PackedByteArray) -> void:
	var peer_id: int = int(_endpoint_to_peer.get(endpoint_id, -1))
	if peer_id >= 0:
		message_received.emit(peer_id, raw)

func _on_nearby_error(reason: String) -> void:
	transport_error.emit("Nearby: %s" % reason)

func cleanup() -> void:
	if _plugin != null:
		if _is_host:
			_plugin.call("stopAdvertising")
		_plugin.call("stopDiscovery")
		_plugin.call("stopAllEndpoints")
	_endpoint_to_peer.clear()
	_peer_to_endpoint.clear()
	state = TransportState.IDLE

func _exit_tree() -> void:
	# The plugin is a process-wide singleton: stop it calling this transport.
	PluginSignals.disconnect_all(_plugin, self)
