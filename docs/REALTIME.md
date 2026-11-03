# Sync'd real-time engine

Owner: Navistha. Backend: `backend/.../controller/GameController.java`,
`backend/.../realtime/`. App: `lib/services/socket_service.dart`,
`lib/services/webrtc_service.dart`, `lib/realtime/screen_regions.dart`.

## 1. Connection and auth

1. `POST /api/auth/login {username, password}` returns `{ "token": "<jwt>" }`.
2. The app opens a raw WebSocket to `ws://<server>/ws-sync/websocket`
   (Spring's SockJS endpoint accepts raw WebSocket on `/websocket`).
3. The STOMP `CONNECT` frame carries the native header
   `Authorization: Bearer <jwt>`.
4. `WebSocketAuthInterceptor` validates it. A missing or invalid token gets a
   STOMP `ERROR` frame and the session is closed. The app then stops
   reconnecting and shows the error.
5. After that, the server knows the session's username (Principal). Every
   `/user/...` delivery is routed by that username, so **every peer ID is a
   real username**.

The app opens this one socket right after login (`startSession` in
`lib/services/session.dart`). Screens never close it. Only logout does.

## 2. Destinations

| App sends to | Body | Server delivers to |
|---|---|---|
| `/app/room/open` | `{gameCode, maxPlayers}` (host) | reply `/user/queue/room`, broadcast `/topic/room/{code}` |
| `/app/room/join` | `{gameCode, preferredSlot?}` | same |
| `/app/room/leave` | `{gameCode}` | `/topic/room/{code}` (`CLOSED` if the host left) |
| `/app/room/kick` | `{gameCode, username}` (host only) | `/topic/room/{code}` |
| `/app/game/signal/sdp` | `{gameCode, peerId, type: offer\|answer, sdp}` | `/user/{peerId}/queue/webrtc/sdp` (+`fromUser`) |
| `/app/game/signal/ice` | `{gameCode, peerId, candidate, sdpMid, sdpMLineIndex}` | `/user/{peerId}/queue/webrtc/ice` (+`fromUser`) |
| `/app/chat/send` | `{to, text}` | `/user/{to}/queue/messages` as `{from, to, text, timestamp}` (also saved to DB) |
| `/app/game/invite` | `{toUser, gameCode}` | `/user/{toUser}/queue/invites` as `{fromUser, gameCode}` |
| `/app/game/input` | `{gameCode, inputData}` | `/topic/game/{code}` (server sets the real `playerSlot`) |
| `/app/game/state` | `{gameCode, stateData}` (host only) | `/topic/game/{code}` |

REST additions: `GET /api/presence?usernames=a,b` returns the users who are
online now, meaning they have an open socket.

### Room event (`/topic/room/{code}` and `/user/queue/room`)

```json
{ "event": "STATE", "gameCode": "AB12", "host": "alice", "maxPlayers": 3,
  "players": [ {"username":"alice","slot":1,"host":true},
               {"username":"bob","slot":2,"host":false} ],
  "error": null }
```
`event` is `STATE`, `CLOSED` (the host left or dropped) or `ERROR` (the
reason is in `error`, for example "Room is full (2 players)").

## 3. Server-side validation

- **Rooms** (`RoomRegistry`, in memory). There are 2 to 4 players. The host is
  P1. Guests take P2 to P4, preferring their chosen slot and otherwise the
  first free one. A full room is refused. Re-joining keeps the same slot.
- **Signaling** is only relayed between the host and a guest of the same
  room. Anything else is dropped.
- **Input**: the sender must be in the room, and the slot is stamped by the
  server.
- **Disconnects**: when a socket drops, its user leaves their rooms. If the
  host drops, the room closes. A user who already reconnected on a new
  session is kept.
- **Friends**: requests must name a real user. Self-requests and duplicates
  are refused.

## 4. Game session flow

```
Host                         Server                        Guest
POST /api/lobby/create  ->   code "AB12"
/app/room/open AB12,3   ->   room {alice:P1}
                                                 <-  /app/room/join AB12
                        <-   STATE {alice:P1, bob:P2} ->  (bob learns he is P2, host=alice)
[START STREAM]
 requestCapturePermission + foreground service + getDisplayMedia
 createOffer(bob) --sdp offer--> /user/bob/queue/webrtc/sdp
                    <--sdp answer-- /user/alice/queue/webrtc/sdp
 ICE both ways (queued until the remote description is set)
 ======== WebRTC: video host->guest, data channel "game-input" =========
                                                     guest taps in its corner
 <- {"type":"TAP","x":0.71,"y":0.33}   (normalized host-screen coords)
 check that the point is inside P2's region, then AccessibilityService.dispatchGesture
```

Late joiners get an offer as soon as they appear in a room event. If a
guest's connection fails, the host re-offers after 3 seconds while the guest
is still in the room. If the socket drops, it reconnects every 3 seconds and
re-sends the last `room/open` or `room/join`.

## 5. Corner crop and coordinate mapping

All touch coordinates are **normalized to the host's screen** (0..1, in the
host's current orientation), so different phone sizes don't matter.

| Players | P1 (host) | P2 | P3 | P4 |
|---|---|---|---|---|
| 2, landscape | left half | right half | | |
| 2, portrait | top half | bottom half | | |
| 3 to 4 | top-left | top-right | bottom-left | bottom-right |
| 2, **corners** layout | top-left | bottom-right | | |
| 3 to 4, **corners** layout | top-left | top-right | bottom-left | bottom-right |

The host picks the layout on the player-count screen (**CORNERS** is the
default). It travels to guests in the room event as `layout: "corners" | "auto"`.
Use corners for party-game collections that give each player one button per
corner. Use halves for 2-player split-screen games.

In the corners layout the gameplay happens in the middle of the screen, so
guests see the **whole** host screen by default. Taps outside their corner are
still dropped by the host. Guests in a top corner get the view rotated 180°,
because in these games that player "sits" at the top edge of the phone.

- **Guest** (`CropLayout`): scales the host video so the guest's region fills
  the screen without distortion, clips the rest away, and turns each
  touch into normalized host coordinates. A full-screen toggle shows the
  whole host screen with the guest's region outlined.
- **Host**: drops any touch outside the sender's region (no cross-talk), then
  Kotlin turns normalized coordinates into real pixels with
  `Display.getRealSize` (the same space MediaProjection captures and
  `dispatchGesture` uses).
- Gestures: `TAP` (plus `long: true` for a 600 ms press) and `SWIPE`
  (`x,y` to `x2,y2` over `durationMs`; the end point is clamped to the region).
- Simultaneous taps: Android runs one injected gesture at a time, and a new
  one cancels the gesture in progress. `AccessibilityTapService` therefore
  queues strokes, batches those that arrive within 8 ms into one
  multi-finger gesture (up to 10 strokes), and dispatches the next batch
  only when the current one finishes. No guest's tap gets cancelled. A
  long host finger-press can still be interrupted by an injected gesture.
- Latency: the guest sends `PING` over the data channel every 2 s, and the
  host answers `PONG`. The guest HUD shows the round trip in ms.

## 6. Configuration

| What | How |
|---|---|
| Server address | Login screen, tap **SERVER** (it is remembered), or `--dart-define=SYNCD_HOST=ip:port` |
| TLS (hosted backend) | `--dart-define=SYNCD_TLS=true` (uses `https`/`wss`) |
| TURN server | `--dart-define=SYNCD_TURN_URL=turn:host:3478 --dart-define=SYNCD_TURN_USER=... --dart-define=SYNCD_TURN_PASS=...` |
| JWT secret | env `JWT_SECRET` (Base64, 64 bytes or more). The default is the old dev key |
| Database | `spring.datasource` in `application.yaml` (unchanged from the original) |
| Port | env `PORT` (default 8080) |

## 7. Tests

- `backend`: `mvn test` runs `RealtimeEngineTest` (real STOMP clients
  against an H2-backed server). It covers token rejection, chat sender,
  room seating and the full-room error, signaling by username, the outsider
  being blocked, the slot stamp, disconnect, friend validation and presence.
- App: `flutter test` runs the crop and mapping math plus a smoke test.
- App against a live backend: `SYNCD_E2E_HOST=localhost:8080 flutter test test/e2e`
  runs the real `AuthService`, `SocketService` and `ChatService` end to end.

## 8. Known limits / future scope

- Squads have no backend and are kept on the device.
- The game library (`GameService`) and the scanner/launcher are still mock.
- Matchmaking is not built.
- Rooms live in memory, so a backend restart ends running games.
- Most REST endpoints trust the `username` query parameter (no JWT check on
  REST). Fine for a demo. Before going public, read the user from the JWT.
- Tested end to end without devices only. WebRTC media and tap injection
  need real phones (see `docs/TESTING.md`).
