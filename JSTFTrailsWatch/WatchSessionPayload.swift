import Foundation

/// A GPS fix, in the same JSON shape as the phone's `TrackPoint`.
struct WatchTrackPoint: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let speed: Double       // m/s, negative means invalid
    let timestamp: Date
    /// The heart rate (beats per minute) when this fix was taken, if the Watch had a reading.
    var heartRate: Double? = nil
}

/// A finished session, as sent to the phone.
///
/// The phone has its own copy of this definition (`WatchSessionPayload` in the phone target)
/// because the two targets don't share source files. The JSON is the contract: keep these
/// property names and types identical to the phone's. Dates use the default encoding
/// (seconds since 2001-01-01). `WatchSessionImporterTests` on the phone pins the format.
struct WatchSessionPayload: Codable, Equatable {
    /// Becomes `Session.id` on the phone, so re-delivery never creates a duplicate.
    var id: UUID
    var startDate: Date
    var endDate: Date
    /// Moving (unpaused) time, as shown on the Watch.
    var elapsedSeconds: Double
    var distanceKm: Double
    var maxSpeedMph: Double
    var points: [WatchTrackPoint]
    /// Heart rate over the session in beats per minute (nil when the Watch had no readings; an
    /// older Watch app leaves these out entirely).
    var avgHeartRate: Double? = nil
    var maxHeartRate: Double? = nil
}
