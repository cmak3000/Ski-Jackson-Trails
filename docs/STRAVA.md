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

## 2. Give the keys to the app (never commit them)

1. In the `Config` folder, copy `Secrets.example.xcconfig` to `Secrets.xcconfig`.
2. Put your Client ID and Client Secret in it.
3. Build and run. `Secrets.xcconfig` is listed in `.gitignore`, so it never reaches GitHub. Do not paste
   the secret anywhere else (chat, issues, screenshots).

Without that file the app builds normally and the Strava buttons are hidden.

## 3. Use it

- **About → Strava → Connect to Strava** (or just tap *Upload to Strava* on a session: it connects first).
  Strava's login page opens; approve "Upload your activities".
- On a session summary, **Upload to Strava** sends the track with the session's name and the trails
  skied. Afterwards the button becomes **View on Strava**.
- Uploading the same session twice is safe: Strava recognises duplicates and the app links to the existing
  activity.
- **About → Strava → Disconnect** removes the login from the phone and revokes the app's access.

## Notes

- The Client Secret is inside the app (in its settings file), so it can be extracted by someone who
  inspects the app. That is acceptable for a small group of family and friends. **Before a public release**,
  move the two steps that need the secret (login code exchange and token refresh) to a small serverless
  function so the secret never ships in the app; see the discussion in the project's task list.
- Heart rate **is** included for sessions recorded on the Watch (a reading on each point of the track, in the
  `gpxtpx:hr` format Strava reads). Sessions recorded on the iPhone alone, and sessions saved before this was
  added, have none. Strava rejects re-uploading an activity it already has, so an old session can't be
  re-sent to add heart rate.
- The privacy policy mentions the Strava connection; keep it in step if the feature changes.
