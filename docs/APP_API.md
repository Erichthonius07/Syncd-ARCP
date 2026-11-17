# App REST API (library, squads, profile, feedback)

These endpoints replaced the app's placeholder data. They identify you from the
`Authorization: Bearer <jwt>` header (the token from `/api/auth/login`), not a
`?username=` parameter. No token or a bad token gives `401`.

| Method | Path | Body / query | Result |
|---|---|---|---|
| GET | `/api/games` | | your library `[{packageName, name, addedAt}]` |
| POST | `/api/games` | `{packageName, name}` | adds (or renames) one game |
| DELETE | `/api/games` | `?packageName=com.x.y` | removes it |
| GET | `/api/squads` | | squads you are in `[{id, name, creator, members[]}]` |
| POST | `/api/squads` | `{name, members:[friend usernames]}` | creates; you are added; max 4; members must be friends |
| POST | `/api/squads/{id}/members` | `{username}` | creator adds a friend |
| DELETE | `/api/squads/{id}/members/{username}` | | creator kicks, or you leave (creator leaving hands it to the next member) |
| DELETE | `/api/squads/{id}` | | creator disbands |
| GET | `/api/squads/{id}/messages` | | squad chat history (members only) |
| GET | `/api/users/me` | | `{username, email, avatar}` |
| PUT | `/api/users/me/avatar` | `{avatar}` | saves your icon (an emoji) |
| POST | `/api/users/me/password` | `{currentPassword, newPassword}` | `400` if current is wrong or new < 6 chars |
| GET | `/api/users/avatars` | `?usernames=a,b` | `{"a": "🐉"}` for users who picked an icon |
| GET | `/api/invites` | | game invites still open for you `[{fromUser, gameCode, sentAt}]` (room open, you not in it, < 30 min) |
| DELETE | `/api/invites/{code}` | | dismiss one |
| GET | `/api/health` | | `{status, time, database, users}` (no token needed) |
| POST | `/api/feedback` | `{kind: FEEDBACK\|BUG, rating?, subject?, message, device?}` | saved row |
| GET | `/api/feedback` | | what you have sent |

Squad chat is live over STOMP: send `/app/chat/send` with `to = "squad:<id>"`.
The server checks you are a member, stores it, and delivers it to every other
member on `/user/queue/messages` (with `to` still `squad:<id>`).

New tables (`ddl-auto: update` creates them): `user_games`, `squads`,
`squad_members`, `feedback`, plus a nullable `avatar` column on `users`.

## Game scanning (Android)

`AppScanner.kt` lists every app with a launcher icon (MAIN/LAUNCHER `<queries>`
in the manifest, so no `QUERY_ALL_PACKAGES`), marks the ones Android tags as
games (`ApplicationInfo.CATEGORY_GAME`), and sends their names and 96 px icons
to Flutter over the `com.syncd/accessibility` channel (`listApps`,
`launchApp`, `isAppInstalled`). Games are listed first; "Show all apps" covers
games that aren't tagged. When you host with a picked game, it opens right
after the stream starts.

## Notifications

`NotificationCenter` (Dart) + `NotificationHelper.kt`: game invites, chat
messages (1:1 and squad) and new friend requests show an in-app banner when
the app is open and a phone notification when it is in the background.
Tapping opens the right screen. There is no push service, so a killed app
gets nothing; missed invites are reloaded from `/api/invites` when it opens.
Friend requests are re-checked every 20 s.

## API CHECK screen

Menu → API CHECK (also on the login screen, and tap the ONLINE/OFFLINE
status on home). RUN CHECKS calls every endpoint above and shows status code,
time and error; the call log lists every HTTP call and socket event the app
made (`ApiLog`), newest first, with a failed-only filter. If a check fails
there, it's the server/network; if checks pass but a screen is wrong, it's
the app.
