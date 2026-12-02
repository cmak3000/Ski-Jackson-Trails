# Strava upload: setup

The app can upload a session to Strava as a **Nordic Ski** activity (Session summary → *Upload to
Strava*). It uses Strava's official API, so the app needs its own Strava "API application". The
button only appears in a build that has the application's keys.

## 1. Register the app on Strava

Needs a Strava account with a subscription (Strava requires one to create an app).

1. Sign in at <https://www.strava.com/settings/api> and choose to create an app.
2. Fill in:
         - **Application Name:** Ski Jackson Trails
   - **Category:** Training (or similar)
   - **Website:** the GitHub repository address, or any page you own
   - **Application Description:** Records cross-country ski sessions on the Jackson, NH trail network and
     uploads them to Strava.
   - **Authorization Callback Domain:** `localhost`
   - **Application Icon:** the app icon (`JSTFTrails/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`)
3. Save. Strava then shows a **Client ID** (a number) and a **Client Secret**.

New apps start in "single player" mode: only the account that created the app can connect. To let family
members connect their own accounts, ask Strava to raise the athlete capacity to 10 (on the same page, or via
their developer support). Beyond 10 athletes Strava requires a review.

## 2. Set up the token service (keeps the Client Secret out of the app)

The login needs the Client Secret, so a tiny Cloudflare Worker holds it and does those two steps for the app
(`server/strava-token-worker.js`). It stores nothing and is free at this scale.

1. Sign in at <https://dash.cloudflare.com> → **Workers & Pages** → **Create** → **Create Worker** (start from
   "Hello World"). Name it `ski-jackson-trails-strava` and **Deploy**.
2. **Edit code**, replace everything with the contents of `server/strava-token-worker.js`, and **Deploy**.
3. The Worker's **Settings → Variables and Secrets**, add:
   - `STRAVA_CLIENT_ID`, type **Text**: your Client ID
   - `STRAVA_CLIENT_SECRET`, type **Secret**: your Client Secret (typed only here)
   and deploy.
4. Copy the Worker's address host, e.g. `ski-jackson-trails-strava.<your-account>.workers.dev` (not a secret),
   and put it in `Config/Base.xcconfig` as `STRAVA_TOKEN_SERVICE_HOST = …` (host only, no `https://`).

## 3. Give the Client ID to the app

1. In the `Config` folder, **copy** (don't rename) `Secrets.example.xcconfig` to `Secrets.xcconfig`.
2. Put your Client ID in it. Leave `STRAVA_CLIENT_SECRET` **empty**: with the token service set, the app doesn't
   need it, so it never ships inside the app. (`Secrets.xcconfig` is git-ignored either way.)
3. Build and run.

Without a Client ID (or without either the token service or a development secret) the Strava buttons are hidden.

## 4. Use it

- **About → Strava → Connect to Strava** (or just tap *Upload to Strava* on a session: it connects first).
  Strava's login page opens; approve "Upload your activities".
- On a session summary, **Upload to Strava** sends the track with the session's name and the trails
  skied. Afterwards the button becomes **View on Strava**.
- Uploading the same session twice is safe: Strava recognises duplicates and the app links to the existing
  activity.
- **About → Strava → Disconnect** removes the login from the phone and revokes the app's access.

## Notes

- With the token service, the Client Secret lives only in Cloudflare. Builds made earlier with the secret in
  `Secrets.xcconfig` had it inside the app; consider regenerating the secret on Strava's API page (then update
  the Worker's `STRAVA_CLIENT_SECRET`).
- Beyond 10 connected athletes, Strava requires an app review.
- Heart rate **is** included for sessions recorded on the Watch (a reading on each point of the track, in the
  `gpxtpx:hr` format Strava reads). Sessions recorded on the iPhone alone, and sessions saved before this was
  added, have none. Strava rejects re-uploading an activity it already has, so an old session can't be
  re-sent to add heart rate.
- The privacy policy mentions the Strava connection; keep it in step if the feature changes.
