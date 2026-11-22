# Ski Jackson Trails

An iPhone and Apple Watch app for recording cross-country ski sessions on the Jackson Ski Touring
Foundation (JSTF) trail network in Jackson, New Hampshire, and tracking which trails you have
skied each season.

> **Status:** a personal project, still in development.
>
> **Not affiliated with JSTF.** This is an independent, unofficial app. It is not made, endorsed or
> supported by the Jackson Ski Touring Foundation. For official trail conditions, maps and
> information, see the JSTF.

## What it does

- **Record a session** on the iPhone or, on its own, on the Apple Watch (GPS route, distance,
  speed, heart rate; pause/resume; keeps recording with the screen off).
- **Trail credit.** Recorded routes are matched against the trail map. A trail counts as skied
  once you have covered at least 25% of it (or 500 m, whichever is smaller).
- **Season checklist** with per-trail counts, manual adjustments, search and difficulty filters.
- **Offline trail map** (USGS topo with contour lines) that fades the trails you have already skied, plus a live map during a session for
  checking trail names at crossings.
- **Session history** with a route replay, GPX export and a shareable summary card.
- **Watch without an iPhone.** The Watch credits trails itself and keeps its own season checklist, so a
  child with only a Watch can still track the season.
- **Strava upload** (optional): one tap on a session sends it to Strava as a Nordic Ski activity; see
  [docs/STRAVA.md](docs/STRAVA.md) for setup. The Strava keys stay out of the repository.
- **Apple Health.** Sessions recorded on the Watch are saved as cross-country-skiing workouts.

## Requirements

- Xcode 27 or later; iOS 17+ and watchOS 10+.
- To run on a device you need your own Apple developer team. Set it under **Signing &
  Capabilities** for both the `JSTFTrails` and `JSTFTrailsWatch` targets. The Watch app uses the
  HealthKit capability.

## Build and test

1. Open `JSTFTrails.xcodeproj`.
2. Select the **JSTFTrails** scheme and an iPhone simulator, then run (⌘R).
3. Run the unit tests with ⌘U (on a simulator).

The Watch app is the **JSTFTrailsWatch** scheme. Note that Watch-to-iPhone file transfer is not
supported in the simulator; it needs real, paired devices.

## Project layout

| Folder | Contents |
|---|---|
| `JSTFTrails/` | The iPhone app (SwiftUI, SwiftData, MapKit) |
| `JSTFTrailsWatch/` | The Apple Watch app (HealthKit workout, GPS, WatchConnectivity) |
| `JSTFTrailsTests/` | Unit tests (Swift Testing) |

## Data and credits

- **Trail geometry and names** (`JSTFTrails/Resources/jstf_trails.geojson`) come from
  [OpenStreetMap](https://www.openstreetmap.org/copyright), © OpenStreetMap contributors, available
  under the [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/). The MIT
  license below covers the source code; the trail data remains under the ODbL.
- **Elevation values** in that file, and the bundled elevation grid used to compute climb
  (`terrain.pack`, rebuilt by `Tools/make_dem_pack.py`), come from U.S. government (USGS 3DEP)
  elevation data, which is in the public domain.
- **Base map** is the [USGS Topo](https://www.usgs.gov/programs/national-geospatial-program/national-map)
  basemap (U.S. government data, public domain), bundled in the app so the map works without cell
  service. `Tools/make_topo_pack.py` rebuilds `topo_tiles.pack` for the trail region.
- JSTF's official trail map is not included in this repository.

## Testing on real devices

The [real-device test checklist](docs/DEVICE-TEST.md) covers what the simulators cannot: background
GPS, the Watch on its own, Watch-to-iPhone transfer, offline use and battery.

## Publishing

The [App Store publishing checklist](docs/PUBLISHING.md) lists what is needed to release the app,
with drafts of the required [privacy policy](docs/privacy-policy.md) and
[support page](docs/support.md).

## License

The source code is released under the [MIT License](LICENSE).
