# iCloud sync: setup

The app can keep your sessions and season marks (and your unit choice and season goals) in sync across your
own devices through **your private iCloud** (CloudKit). It is **off by default** and does nothing until two
things are done: a one-time capability setup in Xcode (below), and the switch in the app
(**About → iCloud → Sync with iCloud**).

Nothing is sent to the developer or to any server of ours: the data lives in the signed-in person's own iCloud.

## 1. One-time setup in Xcode (adds the capability and registers it with Apple)

*Done for this project (Nov 2026): the entitlements and background mode are committed. A fork under a
different team needs its own container and must change `CloudSync.containerID`.*

Needs the paid developer account, signed in under **Xcode → Settings → Accounts**. (If Xcode says the
login was rejected, remove the account there and add it again.)

1. Select the **JSTFTrails** project → the **JSTFTrails** target → **Signing & Capabilities**.
2. **+ Capability → iCloud.** Tick **CloudKit** and **Key-value storage**. Under Containers, tick
   `iCloud.com.kleinc.JSTFTrails`. If the list is empty, create the container first at developer.apple.com →
   Certificates, Identifiers & Profiles → **Identifiers** (switch the filter to *iCloud Containers*) → **+**,
   then click the refresh arrow under Containers in Xcode and tick it.
3. **+ Capability → Push Notifications** (CloudKit uses it to tell the phone something changed).
4. **+ Capability → Background Modes** and tick **Remote notifications** (keep **Location updates** ticked).
5. Build and run on the iPhone. Xcode creates the container and updates the provisioning profile.

Before a public release, open <https://icloud.developer.apple.com> and **Deploy the schema to Production**
for the container (CloudKit Console → the container → Schema → Deploy Schema Changes). Without that, an
App Store build can't sync until the development schema is deployed.

## 2. Turn it on in the app

**About → iCloud → Sync with iCloud**, then close and reopen the app. The app first copies the data on the
phone into `Application Support/Backups/before-icloud-…` (a safety copy), then starts syncing. The line under
the switch says whether it is working. If iCloud can't start (for example, the capability isn't set up, or
nobody is signed in to iCloud), the app stays on local storage and says so; no data is lost.

Do this on each device that should share the data (all signed in to the same Apple Account).

## What syncs, and what doesn't

- **Syncs:** sessions (with their routes), the trail "times skied" adjustments, the unit choice, and season goals.
- **Doesn't sync:** the Apple Watch's own season checklist (the Watch sends sessions to its phone, and the
  phone's data syncs), Strava login (kept on each phone), and the offline map settings.
- **Turning it off** only stops syncing on that device; the data stays there and in iCloud.
- Deleting a session on one device deletes it on the others. Two devices changing the same thing at once: the
  latest change wins.
- The first sync of a large history can take a while on a slow connection.

## Notes for developers

- The model types have default values for every stored property and the route is an external-storage
  attribute, as CloudKit requires (no unique constraints, no required relationships).
- The container is chosen in `Services/CloudSync.swift` (`CloudSync.containerID`).
- The privacy policy mentions iCloud sync; keep it in step.
