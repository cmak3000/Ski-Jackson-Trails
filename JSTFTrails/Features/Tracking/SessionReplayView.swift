import SwiftUI
import MapKit

/// The recorded route with a scrubber: drag the slider (or press play) to move a marker
/// along the track and see the time, speed and elevation at that point.
struct SessionReplayView: View {
    let points: [TrackPoint]
    /// The route in continuous stretches, so a pause in the recording is a gap, not a straight line.
    private let routeSegments: [[CLLocationCoordinate2D]]

    @State private var position = 0.0
    @State private var isPlaying = false

    /// A full replay takes about this long regardless of how long the session was.
    private static let replaySeconds = 20.0
    private static let tick = Duration.milliseconds(50)

    init(points: [TrackPoint]) {
        self.points = points
        self.routeSegments = TrackPoint.segments(points).map { $0.map(\.coordinate) }
    }

    private var lastIndex: Double { Double(max(points.count - 1, 1)) }

    private var current: TrackPoint {
        points[min(max(Int(position.rounded()), 0), points.count - 1)]
    }

    var body: some View {
        VStack(spacing: 10) {
            Map {
                ForEach(routeSegments.indices, id: \.self) { index in
                    MapPolyline(coordinates: routeSegments[index])
                        .stroke(.blue, lineWidth: 3)
                }
                Annotation("", coordinate: current.coordinate) {
                    Circle()
                        .fill(.orange)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .shadow(radius: 2)
                }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 12) {
                Button {
                    isPlaying.toggle()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel(isPlaying ? "Pause replay" : "Play replay")

                Slider(value: $position, in: 0...lastIndex)
                    .accessibilityLabel("Replay position")
            }

            HStack(spacing: 0) {
                readout(value: elapsedText, label: "Time")
                readout(value: UnitSettings.shared.system.speedText(mph: current.speedMph), label: "Speed")
                readout(value: UnitSettings.shared.system.elevationText(meters: current.altitude), label: "Elevation")
            }
        }
        .task(id: isPlaying) { await play() }
    }

    private var elapsedText: String {
        let seconds = Int(current.timestamp.timeIntervalSince(points[0].timestamp))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func readout(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Advances the marker until the end, or until playback is paused (the task is
    /// cancelled when `isPlaying` changes).
    private func play() async {
        guard isPlaying else { return }
        if position >= lastIndex { position = 0 }
        let ticks = Self.replaySeconds / 0.05
        let step = max(1, lastIndex / ticks)
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.tick)
            guard !Task.isCancelled else { return }
            position = min(lastIndex, position + step)
            if position >= lastIndex {
                isPlaying = false
                return
            }
        }
    }
}
