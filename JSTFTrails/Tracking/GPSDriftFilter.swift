import Foundation

/// Decides whether a GPS fix is just position noise while standing still.
enum GPSDriftFilter {
    /// Below this speed (m/s) a fix counts as drift only if it also stays within GPS noise.
    static let stationarySpeedMps = 0.5

    /// A fix is drift only if it's both slow AND hasn't left the position-noise radius around
    /// the last accepted fix — so genuinely slow movement (steep climbs, kids) still counts once
    /// it covers more than the GPS error. A negative `speed` means "no valid speed" and is
    /// treated as slow. The first fix of a session (`distanceFromLast == nil`) always counts.
    static func isDrift(speed: Double, distanceFromLast: Double?, horizontalAccuracy: Double) -> Bool {
        guard let distanceFromLast else { return false }
        let isSlow = speed < stationarySpeedMps
        let withinNoise = distanceFromLast < max(5, horizontalAccuracy)
        return isSlow && withinNoise
    }
}
