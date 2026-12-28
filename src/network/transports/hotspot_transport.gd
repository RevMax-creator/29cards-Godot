## HotspotTransport — ENet over an Android local-only Wi-Fi hotspot.
##
## Host: the LocalHotspot plugin creates a local-only hotspot (no internet, no
## mobile data) and reports its name and password; the ENet server then runs on
## it. If Android refuses (for example the personal hotspot is already on), the
## host falls back to the manual route: ENet on whatever network the phone is
## on, with the host turning on the personal hotspot themselves.
##
## Players: enter the hotspot name and password shown on the host; the plugin
## joins that Wi-Fi and the game connects to the host. Leaving them empty and
## entering the host IP (or tapping Scan) uses the manual route.
class_name HotspotTransport
extends EnetTransport

## Godot Android plugin bridge (null on desktop or when the plugin is missing).
var _hotspot_plugin: Object = null
## Name / password of the hotspot this host created.
var hotspot_ssid: String = ""
var hotspot_passphrase: String = ""
var _pending_session_id: String = ""
var _joined_hotspot: bool = false

func _ready() -> void:
	super._ready()
	transport_name    = "Local Hotspot"
	supports_internet = false
	supports_local    = true
	is_available      = true   # the manual hotspot route needs no plugin
	if Engine.has_singleton("LocalHotspot"):
		_hotspot_plugin = Engine.get_singleton("LocalHotspot")
		_hotspot_plugin.connect("hotspot_started",     _on_hotspot_started)
		_hotspot_plugin.connect("hotspot_failed",      _on_hotspot_failed)
		_hotspot_plugin.connect("hotspot_stopped",     _on_hotspot_stopped)
		_hotspot_plugin.connect("hotspot_joined",      _on_hotspot_joined)
		_hotspot_plugin.connect("hotspot_join_failed", _on_hotspot_join_failed)

## True when this device can create / join hotspots from inside the game.
func has_native_hotspot() -> bool:
	return _hotspot_plugin != null

# ── Host ─────────────────────────────────────────────────────────────────────
func start_host(session_id: String, options: Dictionary = {}) -> Error:
	_pending_session_id = session_id
	if _hotspot_plugin != null:
		state = TransportState.CONNECTING
		_hotspot_plugin.call("startHotspot")
		# The ENet server starts in _on_hotspot_started.
		return OK
	return super.start_host(session_id, options)

## This phone's address on its own hotspot, for players typing it in.
func get_hotspot_address() -> String:
	if _hotspot_plugin != null:
		return str(_hotspot_plugin.call("getHotspotAddress"))
	return ""

func _on_hotspot_started(ssid: String, passphrase: String) -> void:
	hotspot_ssid = ssid
	hotspot_passphrase = passphrase
	if state == TransportState.HOSTING:
		return   # already serving (Android re-reported the same hotspot)
	super.start_host(_pending_session_id, {})

func _on_hotspot_failed(reason: String) -> void:
	if _joined_hotspot or _pending_session_id.is_empty():
		transport_error.emit("Hotspot: %s" % reason)
		return
	# Fall back to the manual route so the table still opens.
	transport_error.emit("Hotspot: %s. Turn on your phone's personal hotspot in Settings; players join it and tap Scan." % reason)
	super.start_host(_pending_session_id, {})

func _on_hotspot_stopped() -> void:
	if state == TransportState.HOSTING or state == TransportState.CONNECTED:
		transport_error.emit("Hotspot: Android turned the hotspot off.")

# ── Players ──────────────────────────────────────────────────────────────────
func join_room(room_info: Dictionary) -> Error:
	var ssid: String = str(room_info.get("hotspot_ssid", "")).strip_edges()
	if ssid.is_empty() or _hotspot_plugin == null:
		return super.join_room(room_info)
	_pending_session_id = ""
	state = TransportState.CONNECTING
	_hotspot_plugin.call("joinHotspot", ssid, str(room_info.get("hotspot_passphrase", "")))
	return OK

func _on_hotspot_joined(gateway_ip: String) -> void:
	_joined_hotspot = true
	if gateway_ip.is_empty():
		# Address unknown: find the host's beacon on the hotspot instead.
		start_discovery()
		transport_error.emit("Hotspot: joined. Tap the table under Discovered Rooms.")
		return
	_connect_to_host(gateway_ip, GAME_PORT)

func _on_hotspot_join_failed(reason: String) -> void:
	state = TransportState.ERROR
	transport_error.emit("Hotspot: %s" % reason)

# ── Teardown ─────────────────────────────────────────────────────────────────
func cleanup() -> void:
	super.cleanup()
	if _hotspot_plugin != null:
		if not _pending_session_id.is_empty():
			_hotspot_plugin.call("stopHotspot")
		if _joined_hotspot:
			_hotspot_plugin.call("leaveHotspot")
	_pending_session_id = ""
	_joined_hotspot = false

func _exit_tree() -> void:
	# The plugin is a process-wide singleton: stop it calling this transport.
	PluginSignals.disconnect_all(_hotspot_plugin, self)
