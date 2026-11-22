import Foundation

/// What the Watch keeps on disk while it records, so that if the app crashes or is restarted by the
/// system mid-session it can pick the session back up (or let the user save what was recorded).
/// This file is compiled into both apps so the phone's tests can check it.
struct WatchCheckpoint: Codable, Equatable {
    var sessionID: UUID
    var startDate: Date
    var isPaused: Bool
    /// Moving time banked before `resumeDate` (the whole moving time when paused).
    var accumulatedSeconds: Double
    /// Start of the running stretch when this was written; nil while paused.
    var resumeDate: Date?
    var distanceKm: Double
    var maxSpeedMph: Double
    var heartRateSum: Double
    var heartRateCount: Int
    var heartRateMax: Double
    var points: [TrackPoint]
    var writtenAt: Date

    /// Moving seconds as of `now`. A running session keeps counting from where it resumed, so the
    /// time the app was gone counts too (the workout carried on without it).
    func elapsedSeconds(at now: Date) -> Double {
        guard let resumeDate, !isPaused else { return accumulatedSeconds }
        return accumulatedSeconds + max(0, now.timeIntervalSince(resumeDate))
    }

    var avgHeartRate: Double? { heartRateCount > 0 ? heartRateSum / Double(heartRateCount) : nil }
    var maxRecordedHeartRate: Double? { heartRateCount > 0 ? heartRateMax : nil }

    /// Sessions with less movement than this aren't worth saving (same as the phone).
    var hasMovement: Bool { distanceKm >= 0.03 && points.count >= 2 }

    /// The session as it would be sent to the phone if it ended at `endDate`.
    func payload(endDate: Date) -> WatchSessionPayload {
        WatchSessionPayload(
            id: sessionID, startDate: startDate, endDate: endDate,
            elapsedSeconds: elapsedSeconds(at: endDate), distanceKm: distanceKm,
            maxSpeedMph: maxSpeedMph, points: points,
            avgHeartRate: avgHeartRate, maxHeartRate: maxRecordedHeartRate)
    }

    // MARK: Storage

    static func load(from url: URL) -> WatchCheckpoint? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(WatchCheckpoint.self, from: $0) }
    }

    /// Written atomically, so a crash while writing can't leave a half-written file.
    func write(to url: URL) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func clear(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
