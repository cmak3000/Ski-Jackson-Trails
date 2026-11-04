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
