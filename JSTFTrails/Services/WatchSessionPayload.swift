import Foundation

/// A session recorded on the Apple Watch, as sent to the phone.
///
/// This one file is compiled into both the phone and the Watch app, so they can't disagree about
/// the format. The JSON it produces is what travels between them (and `WatchSessionImporterTests`
/// pins it). Dates use the default encoding (seconds since 2001-01-01), like `TrackPoint`.
struct WatchSessionPayload: Codable, Equatable {
    /// Becomes `Session.id`, so re-delivering the same file never creates a duplicate.
    var id: UUID
    var startDate: Date
    var endDate: Date
    /// Moving (unpaused) time, as the Watch showed it.
    var elapsedSeconds: Double
    var distanceKm: Double
    var maxSpeedMph: Double
    var points: [TrackPoint]
    /// Heart rate over the session in beats per minute (nil when the Watch had no readings; an
    /// older Watch app leaves these out entirely).
    var avgHeartRate: Double? = nil
    var maxHeartRate: Double? = nil
}

extension TrackPoint: Equatable {
    static func == (lhs: TrackPoint, rhs: TrackPoint) -> Bool {
        lhs.latitude == rhs.latitude && lhs.longitude == rhs.longitude
            && lhs.altitude == rhs.altitude && lhs.speed == rhs.speed
            && lhs.timestamp == rhs.timestamp && lhs.heartRate == rhs.heartRate
    }
}
