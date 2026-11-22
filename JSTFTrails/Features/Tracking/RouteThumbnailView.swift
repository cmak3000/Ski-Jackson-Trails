import SwiftUI

/// A small picture of a session's route over the trail network, for list rows. Drawn from the saved
/// track (no map tiles), so it works offline and is quick to scroll.
struct RouteThumbnailView: View {
    let session: Session
    var size: CGFloat = 56

    @State private var shape: RouteShape?
    @State private var loaded = false

    var body: some View {
        Canvas { context, canvasSize in
            guard let shape else { return }
            func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * canvasSize.width, y: p.y * canvasSize.height) }
            func path(_ stretch: [CGPoint]) -> Path {
                var path = Path()
                for (index, p) in stretch.enumerated() {
                    index == 0 ? path.move(to: point(p)) : path.addLine(to: point(p))
                }
                return path
            }
            for stretch in shape.context {
                context.stroke(path(stretch), with: .color(.secondary.opacity(0.35)),
                               style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
            }
            for stretch in shape.route {
                context.stroke(path(stretch), with: .color(.blue),
                               style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            func dot(_ p: CGPoint, _ color: Color) {
                let c = point(p)
                context.fill(Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)), with: .color(color))
            }
            dot(shape.start, .green)
            dot(shape.end, .red)
        }
        .frame(width: size, height: size)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            if loaded && shape == nil {
                Image(systemName: "figure.skiing.crosscountry").foregroundStyle(.secondary)
            }
        }
        .accessibilityHidden(true)
        .task(id: session.id) { await load() }
    }

    private func load() async {
        let key = session.id.uuidString
        if let cached = RouteShapeCache.shared.cached(for: key) {
            shape = cached
            loaded = true
            return
        }
        // Decoding the route and thinning it is real work: keep it off the main thread.
        let data = session.trackPointsData
        let made = await Task.detached(priority: .utility) { () -> RouteShape? in
            let points = (try? JSONDecoder().decode([TrackPoint].self, from: data)) ?? []
            return RouteThumbnail.shape(for: points, trails: TrailDataService.shared.trails)
        }.value
        RouteShapeCache.shared.store(made, for: key)
        shape = made
        loaded = true
    }
}

#Preview("Route thumbnails") {
    // A session that follows the first few trails in the data, for a quick look.
    let trails = Array(TrailDataService.shared.trails.prefix(4))
    let start = Date()
    var points: [TrackPoint] = []
    for trail in trails {
        for coordinate in trail.coordinates {
            points.append(TrackPoint(latitude: coordinate[1], longitude: coordinate[0], altitude: 500, speed: 3,
                                     timestamp: start.addingTimeInterval(Double(points.count) * 5)))
        }
    }
    let session = Session(durationSeconds: 1800, distanceKm: 3.2, trackPoints: points)
    return HStack(spacing: 16) {
        RouteThumbnailView(session: session)
        RouteThumbnailView(session: session, size: 120)
        RouteThumbnailView(session: Session())
    }
    .padding()
}
