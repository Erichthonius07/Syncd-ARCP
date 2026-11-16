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
