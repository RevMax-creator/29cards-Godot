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

## Hosting it yourself

The server is one small Node.js process (no database). Any host that runs
Node 18+ or Docker works (a VPS, Render, Railway, Fly.io, ...).

- **Docker:** `docker build -t 29cards-signal . && docker run -d -p 8080:8080 29cards-signal`
- **Plain Node:** `npm install --omit=dev && PORT=8080 node server.js`

Put it behind HTTPS (most hosts do this for you) so phones connect with
`wss://your-domain`. `GET /` answers `ok` for health checks.

Then point the app at it, either:

- for every player: set `network/webrtc/signaling_url="wss://your-domain"` in
  `project.godot` (section `[network]`) before building the APK, or
- per phone: Multiplayer > Internet P2P > "Game server address".

Players on strict mobile networks may need a TURN relay (e.g. coturn); add it
under `ice_servers` in `user://webrtc_config.json` or the
`network/webrtc/ice_servers` project setting.
