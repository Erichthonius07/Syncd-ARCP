# Going live: play from two different homes

- **Database:** free cloud PostgreSQL on Neon. Every phone's data (accounts,
  friends, chats, squads) lives there, not on anyone's PC.
- **Backend:** Render (free plan), reached over https from anywhere.
- **Video** still goes phone to phone (WebRTC). A TURN relay is only needed if
  two networks can't connect directly (step 5).

## 1. Cloud database (Neon)

1. Sign up at https://neon.tech (free), create a project, database `syncd`.
2. On the project dashboard, open **Connect**, pick **Java/JDBC** and copy
   the parts. You need three values:
   - URL: `jdbc:postgresql://ep-xxxx.aws.neon.tech/syncd?sslmode=require`
   - user (e.g. `neondb_owner`)
   - password
   Tables are created automatically the first time the backend starts.

## 2. Put the code on GitHub

Render deploys from GitHub. From the project folder (PowerShell):

```powershell
git add -A
git commit -m "Sync'd: online play"
git remote -v                      # shows where "origin" points
git push origin HEAD:realtime-engine
```

To push to a different repo of yours instead:

```powershell
git remote add mine https://github.com/<you>/<repo>.git
git push mine HEAD:realtime-engine
```

## 3. Deploy on Render

1. Sign in at https://dashboard.render.com with GitHub.
2. **New > Blueprint**, pick the repo, branch `realtime-engine`.
3. Render asks for the values from `render.yaml`: paste the three Neon values
   into `SPRING_DATASOURCE_URL`, `SPRING_DATASOURCE_USERNAME`,
   `SPRING_DATASOURCE_PASSWORD`. Leave the TURN fields empty. Click **Apply**.
4. Wait for the first build (5-10 min). Your address is at the top, like
   `https://syncd-backend-abcd.onrender.com`.
5. Open `https://<that address>/api/health` in a browser. You should see
   `"status":"ok"` and `"database":"ok"`.

The free server sleeps after 15 min without use; the first request after that
takes about a minute (the app may say "server did not respond" once; retry).

## 4. Point every phone at it

Login screen > **SERVER** > `https://syncd-backend-abcd.onrender.com` > SAVE.
It's a new database, so register accounts and add friends again.

Give friends the app: build `flutter build apk --release` and send
`build\app\outputs\flutter-apk\app-release.apk` (WhatsApp/Drive).

## 5. If the video never shows up for your friend

Login, rooms and invites work but the guest stays black/"waiting": the two
networks can't connect directly. Add a free TURN relay:

1. Sign up at https://www.metered.ca/ (free TURN plan), create a credential.
2. Render > `syncd-backend` > **Environment**, set:
   - `TURN_URLS` = turn URLs, comma separated, e.g.
     `turn:global.relay.metered.ca:80,turn:global.relay.metered.ca:443,turns:global.relay.metered.ca:443?transport=tcp`
   - `TURN_USERNAME`, `TURN_CREDENTIAL` = from Metered
3. Save. No new app build needed: the app reads these from `GET /api/ice`.

## Local play still works

Same Wi-Fi as the laptop: SERVER = `<laptop IP>:8080` (no https).
