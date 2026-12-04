## HotspotTransport — ENet over an Android local-only Wi-Fi hotspot.
##
## On Android 8+ the host can create a local-only hotspot (no internet).
## Clients connect to it over standard Wi-Fi using the same ENet protocol.
## Falls back to instructing the user to enable a manual personal hotspot when
## the Android API is unavailable.
##
## Implementation status: IMPLEMENTED — NOT PHYSICALLY VERIFIED ON DEVICE.
class_name HotspotTransport
extends EnetTransport

## Godot Android plugin bridge (loaded at runtime; null on desktop/Web).
var _hotspot_plugin: Object = null
## SSID/pass reported by the plugin after hotspot creation.
var hotspot_ssid: String = ""
var hotspot_passphrase: String = ""
var _pending_session_id: String = ""

func _ready() -> void:
	super._ready()
	transport_name    = "Local Hotspot"
	supports_internet = false
	supports_local    = true
	# Detect Android plugin
	if Engine.has_singleton("LocalHotspot"):
		_hotspot_plugin = Engine.get_singleton("LocalHotspot")
		is_available = true
	else:
		# Desktop / web: manual hotspot instructions only.
		is_available = OS.get_name() != "Android"   # allow on non-Android for LAN dev

func start_host(session_id: String, _options: Dictionary = {}) -> Error:
	_pending_session_id = session_id
	if _hotspot_plugin != null:
		if not _hotspot_plugin.is_connected("hotspot_started", _on_hotspot_started):
			_hotspot_plugin.connect("hotspot_started", _on_hotspot_started)
		if not _hotspot_plugin.is_connected("hotspot_failed", _on_hotspot_failed):
			_hotspot_plugin.connect("hotspot_failed",  _on_hotspot_failed)
		_hotspot_plugin.call("startHotspot")
		# ENet server starts in _on_hotspot_started callback.
		return OK
	# No plugin: start ENet on current network interface and ask user to share manually.
	return super.start_host(session_id, _options)

func cleanup() -> void:
	if _hotspot_plugin != null and _hotspot_plugin.has_signal("hotspot_started"):
		if _hotspot_plugin.is_connected("hotspot_started", _on_hotspot_started):
			_hotspot_plugin.disconnect("hotspot_started", _on_hotspot_started)
		if _hotspot_plugin.is_connected("hotspot_failed", _on_hotspot_failed):
			_hotspot_plugin.disconnect("hotspot_failed", _on_hotspot_failed)
		_hotspot_plugin.call("stopHotspot")
	super.cleanup()

func _on_hotspot_started(ssid: String, passphrase: String) -> void:
	hotspot_ssid = ssid
	hotspot_passphrase = passphrase
	# Now that the network interface is up, start the ENet server.
	super.start_host(_pending_session_id, {})

func _on_hotspot_failed(reason: String) -> void:
	transport_error.emit("Hotspot: failed to start — %s" % reason)
	state = TransportState.ERROR
