extends Node
## Two copies of 29 Cards over the network (127.0.0.1). Run one with
## NET_ROLE=host and one with NET_ROLE=guest at the same time. Each plays its
## human seat with the AI's choices; both print the hand result.
var role: String
var t0: int
var joined := false
var views := 0
var last_rev := -1
var last_sent_rev := -2
func log_line(s: String) -> void:
	print("[%s %.1fs] %s" % [role, (Time.get_ticks_msec() - t0) / 1000.0, s])
func wait(t: float) -> void:
	await get_tree().create_timer(t).timeout
func _ready() -> void:
	t0 = Time.get_ticks_msec()
	role = OS.get_environment("NET_ROLE")
	MultiplayerManager.joined_room.connect(func(seat: int) -> void:
		joined = true
		log_line("joined_room seat %d" % seat)
		if role == "guest":
			MultiplayerManager.set_local_ready(true)
	)
	MultiplayerManager.player_view_updated.connect(func(v: Dictionary) -> void:
		views += 1
		last_rev = int(v.get("state_revision", -1))
	)
	MultiplayerManager.connection_error.connect(func(d: String) -> void: log_line("connection error: " + d))
	if role == "host":
		var lm: int = NetworkSession.LobbyMode.FOUR_HUMAN if OS.get_environment("NET_FOUR") == "1" else NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES
		MultiplayerManager.host_room_with_transport("enet", {"lobby_mode": lm})
		var waited := 0.0
		while not MultiplayerManager.can_start_multiplayer_match() and waited < 25.0:
			await wait(0.25)
			waited += 0.25
		log_line("can start: %s" % str(MultiplayerManager.can_start_multiplayer_match()))
		if not MultiplayerManager.can_start_multiplayer_match():
			log_line("RESULT: guest never joined")
			get_tree().quit(1)
			return
		MultiplayerManager.start_multiplayer_match(1)
	else:
		await wait(2.0)
		if OS.get_environment("NET_SCAN") == "1":
			# Like the app: tap Scan first (creates a transport), then Connect.
			MultiplayerManager.start_room_discovery("enet")
			await wait(2.0)
		MultiplayerManager.join_room_with_transport("enet", {"host_ip": "127.0.0.1"})
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 150000:
		await wait(0.3)
		var v: Dictionary = MultiplayerManager.latest_player_view
		if v.is_empty():
			continue
		if role == "host" and bool(v.get("deal_animation_pending", false)):
			MultiplayerManager.notify_local_deal_animation_completed()
			continue
		var phase: int = int(v.get("phase", -1))
		if phase == GameState.Phase.HAND_SCORING or phase == GameState.Phase.MATCH_OVER:
			log_line("RESULT: hand finished, views=%d revision=%d game points=%s" % [views, int(v.get("state_revision", -1)), str(v.get("match_game_points", []))])
			break
		if int(v.get("state_revision", -1)) != last_sent_rev:
			var a: Dictionary = AIController.choose_action(v, 1)
			if str(a.get("type", "NONE")) != "NONE":
				last_sent_rev = int(v.get("state_revision", -1))
				MultiplayerManager.submit_local_action(a)
	if role == "guest" and not joined:
		log_line("RESULT: never joined (views=%d)" % views)
	log_line("views received: %d, last revision %d" % [views, last_rev])
	await wait(1.5)
	get_tree().quit()
