import SwiftUI
import MapKit

/// The text shown on a session's share card.
struct SessionShareStats {
    let dateText: String
    /// The session's own name, when it has one.
    let title: String?
    let distanceText: String
    let durationText: String
    let maxSpeedText: String
    let paceText: String
    /// "142 avg / 171 max", or nil when there was no heart-rate data.
    let heartRateText: String?
    let trailNames: [String]

    @MainActor
    init(session: Session, trailNames: [String]) {
        dateText = session.date.formatted(date: .long, time: .omitted)
        title = session.customName
        paceText = UnitSettings.shared.system.paceText(distanceKm: session.distanceKm, seconds: session.durationSeconds) ?? "–"
        heartRateText = session.avgHeartRate.flatMap { avg in
            session.maxHeartRate.map { "\(Int(avg.rounded())) avg / \(Int($0.rounded())) max" }
        }
        distanceText = UnitSettings.shared.system.distanceText(km: session.distanceKm)
        durationText = session.formattedDuration
        maxSpeedText = UnitSettings.shared.system.speedText(mph: session.maxSpeedMph)
        self.trailNames = trailNames
    }
}

/// A shareable image: the route drawn on a map, with the session's headline stats.
struct SessionShareCard: View {
    let mapImage: UIImage
    let stats: SessionShareStats

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(uiImage: mapImage)
                .resizable()
                .scaledToFill()
                .frame(width: 340, height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 2) {
                Text("SKI JACKSON TRAILS")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.green)
                if let title = stats.title {
                    Text(title).font(.title3.bold()).lineLimit(1)
                    Text(stats.dateText).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(stats.dateText).font(.title3.bold())
                }
            }

            HStack(spacing: 0) {
                stat(stats.distanceText, "Distance")
                stat(stats.durationText, "Time")
                stat(stats.maxSpeedText, "Top Speed")
            }
            HStack(spacing: 0) {
                stat(stats.paceText, "Avg Pace")
                if let heartRate = stats.heartRateText {
                    stat(heartRate, "Heart Rate (bpm)")
                }
            }

            if !stats.trailNames.isEmpty {
                Text("\(stats.trailNames.count) trail\(stats.trailNames.count == 1 ? "" : "s"): "
                     + stats.trailNames.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(16)
        .frame(width: 372, alignment: .leading)
        .background(Color.white)
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)   // a share image shouldn't depend on the sharer's appearance
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

enum SessionShareCardRenderer {
    private static let mapSize = CGSize(width: 340, height: 200)

    /// Renders the card, or nil if the map snapshot couldn't be made (e.g. offline).
    @MainActor
    static func image(points: [TrackPoint], stats: SessionShareStats) async -> UIImage? {
        guard points.count >= 2, let map = await routeImage(points: points) else { return nil }
        let renderer = ImageRenderer(content: SessionShareCard(mapImage: map, stats: stats))
        renderer.scale = 3
        return renderer.uiImage
    }

    /// A map snapshot framing the whole route, with the route drawn on top
    /// (MKMapSnapshotter doesn't draw overlays itself).
    private static func routeImage(points: [TrackPoint]) async -> UIImage? {
        let coordinates = points.map(\.coordinate)

        var bounds = MKMapRect.null
        for coordinate in coordinates {
            bounds = bounds.union(MKMapRect(origin: MKMapPoint(coordinate), size: MKMapSize(width: 0, height: 0)))
        }

        // Pad the route, keep a sensible minimum extent for very short tracks,
        // and match the card's aspect ratio.
        let aspect = mapSize.width / mapSize.height
        let minWidth = MKMapPointsPerMeterAtLatitude(coordinates[0].latitude) * 500
        var width = max(bounds.width * 1.3, minWidth)
        var height = max(bounds.height * 1.3, minWidth / aspect)
        if width / height > aspect { height = width / aspect } else { width = height * aspect }

        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
        options.size = mapSize
        options.pointOfInterestFilter = .excludingAll
        options.traitCollection = UITraitCollection(userInterfaceStyle: .light)

        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = snapshot.image.scale
        return UIGraphicsImageRenderer(size: snapshot.image.size, format: format).image { _ in
            snapshot.image.draw(at: .zero)

            let path = UIBezierPath()
            // One stretch at a time, so a pause in the recording is a gap, not a straight line.
            for stretch in TrackPoint.segments(points) {
                for (index, point) in stretch.enumerated() {
                    let position = snapshot.point(for: point.coordinate)
                    index == 0 ? path.move(to: position) : path.addLine(to: position)
                }
            }
            path.lineWidth = 4
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            UIColor.systemBlue.setStroke()
            path.stroke()

            func dot(at coordinate: CLLocationCoordinate2D, color: UIColor) {
                let center = snapshot.point(for: coordinate)
                let rect = CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12)
                let circle = UIBezierPath(ovalIn: rect)
                color.setFill()
                circle.fill()
                UIColor.white.setStroke()
                circle.lineWidth = 2
                circle.stroke()
            }
            dot(at: coordinates[0], color: .systemGreen)
            dot(at: coordinates[coordinates.count - 1], color: .systemRed)
        }
    }
}
