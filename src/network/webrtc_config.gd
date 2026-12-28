## WebRtcConfig — externalised STUN/TURN configuration.
## Load ICE servers from a user-editable config file; never hardcode credentials.
## Default STUN is public Google STUN (no credentials required).
## TURN credentials must be supplied by the operator (not shipped in the binary).
class_name WebRtcConfig
extends RefCounted

## The game server (signaling relay) players use for internet play.
## The built-in address comes from the project setting below (set it once in
## project.godot before building); players can override it in the Online
## screen, which saves it to CONFIG_PATH.
const SIGNALING_SETTING: String = "network/webrtc/signaling_url"
const CONFIG_PATH: String = "user://webrtc_config.json"

## Built-in server address shipped with this build ("" if none).
static func get_default_signaling_url() -> String:
	return str(ProjectSettings.get_setting(SIGNALING_SETTING, "")).strip_edges()

## Signaling relay URL: the player's saved address first, then the built-in one.
static func get_signaling_url() -> String:
	var saved: String = str(_read_config().get("signaling_url", "")).strip_edges()
	if _is_valid_url(saved):
		return saved
	return get_default_signaling_url()

## True when a usable server address is known.
static func is_signaling_configured() -> bool:
	return _is_valid_url(get_signaling_url())

## Saves the player's server address ("" returns to the built-in one).
## Accepts "host", "host:port", "ws://..." or "wss://...".
static func set_signaling_url(address: String) -> void:
	var cfg: Dictionary = _read_config()
	var url: String = normalise_url(address)
	if url.is_empty():
		cfg.erase("signaling_url")
	else:
		cfg["signaling_url"] = url
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(cfg, "\t"))
		f.close()

## Adds wss:// when the player typed only a host name (ws:// for plain IPs).
static func normalise_url(address: String) -> String:
	var a: String = address.strip_edges()
	if a.is_empty() or a.begins_with("ws://") or a.begins_with("wss://"):
		return a
	var host: String = a.split(":")[0].split("/")[0]
	var is_ip: bool = host.is_valid_ip_address() or host == "localhost"
	return ("ws://" if is_ip else "wss://") + a

static func _is_valid_url(url: String) -> bool:
	return (url.begins_with("ws://") or url.begins_with("wss://")) and url.length() > 6 and not url.contains("example.com")

static func _read_config() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return {}
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

## Returns an Array of ICE server dictionaries suitable for WebRTCPeerConnection.initialize().
static func get_ice_servers() -> Array:
	# Operator-provided servers (for example a TURN relay) if configured.
	var cfg: Dictionary = _read_config()
	if cfg.has("ice_servers") and typeof(cfg["ice_servers"]) == TYPE_ARRAY:
		return cfg["ice_servers"]
	var built_in: Variant = ProjectSettings.get_setting("network/webrtc/ice_servers", [])
	if typeof(built_in) == TYPE_ARRAY and not (built_in as Array).is_empty():
		return built_in
	# Fall back to public Google STUN only (no TURN — internet direct or relay required).
	return [
		{"urls": ["stun:stun.l.google.com:19302"]},
		{"urls": ["stun:stun1.l.google.com:19302"]},
	]

## Write an example config to user:// for the operator to customise.
static func write_example_config() -> void:
	var example: Dictionary = {
		"signaling_url": "wss://your-server.example.org",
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
