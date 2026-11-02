import Foundation

/// A session recorded on the Apple Watch, as sent to the phone.
///
/// The Watch app has its own copy of this definition (`WatchSessionPayload` in the Watch target)
/// because the two targets don't share source files. The JSON they exchange is the contract, so
/// keep the property names and types identical; `WatchSessionImporterTests` pins the format.
/// Dates use the default encoding (seconds since 2001-01-01), like `TrackPoint`.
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
}

extension TrackPoint: Equatable {
    static func == (lhs: TrackPoint, rhs: TrackPoint) -> Bool {
        lhs.latitude == rhs.latitude && lhs.longitude == rhs.longitude
            && lhs.altitude == rhs.altitude && lhs.speed == rhs.speed
            && lhs.timestamp == rhs.timestamp
    }
}
