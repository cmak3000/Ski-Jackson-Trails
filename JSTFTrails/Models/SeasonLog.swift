import Foundation

/// One finished session, reduced to what the season checklist needs.
struct SkiRecord: Codable, Equatable, Identifiable {
    let id: UUID
    let date: Date
    let distanceKm: Double
    /// Named trails credited in this session (same names as `NamedTrail.name`).
    let trailNames: [String]
}

/// The season checklist for a device with no iPhone to hold the history (the Watch on its own).
/// Counts match the phone's rule: a trail's count is the number of sessions that credited it.
struct SeasonLog: Codable, Equatable {
    private(set) var records: [SkiRecord] = []

    /// Adds a session. A record with an id already in the log is ignored, so a retry can't double-count.
    @discardableResult
    mutating func add(_ record: SkiRecord) -> Bool {
        guard !records.contains(where: { $0.id == record.id }) else { return false }
        records.append(record)
        return true
    }

    func records(in season: Season) -> [SkiRecord] {
        records.filter { Season.containing($0.date) == season }
    }

    /// Times each named trail was skied in `season`; trails never skied are absent.
    func counts(in season: Season) -> [String: Int] {
        var result: [String: Int] = [:]
        for record in records(in: season) {
            for name in Set(record.trailNames) { result[name, default: 0] += 1 }
        }
        return result
    }
}
