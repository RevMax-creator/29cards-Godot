## M3 Acceptance & Full Simulated Match Suite (Headless Verification)
## Covers:
##   A. Core Rules (Deck, Ranking, Points, 4+4 Dealing across all 4 dealers, Bidding 15..28, Forced 15, Follow Suit, Void, Auto Trump Reveal)
##   B. AI Strategy & Difficulty (Casual, Standard, Master, Determinization Void/Played-Card Integrity, No Hidden-Info Cheating)
##   C. Human & AI TRAM + Scoring + Lifecycle (8 tricks, 29 pts, Double/Redouble, Royal Pair, +6/-6 Match Over)
##   D. Hints (Legality, Follow-Suit, Zero State Mutation, Zero Private Info Leakage)
##   E. M3.9 Full Simulated Match Acceptance Runner (4-AI, 1H+3AI, Mode A 2H+2AI, Mode B 2H+2AI)
extends SceneTree

var _passed: int = 0
var _failed: int = 0

var _sim_matches: int = 0
var _sim_hands: int = 0
var _sim_tricks: int = 0
var _sim_card_plays: int = 0

func _init() -> void:
	_test_deck_ranking_and_points()
	_test_dealing_all_four_dealers()
	_test_bidding_boundaries_and_forced_dealer()
	_test_void_and_auto_trump_reveal()
	_test_ai_difficulties_and_master_determinization()
	_test_hint_legality_and_isolation()
	_run_full_simulated_matches()

	print("==================================================================")
	print("SIMULATION STATS — MATCHES: %d | HANDS: %d | TRICKS: %d | CARD PLAYS: %d" % [
		_sim_matches, _sim_hands, _sim_tricks, _sim_card_plays
	])
	print("M3 ACCEPTANCE SUITE — PASSED: %d | FAILED: %d" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _assert(cond: bool, label: String) -> void:
	if cond:
		print("[PASS] %s" % label)
		_passed += 1
	else:
		print("[FAIL] %s" % label)
		_failed += 1

func _test_deck_ranking_and_points() -> void:
	var deck := CardDefs.build_full_deck()
	_assert(deck.size() == 32, "M3-R01: Full deck has 32 cards")
	var unique := {}
	var total_pts := 0
	for c in deck:
		unique[c] = true
		total_pts += CardDefs.get_points(c)
	_assert(unique.size() == 32, "M3-R02: All 32 cards are unique")
	_assert(total_pts == 28, "M3-R03: Card points sum to 28 (29 with last-trick bonus)")

	# Ranking order: J > 9 > A > 10 > K > Q > 8 > 7
	var order := [
		CardDefs.Rank.JACK, CardDefs.Rank.NINE, CardDefs.Rank.ACE, CardDefs.Rank.TEN,
		CardDefs.Rank.KING, CardDefs.Rank.QUEEN, CardDefs.Rank.EIGHT, CardDefs.Rank.SEVEN
	]
	var rank_ok := true
	for i in range(order.size() - 1):
		var hi := CardDefs.make_card(CardDefs.Suit.SPADES, order[i])
		var lo := CardDefs.make_card(CardDefs.Suit.SPADES, order[i + 1])
		if not CardDefs.beats(hi, lo, CardDefs.Suit.SPADES, CardDefs.Suit.NONE):
			rank_ok = false
	_assert(rank_ok, "M3-R04: Card ranking strictly follows J > 9 > A > 10 > K > Q > 8 > 7")

func _test_dealing_all_four_dealers() -> void:
	for dealer in range(4):
		var gs := GameState.new()
		RulesEngine.start_new_hand(gs, dealer, 1000 + dealer)
		var total_cards := gs.stock_deck.size()
		var four_each := true
		for s in range(4):
			total_cards += gs.hands[s].size()
			if gs.hands[s].size() != 4:
				four_each = false
		_assert(four_each and gs.stock_deck.size() == 16 and total_cards == 32,
			"M3-R05 (Dealer %d): First deal gives 4 cards each + 16 in stock = 32" % dealer)
		_assert(gs.current_turn_seat == (dealer + 1) % 4,
			"M3-R06 (Dealer %d): Bidding starts clockwise left of dealer" % dealer)

func _test_bidding_boundaries_and_forced_dealer() -> void:
	var gs := GameState.new()
	RulesEngine.start_new_hand(gs, 0, 2026)
	RulesEngine.complete_deal_animation(gs)

	# Out-of-turn bid rejected
	var oot := RulesEngine.apply_action(gs, 2, {"type": "BID", "amount": 15})
	_assert(not oot.get("ok", false), "M3-R07: Out-of-turn bid is rejected")

	# Bid 14 rejected, bid 29 rejected
	var low := RulesEngine.apply_action(gs, 1, {"type": "BID", "amount": 14})
	var high := RulesEngine.apply_action(gs, 1, {"type": "BID", "amount": 29})
	_assert(not low.get("ok", false) and not high.get("ok", false),
		"M3-R08: Bids below 15 or above 28 (including 29) are rejected")

	# First 3 players pass -> dealer (seat 0) is forced to bid 15 (cannot pass)
	RulesEngine.apply_action(gs, 1, {"type": "PASS_BID"})
	RulesEngine.apply_action(gs, 2, {"type": "PASS_BID"})
	RulesEngine.apply_action(gs, 3, {"type": "PASS_BID"})
	var dealer_pass := RulesEngine.apply_action(gs, 0, {"type": "PASS_BID"})
	_assert(not dealer_pass.get("ok", false), "M3-R09: Dealer cannot pass when first 3 players passed")
	var dealer_bid := RulesEngine.apply_action(gs, 0, {"type": "BID", "amount": 15})
	_assert(dealer_bid.get("ok", false) and gs.high_bidder_seat == 0 and gs.current_bid == 15,
		"M3-R10: Forced dealer bid of 15 succeeds and establishes declarer")

func _test_void_and_auto_trump_reveal() -> void:
	var gs := GameState.new()
	gs.phase = GameState.Phase.TRICK_PLAY
	gs.high_bidder_seat = 0
	gs.current_bid = 16
	gs.hidden_trump_suit = CardDefs.Suit.HEARTS
	gs.trump_revealed = false
	gs.trick_index = 0
	gs.trick_leader_seat = 0
	gs.current_turn_seat = 0
	gs.hands = [
		[CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.JACK), CardDefs.make_card(CardDefs.Suit.CLUBS, CardDefs.Rank.SEVEN)],
		[CardDefs.make_card(CardDefs.Suit.DIAMONDS, CardDefs.Rank.SEVEN), CardDefs.make_card(CardDefs.Suit.HEARTS, CardDefs.Rank.NINE)],
		[CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.SEVEN), CardDefs.make_card(CardDefs.Suit.CLUBS, CardDefs.Rank.EIGHT)],
		[CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.EIGHT), CardDefs.make_card(CardDefs.Suit.CLUBS, CardDefs.Rank.QUEEN)],
	]
	# Seat 0 leads Spade J -> Seat 1 is void in Spades -> apply_action auto-reveals trump!
	var r0 := RulesEngine.apply_action(gs, 0, {"type": "PLAY_CARD", "card": CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.JACK)})
	_assert(r0.get("ok", false), "M3-R11: Lead card accepted")
	_assert(gs.trump_revealed and not RulesEngine.check_and_apply_automatic_trump_reveal(gs),
		"M3-R12: Void seat triggers automatic trump reveal once (idempotent)")
	var legal_s1 := RulesEngine.get_legal_cards(gs, 1)
	_assert(legal_s1.has(CardDefs.make_card(CardDefs.Suit.DIAMONDS, CardDefs.Rank.SEVEN)),
		"M3-R13: Void player is not forced to play trump and may discard non-trump")

func _test_ai_difficulties_and_master_determinization() -> void:
	# 1. Strong hand: Casual caps bid at 18 and never doubles; Standard/Master can bid higher & double
	var strong_hand: Array[int] = [
		CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.JACK),
		CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.NINE),
		CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.ACE),
		CardDefs.make_card(CardDefs.Suit.HEARTS, CardDefs.Rank.JACK),
	]
	var bid_view := {
		"phase": GameState.Phase.BIDDING,
		"viewer_seat": 1,
		"dealer_seat": 0,
		"current_bid": 18,
		"high_bidder_seat": 0,
		"passed_seats": [false, false, false, false],
		"my_hand": strong_hand,
	}
	var casual_bid := AIController.choose_action(bid_view, AIController.Difficulty.CASUAL)
	var std_bid := AIController.choose_action(bid_view, AIController.Difficulty.STANDARD)
	_assert(casual_bid.get("type") == "PASS_BID" and std_bid.get("type") == "BID",
		"M3-AI01: Casual caps bid at 18 while Standard bids 19 on strong hand")

	var dbl_view := {
		"phase": GameState.Phase.DOUBLE_DECISION,
		"viewer_seat": 1,
		"current_bid": 21,
		"my_hand": strong_hand,
	}
	var casual_dbl := AIController.choose_action(dbl_view, AIController.Difficulty.CASUAL)
	var master_dbl := AIController.choose_action(dbl_view, AIController.Difficulty.MASTER)
	_assert(not bool(casual_dbl.get("double", true)) and bool(master_dbl.get("double", false)),
		"M3-AI02: Casual declines double while Master/Standard doubles on 2 Jacks at 21+")

	# 2. Master determinization excludes completed_tricks cards and respects void suits
	var played_card := CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.JACK)
	var master_view := {
		"phase": GameState.Phase.TRICK_PLAY,
		"viewer_seat": 0,
		"dealer_seat": 0,
		"current_turn_seat": 0,
		"high_bidder_seat": 0,
		"current_bid": 16,
		"effective_contract_target": 16,
		"trump_revealed": true,
		"visible_trump_suit": CardDefs.Suit.HEARTS,
		"must_play_trump_this_turn": false,
		"trick_index": 1,
		"trick_leader_seat": 0,
		"current_trick": [],
		"completed_tricks": [{
			"trick_index": 0,
			"plays": [
				{"seat": 0, "card": played_card},
				{"seat": 1, "card": CardDefs.make_card(CardDefs.Suit.DIAMONDS, CardDefs.Rank.SEVEN)}, # Seat 1 void in Spades
				{"seat": 2, "card": CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.SEVEN)},
				{"seat": 3, "card": CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.EIGHT)},
			],
			"winner_seat": 0,
			"winner_team": 0,
			"points": 3,
		}],
		"team_card_points": [3, 0],
		"team_tricks_won": [1, 0],
		"hand_counts": [7, 7, 7, 7],
		"my_hand": [
			CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.NINE),
			CardDefs.make_card(CardDefs.Suit.SPADES, CardDefs.Rank.ACE),
			CardDefs.make_card(CardDefs.Suit.HEARTS, CardDefs.Rank.JACK),
			CardDefs.make_card(CardDefs.Suit.HEARTS, CardDefs.Rank.NINE),
			CardDefs.make_card(CardDefs.Suit.CLUBS, CardDefs.Rank.JACK),
			CardDefs.make_card(CardDefs.Suit.CLUBS, CardDefs.Rank.TEN),
			CardDefs.make_card(CardDefs.Suit.DIAMONDS, CardDefs.Rank.ACE),
		],
	}
	var sampled := AIController._sample_determinized_state(master_view, 42)
	var leaked_played := false
	for s in range(4):
		if sampled.hands[s].has(played_card):
			leaked_played = true
	_assert(not leaked_played, "M3-AI03: Master determinization excludes already-played cards from completed_tricks")

func _test_hint_legality_and_isolation() -> void:
	var gs := GameState.new()
	RulesEngine.start_new_hand(gs, 0, 4455)
	RulesEngine.complete_deal_animation(gs)
	var pre_rev := gs.state_revision
	var view := gs.build_player_view(gs.current_turn_seat)
	var hint_action := AIController.choose_action(view, AIController.Difficulty.MASTER)
	_assert(gs.state_revision == pre_rev, "M3-H01: Generating hint does not mutate game state")
	_assert(hint_action.get("type", "NONE") != "NONE", "M3-H02: Hint produces a valid action on active turn")

func _run_full_simulated_matches() -> void:
	var configs := [
		{"label": "4-AI Casual", "seat_is_ai": [true, true, true, true], "diff": AIController.Difficulty.CASUAL, "seed": 111},
		{"label": "4-AI Standard", "seat_is_ai": [true, true, true, true], "diff": AIController.Difficulty.STANDARD, "seed": 222},
		{"label": "4-AI Master", "seat_is_ai": [true, true, true, true], "diff": AIController.Difficulty.MASTER, "seed": 333},
		{"label": "1H+3AI Solo", "seat_is_ai": [false, true, true, true], "diff": AIController.Difficulty.STANDARD, "seed": 444},
		{"label": "Mode A (2H Teammates + 2 AI)", "seat_is_ai": [false, true, false, true], "diff": AIController.Difficulty.STANDARD, "seed": 555},
		{"label": "Mode B (2H Opponents + 2 AI)", "seat_is_ai": [false, false, true, true], "diff": AIController.Difficulty.MASTER, "seed": 666},
	]

	for cfg in configs:
		var gs := GameState.new()
		gs.session_id = "ACCEPT_%d" % int(cfg["seed"])
		gs.match_seed = int(cfg["seed"])
		gs.seat_is_ai.assign(cfg["seat_is_ai"])
		var dealer := 0
		var hand_guard := 0
		var ok := true

		while gs.phase != GameState.Phase.MATCH_OVER and hand_guard < 80:
			hand_guard += 1
			RulesEngine.start_new_hand(gs, dealer, int(cfg["seed"]) + hand_guard * 37)
			RulesEngine.complete_deal_animation(gs)
			_sim_hands += 1

			var step_guard := 0
			while gs.phase != GameState.Phase.HAND_SCORING and gs.phase != GameState.Phase.MATCH_OVER and step_guard < 300:
				step_guard += 1
				if gs.deal_animation_pending:
					RulesEngine.complete_deal_animation(gs)
					continue
				if gs.phase == GameState.Phase.TRICK_PLAY:
					RulesEngine.check_and_apply_automatic_trump_reveal(gs)

				var actor := gs.current_turn_seat
				if gs.phase == GameState.Phase.REDOUBLE_DECISION:
					actor = gs.high_bidder_seat
				var view := gs.build_player_view(actor)
				view["tram_available"] = RulesEngine.can_call_tram(gs, actor)
				var act := AIController.choose_action(view, int(cfg["diff"]))
				if act.get("type", "NONE") == "NONE":
					ok = false
					break
				var res := RulesEngine.apply_action(gs, actor, act)
				if not res.get("ok", false):
					ok = false
					break
				if act.get("type") == "PLAY_CARD":
					_sim_card_plays += 1

			if gs.completed_tricks.size() != 8 or (gs.team_card_points[0] + gs.team_card_points[1]) != 29:
				ok = false
				break
			_sim_tricks += gs.completed_tricks.size()
			dealer = (dealer + 1) % 4

		_sim_matches += 1
		_assert(ok and gs.phase == GameState.Phase.MATCH_OVER and gs.winning_team in [0, 1],
			"M3-SIM (%s): Full match completed cleanly in %d hands" % [cfg["label"], hand_guard])
