import Testing
import Foundation
@testable import JSTFTrails

@Suite("Trail detection")
struct TrailMatcherTests {
    private let trail = TestSupport.makeTrail(id: "t1", lengthMeters: 1000)

    @Test("skiing the whole trail credits it")
    func fullTraverse() {
        let track = TestSupport.eastwardTrack(toMeter: 1000)
        #expect(TrailMatcher.detect(trails: [trail], track: track) == ["t1"])
    }

    @Test("a track a few meters off the line still counts (GPS error)")
    func smallOffset() {
        let track = TestSupport.eastwardTrack(toMeter: 1000, northOffset: 8)
        #expect(TrailMatcher.detect(trails: [trail], track: track) == ["t1"])
    }

    @Test("a parallel track well outside the threshold does not")
    func largeOffset() {
        let track = TestSupport.eastwardTrack(toMeter: 1000, northOffset: 60)
        #expect(TrailMatcher.detect(trails: [trail], track: track).isEmpty)
    }

    @Test("only a small part of the trail is not enough")
    func partialCoverageRejected() {
        let track = TestSupport.eastwardTrack(toMeter: 300)   // ~30% of the trail
        #expect(TrailMatcher.detect(trails: [trail], track: track).isEmpty)
    }

    @Test("most of the trail is enough")
    func substantialCoverageAccepted() {
        let track = TestSupport.eastwardTrack(toMeter: 700)   // ~70%, over the 60% bar
        #expect(TrailMatcher.detect(trails: [trail], track: track) == ["t1"])
    }

    /// Regression: the old rule needed 20% of the whole session's points near a trail, so a
    /// long outing across many trails credited almost none of them.
    @Test("a long session across many trails credits every trail")
    func manyTrailsInOneSession() {
        let trails = (0..<8).map { i in
            TestSupport.makeTrail(
                id: "trail-\(i)",
                name: "Trail \(i)",
                lat: TestSupport.baseLat + TestSupport.degreesLat(Double(i) * 400),
                lengthMeters: 600
            )
        }
        let track = (0..<8).flatMap { i in
            TestSupport.eastwardTrack(
                lat: TestSupport.baseLat + TestSupport.degreesLat(Double(i) * 400),
                toMeter: 600,
                startingAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 600)
            )
        }
        let detected = TrailMatcher.detect(trails: trails, track: track)
        #expect(detected == trails.map(\.id).sorted())
    }

    @Test("sparse GPS fixes are filled in between (up to 100 m)")
    func sparseFixesAreInterpolated() {
        // One fix every 80 m: on their own they'd leave half the trail unmatched.
        let track = TestSupport.eastwardTrack(toMeter: 1000, spacing: 80)
        #expect(TrailMatcher.detect(trails: [trail], track: track) == ["t1"])
    }

    @Test("a signal dropout is not drawn as a straight line across the trail")
    func dropoutNotInterpolated() {
        let short = TestSupport.makeTrail(id: "short", lengthMeters: 300)
        // Fixes at the start and end of the trail, with a 200 m hole in between.
        let track = TestSupport.eastwardTrack(fromMeter: 0, toMeter: 50)
            + TestSupport.eastwardTrack(fromMeter: 250, toMeter: 300)
        #expect(TrailMatcher.detect(trails: [short], track: track).isEmpty)
    }

    @Test("a track far from every trail credits nothing")
    func farAway() {
        let track = TestSupport.eastwardTrack(
            lat: TestSupport.baseLat + 0.05, toMeter: 1000
        )
        #expect(TrailMatcher.detect(trails: [trail], track: track).isEmpty)
    }

    @Test("too few fixes credits nothing", arguments: [0, 1])
    func tooFewFixes(count: Int) {
        let track = Array(TestSupport.eastwardTrack(toMeter: 100).prefix(count))
        #expect(TrailMatcher.detect(trails: [trail], track: track).isEmpty)
    }

    @Test("the real trail data is matched too")
    func realTrailData() throws {
        // A single-segment trail, so skiing all of it is also enough for the named-trail credit rule.
        let named = try #require(TrailDataService.shared.namedTrails.first {
            $0.segmentIDs.count == 1 && $0.lengthMi > 0.2
        })
        let real = try #require(TrailDataService.shared.trailsByID[named.segmentIDs.first!])
        let points = real.coordinates.enumerated().map { index, coordinate in
            TestSupport.trackPoint(
                latitude: coordinate[1], longitude: coordinate[0],
                at: Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 5)
            )
        }
        #expect(TrailMatcher.detect(trails: TrailDataService.shared.trails, track: points).contains(real.id))
    }
}

struct TrackSegmentsTests {
    private func point(_ seconds: Double, east meters: Double) -> TrackPoint {
        // About 1.11 m per 0.00001° of latitude, so use latitude for distance.
        TrackPoint(latitude: 44.2 + meters / 111_000, longitude: -71.2, altitude: 300, speed: 2,
                   timestamp: Date(timeIntervalSince1970: 1_700_000_000 + seconds))
    }

    @Test("a continuous track is one stretch")
    func continuous() {
        let points = (0..<10).map { point(Double($0) * 5, east: Double($0) * 10) }
        #expect(TrackPoint.segments(points).count == 1)
    }

    @Test("a pause with a position jump splits the route")
    func pauseAndJump() {
        let points = [point(0, east: 0), point(5, east: 10), point(300, east: 400), point(305, east: 410)]
        let stretches = TrackPoint.segments(points)
        #expect(stretches.count == 2)
        #expect(stretches.map(\.count) == [2, 2])
    }

    @Test("standing still for a while does not split the route")
    func standingStill() {
        let points = [point(0, east: 0), point(5, east: 10), point(120, east: 12), point(125, east: 22)]
        #expect(TrackPoint.segments(points).count == 1)
    }

    @Test("a quick jump with no time gap is kept (GPS hiccup, not a pause)")
    func fastJump() {
        let points = [point(0, east: 0), point(5, east: 200)]
        #expect(TrackPoint.segments(points).count == 1)
    }

    @Test("no points means no stretches")
    func empty() {
        #expect(TrackPoint.segments([]).isEmpty)
    }
}
