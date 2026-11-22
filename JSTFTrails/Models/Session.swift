import Foundation
import SwiftData

@Model
final class Session {
    // Every stored property has a default value: iCloud (CloudKit) sync requires it.
    var id: UUID = UUID()
    var date: Date = Date()
    var durationSeconds: Double = 0
    var distanceKm: Double = 0
    var maxSpeedMph: Double = 0
    var trailIDs: [String] = []
    /// The encoded route ([TrackPoint]). Kept outside the database record, which is also how iCloud
    /// carries it (a route can be larger than a record is allowed to be).
    @Attribute(.externalStorage) var trackPointsData: Data = Data()
    /// A name the user gave the session (optional, so existing sessions need no migration).
    var name: String?
    /// Heart rate in beats per minute, from the Watch (nil for sessions recorded on the phone alone).
    var avgHeartRate: Double?
    var maxHeartRate: Double?
    /// The Strava activity this session was uploaded as, so it isn't uploaded twice.
    var stravaActivityID: Int?

    init(
        id: UUID = UUID(),
        date: Date = Date(),
        durationSeconds: Double = 0,
        distanceKm: Double = 0,
        maxSpeedMph: Double = 0,
        trailIDs: [String] = [],
        trackPoints: [TrackPoint] = [],
        name: String? = nil,
        avgHeartRate: Double? = nil,
        maxHeartRate: Double? = nil
    ) {
        self.id = id
        self.date = date
        self.durationSeconds = durationSeconds
        self.distanceKm = distanceKm
        self.maxSpeedMph = maxSpeedMph
        self.trailIDs = trailIDs
        self.name = name
        self.avgHeartRate = avgHeartRate
        self.maxHeartRate = maxHeartRate
        self.trackPointsData = (try? JSONEncoder().encode(trackPoints)) ?? Data()
    }

    var trackPoints: [TrackPoint] {
        (try? JSONDecoder().decode([TrackPoint].self, from: trackPointsData)) ?? []
    }

    /// The name to show: what the user typed, or nil when there is none.
    var customName: String? {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    var distanceMi: Double { distanceKm * 0.621371 }

    var formattedDuration: String { Self.clockString(durationSeconds) }

    /// "1:07:09" or "34:12" — hours only when there are some.
    static func clockString(_ seconds: Double) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        let s = Int(seconds) % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    var season: Season { Season.containing(date) }
}
