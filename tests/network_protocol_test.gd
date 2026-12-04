extends SceneTree

var _passed: int = 0
var _failed: int = 0

func _init() -> void:
	_test_protocol_roundtrip()
	_test_protocol_rejects_bad_magic_and_version()
	_test_protocol_rejects_missing_keys()
	_test_hidden_info_projection()
	_test_session_recovery_handshake()

	print("==================================================================")
	print("NETWORK PROTOCOL TESTS — PASSED: %d | FAILED: %d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _assert(cond: bool, label: String) -> void:
	if cond:
		print("[PASS] %s" % label)
		_passed += 1
	else:
		print("[FAIL] %s" % label)
		_failed += 1

func _test_protocol_roundtrip() -> void:
	var env := NetworkProtocol.build(
		NetworkProtocol.MsgType.ACTION_REQUEST,
		2,
		{"action": {"type": "BID", "amount": 18}},
		"MATCH_1",
		"SESS_1",
		42
	)
	var raw := NetworkProtocol.serialise(env)
	var parsed: Variant = NetworkProtocol.parse(raw)
	_assert(parsed != null and NetworkProtocol.is_valid(parsed), "NP-01: Valid envelope serialises and parses")
	_assert(int(parsed["sender"]) == 2 and int(parsed["seq"]) == 42, "NP-02: Sender seat and seq preserved")
	var action: Variant = NetworkProtocol.payload_get(parsed, "action", {})
	_assert(typeof(action) == TYPE_DICTIONARY and int(action.get("amount", 0)) == 18, "NP-03: Typed payload_get extracts nested payload")

func _test_protocol_rejects_bad_magic_and_version() -> void:
	var bad_magic := JSON.stringify({"v": 1, "magic": "FAKE", "type": 10, "sender": 0, "seq": 1, "payload": {}}).to_utf8_buffer()
	_assert(NetworkProtocol.parse(bad_magic) == null, "NP-04: Rejects invalid magic header")

	var bad_ver := JSON.stringify({"v": 99, "magic": "29CARDS", "type": 10, "sender": 0, "seq": 1, "payload": {}}).to_utf8_buffer()
	_assert(NetworkProtocol.parse(bad_ver) == null, "NP-05: Rejects unsupported protocol version")

func _test_protocol_rejects_missing_keys() -> void:
	var incomplete := {"v": 1, "magic": "29CARDS", "type": 10}
	_assert(not NetworkProtocol.is_valid(incomplete), "NP-06: is_valid rejects envelope missing required keys")

func _test_hidden_info_projection() -> void:
	var gs := GameState.new()
	RulesEngine.start_new_hand(gs, 0, 12345)
	gs.hidden_trump_suit = 2 # Hearts
	gs.trump_revealed = false
	gs.high_bidder_seat = 0

	var view_seat_1: Dictionary = gs.build_player_view(1)
	_assert(int(view_seat_1.get("visible_trump_suit", -99)) == CardDefs.Suit.NONE, "NP-07: Non-bidder view hides unrevealed hidden trump")
	var hands_visible: Variant = view_seat_1.get("hands", null)
	_assert(hands_visible == null, "NP-08: build_player_view never exposes raw all-hands array")
	_assert(view_seat_1.has("my_hand"), "NP-09: build_player_view exposes only my_hand")

func _test_session_recovery_handshake() -> void:
	var session := NetworkSession.new()
	var seat := session.assign_next_seat(101)
	var token := session.get_reconnect_token(seat)

	var bad_tok := SessionRecovery.process_reconnect_request(session, 102, {"seat": seat, "reconnect_token": "wrong"})
	_assert(not bad_tok["ok"] and bad_tok["error"] == "ERR_INVALID_TOKEN", "NP-10: Rejects wrong reconnect token")

	var empty_seat := SessionRecovery.process_reconnect_request(session, 102, {"seat": 3, "reconnect_token": token})
	_assert(not empty_seat["ok"] and empty_seat["error"] == "ERR_SEAT_EMPTY", "NP-11: Rejects reconnect to empty seat")

	session.mark_seat_suspended(seat)
	var ok_res := SessionRecovery.process_reconnect_request(session, 102, {"seat": seat, "reconnect_token": token})
	_assert(ok_res["ok"] and int(ok_res["seat"]) == seat, "NP-12: Valid reconnect token restores seat and updates peer_id")
	_assert(session.get_peer_for_seat(seat) == 102, "NP-13: Reconnected seat maps to new peer_id")
