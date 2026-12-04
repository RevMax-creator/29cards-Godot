## WebRtcConfig — externalised STUN/TURN configuration.
## Load ICE servers from a user-editable config file; never hardcode credentials.
## Default STUN is public Google STUN (no credentials required).
## TURN credentials must be supplied by the operator (not shipped in the binary).
class_name WebRtcConfig
extends RefCounted

## Default signaling server WebSocket URL. Override via webrtc_config.json.
const DEFAULT_SIGNALING_URL: String = "wss://signal.example.com"
const CONFIG_PATH: String = "user://webrtc_config.json"

## Returns an Array of ICE server dictionaries suitable for WebRTCPeerConnection.initialize().
static func get_ice_servers() -> Array:
	# Load operator-provided config if it exists.
	if FileAccess.file_exists(CONFIG_PATH):
		var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if typeof(parsed) == TYPE_DICTIONARY and parsed.has("ice_servers"):
				return parsed["ice_servers"]
	# Fall back to public Google STUN only (no TURN — internet direct or relay required).
	return [
		{"urls": ["stun:stun.l.google.com:19302"]},
		{"urls": ["stun:stun1.l.google.com:19302"]},
	]

## Write an example config to user:// for the operator to customise.
static func write_example_config() -> void:
	var example: Dictionary = {
		"signaling_url": "wss://signal.example.com",
		"ice_servers": [
			{"urls": ["stun:stun.l.google.com:19302"]},
			{
				"urls":       ["turn:turn.example.com:3478"],
				"username":   "REPLACE_WITH_TURN_USERNAME",
				"credential": "REPLACE_WITH_TURN_CREDENTIAL"
			}
		]
	}
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(example, "\t"))
		f.close()
