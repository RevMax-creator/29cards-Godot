## NetworkSession — host-side seat and peer bookkeeping for one match session.
##
## Responsibilities:
##   - Maps transport peer_id <-> seat number.
##   - Supports 3 lobby modes:
##       FOUR_HUMAN          (seats 0,1,2,3 human)
##       TWO_HUMAN_TEAMMATES (Mode A: seats 0,2 human [Team 0]; seats 1,3 AI [Team 1])
##       TWO_HUMAN_OPPONENTS (Mode B: seats 0,1 human [Team 0 vs 1]; seats 2,3 AI)
##   - Prevents AI seats from receiving reconnect tokens or fake peer IDs.
##   - Prevents two controllers from being assigned to one seat.
##   - Tracks per-peer sequence numbers for duplicate detection.
##   - Tracks migration epochs to reject stale migration messages.
class_name NetworkSession
extends RefCounted

enum SeatStatus {
	EMPTY      = 0,
	HUMAN      = 1,
	AI         = 2,
	SUSPENDED  = 3,   # disconnected, grace period running
}

enum LobbyMode {
	FOUR_HUMAN          = 0,
	TWO_HUMAN_TEAMMATES = 1,   # Mode A: Seat 0 (Host) + Seat 2 (Human) vs Seat 1 (AI) + Seat 3 (AI)
	TWO_HUMAN_OPPONENTS = 2,   # Mode B: Seat 0 (Host) + Seat 2 (AI) vs Seat 1 (Human) + Seat 3 (AI)
}

const MAX_SEATS: int = 4
const RECONNECT_TOKEN_BYTES: int = 16

var match_id: String = ""
var session_id: String = ""
var migration_epoch: int = 0
var lobby_mode: LobbyMode = LobbyMode.FOUR_HUMAN

## peer_id -> seat. peer_id 1 is always the host itself.
var peer_to_seat: Dictionary = {}     # int -> int
var seat_to_peer: Dictionary = {}     # int -> int
var seat_status: Array[SeatStatus] = []
var seat_names: Array[String] = ["Host", "", "", ""]
var seat_ready: Array[bool] = [true, false, false, false]
var seat_reconnect_tokens: Dictionary = {}   # seat(int) -> token(String) (human seats only)

## Per-peer incoming sequence tracking for duplicate rejection.
var _peer_last_seq: Dictionary = {}   # peer_id(int) -> last accepted seq(int)

func _init() -> void:
	seat_status.resize(MAX_SEATS)
	for i in MAX_SEATS:
		seat_status[i] = SeatStatus.EMPTY
	# Host always occupies seat 0 with peer_id 1
	seat_to_peer[0] = 1
	peer_to_seat[1] = 0
	seat_status[0] = SeatStatus.HUMAN
	seat_names[0] = "Host"
	seat_ready[0] = true

static func get_ai_seats_for_mode(mode: LobbyMode) -> Array[int]:
	match mode:
		LobbyMode.TWO_HUMAN_TEAMMATES:
			return [1, 3]
		LobbyMode.TWO_HUMAN_OPPONENTS:
			return [2, 3]
		_:
			return []

static func get_human_seats_for_mode(mode: LobbyMode) -> Array[int]:
	match mode:
		LobbyMode.TWO_HUMAN_TEAMMATES:
			return [0, 2]
		LobbyMode.TWO_HUMAN_OPPONENTS:
			return [0, 1]
		_:
			return [0, 1, 2, 3]

## Configure lobby mode before match starts, preserving any connected remote humans
## if they fit in the target mode. Returns false if too many humans are connected.
func configure_lobby_mode(mode: LobbyMode) -> bool:
	var target_humans: Array[int] = get_human_seats_for_mode(mode)
	var target_ais: Array[int] = get_ai_seats_for_mode(mode)

	# Collect currently connected remote human peers (exclude host peer_id 1).
	var remote_peers: Array[Dictionary] = []
	for seat in range(1, MAX_SEATS):
		if seat_status[seat] == SeatStatus.HUMAN and seat_to_peer.has(seat):
			remote_peers.append({
				"peer_id": int(seat_to_peer[seat]),
				"name": seat_names[seat],
				"ready": seat_ready[seat],
				"token": str(seat_reconnect_tokens.get(seat, "")),
			})

	# Check capacity: remote_peers must fit in target_humans excluding seat 0.
	if remote_peers.size() > target_humans.size() - 1:
		return false

	lobby_mode = mode

	# Clear non-host seats first.
	for seat in range(1, MAX_SEATS):
		if seat_to_peer.has(seat):
			var old_pid: int = int(seat_to_peer[seat])
			peer_to_seat.erase(old_pid)
			seat_to_peer.erase(seat)
		seat_reconnect_tokens.erase(seat)
		seat_ready[seat] = false
		seat_names[seat] = ""
		seat_status[seat] = SeatStatus.EMPTY

	# Lock AI seats explicitly (no peer_id, no reconnect token).
	for ai_seat in target_ais:
		seat_status[ai_seat] = SeatStatus.AI
		seat_names[ai_seat] = "AI Partner" if GameState.get_team(ai_seat) == 0 else "AI Bot"
		seat_ready[ai_seat] = true

	# Re-seat any already-connected remote humans into the target human seats.
	var available_remote_seats: Array[int] = []
	for s in target_humans:
		if s != 0:
			available_remote_seats.append(s)

	for i in range(remote_peers.size()):
		var r: Dictionary = remote_peers[i]
		var new_seat: int = available_remote_seats[i]
		var pid: int = int(r["peer_id"])
		seat_to_peer[new_seat] = pid
		peer_to_seat[pid] = new_seat
		seat_status[new_seat] = SeatStatus.HUMAN
		seat_names[new_seat] = str(r["name"])
		seat_ready[new_seat] = bool(r["ready"])
		var tok: String = str(r["token"])
		seat_reconnect_tokens[new_seat] = tok if not tok.is_empty() else _generate_token()

	return true

# ── Seat assignment ────────────────────────────────────────────────────────
## Assigns the next EMPTY human seat for peer_id, or -1 if full / already assigned.
func assign_next_seat(peer_id: int, player_name: String = "") -> int:
	if peer_to_seat.has(peer_id):
		return int(peer_to_seat[peer_id])
	var allowed_humans: Array[int] = get_human_seats_for_mode(lobby_mode)
	for seat in allowed_humans:
		if seat_status[seat] == SeatStatus.EMPTY:
			seat_to_peer[seat] = peer_id
			peer_to_seat[peer_id] = seat
			seat_status[seat] = SeatStatus.HUMAN
			seat_names[seat] = player_name if not player_name.is_empty() else ("Player %d" % (seat + 1))
			seat_ready[seat] = false
			seat_reconnect_tokens[seat] = _generate_token()
			return seat
	return -1   # full

## Release a human seat when a peer leaves before the match begins.
func release_pre_match_seat(peer_id: int) -> int:
	if not peer_to_seat.has(peer_id):
		return -1
	var seat: int = int(peer_to_seat[peer_id])
	if seat == 0:
		return -1
	peer_to_seat.erase(peer_id)
	seat_to_peer.erase(seat)
	seat_reconnect_tokens.erase(seat)
	seat_ready[seat] = false
	seat_names[seat] = ""
	seat_status[seat] = SeatStatus.EMPTY
	return seat

func set_seat_ready(seat: int, ready: bool) -> void:
	if seat < 0 or seat >= MAX_SEATS:
		return
	if seat_status[seat] == SeatStatus.HUMAN:
		seat_ready[seat] = ready

## True only when zero seats are EMPTY/SUSPENDED and every HUMAN seat is ready.
func can_start_match() -> bool:
	for seat in range(MAX_SEATS):
		if seat_status[seat] == SeatStatus.EMPTY or seat_status[seat] == SeatStatus.SUSPENDED:
			return false
		if seat_status[seat] == SeatStatus.HUMAN and not seat_ready[seat]:
			return false
	return true

## Mark a seat as AI-controlled (called when grace timer expires during a match).
func set_seat_ai(seat: int) -> void:
	seat_status[seat] = SeatStatus.AI
	var old_peer: int = int(seat_to_peer.get(seat, -1))
	if old_peer > 0:
		peer_to_seat.erase(old_peer)
		seat_to_peer.erase(seat)
	seat_reconnect_tokens.erase(seat)

func mark_seat_suspended(seat: int) -> void:
	seat_status[seat] = SeatStatus.SUSPENDED

func mark_seat_reconnected(seat: int, peer_id: int) -> void:
	seat_to_peer[seat] = peer_id
	peer_to_seat[peer_id] = seat
	seat_status[seat] = SeatStatus.HUMAN

func get_seat_for_peer(peer_id: int) -> int:
	return int(peer_to_seat.get(peer_id, -1))

func get_peer_for_seat(seat: int) -> int:
	return int(seat_to_peer.get(seat, -1))

func is_ai_seat(seat: int) -> bool:
	if seat < 0 or seat >= MAX_SEATS:
		return false
	return seat_status[seat] == SeatStatus.AI

func get_seat_is_ai_array() -> Array[bool]:
	var arr: Array[bool] = []
	for s in range(MAX_SEATS):
		arr.append(seat_status[s] == SeatStatus.AI)
	return arr

func is_full() -> bool:
	for seat in range(MAX_SEATS):
		if seat_status[seat] == SeatStatus.EMPTY:
			return false
	return true

func human_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	for peer_id in peer_to_seat.keys():
		if int(peer_id) == 1:
			continue   # host itself; handled separately
		ids.append(int(peer_id))
	return ids

# ── Reconnect tokens ─────────────────────────────────────────────────────────
func validate_reconnect_token(seat: int, token: String) -> bool:
	if seat_status[seat] == SeatStatus.AI or token.is_empty():
		return false
	return str(seat_reconnect_tokens.get(seat, "")) == token

func get_reconnect_token(seat: int) -> String:
	if seat_status[seat] == SeatStatus.AI:
		return ""
	return str(seat_reconnect_tokens.get(seat, ""))

# ── Sequence / duplicate rejection ────────────────────────────────────────────
func accept_seq(peer_id: int, seq: int) -> bool:
	var last: int = int(_peer_last_seq.get(peer_id, -1))
	if seq <= last and seq != 0:
		return false
	_peer_last_seq[peer_id] = seq
	return true

# ── Migration ─────────────────────────────────────────────────────────────────
func next_migration_epoch() -> int:
	migration_epoch += 1
	return migration_epoch

# ── Private helpers ───────────────────────────────────────────────────────────
func _generate_token() -> String:
	var crypto := Crypto.new()
	return crypto.generate_random_bytes(RECONNECT_TOKEN_BYTES).hex_encode()

# ── Lobby snapshot (safe for clients) ─────────────────────────────────────────
func build_lobby_snapshot() -> Dictionary:
	var seats: Array[Dictionary] = []
	for s in range(MAX_SEATS):
		seats.append({
			"seat": s,
			"team": GameState.get_team(s),
			"status": int(seat_status[s]),
			"name": seat_names[s],
			"ready": seat_ready[s],
			"is_ai": seat_status[s] == SeatStatus.AI,
		})
	return {
		"lobby_mode": int(lobby_mode),
		"can_start": can_start_match(),
		"seats": seats,
	}

# ── Serialisation (for host migration handshake) ───────────────────────────
func to_dict() -> Dictionary:
	return {
		"match_id":              match_id,
		"session_id":            session_id,
		"migration_epoch":       migration_epoch,
		"lobby_mode":            int(lobby_mode),
		"peer_to_seat":          peer_to_seat.duplicate(),
		"seat_to_peer":          seat_to_peer.duplicate(),
		"seat_status":           seat_status.map(func(s: SeatStatus) -> int: return int(s)),
		"seat_names":            seat_names.duplicate(),
		"seat_ready":            seat_ready.duplicate(),
		"seat_reconnect_tokens": seat_reconnect_tokens.duplicate(),
	}

static func from_dict(d: Dictionary) -> NetworkSession:
	var ns := NetworkSession.new()
	ns.match_id        = str(d.get("match_id", ""))
	ns.session_id      = str(d.get("session_id", ""))
	ns.migration_epoch = int(d.get("migration_epoch", 0))
	ns.lobby_mode      = int(d.get("lobby_mode", 0)) as LobbyMode
	ns.peer_to_seat.assign(d.get("peer_to_seat", {}))
	ns.seat_to_peer.assign(d.get("seat_to_peer", {}))
	var raw_status: Array = d.get("seat_status", [])
	for i in range(mini(NetworkSession.MAX_SEATS, raw_status.size())):
		ns.seat_status[i] = int(raw_status[i]) as SeatStatus
	var raw_names: Array = d.get("seat_names", [])
	for i in range(mini(NetworkSession.MAX_SEATS, raw_names.size())):
		ns.seat_names[i] = str(raw_names[i])
	var raw_ready: Array = d.get("seat_ready", [])
	for i in range(mini(NetworkSession.MAX_SEATS, raw_ready.size())):
		ns.seat_ready[i] = bool(raw_ready[i])
	ns.seat_reconnect_tokens.assign(d.get("seat_reconnect_tokens", {}))
	return ns
