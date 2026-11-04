import SwiftUI
import SwiftData
import CoreLocation

/// The trail map while a session is recording: shows where you are, follows you as you move,
/// and lets you tap a nearby trail to read its name (for trail crossings). Recording carries on
/// underneath — this is a layer over the stats screen until you close it.
struct SessionMapView: View {
    let tracker: SessionTracker
    /// Called when the user taps Done.
    let onClose: () -> Void

    @Query private var sessions: [Session]
    @Query private var marks: [TrailMark]
    @AppStorage("highlightUnskiedTrails") private var highlightUnskied = true
    @AppStorage("showTopoMap") private var showTopo = false

    @State private var selectedTrail: Trail?
    @State private var recenterRequest = false

    private let trails = TrailDataService.shared.trails
    private let labelProvider = TrailLabelProvider(trails: TrailDataService.shared.trails)
    /// Last known position, so the map opens already zoomed in on you.
    private let startCenter = LocationService.shared.currentLocation?.coordinate

    var body: some View {
        ZStack {
            MapViewRepresentable(
                selectedTrail: $selectedTrail,
                recenterRequest: $recenterRequest,
                skiedNames: SeasonProgress.skiedNames(sessions: sessions, marks: marks, season: .current),
                highlightUnskied: highlightUnskied,
                showTopo: showTopo,
                trails: trails,
                labelProvider: labelProvider,
                followsUser: true,
                initialCenter: startCenter,
                frameSelection: false,   // stay on your position instead of zooming away
                tapTolerance: 36         // generous: tapped on the move, possibly with gloves
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Spacer()
                HStack {
                    Spacer()
                    recenterButton
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                bottomPanel
            }
        }
    }

    // MARK: - Pieces

    private var topBar: some View {
        HStack {
            Button {
                onClose()
            } label: {
                Label("Done", systemImage: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
            }
            Spacer()
            recordingPill
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// Reassurance that recording is still running while you look at the map.
    private var recordingPill: some View {
        HStack(spacing: 6) {
            Image(systemName: tracker.isPaused ? "pause.circle.fill" : "record.circle")
                .foregroundStyle(tracker.isPaused ? .orange : .red)
            Text("\(Session.clockString(tracker.elapsedSeconds)) · \(UnitSettings.shared.system.distanceText(km: tracker.distanceKm))")
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tracker.isPaused ? "Session paused" : "Recording")
    }

    private var recenterButton: some View {
        Button {
            recenterRequest = true
        } label: {
            Image(systemName: "location.fill")
                .font(.title3)
                .padding(14)
                .background(.regularMaterial, in: Circle())
        }
        .accessibilityLabel("Center on my location")
    }

    @ViewBuilder
    private var bottomPanel: some View {
        if let trail = selectedTrail {
            trailCard(for: trail)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            Text("Tap a trail to see its name and skied status")
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 24)
        }
    }

    /// A compact read-out for the tapped trail — quick to read at a crossing.
    private func trailCard(for trail: Trail) -> some View {
        let details = TrailDataService.shared.combinedDetails(forName: trail.name)
        let times = SeasonProgress.count(for: trail.name, sessions: sessions, marks: marks, season: .current)
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(trail.name)
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Image(systemName: details.difficulty.symbol)
                        .foregroundStyle(details.difficulty.color)
                    Text("\(details.difficulty.label) · \(UnitSettings.shared.system.distanceText(miles: details.lengthMi))")
                }
                .font(.subheadline)
                Label(
                    times > 0 ? "Skied ×\(times) this season" : "Not skied yet this season",
                    systemImage: times > 0 ? "checkmark.circle.fill" : "circle"
                )
                .font(.subheadline)
                .foregroundStyle(times > 0 ? .green : .secondary)
            }
            Spacer(minLength: 0)
            Button {
                selectedTrail = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
    }
}
