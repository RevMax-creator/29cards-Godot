## SessionRecovery — host-side reconnection handshake.
##
## When a client reconnects after a grace-period disconnect:
## 1. Client sends RECONNECT_REQUEST with its reconnect_token and seat claim.
## 2. Host validates the token against NetworkSession.
## 3. Host calls handle_player_reconnect() on MultiplayerManager.
## 4. Host sends the client's current private view.
##
## This class is a stateless helper; it operates on the shared NetworkSession
## and MultiplayerManager references passed to it.
class_name SessionRecovery
extends RefCounted

## Validate and process a reconnect request.
## Returns a Dictionary: {"ok": bool, "error": String, "seat": int}
static func process_reconnect_request(
		session: NetworkSession,
		peer_id: int,
		payload: Dictionary) -> Dictionary:

	var claimed_seat: int = int(payload.get("seat", -1))
	var token: String     = str(payload.get("reconnect_token", ""))

	if claimed_seat < 0 or claimed_seat >= NetworkSession.MAX_SEATS:
		return {"ok": false, "error": "ERR_INVALID_SEAT", "seat": -1}

	if session.seat_status[claimed_seat] == NetworkSession.SeatStatus.EMPTY:
		return {"ok": false, "error": "ERR_SEAT_EMPTY", "seat": -1}

	if not session.validate_reconnect_token(claimed_seat, token):
		return {"ok": false, "error": "ERR_INVALID_TOKEN", "seat": -1}

	session.mark_seat_reconnected(claimed_seat, peer_id)
	return {"ok": true, "error": "", "seat": claimed_seat}
