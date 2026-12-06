import Foundation
import SwiftData

/// Finds sessions that are really the same ski recorded twice, e.g. with the iPhone and the Watch
/// running at once, so the app keeps one.
enum SessionMerge {
    /// How much of the shorter recording must overlap the other for them to be the same ski.
    static let minimumOverlap = 0.5

    /// Seconds two time ranges have in common.
    static func overlap(_ a: ClosedRange<Date>, _ b: ClosedRange<Date>) -> TimeInterval {
        max(0, min(a.upperBound, b.upperBound).timeIntervalSince(max(a.lowerBound, b.lowerBound)))
    }

    /// True when the two recordings cover mostly the same stretch of time.
    static func isSameSki(_ a: ClosedRange<Date>, _ b: ClosedRange<Date>) -> Bool {
        let shorter = min(a.upperBound.timeIntervalSince(a.lowerBound), b.upperBound.timeIntervalSince(b.lowerBound))
        guard shorter > 0 else { return false }
        return overlap(a, b) >= shorter * minimumOverlap
    }

    /// First and last fix times of a track, or nil for an empty one.
    static func span(of points: [TrackPoint]) -> ClosedRange<Date>? {
        guard let first = points.map(\.timestamp).min(), let last = points.map(\.timestamp).max() else { return nil }
        return first...last
    }

    /// One saved recording, reduced to what deciding "same ski?" needs.
    struct Candidate: Equatable {
        let id: UUID
        let span: ClosedRange<Date>
        let hasHeartRate: Bool
        let pointCount: Int
    }

    /// Groups recordings of the same ski. In each group the first id is the one to keep (the one with
    /// heart rate, else the one with more points); the rest are the duplicates to remove.
    static func duplicateGroups(_ candidates: [Candidate]) -> [(keep: UUID, remove: [UUID])] {
        // Best first, so the first of each group is the keeper.
        let ordered = candidates.sorted {
            ($0.hasHeartRate ? 1 : 0, $0.pointCount) > ($1.hasHeartRate ? 1 : 0, $1.pointCount)
        }
        var groups: [[Candidate]] = []
        for candidate in ordered {
            if let index = groups.firstIndex(where: { isSameSki($0[0].span, candidate.span) }) {
                groups[index].append(candidate)
            } else {
                groups.append([candidate])
            }
        }
        return groups.filter { $0.count > 1 }.map { (keep: $0[0].id, remove: $0.dropFirst().map(\.id)) }
    }

    /// Merges recordings of the same ski that are already saved (from before duplicates were merged
    /// automatically). Returns how many sessions were removed.
    @MainActor
    @discardableResult
    static func mergeSavedDuplicates(in context: ModelContext) -> Int {
        let all = (try? context.fetch(FetchDescriptor<Session>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        let candidates = all.compactMap { session -> Candidate? in
            let points = session.trackPoints
            guard let span = span(of: points) else { return nil }
            return Candidate(id: session.id, span: span, hasHeartRate: session.avgHeartRate != nil,
                             pointCount: points.count)
        }
        var removed = 0
        for group in duplicateGroups(candidates) {
            guard let keeper = byID[group.keep] else { continue }
            for id in group.remove {
                guard let duplicate = byID[id] else { continue }
                if keeper.customName == nil { keeper.name = duplicate.customName }
                if keeper.stravaActivityID == nil { keeper.stravaActivityID = duplicate.stravaActivityID }
                context.delete(duplicate)
                removed += 1
            }
        }
        if removed > 0 { try? context.save() }
        return removed
    }

    /// Saved sessions that cover the same time as `span`.
    @MainActor
    static func sessions(overlapping span: ClosedRange<Date>, in context: ModelContext) -> [Session] {
        // Only sessions dated near the new one can overlap it; this avoids decoding every route.
        // (A phone session is dated when it ended, a Watch session when it started.)
        let lower = span.lowerBound.addingTimeInterval(-86_400)
        let upper = span.upperBound.addingTimeInterval(86_400)
        let descriptor = FetchDescriptor<Session>(predicate: #Predicate { $0.date >= lower && $0.date <= upper })
        let candidates = (try? context.fetch(descriptor)) ?? []
        return candidates.filter { candidate in
            guard let other = Self.span(of: candidate.trackPoints) else { return false }
            return isSameSki(span, other)
        }
    }
}
