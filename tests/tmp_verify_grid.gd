extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1080, 2460)
	var table: MainTableScreen = load("res://src/ui/main_table_screen.tscn").instantiate() as MainTableScreen
	root.add_child(table)
	await process_frame
	await process_frame

	# Switch to 4x2 grid mode
	table.set_hand_layout_mode("grid")
	await process_frame
	await process_frame

	# Populate 8 cards for local player and 8 card backs for opponents via apply_player_view
	var hand: Array[int] = []
	for i in range(8):
		hand.append(i)
	var counts: Array[int] = [8, 8, 8, 8]
	var view := {
		"viewer_seat": 0,
		"phase": GameState.Phase.TRICK_PLAY,
		"hand": hand,
		"hand_counts": counts,
		"dealer_seat": 3,
		"turn_seat": 0,
		"high_bidder_seat": 0,
		"high_bid": 16,
		"trump_selected": true,
		"trump_revealed": false,
		"visible_trump_suit": -1,
		"current_trick": [],
		"trick_number": 1,
		"round_number": 1,
		"team_card_points": [0, 0],
		"match_game_points": [0, 0],
		"seat_card_points": [0, 0, 0, 0],
		"seat_names": ["Byte", "Flick", "Sage", "Moss"],
		"seat_is_ai": [false, true, true, true],
		"legal_card_ids": hand.duplicate(),
		"state_revision": 10
	}
	table.apply_player_view(view)
	# Wait for deal/arrange tweens to finish
	await create_timer(0.8).timeout
	await process_frame

	# Verify grid positions and avatar position
	var cards: Array = table._hand_fan.get_cards()
	print("Grid card count: ", cards.size())
	var player_panel: Control = table._seat_panels[0] as Control
	var player_rect := player_panel.get_global_rect()
	print("Player panel global rect: ", player_rect)
	var min_card_y := 99999.0
	for i in range(cards.size()):
		var c: Control = cards[i] as Control
		var r := c.get_global_rect()
		min_card_y = minf(min_card_y, r.position.y)
		print("Card %d global rect: %s" % [i, str(r)])
	print("Gap between player panel bottom and top grid row: ", min_card_y - (player_rect.position.y + player_rect.size.y))

	# Verify AppShell Settings Gameplay tab builds without error
	var shell: Node = (load("res://src/ui/app_shell.tscn") as PackedScene).instantiate()
	root.add_child(shell)
	await process_frame
	shell._show_settings()
	await process_frame
	print("AppShell settings built successfully.")
	shell.queue_free()
	await process_frame

	# Save screenshot of the table
	var img: Image = root.get_texture().get_image()
	var out_path := "/Users/macaw/.gemini/antigravity/brain/558ff508-1013-4a35-84b4-225d653d152b/scratch/grid_mode_1080x2460.png"
	img.save_png(out_path)
	print("Saved screenshot to: ", out_path)
	quit(0)
