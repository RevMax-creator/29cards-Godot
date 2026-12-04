extends SceneTree

var _passed: int = 0
var _failed: int = 0

func _init() -> void:
	_test_seat_assignment_and_full()
	_test_duplicate_seq_suppression()
	_test_ai_takeover_and_suspension()
	_test_migration_epoch_and_serialization()
	_test_mixed_lobby_modes()

	print("==================================================================")
	print("NETWORK SESSION TESTS — PASSED: %d | FAILED: %d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _assert(cond: bool, label: String) -> void:
	if cond:
		print("[PASS] %s" % label)
		_passed += 1
	else:
		print("[FAIL] %s" % label)
		_failed += 1

func _test_seat_assignment_and_full() -> void:
	var session := NetworkSession.new()
	_assert(session.get_seat_for_peer(1) == 0, "NS-01: Host occupies seat 0 with peer_id 1")
	_assert(not session.is_full(), "NS-02: Fresh session is not full")

	var s1 := session.assign_next_seat(20)
	var s2 := session.assign_next_seat(21)
	var s3 := session.assign_next_seat(22)
	_assert(s1 == 1 and s2 == 2 and s3 == 3, "NS-03: Assigns seats 1, 2, 3 sequentially")
	_assert(session.is_full(), "NS-04: Session reports full after 4 seats occupied")
	_assert(session.assign_next_seat(23) == -1, "NS-05: 5th peer rejected with -1")

func _test_duplicate_seq_suppression() -> void:
	var session := NetworkSession.new()
	_assert(session.accept_seq(20, 1), "NS-06: Accepts first seq=1")
	_assert(session.accept_seq(20, 2), "NS-07: Accepts monotonic seq=2")
	_assert(not session.accept_seq(20, 2), "NS-08: Rejects duplicate seq=2")
	_assert(not session.accept_seq(20, 1), "NS-09: Rejects out-of-order seq=1")

func _test_ai_takeover_and_suspension() -> void:
	var session := NetworkSession.new()
	var s1 := session.assign_next_seat(20)
	session.mark_seat_suspended(s1)
	_assert(session.seat_status[s1] == NetworkSession.SeatStatus.SUSPENDED, "NS-10: Seat transitions to SUSPENDED")
	session.set_seat_ai(s1)
	_assert(session.seat_status[s1] == NetworkSession.SeatStatus.AI, "NS-11: Seat transitions to AI after grace expiry")
	_assert(session.get_seat_for_peer(20) == -1, "NS-12: AI-controlled seat clears stale peer mapping")

func _test_migration_epoch_and_serialization() -> void:
	var session := NetworkSession.new()
	session.match_id = "MATCH_99"
	session.session_id = "SESS_99"
	session.assign_next_seat(30)
	var ep1 := session.next_migration_epoch()
	_assert(ep1 == 1, "NS-13: Migration epoch increments to 1")

	var d := session.to_dict()
	var restored := NetworkSession.from_dict(d)
	_assert(restored.match_id == "MATCH_99" and restored.migration_epoch == 1, "NS-14: NetworkSession serialises and deserialises cleanly")
	_assert(restored.get_seat_for_peer(30) == 1, "NS-15: Seat-to-peer mapping survives serialisation")

func _test_mixed_lobby_modes() -> void:
	var s := NetworkSession.new()
	s.configure_lobby_mode(NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES)
	var p := s.assign_next_seat(50, "P2")
	_assert(p == 2, "NS-16: TWO_HUMAN_TEAMMATES places 2nd human in Seat 2")
	_assert(s.configure_lobby_mode(NetworkSession.LobbyMode.TWO_HUMAN_OPPONENTS), "NS-17: Switching to TWO_HUMAN_OPPONENTS succeeds with 1 remote human")
	_assert(s.get_seat_for_peer(50) == 1, "NS-18: Switching mode re-seats remote human cleanly to Seat 1")
	_assert(s.get_reconnect_token(2).is_empty() and s.get_reconnect_token(3).is_empty(), "NS-19: AI seats have no reconnect tokens")
