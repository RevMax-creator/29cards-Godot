extends Node

## Root application lifecycle orchestrator (Autoload: AppOrchestrator).
## Ensures Android backgrounding, focus loss, or OS termination flushes durable state.

func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	var root_win: Window = get_tree().root
	if root_win != null:
		root_win.size_changed.connect(_apply_responsive_scale)
		call_deferred("_apply_responsive_scale")


func _apply_responsive_scale() -> void:
	var root_win: Window = get_tree().root
	if root_win == null:
		return
	var win_size: Vector2i = root_win.size
	if win_size.x <= 0 or win_size.y <= 0:
		return
	var aspect: float = float(win_size.y) / float(win_size.x)
	if aspect < 2.0:
		# Tablet / wide portrait: keep logical width near 1080px instead of shrinking UI.
		var base_scale: float = minf(float(win_size.x) / 1080.0, float(win_size.y) / 2400.0)
		var tablet_factor: float = (float(win_size.x) / 1080.0) / maxf(base_scale, 0.001)
		root_win.content_scale_factor = clampf(tablet_factor, 1.0, 1.45)
	else:
		root_win.content_scale_factor = 1.0

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			AudioManager.suspend()
			_flush_active_session_checkpoint()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			AudioManager.resume()
		NOTIFICATION_WM_CLOSE_REQUEST:
			AudioManager.shutdown()
			_flush_active_session_checkpoint()
			get_tree().quit()

func _flush_active_session_checkpoint() -> void:
	if MultiplayerManager == null or MultiplayerManager.authoritative_state == null:
		return
	if MultiplayerManager.is_offline_solo:
		SaveManager.save_solo_state(MultiplayerManager.authoritative_state)
	elif MultiplayerManager.is_authoritative_host:
		SaveManager.save_multiplayer_recovery_state(MultiplayerManager.authoritative_state)
