import Testing
import Foundation
@testable import JSTFTrails

@Suite("GPS drift filter")
struct GPSDriftFilterTests {
    @Test("the first fix of a session always counts")
    func firstFix() {
        #expect(!GPSDriftFilter.isDrift(speed: 0, distanceFromLast: nil, horizontalAccuracy: 5))
    }

    @Test("slow and inside the noise radius is drift")
    func standingStill() {
        #expect(GPSDriftFilter.isDrift(speed: 0.2, distanceFromLast: 2, horizontalAccuracy: 5))
    }

    @Test("slow but moved beyond the noise radius is real movement")
    func slowButRealMovement() {
        // A steep climb or a small child: under 0.5 m/s, yet 12 m from the last fix.
        #expect(!GPSDriftFilter.isDrift(speed: 0.3, distanceFromLast: 12, horizontalAccuracy: 5))
    }

    @Test("moving at speed is never drift, even for a short hop")
    func movingFast() {
        #expect(!GPSDriftFilter.isDrift(speed: 3, distanceFromLast: 1, horizontalAccuracy: 5))
    }

    @Test("an invalid (negative) speed is judged on distance alone")
    func invalidSpeed() {
        #expect(GPSDriftFilter.isDrift(speed: -1, distanceFromLast: 3, horizontalAccuracy: 5))
        #expect(!GPSDriftFilter.isDrift(speed: -1, distanceFromLast: 20, horizontalAccuracy: 5))
    }

    @Test("a worse GPS accuracy widens the noise radius")
    func accuracyWidensRadius() {
        #expect(GPSDriftFilter.isDrift(speed: 0.1, distanceFromLast: 8, horizontalAccuracy: 15))
        #expect(!GPSDriftFilter.isDrift(speed: 0.1, distanceFromLast: 8, horizontalAccuracy: 5))
    }

    @Test("the speed threshold itself counts as moving")
    func thresholdBoundary() {
        #expect(!GPSDriftFilter.isDrift(
            speed: GPSDriftFilter.stationarySpeedMps, distanceFromLast: 1, horizontalAccuracy: 5
        ))
    }
}
