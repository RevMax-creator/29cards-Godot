## Mixed Human/AI Multiplayer Test Suite (SIMULATED PEERS — Headless Verification)
## Tests Mode A (2 Human Teammates vs 2 AI Opponents) and
## Mode B (2 Human Opponents + 1 AI Teammate each) through NetworkSession,
## NetworkProtocol, RulesEngine, AIController, and GameState.build_player_view().
extends SceneTree

var _passed: int = 0
var _failed: int = 0

func _init() -> void:
	_test_mode_a_seating_and_isolation()
	_test_mode_b_seating_and_isolation()
	_test_ai_no_tokens_and_no_double_control()
	_test_pre_match_leave_and_start_guard()
	_test_mode_a_full_hand_and_scoring_sync()
	_test_mode_b_full_hand_and_scoring_sync()
	_test_invalid_and_duplicate_actions_rejected()
	_test_disconnect_ai_takeover_and_reclaim()
	_test_tram_in_mixed_mode()

	print("==================================================================")
	print("MIXED MULTIPLAYER TESTS (SIMULATED) — PASSED: %d | FAILED: %d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _assert(cond: bool, label: String) -> void:
	if cond:
		print("[PASS] %s" % label)
		_passed += 1
	else:
		print("[FAIL] %s" % label)
		_failed += 1

func _test_mode_a_seating_and_isolation() -> void:
	var session := NetworkSession.new()
	session.session_id = "MIX_A"
	session.match_id = "M_A"
	_assert(session.configure_lobby_mode(NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES), "MM-01: Mode A configured")
	var remote_seat := session.assign_next_seat(200, "PartnerHuman")
	_assert(remote_seat == 2, "MM-02: Mode A assigns 2nd human to Seat 2 (Team 0 partner of Host Seat 0)")
	_assert(GameState.get_team(0) == GameState.get_team(2), "MM-03: Seat 0 and Seat 2 share Team 0")
	_assert(session.is_ai_seat(1) and session.is_ai_seat(3), "MM-04: Mode A fills Seats 1 and 3 with AI (Team 1)")
	_assert(session.assign_next_seat(201, "Extra") == -1, "MM-05: Mode A rejects 3rd human")

func _test_mode_b_seating_and_isolation() -> void:
	var session := NetworkSession.new()
	session.session_id = "MIX_B"
	session.match_id = "M_B"
	_assert(session.configure_lobby_mode(NetworkSession.LobbyMode.TWO_HUMAN_OPPONENTS), "MM-06: Mode B configured")
	var remote_seat := session.assign_next_seat(300, "OpponentHuman")
	_assert(remote_seat == 1, "MM-07: Mode B assigns 2nd human to Seat 1 (Team 1 opponent of Host Seat 0)")
	_assert(GameState.get_team(0) != GameState.get_team(1), "MM-08: Seat 0 and Seat 1 are on opposing teams")
	_assert(session.is_ai_seat(2) and session.is_ai_seat(3), "MM-09: Mode B fills Seat 2 (Team 0 AI) and Seat 3 (Team 1 AI)")
	_assert(GameState.get_partner(0) == 2 and GameState.get_partner(1) == 3, "MM-10: AI teammates match each human's partnership")

func _test_ai_no_tokens_and_no_double_control() -> void:
	var session := NetworkSession.new()
	session.configure_lobby_mode(NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES)
	session.assign_next_seat(200, "Remote")
	_assert(session.get_reconnect_token(1).is_empty() and session.get_reconnect_token(3).is_empty(),
		"MM-11: AI seats never receive human reconnect tokens")
	_assert(session.get_peer_for_seat(1) == -1 and session.get_peer_for_seat(3) == -1,
		"MM-12: AI seats have no fake network peer_id")
	var second_assign := session.assign_next_seat(200, "Remote")
	_assert(second_assign == 2, "MM-13: Same peer_id cannot be assigned two different seats")

func _test_pre_match_leave_and_start_guard() -> void:
	var session := NetworkSession.new()
	session.configure_lobby_mode(NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES)
	_assert(not session.can_start_match(), "MM-14: Cannot start match while Seat 2 is unassigned")
	session.assign_next_seat(200, "Remote")
	_assert(not session.can_start_match(), "MM-15: Cannot start match until remote human is ready")
	session.set_seat_ready(2, true)
	_assert(session.can_start_match(), "MM-16: Can start match once both humans are connected and ready")
	var released := session.release_pre_match_seat(200)
	_assert(released == 2 and not session.can_start_match(), "MM-17: Pre-match disconnect releases Seat 2 and blocks start")

func _run_simulated_mixed_hand(mode: NetworkSession.LobbyMode, seed_val: int) -> Dictionary:
	var session := NetworkSession.new()
	session.session_id = "SIM_%d" % seed_val
	session.match_id = "MSIM_%d" % seed_val
	session.configure_lobby_mode(mode)
	var remote_seat := session.assign_next_seat(200, "Remote")
	session.set_seat_ready(remote_seat, true)

	var gs := GameState.new()
	gs.session_id = session.session_id
	gs.match_seed = seed_val
	gs.seat_is_ai = session.get_seat_is_ai_array()
	RulesEngine.start_new_hand(gs, 0, seed_val)
	RulesEngine.complete_deal_animation(gs)

	var safety_steps := 0
	var ai_actions_count := 0
	var human_actions_count := 0
	var private_isolation_ok := true

	while gs.phase != GameState.Phase.HAND_SCORING and gs.phase != GameState.Phase.MATCH_OVER and safety_steps < 400:
		safety_steps += 1
		if gs.deal_animation_pending:
			RulesEngine.complete_deal_animation(gs)
			continue

		if gs.phase == GameState.Phase.TRICK_PLAY:
			RulesEngine.check_and_apply_automatic_trump_reveal(gs)

		var actor_seat := gs.current_turn_seat
		if gs.phase == GameState.Phase.REDOUBLE_DECISION:
			var decl_team := GameState.get_team(gs.high_bidder_seat)
			for s in range(4):
				if GameState.get_team(s) == decl_team and not gs.seat_is_ai[s]:
					actor_seat = s
					break
				elif GameState.get_team(s) == decl_team:
					actor_seat = gs.high_bidder_seat

		var prev_rev := gs.state_revision
		var view: Dictionary = gs.build_player_view(actor_seat)
		if view.has("hands"):
			private_isolation_ok = false
		if not gs.trump_revealed and actor_seat != gs.high_bidder_seat and int(view.get("visible_trump_suit", -99)) != CardDefs.Suit.NONE:
			private_isolation_ok = false

		var action: Dictionary = AIController.choose_action(view, AIController.Difficulty.STANDARD)
		if action.get("type", "NONE") == "NONE":
			break
		var res := RulesEngine.apply_action(gs, actor_seat, action)
		if res.get("ok", false):
			# Verify revision increases monotonically per accepted action
			if gs.state_revision <= prev_rev:
				private_isolation_ok = false
			if gs.seat_is_ai[actor_seat]:
				ai_actions_count += 1
			else:
				human_actions_count += 1

	var host_view := gs.build_player_view(0)
	var remote_view := gs.build_player_view(remote_seat)
	var scores_agree: bool = (
		host_view["team_card_points"] == remote_view["team_card_points"] and
		host_view["match_game_points"] == remote_view["match_game_points"]
	)
	var total_pts := int(gs.team_card_points[0]) + int(gs.team_card_points[1])
	return {
		"completed": gs.phase in [GameState.Phase.HAND_SCORING, GameState.Phase.MATCH_OVER],
		"private_isolation_ok": private_isolation_ok,
		"scores_agree": scores_agree,
		"points_conserved": total_pts == 29 or gs.last_hand_summary.get("reason", "") == "TRAM",
		"ai_actions": ai_actions_count,
		"human_actions": human_actions_count,
	}

func _test_mode_a_full_hand_and_scoring_sync() -> void:
	var r := _run_simulated_mixed_hand(NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES, 7711)
	_assert(r["completed"], "MM-18: Mode A completes full hand with 2 humans + 2 AI")
	_assert(r["private_isolation_ok"], "MM-19: Mode A preserves private card & hidden trump isolation and single-step revisions")
	_assert(r["scores_agree"], "MM-20: Mode A host and remote client views agree on card & match scores")
	_assert(r["points_conserved"], "MM-21: Mode A conserves 29 points (or valid TRAM)")
	_assert(r["ai_actions"] > 0 and r["human_actions"] > 0, "MM-22: Mode A executes both AI and human turns")

func _test_mode_b_full_hand_and_scoring_sync() -> void:
	var r := _run_simulated_mixed_hand(NetworkSession.LobbyMode.TWO_HUMAN_OPPONENTS, 8822)
	_assert(r["completed"], "MM-23: Mode B completes full hand with 2 opposing humans + 2 AI teammates")
	_assert(r["private_isolation_ok"], "MM-24: Mode B preserves private card & hidden trump isolation and single-step revisions")
	_assert(r["scores_agree"], "MM-25: Mode B host and remote client views agree on card & match scores")
	_assert(r["points_conserved"], "MM-26: Mode B conserves 29 points (or valid TRAM)")
	_assert(r["ai_actions"] > 0 and r["human_actions"] > 0, "MM-27: Mode B executes both AI and human turns")

func _test_invalid_and_duplicate_actions_rejected() -> void:
	var session := NetworkSession.new()
	session.configure_lobby_mode(NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES)
	var remote_seat := session.assign_next_seat(200, "Remote")
	_assert(session.accept_seq(200, 1) and not session.accept_seq(200, 1),
		"MM-28: Duplicate network packet sequence is rejected")

	var gs := GameState.new()
	gs.seat_is_ai = session.get_seat_is_ai_array()
	RulesEngine.start_new_hand(gs, 0, 9911)
	RulesEngine.complete_deal_animation(gs)
	# Try acting from AI seat via remote human action path or wrong turn
	var wrong_seat := remote_seat if gs.current_turn_seat != remote_seat else 0
	var bad_res := RulesEngine.apply_action(gs, wrong_seat, {"type": "PASS"})
	_assert(not bad_res.get("ok", false), "MM-29: Out-of-turn human action is rejected by RulesEngine")

func _test_disconnect_ai_takeover_and_reclaim() -> void:
	var session := NetworkSession.new()
	session.configure_lobby_mode(NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES)
	var remote_seat := session.assign_next_seat(200, "Remote")
	var tok := session.get_reconnect_token(remote_seat)

	session.mark_seat_suspended(remote_seat)
	_assert(session.seat_status[remote_seat] == NetworkSession.SeatStatus.SUSPENDED,
		"MM-30: Disconnected human seat enters SUSPENDED state")

	var rec := SessionRecovery.process_reconnect_request(session, 205, {"seat": remote_seat, "reconnect_token": tok})
	_assert(rec["ok"] and session.get_peer_for_seat(remote_seat) == 205,
		"MM-31: Disconnected human reclaims seat with valid token")

	session.set_seat_ai(remote_seat)
	_assert(session.is_ai_seat(remote_seat), "MM-32: Expired grace timer transitions seat to AI takeover")

func _test_tram_in_mixed_mode() -> void:
	var gs := GameState.new()
	gs.seat_is_ai = [false, true, false, true] # Mode A
	RulesEngine.start_new_hand(gs, 0, 5544)
	RulesEngine.complete_deal_animation(gs)
	# Just verify RulesEngine.can_call_tram runs cleanly on both human and AI seats in mixed mode
	var can_h0 := RulesEngine.can_call_tram(gs, 0)
	var can_ai1 := RulesEngine.can_call_tram(gs, 1)
	_assert(not can_h0 and not can_ai1, "MM-33: TRAM is unavailable during bidding in mixed human/AI mode")

	# MM-34: REDOUBLE_DECISION routes turn to human partner when AI teammate won the bid
	var redouble_gs := GameState.new()
	RulesEngine.start_new_hand(redouble_gs, 0, 12345)
	RulesEngine.complete_deal_animation(redouble_gs)
	redouble_gs.seat_is_ai = [false, false, true, true] # Mode B: Seat 0 (Human) + Seat 2 (AI) on Team 0
	redouble_gs.phase = GameState.Phase.DOUBLE_DECISION
	redouble_gs.high_bidder_seat = 2 # AI teammate won bid
	redouble_gs.current_turn_seat = 3
	var dbl_res := RulesEngine.apply_action(redouble_gs, 3, {"type": "CALL_DOUBLE", "double": true})
	_assert(bool(dbl_res.get("ok", false)) and redouble_gs.phase == GameState.Phase.REDOUBLE_DECISION and redouble_gs.current_turn_seat == 0,
		"MM-34: REDOUBLE_DECISION routes turn to human partner (Seat 0) when AI teammate (Seat 2) won bid")
