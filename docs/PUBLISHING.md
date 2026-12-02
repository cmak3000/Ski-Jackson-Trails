# Publishing checklist (App Store)

Everything needed to release Ski Jackson Trails (iPhone + independent Apple Watch app) on the App
Store. Tick items as they are done. Drafts of the two required web pages are in this folder.

## 1. Decide first

- [ ] **JSTF's OK (recommended).** The app name is now "Ski Jackson Trails" (no "JSTF" in the name,
      so it does not look official), but it still uses the JSTF trail names and numbering. A short
      email to JSTF saying what the app does and that it is independent is enough. Apple can ask
      about this during review.
- [x] **App Store name:** "Ski Jackson Trails" (checked: no existing app with that name). Still to
      pick: subtitle (30 characters) and
      category (suggested: Health & Fitness, or Sports).
- [ ] **Free, paid or donation?** (A paid app needs the Paid Apps agreement and tax/bank details in
      App Store Connect.)
- [x] **Make the GitHub repository public** (done; history checked: no secrets, no map PDF). That also enables GitHub Pages
      (below). Re-check the data and map rights first (see README, "Data and credits"); the JSTF map
      PDF stays out of the repo.

## 2. Web pages Apple requires

Both must be public URLs that load without a login.

- [x] **Privacy policy** — live at <https://cmak3000.github.io/Ski-Jackson-Trails/privacy-policy> (from [`privacy-policy.md`](privacy-policy.md). Fill in the contact
      email and date, then publish. Required for every app, and especially one using location and
      Health data.
- [x] **Support page** — live at <https://cmak3000.github.io/Ski-Jackson-Trails/support> (from [`support.md`](support.md). Needs a way to contact you.
- [ ] Optional: a marketing page (not required).

**Where to host them (free):** turn on GitHub Pages for this repository (Settings → Pages → deploy
from the `main` branch, `/docs` folder). That needs the repo to be public (private repos need a paid
GitHub plan). The URLs would look like
`https://cmak3000.github.io/Ski-Jackson-Trails/privacy-policy` and `.../support`. Alternatives: any
web host, a Notion/Google Sites page, or a GitHub Gist.

## 3. App Store Connect record

Create the app at <https://appstoreconnect.apple.com> → Apps → +. Bundle ID `com.kleinc.JSTFTrails`.

- [ ] Name, subtitle, primary and secondary category
- [ ] Description (say it is an independent app and **not affiliated with JSTF**), keywords,
      promotional text
- [ ] Privacy policy URL and support URL (from section 2)
- [ ] Copyright line (for example "2026 Christian Klein")
- [ ] Age rating questionnaire (answers are all "none" for this app)
- [ ] **App Privacy ("nutrition label")**: the app collects no data from the user. Everything stays
      on the device. Choose "Data Not Collected" (re-check if Strava upload is added: that sends
      activity data to Strava at the user's request).
- [ ] Pricing and availability
- [ ] **Screenshots** — iPhone (the 6.9-inch size is required; Xcode simulators work) and Apple
      Watch (required because the app has a Watch app). Suggested shots: the map, the season
      checklist, a session summary, the Watch recording screen, the Watch season list.
- [ ] App icon 1024 px (already in the project: `Assets.xcassets/AppIcon`; replace the placeholder
      with real artwork if you have it)
- [ ] **Review notes** for Apple (see section 5)

## 4. Project settings to check in Xcode

- [ ] Version and build numbers (Info.plist: `CFBundleShortVersionString`, `CFBundleVersion`);
      build number must increase for every upload
- [ ] Signing: your team, "Automatically manage signing", distribution certificate (Xcode creates it)
- [ ] Capabilities: HealthKit (both targets), Background Modes → Location updates (iPhone),
      Workout processing (Watch)
- [ ] Usage-description texts are accurate and user-friendly (location always/when in use, Health
      share and update) — they are shown to the user and read by the reviewer
- [x] **Privacy manifest** (`PrivacyInfo.xcprivacy`) for the app and the Watch app (done: tracking
      off, no data collected, UserDefaults reason CA92.1). Re-check when adding features such as
      Strava; Xcode also warns during archive/validation if something is missing
- [x] Export compliance: `ITSAppUsesNonExemptEncryption = NO` is set in both Info.plists (the app
      uses no custom encryption), so Apple does not ask on every upload
- [ ] Remove the leftover development-only items: debug logging, test data
- [ ] Archive (Product → Archive, destination "Any iOS Device") and **Validate App** before upload
- [ ] Upload with Distribute App → App Store Connect; test the build through **TestFlight** on the
      real iPhone and Watch first

## 5. Notes for the App Review team

Paste something like this into "App Review Information → Notes":

> Ski Jackson Trails records cross-country ski sessions on the Jackson Ski Touring Foundation trail
> network (Jackson, NH) and tracks which trails the user has skied each season. It uses location
> (including in the background while a session is being recorded, because skiers put the phone in a
> pocket) and a Health workout on Apple Watch. All data stays on the device. The map works offline
> with a bundled USGS topographic basemap, because many trails have no cell service. To try it
> without being in New Hampshire, use Xcode/Simulator → Features → Location, or "Freeway Drive".
> The app is independent and not affiliated with JSTF.

- [ ] Add a demo path if Apple asks (a recorded sample session, or a GPX file to simulate a ski)
- [ ] Background location: Apple expects a real reason. Ours: recording distance and route while the
      screen is off. The reason is in the usage description and the notes above

## 6. In the app (credits and legal)

- [x] Attribution in the app: the About screen (info button, top left of the Season tab) shows the
      OpenStreetMap (ODbL) and USGS credits and the "not affiliated with JSTF" notice
- [x] Link the privacy policy and support pages from the About screen (done): set `AppLinks.privacyPolicy`
      and `AppLinks.support` in `AboutView.swift` once the pages are hosted (the links stay hidden
      until then)
- [ ] **Donation link (App Review risk).** The About screen links to the JSTF's own donation page
      (<https://www.jacksonxc.org/give-now/>). Apple's guidelines restrict apps that solicit
      donations, so a reviewer may object. If so, remove the "Support the trails" section in
      `AboutView.swift` or mention it in the review notes (it only opens the foundation's website)
- [ ] Health disclaimer if wanted: the app is not a medical device

## 7. After release

- [ ] Watch app appears in the Watch's own App Store (may take a few hours after approval); family
      watches can also install it through the parent's iPhone Watch app
- [ ] Keep `jstf_trails.geojson` current each season (trail changes) and re-run
      `Tools/make_topo_pack.py` if the trail area grows
- [ ] Bump the version for each update; summarize changes in "What's New"
