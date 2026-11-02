import SwiftUI
import MapKit

struct SessionSummaryView: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    /// Built once when the screen appears, then offered in the share menu.
    @State private var gpxFile: SessionGPXFile?
    @State private var shareCard: UIImage?

    var body: some View {
        // Computed once: `trackPoints` decodes JSON on every access, and the trail list
        // groups the session's OSM segments into whole named trails.
        let points = session.trackPoints
        let skiedTrails = TrailDataService.shared.skiedTrails(forSegmentIDs: session.trailIDs)
        let elevation = ElevationGain.compute(from: points)

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Route with a scrubber / play button (needs at least two fixes)
                    if points.count >= 2 {
                        SessionReplayView(points: points)
                            .padding(.horizontal)
                    }

                    // Stats cards
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        statCard(icon: "speedometer", label: "Max Speed",
                                 value: UnitSettings.shared.system.speedText(mph: session.maxSpeedMph))
                        statCard(icon: "arrow.triangle.swap", label: "Distance",
                                 value: UnitSettings.shared.system.distanceText(km: session.distanceKm))
                        statCard(icon: "arrow.up.right", label: "Climb",
                                 value: UnitSettings.shared.system.elevationText(meters: elevation.gainMeters))
                        statCard(icon: "arrow.down.right", label: "Descent",
                                 value: UnitSettings.shared.system.elevationText(meters: elevation.lossMeters))
                        statCard(icon: "clock", label: "Duration",
                                 value: session.formattedDuration)
                        statCard(icon: "mappin.and.ellipse", label: "Trails",
                                 value: "\(skiedTrails.count)")
                    }
                    .padding(.horizontal)

                    // Trails skied — one row per named trail, however many segments it has
                    if !skiedTrails.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Trails Skied")
                                .font(.headline)
                                .padding(.horizontal)
                            ForEach(skiedTrails) { trail in
                                HStack {
                                    Image(systemName: trail.difficulty.symbol)
                                        .font(.system(size: 10))
                                        .foregroundStyle(trail.difficulty.color)
                                    Text(trail.name)
                                    Spacer()
                                    // "0.7 of 2.9 mi" when only part of the trail was skied
                                    Text(trail.isPartial
                                         ? "\(UnitSettings.shared.system.distanceText(miles: trail.skiedMi, withUnit: false)) of \(UnitSettings.shared.system.distanceText(miles: trail.totalMi))"
                                         : UnitSettings.shared.system.distanceText(miles: trail.totalMi))
                                        .foregroundStyle(.secondary)
                                        .font(.caption)
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Session Summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    shareMenu(hasTrack: points.count >= 2)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                guard points.count >= 2 else { return }
                gpxFile = SessionGPXFile(date: session.date, points: points)
                // The card needs a map snapshot, so it arrives a moment later.
                shareCard = await SessionShareCardRenderer.image(
                    points: points,
                    stats: SessionShareStats(session: session, trailNames: skiedTrails.map(\.name))
                )
            }
        }
    }

    private func shareMenu(hasTrack: Bool) -> some View {
        Menu {
            if let gpxFile {
                ShareLink(item: gpxFile, preview: SharePreview(gpxFile.filename)) {
                    Label("Export GPX Track", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
            }
            if let shareCard {
                ShareLink(
                    item: Image(uiImage: shareCard),
                    preview: SharePreview("Ski session", image: Image(uiImage: shareCard))
                ) {
                    Label("Share Card", systemImage: "photo")
                }
            } else if hasTrack {
                Label("Preparing share card…", systemImage: "hourglass")
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .disabled(!hasTrack)
        .accessibilityLabel("Share session")
    }

    private func statCard(icon: String, label: String, value: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.bold())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
