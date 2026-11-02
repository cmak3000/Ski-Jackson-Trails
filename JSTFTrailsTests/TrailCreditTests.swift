import Testing
import Foundation
@testable import JSTFTrails

/// The second step of detection: a *named* trail (made of several map segments) is only
/// credited when the covered segments add up to a meaningful part of it. Regression for the
/// real walk of 2026-11-01, where 50 m beside "8. John" (about 2.5 km) credited the whole trail.
@Suite("Named-trail credit")
struct TrailCreditTests {
    /// A long trail split into `count` 300 m segments, each on its own latitude so they can
    /// be skied (or brushed past) one at a time.
    private func segmentedTrail(name: String = "Long Trail", count: Int) -> [Trail] {
        (0..<count).map { i in
            TestSupport.makeTrail(
                id: "seg-\(i)",
                name: name,
                lat: TestSupport.baseLat + TestSupport.degreesLat(Double(i) * 400),
                lengthMeters: 300
            )
        }
    }

    /// A track along the first `segments` segments, one after another.
    private func ski(_ segments: Int) -> [TrackPoint] {
        (0..<segments).flatMap { i in
            TestSupport.eastwardTrack(
                lat: TestSupport.baseLat + TestSupport.degreesLat(Double(i) * 400),
                toMeter: 300,
                startingAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 600)
            )
        }
    }

    @Test("skiing one 300 m piece of a 3 km trail is not skiing the trail")
    func brushingPastIsNotCredited() {
        let trail = segmentedTrail(count: 10)          // 3 km; 300 m is only 10%
        #expect(TrailMatcher.detect(trails: trail, track: ski(1)).isEmpty)
    }

    @Test("covering a quarter of the trail credits it")
    func quarterOfTheTrailCredits() {
        let trail = segmentedTrail(count: 10)          // 3 km; 3 pieces = 900 m = 30%
        #expect(TrailMatcher.detect(trails: trail, track: ski(3)) == ["seg-0", "seg-1", "seg-2"])
    }

    @Test("on a very long trail, 500 m is enough")
    func fiveHundredMetersIsEnough() {
        let trail = segmentedTrail(count: 20)          // 6 km: a quarter would be 1.5 km
        #expect(TrailMatcher.detect(trails: trail, track: ski(1)).isEmpty)                 // 300 m
        #expect(TrailMatcher.detect(trails: trail, track: ski(2)) == ["seg-0", "seg-1"])   // 600 m
    }

    @Test("a short trail only needs a quarter of itself")
    func shortTrail() {
        let short = TestSupport.makeTrail(id: "short", name: "Short Trail", lengthMeters: 200)
        let track = TestSupport.eastwardTrack(toMeter: 200)
        #expect(TrailMatcher.detect(trails: [short], track: track) == ["short"])
    }

    @Test("other trails in the same session are judged on their own")
    func independentTrails() {
        let long = segmentedTrail(name: "Long Trail", count: 10)
        let shortLat = TestSupport.baseLat + TestSupport.degreesLat(5_000)
        let short = TestSupport.makeTrail(id: "short", name: "Short Trail", lat: shortLat, lengthMeters: 400)
        let track = ski(1) + TestSupport.eastwardTrack(
            lat: shortLat, toMeter: 400,
            startingAt: Date(timeIntervalSince1970: 1_700_100_000)
        )
        // Brushing one piece of the long trail earns nothing; the short trail is fully skied.
        #expect(TrailMatcher.detect(trails: long + [short], track: track) == ["short"])
    }

    @Test("the thresholds are what the app documents")
    func constants() {
        #expect(TrailMatcher.minTrailShare == 0.25)
        #expect(TrailMatcher.minTrailMeters == 500)
    }
}
