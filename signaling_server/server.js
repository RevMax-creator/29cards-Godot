/**
 * 29 Cards — Minimal WebRTC Signaling Server
 *
 * Strictly handles room creation/joining, room expiry, and SDP/ICE relay.
 * Contains ZERO gameplay state or rules logic.
 *
 * Environment variables:
 *   PORT           - WebSocket listen port (default: 8080)
 *   ROOM_TTL_MS    - Room idle expiry in ms (default: 7200000 = 2 hours)
 *
 * Plain HTTP GET on any path answers 200 "ok" (health checks for hosting
 * platforms); WebSocket upgrades on the same port are the game clients.
 */

const crypto = require('crypto');
const http = require('http');
const { WebSocketServer } = require('ws');

const PORT = parseInt(process.env.PORT || '8080', 10);
const ROOM_TTL_MS = parseInt(process.env.ROOM_TTL_MS || String(2 * 60 * 60 * 1000), 10);
const MAX_PLAYERS = 4;

// Matches NetworkProtocol.MsgType in src/network/network_protocol.gd
const MSG = {
  SIG_ROOM_CREATE:    60,
  SIG_ROOM_CREATED:   61,
  SIG_ROOM_JOIN:      62,
  SIG_ROOM_JOINED:    63,
  SIG_ROOM_FULL:      64,
  SIG_ROOM_NOT_FOUND: 65,
  SIG_SDP_OFFER:      66,
  SIG_SDP_ANSWER:     67,
  SIG_ICE_CANDIDATE:  68,
  SIG_PEER_JOINED:    69,
  SIG_PEER_LEFT:      70,
};

/** @type {Map<string, { code: string, createdAt: number, lastActiveAt: number, peers: Map<number, import('ws').WebSocket> }>} */
const rooms = new Map();

function generateRoomCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let code = '';
  const bytes = crypto.randomBytes(6);
  for (let i = 0; i < 6; i++) {
    code += chars[bytes[i] % chars.length];
  }
  return rooms.has(code) ? generateRoomCode() : code;
}

function sendJson(ws, obj) {
  if (ws && ws.readyState === 1) {
    ws.send(JSON.stringify(obj));
  }
}

function cleanupRoomIfEmpty(room) {
  if (room.peers.size === 0) {
    rooms.delete(room.code);
  }
}

// Periodic expiry sweep
setInterval(() => {
  const now = Date.now();
  for (const [code, room] of rooms.entries()) {
    if (now - room.lastActiveAt > ROOM_TTL_MS) {
      for (const ws of room.peers.values()) {
        try { ws.close(1000, 'Room expired'); } catch (_) {}
      }
      rooms.delete(code);
    }
  }
}, 60_000).unref();

const httpServer = http.createServer((req, res) => {
  res.writeHead(200, { 'Content-Type': 'text/plain' });
  res.end(`ok ${rooms.size} rooms\n`);
});

const wss = new WebSocketServer({
  server: httpServer,
  maxPayload: 64 * 1024,
  handleProtocols: (protocols) => {
    if (protocols.has('29cards-sig')) return '29cards-sig';
    return false;
  },
});

// Drop connections that stopped answering (phones losing signal never close
// cleanly), so their seats free up.
const heartbeat = setInterval(() => {
  for (const ws of wss.clients) {
    if (ws.isAlive === false) {
      ws.terminate();
      continue;
    }
    ws.isAlive = false;
    try { ws.ping(); } catch (_) {}
  }
}, 30_000);
wss.on('close', () => clearInterval(heartbeat));

wss.on('connection', (ws) => {
  ws.isAlive = true;
  ws.on('pong', () => { ws.isAlive = true; });
  let boundRoomCode = null;
  let boundSeat = -1;

  ws.on('message', (raw) => {
    let msg;
    try {
      msg = JSON.parse(raw.toString('utf8'));
    } catch (_) {
      return;
    }
    if (!msg || typeof msg !== 'object') return;

    const type = Number(msg.type);

    if (type === MSG.SIG_ROOM_CREATE) {
      if (boundRoomCode) return; // one room per connection
      const code = generateRoomCode();
      const now = Date.now();
      const room = {
        code,
        createdAt: now,
        lastActiveAt: now,
        peers: new Map([[0, ws]]),
      };
      rooms.set(code, room);
      boundRoomCode = code;
      boundSeat = 0;
      sendJson(ws, {
        type: MSG.SIG_ROOM_CREATED,
        room_code: code,
        your_seat: 0,
      });
      return;
    }

    if (type === MSG.SIG_ROOM_JOIN) {
      if (boundRoomCode) return; // already in a room
      const code = String(msg.room_code || '').trim().toUpperCase();
      const room = rooms.get(code);
      if (!room) {
        sendJson(ws, { type: MSG.SIG_ROOM_NOT_FOUND, room_code: code });
        return;
      }
      let assignedSeat = -1;
      for (let s = 1; s < MAX_PLAYERS; s++) {
        if (!room.peers.has(s)) {
          assignedSeat = s;
          break;
        }
      }
      if (assignedSeat < 0) {
        sendJson(ws, { type: MSG.SIG_ROOM_FULL, room_code: code });
        return;
      }
      room.lastActiveAt = Date.now();
      room.peers.set(assignedSeat, ws);
      boundRoomCode = code;
      boundSeat = assignedSeat;

      sendJson(ws, {
        type: MSG.SIG_ROOM_JOINED,
        room_code: code,
        your_seat: assignedSeat,
      });

      // Notify host (seat 0) and existing peers that this seat joined
      for (const [seat, peerWs] of room.peers.entries()) {
        if (seat !== assignedSeat) {
          sendJson(peerWs, {
            type: MSG.SIG_PEER_JOINED,
            room_code: code,
            seat: assignedSeat,
          });
        }
      }
      return;
    }

    if (
      type === MSG.SIG_SDP_OFFER ||
      type === MSG.SIG_SDP_ANSWER ||
      type === MSG.SIG_ICE_CANDIDATE
    ) {
      const code = String(msg.room_code || boundRoomCode || '').trim().toUpperCase();
      const room = rooms.get(code);
      if (!room) return;
      room.lastActiveAt = Date.now();

      const targetSeat = Number(msg.to_seat);
      const targetWs = room.peers.get(targetSeat);
      if (targetWs) {
        sendJson(targetWs, {
          ...msg,
          from_seat: boundSeat,
        });
      }
    }
  });

  ws.on('close', () => {
    if (!boundRoomCode || boundSeat < 0) return;
    const room = rooms.get(boundRoomCode);
    if (!room) return;
    room.peers.delete(boundSeat);
    for (const peerWs of room.peers.values()) {
      sendJson(peerWs, {
        type: MSG.SIG_PEER_LEFT,
        room_code: boundRoomCode,
        seat: boundSeat,
      });
    }
    cleanupRoomIfEmpty(room);
  });
});

httpServer.listen(PORT, () => {
  console.log(`29 Cards signaling server listening on port ${PORT}`);
});
