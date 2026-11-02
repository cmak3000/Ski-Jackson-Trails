import Foundation
import SwiftData

/// Per-season trail progress, shared by the Season dashboard and the map so they
/// always agree on what counts as "skied".
enum SeasonProgress {
    /// Times each named trail was skied in `season`: auto-detected sessions plus the
    /// manual adjustment from `TrailMark`s (never below 0).
    static func counts(sessions: [Session], marks: [TrailMark], season: Season) -> [String: Int] {
        let sessionSets = sessions.filter { $0.season == season }.map { Set($0.trailIDs) }
        let manualByName = Dictionary(
            marks.filter { $0.seasonStartYear == season.startYear }
                .map { ($0.trailName, $0.manualCount) },
            uniquingKeysWith: { _, latest in latest }
        )
        var result: [String: Int] = [:]
        for (name, segmentIDs) in TrailDataService.shared.segmentIDsByName {
            let auto = sessionSets.filter { !$0.isDisjoint(with: segmentIDs) }.count
            result[name] = max(0, auto + (manualByName[name] ?? 0))
        }
        return result
    }

    /// Recorded sessions in `season` that touched the named trail.
    static func autoCount(_ name: String, sessions: [Session], season: Season) -> Int {
        guard let segmentIDs = TrailDataService.shared.segmentIDsByName[name] else { return 0 }
        return sessions.filter { $0.season == season && !Set($0.trailIDs).isDisjoint(with: segmentIDs) }.count
    }

    /// Displayed "times skied" for one trail: auto-detected sessions + manual adjustment (≥ 0).
    static func count(for name: String, sessions: [Session], marks: [TrailMark], season: Season) -> Int {
        let manual = marks.first { $0.trailName == name && $0.seasonStartYear == season.startYear }?.manualCount ?? 0
        return max(0, autoCount(name, sessions: sessions, season: season) + manual)
    }

    /// Sets the displayed count by storing the manual delta over auto-detection.
    static func setCount(
        _ name: String,
        to newCount: Int,
        season: Season,
        sessions: [Session],
        marks: [TrailMark],
        context: ModelContext
    ) {
        let delta = max(0, newCount) - autoCount(name, sessions: sessions, season: season)
        if let existing = marks.first(where: { $0.trailName == name && $0.seasonStartYear == season.startYear }) {
            existing.manualCount = delta
        } else {
            context.insert(TrailMark(trailName: name, seasonStartYear: season.startYear, manualCount: delta))
        }
        try? context.save()
    }

    /// Trails the user removed from `season` (e.g. not open to ski that winter).
    static func excludedNames(marks: [TrailMark], season: Season) -> Set<String> {
        Set(marks
            .filter { $0.seasonStartYear == season.startYear && $0.excluded }
            .map(\.trailName))
    }

    /// Names of trails skied at least once in `season` and not removed from it.
    static func skiedNames(sessions: [Session], marks: [TrailMark], season: Season) -> Set<String> {
        let excluded = excludedNames(marks: marks, season: season)
        return Set(counts(sessions: sessions, marks: marks, season: season)
            .filter { $0.value > 0 && !excluded.contains($0.key) }
            .map(\.key))
    }
}
