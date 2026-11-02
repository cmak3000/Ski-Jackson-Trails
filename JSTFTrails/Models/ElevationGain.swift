import Foundation

/// Total climb and descent from a series of altitudes.
///
/// GPS altitude is noisy (several meters of jitter even when standing still), so adding up every
/// small rise would invent climbing. Instead a change only counts once it has moved at least
/// `threshold` meters away from the last counted level.
struct ElevationGain: Equatable {
    /// Meters of change needed before a climb or descent is counted.
    static let threshold = 5.0

    private(set) var gainMeters = 0.0
    private(set) var lossMeters = 0.0
    private var reference: Double?

    mutating func add(altitude: Double) {
        guard let level = reference else {
            reference = altitude
            return
        }
        if altitude - level >= Self.threshold {
            gainMeters += altitude - level
            reference = altitude
        } else if level - altitude >= Self.threshold {
            lossMeters += level - altitude
            reference = altitude
        }
    }

    /// The climb and descent of a whole track. A fix with altitude exactly 0 is how a fix with no
    /// valid altitude is stored, so it is skipped.
    static func compute(from points: [TrackPoint]) -> ElevationGain {
        var result = ElevationGain()
        for point in points where point.altitude != 0 {
            result.add(altitude: point.altitude)
        }
        return result
    }
}
