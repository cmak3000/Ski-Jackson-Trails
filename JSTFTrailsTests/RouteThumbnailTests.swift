import Testing
import Foundation
import CoreGraphics
@testable import JSTFTrails

struct RouteThumbnailTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func point(_ index: Int, lat: Double, lon: Double, gap: Double = 0) -> TrackPoint {
        TrackPoint(latitude: lat, longitude: lon, altitude: 500, speed: 3,
                   timestamp: start.addingTimeInterval(Double(index) * 5 + gap))
    }

    /// A route heading east then north (an L shape), about 500 m on each leg.
    private func lShape(count: Int = 40) -> [TrackPoint] {
        (0..<count).map { i in
            i < count / 2
                ? point(i, lat: 44.2, lon: -71.2 + Double(i) * 0.0003 / Double(count / 2))
                : point(i, lat: 44.2 + Double(i - count / 2) * 0.0045 / Double(count / 2), lon: -71.2 + 0.0003)
        }
    }

    @Test("no route to draw gives nothing")
    func empty() {
        #expect(RouteThumbnail.shape(for: [], trails: []) == nil)
        #expect(RouteThumbnail.shape(for: [point(0, lat: 44.2, lon: -71.2)], trails: []) == nil)
    }

    @Test("every drawn point lies inside the square, with a margin")
    func inside() throws {
        let shape = try #require(RouteThumbnail.shape(for: lShape(), trails: []))
        let all = shape.route.flatMap { $0 } + [shape.start, shape.end]
        #expect(all.allSatisfy { (0.0...1.0).contains($0.x) && (0.0...1.0).contains($0.y) })
        #expect(all.map(\.x).min()! >= 0.05 && all.map(\.y).min()! >= 0.05)
    }

    @Test("north is up: the end of a northbound route is above its start")
    func orientation() throws {
        let shape = try #require(RouteThumbnail.shape(for: lShape(), trails: []))
        #expect(shape.end.y < shape.start.y)
    }

    @Test("a long route is thinned")
    func thinned() throws {
        let points = lShape(count: 3000)
        let shape = try #require(RouteThumbnail.shape(for: points, trails: [], maxRoutePoints: 100))
        #expect(shape.route.map(\.count).reduce(0, +) < 300)
    }

    @Test("a pause with a jump splits the route into two stretches")
    func pauseSplits() throws {
        let points = [point(0, lat: 44.2, lon: -71.2), point(1, lat: 44.2001, lon: -71.2),
                      point(2, lat: 44.2100, lon: -71.2, gap: 300), point(3, lat: 44.2101, lon: -71.2, gap: 300)]
        let shape = try #require(RouteThumbnail.shape(for: points, trails: []))
        #expect(shape.route.count == 2)
    }

    @Test("a route that hardly moved still draws, without dividing by zero")
    func stationary() throws {
        let points = [point(0, lat: 44.2, lon: -71.2), point(1, lat: 44.2, lon: -71.2)]
        let shape = try #require(RouteThumbnail.shape(for: points, trails: []))
        #expect(shape.route.flatMap { $0 }.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    @Test("only trails near the route are drawn for context")
    func context() throws {
        let near = TestSupport.makeTrail(id: "near", name: "Near")
        let far = Trail(id: "far", name: "Far", difficulty: .easy, lengthKm: 1, grooming: "", lit: false,
                        coordinates: near.coordinates.map { [$0[0] + 1.0, $0[1] + 1.0, 0] })
        // A route right along the "near" trail.
        let track = near.coordinates.enumerated().map { i, c in point(i, lat: c[1], lon: c[0]) }
        let shape = try #require(RouteThumbnail.shape(for: track, trails: [near, far]))
        #expect(shape.context.count == 1)
    }

    @Test("the cache remembers a drawing, and 'nothing to draw'")
    func cache() throws {
        let cache = RouteShapeCache()
        #expect(cache.cached(for: "a") == nil)
        let shape = try #require(RouteThumbnail.shape(for: lShape(), trails: []))
        cache.store(shape, for: "a")
        cache.store(nil, for: "b")
        #expect(cache.cached(for: "a") == .some(shape))
        #expect(cache.cached(for: "b") == .some(nil))
    }
}
