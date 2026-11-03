# Testing Sync'd on real phones

What you need: a laptop running the backend, **two Android phones** (Android 10
or newer is best; 3 to 4 phones for the full squad test), one Wi-Fi network, and
USB cables with USB debugging switched on.

> Tip: campus and office Wi-Fi often blocks phones from talking to each other
> ("AP isolation"). If anything below fails on such a network, turn on a
> phone hotspot and connect the laptop and the phones to it.

## 0. Start the backend (laptop)

1. Start PostgreSQL. The database `syncd`, user and password are set in
   `backend/src/main/resources/application.yaml` (override with `DB_URL`,
   `DB_USER`, `DB_PASSWORD`).
2. `cd backend` and run `mvn spring-boot:run` (Windows: `mvnw.cmd spring-boot:run`).
3. Find the laptop's LAN IP. On Windows run `ipconfig` and read the "IPv4
   Address" line, for example `192.168.1.20`.
4. Allow port 8080 through the Windows firewall (allow Java when the prompt
   appears, or add an inbound rule for TCP 8080).
5. **Check from a phone's browser:** `http://192.168.1.20:8080/api/presence?usernames=x`
   should show `[]`. If it doesn't load, the phones can't reach the backend:
   fix the firewall or the network first.

## 1. Install the app on both phones

```
flutter pub get
flutter run -d <phone-id>        # repeat for each phone (flutter devices lists ids)
```
On the login screen tap **SERVER: ... (tap to change)** and enter
`192.168.1.20:8080`. The app remembers it.

## 2. Step 1 check: login, socket, chat

| # | Do | Expect |
|---|----|--------|
| 1 | Phone A: CREATE `alice` / password, then log in | Home screen. Backend log: `✅ WebSocket authenticated: alice` |
| 2 | Phone B: same with `bob` | Same for bob |
| 3 | A: add friend `bob` | Snackbar "Request sent". Adding `nobody` shows "No user called nobody" |
| 4 | B: Friends, accept alice | alice appears in B's list as ONLINE (refreshes every 20 s) |
| 5 | A: open bob, send "hi" | Shows on B instantly with sender alice |
| 6 | B: reply, then reopen the chat on A | History loads from the server |

## 3. Step 3 and 4 check: streaming and tap injection (2 phones)

1. **Host phone (A):** Settings > Accessibility > Installed apps (or
   Downloaded services) > **Sync'd tap relay** > On. Back in the app, the
   lobby's warning button turns into a green tick. Tapping it opens these
   settings if it's still off.
2. A: HOST GAME > pick any game > **2** players. A real 4-letter code appears.
3. B: JOIN > type the code > AUTO > CONNECT. B shows "You are P2". A's lobby
   lists bob in P2.
4. Turn A sideways (landscape), then tap **START STREAM** on A. Accept the
   capture prompt. On Android 14+, choose **"Entire screen"**, not a single
   app.
5. A shows a "Sync'd is sharing your screen" notification. Open any app or
   game on A.
6. B shows only the **right half** of A's screen, live. Use the top-right
   button to see the full screen with your half outlined.
7. Tap and swipe on B. The same spot on A gets pressed. Taps on A's left
   half from B are ignored (logcat shows `🚫 ... outside P2 region`).
8. Latency: B's top-left corner shows round-trip ms.

### Playing "1 2 3 4 Player Games - Offline" (corner-button games)

- Host: pick the player count and leave **LAYOUT: CORNERS** on. With 2
  players, P1 (host) = top-left (blue) and P2 = bottom-right (red), as in the
  game. With 4: P1 top-left, P2 top-right, P3 bottom-left, P4 bottom-right.
- Guests see the whole screen. A guest in a top corner sees it upside down,
  so their button is at their bottom edge. Only their own corner accepts taps.
- The host picks the mini-game in the game's menu (guests can't tap menus).
- Keep the host phone in **portrait**, start the stream, then open the game
  and choose the same number of players inside the game.
- Each guest sees only their own corner button. Check that a guest's tap
  presses their button, and that two guests tapping at the same moment
  both register.
- 3 players: check which three corners the game uses. The app assumes
  top-left, top-right and bottom-left; tell me if it's different.

With 3 to 4 phones, pick 3 or 4 players. Each guest gets a quadrant (P2 top
right, P3 bottom left, P4 bottom right).

## 4. Record real numbers (replace the targets in the docs)

| Measure | How | Result |
|---|---|---|
| Join to video visible | Stopwatch from CONNECT on the guest to the picture showing | ___ s |
| Tap round trip | Guest HUD (ms), note min/typical/max over 1 minute | ___ ms |
| Smoothness | Watch a moving game on the guest: smooth / choppy | ___ |
| 3 to 4 guests | Repeat with all phones and note host lag or heat | ___ |
| Reconnect | Turn the guest's Wi-Fi off for 5 s, then on | Video returns? ___ |

The host's logcat also prints `⏱️ RTT to <guest>: N ms` (network RTT from
WebRTC stats): `adb logcat | grep -E "Syncd|RTT|SOCKET|🔗"`.

## 5. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| "Cannot reach server" on login | Wrong SERVER address, firewall, or phone on a different network. Repeat step 0.5 |
| Login works but the socket fails | Backend log shows the reason (`STOMP CONNECT rejected: ...`). Log out and in again |
| Guest stuck on "Waiting for host" | Host hasn't pressed START STREAM, or the guest joined a different code |
| Guest sees black video | Android 14: you shared "a single app". Stop and restart the stream, choosing "Entire screen" |
| Taps do nothing on host | Accessibility service off. Reinstalling the app turns it off: re-enable it |
| Works on hotspot, not on campus Wi-Fi | AP isolation. Use the hotspot, or (for different networks) a TURN server: see `REALTIME.md` section 6 |
| Xiaomi / Oppo / Vivo stops sharing | Allow "autostart" and turn off battery optimisation for Sync'd |
