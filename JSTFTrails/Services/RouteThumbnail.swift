import Foundation
import CoreGraphics

/// A session's route reduced to a small drawing: the route and the trails around it, scaled into a
/// unit square (0...1, y down) so a thumbnail can draw it at any size.
struct RouteShape: Equatable {
    /// The recorded route, in continuous stretches (a pause is a gap, not a straight line).
    var route: [[CGPoint]]
    /// The JSTF trails near the route, for context.
    var context: [[CGPoint]]
    var start: CGPoint
    var end: CGPoint
}

enum RouteThumbnail {
    /// Builds the drawing for a track. Returns nil when there is no route to draw.
    ///
    /// The route is thinned to about `maxRoutePoints` points (a thumbnail doesn't need every GPS fix) and
    /// scaled to fit with a margin, keeping its true shape (longitude is shortened by the latitude).
    static func shape(for points: [TrackPoint], trails: [Trail], maxRoutePoints: Int = 150,
                      margin: Double = 0.12) -> RouteShape? {
        guard points.count >= 2 else { return nil }

        let lats = points.map(\.latitude), lons = points.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return nil }
        let midLat = (minLat + maxLat) / 2, midLon = (minLon + maxLon) / 2
        let lonScale = cos(midLat * .pi / 180)

        // Size of the route in "degrees of latitude"; at least a tiny amount, so a route that hardly
        // moved doesn't divide by zero.
        let width = (maxLon - minLon) * lonScale, height = maxLat - minLat
        let extent = max(width, height, 0.0002)
        let scale = (1 - 2 * margin) / extent

        func project(lat: Double, lon: Double) -> CGPoint {
            CGPoint(x: 0.5 + (lon - midLon) * lonScale * scale, y: 0.5 - (lat - midLat) * scale)
        }

        // Thin the route evenly, keeping the first and last point of each stretch.
        let stride = max(1, points.count / maxRoutePoints)
        let route = TrackPoint.segments(points).map { stretch -> [CGPoint] in
            var shown = Swift.stride(from: 0, to: stretch.count, by: stride).map { stretch[$0] }
            if let last = stretch.last, shown.last?.timestamp != last.timestamp { shown.append(last) }
            return shown.map { project(lat: $0.latitude, lon: $0.longitude) }
        }.filter { $0.count >= 2 }
        guard !route.isEmpty,
              let first = points.first, let last = points.last else { return nil }

        // Trails that come near the route (within a margin of its box), thinned the same way.
        let pad = extent * (margin * 2 + 0.3)
        let latRange = (minLat - pad)...(maxLat + pad)
        let lonRange = (minLon - pad / lonScale)...(maxLon + pad / lonScale)
        let context = trails.compactMap { trail -> [CGPoint]? in
            let coords = trail.coordinates.filter { $0.count >= 2 }
            guard coords.contains(where: { latRange.contains($0[1]) && lonRange.contains($0[0]) }) else { return nil }
            let step = max(1, coords.count / 40)
            return Swift.stride(from: 0, to: coords.count, by: step).map {
                project(lat: coords[$0][1], lon: coords[$0][0])
            }
        }

        return RouteShape(
            route: route, context: context,
            start: project(lat: first.latitude, lon: first.longitude),
            end: project(lat: last.latitude, lon: last.longitude))
    }
}

/// Remembers drawings already made, so scrolling a list doesn't redo them.
final class RouteShapeCache: @unchecked Sendable {
    static let shared = RouteShapeCache()

    private final class Box { let shape: RouteShape?; init(_ shape: RouteShape?) { self.shape = shape } }
    private let cache = NSCache<NSString, Box>()

    init() { cache.countLimit = 300 }

    /// `.some(nil)` means "looked, and there is nothing to draw"; `.none` means "not made yet".
    func cached(for key: String) -> RouteShape?? {
        cache.object(forKey: key as NSString).map { $0.shape }
    }

    func store(_ shape: RouteShape?, for key: String) {
        cache.setObject(Box(shape), forKey: key as NSString)
    }
}
