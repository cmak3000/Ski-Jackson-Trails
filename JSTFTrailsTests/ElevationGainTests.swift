import Testing
import Foundation
@testable import JSTFTrails

struct ElevationGainTests {
    private func gain(_ altitudes: [Double]) -> ElevationGain {
        var result = ElevationGain()
        altitudes.forEach { result.add(altitude: $0) }
        return result
    }

    @Test("a steady climb counts in full")
    func climb() {
        let g = gain([100, 110, 120, 130])
        #expect(g.gainMeters == 30)
        #expect(g.lossMeters == 0)
    }

    @Test("a descent counts as loss, not gain")
    func descent() {
        let g = gain([200, 190, 175])
        #expect(g.gainMeters == 0)
        #expect(g.lossMeters == 25)
    }

    @Test("GPS jitter smaller than the threshold adds nothing")
    func jitter() {
        let g = gain([100, 102, 99, 103, 98, 101, 100, 104, 96])
        #expect(g.gainMeters == 0)
        #expect(g.lossMeters == 0)
    }

    @Test("up and down again counts both")
    func hill() {
        let g = gain([100, 120, 140, 120, 100])
        #expect(g.gainMeters == 40)
        #expect(g.lossMeters == 40)
    }

    @Test("a slow climb of small steps is still counted once it adds up")
    func slowClimb() {
        let g = gain([100, 102, 104, 106, 108, 110])
        #expect(g.gainMeters >= 5)
        #expect(g.gainMeters <= 10)
    }

    @Test("an empty or single-point track has no elevation change")
    func tiny() {
        #expect(gain([]).gainMeters == 0)
        #expect(gain([500]).gainMeters == 0)
    }

    @Test("fixes with no valid altitude (stored as 0) are ignored")
    func invalidAltitude() {
        let now = Date()
        func point(_ altitude: Double) -> TrackPoint {
            TrackPoint(latitude: 44.2, longitude: -71.2, altitude: altitude, speed: 2, timestamp: now)
        }
        let g = ElevationGain.compute(from: [point(300), point(0), point(320), point(0), point(340)])
        #expect(g.gainMeters == 40)
        #expect(g.lossMeters == 0)
    }
}
