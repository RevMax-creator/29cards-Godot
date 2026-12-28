## WifiDirectTransport — Wi-Fi Direct (P2P) transport using the Android
## WifiP2pManager API via the WifiDirect plugin.
##
## Host: creates a Wi-Fi Direct group (it is always the Group Owner) and runs
## the ENet server on it. Players: Scan lists phones hosting a group; joining
## one forms the connection (Android may ask the host to accept) and then the
## game connects over ENet to the Group Owner.
class_name WifiDirectTransport
extends EnetTransport

var _plugin: Object = null

## True when this device is the Wi-Fi Direct Group Owner (host).
var _is_group_owner: bool = false
## IP address of the Group Owner (set after connection).
var _go_ip: String = ""
var _pending_session_id: String = ""
var _hosting_requested: bool = false
var _joining: bool = false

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
		transport_error.emit("Wi-Fi Direct needs the Android app.")
		return
	_plugin.call("discoverPeers")
	state = TransportState.DISCOVERING

func stop_discovery() -> void:
	if _plugin != null:
		_plugin.call("stopDiscovery")
	state = TransportState.IDLE

func join_room(room_info: Dictionary) -> Error:
	var mac: String = str(room_info.get("mac_address", ""))
	if mac.is_empty():
		# Already in the host's group (or typed an address): plain ENet.
		return super.join_room(room_info)
	if _plugin == null:
		return ERR_UNAVAILABLE
	_joining = true
	_plugin.call("connectToPeer", mac)
	state = TransportState.CONNECTING
	return OK

func start_host(session_id: String, _options: Dictionary = {}) -> Error:
	_pending_session_id = session_id
	if _plugin == null:
		transport_error.emit("Wi-Fi Direct needs the Android app.")
		return ERR_UNAVAILABLE
	_hosting_requested = true
	state = TransportState.CONNECTING
	_plugin.call("createGroup")
	# The ENet server starts once _on_connection_info reports we are the owner.
	return OK

func cleanup() -> void:
	super.cleanup()
	if _plugin != null and (_hosting_requested or _joining):
		_plugin.call("removeGroup")
	elif _plugin != null:
		_plugin.call("stopDiscovery")
	_hosting_requested = false
	_joining = false

func _exit_tree() -> void:
	PluginSignals.disconnect_all(_plugin, self)

func _on_peers_discovered(peers: Array) -> void:
	if _hosting_requested:
		return
	for p in peers:
		room_discovered.emit({
			"transport": "wifi_direct",
			"room_name": str(p.get("device_name", "Wi-Fi Direct table")),
			"mac_address": str(p.get("device_address", "")),
		})

func _on_connection_info(is_go: bool, go_ip: String, _group_clients: Array) -> void:
	_is_group_owner = is_go
	_go_ip = go_ip
	if is_go:
		if _hosting_requested and state != TransportState.HOSTING:
			super.start_host(_pending_session_id, {})
	elif _joining:
		_connect_to_host(go_ip, GAME_PORT)

func _on_plugin_error(reason: String) -> void:
	transport_error.emit("Wi-Fi Direct: %s" % reason)
	state = TransportState.ERROR
