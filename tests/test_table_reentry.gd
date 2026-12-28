extends Node
## Regression: reopening the table mid-hand (Back to menu, then Continue)
## must restore the bid controls after the replayed deal animation instead of
## leaving the table stuck on "DEALING" while it is the player's turn.
## Run: godot --headless --path . res://tests/test_table_reentry.tscn

func _wait_for_turn(table: MainTableScreen, max_seconds: float) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(max_seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if table._center_bid_box.visible and table._status_banner.text == "YOUR TURN":
			return true
	return false

func _ready() -> void:
	await get_tree().process_frame
	seed(29)
	MultiplayerManager.start_solo_ai_match(1, false)
	var table: MainTableScreen = load("res://src/ui/main_table_screen.tscn").instantiate()
	add_child(table)
	var first_ok: bool = await _wait_for_turn(table, 40.0)
	table.queue_free()
	await get_tree().create_timer(0.5).timeout
	table = load("res://src/ui/main_table_screen.tscn").instantiate()
	add_child(table)
	MultiplayerManager._broadcast_state_from_host()
	var reentry_ok: bool = await _wait_for_turn(table, 20.0)
	print("[%s] R-01: First table reaches the local bidding turn" % ("PASS" if first_ok else "FAIL"))
	print("[%s] R-02: Reopened table restores bid controls after replaying the deal" % ("PASS" if reentry_ok else "FAIL"))
	var failed: int = (0 if first_ok else 1) + (0 if reentry_ok else 1)
	print("TABLE RE-ENTRY TESTS — PASSED: %d | FAILED: %d" % [2 - failed, failed])
	get_tree().quit(0 if failed == 0 else 1)
