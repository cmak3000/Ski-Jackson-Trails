# Real-device test checklist

Things the simulators cannot prove. Do this on the real iPhone and Apple Watch, ideally on a real
walk or ski. Note what you see; anything that fails goes in a GitHub issue or back to the developer.

Not on a trail? A walk along a road works for most items, but trail credit needs a track along a
real JSTF trail (at least 25% of it, or 500 m).

## 0. Install

- [ ] Rebuild to the **iPhone** from Xcode (scheme `JSTFTrails`, destination: your iPhone). This
      installs the Watch app too and refreshes the iPhone's 1-year profile.
- [ ] Rebuild the **Watch app** (scheme `JSTFTrailsWatch`, destination: your Watch) so it has the
      latest changes (bigger heart rate, trail credit, Season screen).
- [ ] Both apps show the name **Ski Jackson Trails** and the green skier icon.
- [ ] Launch screen: green with the skier and the name.
- [ ] First launch asks for location. Choose **Allow While Using App**, then, if asked later,
      allow "Always" so recording continues with the screen off.

## 1. iPhone: map and offline

- [ ] The Map tab loads with the trails drawn and your position dot.
- [ ] Tap a trail: the detail sheet shows name, difficulty, length, elevation chart.
- [ ] The mountain button turns the offline topo map on and off (off by default).
- [ ] With the topo map **on**: pan to each edge; the view settles back inside the map, with no
      blank band. Zoom all the way out and in (a brief flash of the grid when crossing zoom levels
      is known, task #32).
- [ ] **Airplane mode, then Wi-Fi off:** turn on airplane mode (leave Location on). The topo map and
      trails still show, and your dot still moves. (With the topo map off, Apple Maps goes blank
      offline. That's expected.)
- [ ] The filter button fades trails already skied and bolds the rest.

## 2. iPhone: recording a session

- [ ] **Start Skiing** opens the session screen; distance, time and speed update as you move.
- [ ] Lock the phone and put it in a pocket for a few minutes. The session keeps recording (the blue
      location bar or pill shows). Unlock: the time and distance kept counting.
- [ ] **View Map** shows your position following you; tap a nearby trail line to see its name card.
- [ ] **Pause** stops time and distance; walking while paused adds nothing. **Resume** continues
      without a straight line across the gap.
- [ ] Standing still for a minute does not add distance (GPS drift filter).
- [ ] **Live Activity:** after Start, lock the phone: the lock screen shows a Ski Jackson Trails card
      with the clock counting up, distance and speed (updating every few seconds). On an iPhone with a
      Dynamic Island, leave the app: the island shows the skier and the clock; touch and hold to
      expand. **The round **Pause/Resume button** on the Live Activity's expanded Dynamic Island (touch and hold the island; there is none on the lock screen) pauses and resumes the session without opening the app; the clock freezes and the button turns into a green Play. The app's own Pause button stays in step. Labels ("Distance") are not clipped by the rounded corners. After
      Stop or Discard the card disappears. (If you turned Live Activities off for the app in
      Settings, nothing shows; that is fine.)
- [ ] **Climb (elevation gain):** shown on the session screen (next to Max Speed), on the Live Activity
      and on the summary with Descent. Climb uses a bundled USGS elevation grid, not the phone's altitude, so it should be steady and
      close to the trail's published climb (trail sheet). Walk up a real hill: it should rise smoothly
      and match the hill; standing still must not add climb. Compare with the Health app or
      a hiking app on the same route.
- [ ] **Stop** shows the summary: distance, time, top speed, and the trails credited with how much
      of each you skied. Only trails you really skied are listed.
- [ ] Discard asks for confirmation twice. Cancel keeps the session.
- [ ] **Crash recovery:** start a session, swipe the app away mid-session, reopen. It offers to
      **Recover** the session.

## 3. iPhone: history and season

- [ ] **Health (phone-only sessions):** the first time you save a session, iOS asks to let the app
      write workouts to Health. Allow it. In Health/Fitness a *Cross Country Skiing* workout appears
      with the route (no heart rate, since the phone has none). Sessions that came from the Watch are
      not duplicated by the phone.
- [ ] **Route thumbnails:** each row in Recent Sessions / All Sessions shows a small picture of the route
      over the faint trail network, with a green start dot and a red end dot. It works in airplane mode, scrolls
      smoothly, and a session with no route shows a skier icon.
- [ ] Season tab: the session appears under recent sessions; counts per trail went up.
- [ ] Open the session: replay, share image, GPX export all work. Open the GPX in another app
      (for example Files, Strava's upload page): the track is complete.
- [ ] **You tab:** the new third tab shows This Season totals (sessions, distance, climb, top speed,
      trails), Season Goals and Season Charts; the info button (top left) opens About and Units; the
      season picker (top right) matches the Season tab. The Season tab now has only the trail
      checklist and the recent sessions.
- [ ] **Season Goals:** on the You tab tap "Set a season goal", switch on goals (trails, distance,
      climb, days skied), set values with the large − / + buttons, Save. Each goal shows a bar that fills as you ski; a met goal
      shows a green check. Goals are per season; switching seasons shows that season's goals.
- [ ] **Season Charts:** the Distance, Climb and Trails tabs show weekly bars and the trail count
      line for your recorded sessions; weeks with no skiing show as gaps. Climb for old sessions
      fills in after a moment. Everything follows the Units setting.
- [ ] **Strava with heart rate:** record a short session on the Watch (iPhone nearby), then Upload to
      Strava from the summary. On Strava the activity is *Nordic Ski* and shows a heart-rate graph. (A
      session recorded on the phone alone has none.)
- [ ] A trail's count can be adjusted by hand (+/−) and excluded for the season.
- [ ] **Re-detect Trails** (History menu) runs and reports a summary.
- [ ] About (info button, top left of Season): version, credits, links open; donation link opens
      jacksonxc.org.

- [ ] **Units:** About → Units switches between miles/mph/feet and km/km/h/meters; the Season stats,
      session screen, history, trail sheets, share card and the elevation chart all follow.

## 3b. iCloud sync (only after the setup in `docs/ICLOUD.md`)

- [ ] About → iCloud shows "Off" by default. Switch it on, reopen the app: the line says it is syncing (or
      says why not). A folder `Backups/before-icloud-…` now exists in the app's data (a safety copy).
- [ ] On a second device signed in to the same Apple Account (with sync on), your sessions, their routes and
      trail counts appear after a few minutes. A new session on one shows on the other.
- [ ] Change the units on one device: the other follows. Set a season goal on one: it shows on the other.
- [ ] Delete a session on one: it disappears from the other. Switching sync off leaves the data in place.
- [ ] With no network, recording and everything else still works; changes upload later.

## 4. Apple Watch: recording on its own

Leave the iPhone at home or switch it to airplane mode with Bluetooth off for the best test of
"Watch-only".

- [ ] **Start** begins a workout. Allow Health and location when asked (first time only).
- [ ] The screen shows **speed** (large) and **heart rate** (large, red) once the first reading
      arrives (until then "--"). Check you can read the heart rate at a glance while moving.
- [ ] Lower your wrist and wait a minute, then raise it: the time and distance kept counting
      (the workout keeps the app alive with the screen off).
- [ ] **Lock / sleep:** lower your wrist: the screen dims to just the numbers and the Pause/End
      buttons disappear. Raise it: the numbers show with "Hold to unlock"; press and hold (about a
      second) to unlock and get Pause/End/Lock back. It locks again after 15 idle seconds, and the
      Lock button locks at once. A sleeve or glove brushing the screen can't pause or end the session.
- [ ] **Pause / Resume** work. **End** asks for confirmation: **Save & End** or **Discard**
      (Discard asks again).
- [ ] After a saved session the idle screen shows the distance and a list of **trails credited**
      (green checks). With no real trail walked, it says no trails.
- [ ] **Season** screen: "N of 47 skied", every trail listed with its difficulty marker, skied
      trails show their count and are brighter.
- [ ] In the iPhone **Health** app (or Fitness): the session is saved as a *Cross Country Skiing*
      workout with a route map and heart rate.
- [ ] The **Units** button on the Watch start screen switches miles/km (speed, distance, saved message).
- [ ] **Crash recovery:** start a session on the Watch, walk for a minute, then force-quit the app (hold
      the side button, then use the app's switcher) or let it be killed. Reopen the app: it should reconnect
      to the running workout, show the same time and distance (still counting) with "Recovered after a
      restart", and ending it should save one session with the whole route. If the workout can't be resumed,
      the start screen shows "Unfinished session" with Save / Discard; Save sends what was recorded to the
      iPhone (no Health workout).
- [ ] The location permission being denied shows "Location is off" during a session.

## 5. Watch to iPhone

- [ ] **Recording on both at once:** start on the Watch, then tap Start on the iPhone: it asks "Your Apple
      Watch is recording" with *Start on iPhone Too*. Do the same the other way (Watch Start while the
      phone records): "iPhone is recording". Ski a short loop with both, end both. You should end up with
      **one** session (the Watch's, with heart rate), named as you named the phone's, not two.
- [ ] **Start on iPhone starts the Watch too:** tap Start Skiing on the phone: within a few seconds the
      Watch app opens and starts recording (first time: allow Health/location on the Watch). Turn this
      off in About → Apple Watch → *Also record on Apple Watch*.
- [ ] **Start on the Watch shows on the iPhone:** start on the Watch, open the phone app's Map tab: a
      card "Apple Watch is recording · 12:34 · 1.2 mi" appears and updates every few seconds, with
      Pause/Resume and End buttons that act on the Watch.
- [ ] **Pause / Resume / End stay in step:** pause on either device and the other pauses; end with Save
      on either and the other ends and saves too; Discard on either discards on the other. After ending,
      you get **one** session (the Watch's, with heart rate).
- [ ] The Live Activity appears on the Watch's Smart Stack when the iPhone records (system behavior;
      its "continue on iPhone" tap just opens the phone app).

- [ ] With both devices near each other, the session arrives on the iPhone without opening the
      Watch app, and the iPhone shows its summary the next time it opens.
- [ ] Record a session with the iPhone **away** (airplane mode). The Watch idle screen shows
      "1 waiting for iPhone". Bring the phone back and open the iPhone app: the session arrives, the
      Watch's waiting count clears.
- [ ] Import twice is safe: the session is not duplicated in History.

## 6. Battery and robustness

- [ ] Note the Watch battery before and after an hour-long workout. (Typical drain should be
      comparable to the Workout app's cross-country skiing; report if it is far worse.)
- [ ] Note the iPhone battery drain over a long recording with the screen off.
- [ ] Cold weather: the Watch still records with gloves on (the Start/End buttons are big enough).
- [ ] Heart rate is steady and plausible compared with the Workout app.
- [ ] GPS accuracy under trees: the recorded route stays close to the trail (compare the replay to
      the map).

## 7. Report back

For each failed item: what you did, what you expected, what happened, the device and OS version,
and a screenshot if possible. Copy the console log from Xcode (Window → Devices and Simulators →
Open Console) if the app crashed.
