# 29 Cards — WebRTC Signaling Server

Minimal WebSocket relay for WebRTC room discovery, SDP offer/answer exchange, and ICE candidate trickle.

- **Zero gameplay logic**: Never inspects or stores cards, bids, scores, or game state.
- **Room expiry**: Idle rooms expire automatically after `ROOM_TTL_MS` (default 2 hours).

## Running locally

```bash
npm install
PORT=8080 npm start
```

Clients connect using `ws://localhost:8080` (dev) or `wss://your-domain` (production behind TLS reverse proxy) via `user://webrtc_config.json`.
