## SignalingClient — WebSocket client for WebRTC signaling (SDP + ICE relay).
##
## Connects to the external signaling server (see /signaling_server/server.js).
## Handles:
##   - Room creation / joining
##   - SDP offer / answer exchange
##   - ICE candidate trickle
##
## This class only does signaling; it does not handle game data.
## Implementation status: IMPLEMENTED — NOT PHYSICALLY VERIFIED ON DEVICE.
class_name SignalingClient
extends Node

signal room_created(room_code: String)
signal room_joined(room_code: String, peer_seat: int)
signal room_full()
signal room_not_found()
signal sdp_received(from_seat: int, sdp_type: String, sdp: String)
signal ice_received(from_seat: int, candidate: String, sdp_mid: String, sdp_mline_index: int)
signal peer_joined(seat: int)
signal peer_left(seat: int)
signal signaling_error(description: String)

var _ws: WebSocketPeer = null
var _url: String = ""
var _connected: bool = false
## Messages sent before the WebSocket finished opening; flushed once open.
var _outbox: Array[String] = []
var local_seat: int = -1
var room_code: String = ""

func _process(_delta: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	var ws_state: WebSocketPeer.State = _ws.get_ready_state()
	match ws_state:
		WebSocketPeer.STATE_OPEN:
			if not _connected:
				_connected = true
				for text in _outbox:
					_ws.send_text(text)
				_outbox.clear()
		WebSocketPeer.STATE_CLOSED:
			if _connected:
				signaling_error.emit("Lost connection to the game server.")
			else:
				signaling_error.emit("Could not reach the game server (%s). Check the internet connection and the server address in Settings." % _url)
			_connected = false
			_ws = null
			return
		WebSocketPeer.STATE_CONNECTING:
			return
	while _ws.get_available_packet_count() > 0:
		var pkt: PackedByteArray = _ws.get_packet()
		_handle_message(pkt)

## Connect to the signaling server. URL example: "wss://signal.yourdomain.com"
func connect_to_server(server_url: String) -> Error:
	_url = server_url
	_ws = WebSocketPeer.new()
	_ws.supported_protocols = PackedStringArray(["29cards-sig"])
	var err: Error = _ws.connect_to_url(_url)
	if err != OK:
		signaling_error.emit("SignalingClient: could not connect to %s — %s" % [_url, error_string(err)])
	return err

func disconnect_from_server() -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	_connected = false
	_outbox.clear()

## Ask the server to create a new room. The server replies with SIG_ROOM_CREATED.
func request_create_room() -> void:
	_send({
		"type": int(NetworkProtocol.MsgType.SIG_ROOM_CREATE),
	})

## Ask the server to join an existing room by code.
func request_join_room(code: String) -> void:
	room_code = code
	_send({
		"type":      int(NetworkProtocol.MsgType.SIG_ROOM_JOIN),
		"room_code": code,
	})

## Relay an SDP offer or answer to another peer via the server.
func send_sdp(to_seat: int, sdp_type: String, sdp: String) -> void:
	_send({
		"type":      int(NetworkProtocol.MsgType.SIG_SDP_OFFER if sdp_type == "offer" else NetworkProtocol.MsgType.SIG_SDP_ANSWER),
		"room_code": room_code,
		"from_seat": local_seat,
		"to_seat":   to_seat,
		"sdp_type":  sdp_type,
		"sdp":       sdp,
	})

## Relay an ICE candidate to another peer via the server.
func send_ice(to_seat: int, candidate: String, sdp_mid: String, sdp_mline_index: int) -> void:
	_send({
		"type":            int(NetworkProtocol.MsgType.SIG_ICE_CANDIDATE),
		"room_code":       room_code,
		"from_seat":       local_seat,
		"to_seat":         to_seat,
		"candidate":       candidate,
		"sdp_mid":         sdp_mid,
		"sdp_mline_index": sdp_mline_index,
	})

func _handle_message(raw: PackedByteArray) -> void:
	var text: String = raw.get_string_from_utf8()
	var msg: Variant = JSON.parse_string(text)
	if typeof(msg) != TYPE_DICTIONARY:
		return
	var t: int = int(msg.get("type", -1))
	match t:
		int(NetworkProtocol.MsgType.SIG_ROOM_CREATED):
			room_code = str(msg.get("room_code", ""))
			local_seat = int(msg.get("your_seat", 0))
			room_created.emit(room_code)
		int(NetworkProtocol.MsgType.SIG_ROOM_JOINED):
			room_code = str(msg.get("room_code", ""))
			local_seat = int(msg.get("your_seat", -1))
			room_joined.emit(room_code, local_seat)
		int(NetworkProtocol.MsgType.SIG_ROOM_FULL):
			room_full.emit()
		int(NetworkProtocol.MsgType.SIG_ROOM_NOT_FOUND):
			room_not_found.emit()
		int(NetworkProtocol.MsgType.SIG_SDP_OFFER), int(NetworkProtocol.MsgType.SIG_SDP_ANSWER):
			sdp_received.emit(int(msg.get("from_seat", -1)), str(msg.get("sdp_type", "offer")), str(msg.get("sdp", "")))
		int(NetworkProtocol.MsgType.SIG_ICE_CANDIDATE):
			ice_received.emit(int(msg.get("from_seat", -1)), str(msg.get("candidate", "")), str(msg.get("sdp_mid", "")), int(msg.get("sdp_mline_index", 0)))
		int(NetworkProtocol.MsgType.SIG_PEER_JOINED):
			peer_joined.emit(int(msg.get("seat", -1)))
		int(NetworkProtocol.MsgType.SIG_PEER_LEFT):
			peer_left.emit(int(msg.get("seat", -1)))

func _send(msg: Dictionary) -> void:
	if _ws == null:
		return
	var text: String = JSON.stringify(msg)
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(text)
	else:
		_outbox.append(text)
