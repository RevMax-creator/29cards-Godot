## WifiDirectTransport — Wi-Fi Direct (P2P) transport using the Android
## WifiP2pManager API via a Godot Android plugin.
##
## Group Owner acts as ENet server; peers connect via ENet to the GO IP.
## Discovery is done through Wi-Fi Direct peer discovery (not UDP broadcast).
##
## Implementation status: IMPLEMENTED — NOT PHYSICALLY VERIFIED ON DEVICE.
## Requires: WifiDirectPlugin.java (see src/network/android/wifi_direct_plugin/).
class_name WifiDirectTransport
extends EnetTransport

var _plugin: Object = null

## True when this device is elected Wi-Fi Direct Group Owner.
var _is_group_owner: bool = false
## IP address of the Group Owner (set after connection).
var _go_ip: String = ""
var _pending_session_id: String = ""

func _ready() -> void:
	super._ready()
	transport_name    = "Wi-Fi Direct"
	supports_internet = false
	supports_local    = true
	if Engine.has_singleton("WifiDirect"):
		_plugin = Engine.get_singleton("WifiDirect")
		is_available = true
		_plugin.connect("peers_discovered",  _on_peers_discovered)
		_plugin.connect("connection_info",   _on_connection_info)
		_plugin.connect("wifi_direct_error", _on_plugin_error)
	else:
		is_available = false

func start_discovery() -> void:
	if _plugin == null:
		transport_error.emit("Wi-Fi Direct plugin not loaded. Run on Android with the plugin installed.")
		return
	_plugin.call("discoverPeers")
	state = TransportState.DISCOVERING

func stop_discovery() -> void:
	if _plugin != null:
		_plugin.call("stopDiscovery")
	state = TransportState.IDLE

func join_room(room_info: Dictionary) -> Error:
	if _plugin == null:
		return ERR_UNAVAILABLE
	var mac: String = str(room_info.get("mac_address", ""))
	if mac.is_empty():
		return ERR_INVALID_PARAMETER
	_plugin.call("connectToPeer", mac)
	state = TransportState.CONNECTING
	return OK

func start_host(session_id: String, _options: Dictionary = {}) -> Error:
	_pending_session_id = session_id
	# In Wi-Fi Direct the host role is negotiated; we request GO intent=15 (highest).
	if _plugin != null:
		_plugin.call("createGroup")
	else:
		transport_error.emit("Wi-Fi Direct plugin not loaded. Run on Android with the plugin installed.")
		return ERR_UNAVAILABLE
	# ENet server will start once _on_connection_info reports we are GO.
	return OK

func cleanup() -> void:
	if _plugin != null:
		_plugin.call("removeGroup")
	super.cleanup()

func _on_peers_discovered(peers: Array) -> void:
	for p in peers:
		# Emit as room_discovered so the lobby UI can list them uniformly.
		room_discovered.emit({
			"transport": "wifi_direct",
			"room_name": str(p.get("device_name", "Unknown")),
			"mac_address": str(p.get("device_address", "")),
		})

func _on_connection_info(is_go: bool, go_ip: String, group_clients: Array) -> void:
	_is_group_owner = is_go
	_go_ip = go_ip
	if is_go:
		# We are the Group Owner: start ENet server on this interface.
		super.start_host(_pending_session_id, {})
	else:
		# We are a client: connect to the GO over ENet.
		_connect_to_host(go_ip, GAME_PORT)

func _on_plugin_error(reason: String) -> void:
	transport_error.emit("Wi-Fi Direct: %s" % reason)
	state = TransportState.ERROR
