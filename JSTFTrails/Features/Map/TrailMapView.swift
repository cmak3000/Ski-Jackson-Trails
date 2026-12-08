import SwiftUI
import MapKit
import SwiftData

struct TrailMapView: View {
    @Environment(AppRouter.self) private var router
    @State private var selectedTrail: Trail?
    @State private var recenterRequest = false
    @Query private var sessions: [Session]
    @Query private var marks: [TrailMark]
    /// Emphasize trails still to ski this season and fade the ones already skied
    /// (user-toggleable, remembered between launches).
    @AppStorage("highlightUnskiedTrails") private var highlightUnskied = true
    /// Offline USGS topo basemap instead of Apple Maps (off by default).
    @AppStorage("showTopoMap") private var showTopo = false
    @Environment(\.colorScheme) private var colorScheme

    private let trails = TrailDataService.shared.trails
    private let labelProvider = TrailLabelProvider(trails: TrailDataService.shared.trails)

    var body: some View {
        MapViewRepresentable(
            selectedTrail: $selectedTrail,
            recenterRequest: $recenterRequest,
            skiedNames: SeasonProgress.skiedNames(sessions: sessions, marks: marks, season: .current),
            highlightUnskied: highlightUnskied,
            showTopo: showTopo,
            trails: trails,
            labelProvider: labelProvider
        )
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .topTrailing) { legendOverlay }
        .overlay(alignment: .bottomTrailing) {
            VStack(spacing: 12) {
                topoToggleButton
                skiedToggleButton
                locateButton
            }
        }
        .sheet(item: $selectedTrail) { trail in
            TrailDetailSheet(details: TrailDataService.shared.combinedDetails(forName: trail.name))
                .presentationDetents([.medium, .large])
        }
        .onChange(of: router.focusTrailName) { _, name in
            guard let name, let trail = trails.first(where: { $0.name == name }) else { return }
            selectedTrail = trail        // highlights, zooms, and opens the detail sheet
            router.focusTrailName = nil
        }
    }

    /// Uses the same circle / square / diamond markers as the Season list, so difficulty
    /// is never conveyed by color alone.
    private var legendOverlay: some View {
        VStack(alignment: .trailing, spacing: 4) {
            ForEach(Difficulty.allCases, id: \.self) { diff in
                HStack(spacing: 6) {
                    Text(diff.label).font(.caption2)
                    Image(systemName: diff.symbol)
                        .font(.system(size: 10))
                        .foregroundStyle(diff.color)
                }
            }
            if highlightUnskied {
                Text("Faded: already skied")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        // Floating over the map; cap its growth so it doesn't hide the trails.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
        // Over the topo map (always light) the legend stays light too, so its markers match the lines.
        .environment(\.colorScheme, showTopo ? .light : colorScheme)
        .padding(12)
    }

    private var skiedToggleButton: some View {
        Button {
            highlightUnskied.toggle()
        } label: {
            Image(systemName: highlightUnskied ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .foregroundStyle(highlightUnskied ? .green : .primary)
                .padding(10)
                .background(.thinMaterial, in: Circle())
        }
        .accessibilityLabel("Highlight trails still to ski")
        .accessibilityValue(highlightUnskied ? "On" : "Off")
    }

    private var topoToggleButton: some View {
        Button {
            showTopo.toggle()
        } label: {
            Image(systemName: showTopo ? "mountain.2.fill" : "mountain.2")
                .foregroundStyle(showTopo ? .green : .primary)
                .padding(10)
                .background(.thinMaterial, in: Circle())
        }
        .accessibilityLabel("Offline topo map")
        .accessibilityValue(showTopo ? "On" : "Off")
    }

    private var locateButton: some View {
        Button {
            recenterRequest = true
        } label: {
            Image(systemName: "location.fill")
                .padding(10)
                .background(.thinMaterial, in: Circle())
        }
        .padding(16)
    }

}

struct TrailLabel: Identifiable {
    let id: String   // trail name — stable across region changes so labels glide rather than pop
    let name: String
    let coordinate: CLLocationCoordinate2D
}

// Produces one label per unique trail name, anchored to the portion of that
// trail currently on screen. As the user pans/zooms, each label re-centers on
// its visible stretch instead of staying pinned to a fixed midpoint.
//
// The OSM data splits trails into many same-named segments, so coordinates are
// merged per name to avoid stacking duplicate labels.
struct TrailLabelProvider {
    private let coordsByName: [String: [CLLocationCoordinate2D]]

    init(trails: [Trail]) {
        var dict: [String: [CLLocationCoordinate2D]] = [:]
        for trail in trails {
            dict[trail.name, default: []].append(contentsOf: trail.clCoordinates)
        }
        coordsByName = dict
    }

    func labels(in region: MKCoordinateRegion) -> [TrailLabel] {
        let latMin = region.center.latitude - region.span.latitudeDelta / 2
        let latMax = region.center.latitude + region.span.latitudeDelta / 2
        let lonMin = region.center.longitude - region.span.longitudeDelta / 2
        let lonMax = region.center.longitude + region.span.longitudeDelta / 2

        var result: [TrailLabel] = []
        for (name, coords) in coordsByName {
            let visible = coords.filter {
                $0.latitude >= latMin && $0.latitude <= latMax &&
                $0.longitude >= lonMin && $0.longitude <= lonMax
            }
            guard !visible.isEmpty else { continue }

            // Anchor at the on-trail point nearest the centroid of the visible
            // stretch — keeps the label on the line and within view.
            let avgLat = visible.reduce(0) { $0 + $1.latitude } / Double(visible.count)
            let avgLon = visible.reduce(0) { $0 + $1.longitude } / Double(visible.count)
            let anchor = visible.min { a, b in
                let da = pow(a.latitude - avgLat, 2) + pow(a.longitude - avgLon, 2)
                let db = pow(b.latitude - avgLat, 2) + pow(b.longitude - avgLon, 2)
                return da < db
            }!

            result.append(TrailLabel(id: name, name: name, coordinate: anchor))
        }
        return result.sorted { $0.name < $1.name }
    }
}
